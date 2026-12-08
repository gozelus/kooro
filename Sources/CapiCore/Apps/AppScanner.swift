import AppKit
import Darwin
import Foundation

/// Discovers installed macOS `.app` bundles and enriches them with localized names, alternate English/Chinese
/// names, precomputed `PinyinIndex` tables, and live running-application status.
public struct AppScanner: Sendable {
    public static var defaultSearchDirectories: [URL] {
        let homeApps = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Applications", isDirectory: true)
        return [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications/Utilities", isDirectory: true),
            URL(fileURLWithPath: "/System/Cryptexes/App/System/Applications", isDirectory: true),
            homeApps
        ]
    }

    public static var defaultAdditionalAppURLs: [URL] {
        [
            URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app", isDirectory: true)
        ]
    }

    public let searchDirectories: [URL]
    public let additionalAppURLs: [URL]
    public let includeBuiltInCommands: Bool
    public let maxRecursionDepth: Int

    public init(
        searchDirectories: [URL] = AppScanner.defaultSearchDirectories,
        additionalAppURLs: [URL] = AppScanner.defaultAdditionalAppURLs,
        includeBuiltInCommands: Bool = true,
        maxRecursionDepth: Int = 2
    ) {
        self.searchDirectories = searchDirectories
        self.additionalAppURLs = additionalAppURLs
        self.includeBuiltInCommands = includeBuiltInCommands
        self.maxRecursionDepth = max(1, maxRecursionDepth)
    }

    /// Captures the set of currently running application bundle identifiers and standardized URLs.
    public static func currentRunningApplications() -> (bundleIDs: Set<String>, bundleURLs: Set<URL>) {
        var bundleIDs: Set<String> = []
        var bundleURLs: Set<URL> = []
        for app in NSWorkspace.shared.runningApplications {
            if let id = app.bundleIdentifier, !id.isEmpty {
                bundleIDs.insert(id)
            }
            if let url = app.bundleURL {
                bundleURLs.insert(url.standardizedFileURL)
            }
        }
        return (bundleIDs, bundleURLs)
    }

    /// Scans configured application directories and returns deduplicated `LauncherItem`s sorted by display name.
    ///
    /// Pass explicit `runningBundleIDs` / `runningBundleURLs` in tests to avoid depending on host process state.
    public func scan(
        runningBundleIDs: Set<String>? = nil,
        runningBundleURLs: Set<URL>? = nil
    ) -> [LauncherItem] {
        let running: (bundleIDs: Set<String>, bundleURLs: Set<URL>)
        if let ids = runningBundleIDs, let urls = runningBundleURLs {
            running = (ids, urls)
        } else if let ids = runningBundleIDs {
            running = (ids, [])
        } else if let urls = runningBundleURLs {
            running = ([], urls)
        } else {
            running = Self.currentRunningApplications()
        }

        var discoveredURLs: [URL] = []
        let fm = FileManager.default

        for directory in searchDirectories {
            collectAppBundles(in: directory, depth: 0, fileManager: fm, into: &discoveredURLs)
        }

        for appURL in additionalAppURLs {
            if fm.fileExists(atPath: appURL.path) {
                discoveredURLs.append(appURL)
            }
        }

        var seenResolvedPaths: Set<String> = []
        var candidates: [(item: LauncherItem, resolvedPath: String, standardizedURL: URL)] = []
        candidates.reserveCapacity(discoveredURLs.count)

        for appURL in discoveredURLs {
            let standardized = appURL.standardizedFileURL
            let resolvedPath = standardized.resolvingSymlinksInPath().path
            let resolvedKey = resolvedPath.lowercased()
            guard seenResolvedPaths.insert(resolvedKey).inserted else { continue }

            guard let item = makeItem(
                for: standardized,
                runningBundleIDs: running.bundleIDs,
                runningBundleURLs: running.bundleURLs
            ) else {
                continue
            }
            candidates.append((item: item, resolvedPath: resolvedPath, standardizedURL: standardized))
        }

        // Preserve distinct side-by-side or forked apps that share an upstream CFBundleIdentifier
        // (e.g. Devin.app retaining Windsurf's com.exafunction.windsurf), while skipping true
        // duplicate copies with the same bundleIdentifier AND displayName.
        var seenBundleIDNames: [String: Set<String>] = [:]
        var kept: [(item: LauncherItem, resolvedPath: String, standardizedURL: URL)] = []
        kept.reserveCapacity(candidates.count)
        var keptCountByBundleID: [String: Int] = [:]

        for entry in candidates {
            if let bid = entry.item.bundleIdentifier?.lowercased(), !bid.isEmpty {
                let normName = entry.item.displayName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if seenBundleIDNames[bid]?.contains(normName) == true {
                    continue
                }
                seenBundleIDNames[bid, default: []].insert(normName)
                keptCountByBundleID[bid, default: 0] += 1
            }
            kept.append(entry)
        }

        var usedIDs: Set<String> = []
        var items: [LauncherItem] = []
        items.reserveCapacity(kept.count + BuiltInCommand.allCases.count)

        for entry in kept {
            let baseItem = entry.item
            let bidLower = baseItem.bundleIdentifier?.lowercased()
            let sharesBundleID = bidLower.map { (keptCountByBundleID[$0] ?? 0) > 1 } ?? false
            let needsUniqueID = !usedIDs.insert(baseItem.id).inserted

            if sharesBundleID || needsUniqueID {
                let finalID: String
                if needsUniqueID {
                    finalID = "\(baseItem.id)#\(entry.resolvedPath.lowercased())"
                    usedIDs.insert(finalID)
                } else {
                    finalID = baseItem.id
                }
                let exactIsRunning = running.bundleURLs.contains(entry.standardizedURL)
                items.append(
                    LauncherItem(
                        id: finalID,
                        kind: baseItem.kind,
                        displayName: baseItem.displayName,
                        alternateNames: baseItem.alternateNames,
                        pinyinIndex: baseItem.pinyinIndex,
                        alternatePinyinIndices: baseItem.alternatePinyinIndices,
                        isRunning: exactIsRunning
                    )
                )
            } else {
                items.append(baseItem)
            }
        }

        if includeBuiltInCommands {
            items.append(contentsOf: LauncherItem.builtInItems)
        }

        return items.sorted { lhs, rhs in
            lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
        }
    }

    /// Computes a fast sub-millisecond POSIX `stat` fingerprint across watched application directories,
    /// discovered `.app` bundles, and their `Contents/Info.plist` files so new or completed installs trigger
    /// a background re-scan even if directory events arrive while files are still copying.
    public func directoryFingerprint() -> UInt64 {
        var hash: UInt64 = 14_695_981_039_346_656_037
        let fm = FileManager.default

        func mix(_ value: UInt64) {
            hash ^= value
            hash &*= 1_099_511_628_211
        }

        func mixString(_ str: String) {
            for byte in str.utf8 {
                mix(UInt64(byte))
            }
            mix(0xff)
        }

        func mixStat(atPath path: String) {
            mixString(path)
            var st = Darwin.stat()
            if Darwin.lstat(path, &st) == 0 {
                mix(UInt64(bitPattern: Int64(st.st_mtimespec.tv_sec)))
                mix(UInt64(bitPattern: Int64(st.st_mtimespec.tv_nsec)))
                mix(UInt64(bitPattern: Int64(st.st_ctimespec.tv_sec)))
                mix(UInt64(bitPattern: Int64(st.st_ctimespec.tv_nsec)))
                mix(UInt64(bitPattern: st.st_size))
            } else {
                mix(0xdead_beef)
            }
        }

        var bundleURLs: [URL] = []
        for directory in searchDirectories.sorted(by: { $0.path < $1.path }) {
            mixStat(atPath: directory.path)
            collectAppBundlesForFingerprint(
                in: directory,
                depth: 0,
                fileManager: fm,
                mixStat: mixStat,
                into: &bundleURLs
            )
        }

        for appURL in additionalAppURLs.sorted(by: { $0.path < $1.path }) {
            if fm.fileExists(atPath: appURL.path) {
                bundleURLs.append(appURL)
            }
        }

        let sortedBundles = bundleURLs
            .map { $0.standardizedFileURL.path }
            .sorted()
        for bundlePath in sortedBundles {
            mixStat(atPath: bundlePath)
            mixStat(atPath: (bundlePath as NSString).appendingPathComponent("Contents/Info.plist"))
        }

        return hash
    }

    private func collectAppBundlesForFingerprint(
        in directory: URL,
        depth: Int,
        fileManager fm: FileManager,
        mixStat: (String) -> Void,
        into results: inout [URL]
    ) {
        guard depth < maxRecursionDepth else { return }
        guard let children = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        for child in children.sorted(by: { $0.path < $1.path }) {
            let name = child.lastPathComponent
            if name.hasPrefix(".") { continue }

            if child.pathExtension.lowercased() == "app" {
                results.append(child)
                continue
            }

            let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            if values?.isDirectory == true && values?.isPackage != true {
                mixStat(child.path)
                collectAppBundlesForFingerprint(
                    in: child,
                    depth: depth + 1,
                    fileManager: fm,
                    mixStat: mixStat,
                    into: &results
                )
            }
        }
    }

    /// Builds a single `LauncherItem` from an `.app` bundle URL.
    public func makeItem(
        for bundleURL: URL,
        runningBundleIDs: Set<String> = [],
        runningBundleURLs: Set<URL> = []
    ) -> LauncherItem? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: bundleURL.path) else { return nil }

        let rawFileName = stripAppExtension(bundleURL.lastPathComponent)
        guard !rawFileName.isEmpty else { return nil }

        let infoPlist = readInfoPlist(at: bundleURL)
        let bundleIdentifier = infoPlist?["CFBundleIdentifier"] as? String
        let plistDisplayName = nonEmpty(infoPlist?["CFBundleDisplayName"] as? String)
        let plistBundleName = nonEmpty(infoPlist?["CFBundleName"] as? String)

        let fmDisplayName = nonEmpty(stripAppExtension(fm.displayName(atPath: bundleURL.path)))
        let localizedCandidates = readLocalizedBundleNames(at: bundleURL)

        // Choose the most accurate localized displayName:
        // 1. FileManager.displayName when macOS resolved a localized name distinct from rawFileName
        // 2. Preferred-language InfoPlist.strings
        // 3. Info.plist CFBundleDisplayName / CFBundleName
        // 4. Raw bundle filename without .app
        let displayName: String
        if let fmName = fmDisplayName, fmName.caseInsensitiveCompare(rawFileName) != .orderedSame {
            displayName = fmName
        } else if let preferredLocalized = localizedCandidates.preferredName {
            displayName = preferredLocalized
        } else if let plistDisp = plistDisplayName {
            displayName = plistDisp
        } else if let fmName = fmDisplayName {
            displayName = fmName
        } else if let plistName = plistBundleName {
            displayName = plistName
        } else {
            displayName = rawFileName
        }

        // Gather all useful alternate names (raw English filename like "Music"/"Maps"/"WeChat",
        // Info.plist names, and English/Chinese InfoPlist.strings variants).
        var alternateNames: [String] = []
        var seenLower: Set<String> = [displayName.lowercased()]

        func appendAlternate(_ candidate: String?) {
            guard let trimmed = nonEmpty(candidate) else { return }
            let clean = stripAppExtension(trimmed)
            guard !clean.isEmpty else { return }
            let key = clean.lowercased()
            if seenLower.insert(key).inserted {
                alternateNames.append(clean)
            }
        }

        appendAlternate(rawFileName)
        appendAlternate(plistDisplayName)
        appendAlternate(plistBundleName)
        for name in localizedCandidates.allNames {
            appendAlternate(name)
        }

        let standardized = bundleURL.standardizedFileURL
        let isRunning = (bundleIdentifier.map { runningBundleIDs.contains($0) } ?? false)
            || runningBundleURLs.contains(standardized)

        return LauncherItem(
            kind: .application(bundleIdentifier: bundleIdentifier, bundleURL: standardized),
            displayName: displayName,
            alternateNames: alternateNames,
            isRunning: isRunning
        )
    }

    // MARK: - Private Directory Traversal & Plist Helpers

    private func collectAppBundles(
        in directory: URL,
        depth: Int,
        fileManager fm: FileManager,
        into results: inout [URL]
    ) {
        guard depth < maxRecursionDepth else { return }
        guard let children = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey, .isHiddenKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        for child in children {
            let name = child.lastPathComponent
            if name.hasPrefix(".") { continue }

            if child.pathExtension.lowercased() == "app" {
                results.append(child)
                continue
            }

            let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            if values?.isDirectory == true && values?.isPackage != true {
                collectAppBundles(in: child, depth: depth + 1, fileManager: fm, into: &results)
            }
        }
    }

    private func readInfoPlist(at bundleURL: URL) -> [String: Any]? {
        let plistURL = bundleURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("Info.plist", isDirectory: false)
        guard let data = try? Data(contentsOf: plistURL),
              let dict = try? PropertyListSerialization.propertyList(
                from: data,
                options: [],
                format: nil
              ) as? [String: Any]
        else {
            return nil
        }
        return dict
    }

    private struct LocalizedNamesResult {
        let preferredName: String?
        let allNames: [String]
    }

    private func readLocalizedBundleNames(at bundleURL: URL) -> LocalizedNamesResult {
        let resourcesURL = bundleURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("Resources", isDirectory: true)

        var preferredDirs: [String] = []
        for lang in Locale.preferredLanguages.prefix(3) {
            preferredDirs.append(lang)
            if lang.hasPrefix("zh-Hans") || lang.hasPrefix("zh-CN") {
                preferredDirs.append("zh-Hans")
                preferredDirs.append("zh_CN")
            } else if lang.hasPrefix("zh-Hant") {
                preferredDirs.append("zh-Hant")
                preferredDirs.append("zh_TW")
            } else if let base = lang.split(separator: "-").first {
                preferredDirs.append(String(base))
            }
        }

        let standardDirs = ["zh-Hans", "zh_CN", "en", "en_US", "English", "Base"]
        var orderedDirs: [String] = []
        var seenDirs: Set<String> = []
        for dir in preferredDirs + standardDirs where seenDirs.insert(dir).inserted {
            orderedDirs.append(dir)
        }

        let preferredSet = Set(preferredDirs)
        var preferredName: String?
        var allNames: [String] = []

        // 1. Modern macOS 14+ InfoPlist.loctable (binary plist keyed by locale identifier)
        let loctableURL = resourcesURL.appendingPathComponent("InfoPlist.loctable", isDirectory: false)
        if let data = try? Data(contentsOf: loctableURL),
           let loctable = try? PropertyListSerialization.propertyList(
               from: data,
               options: [],
               format: nil
           ) as? [String: Any]
        {
            for localeKey in orderedDirs {
                guard let localeDict = loctable[localeKey] as? [String: Any] else { continue }
                let disp = nonEmpty(localeDict["CFBundleDisplayName"] as? String)
                let name = nonEmpty(localeDict["CFBundleName"] as? String)
                if preferredName == nil && preferredSet.contains(localeKey) {
                    preferredName = disp ?? name
                }
                if let disp { allNames.append(disp) }
                if let name { allNames.append(name) }
            }
        }

        // 2. Traditional *.lproj/InfoPlist.strings
        for dir in orderedDirs {
            let stringsURL = resourcesURL
                .appendingPathComponent("\(dir).lproj", isDirectory: true)
                .appendingPathComponent("InfoPlist.strings", isDirectory: false)
            guard let data = try? Data(contentsOf: stringsURL),
                  let dict = try? PropertyListSerialization.propertyList(
                    from: data,
                    options: [],
                    format: nil
                  ) as? [String: Any]
            else {
                continue
            }

            let disp = nonEmpty(dict["CFBundleDisplayName"] as? String)
            let name = nonEmpty(dict["CFBundleName"] as? String)

            if preferredName == nil && preferredSet.contains(dir) {
                preferredName = disp ?? name
            }
            if let disp { allNames.append(disp) }
            if let name { allNames.append(name) }
        }

        return LocalizedNamesResult(preferredName: preferredName, allNames: allNames)
    }

    private func stripAppExtension(_ name: String) -> String {
        if name.lowercased().hasSuffix(".app") {
            return String(name.dropLast(4))
        }
        return name
    }

    private func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty
        else {
            return nil
        }
        return trimmed
    }
}
