# Frostpunk modding for macOS

FrostFramework loads Lua components and native mods in the Steam edition of **Frostpunk 1.6.1 for macOS**. This repository also tracks what the project has learned about Liquid Engine and which changes have been tested in a running city.

**A tent now costs five wood in the first gameplay test.** The menu showed 5 and placing one tent reduced the stockpile from 30 to 25. Dismantling the completed tent returned 4. [Reproduce the test](docs/gameplay.md) or [read the results and limitations](docs/progress.md).

## Current source · r4.21

[Browse the r4.21 source](src/) · [FrostBuildings and FrostEconomy](src/FrostFramework/Core/Content.lua) · [Gameplay loader](src/FrostFramework/Developer/AppEntry/gameplay_resources.py) · [Mod sources](src/Mods/) · [SDK](sdk/)

The top-level `FrostFramework/` directory retains the older stable r4.3 release. The `src/` directory contains the r4.21 Lua and Python modules and selected mod sources. Native builds are available through the English ZIPs below. See the [source guide](src/README.md) for the scope of this edition and a runnable preset example.

## Choose a version

| Channel | Get started | Scope |
| --- | --- | --- |
| Stable 0.1.0 · r4.3 | [Stable guide](docs/stable.md) · [Framework files](FrostFramework/) · [Nexus Mods](https://www.nexusmods.com/frostpunk/mods/18) | Automatic startup, Lua bridge, FrostShell, native loader and logs |
| Development preview · r4.21 | [Installation and removal](docs/install.md) · [Packages](downloads/) | Gameplay presets, FrostUI v4, HUD composition and experimental mods |

Use **r4.21 in AUTO mode** for the packages below. Keep the stable and preview installations separate. The installer preserves the original application and prepares a locally signed working copy. Back up your saves. Use a new disposable city.

## English preview downloads

| Download | What to try |
| --- | --- |
| [FrostFramework r4.21](https://raw.githubusercontent.com/djxmaicolx/Frostpunk-macOS/main/downloads/FrostFramework-r4.21-macOS.zip) | [Install](docs/install.md) and check the READY indicator |
| [Five-wood tent preset](https://raw.githubusercontent.com/djxmaicolx/Frostpunk-macOS/main/examples/Gameplay.json) | Place this single enabled file in `FrostFramework/Mods/`. [Test and remove](docs/gameplay.md) |
| [FrostTrainer 1.3.1](https://raw.githubusercontent.com/djxmaicolx/Frostpunk-macOS/main/downloads/FrostTrainer-1.3.1-macOS.zip) | Change resources, Hope or Motivation, research and gathering from a city panel |
| [FrostTrace 0.9.0](https://raw.githubusercontent.com/djxmaicolx/Frostpunk-macOS/main/downloads/FrostTrace-0.9.0-macOS.zip) | **Experimental recorder.** [Set up private local storage](docs/trace.md) before launch. Recording starts automatically |
| [FrostMultiplayer 0.16.1](https://raw.githubusercontent.com/djxmaicolx/Frostpunk-macOS/main/downloads/FrostMultiplayer-0.16.1-alpha-macOS.zip) | **Experimental alpha.** [Test with a trusted peer](docs/multiplayer.md). Two local simulations can diverge |

[SHA-256 checksums](downloads/SHA256SUMS) · [Report an issue](https://github.com/djxmaicolx/Frostpunk-macOS/issues)

## Make a balance mod

```lua
local B = FFCore.get("FrostBuildings")
B.apply("tent_test", {B.modify("Tent", {construction={wood=5}})})
```

Use the [exporter](sdk/export.py) to turn a Lua batch into a numeric preset. Review and enable it before launch. [The authoring guide](docs/gameplay.md) explains how to avoid conflicts and try [FrostBuildings and FrostEconomy together](examples/WinterBalance.lua). The framework ZIP includes the Lua registry, native API headers, loader and startup tools. FrostAssets, FrostUI, FrostLaws, FrostTech and FrostScenarios also expose catalogs and preview operations. Custom laws, research trees and campaigns still need runtime integration.

## Research snapshot

**55% estimated overall progress** as of 18 December 2026. Recorded results include 30,844 indexed resources, 395 reconstructed configurations, 1,549 entity templates, 38 reconstructed scenes and 266 observed construction starts. [See all 17 estimates, measured counts and next experiments](docs/progress.md).

Current builds target macOS. Windows and Raspberry Pi work are future possibilities. The project is an unofficial community effort for Frostpunk by 11 bit studios. Obtain the game separately. Bundled components retain their [notices](FrostFramework/Notices.txt). Keep private captures, logs, contact lists and game files out of public issues.
