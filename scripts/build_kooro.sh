#!/usr/bin/env bash
set -euo pipefail

CONFIG="${1:-release}"
INSTALL_FLAG="${2:-}"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/Kooro.app"
DOCS_LOGO_PNG="$ROOT_DIR/docs/kooro-logo.png"
STAGE_DIR="/tmp/kooro-build-stage"
STAGE_APP="$STAGE_DIR/Kooro.app"
CONTENTS_DIR="$STAGE_APP/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

echo "==> Building Kooro ($CONFIG)..."
DIRECT_BUILD_DIR=""
TMP_ICON_DIR=""
cleanup_tmp() {
  [[ -n "${TMP_ICON_DIR:-}" ]] && rm -rf "$TMP_ICON_DIR"
  [[ -n "${DIRECT_BUILD_DIR:-}" ]] && rm -rf "$DIRECT_BUILD_DIR"
  return 0
}
trap cleanup_tmp EXIT

if head -c 1 "$ROOT_DIR/Package.swift" >/dev/null 2>&1; then
  cd "$ROOT_DIR"
  swift build -c "$CONFIG" --product Capi
  BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"
  BINARY_PATH="$BIN_DIR/Capi"
else
  echo "==> Package.swift gated by TCC; compiling directly via swiftc..."
  DIRECT_BUILD_DIR="$(mktemp -d)"
  SDK_PATH="$(xcrun --show-sdk-path)"
  SWIFT_OPT_FLAGS="-O -whole-module-optimization"
  if [[ "$CONFIG" == "debug" ]]; then
    SWIFT_OPT_FLAGS="-Onone"
  fi

  CAPICORE_SOURCES=()
  while IFS= read -r -d '' f; do
    CAPICORE_SOURCES+=("$f")
  done < <(find "$ROOT_DIR/Sources/CapiCore" -name '*.swift' -print0)

  CAPI_SOURCES=()
  while IFS= read -r -d '' f; do
    CAPI_SOURCES+=("$f")
  done < <(find "$ROOT_DIR/Sources/Capi" -name '*.swift' -print0)

  swiftc $SWIFT_OPT_FLAGS -swift-version 6 -warnings-as-errors \
    -target arm64-apple-macosx14.0 -sdk "$SDK_PATH" \
    -parse-as-library -module-name CapiCore \
    -emit-module -emit-module-path "$DIRECT_BUILD_DIR/CapiCore.swiftmodule" \
    -emit-library -static -o "$DIRECT_BUILD_DIR/libCapiCore.a" \
    "${CAPICORE_SOURCES[@]}"

  BINARY_PATH="$DIRECT_BUILD_DIR/Kooro"
  swiftc $SWIFT_OPT_FLAGS -swift-version 6 -warnings-as-errors \
    -target arm64-apple-macosx14.0 -sdk "$SDK_PATH" \
    -parse-as-library -module-name Capi \
    -I "$DIRECT_BUILD_DIR" -L "$DIRECT_BUILD_DIR" -lCapiCore \
    -o "$BINARY_PATH" \
    "${CAPI_SOURCES[@]}"
fi

if [[ ! -f "$BINARY_PATH" ]]; then
  echo "error: built binary not found at $BINARY_PATH" >&2
  exit 1
fi

echo "==> Assembling $STAGE_APP..."
rm -rf "$STAGE_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR" "$ROOT_DIR/docs" "$DIST_DIR" 2>/dev/null || true
cp "$BINARY_PATH" "$MACOS_DIR/Kooro"
chmod +x "$MACOS_DIR/Kooro"

echo "==> Generating Titanium Silver Mascot AppIcon.icns & docs/kooro-logo.png..."
TMP_ICON_DIR="$(mktemp -d)"
ICONSET_DIR="$TMP_ICON_DIR/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"

swift - "$ICONSET_DIR" "$DOCS_LOGO_PNG" <<'SWIFT'
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let iconsetPath = CommandLine.arguments[1]
let docsLogoPath = CommandLine.arguments[2]
let iconsetURL = URL(fileURLWithPath: iconsetPath, isDirectory: true)
let docsLogoURL = URL(fileURLWithPath: docsLogoPath, isDirectory: false)

private let superP: Double = 3.6
private let superQ: Double = superP / (superP - 1.0)

private func sgnPow(_ v: Double, _ e: Double) -> Double {
    if v == 0 { return 0 }
    return (v > 0 ? 1.0 : -1.0) * pow(abs(v), e)
}

private func rotPoint(
    x: Double, y: Double, z: Double,
    cyw: Double, syw: Double, cpt: Double, spt: Double
) -> (x: Double, y: Double, z: Double) {
    let x1 = x * cyw + z * syw
    let z1 = -x * syw + z * cyw
    return (x1, y * cpt + z1 * spt, -y * spt + z1 * cpt)
}

private func superPoint(theta: Double, phi: Double, r: Double) -> (x: Double, y: Double, z: Double, nx: Double, ny: Double, nz: Double) {
    let cphi = sgnPow(cos(phi), 2.0 / superP)
    let sphi = sgnPow(sin(phi), 2.0 / superP)
    let cth = sgnPow(cos(theta), 2.0 / superP)
    let sth = sgnPow(sin(theta), 2.0 / superP)
    let x = r * cphi * sth
    let y = r * sphi
    let z = r * cphi * cth
    return (x, y, z, sgnPow(x, superP - 1.0), sgnPow(y, superP - 1.0), sgnPow(z, superP - 1.0))
}

func renderIcon(size: Int) -> CGImage? {
    let s = Double(size)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: size * 4,
        space: colorSpace,
        bitmapInfo: bitmapInfo.rawValue
    ) else { return nil }

    ctx.clear(CGRect(x: 0, y: 0, width: s, height: s))
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    // Flip into top-left origin coordinate space so the 3D mascot projection matches SwiftUI Canvas
    ctx.translateBy(x: 0, y: s)
    ctx.scaleBy(x: 1, y: -1)

    // Deep Charcoal Squircle Base (#131615 -> #222624)
    let inset = s * 0.095
    let outerRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let outerRadius = outerRect.width * 0.225
    let outerPath = CGPath(roundedRect: outerRect, cornerWidth: outerRadius, cornerHeight: outerRadius, transform: nil)

    ctx.saveGState()
    ctx.addPath(outerPath)
    ctx.clip()
    let bgColors = [
        CGColor(srgbRed: 0x22 / 255.0, green: 0x26 / 255.0, blue: 0x24 / 255.0, alpha: 1.0),
        CGColor(srgbRed: 0x13 / 255.0, green: 0x16 / 255.0, blue: 0x15 / 255.0, alpha: 1.0)
    ] as CFArray
    if let bgGrad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            bgGrad,
            start: CGPoint(x: s * 0.5, y: outerRect.minY),
            end: CGPoint(x: s * 0.5, y: outerRect.maxY),
            options: []
        )
    }
    ctx.restoreGState()

    ctx.setStrokeColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.14)
    ctx.setLineWidth(max(1.0, s * 0.012))
    ctx.addPath(outerPath)
    ctx.strokePath()

    // Locked 3D Titanium Silver Superellipsoid Cube Mascot
    let cx = s * 0.5
    let cy = s * 0.5
    let r = s * 0.275
    let yaw = 0.34
    let pitch = 0.14
    let cyw = cos(yaw), syw = sin(yaw)
    let cpt = cos(pitch), spt = sin(pitch)

    let silPath = CGMutablePath()
    let silSteps = 64
    for i in 0..<silSteps {
        let a = (Double(i) / Double(silSteps)) * (Double.pi * 2.0)
        let n2x = cos(a), n2y = sin(a)
        let uy = n2y * cpt, uz = n2y * spt
        let wx = n2x * cyw - uz * syw, wy = uy, wz = n2x * syw + uz * cyw
        let denomRaw = pow(pow(abs(wx), superQ) + pow(abs(wy), superQ) + pow(abs(wz), superQ), 1.0 / superP)
        let denom = denomRaw == 0 ? 1.0 : denomRaw
        let px = (r * sgnPow(wx, superQ - 1.0)) / denom
        let py = (r * sgnPow(wy, superQ - 1.0)) / denom
        let pz = (r * sgnPow(wz, superQ - 1.0)) / denom
        let v = rotPoint(x: px, y: py, z: pz, cyw: cyw, syw: syw, cpt: cpt, spt: spt)
        let pt = CGPoint(x: cx + v.x, y: cy + v.y)
        if i == 0 { silPath.move(to: pt) } else { silPath.addLine(to: pt) }
    }
    silPath.closeSubpath()

    ctx.saveGState()
    ctx.addPath(silPath)
    ctx.clip()

    let frontCtr = rotPoint(x: -0.14 * r, y: -0.22 * r, z: r, cyw: cyw, syw: syw, cpt: cpt, spt: spt)
    let faceCenter = CGPoint(x: cx + frontCtr.x, y: cy + frontCtr.y)
    let titaniumColors = [
        CGColor(srgbRed: 0xEC / 255.0, green: 0xEA / 255.0, blue: 0xE3 / 255.0, alpha: 1.0),
        CGColor(srgbRed: 0xD1 / 255.0, green: 0xCD / 255.0, blue: 0xC4 / 255.0, alpha: 1.0),
        CGColor(srgbRed: 0x9B / 255.0, green: 0x97 / 255.0, blue: 0x8E / 255.0, alpha: 1.0)
    ] as CFArray
    if let faceGrad = CGGradient(colorsSpace: colorSpace, colors: titaniumColors, locations: [0.0, 0.56, 1.0]) {
        ctx.drawRadialGradient(
            faceGrad,
            startCenter: faceCenter, startRadius: r * 0.12,
            endCenter: faceCenter, endRadius: r * 1.48,
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }

    if s >= 32 {
        let topCtr = rotPoint(x: 0, y: -r, z: 0.25 * r, cyw: cyw, syw: syw, cpt: cpt, spt: spt)
        let topCenter = CGPoint(x: cx + topCtr.x, y: cy + topCtr.y)
        let highlightColors = [
            CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.46),
            CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.0)
        ] as CFArray
        if let topGrad = CGGradient(colorsSpace: colorSpace, colors: highlightColors, locations: [0.0, 1.0]) {
            ctx.drawRadialGradient(
                topGrad,
                startCenter: topCenter, startRadius: 0.5,
                endCenter: topCenter, endRadius: r * 0.92,
                options: []
            )
        }
    }

    if s >= 64 {
        ctx.saveGState()
        ctx.setStrokeColor(red: 28 / 255.0, green: 30 / 255.0, blue: 28 / 255.0, alpha: 0.22)
        ctx.setLineWidth(max(1.0, s * 0.014))
        ctx.setLineCap(.round)
        ctx.setLineDash(phase: 0, lengths: [max(1.5, s * 0.032), max(1.8, s * 0.036)])

        let eqPath = CGMutablePath()
        var penDown = false
        for i in 0...72 {
            let th = -Double.pi + (Double(i) / 72.0) * (Double.pi * 2.0)
            let pt = superPoint(theta: th, phi: 0, r: r * 1.002)
            let nr = rotPoint(x: pt.nx, y: pt.ny, z: pt.nz, cyw: cyw, syw: syw, cpt: cpt, spt: spt)
            if nr.z > 0.02 {
                let vp = rotPoint(x: pt.x, y: pt.y, z: pt.z, cyw: cyw, syw: syw, cpt: cpt, spt: spt)
                let cgPt = CGPoint(x: cx + vp.x, y: cy + vp.y)
                if !penDown { eqPath.move(to: cgPt); penDown = true } else { eqPath.addLine(to: cgPt) }
            } else { penDown = false }
        }
        ctx.addPath(eqPath)
        ctx.strokePath()

        let merPath = CGMutablePath()
        penDown = false
        for i in 0...64 {
            let ph = -Double.pi + (Double(i) / 64.0) * (Double.pi * 2.0)
            let pt = superPoint(theta: 0, phi: ph, r: r * 1.002)
            let nr = rotPoint(x: pt.nx, y: pt.ny, z: pt.nz, cyw: cyw, syw: syw, cpt: cpt, spt: spt)
            if nr.z > 0.02 {
                let vp = rotPoint(x: pt.x, y: pt.y, z: pt.z, cyw: cyw, syw: syw, cpt: cpt, spt: spt)
                let cgPt = CGPoint(x: cx + vp.x, y: cy + vp.y)
                if !penDown { merPath.move(to: cgPt); penDown = true } else { merPath.addLine(to: cgPt) }
            } else { penDown = false }
        }
        ctx.addPath(merPath)
        ctx.strokePath()
        ctx.restoreGState()
    }

    // Mouthless Resting Capsule Eyes
    let leadX = yaw * 0.06
    let leadY = pitch * 0.10
    let eyeCenters: [(Double, Double)] = [(-0.205 + leadX, 0.015 + leadY), (0.205 + leadX, 0.015 + leadY)]
    let basePhi = s >= 32 ? 0.205 : 0.25
    let baseTh = s >= 32 ? 0.098 : 0.118
    ctx.setFillColor(red: 0x16 / 255.0, green: 0x18 / 255.0, blue: 0x17 / 255.0, alpha: 1.0)
    for (eth, eph) in eyeCenters {
        let eyePath = CGMutablePath()
        for k in 0..<32 {
            let u = (Double(k) / 32.0) * (Double.pi * 2.0)
            let dth = sgnPow(cos(u), 0.82) * baseTh
            let dph = sgnPow(sin(u), 0.65) * basePhi
            let sp = superPoint(theta: eth + dth, phi: eph + dph, r: r * 1.006)
            let vp = rotPoint(x: sp.x, y: sp.y, z: sp.z, cyw: cyw, syw: syw, cpt: cpt, spt: spt)
            let cgPt = CGPoint(x: cx + vp.x, y: cy + vp.y)
            if k == 0 { eyePath.move(to: cgPt) } else { eyePath.addLine(to: cgPt) }
        }
        eyePath.closeSubpath()
        ctx.addPath(eyePath)
        ctx.fillPath()
    }

    ctx.restoreGState()

    ctx.setStrokeColor(red: 24 / 255.0, green: 26 / 255.0, blue: 24 / 255.0, alpha: 0.30)
    ctx.setLineWidth(max(0.75, s * 0.015))
    ctx.addPath(silPath)
    ctx.strokePath()

    return ctx.makeImage()
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (fileName, px) in specs {
    guard let image = renderIcon(size: px) else {
        fputs("Failed to render \(fileName)\n", stderr)
        exit(1)
    }
    let outURL = iconsetURL.appendingPathComponent(fileName)
    guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        fputs("Failed to create PNG destination for \(fileName)\n", stderr)
        exit(1)
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else {
        fputs("Failed to finalize \(fileName)\n", stderr)
        exit(1)
    }
    if px == 512 && fileName == "icon_512x512.png" {
        if let docsDest = CGImageDestinationCreateWithURL(docsLogoURL as CFURL, UTType.png.identifier as CFString, 1, nil) {
            CGImageDestinationAddImage(docsDest, image, nil)
            _ = CGImageDestinationFinalize(docsDest)
        }
    }
}
SWIFT

iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"

echo "==> Writing Info.plist..."
cat > "$CONTENTS_DIR/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>Kooro</string>
    <key>CFBundleExecutable</key>
    <string>Kooro</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.kooro.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Kooro</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.2.2</string>
    <key>CFBundleVersion</key>
    <string>5</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSMicrophoneUsageDescription</key>
    <string>Kooro 需要麦克风权限以录制本地双轨会议音频并进行离线语音转写。</string>
    <key>NSSpeechRecognitionUsageDescription</key>
    <string>Kooro 使用 macOS 本地离线语音识别将会议对话实时转为 Markdown 逐字稿。</string>
    <key>NSAudioCaptureUsageDescription</key>
    <string>Kooro 需要捕获系统音频以在会议记录中区分并转写对方声道，所有音频仅保存在本地。</string>
    <key>NSRemindersUsageDescription</key>
    <string>开启同步后，Kooro 可将会议提取的个人待办事项单向同步到 macOS「提醒事项」。</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>Kooro 需要发送系统事件权限以运行 AppleScript 脚本命令并控制前台应用。</string>
</dict>
</plist>
PLIST

SIGN_IDENTITY="${KOORO_CODESIGN_IDENTITY:-}"
SIGN_USE_HARDENED_RUNTIME=1
if [[ -z "$SIGN_IDENTITY" ]]; then
  SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development|Developer ID Application/ {print $2; exit}' || true)"
fi
if [[ -z "$SIGN_IDENTITY" ]]; then
  SIGN_IDENTITY="$(security find-identity -p codesigning 2>/dev/null | awk -F'"' '/Kooro Local Dev/ {print $2; exit}' || true)"
  if [[ -n "$SIGN_IDENTITY" ]]; then
    SIGN_USE_HARDENED_RUNTIME=0
  fi
fi
if [[ -n "$SIGN_IDENTITY" ]]; then
  echo "==> Signing $STAGE_APP with identity: $SIGN_IDENTITY..."
  xattr -cr "$STAGE_APP" 2>/dev/null || true
  if [[ "$SIGN_USE_HARDENED_RUNTIME" == "1" ]]; then
    codesign --force --deep --options runtime --sign "$SIGN_IDENTITY" "$STAGE_APP"
  else
    codesign --force --deep --timestamp=none --sign "$SIGN_IDENTITY" "$STAGE_APP"
  fi
else
  echo "==> Signing $STAGE_APP (ad-hoc)..."
  xattr -cr "$STAGE_APP" 2>/dev/null || true
  codesign --force --deep --sign - "$STAGE_APP"
fi
codesign --verify --deep --strict "$STAGE_APP"
NEW_CDHASH="$(codesign -dvvv "$STAGE_APP" 2>&1 | awk -F= '/^CDHash=/ {print $2; exit}' || true)"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$CONTENTS_DIR/Info.plist")"
STAGE_ZIP="$STAGE_DIR/Kooro-v${VERSION}-macos-arm64.zip"
rm -f "$STAGE_ZIP"
echo "==> Archiving $STAGE_ZIP..."
/usr/bin/ditto -c -k --keepParent "$STAGE_APP" "$STAGE_ZIP"

# Sync staged bundle & archive into dist/ when filesystem permissions permit
if [[ "$INSTALL_FLAG" == "--install" ]]; then
  # Remove duplicate dist/Kooro.app so LaunchServices & TCC resolve exclusively to /Applications/Kooro.app
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$APP_BUNDLE" 2>/dev/null || true
  rm -rf "$APP_BUNDLE" 2>/dev/null || true
  ZIP_PATH="$DIST_DIR/Kooro-v${VERSION}-macos-arm64.zip"
  cp -f "$STAGE_ZIP" "$ZIP_PATH" 2>/dev/null || true
  echo "==> Built staged bundle for /Applications install ($STAGE_ZIP)"
elif rm -rf "$APP_BUNDLE" 2>/dev/null && cp -R "$STAGE_APP" "$APP_BUNDLE" 2>/dev/null; then
  ZIP_PATH="$DIST_DIR/Kooro-v${VERSION}-macos-arm64.zip"
  cp -f "$STAGE_ZIP" "$ZIP_PATH" 2>/dev/null || true
  echo "==> Built and verified: $APP_BUNDLE ($ZIP_PATH)"
else
  echo "==> Built and verified staged bundle: $STAGE_APP ($STAGE_ZIP)"
fi

if [[ "$INSTALL_FLAG" == "--install" ]]; then
  echo "==> Installing to /Applications/Kooro.app..."
  OLD_CDHASH=""
  if [[ -d "/Applications/Kooro.app" ]]; then
    OLD_CDHASH="$(codesign -dvvv /Applications/Kooro.app 2>&1 | awk -F= '/^CDHash=/ {print $2; exit}' || true)"
  fi
  pkill -x Capi 2>/dev/null || true
  pkill -x Kooro 2>/dev/null || true
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u /Applications/Capi.app 2>/dev/null || true
  rm -rf /Applications/Capi.app 2>/dev/null || true
  rm -rf /Applications/Kooro.app
  cp -R "$STAGE_APP" /Applications/Kooro.app
  touch /Applications/Kooro.app
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/Kooro.app || true

  # Purge stale legacy com.capi.app TCC rows, and reset invalidated ad-hoc Kooro CDHash so System Settings never shows a fake blue switch
  /usr/bin/tccutil reset Accessibility com.capi.app 2>/dev/null || true
  /usr/bin/tccutil reset ScreenCapture com.capi.app 2>/dev/null || true
  if [[ -z "$SIGN_IDENTITY" ]] && [[ -n "$NEW_CDHASH" ]] && [[ "$OLD_CDHASH" != "$NEW_CDHASH" ]]; then
    echo "==> Ad-hoc CDHash updated ($NEW_CDHASH); resetting stale Accessibility & ScreenCapture entries for com.kooro.app..."
    /usr/bin/tccutil reset Accessibility com.kooro.app 2>/dev/null || true
    /usr/bin/tccutil reset ScreenCapture com.kooro.app 2>/dev/null || true
  fi

  open -g /Applications/Kooro.app
  echo "==> Launched /Applications/Kooro.app (background)"
fi
