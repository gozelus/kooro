#!/usr/bin/env bash
# Builds and runs the Kooro channel demo (see scripts/channel_demo/main.swift).
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${TMPDIR:-/tmp}/kooro-channel-demo"
swiftc -O -swift-version 6 ${KOORO_SWIFTC_FLAGS:-} \
  "$ROOT_DIR"/Sources/CapiCore/Channel/*.swift \
  "$ROOT_DIR"/scripts/channel_demo/main.swift \
  -o "$OUT"
exec "$OUT" "$@"
