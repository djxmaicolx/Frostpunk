# Frostpunk modding tools

I’m building FrostFramework to help people make and share mods for the original Frostpunk. I built a mod loader, an external editor, an in-game map editor on macOS, a Windows map utility, and gameplay tools.

[Installation guide](docs/install.md) · [Verify downloads](downloads/SHA256SUMS) · [Make a gameplay preset](docs/gameplay.md) · [Research library](docs/research/) · [Coverage and evidence](docs/progress.md)

## Source and downloads

Use the download for your platform. These are development builds. On macOS, the host targets Steam Frostpunk 1.6.1. On Windows, the x64 host targets Steam Frostpunk 1.6.2, build 20303936. Native mod files are platform-specific.

| Project | Source | macOS | Windows x64 |
| --- | --- | --- | --- |
| FrostFramework 0.6 b12 | [Core and macOS host](FrostFramework/) · [Windows host](FrostFramework/Windows/) | [ZIP](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostFramework-0.6-b12-macOS.zip) | [ZIP](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostFramework-0.6-b12-Windows.zip) |
| Frost162 1.0.0 · **Unofficial 1.6.2 update** | [Source and installation guide](FrostFramework/Updates/Frost162/) | [Nexus Mods · Update files](https://www.nexusmods.com/frostpunk/mods/18?tab=files) | — |
| FrostEditor 0.39.0 | [macOS editor](FrostEditor/) · [Windows editor](FrostEditor/Windows/) | [arm64 app ZIP](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostEditor-0.39.0-macOS.zip) | [Data editor ZIP](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostEditor-0.39.0-Windows.zip) |
| FrostMapEditor 0.4.0 / 0.1.0 | [macOS mod](FrostFramework/Mods/FrostMapEditor/) · [Windows utility](FrostFramework/Windows/Utilities/Map/) | [Steam installer ZIP](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostMapEditor-0.4.0-macOS-Installer.zip) | [ZIP](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostMapEditor-0.1.0-Windows.zip) |
| FrostTrainer 1.3.1 / 0.1.0 | [macOS mod](FrostFramework/Mods/FrostTrainer/) · [Windows utility](FrostFramework/Windows/Utilities/Trainer/) | [ZIP](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostTrainer-1.3.1-macOS.zip) | [ZIP](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostTrainer-0.1.0-Windows.zip) |
| FrostMultiplayer 0.16.1 alpha | [macOS mod](FrostFramework/Mods/FrostMultiplayer/) | [ZIP](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostMultiplayer-0.16.1-alpha-macOS.zip) | — |

The Windows map editor and trainer use a companion panel and a local browser. They export changes for the next launch. The macOS trainer adds a city HUD with live controls. The [macOS map editor installer](FrostFramework/Mods/FrostMapEditor/) builds the scenes and textures from your Steam installation and uses the [unofficial Frost162 update](FrostFramework/Updates/Frost162/). The separate FrostEditor app is available on macOS and Windows.

## Windows and macOS compatibility

Both editions of FrostFramework 0.6 b12 load compatible single-mod data ZIPs directly from `Mods`. I ran nine previously exported ZIPs through both data readers in isolated tests. On an earlier build, I loaded two custom cities into Endurance on my Windows ROG Ally and verified removal of the temporary resources at exit. I also checked composition of both city packages on macOS and verified the current packages in local installations. In-game verification of b12 on native Windows and its companion utilities remains pending. Native libraries are platform-specific. [Platform test details](docs/research/tools.md#framework-and-platform-scope)

The repository has one current edition per project and platform. The [framework source notes](FrostFramework/README.md) describe the source layout and local build inputs. [FrostEditor’s source notes](FrostEditor/README.md) explain the files required for a native build.

## FrostLibrary

The [development milestones](docs/research/milestones.md) trace the macOS entry point, shared mod format, original 3D assets, city simulation, in-game map editing and the rest of the technical work, with the version and test environment for each result.

The research inventory covers **200 game systems**. The latest review records **87.35% technical coverage**, with **99.50% tool support** and **56.25% on the play-evidence measure**. Browse the research notes by topic and open the system catalog for the evidence recorded for each system. [Research library](docs/research/) · [System catalog](docs/research/systems.md)

## Make your own mod

The [tent example](examples/Tent.lua) shows how a mod author can change one building cost. You can also [try the exported preset](docs/gameplay.md#try-a-five-wood-tent) without writing Lua.

```lua
local B = FFCore.get("FrostBuildings")
B.apply("tent_test", {B.modify("Tent", {construction={wood=5}})})
```

**FrostBuildings** and **FrostEconomy** share a list of changes. Preview them in memory, export a preset and choose which entries to enable before launch. The [SDK](sdk/export.py) can also [check and combine existing JSON presets](docs/gameplay.md#combine-presets) without running Lua. If two authors edit the same field, the check identifies both mods.

| Start with | What it changes | Evidence |
| --- | --- | --- |
| [Tent](examples/Tent.lua) | Construction cost from 10 wood to 5 | Observed in a city with r4.21 |
| [Depot](examples/Depot.lua) | Wood capacity from 300 to 600 | +600 wood capacity measured on a standard depot in the Winterhome campaign profile |
| [Kitchen](examples/Kitchen.lua) | Standard Cookhouse output from 4 rations to 7 for the same 2 raw food | Seven-ration preset checked offline. Six per two measured in Winterhome |
| [WinterBalance](examples/WinterBalance.lua) | Eleven changes across construction, storage, gathering and recipes | Combined preset checked offline. Related changes were measured in Winterhome |

I also doubled the Gathering Post range and reduced the Generator coal use while playing The Fall of Winterhome. The [gameplay test record](docs/research/play-tests.md) gives my measurements for storage, Cookhouse production, industry, construction, research and evacuation.

For interface mods, [FrostUI v4](FrostFramework/Developer/AppEntry/frost_ui.py) composes menu pages, textures and HUD panels. Compare [FrostTrainer’s city panel](FrostFramework/Mods/FrostTrainer/mod.json) with [FrostMultiplayer’s lobby](FrostFramework/Mods/FrostMultiplayer/Lobby.lua). The [Lua registry](FrostFramework/Core/Content.lua) also exposes catalogs and previews for assets, UI, laws, technology and scenarios. AUTO can apply supported changes to laws, research, events and campaign starting conditions. See the [runtime implementation](FrostFramework/Developer/AppEntry/frosttrees.py).

## FrostEditor preview

FrostEditor 0.39.0 includes a macOS authoring interface and a Windows editor for data projects. The Windows edition lets you validate and export changes to supported buildings, recipes and behavior projects. The macOS arm64 app reads resources from a local Steam installation and prepares its cache on first launch. It includes a minute-step city simulation for testing selected rules and mod behaviors. Windows includes BehaviorLab for supported behavior programs. [Simulation and play evidence](docs/research/city.md#simulation)

I took these screenshots in earlier macOS builds. Lighting and placement can differ in the game.

[![FrostEditor preview](docs/images/frost-editor-preview.png)](docs/images/frost-editor-preview.png)

**A New Home** · The steel filter highlights three separate piles around the Generator.

[![FrostEditor map view with three selectable steel piles in A New Home](docs/images/new-home.jpg)](docs/images/new-home.jpg)

<details>
<summary>View street planning, a modified law and a custom dilemma</summary>

**The Last Autumn** · The blue lines show a radial street and an arc. The grid helps align a tent with the street.

[![Radial and curved streets in The Last Autumn](docs/images/streets.jpg)](docs/images/streets.jpg)

**Book of Laws** · I renamed Emergency Shift to Rescue Shift and changed the waiting time for the next law.

[![Rescue Shift selected in the Adaptation law tree](docs/images/rescue-shift.jpg)](docs/images/rescue-shift.jpg)

**The Last Convoy** · A watchman spots a light in the snow. I wrote two choices for the dilemma, to light a fire for the convoy or save the coal for the Generator.

[![A custom dilemma with two responses and their effects on hope and discontent](docs/images/convoy.jpg)](docs/images/convoy.jpg)

</details>

Frostpunk and the game artwork shown here belong to their respective owners. This is an independent fan project.

## Share a result

[Open an issue](https://github.com/djxmaicolx/Frostpunk/issues) with your game and mod versions, scenario, difficulty, steps and actual result. For a cost test, include the menu price and stockpile before and after placement. Keep logs, saves, captures, addresses and account details private.

FrostFramework is an unofficial community project, independent of 11 bit studios. Obtain Frostpunk separately. The game and its assets belong to their respective owners. [Third-party notices](FrostFramework/Notices.txt)
