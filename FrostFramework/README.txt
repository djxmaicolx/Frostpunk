FrostFramework r4.3 for Frostpunk 1.6.1 on Steam for macOS

INSTALL
1. Open the original game once, reach the main menu, then quit.
2. Place the FrostFramework folder next to Frostpunk.app on an APFS volume.
3. Double-click Install.command inside FrostFramework. Wait for confirmation.
4. Open Frostpunk.app with Steam running. Terminal starts automatically.
   At the main menu, look for FROST FRAMEWORK · READY.

The installer needs Apple Command Line Tools with Python 3.9 or later and
Clang. Apple silicon also requires Rosetta. The app is signed locally and
has not been notarized. macOS may ask for permission.

MODS
Quit the game. Extract a trusted mod into FrostFramework/Mods. For example,
FrostFramework/Mods/FrostTrainer/mod.json should sit next to mod.dylib.
Compatible mods load on the next launch. Move a mod folder out to disable it.
Native mods run inside the game and can change saved games. Use a test city.

TERMINAL AND LOGS
Use :help in FrostShell to list commands. Type :quit to leave the shell
while the game continues. The framework uses English. Mods choose their
own language. The game language stays unchanged.

Logs/FrostFramework.log records launches, connection status, Lua messages,
mods, scene changes, warnings and exits. It retains recent history. For
detailed diagnostics, create an empty Logs/Diagnostics.flag before startup.
Remove the flag to return to the single log. Check logs for private data
before sharing them.

UNINSTALL
Quit the game and double-click Uninstall.command. Wait for confirmation
before moving or deleting FrostFramework. Do this before updating or
verifying game files with Steam.

The installer keeps the original Frostpunk.app in Runtime/Developer/AppEntry/
Transactions and prepares a locally signed copy. It links Repository to the
11 bit settings and places steam_appid.txt next to the game. Keep the entire
folder in place until removal succeeds. If removal fails, keep it for recovery.
