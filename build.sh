#!/bin/zsh
# Builds CatCursor.app next to this script. ./build.sh install also puts it in ~/Applications and opens it; ./build.sh dmg packs it for sharing.
set -e
cd "${0:A:h}"; A="$PWD/${OUT:-build}/CatCursor.app"; mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources"
T=$(mktemp -d); for a in arm64 x86_64; do swiftc -O -swift-version 5 -target "$a-apple-macosx14.0" Sources/*.swift -o "$T/$a" & P+=($!); done; for p in $P; do wait $p; done
lipo -create "$T/arm64" "$T/x86_64" -o "$A/Contents/MacOS/CatCursor"; rm -rf "$T"   # Apple and Intel Macs
rsync -a --delete Sources/Sounds "$A/Contents/Resources/"; cp Resources/AppIcon.icns "$A/Contents/Resources/"
cat > "$A/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.catcursor</string><key>CFBundleName</key><string>Cat Cursor</string><key>CFBundleExecutable</key><string>CatCursor</string>
<key>CFBundleIconFile</key><string>AppIcon</string><key>LSApplicationCategoryType</key><string>public.app-category.entertainment</string>
<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>3.0</string><key>CFBundleVersion</key><string>5</string>
<key>LSMinimumSystemVersion</key><string>14.0</string><key>LSUIElement</key><true/><key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
codesign --force --sign - "$A"
if [[ "$1" == dmg ]]; then
  D=$(mktemp -d); cp -R "$A" "$D/"; ln -s /Applications "$D/Applications"; rm -f "$PWD/build/CatCursor.dmg"
  hdiutil create -quiet -volname "Cat Cursor" -srcfolder "$D" -fs HFS+ -format UDZO "$PWD/build/CatCursor.dmg"; rm -rf "$D"; echo "Packed $PWD/build/CatCursor.dmg"
fi
if [[ "$1" == install ]]; then mkdir -p ~/Applications; rsync -a --delete "$A" ~/Applications/; open ~/Applications/CatCursor.app; fi
echo "Built $A"
