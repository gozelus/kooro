import CapiCore
import XCTest

final class SearchMatcherAndFrecencyTests: XCTestCase {
    func testWeChatPinyinMatchingAndOffsets() {
        for query in ["wx", "weixin", "weix"] {
            let result = SearchMatcher.match(query: query, displayName: "微信")
            XCTAssertNotNil(result, "Expected '\(query)' to match '微信'")
            XCTAssertEqual(result?.matchedCharacterOffsets, IndexSet([0, 1]))
            XCTAssertEqual(result?.pinyinProof, query)
            XCTAssertEqual(result?.kind, .pinyin)
        }
    }

    func testSubRangePinyinMatchingAndRanking() {
        let qywx = SearchMatcher.match(query: "qywx", displayName: "企业微信")
        XCTAssertNotNil(qywx)
        XCTAssertEqual(qywx?.matchedCharacterOffsets, IndexSet([0, 1, 2, 3]))
        XCTAssertEqual(qywx?.pinyinProof, "qywx")

        let wxInWeCom = SearchMatcher.match(query: "wx", displayName: "企业微信")
        XCTAssertNotNil(wxInWeCom)
        XCTAssertEqual(wxInWeCom?.matchedCharacterOffsets, IndexSet([2, 3]))
        XCTAssertEqual(wxInWeCom?.pinyinProof, "wx")

        let wxInWeChat = SearchMatcher.match(query: "wx", displayName: "微信")
        XCTAssertNotNil(wxInWeChat)
        XCTAssertGreaterThan(wxInWeChat!.score, wxInWeCom!.score)
    }

    func testMusicAndMapsPinyinMatching() {
        for query in ["yy", "yinyue"] {
            let result = SearchMatcher.match(query: query, displayName: "音乐")
            XCTAssertNotNil(result)
            XCTAssertEqual(result?.matchedCharacterOffsets, IndexSet([0, 1]))
            XCTAssertEqual(result?.pinyinProof, query)
        }

        for query in ["dt", "ditu"] {
            let result = SearchMatcher.match(query: query, displayName: "地图")
            XCTAssertNotNil(result)
            XCTAssertEqual(result?.matchedCharacterOffsets, IndexSet([0, 1]))
            XCTAssertEqual(result?.pinyinProof, query)
        }
    }

    func testEnglishWordBoundaryAndAcronymMatching() {
        let vsc = SearchMatcher.match(query: "vsc", displayName: "Visual Studio Code")
        XCTAssertNotNil(vsc)
        XCTAssertEqual(vsc?.matchedCharacterOffsets, IndexSet([0, 7, 14]))
        XCTAssertNil(vsc?.pinyinProof)
        XCTAssertEqual(vsc?.kind, .acronym)

        let ss = SearchMatcher.match(query: "ss", displayName: "System Settings")
        XCTAssertNotNil(ss)
        XCTAssertEqual(ss?.matchedCharacterOffsets, IndexSet([0, 7]))
        XCTAssertNil(ss?.pinyinProof)
    }

    func testAlternateNameMatchingSetsPinyinProof() {
        let lark = SearchMatcher.match(
            query: "lark",
            displayName: "飞书",
            alternateNames: ["Lark", "Feishu"]
        )
        XCTAssertNotNil(lark)
        XCTAssertEqual(lark?.pinyinProof, "Lark")
        XCTAssertEqual(lark?.matchedCharacterOffsets, IndexSet())
        XCTAssertEqual(lark?.kind, .alternateName)

        // Mixed ASCII + Chinese Pinyin matching & v->u alias
        let qqyy = SearchMatcher.match(query: "qqyy", displayName: "QQ音乐")
        XCTAssertEqual(qqyy?.matchedCharacterOffsets, IndexSet([0, 1, 2, 3]))
        XCTAssertEqual(qqyy?.pinyinProof, "qqyy")

        let lvzhou = SearchMatcher.match(query: "lvzhou", displayName: "绿洲")
        XCTAssertEqual(lvzhou?.matchedCharacterOffsets, IndexSet([0, 1]))
        XCTAssertEqual(lvzhou?.pinyinProof, "lvzhou")

        let luzhou = SearchMatcher.match(query: "luzhou", displayName: "绿洲")
        XCTAssertEqual(luzhou?.matchedCharacterOffsets, IndexSet([0, 1]))
        XCTAssertEqual(luzhou?.pinyinProof, "luzhou")

        // Built-in command matching via both Pinyin and English alternate name
        let clipboardCmd = LauncherItem.builtInItems.first { $0.builtInCommand == .clipboardHistory }!
        let jtbMatch = SearchMatcher.match(query: "jtb", item: clipboardCmd)
        XCTAssertEqual(jtbMatch?.matchedCharacterOffsets, IndexSet([0, 1, 2]))
        let clipEngMatch = SearchMatcher.match(query: "clipboard", item: clipboardCmd)
        XCTAssertNotNil(clipEngMatch)
        XCTAssertNotNil(clipEngMatch?.pinyinProof)
    }

    func testFuzzySubsequenceFallbackPrefersContiguity() {
        let result = SearchMatcher.match(query: "trml", displayName: "Terminal")
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.kind, .fuzzy)
        XCTAssertTrue(result!.matchedCharacterOffsets.contains(0)) // T
        XCTAssertTrue(result!.matchedCharacterOffsets.contains(2)) // r
        XCTAssertTrue(result!.matchedCharacterOffsets.contains(3)) // m
        XCTAssertTrue(result!.matchedCharacterOffsets.contains(7)) // l
    }

    func testFrecencyHalfLifeDecayPersistenceAndRankingBoost() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("capi-frecency-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileURL = tempDir.appendingPathComponent("frecency.json")
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let store = FrecencyStore(fileURL: fileURL, halfLifeDays: 7.0)

        store.recordUsage(for: "com.apple.Safari", at: t0)
        store.recordUsage(for: "com.apple.Safari", at: t0.addingTimeInterval(60))
        store.recordUsage(for: "com.apple.Notes", at: t0)

        let scoreNow = store.score(for: "com.apple.Safari", at: t0.addingTimeInterval(60))
        let scoreAfter7Days = store.score(for: "com.apple.Safari", at: t0.addingTimeInterval(60 + 7 * 86_400))
        XCTAssertEqual(scoreAfter7Days, scoreNow * 0.5, accuracy: 0.001)

        // Reload from disk and verify persistence
        let reloaded = FrecencyStore(fileURL: fileURL, halfLifeDays: 7.0)
        XCTAssertEqual(reloaded.record(for: "com.apple.Safari")?.count, 2)
        XCTAssertEqual(reloaded.topItemIDs(limit: 2, at: t0.addingTimeInterval(120)), [
            "com.apple.Safari",
            "com.apple.Notes"
        ])

        // Verify empty-query ranking and search tie-breaking boost
        let appA = LauncherItem(
            kind: .application(bundleIdentifier: "com.example.alpha", bundleURL: URL(fileURLWithPath: "/Applications/Alpha.app")),
            displayName: "Sample Alpha"
        )
        let appB = LauncherItem(
            kind: .application(bundleIdentifier: "com.example.beta", bundleURL: URL(fileURLWithPath: "/Applications/Beta.app")),
            displayName: "Sample Beta"
        )
        reloaded.recordUsage(for: appB.id, at: t0.addingTimeInterval(200))
        reloaded.recordUsage(for: appB.id, at: t0.addingTimeInterval(210))

        let emptyRanked = SearchMatcher.rank(
            items: [appA, appB],
            query: "",
            frecencyStore: reloaded,
            at: t0.addingTimeInterval(220)
        )
        XCTAssertEqual(emptyRanked.first?.item.id, appB.id)

        let queryRanked = SearchMatcher.rank(
            items: [appA, appB],
            query: "sample",
            frecencyStore: reloaded,
            at: t0.addingTimeInterval(220)
        )
        XCTAssertEqual(queryRanked.first?.item.id, appB.id)
    }

    func testAppScannerDiscoversSyntheticBundlesAndBuiltIns() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("capi-apps-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let larkBundle = tempDir.appendingPathComponent("Lark.app", isDirectory: true)
        let contentsDir = larkBundle.appendingPathComponent("Contents", isDirectory: true)
        let enDir = contentsDir.appendingPathComponent("Resources/en.lproj", isDirectory: true)
        try FileManager.default.createDirectory(at: enDir, withIntermediateDirectories: true)

        let infoPlist: [String: Any] = [
            "CFBundleIdentifier": "com.electron.lark",
            "CFBundleDisplayName": "飞书",
            "CFBundleName": "Lark"
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: infoPlist, format: .xml, options: 0)
        try plistData.write(to: contentsDir.appendingPathComponent("Info.plist"))

        let enStrings = "\"CFBundleDisplayName\" = \"Lark\";\n"
        try enStrings.data(using: .utf8)?.write(to: enDir.appendingPathComponent("InfoPlist.strings"))

        let scanner = AppScanner(
            searchDirectories: [tempDir],
            additionalAppURLs: [],
            includeBuiltInCommands: true
        )
        let items = scanner.scan(runningBundleIDs: ["com.electron.lark"], runningBundleURLs: [])

        let larkItem = try XCTUnwrap(items.first { $0.bundleIdentifier == "com.electron.lark" })
        let allNames = [larkItem.displayName] + larkItem.alternateNames
        XCTAssertTrue(allNames.contains("飞书"))
        XCTAssertTrue(allNames.contains("Lark"))
        XCTAssertEqual(larkItem.isRunning, true)
        XCTAssertNotNil(SearchMatcher.match(query: "fs", item: larkItem))
        XCTAssertNotNil(SearchMatcher.match(query: "lark", item: larkItem))

        // Built-in commands are present (v0.1 + v0.2 + window management)
        XCTAssertTrue(items.contains { $0.builtInCommand == .clipboardHistory })
        XCTAssertTrue(items.contains { $0.builtInCommand == .windowManagement })
        XCTAssertTrue(items.contains { $0.builtInCommand == .toggleMeeting })
        XCTAssertTrue(items.contains { $0.builtInCommand == .openCockpit })
        XCTAssertTrue(items.contains { $0.builtInCommand == .settings })
    }

    func testV02BuiltInCommandsMatchChinesePinyinAndEnglishAliases() throws {
        let builtIns = LauncherItem.builtInItems
        let meetingCmd = try XCTUnwrap(builtIns.first { $0.builtInCommand == .toggleMeeting })
        let cockpitCmd = try XCTUnwrap(builtIns.first { $0.builtInCommand == .openCockpit })

        XCTAssertEqual(meetingCmd.displayName, "开始/结束会议录音")
        XCTAssertEqual(cockpitCmd.displayName, "私人助理驾驶舱")

        // Meeting recorder matches Chinese, Pinyin, and English aliases regardless of host locale
        for query in ["记会", "会议录音", "开始记会", "结束记会", "jh", "hyly", "Meeting Recorder"] {
            XCTAssertNotNil(
                SearchMatcher.match(query: query, item: meetingCmd),
                "Expected '\(query)' to match .toggleMeeting"
            )
        }

        // Cockpit matches Chinese, Pinyin, and English aliases regardless of host locale
        for query in ["私人助理", "驾驶舱", "待办", "srzl", "jsc", "db", "Agents", "Cockpit"] {
            XCTAssertNotNil(
                SearchMatcher.match(query: query, item: cockpitCmd),
                "Expected '\(query)' to match .openCockpit"
            )
        }

        // Window Management matches Chinese, Pinyin, and English aliases (without fuzzy false-positives like "ww")
        let windowCmd = try XCTUnwrap(builtIns.first { $0.builtInCommand == .windowManagement })
        XCTAssertEqual(windowCmd.displayName, "窗口管理")
        for query in ["窗口管理", "分屏", "窗口贴靠", "ckgl", "fp", "Window Management", "Window Snap"] {
            XCTAssertNotNil(
                SearchMatcher.match(query: query, item: windowCmd),
                "Expected '\(query)' to match .windowManagement"
            )
        }
        XCTAssertNil(SearchMatcher.match(query: "ww", item: windowCmd))
    }

    func testAppScannerParsesInfoPlistLoctableAndAlternateHanPinyin() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("capi-loctable-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let musicBundle = tempDir.appendingPathComponent("Music.app", isDirectory: true)
        let contentsDir = musicBundle.appendingPathComponent("Contents", isDirectory: true)
        let resourcesDir = contentsDir.appendingPathComponent("Resources", isDirectory: true)
        try FileManager.default.createDirectory(at: resourcesDir, withIntermediateDirectories: true)

        let infoPlist: [String: Any] = [
            "CFBundleIdentifier": "com.apple.Music.test",
            "CFBundleName": "Music"
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: infoPlist, format: .xml, options: 0)
        try plistData.write(to: contentsDir.appendingPathComponent("Info.plist"))

        let loctable: [String: Any] = [
            "zh_CN": [
                "CFBundleDisplayName": "音乐",
                "CFBundleName": "音乐"
            ],
            "en": [
                "CFBundleDisplayName": "Music",
                "CFBundleName": "Music"
            ]
        ]
        let loctableData = try PropertyListSerialization.data(fromPropertyList: loctable, format: .binary, options: 0)
        try loctableData.write(to: resourcesDir.appendingPathComponent("InfoPlist.loctable"))

        let scanner = AppScanner(
            searchDirectories: [tempDir],
            additionalAppURLs: [],
            includeBuiltInCommands: false
        )
        let items = scanner.scan(runningBundleIDs: [], runningBundleURLs: [])
        let musicItem = try XCTUnwrap(items.first { $0.bundleIdentifier == "com.apple.Music.test" })

        // Regardless of system language, both "音乐" and "Music" are represented across displayName + alternateNames
        let allNames = [musicItem.displayName] + musicItem.alternateNames
        XCTAssertTrue(allNames.contains("音乐"))
        XCTAssertTrue(allNames.contains("Music"))

        // Precomputed alternatePinyinIndices is aligned 1:1 with alternateNames
        XCTAssertEqual(musicItem.alternatePinyinIndices.count, musicItem.alternateNames.count)

        // Both Pinyin ("yy" / "yinyue") and English ("music") match cleanly
        XCTAssertNotNil(SearchMatcher.match(query: "yy", item: musicItem))
        XCTAssertNotNil(SearchMatcher.match(query: "yinyue", item: musicItem))
        XCTAssertNotNil(SearchMatcher.match(query: "music", item: musicItem))

        // Explicit English displayName + Chinese alternateName verifies precomputed alternate Han Pinyin matching
        let explicitEnglishMusic = LauncherItem(
            kind: .application(bundleIdentifier: "com.apple.Music.en", bundleURL: musicBundle),
            displayName: "Music",
            alternateNames: ["音乐"]
        )
        XCTAssertNotNil(explicitEnglishMusic.alternatePinyinIndices.first ?? nil)
        let altPinyinMatch = SearchMatcher.match(query: "yinyue", item: explicitEnglishMusic)
        XCTAssertNotNil(altPinyinMatch)
        XCTAssertEqual(altPinyinMatch?.kind, .alternateName)
        XCTAssertEqual(altPinyinMatch?.pinyinProof, "音乐")
    }
}
