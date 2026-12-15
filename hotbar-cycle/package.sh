#!/usr/bin/env bash
# Builds dist/HotbarCycle-<version>.zip: a double-click installer for players.
#
#   HotbarCycle-<version>/
#     Install.bat, Uninstall.bat, README.txt, scripts/*.ps1
#     files/            -> copied into Grounded/Maine/Binaries/Win64
#       dwmapi.dll, ue4ss/   (UE4SS, configured for Grounded)
#       xinput1_3.dll, ue4ss/Mods/HotbarCycle/
#
# UE4SS is downloaded once into dist/cache (needs the gh CLI).
set -euo pipefail
cd "$(dirname "$0")"

UE4SS_TAG="v4.0.0"
VERSION=$(grep -oP 'VERSION = "\K[^"]+' HotbarCycle/Scripts/main.lua)
NAME="HotbarCycle-${VERSION}"

bash build.sh

CACHE="dist/cache/ue4ss-$UE4SS_TAG"
if [ ! -f "$CACHE/UE4SS.zip" ] || [ ! -f "$CACHE/configs.zip" ]; then
  mkdir -p "$CACHE"
  gh release download "$UE4SS_TAG" -R UE4SS-RE/RE-UE4SS -D "$CACHE" --clobber \
    -p "UE4SS_${UE4SS_TAG}.zip" -p zCustomGameConfigs.zip
  mv "$CACHE/UE4SS_${UE4SS_TAG}.zip" "$CACHE/UE4SS.zip"
  mv "$CACHE/zCustomGameConfigs.zip" "$CACHE/configs.zip"
fi

STAGE="dist/stage/$NAME"
FILES="$STAGE/files"
rm -rf dist/stage "dist/$NAME.zip"
mkdir -p "$FILES"

# UE4SS + the Grounded-specific layout files from UE4SS's custom game configs.
unzip -q "$CACHE/UE4SS.zip" -d "$FILES"
unzip -q -j "$CACHE/configs.zip" 'Grounded/MemberVariableLayout.ini' 'Grounded/VTableLayout.ini' -d "$FILES/ue4ss"
sed -i -E 's/^MajorVersion = *$/MajorVersion = 4/; s/^MinorVersion = *$/MinorVersion = 27/' "$FILES/ue4ss/UE4SS-settings.ini"
# Players only need the loader: turn off UE4SS's developer mods (console, cheats, dump hotkeys).
sed -i -E 's/^([A-Za-z_]+) : 1/\1 : 0/' "$FILES/ue4ss/Mods/mods.txt"

cp bin/xinput1_3.dll "$FILES/"
cp -r HotbarCycle "$FILES/ue4ss/Mods/"
rm -f "$FILES/ue4ss/Mods/HotbarCycle/gameplay.flag" "$FILES/ue4ss/Mods/HotbarCycle/hotbarcycle.log"

cp release/Install.bat release/Uninstall.bat release/README.txt "$STAGE/"
cp -r release/scripts "$STAGE/"

# Windows' bsdtar writes standard zips (Compress-Archive on PowerShell 5.1 uses backslash paths).
(cd dist/stage && /c/Windows/System32/tar.exe -a -c -f "../$NAME.zip" "$NAME")
rm -rf dist/stage
echo "Package ready: dist/$NAME.zip"
