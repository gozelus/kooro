import Foundation
import os

/// Open-source adapter protocol allowing contributors to plug in any local Coding Plan CLI harness in one struct.
public protocol HarnessAdapter: Sendable {
    var kind: HarnessKind { get }
    var supportsNativeSessionResume: Bool { get }
    func discoverBinary() -> URL?
    func checkStatus() async -> HarnessStatus
    func buildInvocation(prompt: String, workingDirectory: URL?, readOnly: Bool) throws -> HarnessInvocation
    func buildInvocation(
        prompt: String,
        workingDirectory: URL?,
        readOnly: Bool,
        config: HarnessExecutionConfig
    ) throws -> HarnessInvocation
}

public extension HarnessAdapter {
    var supportsNativeSessionResume: Bool { false }

    func buildInvocation(
        prompt: String,
        workingDirectory: URL?,
        readOnly: Bool,
        config: HarnessExecutionConfig
    ) throws -> HarnessInvocation {
        _ = config
        return try buildInvocation(prompt: prompt, workingDirectory: workingDirectory, readOnly: readOnly)
    }
}

/// Shared macOS GUI-safe PATH & binary discovery helper.
/// macOS `.app` bundles launched from Finder/Spotlight receive a minimal `$PATH` (`/usr/bin:/bin:...`),
/// so this helper explicitly prepends `~/.local/bin`, `/opt/homebrew/bin`, `/usr/local/bin`, `~/.bun/bin`,
/// and `/usr/bin` ahead of inherited `$PATH`.
public enum HarnessBinaryDiscovery {
    public static func standardSearchDirectories(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [String] {
        let home = homeDirectory.path
        var directories: [String] = [
            "\(home)/.local/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "\(home)/.bun/bin",
            "/usr/bin"
        ]

        if let rawPath = environment["PATH"] {
            for component in rawPath.split(separator: ":").map(String.init) where !component.isEmpty {
                let expanded = (component as NSString).expandingTildeInPath
                if !directories.contains(expanded) {
                    directories.append(expanded)
                }
            }
        }
        return directories
    }

    public static func findExecutable(
        named binaryName: String,
        searchDirectories: [String]? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL? {
        let dirs = searchDirectories ?? standardSearchDirectories(
            environment: environment,
            homeDirectory: homeDirectory
        )
        let fm = FileManager.default
        for dir in dirs {
            let expandedDir = (dir as NSString).expandingTildeInPath
            let candidatePath = (expandedDir as NSString).appendingPathComponent(binaryName)
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: candidatePath, isDirectory: &isDir),
               !isDir.boolValue,
               fm.isExecutableFile(atPath: candidatePath) {
                return URL(fileURLWithPath: candidatePath)
            }
        }
        return nil
    }

    /// Returns a child process environment with `PATH` enriched so Node/Bun/Homebrew-backed CLIs work from GUI `.app`.
    public static func enrichedEnvironment(
        base: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [String: String] {
        var env = base
        let dirs = standardSearchDirectories(environment: base, homeDirectory: homeDirectory)
        env["PATH"] = dirs.joined(separator: ":")
        if env["HOME"] == nil {
            env["HOME"] = homeDirectory.path
        }
        return env
    }

    /// Lightweight, non-blocking `--version` probe with timeout for harness health checks.
    public static func probeVersion(
        executableURL: URL,
        arguments: [String] = ["--version"],
        environment: [String: String] = enrichedEnvironment(),
        timeoutSeconds: TimeInterval = 3.0
    ) async -> (succeeded: Bool, version: String?) {
        let output = await HarnessProcessExecutor.run(
            invocation: HarnessInvocation(
                executableURL: executableURL,
                arguments: arguments,
                environment: environment
            ),
            timeoutSeconds: timeoutSeconds
        )
        guard output.exitCode == 0 else {
            return (false, nil)
        }
        let combined = output.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = output.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        let firstLine = (combined.isEmpty ? fallback : combined)
            .components(separatedBy: .newlines)
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (true, firstLine?.isEmpty == false ? firstLine : nil)
    }
}

// MARK: - Built-in Adapters

/// Built-in adapter for Anthropic's Claude Code CLI (`claude`).
public struct ClaudeHarnessAdapter: HarnessAdapter, Sendable {
    public let kind: HarnessKind = .claude
    public let searchDirectories: [String]?
    public let homeDirectory: URL
    public let environment: [String: String]

    public init(
        searchDirectories: [String]? = nil,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        self.searchDirectories = searchDirectories
        self.homeDirectory = homeDirectory
        self.environment = environment
    }

    public func discoverBinary() -> URL? {
        HarnessBinaryDiscovery.findExecutable(
            named: kind.defaultBinaryName,
            searchDirectories: searchDirectories,
            environment: environment,
            homeDirectory: homeDirectory
        )
    }

    public func checkStatus() async -> HarnessStatus {
        guard let binaryURL = discoverBinary() else {
            return HarnessStatus(
                kind: kind,
                isInstalled: false,
                isConfigured: false,
                binaryURL: nil,
                version: nil,
                detail: "未检测到 claude 命令（建议安装 Claude Code CLI）"
            )
        }

        let fm = FileManager.default
        let claudeDir = homeDirectory.appendingPathComponent(".claude", isDirectory: true)
        let credentialCandidates = [
            claudeDir.appendingPathComponent(".credentials.json").path,
            claudeDir.appendingPathComponent("credentials.json").path,
            claudeDir.appendingPathComponent("settings.json").path,
            homeDirectory.appendingPathComponent(".claude.json").path
        ]
        let hasClaudeDir = fm.fileExists(atPath: claudeDir.path)
        let hasCredentialsFile = credentialCandidates.contains { fm.fileExists(atPath: $0) }
        let hasAPIKey = !(environment["ANTHROPIC_API_KEY"] ?? "").isEmpty
        let isConfigured = hasCredentialsFile || hasClaudeDir || hasAPIKey

        let env = HarnessBinaryDiscovery.enrichedEnvironment(base: environment, homeDirectory: homeDirectory)
        let probe = await HarnessBinaryDiscovery.probeVersion(executableURL: binaryURL, environment: env)

        return HarnessStatus(
            kind: kind,
            isInstalled: true,
            isConfigured: isConfigured,
            binaryURL: binaryURL,
            version: probe.version,
            detail: isConfigured ? "已就绪（检测到 ~/.claude 配置）" : "已安装，请先运行 `claude` 完成登录"
        )
    }

    public var supportsNativeSessionResume: Bool { true }

    public func buildInvocation(prompt: String, workingDirectory: URL?, readOnly: Bool) throws -> HarnessInvocation {
        try buildInvocation(
            prompt: prompt,
            workingDirectory: workingDirectory,
            readOnly: readOnly,
            config: .default
        )
    }

    public func buildInvocation(
        prompt: String,
        workingDirectory: URL?,
        readOnly: Bool,
        config: HarnessExecutionConfig
    ) throws -> HarnessInvocation {
        guard let binaryURL = discoverBinary() else {
            throw HarnessAdapterError.binaryNotFound(kind)
        }
        _ = readOnly
        var args = [
            "-p", prompt,
            "--permission-mode", config.permissionMode,
            "--output-format", "text",
            "--effort", config.effort.rawValue
        ]
        if let modelID = config.explicitModelID {
            args.append(contentsOf: ["--model", modelID])
        }
        if let sessionID = config.sessionID {
            let normalized = sessionID.uuidString.lowercased()
            if config.resumeSession {
                args.append(contentsOf: ["--resume", normalized])
            } else {
                args.append(contentsOf: ["--session-id", normalized])
            }
        }
        return HarnessInvocation(
            executableURL: binaryURL,
            arguments: args,
            environment: HarnessBinaryDiscovery.enrichedEnvironment(base: environment, homeDirectory: homeDirectory),
            workingDirectory: workingDirectory
        )
    }
}

/// Built-in adapter for OpenAI Codex CLI (`codex`).
public struct CodexHarnessAdapter: HarnessAdapter, Sendable {
    public let kind: HarnessKind = .codex
    public let searchDirectories: [String]?
    public let homeDirectory: URL
    public let environment: [String: String]

    public init(
        searchDirectories: [String]? = nil,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        self.searchDirectories = searchDirectories
        self.homeDirectory = homeDirectory
        self.environment = environment
    }

    public func discoverBinary() -> URL? {
        HarnessBinaryDiscovery.findExecutable(
            named: kind.defaultBinaryName,
            searchDirectories: searchDirectories,
            environment: environment,
            homeDirectory: homeDirectory
        )
    }

    public func checkStatus() async -> HarnessStatus {
        guard let binaryURL = discoverBinary() else {
            return HarnessStatus(
                kind: kind,
                isInstalled: false,
                isConfigured: false,
                binaryURL: nil,
                version: nil,
                detail: "未检测到 codex 命令"
            )
        }

        let authPath = homeDirectory.appendingPathComponent(".codex/auth.json").path
        let hasAuthFile = FileManager.default.fileExists(atPath: authPath)
        let hasAPIKey = !(environment["OPENAI_API_KEY"] ?? "").isEmpty
        let env = HarnessBinaryDiscovery.enrichedEnvironment(base: environment, homeDirectory: homeDirectory)
        let probe = await HarnessBinaryDiscovery.probeVersion(executableURL: binaryURL, environment: env)
        let isConfigured = hasAuthFile || hasAPIKey || probe.succeeded

        return HarnessStatus(
            kind: kind,
            isInstalled: true,
            isConfigured: isConfigured,
            binaryURL: binaryURL,
            version: probe.version,
            detail: hasAuthFile ? "已就绪（检测到 ~/.codex/auth.json）" : (isConfigured ? "已就绪" : "已安装，未检测到登录凭证")
        )
    }

    public func buildInvocation(prompt: String, workingDirectory: URL?, readOnly: Bool) throws -> HarnessInvocation {
        try buildInvocation(
            prompt: prompt,
            workingDirectory: workingDirectory,
            readOnly: readOnly,
            config: .default
        )
    }

    public func buildInvocation(
        prompt: String,
        workingDirectory: URL?,
        readOnly: Bool,
        config: HarnessExecutionConfig
    ) throws -> HarnessInvocation {
        guard let binaryURL = discoverBinary() else {
            throw HarnessAdapterError.binaryNotFound(kind)
        }
        _ = readOnly
        var args = [
            "exec",
            "--skip-git-repo-check",
            "--approve-for-me",
            "-c", "model_reasoning_effort=\"\(config.effort.rawValue)\""
        ]
        if let modelID = config.explicitModelID {
            args.append(contentsOf: ["-m", modelID])
        }
        args.append(prompt)
        return HarnessInvocation(
            executableURL: binaryURL,
            arguments: args,
            environment: HarnessBinaryDiscovery.enrichedEnvironment(base: environment, homeDirectory: homeDirectory),
            workingDirectory: workingDirectory
        )
    }
}

/// Built-in adapter for Antigravity CLI (`agy`).
public struct AgyHarnessAdapter: HarnessAdapter, Sendable {
    public let kind: HarnessKind = .agy
    public let searchDirectories: [String]?
    public let homeDirectory: URL
    public let environment: [String: String]

    public init(
        searchDirectories: [String]? = nil,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        self.searchDirectories = searchDirectories
        self.homeDirectory = homeDirectory
        self.environment = environment
    }

    public func discoverBinary() -> URL? {
        HarnessBinaryDiscovery.findExecutable(
            named: kind.defaultBinaryName,
            searchDirectories: searchDirectories,
            environment: environment,
            homeDirectory: homeDirectory
        )
    }

    public func checkStatus() async -> HarnessStatus {
        guard let binaryURL = discoverBinary() else {
            return HarnessStatus(
                kind: kind,
                isInstalled: false,
                isConfigured: false,
                binaryURL: nil,
                version: nil,
                detail: "未检测到 agy 命令"
            )
        }

        let env = HarnessBinaryDiscovery.enrichedEnvironment(base: environment, homeDirectory: homeDirectory)
        let probe = await HarnessBinaryDiscovery.probeVersion(executableURL: binaryURL, environment: env)

        return HarnessStatus(
            kind: kind,
            isInstalled: true,
            isConfigured: probe.succeeded,
            binaryURL: binaryURL,
            version: probe.version,
            detail: probe.succeeded ? "已就绪（\(probe.version ?? "agy")）" : "已安装，但版本检查未通过"
        )
    }

    public func buildInvocation(prompt: String, workingDirectory: URL?, readOnly: Bool) throws -> HarnessInvocation {
        try buildInvocation(
            prompt: prompt,
            workingDirectory: workingDirectory,
            readOnly: readOnly,
            config: .default
        )
    }

    public func buildInvocation(
        prompt: String,
        workingDirectory: URL?,
        readOnly: Bool,
        config: HarnessExecutionConfig
    ) throws -> HarnessInvocation {
        guard let binaryURL = discoverBinary() else {
            throw HarnessAdapterError.binaryNotFound(kind)
        }
        _ = readOnly
        var args = [
            "-p", prompt,
            "--mode", config.permissionMode,
            "--effort", config.effort.rawValue
        ]
        if let modelID = config.explicitModelID {
            args.append(contentsOf: ["--model", modelID])
        }
        return HarnessInvocation(
            executableURL: binaryURL,
            arguments: args,
            environment: HarnessBinaryDiscovery.enrichedEnvironment(base: environment, homeDirectory: homeDirectory),
            workingDirectory: workingDirectory
        )
    }
}

/// Built-in adapter for Google Gemini CLI (`gemini`).
public struct GeminiHarnessAdapter: HarnessAdapter, Sendable {
    public let kind: HarnessKind = .gemini
    public let searchDirectories: [String]?
    public let homeDirectory: URL
    public let environment: [String: String]

    public init(
        searchDirectories: [String]? = nil,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        self.searchDirectories = searchDirectories
        self.homeDirectory = homeDirectory
        self.environment = environment
    }

    public func discoverBinary() -> URL? {
        HarnessBinaryDiscovery.findExecutable(
            named: kind.defaultBinaryName,
            searchDirectories: searchDirectories,
            environment: environment,
            homeDirectory: homeDirectory
        )
    }

    public func checkStatus() async -> HarnessStatus {
        guard let binaryURL = discoverBinary() else {
            return HarnessStatus(
                kind: kind,
                isInstalled: false,
                isConfigured: false,
                binaryURL: nil,
                version: nil,
                detail: "未检测到 gemini 命令"
            )
        }

        let geminiDir = homeDirectory.appendingPathComponent(".gemini", isDirectory: true).path
        let hasGeminiDir = FileManager.default.fileExists(atPath: geminiDir)
        let hasAPIKey = !(environment["GEMINI_API_KEY"] ?? "").isEmpty
        let env = HarnessBinaryDiscovery.enrichedEnvironment(base: environment, homeDirectory: homeDirectory)
        let probe = await HarnessBinaryDiscovery.probeVersion(executableURL: binaryURL, environment: env)
        let isConfigured = hasGeminiDir || hasAPIKey || probe.succeeded

        return HarnessStatus(
            kind: kind,
            isInstalled: true,
            isConfigured: isConfigured,
            binaryURL: binaryURL,
            version: probe.version,
            detail: isConfigured ? "已就绪" : "已安装，未检测到本地配置"
        )
    }

    public func buildInvocation(prompt: String, workingDirectory: URL?, readOnly: Bool) throws -> HarnessInvocation {
        guard let binaryURL = discoverBinary() else {
            throw HarnessAdapterError.binaryNotFound(kind)
        }
        _ = readOnly
        return HarnessInvocation(
            executableURL: binaryURL,
            arguments: ["-p", prompt],
            environment: HarnessBinaryDiscovery.enrichedEnvironment(base: environment, homeDirectory: homeDirectory),
            workingDirectory: workingDirectory
        )
    }
}

// MARK: - Registry

/// Thread-safe registry of pluggable Coding Plan CLI harnesses.
public final class HarnessRegistry: Sendable {
    private let adaptersLock: OSAllocatedUnfairLock<[HarnessKind: any HarnessAdapter]>

    public init(adapters: [any HarnessAdapter]? = nil) {
        let initialAdapters: [any HarnessAdapter] = adapters ?? [
            ClaudeHarnessAdapter(),
            CodexHarnessAdapter(),
            AgyHarnessAdapter()
        ]
        var map: [HarnessKind: any HarnessAdapter] = [:]
        for adapter in initialAdapters {
            map[adapter.kind] = adapter
        }
        self.adaptersLock = OSAllocatedUnfairLock(initialState: map)
    }

    public func register(_ adapter: any HarnessAdapter) {
        adaptersLock.withLock { map in
            map[adapter.kind] = adapter
        }
    }

    public func adapter(for kind: HarnessKind) -> (any HarnessAdapter)? {
        adaptersLock.withLock { map in
            map[kind]
        }
    }

    public var allAdapters: [any HarnessAdapter] {
        adaptersLock.withLock { map in
            HarnessKind.allCases.compactMap { map[$0] }
        }
    }

    public func checkStatus(for kind: HarnessKind) async -> HarnessStatus {
        guard let adapter = adapter(for: kind) else {
            return HarnessStatus(
                kind: kind,
                isInstalled: false,
                isConfigured: false,
                detail: "未注册适配器"
            )
        }
        return await adapter.checkStatus()
    }

    /// Concurrently checks status of all registered harnesses and returns them ordered by `HarnessKind.allCases`.
    public func checkAllStatuses() async -> [HarnessStatus] {
        let adapters = allAdapters
        return await withTaskGroup(of: HarnessStatus.self) { group in
            for adapter in adapters {
                group.addTask {
                    await adapter.checkStatus()
                }
            }
            var collected: [HarnessKind: HarnessStatus] = [:]
            for await status in group {
                collected[status.kind] = status
            }
            return HarnessKind.allCases.compactMap { collected[$0] }
        }
    }

    /// Selects the preferred harness if ready, otherwise falls back to the first ready (or installed) harness.
    public func firstAvailableHarness(preferred: HarnessKind? = nil) async -> HarnessKind? {
        if let preferred {
            let status = await checkStatus(for: preferred)
            if status.isReady {
                return preferred
            }
        }
        let statuses = await checkAllStatuses()
        if let ready = statuses.first(where: \.isReady) {
            return ready.kind
        }
        return statuses.first(where: \.isInstalled)?.kind
    }
}
