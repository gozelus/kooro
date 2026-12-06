import Foundation

/// Open-source pluggable search/index backend protocol for Capi's file-first memory vault.
/// Built-in default is `SQLiteFTSIndex`; external tools (such as `qmd`) can plug in by conforming here.
public protocol MemoryBackend: Sendable {
    func indexDocument(_ document: MemoryDocument) throws
    func removeDocument(id: String) throws
    func search(query: String, limit: Int) throws -> [MemorySearchHit]
}

public extension MemoryBackend {
    func search(query: String) throws -> [MemorySearchHit] {
        try search(query: query, limit: 10)
    }
}

/// Optional open-source memory backend adapter invoking the external `qmd` CLI (`qmd search`)
/// when the `qmd` binary is installed on the host machine.
public final class QMDCliMemoryAdapter: MemoryBackend, Sendable {
    public let binaryURL: URL?
    public let vaultRootURL: URL?
    public let timeoutSeconds: TimeInterval

    public var isAvailable: Bool {
        binaryURL != nil
    }

    public init(
        binaryURL: URL? = QMDCliMemoryAdapter.discoverBinary(),
        vaultRootURL: URL? = nil,
        timeoutSeconds: TimeInterval = 5.0
    ) {
        self.binaryURL = binaryURL
        self.vaultRootURL = vaultRootURL
        self.timeoutSeconds = max(0.5, timeoutSeconds)
    }

    /// Searches standard macOS GUI binary paths plus `$PATH` for the `qmd` executable.
    public static func discoverBinary(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL? {
        let home = homeDirectory.path
        var candidates: [String] = [
            "\(home)/.local/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "\(home)/.bun/bin",
            "/usr/bin"
        ]
        if let pathEnv = environment["PATH"] {
            for component in pathEnv.split(separator: ":").map(String.init) where !component.isEmpty {
                if !candidates.contains(component) {
                    candidates.append(component)
                }
            }
        }

        let fm = FileManager.default
        for dir in candidates {
            let fullPath = (dir as NSString).appendingPathComponent("qmd")
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: fullPath, isDirectory: &isDir),
               !isDir.boolValue,
               fm.isExecutableFile(atPath: fullPath) {
                return URL(fileURLWithPath: fullPath)
            }
        }
        return nil
    }

    public func indexDocument(_ document: MemoryDocument) throws {
        // `qmd` indexes Markdown files directly on disk; explicit document indexing is a no-op here.
        _ = document
    }

    public func removeDocument(id: String) throws {
        // `qmd` tracks files on disk; explicit removal is a no-op here.
        _ = id
    }

    public func search(query: String, limit: Int) throws -> [MemorySearchHit] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, limit > 0, let binaryURL else {
            return []
        }

        let process = Process()
        process.executableURL = binaryURL
        process.arguments = ["search", trimmed, "-n", String(limit), "--json"]
        if let vaultRootURL {
            process.currentDirectoryURL = vaultRootURL
        }

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        do {
            try process.run()
        } catch {
            return []
        }

        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.02)
        }
        if process.isRunning {
            process.terminate()
            return []
        }

        let data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        guard process.terminationStatus == 0, !data.isEmpty else {
            return []
        }

        return Self.parseQMDOutput(data, limit: limit)
    }

    private struct QMDJSONHit: Decodable {
        let id: String?
        let path: String?
        let file: String?
        let title: String?
        let snippet: String?
        let excerpt: String?
        let score: Double?
    }

    static func parseQMDOutput(_ data: Data, limit: Int) -> [MemorySearchHit] {
        let decoder = JSONDecoder()
        if let rows = try? decoder.decode([QMDJSONHit].self, from: data) {
            return rows.prefix(limit).enumerated().map { idx, row in
                let pathString = row.path ?? row.file
                let fileURL = pathString.map { URL(fileURLWithPath: $0) }
                let docID = row.id ?? pathString ?? "qmd-\(idx)"
                let title = row.title ?? fileURL?.deletingPathExtension().lastPathComponent ?? docID
                let snippet = row.snippet ?? row.excerpt ?? ""
                return MemorySearchHit(
                    id: docID,
                    tier: inferTier(from: pathString),
                    title: title,
                    snippet: snippet,
                    score: row.score ?? max(0.1, Double(limit - idx)),
                    fileURL: fileURL
                )
            }
        }

        guard let text = String(data: data, encoding: .utf8) else {
            return []
        }

        var hits: [MemorySearchHit] = []
        for (idx, rawLine) in text.components(separatedBy: .newlines).enumerated() {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            hits.append(
                MemorySearchHit(
                    id: "qmd-line-\(idx)",
                    tier: .fact,
                    title: line,
                    snippet: line,
                    score: max(0.1, Double(limit - hits.count))
                )
            )
            if hits.count >= limit { break }
        }
        return hits
    }

    private static func inferTier(from path: String?) -> MemoryTier {
        guard let lower = path?.lowercased() else { return .fact }
        if lower.contains("guardrails") { return .guardrails }
        if lower.contains("episodes/") { return .episode }
        if lower.contains("transcript.md") { return .meetingTranscript }
        if lower.contains("summary.md") { return .meetingSummary }
        if lower.contains("todos") { return .todo }
        return .fact
    }
}
