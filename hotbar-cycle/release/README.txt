HotbarCycle for Grounded
========================

Switch hotbar slots with the controller bumpers:

  * Tap RB  -> next hotbar slot
  * Tap LB  -> previous hotbar slot
  * Hold RB -> throw (same as before)
  * Hold LB -> open the hot pouch (same as before)

Only the Steam version of Grounded is supported.


INSTALL
-------
1. Unzip this folder anywhere (for example your Desktop).
2. Double-click "Install.bat".
   - If Windows shows "Windows protected your PC", click "More info" and then "Run anyway".
   - If it asks for administrator permission, click "Yes".
3. When it says "Done!", start Grounded from Steam like normal.


UNINSTALL (or if something goes wrong)
---------------------------------------
1. Close Grounded.
2. Double-click "Uninstall.bat".

This puts the game back exactly how it was. If the game ever won't start after an
update, run Uninstall.bat, then Install.bat again.


SETTINGS (optional)
-------------------
The installer prints where the settings file is. It is usually:
  C:\Program Files (x86)\Steam\steamapps\common\Grounded\Maine\Binaries\Win64\ue4ss\Mods\HotbarCycle\config.ini

Open it with Notepad to change which buttons are used or how long a "tap" is, then
restart the game. Running Install.bat again keeps your settings.


WHAT IT INSTALLS
----------------
Into Grounded\Maine\Binaries\Win64:
  * UE4SS, a common mod loader (dwmapi.dll and the ue4ss folder), unless you already have it
  * xinput1_3.dll, which tells taps and holds apart
  * ue4ss\Mods\HotbarCycle, the mod itself
  * HotbarCycle-installed.txt, which Uninstall.bat uses to know what to remove

UE4SS is made by the UE4SS team and is MIT licensed: https://github.com/UE4SS-RE/RE-UE4SS
