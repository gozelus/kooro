import CapiCore
import CoreGraphics
import Foundation
import ImageIO
import os

/// Thread-safe, `ImageIO`-downsampled `CGImage` cache for Clipboard History row thumbnails (`72px`)
/// and right-pane previews (`1280px`), preventing synchronous full-resolution PNG decoding on the main thread.
final class ClipboardImageCache: Sendable {
    static let shared = ClipboardImageCache()

    private enum Tier {
        case thumbnail
        case preview

        var maxPixelSize: Int {
            switch self {
            case .thumbnail: return 72
            case .preview: return 1280
            }
        }

        var capacity: Int {
            switch self {
            case .thumbnail: return 256
            case .preview: return 36
            }
        }
    }

    private struct Storage {
        var thumbnails: [String: CGImage] = [:]
        var thumbnailOrder: [String] = []
        var previews: [String: CGImage] = [:]
        var previewOrder: [String] = []
        var prewarmTask: Task<Void, Never>?
        var prewarmGeneration: UInt64 = 0
    }

    private let state = OSAllocatedUnfairLock(initialState: Storage())

    private init() {}

    /// `O(1)` in-memory thumbnail lookup (`72px` max dimension); never touches disk.
    func cachedThumbnail(for meta: ClipboardImageMetadata) -> CGImage? {
        cachedImage(forKey: cacheKey(for: meta), tier: .thumbnail)
    }

    /// `O(1)` in-memory preview lookup (`1280px` max dimension); never touches disk.
    func cachedPreview(for meta: ClipboardImageMetadata) -> CGImage? {
        cachedImage(forKey: cacheKey(for: meta), tier: .preview)
    }

    /// Synchronous downsampled decode reserved exclusively for headless snapshot rendering (`isSnapshotMode`).
    func loadThumbnailSynchronously(for meta: ClipboardImageMetadata, store: ClipboardStore) -> CGImage? {
        loadSynchronously(for: meta, store: store, tier: .thumbnail)
    }

    /// Synchronous downsampled decode reserved exclusively for headless snapshot rendering (`isSnapshotMode`).
    func loadPreviewSynchronously(for meta: ClipboardImageMetadata, store: ClipboardStore) -> CGImage? {
        loadSynchronously(for: meta, store: store, tier: .preview)
    }

    /// Returns a cached thumbnail or decodes a `72px` thumbnail off the main thread via `ImageIO`.
    func loadThumbnail(for meta: ClipboardImageMetadata, store: ClipboardStore) async -> CGImage? {
        await loadAsync(for: meta, store: store, tier: .thumbnail)
    }

    /// Returns a cached preview or decodes a `1280px` preview off the main thread via `ImageIO`.
    func loadPreview(for meta: ClipboardImageMetadata, store: ClipboardStore) async -> CGImage? {
        await loadAsync(for: meta, store: store, tier: .preview)
    }

    /// Asynchronously pre-decodes thumbnails for the first `32` images and previews for the first `3` images.
    func prewarm(entries: [ClipboardEntry], store: ClipboardStore) {
        var imageMetas: [ClipboardImageMetadata] = []
        imageMetas.reserveCapacity(32)
        for entry in entries {
            if case .image(let meta) = entry.content {
                imageMetas.append(meta)
                if imageMetas.count >= 32 {
                    break
                }
            }
        }
        guard !imageMetas.isEmpty else { return }

        let thumbTargets = imageMetas
        let previewTargets = Array(imageMetas.prefix(3))

        state.withLock { s in
            s.prewarmTask?.cancel()
            s.prewarmGeneration &+= 1
            let generation = s.prewarmGeneration

            s.prewarmTask = Task.detached(priority: .utility) { [weak self] in
                guard let self else { return }
                for meta in previewTargets {
                    guard !Task.isCancelled else { return }
                    let key = self.cacheKey(for: meta)
                    if self.cachedImage(forKey: key, tier: .preview) == nil,
                       let image = Self.decodeDownsampledCGImage(
                           at: store.imageURL(for: meta),
                           maxPixelSize: Tier.preview.maxPixelSize
                       )
                    {
                        self.storeImage(image, forKey: key, tier: .preview)
                    }
                }
                for meta in thumbTargets {
                    guard !Task.isCancelled else { return }
                    let key = self.cacheKey(for: meta)
                    if self.cachedImage(forKey: key, tier: .thumbnail) == nil,
                       let image = Self.decodeDownsampledCGImage(
                           at: store.imageURL(for: meta),
                           maxPixelSize: Tier.thumbnail.maxPixelSize
                       )
                    {
                        self.storeImage(image, forKey: key, tier: .thumbnail)
                    }
                }
                self.state.withLock { inner in
                    if inner.prewarmGeneration == generation {
                        inner.prewarmTask = nil
                    }
                }
            }
        }
    }

    // MARK: - Shared Helpers

    private func cacheKey(for meta: ClipboardImageMetadata) -> String {
        meta.sha256.isEmpty ? meta.fileName : meta.sha256
    }

    private func cachedImage(forKey key: String, tier: Tier) -> CGImage? {
        state.withLock { s in
            switch tier {
            case .thumbnail:
                return s.thumbnails[key]
            case .preview:
                return s.previews[key]
            }
        }
    }

    private func loadSynchronously(
        for meta: ClipboardImageMetadata,
        store: ClipboardStore,
        tier: Tier
    ) -> CGImage? {
        let key = cacheKey(for: meta)
        if let hit = cachedImage(forKey: key, tier: tier) {
            return hit
        }
        let url = store.imageURL(for: meta)
        guard let decoded = Self.decodeDownsampledCGImage(at: url, maxPixelSize: tier.maxPixelSize) else {
            return nil
        }
        storeImage(decoded, forKey: key, tier: tier)
        return decoded
    }

    private func loadAsync(
        for meta: ClipboardImageMetadata,
        store: ClipboardStore,
        tier: Tier
    ) async -> CGImage? {
        let key = cacheKey(for: meta)
        if let hit = cachedImage(forKey: key, tier: tier) {
            return hit
        }
        let url = store.imageURL(for: meta)
        let maxPixelSize = tier.maxPixelSize
        let decoded = await Task.detached(priority: .userInitiated) {
            Self.decodeDownsampledCGImage(at: url, maxPixelSize: maxPixelSize)
        }.value
        guard let decoded else { return nil }
        storeImage(decoded, forKey: key, tier: tier)
        return decoded
    }

    private func storeImage(_ image: CGImage, forKey key: String, tier: Tier) {
        state.withLock { s in
            switch tier {
            case .thumbnail:
                Self.insert(
                    image,
                    forKey: key,
                    into: &s.thumbnails,
                    order: &s.thumbnailOrder,
                    maxCount: tier.capacity
                )
            case .preview:
                Self.insert(
                    image,
                    forKey: key,
                    into: &s.previews,
                    order: &s.previewOrder,
                    maxCount: tier.capacity
                )
            }
        }
    }

    private static func insert(
        _ image: CGImage,
        forKey key: String,
        into cache: inout [String: CGImage],
        order: inout [String],
        maxCount: Int
    ) {
        if cache[key] != nil, let existingIdx = order.firstIndex(of: key) {
            order.remove(at: existingIdx)
        }
        cache[key] = image
        order.append(key)
        while order.count > maxCount {
            let oldest = order.removeFirst()
            cache.removeValue(forKey: oldest)
        }
    }

    private static func decodeDownsampledCGImage(at url: URL, maxPixelSize: Int) -> CGImage? {
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
            return nil
        }
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary)
    }
}
