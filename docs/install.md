# Install FrostFramework 0.6 b12

Use [the ZIP for your platform](../README.md#source-and-downloads). Back up your saves and start with a disposable city. To verify a download, run `shasum -a 256 <filename>` on macOS or `Get-FileHash <filename>` in PowerShell, then compare the result with [SHA256SUMS](../downloads/SHA256SUMS).

## macOS · Steam Frostpunk 1.6.1

1. Use an APFS game volume, Apple Command Line Tools with Clang and system Python 3.9 or later. Apple silicon also needs Rosetta for the x86_64 game.
2. Launch the unmodified game once, reach the main menu and quit. Extract the framework ZIP beside `Frostpunk.app` and open `FrostFramework/Install.command`.
3. Keep Steam running and open Frostpunk normally. Look for **FROST FRAMEWORK · READY**. Type `:help` in FrostShell for commands.
4. To update a compatible installation, quit Frostpunk and FrostShell first. Run `Update.command` from the newly extracted ZIP. For earlier public builds, use their `Uninstall.command` and wait for restoration before installing b12.

The installer reads startup resources from the local Steam installation and preserves the original application in its transaction directory. It generates a supplementary startup archive and configures the game's external repository. [How the macOS entry point works](research/engine.md#how-the-macos-entry-point-works)

### Frost162 · Unofficial 1.6.2 update for macOS

For the optional community update, download **Frostpunk V1.6.2 macOS** 1.0.0 from **Update files** on [Nexus Mods](https://www.nexusmods.com/frostpunk/mods/18?tab=files). With the game and FrostShell closed, extract the `v1.6.2` folder into `FrostFramework/updates`. See the [Frost162 guide](../FrostFramework/Updates/Frost162/) for the generator, version check and removal steps.

### FrostMapEditor for macOS

After installing Frost162, use the [map editor installer](../FrostFramework/Mods/FrostMapEditor/). It builds the native module and generates scene and texture resources from your local Steam game. Open **Editor de mapas** from the main menu after installation.

## Windows x64 · Steam Frostpunk 1.6.2

1. Use Steam build 20303936 on NTFS. Launch the original game to the main menu and quit.
2. Extract the ZIP. Place `FrostFramework`, `dinput8.dll` and `dinput8.ini` beside `Frostpunk.exe`. Check the package’s `FrostFramework\LEEME.txt` before replacing a loader you already use.
3. Run `FrostFramework\Comprobar.cmd` to validate the installation. Keep Steam running for the normal launch.
4. For an existing installation, close the game. Drag the new ZIP onto `Actualizar.cmd` from the extracted update package rather than overlaying folders.

### Windows FrostEditor and utilities

Extract FrostEditor outside Steam, open `FrostEditor.exe`, and select the Steam copy of `Frostpunk.exe`. The app uses a local browser and includes its Python runtime. In the editor, save an editable project or export a mod ZIP for use in the game.

For FrostMapEditor and FrostTrainer, extract each mod folder into `FrostFramework\Mods` and run its `Activar.cmd` with the game closed. Use `Abrir.cmd` for its browser UI. Export changes, close the game, place the generated data ZIP in `Mods`, and run `Comprobar.cmd` before launching again. Use `Desactivar.cmd` to disable a native Windows panel.

## Add a mod

Close the game and FrostShell first. b12 accepts a supported single-mod data ZIP directly in `FrostFramework/Mods`. Put extracted native mods in their own directory, with `mod.json` alongside `mod.dylib` on macOS or `mod.dll` on Windows. Extract multi-mod bundles and retain one copy of each mod ID. A compatible data ZIP can be copied to both systems without repackaging. The [platform tests](research/tools.md#framework-and-platform-scope) describe the configurations checked.

- [Tent preset](gameplay.md). Check that People → Tent costs five wood.
- [FrostTrainer for macOS](../FrostFramework/Mods/FrostTrainer/). Use the hammer below Settings. Set research and gathering back to ×1 before saving if you want their normal rates.
- [FrostMultiplayer](multiplayer.md). Check the lobby in an isolated test with the framework version indicated there.

## Recovery and removal

Move an unwanted mod or preset out of `Mods` with the game closed. For complete removal on macOS, run `Uninstall.command` and wait for restoration before verifying files through Steam. On Windows use `Retirar.cmd` and follow the package guide to remove the loader. Retain the framework directory and backups if restoration reports an error.

[Back to the project](../README.md)
