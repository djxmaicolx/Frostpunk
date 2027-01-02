# FrostFramework examples

Start with one example. The [SDK](../sdk/) builds data ZIPs, exports Lua changes to a gameplay plan, or runs a preview. Use Python 3.9 or later from the repository root. You can read and edit the sources without opening the editor.

- [Data mods](#build-a-data-mod) cover events, decisions, maps, laws, research and menus.
- [Gameplay scripts](#export-a-gameplay-script) cover building costs, duration, capacity, gathering, upkeep and recipes.
- [Lua previews](#inspect-a-lua-plan) return data in memory.
- [Behavior examples](#simulate-a-behavior) run against sample observations in the lab.
- [System settings](../sdk/README.md#build-a-configuration-template-from-code) offer 149 separate macOS recipes.

## Build a data mod

The [packer](../sdk/pack_example.py) reads the selected example, calculates its content hash and writes a new ZIP. The five projects below include manifests. For the individual JSON files in [data](data/), the packer supplies the manifest and the correct path inside the archive.

```sh
python3 -B sdk/pack_example.py DeliveryChoice DeliveryChoice.zip
```

Open [DeliveryChoice](data/DeliveryChoice.frosttree.json) to see how a timed event opens a dilemma. The two choices grant different supplies. Try changing the numbers in the two `addition` expressions, then build again with a fresh ZIP name.

### Individual data files

| Example | What it does |
| --- | --- |
| [BeaconResearch](data/BeaconResearch.frosttree.json) | Set Beacon research to five hours. |
| [CoalDelivery](data/CoalDelivery.frosttree.json) | Schedule a delivery of 40 coal on day 3 at 10:00. |
| [CoalReserve](data/CoalReserve.frostdesign.json) | Start A New Home with 120 coal. |
| [ColdMorning](data/ColdMorning.frostdesign.json) | Start A New Home at −30 °C. |
| [CompactMenu](data/CompactMenu.frostmenu.json) | Set the menu scale to 88 and the gap to one. |
| [DeliveryChoice](data/DeliveryChoice.frosttree.json) | On day 2 at 10:00, offer a choice between 25 wood and 50 coal. |
| [EarlyShift](data/EarlyShift.frostdesign.json) | Start A New Home at 07:30. |
| [ExtraWorkers](data/ExtraWorkers.frostdesign.json) | Start A New Home with 55 workers. |
| [MenuLabels](data/MenuLabels.frostmenu.json) | Rename the scenario and endless buttons. |
| [MenuPosition](data/MenuPosition.frostmenu.json) | Move the main menu to (680, 355). |
| [MorningDelivery](data/MorningDelivery.frosttree.json) | Schedule 15 wood and 5 steel on day 2 at 09:00. |
| [MoveStockpile](data/MoveStockpile.frostmap.json) | Move one resource point to (125, 124) in A New Home. |
| [PublicWorks](data/PublicWorks.frosttree.json) | Add a Workshop tab, a construction modifier and a five-hour research project. |
| [ReadySawmill](data/ReadySawmill.frostdesign.json) | Start A New Home with Sawmill research completed. |
| [RoadJunction](data/RoadJunction.frostdesign.json) | Join a radial street at 30° to a 20° arc. |
| [SawmillResearch](data/SawmillResearch.frosttree.json) | Set Sawmill research to six hours and 15 wood. |
| [SettingsLabel](data/SettingsLabel.frostmenu.json) | Rename the Settings button to Options. |
| [SmallMenu](data/SmallMenu.frostmenu.json) | Hide Credits and set the menu scale to 92. |
| [SoupCooldown](data/SoupCooldown.frosttree.json) | Set the Soup law cooldown to 18 hours. |
| [SoupTitle](data/SoupTitle.frosttree.json) | Rename the Soup law and change its short description. |
| [SpacedMenu](data/SpacedMenu.frostmenu.json) | Increase the gap between main menu buttons to six. |
| [TimberCrates](data/TimberCrates.frostdesign.json) | Start A New Home with 75 wood and 20 steel. |

For map examples, use a fresh A New Home city. The starting rules include the full technology selection. An empty list would clear that selection. For the event examples, let the clock reach the stated day and hour and check the stock before and after the event. In DeliveryChoice, test each answer in a separate run.

### Projects with manifests

| Example | What to look for in a test |
| --- | --- |
| [BuildingBalance](BuildingBalance/Gameplay/Gameplay.json) | A Tent costs six wood and takes one hour. The same preset adjusts depot capacity, gathering and raw food output. Remove the separate five-wood preset first. |
| [InsulatedFrames](InsulatedFrames/Technologies/custom_tech.frosttree.json) | A Workshop tab offers Insulated Frames for 15 wood and four hours of research. The modifier sets the construction time factor to 0.85. |
| [ThermalCharter](ThermalCharter/Laws/hope_law.frosttree.json) | The Book of Laws gains a law with an 18-hour cooldown and a hope change of 0.15. |
| [ResourceRoads](ResourceRoads/Maps/resources_roads.frostdesign.json) | A resource moves in A New Home. A radial street meets an arc that crosses zero degrees. |
| [MenuLayout](MenuLayout/Menu/main_menu.frostmenu.json) | The main menu hides Continue and the custom scenario button. Load Game remains visible. Test this separately from other menu changes. |

The five projects passed offline composition, mounting and restoration on the macOS profile with Frost162. Each still needs its own in-game test. The [gameplay test record](../docs/research/play-tests.md) distinguishes earlier measurements from these examples.

## Export a gameplay script

Use a local LuaJIT 2.1 library that matches your Python process. Set `LUAJIT_LIB` to its path. The exporter verifies the [current macOS framework ZIP](../downloads/FrostFramework-0.6-macOS.zip) and reads its gameplay profile. The Windows package uses the same profile. Test your finished plan in each game you intend to support.

```sh
python3 -B sdk/export.py --framework downloads/FrostFramework-0.6-macOS.zip \
  --luajit "$LUAJIT_LIB" --output Gameplay.json examples/gameplay/MedicalPost.lua
```

The authoring tool exports a draft with all changes disabled. Before distribution, review the values and set the intended owner's `enabled` flag to `true`. Players copy the finished `Gameplay.json` into `FrostFramework/Mods` and start the game. To combine compatible changes or remove the plan, follow the [gameplay guide](../docs/gameplay.md). Two examples that edit the same field conflict even if their values agree.

| Example | What it does |
| --- | --- |
| [AdvancedReloadingPost](gameplay/AdvancedReloadingPost.lua) | Change the advanced post without affecting the regular post. |
| [AirScrubber](gameplay/AirScrubber.lua) | Change construction costs while keeping the Steam Core requirement. |
| [AirScrubberFuel](gameplay/AirScrubberFuel.lua) | Reduce Air Scrubber coal upkeep from 25 to 20. |
| [AutomatonCosts](gameplay/AutomatonCosts.lua) | Change the basic Automaton recipe while retaining the Steam Core. |
| [BathhouseFuel](gameplay/BathhouseFuel.lua) | Reduce Bathhouse coal upkeep from 3 to 2. |
| [BeaconSteel](gameplay/BeaconSteel.lua) | Reduce the Beacon steel cost from 35 to 30. |
| [BridgeMaterials](gameplay/BridgeMaterials.lua) | Reduce the wood and steel needed to build a bridge. |
| [BunkhouseTimber](gameplay/BunkhouseTimber.lua) | Reduce the wood cost of a Bunkhouse from 20 to 16. |
| [CoalGathering](gameplay/CoalGathering.lua) | Raise the coal gathering value from 24 to 30. |
| [DepotCoal](gameplay/DepotCoal.lua) | Increase the coal capacity of a standard depot from 900 to 1200. |
| [DepotExpansion](gameplay/DepotExpansion.lua) | Increase all five standard depot capacities by half. |
| [DepotFood](gameplay/DepotFood.lua) | Set separate limits for raw food and prepared rations. |
| [FactoryUpgrades](gameplay/FactoryUpgrades.lua) | Reduce coal consumption for the first upgraded Automaton recipe. |
| [FastBeacon](gameplay/FastBeacon.lua) | Halve Beacon construction time from 1.5 hours to 45 minutes. |
| [FasterSnowPit](gameplay/FasterSnowPit.lua) | Shorten Snow Pit construction by 25 percent. |
| [GatheringPost](gameplay/GatheringPost.lua) | Adjust wood and steel gathering at the same post. |
| [HothouseHarvest](gameplay/HothouseHarvest.lua) | Double the standard Hothouse recipe output. |
| [HouseMaterials](gameplay/HouseMaterials.lua) | Reduce the wood and steel needed for a House. |
| [LargeDepotSteel](gameplay/LargeDepotSteel.lua) | Increase large depot steel capacity from 1200 to 1500. |
| [MedicalPost](gameplay/MedicalPost.lua) | Build a Medical Post for 20 wood instead of 25. |
| [MineConstruction](gameplay/MineConstruction.lua) | Reduce the Coal Mine construction cost while keeping its Steam Core requirement. |
| [PublicHouse](gameplay/PublicHouse.lua) | Change both material costs of the Public House. |
| [ReloadingPost](gameplay/ReloadingPost.lua) | Set three gathering rates for the regular reloading post. |
| [SoupRecipe](gameplay/SoupRecipe.lua) | Set soup output to six rations for the same two raw food. |
| [StandardMeals](gameplay/StandardMeals.lua) | Change both sides of the standard cookhouse recipe. |
| [SteamHothouse](gameplay/SteamHothouse.lua) | Set Steam Hothouse output to three raw food. |
| [SteamHub](gameplay/SteamHub.lua) | Reduce the steel cost of a Steam Hub from 20 to 15. |
| [SteamReloadingPost](gameplay/SteamReloadingPost.lua) | Change only coal gathering at the Steam Reloading Post. |
| [SteamSawmill](gameplay/SteamSawmill.lua) | Raise Steam Sawmill wood output from 12 to 15. |
| [SteelShipment](gameplay/SteelShipment.lua) | Raise the steel-only output in On The Edge from 8 to 10. |
| [WarmSoup](gameplay/WarmSoup.lua) | Increase the Warm Soup ration cost from 1 to 2. |
| [WorkshopSupplies](gameplay/WorkshopSupplies.lua) | Set input and output quantities for the basic augmentation parts recipe. |

### Test a change

Close the game before adding or removing files. Use the [installation guide](../docs/install.md) for your platform. For a packaged data mod, place only its ZIP in `FrostFramework/Mods`. Start the game, check the intended setting in the relevant scenario, then quit and remove the test file. Compare the original in a new city.

The 22 individual data files and 32 gameplay scripts passed offline preparation with FrostFramework 0.6 on Steam macOS 1.6.1 with Frost162 1.0.1 and the Windows x64 1.6.2 reader for build 20303936. The scripts also passed LuaJIT export and a check of the resulting fields on macOS. These checks cover composition and data, with individual play tests still pending. Some examples require the relevant scenario, expansion or building.

## Inspect a Lua plan

The [preview tool](../sdk/preview_example.py) runs a trusted example against the SDK catalog. It prints the returned data and exits. For example, UndoConstruction shows the original cost, the proposed cost and the restored cost after removal.

```sh
python3 -B sdk/preview_example.py --luajit "$LUAJIT_LIB" UndoConstruction
```

| Example | What it does |
| --- | --- |
| [BuildingLookup](preview/BuildingLookup.lua) | Read Bunkhouse costs. |
| [EndlessScenario](preview/EndlessScenario.lua) | Plan a scenario with a law and a technology. |
| [LawChain](preview/LawChain.lua) | Resolve a prerequisite between two laws. |
| [RecipeLookup](preview/RecipeLookup.lua) | Read the input and output of a recipe. |
| [TextureTile](preview/TextureTile.lua) | Find one tile in a texture atlas. |
| [TwoRoutes](preview/TwoRoutes.lua) | Describe two routes with local menu actions. |
| [UndoConstruction](preview/UndoConstruction.lua) | Preview a change and remove its owner. |
| [WorkshopChain](preview/WorkshopChain.lua) | Order two research projects by dependency. |

## Simulate a behavior

On Apple silicon, build the local lab with the Apple command line tools. The [behavior reader](../sdk/Behaviors/frostbehavior.py) accepts a JSON document and a sequence of sample frames. Inspect the returned states, messages and proposed resource changes.

```sh
python3 -B sdk/Behaviors/build.py lab BehaviorLab
python3 -B sdk/Behaviors/frostbehavior.py examples/behaviors/CoalNotice.json \
  --vm ./BehaviorLab --frames examples/behaviors/Frames.json
```

| Example | What it does |
| --- | --- |
| [CoalNotice](behaviors/CoalNotice.json) | Notify once when coal drops below 30. |
| [ManualCounter](behaviors/ManualCounter.json) | Count two button presses and reset the counter. |
| [ShiftCounter](behaviors/ShiftCounter.json) | Count three five-minute ticks with a node graph. |
| [SupplyCrate](behaviors/SupplyCrate.json) | Grant five wood once, even when the button is pressed twice. |
| [Thermometer](behaviors/Thermometer.json) | Observe a temperature change of −10 °C. |
| [WorkshopBell](behaviors/WorkshopBell.json) | Schedule a single message after ten minutes. |

Use [Frames.json](behaviors/Frames.json) for the first four time and observation examples. Use [ManualCounterFrames.json](behaviors/ManualCounterFrames.json) for ManualCounter and [SupplyCrateFrames.json](behaviors/SupplyCrateFrames.json) for SupplyCrate. These simulations use a synthetic city. They exercise the behavior runtime in isolation.
