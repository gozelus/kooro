---
trigger: always_on
---
# Liquid Glass + HIG Motion Standard (rule pointer)

All UI work on Kooro/Capi MUST conform to the canonical standard at
`Sources/Capi/Theme/LIQUID_GLASS_HIG_STANDARD.md` (layer model, macOS 26 glass contract,
concentric radii table, `CapiMotion` tokens + Reduce Motion, §6.3 sliding selection pills,
WCAG contrast gate, official SF Symbol icons, and automated release checklist §9 `G-1`..`G-14`).
Violations automatically fail `LiquidGlassComplianceTests`, `UIUXPhilosophyGateTests`,
`swift test -Xswiftc -warnings-as-errors`, and `--verify-uiux-gates`. That standard wins on any conflict.
