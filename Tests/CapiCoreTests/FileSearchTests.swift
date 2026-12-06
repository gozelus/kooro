import CapiCore
import Foundation
import XCTest

final class FileSearchTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("CapiFileSearchTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        tempRoot = base
    }

    override func tearDownWithError() throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        tempRoot = nil
        try super.tearDownWithError()
    }

    // MARK: - Trigger Parsing

    func testTriggerExtractionSupportedPrefixes() {
        XCTAssertEqual(FileSearchTrigger.extractFileQuery(from: "'readme"), "readme")
        XCTAssertEqual(FileSearchTrigger.extractFileQuery(from: "'  年度合同  "), "年度合同")
        XCTAssertEqual(FileSearchTrigger.extractFileQuery(from: "f report"), "report")
        XCTAssertEqual(FileSearchTrigger.extractFileQuery(from: "F   Budget.xlsx "), "Budget.xlsx")
        XCTAssertEqual(FileSearchTrigger.extractFileQuery(from: "file invoice"), "invoice")
        XCTAssertEqual(FileSearchTrigger.extractFileQuery(from: "FILE  Q4 plan"), "Q4 plan")
        XCTAssertEqual(FileSearchTrigger.extractFileQuery(from: "文件 合同"), "合同")
        XCTAssertEqual(FileSearchTrigger.extractFileQuery(from: "文件   年度合同.pdf"), "年度合同.pdf")
        XCTAssertEqual(FileSearchTrigger.extractFileQuery(from: "文件：年度合同"), "年度合同")
        XCTAssertEqual(FileSearchTrigger.extractFileQuery(from: "文件：  ht "), "ht")
        XCTAssertEqual(FileSearchTrigger.extractFileQuery(from: "文件:年度合同"), "年度合同")
        XCTAssertEqual(FileSearchTrigger.extractFileQuery(from: "文件:  roadmap.md"), "roadmap.md")
        XCTAssertEqual(FileSearchTrigger.extractFileQuery(from: "  'notes  "), "notes")
    }

    func testTriggerExtractionRejectsBarePrefixesAndNonFileQueries() {
        // Bare "f" must return nil so app search for "f" (e.g. Finder, Figma) still works.
        XCTAssertNil(FileSearchTrigger.extractFileQuery(from: "f"))
        XCTAssertNil(FileSearchTrigger.extractFileQuery(from: "F"))
        XCTAssertNil(FileSearchTrigger.extractFileQuery(from: "f   "))
        XCTAssertNil(FileSearchTrigger.extractFileQuery(from: "file"))
        XCTAssertNil(FileSearchTrigger.extractFileQuery(from: "file   "))
        XCTAssertNil(FileSearchTrigger.extractFileQuery(from: "'"))
        XCTAssertNil(FileSearchTrigger.extractFileQuery(from: "'   "))
        XCTAssertNil(FileSearchTrigger.extractFileQuery(from: "文件"))
        XCTAssertNil(FileSearchTrigger.extractFileQuery(from: "文件   "))
        XCTAssertNil(FileSearchTrigger.extractFileQuery(from: "文件："))
        XCTAssertNil(FileSearchTrigger.extractFileQuery(from: "文件：   "))
        XCTAssertNil(FileSearchTrigger.extractFileQuery(from: "文件:"))
        XCTAssertNil(FileSearchTrigger.extractFileQuery(from: "文件:   "))
        XCTAssertNil(FileSearchTrigger.extractFileQuery(from: "finder"))
        XCTAssertNil(FileSearchTrigger.extractFileQuery(from: "files"))
        XCTAssertNil(FileSearchTrigger.extractFileQuery(from: "firefox"))
        XCTAssertNil(FileSearchTrigger.extractFileQuery(from: ""))
        XCTAssertNil(FileSearchTrigger.extractFileQuery(from: "   "))
    }

    // MARK: - Temporary Directory Search & Metadata

    func testTemporaryDirectorySearchAndMetadata() async throws {
        let docsDir = tempRoot.appendingPathComponent("Documents", isDirectory: true)
        try FileManager.default.createDirectory(at: docsDir, withIntermediateDirectories: true)

        let exactFile = docsDir.appendingPathComponent("roadmap.md")
        let payload = Data("Q4 engineering roadmap".utf8)
        try payload.write(to: exactFile)

        let secondaryFile = docsDir.appendingPathComponent("legacy-roadmap-archive.txt")
        try Data("old".utf8).write(to: secondaryFile)

        let matchingFolder = docsDir.appendingPathComponent("roadmap-assets", isDirectory: true)
        try FileManager.default.createDirectory(at: matchingFolder, withIntermediateDirectories: true)

        let unrelatedFile = docsDir.appendingPathComponent("budget.csv")
        try Data("a,b".utf8).write(to: unrelatedFile)

        // Inject tempRoot as homeDirectory to verify ~ abbreviation deterministically
        let service = LocalFileSearchService(homeDirectory: tempRoot)
        let hits = await service.search(query: "roadmap", roots: [tempRoot], limit: 20)

        XCTAssertEqual(hits.count, 3)
        // Exact prefix match ("roadmap.md") should outrank middle substring ("legacy-roadmap-archive.txt")
        XCTAssertEqual(hits.first?.displayName, "roadmap.md")
        XCTAssertEqual(hits.first?.id, hits.first?.url.path)
        XCTAssertEqual(
            hits.first?.url.resolvingSymlinksInPath().path,
            exactFile.resolvingSymlinksInPath().path
        )
        XCTAssertEqual(hits.first?.abbreviatedParentPath, "~/Documents")
        XCTAssertEqual(hits.first?.isDirectory, false)
        XCTAssertEqual(hits.first?.fileSizeBytes, Int64(payload.count))
        XCTAssertNotNil(hits.first?.modifiedAt)
        XCTAssertEqual(hits.first?.matchedOffsets, IndexSet(integersIn: 0..<7))
        XCTAssertGreaterThan(hits.first?.score ?? 0, 0)

        let folderHit = try XCTUnwrap(hits.first(where: { $0.displayName == "roadmap-assets" }))
        XCTAssertTrue(folderHit.isDirectory)
        XCTAssertNil(folderHit.fileSizeBytes)

        let archiveHit = try XCTUnwrap(hits.first(where: { $0.displayName == "legacy-roadmap-archive.txt" }))
        XCTAssertGreaterThan(hits[0].score, archiveHit.score)
    }

    func testAbbreviatedParentPathAtHomeAndOutsideHome() async throws {
        let rootFile = tempRoot.appendingPathComponent("alpha-note.txt")
        try Data("hi".utf8).write(to: rootFile)

        let homeService = LocalFileSearchService(homeDirectory: tempRoot)
        let homeHits = await homeService.search(query: "alpha-note", roots: [tempRoot], limit: 10)
        XCTAssertEqual(homeHits.first?.abbreviatedParentPath, "~")

        // A fake home that shares a string prefix (e.g. "/tmp/foo" vs "/tmp/foobar") must NOT abbreviate falsely
        let siblingHome = URL(fileURLWithPath: String(tempRoot.resolvingSymlinksInPath().path.dropLast()))
        let siblingService = LocalFileSearchService(homeDirectory: siblingHome)
        let siblingHits = await siblingService.search(query: "alpha-note", roots: [tempRoot], limit: 10)
        let siblingHit = try XCTUnwrap(siblingHits.first)
        XCTAssertFalse(siblingHit.abbreviatedParentPath.hasPrefix("~"))
        XCTAssertEqual(siblingHit.abbreviatedParentPath, siblingHit.url.deletingLastPathComponent().path)
    }

    func testLimitAndEmptyQueryHandling() async throws {
        for idx in 1...6 {
            let file = tempRoot.appendingPathComponent("report-\(idx).txt")
            try Data("line".utf8).write(to: file)
        }

        let service = LocalFileSearchService(homeDirectory: tempRoot)
        let limited = await service.search(query: "report", roots: [tempRoot], limit: 3)
        XCTAssertEqual(limited.count, 3)

        let emptyQueryHits = await service.search(query: "   ", roots: [tempRoot], limit: 10)
        XCTAssertTrue(emptyQueryHits.isEmpty)

        let zeroLimitHits = await service.search(query: "report", roots: [tempRoot], limit: 0)
        XCTAssertTrue(zeroLimitHits.isEmpty)
    }

    // MARK: - Pinyin Filename Matching & Fallback

    func testPinyinFilenameMatching() async throws {
        let contractURL = tempRoot.appendingPathComponent("年度合同.pdf")
        try Data("%PDF-1.4".utf8).write(to: contractURL)

        let otherURL = tempRoot.appendingPathComponent("会议纪要.md")
        try Data("# notes".utf8).write(to: otherURL)

        let service = LocalFileSearchService(homeDirectory: tempRoot)

        // Initials "ht" should match "合同" at offsets [2, 3] in "年度合同.pdf"
        let htHits = await service.search(query: "ht", roots: [tempRoot], limit: 10)
        let contractHit = try XCTUnwrap(htHits.first(where: { $0.displayName == "年度合同.pdf" }))
        XCTAssertEqual(contractHit.matchedOffsets, IndexSet([2, 3]))
        XCTAssertGreaterThan(contractHit.score, 0)

        // Full initials "ndht" should match offsets [0, 1, 2, 3]
        let ndhtHits = await service.search(query: "ndht", roots: [tempRoot], limit: 10)
        XCTAssertEqual(ndhtHits.first?.displayName, "年度合同.pdf")
        XCTAssertEqual(ndhtHits.first?.matchedOffsets, IndexSet([0, 1, 2, 3]))

        // Full syllable "hetong" should match offsets [2, 3]
        let syllableHits = await service.search(query: "hetong", roots: [tempRoot], limit: 10)
        XCTAssertEqual(syllableHits.first?.displayName, "年度合同.pdf")
        XCTAssertEqual(syllableHits.first?.matchedOffsets, IndexSet([2, 3]))

        // Direct Chinese substring should also match cleanly
        let chineseHits = await service.search(query: "合同", roots: [tempRoot], limit: 10)
        XCTAssertEqual(chineseHits.first?.displayName, "年度合同.pdf")
        XCTAssertEqual(chineseHits.first?.matchedOffsets, IndexSet([2, 3]))
    }

    func testFallbackCaseAndDiacriticInsensitiveSubstringMatch() async throws {
        // No ASCII "e" in filename, so SearchMatcher.match returns nil and fallbackSubstringMatch handles it.
        let accentedFile = tempRoot.appendingPathComponent("Café-List.pdf")
        try Data("menu".utf8).write(to: accentedFile)

        let service = LocalFileSearchService(homeDirectory: tempRoot)
        let hits = await service.search(query: "cafe", roots: [tempRoot], limit: 10)

        let hit = try XCTUnwrap(hits.first(where: { $0.displayName == "Café-List.pdf" }))
        XCTAssertEqual(hit.matchedOffsets, IndexSet(integersIn: 0..<4))
        XCTAssertGreaterThan(hit.score, 0)
    }

    // MARK: - Ignored Directory Filtering

    func testIgnoredDirectoriesAreFilteredOut() async throws {
        let projectDir = tempRoot.appendingPathComponent("MyProject", isDirectory: true)
        let srcDir = projectDir.appendingPathComponent("src", isDirectory: true)
        let nodeModulesDir = projectDir.appendingPathComponent("node_modules/pkg", isDirectory: true)
        let gitDir = projectDir.appendingPathComponent(".git/objects", isDirectory: true)
        let buildDir = projectDir.appendingPathComponent(".build/debug", isDirectory: true)
        let libraryDir = projectDir.appendingPathComponent("Library/Caches", isDirectory: true)
        let trashDir = projectDir.appendingPathComponent(".Trash", isDirectory: true)
        let derivedDataDir = projectDir.appendingPathComponent("DerivedData/App", isDirectory: true)

        for dir in [srcDir, nodeModulesDir, gitDir, buildDir, libraryDir, trashDir, derivedDataDir] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        let allowedFile = srcDir.appendingPathComponent("target-config.json")
        let ignoredFiles = [
            nodeModulesDir.appendingPathComponent("target-config.json"),
            gitDir.appendingPathComponent("target-config.json"),
            buildDir.appendingPathComponent("target-config.json"),
            libraryDir.appendingPathComponent("target-config.json"),
            trashDir.appendingPathComponent("target-config.json"),
            derivedDataDir.appendingPathComponent("target-config.json")
        ]

        try Data("{}".utf8).write(to: allowedFile)
        for url in ignoredFiles {
            try Data("{}".utf8).write(to: url)
        }

        let service = LocalFileSearchService(homeDirectory: tempRoot)
        let hits = await service.search(query: "target-config", roots: [tempRoot], limit: 20)

        XCTAssertEqual(hits.count, 1)
        XCTAssertEqual(hits.first?.url.standardizedFileURL, allowedFile.standardizedFileURL)

        // Ignored directories themselves must also not appear in search results
        let nodeHits = await service.search(query: "node_modules", roots: [tempRoot], limit: 10)
        XCTAssertTrue(nodeHits.isEmpty)

        let gitHits = await service.search(query: ".git", roots: [tempRoot], limit: 10)
        XCTAssertTrue(gitHits.isEmpty)

        let buildHits = await service.search(query: ".build", roots: [tempRoot], limit: 10)
        XCTAssertTrue(buildHits.isEmpty)
    }

    func testCancelledSearchReturnsEmpty() async throws {
        let root: URL = tempRoot
        let file = root.appendingPathComponent("cancelled-check.txt")
        try Data("test".utf8).write(to: file)

        let service = LocalFileSearchService(homeDirectory: root)
        let task = Task {
            await Task.yield()
            return await service.search(query: "cancelled-check", roots: [root], limit: 10)
        }
        task.cancel()
        let hits = await task.value
        XCTAssertTrue(hits.isEmpty)
    }

    func testDefaultModeFallsBackToHomeDocumentsForPinyinQuery() async throws {
        let docsDir = tempRoot.appendingPathComponent("Documents", isDirectory: true)
        try FileManager.default.createDirectory(at: docsDir, withIntermediateDirectories: true)
        let contractURL = docsDir.appendingPathComponent("年度合同.pdf")
        try Data("%PDF-1.4".utf8).write(to: contractURL)

        let service = LocalFileSearchService(homeDirectory: tempRoot)
        let hits = await service.search(query: "ht", roots: nil, limit: 10)

        let hit = try XCTUnwrap(hits.first(where: { $0.displayName == "年度合同.pdf" }))
        XCTAssertEqual(hit.abbreviatedParentPath, "~/Documents")
        XCTAssertEqual(hit.matchedOffsets, IndexSet([2, 3]))
    }
}
