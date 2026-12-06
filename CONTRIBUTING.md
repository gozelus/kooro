# Contributing to Capi

Welcome! Capi is an open-source, pure native macOS launcher, clipboard studio, and local-first personal assistant built in **Swift 6 (AppKit + SwiftUI)** with zero third-party dependencies, zero accounts, and zero cloud lock-in.

Whether you want to plug in your favorite Coding Plan CLI, connect a local memory indexer, improve Pinyin ranking, or polish the Flexoki UI, this guide gives you copy-pasteable starting points.

---

## Quick Start

### Requirements
- macOS 14.0+ (macOS 26+ for native Liquid Glass)
- Xcode 16+ / Swift 6 toolchain

### Build, Test & Verify Locally

```bash
# Compile with warnings treated as errors (matches CI)
swift build -Xswiftc -warnings-as-errors

# Run the full unit test suite with warnings treated as errors
swift test -Xswiftc -warnings-as-errors

# Build signed app bundle at dist/Kooro.app
make app

# Headless smoke test (isolated stores, app scan, Pinyin search)
dist/Kooro.app/Contents/MacOS/Kooro --smoke-test

# Render high-DPI Liquid Glass UI snapshots for visual inspection
dist/Kooro.app/Contents/MacOS/Kooro --render-snapshots .private/snapshots
```

---

## 1. Adding a New Coding Plan CLI (`HarnessAdapter`) in One File

Capi never asks users for extra API keys or paid AI subscriptions—it dispatches background tasks to the Coding Plan CLIs already authenticated on the user's Mac (`claude`, `codex`, `agy`, `gemini`, and any community adapter).

To add support for a new CLI (such as **`opencode`**, **`aider`**, **`kimi`**, or **`ollama`**), add **one file** conforming to `HarnessAdapter` and register it in the harness registry.

### Copy-Pasteable Template: `OpenCodeAdapter.swift`

Create `Sources/CapiCore/Assistant/Adapters/OpenCodeAdapter.swift`:

```swift
import Foundation

/// Single-file Coding Plan CLI adapter for `opencode`.
/// Copy and adjust `id`, `displayName`, `commandName`, and `buildArguments`
/// to support `aider`, `kimi`, `ollama`, or any local agent CLI.
public struct OpenCodeAdapter: HarnessAdapter, Sendable {
    public let id = "opencode"
    public let displayName = "OpenCode"
    public let commandName = "opencode"

    public init() {}

    /// Locate the CLI binary in standard macOS PATH locations.
    public func detectExecutable(searchPaths: [String]) -> String? {
        for directory in searchPaths {
            let candidate = URL(fileURLWithPath: directory)
                .appendingPathComponent(commandName)
                .path
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    /// Build non-interactive CLI arguments.
    /// `guardrails` is automatically loaded from `~/.capi/memory/GUARDRAILS.md`
    /// and must always be prepended so every model respects the user's permanent rules.
    public func buildArguments(
        prompt: String,
        guardrails: String,
        workingDirectory: URL?
    ) -> [String] {
        var composedPrompt = prompt
        let trimmedRules = guardrails.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedRules.isEmpty {
            composedPrompt = """
            [PERMANENT USER GUARDRAILS — NEVER VIOLATE]
            \(trimmedRules)

            [TASK]
            \(prompt)
            """
        }

        // Non-interactive one-shot execution returning structured stdout.
        var args = ["run", "--format", "json", composedPrompt]
        if let workingDirectory {
            args.insert(contentsOf: ["--dir", workingDirectory.path], at: 1)
        }
        return args
    }

    /// Parse raw CLI stdout into a diagnosis summary and zero or more proposed actions
    /// for Capi's human-in-the-loop Action Approval Card (`批准执行` / `忽略` / `记住：别碰此项`).
    public func parseOutput(_ stdout: String) -> HarnessExecutionResult {
        let trimmed = stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        // Return diagnosis + proposed shell commands; Capi never executes
        // proposed actions without explicit user approval in the Cockpit.
        return HarnessExecutionResult(
            diagnosisSummary: trimmed,
            proposedActions: []
        )
    }
}
```

### Quick Command Reference for Other CLIs

| CLI | `id` | `commandName` | Typical Non-Interactive Invocation |
| :--- | :--- | :--- | :--- |
| **OpenCode** | `"opencode"` | `"opencode"` | `opencode run --format json "<prompt>"` |
| **Aider** | `"aider"` | `"aider"` | `aider --yes-always --no-auto-commits --message "<prompt>"` |
| **Kimi CLI** | `"kimi"` | `"kimi"` | `kimi --print --prompt "<prompt>"` |
| **Ollama** | `"ollama"` | `"ollama"` | `ollama run qwen2.5-coder:14b "<prompt>"` |

### Registration & Test Checklist
1. Register your adapter in the default adapter list (e.g., `HarnessRegistry.defaultAdapters`).
2. Add a pure unit test in `Tests/CapiCoreTests/` covering:
   - `buildArguments` includes `GUARDRAILS.md` rules verbatim when non-empty.
   - `parseOutput` handles both valid output and malformed/empty output gracefully without crashing.
   - `detectExecutable` returns `nil` cleanly when the binary is absent.
3. Run `swift test -Xswiftc -warnings-as-errors`.

---

## 2. Adding a Custom `MemoryBackend` (or Hooking Up `tobi/qmd`, `engram`, `basic-memory`)

Capi intentionally stores all personal memory as **plain, human-readable Markdown + YAML frontmatter** under `~/.capi/memory/` so your notes never belong to a proprietary database—and so you can pair Capi with your favorite local search or knowledge tool.

### Open Directory Layout (`~/.capi/memory/`)

```text
~/.capi/memory/
├── GUARDRAILS.md                      # Permanent red-line rules (never auto-deleted)
├── meetings/
│   └── 2026-12-03-capi-v02-review.md  # Meeting notes + YAML frontmatter + todos
├── notes/
│   └── pinned-architecture.md         # Standalone notes (`pinned: true` never expires)
├── audio/
│   └── 2026-12-03-1422.m4a            # Dual-stream recordings (TTL default: 7 days)
└── logs/
    └── 2026-12-03-task-cpu.md         # Background agent transcripts/logs (TTL default: 30 days)
```

### YAML Frontmatter Schema

Every Markdown file in `meetings/`, `notes/`, and `logs/` uses a simple, tool-friendly YAML frontmatter block:

```markdown
---
id: "2026-12-03-capi-v02-review"
title: "Capi v0.2 设计评审"
created_at: "2026-12-03T14:22:00+08:00"
kind: "meeting"           # meeting | note | task_log
pinned: false             # true -> exempt from TTL auto-cleanup forever
ttl_days: 30              # optional per-file override
audio_file: "../audio/2026-12-03-1422.m4a"
tags: ["capi", "design", "v0.2"]
todos:
  - id: "todo-1"
    title: "确认 v0.2 菜单栏交互切图与快捷键文案"
    owner: "me"           # me ([我]) | other ([对方])
    due_at: "2026-12-03T16:00:00+08:00"
    completed: false
---

## 结论摘要
- 菜单栏 Cockpit 宽度固定为 `368pt`，延续 Flexoki 纸墨层级。
- 录音默认 7 天自动清理，常驻红线与已固定项永久保留。
```

### Copy-Pasteable `MemoryBackend` Example (Bridging `tobi/qmd`)

Because the on-disk format is standard Markdown, you can plug in external local search engines—such as **[tobi/qmd](https://github.com/tobi/qmd)**, **`engram`**, or **`basic-memory`**—by implementing `MemoryBackend` in one file:

```swift
import Foundation

/// Example `MemoryBackend` delegating local hybrid search over `~/.capi/memory/`
/// to `qmd` (https://github.com/tobi/qmd), while falling back cleanly if unavailable.
public struct QMDMemoryBackend: MemoryBackend, Sendable {
    public let id = "qmd"
    public let displayName = "QMD Local Search"
    public let memoryRootURL: URL
    public let qmdExecutablePath: String

    public init(
        memoryRootURL: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".capi/memory", isDirectory: true),
        qmdExecutablePath: String = "/opt/homebrew/bin/qmd"
    ) {
        self.memoryRootURL = memoryRootURL
        self.qmdExecutablePath = qmdExecutablePath
    }

    public var isAvailable: Bool {
        FileManager.default.isExecutableFile(atPath: qmdExecutablePath)
    }

    /// Query `~/.capi/memory/` and return ranked snippets with file paths for inline Launcher answers.
    public func search(query: String, limit: Int = 5) async throws -> [MemorySearchHit] {
        guard isAvailable else { return [] }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: qmdExecutablePath)
        process.arguments = [
            "search",
            query,
            "--collection", "capi-memory",
            "--limit", String(limit),
            "--json"
        ]

        let stdoutPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = FileHandle.nullDevice

        try process.run()
        process.waitUntilExit()

        let data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        guard process.terminationStatus == 0, !data.isEmpty else { return [] }

        return try parseQMDHits(from: data)
    }

    private func parseQMDHits(from data: Data) throws -> [MemorySearchHit] {
        struct RawHit: Decodable {
            let title: String?
            let path: String
            let snippet: String
            let score: Double?
        }

        let decoded = try JSONDecoder().decode([RawHit].self, from: data)
        return decoded.map { hit in
            MemorySearchHit(
                title: hit.title ?? URL(fileURLWithPath: hit.path).deletingPathExtension().lastPathComponent,
                filePath: hit.path,
                snippet: hit.snippet,
                score: hit.score ?? 1.0
            )
        }
    }
}
```

### Connecting Other Local Memory Tools
- **`tobi/qmd`**: Point a QMD collection at `~/.capi/memory`:
  ```bash
  qmd collection add ~/.capi/memory --name capi-memory --mask "**/*.md"
  qmd embed
  ```
- **`engram` / `basic-memory`**: Point their workspace/vault root directly at `~/.capi/memory/` (or symlink `~/.capi/memory/notes` into your existing vault). Because Capi reads and writes standard Markdown + YAML frontmatter and respects `pinned: true`, external edits stay 100% compatible with Capi's TTL cleanup and inline quick-answer index.

---

## 3. Design & Engineering Guardrails (PR Checklist)

Before opening a pull request, please verify:

- [ ] **Swift 6 Clean Build & Tests**: Both `swift build -Xswiftc -warnings-as-errors` and `swift test -Xswiftc -warnings-as-errors` pass with zero warnings.
- [ ] **Zero Core Dependencies**: Keep `Package.swift` free of third-party packages; use native AppKit, SwiftUI, Foundation, Carbon, and AVFoundation/ScreenCaptureKit APIs.
- [ ] **Flexoki Palette Only**: Never introduce `#FFFFFF`, `#000000`, or purple/blue AI gradients. Use `FlexokiPalette` tokens (`ground`, `elevated`, `borderStrong`, `accent`, `running`, `link`, `pinned`, `danger`).
- [ ] **Letterpress Craft Rules** (see [DESIGN.md](DESIGN.md)):
  - Text contrast >= `4.5:1` on all readable copy (never use `palette.faint` for readable text).
  - Zero one-sided colored accent bars inside rounded cards/rows—use full tonal fills and full `1pt` borders.
  - Zero interior drop shadows inside the Launcher, Cockpit, or Settings surfaces.
  - Reserve `SF Mono` strictly for real data (commands, file paths, timers, quotas, due times, keycaps, `GUARDRAILS.md`).
- [ ] **Accessibility & Snapshots**: Give every icon-only button an `.accessibilityLabel(...)`, respect `accessibilityReduceMotion` / `accessibilityReduceTransparency`, and support `isSnapshotMode` (`SnapshotSafeScrollView`) in new SwiftUI views.
- [ ] **Privacy First**: Never log clipboard contents, guardrails, or meeting transcripts to external endpoints or system console logs.
