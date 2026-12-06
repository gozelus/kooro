# CLAUDE.md

Read and strictly follow [`AGENTS.md`](AGENTS.md) and [`Sources/Capi/Theme/LIQUID_GLASS_HIG_STANDARD.md`](Sources/Capi/Theme/LIQUID_GLASS_HIG_STANDARD.md) before modifying any UI, motion, windowing, scroll, or prototype code in Kooro. Kooro's canonical core Launcher trigger is **`⌘⌘`** (`Double Command`, never `⌥Space`).

Active lifecycle hooks enforce these rules automatically at edit, render, commit, and turn-stop boundaries:
- Antigravity: [`.agents/hooks.json`](.agents/hooks.json) -> [`scripts/agent_guard.py`](scripts/agent_guard.py) (`--agy-hook`)
- Claude Code: [`.claude/settings.json`](.claude/settings.json) -> [`scripts/agent_guard.py`](scripts/agent_guard.py) (`--claude-hook`)
- Git hooks: [`.githooks/pre-commit`](.githooks/pre-commit) & [`.githooks/pre-push`](.githooks/pre-push) (enable with `bash ./scripts/install_hooks.sh`)

Every PR and local agent change must pass all three checks:
- `python3 ./scripts/agent_guard.py --audit-workspace && python3 ./scripts/agent_guard.py --self-test`
- `swift test -Xswiftc -warnings-as-errors` (including `UIUXPhilosophyGateTests`, `LiquidGlassComplianceTests`, `PrototypeFidelityGateTests`, and `TodayFeedbackBacktestTests` gates `G-1`..`G-17`)
- `bash ./scripts/verify_kooro.sh` (AgentGuard stage `[0/5]`, unit/backtest gates, release build of `Kooro.app`, `--smoke-test`, `--verify-uiux-gates` including menu shortcuts & warning toast contrast, and `--verify-live-panel`)
