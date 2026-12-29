FrostFramework 0.6 for Frostpunk 1.6.1 on Steam for macOS

For FrostCity/1 and FrostCity/2, close the game and FrostShell and put one
universal ZIP directly in Mods. Older extracted folders still work. Keep only
one copy. Remove the ZIP after exit to disable it. You can also use
single-mod data ZIPs directly. Archive budgets depend on physical memory.
Extract multi-mod packs and native modules. Do not install editor-only dev1 files.
At startup the loader checks the scene against the SHA-256 in mod.json and validates
its structure. Use trusted mods. The checksum does not authenticate the author.
Use Frost162 for the Mac terrain and update textures.
Cross-platform data bundles use framework >=0.5 and gameVersion 1.6.1.
Windows validates its Steam 1.6.2 originals separately. Native code needs a platform build.
Use a new Endurance game and only one map at a time.

Menu/*.frostmenu.json (experimental). One layout per session. Supports native
button placement, labels and Spanish text edits. A custom item without a target
is decorative. Other mods owning the same main panel cannot be combined.

Custom city terrain (experimental) uses one declared Maps/*.frostterrain per session.
It changes the initial surface for every variant sharing those resources, including
the paired campaign or Endless map. Use a fresh test city. Construction, collision,
weather transitions and object elevation are separate. Remove the mod after exit.

Optional Snow_<uuid>.json adds a static snow cap per model. The same cover appears in every season. Weather and terrain remain unchanged.

Static models use independent template IDs and textures. Test in new cities only. Resource budgets depend on available physical memory. Use one design per map.

FrostMaps temporarily applies steel textures and neutral material settings to both original dreadnought meshes when the object is enabled. This can also affect the Winterhome sequence during that session. Test in a new city. Keep saves from this test separate.

GAME UPDATES (AUTO)
Startup order is FrostFramework, updates, then Mods. Put each extracted, trusted
FrostUpdate/1 or FrostUpdate/2 package in updates/<id>/update.json. Official and community
packages use the same rules. Version 2 also supports verified local .bin members for templates and textures, and new translation keys. This folder accepts data only. Steam installers,
executables and raw game archives are not supported. The framework updater
preserves this folder. Rename a package directory to <id>.disabled after exit
to disable it. The game version is unchanged.
Use a clean install with Frost162 1.0.1 for macOS. Back up saves and mods.
Extract v1.6.2 into updates so that updates/v1.6.2/update.json exists.
Keep only one active copy. Do not merge previous folders.
A valid update.sig identifies the team or a third party in the log. Unsigned
data packages are also allowed. A damaged signature stops loading.
Updates are checked in ascending order, then by ID. Conflicting updates or
invalid data stop startup with a diagnostic. Update resources win over mod
replacements. Translations reserve individual keys. Other mod keys survive.
This applies to managed data. Native code and Lua are not sandboxed.
See Logs/FrostFramework.log for Updates and Gameplay session records.

MOD FOLDERS
Quit the game and FrostShell. Extract each folder in the FrostEditor ZIP
directly into FrostFramework/Mods. Keep the folder name and mod.json together.
For example, Mods/my_city/mod.json lists the SHA-256 of each active file
under Assets, Gameplay, Maps, Laws, Events, Technologies, Campaigns or Native.
Only declared files are loaded. Never install a second copy in global Maps.
Rename the entire folder to my_city.disabled or move it out to remove all
its contributions on next launch. Check dependent mods first. Saved changes
may persist. Use trusted native modules only. Legacy layouts still work.
A missing dependency, conflict or invalid content can prevent startup.

STARTUP
If the FrostShell startup check times out, the launcher waits up to 20
more seconds for the same response. It never repeats the command.
On exit and next launch it can also confirm that check from the saved
session. Unverified requests stay pending for review.

DEVELOPMENT BUILD
AUTO supports an optional five-point workshop curve. Existing plans retain
their original research rates.
City HUD v2 supports compact panels and non-modal camera controls.
FrostUI v4 composes separate city HUD branches for multiple mods.
Mods can declare cityHUD without adding a main menu entry. Existing
FrostUI v1-v3 menus remain supported. In-game verification is pending.
AUTO manages the optional textures-s3_001 and templates_001 resource pairs
in Repository. Remove the mod and launch once with this build to retire its
resources before reverting to an older framework.

LAWS, RESEARCH AND EVENTS
Older loose .frosttree.json files are still supported in Maps.
AUTO combines them with compatible maps and gameplay. A duplicate target
or a circular prerequisite blocks startup. Use one project per target.
Changes affect the base trees, with optional campaign starting states.
Custom text uses the same wording in Spanish and English. Test in a new
city. Move the file out of Maps after quitting to disable it. New entries
and custom tabs still need in-game verification.

LONG SESSIONS
ConsoleOutput.html snapshots stream in blocks of 1 MiB, up to 8 GiB each.
A larger file or insufficient free space skips the snapshot and is logged.
The game manages its own HTML file. Save a copy before the next launch
if you need the original. Session snapshots are temporary by default.

MAC SETUP
Use Terminal with Apple Command Line Tools and Python 3.9 or later.
If needed, run xcode-select --install first. Apple silicon also needs Rosetta.
The installer builds FrostAppEntry and RegisterApp from C, signs both locally
and builds Behaviors.a from the bundled Lua 5.4.8 and host sources.
Only the three Bridge commands need execute permission among the scripts.
The installer sets it after verification. No sudo is needed.

INSTALL
1. Open the original Steam game once, reach the main menu, then quit.
2. Place FrostFramework next to Frostpunk.app on an APFS volume.
3. In Terminal, change to the folder containing Frostpunk.app and run
   python3 -I -B FrostFramework/Tools/setup.py install
4. Wait for confirmation. Open Frostpunk.app with Steam running.
   At the main menu, look for FROST FRAMEWORK · READY.

The installer creates the Repository bootstrap files from the local Steam
copy of GameMain.lua. Updates preserve this pair. The app is signed locally
and has not been notarized. macOS may ask for permission.

UPDATE
1. Quit Frostpunk and FrostShell. Leave the installed folder in place.
2. Extract this ZIP in a separate empty folder outside the game.
   Never overwrite an installed FrostFramework with an extracted copy.
3. In Terminal, change to that separate folder and run
   python3 -I -B FrostFramework/Tools/setup.py update
4. Wait for "Updated and verified" or "Already up to date".
   Keep your mods and original backup. Update each mod separately.
If interrupted, keep both folders and repeat the same update command.
An unfinished installation needs recovery before it can be updated.

IF INSTALLATION STOPS
Keep Frostpunk closed. Check Logs/FrostFramework.log.
If macOS reports malware, stop. Do not disable system protections.
For pending registration, resolve the reported problem and repeat the install
command from the game folder. It verifies both apps and reuses the backup.
To cancel pending registration, follow UNINSTALL below. Keep Runtime intact.

MODS
Quit the game. Extract a trusted mod into FrostFramework/Mods. For example,
FrostFramework/Mods/FrostTrainer/mod.json should sit next to mod.dylib.
Compatible mods load on the next launch. Move a mod folder out to disable it.
In AUTO mode, compatible mainMenu entries are composed locally at startup.
Remove the mod folder and launch again to retire its menu entries. Keep
Repository for the framework. Third-party template conflicts are logged.
Native mods run inside the game and can change saved games. Use a test city.

LUA CONTENT API
After CONTENT_READY, scripts can use FFCore.get("FrostAssets") and the
FrostUI, FrostLaws, FrostTech, FrostScenarios, FrostBuildings and
FrostEconomy components. All expose
list() and get(id). The macOS 1.6.1 catalog holds references only.
tile(), selector() and plan() build and validate local descriptions.
FrostBuildings and FrostEconomy share a local preview. Use modify() to
describe a change, apply(modId, batch) to replace that mod's proposals,
preview(id) to inspect the result and remove(modId) to withdraw the batch.
These operations do not change game data, unlock content or modify saves.

FROSTMAPS · EXPERIMENTAL
FrostEditor 0.24.0 exports opaque static models with an optional BC3 material.
Keep Static_<id>.mesh, Albedo_<id>.dds and any Material_<id>.dds together
under Assets. The material uses R roughness, G normal Y, B metalness and
A normal X. Keep all mip levels. Legacy albedo-only bundles remain supported.
Use Project export in FrostEditor. For legacy loose files only,
copy one .frostdesign.json or .frostmap.json per original scene into Maps.
Append .disabled after .json or move it out to deactivate. Use AUTO and
start a new test city in the original scenario. Saves may retain changes.
Designs support existing landmarks, resource moves, boundaries, blockers,
selected objects and campaign settings. Use the matching scenario and
a supported temperature. Shared settings may affect other scenarios.
Object placement, radial sectors and automatic building plots are estimates.
FrostEditor 0.7.0 adds optional polar sectors for 13 buildings. AUTO checks
position, angle, ring depth, original streets, selected resource piles and
occupied sectors. The Last Autumn starts at ring 6
(radius 50) unless the building sets its own minimum, as Gathering Post does.
Legacy placements keep their transforms and report legacyReserved in Maps.
Use the original center for radial streets and arcs on all 14 maps.
In Endless, Endurance and Serenity share the standard street network.
Builders uses its own network. Without a mode the standard network is used.
Keep Endless starting settings at their defaults. Use the same mode in game.
Resource moves apply to all variants in which the original point appears.
AUTO splits junctions and rebuilds the scene street network before loading.
Street contact estimates do not prove access. Check a fresh test city.
A goal marker does not create a mission. See markers in the Maps log.
Unsupported active assets, quantities, rules and conflicts block startup.
See Logs/FrostFramework.log. PREPARED confirms temporary files only.
AUTO restores the overlays on exit. In-game verification is pending.

GAMEPLAY PRESETS · EXPERIMENTAL
Extract each gameplay mod folder into Mods. Keep its name unchanged.
AUTO validates mod.json, Gameplay.json, versions, dependencies and fields.
Rename a folder from my_mod to my_mod.disabled to turn it off. Remove the
.disabled suffix to turn it back on. Move the folder out to uninstall.
Close Frostpunk and FrostShell first. Legacy Mods/Gameplay.json remains
supported alongside folders. Conflicts block startup. Remove or disable one
of the conflicting mods while the game is closed and check the log.
The original profile remains compatible. The extended profile adds research,
production, coal consumption, storage and evacuation parameters. An AUTO
session without active entries logs NO_ACTIVE_PLAN.
Only entries with enabled set to true take effect. Changes apply to base
resources across cities. Use a disposable test city. Saved changes to a city
may persist after removal. Never change files while the game is running.
AUTO merges gameplay with the HUD and bootstrap in the first numbered
containers and restores the original pairs on exit. An interrupted launch is recovered at the next start. If recovery
is blocked, preserve Runtime/GameplaySession and Repository for diagnosis.
A rejected preset blocks AUTO before launch. Moving the legacy file out of Mods
only disables the legacy presets. MANUAL skips these presets.

TERMINAL AND LOGS
Use :help in FrostShell to list commands. Type :quit to leave the shell
while the game continues. The framework uses English. Mods choose their
own language. The game language stays unchanged.

Logs/FrostFramework.log records launches, connection status, Lua messages,
mods, scene changes, warnings and exits. It retains recent history. For
detailed diagnostics, create an empty Logs/Diagnostics.flag before startup.
Remove the flag to return to the single log. Check logs for private data
before sharing them.

UNINSTALL
Quit the game and FrostShell. From the game folder, run
   python3 -I -B FrostFramework/Tools/setup.py remove
Wait for confirmation
before moving or deleting FrostFramework. Do this before updating or
verifying game files with Steam.

The installer keeps the original Frostpunk.app in Runtime/Developer/AppEntry/
Transactions and prepares a locally signed copy. It links Repository to the
11 bit settings and places steam_appid.txt next to the game. Keep the entire
folder in place until removal succeeds. If removal fails, keep it for recovery.

FrostCity/2 supports a rigid mesh effect for Paso del Acorazado. Use a new Endurance city for testing. FrostCity/1 remains supported.

BEHAVIORS API 1 · EXPERIMENTAL · macOS build 2
Select a tracked building to focus its behavior panel. The original building
panel stays available. Use the BEHAVIORS tab for manual access. Check
[FFBEHAVIOR] SELECT, FOCUS, INPUT, STOCK and BLOCKED in Logs/FrostFramework.log.
When restoring a checkpoint, Runtime/Behaviors/reload.json captures the first
restored sample. Check its run, city and clock before comparing states.
Extract the bundle folder into Mods. Keep mod.json and Behaviors/main.json together.
Only install trusted packages. The optional runtime uses a private Lua 5.4.8 VM.
See Developer/AppEntry/Native/LICENSE-Lua.txt. No developer tools beyond those
already required for AUTO are needed. Do not mix with FrostMultiplayer.
Use a disposable city. Inspect Runtime/Behaviors/latest.json after a test.
Checkpoints are separate from Steam saves and may differ between save branches.
Move the mod folder out of Mods with the game closed to disable it.
Keep mods that supply map assets installed when loading cities that need them.

Experimental building profile MacHome/1 requires macOS 0.6 build 2 and
Frost162 1.0.0. Start a new disposable A New Home game. Only one bundle
using this profile can be active. It adds one Technology menu entry using
the first declared template. Avoid loading cities created with other
versions of this bundle. This profile has only been tested offline.

EARLY NATIVE MODS ON MACOS
Only install native code from authors you trust. It runs with your permissions.
For a signed early native mod, verify the author's public key independently
and copy it once to FrostFramework/Runtime/NativeTrust/<mod-id>.pem, using
the id in mod.json. Create NativeTrust if needed. Never copy a private key.
Keep one key per mod. Updates signed by the same key need only the mod folder.
To revoke this permission remove the public key and move the mod out of Mods.
Unsigned legacy builds remain subject to the original compatibility list.
Regular native mods and data packs do not require this step.
