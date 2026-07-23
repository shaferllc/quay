#!/bin/bash
# Usage:
#   ./make-app.sh          build for this Mac, install to /Applications, launch
#   ./make-app.sh --dist   build a universal dist/Quay.app plus a .zip and .dmg
#
# The version comes from the VERSION file; VERSION=x.y.z in the environment
# overrides it, which is how the release workflow stamps a build.
set -euo pipefail
cd "$(dirname "$0")"

DIST=0
[ "${1:-}" = "--dist" ] && DIST=1
SHORT_VERSION="${VERSION:-$(tr -d '[:space:]' < VERSION 2>/dev/null || echo 0.1.0)}"

if [ "$DIST" = "1" ]; then
  # Anything people download has to run on both architectures — an arm64-only
  # binary is a broken download for every Intel Mac. The local install path
  # stays single-arch because it only ever has to run on this machine.
  echo "› Building universal release binary…"
  swift build -c release --arch arm64 --arch x86_64
  BINARY=".build/apple/Products/Release/Quay"
else
  echo "› Building release binary…"
  swift build -c release
  BINARY=".build/release/Quay"
fi

if [ ! -f AppIcon.icns ] || [ make-icon.swift -nt AppIcon.icns ]; then
  echo "› Generating AppIcon.icns…"
  swift make-icon.swift
fi

STAGE="$(mktemp -d)"
APP="$STAGE/Quay.app"
echo "› Assembling in staging: $APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BINARY"     "$APP/Contents/MacOS/Quay"
cp AppIcon.icns  "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>                 <string>Quay</string>
    <key>CFBundleDisplayName</key>          <string>Quay</string>
    <key>CFBundleIdentifier</key>           <string>com.tomshafer.quay</string>
    <key>CFBundleVersion</key>              <string>3</string>
    <key>CFBundleShortVersionString</key>   <string>${SHORT_VERSION}</string>
    <key>CFBundleExecutable</key>           <string>Quay</string>
    <key>CFBundlePackageType</key>          <string>APPL</string>
    <key>CFBundleSupportedPlatforms</key>   <array><string>MacOSX</string></array>
    <key>CFBundleIconFile</key>             <string>AppIcon</string>
    <key>CFBundleIconName</key>             <string>AppIcon</string>
    <key>LSMinimumSystemVersion</key>       <string>14.0</string>
    <key>LSUIElement</key>                  <true/>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key>      <string>com.tomshafer.quay.apply</string>
            <key>CFBundleURLSchemes</key>   <array><string>quay</string></array>
        </dict>
    </array>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>     <string>Quay Dock Preset</string>
            <key>CFBundleTypeRole</key>     <string>Viewer</string>
            <key>LSHandlerRank</key>        <string>Owner</string>
            <key>LSItemContentTypes</key>
            <array><string>com.tomshafer.quay.preset</string></array>
        </dict>
    </array>
    <key>UTExportedTypeDeclarations</key>
    <array>
        <dict>
            <key>UTTypeIdentifier</key>     <string>com.tomshafer.quay.preset</string>
            <key>UTTypeDescription</key>    <string>Quay Dock Preset</string>
            <key>UTTypeConformsTo</key>
            <array><string>com.apple.property-list</string></array>
            <key>UTTypeTagSpecification</key>
            <dict>
                <key>public.filename-extension</key>
                <array><string>quaypreset</string></array>
            </dict>
        </dict>
    </array>
    <key>NSLocationUsageDescription</key>
    <string>Quay reads the current Wi-Fi network name only to auto-apply the Dock preset you tied to that network. macOS requires Location access for this.</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>Quay switches the system light/dark appearance via System Events only when a preset you configured says so, and reads browser tabs for the Switcher when you search them.</string>
    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>Quay checks whether a calendar event is currently running only to auto-apply the Dock preset you tied to calendar events, and to restore your previous Dock afterwards.</string>
    <key>NSHighResolutionCapable</key>      <true/>
    <key>NSPrincipalClass</key>             <string>QuayApplication</string>
    <key>NSHumanReadableCopyright</key>     <string>© 2026 Tom Shafer</string>
    <key>SUFeedURL</key>                    <string>https://quay.shafer.llc/appcast.xml</string>
    <key>SUEnableAutomaticChecks</key>      <true/>
    <key>SUPublicEDKey</key>                <string>u0R+xh/MzqvsEHAtfH6BV5OuqAU022QuO4KhtGVoZKQ=</string>
</dict>
</plist>
PLIST

xattr -cr "$APP" 2>/dev/null || true
codesign --force --sign - "$APP" >/dev/null 2>&1 || true

if [ "$DIST" = "1" ]; then
  rm -rf dist
  mkdir -p dist
  /bin/mv "$APP" dist/Quay.app
  rm -rf "$STAGE"

  echo "› Packaging dist/Quay-${SHORT_VERSION}.zip"
  /usr/bin/ditto -c -k --keepParent dist/Quay.app "dist/Quay-${SHORT_VERSION}.zip"

  # A DMG alongside the zip: it opens to a window holding Quay.app next to an
  # /Applications alias, so installing is one drag rather than "unzip, then
  # find where it went". UDZO is compressed and read-only.
  echo "› Packaging dist/Quay-${SHORT_VERSION}.dmg"
  DMG_ROOT="$(mktemp -d)"
  /bin/cp -R dist/Quay.app "$DMG_ROOT/Quay.app"
  /bin/ln -s /Applications "$DMG_ROOT/Applications"
  /usr/bin/hdiutil create \
    -volname "Quay ${SHORT_VERSION}" \
    -srcfolder "$DMG_ROOT" \
    -fs HFS+ -format UDZO -ov -quiet \
    "dist/Quay-${SHORT_VERSION}.dmg"
  rm -rf "$DMG_ROOT"
  echo "› Packaged: dist/Quay-${SHORT_VERSION}.dmg"
else
  DEST="/Applications/Quay.app"
  echo "› Installing to $DEST"
  /usr/bin/pkill -x Quay 2>/dev/null || true
  /bin/sleep 0.3
  rm -rf "$DEST"
  /bin/mv "$APP" "$DEST"
  rm -rf "$STAGE"
  open "$DEST"
  echo "› Installed and launched: $DEST"
fi
