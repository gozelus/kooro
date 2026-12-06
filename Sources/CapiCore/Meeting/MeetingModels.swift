import Foundation

/// Speaker channel label for dual-stream meeting transcription.
public enum MeetingSpeaker: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
    case me = "[我]"
    case counterpart = "[对方]"

    /// Plain display label derived from the speaker channel without enclosing brackets.
    public var defaultLabel: String {
        switch self {
        case .me:
            return "我"
        case .counterpart:
            return "对方"
        }
    }
}

/// A single time-stamped utterance captured during a meeting.
public struct TranscriptSegment: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var speaker: MeetingSpeaker
    public var speakerLabel: String
    public var offsetSeconds: TimeInterval
    public var text: String

    private enum CodingKeys: String, CodingKey {
        case id
        case speaker
        case speakerLabel
        case offsetSeconds
        case text
    }

    public init(
        id: UUID = UUID(),
        speaker: MeetingSpeaker,
        offsetSeconds: TimeInterval,
        text: String,
        speakerLabel: String? = nil
    ) {
        self.id = id
        self.speaker = speaker
        self.speakerLabel = Self.normalizeSpeakerLabel(speakerLabel, fallback: speaker)
        self.offsetSeconds = max(0, offsetSeconds)
        self.text = text
    }

    public init(
        id: UUID = UUID(),
        speaker: MeetingSpeaker,
        speakerLabel: String,
        offsetSeconds: TimeInterval,
        text: String
    ) {
        self.init(
            id: id,
            speaker: speaker,
            offsetSeconds: offsetSeconds,
            text: text,
            speakerLabel: Optional(speakerLabel)
        )
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(UUID.self, forKey: .id)
        let speaker = try container.decode(MeetingSpeaker.self, forKey: .speaker)
        let rawLabel = try container.decodeIfPresent(String.self, forKey: .speakerLabel)
        let offsetSeconds = try container.decode(TimeInterval.self, forKey: .offsetSeconds)
        let text = try container.decode(String.self, forKey: .text)
        self.init(
            id: id,
            speaker: speaker,
            offsetSeconds: offsetSeconds,
            text: text,
            speakerLabel: rawLabel
        )
    }

    /// Clean, non-empty speaker label without enclosing brackets.
    public var resolvedSpeakerLabel: String {
        Self.normalizeSpeakerLabel(speakerLabel, fallback: speaker)
    }

    /// Formats `offsetSeconds` as `MM:SS` (or `H:MM:SS` when >= 1 hour).
    public var formattedTimestamp: String {
        let totalSeconds = Int(max(0, offsetSeconds).rounded(.down))
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }

    /// Renders this segment as a single Markdown bullet line suitable for `transcript.md`.
    public var markdownLine: String {
        let cleaned = text
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return "- **[\(formattedTimestamp)] [\(resolvedSpeakerLabel)]**: \(cleaned)"
    }

    private static func normalizeSpeakerLabel(_ raw: String?, fallback: MeetingSpeaker) -> String {
        guard var trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return fallback.defaultLabel
        }
        if trimmed.hasPrefix("["), trimmed.hasSuffix("]"), trimmed.count >= 2 {
            trimmed = String(trimmed.dropFirst().dropLast())
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmed.isEmpty ? fallback.defaultLabel : trimmed
    }
}

/// Persisted metadata for a recorded meeting (`~/.capi/memory/meetings/<id>/metadata.json`).
public struct MeetingRecord: Identifiable, Codable, Equatable, Sendable {
    public static let defaultAudioRetentionInterval: TimeInterval = 7 * 24 * 60 * 60
    public static let defaultTranscriptRetentionInterval: TimeInterval = 90 * 24 * 60 * 60

    public let id: String
    public var title: String
    public var startedAt: Date
    public var durationSeconds: TimeInterval
    public var hasAudioFile: Bool
    public var isPinned: Bool
    public var audioExpiresAt: Date
    public var transcriptExpiresAt: Date
    public var summaryPreview: String
    public var extractedTodoCount: Int

    public init(
        id: String,
        title: String,
        startedAt: Date,
        durationSeconds: TimeInterval = 0,
        hasAudioFile: Bool = false,
        isPinned: Bool = false,
        audioExpiresAt: Date? = nil,
        transcriptExpiresAt: Date? = nil,
        summaryPreview: String = "",
        extractedTodoCount: Int = 0
    ) {
        self.id = id
        self.title = title
        self.startedAt = startedAt
        self.durationSeconds = max(0, durationSeconds)
        self.hasAudioFile = hasAudioFile
        self.isPinned = isPinned
        self.audioExpiresAt = audioExpiresAt ?? startedAt.addingTimeInterval(Self.defaultAudioRetentionInterval)
        self.transcriptExpiresAt = transcriptExpiresAt ?? startedAt.addingTimeInterval(Self.defaultTranscriptRetentionInterval)
        self.summaryPreview = summaryPreview
        self.extractedTodoCount = max(0, extractedTodoCount)
    }

    /// Generates a filesystem-safe meeting ID in the form `yyyy-MM-dd-HHmm-<slug>`.
    public static func makeID(
        title: String,
        startedAt: Date = Date(),
        timeZone: TimeZone = .current
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd-HHmm"

        let prefix = formatter.string(from: startedAt)
        let slug = slugify(title)
        return "\(prefix)-\(slug)"
    }

    private static func slugify(_ rawTitle: String) -> String {
        let lowered = rawTitle
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        var scalars: [UnicodeScalar] = []
        var lastWasHyphen = false
        for scalar in lowered.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) && scalar.isASCII {
                scalars.append(scalar)
                lastWasHyphen = false
            } else if !lastWasHyphen && !scalars.isEmpty {
                scalars.append("-")
                lastWasHyphen = true
            }
        }

        let asciiSlug = String(String.UnicodeScalarView(scalars))
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        if !asciiSlug.isEmpty {
            return String(asciiSlug.prefix(32))
        }
        return "meeting"
    }
}

/// On-disk directory layout for a single meeting session under `~/.kooro/memory/meetings/<id>/`.
public struct MeetingDirectoryLayout: Equatable, Sendable {
    public let directoryURL: URL
    public let audioFileURL: URL
    public let transcriptFileURL: URL
    public let metadataFileURL: URL
    public let summaryFileURL: URL

    public static var defaultMeetingsRootDirectory: URL {
        KooroStoragePaths.homeDotDirectory
            .appendingPathComponent("memory", isDirectory: true)
            .appendingPathComponent("meetings", isDirectory: true)
    }

    public init(baseDirectory: URL = MeetingDirectoryLayout.defaultMeetingsRootDirectory, meetingID: String) {
        let dir = baseDirectory.appendingPathComponent(meetingID, isDirectory: true)
        self.directoryURL = dir
        self.audioFileURL = dir.appendingPathComponent("recording.m4a", isDirectory: false)
        self.transcriptFileURL = dir.appendingPathComponent("transcript.md", isDirectory: false)
        self.metadataFileURL = dir.appendingPathComponent("metadata.json", isDirectory: false)
        self.summaryFileURL = dir.appendingPathComponent("summary.md", isDirectory: false)
    }
}

/// Category of a durable memory note distilled from a meeting transcript.
/// Decoupled from `MemoryBackend` so higher-level assimilators can route notes cleanly.
public enum MeetingMemoryKind: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
    case guardrail
    case fact
    case episode

    /// Parses LLM-produced kind labels with case-insensitive matching and safe `.fact` fallback.
    public init(parsing rawValue: String) {
        let normalized = rawValue
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        switch normalized {
        case "guardrail", "guardrails", "红线", "约束", "禁忌":
            self = .guardrail
        case "episode", "event", "经历", "事件":
            self = .episode
        default:
            self = .fact
        }
    }
}

/// A structured memory note distilled from a meeting (stable conclusions, terminology,
/// architecture decisions, team conventions, preferences, or guardrails).
public struct MeetingMemoryNote: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var kind: MeetingMemoryKind
    public var title: String
    public var content: String
    public var tags: [String]

    public init(
        id: String = UUID().uuidString,
        kind: MeetingMemoryKind,
        title: String,
        content: String,
        tags: [String] = []
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.content = content
        self.tags = tags
    }
}

/// Structured result parsed from a post-meeting LLM summarization response.
public struct MeetingSummaryResult: Codable, Equatable, Sendable {
    public var summaryMarkdown: String
    public var todos: [TodoItem]
    public var memoryNotes: [MeetingMemoryNote]

    public init(
        summaryMarkdown: String,
        todos: [TodoItem] = [],
        memoryNotes: [MeetingMemoryNote] = []
    ) {
        self.summaryMarkdown = summaryMarkdown
        self.todos = todos
        self.memoryNotes = memoryNotes
    }
}

/// Deterministic serializer for `transcript.md` YAML frontmatter and dual-speaker segment body.
public enum MeetingTranscriptSerializer {
    /// Renders the YAML frontmatter and document heading for `transcript.md`.
    public static func renderHeader(for record: MeetingRecord) -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]

        let escapedTitle = record.title
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")

        let lines: [String] = [
            "---",
            "id: \(record.id)",
            "title: \"\(escapedTitle)\"",
            "started_at: \(iso.string(from: record.startedAt))",
            "audio_expires_at: \(iso.string(from: record.audioExpiresAt))",
            "transcript_expires_at: \(iso.string(from: record.transcriptExpiresAt))",
            "expires_at: \(iso.string(from: record.transcriptExpiresAt))",
            "pinned: \(record.isPinned ? "true" : "false")",
            "---",
            "",
            "# \(record.title)",
            ""
        ]
        return lines.joined(separator: "\n") + "\n"
    }

    /// Renders a complete `transcript.md` file including YAML frontmatter and all segments sorted by offset.
    public static func renderMarkdown(
        record: MeetingRecord,
        segments: [TranscriptSegment]
    ) -> String {
        let header = renderHeader(for: record)
        let sorted = segments.sorted { $0.offsetSeconds < $1.offsetSeconds }
        guard !sorted.isEmpty else { return header }
        let body = sorted.map(\.markdownLine).joined(separator: "\n")
        return header + body + "\n"
    }
}
