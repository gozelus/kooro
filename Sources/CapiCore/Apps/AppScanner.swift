import AppKit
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

        var seenKeys: Set<String> = []
        var items: [LauncherItem] = []
        items.reserveCapacity(discoveredURLs.count + BuiltInCommand.allCases.count)

        for appURL in discoveredURLs {
            let standardized = appURL.standardizedFileURL
            let resolvedPath = standardized.resolvingSymlinksInPath().path
            guard let item = makeItem(
                for: standardized,
                runningBundleIDs: running.bundleIDs,
                runningBundleURLs: running.bundleURLs
            ) else {
                continue
            }

            let dedupKey = item.bundleIdentifier?.lowercased() ?? resolvedPath.lowercased()
            if seenKeys.insert(dedupKey).inserted {
                items.append(item)
            }
        }

        if includeBuiltInCommands {
            items.append(contentsOf: LauncherItem.builtInItems)
        }

        return items.sorted { lhs, rhs in
            lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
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
