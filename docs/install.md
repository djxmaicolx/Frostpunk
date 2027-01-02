# Install FrostFramework 0.6

Use [the ZIP for your platform](../README.md#source-and-downloads). Back up your saves and start with a disposable city. To verify a download, run `shasum -a 256 <filename>` on macOS or `Get-FileHash <filename>` in PowerShell, then compare the result with [SHA256SUMS](../downloads/SHA256SUMS).

## macOS · Steam Frostpunk 1.6.1

Installing **FrostMapEditor 0.4.0**? Follow its [Mac installation steps](#frostmapeditor-for-macos) before choosing a framework ZIP.

Use an APFS game volume, Apple Command Line Tools with Clang and Python 3.9 or later. Apple silicon also needs Rosetta for the x86_64 game. If the tools are missing, run `xcode-select --install` and wait for installation to finish.

1. Launch the unmodified game once, reach the main menu and quit.
2. Extract the [macOS ZIP](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostFramework-0.6-macOS.zip) and place `FrostFramework` beside `Frostpunk.app`. For an existing installation, use the [update instructions](#update-an-existing-mac-installation) first.
3. In Terminal, type `cd` followed by a space. Drag the folder containing `Frostpunk.app` from Finder into Terminal and press Return. Run the following command without sudo.

```sh
python3 -I -B FrostFramework/Tools/setup.py install
```

Wait for confirmation. With Steam running, open the same `Frostpunk.app`. Look for **FROST FRAMEWORK · READY** at the main menu. Type `:help` in FrostShell for commands.

The installer builds and signs two helpers, compiles the Lua 5.4.8 behavior library and enables three Bridge commands. It keeps the original app in its transaction directory and prepares startup resources from your Steam installation. If registration is pending, keep the backup, correct the reported problem and repeat the install command. [How the macOS entry point works](research/engine.md#how-the-macos-entry-point-works)

### Update an existing Mac installation

Close Frostpunk and FrostShell. Back up your saves, mods, maps and updates. Leave the installed framework and its original app backup in place. Extract the new ZIP into an empty folder outside Steam. Never merge Mac framework folders.

**Coming from an older ZIP with `Install.command`?** Its package fingerprint starts with `53c73640` (SHA-256 of `FrostFramework/Tools/Package.json`). The new updater does not accept that revision even though both versions say 0.6. Follow [Mac removal](#recovery-and-removal) using the installed copy. Once restoration succeeds, move the entire old framework folder to a safe location outside Steam. Follow the fresh install steps above. Restore compatible user content selectively. Keep the new `Runtime`, `Repository` and managed files intact.

**For supported installations**, open Terminal in the separate folder containing the newly extracted `FrostFramework` directory and run the following command.

```sh
python3 -I -B FrostFramework/Tools/setup.py update
```

Wait for **Updated and verified** or **Already up to date**. If interrupted, retain both folders and rerun the same command. If the updater reports modified files or a missing backup, stop and check the log before making changes. Once complete, check the readiness indicator and your mod list before loading a city.

### FrostEditor on macOS

**The Mac download is 0.40.0 build 72.** The [campaign guides](campaigns/) preview build 99. The current ZIP does not include that build or the What If campaign. Use the requirements below for build 72.

Some validation and export tools in build 72 use the [earlier 0.6 package](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/0762fc3328242c9577a3b45aec22f54b97c7bb1e/downloads/FrostFramework-0.6-macOS.zip) (SHA-256 `8f2a6f3a84aa49ffa95e5cd25878be3d0032c06a6e48bdd1f6ca5d82813cbfd3`) for macOS. The editor can read the base game without Frost162. If the update is installed, this editor expects [Frost162 1.0.0](../FrostFramework/Updates/Frost162/#build-from-your-steam-installations) and rejects the 1.0.1 manifest.

The FrostMapEditor 0.4.0 installer requires **both** the earlier framework and Frost162 1.0.0. Keep this setup separate from the current framework and Frost162 1.0.1 used for playing.

Use an Apple silicon Mac with macOS 14 or later, Apple Command Line Tools, Python 3.9 or later and FFmpeg. Allow at least 5 GiB for local data. Extract the [Apple silicon application](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostEditor-0.40.0-macOS.zip) separately from the framework. Give the editor access to your local Steam installation to build the library. Keep editable projects and backups outside `Mods`. Only the exported mod goes into the game. Follow the [editor guide](../FrostEditor/) for prerequisites and build inputs.

### Frost162 · Unofficial 1.6.2 update for macOS

For the Winterhome introduction fix, download [Frost162 1.0.1 from Nexus Mods](https://www.nexusmods.com/frostpunk/mods/18?tab=files) under **Files → Update files**. Use the current macOS framework. Close the game and FrostShell. Move the previous `v1.6.2` folder outside `updates` first. Extract the update into `FrostFramework/updates` so that `updates/v1.6.2/update.json` exists. Keep only one copy. The update supplies the repair and the framework verifies the result before loading mods. [Update guide and removal steps](../FrostFramework/Updates/Frost162/).

Compatible third-party data updates can load without a signature. A supplied signature must verify. Check the source of each package before installing.

### FrostMapEditor for macOS

**Use the earlier Mac framework linked below.** The framework link in the bundled README now points to a newer 0.6 package that the 0.4.0 installer rejects.

1. On Steam Frostpunk 1.6.1, install [FrostFramework 0.6 from revision 0762fc3](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/0762fc3328242c9577a3b45aec22f54b97c7bb1e/downloads/FrostFramework-0.6-macOS.zip) in AUTO mode with [Frost162 1.0.0](../FrostFramework/Updates/Frost162/#build-from-your-steam-installations) as the only update. Keep this setup separate from your game with Frost162 1.0.1.
2. Install Apple Command Line Tools and Python 3.12 or later. Close Frostpunk and FrostShell. Back up and move gameplay mods, `Mods/Gameplay.json` and active `Maps/*.frostmap.json` or `Maps/*.frostdesign.json` files outside the framework. An active design or preset can cause `EDITOR_GAMEPLAY_CONFLICT` even if it targets another map.
3. Extract the [0.4.0 installer](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostMapEditor-0.4.0-macOS-Installer.zip) and open `Install FrostMapEditor.command`. Allow at least 1 GB of free space for the native module, scenes and textures generated from your Steam copy.
4. Launch the game and select **Editor de mapas** from the main menu. Before restoring your mods and maps, close the game and move FrostMapEditor out of `Mods`.

## Windows x64 · Steam Frostpunk 1.6.2

1. Use Steam build 20303936 on a writable NTFS volume. Launch the original game to the main menu and quit. Back up any existing loader and check compatibility before proceeding. Use one loader at a time.
2. Extract [the Windows ZIP](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostFramework-0.6-Windows.zip) so that `FrostFramework`, `dinput8.dll` and `dinput8.ini` sit beside `Frostpunk.exe`.
3. Press **Play** in Steam. The framework includes Python and creates `FrostFramework/Mods` on first launch. Look for **FROST FRAMEWORK · READY** at the menu and `AUTO OK` in `FrostFramework/FrostFramework.log`. If you see an error, quit without saving and check the log.
4. After quitting, look for `EXIT OK`. With `EXIT DEFERRED`, the next launch will retry cleanup. After a forced exit, keep `Active` intact and start through Steam again. If recovery reports a conflict, keep the files and the log. Never manually remove game DAT or IDX files.

**Updating Windows**. Close the game. If migrating from the previous edition, first move the old `FrostFramework/Runtime` and its five launchers (`Actualizar.cmd`, `Comprobar.cmd`, `Iniciar.cmd`, `Preparar.cmd`, `Retirar.cmd` in `FrostFramework`) outside the game. Extract the new ZIP beside the executable, merge folders and replace package files. Preserve `Mods`, `Maps`, `updates`, `Behaviors`, `Active` and logs.

### Windows FrostEditor and utilities

FrostEditor 0.39.0 for Windows is a data editor. The campaign workflow in the [visual guides](campaigns/) is specific to macOS.

Extract FrostEditor outside Steam, open `FrostEditor.exe`, and select the Steam copy of `Frostpunk.exe`. The app uses a local browser and includes its Python runtime. In the editor, save an editable project or export a mod ZIP for use in the game.

Leave the legacy Windows FrostMapEditor 0.1.0 disabled. Remove any older Trainer folder before installing the universal version.

## Add a mod

Close the game and FrostShell first. Compatible mods from any author are discovered at startup. No entry in `Enabled.json` is needed for a normal installation. Explicit preferences and `.disabled` folders still apply. Use only trusted scripts and native libraries. They run with your permissions. Signed early native source modules on macOS also require a trusted public key. See the [native module instructions](../FrostFramework/README.txt).

FrostFramework 0.6 accepts a supported single-mod data ZIP directly in `FrostFramework/Mods`. Put extracted native mods in their own directory, with `mod.json` alongside `mod.dylib` on macOS or `mod.dll` on Windows. Extract multi-mod bundles and retain one copy of each mod ID. Only use data ZIPs on both systems when both readers support their contents. Keep editor-only profiles and development exports out of the game. The [platform tests](research/tools.md#framework-and-platform-scope) describe the configurations checked.

- [Tent preset](gameplay.md). Check that People → Tent costs five wood.
- [FrostTrainer 1.4.0 for both platforms](../FrostFramework/Mods/FrostTrainer/). Extract the entire folder, keeping both libraries together. Use the hammer below Settings in a city. Set research and gathering back to ×1 before saving if you want their normal rates.
- [FrostMultiplayer](multiplayer.md). Check the lobby in an isolated test with the framework version indicated there.

## Recovery and removal

If `MOD_CONFLICT` reports two mods, close the game and move one of them out of `Mods`. Recheck with a fresh city. Removing a mod can leave saved changes behind. Retain the original mod for cities that depend on it.

**macOS**. Close Frostpunk and FrostShell. Open Terminal in the game folder containing the installed framework and run the following command.

```sh
python3 -I -B FrostFramework/Tools/setup.py remove
```

Wait for restoration to finish before moving the folder, updating the game or verifying files through Steam. If removal fails, keep the entire framework and its backups. Check `FrostFramework/Logs/FrostFramework.log`.

**Windows**. With the game closed, check for `FrostFramework/Active`. If present, create an empty `FrostFramework/Retirar.txt`, press **Play** in Steam, wait for `REMOVE OK` in the log and close without saving. If `Active` remains, keep the installation and investigate the log. Once `Active` is gone, back up your data, move `FrostFramework`, `dinput8.dll` and `dinput8.ini` out of the game directory and restore any previous files you backed up.

[Back to the project](../README.md)
