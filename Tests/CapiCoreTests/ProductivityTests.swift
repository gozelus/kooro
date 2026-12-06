import CapiCore
import Foundation
import XCTest

final class ProductivityTests: XCTestCase {
    // MARK: - QuicklinkItem URL Resolution & Encoding

    func testQuicklinkURLTemplateEncodingAndValidation() throws {
        let google = QuicklinkItem(
            title: "Google 搜索",
            urlTemplate: "https://www.google.com/search?q={query}",
            iconSymbol: "magnifyingglass",
            keywords: ["g"]
        )
        XCTAssertTrue(google.requiresQueryArgument)

        // Strict query value encoding must escape &, =, +, ?, #, spaces, and UTF-8
        let trickyArg = "C++ & Swift 6? a=1+2#top 中文"
        let resolved = try XCTUnwrap(google.resolveURL(argument: trickyArg))
        XCTAssertFalse(resolved.absoluteString.contains("&Swift"))
        XCTAssertTrue(resolved.absoluteString.contains("%26"))
        XCTAssertTrue(resolved.absoluteString.contains("%3D"))
        XCTAssertTrue(resolved.absoluteString.contains("%2B"))
        XCTAssertTrue(resolved.absoluteString.contains("%3F"))
        XCTAssertTrue(resolved.absoluteString.contains("%23"))
        XCTAssertTrue(resolved.absoluteString.contains("%E4%B8%AD%E6%96%87"))

        // Round-trip via URLComponents confirms query parameter stays intact as a single `q` value
        let components = try XCTUnwrap(URLComponents(url: resolved, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.queryItems?.count, 1)
        XCTAssertEqual(components.queryItems?.first?.name, "q")
        XCTAssertEqual(components.queryItems?.first?.value, trickyArg)

        // Raycast `{argument}` and `{argument name=... default=...}` placeholders
        let raycastLink = QuicklinkItem(
            title: "Apple Docs",
            urlTemplate: "https://developer.apple.com/search/?q={argument}"
        )
        XCTAssertTrue(raycastLink.requiresQueryArgument)
        XCTAssertEqual(
            raycastLink.resolveURL(argument: "SwiftUI & Metal")?.absoluteString,
            "https://developer.apple.com/search/?q=SwiftUI%20%26%20Metal"
        )

        let raycastDefaultArg = QuicklinkItem(
            title: "Swift Evolution",
            urlTemplate: "https://github.com/swiftlang/swift-evolution/search?q={argument name=\"Proposal\" default=\"Sendable\"}"
        )
        XCTAssertTrue(raycastDefaultArg.requiresQueryArgument)
        XCTAssertEqual(
            raycastDefaultArg.resolveURL(argument: "")?.absoluteString,
            "https://github.com/swiftlang/swift-evolution/search?q=Sendable"
        )
        XCTAssertEqual(
            raycastDefaultArg.resolveURL(argument: "Typed Throws")?.absoluteString,
            "https://github.com/swiftlang/swift-evolution/search?q=Typed%20Throws"
        )

        // `{clipboard}` inside query parameter and standalone `{clipboard}`
        let translateClipboard = QuicklinkItem(
            title: "Translate Clipboard",
            urlTemplate: "https://translate.google.com/?sl=auto&tl=zh-CN&text={clipboard}"
        )
        XCTAssertFalse(translateClipboard.requiresQueryArgument)
        XCTAssertEqual(
            translateClipboard.resolveURL(argument: "", clipboardText: "a&b=c+d?")?.absoluteString,
            "https://translate.google.com/?sl=auto&tl=zh-CN&text=a%26b%3Dc%2Bd%3F"
        )

        let openClipboardURL = QuicklinkItem(title: "Open Copied URL", urlTemplate: "{clipboard}")
        XCTAssertFalse(openClipboardURL.requiresQueryArgument)
        XCTAssertEqual(
            openClipboardURL.resolveURL(argument: "", clipboardText: "https://swift.org/download/?v=6")?.absoluteString,
            "https://swift.org/download/?v=6"
        )

        // Static quicklink without placeholders
        let staticLink = QuicklinkItem(title: "Swift", urlTemplate: "https://swift.org")
        XCTAssertFalse(staticLink.requiresQueryArgument)
        XCTAssertEqual(staticLink.resolveURL(argument: "ignored")?.absoluteString, "https://swift.org")

        // Invalid templates return nil
        XCTAssertNil(QuicklinkItem(title: "Bad 1", urlTemplate: "not a valid url").resolveURL(argument: "x"))
        XCTAssertNil(QuicklinkItem(title: "Bad 2", urlTemplate: "https://").resolveURL(argument: "x"))
        XCTAssertNil(QuicklinkItem(title: "Bad 3", urlTemplate: "   ").resolveURL(argument: "x"))
    }

    // MARK: - QuicklinkStore Seeding, CRUD, Persistence & Matching

    func testQuicklinkStoreDefaultSeedingPersistenceAndNoReseedWhenEmpty() throws {
        let tempDir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let fileURL = tempDir.appendingPathComponent("quicklinks.json", isDirectory: false)

        // 1. Fresh store seeds Google 搜索 (g), GitHub 搜索 (gh), Google 翻译 (tr, zh-CN)
        let store = QuicklinkStore(fileURL: fileURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))
        XCTAssertEqual(store.items.count, 3)

        let google = try XCTUnwrap(store.items.first { $0.title == "Google 搜索" })
        XCTAssertEqual(google.keywords, ["g"])
        XCTAssertTrue(google.requiresQueryArgument)

        let github = try XCTUnwrap(store.items.first { $0.title == "GitHub 搜索" })
        XCTAssertEqual(github.keywords, ["gh"])
        XCTAssertTrue(github.requiresQueryArgument)

        let translate = try XCTUnwrap(store.items.first { $0.title == "Google 翻译" })
        XCTAssertEqual(translate.keywords, ["tr"])
        XCTAssertTrue(translate.urlTemplate.contains("zh-CN"))
        XCTAssertTrue(translate.requiresQueryArgument)

        // 2. CRUD: add, update, reload from disk
        var custom = QuicklinkItem(
            title: "Swift Package Index",
            urlTemplate: "https://swiftpackageindex.com/search?query={query}",
            iconSymbol: "shippingbox",
            keywords: ["spi"]
        )
        store.add(custom)
        XCTAssertEqual(store.items.count, 4)

        custom.title = "Swift Packages"
        XCTAssertTrue(store.update(custom))
        XCTAssertEqual(store.item(id: custom.id)?.title, "Swift Packages")
        XCTAssertFalse(store.update(QuicklinkItem(title: "Missing", urlTemplate: "https://example.com")))

        let reloaded = QuicklinkStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.items, store.items)

        // 3. Delete all items -> file still exists on disk -> reloading must NOT re-seed defaults
        for item in reloaded.items {
            XCTAssertTrue(reloaded.delete(id: item.id))
        }
        XCTAssertTrue(reloaded.items.isEmpty)
        XCTAssertFalse(reloaded.delete(id: UUID()))

        let afterEmptyReload = QuicklinkStore(fileURL: fileURL)
        XCTAssertTrue(afterEmptyReload.items.isEmpty)
    }

    func testQuicklinkStoreKeywordPrefixArgumentExtractionAndPinyinSearch() throws {
        let tempDir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let fileURL = tempDir.appendingPathComponent("quicklinks.json", isDirectory: false)
        let store = QuicklinkStore(fileURL: fileURL)

        // Keyword prefix with argument: "gh swift 6"
        let ghMatches = store.matching(query: "gh swift 6")
        XCTAssertEqual(ghMatches.count, 1)
        let ghMatch = try XCTUnwrap(ghMatches.first)
        XCTAssertEqual(ghMatch.item.title, "GitHub 搜索")
        XCTAssertEqual(ghMatch.matchedKeyword, "gh")
        XCTAssertEqual(ghMatch.extractedArgument, "swift 6")
        XCTAssertEqual(
            ghMatch.item.resolveURL(argument: ghMatch.extractedArgument)?.absoluteString,
            "https://github.com/search?q=swift%206"
        )

        // Case-insensitive keyword with extra whitespace and special characters in argument
        let gMatches = store.matching(query: "  G   swift & rust=fast  ")
        let gMatch = try XCTUnwrap(gMatches.first)
        XCTAssertEqual(gMatch.item.title, "Google 搜索")
        XCTAssertEqual(gMatch.extractedArgument, "swift & rust=fast")
        XCTAssertEqual(
            gMatch.item.resolveURL(argument: gMatch.extractedArgument)?.absoluteString,
            "https://www.google.com/search?q=swift%20%26%20rust%3Dfast"
        )

        // Exact keyword without argument ranks first
        let exactG = store.matching(query: "g")
        XCTAssertEqual(exactG.first?.item.title, "Google 搜索")
        XCTAssertEqual(exactG.first?.matchedKeyword, "g")
        XCTAssertEqual(exactG.first?.extractedArgument, "")

        // Pinyin search: "fanyi" matches "Google 翻译"
        let pinyinMatches = store.matching(query: "fanyi")
        XCTAssertEqual(pinyinMatches.first?.item.title, "Google 翻译")
        XCTAssertEqual(pinyinMatches.first?.extractedArgument, "")
        XCTAssertNotNil(pinyinMatches.first?.searchMatch)

        // Empty query returns all items
        XCTAssertEqual(store.matching(query: "   ").count, 3)
    }

    // MARK: - SnippetItem Dynamic Placeholders & SnippetStore

    func testSnippetDynamicPlaceholdersAndSinglePassSafety() throws {
        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.timeZone = TimeZone(secondsFromGMT: 0)
        components.year = 2026
        components.month = 3
        components.day = 9
        components.hour = 8
        components.minute = 5
        let fixedDate = try XCTUnwrap(components.date)
        let utc = try XCTUnwrap(TimeZone(secondsFromGMT: 0))

        let snippet = SnippetItem(
            title: "Daily Note",
            keyword: ";daily",
            content: """
            Date: {date}
            Time: {time}
            Stamp: {datetime}
            Clip: {clipboard}
            ID1: {uuid}
            ID2: {uuid}
            Literal: {unknown} { return 42 }
            """
        )

        // Put placeholder syntax inside clipboardText to prove single-pass expansion does not double-expand
        let resolved = snippet.resolvedContent(
            now: fixedDate,
            clipboardText: "raw {date} {uuid}",
            timeZone: utc
        )
        let lines = resolved.components(separatedBy: "\n")
        XCTAssertEqual(lines.count, 7)
        XCTAssertEqual(lines[0], "Date: 2026-03-09")
        XCTAssertEqual(lines[1], "Time: 08:05")
        XCTAssertEqual(lines[2], "Stamp: 2026-03-09 08:05")
        XCTAssertEqual(lines[3], "Clip: raw {date} {uuid}")
        XCTAssertEqual(lines[6], "Literal: {unknown} { return 42 }")

        let id1 = String(lines[4].dropFirst("ID1: ".count))
        let id2 = String(lines[5].dropFirst("ID2: ".count))
        XCTAssertNotNil(UUID(uuidString: id1))
        XCTAssertNotNil(UUID(uuidString: id2))
        XCTAssertNotEqual(id1, id2)
    }

    func testSnippetStoreCRUDPersistenceAndMatching() throws {
        let tempDir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let fileURL = tempDir.appendingPathComponent("snippets.json", isDirectory: false)

        let store = SnippetStore(fileURL: fileURL)
        XCTAssertTrue(store.items.isEmpty)

        let t1 = Date(timeIntervalSince1970: 1_700_000_000)
        let t2 = Date(timeIntervalSince1970: 1_700_000_100)

        var sig = SnippetItem(
            title: "工作邮件签名",
            keyword: ";sig",
            content: "Best regards,\nCapi Team",
            tags: ["email", "work"],
            updatedAt: t1
        )
        let standup = SnippetItem(
            title: "Daily Standup",
            keyword: ";su",
            content: "## {date}\n- Yesterday:\n- Today: review PRs",
            tags: ["meeting", "agile"],
            updatedAt: t2
        )

        store.add(sig)
        store.add(standup)
        XCTAssertEqual(store.items.count, 2)

        // Exact keyword match ranks first
        XCTAssertEqual(store.matching(query: ";sig").first?.id, sig.id)
        XCTAssertEqual(store.snippet(forKeyword: " ;SIG ")?.id, sig.id)

        // Pinyin title search
        XCTAssertEqual(store.matching(query: "youjian").first?.id, sig.id)

        // Tag search
        XCTAssertEqual(store.matching(query: "agile").first?.id, standup.id)

        // Body content substring search
        XCTAssertEqual(store.matching(query: "review PRs").first?.id, standup.id)

        // Update + disk reload + delete
        sig.content = "Cheers,\nCapi Team"
        XCTAssertTrue(store.update(sig))

        let reloaded = SnippetStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.items.count, 2)
        XCTAssertEqual(reloaded.item(id: sig.id)?.content, "Cheers,\nCapi Team")

        XCTAssertTrue(reloaded.delete(id: standup.id))
        XCTAssertEqual(reloaded.items.count, 1)
        XCTAssertFalse(reloaded.delete(id: standup.id))

        let reloadedAfterDelete = SnippetStore(fileURL: fileURL)
        XCTAssertEqual(reloadedAfterDelete.items.count, 1)
        XCTAssertEqual(reloadedAfterDelete.items.first?.id, sig.id)
    }

    // MARK: - Raycast JSON Import & Deduplication

    func testRaycastSnippetsQuicklinksAndCombinedImportWithDeduplication() throws {
        let tempDir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let quicklinksURL = tempDir.appendingPathComponent("quicklinks.json", isDirectory: false)
        let snippetsURL = tempDir.appendingPathComponent("snippets.json", isDirectory: false)

        let quicklinkStore = QuicklinkStore(fileURL: quicklinksURL)
        let snippetStore = SnippetStore(fileURL: snippetsURL)
        XCTAssertEqual(quicklinkStore.items.count, 3) // seeded defaults

        // 1. Raycast Snippets export JSON array (including an in-payload duplicate by normalized keyword)
        let raycastSnippetsJSON = """
        [
          { "name": "Email Signature", "text": "Best regards,\\nAlice", "keyword": ";sig" },
          { "name": "Duplicate Keyword Sig", "text": "Different body", "keyword": " ;SIG " },
          { "name": "Meeting Date", "text": "# Meeting {date}", "keyword": ";md" },
          { "name": "No Keyword Note", "text": "Standalone note", "keyword": "" }
        ]
        """
        let snippetSummary = try ProductivityImporter.importJSON(
            data: Data(raycastSnippetsJSON.utf8),
            intoQuicklinks: quicklinkStore,
            intoSnippets: snippetStore
        )
        XCTAssertEqual(
            snippetSummary,
            ProductivityImportSummary(importedQuicklinks: 0, importedSnippets: 3, skippedDuplicates: 1)
        )
        XCTAssertEqual(snippetStore.items.count, 3)

        // 2. Raycast Quicklinks export JSON array
        //    - GitHub with `{argument}` collides with seeded `GitHub 搜索` (`{query}`) by canonical template!
        //    - Custom keyword `G` collides with seeded `Google 搜索` keyword `g`!
        //    - Raycast Docs & Swift.org are new and imported.
        let raycastQuicklinksJSON = """
        [
          { "name": "GitHub", "link": "https://github.com/search?q={argument}" },
          { "name": "Conflict Keyword", "link": "https://example.org", "keyword": "G" },
          { "name": "Swift.org", "link": "https://www.swift.org/search/?q={argument}", "keyword": "sw" },
          { "name": "Hacker News", "link": "https://news.ycombinator.com" }
        ]
        """
        let quicklinkSummary = try ProductivityImporter.importJSON(
            data: Data(raycastQuicklinksJSON.utf8),
            intoQuicklinks: quicklinkStore,
            intoSnippets: snippetStore
        )
        XCTAssertEqual(
            quicklinkSummary,
            ProductivityImportSummary(importedQuicklinks: 2, importedSnippets: 0, skippedDuplicates: 2)
        )
        XCTAssertEqual(quicklinkStore.items.count, 5)

        // 3. Combined object import (`{"quicklinks":[...], "snippets":[...]}`) with mixed new + duplicates
        let combinedJSON = """
        {
          "quicklinks": [
            { "name": "Swift.org", "link": "https://swift.org/other" },
            { "title": "MDN Web Docs", "urlTemplate": "https://developer.mozilla.org/en-US/search?q={query}", "keywords": ["mdn"] }
          ],
          "snippets": [
            { "name": "email signature", "text": "Another copy", "keyword": ";sig2" },
            { "title": "PR Checklist", "content": "- [ ] Tests pass\\n- [ ] Zero warnings", "keyword": ";pr", "tags": ["git", "review"] }
          ]
        }
        """
        let combinedSummary = try ProductivityImporter.importJSON(
            data: Data(combinedJSON.utf8),
            intoQuicklinks: quicklinkStore,
            intoSnippets: snippetStore
        )
        XCTAssertEqual(
            combinedSummary,
            ProductivityImportSummary(importedQuicklinks: 1, importedSnippets: 1, skippedDuplicates: 2)
        )
        XCTAssertEqual(quicklinkStore.items.count, 6)
        XCTAssertEqual(snippetStore.items.count, 4)

        // 4. Re-importing the exact same combined JSON skips 100% as duplicates
        let reimportSummary = try ProductivityImporter.importJSON(
            data: Data(combinedJSON.utf8),
            intoQuicklinks: quicklinkStore,
            intoSnippets: snippetStore
        )
        XCTAssertEqual(
            reimportSummary,
            ProductivityImportSummary(importedQuicklinks: 0, importedSnippets: 0, skippedDuplicates: 4)
        )

        // 5. Persisted imported items survive store reload
        let reloadedQuicklinks = QuicklinkStore(fileURL: quicklinksURL)
        let reloadedSnippets = SnippetStore(fileURL: snippetsURL)
        XCTAssertEqual(reloadedQuicklinks.items.count, 6)
        XCTAssertEqual(reloadedSnippets.items.count, 4)
        XCTAssertEqual(reloadedQuicklinks.matching(query: "mdn flexbox").first?.extractedArgument, "flexbox")
        XCTAssertEqual(reloadedSnippets.matching(query: "review").first?.title, "PR Checklist")
    }

    func testProductivityImporterRejectsInvalidAndUnsupportedJSON() throws {
        let tempDir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let quicklinkStore = QuicklinkStore(fileURL: tempDir.appendingPathComponent("q.json"))
        let snippetStore = SnippetStore(fileURL: tempDir.appendingPathComponent("s.json"))

        XCTAssertThrowsError(
            try ProductivityImporter.importJSON(
                data: Data("{not-json".utf8),
                intoQuicklinks: quicklinkStore,
                intoSnippets: snippetStore
            )
        ) { error in
            XCTAssertEqual(error as? ProductivityImportError, .invalidJSON)
        }

        XCTAssertThrowsError(
            try ProductivityImporter.importJSON(
                data: Data("{\"unrelated\": []}".utf8),
                intoQuicklinks: quicklinkStore,
                intoSnippets: snippetStore
            )
        ) { error in
            XCTAssertEqual(error as? ProductivityImportError, .unsupportedFormat)
        }

        XCTAssertThrowsError(
            try ProductivityImporter.importJSON(
                data: Data("[{\"foo\": \"bar\"}]".utf8),
                intoQuicklinks: quicklinkStore,
                intoSnippets: snippetStore
            )
        ) { error in
            XCTAssertEqual(error as? ProductivityImportError, .unsupportedFormat)
        }

        // Empty array is a valid no-op import
        let emptySummary = try ProductivityImporter.importJSON(
            data: Data("[]".utf8),
            intoQuicklinks: quicklinkStore,
            intoSnippets: snippetStore
        )
        XCTAssertEqual(
            emptySummary,
            ProductivityImportSummary(importedQuicklinks: 0, importedSnippets: 0, skippedDuplicates: 0)
        )
    }

    func testConcurrentStoreAccessIsSendableSafe() async {
        let tempDir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let quicklinkStore = QuicklinkStore(fileURL: tempDir.appendingPathComponent("q.json"))
        let snippetStore = SnippetStore(fileURL: tempDir.appendingPathComponent("s.json"))

        await withTaskGroup(of: Void.self) { group in
            for i in 0..<10 {
                group.addTask {
                    quicklinkStore.add(
                        QuicklinkItem(
                            title: "Link \(i)",
                            urlTemplate: "https://example.com/\(i)?q={query}",
                            keywords: ["k\(i)"]
                        )
                    )
                    _ = quicklinkStore.matching(query: "k\(i) test")
                }
                group.addTask {
                    snippetStore.add(
                        SnippetItem(
                            title: "Snippet \(i)",
                            keyword: ";s\(i)",
                            content: "Body \(i) {date}"
                        )
                    )
                    _ = snippetStore.matching(query: ";s\(i)")
                }
            }
        }

        XCTAssertEqual(quicklinkStore.items.count, 13) // 3 seeded + 10 added
        XCTAssertEqual(snippetStore.items.count, 10)
    }

    // MARK: - Helper

    private func makeTempDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("capi-productivity-\(UUID().uuidString)", isDirectory: true)
    }
}
