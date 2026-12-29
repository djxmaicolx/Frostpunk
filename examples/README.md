# Five mods to build from source

Each directory below contains a manifest and one JSON document. The [example packer](../sdk/pack_example.py) builds a ZIP and checks it with the macOS reader. It leaves the source files untouched. No game installation is needed for this step.

| Example | What to look for in a test |
| --- | --- |
| [BuildingBalance](BuildingBalance/Gameplay/Gameplay.json) | A Tent costs six wood and takes one hour. The same preset adjusts depot capacity, gathering and raw food output. Remove the separate five-wood preset first. |
| [InsulatedFrames](InsulatedFrames/Technologies/custom_tech.frosttree.json) | A Workshop tab offers Insulated Frames for 15 wood and four hours of research. The modifier sets the construction time factor to 0.85. |
| [ThermalCharter](ThermalCharter/Laws/hope_law.frosttree.json) | The Book of Laws gains a law with an 18-hour cooldown and a hope change of 0.15. |
| [ResourceRoads](ResourceRoads/Maps/resources_roads.frostdesign.json) | A resource moves in A New Home. A radial street meets an arc that crosses zero degrees. |
| [MenuLayout](MenuLayout/Menu/main_menu.frostmenu.json) | The main menu hides Continue and the custom scenario button. Load Game remains visible. Test this separately from other menu changes. |

## Build and try one example

From the repository root, run the following command with Python 3.9 or later. Choose a new output file.

```sh
python3 -B sdk/pack_example.py ThermalCharter ThermalCharter.zip
```

1. Install [FrostFramework 0.6 on macOS](../docs/install.md#macos--steam-frostpunk-161). For the optional update, follow the [Frost162 guide](../FrostFramework/Updates/Frost162/). Back up your saves. Close Frostpunk and FrostShell.
2. Place only the resulting ZIP in `FrostFramework/Mods`. Keep one copy of each mod ID. Start in AUTO mode.
3. For ThermalCharter, start a disposable A New Home city and check the new law, the change in hope and the wait until another law is available.
4. Quit and remove the ZIP. Start another fresh city to compare the original rules. Keep any saves made with the mod separate.

All five examples passed offline composition, mounting and restoration on the macOS profile with Frost162. Each still needs its own in-game test. The [gameplay test record](../docs/research/play-tests.md) distinguishes earlier measurements from these examples.

## Edit an example

Change the value in its JSON document and rerun the packer with a fresh output name. The packer updates the content hash inside the ZIP and validates the package structure. The game checks the actual fields, assets and conflicts during startup. The source verifier also checks the stored hashes in the example manifests.

For a smaller change, use the [standalone Tent preset](../docs/gameplay.md) or export a Lua script with the [SDK](../sdk/). The standalone preset and BuildingBalance both change the price of a Tent.
