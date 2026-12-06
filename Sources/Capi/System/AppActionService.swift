import AppKit
import CapiCore
import Foundation
import ServiceManagement

/// Executes macOS application lifecycle actions and manages app icon caching and launch-at-login.
@MainActor
enum AppActionService {
    static func openApplication(
        item: LauncherItem,
        frecencyStore: FrecencyStore,
        completion: (@MainActor () -> Void)? = nil
    ) {
        guard let url = item.bundleURL else { return }
        frecencyStore.recordUsage(for: item.id)
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in
            if let completion {
                Task { @MainActor in
                    completion()
                }
            }
        }
    }

    static func revealInFinder(item: LauncherItem) {
        guard let url = item.bundleURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    static func copyPath(item: LauncherItem, monitor: ClipboardMonitor?) {
        guard let path = item.bundleURL?.path else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(path, forType: .string)
        monitor?.markSelfWrite()
    }

    static func quitApplication(item: LauncherItem, force: Bool) {
        guard let running = findRunningApplication(for: item) else { return }
        if force {
            running.forceTerminate()
        } else {
            running.terminate()
        }
    }

    static func findRunningApplication(for item: LauncherItem) -> NSRunningApplication? {
        let running = NSWorkspace.shared.runningApplications
        if let bundleID = item.bundleIdentifier, !bundleID.isEmpty,
           let match = running.first(where: { $0.bundleIdentifier == bundleID })
        {
            return match
        }
        if let url = item.bundleURL?.standardizedFileURL,
           let match = running.first(where: { $0.bundleURL?.standardizedFileURL == url })
        {
            return match
        }
        return nil
    }

    // MARK: - Launch at Login (`SMAppService.mainApp`)

    static var isLaunchAtLoginEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    @discardableResult
    static func setLaunchAtLogin(_ enabled: Bool) -> Bool {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return true
        } catch {
            return false
        }
    }
}

/// Lightweight in-memory pre-rasterized icon cache so SwiftUI rows never hit LaunchServices
/// or decode multi-megabyte 1024px ICNS bitmaps on the main thread during scroll frames.
@MainActor
final class AppIconCache {
    static let shared = AppIconCache()
    private var pathCache: [String: NSImage] = [:]
    private var bundleIDCache: [String: NSImage] = [:]
    private var fileCache: [String: NSImage] = [:]
    private var fileCacheOrder: [String] = []
    private var missingBundleIDs: Set<String> = []
    private var prewarmTask: Task<Void, Never>?

    private static func rasterizeBitmapIcon(
        _ source: NSImage,
        pixelSide: Int = 80,
        pointSide: CGFloat = 40
    ) -> NSImage {
        let clampedPixels = min(96, max(32, pixelSide))
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: clampedPixels,
            pixelsHigh: clampedPixels,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            source.size = NSSize(width: pointSide, height: pointSide)
            return source
        }
        let targetSize = NSSize(width: pointSide, height: pointSide)
        rep.size = targetSize
        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = ctx
            ctx.imageInterpolation = .high
            source.draw(
                in: NSRect(origin: .zero, size: targetSize),
                from: .zero,
                operation: .copy,
                fraction: 1.0
            )
        }
        NSGraphicsContext.restoreGraphicsState()
        let rasterized = NSImage(size: targetSize)
        rasterized.addRepresentation(rep)
        return rasterized
    }

    func prewarm(bundleURLs: [URL], synchronousCount: Int = 16) {
        prewarmTask?.cancel()
        prewarmTask = nil
        var seen: Set<String> = []
        let uncached = bundleURLs.filter { url in
            let p = url.path
            guard seen.insert(p).inserted else { return false }
            return pathCache[p] == nil
        }
        guard !uncached.isEmpty else { return }

        let headCount = min(synchronousCount, uncached.count)
        for url in uncached.prefix(headCount) {
            _ = icon(forBundleURL: url)
        }
        let tail = Array(uncached.dropFirst(headCount))
        guard !tail.isEmpty else { return }

        prewarmTask = Task { @MainActor [weak self] in
            guard let self else { return }
            var index = 0
            while index < tail.count, !Task.isCancelled {
                let end = min(tail.count, index + 12)
                for url in tail[index..<end] {
                    _ = self.icon(forBundleURL: url)
                }
                index = end
                await Task.yield()
            }
        }
    }

    func icon(forBundleURL url: URL) -> NSImage {
        let key = url.path
        if let cached = pathCache[key] {
            return cached
        }
        let raw = NSWorkspace.shared.icon(forFile: key)
        let image = Self.rasterizeBitmapIcon(raw, pixelSide: 80, pointSide: 40)
        pathCache[key] = image
        return image
    }

    func fileIcon(for url: URL) -> NSImage {
        let key = url.path
        if let cached = fileCache[key] {
            return cached
        }
        let raw = NSWorkspace.shared.icon(forFile: key)
        let image = Self.rasterizeBitmapIcon(raw, pixelSide: 64, pointSide: 32)
        fileCache[key] = image
        fileCacheOrder.append(key)
        if fileCacheOrder.count > 256 {
            let evicted = fileCacheOrder.removeFirst()
            fileCache.removeValue(forKey: evicted)
        }
        return image
    }

    func icon(forBundleIdentifier bundleID: String?) -> NSImage? {
        guard let bundleID, !bundleID.isEmpty else { return nil }
        if let cached = bundleIDCache[bundleID] {
            return cached
        }
        if missingBundleIDs.contains(bundleID) {
            return nil
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            missingBundleIDs.insert(bundleID)
            return nil
        }
        let image = icon(forBundleURL: url)
        bundleIDCache[bundleID] = image
        return image
    }
}
