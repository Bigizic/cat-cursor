#!/bin/zsh
# Redraws Resources/AppIcon.icns from the cat itself.
set -e
cd "${0:A:h}/.."; T=$(mktemp -d); mkdir -p "$T/AppIcon.iconset" Resources
swiftc -O -swift-version 5 Sources/{Pose,Clips,Brain,Rig,Fur,FurShader,Gear}.swift tools/main.swift -o "$T/icon"
"$T/icon" "$T/AppIcon.iconset"; iconutil -c icns "$T/AppIcon.iconset" -o Resources/AppIcon.icns; cp "$T/AppIcon.iconset/icon_512x512.png" "${1:-$T}/preview.png"
