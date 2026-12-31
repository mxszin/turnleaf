#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
app=.build/Turnleaf.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/Info.plist "$app/Contents/"
(cd .build && swift -module-cache-path modules ../Scripts/icon.swift)
cp .build/Turnleaf.icns "$app/Contents/Resources/"
swiftc -swift-version 5 -O -whole-module-optimization -target "$(uname -m)-apple-macosx15.0" -module-cache-path .build/modules Sources/*.swift -o "$app/Contents/MacOS/Turnleaf"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
