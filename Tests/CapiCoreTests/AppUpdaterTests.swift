import CapiCore
import Foundation
import XCTest

private final class MockUpdateTransport: UpdateTransport, @unchecked Sendable {
    var fetchHandler: @Sendable (URL) async throws -> Data
    var downloadHandler: @Sendable (URL, URL, @Sendable (Double) -> Void) async throws -> Void

    init(
        fetchHandler: @escaping @Sendable (URL) async throws -> Data,
        downloadHandler: @escaping @Sendable (URL, URL, @Sendable (Double) -> Void) async throws -> Void = { _, _, _ in }
    ) {
        self.fetchHandler = fetchHandler
        self.downloadHandler = downloadHandler
    }

    func fetchLatestReleaseData(from url: URL) async throws -> Data {
        try await fetchHandler(url)
    }

    func downloadArchive(
        from url: URL,
        to destination: URL,
        onProgress: @Sendable (Double) -> Void
    ) async throws {
        try await downloadHandler(url, destination, onProgress)
    }
}

final class AppUpdaterTests: XCTestCase {
    func testSemanticVersionParsingAndComparison() {
        XCTAssertEqual(SemanticVersion("v0.2.0"), SemanticVersion(major: 0, minor: 2, patch: 0))
        XCTAssertEqual(SemanticVersion("0.3.1"), SemanticVersion(major: 0, minor: 3, patch: 1))
        XCTAssertEqual(SemanticVersion("0.2"), SemanticVersion(major: 0, minor: 2, patch: 0))
        XCTAssertEqual(
            SemanticVersion("1.0.0-beta.2+build9"),
            SemanticVersion(major: 1, minor: 0, patch: 0, prerelease: "beta.2")
        )
        XCTAssertNil(SemanticVersion(""))
        XCTAssertNil(SemanticVersion("latest"))
        XCTAssertNil(SemanticVersion("1"))

        let v020 = SemanticVersion("0.2.0")!
        let v021 = SemanticVersion("v0.2.1")!
        let v030 = SemanticVersion("0.3.0")!
        let v100Alpha = SemanticVersion("1.0.0-alpha.1")!
        let v100Beta = SemanticVersion("1.0.0-beta.1")!
        let v100 = SemanticVersion("1.0.0")!

        XCTAssertLessThan(v020, v021)
        XCTAssertLessThan(v021, v030)
        XCTAssertLessThan(v030, v100Alpha)
        XCTAssertLessThan(v100Alpha, v100Beta)
        XCTAssertLessThan(v100Beta, v100)
    }

    func testPreferencesDecodesAutoUpdateDefaultsWhenOmitted() throws {
        let legacyJSON = """
        {
          "themeMode": "system",
          "materialStyle": "liquidGlass",
          "autoPasteOnReturn": true,
          "ignoreConcealedAndPasswordApps": true,
          "excludedBundleIDs": [],
          "maxClipboardItems": 200
        }
        """
        let data = try XCTUnwrap(legacyJSON.data(using: .utf8))
        let decoded = try JSONDecoder().decode(CapiPreferences.self, from: data)
        XCTAssertTrue(decoded.automaticallyChecksForUpdates)
        XCTAssertTrue(decoded.automaticallyDownloadsUpdates)
    }

    func testCheckForUpdatesStatusesWithMockTransport() async {
        // 1. Newer stable release with macOS ZIP asset -> .updateAvailable
        let newerPayload = """
        {
          "tag_name": "v0.3.0",
          "name": "Kooro v0.3.0",
          "body": "- 新增自动更新与玻璃毛玻璃表面",
          "html_url": "https://github.com/gozelus/kooro/releases/tag/v0.3.0",
          "draft": false,
          "prerelease": false,
          "published_at": "2026-12-04T12:00:00Z",
          "assets": [
            {
              "name": "Kooro-v0.3.0-macos-arm64.zip",
              "browser_download_url": "https://github.com/gozelus/kooro/releases/download/v0.3.0/Kooro-v0.3.0-macos-arm64.zip",
              "size": 102400
            }
          ]
        }
        """
        let newerService = AppUpdateService(
            transport: MockUpdateTransport { _ in Data(newerPayload.utf8) }
        )
        let newerStatus = await newerService.checkForUpdates(currentVersion: "0.2.0")
        guard case .updateAvailable(let info) = newerStatus else {
            return XCTFail("Expected .updateAvailable, got \(newerStatus)")
        }
        XCTAssertEqual(info.tagName, "v0.3.0")
        XCTAssertEqual(info.version, SemanticVersion("0.3.0"))
        XCTAssertEqual(
            info.zipAssetURL?.absoluteString,
            "https://github.com/gozelus/kooro/releases/download/v0.3.0/Kooro-v0.3.0-macos-arm64.zip"
        )

        // 2. Same version -> .upToDate
        let sameVersionStatus = await newerService.checkForUpdates(currentVersion: "0.3.0")
        if case .upToDate(let current, _) = sameVersionStatus {
            XCTAssertEqual(current, "0.3.0")
        } else {
            XCTFail("Expected .upToDate for same version, got \(sameVersionStatus)")
        }

        // 3. Draft/prerelease -> ignored (.upToDate)
        let prereleasePayload = """
        {
          "tag_name": "v0.4.0-rc.1",
          "name": "RC 1",
          "prerelease": true,
          "draft": false,
          "assets": []
        }
        """
        let preService = AppUpdateService(
            transport: MockUpdateTransport { _ in Data(prereleasePayload.utf8) }
        )
        let preStatus = await preService.checkForUpdates(currentVersion: "0.2.0")
        if case .upToDate(let current, _) = preStatus {
            XCTAssertEqual(current, "0.2.0")
        } else {
            XCTFail("Expected prerelease to resolve as .upToDate, got \(preStatus)")
        }

        // 4. HTTP 404 -> .failed
        let failService = AppUpdateService(
            transport: MockUpdateTransport { _ in throw AppUpdateError.httpFailure(404) }
        )
        let failStatus = await failService.checkForUpdates(currentVersion: "0.2.0")
        if case .failed(let message) = failStatus {
            XCTAssertTrue(message.contains("404"), "Unexpected message: \(message)")
        } else {
            XCTFail("Expected .failed on HTTP 404, got \(failStatus)")
        }
    }

    func testDownloadAndStageVerifiesSignedBundleAndRejectsMismatchedBundleID() async throws {
        let fm = FileManager.default
        let workDir = fm.temporaryDirectory.appendingPathComponent("capi-updater-test-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: workDir) }

        // Valid ad-hoc signed dummy bundle
        let validZip = try createSignedDummyAppZip(in: workDir, name: "valid", bundleID: "com.kooro.app")
        let validService = AppUpdateService(
            transport: MockUpdateTransport(
                fetchHandler: { _ in Data() },
                downloadHandler: { srcURL, dstURL, onProgress in
                    onProgress(0.5)
                    try FileManager.default.copyItem(at: srcURL, to: dstURL)
                    onProgress(1.0)
                }
            )
        )
        let validRelease = AppReleaseInfo(
            tagName: "v0.3.0",
            version: SemanticVersion("0.3.0")!,
            title: "Kooro v0.3.0",
            notesMarkdown: "Release notes",
            htmlURL: URL(string: "https://github.com/gozelus/kooro/releases/tag/v0.3.0")!,
            zipAssetURL: validZip,
            zipAssetName: "Kooro-v0.3.0-macos-arm64.zip",
            publishedAt: Date()
        )
        let validStageStatus = await validService.downloadAndStage(release: validRelease)
        guard case .readyToInstall(let info, let stagedAppURL) = validStageStatus else {
            return XCTFail("Expected .readyToInstall, got \(validStageStatus)")
        }
        defer { try? fm.removeItem(at: stagedAppURL.deletingLastPathComponent().deletingLastPathComponent()) }
        XCTAssertEqual(info.tagName, "v0.3.0")
        XCTAssertTrue(fm.fileExists(atPath: stagedAppURL.path))

        // Mismatched CFBundleIdentifier -> .failed
        let badZip = try createSignedDummyAppZip(in: workDir, name: "bad", bundleID: "com.other.app")
        let badRelease = AppReleaseInfo(
            tagName: "v0.3.0",
            version: SemanticVersion("0.3.0")!,
            title: "Kooro v0.3.0",
            notesMarkdown: "",
            htmlURL: URL(string: "https://github.com/gozelus/kooro/releases/tag/v0.3.0")!,
            zipAssetURL: badZip,
            zipAssetName: "Bad.zip",
            publishedAt: Date()
        )
        let badStageStatus = await validService.downloadAndStage(release: badRelease)
        if case .failed(let message) = badStageStatus {
            XCTAssertTrue(
                message.contains("com.other.app") && message.contains("com.kooro.app"),
                "Unexpected error message: \(message)"
            )
        } else {
            XCTFail("Expected .failed for mismatched Bundle ID, got \(badStageStatus)")
        }
    }

    private func createSignedDummyAppZip(in root: URL, name: String, bundleID: String) throws -> URL {
        let fm = FileManager.default
        let stageDir = root.appendingPathComponent(name, isDirectory: true)
        let appURL = stageDir.appendingPathComponent("Kooro.app", isDirectory: true)
        let contentsURL = appURL.appendingPathComponent("Contents", isDirectory: true)
        let macOSURL = contentsURL.appendingPathComponent("MacOS", isDirectory: true)
        try fm.createDirectory(at: macOSURL, withIntermediateDirectories: true)

        let infoPlist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
          <key>CFBundleIdentifier</key>
          <string>\(bundleID)</string>
          <key>CFBundleExecutable</key>
          <string>Kooro</string>
          <key>CFBundleShortVersionString</key>
          <string>0.3.0</string>
        </dict>
        </plist>
        """
        try Data(infoPlist.utf8).write(to: contentsURL.appendingPathComponent("Info.plist"))

        let execURL = macOSURL.appendingPathComponent("Kooro")
        let script = "#!/bin/sh\nexit 0\n"
        try Data(script.utf8).write(to: execURL)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: execURL.path)

        let codesignProc = Process()
        codesignProc.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        codesignProc.arguments = ["--force", "--deep", "--sign", "-", appURL.path]
        try codesignProc.run()
        codesignProc.waitUntilExit()
        XCTAssertEqual(codesignProc.terminationStatus, 0, "codesign failed for test bundle")

        let zipURL = stageDir.appendingPathComponent("Kooro-test.zip")
        let dittoProc = Process()
        dittoProc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        dittoProc.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", appURL.path, zipURL.path]
        try dittoProc.run()
        dittoProc.waitUntilExit()
        XCTAssertEqual(dittoProc.terminationStatus, 0, "ditto zip failed for test bundle")

        return zipURL
    }
}
