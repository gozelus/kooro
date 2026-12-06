#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
chmod +x "$ROOT_DIR/.githooks/pre-commit" "$ROOT_DIR/.githooks/pre-push" "$ROOT_DIR/scripts/agent_guard.py"
git -C "$ROOT_DIR" config core.hooksPath .githooks
echo "KOORO_HOOKS_INSTALLED: $(git -C "$ROOT_DIR" config --get core.hooksPath)"
