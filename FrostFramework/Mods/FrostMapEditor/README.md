# FrostMapEditor 0.4.0 for macOS

FrostMapEditor adds the **Editor de mapas** option to the Frostpunk main menu. Use it to open the six campaign layouts, edit terrain and place objects in the game. Keep the Windows 0.1.0 utility disabled with the current framework.

This installer checks the exact [macOS 0.6 download](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostFramework-0.6-macOS.zip) and its managed files. Install the source-only edition first. The installer verifies the locally built helpers and Bridge permissions. Use the replacement option below if a previous editor is installed.

## Install from Steam

1. Install [FrostFramework 0.6 for macOS](https://github.com/djxmaicolx/Frostpunk/blob/main/docs/install.md#macos--steam-frostpunk-161) on Steam Frostpunk 1.6.1 and select AUTO mode. Install [Frost162 1.0.0, the unofficial update](https://github.com/djxmaicolx/Frostpunk/tree/main/FrostFramework/Updates/Frost162), as the only update in `FrostFramework/updates`.
2. Install Apple Command Line Tools and Python 3.12 or later. Close Frostpunk and FrostShell. Move gameplay mods, `Mods/Gameplay.json` and active `Maps/*.frostmap.json` or `Maps/*.frostdesign.json` files outside the framework for this session. Keep them backed up.
3. [Download the macOS installer ZIP](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostMapEditor-0.4.0-macOS-Installer.zip), extract the whole folder and open `Install FrostMapEditor.command`. Enter the path to the Steam `Frostpunk.app` if it is in a custom library.
4. The installer indexes your original Steam resources, prepares the scenes and textures, and locally compiles and signs the editor. After verification, it puts the mod in `FrostFramework/Mods/FrostMapEditor`. Allow at least 1 GB of free space.
5. Launch Frostpunk through Steam and select **Editor de mapas**. Press **B** for construction, **G** for resources, **F3** to reload the edit controls, or **Esc** to go back. Save your projects under `FrostFramework/Maps` from the editor.

The installer contains source code. Generated game resources stay in the local mod folder. Keep the entire folder together. The editor requires an empty gameplay layer. If you see `EDITOR_GAMEPLAY_CONFLICT`, check for active mods, presets and map designs. Close the game and move the editor out of `Mods` before restoring them.

## Command-line options

From an extracted installer or the repository root, call the same entry point directly.

```sh
python3.12 -B FrostFramework/Mods/FrostMapEditor/install.py --game "/path/to/Steam/Frostpunk.app"
```

Add `--replace` to update an installed editor and keep the previous folder as a disabled backup. Use `--output /path/to/empty/output` to generate and verify the folder without installing it. To remove the mod, close the game and move its folder out of `Mods`. Map documents stay in `Maps`.

The application and installer are independent community tools. Obtain Frostpunk separately. See the [Windows utility](https://github.com/djxmaicolx/Frostpunk/tree/main/FrostFramework/Windows/Utilities/Map) for Steam Windows 1.6.2.
