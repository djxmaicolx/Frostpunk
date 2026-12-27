# FrostEditor in pictures

[City views](#city-views) · [Streets](#streets-and-placement) · [Library](#finding-a-model) · [Rules](#a-cookhouse-rule) · [Events and trees](#events-and-trees) · [Project review](#before-export)

These 17 screenshots come from offline tests of **FrostEditor 0.40.0 for macOS, build 72**, on December 27, 2026. Select a picture to open it at full resolution. Some controls and game text appear in Spanish. The [gameplay test log](research/play-tests.md) records the changes observed in Frostpunk itself.

## City views

**The Fall of Winterhome** · Look for the Beacon balloon on the right. From above, the lights trace the streets all the way back to the Generator.

[![Overhead view of Winterhome with orange lights in the snow and a balloon above the eastern edge](images/editor/winterhome.jpg)](images/editor/winterhome.jpg)

**The Arks** · Follow the straight paths from the Generator to the Seedling Arks. Each building casts a long shadow across the snow.

[![Three paths run from the Generator to the Seedling Arks between steep cliffs](images/editor/the-arks.jpg)](images/editor/the-arks.jpg)

**The Refugees** · The same overhead view reveals a smaller camp with open ground between the streets. The editor previews [lighting and terrain](research/maps.md#lighting-and-animation). Shadows and placement can look different in the game.

[![The Generator at a junction of streets in the snow-covered Refugees camp](images/editor/the-refugees.jpg)](images/editor/the-refugees.jpg)

## Streets and placement

**A New Home** · Follow the blue line to the right of the Generator. The straight segment follows a radius until it meets an arc along a ring. Hide the grid to inspect the join against the snow.

| Drawing with the grid | The same streets with the grid hidden |
| --- | --- |
| [![A short arc meets the end of a blue street on the circular grid](images/editor/street-grid.png)](images/editor/street-grid.png) | [![The arc and radial street remain visible on the ground after drawing ends](images/editor/street-result.png)](images/editor/street-result.png) |

**The Last Autumn** · Here the grid centers on the shaft. A Tent footprint sits near the lower right edge. Colored markers identify resource positions. Some extraction sites share an object, so [check the pair before exporting](research/maps.md#streets-and-extraction-sites).

[![Resource markers and a Tent footprint around the construction shaft](images/editor/the-last-autumn.png)](images/editor/the-last-autumn.png)

**House** · In a close view, the curved base of the Generator gives a sense of scale. Check how the entrance faces the path before adding a second building.

[![A snow-covered House with three chimneys beside the curved base of the Generator](images/editor/house.jpg)](images/editor/house.jpg)

## Finding a model

Open **Library → Models** to move from the resource tree to the thumbnail grid. The first row shows a Generator, an Automaton, a Beacon and a Sawmill.

| Pick a resource type | Compare model previews |
| --- | --- |
| [![Resource tree with Models selected and groups for structures, ambience, nature and characters](images/editor/resource-tree.png)](images/editor/resource-tree.png) | [![Catalog filtered to Models with eight preview cards](images/editor/models.png)](images/editor/models.png) |

The test Mac had an [extended catalog](research/interface.md#the-local-resource-library) of 40,408 entries, including 1,937 model records. A fresh cache test produced 1,902 model previews from the local Steam installation. The app builds its own index on first launch.

## A Cookhouse rule

**1. Choose a task.** The Create screen opens on Buildings. Choose **Production** to edit a recipe or **Custom rules** to start with blocks.

[![The twelve tasks in Create with a guide to adding a separate House](images/editor/create.png)](images/editor/create.png)

**2. Set the recipe.** The draft changes normal rations from two raw food for four rations to three for seven. A separate rule checks the stockpile every hour and warns when raw food drops below 100.

[![Cookhouse recipe fields and a low-stock warning set to run every 60 minutes](images/editor/cookhouse.png)](images/editor/cookhouse.png)

**3. Inspect the canvas.** This is the starting state, with only **On mod start** on the canvas. Add the draft, inspect its blocks and try the warning in simulation. The [block guide](research/city.md#block-programs-and-project-review) explains how to apply the draft. Check actual production in a fresh city.

[![Empty block program with a start trigger, an action palette and the First Winter template](images/editor/blocks.png)](images/editor/blocks.png)

## Events and trees

**Survivors reach the city** · The middle panel previews the message that players see. The panel on the right groups the five conditions and the effect that opens the message.

[![Survivors reach the city with the event list, message preview and conditions](images/editor/survivors.png)](images/editor/survivors.png)

| Book of Laws | Technology tree |
| --- | --- |
| [![Radical Treatment and Sustain Life on the same Adaptation tile](images/editor/adaptation.png)](images/editor/adaptation.png) | [![Steam Hub selected on the Heating tab with research time visible](images/editor/steam-hub.png)](images/editor/steam-hub.png) |
| The Adaptation tile offers two alternatives, Radical Treatment and Sustain Life. | The Steam Hub panel shows its position in Heating and a research time of seven hours. |

## Before export

**Starting coal** · For A New Home on Easy, the field still reads **Unchanged**. Entering 600 leaves the original 60 in place until the author chooses **Apply to mod**.

[![Difficulty panel with 60 as the original value, 600 in the input and zero applied changes](images/editor/difficulty.png)](images/editor/difficulty.png)

**House cost** · In another project, the review lists three new buildings. The proposed wood cost for *Vivienda del puerto* rises from 35 to 50. The project still awaits validation. These are draft values, separate from the [costs measured in play](research/play-tests.md).

[![Three new building types under Test and Export with a change from 35 to 50 wood awaiting validation](images/editor/project-review.png)](images/editor/project-review.png)

[Open the editor guide](../FrostEditor/README.md#create-and-test-a-change) · [Try a five-wood Tent](gameplay.md#try-a-five-wood-tent) · [Browse example projects](../examples/)
