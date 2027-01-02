# FrostEditor 0.40.0 for macOS · Build 99

FrostEditor is a standalone editor for the original Frostpunk. Build a mod in a project, try it in a simulated city, then export a ZIP for [FrostFramework](../FrostFramework/). The [Windows data editor](Windows/) remains at 0.39.0.

[Download the Apple silicon app](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/downloads/FrostEditor-0.40.0-macOS.zip) · [Verify the ZIP](../downloads/SHA256SUMS) · [Install FrostFramework](../docs/install.md) · [Screenshot gallery](../docs/gallery.md) · [Research and tests](../docs/research/)

## Build your first campaign

[English PDF](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/docs/campaigns/FrostEditor-Visual-Guide-EN.pdf) · [PDF en español](https://raw.githubusercontent.com/djxmaicolx/Frostpunk/main/docs/campaigns/FrostEditor-Guia-visual.pdf) · [Version requirements](../docs/campaigns/)

The guides match the Mac download above. Start on page 2 to write a decision with two outcomes, rehearse both branches and export the story. Page 9 shows how to adapt *The Last Autumn · What If* if you already have the original campaign and selector. See the [build 99 release notes](Release-notes.md) for what changed.

The new editor and reader passed offline checks. A full game test of this release is still pending on both operating systems. The Windows data editor does not include the Mac campaign screens.

## First launch

**Check compatibility first.** For campaign validation and export on Mac, use Frost162 1.0.1 with the [matching FrostFramework 0.6 build 14](../docs/install.md#frosteditor-on-macos). Its ZIP hash starts with `068a962b`. Earlier packages can share the same version number.

1. Use an Apple silicon Mac with macOS 14 or later and Steam Frostpunk 1.6.1 installed. Install Apple Command Line Tools with Python 3.9 or later and FFmpeg. Keep at least 5 GiB free for preparation.
2. Extract the application to a writable folder and keep the adjacent `FrostEditor Cache` folder with it. Back up existing projects before changing versions. The app has an ad hoc signature and is not notarized.
3. Open the app and select the Steam copy of `Frostpunk.app` if detection fails. Leave the game closed while the editor prepares the local assets. First launch takes longer because it reads the local game and generates models, previews and an index.
4. Choose English or Spanish in the editor. A fresh profile uses Spanish when it is your preferred system language and English otherwise. The editor keeps your previous choice.

The **Library** lists the resources prepared on this Mac. A clean Steam cache test indexed 5,923 files and 1,902 model previews. One snow reference (`ENV_Train_005 snow`) had no corresponding model data. The [extended reference catalog](../docs/research/interface.md#the-local-resource-library) contains additional historical and Steam entries. The download contains the reader and the editor's own assets. Game files, editable projects and the extended catalog stay on their original machines.

## Create and test a change

- **Production.** Create a project, choose a recipe and edit its inputs and outputs. The [Cookhouse walkthrough](../docs/gallery.md#a-cookhouse-rule) uses three raw food for seven rations. Simulate the low-stock warning, then verify production in a fresh city.
- **Blocks.** Choose the target before adding a rule. The [block catalog](packages/frost-blocks-core/) offers 55 templates, including seven for campaigns. Simulate a trigger against sample stocks, then apply the draft to the mod. A draft can remain separate from the exported revision.
- **Systems.** Inspect the field and the supported range, choose a value, then apply it to the active mod. The [149 entries](Build/Systems.json) are configuration recipes. A successful export still needs an in-game check.
- **Maps.** Inspect the selected variant in 3D. A pair of extraction plots may share a scene object. Moving just one plot can be saved in the project and tested in simulation. Move both for export. See [street and resource tests](../docs/research/maps.md#streets-and-extraction-sites) and [map exchange](../docs/research/maps.md#exchanging-map-revisions).
- **Campaigns.** Start from a supported scenario, review the starting conditions and follow each branch in the editor. The [campaign tests](../docs/research/campaigns.md#campaign-authoring) distinguish data export from a complete playthrough.

Before exporting, review the list of changes, apply wanted drafts, save the project and validate its current revision. Keep a backup before opening a project in an older editor. A scene placement can be removed independently of its source model.

Install only supported exports with the [matching macOS framework](../docs/install.md#frosteditor-on-macos). Some validation and export paths require that installation. Keep editor-only building profiles out of the game. Use a disposable city to check placement, behavior, save and reload, then remove the mod with the game closed.

## Rebuild on Mac

Close Frostpunk before compiling. Use Apple Command Line Tools, Python 3.12 and a checkout with the Mac ZIPs in `downloads/` and the Dreadnought model in `docs/atlas/data/`. Run these commands from the repository root. Choose an unused application path.

```sh
python3 -B FrostFramework/check.py
mkdir -p build
python3.12 -B FrostEditor/build.py --output "$PWD/build/FrostEditor-0.40.0.app"
codesign --verify --deep --strict build/FrostEditor-0.40.0.app
python3.12 -B FrostEditor/Build/audit_bundle.py build/FrostEditor-0.40.0.app
```

The [builder](build.py) compiles Swift, the thumbnail helper and the Lua behavior tools. It checks both release ZIPs against [pinned hashes](Build/framework_profile.py). The framework ZIP supplies the campaign reader, profiles and validators. The editor ZIP supplies the Creator model, textures, animation tracks, offline atlas, test modules, snow reader and the exact Blocks exporter used by this build. The standalone SDK has its own release cycle. The atlas model must match the public Dreadnought file after decompression.

The [bundle audit](Build/audit_bundle.py) verifies the resource inventory. The release includes the authoring status table and translated labels, so rebuilding requires no private research catalog. Interactive campaign tests still require a matching local game and prepared asset library. What If variant tests also require the original campaign and selector. Test an exported mod by extracting it into `FrostFramework/Mods/` with the game closed, then launch the game. Keep trial saves separate.

The [Windows builder](Windows/build.py) needs the [original b12 build input from Git history](https://github.com/djxmaicolx/Frostpunk/blob/441bc4e3d821d978760823a058b28586184a3db5/downloads/FrostFramework-0.6-b12-Windows.zip), a catalog generated from a compatible local game installation, Python and Zig. The [catalog reader](Readers/catalog_export.py) reads the game app selected with `FROSTPUNK_APP` and the prepared local index selected with `FROST_INDEX`. The two platforms use different native tools and limits.

[All downloads](../README.md#source-and-downloads)
