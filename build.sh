#!/bin/bash
# Builds DNSflusher.app as a Universal binary (Intel + Apple Silicon).
# Requires Xcode Command Line Tools:  xcode-select --install
#
# Icon (pick ONE, checked in this order):
#   AppIcon.icon   - Icon Composer file (needs full Xcode 26 installed)
#   icon.png       - 1024x1024 PNG exported from Icon Composer (easiest)
#   AppIcon.icns   - ready-made icns
#
# Optional signing and notarization (Apple Developer account):
#   SIGN_ID="Developer ID Application: Your Name (TEAMID)" \
#   NOTARY_PROFILE="dnsflusher-notary" ./build.sh
set -e
cd "$(dirname "$0")"

APP="DNSflusher.app"
rm -rf build "$APP"
mkdir -p build "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "Compiling for Apple Silicon (arm64)..."
swiftc -parse-as-library -O -target arm64-apple-macos13 DNSflusher.swift -o build/DNSflusher-arm64
echo "Compiling for Intel (x86_64)..."
swiftc -parse-as-library -O -target x86_64-apple-macos13 DNSflusher.swift -o build/DNSflusher-x86_64

echo "Merging into a universal binary..."
lipo -create build/DNSflusher-arm64 build/DNSflusher-x86_64 -output "$APP/Contents/MacOS/DNSflusher"

ICON_KEY=""
if [ -d AppIcon.icon ] && xcrun --find actool >/dev/null 2>&1; then
  echo "Compiling Icon Composer icon..."
  mkdir -p build/icon
  xcrun actool AppIcon.icon --compile build/icon \
    --output-format human-readable-text --notices --warnings --errors \
    --output-partial-info-plist build/icon/partial.plist \
    --app-icon AppIcon --include-all-app-icons \
    --enable-on-demand-resources NO --development-region en \
    --target-device mac --platform macosx --minimum-deployment-target 13.0
  cp build/icon/Assets.car "$APP/Contents/Resources/" 2>/dev/null || true
  cp build/icon/AppIcon.icns "$APP/Contents/Resources/" 2>/dev/null || true
  ICON_KEY="<key>CFBundleIconFile</key><string>AppIcon</string><key>CFBundleIconName</key><string>AppIcon</string>"
elif [ -f icon.png ]; then
  echo "Converting icon.png to icns..."
  mkdir -p build/AppIcon.iconset
  for s in 16 32 128 256 512; do
    sips -z $s $s icon.png --out build/AppIcon.iconset/icon_${s}x${s}.png >/dev/null
    sips -z $((s*2)) $((s*2)) icon.png --out build/AppIcon.iconset/icon_${s}x${s}@2x.png >/dev/null
  done
  iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
  ICON_KEY="<key>CFBundleIconFile</key><string>AppIcon</string>"
elif [ -f AppIcon.icns ]; then
  cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
  ICON_KEY="<key>CFBundleIconFile</key><string>AppIcon</string>"
else
  echo "Note: no icon found, building without a custom icon."
fi

cat > "$APP/Contents/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>DNSflusher</string>
  <key>CFBundleDisplayName</key><string>DNSflusher</string>
  <key>CFBundleExecutable</key><string>DNSflusher</string>
  <key>CFBundleIdentifier</key><string>com.dnsflusher.app</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  $ICON_KEY
</dict>
</plist>
PLIST

if [ -n "$SIGN_ID" ]; then
  echo "Signing with Developer ID: $SIGN_ID"
  codesign --force --deep --options runtime --timestamp --sign "$SIGN_ID" "$APP"
  codesign --verify --deep --strict -vv "$APP"

  if [ -n "$NOTARY_PROFILE" ]; then
    echo "Submitting to Apple for notarization (this can take a few minutes)..."
    ditto -c -k --keepParent "$APP" build/DNSflusher.zip
    xcrun notarytool submit build/DNSflusher.zip --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$APP"
    spctl -a -vv "$APP" || true
  else
    echo "Note: signed but not notarized (set NOTARY_PROFILE to notarize)."
  fi
else
  echo "Signing locally (ad-hoc). Set SIGN_ID to sign with your Developer ID."
  codesign --force --deep --sign - "$APP"
fi
rm -rf build
echo ""
echo "Done! Built: $(pwd)/$APP"
lipo -archs "$APP/Contents/MacOS/DNSflusher"
