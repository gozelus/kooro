# AGENTS.md — Kooro Engineering, UI/UX Philosophy & Hard Verification Standard

All coding agents and pull-request contributors working in this repository MUST treat this document and [`Sources/Capi/Theme/LIQUID_GLASS_HIG_STANDARD.md`](Sources/Capi/Theme/LIQUID_GLASS_HIG_STANDARD.md) as **hard, non-negotiable constraints**. Violations are automatically rejected by `UIUXPhilosophyGateTests`, `LiquidGlassComplianceTests`, `--verify-uiux-gates`, and required GitHub Actions CI checks.

## 0. Kooro Core Product Positioning (Permanent North Star)
1. **macOS Pure Native & Zero-Mouse Keyboard Speed**: Built strictly in native Swift / AppKit / SwiftUI for instant summon and zero-latency response; every core interaction is 100% keyboard-driven without ever requiring the mouse.
2. **100% On-Device Personal Agent Embedded in a Raycast-Class Launcher**: Instant `随查随到` answers & fuzzy recall right inside the launcher, backed by permanent structured local memory (`~/.kooro/`). **All user data and AI dependencies stay 100% local on-device** — zero unrequested cloud uploads, 100% private & secure.
3. **24/7 Ambient Perception & Memory Organization**: Continuously perceives what the user is doing (active apps/windows), what they have read/viewed, and what they have heard (meetings/audio), automatically distilling structured facts, episodes, and todos into the local memory vault.
4. **Dual-Surface Hardware-Native Architecture (`Kooro Notch Dynamic Island` + `Kooro Launcher`)**: Ongoing todos, live perception state, background task status, and non-focus-stealing `⌥↵` / `⌥⎋` prompts live in the **Mac Notch Dynamic Island (`灵动岛`)** fused with the top screen notch; active search, window management, and `随查随到` instant recall live in the `⌥Space` Spotlight Launcher.

## 1. Locked Brand Identity & Mascot (Plan 0 — Never Alter)
- **App Name & Bundle ID**: **`Kooro`** (`com.kooro.app`), packaged via [`scripts/build_kooro.sh`](scripts/build_kooro.sh) into `Kooro.app`. User-facing `Capibara` strings are forbidden in `Sources/`.
- **3D Titanium Silver Cube Mascot**: [`Sources/Capi/Views/Mascot/MascotRenderer.swift`](Sources/Capi/Views/Mascot/MascotRenderer.swift) and the matching icon renderer in `scripts/build_kooro.sh` are **permanently locked**. Never change the titanium silver palette (`0xECEAE3`, `0xD1CDC4`, `0x9B978E`), solid eye fill (`0x161817`), dashed meridian/equator seams (`dash:`), or mouthless geometry.

## 2. Native macOS 26 Spotlight Single-Sheet Glass & Controls
- **Zero Outer Black Border**: [`LauncherPanel`](Sources/Capi/App/LauncherPanel.swift) uses a `48pt` `shadowGutter` where `.glassEffect(.regular)` (T1) or `fallbackExteriorShadow` (T2/T3) renders soft elevation. `LauncherPanel.hasShadow` MUST stay `false` unconditionally (`hasShadow = true` makes macOS WindowServer stroke a `1pt` dark rim around the shadow gutter).
- **Single-Sheet L1 Glass**: All Launcher UI sits directly on one primary `.glassEffect(.regular)` shell (`NSGlassEffectView` for [`CapiNotificationBanner`](Sources/Capi/Views/Notification/CapiNotificationBanner.swift)). Never nest `.glassEffect` or `wellBackgroundShape` / `wellStrokeShape` search boxes inside the shell.
- **No Unnecessary Inner Borders**: Only use `1pt` inner borders on pills/tiles/keycaps when `colorSchemeContrast == .increased` (`Increase Contrast`).
- **Native Pill Controls & Zero Live/Snapshot Divergence**:
  - Floating panel mode selectors (`后台` | `快答`, clipboard filters, cockpit brain switchers) and menus (`spotlightMenuPill` + AppKit `NSMenu` popup; `capiGlassPillButton`) must use native soft translucent capsules with **at most 1** prominent `#007AFF` CTA (`prominent: true`), **zero** font-weight toggling on selection (`HIG-SEG` / `M-45`), and `!reduceMotion && !isSnapshotMode` gating on sliding pills.
  - Forbidden on floating glass panels: `.pickerStyle(.segmented)`, `.menuStyle(.borderlessButton)`, `.capiSystemButton`, `.buttonStyle(.glass*)` inside an L1 shell, and snapshot-only pill forks (`snapshotScopePill`).
- **Official Apple Icons Only (`G-14`)**: Top-level apps/files use `NSWorkspace` icons via `AppIconCache`; built-in actions use verified `SF Symbols` validated against `NSImage(systemSymbolName:)`; custom hand-drawn `Canvas`/`Path` vector graphics are forbidden anywhere in `Sources/Capi/Views/**` outside locked [`MascotRenderer.swift`](Sources/Capi/Views/Mascot/MascotRenderer.swift).
- **Zero AI-Slop Badge & Manifesto Pill Spam**: Never add colored mode/capability/marketing pills, kickers, or self-explanatory status tags (e.g., `"随查随到"`, `"本地记忆"`, `"100% 本地"`, `"跨引擎不断流"`, `"换引擎不断流"`, `"毫秒检索"`, or idle perception ticker text) inside search inputs, Notch Dynamic Island idle state, or cards.

## 3. Keyboard-First & Zero Mouse-Only Policy
- **Zero Mouse-Only Features & Zero Mouse-Guiding Back/Stage Buttons**: Every interactive control across `Launcher`, `Clipboard`, `ActionsPopover`, and stage views MUST have a real keyboard shortcut wired in [`CapiAppModel.handlePanelKeyCommand`](Sources/Capi/State/CapiAppModel.swift), universal `⌘K` contextual action coverage (`currentContextualActions`), and an explicit `.capiKeyboardBinding("...")` modifier ([`FlexokiTheme.swift`](Sources/Capi/Theme/FlexokiTheme.swift)). Detail stage views ([`LauncherStageDetailViews.swift`](Sources/Capi/Views/Launcher/LauncherStageDetailViews.swift)) MUST contain **0 standalone `Button`s** (use passive non-clickable `StageKeycapFooterBar` shortcut legends instead), and [`LauncherSearchWellView.swift`](Sources/Capi/Views/Launcher/LauncherSearchWellView.swift) / [`ClipboardHistoryView.swift`](Sources/Capi/Views/ClipboardHistoryView.swift) MUST NEVER render clickable `chevron.left` / `arrow.left` back buttons. Enforced statically by `UIUXPhilosophyGateTests.testZeroMouseOnlyInteractiveControls` (balanced-brace AST scan over all `Button`s) and behaviorally across 7 stages in `--verify-uiux-gates` (`verifyZeroMouseOnlyAndMouseCoexistenceGate`).
- Never add persistent mouse-click nag bars or context banners (`frontmostContextBar`, `"点击附带"`, `"点击"`, `"Click"`, `"请用鼠标"`).
- All interactive elements in [`RootLauncherView.swift`](Sources/Capi/Views/RootLauncherView.swift), `Sources/Capi/Views/Launcher/`, [`ExpandingComposerField.swift`](Sources/Capi/Views/ExpandingComposerField.swift), [`ClipboardHistoryView.swift`](Sources/Capi/Views/ClipboardHistoryView.swift), [`ActionsPopoverView.swift`](Sources/Capi/Views/ActionsPopoverView.swift), and [`MenuBarCockpitView.swift`](Sources/Capi/Views/Assistant/MenuBarCockpitView.swift) must be keyboard-accessible `Button`s, never `.onTapGesture`, `TapGesture(`, `.onLongPressGesture`, or hover-gated buttons.

## 4. Native Spotlight Zero-Jitter Motion & Top-Pinned Geometry
- **Zero Raw Animations in Views**: `Sources/Capi/Views/**` must NEVER contain raw `.spring(...)`, `.easeInOut(...)`, `.easeOut(...)`, `.linear(...)`, etc. Route every view animation through [`CapiMotion`](Sources/Capi/Theme/FlexokiTheme.swift).
- **Fixed Typing Window Height & Instantaneous List Filter**: [`CapiAppModel`](Sources/Capi/State/CapiAppModel.swift) locks idle typing height to `canonicalLauncherIdleHeight` (`368pt`). Do NOT animate panel height changes or per-row transitions (`itemIDs`, `idleContentKind`, `matchedGeometryEffect(id: "launcherSel")`) on keystrokes.
- **Top-Pinned Curtain Resize**: Never call `animator().setFrame` on `LauncherPanel`. Mode resizes keep the top card edge (`maxCardTopDrift <= 0.5pt`) pinned synchronously on `@MainActor` (`notifyDesiredPanelHeight()` without `Task.yield()`).

## 5. 120fps Scroll Performance Architecture
- Launcher & Clipboard lists must virtualize via `LazyVStack`, use pre-rasterized bounded `<= 96px` [`AppIconCache`](Sources/Capi/System/AppActionService.swift) `NSBitmapImageRep` bitmaps + `prewarm(...)`, compute shortcut digits in `O(1)`, and suppress stationary-cursor hover selection churn (`boundsDidChangeNotification` + `didLiveScrollNotification`) during scrolling.

## 6. Mandatory Verification Before Opening a PR
Run both commands from a directory where Xcode Swift toolchain can execute cleanly (if running outside sandbox restrictions, from the repo root):
```bash
swift test -Xswiftc -warnings-as-errors
bash ./scripts/verify_kooro.sh
```
GitHub Actions (`Build, Test & UIUX Gate (macOS)` in [`.github/workflows/ci.yml`](.github/workflows/ci.yml)) runs `swift test -Xswiftc -warnings-as-errors` (which executes all `UIUXPhilosophyGateTests` and `LiquidGlassComplianceTests` gates `G-1`..`G-14` automatically), `bash ./scripts/build_kooro.sh release`, `--smoke-test`, and `--verify-uiux-gates` on every push and pull request. Merging into `main` is blocked unless all gates pass.
