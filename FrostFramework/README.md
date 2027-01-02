# FrostFramework 0.6

[Download for macOS](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostFramework-0.6-macOS.zip) · [Download for Windows x64](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostFramework-0.6-Windows.zip) · [Installation and recovery](../docs/install.md) · [SHA-256 checksums](../downloads/SHA256SUMS)

FrostFramework loads mods at startup. The macOS package targets Steam Frostpunk 1.6.1. Its release stays at **0.6** and its compatibility field stays at **build 14**. Use the ZIP checksum to identify the exact revision. Windows x64 targets Steam 1.6.2, build 20303936. Both hosts load compatible mods automatically unless disabled.

## Campaign reader update

Use the [Mac ZIP](../downloads/FrostFramework-0.6-macOS.zip) with SHA-256 prefix `068a962b` or the [Windows ZIP](../downloads/FrostFramework-0.6-Windows.zip) with prefix `a2fd8702`. These test packages match the [build 99 campaign guide](../docs/campaigns/). Both readers accepted exports from all six starting scenarios offline, including The Fall of Winterhome. See the [platform test record](../docs/research/tools.md#framework-and-platform-scope) for the scope of in-game results.

## Update an existing Mac installation

The [installation guide](../docs/install.md#update-an-existing-mac-installation) covers migration from older installers and updates from supported versions. Keep the two folders separate. The Mac installer compiles and signs its helpers locally. Windows uses an embedded Python runtime and starts through Steam.

## How mods share a session on macOS

[AppEntry](Developer/AppEntry/) discovers active mods and validates the files and dependencies in their manifests. [SessionComposer](Developer/AppEntry/session_composer.py) combines compatible changes in memory. [The resource writer](Developer/AppEntry/gameplay_resources.py) produces one managed `_001.dat` and `_001.idx` pair for each affected resource family.

| Task | Implementation | What to check |
| --- | --- | --- |
| Modify configuration data | [FrostConfig/1](Developer/AppEntry/frostconfig.py) | The selected game profile and resource hashes must match. Edits to distinct fields can coexist where a supported reader can merge them. |
| Add a campaign | [FrostCampaign/1](Developer/AppEntry/frostcampaign.py) and the [scenario selector](Developer/AppEntry/Native/ScenarioGroupSelector.h) | Use a compatible Frost162 data package for the selected campaign. The selector loads early so scenario groups can appear when the menu opens. |
| Change a menu or HUD | [FrostMenu](Developer/AppEntry/frostmenu.py) and [FrostUI](Developer/AppEntry/frost_ui.py) | FrostMenu/2 tracks individual button changes. Test the final layout with all intended mods active. |
| Change buildings or maps | [Buildings](Developer/AppEntry/frostbuilding.py), [maps](Developer/AppEntry/frostmaps.py) and [terrain](Developer/AppEntry/frostterrain.py) | Check resource limits and start with a disposable city. Saved changes can persist after removal. |

If startup reports `MOD_CONFLICT <domain> <key> <first owner> <second owner>`, the two named mods claim the same target. Close the game, move one mod out of `Mods` and retry. A size-limit error calls for a smaller set of resources. Keep the framework's managed files intact.

On an earlier macOS revision with Frost162, a play test confirmed scenario group switching, a day-one reload, the city HUD and clean exit. Isolated tests cover resource composition, conflict handling and recovery. Interactive testing of combined world and FrostMenu/2 changes remains open. These results apply to the tested Mac profile.

## Source and build inputs

- [Bootstrap](Bootstrap/), [loader](loader.lua) and the [Lua core](Core/) provide the runtime interfaces. The [SDK](../sdk/) and [examples](../examples/) show how to author a gameplay preset.
- [Mods](Mods/) contains the Mac utilities and experimental multiplayer code. Install the individual packages from the [download table](../README.md#source-and-downloads).
- The Mac download supplies generated compatibility profiles, manifests and native sources. Installation builds the helpers and static Lua library locally. Recreating the complete distribution also requires the original game and additional local inputs.
- The [Windows builder](Windows/build.py) uses the [Mac ZIP from this checkout](../downloads/FrostFramework-0.6-macOS.zip) and the [Lua behavior source](../sdk/Behaviors/). The Windows manifest records that input as `core_source`. Players only need the download for their own system.

### Rebuild the Windows ZIP

Use a full Git checkout, Python 3.12 and Zig 0.14.1 on macOS. Place the official CPython 3.13.12 x64 embeddable ZIP, CPython 3.13.12 source tarball and Ultimate ASI Loader v10.1.4 x64 NoPDB ZIP in a separate input directory. The builder checks their digests. From the repository root, set `INPUT` to that directory and run the following commands with a fresh output directory.

```sh
mkdir build-windows
python3.12 -IB FrostFramework/Windows/build.py downloads/FrostFramework-0.6-macOS.zip \
  "$INPUT/python-3.13.12-embed-amd64.zip" "$INPUT/Ultimate-ASI-Loader-NoPDB_x64.zip" \
  "$INPUT/Python-3.13.12.tar.xz" build-windows
cmp build-windows/FrostFramework-0.6-Windows.zip downloads/FrostFramework-0.6-Windows.zip
```

The builder copies the common core from the checked Mac package. All 92 shared files match byte for byte. The VM uses the same 57 source inputs. You can also build the Windows map companion in a separate output directory.

```sh
mkdir build-map
python3.12 -IB FrostFramework/Windows/Utilities/build.py downloads/FrostFramework-0.6-Windows.zip build-map
cmp build-map/FrostMapEditor-0.1.0-Windows.zip downloads/FrostMapEditor-0.1.0-Windows.zip
```

## Verify the published files

Run these commands from the repository root. They check the downloads and a gameplay preset without starting Frostpunk.

```sh
python3 -B FrostFramework/check.py
(cd downloads && shasum -a 256 -c SHA256SUMS)
python3 -B sdk/export.py --framework downloads/FrostFramework-0.6-macOS.zip --plans examples/Gameplay.json
```

See the [third-party notices](Notices.txt), [Lua license](Developer/AppEntry/Native/LICENSE-Lua.txt), [font license](Developer/AppEntry/Native/JosefinSans-OFL.txt) and [Windows loader license](Windows/LICENSE-UAL.txt).
