# FrostFramework · Modding for the original Frostpunk

I’m building FrostFramework because I love Frostpunk. I want to make the game even better and help other people enjoy it as much as I do.

Right now, FrostFramework is only available for macOS. I plan to bring it to Windows soon. The current preview supports **Frostpunk 1.6.1 on Steam for macOS**.

With FrostFramework, you can install mods, add panels to your city or create and share your own gameplay changes. You choose which mods to use. Installing the framework alone leaves the game’s balance unchanged.

[**Download r4.35 for macOS**](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostFramework-r4.35-macOS.zip) · [Install or remove](docs/install.md) · [Build a preset](docs/gameplay.md) · [Explore the source](FrostFramework/) · [Research results](docs/progress.md)

> [!IMPORTANT]
> This is a development preview. Back up your saves and start a test city. Use the English ZIP above for installation. The public source covers part of the framework and cannot build the full native release.

## What changed in r4.35

The installer now builds the startup files from your local Steam installation. The download leaves out the game’s original startup script. A mod can combine gameplay changes, maps, laws, research and events under one `mod.json`. [See how mod folders work](docs/install.md#add-a-mod).

**Installation, updates and rollback work in r4.35.** The map loader now handles 13 previously missed resource points. Offline checks covered 4,978 point moves. Street tests passed on all eight Endless Mode maps in Endurance, Serenity and Builders.

[Preview FrostEditor](#frosteditor-preview) · [Check the package](FrostFramework/README.md#run-the-checks)

## Get started

1. Check for an APFS game volume, Apple Command Line Tools with Clang and Python 3.9+, and Rosetta on Apple silicon. [Read the installation guide](docs/install.md) before switching builds.
2. Run the original game to the main menu once and quit. Extract the framework ZIP beside `Frostpunk.app` and run `FrostFramework/Install.command`. The installer backs up the app and prepares a locally signed copy.
3. Keep Steam running and open Frostpunk normally. Look for **FROST FRAMEWORK · READY**. FrostShell opens in Terminal. Type `:help` to explore it.
4. Quit before adding a mod. Start with one of the downloads below and use **AUTO** for gameplay presets. You can leave every optional mod out.

### Choose what to add

| Optional download | What to try | Before you play |
| --- | --- | --- |
| [FrostTrainer 1.3.1](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostTrainer-1.3.1-macOS.zip) | Click the hammer under Settings to adjust resources, Hope or Motivation. Speed up research and gathering independently. | [Return rates to ×1](docs/install.md#add-a-mod) before saving if you want normal speed. |
| [FrostMultiplayer 0.16.1 alpha](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostMultiplayer-0.16.1-alpha-macOS.zip) | Explore the lobby and try chat or trade with a trusted friend. | [Experimental two-Mac test](docs/multiplayer.md). Each Mac runs its own simulation. Cities can diverge, even in One City. |
| [FrostTrace 0.9.0](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostTrace-0.9.0-macOS.zip) | Record local sessions to study construction, resource changes and events. | [Configure private storage first](docs/trace.md). This experimental recorder starts automatically and requires a separate Python setup. |

[Verify downloads with SHA-256](downloads/SHA256SUMS) · [Browse mod sources](FrostFramework/Mods/) · [Uninstall before Steam updates or file verification](docs/install.md#recovery-and-removal)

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
| [Depot](examples/Depot.lua) | Wood capacity from 300 to 600 | Offline test |
| [Kitchen](examples/Kitchen.lua) | Standard Cookhouse output from 4 rations to 7 for the same 2 raw food | Offline test |
| [WinterBalance](examples/WinterBalance.lua) | Eleven changes across construction, storage, gathering and recipes | Offline test |

For interface mods, [FrostUI v4](FrostFramework/Developer/AppEntry/frost_ui.py) composes menu pages, textures and HUD panels. Compare [FrostTrainer’s city panel](FrostFramework/Mods/FrostTrainer/mod.json) with [FrostMultiplayer’s lobby](FrostFramework/Mods/FrostMultiplayer/Lobby.lua). The [Lua registry](FrostFramework/Core/Content.lua) also exposes catalogs and previews for assets, UI, laws, technology and scenarios. AUTO can apply supported changes to laws, research, events and campaign starting conditions. See the [runtime implementation](FrostFramework/Developer/AppEntry/frosttrees.py).

## FrostEditor preview

I’m waiting for a response from 11 bit studios before releasing FrostEditor. The application and its source code are private. You can install FrostFramework and use compatible mods without the editor.

These screenshots show FrostEditor 0.20.0 running on macOS with the interface in Spanish. The editor reads assets from a local installation of Frostpunk. The screenshots show the editing views, so lighting and placement can differ in the game.

[![FrostEditor preview](docs/images/frost-editor-preview.png)](docs/images/frost-editor-preview.png)

**A New Home** · The steel filter highlights three separate piles around the Generator.

[![FrostEditor map view with three selectable steel piles in A New Home](docs/images/new-home.jpg)](docs/images/new-home.jpg)

<details>
<summary>View street planning, a modified law and a custom dilemma</summary>

**The Last Autumn** · The blue lines show a radial street and an arc. The grid helps align a tent with the street.

[![Radial and curved streets in The Last Autumn](docs/images/streets.jpg)](docs/images/streets.jpg)

**Book of Laws** · I renamed Emergency Shift to Rescue Shift and changed the waiting time for the next law.

[![Rescue Shift selected in the Adaptation law tree](docs/images/rescue-shift.jpg)](docs/images/rescue-shift.jpg)

**The Last Convoy** · A watchman spots a light in the snow. The player can light a fire to guide the convoy or save the coal for the Generator.

[![A custom dilemma with two responses and their effects on hope and discontent](docs/images/convoy.jpg)](docs/images/convoy.jpg)

</details>

Frostpunk and the game artwork shown here belong to their respective owners. This is an independent fan project.

## What happens inside Liquid Engine?

One problem is telling a new building from an upgrade or a building that simply reappeared after loading a save. Across **14 recorded sessions**, the project tracked **514 construction starts**, **97 upgrades** and **117 confirmed dismantlements** separately. Those observations help decide which changes to test next.

[Read the research notes](docs/progress.md) for the breakdown of 200 game systems, 704 distinct Lua–C++ bridges, the limits of offline testing and the next experiments.

## Share a result

[Open an issue](https://github.com/djxmaicolx/Frostpunk/issues) with your game and mod versions, scenario, difficulty, steps and actual result. For a cost test, include the menu price and stockpile before and after placement. Keep logs, saves, captures, addresses and account details private.

FrostFramework is an unofficial community project, independent of 11 bit studios. Obtain Frostpunk separately. The game and its assets belong to their respective owners. [Third-party notices](FrostFramework/Notices.txt)
