#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

# Builds Quay, zips it, EdDSA-signs the archive with Sparkle's key (from the
# login keychain), and stages zip + appcast.xml into quay-site/public so the
# site serves the download and the in-app updater sees the release.
#
#   ./release.sh            stage only
#   ./release.sh --deploy   stage + deploy the site

./make-app.sh

APP="/Applications/Quay.app"
VER=$(defaults read "$APP/Contents/Info.plist" CFBundleShortVersionString)
BUILD=$(defaults read "$APP/Contents/Info.plist" CFBundleVersion)
SITE="$HOME/Projects/Apps/quay-site"
ZIP="Quay-$VER.zip"
SIGN=".build/artifacts/sparkle/Sparkle/bin/sign_update"

echo "› Zipping $APP → $ZIP"
mkdir -p "$SITE/public/download"
rm -f "$SITE/public/download/$ZIP"
ditto -c -k --keepParent "$APP" "$SITE/public/download/$ZIP"

echo "› Signing archive (Sparkle EdDSA)"
SIG=$("$SIGN" "$SITE/public/download/$ZIP")
echo "  $SIG"

PUBDATE=$(LC_ALL=en_US.UTF-8 date +"%a, %d %b %Y %H:%M:%S %z")
cat > "$SITE/public/appcast.xml" <<XML
<?xml version="1.0" standalone="yes"?>
<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0">
    <channel>
        <title>Quay</title>
        <link>https://quay.shafer.llc/appcast.xml</link>
        <description>Updates for Quay, the macOS Dock preset manager.</description>
        <item>
            <title>$VER</title>
            <pubDate>$PUBDATE</pubDate>
            <link>https://quay.shafer.llc</link>
            <sparkle:version>$BUILD</sparkle:version>
            <sparkle:shortVersionString>$VER</sparkle:shortVersionString>
            <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
            <enclosure url="https://quay.shafer.llc/download/$ZIP" $SIG type="application/octet-stream"/>
        </item>
    </channel>
</rss>
XML
echo "› Wrote appcast.xml (v$VER, build $BUILD)"

if [ "${1:-}" = "--deploy" ]; then
  echo "› Deploying quay-site"
  (cd "$SITE" && npx wrangler deploy)
fi
echo "Done: https://quay.shafer.llc/download/$ZIP"
