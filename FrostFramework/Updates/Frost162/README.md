# Frost162 1.0.0 · Unofficial macOS update

Frost162 is an independent community update for Steam Frostpunk 1.6.1 on macOS. It adapts selected 1.6.2 content and fixes for use with FrostFramework. The game still uses the macOS 1.6.1 executable. Windows Steam players use their existing 1.6.2 game.

## Get and install the patch

1. Open [FrostFramework and FrostEditor on Nexus Mods](https://www.nexusmods.com/frostpunk/mods/18?tab=files). Under **Update files**, select **Frostpunk V1.6.2 macOS**, version **1.0.0**.
2. Install [FrostFramework 0.6 b12 for macOS](../../../docs/install.md#macos--steam-frostpunk-161) and use AUTO mode. Quit Frostpunk and FrostShell before adding the update.
3. Extract the ZIP and place the complete `v1.6.2` folder under `FrostFramework/updates`. Check that `FrostFramework/updates/v1.6.2/update.json` exists. Keep a single update with ID `frost162`.
4. Start Frostpunk through Steam. Select the version label in the lower-left corner to read the update notes.

To remove the update, close the game and move the `v1.6.2` folder out of `updates`. Keep the update enabled for saves that use its added content.

## Build from your Steam installations

The generator reads the original Steam macOS 1.6.1 and Windows 1.6.2 data. Both inputs must match the supported builds. Use a Python 3.12 environment and an existing empty output folder separate from the game and checkout.

```sh
python3.12 -B FrostFramework/Updates/Frost162/package.py \
  "/path/to/Frostpunk.app/Contents/Resources" \
  "/path/to/Steam/steamapps/common/Frostpunk" \
  "/path/to/output"
```

The output is `Frost162-1.0.0-macOS.zip`. Its `v1.6.2/update.json` has SHA-256 `d94980a97191c3abc355a12d1c3d8853cc980fb347cf8a0ba2cae4873f92e9ab`. The generator verifies the manifest and the file payloads before writing the ZIP. GitHub hosts the generator and schema, and Nexus hosts the ready-to-install package.
