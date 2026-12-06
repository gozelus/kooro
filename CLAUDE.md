# CLAUDE.md

Read and strictly follow [`AGENTS.md`](AGENTS.md) and [`Sources/Capi/Theme/LIQUID_GLASS_HIG_STANDARD.md`](Sources/Capi/Theme/LIQUID_GLASS_HIG_STANDARD.md) before modifying any UI, motion, windowing, or scroll code in Kooro.

Every PR and local agent change must pass both:
- `swift test -Xswiftc -warnings-as-errors` (including `UIUXPhilosophyGateTests` and `LiquidGlassComplianceTests`)
- `bash ./scripts/verify_kooro.sh` (Release build, `--smoke-test`, `--verify-uiux-gates` covering typing/resize/120fps scroll/zero black rim/snapshot determinism, and `--verify-live-panel`)
