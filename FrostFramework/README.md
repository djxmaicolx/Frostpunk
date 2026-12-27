# FrostFramework 0.6

[Download for macOS](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostFramework-0.6-macOS.zip) · [Download for Windows x64](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostFramework-0.6-b12-Windows.zip) · [Installation and recovery](../docs/install.md) · [SHA-256 checksums](../downloads/SHA256SUMS)

FrostFramework loads mods at startup. The macOS package targets Steam Frostpunk 1.6.1. Its release stays at **0.6** and its compatibility field stays at **build 14**. Use the ZIP checksum to identify the exact revision. Windows x64 remains at **0.6 b12** for Steam 1.6.2, build 20303936.

## Update an existing Mac installation

1. Close Frostpunk and FrostShell. Keep the existing installation and original backup in place.
2. Extract the new ZIP outside Steam. Run `Update.command` in the extracted folder. The updater validates the installed files and preserves mods, game updates and the original backup.
3. Wait for **Updated and verified** or **Already up to date**. If the update stops midway, keep both folders and run the same command again. If it reports a local modification or an unsupported package, stop and check the [recovery instructions](../docs/install.md#recovery-and-removal).

The upgrade from the previous public macOS b12 package passed an isolated installation test, including rollback, resumption and a second run. For a first installation, follow the [installation guide](../docs/install.md). The installer generates startup files from the local Steam copy.

## How mods share a session on macOS

[AppEntry](Developer/AppEntry/) discovers active mods and validates the files and dependencies in their manifests. [SessionComposer](Developer/AppEntry/session_composer.py) combines compatible changes in memory. [The resource writer](Developer/AppEntry/gameplay_resources.py) produces one managed `_001.dat` and `_001.idx` pair for each affected resource family.

| Task | Implementation | What to check |
| --- | --- | --- |
| Modify configuration data | [FrostConfig/1](Developer/AppEntry/frostconfig.py) | The selected game profile and resource hashes must match. Edits to distinct fields can coexist where a supported reader can merge them. |
| Add a campaign | [FrostCampaign/1](Developer/AppEntry/frostcampaign.py) and the [scenario selector](Developer/AppEntry/Native/ScenarioGroupSelector.h) | Enable the [unofficial Frost162 update](Updates/Frost162/) 1.0.0. The selector loads early so scenario groups can appear when the menu opens. |
| Change a menu or HUD | [FrostMenu](Developer/AppEntry/frostmenu.py) and [FrostUI](Developer/AppEntry/frost_ui.py) | FrostMenu/2 tracks individual button changes. Test the final layout with all intended mods active. |
| Change buildings or maps | [Buildings](Developer/AppEntry/frostbuilding.py), [maps](Developer/AppEntry/frostmaps.py) and [terrain](Developer/AppEntry/frostterrain.py) | Check resource limits and start with a disposable city. Saved changes can persist after removal. |

If startup reports `MOD_CONFLICT <domain> <key> <first owner> <second owner>`, the two named mods claim the same target. Close the game, move one mod out of `Mods` and retry. A size-limit error calls for a smaller set of resources. Keep the framework's managed files intact.

On macOS with Frost162, a play test confirmed scenario group switching, a day-one reload, the city HUD and clean exit. Isolated tests cover resource composition, conflict handling and recovery. Interactive testing of combined world and FrostMenu/2 changes remains open. These results apply to the tested Mac profile.

## Source and build inputs

- [Bootstrap](Bootstrap/), [loader](loader.lua) and the [Lua core](Core/) provide the runtime interfaces. The [SDK](../sdk/) and [examples](../examples/) show how to author a gameplay preset.
- [Mods](Mods/) contains the Mac utilities and experimental multiplayer code. Install the individual packages from the [download table](../README.md#source-and-downloads).
- The public Mac sources correspond to the runtime in the ZIP. A complete native rebuild requires additional local build inputs and original game files. The ZIP supplies the compatibility profiles, helpers and manifests.
- The [Windows host](Windows/) and its [utilities](Windows/Utilities/) use a separate build pipeline. The [Windows builder](Windows/build.py) requires its matching b12 Mac input from the repository history, the pinned Python and Ultimate ASI Loader packages, Zig and the [Lua behavior source](../sdk/Behaviors/). Its input check rejects the current Mac package.

## Verify the published files

Run these commands from the repository root. They check the downloads and a gameplay preset without starting Frostpunk.

```sh
python3 -B FrostFramework/check.py
(cd downloads && shasum -a 256 -c SHA256SUMS)
python3 -B sdk/export.py --framework downloads/FrostFramework-0.6-macOS.zip --plans examples/Gameplay.json
```

See the [third-party notices](Notices.txt), [Lua license](Developer/AppEntry/Native/LICENSE-Lua.txt), [font license](Developer/AppEntry/Native/JosefinSans-OFL.txt) and [Windows loader license](Windows/LICENSE-UAL.txt).
