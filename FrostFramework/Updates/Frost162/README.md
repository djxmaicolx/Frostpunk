# Frost162 for macOS

[Download Frost162 1.0.1 on Nexus Mods](https://www.nexusmods.com/frostpunk/mods/18?tab=files) under **Files → Update files**. This optional community update brings selected 1.6.2 content to Steam Frostpunk 1.6.1 on Mac and repairs the introduction to *The Fall of Winterhome*. The game executable stays at 1.6.1. Steam on Windows already has 1.6.2.

## Get and install the patch

1. Install the [current FrostFramework 0.6 for macOS](../../../docs/install.md#macos--steam-frostpunk-161). Quit Frostpunk and FrostShell.
2. Back up your saves. Move any previous `v1.6.2` folder outside `FrostFramework/updates` before extracting the new one. Keep a single copy.
3. Check that the file is at `FrostFramework/updates/v1.6.2/update.json`. With Steam running, open the same `Frostpunk.app`. The framework loads the update before mods.

To remove the update, close the game and move `v1.6.2` out of `updates`. Keep the update enabled for saves that use its added content.

## Build from your Steam installations

**The generator here builds 1.0.0.** Use it for [older editor workflows](../../../docs/install.md#frosteditor-on-macos) that check the exact manifest. For the Winterhome fix, use the 1.0.1 download above.

The generator reads the original Steam macOS 1.6.1 and Windows 1.6.2 data. Both inputs must match the supported builds. Use a Python 3.12 environment and an existing empty output folder separate from the game and checkout.

```sh
python3.12 -B FrostFramework/Updates/Frost162/package.py \
  "/path/to/Frostpunk.app/Contents/Resources" \
  "/path/to/Steam/steamapps/common/Frostpunk" \
  "/path/to/output"
```

The output is `Frost162-1.0.0-macOS.zip`. Its `v1.6.2/update.json` has SHA-256 `d94980a97191c3abc355a12d1c3d8853cc980fb347cf8a0ba2cae4873f92e9ab`. The generator verifies the manifest and the file payloads before writing the ZIP.
