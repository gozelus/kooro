import Foundation
import os

/// Persisted usage record for a single launcher item.
public struct FrecencyRecord: Codable, Equatable, Sendable {
    public var count: Int
    public var lastUsedAt: Date
    /// Exponentially decayed usage weight evaluated at `lastUsedAt`.
    public var decayedWeight: Double

    public init(count: Int, lastUsedAt: Date, decayedWeight: Double) {
        self.count = count
        self.lastUsedAt = lastUsedAt
        self.decayedWeight = decayedWeight
    }
}

/// Thread-safe, JSON-persisted frequency + recency (Frecency) store using exact half-life decay.
public final class FrecencyStore: Sendable {
    private struct Storage: Codable {
        var records: [String: FrecencyRecord]
    }

    public let fileURL: URL
    public let halfLifeSeconds: TimeInterval

    private let state: OSAllocatedUnfairLock<[String: FrecencyRecord]>

    /// Default persistence location: `~/Library/Application Support/Kooro/frecency.json`.
    public static var defaultFileURL: URL {
        KooroStoragePaths.appSupportDirectory
            .appendingPathComponent("frecency.json", isDirectory: false)
    }

    /// Initializes the store from `fileURL`, loading any previously persisted records.
    public init(
        fileURL: URL = FrecencyStore.defaultFileURL,
        halfLifeDays: Double = 7.0
    ) {
        self.fileURL = fileURL
        self.halfLifeSeconds = max(60.0, halfLifeDays * 86_400.0)
        let loaded = Self.loadRecords(from: fileURL)
        self.state = OSAllocatedUnfairLock(initialState: loaded)
    }

    /// Records a single launch/selection event for `itemID` at `date` and persists atomically.
    public func recordUsage(for itemID: String, at date: Date = Date()) {
        let snapshot: [String: FrecencyRecord] = state.withLock { records in
            if var existing = records[itemID] {
                let delta = date.timeIntervalSince(existing.lastUsedAt)
                if delta >= 0 {
                    let decay = pow(0.5, delta / halfLifeSeconds)
                    existing.decayedWeight = existing.decayedWeight * decay + 1.0
                    existing.lastUsedAt = date
                } else {
                    // Historical timestamp earlier than lastUsedAt (useful in tests / imports)
                    let decay = pow(0.5, (-delta) / halfLifeSeconds)
                    existing.decayedWeight += decay
                }
                existing.count += 1
                records[itemID] = existing
            } else {
                records[itemID] = FrecencyRecord(
                    count: 1,
                    lastUsedAt: date,
                    decayedWeight: 1.0
                )
            }
            return records
        }
        persist(snapshot)
    }

    /// Returns the half-life decayed frecency score for `itemID` evaluated at `now`.
    public func score(for itemID: String, at now: Date = Date()) -> Double {
        state.withLock { records in
            guard let record = records[itemID] else { return 0.0 }
            return evaluate(record, at: now)
        }
    }

    /// Returns a bounded search tie-breaking boost (0 ..< `maxBoost`) derived from the decayed frecency score.
    public func searchBoost(for itemID: String, at now: Date = Date(), maxBoost: Double = 80.0) -> Double {
        let raw = score(for: itemID, at: now)
        guard raw > 0 else { return 0.0 }
        // Smoothly saturating boost: log2(1 + raw) scaled so frequent apps break ties without overpowering exact matches.
        return min(maxBoost, log2(1.0 + raw) * 18.0)
    }

    /// Returns decayed scores for all tracked items at `now`.
    public func allScores(at now: Date = Date()) -> [String: Double] {
        state.withLock { records in
            var result: [String: Double] = [:]
            result.reserveCapacity(records.count)
            for (id, record) in records {
                result[id] = evaluate(record, at: now)
            }
            return result
        }
    }

    /// Returns the raw persisted record for `itemID`, if any.
    public func record(for itemID: String) -> FrecencyRecord? {
        state.withLock { $0[itemID] }
    }

    /// Returns the top `limit` item IDs ordered by descending decayed frecency score at `now`.
    public func topItemIDs(limit: Int, at now: Date = Date()) -> [String] {
        guard limit > 0 else { return [] }
        let scored = allScores(at: now)
            .filter { $0.value > 0 }
            .sorted { lhs, rhs in
                if lhs.value != rhs.value {
                    return lhs.value > rhs.value
                }
                return lhs.key < rhs.key
            }
        return Array(scored.prefix(limit).map(\.key))
    }

    /// Removes a single item's frecency record.
    public func remove(itemID: String) {
        let snapshot: [String: FrecencyRecord] = state.withLock { records in
            records.removeValue(forKey: itemID)
            return records
        }
        persist(snapshot)
    }

    /// Clears all frecency records and persists the empty state.
    public func reset() {
        let snapshot: [String: FrecencyRecord] = state.withLock { records in
            records.removeAll()
            return records
        }
        persist(snapshot)
    }

    // MARK: - Private Helpers

    private func evaluate(_ record: FrecencyRecord, at now: Date) -> Double {
        let elapsed = max(0.0, now.timeIntervalSince(record.lastUsedAt))
        let decay = pow(0.5, elapsed / halfLifeSeconds)
        return record.decayedWeight * decay
    }

    private func persist(_ records: [String: FrecencyRecord]) {
        do {
            let directory = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(Storage(records: records))
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Persistence failure should never crash search or launch execution.
        }
    }

    private static func loadRecords(from url: URL) -> [String: FrecencyRecord] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode(Storage.self, from: data) {
            return decoded.records
        }
        return [:]
    }
}
