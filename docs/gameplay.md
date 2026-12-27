# FrostBuildings and FrostEconomy

FrostFramework 0.6 applies gameplay presets in two steps. Lua describes and checks a batch in memory. AUTO applies an enabled numeric preset when the game starts. Running `modify()` in FrostShell alone will leave the current city's prices unchanged.

## Try a five-wood tent

Use the [preview installation guide](install.md) and a disposable city. The preset applies across cities while enabled. Keep valuable saves backed up.

1. Quit Frostpunk and FrostShell. Keep a copy of any existing `Gameplay.json` outside Mods.
2. Download [Gameplay.json](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/examples/Gameplay.json) as a file. Place **only that file** at `FrostFramework/Mods/Gameplay.json`. It already has `tent_test` enabled. A folder named `FrostBuildings-TentTest` would be treated as a native mod and skipped for lack of `mod.json`.
3. Start in AUTO. Choose A New Home on medium difficulty, pause immediately and check People → Tent. Expect **5 wood**. Place one tent beside an existing road without building a street. Leave placement mode. A starting balance of 30 should now be 25.
4. For a cancellation test, stay paused and cancel the unfinished order. Record whether all five wood return. For a demolition test, start separately and let the tent finish before dismantling it. Avoid other wood income or spending. The recorded completed-building test returned four wood, ending at 29.
5. Quit without keeping the test city. Move `Gameplay.json` out of Mods and restart in a fresh equivalent city. Expect **10 wood** and a deduction of ten. Restore your previous preset only after closing the game.

If AUTO rejects a plan, move it out with the game closed and review the local log. Preserve `Runtime/GameplaySession` and `Repository` if recovery is blocked. Removing the preset cannot reverse changes already saved in a city.

## Write a preset

[Minimal Lua example](../examples/Tent.lua)

```lua
local B = FFCore.get("FrostBuildings")
B.apply("tent_test", {B.modify("Tent", {construction={wood=5}})})
```

Both modules share one list of changes. `modify` checks a proposal, `apply` replaces that owner's batch, `preview` shows the projected values, `changes` lists edits and `remove` withdraws a batch. Use separate owner IDs. Two enabled owners targeting the same field cause a conflict. The framework checks the profile fingerprint, numeric range, type and original values. It cannot infer whether a combination makes a fair or playable economy.

[WinterBalance.lua](../examples/WinterBalance.lua) also halves the tent's base time from 1.5 to 0.75 hours, doubles five depot capacities, raises sawmill gathering from 8 to 10, changes a cookhouse recipe from 2 inputs and 4 outputs to 3 and 7, and changes a scenario recipe's steel output from 4 to 6. These eleven fields are an offline example. Test each effect independently. Both examples set the same wood cost, so export them separately.

## Export from trusted source

Use Python 3.9 or later and a trusted LuaJIT 2.1 shared library matching the architecture of Python. Set `LUAJIT_LIB` to its absolute path. From a checkout containing the [exporter](../sdk/export.py) and the original 0.6 macOS ZIP, run

```sh
python3 -B sdk/export.py --luajit "$LUAJIT_LIB" \
  --framework downloads/FrostFramework-0.6-macOS.zip \
  --output Gameplay.json examples/Tent.lua
```

The exporter checks the ZIP digest and uses its content registry and field profile. It prints each change and creates a new file without overwriting an existing one. It runs Lua locally. **Only run code you trust.** The limited Lua environment is a development aid and provides no security boundary.

Review the output, set the intended owner's `"enabled"` to `true` and copy the file as described above. Exported entries start disabled. The downloadable five-wood test is already enabled. For this standalone preset, copy only the JSON file. The [bundle examples](../examples/) use a separate ZIP workflow. MANUAL mode skips gameplay presets.

## Combine presets

If you already have JSON files, you can check them together with Python 3.9+ from the repository root. The command reads the field profile from the verified English ZIP. It runs without LuaJIT, game files or a framework installation.

```sh
fw=downloads/FrostFramework-0.6-macOS.zip
python3 -B sdk/export.py --framework "$fw" --plans examples/Gameplay.json
```

The last two numbers on each line are the base value and proposed value. For the tent, expect `10 5`. Without `--output` the command only checks and prints changes.

To try a merge, set `LUAJIT_LIB` as described above and run these commands from the same directory. The first two commands create separate presets. Skip them if you already have those files.

```sh
fw=downloads/FrostFramework-0.6-macOS.zip
python3 -B sdk/export.py --framework "$fw" --luajit "$LUAJIT_LIB" --output Depot.json examples/Depot.lua
python3 -B sdk/export.py --framework "$fw" --luajit "$LUAJIT_LIB" --output Kitchen.json examples/Kitchen.lua
python3 -B sdk/export.py --framework "$fw" --plans examples/Gameplay.json Depot.json Kitchen.json --output Combined.json
python3 -B sdk/export.py --framework "$fw" --plans Combined.json
```

You should see one change per owner. The [depot](../examples/Depot.lua) doubles wood capacity from 300 to 600. The [Cookhouse](../examples/Kitchen.lua) makes 7 rations instead of 4 from the same 2 raw food. The standalone exports were checked offline. In a separate Winterhome campaign profile, a standard depot added 600 wood capacity, and recorded food histories gave six rations per two raw food. The seven-ration example has its own offline evidence. The tent price was confirmed in play with r4.21. The 0.6 macOS preset passed offline checks for installation, recovery and removal. [Recorded gameplay tests](research/play-tests.md)

The checker tests **all entries together**, including disabled ones. It rejects duplicate owners, incompatible profiles and overlapping fields even when the proposed values agree. For example, combining Tent with WinterBalance will fail because both set the tent price. Choose one or edit the source and export again. Use up to 64 mod IDs and keep the JSON within 128 KiB.

The merge leaves your inputs intact and refuses to overwrite an existing output. **Every merged entry starts disabled**, including the downloaded tent test. Review the values, enable just the entries you want and follow the [installation steps](#try-a-five-wood-tent) using your merged file renamed to `Gameplay.json`. To stop applying the changes, quit and move that file outside Mods before relaunching.

[Research results](progress.md) · [Back to the project](../README.md)
