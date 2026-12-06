import Foundation
import SQLite3
import os

/// Errors thrown by `SQLiteFTSIndex`.
public enum SQLiteFTSError: Error, LocalizedError, Equatable, Sendable {
    case openFailed(message: String)
    case executionFailed(message: String)
    case prepareFailed(message: String)

    public var errorDescription: String? {
        switch self {
        case .openFailed(let message): return "SQLite open failed: \(message)"
        case .executionFailed(let message): return "SQLite execution failed: \(message)"
        case .prepareFailed(let message): return "SQLite prepare failed: \(message)"
        }
    }
}

/// Zero-dependency SQLite3 FTS5 full-text index (`unicode61`) with CJK unigram/bigram expansion
/// so both English tokens (`docker`, `orbstack`, `port 8080`) and Chinese queries (`数据库`, `排期`, `卡顿`)
/// execute with BM25 ranking in sub-2ms latency.
public final class SQLiteFTSIndex: MemoryBackend, @unchecked Sendable {
    private static let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private let lock = OSAllocatedUnfairLock()
    private var db: OpaquePointer?
    public let databaseURL: URL?

    /// Opens an FTS5 index at `databaseURL` (or an in-memory SQLite database when `databaseURL` is `nil`).
    public init(databaseURL: URL? = nil) throws {
        self.databaseURL = databaseURL

        if let databaseURL {
            let parent = databaseURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        }

        let path = databaseURL?.path ?? ":memory:"
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let openResult = sqlite3_open_v2(path, &handle, flags, nil)
        guard openResult == SQLITE_OK, let openedDB = handle else {
            let message = handle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "code \(openResult)"
            if let handle {
                sqlite3_close(handle)
            }
            throw SQLiteFTSError.openFailed(message: message)
        }

        self.db = openedDB
        do {
            try setupSchemaLocked(openedDB, isFileBacked: databaseURL != nil)
        } catch {
            sqlite3_close(openedDB)
            self.db = nil
            throw error
        }
    }

    deinit {
        if let db {
            sqlite3_close(db)
        }
    }

    public func indexDocument(_ document: MemoryDocument) throws {
        try lock.withLock {
            guard let db else {
                throw SQLiteFTSError.openFailed(message: "Database closed")
            }

            try executeSQL(db, "BEGIN IMMEDIATE TRANSACTION;")
            do {
                try deleteDocumentLocked(db, id: document.id)

                // 1. Insert metadata + original text
                let metaSQL = """
                INSERT INTO memories_meta (
                    doc_id, tier, title, body, file_path, pinned, created_at, expires_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?);
                """
                var metaStmt: OpaquePointer?
                guard sqlite3_prepare_v2(db, metaSQL, -1, &metaStmt, nil) == SQLITE_OK, let metaStmt else {
                    throw SQLiteFTSError.prepareFailed(message: lastErrorMessage(db))
                }
                defer { sqlite3_finalize(metaStmt) }

                bindText(metaStmt, index: 1, value: document.id)
                bindText(metaStmt, index: 2, value: document.tier.rawValue)
                bindText(metaStmt, index: 3, value: document.title)
                bindText(metaStmt, index: 4, value: document.body)
                if let filePath = document.fileURL?.path {
                    bindText(metaStmt, index: 5, value: filePath)
                } else {
                    sqlite3_bind_null(metaStmt, 5)
                }
                sqlite3_bind_int(metaStmt, 6, document.pinned ? 1 : 0)
                sqlite3_bind_double(metaStmt, 7, document.createdAt.timeIntervalSince1970)
                if let expiresAt = document.expiresAt {
                    sqlite3_bind_double(metaStmt, 8, expiresAt.timeIntervalSince1970)
                } else {
                    sqlite3_bind_null(metaStmt, 8)
                }

                guard sqlite3_step(metaStmt) == SQLITE_DONE else {
                    throw SQLiteFTSError.executionFailed(message: lastErrorMessage(db))
                }

                // 2. Insert CJK-expanded tokens into FTS5 virtual table
                let ftsSQL = """
                INSERT INTO memories_fts (doc_id, tier, title_tokens, body_tokens)
                VALUES (?, ?, ?, ?);
                """
                var ftsStmt: OpaquePointer?
                guard sqlite3_prepare_v2(db, ftsSQL, -1, &ftsStmt, nil) == SQLITE_OK, let ftsStmt else {
                    throw SQLiteFTSError.prepareFailed(message: lastErrorMessage(db))
                }
                defer { sqlite3_finalize(ftsStmt) }

                let titleExpanded = Self.expandForIndexing(document.title)
                let bodySource = document.tags.isEmpty
                    ? document.body
                    : document.body + "\n" + document.tags.joined(separator: " ")
                let bodyExpanded = Self.expandForIndexing(bodySource)

                bindText(ftsStmt, index: 1, value: document.id)
                bindText(ftsStmt, index: 2, value: document.tier.rawValue)
                bindText(ftsStmt, index: 3, value: titleExpanded)
                bindText(ftsStmt, index: 4, value: bodyExpanded)

                guard sqlite3_step(ftsStmt) == SQLITE_DONE else {
                    throw SQLiteFTSError.executionFailed(message: lastErrorMessage(db))
                }

                try executeSQL(db, "COMMIT;")
            } catch {
                try? executeSQL(db, "ROLLBACK;")
                throw error
            }
        }
    }

    public func removeDocument(id: String) throws {
        try lock.withLock {
            guard let db else {
                throw SQLiteFTSError.openFailed(message: "Database closed")
            }
            try executeSQL(db, "BEGIN IMMEDIATE TRANSACTION;")
            do {
                try deleteDocumentLocked(db, id: id)
                try executeSQL(db, "COMMIT;")
            } catch {
                try? executeSQL(db, "ROLLBACK;")
                throw error
            }
        }
    }

    public func search(query: String, limit: Int) throws -> [MemorySearchHit] {
        guard limit > 0 else { return [] }
        let clauses = Self.buildFTSQueryClauses(from: query)
        guard !clauses.isEmpty else { return [] }

        return try lock.withLock {
            guard let db else {
                throw SQLiteFTSError.openFailed(message: "Database closed")
            }

            // First try strict AND across all query terms for highest precision.
            let strictQuery = clauses.joined(separator: " AND ")
            let strictHits = try runFTSQueryLocked(
                db,
                ftsMatchExpression: strictQuery,
                rawQuery: query,
                limit: limit
            )
            if !strictHits.isEmpty || clauses.count <= 1 {
                return strictHits
            }

            // Fallback to OR across distinct query clauses so multi-keyword queries degrade gracefully.
            let relaxedQuery = clauses.joined(separator: " OR ")
            return try runFTSQueryLocked(
                db,
                ftsMatchExpression: relaxedQuery,
                rawQuery: query,
                limit: limit
            )
        }
    }

    /// Returns all document IDs currently stored in the index.
    public func indexedDocumentIDs() throws -> Set<String> {
        try lock.withLock {
            guard let db else {
                throw SQLiteFTSError.openFailed(message: "Database closed")
            }
            let sql = "SELECT doc_id FROM memories_meta;"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
                throw SQLiteFTSError.prepareFailed(message: lastErrorMessage(db))
            }
            defer { sqlite3_finalize(stmt) }

            var ids = Set<String>()
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let cStr = sqlite3_column_text(stmt, 0) {
                    ids.insert(String(cString: cStr))
                }
            }
            return ids
        }
    }

    /// Returns total indexed document count.
    public func documentCount() throws -> Int {
        try lock.withLock {
            guard let db else {
                throw SQLiteFTSError.openFailed(message: "Database closed")
            }
            let sql = "SELECT COUNT(*) FROM memories_meta;"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
                throw SQLiteFTSError.prepareFailed(message: lastErrorMessage(db))
            }
            defer { sqlite3_finalize(stmt) }
            if sqlite3_step(stmt) == SQLITE_ROW {
                return Int(sqlite3_column_int64(stmt, 0))
            }
            return 0
        }
    }

    /// Removes all indexed documents.
    public func clearAll() throws {
        try lock.withLock {
            guard let db else {
                throw SQLiteFTSError.openFailed(message: "Database closed")
            }
            try executeSQL(db, "BEGIN IMMEDIATE TRANSACTION;")
            do {
                try executeSQL(db, "DELETE FROM memories_fts;")
                try executeSQL(db, "DELETE FROM memories_meta;")
                try executeSQL(db, "COMMIT;")
            } catch {
                try? executeSQL(db, "ROLLBACK;")
                throw error
            }
        }
    }

    // MARK: - CJK Character & Bigram Expansion

    /// Expands mixed Latin/numeric and CJK text into space-separated tokens suitable for FTS5 `unicode61`.
    /// - Latin/numeric words remain intact (`docker`, `orbstack`, `port`, `8080`).
    /// - Contiguous CJK runs emit both unigrams (`数 据 库`) and overlapping bigrams (`数据 据库`).
    public static func expandForIndexing(_ text: String) -> String {
        guard !text.isEmpty else { return "" }

        var tokens: [String] = []
        var latinBuffer = ""
        var cjkBuffer: [Character] = []

        func flushLatin() {
            guard !latinBuffer.isEmpty else { return }
            tokens.append(latinBuffer.lowercased())
            latinBuffer.removeAll(keepingCapacity: true)
        }

        func flushCJK() {
            guard !cjkBuffer.isEmpty else { return }
            for ch in cjkBuffer {
                tokens.append(String(ch))
            }
            if cjkBuffer.count >= 2 {
                for i in 0..<(cjkBuffer.count - 1) {
                    tokens.append(String(cjkBuffer[i]) + String(cjkBuffer[i + 1]))
                }
            }
            cjkBuffer.removeAll(keepingCapacity: true)
        }

        for ch in text {
            if isCJKCharacter(ch) {
                flushLatin()
                cjkBuffer.append(ch)
            } else if ch.isLetter || ch.isNumber || ch == "_" {
                flushCJK()
                latinBuffer.append(ch)
            } else {
                flushLatin()
                flushCJK()
            }
        }
        flushLatin()
        flushCJK()

        return tokens.joined(separator: " ")
    }

    /// Builds sanitized FTS5 MATCH clauses from a raw user query supporting both English and CJK queries.
    public static func buildFTSQueryClauses(from query: String) -> [String] {
        guard !query.isEmpty else { return [] }

        var clauses: [String] = []
        var latinBuffer = ""
        var cjkBuffer: [Character] = []

        func flushLatin() {
            guard !latinBuffer.isEmpty else { return }
            let token = sanitizeFTSToken(latinBuffer.lowercased())
            if !token.isEmpty {
                if token.count >= 2 {
                    clauses.append("\"\(token)\"*")
                } else {
                    clauses.append("\"\(token)\"")
                }
            }
            latinBuffer.removeAll(keepingCapacity: true)
        }

        func flushCJK() {
            guard !cjkBuffer.isEmpty else { return }
            if cjkBuffer.count == 1 {
                clauses.append("\"\(cjkBuffer[0])\"")
            } else {
                var bigrams: [String] = []
                for i in 0..<(cjkBuffer.count - 1) {
                    let bigram = String(cjkBuffer[i]) + String(cjkBuffer[i + 1])
                    bigrams.append("\"\(bigram)\"")
                }
                if bigrams.count == 1 {
                    clauses.append(bigrams[0])
                } else {
                    clauses.append("(\(bigrams.joined(separator: " AND ")))")
                }
            }
            cjkBuffer.removeAll(keepingCapacity: true)
        }

        for ch in query {
            if isCJKCharacter(ch) {
                flushLatin()
                cjkBuffer.append(ch)
            } else if ch.isLetter || ch.isNumber || ch == "_" {
                flushCJK()
                latinBuffer.append(ch)
            } else {
                flushLatin()
                flushCJK()
            }
        }
        flushLatin()
        flushCJK()

        return clauses
    }

    static func isCJKCharacter(_ ch: Character) -> Bool {
        for scalar in ch.unicodeScalars {
            let v = scalar.value
            if (0x4E00...0x9FFF).contains(v)       // CJK Unified Ideographs
                || (0x3400...0x4DBF).contains(v)   // CJK Extension A
                || (0xF900...0xFAFF).contains(v)   // CJK Compatibility Ideographs
                || (0x20000...0x2A6DF).contains(v) // CJK Extension B
                || (0x3040...0x309F).contains(v)   // Hiragana
                || (0x30A0...0x30FF).contains(v)   // Katakana
                || (0xAC00...0xD7AF).contains(v)   // Hangul Syllables
            {
                return true
            }
        }
        return false
    }

    private static func sanitizeFTSToken(_ token: String) -> String {
        token.replacingOccurrences(of: "\"", with: "")
    }

    // MARK: - Private SQLite Helpers

    private func setupSchemaLocked(_ db: OpaquePointer, isFileBacked: Bool) throws {
        if isFileBacked {
            try executeSQL(db, "PRAGMA journal_mode = WAL;")
            try executeSQL(db, "PRAGMA synchronous = NORMAL;")
        }

        let createMetaSQL = """
        CREATE TABLE IF NOT EXISTS memories_meta (
            doc_id TEXT PRIMARY KEY,
            tier TEXT NOT NULL,
            title TEXT NOT NULL,
            body TEXT NOT NULL,
            file_path TEXT,
            pinned INTEGER NOT NULL DEFAULT 0,
            created_at REAL NOT NULL,
            expires_at REAL
        );
        """
        try executeSQL(db, createMetaSQL)

        let createFTSSQL = """
        CREATE VIRTUAL TABLE IF NOT EXISTS memories_fts USING fts5(
            doc_id UNINDEXED,
            tier UNINDEXED,
            title_tokens,
            body_tokens,
            tokenize = 'unicode61 remove_diacritics 2'
        );
        """
        try executeSQL(db, createFTSSQL)
    }

    private func deleteDocumentLocked(_ db: OpaquePointer, id: String) throws {
        for sql in [
            "DELETE FROM memories_fts WHERE doc_id = ?;",
            "DELETE FROM memories_meta WHERE doc_id = ?;"
        ] {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
                throw SQLiteFTSError.prepareFailed(message: lastErrorMessage(db))
            }
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, index: 1, value: id)
            guard sqlite3_step(stmt) == SQLITE_DONE else {
                throw SQLiteFTSError.executionFailed(message: lastErrorMessage(db))
            }
        }
    }

    private func runFTSQueryLocked(
        _ db: OpaquePointer,
        ftsMatchExpression: String,
        rawQuery: String,
        limit: Int
    ) throws -> [MemorySearchHit] {
        // Note: SQLite FTS5 bm25() returns negative scores where more negative = better match.
        // We weight title_tokens 3.0x higher than body_tokens and negate bm25() so higher score = better match.
        let sql = """
        SELECT
            m.doc_id,
            m.tier,
            m.title,
            m.body,
            m.file_path,
            m.pinned,
            m.created_at,
            -bm25(memories_fts, 0.0, 0.0, 3.0, 1.0) AS relevance
        FROM memories_fts
        INNER JOIN memories_meta m ON m.doc_id = memories_fts.doc_id
        WHERE memories_fts MATCH ?
        ORDER BY bm25(memories_fts, 0.0, 0.0, 3.0, 1.0) ASC, m.created_at DESC
        LIMIT ?;
        """

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw SQLiteFTSError.prepareFailed(message: lastErrorMessage(db))
        }
        defer { sqlite3_finalize(stmt) }

        bindText(stmt, index: 1, value: ftsMatchExpression)
        sqlite3_bind_int(stmt, 2, Int32(limit))

        var hits: [MemorySearchHit] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let docID = columnText(stmt, index: 0) ?? ""
            let tierRaw = columnText(stmt, index: 1) ?? MemoryTier.fact.rawValue
            let tier = MemoryTier(rawValue: tierRaw) ?? .fact
            let title = columnText(stmt, index: 2) ?? ""
            let body = columnText(stmt, index: 3) ?? ""
            let filePath = columnText(stmt, index: 4)
            let pinned = sqlite3_column_int(stmt, 5) != 0
            let createdAt = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 6))
            let relevance = sqlite3_column_double(stmt, 7)

            let snippet = Self.makeSnippet(body: body, query: rawQuery, maxLength: 160)
            hits.append(
                MemorySearchHit(
                    id: docID,
                    tier: tier,
                    title: title,
                    snippet: snippet,
                    score: max(0.0001, relevance),
                    fileURL: filePath.map { URL(fileURLWithPath: $0) },
                    pinned: pinned,
                    createdAt: createdAt
                )
            )
        }
        return hits
    }

    private static func makeSnippet(body: String, query: String, maxLength: Int) -> String {
        let condensed = body
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !condensed.isEmpty else { return "" }
        guard condensed.count > maxLength else { return condensed }

        let searchTerms = query
            .components(separatedBy: CharacterSet.whitespacesAndNewlines)
            .filter { !$0.isEmpty }

        for term in searchTerms {
            if let range = condensed.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) {
                let matchOffset = condensed.distance(from: condensed.startIndex, to: range.lowerBound)
                let windowStartOffset = max(0, matchOffset - maxLength / 3)
                let startIdx = condensed.index(condensed.startIndex, offsetBy: windowStartOffset)
                let endOffset = min(condensed.count, windowStartOffset + maxLength)
                let endIdx = condensed.index(condensed.startIndex, offsetBy: endOffset)

                let prefix = windowStartOffset > 0 ? "…" : ""
                let suffix = endOffset < condensed.count ? "…" : ""
                return prefix + String(condensed[startIdx..<endIdx]) + suffix
            }
        }

        let endIdx = condensed.index(condensed.startIndex, offsetBy: maxLength)
        return String(condensed[..<endIdx]) + "…"
    }

    private func executeSQL(_ db: OpaquePointer, _ sql: String) throws {
        var errPtr: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errPtr)
        if rc != SQLITE_OK {
            let msg = errPtr.map { String(cString: $0) } ?? lastErrorMessage(db)
            if let errPtr {
                sqlite3_free(errPtr)
            }
            throw SQLiteFTSError.executionFailed(message: msg)
        }
    }

    private func bindText(_ stmt: OpaquePointer, index: Int32, value: String) {
        value.withCString { cStr in
            _ = sqlite3_bind_text(stmt, index, cStr, -1, Self.sqliteTransient)
        }
    }

    private func columnText(_ stmt: OpaquePointer, index: Int32) -> String? {
        guard let cStr = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: cStr)
    }

    private func lastErrorMessage(_ db: OpaquePointer) -> String {
        String(cString: sqlite3_errmsg(db))
    }
}
