# HotbarCycle (Grounded)

Tap **RB** / **LB** on a controller to equip the next / previous slot on the current hotbar page.
**Holding** the button still does what the game normally does: RB charges a throw, LB opens the hot pouch.

## How it works

Grounded reads the controller through `XINPUT1_3.dll`. HotbarCycle ships its own `xinput1_3.dll`,
which the game loads instead of the system one and which forwards every call to it. During gameplay
it holds back RB/LB presses:

- **Tap** (released within `TapMaxMs`, 200 ms by default): the game never sees the press. The DLL
  reports the tap to the Lua mod, which equips the next / previous non-empty slot on the current
  hotbar page, wrapping around. The game's own slot keys are native-only, so the mod works out the
  current slot from the equipped item and calls `UEquipmentComponent::ServerEquipItem`.
- **Hold** (longer than `TapMaxMs`): from that point the game sees a normal press, so throw and the hot
  pouch work as usual and simply start `TapMaxMs` later.

Outside gameplay (inventory and other menus, build mode, or with the Lua mod disabled) the buttons
pass straight through, so menu tabs and build controls are unchanged. The Lua mod creates
`gameplay.flag` in its folder to tell the DLL when you're in gameplay. The DLL reports taps back
through the `HOTBARCYCLE_TAPS` environment variable of the game process.

Steam's overlay detours `XInputGetState` in whichever XInput DLL the game loaded, which would bypass
the filter. So at load the DLL points the game's own import entry at an internal function. That
function calls the (detoured) export, so Steam Input and the overlay keep working, then filters the result.

## Requirements

- Grounded on Steam. The Xbox / Game Pass version isn't supported.
- [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS/releases) v4+ in `Grounded/Maine/Binaries/Win64`. The player
  zip bundles it; for a manual setup, use the Grounded files from `zCustomGameConfigs.zip`.

## Install

**Players:** download `HotbarCycle-<version>.zip`, unzip it, and double-click `Install.bat`. To remove
the mod, double-click `Uninstall.bat`. The zip's `README.txt` explains this in plain language.

The installer:
- finds Grounded through Steam's library list, and opens a folder picker if that fails
- installs the bundled UE4SS (configured for Grounded, with its developer mods turned off), unless
  UE4SS is already there
- copies `xinput1_3.dll` and `ue4ss/Mods/HotbarCycle`, keeping an existing `config.ini`
- records what it installed in `Win64/HotbarCycle-installed.txt`

The uninstaller removes the mod and DLL, and removes UE4SS only if the installer added it and no other
UE4SS mods are present. It waits for the game to close and asks for administrator rights only if the game
folder isn't writable. If another mod already uses `xinput1_3.dll` (older UE4SS versions do), the
installer stops instead of overwriting it.

**From source:** `bash install.sh` builds and copies the DLL and mod. It expects UE4SS to already be installed.

## Configuration

Edit `ue4ss/Mods/HotbarCycle/config.ini`, then restart the game:

| Setting | Default | Meaning |
|---|---|---|
| `NextButton` | `RB` | Button that moves one slot right when tapped |
| `PreviousButton` | `LB` | Button that moves one slot left when tapped |
| `TapMaxMs` | `200` | Longest press that counts as a tap. Holds reach the game after this delay |
| `IgnoreInBuildMode` | `1` | Leave the buttons alone in build mode |
| `Debug` | `0` | `1` writes `hotbarcycle.log` next to `config.ini` |

Buttons: `RB`, `LB`, `A`, `B`, `X`, `Y`, `DPadUp`, `DPadDown`, `DPadLeft`, `DPadRight`, `LS`, `RS`, `Start`, `Back`.

## Building

- `build.sh`: builds `bin/xinput1_3.dll` with the MSVC Build Tools (`xinput/build.bat`).
- `install.sh`: builds, then copies the DLL and mod into the game. It keeps an existing `config.ini`.
  Set `GROUNDED_DIR` if the game isn't in the default Steam library.
- `package.sh`: builds the player zip `dist/HotbarCycle-<version>.zip` (installer scripts from `release/`,
  plus UE4SS downloaded into `dist/cache` with `gh`). The version comes from `VERSION` in `main.lua`.
