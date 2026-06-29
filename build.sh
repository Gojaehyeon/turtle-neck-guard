#!/bin/bash
# Build TurtleNeckGuard and wrap it into a proper .app bundle.
# A bundle + Info.plist (NSCameraUsageDescription) + code signature are REQUIRED
# for macOS to grant webcam access — a bare SwiftPM binary will be denied/crash.
set -euo pipefail
cd "$(dirname "$0")"

APP="TurtleNeckGuard"
BUNDLE="$APP.app"
ID="dev.turtle.neckguard"

echo "▶︎ Compiling (release)…"
swift build -c release
BIN="$(swift build -c release --show-bin-path)/$APP"

echo "▶︎ Assembling ${BUNDLE} …"
rm -rf "$BUNDLE"
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"
cp "$BIN" "$BUNDLE/Contents/MacOS/$APP"

cat > "$BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>            <string>$APP</string>
    <key>CFBundleDisplayName</key>     <string>거북목 가드</string>
    <key>CFBundleExecutable</key>      <string>$APP</string>
    <key>CFBundleIdentifier</key>      <string>$ID</string>
    <key>CFBundlePackageType</key>     <string>APPL</string>
    <key>CFBundleShortVersionString</key> <string>0.1.0</string>
    <key>CFBundleVersion</key>         <string>1</string>
    <key>LSMinimumSystemVersion</key>  <string>13.0</string>
    <key>LSUIElement</key>             <true/>
    <key>NSCameraUsageDescription</key>
    <string>거북목 자세를 감지하기 위해 웹캠을 사용합니다. 영상은 기기에서만 처리되며 저장·전송되지 않습니다.</string>
    <key>NSHighResolutionCapable</key> <true/>
</dict>
</plist>
PLIST

echo "▶︎ Copying resources…"
cp Resources/*.mov "$BUNDLE/Contents/Resources/" 2>/dev/null || echo "  (no .mov resources found)"

echo "▶︎ Ad-hoc code signing…"
codesign --force --deep --sign - "$BUNDLE" >/dev/null

echo "✅ Built $BUNDLE"
echo "   Run with:  open ./$BUNDLE"
echo "   (first launch prompts for camera permission)"
