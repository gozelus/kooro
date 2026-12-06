---
name: Capi
description: Pure native macOS app launcher and clipboard studio in the Flexoki warm ink-and-paper palette.
colors:
  paper: "#FFFCF0"
  paper-elevated: "#F2F0E5"
  paper-border: "#E6E4D9"
  paper-border-strong: "#DAD8CE"
  paper-ink: "#100F0F"
  paper-ink-secondary: "#6F6E69"
  paper-ink-faint: "#B7B5AC"
  ink: "#100F0F"
  ink-elevated: "#1C1B1A"
  ink-hover: "#282726"
  ink-border: "#282726"
  ink-border-strong: "#343331"
  ink-text: "#CECDC3"
  ink-text-secondary: "#878580"
  ink-text-faint: "#575653"
  accent-light: "#BC5215"
  accent-dark: "#DA702C"
  running-light: "#66800B"
  running-dark: "#879A39"
  link-light: "#24837B"
  link-dark: "#3AA99F"
  media-light: "#205EA6"
  media-dark: "#4385BE"
  pinned-light: "#AD8301"
  pinned-dark: "#D0A215"
  danger-light: "#AF3029"
  danger-dark: "#D14D41"
typography:
  search:
    fontFamily: "-apple-system, SF Pro Text, PingFang SC, sans-serif"
    fontSize: "16px"
    fontWeight: 400
    lineHeight: 1.35
    letterSpacing: "-0.01em"
  row-title:
    fontFamily: "-apple-system, SF Pro Text, PingFang SC, sans-serif"
    fontSize: "13.5px"
    fontWeight: 500
    lineHeight: 1.35
    letterSpacing: "0em"
  row-subtitle:
    fontFamily: "-apple-system, SF Pro Text, PingFang SC, sans-serif"
    fontSize: "12px"
    fontWeight: 400
    lineHeight: 1.35
    letterSpacing: "0em"
  section-header:
    fontFamily: "-apple-system, SF Pro Text, PingFang SC, sans-serif"
    fontSize: "11px"
    fontWeight: 600
    lineHeight: 1.3
    letterSpacing: "0.02em"
  code-preview:
    fontFamily: "SF Mono, ui-monospace, Menlo, monospace"
    fontSize: "12px"
    fontWeight: 400
    lineHeight: 1.58
    letterSpacing: "0em"
  keycap:
    fontFamily: "SF Mono, ui-monospace, Menlo, monospace"
    fontSize: "10.5px"
    fontWeight: 500
    lineHeight: 1
    letterSpacing: "0em"
rounded:
  panel: "14px"
  row: "8px"
  chip: "6px"
  keycap: "5px"
  popover: "10px"
spacing:
  xs: "4px"
  sm: "8px"
  md: "12px"
  lg: "16px"
components:
  panel-shell:
    backgroundColor: "{colors.ink}"
    textColor: "{colors.ink-text}"
    rounded: "{rounded.panel}"
    width: "660px"
  search-input:
    backgroundColor: "{colors.ink}"
    textColor: "{colors.ink-text}"
    typography: "{typography.search}"
    padding: "14px 16px"
  result-row-selected:
    backgroundColor: "{colors.ink-elevated}"
    textColor: "{colors.ink-text}"
    rounded: "{rounded.row}"
    padding: "8px 10px"
  keycap-badge:
    backgroundColor: "{colors.ink-elevated}"
    textColor: "{colors.ink-text-secondary}"
    typography: "{typography.keycap}"
    rounded: "{rounded.keycap}"
    padding: "3px 6px"
  filter-chip-active:
    backgroundColor: "{colors.ink-elevated}"
    textColor: "{colors.accent-dark}"
    rounded: "{rounded.chip}"
    padding: "4px 10px"
  cockpit-popover:
    backgroundColor: "{colors.ink}"
    textColor: "{colors.ink-text}"
    rounded: "{rounded.popover}"
    width: "368px"
  approval-card:
    backgroundColor: "{colors.ink-elevated}"
    textColor: "{colors.ink-text}"
    rounded: "{rounded.row}"
    padding: "10px"
  assistant-route-row:
    backgroundColor: "{colors.ink-elevated}"
    textColor: "{colors.ink-text}"
    rounded: "{rounded.row}"
    padding: "8px 10px"
---

# Design System: Capi

## Overview

**Creative North Star: "The Letterpress Command Instrument"**

Capi is a daily-driver macOS command surface designed to feel like an ink-on-paper precision instrument rather than a marketing portal. Built around Steph Ango's Flexoki color system—warm analog paper in light mode and deep warm charcoal ink in dark mode—every surface eliminates harsh `#FFFFFF` glare, cold `#000000` voids, and generic purple-blue AI gradients.

Because Capi is an **Operate**-mode tool summoned 50–100 times per day, familiarity and speed outrank ornament. Standard macOS patterns govern window behavior, keyboard navigation, and Settings, while the visual world expresses itself strictly through four disciplined contributions: the Flexoki paper-and-ink palette, SF Pro / SF Mono typographic contrast, calm compact density, and one signature move—**proof-mark match highlighting**, where matched characters and Pinyin phonetic proofs illuminate in warm burnt orange like an editor's ink annotation on a clean sheet.

**Key Characteristics:**
- **Zero Chrome Noise:** No upgrade banners, walkthrough rows, AI badges, or decorative cards—the very first row is always the highest-ranked real action.
- **Dual Native Surface Material:** Defaults to crisp **Solid Ink & Paper** for maximum scan contrast, with an optional **Tinted Liquid Glass** mode (`glassEffect` on macOS 26+, `NSVisualEffectView` fallback on macOS 14–15) that automatically degrades to solid when macOS Reduce Transparency is active.
- **Zero-Latency Tactility:** Instant local search (zero debounce) paired with critically damped springs (`damping: 1.0`, `response: 0.22s`)—zero bouncy overshoot.

## Colors

Warm monochromatic paper-and-ink steps provide structural hierarchy; mineral pigments are reserved strictly for semantic signals and never used as decorative fills.

### Primary
- **Burnt Orange Ink** (`#BC5215` light / `#DA702C` dark): Search caret, matched fuzzy/Pinyin characters, active filter chip label, and Capi brand mark.

### Secondary
- **Moss Green** (`#66800B` light / `#879A39` dark): Running-application indicator dot, local Coding Plan CLI ready dot, non-destructive `批准执行` button, and transient confirmation states.
- **Mineral Cyan** (`#24837B` light / `#3AA99F` dark): URL and file-path indicators in Clipboard History, `[对方]` todo ownership tags, memory directory links (`~/.capi/memory/`), and inline note citations.
- **Cobalt Ink** (`#205EA6` light / `#4385BE` dark): Image item badges in Clipboard History.
- **Ochre Yellow** (`#AD8301` light / `#D0A215` dark): Pinned clipboard item star indicator and agent `待确认` status pill.
- **Vermilion Red** (`#AF3029` light / `#D14D41` dark): Destructive actions (Delete clipboard item, Clear unpinned history, Quit / Force Quit app, Cancel running task), overdue todo timestamps, and active live meeting recording pill (`[■ 结束记会 14:22]`).

### Neutral
- **Light Mode (Paper):** Primary ground Warm Paper (`#FFFCF0`), elevated/selected surface and preview sheet Parchment (`#F2F0E5`), structural hairline borders (`#E6E4D9` / `#DAD8CE`), primary text Deep Ink (`#100F0F`, 18.4:1 contrast), secondary readable text Stone (`#6F6E69`, 5.0:1 contrast), non-essential decorative hairlines (`#B7B5AC`).
- **Dark Mode (Ink):** Primary ground Deep Ink (`#100F0F`), elevated/selected surface and footer Charcoal (`#1C1B1A`), structural hairline borders (`#282726` / `#343331`), primary text Warm Chalk (`#CECDC3`, 12.1:1 contrast), secondary readable text Ash (`#878580`, 5.5:1 contrast), non-essential structural hints (`#575653`).

### Named Rules
**The 8% Pigment Rule.** Mineral accent colors never cover large surfaces; at least 92% of the panel remains warm Paper or Charcoal Ink so the eye snaps straight to the matched characters and active row.

**The Contrast Floor Rule.** Every readable label, placeholder, and timestamp uses Primary or Secondary text tokens (≥ 4.5:1 contrast). Faint tokens (`#575653` dark / `#B7B5AC` light) are strictly forbidden on readable copy and reserved for dividers or subtle icon strokes.

## Typography

**Primary UI Font:** SF Pro Text (system default, with PingFang SC for CJK optical harmony)
**Monospace Data Font:** SF Mono (system monospaced)

**Character:** Calm, legible native macOS typography where SF Pro carries all human UI labels and SF Mono is disciplined strictly for real data—code/text previews, hex color readouts, file paths, and compact keycap legends.

### Hierarchy
- **Search Input** (Regular 400, 16pt, line-height 1.35, tracking `-0.01em`): Leading command input in both Launcher and Clipboard modes.
- **Row Title** (Medium 500, 13.5pt, line-height 1.35): Application name or single-line clipboard summary; matched character runs step up to Semibold 600 in Burnt Orange Ink.
- **Row Subtitle** (Regular 400, 12pt, line-height 1.35): Localized alternate name, Pinyin match proof (e.g., `wx`), running state, or clipboard item count.
- **Section Header** (Semibold 600, 11pt, line-height 1.3, tracking `+0.02em`): Quiet section labels (`常用`, `应用`, `内建`) in SF Pro—never styled with faux-terminal uppercase monospace.
- **Code / Text Specimen** (SF Mono Regular 400, 12pt, line-height 1.58): Right-pane full text preview in Clipboard History.
- **Keycap & Tabular Data** (SF Mono Medium 500, 10.5pt, tabular numerals): Keyboard shortcut pills (`⌘1`, `⇧⌘V`, `⌘K`, `↵`) and character/pixel counts.

### Named Rules
**The Real-Data Monospace Rule.** SF Mono appears only on code snippets, file paths, hex codes, timestamps, and keycaps—never as decorative styling on headings or section labels.

## Layout

- **Panel Footprint:** Fixed `660pt` width for comfortable two-column clipboard legibility without crowding a 13" MacBook screen.
  - **Root Launcher Mode:** Dynamic height up to `440pt` (52pt search bar + scrollable result list up to 8 visible rows at 42pt each + 34pt footer bar).
  - **Clipboard History Mode:** Smoothly morphs in place to `468pt` height (52pt search bar + 36pt filter strip + `346pt` split workspace divided `46%` list / `54%` preview + 34pt footer bar).
- **Screen Placement:** Always opens on the display currently containing the mouse cursor, horizontally centered and anchored at `22%` from the top of the visible screen frame (avoiding menubar collision and multi-monitor jumps).
- **Spacing Rhythm:** `4pt` micro-gaps, `8pt` list inset and row-to-row rhythm (`2pt` vertical gap between rows), `12pt` internal split-pane padding, `16pt` horizontal search-bar padding.
- **Settings Window:** Standard resizable macOS window (`520 × 440pt` default, native traffic lights visible) using SwiftUI `.formStyle(.grouped)` with tab sections: `通用与快捷键`、`外观材质`、`剪贴板与隐私`、`助理与记忆`.
- **Menu Bar Cockpit Popover (v0.2):** Fixed `368pt` width, scrollable interior capped at `520pt` height between a `44pt` top bar and a `36pt` bottom quick bar, ensuring comfortable fit on 13" MacBook displays without clipping.

## Elevation & Depth

Depth uses **two clean layers only**:
1. **Window-to-Desktop Separation:** Native `NSPanel` shadow (`hasShadow = true`) plus a single `1pt` perimeter hairline (`ink-border` / `paper-border-strong`) anchors the floating launcher cleanly over busy editor windows or light wallpapers.
2. **In-Window Flat Tonal Layering:** Inside the panel, zero drop shadows are used on rows, chips, or preview panes. Hierarchy comes strictly from tonal step shifts (`paper` -> `paper-elevated`; `ink` -> `ink-elevated`) and `1pt` structural hairlines. Only the transient `⌘K` Actions Popover floats above the footer with a soft elevation shadow (`0 12px 32px rgba(16, 15, 15, 0.36)` dark / `0 10px 28px rgba(16, 15, 15, 0.14)` light) anchored directly to its trigger.

### Material Modes
- **Solid Ink & Paper (Default):** `98%` opaque Flexoki surface for razor-sharp contrast and instant visual parsing.
- **Tinted Liquid Glass (Optional in Settings):** Uses native macOS 26 `.glassEffect(.regular.tint(...), in: .rect(cornerRadius: 14))` lightly tinted with Flexoki Paper/Ink (falling back to `NSVisualEffectView(.hudWindow)` + Flexoki tint overlay on macOS 14–15). Automatically respects `accessibilityReduceTransparency` by reverting to Solid Ink & Paper.

### Motion Grammar
- **Panel Summon / Dismiss:** Instantaneous presentation (`0ms` input delay) with an ultra-subtle `90ms` opacity materialize—never blocks typing on the first keystroke.
- **Mode & Popover Transitions:** Critically damped spring (`response: 0.22`, `dampingFraction: 1.0`) for Launcher ↔ Clipboard height morph and `⌘K` popover reveal from bottom-right anchor. Under `accessibilityReduceMotion`, collapses to a `120ms` cross-fade.

### Named Rules
**The Flat-Interior Rule.** Shadows separate floating windows and transient popovers from what lies beneath; surfaces inside the panel rely strictly on Flexoki tonal steps and `1pt` hairlines.

## Shapes

- **Panel Shell:** Continuous squircle corners (`14pt` radius via `.continuous`).
- **Selected Result Row & List Item:** Continuous corners (`8pt` radius) nested concentrically inside the `8pt` list inset (`14 - 8` optical alignment -> `8pt` comfortable pill).
- **Filter Chips & Pills:** `6pt` radius (never full pill capsules for multi-word tabs, keeping crisp rectangular precision).
- **Keycaps:** `5pt` radius, `20pt` minimum width, `19pt` height, `1pt` border (`ink-border-strong` / `paper-border`).
- **App Icons:** Native macOS squircle icons rendered at `24 × 24pt` in Launcher rows and `16 × 16pt` as source-app badges in Clipboard metadata.

## Components

### Search Bar
Calm single-line command header at the top of the panel (`52pt` height, `16pt` horizontal padding, bottom `1pt` hairline).
- **Root Mode:** Leading SF Symbol `magnifyingglass` (15pt, secondary ink), borderless `NSTextField` / SwiftUI `TextField` with Burnt Orange cursor tint, trailing quiet shortcut hint pill (dynamically reflecting the user's configured Clipboard hotkey—default `⇧⌘V 剪贴板`, hidden when unbound—with Launcher defaulting to `⌘⌘` Double Command) clickable to enter Clipboard History.
- **Clipboard Mode:** Leading interactive `← Esc` back pill (clicking returns to Root), search field (`筛选剪贴板历史…`), trailing live count badge (`128 条`).

### Result Row (Launcher)
High-scanability horizontal row (`42pt` height, `8px 10px` padding, `8pt` radius).
- **Selected State:** Full tonal fill (`ink-elevated` / `paper-elevated`) with a subtle full `1pt` border (`ink-border-strong` / `paper-border-strong`)—**no one-sided accent bar**.
- **Hover State:** Half-step subtle fill (`ink-hover` at 50% / `paper-elevated` at 60%) that never overrides keyboard selection visually.
- **Content Anatomy:** `24pt` native app icon (with a `4pt` Moss Green dot centered `3pt` beneath if running) → App name (matched characters Semibold in Burnt Orange) → optional muted subtitle (localized Chinese/English name or Pinyin match hint) → flexible spacer → quiet category text (`应用` / `内建`) + tabular `⌘1`–`⌘9` keycap.

### Clipboard Split Workspace
Two-pane workstation inside the same panel (`46%` left feed / `54%` right specimen sheet, divided by a `1pt` hairline).
- **Filter Bar:** Compact inline strip (`全部` / `文本` / `图片` / `已固定`, cycleable via `Tab`) using tonal active fill + Burnt Orange text.
- **Left Feed Row:** Compact `36pt` height, `8pt` radius. Leading `18pt` semantic badge (SF Symbol for text/link/file, real mini thumbnail for images, actual filled swatch for hex colors, Ochre star overlay when pinned) → single-line truncated preview → relative timestamp (`刚刚`, `3m`, `昨天`).
- **Right Preview Pane:** Tinted with elevated surface (`ink-elevated` / `paper-elevated`). Upper area renders full scrollable text in `SF Mono`, centered scaled image with checkerboard-free neutral frame, or large color swatch card with Hex/RGB values. Bottom pinned metadata table (`1pt` top hairline) lists Source App (with 14pt icon), Content Type & Size/Dimensions, and Exact Copy Time.

### Contextual Actions Popover (`⌘K`)
Anchored directly above the bottom-right `操作 ⌘K` footer trigger (`236pt` width, `10pt` radius).
- **Launcher App Actions:** 打开 (`↵`), 在访达中显示 (`⌘↵`), 复制路径 (`⇧⌘C`), 退出应用 (`⌘Q`, shown only when running), 强制退出 (`⌥⌘Q`, Vermilion Red, shown only when running).
- **Clipboard Item Actions:** 粘贴到当前应用 (`↵`), 仅复制到剪贴板 (`⌘↵`), 固定 / 取消固定 (`⌘P`), 删除此条 (`⌫`, Vermilion Red), 清空未固定历史 (`⇧⌘⌫`, Vermilion Red).

### Footer Action Bar
Persistent `34pt` bottom strip (`ink-elevated` / `paper-elevated`, `1pt` top hairline) grounding wayfinding without clutter.
- **Left:** Subtle `7pt` Burnt Orange rounded square mark + current surface name (`Capi` or `剪贴板历史`) or transient Moss Green status feedback (`已复制`, `已固定`).
- **Right:** Primary action (`打开 ↵` or `粘贴 ↵` in primary ink weight) + secondary hint (`操作 ⌘K` clickable trigger).

### Shortcut Recorder (Settings)
User-configurable hotkey controls in Settings (`呼出启动器` defaulting to `⌘⌘` Double Command; `直达剪贴板历史` defaulting to `⇧⌘V`)—no global shortcut is ever hardcoded.
- **Resting State:** `SF Mono` badge (`⌘⌘ 双击` or `⇧ ⌘ V`) inside a `6pt`-radius Flexoki surface box (`ink`/`paper` ground, `1pt` `border-strong`), with clear (`⌫` / `×`) support.
- **Recording State:** `1pt` Burnt Orange border (`#BC5215` light / `#DA702C` dark) + subtle Burnt Orange tint fill, showing `"连按两次修饰键或按下组合键…"` (`Esc` cancels, `⌫` unbinds).
- **Bindings & Conflict Hints:** Supports modifier double-tap (`⌘⌘`, `⌥⌥`, `⌃⌃`, `⇧⇧`) and standard modifier+key chords, with non-intrusive conflict hints when a chord overlaps macOS input-source switching (`⌃Space` / `⌥Space`).

### Menu Bar Cockpit (`368pt`, v0.2)
Compact persistent command instrument anchored to the macOS menu bar (`MenuBarCockpitView`), structured in four flat tonal zones with zero interior drop shadows:
- **Top Bar (`44pt`):** `8pt` Burnt Orange brand mark + `"私人助理"` title → quick dual-stream meeting pill (`[● 开始记会]` at rest; solid Vermilion `[■ 结束记会 14:22]` with `SF Mono` tabular elapsed timer and paired high-contrast Paper/Ink label while recording) → `26 × 26pt` Settings gear button (`accessibilityLabel("打开设置")`). When recording, a `30pt` elevated strip immediately beneath displays the `双轨：麦克风 + 系统声` badge and `REC` indicator.
- **Coding Plan Strip (`Coding Plan`):** Compact 2-column grid for local Coding Plan CLIs (`Claude`, `Codex`, `Antigravity`, `Gemini`). Each `8pt`-radius tile shows a `6pt` Moss Green (ready) or Ash (missing) dot, status/quota subtitle (`SF Mono` strictly on quota figures), and a clickable Burnt Orange `默认路由` pill with a full `1pt` accent border when active.
- **Background Agents & Action Approval Card (`Agents`):**
  - *Running Task:* Prompt summary, harness badge, live `SF Mono` elapsed timer, and a quiet Vermilion `取消` button.
  - *Action Approval Card:* Flat `elevated` container (`8pt` radius, full `1pt` `border-strong`—never a one-sided accent bar) with an Ochre `待确认` pill, concise diagnosis prose, and nested `ground` command blocks showing each exact shell command in `SF Mono` (`11.5pt`) above three explicit actions: **`批准执行`** (Moss Green fill for safe actions, Burnt Orange for destructive actions, paired with Paper/Ink label >= 4.5:1), **`忽略`**, and **`记住：别碰此项`** (writes the target entity directly into `GUARDRAILS.md`).
- **Todos & Recent Notes (`待办 & 纪要`):** Top 4 upcoming/overdue items in a grouped tonal container with one-click check circle, `[我]` (Burnt Orange) / `[对方]` (Mineral Cyan) ownership badge, `SF Mono` due time (Vermilion when overdue), click-through source meeting note title, `+30m` `SF Mono` snooze chip, and a header link opening `~/.capi/memory/` in Finder.
- **Bottom Quick Bar (`36pt`):** Dynamic launcher hotkey keycap + `"呼出指令框"` on the left; Vermilion `"退出 Capi"` on the right.

### Launcher Inline Assistant & Meeting Bar (v0.2)
Embedded seamlessly inside the `660pt` Root Launcher (`LauncherAssistantCardView`) when natural-language input or meeting keywords (`记会` / `录音`) are detected:
- **Route Choice Rows (`46pt` height, `8pt` radius):** Matches `LauncherRowView` geometry exactly (full tonal fill + full `1pt` border when selected). Row 1 (`↵`): **后台交给 `<Harness>` 排查（面板立即收起，查完汇报）**; Row 2 (`⌘↵`): **面板内直接速答（检索本地记忆与会议纪要）**.
- **Inline Memory Answer Card:** Flat `elevated` sheet (`10pt` radius, `1pt` `border-strong`) rendering concise Markdown answers with selectable text, clickable source meeting note citation chips (`SF Mono` dates), a one-click `复制` button, and a bottom escalation row to hand off deeper work to `<Harness>`.

### Assistant & Memory Settings Tab (`助理与记忆`, v0.2)
Matches `SettingsView` grouped Flexoki layout in both interactive `.formStyle(.grouped)` and headless `isSnapshotMode`:
- **Default Coding Harness Slots:** Lists detected local CLIs (`claude`, `codex`, `agy`, `gemini`) with `SF Mono` executable paths, one-click `设为默认` / `默认路由` selection, and a manual refresh trigger.
- **Permanent Guardrails (`GUARDRAILS.md`):** Inline `SF Mono` (`12pt`) `TextEditor` inside a `ground`-filled `8pt`-radius frame (`.scrollContentBackground(.hidden)`), paired with helper copy explaining that rules are injected on every dispatch regardless of model.
- **Ephemeral TTL Space Reclamation:** Pickers for `.m4a` audio auto-expiration (`1/3/7[default]/14/30 天`) and raw transcript/task-log expiration (`7/30[default]/90 天`, noting pinned items and `GUARDRAILS.md` never expire), macOS Reminders sync toggle (`同步会议待办至 macOS「提醒事项」`), live `SF Mono` disk footprint readout (`当前占用 12.4 MB · 录音 11.8 MB · 记忆文本 0.6 MB`), and an **`立即清理过期文件`** trigger.

## Do's and Don'ts

### Do:
- **Do** highlight matched fuzzy and Pinyin characters in Burnt Orange (`#BC5215` / `#DA702C`) so users instantly see why a result ranked first.
- **Do** keep the default first row actionable on Return (`↵`) the millisecond the panel opens.
- **Do** support full keyboard parity (`↑/↓`, `⌃P/⌃N`, `⌘1–9`, `⌘K`, `⌘P`, `Tab`, `Esc`, `⌘,`) alongside pointer hover and right-click context menus.
- **Do** make every global hotkey user-configurable (supporting both modifier double-tap like `⌘⌘` and standard chords) and reflect the active binding dynamically in all UI shortcut pills.
- **Do** honor macOS `accessibilityReduceMotion`, `accessibilityReduceTransparency`, and `colorSchemeContrast` automatically.
- **Do** give every icon-only button a descriptive VoiceOver label and use modern SwiftUI `.foregroundStyle()` and `@Observable`.

### Don't:
- **Don't** render pure `#FFFFFF` backgrounds, `#000000` backgrounds, or purple/blue gradient fills anywhere in the app.
- **Don't** place a one-sided colored vertical bar inside rounded selection rows—use full tonal fills and full `1pt` borders.
- **Don't** add promotional banners, walkthrough prompts, tip strips, or kicker eyebrows above headings.
- **Don't** use `SF Mono` for section titles or prose labels; reserve monospace strictly for code, paths, hex values, timestamps, and keycaps.
- **Don't** use bouncy under-damped springs (`damping < 1.0`) or artificial debounce delays on search input.
