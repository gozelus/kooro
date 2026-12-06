# Product Context: Capi

## Positioning
Capi is an open-source, pure native macOS launcher and clipboard history manager built in Swift (AppKit + SwiftUI) with zero third-party dependencies, zero accounts, zero upsell banners, and zero telemetry.

## Problem It Solves
Modern macOS launchers have drifted toward noisy SaaS platforms: upgrade prompts hijacking the default Return key, persistent walkthrough banners, forced AI entry points, and heavy memory footprints. Capi returns to the essence of a daily keyboard instrument: open an app or recover a copied item in under two keystrokes.

## Core Scope (v1 MVP)
1. **App Launcher**
   - Instant fuzzy, acronym, and Chinese Pinyin / Pinyin-initial search (`wx` / `weixin` / `微信` -> WeChat; `vsc` -> Visual Studio Code).
   - Frequency + recency (Frecency) ranking with zero ad slots or pinned promotional rows.
   - Running-app status indicators and contextual keyboard actions (`⌘K`: Open, Reveal in Finder, Copy Path, Quit / Force Quit).
2. **Clipboard History**
   - Automatic background capture for plain text, URLs, hex/RGB colors, images (PNG/TIFF), and copied file paths.
   - Privacy-first filtering: ignores concealed/transient pasteboard types (1Password, Apple Passwords, Bitwarden, Keychain) and user-excluded apps.
   - Split-pane search & rich preview with pinning (`⌘P`), deduplication, and one-keystroke paste back into the previously active app (`↵`) or copy-only (`⌘↵`).
3. **Configurable Global Hotkeys**
   - Never hardcode shortcuts: users can freely record, rebind, or disable global triggers in Settings with live UI keycap updates.
   - Native support for **modifier double-tap** (default `⌘⌘` Double Command for Launcher, using bare-tap duration + `CGEventSource` key-down guard so `⌘C`/`⌘V` chords never misfire) alongside **standard key chords** (default `⇧⌘V` for Clipboard History via Carbon `RegisterEventHotKey`).

## Core Scope (v0.2 Personal Assistant & Ephemeral Memory)
Building on v1's zero-latency launcher and clipboard foundation, v0.2 turns Capi into a local-first **Personal Assistant Cockpit** that reuses the Coding Plan CLIs already installed on your Mac—still with zero accounts, zero extra API keys, zero cloud lock-in, and zero promotional chrome.

1. **Menu Bar Cockpit (`368pt` Popover)**
   - **Coding Plan Status Strip**: Auto-detects local Coding Plan CLIs (`Claude`, `Codex`, `Antigravity`, `Gemini`), showing live readiness and one-click default route switching (`默认路由`).
   - **Background Agents & Action Approval Cards**: Dispatched natural-language tasks run asynchronously in the background without blocking the launcher. When an agent proposes a system or shell command, Capi surfaces a crisp **Action Approval Card** with diagnosis summary, exact `SF Mono` command, and three explicit decisions: **`批准执行`**, **`忽略`**, and **`记住：别碰此项`** (appends the target entity directly to `~/.capi/memory/GUARDRAILS.md` so no future model ever proposes touching it again).
   - **Todos & Recent Notes**: Displays the top 4 upcoming/overdue action items (`[我]` / `[对方]` tags, `SF Mono` due times, one-click completion, `+30m` snooze, click-through to the source meeting note) plus one-click access to `~/.capi/memory/` in Finder.
2. **Launcher Inline Assistant & Meeting Bar**
   - Typing a natural-language query (e.g. `帮我看看现在电脑为什么这么卡`, `? 上次开会定的排期`) reveals two keyboard-first routes inside the `660pt` panel: `↵` **后台交给 `<Harness>` 排查（面板立即收起，查完汇报）** or `⌘↵` **面板内直接速答（检索本地记忆与会议纪要）** with inline concise Markdown answers and clickable note citations.
   - Typing `记会` / `录音` triggers or stops dual-stream meeting recording directly from the keyboard.
3. **Dual-Stream Meeting Recorder**
   - Captures microphone + macOS system audio simultaneously (`双轨：麦克风 + 系统声`) from either the Menu Bar Cockpit pill (`[● 开始记会]` / `[■ 结束记会 14:22]`) or the Launcher.
   - Produces local Markdown meeting notes with structured summaries and `[我]` / `[对方]` action items, with optional sync of personal todos to macOS Reminders (`提醒事项`).
4. **Ephemeral TTL Memory (`~/.capi/memory/`)**
   - Open, human-readable Markdown + YAML frontmatter directory that works seamlessly with external tools (Obsidian, `tobi/qmd`, `engram`, `basic-memory`).
   - Permanent **`GUARDRAILS.md`** rules are injected into every agent dispatch regardless of which model or CLI is selected.
   - Automatic TTL space reclamation keeps local disk lean by default: `.m4a` audio recordings expire after `7 days` (`1/3/7/14/30 days` configurable) and raw transcripts/task logs expire after `30 days` (`7/30/90 days` configurable), while pinned notes and `GUARDRAILS.md` are retained permanently.

## Non-Goals
- No Capi cloud accounts, telemetry, subscription paywalls, or bundled SaaS AI sidebar.
- No closed proprietary database for personal memory—everything stays plain local Markdown + YAML frontmatter.
- macOS-only (Swift 6, macOS 14+ baseline with native macOS 26 Liquid Glass enhancement).

## Surface Mode
**Operate** — Every pixel serves speed, scanability, keyboard muscle memory, and calm visual restraint across 100+ daily invocations.
