# Maps, entities and rendering

<!-- FrostLibrary topics: BinaryScenes, EntityTemplates, Rendering, Animation -->

## Scene format and placement

I decoded the 38 binary scenes in my macOS 1.6.1 reference set to end of file and re-encoded them byte for byte. The reader tracks scene identity, group and layer structure, each entity's parent, template and type, and the entity body. It validates links before regeneration. Collision, visibility and pathfinding require separate checks after placement. [Scene reader](../../FrostEditor/Readers/scenes.py) · [Map application](../../FrostFramework/Developer/AppEntry/frostmaps.py)

Template and instance identities represent different parts of the scene. The template supplies reusable components. The instance supplies identity and state in a scene. Upgrading a structure can change its appearance or role while preserving the original instance. Treat that transition separately from creating a new building. [Entity template reader](../../FrostEditor/Readers/entities.py) · [Building resource preparation](../../FrostFramework/Developer/AppEntry/frostbuilding.py)

## Terrain, models and materials

FrostEditor reads original game data from the local installation and can preview terrain and models on macOS. An editable project can carry geometry or texture choices and a placement transform. Terrain shape, resource access and street geometry are distinct parts of a map. A successful export or rendered preview provides evidence about the files and rendering path. Use a test city for actual placement and travel. [FrostEditor](../../FrostEditor/) · [Terrain source](../../FrostFramework/Developer/AppEntry/frostterrain.py) · [Mesh source](../../FrostFramework/Developer/AppEntry/frostmesh.py)

## Original 3D models

On 20 December, I exported my original airship Bóreas 01 through FrostEditor 0.22.0 and saw it render in The Last Autumn with macOS r4.40. Liquid Engine loaded two mesh parts totaling 61,320 triangles with custom textures. In my first experiment, I temporarily used the Dreadnought's resource references. In r4.41, I loaded Bóreas and a lighthouse together as static models under their own graphics identifiers. I verified the two Bóreas parts and their custom color and material textures in a separate r4.42 run in A New Home. I later checked a snow-cover experiment in Metal and composed it offline across 14 maps. [Mesh and material processing](../../FrostFramework/Developer/AppEntry/frostmesh.py) · [Public account of the original model test](https://www.nexusmods.com/frostpunk/mods/18)

## Custom terrain and cities

The external FrostEditor can prepare terrain from a height map, place objects and export supported map changes. Historical development moved from editing an existing scene to exporting an independent FrostCity layout. In the Pass of the Dreadnought development series, a custom city loaded in Endurance and a later build played the Dreadnought animation. Two universal FrostCity exports later loaded in separate Windows sessions. [Windows sessions and format compatibility](tools.md#framework-and-platform-scope) · [City composition](../../FrostFramework/Developer/AppEntry/frostcity.py)

## In-game map editor

FrostMapEditor opens from the Frostpunk main menu on macOS. In my development sessions, I changed and leveled terrain, placed and moved objects, undid edits, saved and reopened a project, and loaded my edited scene as a city in The Last Autumn. The public 0.4.0 installer generates six campaign layouts and 150 object entries from a local Steam copy. I verified installation, upgrade with backup, AUTO mounting and removal in an isolated game copy. The clean-install interactive test of that package remains open. The Windows edition exports edits for the next launch through its companion utility. [macOS editor and requirements](../../FrostFramework/Mods/FrostMapEditor/) · [Windows utility](../../FrostFramework/Windows/Utilities/Map/)

## Lighting and animation

Static scene analysis distinguishes asset transforms, animation-driven motion and visual effects. An animation update can change a local position or orientation. Camera orientation, time of day and lighting can make the same mesh appear different between tools and gameplay. Compare matching scene, time and camera positions when testing a rendering change. [Animation and model handling in FrostEditor](../../FrostEditor/)

[Research library](README.md)
