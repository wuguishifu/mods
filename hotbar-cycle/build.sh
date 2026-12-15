#!/usr/bin/env bash
# Builds the XInput wrapper (bin/xinput1_3.dll) with the MSVC Build Tools.
set -euo pipefail
cd "$(dirname "$0")"
cmd.exe //c "$(cygpath -w xinput/build.bat)"
echo "Built bin/xinput1_3.dll"
