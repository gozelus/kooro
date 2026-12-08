# Capi Liquid Glass + HIG Motion Standard (v1.0, ratified 2026-12-06)

> **Status:** Canonical design specification for every user-visible Capi surface.
> **Scope:** macOS 26 (Tahoe, Liquid Glass) primary target · macOS 14–15 fallback · `isSnapshotMode` offline renderer.
> **Authority:** Phase 2 code and visual acceptance is judged **only** against this file. If a change
> conflicts with this file, the change is rejected or this file is amended first, with an Apple citation.
> **Canonical path:** `Sources/Capi/Theme/LIQUID_GLASS_HIG_STANDARD.md` (repo-root and `.agents/rules`
> mirrors are optional copies; when they disagree, this file wins).

---

## 0. How to read this document

### 0.1 Rule classes

Every normative statement is tagged with one of these:

| Tag | Meaning |
|---|---|
| **[APPLE]** | Apple states it directly in the HIG, a WWDC25 session, or API documentation. Cited by source ID (§0.3). |
| **[APPLE-API]** | Apple publishes the API or default value; Capi has to use that API or default. |
| **[CAPI-TOKEN]** | Apple publishes **no number** for this (for example a launcher corner radius or a duration in ms). Capi picks one value, and that value has to obey the cited Apple rule. Tokens may change only by amending this file. |
| **[FINDING]** | Observed in the current code or screenshots (2026-12-06). This is what Phase 2 has to fix. |

Nothing here is "by convention". If a value has no Apple source, it is marked **[CAPI-TOKEN]** and tied to the Apple rule that limits it.

### 0.2 Verification note

Sources were checked on 2026-12-06 with `developer.apple.com`-scoped web search. That search returns summarized page content. It does not fetch the raw page. The URLs below are Apple's canonical documentation paths. During Phase 2, a reviewer who finds an Apple page that contradicts a rule here must file an amendment. The reviewer must not silently deviate.

### 0.3 Source registry (exact Apple sources)

| ID | Source |
|---|---|
| **HIG-MAT** | HIG › Foundations › Materials (Liquid Glass + standard materials) — `https://developer.apple.com/design/human-interface-guidelines/materials` |
| **HIG-MOT** | HIG › Foundations › Motion — `https://developer.apple.com/design/human-interface-guidelines/motion` |
| **HIG-LAY** | HIG › Foundations › Layout — `https://developer.apple.com/design/human-interface-guidelines/layout` |
| **HIG-COL** | HIG › Foundations › Color — `https://developer.apple.com/design/human-interface-guidelines/color` |
| **HIG-ACC** | HIG › Foundations › Accessibility (color & contrast, Reduce Transparency, Increase Contrast, Reduce Motion) — `https://developer.apple.com/design/human-interface-guidelines/accessibility` |
| **HIG-DM** | HIG › Foundations › Dark Mode — `https://developer.apple.com/design/human-interface-guidelines/dark-mode` |
| **HIG-SFS** | HIG › Foundations › SF Symbols (animations) — `https://developer.apple.com/design/human-interface-guidelines/sf-symbols` |
| **HIG-BTN** | HIG › Components › Buttons — `https://developer.apple.com/design/human-interface-guidelines/buttons` |
| **HIG-POP** | HIG › Components › Popovers — `https://developer.apple.com/design/human-interface-guidelines/popovers` |
| **HIG-PNL** | HIG › Components › Panels (macOS) — `https://developer.apple.com/design/human-interface-guidelines/panels` |
| **HIG-SET** | HIG › Patterns › Settings — `https://developer.apple.com/design/human-interface-guidelines/settings` |
| **HIG-NOT** | HIG › Patterns › Notifications — `https://developer.apple.com/design/human-interface-guidelines/notifications` |
| **HIG-LA** | HIG › Patterns › Live Activities — `https://developer.apple.com/design/human-interface-guidelines/live-activities` |
| **HIG-SEG** | HIG › Components › Segmented controls — `https://developer.apple.com/design/human-interface-guidelines/segmented-controls` |
| **API-DI** | WidgetKit `DynamicIsland` / `DynamicIslandExpandedRegion` (`.leading`, `.trailing`, `.center`, `.bottom`, `compactLeading`, `compactTrailing`, `minimal`) — `https://developer.apple.com/documentation/widgetkit/dynamicisland` |
| **ALG** | Technology overview: *Adopting Liquid Glass* — `https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass` |
| **ALG-CV** | SwiftUI article: *Applying Liquid Glass to custom views* — `https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views` |
| **W25-219** | WWDC25 Session 219 *Meet Liquid Glass* — `https://developer.apple.com/videos/play/wwdc2025/219/` |
| **W25-356** | WWDC25 Session 356 *Get to know the new design system* (concentricity, fixed / capsule / concentric shapes) — `https://developer.apple.com/videos/play/wwdc2025/356/` |
| **W25-323** | WWDC25 Session 323 *Build a SwiftUI app with the new design* — `https://developer.apple.com/videos/play/wwdc2025/323/` |
| **W25-310** | WWDC25 Session 310 *Build an AppKit app with the new design* — `https://developer.apple.com/videos/play/wwdc2025/310/` |
| **W23-SPR** | WWDC23 Session 10158 *Animate with springs* (duration/bounce spring model) — `https://developer.apple.com/videos/play/wwdc2023/10158/` |
| **API-GE** | `View.glassEffect(_:in:)` — `https://developer.apple.com/documentation/swiftui/view/glasseffect(_:in:)` |
| **API-GLASS** | `Glass` (`.regular`, `.clear`, `.identity`, `.tint(_:)`, `.interactive(_:)`) — `https://developer.apple.com/documentation/swiftui/glass` |
| **API-GEC** | `GlassEffectContainer(spacing:content:)` — `https://developer.apple.com/documentation/swiftui/glasseffectcontainer` |
| **API-GEID** | `View.glassEffectID(_:in:)` — `https://developer.apple.com/documentation/swiftui/view/glasseffectid(_:in:)` |
| **API-GET** | `View.glassEffectTransition(_:)` / `GlassEffectTransition` (`.matchedGeometry`, `.materialize`, `.identity`) — `https://developer.apple.com/documentation/swiftui/view/glasseffecttransition(_:)` |
| **API-GEU** | `View.glassEffectUnion(id:namespace:)` — `https://developer.apple.com/documentation/swiftui/view/glasseffectunion(id:namespace:)` |
| **API-BSG** | `PrimitiveButtonStyle.glass` / `.glassProminent` — `https://developer.apple.com/documentation/swiftui/primitivebuttonstyle/glass`, `https://developer.apple.com/documentation/swiftui/primitivebuttonstyle/glassprominent` |
| **API-CR** | `ConcentricRectangle` / `RoundedRectangle` `.concentric(minimum:)` corner style, `isUniform` — `https://developer.apple.com/documentation/swiftui/concentricrectangle` |
| **API-CS** | `View.containerShape(_:)` — `https://developer.apple.com/documentation/swiftui/view/containershape(_:)` |
| **API-NSGEV** | AppKit `NSGlassEffectView` (`contentView`, `cornerRadius`, `tintColor`, `style`) — `https://developer.apple.com/documentation/appkit/nsglasseffectview` |
| **API-NSGEC** | AppKit `NSGlassEffectContainerView` (`contentView`, `spacing`) — `https://developer.apple.com/documentation/appkit/nsglasseffectcontainerview` |
| **API-NSVEV** | AppKit `NSVisualEffectView` (`material`, `blendingMode`, `state`, `maskImage`) — `https://developer.apple.com/documentation/appkit/nsvisualeffectview` |
| **API-ANIM** | SwiftUI `Animation.smooth` / `.snappy` / `.bouncy` / `.spring(duration:bounce:blendDuration:)` — `https://developer.apple.com/documentation/swiftui/animation` |
| **API-MGE** | `View.matchedGeometryEffect(id:in:properties:anchor:isSource:)` — `https://developer.apple.com/documentation/swiftui/view/matchedgeometryeffect(id:in:properties:anchor:issource:)` |
| **API-CT** | `ContentTransition.numericText(value:)` / `.numericText(countsDown:)` / `.symbolEffect(_:)` / `.opacity` — `https://developer.apple.com/documentation/swiftui/contenttransition` |
| **API-SE** | `View.symbolEffect(_:options:value:)` / `symbolEffect(_:options:isActive:)` — `https://developer.apple.com/documentation/swiftui/view/symboleffect(_:options:value:)` |
| **API-RM** | `EnvironmentValues.accessibilityReduceMotion` — `https://developer.apple.com/documentation/swiftui/environmentvalues/accessibilityreducemotion` |
| **API-RT** | `EnvironmentValues.accessibilityReduceTransparency` — `https://developer.apple.com/documentation/swiftui/environmentvalues/accessibilityreducetransparency` |
| **API-CSC** | `EnvironmentValues.colorSchemeContrast` (`.increased`) — `https://developer.apple.com/documentation/swiftui/environmentvalues/colorschemecontrast` |
| **API-NSWS** | `NSWorkspace.accessibilityDisplayShouldReduceMotion` / `…ShouldReduceTransparency` / `…ShouldIncreaseContrast` / `accessibilityDisplayOptionsDidChangeNotification` — `https://developer.apple.com/documentation/appkit/nsworkspace/accessibilitydisplayshouldreducemotion` |
| **API-NSAC** | `NSAnimationContext.runAnimationGroup(_:completionHandler:)`, `duration`, `timingFunction`, `allowsImplicitAnimation` — `https://developer.apple.com/documentation/appkit/nsanimationcontext` |
| **API-HS** | `ShapeStyle` hierarchical styles `.primary`/`.secondary`/`.tertiary`/`.quaternary` — `https://developer.apple.com/documentation/swiftui/hierarchicalshapestyle` |

---

## 1. Design axioms (non-negotiable)

1. **Liquid Glass is the functional layer, not the content.** Liquid Glass "forms a distinct functional layer for controls and navigation elements" that floats above the content layer. Do not use it in the content layer. [APPLE: HIG-MAT, W25-219, ALG]
2. **One piece of glass per floating surface. No glass on glass.** Glass stacked on glass makes the hierarchy muddy. Put vibrant fills and vibrant labels on top of glass, not more glass. When glass is nested, the system itself converts it to a vibrant fill. [APPLE: W25-219, HIG-MAT]
3. **Use system components first. Use custom glass sparingly.** Standard SwiftUI/AppKit components adopt Liquid Glass automatically. Apply custom glass only to the most important functional elements. [APPLE: HIG-MAT, ALG]
4. **Concentricity.** Nested shapes share a center. An inner radius comes from its container's radius minus the padding between them. [APPLE: W25-356, HIG-LAY, API-CR]
5. **Motion has a purpose, stays brief, and can be turned off.** Motion should give feedback or spatial context, and should not be decoration. It should not rely on motion alone to convey information. Avoid motion on high-frequency interactions, or keep it very brief. Every custom animation must honor Reduce Motion. [APPLE: HIG-MOT, HIG-ACC]
6. **Accessibility settings override aesthetics.** Reduce Transparency, Increase Contrast and Reduce Motion must each produce a fully legible, fully functional UI. [APPLE: HIG-ACC, W25-219]
7. **Zero jarring stage or mode jumps, zero per-keystroke list churn** (Kooro mandate v2.0, §6). High-frequency keystroke filtering and selection highlight updates refresh instantaneously inside a **fixed-height (`canonicalLauncherIdleHeight = 368pt`) single-sheet Spotlight shell** so the top edge and rows never bounce or ghost; macro mode/stage transitions animate smoothly top-pinned via `CapiMotion`. [APPLE: HIG-MOT]

---

## 2. Strict layer model

### 2.1 Layers

| Layer | What lives here in Capi | Material | Source |
|---|---|---|---|
| **L0 – Desktop / other apps** | Wallpaper and windows behind Capi | n/a (sampled by glass) | — |
| **L1 – Floating functional shell (Liquid Glass)** | `LauncherPanel` card (launcher + clipboard), Menu Bar Cockpit card, Notification banner card, ⌘K Actions popover when hosted as its own floating window/popover | **Exactly one** Liquid Glass shape per floating window: `Glass.regular` | [APPLE] HIG-MAT, W25-219, API-GE, API-NSGEV |
| **L2 – Controls on the shell** | Search well, scope pills (后台/快答), engine/effort menus, send button, clipboard pill, back chevron, filter tabs, keycaps, chips, footer action hints | **Vibrant fills + vibrant labels** drawn on L1. Never a second `.glassEffect` on top of L1 | [APPLE] W25-219 ("use fills/vibrancy on glass") |
| **L3 – Content inside the shell** | Tray rows, app rows, stage cards (running/fast/recall/meeting), clipboard list and preview, cockpit stream cards, code blocks | Plain fills and standard semantic colors (hierarchical `.quaternary` and similar). **No Liquid Glass** | [APPLE] HIG-MAT ("don't use Liquid Glass in the content layer"; standard materials for content grouping) |
| **L4 – Transient overlay** | ⌘K Actions popover, context menus, native `Menu` pop-ups, tooltips | System-provided (native `.popover`/`NSMenu` adopt Liquid Glass automatically). A custom in-panel overlay must **not** be glass on the shell (see §2.3) | [APPLE] HIG-POP, HIG-MAT, ALG |

### 2.2 Transient-interaction exception

Controls in the content layer that have transient interactions (sliders, toggles while they are being manipulated) may take on Liquid Glass briefly during the interaction. [APPLE: HIG-MAT]
Capi applies this exception **only** through system controls (`Toggle`, `Slider`, `Picker`) that implement it natively. Capi must not hand-roll transient glass on rows.

### 2.3 Rulings for Capi surfaces

| Surface | Ruling |
|---|---|
| `LauncherPanel` card | L1 Liquid Glass shell, `Glass.regular`, untinted (or one restrained semantic tint, §5.3). |
| `LauncherPanel` shell shadow (`shadowGutter = 48pt`) | `hasShadow = false` unconditionally | SwiftUI `.glassEffect` (T1) and `fallbackExteriorShadow` (T2/T3) draw soft shadow inside `48pt` gutter; enabling AppKit `hasShadow = true` creates a dark-mode `1pt` black WindowServer rim |
| Search header (`LauncherSearchWellView`) | Direct L2 Spotlight header on L1 shell (**no inner well border/fill**, 1pt separator hairline only above lower stage) | Matches native macOS 26 Spotlight single-sheet glass without nested box-in-box wireframes. Max **1** prominent `#007AFF` CTA (`↑` send circle) |
| Floating panel buttons | `.capiGlassPillButton(...)` (zero live/snapshot fork) | Identical L2 vibrant fills/capsules in live & snapshot rendering; zero `.capiSystemButton` or `.buttonStyle(.glass*)` inside an already-glass shell |
| Tray / app / command rows | L3. Selection uses a fill (`hoverBg`), never glass. |
| Stage cards (running/fast/recall/meeting) | L3 fills. A card inside a card inside the shell is limited to **two nested fill levels** (§4.4). |
| Clipboard view (`ClipboardHistoryView`) | Same shell. The list/preview split is L3. Filter tabs are L2 (§6 row M-11). |
| ⌘K Actions popover | **Preferred:** native SwiftUI `.popover` (system Liquid Glass, arrow, auto-dismiss on outside click). [APPLE: HIG-POP] **Allowed fallback:** an in-panel overlay drawn with an opaque `panelOpaqueFallback` fill. This is the current behavior and is compliant, because putting glass on glass is not allowed. |
| Notification banner | Its own floating window, so it is its own L1 glass shell. Buttons inside are L2 fills (capsules). |
| Menu Bar Cockpit | L1 shell. The top-bar capsules, drawers and worker strips are L2/L3 fills. Stream cards are L3. |
| Settings window | **Native window chrome.** Toolbar / tab glass comes from the system. Content is a standard grouped `Form`. Capi must **not** paint custom glass or a custom opaque tab bar (see §7.6). [APPLE: HIG-SET, W25-310, W25-323] |

### 2.4 Optional Spotlight-style multi-glass pattern

Capi may split the shell into **sibling** glass shapes, for example a search capsule plus separate action capsules that merge or morph. This is allowed **only** if all of the following hold:
- All sibling shapes sit inside **one** `GlassEffectContainer(spacing:)` (`NSGlassEffectContainerView` in AppKit). [APPLE-API: API-GEC, API-NSGEC, ALG-CV]
- No glass shape sits on top of another glass shape (siblings only).
- Morphing uses `glassEffectID(_:in:)` with a shared `@Namespace`, and `glassEffectUnion` where shapes should read as one piece. [APPLE-API: API-GEID, API-GEU]
This pattern is optional. The single-shell model in §2.3 is the baseline that Phase 2 accepts.

---

## 3. Native macOS 26 implementation contract

### 3.1 Three-tier rendering contract

| Tier | Condition | Shell rendering | Inner rendering |
|---|---|---|---|
| **T1 Native Liquid Glass** | `#available(macOS 26.0, *)` **and** built with Swift ≥ 6.2 (`#if compiler(>=6.2)`) **and** `materialStyle == .liquidGlass` **and** `!reduceTransparency` **and** `!isSnapshotMode` | SwiftUI: `.glassEffect(.regular, in: .rect(cornerRadius: R_shell))`. AppKit host: `NSGlassEffectView` with `cornerRadius = R_shell`, `contentView = hosting view` | Vibrant fills (§5). No custom specular sheen and no rim gradient (§3.3) |
| **T2 Fallback vibrancy** | macOS 14–15, `materialStyle == .liquidGlass`, `!reduceTransparency`, `!isSnapshotMode` | `NSVisualEffectView` (`blendingMode = .behindWindow`, `state = .active`), continuous squircle `maskImage` (existing `RoundedVisualEffectBackdrop`) plus palette tint, sheen and rim | Same fills as T1 |
| **T3 Opaque** | `reduceTransparency == true` **or** `materialStyle == .solid` | Opaque fill `panelOpaqueFallback` / `palette.ground` plus a 1 pt `borderStrong` stroke | Same fills, at Increase-Contrast strength if enabled |
| **T-Snap Deterministic** | `isSnapshotMode == true` | Deterministic opaque `panelOpaqueFallback` fill (**single-pass opaque** so clipped offscreen buffers never double-composite text). **No** AppKit-backed views, **no** `.glassEffect`, **no** `TimelineView`, **no** shadows that need the window gutter | Same controls via `.capiGlassPillButton`, zero UI forks, all animations disabled (§3.5) |

Sources: [APPLE-API: API-GE, API-NSGEV, API-NSVEV, API-RT] · [APPLE: HIG-ACC — system materials swap to opaque under Reduce Transparency, and custom translucent views must do the same].

### 3.2 API usage rules

| Need | macOS 26 API (required) | macOS 14–15 fallback | Source |
|---|---|---|---|
| Shell glass | `.glassEffect(.regular, in: .rect(cornerRadius:))` / `NSGlassEffectView.cornerRadius` | `NSVisualEffectView` + mask | API-GE, API-NSGEV, API-NSVEV |
| Multiple glass siblings | `GlassEffectContainer(spacing:)` / `NSGlassEffectContainerView.spacing`. Containers also reduce render passes | n/a (render as one shell) | API-GEC, API-NSGEC, ALG-CV |
| Glass morph between states | `.glassEffectID(id, in: ns)` + `withAnimation` | `matchedGeometryEffect` on the fill shape | API-GEID, API-MGE |
| Glass insert/remove | `.glassEffectTransition(.matchedGeometry)` when the element is near its source; `.materialize` when it is not | `.transition(.opacity.combined(with: .scale(0.96)))` | API-GET |
| Interactive glass response | `Glass.regular.interactive()`, **only on standalone glass controls** (never on L2 fills) | n/a | API-GLASS |
| Standard buttons on glass windows | `.buttonStyle(.glass)` (secondary) / `.buttonStyle(.glassProminent)` (single primary action per surface) | `.bordered` / `.borderedProminent` | API-BSG, HIG-BTN |
| Concentric inner shapes | `ConcentricRectangle(corners: .concentric(minimum: R_min), isUniform: true)` inside `.containerShape(.rect(cornerRadius: R_outer))` | `RoundedRectangle(cornerRadius: R_table, style: .continuous)` using §4 values | API-CR, API-CS, W25-356 |

**Modifier order.** Apply `.glassEffect` **after** the layout and appearance modifiers (`.frame`, `.padding`) so the glass covers the final content bounds. [APPLE: ALG-CV]

**Buttons inside the shell.** The shell is already glass. Under §1.2, **L2 buttons inside it must not use `.buttonStyle(.glass)` / `.glassProminent`**, because that would put glass on glass. `.glass` / `.glassProminent` are reserved for:
- buttons on non-glass windows (Settings content), and
- standalone glass controls in the §2.4 pattern.
Inside the shell, the primary send button (`sendBg` / `sendFg`) is a solid high-contrast capsule or circle fill. That is compliant as an L2 fill.

### 3.3 Things the T1 path must remove

- The custom `glassSheenTop` / `glassSheenMid` gradient and the custom `rimGradient` in `LauncherPanelSurfaceModifier`. Liquid Glass already renders its own specular highlights and edge lighting. Simulating them on top doubles the effect. [APPLE: W25-219 — glass lensing, specular highlights and adaptive shadow are system-rendered]
- A heavy whole-surface tint (current `CapiPanelSurfaceModifier` uses `.regular.tint(palette.ground.opacity(0.72))`). Tint is for meaning and emphasis, not for repainting the material. [APPLE: HIG-MAT, W25-219, HIG-COL]
- A custom exterior shadow, **if** the native glass already draws depth in the borderless panel. Verify this on device. Two shadows on one shell is a reject (§9 V-7).

### 3.4 Liquid Glass variant choice

| Variant | Capi use | Source |
|---|---|---|
| `.regular` | All shells (launcher, clipboard, cockpit, banner, any standalone glass control) | API-GLASS. Regular adapts luminosity for legibility (W25-219) |
| `.clear` | **Prohibited** in Capi. It is meant for glass over rich media and needs a dimming layer. Capi floats over arbitrary desktops, so legibility cannot be guaranteed | W25-219 (clear needs about a 35% dimming layer over bright content) |
| `.identity` | Allowed only as the "off" state when toggling glass conditionally without changing view identity | API-GLASS |

### 3.5 Deterministic `isSnapshotMode` contract

1. `isSnapshotMode` forces tier T-Snap (§3.1). `ImageRenderer` cannot capture AppKit-backed views (`NSVisualEffectView`, `NSScrollView`, `NSGlassEffectView`). Snapshot surfaces must therefore be pure SwiftUI fills (the existing `SnapshotSafeScrollView` pattern). [APPLE-API: ImageRenderer docs — AppKit/UIKit-backed views are not rendered]
2. All motion tokens resolve to `nil` / `.identity`. Apply `.transaction { $0.disablesAnimations = true }` at the snapshot root. `TimelineView` loops render a fixed phase (current spinner and thinking-dots behavior is compliant).
3. Golden images use fixed color scheme, zoom 1.0, and a fixed clock. They are produced for the full matrix in §9 V-1.
4. Snapshot output is the reference for geometry and color. It is **not** the reference for live glass translucency. Live glass is verified with live captures (`/tmp/capi-live-*`).

---

## 4. Concentric geometry

### 4.1 Formula

$$R_{inner} = \max(R_{min},\; R_{outer} - p)$$

where `p` is the inset between the outer shape's edge and the inner shape's edge (on the side nearest the corner).
[APPLE: W25-356 — concentric shapes compute their radius as the parent radius minus padding; capsules are inherently concentric. API-CR — `.concentric(minimum:)` provides `R_min`.]

### 4.2 Shape classes (W25-356)

| Class | Rule | Capi use |
|---|---|---|
| **Concentric** | Use the formula. On macOS 26, prefer `ConcentricRectangle` + `containerShape` | Search well, rows, stage cards, popover rows, nested cards |
| **Capsule** | `R = height / 2`. Inherently concentric. Use it for controls | Pills, chips, scope toggles, menu labels, banner buttons, filter tabs, send button |
| **Fixed** | Constant radius, regardless of container | Icon tiles (24 pt / R 6), keycaps (19 pt / R 5), color swatches |

### 4.3 Tokens

| Token | Value | Class | Rationale |
|---|---|---|---|
| `R_shell` | **22 pt** | [CAPI-TOKEN] | Apple publishes no launcher radius. 22 pt keeps every child in §4.4 ≥ `R_min` with Capi's 8 pt shell inset. Applied to launcher, clipboard and cockpit shells |
| `R_banner` | **20 pt** | [CAPI-TOKEN] | Smaller, standalone shell. All inner controls are capsules |
| `R_popover` | **14 pt** (in-panel fallback only) | [CAPI-TOKEN] | A native `.popover` uses the system radius and must not be overridden |
| `R_min` | **6 pt** | [CAPI-TOKEN] | Floor passed to `.concentric(minimum:)` [APPLE-API: API-CR] |
| `p_shell` | **8 pt** | [CAPI-TOKEN] | Standard inset of L2/L3 blocks from the shell edge |
| Window corner (Settings) | **System-owned** | [APPLE] | macOS 26 changed window corner radii. Never hard-code or mask the Settings window corners (W25-310) |

All values are multiplied by `capiZoom` via `.z(z)`.

### 4.4 Concentric table (with current state)

| Element | Outer (R) | Inset p | Required R | Current | Status |
|---|---|---|---|---|---|
| Launcher / clipboard shell | — | — | **22** | 22 (`CapiPanelRootView`) | ✅ |
| Search well | 22 | 8 | **14** | 14 (`LauncherSearchWellView`) | ✅ |
| Controls inside well (h 24–26) | 14 | 9–10 | 14−10 = 4 < `R_min` → **Capsule** | Scope pills: Capsule ✅ · back/send: Circle ✅ · clipboard pill: **RR 8** | ❌ clipboard pill → Capsule |
| Context bar "点击附带" tag (h 17) | well | — | **Capsule** | Capsule | ✅ |
| Tray / app / command rows | 22 | 8 | **14** | **12** (`LauncherTrayRowView`) | ❌ → 14 or `ConcentricRectangle` |
| Empty/file-search/quick-note cards | 22 | 8 | **14** | **12** | ❌ → 14 |
| Card nested in stage card | 14 | p (≥ 8) | **max(6, 14−p)** | verify | ⏳ |
| Third nesting level | — | — | **Prohibited** (flatten; §2.3) | cockpit stream → approval card → command field = 3 levels | ❌ |
| Icon tiles 24 pt | — | — | **Fixed 6** | 6 | ✅ |
| Keycap badge 19 pt | — | — | **Fixed 5** | 5 (`KeycapBadge`) | ✅ |
| Inline match/argument tags (h 17–18) | row | — | **Capsule** | RR 4 (pinyin proof, quicklink arg, snippet keyword) | ❌ → Capsule |
| ⌘K popover (fallback) | — | — | **14** | 14 | ✅ |
| ⌘K popover rows | 14 | 6 | **8** | 8 | ✅ |
| Notification banner | — | — | **20** | 20 | ✅ |
| Banner buttons (h 24) | 20 | 11 | **Capsule** | Capsule | ✅ |
| Cockpit shell | — | — | **22** | 22 | ✅ |
| Cockpit drawers / worker strips | 22 | 8 | **14** | 14 (per header doc) | ✅ verify |
| Cockpit stream cards | 22 | 8 | **14** | 14 (`MenuBarCockpitView.swift:1116…1702`) | ✅ |
| Cockpit approval/inner blocks in stream card | 14 | 12 | **max(6, 2) = 6** | 8 / 12 / 10 mixed (`:1478`, `:1582`, `:1649`) | ❌ → 6, flatten to ≤ 2 levels |
| Cockpit drawer chips (h ≈ 22–24) | 14 | 11 | **Capsule** | RR 8 (`:442–505`) | ❌ |
| Cockpit todo rows / guardrail inner | 14 | 9–11 | **max(6, 14−p)** = 6 (p = 8 → 6) | RR 10 (`:691`, `:751`) | ❌ |
| Cockpit status banner row | 22 | 8 | **14** | 12 (`:1019`) | ❌ |
| Cockpit composer well | 22 | 8 | **14** | 14 (`:1786`) | ✅ |
| Clipboard Esc pill / filter tabs / count pill | header | — | **Capsule** | RR 6 / RR 6 / RR 5 (`ClipboardHistoryView.swift:95,128,152`) | ❌ |
| Clipboard feed rows | 22 | 8 | **14** | 8 (`:609`) | ❌ |
| Clipboard preview swatch / image (pane padding 14) | 22 | 14 | **max(6, 8) = 8** | 10 / 8 (`:359`, `:760`) | ❌ swatch → 8 |
| Clipboard value rows (inside pane) | 22 | 14 | **8** | 6 (`:364`, `:434`) | ❌ |
| Clipboard thumbnails | — | — | **Fixed 4** | 4 | ✅ |
| Pasted chip | well | — | **Capsule** | RR 7 (`ExpandingComposerField.swift:108`) | ❌ |
| Stage output / metric / markdown cards | 22 | 8 | **14** | 12 (`LauncherStageDetailViews.swift:159…771`) | ❌ |
| Meeting warning / transcript cards | 22 | 8 | **14** | 10 (`:972…1004`) | ❌ |
| Settings segmented control replica (outer 7, pad 2) | 7 | 2 | **5** | 5 (`AssistantSettingsTabView`) | ✅ |
| Cockpit top-bar capsules (h 24) | — | — | **Capsule** | Capsule | ✅ |
| Settings window | system | — | **system** | system window + custom grouped cards | ⚠️ §7.6 |
| Settings grouped sections | system | — | **system `Form(.grouped)`** | `snapshotGroupedCard` replica in snapshot mode | ⚠️ must match system |
| Settings tab selection | — | — | **system toolbar tabs** | custom RR 6 tabs | ❌ §7.6 |

### 4.5 Spacing

Spacing values are [CAPI-TOKEN]s on a 2 pt sub-grid. They must keep content aligned to the shell's leading spine (the 11 pt row inset plus 8 pt shell inset = mascot spine). Alignment and consistent margins come from [APPLE: HIG-LAY]. Every new value must be one of: `2, 4, 6, 8, 10, 12, 16, 20, 24`. Odd legacy values (5, 7, 9, 11, 13) may stay only where they already form the spine, and they must be documented in code as `// spine`.

---

## 5. Color, tint & vibrancy

### 5.1 Foreground hierarchy

| Level | SwiftUI (preferred on glass) | Capi palette token | Allowed use | Source |
|---|---|---|---|---|
| Primary | `.foregroundStyle(.primary)` | `ink` / `textPrimary` | Titles, input text, selected labels | API-HS, HIG-COL |
| Secondary | `.secondary` | `ink2` / `textSecondary` | Subtitles, meta, inactive pills | API-HS |
| Tertiary | `.tertiary` | `ink3` | **Only** decorative glyphs, or text ≥ 18 pt / bold that measures ≥ 3:1. **Not** for essential small text or placeholders unless it measures ≥ 4.5:1 | API-HS, HIG-ACC |
| Quaternary | `.quaternary` (fills) | `pillBg`, `hoverBg`, `wellBg` | L2/L3 fills only | API-HS |

On a T1 glass shell, hierarchical styles (`.primary`/`.secondary`/…) are **preferred** over fixed RGBA. The system then supplies vibrancy that adapts to the backdrop. [APPLE: HIG-MAT (vibrancy on materials), W25-219]
Fixed palette tokens remain mandatory for T2/T3/T-Snap.

### 5.2 Polarity

Light and dark values must both exist for every token. `ThemeMode.system` follows `colorScheme`. Glass adapts its own polarity to the content behind it, so Capi must not force `.darkAqua` / `.aqua` appearance on a T1 glass view unless the user explicitly chose a fixed `ThemeMode`. [APPLE: HIG-DM, W25-219]

### 5.3 Tint discipline

- **Shell:** no tint (default), or one semantic tint at low strength for a state the user must notice (for example recording: a danger-tinted shell edge is **not** allowed; use a red REC capsule instead). [APPLE: HIG-MAT, W25-219 — tint selectively, to emphasize primary actions]
- **Primary action:** at most **one** prominent filled control per surface. Send ↑ in the launcher and Row 2, "批准执行" in the cockpit approval card, the primary action in the banner. [APPLE: HIG-BTN — one prominent button per view]
- **Accents** (`accentSky/Green/Amber/Danger`) mean: info/selection, success/running, warning/approval, destructive/recording. Never use an accent only for decoration. [APPLE: HIG-COL — use color to communicate consistently]
- **Never use color alone.** Status needs a glyph or label as well (✓, !, spinner, REC). [APPLE: HIG-ACC, HIG-COL]

---

## 6. Universal state-transition motion matrix

### 6.1 Motion tokens (`CapiMotion` v2)

Apple specifies the spring model (perceptual duration + bounce) and its presets. `.smooth` = bounce 0, `.snappy` = bounce 0.15, `.bouncy` = bounce 0.3. All three default to a duration of 0.5 s. [APPLE-API: API-ANIM, W23-SPR]
Capi shortens the durations for a keyboard-first launcher. Apple: "aim for brevity and precision in feedback animations" and "generally avoid adding motion to interactions that occur frequently". [APPLE: HIG-MOT] The durations are therefore [CAPI-TOKEN]s.

| Token | Normal | Reduce Motion | Use |
|---|---|---|---|
| `glide` | `.smooth(duration: 0.16)` | `nil` position change + `.easeInOut(duration: 0.10)` opacity crossfade of the highlight | High-frequency selection / hover moves |
| `standard` | `.smooth(duration: 0.28)` | `.easeInOut(duration: 0.18)`, opacity only. Layout snaps, content crossfades | Reveals, stage changes, height morphs |
| `emphasized` | `.snappy(duration: 0.32)` (bounce 0.15) | `.easeInOut(duration: 0.18)` opacity | Glass/route morph, chip insert, toggle commits |
| `present` | `.smooth(duration: 0.24)`: opacity 0→1 + scale 0.98→1 anchored top-center | opacity only, 0.15 s ease-out | Panel / cockpit / banner / popover appear |
| `dismiss` | `.smooth(duration: 0.18)`: opacity 1→0 + scale 1→0.98 | opacity only, 0.12 s ease-in | Disappear |
| `numeric` | `standard` + `.contentTransition(.numericText(value:))` | `.contentTransition(.opacity)` | Counters, timers, badges |
| `symbol` | `.contentTransition(.symbolEffect(.replace))`; one-shot `.symbolEffect(.bounce, value:)` for confirmations only | `.contentTransition(.opacity)`; no bounce/pulse | SF Symbol swaps |
| `loop` | `TimelineView` (spinner, thinking dots, REC pulse) | Static frame plus a non-motion cue (label or color) | Indeterminate activity |
| AppKit `present`/`dismiss` | `NSAnimationContext` `duration 0.24 / 0.18`, `timingFunction .easeOut / .easeIn`, `animator().alphaValue` (plus `setFrame` scale-in if used) | alpha only, `0.15 / 0.12` | Window-level appear and disappear |
| AppKit `resize` | `NSAnimationContext` `duration 0.28`, `.easeInEaseOut`, `allowsImplicitAnimation = true`, `animator().setFrame(_:display:)`, synchronized with SwiftUI `standard` | `duration = 0` resize + content crossfade | Panel height/width morph |

Rules:
- **M-R1** Each token is a function `token(reduceMotion: Bool) -> Animation?` in `CapiMotion`. Raw `.spring(...)`, `.easeOut(...)` or `.linear` literals are prohibited in view code outside `CapiMotion` (§9 G-3).
- **M-R2** AppKit reads `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion` and observes `accessibilityDisplayOptionsDidChangeNotification`. SwiftUI reads `@Environment(\.accessibilityReduceMotion)`. [APPLE-API: API-NSWS, API-RM]
- **M-R3** Under Reduce Motion, replace movement, scaling, zooming and parallax with a dissolve, a highlight change, or a color change. Do not remove the feedback. [APPLE: HIG-MOT, HIG-ACC]
- **M-R4** Motion never carries information by itself. Every animated state change also has a static end-state that is distinguishable without the animation. [APPLE: HIG-MOT]
- **M-R5** Opacity-only fades are permitted under Reduce Motion. A fade is not a vestibular trigger. [APPLE: HIG-ACC — substitute a dissolve]
- **M-R6** Animations must be interruptible and retargetable. Springs retarget natively (W23-SPR). AppKit groups must not block input. Summoning during a dismiss reverses the dismiss.
- **M-R7** No `TimelineView` faster than needed: the spinner runs at ≤ 30 Hz (current 20 Hz is OK). Pause when not visible.

### 6.2 Matrix: every Capi state transition

`RM` = Reduce Motion behavior. "Current" is the 2026-12-06 baseline. ❌ rows are Phase 2 blockers.

| # | Transition (state driver) | File(s) | Required animation | RM | Current | Status |
|---|---|---|---|---|---|---|
| M-01 | Panel **summon** (`presentAtCursorScreen`, `presentAnchoredBelowStatusItem`) | `LauncherPanel.swift` | AppKit `present` (alpha 0→1, 0.24 s ease-out). Optional SwiftUI content scale 0.98→1 top-center | alpha only 0.15 s | alpha 0→1, 0.09 s | ⚠️ retime to token |
| M-02 | Panel **dismiss** (`dismiss()` → `orderOut`) | `LauncherPanel.swift` | AppKit `dismiss` (alpha 1→0, 0.18 s ease-in) then `orderOut` in completion. Re-summon cancels it | alpha 0.12 s | **instant `orderOut`** | ❌ |
| M-03 | Panel **resize / height morph** (`updateSizeKeepingTopCenter`) | `LauncherPanel.swift` | **Top-pinned curtain resize**: never call `animator().setFrame` (bottom-left AppKit origin interpolation bounces top edge); synchronous `setFrame(display: true)` + `zoomHostView.applyLayout(layoutImmediately: true)` on grow/width/scale; keep taller transparent bounds during pure height shrink while SwiftUI contracts upward, then trim after `0.28s` | synchronous snap | **animated bottom-left `setFrame` bounced top** → top-pinned curtain | ✅ |
| M-04 | Live zoom change (`capiZoom`) | `LauncherPanel`, all views | `standard` on window + content | instant | instant | ❌ |
| M-05 | Launcher ↔ Clipboard (`surfaceMode`) | `CapiPanelRootView` | Width morph (M-03) + content `.transition(.opacity.combined(with: .scale(0.98)))` under `standard`. Focus handoff after the transition starts (existing `syncPreferredFocusIdentifier`) | crossfade | no transition/animation on `surfaceMode` | ❌ |
| M-06 | Stage change idle ↔ running/fast/recall/meeting (`launcherStageMode`) | `RootLauncherView` | `standard`: incoming stage `.opacity` + `.offset(y: 6)` / move-from-top. Height via M-03 | crossfade | no animation on `launcherStageMode` | ❌ |
| M-07 | Back chevron appear (`isInDetailStage`) | `LauncherSearchWellView` | `emphasized`, `.opacity + .scale(0.85)` (transition exists) **plus an animation source** | opacity | transition declared, no driving animation found in file | ⚠️ verify |
| M-08 | *(Retired: `frontmostContextBar` removed per keyboard-first product philosophy)* | — | — | — | — | — |
| M-09 | Row 2 agent bar reveal (`isAgentComposeIntent`) | `LauncherSearchWellView` | `standard`, `.opacity + .offset(y: −4)`. Well height grows with the same animation | opacity | none | ❌ |
| M-10 | Scope route 后台 ↔ 快答 (`launcherAgentRoute`) | `LauncherSearchWellView` | `emphasized`. Active fill slides via `matchedGeometryEffect(id: "route", in: ns)` (T1 §2.4 pattern: `glassEffectID`) | instant fill swap + 0.10 s crossfade | instant swap (mascot impulse only) | ❌ |
| M-11 | Clipboard filter tabs (全部/文本/图片/已固定) | `ClipboardHistoryView.swift:138–175` | `emphasized` selected capsule via `matchedGeometryEffect`. List content `standard` crossfade | crossfade | none | ❌ |
| M-12 | Selection highlight move (`selectedLauncherIndex`, clipboard selection, `selectedActionIndex`) | `RootLauncherView`, `ClipboardHistoryView`, `ActionsPopoverView` | **Instant crisp highlight on high-frequency launcher/clipboard lists** (zero sluggish `matchedGeometryEffect` trail); `glide` opacity on low-frequency popovers (`ActionsPopoverView`); keyboard `proxy.scrollTo` smoothly scrolled | instant | conditional fill | ✅ |
| M-13 | Hover / press on rows, pills, buttons | all | Hover: `glide` fill fade. Press: `.scaleEffect(0.97)` with `glide` (standalone glass controls: `Glass.interactive()`) | color change only | mostly none | ❌ |
| M-14 | Pasted chip insert/remove (`launcherPastedChips`) | `ExpandingComposerField.swift:7–116`, `LauncherSearchWellView:171` | `emphasized`, `.opacity.combined(with: .scale(0.9))`. Neighbors reflow under the same animation | opacity | none (+30 pt window snap) | ❌ |
| M-15 | Composer height growth 1→5 lines (`launcherComposerHeight`) | `ExpandingComposerField`, M-03 | `standard` (synchronized with window resize) | instant | instant | ❌ |
| M-16 | Tray list contents change on typing (filter results) | `RootLauncherView`, `CapiAppModel` | **Frequent interaction (HIG-MOT): zero per-keystroke list motion & fixed `368pt` idle height.** Rows filter instantaneously via `LazyVStack` with `O(1)` shortcut badges, pre-rasterized `AppIconCache` (`NSBitmapImageRep <= 96px`), and scroll hover-storm immunity (`0` selection mutations) | instant | fixed `368pt` instant filter | ✅ |
| M-17 | Empty-match / file-search status card appear | `RootLauncherView` | `standard` opacity | opacity | none | ❌ |
| M-18 | Quick-note card appear (`quickNotePayload`) | `RootLauncherView` | `standard` opacity + move(top) | opacity | none | ❌ |
| M-19 | ⌘K actions popover open/close (`isActionsPopoverOpen`) | `CapiPanelRootView` | Native `.popover` (system animation) **or** `present`/`dismiss` with `.scale(0.96, anchor: .bottomTrailing)` | opacity | `.opacity + .scale(0.96)` + `CapiMotion.transition` | ✅ retime to token |
| M-20 | Meeting REC capsule appear / elapsed tick | `LauncherSearchWellView`, cockpit | Appear: `emphasized`. Elapsed: `numeric` (`.contentTransition(.numericText(value:))`) | opacity / instant | appear none; digits instant | ❌ |
| M-21 | Agent elapsed timers, counts ("5 条", "2 项更新", todo count) | stage views, clipboard header, cockpit | `numeric` | `.opacity` | none | ❌ |
| M-22 | Symbol swaps (meeting `waveform` ↔ `stop.circle.fill`, status ✓/!/spinner, copy → checkmark, `▾`↔`▴`) | tray rows, cockpit | `symbol` (`.contentTransition(.symbolEffect(.replace))`). Copy-confirm: `.symbolEffect(.bounce, value:)` | `.opacity` | instant (text glyph `▾▴` not a symbol) | ❌ (use `chevron.down`/`chevron.up` SF Symbols) |
| M-23 | Running spinner / thinking dots / REC pulse | `RootLauncherView`, `LauncherSearchWellView`, cockpit | `loop` | static frame (exists) | compliant | ✅ |
| M-24 | Transient status toast (`showTransientStatus`) | `CapiAppModel.swift:4599`, rendered only in `ClipboardHistoryView.swift:517` | `present` / `dismiss` (opacity + 4 pt move). **Must be visible on every surface that triggers it** (launcher included) | opacity | **not rendered on the launcher** (calls at `RootLauncherView.swift:221,250` are invisible). Clipboard footer swaps instantly | ❌ |
| M-25 | Notification banner show | `CapiNotificationBanner.swift:353–360` | AppKit `present` 0.24 s (opacity + optional 8 pt slide from top-right). Must read `accessibilityDisplayShouldReduceMotion` | opacity 0.15 s | opacity 0.16 s; does not read RM | ⚠️ retime + read RM |
| M-26 | Notification banner hide (auto 5.5 s / action / ✕) | same | AppKit `dismiss` 0.18 s | opacity 0.12 s | opacity 0.14 s ✅. `dismissImmediately()` on replace = **instant** | ⚠️ replace must crossfade |
| M-27 | Cockpit open/close (status item) | `LauncherPanel.presentAnchoredBelowStatusItem` | same as M-01/M-02 | same | same as M-01/M-02 | ❌ (dismiss) |
| M-28 | Cockpit drawer brain/todos/guardrails (`activeDrawer`) | `MenuBarCockpitView` | `standard`, `.opacity.combined(with: .move(edge: .top))` | opacity | `.opacity` + `CapiMotion.transition` | ✅ retime |
| M-29 | Cockpit meeting strip / worker strip / status banner insert | `MenuBarCockpitView` | `standard` opacity + move(top) | opacity | animated on `isRecording` and worker count. `statusBanner` not animated | ⚠️ |
| M-30 | Cockpit stream new item / auto-scroll | `MenuBarCockpitView.swift:1060–1088` | `standard` insert (opacity + move(bottom)). `scrollTo(bottomAnchor)` under `standard`. Streaming text growth: unanimated scroll is allowed (high-frequency, HIG-MOT) | instant scroll + opacity | new entry scroll animated, but with raw `CapiMotion` and no insert transition | ⚠️ |
| M-31 | Settings tab switch (`selectedTab`) | `SettingsView` | Native `TabView` toolbar tabs (system animates window resize between panes). If custom: `standard` crossfade + `matchedGeometryEffect` selection | crossfade | **instant** custom tab bar | ❌ |
| M-32 | Shortcut recorder idle → recording → captured / conflict | `ShortcutRecorderView.swift:13–69` | `emphasized` state fill; keep one font (no 12 mono ↔ 11.5 default swap); captured keycaps crossfade; clear ✕ `.transition(.opacity.combined(with: .scale(0.85)))`; conflict: warning row `standard` reveal + `.symbolEffect(.bounce)` on the glyph | color change + text | all unanimated | ❌ |
| M-33 | Toggles / pickers in Settings | `SettingsView` | System controls (native animation). Do not override | system | system | ✅ |
| M-34 | Theme / material change (`themeMode`, `materialStyle`) | all shells | `standard` crossfade of the surface | instant | instant | ❌ |
| M-35 | Reduce Transparency / Increase Contrast toggled live | all | `standard` crossfade between tiers | instant | instant | ⚠️ |
| M-36 | Hover-to-select pointer arming (`pointerMovedRecently`) | `RootLauncherView` | No animation (logic only) | — | — | n/a |
| M-37 | Engine/effort `Menu` open | `LauncherSearchWellView` | Native menu (system) | system | system | ✅ |
| M-38 | Context menu on rows | `RootLauncherView` | Native (system) | system | system | ✅ |
| M-39 | Placeholder text change by stage | `LauncherSearchWellView:23` | `standard` opacity crossfade | instant | instant | ❌ |
| M-40 | Send ↑ ↔ clipboard pill swap (query empty / stage) | `LauncherSearchWellView:257–310` | `emphasized` `.opacity + .scale(0.9)` | opacity | none | ❌ |
| M-41 | Fast-answer skeleton → settled answer; stop/copy pills | `LauncherStageDetailViews.swift:288–374` | `standard` crossfade (skeleton out, text in) | opacity | hard swap | ❌ |
| M-42 | Markdown card fit → scroll | `LauncherStageDetailViews.swift:738–763` | `standard` height | instant | none | ❌ |
| M-43 | Running "停止" → "已停止"; recall approval "!" → "✓" | `LauncherStageDetailViews.swift:88–117, 595–670` | `symbol` (use SF Symbols `exclamationmark.circle.fill` → `checkmark.circle.fill`) + `standard` color | opacity | text-glyph hard swap | ❌ |
| M-44 | Clipboard preview pane swap / async image load | `ClipboardHistoryView.swift:296–417, 728+` | `glide` crossfade on selection; image `.transition(.opacity)` on load | opacity | none | ❌ |
| M-45 | Clipboard filter tab weight change | `ClipboardHistoryView.swift:138–175` | **No font-weight change on selection** (it causes width jitter). Selection is shown by fill + color only, which follows the system segmented-control behavior [HIG-SEG] | — | semibold ↔ medium jitter | ❌ |
| M-46 | Cockpit todo hover / complete (`circle` → `checkmark.circle.fill`) | `MenuBarCockpitView.swift:604–704` | hover `glide`; complete `symbol` + `.symbolEffect(.bounce, value:)` | color + opacity | none | ❌ |
| M-47 | Cockpit brain-drawer selection chips | `MenuBarCockpitView.swift:424–513` | `emphasized` `matchedGeometryEffect` selected fill | instant | none | ❌ |
| M-48 | Cockpit composer send-enabled | `MenuBarCockpitView.swift:1764–1779` | `glide` color/opacity | instant | none | ❌ |
| M-49 | Cockpit window height (`measuredCardHeight`) vs SwiftUI drawer spring | `AppDelegate.swift:218–227` | AppKit `resize` synchronized with SwiftUI `standard` (one curve, one duration). No snap-then-spring mismatch | instant + crossfade | window snaps while content springs | ❌ |
| M-50 | Menu bar status item glyph/title/length change | `AppDelegate.swift:624–698` | System status item. Avoid a `variable` ↔ `square` length toggle that jumps the menu bar; reserve a stable length while recording | instant | width jump | ⚠️ |
| M-51 | Search-well focus state (`wellBorderFocus`) | `LauncherSearchWellView:38–46` | `glide` stroke strengthen on focus / blur | color only | static gradient, no focus transition | ❌ |

### 6.3 Tab Bars, Segmented Controls & Sliding Selection Pills (`HIG-MAT`, `HIG-MOT`, `HIG-SEG`, `HIG-ACC`, `W25-219`)

Apple's WWDC25 Liquid Glass tab-bar and segmented-control motion (`Interactive Selection Lensing & Morphing`, `TabBarMinimizeBehavior`, `GlassEffectContainer`) follows four strict architectural boundaries in Kooro:

1. **Layer Isolation & Transient-Only Lensing (No Static Glass-on-Glass)**: Floating shells (`LauncherPanel`, `CockpitPanelRootView`, `CapiNotificationBanner`) are **L1 Liquid Glass**. Static active selections inside an L1 shell MUST render as **L2 vibrant fills** (`pillActiveBg`, `selectedFill`, or semantic accent tint), never a second `.glassEffect` or `.buttonStyle(.glass*)`. System optical lensing elevates a selection indicator only during transient touch/drag manipulation (iOS/iPadOS `TabView` / `Picker`) and settles back to a calm fill. [APPLE: W25-219, HIG-MAT, §2.1]
2. **Scope Restriction (Low-Frequency Peer Mode Switchers Only)**: Sliding capsule pills (`matchedGeometryEffect`) are permitted **only** on low-frequency 2–5 item peer switchers (`后台 | 快答`, clipboard `全部/文本/图片/已固定` header strip, cockpit brain harness/effort/model strips, low-frequency ⌘K popover selection). High-frequency keyboard lists (`RootLauncherView`, clipboard list rows) MUST update selection instantaneously without trailing spring lag (`M-12`). [APPLE: HIG-MOT]
3. **Interruptible Springs & Zero Selection Font-Weight Jitter**: Sliding pills use interruptible spring timing (`CapiMotion.emphasized`), never keyframes, and **MUST NOT** toggle font weight on selection (`weight: isSelected ? .semibold : .medium` is forbidden — bold glyphs change capsule width and cause horizontal jitter). Selection is communicated via pill fill, foreground luminance contrast, and `1pt` border strictly under `Increase Contrast`. [APPLE: HIG-SEG, W23-SPR, M-45]
4. **Mandatory Accessibility Degradation**: Every `matchedGeometryEffect` sliding pill MUST gate motion behind `!reduceMotion && !isSnapshotMode`, collapsing to instant position + opacity crossfade when `Reduce Motion` is active. Floating glass panels MUST NOT use `.pickerStyle(.segmented)` or `.menuStyle(.borderlessButton)`. [APPLE: HIG-ACC, §8]

---

## 7. Surface-specific rules

### 7.1 Launcher panel (`LauncherPanel`, `CapiPanelRootView`, `RootLauncherView`)
- Borderless non-activating `NSPanel` floating at `.statusBar` level is a valid utility-panel pattern. [APPLE: HIG-PNL]
- Shell = §3.1 tiers with `R_shell = 22`.
- Shadow gutter (48 pt) stays for T2/T3. On T1, see §3.3.
- Panel must not steal activation from the frontmost app (existing `.nonactivatingPanel`). Focus goes to the search field on summon (existing).

### 7.2 Search well
- L2 fill + 1 pt vibrant stroke. Focus state strengthens the stroke (`wellBorderFocus`) under `glide`.
- Every control inside is a Capsule (or Circle when 1:1).
- Placeholder text is readable text, so it must meet the §8.1 ratio (4.5 : 1 at 15.5 pt). The current `placeholderNSColor` (0.44 / 0.42 α) must be raised or re-measured. Input text uses primary. [HIG-ACC]

### 7.3 Stage views & clipboard
- L3 fills. Two levels of nested fills at most. Radii per §4.4.
- Code blocks: monospaced, `.quaternary` fill, `R = max(6, 14 − p)`.

### 7.4 ⌘K popover (HIG-POP)
- One popover at a time, never cascaded. It closes on outside click and Esc. Selection follows M-12.
- Prefer native `.popover(isPresented:attachmentAnchor:arrowEdge:)`.

### 7.5 Notification banner (HIG-NOT)
- Top-right placement, non-activating, hover pauses auto-dismiss (existing, compliant).
- Actions: at most 2 buttons + ✕. The primary action is the single prominent fill.
- Legibility must pass §8 over a **bright** backdrop. The current light capture `live-notification-light.png` shows the "+30m / 完成" controls low-contrast over a white window behind. ❌ Fix with T1 regular glass (auto luminosity) or T2 tint strength, then re-capture.

### 7.6 Settings (HIG-SET, W25-310, W25-323)
- Must be the SwiftUI `Settings` scene with `TabView { … .tabItem { Label(title, systemImage:) } }`. The system then renders toolbar-style preference tabs with the macOS 26 glass toolbar. Each pane is `Form { … }.formStyle(.grouped)`. [APPLE: HIG-SET]
- Settings are modeless and apply immediately. No Save/Cancel buttons. [APPLE: HIG-SET]
- **[FINDING]** The current custom tab bar (`SettingsView.tabBar`) is not native. It is drawn opaque over `palette.elevated`, its switch is unanimated, and the label "通用与快捷键" **wraps onto 2 lines** in `settings-dark.png`. ❌
- Snapshot mode may keep replica cards, but their geometry must match the system grouped form.

### 7.7 Menu Bar Cockpit
- L1 shell, 380 pt, `R_shell` 22. Top-bar controls are Capsules.
- **[FINDING]** Stream content nests 3 fill levels (stream card → approval card → command field). Flatten to ≤ 2. ❌
- Use SF Symbols `chevron.down/up` instead of the text glyphs `▾▴` (needed for M-22).

### 7.8 Live Activities & Dynamic Island (`HIG-LA`, `API-DI`)
- **Idle dormancy:** When `0` Live Activities are active, the MacBook hardware camera notch MUST remain 100% dormant/invisible (zero permanent todo counters, ambient text, or idle status badges inside the cutout). [APPLE: HIG-LA]
- **Hardware optical fusion:** Surface fill MUST be pure `#000000` (`RGB(0, 0, 0)`) with **zero outer wireframe border** (`0pt` stroke) and **concave top-edge bezel fillets** blending seamlessly into the top edge on notched displays (falling back to a compact Live Activity pill in the menu bar on un-notched external displays). [APPLE: HIG-LA]
- **Strict 3 presentations (`API-DI`):**
  1. `compact` (1 active Live Activity): `compactLeading` (single semantic SF Symbol / brand mark) + `compactTrailing` (single `.monospacedDigit()` live metric), narrow and snug against the camera cutout with **zero extra inner padding** toward the camera so both wings read cohesively as **one unified piece of information**. [APPLE: HIG-LA, API-DI]
  2. `minimal` (2+ concurrent Live Activities): attached circular/oval indicator + detached circular glyph. [APPLE: HIG-LA, API-DI]
  3. `expanded` (transiently presented on due todo, meeting completion, or explicit summon): structured strictly into `DynamicIslandExpandedRegion` `.leading`, `.trailing`, `.center` (single glanceable headline + at most 1-line secondary context, `14–16pt` concentric margin), and `.bottom` (at most **2** concentric `Capsule` action pills aligned to the outer radius via `ContainerRelativeShape` / `ConcentricRectangle`). [APPLE: HIG-LA, API-DI]
- **Forbidden inside Dynamic Island ("Don't Scroll / Not a Mini-App"):** Zero `ScrollView`, `List`, `LazyVStack`, multi-row checklists, square checkboxes, text fields, or inner `Divider` lines slicing across the cutout. Multi-item todo lists and fuzzy memory recall belong exclusively in the `⌘⌘` Spotlight Launcher. [APPLE: HIG-LA]

---

## 8. Accessibility & contrast gate

| Setting | Detection | Required behavior | Source |
|---|---|---|---|
| **Reduce Transparency** | `@Environment(\.accessibilityReduceTransparency)` / `NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency` | Tier T3: opaque shell, no blur, no sheen. Native glass becomes more opaque automatically, and custom fills must follow | HIG-ACC, API-RT, API-NSWS, W25-219 |
| **Increase Contrast** | `@Environment(\.colorSchemeContrast) == .increased` / `NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast` | Strokes (`hairline`, `pillBorder`, `wellBorder`, `cardBorder`, `panelBorder`) go to ≥ 2× opacity. `ink3` → `ink2`, `ink2` → `ink`. Selection fill gets a 1 pt `ink` stroke | HIG-ACC, API-CSC, API-NSWS |
| **Reduce Motion** | `@Environment(\.accessibilityReduceMotion)` / `NSWorkspace…ShouldReduceMotion` | §6 RM column | HIG-MOT, HIG-ACC, API-RM |
| Live changes | `accessibilityDisplayOptionsDidChangeNotification` | Re-evaluate without relaunch (M-35) | API-NSWS |

### 8.1 Contrast thresholds [APPLE: HIG-ACC]

| Content | Minimum ratio |
|---|---|
| Text ≤ 17 pt regular | **4.5 : 1** |
| Text ≥ 18 pt, or bold at any size | **3 : 1** |
| Essential glyphs, control boundaries, focus/selection indicators | **3 : 1** (Capi applies the same threshold to non-text UI) |

Measured against: T3 opaque background (`panelOpaqueFallback`), T-Snap `panelBg`, and live captures over **white** and **black** backdrops.

### 8.2 Baseline estimates (WCAG relative luminance, on the opaque fallback)

| Token | Dark (over ≈ #2E3230) | Light (over ≈ #F3F5F3) | Verdict |
|---|---|---|---|
| `ink` | ≈ 13 : 1 | ≈ 16 : 1 | ✅ |
| `ink2` (0.68 / 0.66) | ≈ 6.6 : 1 | ≈ 5.4 : 1 | ✅ |
| `ink3` (0.44 / 0.42) | **≈ 3.7 : 1** | **≈ 2.7 : 1** | ❌ for the 10–11 pt text it carries today (file parent paths, snippet previews, script package names, clipboard shortcut label, xmark glyphs) |

**[FINDING]** `ink3` / `faint` carry essential small text. Phase 2 must either raise them (dark ≥ 0.56 α, light ≥ 0.58 α as a starting point, then re-measure) or move those strings to `ink2`. A unit test computes the ratios (§9 G-8).

### 8.3 Other gates
- Every icon-only button has an `accessibilityLabel` (mostly present). Decorative glyphs use `.accessibilityHidden(true)`. [HIG-ACC]
- Hit targets on macOS: controls ≥ 20 × 20 pt visual; the ✕ dismiss buttons (18 pt) must have a ≥ 24 pt `contentShape`. [CAPI-TOKEN, bounded by HIG-ACC/HIG-LAY guidance on comfortable targets]
- Full keyboard operation: every pointer action in §6 has a keyboard path (existing ↑↓ ↵ ⌘K Esc Tab ⌥⇥).

---

## 9. Release acceptance checklist (Phase 2 gate)

A Phase 2 change set is **ACCEPTED** only when every applicable item passes. Any ❌ is a **REJECT** with a file:line pointer to the violated rule.

### 9.1 Code gates

| ID | Check | Automated enforcement (`swift test` / CLI / CI) |
|---|---|---|
| **G-1** | Every `.glassEffect`, `GlassEffectContainer`, `glassEffectID`, `glassEffectTransition`, `.buttonStyle(.glass/.glassProminent)`, `NSGlassEffectView`, `NSGlassEffectContainerView` sits behind `#if compiler(>=6.2)` + `if #available(macOS 26.0, *)`, with T2 `NSVisualEffectView` & T3 opaque fallbacks; `Glass.clear` forbidden | `LiquidGlassComplianceTests.testGateG1AndG11_LayerIsolationNoGlassOnGlassAndAvailabilityGuards` + `HeadlessRunner --verify-live-panel` |
| **G-2** | `LauncherPanelSurfaceModifier` implements native T1 `.glassEffect(.regular)` with zero simulated sheen (`glassSheen`), `rimGradient`, or heavy `.tint(...)` | `LiquidGlassComplianceTests.testGateG1AndG11_LayerIsolationNoGlassOnGlassAndAvailabilityGuards` + `--verify-uiux-gates` |
| **G-3** | Zero raw `Animation` literals in `Sources/Capi/Views/**`; zero non-zero AppKit `ctx.duration` literals outside `CapiMotion` (`FlexokiTheme.swift`) | `UIUXPhilosophyGateTests.testViewsContainZeroRawAnimationLiterals` + `LiquidGlassComplianceTests.testGateG3AndG6_AppKitDurationAndDismissDiscipline` |
| **G-4** | Sliding pills (`matchedGeometryEffect`) restricted to approved low-frequency peer switchers, gated by `!reduceMotion && !isSnapshotMode`; zero `.pickerStyle(.segmented)` / `.menuStyle(.borderlessButton)` on floating glass panels; zero selection font-weight jitter (`M-45`) | `LiquidGlassComplianceTests.testGateHIGSegmentedAndSlidingPill_ScopeReduceMotionAndZeroWeightJitter` + `UIUXPhilosophyGateTests.testSpotlightSingleSheetNoBoxInBoxOrLegacySegmentedControls` |
| **G-5** | Every `CapiMotion` token honors `reduceMotion` monotonicity (`<= 0.35s` normal, `rm <= normal`) and AppKit paths read `accessibilityDisplayShouldReduceMotion` via `CapiMotion.runAppKit*` | `LiquidGlassComplianceTests.testMotionMetricsMatchStandardDurationsAndReduceMotionContract` + `testGateG3AndG6_AppKitDurationAndDismissDiscipline` |
| **G-6** | `LauncherPanel.hasShadow = false` unconditionally (zero `1pt` WindowServer black rim), top-pinned curtain resize (no `animator().setFrame`), `CapiMotion.runAppKitDismiss` wraps `orderOut` | `UIUXPhilosophyGateTests.testWindowShadowContractPreventsOuterBlackBorder`, `testSpotlightMotionForbidsPerKeystrokeHeightAndRowAnimation`, `LiquidGlassComplianceTests.testGateG3AndG6_AppKitDurationAndDismissDiscipline`, `--verify-uiux-gates` |
| **G-7** | Canonical `CapiRadius` concentric formula (`R_inner == max(R_min, R_outer - p)`) and zero hardcoded `cornerRadius > 2pt` literals in floating glass views | `LiquidGlassComplianceTests.testConcentricRadiusTokensMatchCanonicalStandard`, `testConcentricFormulaSatisfiesAllStandardTableRows`, `testGateG7_FloatingViewsUseCanonicalConcentricRadiusTokens` |
| **G-8** | WCAG 2.1 contrast (`>= 4.5:1` small text, `>= 3.0:1` non-text & Increase-Contrast strokes) on `smokedDark` & `frostedLight` across opaque/blended surfaces | `LiquidGlassComplianceTests.testSmokedDarkTextAndPlaceholderMeetWCAGSmallTextThreshold`, `testFrostedLightTextAndPlaceholderMeetWCAGSmallTextThreshold`, `testIncreaseContrastBordersAndSelectionStrokesMeetNonTextThreshold` |
| **G-9** | `accessibilityReduceTransparency`, `colorSchemeContrast`, and `accessibilityReduceMotion` read at every shell root; AppKit controllers observe `accessibilityDisplayOptionsDidChangeNotification` | `LiquidGlassComplianceTests.testGateG9AndG10_AccessibilityTrioAndSnapshotDeterminismContract` |
| **G-10** | Snapshot determinism: zero ticking/animations (`transaction.disablesAnimations = true`), byte-identical repeat renders, zero live/snapshot control divergence | `LiquidGlassComplianceTests.testGateG9AndG10_AccessibilityTrioAndSnapshotDeterminismContract`, `UIUXPhilosophyGateTests.testZeroSnapshotControlDivergenceOnFloatingPanels`, `--verify-uiux-gates` |
| **G-11** | No glass-on-glass: `.glassEffect(...)` allowed only in `LauncherSurfaceTheme.swift`; `NSGlassEffectView` in Views allowed only on standalone `CapiNotificationBanner`; zero `.buttonStyle(.glass*)` inside floating glass shells | `LiquidGlassComplianceTests.testGateG1AndG11_LayerIsolationNoGlassOnGlassAndAvailabilityGuards` |
| **G-12** | Swift 6 strict concurrency: `swift test -Xswiftc -warnings-as-errors` & Release build with 0 errors and 0 warnings | `scripts/verify_kooro.sh` + GitHub Actions `.github/workflows/ci.yml` |
| **G-13** | Settings uses native macOS `TabView(selection:)` + `.tabItem` toolbar tabs and `.formStyle(.grouped)` panes (`HIG-SET`, `§7.6`) | `LiquidGlassComplianceTests.testGateHIGSettings_NativeTabViewAndGroupedForm` |
| **G-14** | 100% official Apple SF Symbols verified via AppKit `NSImage(systemSymbolName:)` + zero custom hand-drawn `Canvas`/`Path` vector UI icons outside locked `MascotRenderer.swift` | `LiquidGlassComplianceTests.testGateHIGIcons_AllSFSymbolsExistOnMacOSAndZeroHandDrawnViewIcons` |
| **G-15** | Dynamic Island & Live Activities HIG compliance (`HIG-LA`, `API-DI`): pure `#000000` fill, `0pt` outer border, concave top-edge fillets, strict `compactLeading`/`compactTrailing`/`DynamicIslandExpandedRegion`, max `<= 2` concentric `Capsule` bottom buttons, zero scroll lists/checkboxes/inner dividers across `Sources/Capi/Views/**` & all active `.private/**/*.html` prototypes (no filename opt-out) | `LiquidGlassComplianceTests.testGateG15_DynamicIslandAndLiveActivitiesHIGCompliance` |
| **G-16** | Interactive HTML Prototype 1:1 Token, `WKWebView` Geometry & Keystroke-Pro 4-Phase Flow Gate (`AGENTS.md §7`): zero opt-out across `.private/**/*.html`; `:root` CSS matches `CapiCore` tokens (`560px`, `22px`, `14px`, `15.5px`, `#252927`, `#F5F7F6`), bare `MascotRenderer` sprite, authentic Kooro controls, zero `.kb-deck`, full `summon -> input -> process -> result` 60fps progression, and floating chord + single-key Keystroke-Pro fade-in/fade-out lifecycle | `PrototypeFidelityGateTests` & `scripts/verify_prototype_html.sh` |
| **G-17** | Real-Time Agent Hook Interception & Historical Error Backtesting (`AGENTS.md §8`): every user-reported regression is backtested against real historical failure fixtures (`⌥Space`, `Capibara`/`Capi.app`/mascot tampering, AI-slop tags, mouse-only/chevron controls, `hasShadow=true`/nested glass, jitter/`"ww"` fuzzy typo, TCC ghost loop/missing menu shortcuts, `#050608` notch drawer, unaligned/jump-cut HTML prototypes, duplicate Cockpit loading cards & misaligned composer inputs) and enforced live via `PreToolUse`, `Stop`, and `.githooks` | `TodayFeedbackBacktestTests` + `scripts/agent_guard.py` (`--audit-workspace`, `--self-test`, `--agy-hook`, `--claude-hook`, `--git-pre-commit`) |
| **G-18** | Single-Source-of-Truth Loading & Pixel-Centered Single-Line Inputs: never render duplicate top+inline loading cards for the same running worker (`backgroundOnlyWorkers` excludes `streamingInlineWorker`, zero thinking filler copy); single-line inputs & sibling pills/send buttons MUST align within `<= 1.5pt` (`isSingleLineComposer ? .center : .bottom`, zero phantom conditional wrapper stacks inside spaced stacks, `opticalBaselineOffset` in `CapiComposerTextView`, `CapiCenteredTextFieldCell` in `CapiNativeTextField`) | `UIUXPhilosophyGateTests.testSingleLoadingAndInputVerticalAlignmentGate`, `TodayFeedbackBacktestTests.testBacktest12_DuplicateCockpitLoadingAndMisalignedComposerRejected`, `HeadlessRunner` (`ok8` + bitmap glyph span), `scripts/agent_guard.py` (`AG-LOAD-10`, `AG-ALIGN-11`) |
| **G-22** | Optical WebGL Liquid Glass Reconstruction (`liquidglassdesign.com` + `W25-219`), Real Bitmap Pixel Audit & 1:1 `MascotRenderer` / Swift Parity: Web/HTML prototypes MUST render physical Liquid Glass in a live WebGL GLSL shader (`kooro-liquid-glass-canvas`, continuous superellipse SDF $n=4$, convex 3D meniscus normal `bevelWidthPx` `10..18`, Snell's-law `refract()`, bevel-confined chromatic RGB dispersion $\eta_R < \eta_G < \eta_B$, multi-pass frosted Gaussian interior blur + neutral smoked obsidian `#16191E`, and Schlick Fresnel rim + morph caustic); strictly forbid broken CSS `backdrop-filter: url(#...)`, `<feTurbulence>` noise distortion, purple/indigo wash (`|B - R| <= 18`), unblurred text bleed-through (`maxNeighborLumaDelta <= 18`), fake perspective/white-seam mascot approximations, broken `<img>` tags (`naturalWidth == 0`), and citation keycap gaps | `PrototypeFidelityGateTests` (`G-22.A1/A2/B/C`), `TodayFeedbackBacktestTests.testBacktest19_*`, `UIUXPhilosophyGateTests.testLiquidGlassOpticalStandardAndMascotParityGate`, `scripts/agent_guard.py` (`AG-HTML-15`, `AG-LIQ-22`) |
| **G-23** | Non-Gameable Optical Exterior-vs-Interior Proof, `mascot_resting.png` Pixel Reference & 1:1 Component Anatomy Gate: HTML prototypes MUST originate from `scripts/build_kooro_prototype.py` / locked tokens and pass `PreToolUse` on **both** `html_preview` and `html_render`: visible structured macOS exterior backdrop (`extRange >= 24`, curved bevel gradient `>= 6`, rejecting pitch-black void gaming), `mascot_resting.png` pixel parity (`silhouetteIoU >= 0.86`, `opaqueRGBMAE <= 24`, `0` bottom-row clip), `<kbd>` `StageKeycapFooterBar` pills (never `"⌥↵"` or bare text), single `.k-route-track` neutral selector with sole `#007AFF`/`#0A84FF` `.k-send-circle`, exact 4-node animated Grok wave loader (`accentSky` 4th dot + `>= 3` Y offsets), multi-turn `sparkle` on past turns + sole live Mascot, full-capsule (`>= 11px`) citations with left keycap, inset hairlines (`<= 544px`), icon-anchored `.k-app-dot`, and styled scrubber (`appearance: none`) | `PrototypeFidelityGateTests` (`G-23.A/B/C`), `TodayFeedbackBacktestTests.testBacktest21_*`, `scripts/agent_guard.py` (`AG-HTML-16` + `PreToolUse` on `html_preview`/`html_render`), `scripts/build_kooro_prototype.py` |

### 9.2 Visual gates

| ID | Check | Evidence |
|---|---|---|
| **V-1** | Snapshot matrix renders cleanly: {light, dark} × {liquidGlass, solid} × {RT off/on} × {IC off/on} for launcher idle, query, Row 2, each stage (running/fast/recall/meeting), clipboard (each filter), ⌘K popover, banner (each kind), cockpit (drawers closed/open), Settings (each tab) | `/tmp/capi-snapshots-*` goldens |
| **V-2** | Concentricity: overlay measurement on @2x captures; each §4.4 radius is within ±0.5 pt; corners visibly share centers (no "fat inner corner" look) | annotated crops |
| **V-3** | Layering: inner surfaces read as fills, not glass. No double refraction. No double shadow on the T1 shell | live captures macOS 26 |
| **V-4** | Live legibility over a **white** window, a **black** window, and a busy wallpaper for launcher, banner and cockpit, in both polarities. All text meets §8.1 (sample pixels) | `/tmp/capi-live-*` |
| **V-5** | Motion: screen recording (`screencapture -v`, 60 fps) of every §6.2 transition in normal mode **and** with Reduce Motion on. No frame shows an unanimated layout jump. Durations within ±30 ms of the token. RM recordings show no scale/translate | recordings + frame notes |
| **V-6** | Settings: native toolbar tabs, no wrapped tab labels, system window corners, grouped form | capture |
| **V-7** | No regressions in existing goldens beyond intended changes (diff reviewed) | image diff |
| **V-8** | Zoom 0.85 / 1.0 / 1.6: geometry scales 1:1, radii remain concentric, no clipping (`live-zoomed-160-*`) | captures |

### 9.3 Verdict format (Phase 2)

```
VERDICT: ACCEPT | REJECT
Gates passed: G-x…, V-x…
Blocking: <ID> <file:line> <rule § + Apple source ID> <observed> → <required>
```

---

## 10. Baseline findings register (2026-12-06, for Phase 2)

| # | Finding | Rule | Severity |
|---|---|---|---|
| F-1 | **No native Liquid Glass at runtime.** Every live shell (launcher/clipboard/cockpit/banner) goes through `LauncherPanelSurfaceModifier`, which uses an `NSVisualEffectView` simulation (`.underWindowBackground`/`.popover` + tint + sheen + rim) on all OS versions. The only `.glassEffect` call is in `CapiPanelSurfaceModifier` (`FlexokiTheme.swift:148–155`), which has **no call site**. `VisualEffectBackdrop` is also dead. The Settings copy at `SettingsView.swift:637` claims native Liquid Glass on macOS 26, which is false today | §3.1 T1, §3.3, G-2 | Blocker |
| F-1b | Dead UI and theme code (`CapiPanelSurfaceModifier`, `VisualEffectBackdrop`, `LauncherAssistantCardView`, `AgentSessionDetailView`). Delete it, or route it through the single T1/T2/T3 shell. No parallel surface implementations | §3.1, G-2 | Minor |
| F-2 | `CapiPanelSurfaceModifier`'s (dead) T1 path uses a heavy `.tint(ground.opacity(0.72))`. Do not revive it as is | §3.3, §5.3 | Major |
| F-3 | Panel dismiss is an instant `orderOut`. Summon fade is 0.09 s | M-01, M-02, G-6 | Blocker |
| F-4 | Every `setFrame` is wrapped in `NSAnimationContext` `duration = 0` (`LauncherPanel.swift:547,631,713`; `CapiNotificationBanner.swift:338`). Every resize snaps: launcher ↔ clipboard 560 → 660, stages, Row 2, context bar, chips, multiline growth, zoom, cockpit drawers. The cockpit content springs while its window snaps | M-03/M-04/M-15/M-49 | Blocker |
| F-5 | No animation on `surfaceMode`, `launcherStageMode`, context bar, Row 2, route pills, status cards | M-05…M-10, M-17, M-18 | Blocker |
| F-6 | Selection highlight is a per-row conditional background with no glide | M-12 | Major |
| F-7 | Zero `.contentTransition` / `.symbolEffect` / `matchedGeometryEffect` / `glassEffectID` / `GlassEffectContainer` anywhere. Timers and counts use `.monospacedDigit()` only. Status uses text glyphs (`▾▴`, `!`, `✓`) instead of SF Symbols | M-20…M-22, M-43 | Major |
| F-7b | Transient status toast is not rendered on the launcher surface, so launcher-triggered `showTransientStatus` feedback is invisible | M-24, HIG-MOT (feedback) | Blocker |
| F-7c | Clipboard filter tabs change font weight on selection, causing width jitter | M-45 | Minor |
| F-8 | Settings uses a custom opaque tab bar with an unanimated switch, and a tab label wraps to 2 lines | §7.6, M-31 | Blocker |
| F-9 | Concentricity violations: launcher rows/cards and stage cards use R 12 (need 14); clipboard feed rows R 8 (need 14); meeting cards R 10 (need 14); cockpit status banner R 12 (need 14); approval inner R 8/12/10 (need 6). Controls drawn as rounded rects instead of Capsules: clipboard pill RR 8, pasted chip RR 7, inline tags RR 4, clipboard Esc/filter/count RR 5–6, cockpit drawer chips RR 8. Full list in §4.4 | §4.4, G-7 | Major |
| F-10 | `ink3` used for essential 10–11 pt text, ≈ 3.7 : 1 dark / 2.7 : 1 light | §8.2, G-8 | Blocker |
| F-11 | Increase Contrast is never read anywhere in the codebase (`colorSchemeContrast` / `accessibilityDisplayShouldIncreaseContrast`: 0 hits). The notification banner does not consult Reduce Motion. AppKit Reduce Motion is read only at summon time, with no `accessibilityDisplayOptionsDidChangeNotification` observer | §8, G-9 | Major |
| F-12 | Cockpit stream nests 3 fill levels | §2.3, §7.7 | Major |
| F-13 | Light banner low legibility over a bright backdrop (`live-notification-light.png`) | §7.5, V-4 | Major |
| F-14 | `CapiMotion.transition` is a single generic spring `response 0.22, damping 1.0`. It is not tokenized per §6.1 | §6.1, G-5 | Major |

---

## 11. Optical Liquid Glass Web Reconstruction & 1:1 Swift Parity Standard (`Gate G-22`, ref: `liquidglassdesign.com` + WWDC25 `W25-219`)

Because CSS `backdrop-filter: url(#svgFilter)` is unsupported/stripped in Apple WebKit (`WKWebView` / Safari) and CSS `blur()` alone yields static flat glassmorphism, interactive HTML design prototypes under `.private/*.html` MUST reconstruct physical Liquid Glass using **WebGL GLSL fragment shaders (`kooro-liquid-glass-canvas`)** backed by real `WKWebView.takeSnapshot` pixel verification:

1. **Continuous Superellipse SDF (`n = 4`)**: Signed distance field (`sdSuperellipse`) matching Apple's continuous-curvature squircle (`22px` shell corner radius, `560px` width) rather than raw box blur or `<feTurbulence>` noise distortion.
2. **Convex 3D Meniscus Normal & Snell's-Law Refraction (`refract()`)**: An outer optical bevel (`10..18px`, canonical `14px`) computes an analytic 3D lens normal and bends underlying architectural background lines via GLSL `refract(...)`.
3. **Bevel-Confined Chromatic Dispersion ($\eta_R < \eta_G < \eta_B$)**: Independent RGB indices of refraction (`etaR`, `etaG`, `etaB`) sample dispersed edge wavelengths at the steep meniscus rim while converging to clean, readable neutral glass across the interior.
4. **Multi-Pass Frosted Interior Scattering & Neutral Smoked Obsidian Absorbance**: Separable Gaussian blurred mip sampling + neutral smoked obsidian tint (`#16191E` / `#10141C`, `|B - R| <= 18` in sampled interior pixels) guarantees crisp foreground legibility with zero unblurred background text bleed-through (`maxNeighborLumaDelta <= 18`) and zero purple/indigo wash.
5. **Schlick Fresnel Specular Rim & Dynamic Morph Caustic**: Directional top-left light catches the beveled glass rim (`Fresnel` specular peak above interior core luma `>= 12`), accompanied by a fluid caustic sweep during `340ms` spring container morphing.
6. **1:1 `MascotRenderer` & `RootLauncherView` / `LauncherFastStageView` Parity**: Prototypes MUST port `MascotRenderer.swift` (`superPoint`, `superP = 3.6`, clipped graphite dashed seams `rgba(28, 30, 28, 0.22)`, 3D-projected vertical pill eyes `#161817` with moderate `.fastLoading` squint `<= 0.35`, zero `Circle()` halos), embed real Base64 app icons (`naturalWidth > 0`), show `剪贴板历史`, `StageKeycapFooterBar` top hairlines, and uniform per-turn citation keycaps.
7. **Non-Gameable `Gate G-23` Locked Prototype Compiler & Pixel Reference Parity**: Prototypes MUST compile cleanly through [`scripts/build_kooro_prototype.py`](../../../scripts/build_kooro_prototype.py) and pass `PreToolUse` on both `html_preview` and `html_render`: visible exterior macOS desktop (`extRange >= 24`, no pitch-black void), `mascot_resting.png` silhouette `IoU >= 0.86` & `RGB MAE <= 24`, `<kbd>` footer keycaps, neutral `.k-route-track` with sole blue `.k-send-circle`, 4-node vertical sine Grok loader (`accentSky` 4th dot), `.k-turn-sparkle` on historical turns, `999px` capsule citations with left keycaps, inset hairlines (`<= 544px`), and icon-anchored `.k-app-dot`.

*End of standard.*
