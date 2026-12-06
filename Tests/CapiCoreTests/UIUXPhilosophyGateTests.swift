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

    private func occurrences(of needle: String, in haystack: String) -> Int {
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
        let mascot = try readSource("Sources/Capi/Views/Mascot/MascotRenderer.swift")
        XCTAssertTrue(mascot.contains("0xECEAE3"), "Locked Titanium Mascot highlight hex 0xECEAE3 missing")
        XCTAssertTrue(mascot.contains("0xD1CDC4"), "Locked Titanium Mascot midtone hex 0xD1CDC4 missing")
        XCTAssertTrue(mascot.contains("0x9B978E"), "Locked Titanium Mascot side fill hex 0x9B978E missing")
        XCTAssertTrue(mascot.contains("0x161817"), "Locked Titanium Mascot solid eye hex 0x161817 missing")
        XCTAssertTrue(mascot.contains("dash:"), "Locked Titanium Mascot dashed construction seams missing")

        let buildScript = try readSource("scripts/build_kooro.sh")
        XCTAssertTrue(buildScript.contains("Kooro.app"), "build_kooro.sh must package Kooro.app")
        XCTAssertTrue(buildScript.contains("com.kooro.app"), "build_kooro.sh must use bundle ID com.kooro.app")

        // Lock ⌘⌘ (Double Command) as Kooro's canonical core Launcher entry in docs & standards
        let agentsDoc = try readSource("AGENTS.md")
        let higDoc = try readSource("Sources/Capi/Theme/LIQUID_GLASS_HIG_STANDARD.md")
        for doc in [agentsDoc, higDoc] {
            XCTAssertTrue(doc.contains("⌘⌘"), "Canonical core Launcher trigger ⌘⌘ must be locked in AGENTS.md / LIQUID_GLASS_HIG_STANDARD.md")
            XCTAssertFalse(doc.contains("⌥Space Spotlight"), "Forbidden launcher trigger ⌥Space Spotlight found; core entry is ⌘⌘")
            XCTAssertFalse(doc.contains("⌥Space 启动器"), "Forbidden launcher trigger ⌥Space 启动器 found; core entry is ⌘⌘")
        }

        for fileURL in try swiftFiles(under: "Sources") {
            let content = try String(contentsOf: fileURL, encoding: .utf8)
            XCTAssertFalse(
                content.contains("Capibara"),
                "User-facing 'Capibara' naming regression found in \(fileURL.path)"
            )
        }
    }

    // MARK: - Gate U-2: Keyboard-First Product Philosophy

    func testKeyboardFirstPhilosophyForbidsMouseNagBars() throws {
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
            "毫秒检索"
        ]
        for dir in ["Sources/Capi/Views", "Sources/Capi/State"] {
            for fileURL in try swiftFiles(under: dir) {
                let content = try String(contentsOf: fileURL, encoding: .utf8)
                for symbol in forbiddenSymbols {
                    XCTAssertFalse(
                        content.contains(symbol),
                        "Keyboard-First violation '\(symbol)' found in \(fileURL.path)"
                    )
                }
            }
        }

        let launcherViewFiles = try swiftFiles(under: "Sources/Capi/Views/Launcher")
        let interactiveFiles = try [
            "Sources/Capi/Views/RootLauncherView.swift",
            "Sources/Capi/Views/ExpandingComposerField.swift",
            "Sources/Capi/Views/ClipboardHistoryView.swift",
            "Sources/Capi/Views/ActionsPopoverView.swift",
            "Sources/Capi/Views/Assistant/MenuBarCockpitView.swift"
        ].map { try Self.repoRootURL().appendingPathComponent($0) } + launcherViewFiles

        for fileURL in interactiveFiles {
            let stripped = Self.stripSwiftCommentsPreservingLines(try String(contentsOf: fileURL, encoding: .utf8))
            XCTAssertFalse(
                stripped.contains(".onTapGesture"),
                "Interactive elements in \(fileURL.lastPathComponent) must use keyboard-accessible Button controls, never .onTapGesture"
            )
            XCTAssertFalse(
                stripped.contains("TapGesture("),
                "Interactive elements in \(fileURL.lastPathComponent) must not use raw TapGesture("
            )
            XCTAssertFalse(
                stripped.contains(".onLongPressGesture"),
                "Interactive elements in \(fileURL.lastPathComponent) must not hide functionality behind .onLongPressGesture"
            )
            XCTAssertFalse(
                stripped.contains("allowsHitTesting(isHovered") || stripped.contains("allowsHitTesting(hover"),
                "Interactive elements in \(fileURL.lastPathComponent) must not gate hit-testing on mouse hover"
            )
        }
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

        let validKeyTokens = ["↵", "Esc", "Tab", "⌫", "⌘", "⌃", "⌥", "⇧", "↑", "↓"]
        let bindingArgRegex = try NSRegularExpression(
            pattern: #"(?:\.capiKeyboardBinding\(|shortcut:\s*)"([^"]+)""#
        )
        let stringLiteralRegex = try NSRegularExpression(pattern: #""([^"\\]*(?:\\.[^"\\]*)*)""#)
        let hoverIfButtonRegex = try NSRegularExpression(
            pattern: #"if\s+(?:isHovered|hovered)\b[^\{]*\{[^\}]*\bButton\b"#,
            options: [.dotMatchesLineSeparators]
        )

        var totalButtonsAudited = 0
        var totalBindingsChecked = 0

        for relPath in keyboardSurfacePaths {
            let raw = try readSource(relPath)
            let stripped = Self.stripSwiftCommentsPreservingLines(raw)

            XCTAssertFalse(
                stripped.contains("点击"),
                "Zero Mouse-Only violation: '点击' found in \(relPath); keep copy keyboard-first"
            )

            let nsStripped = stripped as NSString
            let fullRange = NSRange(location: 0, length: nsStripped.length)
            for match in stringLiteralRegex.matches(in: stripped, range: fullRange) {
                let literal = nsStripped.substring(with: match.range(at: 1))
                XCTAssertFalse(
                    literal.contains("Click") || literal.contains("click"),
                    "Zero Mouse-Only violation: mouse click wording '\(literal)' in \(relPath)"
                )
            }

            XCTAssertEqual(
                hoverIfButtonRegex.numberOfMatches(in: stripped, range: fullRange),
                0,
                "Hover-gated Button found in \(relPath); controls must remain keyboard-reachable without mouse hover"
            )

            let sanitized = Self.blankContextMenuBlocks(in: stripped)
            let buttons = Self.extractStandaloneButtonsAndModifierChains(in: sanitized)

            if relPath == "Sources/Capi/Views/Launcher/LauncherStageDetailViews.swift" {
                XCTAssertEqual(
                    buttons.count,
                    0,
                    "LauncherStageDetailViews.swift must have 0 standalone Buttons; replace mouse-guiding stage pills with passive StageKeycapFooterBar hints"
                )
            } else {
                XCTAssertGreaterThan(buttons.count, 0, "Expected at least one Button in \(relPath)")
            }

            if relPath == "Sources/Capi/Views/Launcher/LauncherSearchWellView.swift"
                || relPath == "Sources/Capi/Views/ClipboardHistoryView.swift"
            {
                XCTAssertFalse(
                    stripped.contains("\"chevron.left\""),
                    "Mouse-guiding chevron.left back button is forbidden in \(relPath); use Esc passive keycap hint"
                )
                XCTAssertFalse(
                    stripped.contains("\"arrow.left\""),
                    "Mouse-guiding arrow.left back button is forbidden in \(relPath); use Esc passive keycap hint"
                )
            }

            for btn in buttons {
                totalButtonsAudited += 1
                XCTAssertTrue(
                    btn.source.contains(".capiKeyboardBinding("),
                    "Mouse-Only Button at \(relPath):\(btn.line) lacks .capiKeyboardBinding(\"...\") keyboard shortcut contract"
                )
            }

            for match in bindingArgRegex.matches(in: stripped, range: fullRange) {
                let shortcutArg = nsStripped.substring(with: match.range(at: 1))
                totalBindingsChecked += 1
                XCTAssertTrue(
                    validKeyTokens.contains(where: { shortcutArg.contains($0) }),
                    "Declared shortcut '\(shortcutArg)' in \(relPath) must include a valid keyboard token (\(validKeyTokens.joined(separator: ", ")))"
                )
            }
        }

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
        XCTAssertTrue(
            modelSource.contains("func handlePanelKeyCommand("),
            "CapiAppModel must centralize keyboard shortcuts in handlePanelKeyCommand(...)"
        )
        for requiredCase in ["toggleRoute", "cycleEngine", "cycleModel", "cycleEffort", "stopWorker", "approvePending", "ignorePending", "guardrailPending", "saveRecallMemory", "markRead", "openPrivacy"] {
            XCTAssertTrue(
                modelSource.contains("\"\(requiredCase)\""),
                "Universal ⌘K contextual action '\(requiredCase)' missing from CapiAppModel.swift"
            )
        }

        // Every ContextualAction in ⌘K menu MUST declare a non-empty keyboard shortcut badge.
        let emptyContextualShortcutRegex = try NSRegularExpression(
            pattern: #"ContextualAction\([^\)]*shortcut:\s*"""#,
            options: [.dotMatchesLineSeparators]
        )
        let modelStripped = Self.stripSwiftCommentsPreservingLines(modelSource)
        let modelRange = NSRange(location: 0, length: (modelStripped as NSString).length)
        XCTAssertEqual(
            emptyContextualShortcutRegex.numberOfMatches(in: modelStripped, range: modelRange),
            0,
            "Found ContextualAction with empty literal shortcut:\"\"; every ⌘K item must advertise a keyboard shortcut"
        )
    }

    // MARK: - Swift AST / Balanced-Brace Scanner Helpers

    private static func stripSwiftCommentsPreservingLines(_ source: String) -> String {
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
                    // Consume primary trailing closure + labelled closures (`label: { ... }`)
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
                    // Consume chained `.modifier(...)` / `.modifier { ... }`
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
        XCTAssertTrue(
            panelSource.contains("self.hasShadow = false"),
            "LauncherPanel must disable AppKit WindowServer shadow when using shadowGutter glass shadows"
        )
        XCTAssertFalse(
            panelSource.contains("self.hasShadow = true"),
            "Setting LauncherPanel.hasShadow = true causes macOS WindowServer 1pt solid black rim around glass shadows"
        )
    }

    // MARK: - Gate U-4: Native macOS 26 Spotlight Single-Sheet Glass & Controls

    func testSpotlightSingleSheetNoBoxInBoxOrLegacySegmentedControls() throws {
        let header = try readSource("Sources/Capi/Views/Launcher/LauncherSearchWellView.swift")
        XCTAssertFalse(header.contains("wellBackgroundShape"), "LauncherSearchWellView must sit directly on primary glass shell without nested well box")
        XCTAssertFalse(header.contains("wellStrokeShape"), "LauncherSearchWellView must not draw a nested search-well stroke frame")
        XCTAssertFalse(header.contains(".pickerStyle(.segmented)"), "Row 2 route selector must use native Spotlight capsule pills, not AppKit segmented blue chrome")
        XCTAssertFalse(header.contains(".menuIndicator(.visible)"), "Row 2 menus must use unified spotlightMenuPill indicators")
        XCTAssertFalse(
            header.contains(".menuStyle(.borderlessButton)"),
            "SwiftUI Menu .borderlessButton strips capsule fills on Liquid Glass; use spotlightMenuPill Button + native NSMenu"
        )
        XCTAssertLessThanOrEqual(
            occurrences(of: "prominent: true", in: header),
            1,
            "Apple HIG allows at most ONE prominent accent control on LauncherSearchWellView"
        )

        var floatingPanels = try [
            "Sources/Capi/Views/RootLauncherView.swift",
            "Sources/Capi/Views/CapiPanelRootView.swift",
            "Sources/Capi/Views/ClipboardHistoryView.swift",
            "Sources/Capi/Views/ActionsPopoverView.swift",
            "Sources/Capi/Views/ExpandingComposerField.swift",
            "Sources/Capi/Views/Assistant/MenuBarCockpitView.swift",
            "Sources/Capi/Views/Notification/CapiNotificationBanner.swift"
        ].map { try Self.repoRootURL().appendingPathComponent($0) }
        floatingPanels.append(contentsOf: try swiftFiles(under: "Sources/Capi/Views/Launcher"))

        for panelURL in floatingPanels {
            let content = Self.stripSwiftCommentsPreservingLines(try String(contentsOf: panelURL, encoding: .utf8))
            XCTAssertFalse(
                content.contains(".pickerStyle(.segmented)"),
                "Floating glass panel \(panelURL.lastPathComponent) must use native L2 sliding capsule pills instead of .pickerStyle(.segmented)"
            )
            XCTAssertFalse(
                content.contains(".menuStyle(.borderlessButton)"),
                "Floating glass panel \(panelURL.lastPathComponent) must not use .menuStyle(.borderlessButton)"
            )
        }
    }

    // MARK: - Gate U-5: Spotlight Zero-Jitter Top-Pinned Motion

    func testSpotlightMotionForbidsPerKeystrokeHeightAndRowAnimation() throws {
        let panelSource = try readSource("Sources/Capi/App/LauncherPanel.swift")
        XCTAssertFalse(
            panelSource.contains("animator().setFrame"),
            "AppKit bottom-left animator().setFrame causes vertical top-edge bounce; use top-pinned curtain resize"
        )

        let modelSource = try readSource("Sources/Capi/State/CapiAppModel.swift")
        XCTAssertTrue(
            modelSource.contains("static let canonicalLauncherIdleHeight"),
            "CapiAppModel must define a fixed canonicalLauncherIdleHeight to eliminate per-keystroke height jitter"
        )
        if let fnRange = modelSource.range(of: "func notifyDesiredPanelHeight()"),
           let bodyEnd = modelSource.range(of: "private func flushDesiredPanelSize()", range: fnRange.upperBound..<modelSource.endIndex)
        {
            let notifyBody = String(modelSource[fnRange.lowerBound..<bodyEnd.lowerBound])
            XCTAssertFalse(
                notifyBody.contains("Task.yield()"),
                "notifyDesiredPanelHeight() must sync panel size synchronously on @MainActor instead of deferring 1 frame"
            )
        } else {
            XCTFail("Could not locate notifyDesiredPanelHeight() in CapiAppModel.swift")
        }

        let launcherView = try readSource("Sources/Capi/Views/RootLauncherView.swift")
        XCTAssertFalse(launcherView.contains("value: itemIDs"), "High-frequency keystroke filtering must not animate row diffs")
        XCTAssertFalse(launcherView.contains("value: idleContentKind"), "Empty/filtered stage swap must not overlap rows via animated crossfade")
        XCTAssertFalse(launcherView.contains("matchedGeometryEffect(id: \"launcherSel\""), "Row highlight must update instantaneously without sluggish glide lag")
    }

    // MARK: - Gate U-6: 120fps Scroll Virtualization, Pre-Rasterized Icons & Hover Immunity

    func testScrollPerformanceArchitectureVirtualizationAndComplexity() throws {
        let launcherView = try readSource("Sources/Capi/Views/RootLauncherView.swift")
        XCTAssertTrue(launcherView.contains("LazyVStack("), "RootLauncherView must virtualize live rows with LazyVStack")
        XCTAssertFalse(launcherView.contains("appShortcutDigit(for:"), "Do not run O(N) appShortcutDigit lookup inside ForEach rows")
        XCTAssertFalse(launcherView.contains("LauncherRowButtonBody"), "Launcher rows must stay stateless on hover during fast scroll")
        XCTAssertTrue(launcherView.contains("NSView.boundsDidChangeNotification"), "Launcher must suppress hover churn during scroll bounds changes")
        XCTAssertTrue(launcherView.contains("NSScrollView.didLiveScrollNotification"), "Launcher must suppress hover churn during live scroll")
        XCTAssertTrue(launcherView.contains("ScrollHoverTracker"), "RootLauncherView must isolate scroll/pointer timestamps in non-observable ScrollHoverTracker")
        XCTAssertFalse(launcherView.contains("@State private var scrollHoverSuppressedUntil"), "Never store scroll-frame timestamps in @State (causes per-frame body invalidation)")

        let clipboardView = try readSource("Sources/Capi/Views/ClipboardHistoryView.swift")
        XCTAssertTrue(clipboardView.contains("NSView.boundsDidChangeNotification"), "Clipboard must suppress hover churn during scroll bounds changes")
        XCTAssertTrue(clipboardView.contains("NSScrollView.didLiveScrollNotification"), "Clipboard must suppress hover churn during live scroll")
        XCTAssertTrue(clipboardView.contains("ScrollHoverTracker"), "ClipboardHistoryView must isolate scroll/pointer timestamps in non-observable ScrollHoverTracker")
        XCTAssertFalse(clipboardView.contains("value: entryIDs"), "Clipboard scroll container must not wrap LazyVStack in animated entryIDs diffs")
        XCTAssertFalse(clipboardView.contains("value: hoveredClipboardID"), "Clipboard scroll container must not wrap LazyVStack in animated hover diffs")

        let iconCache = try readSource("Sources/Capi/System/AppActionService.swift")
        XCTAssertTrue(iconCache.contains("NSBitmapImageRep"), "AppIconCache must pre-rasterize icons into bounded NSBitmapImageRep bitmaps")
        XCTAssertTrue(iconCache.contains("min(96"), "AppIconCache bitmap side must remain bounded <= 96px for 120fps scroll performance")
        XCTAssertTrue(iconCache.contains("func prewarm("), "AppIconCache must support prewarming bundle icons off critical scroll frames")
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
        let pattern = #"\.(spring|easeInOut|easeOut|easeIn|linear|interpolatingSpring|bouncy|snappy|smooth)\("#
        let regex = try NSRegularExpression(pattern: pattern)

        for fileURL in try swiftFiles(under: "Sources/Capi/Views") {
            let content = try String(contentsOf: fileURL, encoding: .utf8)
            let range = NSRange(content.startIndex..<content.endIndex, in: content)
            let matches = regex.matches(in: content, range: range)
            XCTAssertEqual(
                matches.count,
                0,
                "Gate G-3 violation: raw Animation literal in \(fileURL.path); route all view animations through CapiMotion"
            )
        }
    }
}
