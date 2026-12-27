# Maps, entities and rendering

<!-- FrostLibrary topics: BinaryScenes, EntityTemplates, Rendering, Animation -->

## Scene format and placement

The 38 binary scenes in the macOS 1.6.1 reference set were decoded to end of file and re-encoded byte for byte. The reader tracks scene identity, group and layer structure, each entity's parent, template and type, and the entity body. It validates links before regeneration. Collision, visibility and pathfinding require separate checks after placement. [Scene reader](../../FrostEditor/Readers/scenes.py) · [Map application](../../FrostFramework/Developer/AppEntry/frostmaps.py)

Template and instance identities represent different parts of the scene. The template supplies reusable components. The instance supplies identity and state in a scene. Upgrading a structure can change its appearance or role while preserving the original instance. Treat that transition separately from creating a new building. [Entity template reader](../../FrostEditor/Readers/entities.py) · [Building resource preparation](../../FrostFramework/Developer/AppEntry/frostbuilding.py)

## Streets and extraction sites

FrostEditor 0.40.0 b72 on macOS checked **14 maps and 61 variants**. The distinction between an anchor and a plot matters when moving resources. Two mine positions can share one scene object, even though the editor can select either plot.

| Offline check | Result | What it means for a project |
| --- | --- | --- |
| Resources | 4,978 anchors include 156 deposits with 192 extraction plots. The 36 pairs bring the total to 5,014 editable positions before variant filtering. | A single moved plot stays in the project and simulation. **Move both** preserves the original spacing and moves the shared anchor. FrostMaps rejects an export with unresolved single-plot moves. |
| Streets | 22 reopened projects matched the framework reader across 748 segments and 670 nodes. | The six campaign maps each have a network. Each of the eight Endless maps shares one network between Endurance and Serenity, with a second for Builders. Streets require the original city center. |
| Objects | The framework read back 41,426 combinations from 27 in-memory ZIPs. Tests covered templates, transforms, sectors and layer masks. | The object filter depends on the selected variant. A static mesh supplies appearance. A working building also needs a compatible template. |

A New Home has two iron sites, three coal sites and two underground wood sites. The next play test needs to verify access to those sites, a House with residents and a new street, a decorative mesh, then saving, reloading and removal. Standard Endless and Builders each need their own test.

[3D view](../../FrostEditor/City3D.js) · [Placement tools](../../FrostEditor/Map.swift) · [Framework map reader](../../FrostFramework/Developer/AppEntry/frostmaps.py)

## Terrain, models and materials

FrostEditor reads original game data from the local installation and can preview terrain and models on macOS. An editable project can carry geometry or texture choices and a placement transform. Terrain shape, resource access and street geometry are distinct parts of a map. A successful export or rendered preview provides evidence about the files and rendering path. Use a test city for actual placement and travel. [FrostEditor](../../FrostEditor/) · [Terrain source](../../FrostFramework/Developer/AppEntry/frostterrain.py) · [Mesh source](../../FrostFramework/Developer/AppEntry/frostmesh.py)

The Blender import reads a terrain surface into a height field stored with the project. Offline tests covered an independent Endless city export. The 3D view samples the field at 512 × 512 for display while the source holds 4,096 × 4,096 heights. Visual detail, effects and lighting still need comparison in the game.

## Original 3D models

On 20 December, Bóreas 01, an original airship model, was exported through FrostEditor 0.22.0 and rendered in The Last Autumn with macOS r4.40. Liquid Engine loaded two mesh parts totaling 61,320 triangles with custom textures. The first experiment temporarily used the Dreadnought's resource references. In r4.41, Bóreas and a lighthouse loaded together under their own graphics identifiers. That test used static models. A separate r4.42 run in A New Home verified loading the two Bóreas parts and their custom color and material textures. A later snow-cover experiment passed Metal and offline composition checks across 14 maps. [Mesh and material processing](../../FrostFramework/Developer/AppEntry/frostmesh.py) · [Public account of the original model test](https://www.nexusmods.com/frostpunk/mods/18)

## Custom terrain and cities

The external FrostEditor can prepare terrain from a height map, place objects and export supported map changes. Historical development moved from editing an existing scene to exporting an independent FrostCity layout. In the Pass of the Dreadnought development series, a custom city loaded in Endurance and a later build played the Dreadnought animation. Two universal FrostCity exports later loaded in separate Windows sessions. [Windows sessions and format compatibility](tools.md#framework-and-platform-scope) · [City composition](../../FrostFramework/Developer/AppEntry/frostcity.py)

## In-game map editor

FrostMapEditor opens from the Frostpunk main menu on macOS. Development sessions tested terrain height, leveling, placement, movement, undo, project save and reopen, and loading an edited scene as a city in The Last Autumn. The public 0.4.0 installer generates six campaign layouts and 150 object entries from a local Steam copy. It passed installation, upgrade with backup, AUTO mounting and removal checks in an isolated game copy. The clean-install interactive test of that package remains open. The Windows edition exports edits for the next launch through its companion utility. [macOS editor and requirements](../../FrostFramework/Mods/FrostMapEditor/) · [Windows utility](../../FrostFramework/Windows/Utilities/Map/)

### Exchanging map revisions

A `.frostproject` carries a compatible layout and terrain between the two editors. The editable `.frostmod` retains the full project, including settings and custom assets. Generated revisions passed offline checks for all 14 scenes. The separate FrostMapEditor 0.4.0 selector accepted seven revisions for the six story maps, including two terrain heights for A New Home. Its selector excludes the eight Endless scenes. The next test is a complete round trip through the live editor and a reopened map. [Revision reader and writer](../../FrostEditor/MapExchange.swift)

## Lighting and animation

Static scene analysis distinguishes asset transforms, animation-driven motion and visual effects. An animation update can change a local position or orientation. Camera orientation, time of day and lighting can make the same mesh appear different between tools and gameplay. Compare matching scene, time and camera positions when testing a rendering change. [Animation and model handling in FrostEditor](../../FrostEditor/)

[Research library](README.md)
