#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
app=.build/Turnleaf.app
codesign --verify --strict "$app"
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
name="Turnleaf-$version-$(uname -m)"
stage=$(mktemp -d .build/stage.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/volume"
ditto --noextattr --noqtn "$app" "$stage/volume/Turnleaf.app"
ln -s /Applications "$stage/volume/Applications"
cp LICENSE "$stage/volume/LICENSE.txt"
codesign --verify --strict "$stage/volume/Turnleaf.app"
hdiutil makehybrid -hfs -hfs-volume-name Turnleaf -o "$stage/raw.dmg" "$stage/volume"
hdiutil convert "$stage/raw.dmg" -format UDZO -o "$stage/$name.dmg"
hdiutil verify "$stage/$name.dmg"
mv "$stage/$name.dmg" .build/
(cd .build && shasum -a 256 "$name.dmg" > "$name.dmg.sha256")
