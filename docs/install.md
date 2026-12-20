# Install the r4.35 development preview

Use the Steam edition of Frostpunk 1.6.1 for macOS, an APFS game volume, Apple Command Line Tools with Clang and `/usr/bin/python3` 3.9 or later, and Rosetta on Apple silicon. The game runs as x86_64. This build is locally signed and has no Apple notarization. Leave macOS protections enabled. Stop if the system reports malware.

## Before installing

Back up saves. Use a disposable city for testing. Download the [framework ZIP and checksums](../downloads/) and any desired mod ZIPs. If you have all four packages, run `shasum -a 256 -c SHA256SUMS` in their download directory. For one package run `shasum -a 256` followed by its file name and compare the entire digest with [SHA256SUMS](../downloads/SHA256SUMS).

Use a clean installation for this English preview. If an earlier framework is installed, quit Frostpunk and FrostShell and run that installation's `Uninstall.command`. Wait for successful restoration before moving its folder aside. Keep its backups. Never overlay this ZIP on another installation, including a different build labelled r4.35. Use the folder extracted from the downloaded ZIP. The [source tree](../FrostFramework/) contains only part of the runtime.

### What about Update.command?

The updater checks specific package fingerprints from r4.13 through r4.34. The previous public r4.21 ZIP has a different fingerprint. Use the clean installation steps above when upgrading from that download. A matching version number alone cannot establish compatibility. For a supported update within the same distribution, leave the installed folder in place and run `Update.command` from the newly extracted package with the game and shell closed. Keep both folders if interrupted. Update each mod separately. When switching to this English preview, follow the clean installation steps above.

## Start the framework

1. Launch the unmodified game once, reach the main menu and quit.
2. Extract the framework ZIP. Put the resulting `FrostFramework` directory directly beside `Frostpunk.app`.
3. Open `FrostFramework/Install.command`. Wait for confirmation. Keep Steam running and open `Frostpunk.app` normally.
4. Look for **FROST FRAMEWORK · READY** in the main menu. FrostShell opens in Terminal. Use `:help` for commands and `:quit` to leave the shell.
5. Quit the game before adding mods. Install one at a time and check each in a new test city.

The installer preserves the original application in `Runtime/Developer/AppEntry/Transactions` and prepares a locally signed working copy with an adapted entry point. It also links the framework repository to the game settings and places `steam_appid.txt` beside the game. The installed bundle changes. Users do not need to distribute or overwrite the base game archives to share a preset.

During installation, the framework reads the startup script from your local Steam files, verifies its fingerprint and creates the startup files in the framework’s own Repository directory. Leave the base archives intact.

## Add a mod

Quit Frostpunk and FrostShell first. For a combined mod, extract the folder so that its manifest is at `FrostFramework/Mods/<id>/mod.json`. Keep the subfolders and their contents together. The manifest lists the expected hashes for gameplay, maps, laws, technologies, events and campaign changes. Avoid installing duplicate changes in the global Maps folder.

To disable a combined mod, rename its folder to `<id>.disabled` with the game closed. Check dependencies first. Start a new test city to verify changes. Existing saves can retain earlier changes.

In Endless Mode, choose the same map and mode the mod targets. Endurance and Serenity share a street network. Builders uses a separate one. A successful preparation check does not guarantee that residents can reach every building.

| Package | Location under FrostFramework | First check |
| --- | --- | --- |
| [Tent test](gameplay.md) | `Mods/Gameplay.json` | People → Tent costs five wood |
| FrostTrainer | `Mods/FrostTrainer/` | Click the hammer under Settings |
| [FrostTrace](trace.md) | `Mods/FrostTrace/` | Set a private capture path before launching |
| [FrostMultiplayer](multiplayer.md) | `Mods/FrostMultiplayer/` | Browse Multiplayer without connecting |

For a native mod, `mod.json` and `mod.dylib` go directly in the folder named for the mod. Native code runs inside the game. Install only trusted packages. The loader checks identity, API, binary hash and signature. These checks do not establish that the code is safe. Leave the ZIP outside Mods.

FrostTrainer supports resource adjustments, Hope or Motivation, and separate research and gathering controls. Set both rates back to ×1 before saving if you want normal rates. Its interface follows Steam's Spanish setting and defaults to English for other languages.

## Recovery and removal

Move an unwanted mod or preset outside Mods with the game closed. Launch once in AUTO to retire its interface resources, then quit. For full removal, run `Uninstall.command` and wait for confirmation. Do this before verifying or updating the game through Steam. Keep the whole framework directory, including Runtime and Repository, if any step fails.

Check `FrostFramework/Logs/FrostFramework.log` locally. For support, describe the version, scenario, steps and error code. Omit names, addresses, identifiers, save files, captures and raw logs.

[Back to the project](../README.md)
