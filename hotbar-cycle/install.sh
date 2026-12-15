#!/usr/bin/env bash
# Builds the XInput wrapper and installs it plus the Lua mod into Grounded.
# Requires UE4SS in Grounded/Maine/Binaries/Win64. Restart the game afterwards.
set -euo pipefail
cd "$(dirname "$0")"

GAME="${GROUNDED_DIR:-/c/Program Files (x86)/Steam/steamapps/common/Grounded}"
WIN64="$GAME/Maine/Binaries/Win64"
MODS="$WIN64/ue4ss/Mods"
[ -d "$MODS" ] || { echo "UE4SS Mods folder not found: $MODS" >&2; exit 1; }

bash build.sh

DEST="$MODS/HotbarCycle"
mkdir -p "$DEST/Scripts"
cp HotbarCycle/enabled.txt "$DEST/"
cp HotbarCycle/Scripts/main.lua "$DEST/Scripts/"
[ -f "$DEST/config.ini" ] || cp HotbarCycle/config.ini "$DEST/"   # keep the user's settings
rm -f "$DEST/Scripts/config.lua"                                   # pre-2.0 config
# A running game keeps the DLL locked; it can still be renamed out of the way.
rm -f "$WIN64/xinput1_3.dll.old" 2>/dev/null || true
if ! cp bin/xinput1_3.dll "$WIN64/" 2>/dev/null; then
  mv "$WIN64/xinput1_3.dll" "$WIN64/xinput1_3.dll.old"
  cp bin/xinput1_3.dll "$WIN64/"
fi

echo "Installed to $WIN64 (restart Grounded to load changes)"
