# FrostFramework

**Modding framework for Frostpunk 1.6.1 on macOS**
**Version 0.1.0 · Stable**

FrostFramework provides a shared foundation for mods and development tools in the original Frostpunk. It connects game startup, Lua scripting, native mod loading, an in-game status indicator and diagnostic logging.

After installation, FrostFramework starts when you open `Frostpunk.app`. Gameplay mods are installed separately in the framework's `Mods` folder.

[Nexus Mods](https://www.nexusmods.com/frostpunk/mods/18) · [Installation](#installation) · [Using mods](#using-mods) · [Developer reference](#developer-reference) · [Report an issue](https://github.com/djxmaicolx/Frostpunk-macOS/issues)

## Features

- **Automatic startup** through `Frostpunk.app`.
- **Lua integration** with FrostBridge and the FrostShell terminal connected to the active game session.
- **In-game status indicator** `FROST FRAMEWORK · READY` in the main menu and pause menu.
- **Native mod loading** from individual folders inside `FrostFramework/Mods`.
- **Compatibility and integrity checks** for the game, mod manifests, API versions, binary hashes and signatures.
- **Shared diagnostic log** covering startup, Lua output, mod activity, scene changes and shutdown.
- **Installation and removal tools** that preserve the original application and keep restoration records.

## Requirements

| Component | Requirement |
| --- | --- |
| Game | Frostpunk 1.6.1, Steam edition for macOS |
| Game architecture | x86_64. Rosetta is required on Apple silicon |
| Storage | Game and framework on an APFS volume |
| Tools | Apple Command Line Tools, including Clang and Python 3.9 or later |
| Python path | The installer uses `/usr/bin/python3` |
| Steam | Running when starting the game |

This release targets the native macOS game. Compatibility with other stores, game builds, Windows, Linux or CrossOver has not been established. The exact supported game identity is recorded in [Compatibility.json](../FrostFramework/Tools/Compatibility.json).

## Installation

1. Open the original game once, reach the main menu, then quit.
2. Extract the FrostFramework macOS distribution.
3. Place the `FrostFramework` folder directly beside `Frostpunk.app`, in the same game directory.
4. Open `FrostFramework/Install.command` and wait for confirmation.
5. With Steam running, open `Frostpunk.app` normally.
6. Terminal starts automatically. At the main menu, look for **FROST FRAMEWORK · READY**.

The distribution enables automatic startup and FrostBridge. A manually entered `-devconsole` launch option is not required.

### How installation handles the app

The installer preserves the original application under `FrostFramework/Runtime/Developer/AppEntry/Transactions` and prepares a locally signed working copy with an adapted entry point. The installed application bundle therefore differs from the original.

The working copy is locally signed and has not been notarized. macOS may request permission to open it. Keep the complete `FrostFramework` folder in place while the framework is installed.

See the included [installation notes](../FrostFramework/README.txt) for additional operational details.

## FrostShell and logs

FrostShell provides a terminal connected to the running game session. Enter Lua commands at its prompt or use its built-in commands.

| Command | Action |
| --- | --- |
| `:help` | Show available commands |
| `:quit` | Leave the shell while the game continues |

The framework interface is in English. Mods manage their own language, and the game's language setting is preserved.

The main log is stored here.

```text
FrostFramework/Logs/FrostFramework.log
```

It records launches, connection status, Lua messages, mod activity, scene changes, warnings and exits, retaining recent history.

For detailed diagnostics, create an empty `FrostFramework/Logs/Diagnostics.flag` file before starting the game. Remove the flag to return to the standard single-log mode. Review logs for personal information before sharing them.

## Using mods

1. Close Frostpunk.
2. Place each compatible mod in its own folder inside `FrostFramework/Mods`.
3. Check that `mod.json` and `mod.dylib` sit directly inside that mod folder. The folder name must match the manifest's `id`.
4. Start the game to load the mod.

To disable a mod, close the game and move its folder outside `Mods`. The change takes effect on the next launch.

FrostFramework can run with no gameplay mods installed. Native mods run inside the game process and can change saved games. Use a test city when trying a new mod.

## Updating and uninstalling

1. Close Frostpunk.
2. Run `FrostFramework/Uninstall.command`.
3. Wait for successful removal before moving, replacing or deleting the framework folder.

Uninstall the framework before updating or verifying the game through Steam. To install a newer framework version, complete removal first, then follow the installation steps with the new distribution.

If removal fails, keep the complete framework folder, including `Runtime`, so its restoration records remain available for recovery.

## Developer reference

The current native interface is **API v1 for city views**. The following files describe it.

- [Mod API contract](../FrostFramework/Developer/AppEntry/Native/ModAPI.h)
- [Native module loader](../FrostFramework/Developer/AppEntry/Native/ModLoader.m)
- [Mod discovery and validation](../FrostFramework/Developer/AppEntry/mods.py)

Mods must satisfy the framework's manifest, game identity, API and binary validation requirements. Mod loading occurs at startup. Hot reload and dependency resolution are not implemented in this version.

## Versioning

**0.1.0** is the public stable version. **r4.3** identifies the underlying internal runtime revision and remains in component manifests and compatibility checks.

## Support

Report problems through [GitHub Issues](https://github.com/djxmaicolx/Frostpunk-macOS/issues). Include the following details.

- Your macOS version and Mac architecture.
- The game version and store.
- The framework version and installed mods.
- Steps to reproduce the problem and the relevant error message.
- A relevant excerpt from `FrostFramework.log`, with personal information removed.

## Credits and notices

FrostFramework is an unofficial community project for Frostpunk by **11 bit studios**.

Bundled third-party components retain their original licenses and notices, including Josefin Sans and Apple's dyld interposition header. See [Notices.txt](../FrostFramework/Notices.txt) for the corresponding files and attribution.
