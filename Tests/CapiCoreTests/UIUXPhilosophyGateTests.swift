import CapiCore
import Foundation
import XCTest

/// Automated UI/UX Design Philosophy & Keyboard-First Regression Gates (Kooro Standard v2.0).
/// Any code change by an agent or PR contributor violating Spotlight native appearance,
/// single-sheet glass, top-pinned motion, 120fps scroll architecture, keyboard-first UX,
/// or locked Titanium Silver Cube mascot integrity fails `swift test` immediately.
final class UIUXPhilosophyGateTests: XCTestCase {
    private static func repoRootURL(filePath: String = #filePath) throws -> URL {
        // .../Tests/CapiCoreTests/UIUXPhilosophyGateTests.swift -> repo root
        let url = URL(fileURLWithPath: filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let sourcesDir = url.appendingPathComponent("Sources/Capi", isDirectory: true)
        guard FileManager.default.fileExists(atPath: sourcesDir.path) else {
            throw NSError(
                domain: "UIUXPhilosophyGateTests",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Unable to locate Sources/Capi from \(filePath)"]
            )
        }
        return url
    }

    private func readSource(_ relativePath: String) throws -> String {
        let root = try Self.repoRootURL()
        let url = root.appendingPathComponent(relativePath)
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func swiftFiles(under relativeDir: String) throws -> [URL] {
        let root = try Self.repoRootURL()
        let base = root.appendingPathComponent(relativeDir, isDirectory: true)
        guard let enumerator = FileManager.default.enumerator(
            at: base,
            includingPropertiesForKeys: nil
        ) else {
            return []
        }
        var urls: [URL] = []
        for case let fileURL as URL in enumerator where fileURL.pathExtension == "swift" {
            urls.append(fileURL)
        }
        return urls.sorted { $0.path < $1.path }
    }

    private static func occurrences(of needle: String, in haystack: String) -> Int {
        guard !needle.isEmpty else { return 0 }
        var count = 0
        var searchRange = haystack.startIndex..<haystack.endIndex
        while let found = haystack.range(of: needle, options: [], range: searchRange) {
            count += 1
            searchRange = found.upperBound..<haystack.endIndex
        }
        return count
    }

    // MARK: - Gate U-1: Locked Brand & Titanium Silver Cube Mascot Integrity

    func testLockedBrandAndTitaniumMascotIntegrity() throws {
        let root = try Self.repoRootURL()
        let mascot = try readSource("Sources/Capi/Views/Mascot/MascotRenderer.swift")
        let buildScript = try readSource("scripts/build_kooro.sh")
        let agentsDoc = try readSource("AGENTS.md")
        let higDoc = try readSource("Sources/Capi/Theme/LIQUID_GLASS_HIG_STANDARD.md")
        let readmeDoc = try readSource("README.md")
        let contributingDoc = try readSource("CONTRIBUTING.md")
        let ciYml = try readSource(".github/workflows/ci.yml")
        let sources = try swiftFiles(under: "Sources").map { url in
            let prefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
            let rel = url.path.hasPrefix(prefix) ? String(url.path.dropFirst(prefix.count)) : url.lastPathComponent
            return (relPath: rel, content: try String(contentsOf: url, encoding: .utf8))
        }

        let failures = Self.validateBrandAndEntry(
            mascotSource: mascot,
            buildScript: buildScript,
            agentsDoc: agentsDoc,
            higDoc: higDoc,
            readmeDoc: readmeDoc,
            contributingDoc: contributingDoc,
            ciYml: ciYml,
            swiftSources: sources,
            defaultLauncherHotkey: CapiPreferences.default.launcherHotkey
        )
        XCTAssertTrue(failures.isEmpty, "Gate U-1 failed:\n\(failures.joined(separator: "\n"))")
    }

    static func validateBrandAndEntry(
        mascotSource: String,
        buildScript: String,
        agentsDoc: String,
        higDoc: String,
        readmeDoc: String,
        contributingDoc: String,
        ciYml: String,
        swiftSources: [(relPath: String, content: String)],
        defaultLauncherHotkey: HotkeyBinding
    ) -> [String] {
        var failures: [String] = []
        let mascotStripped = stripSwiftCommentsPreservingLines(mascotSource)
        for req in ["0xECEAE3", "0xD1CDC4", "0x9B978E", "0x161817", "dash:", "superP: Double = 3.6"] {
            if !mascotSource.contains(req) {
                failures.append("Locked Titanium Mascot invariant '\(req)' missing from MascotRenderer.swift")
            }
        }
        if let mouthRegex = try? NSRegularExpression(pattern: #"\b(?:mouth(?:Path|Rect|Arc|Shape|Curve)?|smile(?:Arc|Mouth)?)\b"#, options: [.caseInsensitive]) {
            let range = NSRange(location: 0, length: (mascotStripped as NSString).length)
            if mouthRegex.numberOfMatches(in: mascotStripped, range: range) > 0 {
                failures.append("Locked Titanium Mascot must stay mouthless; forbidden mouth/smile identifier found")
            }
        }

        if !buildScript.contains("Kooro.app") {
            failures.append("build_kooro.sh must package Kooro.app")
        }
        if !buildScript.contains("com.kooro.app") {
            failures.append("build_kooro.sh must use bundle ID com.kooro.app")
        }

        if defaultLauncherHotkey != .doubleModifier(.command) {
            failures.append("CapiPreferences.default.launcherHotkey must remain .doubleModifier(.command) (⌘⌘), got \(defaultLauncherHotkey)")
        }

        for (label, doc) in [
            ("AGENTS.md", agentsDoc),
            ("LIQUID_GLASS_HIG_STANDARD.md", higDoc),
            ("README.md", readmeDoc)
        ] {
            if !doc.contains("⌘⌘") {
                failures.append("Canonical core Launcher trigger ⌘⌘ missing from \(label)")
            }
            for bad in ["⌥Space Spotlight", "⌥Space 启动器", "Option+Space"] {
                if doc.contains(bad) {
                    failures.append("Forbidden launcher trigger '\(bad)' found in \(label); core entry is ⌘⌘")
                }
            }
        }

        for (label, doc) in [
            (".github/workflows/ci.yml", ciYml),
            ("README.md", readmeDoc),
            ("CONTRIBUTING.md", contributingDoc)
        ] {
            if !doc.contains("Kooro.app") {
                failures.append("\(label) must reference Kooro.app")
            }
            if doc.contains("Capi.app") {
                failures.append("Stale app name 'Capi.app' found in \(label); must be Kooro.app")
            }
            if doc.contains("build_app.sh") {
                failures.append("Stale packaging script 'build_app.sh' found in \(label); must use build_kooro.sh")
            }
        }

        for ciReq in ["build_kooro.sh", "--smoke-test", "--verify-uiux-gates", "agent_guard.py"] {
            if !ciYml.contains(ciReq) {
                failures.append(".github/workflows/ci.yml missing required CI gate '\(ciReq)'")
            }
        }

        for file in swiftSources where file.content.contains("Capibara") {
            failures.append("User-facing 'Capibara' naming regression found in \(file.relPath)")
        }
        return failures
    }

    // MARK: - Gate U-2: Keyboard-First Product Philosophy

    func testKeyboardFirstPhilosophyForbidsMouseNagBars() throws {
        let root = try Self.repoRootURL()
        var viewAndStateSources: [(relPath: String, content: String)] = []
        for dir in ["Sources/Capi/Views", "Sources/Capi/State"] {
            for fileURL in try swiftFiles(under: dir) {
                let prefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
                let rel = fileURL.path.hasPrefix(prefix) ? String(fileURL.path.dropFirst(prefix.count)) : fileURL.lastPathComponent
                viewAndStateSources.append((rel, try String(contentsOf: fileURL, encoding: .utf8)))
            }
        }

        let launcherViewFiles = try swiftFiles(under: "Sources/Capi/Views/Launcher")
        let interactiveURLs = try [
            "Sources/Capi/Views/RootLauncherView.swift",
            "Sources/Capi/Views/ExpandingComposerField.swift",
            "Sources/Capi/Views/ClipboardHistoryView.swift",
            "Sources/Capi/Views/ActionsPopoverView.swift",
            "Sources/Capi/Views/Assistant/MenuBarCockpitView.swift"
        ].map { try Self.repoRootURL().appendingPathComponent($0) } + launcherViewFiles
        let interactiveViews = try interactiveURLs.map { url in
            (fileName: url.lastPathComponent, content: try String(contentsOf: url, encoding: .utf8))
        }

        let failures = Self.validateSlopAndMouseGestures(
            viewAndStateSources: viewAndStateSources,
            interactiveViews: interactiveViews
        )
        XCTAssertTrue(failures.isEmpty, "Gate U-2 slop/gesture check failed:\n\(failures.joined(separator: "\n"))")
    }

    static func validateSlopAndMouseGestures(
        viewAndStateSources: [(relPath: String, content: String)],
        interactiveViews: [(fileName: String, content: String)]
    ) -> [String] {
        var failures: [String] = []
        let forbiddenSymbols = [
            "frontmostContextBar",
            "shouldShowFrontmostContextBar",
            "attachDetectedFrontmostContext",
            "点击附带",
            "点击此处",
            "Click to attach",
            "请用鼠标",
            "随查随到",
            "跨引擎不断流",
            "换引擎不断流",
            "100% 本地",
            "毫秒检索",
            #"compactTag("本地记忆")"#,
            #"compactTag("Auto 权限")"#,
            "感知正常",
            "正在流式生成",
            "正在思考…",
            "正在输出…",
            "条本地记录",
            "本地记忆库",
            "本地记忆速答",
            "实时输出流",
            "只读采样分析中"
        ]
        for file in viewAndStateSources {
            let stripped = stripSwiftCommentsPreservingLines(file.content)
            for symbol in forbiddenSymbols where stripped.contains(symbol) {
                failures.append("Keyboard-First / Zero-Slop violation '\(symbol)' found in \(file.relPath)")
            }
        }

        for view in interactiveViews {
            let stripped = stripSwiftCommentsPreservingLines(view.content)
            if stripped.contains(".onTapGesture") {
                failures.append("Interactive elements in \(view.fileName) must use keyboard-accessible Button controls, never .onTapGesture")
            }
            if stripped.contains("TapGesture(") {
                failures.append("Interactive elements in \(view.fileName) must not use raw TapGesture(")
            }
            if stripped.contains(".onLongPressGesture") {
                failures.append("Interactive elements in \(view.fileName) must not hide functionality behind .onLongPressGesture")
            }
            if stripped.contains("allowsHitTesting(isHovered") || stripped.contains("allowsHitTesting(hover") {
                failures.append("Interactive elements in \(view.fileName) must not gate hit-testing on mouse hover")
            }
        }
        return failures
    }

    func testZeroMouseOnlyInteractiveControls() throws {
        let keyboardSurfacePaths = [
            "Sources/Capi/Views/Launcher/LauncherSearchWellView.swift",
            "Sources/Capi/Views/Launcher/LauncherStageDetailViews.swift",
            "Sources/Capi/Views/ExpandingComposerField.swift",
            "Sources/Capi/Views/RootLauncherView.swift",
            "Sources/Capi/Views/ClipboardHistoryView.swift",
            "Sources/Capi/Views/ActionsPopoverView.swift"
        ]

        var totalButtonsAudited = 0
        var totalBindingsChecked = 0
        var allFailures: [String] = []

        for relPath in keyboardSurfacePaths {
            let raw = try readSource(relPath)
            allFailures.append(
                contentsOf: Self.validateZeroMouseOnlySurface(
                    relPath: relPath,
                    rawSource: raw,
                    buttonsAudited: &totalButtonsAudited,
                    bindingsChecked: &totalBindingsChecked
                )
            )
        }

        XCTAssertTrue(allFailures.isEmpty, "Zero Mouse-Only control failures:\n\(allFailures.joined(separator: "\n"))")
        XCTAssertGreaterThanOrEqual(
            totalButtonsAudited,
            15,
            "Button AST audit coverage dropped unexpectedly (\(totalButtonsAudited) < 15)"
        )
        XCTAssertGreaterThanOrEqual(
            totalBindingsChecked,
            15,
            "Keyboard binding coverage dropped unexpectedly (\(totalBindingsChecked) < 15)"
        )

        let modelSource = try readSource("Sources/Capi/State/CapiAppModel.swift")
        let modelFailures = Self.validateAppModelContextualShortcuts(modelSource)
        XCTAssertTrue(modelFailures.isEmpty, "CapiAppModel ⌘K contract failed:\n\(modelFailures.joined(separator: "\n"))")
    }

    static func validateZeroMouseOnlySurface(
        relPath: String,
        rawSource: String,
        buttonsAudited: inout Int,
        bindingsChecked: inout Int
    ) -> [String] {
        var failures: [String] = []
        let validKeyTokens = ["↵", "Esc", "Tab", "⌫", "⌘", "⌃", "⌥", "⇧", "↑", "↓"]
        guard let bindingArgRegex = try? NSRegularExpression(pattern: #"(?:\.capiKeyboardBinding\(|shortcut:\s*)"([^"]+)""#),
              let stringLiteralRegex = try? NSRegularExpression(pattern: #""([^"\\]*(?:\\.[^"\\]*)*)""#),
              let hoverIfButtonRegex = try? NSRegularExpression(
                  pattern: #"if\s+(?:isHovered|hovered)\b[^\{]*\{[^\}]*\bButton\b"#,
                  options: [.dotMatchesLineSeparators]
              )
        else {
            return ["Regex compile failure"]
        }

        let stripped = stripSwiftCommentsPreservingLines(rawSource)
        if stripped.contains("点击") {
            failures.append("Zero Mouse-Only violation: '点击' found in \(relPath); keep copy keyboard-first")
        }

        let nsStripped = stripped as NSString
        let fullRange = NSRange(location: 0, length: nsStripped.length)
        for match in stringLiteralRegex.matches(in: stripped, range: fullRange) {
            let literal = nsStripped.substring(with: match.range(at: 1))
            if literal.contains("Click") || literal.contains("click") {
                failures.append("Zero Mouse-Only violation: mouse click wording '\(literal)' in \(relPath)")
            }
        }

        if hoverIfButtonRegex.numberOfMatches(in: stripped, range: fullRange) != 0 {
            failures.append("Hover-gated Button found in \(relPath); controls must remain keyboard-reachable without mouse hover")
        }

        let sanitized = blankContextMenuBlocks(in: stripped)
        let buttons = extractStandaloneButtonsAndModifierChains(in: sanitized)

        if relPath == "Sources/Capi/Views/Launcher/LauncherStageDetailViews.swift" {
            if !buttons.isEmpty {
                failures.append("LauncherStageDetailViews.swift must have 0 standalone Buttons; replace mouse-guiding stage pills with passive StageKeycapFooterBar hints")
            }
        } else if buttons.isEmpty {
            failures.append("Expected at least one Button in \(relPath)")
        }

        if relPath == "Sources/Capi/Views/Launcher/LauncherSearchWellView.swift"
            || relPath == "Sources/Capi/Views/ClipboardHistoryView.swift"
        {
            if stripped.contains("\"chevron.left\"") {
                failures.append("Mouse-guiding chevron.left back button is forbidden in \(relPath); use Esc passive keycap hint")
            }
            if stripped.contains("\"arrow.left\"") {
                failures.append("Mouse-guiding arrow.left back button is forbidden in \(relPath); use Esc passive keycap hint")
            }
        }

        for btn in buttons {
            buttonsAudited += 1
            if !btn.source.contains(".capiKeyboardBinding(") {
                failures.append("Mouse-Only Button at \(relPath):\(btn.line) lacks .capiKeyboardBinding(\"...\") keyboard shortcut contract")
            }
        }

        for match in bindingArgRegex.matches(in: stripped, range: fullRange) {
            let shortcutArg = nsStripped.substring(with: match.range(at: 1))
            bindingsChecked += 1
            if !validKeyTokens.contains(where: { shortcutArg.contains($0) }) {
                failures.append("Declared shortcut '\(shortcutArg)' in \(relPath) must include a valid keyboard token (\(validKeyTokens.joined(separator: ", ")))")
            }
        }

        return failures
    }

    static func validateAppModelContextualShortcuts(_ modelSource: String) -> [String] {
        var failures: [String] = []
        if !modelSource.contains("func handlePanelKeyCommand(") {
            failures.append("CapiAppModel must centralize keyboard shortcuts in handlePanelKeyCommand(...)")
        }
        for requiredCase in ["toggleRoute", "cycleEngine", "cycleModel", "cycleEffort", "stopWorker", "approvePending", "ignorePending", "guardrailPending", "saveRecallMemory", "markRead", "openPrivacy"] {
            if !modelSource.contains("\"\(requiredCase)\"") {
                failures.append("Universal ⌘K contextual action '\(requiredCase)' missing from CapiAppModel.swift")
            }
        }
        if let emptyContextualShortcutRegex = try? NSRegularExpression(
            pattern: #"ContextualAction\([^\)]*shortcut:\s*"""#,
            options: [.dotMatchesLineSeparators]
        ) {
            let modelStripped = stripSwiftCommentsPreservingLines(modelSource)
            let modelRange = NSRange(location: 0, length: (modelStripped as NSString).length)
            if emptyContextualShortcutRegex.numberOfMatches(in: modelStripped, range: modelRange) != 0 {
                failures.append("Found ContextualAction with empty literal shortcut:\"\"; every ⌘K item must advertise a keyboard shortcut")
            }
        }
        return failures
    }

    // MARK: - Swift AST / Balanced-Brace Scanner Helpers

    static func stripSwiftCommentsPreservingLines(_ source: String) -> String {
        let chars = Array(source)
        var out = chars
        var i = 0
        while i < chars.count {
            if chars[i] == "\"" {
                if i + 2 < chars.count && chars[i + 1] == "\"" && chars[i + 2] == "\"" {
                    i += 3
                    while i < chars.count {
                        if chars[i] == "\\" {
                            i += min(2, chars.count - i)
                            continue
                        }
                        if i + 2 < chars.count && chars[i] == "\"" && chars[i + 1] == "\"" && chars[i + 2] == "\"" {
                            i += 3
                            break
                        }
                        i += 1
                    }
                    continue
                } else {
                    i += 1
                    while i < chars.count {
                        if chars[i] == "\\" {
                            i += min(2, chars.count - i)
                            continue
                        }
                        let ch = chars[i]
                        i += 1
                        if ch == "\"" || ch == "\n" {
                            break
                        }
                    }
                    continue
                }
            }
            if i + 1 < chars.count && chars[i] == "/" && chars[i + 1] == "/" {
                while i < chars.count && chars[i] != "\n" {
                    out[i] = " "
                    i += 1
                }
                continue
            }
            if i + 1 < chars.count && chars[i] == "/" && chars[i + 1] == "*" {
                out[i] = " "
                out[i + 1] = " "
                i += 2
                var depth = 1
                while i < chars.count && depth > 0 {
                    if i + 1 < chars.count && chars[i] == "/" && chars[i + 1] == "*" {
                        depth += 1
                        out[i] = " "
                        out[i + 1] = " "
                        i += 2
                    } else if i + 1 < chars.count && chars[i] == "*" && chars[i + 1] == "/" {
                        depth -= 1
                        out[i] = " "
                        out[i + 1] = " "
                        i += 2
                    } else {
                        if chars[i] != "\n" {
                            out[i] = " "
                        }
                        i += 1
                    }
                }
                continue
            }
            i += 1
        }
        return String(out)
    }

    private static func skipQuotedString(in chars: [Character], from start: Int) -> Int {
        var i = start
        if i + 2 < chars.count && chars[i + 1] == "\"" && chars[i + 2] == "\"" {
            i += 3
            while i < chars.count {
                if chars[i] == "\\" {
                    i += min(2, chars.count - i)
                    continue
                }
                if i + 2 < chars.count && chars[i] == "\"" && chars[i + 1] == "\"" && chars[i + 2] == "\"" {
                    return i + 3
                }
                i += 1
            }
            return i
        }
        i += 1
        while i < chars.count {
            if chars[i] == "\\" {
                i += min(2, chars.count - i)
                continue
            }
            let ch = chars[i]
            i += 1
            if ch == "\"" || ch == "\n" {
                break
            }
        }
        return i
    }

    private static func skipBalanced(in chars: [Character], from openIdx: Int, open: Character, close: Character) -> Int {
        guard openIdx < chars.count, chars[openIdx] == open else { return openIdx }
        var depth = 0
        var i = openIdx
        while i < chars.count {
            let ch = chars[i]
            if ch == "\"" {
                i = skipQuotedString(in: chars, from: i)
                continue
            }
            if ch == open {
                depth += 1
            } else if ch == close {
                depth -= 1
                if depth == 0 {
                    return i + 1
                }
            }
            i += 1
        }
        return i
    }

    private static func blankContextMenuBlocks(in source: String) -> String {
        var chars = Array(source)
        let contextNeedle = Array(".contextMenu")
        let helperNeedle = Array("contextMenuButtons")

        func blankBraceAfterMatch(needle: [Character], from idx: Int) -> Int? {
            guard idx + needle.count <= chars.count else { return nil }
            for k in 0..<needle.count where chars[idx + k] != needle[k] {
                return nil
            }
            var j = idx + needle.count
            while j < chars.count && (chars[j].isWhitespace) { j += 1 }
            if j < chars.count && chars[j] == "(" {
                j = skipBalanced(in: chars, from: j, open: "(", close: ")")
                while j < chars.count && (chars[j].isWhitespace) { j += 1 }
                if j + 1 < chars.count && chars[j] == "-" && chars[j + 1] == ">" {
                    while j < chars.count && chars[j] != "{" { j += 1 }
                }
            }
            guard j < chars.count && chars[j] == "{" else { return nil }
            let end = skipBalanced(in: chars, from: j, open: "{", close: "}")
            for p in idx..<end where chars[p] != "\n" {
                chars[p] = " "
            }
            return end
        }

        var i = 0
        while i < chars.count {
            if chars[i] == "\"" {
                i = skipQuotedString(in: chars, from: i)
                continue
            }
            if let end = blankBraceAfterMatch(needle: contextNeedle, from: i) {
                i = end
                continue
            }
            if chars[i] == "c", let end = blankBraceAfterMatch(needle: helperNeedle, from: i) {
                i = end
                continue
            }
            i += 1
        }
        return String(chars)
    }

    private static func extractStandaloneButtonsAndModifierChains(in source: String) -> [(line: Int, source: String)] {
        let chars = Array(source)
        let token = Array("Button")
        var results: [(Int, String)] = []

        func isIdentChar(_ ch: Character) -> Bool {
            ch.isLetter || ch.isNumber || ch == "_"
        }

        var currentLine = 1
        var i = 0
        while i < chars.count {
            if chars[i] == "\"" {
                let end = skipQuotedString(in: chars, from: i)
                for p in i..<end where chars[p] == "\n" { currentLine += 1 }
                i = end
                continue
            }
            if chars[i] == "B",
               i + token.count <= chars.count,
               (0..<token.count).allSatisfy({ chars[i + $0] == token[$0] })
            {
                let prevOk = (i == 0) || (!isIdentChar(chars[i - 1]) && chars[i - 1] != ".")
                var j = i + token.count
                while j < chars.count && (chars[j] == " " || chars[j] == "\t" || chars[j] == "\n") {
                    j += 1
                }
                let nextIsCall = j < chars.count && (chars[j] == "(" || chars[j] == "{")
                if prevOk && nextIsCall {
                    var cursor = j
                    if cursor < chars.count && chars[cursor] == "(" {
                        cursor = skipBalanced(in: chars, from: cursor, open: "(", close: ")")
                    }
                    while true {
                        var peek = cursor
                        while peek < chars.count && chars[peek].isWhitespace { peek += 1 }
                        if peek < chars.count && chars[peek] == "{" {
                            cursor = skipBalanced(in: chars, from: peek, open: "{", close: "}")
                            continue
                        }
                        if peek < chars.count && isIdentChar(chars[peek]) {
                            var labelEnd = peek
                            while labelEnd < chars.count && isIdentChar(chars[labelEnd]) { labelEnd += 1 }
                            if labelEnd < chars.count && chars[labelEnd] == ":" {
                                var bracePeek = labelEnd + 1
                                while bracePeek < chars.count && chars[bracePeek].isWhitespace { bracePeek += 1 }
                                if bracePeek < chars.count && chars[bracePeek] == "{" {
                                    cursor = skipBalanced(in: chars, from: bracePeek, open: "{", close: "}")
                                    continue
                                }
                            }
                        }
                        break
                    }
                    while true {
                        var peek = cursor
                        while peek < chars.count && chars[peek].isWhitespace { peek += 1 }
                        guard peek < chars.count && chars[peek] == "." else { break }
                        var nameEnd = peek + 1
                        while nameEnd < chars.count && isIdentChar(chars[nameEnd]) { nameEnd += 1 }
                        guard nameEnd > peek + 1 else { break }
                        cursor = nameEnd
                        while cursor < chars.count && (chars[cursor] == " " || chars[cursor] == "\t") { cursor += 1 }
                        if cursor < chars.count && chars[cursor] == "(" {
                            cursor = skipBalanced(in: chars, from: cursor, open: "(", close: ")")
                        }
                        var bracePeek = cursor
                        while bracePeek < chars.count && (chars[bracePeek] == " " || chars[bracePeek] == "\t") { bracePeek += 1 }
                        if bracePeek < chars.count && chars[bracePeek] == "{" {
                            cursor = skipBalanced(in: chars, from: bracePeek, open: "{", close: "}")
                        }
                    }

                    results.append((currentLine, String(chars[i..<cursor])))
                    for p in i..<cursor where chars[p] == "\n" { currentLine += 1 }
                    i = cursor
                    continue
                }
            }

            if chars[i] == "\n" { currentLine += 1 }
            i += 1
        }
        return results
    }

    // MARK: - Gate U-3: Zero Outer Floating Black Border Contract

    func testWindowShadowContractPreventsOuterBlackBorder() throws {
        let panelSource = try readSource("Sources/Capi/App/LauncherPanel.swift")
        let failures = Self.validateWindowShadowContract(panelSource)
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }

    static func validateWindowShadowContract(_ panelSource: String) -> [String] {
        var failures: [String] = []
        let stripped = stripSwiftCommentsPreservingLines(panelSource)
        if !stripped.contains("self.hasShadow = false") {
            failures.append("LauncherPanel must disable AppKit WindowServer shadow when using shadowGutter glass shadows")
        }
        if stripped.contains("self.hasShadow = true") {
            failures.append("Setting LauncherPanel.hasShadow = true causes macOS WindowServer 1pt solid black rim around glass shadows")
        }
        return failures
    }

    // MARK: - Gate U-4: Native macOS 26 Spotlight Single-Sheet Glass & Controls

    func testSpotlightSingleSheetNoBoxInBoxOrLegacySegmentedControls() throws {
        let header = try readSource("Sources/Capi/Views/Launcher/LauncherSearchWellView.swift")
        var floatingPanelURLs = try [
            "Sources/Capi/Views/RootLauncherView.swift",
            "Sources/Capi/Views/CapiPanelRootView.swift",
            "Sources/Capi/Views/ClipboardHistoryView.swift",
            "Sources/Capi/Views/ActionsPopoverView.swift",
            "Sources/Capi/Views/ExpandingComposerField.swift",
            "Sources/Capi/Views/Assistant/MenuBarCockpitView.swift",
            "Sources/Capi/Views/Notification/CapiNotificationBanner.swift"
        ].map { try Self.repoRootURL().appendingPathComponent($0) }
        floatingPanelURLs.append(contentsOf: try swiftFiles(under: "Sources/Capi/Views/Launcher"))
        let floatingPanels = try floatingPanelURLs.map { url in
            (fileName: url.lastPathComponent, content: try String(contentsOf: url, encoding: .utf8))
        }

        let failures = Self.validateSingleSheetGlassControls(searchWellSource: header, floatingPanels: floatingPanels)
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }

    static func validateSingleSheetGlassControls(
        searchWellSource: String,
        floatingPanels: [(fileName: String, content: String)]
    ) -> [String] {
        var failures: [String] = []
        let headerStripped = stripSwiftCommentsPreservingLines(searchWellSource)
        if headerStripped.contains("wellBackgroundShape") {
            failures.append("LauncherSearchWellView must sit directly on primary glass shell without nested well box")
        }
        if headerStripped.contains("wellStrokeShape") {
            failures.append("LauncherSearchWellView must not draw a nested search-well stroke frame")
        }
        if headerStripped.contains(".pickerStyle(.segmented)") {
            failures.append("Row 2 route selector must use native Spotlight capsule pills, not AppKit segmented blue chrome")
        }
        if headerStripped.contains(".menuIndicator(.visible)") {
            failures.append("Row 2 menus must use unified spotlightMenuPill indicators")
        }
        if headerStripped.contains(".menuStyle(.borderlessButton)") {
            failures.append("SwiftUI Menu .borderlessButton strips capsule fills on Liquid Glass; use spotlightMenuPill Button + native NSMenu")
        }
        if occurrences(of: "prominent: true", in: headerStripped) > 1 {
            failures.append("Apple HIG allows at most ONE prominent accent control on LauncherSearchWellView")
        }

        for panel in floatingPanels {
            let content = stripSwiftCommentsPreservingLines(panel.content)
            if content.contains(".pickerStyle(.segmented)") {
                failures.append("Floating glass panel \(panel.fileName) must use native L2 sliding capsule pills instead of .pickerStyle(.segmented)")
            }
            if content.contains(".menuStyle(.borderlessButton)") {
                failures.append("Floating glass panel \(panel.fileName) must not use .menuStyle(.borderlessButton)")
            }
        }
        return failures
    }

    // MARK: - Gate U-5: Spotlight Zero-Jitter Top-Pinned Motion

    func testSpotlightMotionForbidsPerKeystrokeHeightAndRowAnimation() throws {
        let panelSource = try readSource("Sources/Capi/App/LauncherPanel.swift")
        let modelSource = try readSource("Sources/Capi/State/CapiAppModel.swift")
        let launcherView = try readSource("Sources/Capi/Views/RootLauncherView.swift")
        let capiPanelRootView = try readSource("Sources/Capi/Views/CapiPanelRootView.swift")
        let searchWellView = try readSource("Sources/Capi/Views/Launcher/LauncherSearchWellView.swift")
        var failures = Self.validateZeroJitterMotion(
            panelSource: panelSource,
            modelSource: modelSource,
            launcherViewSource: launcherView
        )
        failures.append(
            contentsOf: Self.validateZeroFlashResizeAndDeleteGate(
                panelSource: panelSource,
                modelSource: modelSource,
                capiPanelRootSource: capiPanelRootView,
                searchWellSource: searchWellView,
                launcherViewSource: launcherView
            )
        )
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }

    /// Gate G-19: Eliminates bottom-origin SwiftUI/AppKit resize flash & ghost control overlaps across keystroke/delete.
    static func validateZeroFlashResizeAndDeleteGate(
        panelSource: String,
        modelSource: String,
        capiPanelRootSource: String,
        searchWellSource: String,
        launcherViewSource: String
    ) -> [String] {
        var failures: [String] = []
        let rootStripped = stripSwiftCommentsPreservingLines(capiPanelRootSource)
        if !rootStripped.contains(".frame(width: scaledCardWidth, height: scaledCardHeight, alignment: .top)") {
            failures.append("Gate G-19: CapiPanelRootView must pin container frame with alignment: .top to prevent bottom-origin delete flash")
        }
        for bad in ["value: model.desiredPanelHeight", "value: model.desiredPanelWidth", "value: model.surfaceMode"] where rootStripped.contains(bad) {
            failures.append("Gate G-19: CapiPanelRootView must not animate '\(bad)' (collides with synchronous NSPanel resize)")
        }

        let wellStripped = stripSwiftCommentsPreservingLines(searchWellSource)
        for bad in ["value: model.isAgentComposeIntent", "value: trailingWellAction"] where wellStripped.contains(bad) {
            failures.append("Gate G-19: LauncherSearchWellView must not animate '\(bad)' (ghost overlaps tray/empty-match on delete)")
        }

        let launcherStripped = stripSwiftCommentsPreservingLines(launcherViewSource)
        for bad in ["value: model.launcherStageMode", "value: model.quickNotePayload"] where launcherStripped.contains(bad) {
            failures.append("Gate G-19: RootLauncherView must not animate '\(bad)' across top-pinned panel height changes")
        }

        let panelStripped = stripSwiftCommentsPreservingLines(panelSource)
        if let resizeRange = panelStripped.range(of: "func updateSizeKeepingTopCenter("),
           let nextFuncRange = panelStripped.range(of: "func updateHeightKeepingTopEdge(", range: resizeRange.upperBound..<panelStripped.endIndex)
        {
            let body = String(panelStripped[resizeRange.lowerBound..<nextFuncRange.lowerBound])
            if !body.contains("CATransaction.setDisableActions(true)") {
                failures.append("Gate G-19: LauncherPanel.updateSizeKeepingTopCenter must disable implicit CoreAnimation actions")
            }
            if body.contains("Task.sleep") {
                failures.append("Gate G-19: LauncherPanel.updateSizeKeepingTopCenter must not defer shrink via Task.sleep")
            }
            if let applyIdx = body.range(of: "self.zoomHostView.applyLayout(")?.lowerBound,
               let setFrameIdx = body.range(of: "self.setFrame(nextFrame")?.lowerBound
            {
                if applyIdx >= setFrameIdx {
                    failures.append("Gate G-19: LauncherPanel.updateSizeKeepingTopCenter must call zoomHostView.applyLayout BEFORE setFrame")
                }
            } else {
                failures.append("Gate G-19: LauncherPanel.updateSizeKeepingTopCenter must call both applyLayout and setFrame(nextFrame, display: true)")
            }
        } else {
            failures.append("Gate G-19: Unable to locate updateSizeKeepingTopCenter in LauncherPanel.swift")
        }

        let modelStripped = stripSwiftCommentsPreservingLines(modelSource)
        if modelStripped.contains("wasAgentIntent && trimmed.count >= 8") {
            failures.append("Gate G-19: CapiAppModel CJK backspace hysteresis must keep active compose until cleared, not drop at count < 8")
        }
        return failures
    }

    static func validateZeroJitterMotion(
        panelSource: String,
        modelSource: String,
        launcherViewSource: String
    ) -> [String] {
        var failures: [String] = []
        if panelSource.contains("animator().setFrame") {
            failures.append("AppKit bottom-left animator().setFrame causes vertical top-edge bounce; use top-pinned curtain resize")
        }
        if !modelSource.contains("static let canonicalLauncherIdleHeight") {
            failures.append("CapiAppModel must define a fixed canonicalLauncherIdleHeight to eliminate per-keystroke height jitter")
        }
        if let fnRange = modelSource.range(of: "func notifyDesiredPanelHeight()"),
           let bodyEnd = modelSource.range(of: "private func flushDesiredPanelSize()", range: fnRange.upperBound..<modelSource.endIndex)
        {
            let notifyBody = String(modelSource[fnRange.lowerBound..<bodyEnd.lowerBound])
            if notifyBody.contains("Task.yield()") {
                failures.append("notifyDesiredPanelHeight() must sync panel size synchronously on @MainActor instead of deferring 1 frame")
            }
        } else {
            failures.append("Could not locate notifyDesiredPanelHeight() in CapiAppModel.swift")
        }

        if launcherViewSource.contains("value: itemIDs") {
            failures.append("High-frequency keystroke filtering must not animate row diffs")
        }
        if launcherViewSource.contains("value: idleContentKind") {
            failures.append("Empty/filtered stage swap must not overlap rows via animated crossfade")
        }
        if launcherViewSource.contains("matchedGeometryEffect(id: \"launcherSel\"") {
            failures.append("Row highlight must update instantaneously without sluggish glide lag")
        }
        return failures
    }

    // MARK: - Gate U-6: 120fps Scroll Virtualization, Pre-Rasterized Icons & Hover Immunity

    func testScrollPerformanceArchitectureVirtualizationAndComplexity() throws {
        let launcherView = try readSource("Sources/Capi/Views/RootLauncherView.swift")
        let clipboardView = try readSource("Sources/Capi/Views/ClipboardHistoryView.swift")
        let iconCache = try readSource("Sources/Capi/System/AppActionService.swift")
        let failures = Self.validateScrollPerformance(
            launcherViewSource: launcherView,
            clipboardViewSource: clipboardView,
            iconCacheSource: iconCache
        )
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }

    static func validateScrollPerformance(
        launcherViewSource: String,
        clipboardViewSource: String,
        iconCacheSource: String
    ) -> [String] {
        var failures: [String] = []
        if !launcherViewSource.contains("LazyVStack(") {
            failures.append("RootLauncherView must virtualize live rows with LazyVStack")
        }
        if launcherViewSource.contains("appShortcutDigit(for:") {
            failures.append("Do not run O(N) appShortcutDigit lookup inside ForEach rows")
        }
        if launcherViewSource.contains("LauncherRowButtonBody") {
            failures.append("Launcher rows must stay stateless on hover during fast scroll")
        }
        if !launcherViewSource.contains("NSView.boundsDidChangeNotification") {
            failures.append("Launcher must suppress hover churn during scroll bounds changes")
        }
        if !launcherViewSource.contains("NSScrollView.didLiveScrollNotification") {
            failures.append("Launcher must suppress hover churn during live scroll")
        }
        if !launcherViewSource.contains("ScrollHoverTracker") {
            failures.append("RootLauncherView must isolate scroll/pointer timestamps in non-observable ScrollHoverTracker")
        }
        if launcherViewSource.contains("@State private var scrollHoverSuppressedUntil") {
            failures.append("Never store scroll-frame timestamps in @State (causes per-frame body invalidation)")
        }

        if !clipboardViewSource.contains("NSView.boundsDidChangeNotification") {
            failures.append("Clipboard must suppress hover churn during scroll bounds changes")
        }
        if !clipboardViewSource.contains("NSScrollView.didLiveScrollNotification") {
            failures.append("Clipboard must suppress hover churn during live scroll")
        }
        if !clipboardViewSource.contains("ScrollHoverTracker") {
            failures.append("ClipboardHistoryView must isolate scroll/pointer timestamps in non-observable ScrollHoverTracker")
        }
        if clipboardViewSource.contains("value: entryIDs") {
            failures.append("Clipboard scroll container must not wrap LazyVStack in animated entryIDs diffs")
        }
        if clipboardViewSource.contains("value: hoveredClipboardID") {
            failures.append("Clipboard scroll container must not wrap LazyVStack in animated hover diffs")
        }

        if !iconCacheSource.contains("NSBitmapImageRep") {
            failures.append("AppIconCache must pre-rasterize icons into bounded NSBitmapImageRep bitmaps")
        }
        if !iconCacheSource.contains("min(96") {
            failures.append("AppIconCache bitmap side must remain bounded <= 96px for 120fps scroll performance")
        }
        if !iconCacheSource.contains("func prewarm(") {
            failures.append("AppIconCache must support prewarming bundle icons off critical scroll frames")
        }
        return failures
    }

    // MARK: - Gate U-7: Zero Snapshot Control Divergence on Floating Glass Panels

    func testZeroSnapshotControlDivergenceOnFloatingPanels() throws {
        let floatingTargets = [
            "Sources/Capi/Views/RootLauncherView.swift",
            "Sources/Capi/Views/ClipboardHistoryView.swift",
            "Sources/Capi/Views/Assistant/MenuBarCockpitView.swift",
            "Sources/Capi/Views/Notification/CapiNotificationBanner.swift"
        ]
        var targetURLs = try floatingTargets.map { try Self.repoRootURL().appendingPathComponent($0) }
        targetURLs.append(contentsOf: try swiftFiles(under: "Sources/Capi/Views/Launcher"))

        for url in targetURLs {
            let content = try String(contentsOf: url, encoding: .utf8)
            XCTAssertFalse(
                content.contains(".capiSystemButton"),
                "Floating glass panel \(url.lastPathComponent) must use .capiGlassPillButton instead of .capiSystemButton snapshot-forked chrome"
            )
            XCTAssertFalse(
                content.contains("snapshotScopePill"),
                "Floating glass panel \(url.lastPathComponent) must not fork snapshot-only pills"
            )
        }
    }

    // MARK: - Gate G-3: Zero Raw Animation Literals in Views

    func testViewsContainZeroRawAnimationLiterals() throws {
        let viewFiles = try swiftFiles(under: "Sources/Capi/Views").map { url in
            (relPath: url.path, content: try String(contentsOf: url, encoding: .utf8))
        }
        let failures = Self.validateRawAnimations(viewFiles: viewFiles)
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }

    static func validateRawAnimations(viewFiles: [(relPath: String, content: String)]) -> [String] {
        var failures: [String] = []
        let pattern = #"\.(spring|easeInOut|easeOut|easeIn|linear|interpolatingSpring|bouncy|snappy|smooth)\("#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }

        for file in viewFiles {
            let range = NSRange(file.content.startIndex..<file.content.endIndex, in: file.content)
            let matches = regex.matches(in: file.content, range: range)
            if !matches.isEmpty {
                failures.append("Gate G-3 violation: raw Animation literal in \(file.relPath); route all view animations through CapiMotion")
            }
        }
        return failures
    }

    // MARK: - Gate U-8: Ad-Hoc TCC Accessibility Recovery, Warning Toast Contrast & Menu Bar Shortcuts

    func testAccessibilityTCCAndMenuBarShortcutContracts() throws {
        let pasteService = try readSource("Sources/Capi/System/PasteService.swift")
        let buildScript = try readSource("scripts/build_kooro.sh")
        let appModel = try readSource("Sources/Capi/State/CapiAppModel.swift")
        let rootView = try readSource("Sources/Capi/Views/CapiPanelRootView.swift")
        let appDelegate = try readSource("Sources/Capi/App/AppDelegate.swift")

        let failures = Self.validateTCCAndMenuBarShortcuts(
            pasteServiceSource: pasteService,
            buildScript: buildScript,
            appModelSource: appModel,
            panelRootViewSource: rootView,
            appDelegateSource: appDelegate
        )
        XCTAssertTrue(failures.isEmpty, "Gate U-8 failed:\n\(failures.joined(separator: "\n"))")
    }

    static func validateTCCAndMenuBarShortcuts(
        pasteServiceSource: String,
        buildScript: String,
        appModelSource: String,
        panelRootViewSource: String,
        appDelegateSource: String
    ) -> [String] {
        var failures: [String] = []

        for req in ["tccutil", "\"com.kooro.app\"", "isRunningUnderAutomatedTest", "AXIsProcessTrusted()"] {
            if !pasteServiceSource.contains(req) {
                failures.append("Gate U-8: PasteService.swift missing TCC ghost-entry guard '\(req)'")
            }
        }

        for req in ["OLD_CDHASH", "NEW_CDHASH", "tccutil reset Accessibility com.kooro.app", "lsregister -u"] {
            if !buildScript.contains(req) {
                failures.append("Gate U-8: build_kooro.sh missing ad-hoc CDHash TCC cleanup '\(req)'")
            }
        }

        for req in ["\"com.apple.accessibility.api\"", "enum LauncherToastStyle", "func effectiveWindowSnapBinding("] {
            if !appModelSource.contains(req) {
                failures.append("Gate U-8: CapiAppModel.swift missing permission/snap contract '\(req)'")
            }
        }

        for req in ["\"exclamationmark.triangle.fill\"", "statusToastStyle == .warning"] {
            if !panelRootViewSource.contains(req) {
                failures.append("Gate U-8: CapiPanelRootView.swift must distinguish warning toasts via '\(req)'")
            }
        }

        for req in ["func buildStatusBarContextMenu() -> NSMenu", "applyMenuShortcut", "windowSnapSubmenu", "keyEquivalent: \"m\"", "keyEquivalent: \",\"", "keyEquivalent: \"q\""] {
            if !appDelegateSource.contains(req) {
                failures.append("Gate U-8: AppDelegate.swift missing menu bar shortcut contract '\(req)'")
            }
        }

        return failures
    }

    // MARK: - Gate G-18: Zero Duplicate Loading Indicators & Pixel-Centered Single-Line Inputs

    func testSingleLoadingAndInputVerticalAlignmentGate() throws {
        let cockpit = try readSource("Sources/Capi/Views/Assistant/MenuBarCockpitView.swift")
        let expandingComposer = try readSource("Sources/Capi/Views/ExpandingComposerField.swift")
        let searchField = try readSource("Sources/Capi/Views/SearchTextField.swift")
        let viewFiles = try swiftFiles(under: "Sources/Capi/Views").map { url in
            (path: url.path, source: try String(contentsOf: url, encoding: .utf8))
        }

        let failures = Self.validateSingleLoadingAndInputAlignment(
            cockpitSource: cockpit,
            expandingComposerSource: expandingComposer,
            searchFieldSource: searchField,
            viewFiles: viewFiles
        )
        XCTAssertTrue(failures.isEmpty, "Gate G-18 failed:\n\(failures.joined(separator: "\n"))")
    }

    static func validateSingleLoadingAndInputAlignment(
        cockpitSource: String,
        expandingComposerSource: String,
        searchFieldSource: String,
        viewFiles: [(path: String, source: String)]
    ) -> [String] {
        var failures: [String] = []
        let cockpitStripped = stripSwiftCommentsPreservingLines(cockpitSource)

        // 1. Single-source-of-truth loading in MenuBarCockpitView
        if !cockpitStripped.contains("backgroundOnlyWorkers") || !cockpitStripped.contains("streamingInlineWorker") {
            failures.append("Gate G-18: MenuBarCockpitView must filter out streamingInlineWorker via backgroundOnlyWorkers to prevent duplicate loading cards")
        }
        if cockpitStripped.contains("!resolvedActiveWorkers.isEmpty") || cockpitStripped.contains("ForEach(resolvedActiveWorkers)") {
            failures.append("Gate G-18: MenuBarCockpitView activeWorkersStrip must iterate backgroundOnlyWorkers instead of resolvedActiveWorkers")
        }
        for badFiller in ["正在 Auto 权限下读取记忆并执行推理", "Kooro 正在思考与输出"] {
            if cockpitSource.contains(badFiller) {
                failures.append("Gate G-18: Forbidden duplicate/filler loading copy '\(badFiller)' in MenuBarCockpitView")
            }
        }

        // 2. Cockpit composer HStack vertical alignment & single-line threshold
        if !cockpitStripped.contains("HStack(alignment: isSingleLineComposer ? .center : .bottom") {
            failures.append("Gate G-18: MenuBarCockpitView composer HStack must use alignment: isSingleLineComposer ? .center : .bottom")
        }
        if let expandingIdx = cockpitStripped.range(of: "ExpandingComposerField(")?.lowerBound {
            let startIdx = cockpitStripped.index(expandingIdx, offsetBy: -140, limitedBy: cockpitStripped.startIndex) ?? cockpitStripped.startIndex
            let prefixWindow = String(cockpitStripped[startIdx..<expandingIdx])
            if prefixWindow.contains("HStack(alignment: .bottom") {
                failures.append("Gate G-18: MenuBarCockpitView bottomComposerSection must not hardcode HStack(alignment: .bottom) for single-line ExpandingComposerField")
            }
        }

        // 3. ExpandingComposerField optical baseline centering in both typingAttributes & placeholder draw
        let composerStripped = stripSwiftCommentsPreservingLines(expandingComposerSource)
        if !composerStripped.contains("opticalBaselineOffset") {
            failures.append("Gate G-18: CapiComposerTextView in ExpandingComposerField.swift must compute opticalBaselineOffset")
        }
        let baselineCount = composerStripped.components(separatedBy: ".baselineOffset: opticalBaselineOffset").count - 1
        if baselineCount < 2 {
            failures.append("Gate G-18: CapiComposerTextView must apply .baselineOffset: opticalBaselineOffset in both typingAttributes and draw(_:) placeholder (found \(baselineCount) uses)")
        }

        // 4. SearchTextField vertically centered cell class
        let searchStripped = stripSwiftCommentsPreservingLines(searchFieldSource)
        for req in ["class CapiCenteredTextFieldCell", "drawingRect(forBounds:", "edit(", "select(", "CapiCenteredTextFieldCell.self"] {
            if !searchStripped.contains(req) {
                failures.append("Gate G-18: SearchTextField.swift missing vertically centered NSTextFieldCell requirement '\(req)'")
            }
        }

        // 5. Across all Views: forbid phantom single-branch conditional wrapper stacks inside non-zero spaced stacks
        for file in viewFiles {
            let clean = stripSwiftCommentsPreservingLines(file.source)
            for hit in findPhantomWrapperStacksInSpacedParents(in: clean) {
                failures.append("Gate G-18: Phantom empty conditional wrapper '\(hit.childKind)' inside spaced '\(hit.parentKind)' at \(file.path):\(hit.line) injects asymmetric gap")
            }
        }

        return failures
    }

    private struct PhantomWrapperHit {
        let parentKind: String
        let childKind: String
        let line: Int
    }

    private static func findPhantomWrapperStacksInSpacedParents(in source: String) -> [PhantomWrapperHit] {
        let chars = Array(source)
        let n = chars.count
        var hits: [PhantomWrapperHit] = []

        func isIdentChar(_ c: Character) -> Bool {
            c.isLetter || c.isNumber || c == "_"
        }

        func lineNumber(at idx: Int) -> Int {
            var line = 1
            for k in 0..<min(idx, n) where chars[k] == "\n" { line += 1 }
            return line
        }

        func matchStack(at idx: Int) -> (kind: String, args: String, bodyStart: Int, bodyEnd: Int, afterClose: Int)? {
            for kind in ["VStack", "HStack", "ZStack"] {
                let tok = Array(kind)
                guard idx + tok.count <= n,
                      (0..<tok.count).allSatisfy({ chars[idx + $0] == tok[$0] })
                else { continue }
                let prevOk = (idx == 0) || (!isIdentChar(chars[idx - 1]) && chars[idx - 1] != ".")
                guard prevOk else { continue }
                var j = idx + tok.count
                guard j >= n || !isIdentChar(chars[j]) else { continue }
                while j < n && chars[j].isWhitespace { j += 1 }
                var args = ""
                if j < n && chars[j] == "(" {
                    let argEnd = skipBalanced(in: chars, from: j, open: "(", close: ")")
                    args = String(chars[(j + 1)..<max(j + 1, argEnd - 1)])
                    j = argEnd
                    while j < n && chars[j].isWhitespace { j += 1 }
                }
                if j < n && chars[j] == "{" {
                    let bodyEnd = skipBalanced(in: chars, from: j, open: "{", close: "}")
                    return (kind, args, j + 1, max(j + 1, bodyEnd - 1), bodyEnd)
                }
            }
            return nil
        }

        func isZeroSpacingArgs(_ args: String) -> Bool {
            args.range(of: #"\bspacing\s*:\s*0(?:\.0+)?(?=\s*(?:,|$))"#, options: .regularExpression) != nil
        }

        func isSingleBranchConditionalOnly(bodyStart: Int, bodyEnd: Int) -> Bool {
            var k = bodyStart
            while k < bodyEnd && chars[k].isWhitespace { k += 1 }
            guard k + 2 < bodyEnd, chars[k] == "i", chars[k + 1] == "f" else { return false }
            let afterIf = chars[k + 2]
            guard afterIf.isWhitespace || afterIf == "(" else { return false }
            var cursor = k + 2
            while cursor < bodyEnd {
                let c = chars[cursor]
                if c == "\"" {
                    cursor = skipQuotedString(in: chars, from: cursor)
                    continue
                }
                if c == "{" {
                    break
                }
                cursor += 1
            }
            guard cursor < bodyEnd, chars[cursor] == "{" else { return false }
            var tail = skipBalanced(in: chars, from: cursor, open: "{", close: "}")
            while tail < bodyEnd && chars[tail].isWhitespace { tail += 1 }
            return tail >= bodyEnd
        }

        func scanDirectChildren(ofParentKind parentKind: String, from bodyStart: Int, to bodyEnd: Int) {
            var k = bodyStart
            while k < bodyEnd {
                let c = chars[k]
                if c == "\"" {
                    k = skipQuotedString(in: chars, from: k)
                    continue
                }
                if c == "{" {
                    k = skipBalanced(in: chars, from: k, open: "{", close: "}")
                    continue
                }
                if c == "V" || c == "H" || c == "Z", let stack = matchStack(at: k) {
                    if isSingleBranchConditionalOnly(bodyStart: stack.bodyStart, bodyEnd: stack.bodyEnd) {
                        hits.append(PhantomWrapperHit(parentKind: parentKind, childKind: stack.kind, line: lineNumber(at: k)))
                    }
                    k = stack.afterClose
                    continue
                }
                k += 1
            }
        }

        var i = 0
        while i < n {
            if chars[i] == "\"" {
                i = skipQuotedString(in: chars, from: i)
                continue
            }
            if (chars[i] == "V" || chars[i] == "H"), let stack = matchStack(at: i) {
                if !isZeroSpacingArgs(stack.args) {
                    scanDirectChildren(ofParentKind: stack.kind, from: stack.bodyStart, to: stack.bodyEnd)
                }
            }
            i += 1
        }
        return hits
    }

    // MARK: - Gate G-20: Zero Self-Explanatory Meta-UI & Conversational Personal Agent UX

    func testZeroSelfExplanatoryMetaUIAndConversationalFastStageGate() throws {
        let root = try Self.repoRootURL()
        var viewSources: [String: String] = [:]
        for fileURL in try swiftFiles(under: "Sources/Capi/Views") {
            let prefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
            let rel = fileURL.path.hasPrefix(prefix) ? String(fileURL.path.dropFirst(prefix.count)) : fileURL.lastPathComponent
            viewSources[rel] = try String(contentsOf: fileURL, encoding: .utf8)
        }
        let modelSource = try readSource("Sources/Capi/State/CapiAppModel.swift")

        let failures = Self.validatePersonalAgentConversationalStageAndZeroExplanatoryUI(
            viewSources: viewSources,
            modelSource: modelSource
        )
        XCTAssertTrue(failures.isEmpty, "Gate G-20 failed:\n\(failures.joined(separator: "\n"))")
    }

    static func validatePersonalAgentConversationalStageAndZeroExplanatoryUI(
        viewSources: [String: String],
        modelSource: String
    ) -> [String] {
        var failures: [String] = []
        let forbiddenMetaStrings = [
            "正在流式生成",
            "正在思考…",
            "正在输出…",
            "条本地记录",
            "本地记忆库",
            "本地记忆速答",
            "实时输出流",
            "只读采样分析中"
        ]

        for (relPath, raw) in viewSources.sorted(by: { $0.key < $1.key }) {
            let clean = stripSwiftCommentsPreservingLines(raw)
            for bad in forbiddenMetaStrings where clean.contains(bad) {
                failures.append("Gate G-20: Self-explanatory meta-UI string '\(bad)' forbidden in \(relPath)")
            }
        }

        let cleanModel = stripSwiftCommentsPreservingLines(modelSource)
        if !cleanModel.contains("launcherAgentRoute: LauncherAgentRoute = .fastAnswer") {
            failures.append("Gate G-20: CapiAppModel must default launcherAgentRoute to .fastAnswer so plain Return answers inline immediately")
        }
        if !cleanModel.contains("fastConversationHistory") {
            failures.append("Gate G-20: CapiAppModel must retain fastConversationHistory for multi-turn conversational follow-ups")
        }

        let searchWellClean = stripSwiftCommentsPreservingLines(
            viewSources["Sources/Capi/Views/Launcher/LauncherSearchWellView.swift"] ?? ""
        )
        if let fastIdx = searchWellClean.range(of: "route: .fastAnswer")?.lowerBound,
           let bgIdx = searchWellClean.range(of: "route: .background")?.lowerBound,
           bgIdx < fastIdx
        {
            failures.append("Gate G-20: LauncherSearchWellView routeSelectorGroup must place .fastAnswer (快答) first before .background (后台)")
        } else if searchWellClean.range(of: "route: .fastAnswer") == nil || searchWellClean.range(of: "route: .background") == nil {
            failures.append("Gate G-20: LauncherSearchWellView missing .fastAnswer / .background route pills")
        }
        if !searchWellClean.contains("isFastFollowUpComposer") {
            failures.append("Gate G-20: LauncherSearchWellView must switch to compact bottom follow-up bar (isFastFollowUpComposer) in .fast stage")
        }

        let rootClean = stripSwiftCommentsPreservingLines(
            viewSources["Sources/Capi/Views/RootLauncherView.swift"] ?? ""
        )
        if let stageRange = rootClean.range(of: "LauncherFastStageView("),
           let wellRange = rootClean.range(of: "LauncherSearchWellView(")
        {
            if stageRange.lowerBound > wellRange.lowerBound {
                failures.append("Gate G-20: RootLauncherView must place LauncherFastStageView above LauncherSearchWellView (bottom follow-up bar, chronological thread)")
            }
        } else {
            failures.append("Gate G-20: RootLauncherView missing LauncherFastStageView or LauncherSearchWellView")
        }

        let detailClean = stripSwiftCommentsPreservingLines(
            viewSources["Sources/Capi/Views/Launcher/LauncherStageDetailViews.swift"] ?? ""
        )
        if detailClean.contains("shimmerSkeleton") || detailClean.contains("skeletonBar") {
            failures.append("Gate G-20: LauncherFastStageView must keep the user question visible with a calm breathing cursor instead of shimmerSkeleton boxes")
        }
        if let fastIdx = detailClean.range(of: "struct LauncherFastStageView")?.lowerBound {
            let fastEnd = detailClean.range(of: "struct LauncherRecallStageView")?.lowerBound ?? detailClean.endIndex
            let fastSection = fastIdx < fastEnd ? String(detailClean[fastIdx..<fastEnd]) : String(detailClean[fastIdx...])
            if fastSection.contains("ScrollableOrFitMarkdownCard(") || fastSection.contains("stageCardFill(resolvedSurface.cardBg") {
                failures.append("Gate G-20: LauncherFastStageView must render response prose directly on single-sheet L1 glass (zero inner box-in-box ScrollableOrFitMarkdownCard)")
            }
        }

        return failures
    }

    // MARK: - Gate G-21: Grok Bot Agent Loading & Apple macOS 26 Liquid Glass Morphing

    func testGrokAgentLoadingAndAppleLiquidGlassMorphGate() throws {
        let theme = try readSource("Sources/Capi/Theme/LauncherSurfaceTheme.swift")
        let mascotController = try readSource("Sources/Capi/Views/Mascot/MascotController.swift")
        let detailStage = try readSource("Sources/Capi/Views/Launcher/LauncherStageDetailViews.swift")
        let appModel = try readSource("Sources/Capi/State/CapiAppModel.swift")

        let failures = Self.validateGrokLoadingAndLiquidGlassMorph(
            themeSource: theme,
            mascotControllerSource: mascotController,
            detailStageSource: detailStage,
            appModelSource: appModel
        )
        XCTAssertTrue(failures.isEmpty, "Gate G-21 failed:\n\(failures.joined(separator: "\n"))")
    }

    static func validateGrokLoadingAndLiquidGlassMorph(
        themeSource: String,
        mascotControllerSource: String,
        detailStageSource: String,
        appModelSource: String
    ) -> [String] {
        var failures: [String] = []

        let themeClean = stripSwiftCommentsPreservingLines(themeSource)
        for req in ["GlassEffectContainer(", ".glassEffectID(", ".glassEffectTransition("] {
            if !themeClean.contains(req) {
                failures.append("Gate G-21: LauncherSurfaceTheme must use native macOS 26 Liquid Glass morph API '\(req)'")
            }
        }

        let mascotClean = stripSwiftCommentsPreservingLines(mascotControllerSource)
        if let activeRange = mascotClean.range(of: "let hasActiveTimeline"),
           let checkRange = mascotClean.range(of: "if !hasActiveTimeline", range: activeRange.upperBound..<mascotClean.endIndex)
        {
            let slice = String(mascotClean[activeRange.lowerBound..<checkRange.lowerBound])
            if !slice.contains("behaviorContext.stage == .fastLoading") {
                failures.append("Gate G-21: MascotController hasActiveTimeline must keep .fastLoading stage animating continuously until answer settles")
            }
        } else {
            failures.append("Gate G-21: Unable to locate hasActiveTimeline in MascotController.swift")
        }

        let detailClean = stripSwiftCommentsPreservingLines(detailStageSource)
        if !detailClean.contains("struct FastGrokLoadingPulseView") {
            failures.append("Gate G-21: LauncherStageDetailViews must define FastGrokLoadingPulseView (4-node Grok wave pill)")
        }
        if !detailClean.contains("FastThreadIntrinsicHeightKey") || detailClean.contains("let shouldHugCompact = model.fastConversationHistory.isEmpty") {
            failures.append("Gate G-21: LauncherFastStageView must measure intrinsic thread height dynamically across multi-turn follow-ups via FastThreadIntrinsicHeightKey")
        }
        if let preRange = detailClean.range(of: "isPreTokenBeat {"),
           let elseRange = detailClean.range(of: "} else {", range: preRange.upperBound..<detailClean.endIndex)
        {
            let preBody = String(detailClean[preRange.upperBound..<elseRange.lowerBound])
            if !preBody.contains("FastGrokLoadingPulseView(") || preBody.contains("FastStreamCaretView(") {
                failures.append("Gate G-21: isPreTokenBeat must render FastGrokLoadingPulseView instead of a bare vertical stick caret")
            }
        } else {
            failures.append("Gate G-21: Unable to locate isPreTokenBeat branch in LauncherStageDetailViews.swift")
        }

        let modelClean = stripSwiftCommentsPreservingLines(appModelSource)
        if !modelClean.contains("var fastTurnGeneration") {
            failures.append("Gate G-21: CapiAppModel must expose fastTurnGeneration for CapiMotion Liquid Glass turn transitions")
        }
        if !modelClean.contains("!wasAlreadyInFastStage") {
            failures.append("Gate G-21: CapiAppModel.answerInlineInLauncher must preserve measuredLauncherStageHeight across continuous follow-up turns")
        }

        return failures
    }

    // MARK: - Gate G-22: Optical Liquid Glass Standard (`liquidglassdesign.com`) & 1:1 Mascot Parity

    func testLiquidGlassOpticalStandardAndMascotParityGate() throws {
        let higDoc = try readSource("Sources/Capi/Theme/LIQUID_GLASS_HIG_STANDARD.md")
        let detailStage = try readSource("Sources/Capi/Views/Launcher/LauncherStageDetailViews.swift")
        let mascotController = try readSource("Sources/Capi/Views/Mascot/MascotController.swift")

        let failures = Self.validateOpticalLiquidGlassStandardAndMascotParity(
            higDoc: higDoc,
            detailStageSource: detailStage,
            mascotControllerSource: mascotController
        )
        XCTAssertTrue(failures.isEmpty, "Gate G-22 failed:\n\(failures.joined(separator: "\n"))")
    }

    static func validateOpticalLiquidGlassStandardAndMascotParity(
        higDoc: String,
        detailStageSource: String,
        mascotControllerSource: String
    ) -> [String] {
        var failures: [String] = []

        for req in ["liquidglassdesign.com", "G-22", "refract(", "sdSuperellipse"] {
            if !higDoc.contains(req) {
                failures.append("Gate G-22: LIQUID_GLASS_HIG_STANDARD.md must document optical standard token '\(req)'")
            }
        }

        let detailClean = stripSwiftCommentsPreservingLines(detailStageSource)
        if let start = detailClean.range(of: "struct FastStageMascotAvatarView")?.lowerBound,
           let end = detailClean.range(of: "private struct FastGrokLoadingPulseView", range: start..<detailClean.endIndex)?.lowerBound
        {
            let slice = String(detailClean[start..<end])
            if slice.contains("Circle(") || slice.contains("strokeBorder") {
                failures.append("Gate G-22: FastStageMascotAvatarView must render bare TitaniumMascotView without a blue Circle() halo")
            }
        } else {
            failures.append("Gate G-22: Unable to locate FastStageMascotAvatarView in LauncherStageDetailViews.swift")
        }

        let mascotClean = stripSwiftCommentsPreservingLines(mascotControllerSource)
        if let flStart = mascotClean.range(of: "case .fastLoading:")?.lowerBound,
           let flEnd = mascotClean.range(of: "case .fastSettled", range: flStart..<mascotClean.endIndex)?.lowerBound
        {
            let flSlice = String(mascotClean[flStart..<flEnd])
            if let regex = try? NSRegularExpression(pattern: #"targetSquint\s*=\s*([0-9]*\.?[0-9]+)"#) {
                let ns = flSlice as NSString
                for match in regex.matches(in: flSlice, range: NSRange(location: 0, length: ns.length)) {
                    let val = Double(ns.substring(with: match.range(at: 1))) ?? 0
                    if val >= 0.40 {
                        failures.append("Gate G-22: MascotController .fastLoading targetSquint=\(val) >= 0.40 crushes pill eyes; keep <= 0.35")
                    }
                }
            }
        } else {
            failures.append("Gate G-22: Unable to locate case .fastLoading in MascotController.swift")
        }

        return failures
    }

    // MARK: - Gate G-24: Live App Directory Discovery & Forked Bundle-ID Resilience

    func testGateG24_LiveAppDirectoryMonitoringSummonRescanAndForkBundleIDPreservation() throws {
        let modelSrc = try readSource("Sources/Capi/State/CapiAppModel.swift")
        let scannerSrc = try readSource("Sources/CapiCore/Apps/AppScanner.swift")
        let watcherSrc = try readSource("Sources/CapiCore/Apps/AppDirectoryWatcher.swift")
        let actionSrc = try readSource("Sources/Capi/System/AppActionService.swift")

        let failures = Self.validateLiveAppDiscoveryContract(
            modelSource: modelSrc,
            scannerSource: scannerSrc,
            watcherSource: watcherSrc,
            actionServiceSource: actionSrc
        )
        XCTAssertTrue(failures.isEmpty, "Gate G-24 failed:\n\(failures.joined(separator: "\n"))")
    }

    static func validateLiveAppDiscoveryContract(
        modelSource: String,
        scannerSource: String,
        watcherSource: String,
        actionServiceSource: String
    ) -> [String] {
        var failures: [String] = []
        let modelClean = stripSwiftCommentsPreservingLines(modelSource)
        let scannerClean = stripSwiftCommentsPreservingLines(scannerSource)
        let watcherClean = stripSwiftCommentsPreservingLines(watcherSource)
        let actionClean = stripSwiftCommentsPreservingLines(actionServiceSource)

        for req in [
            "AppDirectoryWatcher",
            "rescanApplicationsIfChangedAsync",
            "directoryFingerprint()",
            "bundleIDCounts",
            "activationPolicy == .regular"
        ] {
            if !modelClean.contains(req) {
                failures.append("Gate G-24: CapiAppModel.swift missing live app discovery contract '\(req)'")
            }
        }
        for req in [
            "func directoryFingerprint()",
            "seenResolvedPaths",
            "seenBundleIDNames",
            "/System/Cryptexes/App/System/Applications"
        ] {
            if !scannerClean.contains(req) {
                failures.append("Gate G-24: AppScanner.swift missing requirement '\(req)'")
            }
        }
        if scannerClean.contains("item.bundleIdentifier?.lowercased() ?? resolvedPath.lowercased()") {
            failures.append("Gate G-24: AppScanner.swift must not drop distinct apps sharing CFBundleIdentifier")
        }
        if !watcherClean.contains("O_EVTONLY") || !watcherClean.contains("makeFileSystemObjectSource") {
            failures.append("Gate G-24: AppDirectoryWatcher.swift must use kernel O_EVTONLY DispatchSource instead of polling")
        }
        if let firstURL = actionClean.range(of: "bundleURL?.standardizedFileURL == url")?.lowerBound,
           let firstBID = actionClean.range(of: "bundleIdentifier == bundleID")?.lowerBound,
           firstBID < firstURL
        {
            failures.append("Gate G-24: AppActionService.findRunningApplication must prioritize exact bundleURL over bundleIdentifier")
        }
        return failures
    }
}
