import Foundation

/// Controls how Capi displays output produced by a script command.
public enum ScriptOutputMode: String, Codable, Equatable, Sendable {
    case silent
    case compact
    case fullOutput
    case inline

    static func parse(_ rawValue: String) -> ScriptOutputMode? {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if let exact = ScriptOutputMode(rawValue: trimmed) {
            return exact
        }
        switch trimmed.lowercased() {
        case "silent":
            return .silent
        case "compact":
            return .compact
        case "fulloutput", "full-output", "full_output":
            return .fullOutput
        case "inline":
            return .inline
        default:
            return nil
        }
    }
}

/// Positional argument specification declared via `@raycast.argument1`..`argument3` or `@capi.argument1`..`argument3`.
public struct ScriptArgumentSpec: Codable, Equatable, Sendable {
    public let index: Int
    public let type: String
    public let placeholder: String
    public let optional: Bool

    public init(
        index: Int,
        type: String = "text",
        placeholder: String,
        optional: Bool = false
    ) {
        self.index = index
        self.type = type
        self.placeholder = placeholder
        self.optional = optional
    }
}

/// A discovered, executable local script command parsed from Raycast- or Capi-compatible metadata headers.
public struct ScriptCommandItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let fileURL: URL
    public let title: String
    public let mode: ScriptOutputMode
    public let packageName: String?
    public let icon: String?
    public let description: String?
    public let currentDirectoryPath: String?
    public let needsConfirmation: Bool
    public let arguments: [ScriptArgumentSpec]
    public let interpreterCommand: [String]

    public init(
        id: String? = nil,
        fileURL: URL,
        title: String,
        mode: ScriptOutputMode = .compact,
        packageName: String? = nil,
        icon: String? = nil,
        description: String? = nil,
        currentDirectoryPath: String? = nil,
        needsConfirmation: Bool = false,
        arguments: [ScriptArgumentSpec] = [],
        interpreterCommand: [String]
    ) {
        let standardized = fileURL.standardizedFileURL
        self.id = id ?? standardized.path
        self.fileURL = standardized
        self.title = title
        self.mode = mode
        self.packageName = packageName
        self.icon = icon
        self.description = description
        self.currentDirectoryPath = currentDirectoryPath
        self.needsConfirmation = needsConfirmation
        self.arguments = arguments
        self.interpreterCommand = interpreterCommand
    }
}

/// Parses Raycast (`@raycast.*`) and Capi (`@capi.*`) script command metadata headers and resolves interpreters.
public enum ScriptMetadataParser {
    public static let supportedExtensions: Set<String> = [
        "sh",
        "bash",
        "zsh",
        "py",
        "swift",
        "applescript",
        "js"
    ]

    private struct RawArgumentPayload: Decodable {
        let type: String?
        let placeholder: String?
        let optional: Bool?
    }

    /// Parses a script file's metadata headers into a `ScriptCommandItem`.
    /// Returns `nil` if the file extension is unsupported or no non-empty `title` header is present.
    public static func parse(fileURL: URL, content: String) -> ScriptCommandItem? {
        let standardizedURL = fileURL.standardizedFileURL
        let ext = standardizedURL.pathExtension.lowercased()
        guard supportedExtensions.contains(ext) else {
            return nil
        }

        let normalizedContent = stripUTF8BOM(content)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalizedContent.split(separator: "\n", omittingEmptySubsequences: false)

        let interpreterCommand = resolveInterpreter(firstLine: lines.first.map(String.init), fileExtension: ext)
        guard !interpreterCommand.isEmpty else {
            return nil
        }

        var raycastValues: [String: String] = [:]
        var capiValues: [String: String] = [:]

        for lineSubstring in lines {
            let trimmedLine = lineSubstring.trimmingCharacters(in: .whitespaces)
            if trimmedLine.isEmpty {
                continue
            }

            guard let commentBody = stripCommentPrefix(trimmedLine) else {
                // Reached executable body outside header comment block.
                break
            }

            if let directive = parseDirective(from: commentBody) {
                if directive.namespace == "capi" {
                    if capiValues[directive.key] == nil {
                        capiValues[directive.key] = directive.value
                    }
                } else {
                    if raycastValues[directive.key] == nil {
                        raycastValues[directive.key] = directive.value
                    }
                }
            }
        }

        // Prefer `@capi.*` when both namespaces define the same key; fall back to `@raycast.*`.
        var merged: [String: String] = raycastValues
        for (key, value) in capiValues {
            merged[key] = value
        }

        // Recognize schemaVersion if supplied (stored/validated without breaking scripts that omit it).
        _ = merged["schemaVersion"]

        guard let rawTitle = merged["title"]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawTitle.isEmpty
        else {
            return nil
        }

        let mode: ScriptOutputMode
        if let rawMode = merged["mode"], let parsedMode = ScriptOutputMode.parse(rawMode) {
            mode = parsedMode
        } else {
            mode = .compact
        }

        let packageName = nonEmptyTrimmed(merged["packageName"])
        let icon = nonEmptyTrimmed(merged["icon"])
        let description = nonEmptyTrimmed(merged["description"])
        let currentDirectoryPath = nonEmptyTrimmed(merged["currentDirectoryPath"])
        let needsConfirmation = parseBoolean(merged["needsConfirmation"]) ?? false

        var arguments: [ScriptArgumentSpec] = []
        for index in 1...3 {
            if let rawJSON = merged["argument\(index)"],
               let spec = parseArgumentSpec(index: index, jsonString: rawJSON)
            {
                arguments.append(spec)
            }
        }

        return ScriptCommandItem(
            id: standardizedURL.path,
            fileURL: standardizedURL,
            title: rawTitle,
            mode: mode,
            packageName: packageName,
            icon: icon,
            description: description,
            currentDirectoryPath: currentDirectoryPath,
            needsConfirmation: needsConfirmation,
            arguments: arguments,
            interpreterCommand: interpreterCommand
        )
    }

    /// Resolves the command vector used to execute a script from its shebang or file extension.
    public static func resolveInterpreter(firstLine: String?, fileExtension: String) -> [String] {
        if let firstLine {
            let trimmed = stripUTF8BOM(firstLine).trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("#!") {
                let shebangBody = trimmed.dropFirst(2).trimmingCharacters(in: .whitespaces)
                let tokens = shebangBody
                    .split(whereSeparator: { $0 == " " || $0 == "\t" })
                    .map(String.init)
                    .filter { !$0.isEmpty }
                if !tokens.isEmpty {
                    return tokens
                }
            }
        }

        switch fileExtension.lowercased() {
        case "sh", "zsh":
            return ["/bin/zsh"]
        case "bash":
            return ["/bin/bash"]
        case "py":
            return ["/usr/bin/env", "python3"]
        case "swift":
            return ["/usr/bin/swift"]
        case "applescript":
            return ["/usr/bin/osascript"]
        case "js":
            return ["/usr/bin/env", "node"]
        default:
            return []
        }
    }

    /// Infers a supported script file extension from an optional shebang line.
    static func inferExtension(fromContent content: String) -> String {
        let normalized = stripUTF8BOM(content)
        let firstLine = normalized.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
        let trimmed = firstLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("#!") else {
            return "sh"
        }
        let lowered = trimmed.lowercased()
        if lowered.contains("python") {
            return "py"
        }
        if lowered.contains("swift") {
            return "swift"
        }
        if lowered.contains("osascript") {
            return "applescript"
        }
        if lowered.contains("node") {
            return "js"
        }
        if lowered.contains("bash") {
            return "bash"
        }
        if lowered.contains("zsh") {
            return "zsh"
        }
        return "sh"
    }

    private static func stripUTF8BOM(_ text: String) -> String {
        if text.hasPrefix("\u{FEFF}") {
            return String(text.dropFirst())
        }
        return text
    }

    private static func stripCommentPrefix(_ trimmedLine: String) -> String? {
        if trimmedLine.hasPrefix("#") {
            return String(trimmedLine.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        if trimmedLine.hasPrefix("//") {
            return String(trimmedLine.dropFirst(2)).trimmingCharacters(in: .whitespaces)
        }
        if trimmedLine.hasPrefix("--") {
            return String(trimmedLine.dropFirst(2)).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    private static func parseDirective(from commentBody: String) -> (namespace: String, key: String, value: String)? {
        let namespace: String
        let remainder: Substring
        if commentBody.hasPrefix("@raycast.") {
            namespace = "raycast"
            remainder = commentBody.dropFirst("@raycast.".count)
        } else if commentBody.hasPrefix("@kooro.") {
            namespace = "kooro"
            remainder = commentBody.dropFirst("@kooro.".count)
        } else if commentBody.hasPrefix("@capi.") {
            namespace = "capi"
            remainder = commentBody.dropFirst("@capi.".count)
        } else {
            return nil
        }

        guard let separatorIndex = remainder.firstIndex(where: { $0 == " " || $0 == "\t" }) else {
            return nil
        }

        let key = String(remainder[..<separatorIndex])
        guard !key.isEmpty,
              key.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") })
        else {
            return nil
        }

        let value = remainder[separatorIndex...].trimmingCharacters(in: .whitespacesAndNewlines)
        return (namespace: namespace, key: key, value: value)
    }

    private static func nonEmptyTrimmed(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty
        else {
            return nil
        }
        return trimmed
    }

    private static func parseBoolean(_ value: String?) -> Bool? {
        guard let lowered = value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return nil
        }
        switch lowered {
        case "true":
            return true
        case "false":
            return false
        default:
            return nil
        }
    }

    private static func parseArgumentSpec(index: Int, jsonString: String) -> ScriptArgumentSpec? {
        guard let data = jsonString.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(RawArgumentPayload.self, from: data)
        else {
            return nil
        }
        let type = nonEmptyTrimmed(decoded.type) ?? "text"
        let placeholder = decoded.placeholder?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let optional = decoded.optional ?? false
        return ScriptArgumentSpec(
            index: index,
            type: type,
            placeholder: placeholder,
            optional: optional
        )
    }
}
