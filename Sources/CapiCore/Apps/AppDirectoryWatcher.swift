import Darwin
import Dispatch
import Foundation

/// Lightweight event-driven filesystem watcher monitoring macOS application directories
/// (`/Applications`, `~/Applications`, utilities, and depth-1 subfolders) via kernel `O_EVTONLY`
/// `DispatchSource` descriptors with zero idle polling.
public final class AppDirectoryWatcher: @unchecked Sendable {
    private let directories: [URL]
    private let debounceInterval: TimeInterval
    private let settleInterval: TimeInterval
    private let onChange: @Sendable () -> Void

    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.kooro.app.directory-watcher", qos: .utility)
    private var sources: [String: any DispatchSourceFileSystemObject] = [:]
    private var debounceWorkItem: DispatchWorkItem?
    private var settleWorkItem: DispatchWorkItem?
    private var isRunning: Bool = false

    public init(
        directories: [URL] = AppScanner.defaultSearchDirectories,
        debounceInterval: TimeInterval = 0.20,
        settleInterval: TimeInterval = 1.20,
        onChange: @escaping @Sendable () -> Void
    ) {
        self.directories = directories
        self.debounceInterval = max(0.01, debounceInterval)
        self.settleInterval = max(0.02, settleInterval)
        self.onChange = onChange
    }

    deinit {
        stop()
    }

    public func start() {
        lock.lock()
        guard !isRunning else {
            lock.unlock()
            return
        }
        isRunning = true
        refreshSourcesLocked()
        lock.unlock()
    }

    public func stop() {
        lock.lock()
        isRunning = false
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
        settleWorkItem?.cancel()
        settleWorkItem = nil
        let existingSources = Array(sources.values)
        sources.removeAll()
        lock.unlock()

        for source in existingSources {
            source.cancel()
        }
    }

    // MARK: - Watched Descriptor Management

    private func resolvedWatchTargets() -> Set<String> {
        let fm = FileManager.default
        var targets: Set<String> = []

        for dir in directories {
            let path = dir.standardizedFileURL.path
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
                targets.insert(path)
                if let children = try? fm.contentsOfDirectory(
                    at: dir,
                    includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
                    options: [.skipsHiddenFiles]
                ) {
                    for child in children {
                        let name = child.lastPathComponent
                        if name.hasPrefix(".") || child.pathExtension.lowercased() == "app" {
                            continue
                        }
                        let vals = try? child.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
                        if vals?.isDirectory == true && vals?.isPackage != true {
                            targets.insert(child.standardizedFileURL.path)
                        }
                    }
                }
            } else {
                // Watch parent (e.g., `~`) if `~/Applications` has not been created yet.
                let parent = dir.deletingLastPathComponent().standardizedFileURL.path
                var parentIsDir: ObjCBool = false
                if !parent.isEmpty, fm.fileExists(atPath: parent, isDirectory: &parentIsDir), parentIsDir.boolValue {
                    targets.insert(parent)
                }
            }
        }
        return targets
    }

    private func refreshSourcesLocked() {
        guard isRunning else { return }
        let desiredPaths = resolvedWatchTargets()

        let removedKeys = sources.keys.filter { !desiredPaths.contains($0) }
        for key in removedKeys {
            if let old = sources.removeValue(forKey: key) {
                old.cancel()
            }
        }

        for path in desiredPaths where sources[path] == nil {
            let fd = Darwin.open(path, O_EVTONLY)
            guard fd >= 0 else { continue }

            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd,
                eventMask: [.write, .rename, .delete, .attrib, .extend, .link],
                queue: queue
            )
            source.setEventHandler { [weak self] in
                self?.handleFilesystemEvent()
            }
            source.setCancelHandler {
                Darwin.close(fd)
            }
            sources[path] = source
            source.resume()
        }
    }

    private func handleFilesystemEvent() {
        let onChangeCallback = onChange

        lock.lock()
        guard isRunning else {
            lock.unlock()
            return
        }
        refreshSourcesLocked()
        debounceWorkItem?.cancel()
        settleWorkItem?.cancel()

        let fastWork = DispatchWorkItem {
            onChangeCallback()
        }
        let trailingWork = DispatchWorkItem {
            onChangeCallback()
        }
        debounceWorkItem = fastWork
        settleWorkItem = trailingWork
        let fastDelay = debounceInterval
        let slowDelay = settleInterval
        lock.unlock()

        queue.asyncAfter(deadline: .now() + fastDelay, execute: fastWork)
        queue.asyncAfter(deadline: .now() + slowDelay, execute: trailingWork)
    }
}
