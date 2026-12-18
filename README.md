# FrostFramework · Frostpunk mods for macOS

**Load native mods, add controls to the city HUD and change how much it costs to keep your people alive.** FrostFramework works with the original **Frostpunk 1.6.1 on Steam for macOS**. Install it once, open the game as usual and choose which mods to add. The framework leaves the economy alone until you enable a change.

[**Download r4.21 for macOS**](https://raw.githubusercontent.com/djxmaicolx/Frostpunk-macOS/main/downloads/FrostFramework-r4.21-macOS.zip) · [Install or remove](docs/install.md) · [Build a preset](docs/gameplay.md) · [Explore the source](FrostFramework/) · [Research results](docs/progress.md)

> [!IMPORTANT]
> This is a development preview. Back up your saves and start a test city. Use the English ZIP above for installation. The public source covers part of the framework and cannot build the full native release.

## What would you do with five extra wood?

In *A New Home*, a tent normally costs 10 wood. I wanted to know whether a mod could change the price the city actually pays. The first attempt failed. The game still charged 10 when the HUD was active.

In r4.21 the HUD and gameplay changes load together. With the optional [five-wood preset](docs/gameplay.md), the menu showed **5**. The stockpile told the rest of the story.

| Start | Place one tent beside a road | Dismantle the finished tent |
| ---: | ---: | ---: |
| 30 wood | 25 wood | 29 wood |

That run used the development build. Dismantling returned four wood. Cancelling an unfinished tent is a separate question. [Try the experiment](docs/gameplay.md#try-a-five-wood-tent) or [see how the loader changed](docs/progress.md#why-the-first-cost-test-failed).

## Get started

1. Check for an APFS game volume, Apple Command Line Tools with Clang and Python 3.9+, and Rosetta on Apple silicon. [Read the installation guide](docs/install.md) before switching builds.
2. Run the original game to the main menu once and quit. Extract the framework ZIP beside `Frostpunk.app` and run `FrostFramework/Install.command`. The installer backs up the app and prepares a locally signed copy.
3. Keep Steam running and open Frostpunk normally. Look for **FROST FRAMEWORK · READY**. FrostShell opens in Terminal. Type `:help` to explore it.
4. Quit before adding a mod. Start with one of the downloads below and use **AUTO** for gameplay presets. You can leave every optional mod out.

### Choose what to add

| Optional download | What to try | Before you play |
| --- | --- | --- |
| [Five-wood tent](https://raw.githubusercontent.com/djxmaicolx/Frostpunk-macOS/main/examples/Gameplay.json) | Pause a new city and check **People → Tent**. | [One enabled JSON file](docs/gameplay.md) applies to every city you open. Keep any existing preset safe. |
| [FrostTrainer 1.3.1](https://raw.githubusercontent.com/djxmaicolx/Frostpunk-macOS/main/downloads/FrostTrainer-1.3.1-macOS.zip) | Click the hammer under Settings to adjust resources, Hope or Motivation. Speed up research and gathering independently. | [Return rates to ×1](docs/install.md#add-a-mod) before saving if you want normal speed. |
| [FrostMultiplayer 0.16.1 alpha](https://raw.githubusercontent.com/djxmaicolx/Frostpunk-macOS/main/downloads/FrostMultiplayer-0.16.1-alpha-macOS.zip) | Explore the lobby and try chat or trade with a trusted friend. | [Experimental two-Mac test](docs/multiplayer.md). Each Mac runs its own simulation. Cities can diverge, even in One City. |
| [FrostTrace 0.9.0](https://raw.githubusercontent.com/djxmaicolx/Frostpunk-macOS/main/downloads/FrostTrace-0.9.0-macOS.zip) | Record local sessions to study construction, resource changes and events. | [Configure private storage first](docs/trace.md). This experimental recorder starts automatically and requires a separate Python setup. |

[Verify downloads with SHA-256](downloads/SHA256SUMS) · [Browse mod sources](FrostFramework/Mods/) · [Uninstall before Steam updates or file verification](docs/install.md#recovery-and-removal)

## Make your own mod

A balance preset starts with a few lines of Lua. This is the entire [tent example](examples/Tent.lua).

```lua
local B = FFCore.get("FrostBuildings")
B.apply("tent_test", {B.modify("Tent", {construction={wood=5}})})
```

**FrostBuildings** and **FrostEconomy** share a list of changes. Preview them in memory, export a preset and choose which entries to enable before launch. The [SDK](sdk/export.py) can also [check and combine existing JSON presets](docs/gameplay.md#combine-presets) without running Lua. If two authors edit the same field, the check identifies both mods.

| Start with | What it changes | Evidence |
| --- | --- | --- |
| [Tent](examples/Tent.lua) | Construction cost from 10 wood to 5 | Observed in a city |
| [Depot](examples/Depot.lua) | Wood capacity from 300 to 600 | Offline test |
| [Kitchen](examples/Kitchen.lua) | Standard Cookhouse output from 4 rations to 7 for the same 2 raw food | Offline test |
| [WinterBalance](examples/WinterBalance.lua) | Eleven changes across construction, storage, gathering and recipes | Offline test |

For interface mods, [FrostUI v4](FrostFramework/Developer/AppEntry/frost_ui.py) composes menu pages, textures and HUD panels. Compare [FrostTrainer’s city panel](FrostFramework/Mods/FrostTrainer/mod.json) with [FrostMultiplayer’s lobby](FrostFramework/Mods/FrostMultiplayer/Lobby.lua). The [Lua registry](FrostFramework/Core/Content.lua) also exposes catalogs and previews for assets, UI, laws, technology and scenarios. Custom campaigns, laws and research trees still need runtime integration.

## What happens inside Liquid Engine?

One problem is telling a new building from an upgrade or a building that simply reappeared after loading a save. Across **14 recorded sessions**, the project tracked **514 construction starts**, **97 upgrades** and **117 confirmed dismantlements** separately. Those observations help decide which changes to test next.

[Read the research notes](docs/progress.md) for the breakdown of 200 game systems, 704 distinct Lua–C++ bridges, the limits of offline testing and the next experiments.

## Share a result

[Open an issue](https://github.com/djxmaicolx/Frostpunk-macOS/issues) with your game and mod versions, scenario, difficulty, steps and actual result. For a cost test, include the menu price and stockpile before and after placement. Keep logs, saves, captures, addresses and account details private.

FrostFramework is an unofficial community project, independent of 11 bit studios. Obtain Frostpunk separately. The game and its assets belong to their respective owners. [Third-party notices](FrostFramework/Notices.txt)
