# Install FrostFramework 0.6

Use [the ZIP for your platform](../README.md#source-and-downloads). Back up your saves and start with a disposable city. To verify a download, run `shasum -a 256 <filename>` on macOS or `Get-FileHash <filename>` in PowerShell, then compare the result with [SHA256SUMS](../downloads/SHA256SUMS).

**Public test packages.** The current 0.6 ZIP hashes start with `068a962b` on Mac and `a2fd8702` on Windows. The Mac compatibility number remains 14. The new campaign readers have passed offline checks. The full in-game tests are pending on both systems. [Test scope](research/tools.md#framework-and-platform-scope)

## macOS · Steam Frostpunk 1.6.1

For **FrostMapEditor 0.4.0**, install the current Mac framework first, then [add the map editor](#frostmapeditor-for-macos).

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

[Download FrostEditor 0.40.0 build 99 for Apple silicon](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostEditor-0.40.0-macOS.zip) · [Illustrated guides in English and Spanish](campaigns/)

Use macOS 14 or later, Apple Command Line Tools, Python 3.9 or later and FFmpeg. Allow at least 5 GiB for the local library. The application has a local ad hoc signature and has not been notarized by Apple.

1. Quit FrostEditor and Frostpunk. Back up your editor and projects. Extract the application into a writable folder and keep the existing `FrostEditor Cache` beside it. Store editable projects outside the game's `Mods` folder.
2. Select your Steam copy of `Frostpunk.app` when prompted and let the library finish indexing. ImageMagick is required for custom expansion artwork. Blender is optional for terrain exchange.
3. For the setup in the guides, install [FrostFramework for Mac](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostFramework-0.6-macOS.zip) and [Frost162 1.0.1](#frost162--unofficial-162-update-for-macos). The Windows reader targets Steam 1.6.2. The game, updates and original What If files are separate downloads. Each scenario retains its DLC requirements.
4. Choose **Create → Campaigns → Custom campaign**. Try the branching example with *A New Home*. Reopen your project, validate it and inspect the ZIP before testing in a disposable city. See the [editor guide](../FrostEditor/) for build inputs and limits.

### Frost162 · Unofficial 1.6.2 update for macOS

For the Winterhome introduction fix, download [Frost162 1.0.1 from Nexus Mods](https://www.nexusmods.com/frostpunk/mods/18?tab=files) under **Files → Update files**. Use the current macOS framework. Close the game and FrostShell. Move the previous `v1.6.2` folder outside `updates` first. Extract the update into `FrostFramework/updates` so that `updates/v1.6.2/update.json` exists. Keep only one copy. The update supplies the repair and the framework verifies the result before loading mods. [Update guide and removal steps](../FrostFramework/Updates/Frost162/).

Compatible third-party data updates can load without a signature. A supplied signature must verify. Check the source of each package before installing.

### FrostMapEditor for macOS

1. Close Frostpunk and FrostShell. Back up your maps and projects. Move any previous FrostMapEditor folder out of `Mods`. Use a separate editing profile. The What If selector takes priority over the editor when both are active.
2. Extract [FrostMapEditor 0.4.0 for Mac](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostMapEditor-0.4.0-macOS.zip) into `FrostFramework/Mods/`. Check that `FrostMapEditor/mod.json`, `mod.dylib` and `Recipe.json` are together. The old installer is unnecessary.
3. Launch Frostpunk and choose **Editor de mapas** in the main menu. The first launch prepares resources from your local game. Later launches reuse the cache. Preparation was checked on Steam 1.6.1 both with and without Frost162 1.0.1.
4. To return to a campaign profile, close the game before moving the editor out of `Mods` and restoring your usual mods.

## Windows x64 · Steam Frostpunk 1.6.2

1. Use Steam build 20303936 on a writable NTFS volume. Launch the original game to the main menu and quit. Back up any existing loader and check compatibility before proceeding. Use one loader at a time.
2. Extract [the Windows ZIP](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostFramework-0.6-Windows.zip) so that `FrostFramework`, `dinput8.dll` and `dinput8.ini` sit beside `Frostpunk.exe`.
3. Press **Play** in Steam. The framework includes Python and creates `FrostFramework/Mods` on first launch. Look for **FROST FRAMEWORK · READY** at the menu and `AUTO OK` in `FrostFramework/FrostFramework.log`. If you see an error, quit without saving and check the log.
4. After quitting, look for `EXIT OK`. With `EXIT DEFERRED`, the next launch will retry cleanup. After a forced exit, keep `Active` intact and start through Steam again. If recovery reports a conflict, keep the files and the log. Never manually remove game DAT or IDX files.

**Updating Windows**. Close the game. If migrating from the previous edition, first move the old `FrostFramework/Runtime` and its five launchers (`Actualizar.cmd`, `Comprobar.cmd`, `Iniciar.cmd`, `Preparar.cmd`, `Retirar.cmd` in `FrostFramework`) outside the game. Extract the new ZIP beside the executable, merge folders and replace package files. Preserve `Mods`, `Maps`, `updates`, `Behaviors`, `Active` and logs.

### Windows FrostEditor and utilities

FrostEditor 0.39.0 for Windows is a data editor. The campaign workflow in the [visual guides](campaigns/) is specific to macOS.

Extract FrostEditor outside Steam, open `FrostEditor.exe`, and select the Steam copy of `Frostpunk.exe`. The app uses a local browser and includes its Python runtime. In the editor, save an editable project or export a mod ZIP for use in the game.

**FrostMapEditor 0.1.0 for Windows** opens a companion panel. With the game closed, move any older FrostMapEditor folder out of `Mods`, especially versions containing `Tool.pyz`. Extract the [current Windows ZIP](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostMapEditor-0.1.0-Windows.zip) into `FrostFramework/Mods/`. The current revision contains `FrostMapEditor/tool.py` and `mod.dll` and its ZIP hash starts with `e9332a16`. Start through Steam. The Windows panel supports a different set of tools from the in-game Mac editor.

**FrostTrainer** uses one ZIP for both platforms. Move the older Trainer folder outside `Mods` before extracting the new one. Keep both native libraries in place.

## Add a mod

Close the game and FrostShell first. Compatible mods from any author are discovered at startup. No entry in `Enabled.json` is needed for a normal installation. Explicit preferences and `.disabled` folders still apply. Use only trusted scripts and native libraries. They run with your permissions. For signed source modules, the framework verifies the publisher against its trusted keys. Keep the mod’s bundled files together. See the [native module instructions](../FrostFramework/README.txt).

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
