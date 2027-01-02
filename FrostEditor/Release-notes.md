# FrostEditor 0.40.0 for Apple silicon

Build 99 · Preview for campaign authors · English and Spanish

## What's new

- Create an alternate campaign from **El último otoño · What If 0.3.4, revision v28**. FrostEditor checks all 201 campaign files before editing. Projects based on v27 still use their original v27 files.
- Export the campaign and the What If 1.3.0 selector together. An unchanged v28 export contains 210 files in a single `WhatIf/` folder, including both native adapters. The matching FrostFramework reader verifies signatures during loading.
- Players with the matching FrostFramework installed can extract the exported ZIP directly into `FrostFramework/Mods/` and start Frostpunk. The expansion card uses Spanish for Spanish players and English as the fallback for other languages.
- Standalone campaigns still use the main scenario selector. They work independently of What If. The Fall of Winterhome requires a reader that supports named Frostland map variations.

## Before you start

Use macOS 14 or later and Steam Frostpunk 1.6.1 for Mac. Have Apple Command Line Tools, Python 3.9 or later and FFmpeg available. Allow at least 5 GiB of free space for the local library. The game requires Rosetta on Apple silicon. Some scenarios require their original DLC.

1. Quit FrostEditor and Frostpunk. Back up your editor and projects before upgrading.
2. Extract the application from the ZIP into a writable folder. Keep your existing FrostEditor Cache next to it. Keep editable projects and backups outside the game's Mods folder.
3. Open FrostEditor, select Frostpunk.app if prompted and allow the local library to finish preparing. FFmpeg builds the cache. Blender is optional for terrain exchange. ImageMagick is needed for custom expansion covers.

## Create and test a campaign

**For a new story**, choose Create → Campaigns → Custom campaign. Start with A New Home and give the project a unique ID. Add the two-branch example, rehearse each choice, then check the Workshop and Book of Laws. Save and reopen the `.frostmod` project. Review the export summary, validate and select Export ZIP.

**To adapt What If**, use the original local beta and What If 1.3.0. Select the v28 reference in the campaign guide. If prompted to locate the beta, select the folder containing `mod.json`, `Campaigns/` and `Native/`. Save the variant as a separate project. Keep the original files available for future exports. The variant shares the beta's ID, so use a separate test profile to protect your original campaign and saves.

**For a play test**, extract the export into `FrostFramework/Mods/` and launch the game. For a What If variant, open Expansions to check the artwork and choose What If under Select Scenario to play. Check both choices, save and reload. Test every system you plan to support before sharing your ZIP.

## Reader compatibility and scope

Use FrostFramework 0.6 build 14 for macOS (ZIP SHA-256 prefix `068a962b`) with Frost162 1.0.1. The matching Windows x64 reader (ZIP SHA-256 prefix `a2fd8702`) targets Steam Frostpunk 1.6.2. Earlier packages with the same version number may use a different reader. The Windows edition of FrostEditor remains the separate 0.39.0 data editor.

The editor covers 57 template destinations. Twelve exercises stay local and T42 is view-only. File validation and offline composition checks do not establish gameplay balance, save compatibility or parity between the two games.

This preview has an ad hoc local signature. Apple has not notarized it. The editor ZIP excludes Frostpunk, your cache, FrostFramework, Frost162 and the original What If files.
