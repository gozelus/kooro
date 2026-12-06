import Foundation
import os

/// Errors thrown when persisting generated script commands to disk.
public enum ScriptCommandStoreError: Error, Equatable, Sendable {
    case invalidFileName
    case unsupportedExtension(String)
    case invalidScriptMetadata
    case writeFailed(String)
}

/// Thread-safe discovery, caching, search, and persistence store for local script commands.
public final class ScriptCommandStore: Sendable {
    public static var defaultScriptsDirectory: URL {
        KooroStoragePaths.homeDotDirectory
            .appendingPathComponent("scripts", isDirectory: true)
    }

    public let scriptsDirectory: URL
    public let extraDirectories: [URL]

    private let maxScanDepth: Int
    private let state: OSAllocatedUnfairLock<[ScriptCommandItem]>

    public init(
        scriptsDirectory: URL = ScriptCommandStore.defaultScriptsDirectory,
        extraDirectories: [URL] = [],
        maxScanDepth: Int = 3
    ) {
        self.scriptsDirectory = scriptsDirectory.standardizedFileURL
        self.extraDirectories = extraDirectories.map(\.standardizedFileURL)
        self.maxScanDepth = max(0, maxScanDepth)
        let initialCommands = Self.scanDirectories(
            [self.scriptsDirectory] + self.extraDirectories,
            maxDepth: self.maxScanDepth
        )
        self.state = OSAllocatedUnfairLock(initialState: initialCommands)
    }

    /// Snapshot of currently loaded script commands sorted by title.
    public var commands: [ScriptCommandItem] {
        state.withLock { $0 }
    }

    /// Rescans `scriptsDirectory` and `extraDirectories`, refreshes the cached commands, and returns them.
    @discardableResult
    public func reload() -> [ScriptCommandItem] {
        let scanned = Self.scanDirectories(
            [scriptsDirectory] + extraDirectories,
            maxDepth: maxScanDepth
        )
        state.withLock { $0 = scanned }
        return scanned
    }

    /// Filters and ranks loaded script commands against `query` using Capi's `SearchMatcher`.
    public func matching(query: String) -> [ScriptCommandItem] {
        let allCommands = commands
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return allCommands
        }

        var scored: [(command: ScriptCommandItem, match: SearchMatchResult)] = []
        scored.reserveCapacity(allCommands.count)

        for command in allCommands {
            var alternates: [String] = []
            if let packageName = command.packageName, !packageName.isEmpty {
                alternates.append(packageName)
            }
            if let description = command.description, !description.isEmpty {
                alternates.append(description)
            }
            let stem = command.fileURL.deletingPathExtension().lastPathComponent
            if !stem.isEmpty {
                alternates.append(stem)
            }

            if let result = SearchMatcher.match(
                query: trimmed,
                displayName: command.title,
                alternateNames: alternates
            ) {
                scored.append((command, result))
            }
        }

        scored.sort { lhs, rhs in
            if lhs.match.score != rhs.match.score {
                return lhs.match.score > rhs.match.score
            }
            if lhs.match.kind != rhs.match.kind {
                return lhs.match.kind > rhs.match.kind
            }
            let titleOrder = lhs.command.title.localizedCaseInsensitiveCompare(rhs.command.title)
            if titleOrder != .orderedSame {
                return titleOrder == .orderedAscending
            }
            return lhs.command.id < rhs.command.id
        }

        return scored.map(\.command)
    }

    /// Safely saves a generated script into `scriptsDirectory` with `0o755` permissions, validates its metadata,
    /// reloads the store, and returns the resulting `ScriptCommandItem`.
    public func saveGeneratedScript(fileName: String, content: String) throws -> ScriptCommandItem {
        let sanitizedFileName = try Self.sanitizeFileName(fileName, content: content)
        let destinationURL = scriptsDirectory
            .appendingPathComponent(sanitizedFileName, isDirectory: false)
            .standardizedFileURL

        guard destinationURL.deletingLastPathComponent().path == scriptsDirectory.standardizedFileURL.path else {
            throw ScriptCommandStoreError.invalidFileName
        }

        guard let parsed = ScriptMetadataParser.parse(fileURL: destinationURL, content: content) else {
            throw ScriptCommandStoreError.invalidScriptMetadata
        }

        let fm = FileManager.default
        do {
            try fm.createDirectory(at: scriptsDirectory, withIntermediateDirectories: true)
            try Data(content.utf8).write(to: destinationURL, options: .atomic)
            try fm.setAttributes(
                [.posixPermissions: NSNumber(value: 0o755)],
                ofItemAtPath: destinationURL.path
            )
        } catch {
            throw ScriptCommandStoreError.writeFailed(error.localizedDescription)
        }

        let reloaded = reload()
        return reloaded.first(where: { $0.id == destinationURL.path }) ?? parsed
    }

    // MARK: - Filename Sanitization

    static func sanitizeFileName(_ rawFileName: String, content: String) throws -> String {
        let trimmed = rawFileName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ScriptCommandStoreError.invalidFileName
        }

        let normalizedSlashes = trimmed
            .replacingOccurrences(of: "\\", with: "/")
            .replacingOccurrences(of: "\0", with: "")

        let pathSegments = normalizedSlashes
            .split(separator: "/", omittingEmptySubsequences: true)
            .map(String.init)
            .filter { $0 != "." && $0 != ".." }

        guard var candidate = pathSegments.last, !candidate.isEmpty else {
            throw ScriptCommandStoreError.invalidFileName
        }

        // Remove any embedded path traversal tokens (`..`).
        while candidate.contains("..") {
            candidate = candidate.replacingOccurrences(of: "..", with: "-")
        }

        let rawStem: String
        let ext: String
        if let dotIndex = candidate.lastIndex(of: "."), dotIndex != candidate.startIndex {
            let candidateExt = String(candidate[candidate.index(after: dotIndex)...]).lowercased()
            if ScriptMetadataParser.supportedExtensions.contains(candidateExt) {
                rawStem = String(candidate[..<dotIndex])
                ext = candidateExt
            } else if !candidateExt.isEmpty {
                throw ScriptCommandStoreError.unsupportedExtension(candidateExt)
            } else {
                rawStem = String(candidate[..<dotIndex])
                ext = ScriptMetadataParser.inferExtension(fromContent: content)
            }
        } else {
            rawStem = candidate
            ext = ScriptMetadataParser.inferExtension(fromContent: content)
        }

        var cleanedScalars: [UnicodeScalar] = []
        cleanedScalars.reserveCapacity(rawStem.unicodeScalars.count)
        let allowedPunctuation = CharacterSet(charactersIn: "-_.")
        for scalar in rawStem.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) || allowedPunctuation.contains(scalar) {
                cleanedScalars.append(scalar)
            } else {
                cleanedScalars.append("-")
            }
        }

        var stem = String(String.UnicodeScalarView(cleanedScalars))
        while stem.contains("..") {
            stem = stem.replacingOccurrences(of: "..", with: "-")
        }
        while stem.contains("--") {
            stem = stem.replacingOccurrences(of: "--", with: "-")
        }
        stem = stem.trimmingCharacters(in: CharacterSet(charactersIn: ".-_"))

        guard !stem.isEmpty else {
            throw ScriptCommandStoreError.invalidFileName
        }

        return "\(stem).\(ext)"
    }

    // MARK: - Directory Scanning

    private static func scanDirectories(_ directories: [URL], maxDepth: Int) -> [ScriptCommandItem] {
        let fm = FileManager.default
        var seenIDs: Set<String> = []
        var items: [ScriptCommandItem] = []

        for directory in directories {
            let standardizedDir = directory.standardizedFileURL
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: standardizedDir.path, isDirectory: &isDirectory),
                  isDirectory.boolValue
            else {
                continue
            }

            collectScripts(
                in: standardizedDir,
                depth: 0,
                maxDepth: maxDepth,
                fileManager: fm,
                seenIDs: &seenIDs,
                into: &items
            )
        }

        items.sort { lhs, rhs in
            let titleOrder = lhs.title.localizedCaseInsensitiveCompare(rhs.title)
            if titleOrder != .orderedSame {
                return titleOrder == .orderedAscending
            }
            return lhs.id < rhs.id
        }

        return items
    }

    private static func collectScripts(
        in directory: URL,
        depth: Int,
        maxDepth: Int,
        fileManager: FileManager,
        seenIDs: inout Set<String>,
        into items: inout [ScriptCommandItem]
    ) {
        let resourceKeys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey]
        guard let entries = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: resourceKeys,
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        for entryURL in entries {
            let standardized = entryURL.standardizedFileURL
            var isDir: ObjCBool = false
            guard fileManager.fileExists(atPath: standardized.path, isDirectory: &isDir) else {
                continue
            }

            if isDir.boolValue {
                if depth < maxDepth {
                    collectScripts(
                        in: standardized,
                        depth: depth + 1,
                        maxDepth: maxDepth,
                        fileManager: fileManager,
                        seenIDs: &seenIDs,
                        into: &items
                    )
                }
                continue
            }

            let ext = standardized.pathExtension.lowercased()
            guard ScriptMetadataParser.supportedExtensions.contains(ext) else {
                continue
            }

            let id = standardized.path
            guard !seenIDs.contains(id) else {
                continue
            }

            guard let data = try? Data(contentsOf: standardized),
                  let content = String(data: data, encoding: .utf8),
                  let parsed = ScriptMetadataParser.parse(fileURL: standardized, content: content)
            else {
                continue
            }

            seenIDs.insert(parsed.id)
            items.append(parsed)
        }
    }
}
