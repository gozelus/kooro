import Foundation

/// Parsed semantic version supporting tags like `v0.2.0`, `0.2.1`, and `1.0.0-beta.1`.
public struct SemanticVersion: Comparable, Equatable, Hashable, Codable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let prerelease: String?

    public init(major: Int, minor: Int, patch: Int, prerelease: String? = nil) {
        self.major = max(0, major)
        self.minor = max(0, minor)
        self.patch = max(0, patch)
        let trimmed = prerelease?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.prerelease = trimmed.isEmpty ? nil : trimmed
    }

    public init?(_ raw: String) {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("v") || cleaned.hasPrefix("V") {
            cleaned.removeFirst()
        }
        if let plusIdx = cleaned.firstIndex(of: "+") {
            cleaned = String(cleaned[..<plusIdx])
        }
        guard !cleaned.isEmpty else { return nil }

        let corePart: String
        let prereleasePart: String?
        if let dashIdx = cleaned.firstIndex(of: "-") {
            corePart = String(cleaned[..<dashIdx])
            let suffix = String(cleaned[cleaned.index(after: dashIdx)...])
            prereleasePart = suffix.isEmpty ? nil : suffix
        } else {
            corePart = cleaned
            prereleasePart = nil
        }

        let parts = corePart.split(separator: ".", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count),
              let major = Int(parts[0]),
              let minor = Int(parts[1])
        else {
            return nil
        }
        let patch: Int
        if parts.count == 3 {
            guard let parsedPatch = Int(parts[2]) else { return nil }
            patch = parsedPatch
        } else {
            patch = 0
        }

        guard major >= 0, minor >= 0, patch >= 0 else { return nil }
        self.init(major: major, minor: minor, patch: patch, prerelease: prereleasePart)
    }

    public var description: String {
        if let prerelease {
            return "\(major).\(minor).\(patch)-\(prerelease)"
        }
        return "\(major).\(minor).\(patch)"
    }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }

        switch (lhs.prerelease, rhs.prerelease) {
        case (nil, nil):
            return false
        case (_?, nil):
            return true
        case (nil, _?):
            return false
        case (let l?, let r?):
            return comparePrerelease(l, r)
        }
    }

    private static func comparePrerelease(_ lhs: String, _ rhs: String) -> Bool {
        let lSegs = lhs.split(separator: ".", omittingEmptySubsequences: false)
        let rSegs = rhs.split(separator: ".", omittingEmptySubsequences: false)
        for idx in 0..<max(lSegs.count, rSegs.count) {
            if idx >= lSegs.count { return true }
            if idx >= rSegs.count { return false }
            let lStr = String(lSegs[idx])
            let rStr = String(rSegs[idx])
            if let lNum = Int(lStr), let rNum = Int(rStr) {
                if lNum != rNum { return lNum < rNum }
            } else if lStr != rStr {
                return lStr < rStr
            }
        }
        return false
    }
}

/// Metadata describing an upstream GitHub Release discovered by `AppUpdateService`.
public struct AppReleaseInfo: Codable, Equatable, Hashable, Sendable {
    public let tagName: String
    public let version: SemanticVersion
    public let title: String
    public let notesMarkdown: String
    public let htmlURL: URL
    public let zipAssetURL: URL?
    public let zipAssetName: String?
    public let publishedAt: Date?

    public init(
        tagName: String,
        version: SemanticVersion,
        title: String,
        notesMarkdown: String,
        htmlURL: URL,
        zipAssetURL: URL?,
        zipAssetName: String?,
        publishedAt: Date?
    ) {
        self.tagName = tagName
        self.version = version
        self.title = title
        self.notesMarkdown = notesMarkdown
        self.htmlURL = htmlURL
        self.zipAssetURL = zipAssetURL
        self.zipAssetName = zipAssetName
        self.publishedAt = publishedAt
    }
}

/// Observable lifecycle status of Capi's native self-updater.
public enum AppUpdateStatus: Equatable, Sendable {
    case idle
    case checking
    case upToDate(currentVersion: String, checkedAt: Date)
    case updateAvailable(AppReleaseInfo)
    case downloading(info: AppReleaseInfo, progress: Double)
    case readyToInstall(info: AppReleaseInfo, stagedAppURL: URL)
    case installing(AppReleaseInfo)
    case failed(String)

    public var releaseInfo: AppReleaseInfo? {
        switch self {
        case .updateAvailable(let info),
             .downloading(let info, _),
             .readyToInstall(let info, _),
             .installing(let info):
            return info
        case .idle, .checking, .upToDate, .failed:
            return nil
        }
    }
}

public enum AppUpdateError: Error, LocalizedError, Equatable, Sendable {
    case httpFailure(Int)
    case invalidManifest
    case missingArchiveAsset
    case extractionFailed(String)
    case bundleNotFoundInArchive
    case invalidBundleIdentifier(expected: String, actual: String?)
    case missingMainExecutable
    case codeSignatureInvalid(String)
    case targetNotWritable(String)

    public var errorDescription: String? {
        switch self {
        case .httpFailure(let code):
            return code == 404 ? "未检测到远端 Release（HTTP 404）" : "更新请求失败（HTTP \(code)）"
        case .invalidManifest:
            return "远端版本清单格式无效"
        case .missingArchiveAsset:
            return "该版本未附带 macOS ZIP 安装包"
        case .extractionFailed(let detail):
            return "解压更新包失败：\(detail)"
        case .bundleNotFoundInArchive:
            return "更新包中未找到 Kooro.app"
        case .invalidBundleIdentifier(let expected, let actual):
            return "应用签名标识不匹配（期望 \(expected)，实际 \(actual ?? "无")）"
        case .missingMainExecutable:
            return "更新包缺少可执行主程序"
        case .codeSignatureInvalid(let detail):
            return "更新包签名校验失败：\(detail)"
        case .targetNotWritable(let path):
            return "目标安装目录无写入权限：\(path)"
        }
    }
}

/// Transport abstraction allowing deterministic unit testing without hitting the network.
public protocol UpdateTransport: Sendable {
    func fetchLatestReleaseData(from url: URL) async throws -> Data
    func downloadArchive(
        from url: URL,
        to destination: URL,
        onProgress: @Sendable (Double) -> Void
    ) async throws
}

/// Production `URLSession` transport querying GitHub Releases.
public final class URLSessionUpdateTransport: UpdateTransport, Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func fetchLatestReleaseData(from url: URL) async throws -> Data {
        var request = URLRequest(
            url: url,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 15
        )
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Kooro-macOS-Updater", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw AppUpdateError.httpFailure(http.statusCode)
        }
        return data
    }

    public func downloadArchive(
        from url: URL,
        to destination: URL,
        onProgress: @Sendable (Double) -> Void
    ) async throws {
        var request = URLRequest(
            url: url,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 120
        )
        request.setValue("Kooro-macOS-Updater", forHTTPHeaderField: "User-Agent")
        onProgress(0.1)

        let (tempFileURL, response) = try await session.download(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw AppUpdateError.httpFailure(http.statusCode)
        }

        let fm = FileManager.default
        if fm.fileExists(atPath: destination.path) {
            try fm.removeItem(at: destination)
        }
        try fm.moveItem(at: tempFileURL, to: destination)
        onProgress(1.0)
    }
}

/// Zero-dependency native macOS Release checker, archive verifier, and atomic self-installer.
public final class AppUpdateService: Sendable {
    public static let defaultFeedURL = URL(
        string: "https://api.github.com/repos/gozelus/kooro/releases/latest"
    )!
    public static let defaultBundleIdentifier = "com.kooro.app"

    public let feedURL: URL
    public let bundleIdentifier: String
    private let transport: UpdateTransport

    public init(
        feedURL: URL = AppUpdateService.defaultFeedURL,
        bundleIdentifier: String = AppUpdateService.defaultBundleIdentifier,
        transport: UpdateTransport = URLSessionUpdateTransport()
    ) {
        self.feedURL = feedURL
        self.bundleIdentifier = bundleIdentifier
        self.transport = transport
    }

    /// Reads the running bundle's `CFBundleShortVersionString` (falling back cleanly in SwiftPM test/debug runs).
    public static func currentAppVersion(bundle: Bundle = .main) -> String {
        let raw = bundle.infoDictionary?["CFBundleShortVersionString"] as? String
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "0.2.0" : trimmed
    }

    /// Queries the upstream GitHub Release endpoint and compares semantic versions.
    public func checkForUpdates(currentVersion: String = AppUpdateService.currentAppVersion()) async -> AppUpdateStatus {
        guard let currentSemVer = SemanticVersion(currentVersion) else {
            return .failed("无法解析当前版本号：\(currentVersion)")
        }

        do {
            let data = try await transport.fetchLatestReleaseData(from: feedURL)
            let dto = try decodeReleaseDTO(from: data)

            if dto.draft == true || dto.prerelease == true {
                return .upToDate(currentVersion: currentSemVer.description, checkedAt: Date())
            }
            guard let latestSemVer = SemanticVersion(dto.tagName) else {
                return .failed("远端版本标签格式无效：\(dto.tagName)")
            }

            guard latestSemVer > currentSemVer else {
                return .upToDate(currentVersion: currentSemVer.description, checkedAt: Date())
            }

            let selectedAsset = selectBestZipAsset(from: dto.assets ?? [])
            let fallbackHTMLURL = URL(string: "https://github.com/gozelus/kooro/releases")!
            let info = AppReleaseInfo(
                tagName: dto.tagName,
                version: latestSemVer,
                title: (dto.name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                    ? dto.name!.trimmingCharacters(in: .whitespacesAndNewlines)
                    : "Kooro \(dto.tagName)",
                notesMarkdown: dto.body ?? "",
                htmlURL: dto.htmlURL ?? fallbackHTMLURL,
                zipAssetURL: selectedAsset?.browserDownloadURL,
                zipAssetName: selectedAsset?.name,
                publishedAt: dto.publishedAt
            )
            return .updateAvailable(info)
        } catch let error as AppUpdateError {
            return .failed(error.localizedDescription)
        } catch {
            return .failed("检查更新失败：\(error.localizedDescription)")
        }
    }

    /// Downloads the release ZIP archive, extracts `Capi.app`, verifies bundle ID and code signature,
    /// clears quarantine attributes, and stages the ready `.app` inside a temporary folder.
    public func downloadAndStage(
        release: AppReleaseInfo,
        onProgress: @Sendable (Double) -> Void = { _ in }
    ) async -> AppUpdateStatus {
        guard let zipURL = release.zipAssetURL else {
            return .failed(AppUpdateError.missingArchiveAsset.localizedDescription)
        }

        let fm = FileManager.default
        let stagingRoot = fm.temporaryDirectory
            .appendingPathComponent("kooro-update-\(UUID().uuidString)", isDirectory: true)
        let archiveURL = stagingRoot.appendingPathComponent(release.zipAssetName ?? "Kooro-update.zip", isDirectory: false)
        let extractedDir = stagingRoot.appendingPathComponent("extracted", isDirectory: true)

        do {
            try fm.createDirectory(at: extractedDir, withIntermediateDirectories: true)
            try await transport.downloadArchive(from: zipURL, to: archiveURL, onProgress: onProgress)

            let dittoResult = try await Task.detached(priority: .userInitiated) {
                try Self.runProcess(
                    executable: "/usr/bin/ditto",
                    arguments: ["-x", "-k", archiveURL.path, extractedDir.path]
                )
            }.value
            guard dittoResult.exitCode == 0 else {
                try? fm.removeItem(at: stagingRoot)
                return .failed(AppUpdateError.extractionFailed(dittoResult.stderr).localizedDescription)
            }

            guard let appURL = Self.locateAppBundle(inside: extractedDir) else {
                try? fm.removeItem(at: stagingRoot)
                return .failed(AppUpdateError.bundleNotFoundInArchive.localizedDescription)
            }

            let infoPlistURL = appURL.appendingPathComponent("Contents/Info.plist", isDirectory: false)
            let plistDict = NSDictionary(contentsOf: infoPlistURL) as? [String: Any]
            let actualBundleID = plistDict?["CFBundleIdentifier"] as? String
            guard actualBundleID == bundleIdentifier else {
                try? fm.removeItem(at: stagingRoot)
                return .failed(
                    AppUpdateError.invalidBundleIdentifier(expected: bundleIdentifier, actual: actualBundleID)
                        .localizedDescription
                )
            }

            let executableName = (plistDict?["CFBundleExecutable"] as? String) ?? "Kooro"
            let mainExecutableURL = appURL
                .appendingPathComponent("Contents/MacOS", isDirectory: true)
                .appendingPathComponent(executableName, isDirectory: false)
            guard fm.isExecutableFile(atPath: mainExecutableURL.path) else {
                try? fm.removeItem(at: stagingRoot)
                return .failed(AppUpdateError.missingMainExecutable.localizedDescription)
            }

            let signResult = try await Task.detached(priority: .userInitiated) {
                _ = try? Self.runProcess(executable: "/usr/bin/xattr", arguments: ["-cr", appURL.path])
                return try Self.runProcess(
                    executable: "/usr/bin/codesign",
                    arguments: ["--verify", "--deep", "--strict", appURL.path]
                )
            }.value
            guard signResult.exitCode == 0 else {
                try? fm.removeItem(at: stagingRoot)
                let reason = signResult.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                return .failed(
                    AppUpdateError.codeSignatureInvalid(reason.isEmpty ? "exit \(signResult.exitCode)" : reason)
                        .localizedDescription
                )
            }

            return .readyToInstall(info: release, stagedAppURL: appURL)
        } catch let error as AppUpdateError {
            try? fm.removeItem(at: stagingRoot)
            return .failed(error.localizedDescription)
        } catch {
            try? fm.removeItem(at: stagingRoot)
            return .failed("准备更新包失败：\(error.localizedDescription)")
        }
    }

    /// Spawns a detached helper process that waits for `currentPID` to exit, atomically swaps the
    /// staged `.app` into `targetAppURL` (with `.bak` rollback on failure), cleans staging, and relaunches.
    public func installStagedAppAndRelaunch(
        stagedAppURL: URL,
        targetAppURL: URL,
        currentPID: Int32 = ProcessInfo.processInfo.processIdentifier
    ) throws {
        let parentDir = targetAppURL.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: parentDir.path) else {
            throw AppUpdateError.targetNotWritable(parentDir.path)
        }

        // stagedAppURL is <stagingRoot>/extracted/.../Capi.app
        let stagingRoot = Self.resolveStagingRoot(for: stagedAppURL)
        let shellScript = """
        PID="$1"
        STAGED="$2"
        TARGET="$3"
        ROOT="$4"
        i=0
        while kill -0 "$PID" 2>/dev/null && [ "$i" -lt 50 ]; do
          sleep 0.1
          i=$((i + 1))
        done
        BACKUP="${TARGET}.bak.$$"
        rm -rf "$BACKUP"
        if [ -e "$TARGET" ]; then
          mv "$TARGET" "$BACKUP" || exit 1
        fi
        if /usr/bin/ditto "$STAGED" "$TARGET"; then
          rm -rf "$BACKUP" "$ROOT"
          /usr/bin/xattr -cr "$TARGET" 2>/dev/null || true
          /usr/bin/open "$TARGET"
        else
          rm -rf "$TARGET"
          if [ -e "$BACKUP" ]; then
            mv "$BACKUP" "$TARGET"
          fi
          exit 1
        fi
        """

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
        proc.arguments = [
            "-c",
            shellScript,
            "kooro-updater",
            String(currentPID),
            stagedAppURL.path,
            targetAppURL.path,
            stagingRoot.path
        ]
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        try proc.run()
    }

    // MARK: - Private Helpers

    private struct GitHubReleaseDTO: Decodable {
        let tagName: String
        let name: String?
        let body: String?
        let draft: Bool?
        let prerelease: Bool?
        let htmlURL: URL?
        let publishedAt: Date?
        let assets: [GitHubAssetDTO]?

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case name
            case body
            case draft
            case prerelease
            case htmlURL = "html_url"
            case publishedAt = "published_at"
            case assets
        }
    }

    private struct GitHubAssetDTO: Decodable {
        let name: String
        let browserDownloadURL: URL

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
        }
    }

    private func decodeReleaseDTO(from data: Data) throws -> GitHubReleaseDTO {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let str = try container.decode(String.self)
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = fractional.date(from: str) { return d }
            let standard = ISO8601DateFormatter()
            standard.formatOptions = [.withInternetDateTime]
            if let d = standard.date(from: str) { return d }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid date: \(str)")
        }
        do {
            return try decoder.decode(GitHubReleaseDTO.self, from: data)
        } catch {
            throw AppUpdateError.invalidManifest
        }
    }

    private func selectBestZipAsset(from assets: [GitHubAssetDTO]) -> GitHubAssetDTO? {
        let zips = assets.filter { $0.name.lowercased().hasSuffix(".zip") }
        guard !zips.isEmpty else { return nil }
        return zips.max { lhs, rhs in
            scoreAssetName(lhs.name.lowercased()) < scoreAssetName(rhs.name.lowercased())
        }
    }

    private func scoreAssetName(_ lowerName: String) -> Int {
        var score = 0
        if lowerName.contains("arm64") { score += 4 }
        if lowerName.contains("macos") || lowerName.contains("darwin") { score += 2 }
        if lowerName.contains("kooro") || lowerName.contains("capi") { score += 1 }
        return score
    }

    private static func locateAppBundle(inside extractedDir: URL) -> URL? {
        let fm = FileManager.default
        let topEntries = (try? fm.contentsOfDirectory(
            at: extractedDir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )) ?? []

        if let exact = topEntries.first(where: { $0.lastPathComponent == "Kooro.app" || $0.lastPathComponent == "Capi.app" }) {
            return exact
        }
        if let topApp = topEntries.first(where: { $0.pathExtension == "app" }) {
            return topApp
        }

        for child in topEntries {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: child.path, isDirectory: &isDir), isDir.boolValue else { continue }
            let nested = (try? fm.contentsOfDirectory(
                at: child,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )) ?? []
            if let match = nested.first(where: { $0.lastPathComponent == "Kooro.app" || $0.lastPathComponent == "Capi.app" }) ?? nested.first(where: { $0.pathExtension == "app" }) {
                return match
            }
        }
        return nil
    }

    private static func resolveStagingRoot(for stagedAppURL: URL) -> URL {
        var candidate = stagedAppURL.deletingLastPathComponent()
        while candidate.path != "/" {
            if candidate.lastPathComponent.hasPrefix("kooro-update-") || candidate.lastPathComponent.hasPrefix("capi-update-") {
                return candidate
            }
            let parent = candidate.deletingLastPathComponent()
            if parent.path == candidate.path { break }
            candidate = parent
        }
        return stagedAppURL.deletingLastPathComponent()
    }

    private static func runProcess(
        executable: String,
        arguments: [String]
    ) throws -> (exitCode: Int32, stderr: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        let stderrPipe = Pipe()
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = stderrPipe
        try proc.run()
        let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        let stderrText = String(data: errData, encoding: .utf8) ?? ""
        return (proc.terminationStatus, stderrText)
    }
}
