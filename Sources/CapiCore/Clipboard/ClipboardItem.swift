import Foundation

/// Parsed hex or RGB/RGBA color value with normalized `#RRGGBB` string and 0...1 channel components.
public struct ParsedColor: Equatable, Hashable, Sendable, Codable {
    public let originalString: String
    /// Normalized uppercase `#RRGGBB` hex string.
    public let hex: String
    public let r: Double
    public let g: Double
    public let b: Double
    public let a: Double

    public var red: Double { r }
    public var green: Double { g }
    public var blue: Double { b }
    public var alpha: Double { a }

    public var hexWithAlpha: String {
        let alphaByte = Int((min(max(a, 0.0), 1.0) * 255.0).rounded())
        if alphaByte < 255 {
            return String(format: "%@%02X", hex, alphaByte)
        }
        return hex
    }

    public init(
        originalString: String,
        hex: String,
        r: Double,
        g: Double,
        b: Double,
        a: Double = 1.0
    ) {
        self.originalString = originalString
        self.hex = hex
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    /// Parses `#RGB`, `#RRGGBB`, `#RRGGBBAA`, `rgb(r, g, b)`, or `rgba(r, g, b, a)`.
    public static func parse(_ raw: String) -> ParsedColor? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 48 else { return nil }

        if trimmed.hasPrefix("#") {
            return parseHex(trimmed)
        }

        let lowered = trimmed.lowercased()
        if lowered.hasPrefix("rgb(") || lowered.hasPrefix("rgba(") {
            return parseRGBFunction(original: trimmed, lowered: lowered)
        }

        return nil
    }

    private static func parseHex(_ trimmed: String) -> ParsedColor? {
        let digits = String(trimmed.dropFirst())
        guard digits.allSatisfy({ $0.isHexDigit }) else { return nil }

        let rByte: UInt8
        let gByte: UInt8
        let bByte: UInt8
        let aByte: UInt8

        switch digits.count {
        case 3:
            let chars = Array(digits)
            guard let r = UInt8("\(chars[0])\(chars[0])", radix: 16),
                  let g = UInt8("\(chars[1])\(chars[1])", radix: 16),
                  let b = UInt8("\(chars[2])\(chars[2])", radix: 16)
            else { return nil }
            rByte = r; gByte = g; bByte = b; aByte = 255
        case 6:
            guard let value = UInt32(digits, radix: 16) else { return nil }
            rByte = UInt8((value >> 16) & 0xFF)
            gByte = UInt8((value >> 8) & 0xFF)
            bByte = UInt8(value & 0xFF)
            aByte = 255
        case 8:
            guard let value = UInt32(digits, radix: 16) else { return nil }
            rByte = UInt8((value >> 24) & 0xFF)
            gByte = UInt8((value >> 16) & 0xFF)
            bByte = UInt8((value >> 8) & 0xFF)
            aByte = UInt8(value & 0xFF)
        default:
            return nil
        }

        let normalized = String(format: "#%02X%02X%02X", rByte, gByte, bByte)
        return ParsedColor(
            originalString: trimmed,
            hex: normalized,
            r: Double(rByte) / 255.0,
            g: Double(gByte) / 255.0,
            b: Double(bByte) / 255.0,
            a: Double(aByte) / 255.0
        )
    }

    private static func parseRGBFunction(original: String, lowered: String) -> ParsedColor? {
        guard lowered.hasSuffix(")"), let openParen = lowered.firstIndex(of: "(") else {
            return nil
        }
        let isRGBA = lowered.hasPrefix("rgba(")
        let inner = lowered[lowered.index(after: openParen)..<lowered.index(before: lowered.endIndex)]
        let parts = inner.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }

        if isRGBA {
            guard parts.count == 4 else { return nil }
        } else {
            guard parts.count == 3 else { return nil }
        }

        guard let rInt = Int(parts[0]), (0...255).contains(rInt),
              let gInt = Int(parts[1]), (0...255).contains(gInt),
              let bInt = Int(parts[2]), (0...255).contains(bInt)
        else {
            return nil
        }

        var alphaValue = 1.0
        if parts.count == 4 {
            let alphaStr = parts[3]
            if alphaStr.hasSuffix("%"), let pct = Double(alphaStr.dropLast()), pct >= 0, pct <= 100 {
                alphaValue = pct / 100.0
            } else if let aDouble = Double(alphaStr), aDouble >= 0, aDouble <= 1 {
                alphaValue = aDouble
            } else {
                return nil
            }
        }

        let normalized = String(format: "#%02X%02X%02X", rInt, gInt, bInt)
        return ParsedColor(
            originalString: original,
            hex: normalized,
            r: Double(rInt) / 255.0,
            g: Double(gInt) / 255.0,
            b: Double(bInt) / 255.0,
            a: alphaValue
        )
    }
}

/// On-disk metadata for a PNG image captured into Clipboard History.
public struct ClipboardImageMetadata: Equatable, Hashable, Sendable, Codable {
    public let fileName: String
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let byteSize: Int
    public let sha256: String

    public init(
        fileName: String,
        pixelWidth: Int,
        pixelHeight: Int,
        byteSize: Int,
        sha256: String
    ) {
        self.fileName = fileName
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.byteSize = byteSize
        self.sha256 = sha256
    }
}

/// Typed payload stored inside a `ClipboardEntry`.
public enum ClipboardContent: Equatable, Hashable, Sendable, Codable {
    case text(String)
    case url(String)
    case color(ParsedColor)
    case image(ClipboardImageMetadata)
    case filePaths([String])

    /// Deterministic signature used for deduplicating identical entries.
    public var contentSignature: String {
        switch self {
        case .text(let value):
            return "text:\(value)"
        case .url(let value):
            return "url:\(value)"
        case .color(let color):
            return "color:\(color.hexWithAlpha)"
        case .image(let meta):
            return "image:\(meta.sha256)"
        case .filePaths(let paths):
            return "files:\(paths.joined(separator: "\0"))"
        }
    }

    public var isImage: Bool {
        if case .image = self { return true }
        return false
    }

    public var isTextCategory: Bool {
        switch self {
        case .text, .url, .color:
            return true
        case .image, .filePaths:
            return false
        }
    }

    public var typeDisplayName: String {
        switch self {
        case .text: return "文本"
        case .url: return "链接"
        case .color: return "颜色"
        case .image: return "图片"
        case .filePaths: return "文件"
        }
    }
}

/// Filter strip categories in Clipboard History (`Tab`-cycleable).
public enum ClipboardFilterCategory: String, CaseIterable, Codable, Hashable, Sendable {
    case all
    case text
    case image
    case pinned

    public var displayName: String {
        switch self {
        case .all: return "全部"
        case .text: return "文本"
        case .image: return "图片"
        case .pinned: return "已固定"
        }
    }

    public func next() -> ClipboardFilterCategory {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return .all }
        return all[(idx + 1) % all.count]
    }

    public func previous() -> ClipboardFilterCategory {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return .all }
        return all[(idx - 1 + all.count) % all.count]
    }
}

/// A single captured item in Capi's Clipboard History.
public struct ClipboardEntry: Identifiable, Equatable, Hashable, Sendable, Codable {
    public let id: UUID
    public let content: ClipboardContent
    public let plainTextSearchable: String
    public let sourceAppName: String?
    public let sourceBundleID: String?
    public var copiedAt: Date
    public var isPinned: Bool
    public let characterCount: Int?

    public init(
        id: UUID = UUID(),
        content: ClipboardContent,
        plainTextSearchable: String,
        sourceAppName: String? = nil,
        sourceBundleID: String? = nil,
        copiedAt: Date = Date(),
        isPinned: Bool = false,
        characterCount: Int? = nil
    ) {
        self.id = id
        self.content = content
        self.plainTextSearchable = plainTextSearchable
        self.sourceAppName = sourceAppName
        self.sourceBundleID = sourceBundleID
        self.copiedAt = copiedAt
        self.isPinned = isPinned
        self.characterCount = characterCount
    }

    /// Single-line compact preview text suitable for the left clipboard feed row.
    public var displaySummary: String {
        switch content {
        case .text(let value):
            let trimmedStart = value.drop { $0.isWhitespace || $0.isNewline }
            let slice = String(trimmedStart.prefix(240))
            let collapsed = slice
                .replacingOccurrences(of: "\r\n", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: "\t", with: " ")
            return collapsed.trimmingCharacters(in: .whitespaces)
        case .url(let url):
            return url
        case .color(let color):
            return color.originalString
        case .image(let meta):
            return "图片 \(meta.pixelWidth)×\(meta.pixelHeight)"
        case .filePaths(let paths):
            if paths.count == 1, let first = paths.first {
                return URL(fileURLWithPath: first).lastPathComponent
            }
            let firstName = paths.first.map { URL(fileURLWithPath: $0).lastPathComponent } ?? ""
            return "\(firstName) 等 \(paths.count) 个文件"
        }
    }
}

/// Classifies raw clipboard text into `.color`, `.url`, or `.text`.
public enum ClipboardContentClassifier {
    private static let allowedURLSchemes: Set<String> = ["http", "https", "file"]

    public static func classify(text: String) -> ClipboardContent {
        if let color = ParsedColor.parse(text) {
            return .color(color)
        }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if isSingleTokenSupportedURL(trimmed) {
            return .url(trimmed)
        }

        return .text(text)
    }

    private static func isSingleTokenSupportedURL(_ value: String) -> Bool {
        guard !value.isEmpty else { return false }
        // Must be a single token with no whitespace or newlines
        guard value.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else {
            return false
        }
        guard let components = URLComponents(string: value),
              let scheme = components.scheme?.lowercased(),
              allowedURLSchemes.contains(scheme)
        else {
            return false
        }

        if scheme == "file" {
            return !components.path.isEmpty
        } else {
            guard let host = components.host, !host.isEmpty else { return false }
            // Ensure host isn't malformed (e.g. contains spaces or lacks valid structure)
            return !host.hasPrefix(".") && !host.hasSuffix(".")
        }
    }
}
