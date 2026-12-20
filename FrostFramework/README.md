# FrostFramework r4.35 · Public source

Use this source edition to inspect how a Lua proposal becomes a gameplay preset and how the framework prepares menus for a city. These modules correspond to the [English macOS packages](../downloads/). For installation use the [framework ZIP](../downloads/FrostFramework-r4.35-macOS.zip) and [setup guide](../docs/install.md).

## Run the checks

From the repository root with Python 3.9 or later, run

```sh
python3 -B FrostFramework/check.py
```

This compares the framework sources with the release archive, checks package and mod hashes, validates UI declarations and confirms the five-wood preset and conflict handling. It does not install or launch the game.

Run the [preset tests](../sdk/test_plans.py) with `python3 -B -m unittest discover -s sdk`. They cover conflicts, disabled entries, duplicate keys, incompatible profiles, size limits and safe output.

## Make a balance mod

1. Read the [Lua implementation](Core/Content.lua) and [tent example](../examples/Tent.lua). FrostBuildings and FrostEconomy share the same proposal ledger.
2. Follow the [authoring guide](../docs/gameplay.md) to export your Lua file using the [SDK](../sdk/export.py) and the r4.35 ZIP. With a trusted LuaJIT library in `LUAJIT_LIB`, run the following from the repository root.

```sh
python3 -B sdk/export.py --luajit "$LUAJIT_LIB" \
  --framework downloads/FrostFramework-r4.35-macOS.zip \
  --output Gameplay.json examples/Tent.lua
```

3. Check each value and enable only the intended changes. The [preset loader](Developer/AppEntry/gameplay_resources.py) checks field ownership and base values. Two enabled owners editing the same field trigger a conflict.
4. Follow [installation and removal](../docs/install.md) with the game closed. Use a disposable city.

Already have a JSON preset? [Check it or merge multiple files](../docs/gameplay.md#combine-presets) without LuaJIT. Try the [depot](../examples/Depot.lua) and [Cookhouse](../examples/Kitchen.lua) examples separately to isolate each change.

## Browse the components

| Component | Available files |
| --- | --- |
| Framework | [Startup](loader.lua), [Lua core](Core/), [mod discovery](Developer/AppEntry/mods.py) and [UI composition](Developer/AppEntry/frost_ui.py) |
| Installation | [Local startup files](Tools/frostinstall.py) and [update checks](Tools/update.py) |
| Mod content | [Map and street handling](Developer/AppEntry/frostmaps.py) and [laws, technologies and events](Developer/AppEntry/frosttrees.py) |
| FrostTrainer 1.3.1 | [City HUD declaration](Mods/FrostTrainer/mod.json) and [localization table](Mods/FrostTrainer/locales.json) with English keys |
| FrostTrace 0.9.0 | [Local collector](Mods/FrostTrace/collector.py), [default settings](Mods/FrostTrace/Trace.json) and [privacy guide](../docs/trace.md) |
| FrostMultiplayer 0.16.1 | [Lua lobby](Mods/FrostMultiplayer/Lobby.lua), [menu declaration](Mods/FrostMultiplayer/mod.json) and [experimental test guide](../docs/multiplayer.md) |

This directory contains a subset of the source. Some native integrations, internal console manifests and executable address tables are omitted. The [mod declarations](Mods/) are build inputs. The distributed packages include the compiled libraries, their hashes and the final installation manifests. Install the ZIPs linked from [the project page](../README.md).
