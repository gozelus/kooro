#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TARGET_HTML="${1:-$ROOT_DIR/.private/kooro-fast-answer-liquid-glass.html}"

if [[ ! -f "$TARGET_HTML" ]]; then
  echo "PROTOTYPE_FIDELITY_FAIL: file not found: $TARGET_HTML" >&2
  exit 1
fi

ABS_HTML="$(cd "$(dirname "$TARGET_HTML")" && pwd)/$(basename "$TARGET_HTML")"

if ! grep -q 'data-kooro-prototype' "$ABS_HTML"; then
  echo "PROTOTYPE_FIDELITY_FAIL: missing data-kooro-prototype attribute in $ABS_HTML" >&2
  exit 1
fi

echo "==> [1/3] Running AgentGuard 1:1 token & markup audit on: $ABS_HTML"
python3 "$ROOT_DIR/scripts/agent_guard.py" --check-file "$ABS_HTML"

echo "==> [2/3] Verifying WKWebView Geometry, Computed Tokens & Keystroke-Pro Flow..."
export KOORO_PROTOTYPE_HTML="$ABS_HTML"

if head -c 1 "$ROOT_DIR/Package.swift" >/dev/null 2>&1; then
  cd "$ROOT_DIR"
  swift test -Xswiftc -warnings-as-errors \
    --filter "PrototypeFidelityGateTests/testWorkspaceInteractivePrototypesPassFullFidelityAndFlowGate|LiquidGlassComplianceTests/testGateG15_DynamicIslandAndLiveActivitiesHIGCompliance"
else
  rm -rf /tmp/kooro-proto-test
  mkdir -p /tmp/kooro-proto-test/CapiCoreTests.xctest/Contents/MacOS
  SDK_PATH="$(xcrun --show-sdk-path)"
  DEV_DIR="$(xcode-select -p)"
  PLAT_FW="$DEV_DIR/Platforms/MacOSX.platform/Developer/Library/Frameworks"
  USR_LIB="$DEV_DIR/Platforms/MacOSX.platform/Developer/usr/lib"

  CAPICORE_SOURCES=()
  while IFS= read -r -d '' f; do
    CAPICORE_SOURCES+=("$f")
  done < <(find "$ROOT_DIR/Sources/CapiCore" -name '*.swift' -print0)

  TEST_SOURCES=()
  while IFS= read -r -d '' f; do
    TEST_SOURCES+=("$f")
  done < <(find "$ROOT_DIR/Tests/CapiCoreTests" -name '*.swift' -print0)

  swiftc -Onone -enable-testing -swift-version 6 -warnings-as-errors \
    -target arm64-apple-macosx14.0 -sdk "$SDK_PATH" \
    -parse-as-library -module-name CapiCore \
    -emit-module -emit-module-path /tmp/kooro-proto-test/CapiCore.swiftmodule \
    -emit-library -static -o /tmp/kooro-proto-test/libCapiCore.a \
    "${CAPICORE_SOURCES[@]}"

  swiftc -Onone -swift-version 6 -warnings-as-errors \
    -target arm64-apple-macosx14.0 -sdk "$SDK_PATH" \
    -F "$PLAT_FW" -I "$USR_LIB" -L "$USR_LIB" \
    -I /tmp/kooro-proto-test -L /tmp/kooro-proto-test -lCapiCore \
    -framework AppKit -framework WebKit -framework XCTest -Xlinker -bundle -Xlinker -rpath -Xlinker "$PLAT_FW" \
    -lsqlite3 \
    -o /tmp/kooro-proto-test/CapiCoreTests.xctest/Contents/MacOS/CapiCoreTests \
    "${TEST_SOURCES[@]}"

  cat > /tmp/kooro-proto-test/CapiCoreTests.xctest/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>CapiCoreTests</string>
<key>CFBundleIdentifier</key><string>com.kooro.CapiProtoTests</string>
<key>CFBundlePackageType</key><string>BNDL</string>
</dict></plist>
PLIST
  codesign --force --sign - /tmp/kooro-proto-test/CapiCoreTests.xctest >/dev/null 2>&1
  xcrun xctest -XCTest PrototypeFidelityGateTests /tmp/kooro-proto-test/CapiCoreTests.xctest
  xcrun xctest -XCTest LiquidGlassComplianceTests/testGateG15_DynamicIslandAndLiveActivitiesHIGCompliance /tmp/kooro-proto-test/CapiCoreTests.xctest
fi

python3 - "$ROOT_DIR/scripts/agent_guard.py" "$ABS_HTML" <<'PY'
import importlib.util, sys
from pathlib import Path
spec = importlib.util.spec_from_file_location("agent_guard", sys.argv[1])
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
mod.write_prototype_stamp(Path(sys.argv[2]))
PY

echo "PROTOTYPE_FIDELITY_OK: $ABS_HTML"
