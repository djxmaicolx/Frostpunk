# Maps, entities and rendering

<!-- FrostLibrary topics: BinaryScenes, EntityTemplates, Rendering, Animation -->

## Scene format and placement

The 38 binary scenes in the macOS 1.6.1 reference set were decoded to end of file and re-encoded byte for byte. The reader tracks scene identity, group and layer structure, each entity's parent, template and type, and the entity body. It validates links before regeneration. Collision, visibility and pathfinding require separate checks after placement. [Scene reader](../../FrostEditor/Readers/scenes.py) · [Map application](../../FrostFramework/Developer/AppEntry/frostmaps.py)

Template and instance identities represent different parts of the scene. The template supplies reusable components. The instance supplies identity and state in a scene. Upgrading a structure can change its appearance or role while preserving the original instance. Treat that transition separately from creating a new building. [Entity template reader](../../FrostEditor/Readers/entities.py) · [Building resource preparation](../../FrostFramework/Developer/AppEntry/frostbuilding.py)

## Terrain, models and materials

FrostEditor reads original game data from the local installation and can preview terrain and models on macOS. An editable project can carry geometry or texture choices and a placement transform. Terrain shape, resource access and street geometry are distinct parts of a map. A successful export or rendered preview provides evidence about the files and rendering path. Use a test city for actual placement and travel. [FrostEditor](../../FrostEditor/) · [Terrain source](../../FrostFramework/Developer/AppEntry/frostterrain.py) · [Mesh source](../../FrostFramework/Developer/AppEntry/frostmesh.py)

The map editor on macOS generates six campaign layouts and 150 construction and object entries using Steam files. Its installer verifies scene and texture data and signs the local module. The public release was checked through installation, backup and AUTO mounting in an isolated game copy. Live testing of that release remains separate from the earlier map-editing sessions. [FrostMapEditor](../../FrostFramework/Mods/FrostMapEditor/)

## Lighting and animation

Static scene analysis distinguishes asset transforms, animation-driven motion and visual effects. An animation update can change a local position or orientation. Camera orientation, time of day and lighting can make the same mesh appear different between tools and gameplay. Compare matching scene, time and camera positions when testing a rendering change. [Animation and model handling in FrostEditor](../../FrostEditor/)

[Research library](README.md)
