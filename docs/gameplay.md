# FrostBuildings and FrostEconomy

The r4.21 preview has two distinct steps. Lua describes and checks a batch in memory. AUTO applies an enabled numeric preset when the game starts. Running `modify()` in FrostShell alone will leave the current city's prices unchanged.

## Try a five-wood tent

Use the [preview installation guide](install.md) and a disposable city. The preset applies across cities while enabled. Keep valuable saves backed up.

1. Quit Frostpunk and FrostShell. Keep a copy of any existing `Gameplay.json` outside Mods.
2. Download [Gameplay.json](https://raw.githubusercontent.com/djxmaicolx/Frostpunk-macOS/main/examples/Gameplay.json) as a file. Place **only that file** at `FrostFramework/Mods/Gameplay.json`. It already has `tent_test` enabled. A folder named `FrostBuildings-TentTest` would be treated as a native mod and skipped for lack of `mod.json`.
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

Use Python 3.9 or later and a trusted LuaJIT 2.1 shared library matching the architecture of Python. Set `LUAJIT_LIB` to its absolute path. From a checkout containing the [exporter](../sdk/export.py) and the original r4.21 English ZIP, run

```sh
python3 -B sdk/export.py --luajit "$LUAJIT_LIB" \
  --framework downloads/FrostFramework-r4.21-macOS.zip \
  --output Gameplay.json examples/Tent.lua
```

The exporter checks the ZIP digest and uses its content registry and field profile. It prints each change and creates a new file without overwriting an existing one. It runs Lua locally. **Only run code you trust.** The limited Lua environment is a development aid and provides no security boundary.

Review the output, set the intended owner's `"enabled"` to `true` and copy the file as described above. Exported entries start disabled. The downloadable five-wood test is already enabled. Do not copy Lua files, ZIPs or a second preset folder into Mods. MANUAL mode skips gameplay presets.

[Research results](progress.md) · [Back to the project](../README.md)
