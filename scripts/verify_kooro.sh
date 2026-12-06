#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"

echo "==> [0/5] Running Agent Guard Workspace Audit & Hook Backtest Self-Tests..."
python3 "$ROOT_DIR/scripts/agent_guard.py" --audit-workspace
python3 "$ROOT_DIR/scripts/agent_guard.py" --self-test

echo "==> [1/5] Running Unit + UI/UX Philosophy Gate Tests (CapiCoreTests)..."
if head -c 1 "$ROOT_DIR/Package.swift" >/dev/null 2>&1 && [[ -z "${KOORO_FORCE_DIRECT_XCTEST:-}" ]]; then
  cd "$ROOT_DIR"
  swift test -Xswiftc -warnings-as-errors
  cd /tmp
else
  echo "    (Package.swift gated by Desktop TCC; compiling CapiCoreTests via swiftc in /tmp)"
  rm -rf /tmp/kooro-test
  mkdir -p /tmp/kooro-test/CapiCoreTests.xctest/Contents/MacOS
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
    -emit-module -emit-module-path /tmp/kooro-test/CapiCore.swiftmodule \
    -emit-library -static -o /tmp/kooro-test/libCapiCore.a \
    "${CAPICORE_SOURCES[@]}"

  swiftc -Onone -swift-version 6 -warnings-as-errors \
    -target arm64-apple-macosx14.0 -sdk "$SDK_PATH" \
    -F "$PLAT_FW" -I "$USR_LIB" -L "$USR_LIB" \
    -I /tmp/kooro-test -L /tmp/kooro-test -lCapiCore \
    -framework AppKit -framework WebKit -framework XCTest -Xlinker -bundle -Xlinker -rpath -Xlinker "$PLAT_FW" \
    -lsqlite3 \
    -o /tmp/kooro-test/CapiCoreTests.xctest/Contents/MacOS/CapiCoreTests \
    "${TEST_SOURCES[@]}"

  cat > /tmp/kooro-test/CapiCoreTests.xctest/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>CapiCoreTests</string>
<key>CFBundleIdentifier</key><string>com.kooro.CapiCoreTests</string>
<key>CFBundlePackageType</key><string>BNDL</string>
</dict></plist>
PLIST
  codesign --force --sign - /tmp/kooro-test/CapiCoreTests.xctest >/dev/null 2>&1
  xcrun xctest /tmp/kooro-test/CapiCoreTests.xctest
fi

echo "==> [2/5] Building & Signing Kooro.app (release)..."
cd /tmp
bash "$ROOT_DIR/scripts/build_kooro.sh" release
KOORO_BIN="/tmp/kooro-build-stage/Kooro.app/Contents/MacOS/Kooro"

echo "==> [3/5] Running Core Smoke Test..."
"$KOORO_BIN" --smoke-test

echo "==> [4/5] Running Runtime UI/UX, Motion, Top-Pin, Rim & 120fps Scroll Gates..."
"$KOORO_BIN" --verify-uiux-gates

echo "==> [5/5] Running Live Panel Matrix & Determinism Verification..."
rm -rf /tmp/capi-snapshots-lg1 /tmp/capi-live-lg
"$KOORO_BIN" --render-snapshots /tmp/capi-snapshots-lg1
"$KOORO_BIN" --verify-live-panel /tmp/capi-live-lg

echo "KOORO_VERIFY_ALL_PASSED"
