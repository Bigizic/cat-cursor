#!/bin/zsh
# Builds CatCursor.app next to this script. ./build.sh install also puts it in ~/Applications and opens it.
set -e
cd "${0:A:h}"; A="$PWD/${OUT:-build}/CatCursor.app"; mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources"
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macosx14.0" Sources/*.swift -o "$A/Contents/MacOS/CatCursor"
rsync -a --delete Sources/Sounds "$A/Contents/Resources/"
cat > "$A/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.catcursor</string><key>CFBundleName</key><string>Cat Cursor</string><key>CFBundleExecutable</key><string>CatCursor</string>
<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>2.0</string><key>CFBundleVersion</key><string>2</string>
<key>LSMinimumSystemVersion</key><string>14.0</string><key>LSUIElement</key><true/><key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
codesign --force --sign - "$A"
if [[ "$1" == install ]]; then mkdir -p ~/Applications; rsync -a --delete "$A" ~/Applications/; open ~/Applications/CatCursor.app; fi
echo "Built $A"
