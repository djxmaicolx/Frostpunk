# FrostMapEditor

With [FrostFramework 0.6](../../../docs/install.md) installed, extract the appropriate ZIP into `FrostFramework/Mods/` and start Frostpunk. The folder inside the ZIP is named `FrostMapEditor` on both platforms.

| Download | Game | Interface |
| --- | --- | --- |
| [0.4.0 for macOS](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostMapEditor-0.4.0-macOS.zip) | Steam 1.6.1, with or without Frost162 1.0.1 | In-game editor |
| [0.1.0 for Windows](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostMapEditor-0.1.0-Windows.zip) | Steam 1.6.2 x64, build 20303936 | Companion panel |

These builds keep their previous version numbers. The [checksums](../../../downloads/SHA256SUMS) start with `9fe549e4` for macOS and `e9332a16` for Windows. The older Mac installer and the Windows package containing `Tool.pyz` are incompatible with this framework revision.

## macOS

Select **Editor de mapas** in the main menu. Choose **Nuevo** to start with a story layout or a blank canvas, or **Abrir mapa** to resume a project. Press **B** for construction, **G** for resources and **Esc** to go back.

The first launch prepares resources from your local Steam installation. Later launches verify and reuse that cache. The mod contains only its manifest, signed native library and recipe. Keep the generated cache out of shared projects.

**Compatibility.** The editor needs the gameplay layer to itself. When What If is active, the framework keeps its selector and skips the editor for that session. The log reports `EDITOR_GAMEPLAY_CONFLICT`. A gameplay preset or active map design can cause the same conflict.

## Windows

Choose **Abrir editor de mapas**. Select a layout, click **Nuevo** and use **G** to place resources or **B** to browse objects. Save with **Ctrl+S** and reopen the project to check your changes. **Exportar ZIP** creates a data mod. Place that ZIP in `FrostFramework/Mods/` and start the matching scenario to try the map. The panel prepares changes for the next launch.

## Verification and source scope

Offline checks covered the Mac recipe on a clean profile and with Frost162 1.0.1, cache reuse, and Windows panel discovery. In-game verification is pending for both downloads.

[Mod.m](Mod.m) and the headers describe the Mac module. The framework uses the [recipe reader](../../Developer/AppEntry/MapDocuments/map_recipe.py) and [resource controller](../../Developer/AppEntry/editor_resources.py) to generate local files. A full native rebuild needs the scene data generated from a compatible Steam installation. The public repackaging check uses the signed library from the release. It verifies the signature, architecture, input hashes and final ZIP without installing anything.

Run these optional developer checks from the repository root on macOS with Apple Command Line Tools, Python 3.12 and Zig 0.14.1. Use a fresh output directory.

```sh
mkdir map-build
unzip downloads/FrostMapEditor-0.4.0-macOS.zip -d map-build
python3.12 -IB FrostFramework/Mods/FrostMapEditor/package_editor.py map-build/FrostMapEditor/mod.dylib map-build/FrostMapEditor-0.4.0-macOS.zip
python3.12 -IB FrostFramework/Windows/Utilities/build.py downloads/FrostFramework-0.6-Windows.zip map-build
```
