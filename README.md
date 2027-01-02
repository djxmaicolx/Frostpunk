# Frostpunk modding tools

Create a city, change a recipe or write a campaign for the original **Frostpunk**. **FrostEditor** is the standalone authoring app. **FrostFramework** loads compatible mods when the game starts. **FrostMapEditor** opens a map editor inside the game on macOS.

[Install or update](docs/install.md) · [Download packages](#source-and-downloads) · [Make a first mod](#make-your-own-mod) · [Screenshots](docs/gallery.md) · [Read the test results](docs/research/)

**Campaign authoring on Mac · Public test builds**

[Download FrostEditor 0.40.0 build 99](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostEditor-0.40.0-macOS.zip) · [FrostFramework 0.6 for macOS](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostFramework-0.6-macOS.zip) · [FrostFramework 0.6 for Windows x64](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostFramework-0.6-Windows.zip)

The editor and both campaign readers are available for testing. The filenames have stayed the same. Check the [SHA-256 list](downloads/SHA256SUMS) before upgrading. The new readers accepted exports from all six starting scenarios in offline tests. Play, save and reload tests are still pending on both platforms.

[English PDF](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/docs/campaigns/FrostEditor-Visual-Guide-EN.pdf) · [PDF en español](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/docs/campaigns/FrostEditor-Guia-visual.pdf) · [Chapters and compatibility](docs/campaigns/)

Follow a two-day story with two possible endings. The optional exercise starting on page 9 requires a separate copy of *The Last Autumn · What If*. The Windows 0.39.0 editor covers data editing only.

[![Winterhome at dusk in FrostEditor with lit streets around the Generator](docs/images/editor/winterhome.jpg)](docs/gallery.md#city-views)

*The Fall of Winterhome in FrostEditor 0.40.0 for macOS.* [Explore all 17 editor screenshots](docs/gallery.md)

## Frostland atlas

[Open the interactive map](https://djxmaicolx.github.io/Frostpunk/atlas/) to search 86 places, mark a starting point and share directions. Visit the [Old Dreadnought](https://djxmaicolx.github.io/Frostpunk/atlas/?place=old-dreadnought&close=1) in 3D or open the [scenario picker](https://djxmaicolx.github.io/Frostpunk/atlas/?scenes=1). All six Frostpunk scenarios and the complete ship load automatically as you approach. No local files or Blender installation are required.

[![Frostland with New London, Winterhome and the Old Dreadnought](Frostland/maps/atlas.jpg)](https://djxmaicolx.github.io/Frostpunk/atlas/)

Explore the same landscape before the Great Frost, during heavy snowfall and under continuous pack ice. This unofficial reconstruction follows the *Frostpunk 2* campaign in the center and draws on the first game's terrain farther out. The standalone Python kit rebuilds five maps and 57 layers without a game installation.

[Explore in 3D](https://djxmaicolx.github.io/Frostpunk/atlas/) · [Open in Spanish](https://djxmaicolx.github.io/Frostpunk/atlas/?lang=es) · [Web viewer source](docs/atlas/) · [Offline atlas](Frostland/) · [How elevation shapes the landscape](Frostland/METHOD.md) · [Download the offline viewer and Python kit](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/Frostland-Atlas.zip)

## What's new

[FrostMapEditor](docs/install.md#frostmapeditor-for-macos) now ships as a direct mod for Mac and a companion panel for Windows. [FrostMultiplayer 0.17.0](docs/multiplayer.md) adds trade requests, partial deliveries and returns between two Macs.

**FrostFramework 0.6** starts with the game on macOS and Windows. [FrostTrainer 1.4.0](FrostFramework/Mods/FrostTrainer/) now uses one download for both platforms. Extract the whole `FrostTrainer` folder into `FrostFramework/Mods`, start the game and look for the hammer below Settings in a city.

**FrostEditor 0.40.0 build 99** lets you write branching events, edit research and laws for a scenario, reopen a project and inspect its contents before exporting a campaign ZIP. [Open the editor guide](FrostEditor/README.md)

- **Build a rule.** Start with one of 55 block templates, including seven for campaigns. Simulate an event, review the effects and apply the draft to the project. The editor exposes 418 SDK fields and groups configuration changes into 149 systems. [Block examples](docs/research/city.md#block-programs-and-project-review)
- **Plan a city.** Explore 14 maps and 61 variants. Inspect resource plots, edit streets and test placement in a simulated city. A pair of extraction plots may share a single object in the game. Move the pair together for export. [Maps and limits](docs/research/maps.md#streets-and-extraction-sites)
- **Review a project.** Inspect applied changes before export. Remove a single placement without deleting the model, undo the edit or reopen a saved project. Validate the current revision before exporting the ZIP. Keep a copy before opening it in an older editor.

**FrostFramework 0.6** combines compatible edits in memory and identifies both owners when two mods claim the same field. The campaign selector can load before the full menu. In a game test with an earlier revision and Frost162, the selector switched between scenario groups and a day-one save restored three material counts. [Session composition](docs/research/engine.md#combining-mods-on-macos) · [Reload test](docs/research/play-tests.md#building-materials-after-a-reload)

The editor builds its cache from the local Steam game. A clean cache test indexed 5,923 files, including 1,902 model previews. The [extended library](docs/research/interface.md#the-local-resource-library) reached 40,408 entries on a prepared installation. Counts vary with local data. The editor results above come from offline checks. The new building, campaign and map exports still need individual tests in fresh cities. The [research notes](docs/research/) distinguish those checks from changes measured in play.

## Source and downloads

Choose a ZIP for your platform. Source folders are for development. Back up saves and use a disposable city for testing. [Verify the checksums](downloads/SHA256SUMS)

| Project | Source | macOS | Windows x64 |
| --- | --- | --- | --- |
| Frostland | [Atlas and Python tools](Frostland/) | [Python kit ZIP](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/Frostland-Atlas.zip) | — |
| FrostFramework | [Core and macOS host](FrostFramework/) · [Windows host](FrostFramework/Windows/) | [0.6 · 068a962b](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostFramework-0.6-macOS.zip) | [0.6 · a2fd8702](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostFramework-0.6-Windows.zip) |
| Frost162 · Unofficial 1.6.2 update | [Install guide and 1.0.0 generator](FrostFramework/Updates/Frost162/) | [1.0.1 · Nexus Mods → Update files](https://www.nexusmods.com/frostpunk/mods/18?tab=files) | — |
| FrostEditor | [macOS editor](FrostEditor/) · [Windows editor](FrostEditor/Windows/) | [0.40.0 build 99 arm64 ZIP](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostEditor-0.40.0-macOS.zip) | [0.39.0 ZIP](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostEditor-0.39.0-Windows.zip) |
| FrostMapEditor | [macOS requirements](docs/install.md#frostmapeditor-for-macos) · [Windows utility](FrostFramework/Windows/Utilities/Map/) | [0.4.0 in-game editor ZIP](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostMapEditor-0.4.0-macOS.zip) | [0.1.0 companion ZIP](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostMapEditor-0.1.0-Windows.zip) |
| FrostTrainer | [Shared HUD and native modules](FrostFramework/Mods/FrostTrainer/) | [1.4.0 universal ZIP](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostTrainer-1.4.0.zip) | [Same 1.4.0 ZIP](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostTrainer-1.4.0.zip) |
| FrostMultiplayer | [macOS mod](FrostFramework/Mods/FrostMultiplayer/) · [test setup](docs/multiplayer.md) | [0.17.0 alpha ZIP](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostMultiplayer-0.17.0-alpha-macOS.zip) | — |

### Windows and macOS compatibility

- **macOS** targets Steam Frostpunk 1.6.1. FrostEditor runs on Apple silicon with macOS 14 or later. The game uses Rosetta on Apple silicon. For the Winterhome introduction fix, use [Frost162 1.0.1](FrostFramework/Updates/Frost162/). The [Mac map editor](docs/install.md#frostmapeditor-for-macos) now loads directly from Mods and prepares its own cache.
- **Installing or updating on Mac** requires Terminal. The installer compiles the native helpers locally. [Check the migration steps](docs/install.md#update-an-existing-mac-installation) before replacing any files. Several releases share version 0.6 and build 14.
- **Windows x64** targets Steam 1.6.2, build 20303936. Extract the loader and framework beside the game and press **Play** in Steam. Python is included. Replace the old Trainer folder before using 1.4.0. Replace the legacy map utility with the current 0.1.0 ZIP. Look for SHA-256 prefix `e9332a16`. [See the Windows test results](docs/research/tools.md#framework-and-platform-scope).
- **Multiplayer** is an experimental alpha with a [separate test setup](docs/multiplayer.md). Both Macs need version 0.17.0. Use a separate profile with FrostMapEditor and scenario mods disabled.

## Make your own mod

For a first test, [install the five-wood Tent preset](docs/gameplay.md#try-a-five-wood-tent). Browse the [code examples](examples/) for buildings, recipes, events, research, laws, maps and menus. The [SDK](sdk/) can package the data examples without a game installation. For a first event, try [DeliveryChoice](examples/data/DeliveryChoice.frosttree.json). It offers a choice between wood and coal.

For a configuration change on macOS, use the [149 system templates](sdk/README.md#build-a-configuration-template-from-code) from the command line. The packer builds one ZIP per system. For example, `python3 -B sdk/pack_system.py 002 StartingCoal.zip` changes the starting coal bonus on Easy in A New Home.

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

The Winterhome tests also confirmed a doubled Gathering Post radius and lower generator coal consumption in play. The [gameplay test record](docs/research/play-tests.md) covers storage, Cookhouse production, industry, construction, research and evacuation.

For interface mods, [FrostUI v4](FrostFramework/Developer/AppEntry/frost_ui.py) composes menu pages, textures and HUD panels. Compare [FrostTrainer’s city panel](FrostFramework/Mods/FrostTrainer/mod.json) with [FrostMultiplayer’s lobby](FrostFramework/Mods/FrostMultiplayer/Lobby.lua). The [Lua registry](FrostFramework/Core/Content.lua) also exposes catalogs and previews for assets, UI, laws, technology and scenarios. AUTO can apply supported changes to laws, research, events and campaign starting conditions. See the [runtime implementation](FrostFramework/Developer/AppEntry/frosttrees.py).

## FrostLibrary

The public [research library](docs/research/) summarizes **52 topics across eight areas**. The [system catalog](docs/research/systems.md) tracks 200 game systems. Of those, 83 have a specific result recorded in play and 20 have a measured modification.

The December review scored technical coverage at **88.79%**, tool support at **99.67%** and evidence from play at **58.38%**. The [score breakdown](docs/progress.md) explains the denominators and the difference between a recorded session, a capability and a tested system. The [milestones](docs/research/milestones.md) identify the builds used in earlier experiments.

## FrostEditor preview

In **A New Home**, a street runs out from the Generator and curves along a ring. Switching off the grid reveals the finished join in the snow. Both views come from the offline editor.

| Drawing the street | Checking the result |
| --- | --- |
| [![Radial street and arc on the circular grid](docs/images/editor/street-grid.png)](docs/gallery.md#streets-and-placement) | [![The same street with the grid hidden](docs/images/editor/street-result.png)](docs/gallery.md#streets-and-placement) |

[Browse models](docs/gallery.md#finding-a-model) · [Change a Cookhouse recipe](docs/gallery.md#a-cookhouse-rule) · [Inspect laws and events](docs/gallery.md#events-and-trees) · [Review a mod before export](docs/gallery.md#before-export)

<details>
<summary>Earlier macOS examples from the editor</summary>

Lighting and placement can differ in the game.

[![FrostEditor preview](docs/images/frost-editor-preview.png)](docs/images/frost-editor-preview.png)

**A New Home** · The steel filter highlights three separate piles around the Generator.

[![FrostEditor map view with three selectable steel piles in A New Home](docs/images/new-home.jpg)](docs/images/new-home.jpg)

**The Last Autumn** · The blue lines show a radial street and an arc. The grid helps align a tent with the street.

[![Radial and curved streets in The Last Autumn](docs/images/streets.jpg)](docs/images/streets.jpg)

**Book of Laws** · The example renames Emergency Shift to Rescue Shift and changes the waiting time for the next law.

[![Rescue Shift selected in the Adaptation law tree](docs/images/rescue-shift.jpg)](docs/images/rescue-shift.jpg)

**The Last Convoy** · A watchman spots a light in the snow. The dilemma offers two choices. The city can light a fire to guide the convoy or save the coal for the Generator.

[![A custom dilemma with two responses and their effects on hope and discontent](docs/images/convoy.jpg)](docs/images/convoy.jpg)

</details>

## Share a result

[Open an issue](https://github.com/djxmaicolx/Frostpunk/issues) with your game and mod versions, scenario, difficulty, steps and actual result. For a cost test, include the menu price and stockpile before and after placement. Keep logs, saves, captures, addresses and account details private.

FrostFramework is an unofficial community project, independent of 11 bit studios. Obtain Frostpunk separately. The game and its assets belong to their respective owners. [Third-party notices](FrostFramework/Notices.txt)
