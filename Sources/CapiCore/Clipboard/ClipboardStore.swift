import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers
import os

/// Thread-safe, disk-backed Clipboard History store supporting privacy filtering, SHA-256 image
/// deduplication, pinning protection, instant category + keyword filtering, and orphan PNG cleanup.
public final class ClipboardStore: Sendable {
    private struct PersistedHistory: Codable {
        var entries: [ClipboardEntry]
    }

    private struct InternalState {
        var entries: [ClipboardEntry]
        var maxItems: Int
        var privacyFilter: ClipboardPrivacyFilter
    }

    public let storageDirectory: URL
    public let historyFileURL: URL
    public let imagesDirectoryURL: URL

    private let state: OSAllocatedUnfairLock<InternalState>

    /// Default persistence location: `~/Library/Application Support/Kooro/Clipboard/`.
    public static var defaultStorageDirectory: URL {
        KooroStoragePaths.appSupportDirectory
            .appendingPathComponent("Clipboard", isDirectory: true)
    }

    public init(
        storageDirectory: URL = ClipboardStore.defaultStorageDirectory,
        maxItems: Int = 200,
        privacyFilter: ClipboardPrivacyFilter = ClipboardPrivacyFilter()
    ) {
        self.storageDirectory = storageDirectory
        self.historyFileURL = storageDirectory.appendingPathComponent("history.json", isDirectory: false)
        self.imagesDirectoryURL = storageDirectory.appendingPathComponent("ClipboardImages", isDirectory: true)

        let loadedEntries = Self.loadHistory(from: historyFileURL)
            .sorted { $0.copiedAt > $1.copiedAt }
        self.state = OSAllocatedUnfairLock(
            initialState: InternalState(
                entries: loadedEntries,
                maxItems: max(1, maxItems),
                privacyFilter: privacyFilter
            )
        )
    }

    public var maxItems: Int {
        get { state.withLock { $0.maxItems } }
        set {
            let clamped = max(1, newValue)
            let (snapshot, evictedFiles) = state.withLock { s -> ([ClipboardEntry], [String]) in
                s.maxItems = clamped
                let evicted = Self.pruneUnpinned(in: &s.entries, maxItems: s.maxItems)
                return (s.entries, evicted)
            }
            removeImageFiles(evictedFiles)
            persist(snapshot)
        }
    }

    public var privacyFilter: ClipboardPrivacyFilter {
        get { state.withLock { $0.privacyFilter } }
        set { state.withLock { $0.privacyFilter = newValue } }
    }

    /// Snapshot of all entries ordered newest-first.
    public var entries: [ClipboardEntry] {
        state.withLock { $0.entries }
    }

    /// Returns the on-disk PNG file URL for a captured image entry.
    public func imageURL(for metadata: ClipboardImageMetadata) -> URL {
        imagesDirectoryURL.appendingPathComponent(metadata.fileName, isDirectory: false)
    }

    // MARK: - Capturing Content

    /// Captures plain text, automatically classifying hex/RGB colors and http/https/file URLs.
    @discardableResult
    public func addText(
        _ text: String,
        sourceAppName: String? = nil,
        sourceBundleID: String? = nil,
        pasteboardTypes: [String] = [],
        copiedAt: Date = Date()
    ) -> ClipboardEntry? {
        let shouldBlock = state.withLock {
            $0.privacyFilter.shouldIgnore(pasteboardTypes: pasteboardTypes, sourceBundleID: sourceBundleID)
        }
        guard !shouldBlock else { return nil }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }

        let content = ClipboardContentClassifier.classify(text: text)
        let searchable: String
        let charCount: Int
        switch content {
        case .text(let value):
            searchable = value
            charCount = value.count
        case .url(let value):
            searchable = value
            charCount = value.count
        case .color(let color):
            searchable = "\(color.originalString) \(color.hex)"
            charCount = color.originalString.count
        case .image, .filePaths:
            searchable = text
            charCount = text.count
        }

        let entry = ClipboardEntry(
            content: content,
            plainTextSearchable: searchable,
            sourceAppName: sourceAppName,
            sourceBundleID: sourceBundleID,
            copiedAt: copiedAt,
            isPinned: false,
            characterCount: charCount
        )
        return upsertEntry(entry)
    }

    /// Captures raw PNG/TIFF/JPEG image data, normalizes to PNG on disk, and deduplicates by SHA-256.
    @discardableResult
    public func addImageData(
        _ data: Data,
        sourceAppName: String? = nil,
        sourceBundleID: String? = nil,
        pasteboardTypes: [String] = [],
        copiedAt: Date = Date()
    ) -> ClipboardEntry? {
        let shouldBlock = state.withLock {
            $0.privacyFilter.shouldIgnore(pasteboardTypes: pasteboardTypes, sourceBundleID: sourceBundleID)
        }
        guard !shouldBlock, !data.isEmpty else { return nil }

        guard let normalized = normalizeToPNG(data) else { return nil }
        let digest = SHA256.hash(data: normalized.pngData)
        let sha256Hex = digest.map { String(format: "%02x", $0) }.joined()
        let signature = "image:\(sha256Hex)"

        // Fast-path deduplication before touching disk: if an entry with this SHA-256 exists,
        // bump its timestamp without creating an orphan PNG file.
        let deduplicated: (entry: ClipboardEntry, snapshot: [ClipboardEntry])? = state.withLock { s in
            guard let existingIndex = s.entries.firstIndex(where: { $0.content.contentSignature == signature }) else {
                return nil
            }
            let existing = s.entries.remove(at: existingIndex)
            let bumped = ClipboardEntry(
                id: existing.id,
                content: existing.content,
                plainTextSearchable: existing.plainTextSearchable,
                sourceAppName: sourceAppName ?? existing.sourceAppName,
                sourceBundleID: sourceBundleID ?? existing.sourceBundleID,
                copiedAt: copiedAt,
                isPinned: existing.isPinned,
                characterCount: existing.characterCount
            )
            s.entries.insert(bumped, at: 0)
            s.entries.sort { $0.copiedAt > $1.copiedAt }
            return (bumped, s.entries)
        }

        if let deduplicated {
            persist(deduplicated.snapshot)
            return deduplicated.entry
        }

        let entryID = UUID()
        let fileName = "\(entryID.uuidString).png"
        let fileURL = imagesDirectoryURL.appendingPathComponent(fileName, isDirectory: false)

        do {
            try FileManager.default.createDirectory(at: imagesDirectoryURL, withIntermediateDirectories: true)
            try normalized.pngData.write(to: fileURL, options: .atomic)
        } catch {
            return nil
        }

        let metadata = ClipboardImageMetadata(
            fileName: fileName,
            pixelWidth: normalized.width,
            pixelHeight: normalized.height,
            byteSize: normalized.pngData.count,
            sha256: sha256Hex
        )
        let searchable = "image 图片 \(normalized.width)x\(normalized.height)"
        let entry = ClipboardEntry(
            id: entryID,
            content: .image(metadata),
            plainTextSearchable: searchable,
            sourceAppName: sourceAppName,
            sourceBundleID: sourceBundleID,
            copiedAt: copiedAt,
            isPinned: false,
            characterCount: nil
        )
        return upsertEntry(entry)
    }

    /// Captures one or more copied file paths.
    @discardableResult
    public func addFilePaths(
        _ paths: [String],
        sourceAppName: String? = nil,
        sourceBundleID: String? = nil,
        pasteboardTypes: [String] = [],
        copiedAt: Date = Date()
    ) -> ClipboardEntry? {
        let shouldBlock = state.withLock {
            $0.privacyFilter.shouldIgnore(pasteboardTypes: pasteboardTypes, sourceBundleID: sourceBundleID)
        }
        guard !shouldBlock else { return nil }

        let cleaned = paths
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !cleaned.isEmpty else { return nil }

        let fileNames = cleaned.map { URL(fileURLWithPath: $0).lastPathComponent }
        let searchable = (fileNames + cleaned).joined(separator: " ")

        let entry = ClipboardEntry(
            content: .filePaths(cleaned),
            plainTextSearchable: searchable,
            sourceAppName: sourceAppName,
            sourceBundleID: sourceBundleID,
            copiedAt: copiedAt,
            isPinned: false,
            characterCount: cleaned.joined(separator: "\n").count
        )
        return upsertEntry(entry)
    }

    // MARK: - Querying & Mutations

    /// Filters entries by category and optional search query (matching searchable text and `sourceAppName`).
    public func filteredEntries(
        category: ClipboardFilterCategory = .all,
        query: String = ""
    ) -> [ClipboardEntry] {
        let snapshot = state.withLock { $0.entries }
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)

        let categoryFiltered = snapshot.filter { entry in
            switch category {
            case .all:
                return true
            case .text:
                return entry.content.isTextCategory
            case .image:
                return entry.content.isImage
            case .pinned:
                return entry.isPinned
            }
        }

        guard !trimmedQuery.isEmpty else {
            return categoryFiltered
        }

        let lowered = trimmedQuery.lowercased()
        return categoryFiltered.filter { entry in
            if entry.plainTextSearchable.lowercased().contains(lowered) {
                return true
            }
            if let appName = entry.sourceAppName, !appName.isEmpty {
                if appName.lowercased().contains(lowered) {
                    return true
                }
                if SearchMatcher.match(query: trimmedQuery, displayName: appName) != nil {
                    return true
                }
            }
            return false
        }
    }

    /// Toggles `isPinned` on the entry matching `id` and persists atomically.
    public func togglePin(id: UUID) {
        let snapshot: [ClipboardEntry]? = state.withLock { s in
            guard let idx = s.entries.firstIndex(where: { $0.id == id }) else { return nil }
            s.entries[idx].isPinned.toggle()
            return s.entries
        }
        if let snapshot {
            persist(snapshot)
        }
    }

    /// Deletes a single entry (including its PNG file on disk, if any).
    public func delete(id: UUID) {
        let result: (snapshot: [ClipboardEntry], removedFile: String?)? = state.withLock { s in
            guard let idx = s.entries.firstIndex(where: { $0.id == id }) else { return nil }
            let removed = s.entries.remove(at: idx)
            let fileName: String?
            if case .image(let meta) = removed.content {
                fileName = meta.fileName
            } else {
                fileName = nil
            }
            return (s.entries, fileName)
        }
        if let result {
            if let fileName = result.removedFile {
                removeImageFiles([fileName])
            }
            persist(result.snapshot)
        }
    }

    /// Removes all unpinned entries while preserving pinned items, and deletes evicted PNG files on disk.
    public func clearUnpinned() {
        let (snapshot, removedFiles) = state.withLock { s -> ([ClipboardEntry], [String]) in
            var evictedFiles: [String] = []
            s.entries.removeAll { entry in
                if entry.isPinned { return false }
                if case .image(let meta) = entry.content {
                    evictedFiles.append(meta.fileName)
                }
                return true
            }
            return (s.entries, evictedFiles)
        }
        removeImageFiles(removedFiles)
        persist(snapshot)
    }

    /// Removes every entry (including pinned ones) and deletes all stored PNG files.
    public func clearAll() {
        let (snapshot, removedFiles) = state.withLock { s -> ([ClipboardEntry], [String]) in
            let files: [String] = s.entries.compactMap { entry in
                if case .image(let meta) = entry.content {
                    return meta.fileName
                }
                return nil
            }
            s.entries.removeAll()
            return (s.entries, files)
        }
        removeImageFiles(removedFiles)
        persist(snapshot)
    }

    // MARK: - Private Storage & Image Helpers

    private func upsertEntry(_ newEntry: ClipboardEntry) -> ClipboardEntry {
        let signature = newEntry.content.contentSignature
        let (storedEntry, snapshot, evictedFiles) = state.withLock { s -> (ClipboardEntry, [ClipboardEntry], [String]) in
            var evicted: [String] = []
            let finalEntry: ClipboardEntry

            if let existingIndex = s.entries.firstIndex(where: { $0.content.contentSignature == signature }) {
                let existing = s.entries.remove(at: existingIndex)
                // If an image raced through and wrote a new file despite matching signature, remove the redundant new file.
                if case .image(let newMeta) = newEntry.content,
                   case .image(let oldMeta) = existing.content,
                   newMeta.fileName != oldMeta.fileName
                {
                    evicted.append(newMeta.fileName)
                }
                finalEntry = ClipboardEntry(
                    id: existing.id,
                    content: existing.content,
                    plainTextSearchable: existing.plainTextSearchable,
                    sourceAppName: newEntry.sourceAppName ?? existing.sourceAppName,
                    sourceBundleID: newEntry.sourceBundleID ?? existing.sourceBundleID,
                    copiedAt: newEntry.copiedAt,
                    isPinned: existing.isPinned,
                    characterCount: existing.characterCount
                )
            } else {
                finalEntry = newEntry
            }

            s.entries.insert(finalEntry, at: 0)
            s.entries.sort { $0.copiedAt > $1.copiedAt }
            evicted.append(contentsOf: Self.pruneUnpinned(in: &s.entries, maxItems: s.maxItems))
            return (finalEntry, s.entries, evicted)
        }

        removeImageFiles(evictedFiles)
        persist(snapshot)
        return storedEntry
    }

    /// Prunes oldest unpinned entries so total count stays within `maxItems` when possible.
    /// Pinned entries are NEVER evicted even if pinned count >= `maxItems`.
    private static func pruneUnpinned(in entries: inout [ClipboardEntry], maxItems: Int) -> [String] {
        guard entries.count > maxItems else { return [] }
        var evictedFiles: [String] = []

        var idx = entries.count - 1
        while entries.count > maxItems && idx >= 0 {
            if !entries[idx].isPinned {
                let removed = entries.remove(at: idx)
                if case .image(let meta) = removed.content {
                    evictedFiles.append(meta.fileName)
                }
            }
            idx -= 1
        }
        return evictedFiles
    }

    private struct NormalizedPNG {
        let pngData: Data
        let width: Int
        let height: Int
    }

    private func normalizeToPNG(_ rawData: Data) -> NormalizedPNG? {
        guard let source = CGImageSourceCreateWithData(rawData as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else {
            return nil
        }

        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else { return nil }

        // Preserve already-valid PNG bytes verbatim so SHA-256 matches original PNG input deterministically.
        if let uti = CGImageSourceGetType(source) as String?,
           uti == UTType.png.identifier
        {
            return NormalizedPNG(pngData: rawData, width: width, height: height)
        }

        let mutableData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            mutableData,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else {
            return nil
        }

        return NormalizedPNG(pngData: mutableData as Data, width: width, height: height)
    }

    private func removeImageFiles(_ fileNames: [String]) {
        guard !fileNames.isEmpty else { return }
        let fm = FileManager.default
        for name in fileNames {
            let url = imagesDirectoryURL.appendingPathComponent(name, isDirectory: false)
            try? fm.removeItem(at: url)
        }
    }

    private func persist(_ entries: [ClipboardEntry]) {
        do {
            try FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(PersistedHistory(entries: entries))
            try data.write(to: historyFileURL, options: .atomic)
        } catch {
            // Never crash on background persistence error.
        }
    }

    private static func loadHistory(from url: URL) -> [ClipboardEntry] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode(PersistedHistory.self, from: data) {
            return decoded.entries
        }
        return []
    }
}
