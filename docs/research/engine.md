# Engine and resource formats

<!-- FrostLibrary topics: Corpus, ConfigurationAtlas, EngineLifecycle, NativeAnalysis, NativeIntegration, EventsAndLifetime, LuaAPI, VFS, CrashDiagnostics, Provenance, Installation -->

## From game files to evidence

The archive readers link resource IDs to local files. The configuration atlas follows typed properties and reconstructs the recorded 395 configuration members byte for byte, including variants in historical data archives. Templates, localization and other auxiliary formats have their own denominators. A reconstructed value can still have several runtime consumers, so a change needs a separate scenario test. [Archive reader](../../FrostEditor/Readers/frostarchive.py) · [Typed configuration reader](../../FrostEditor/Readers/atlas.py)

Static native analysis located 200 classes, 5,927 associated methods and all 955 expected entry points. Registration identifies where a system belongs. Direct calls or receiver relationships narrow the execution paths. Runtime samples can establish that a specific path ran in a recorded session. Addresses and layouts depend on the inspected binary. [System catalog](systems.md)

## Startup and events

The inspected macOS loop dispatches input, updates game state and renders. Initialization and shutdown have distinct phases, so discovering a registration does not establish that its object exists in the main menu or remains alive after leaving a city. The event model keeps sender and receiver bookkeeping. A native mod needs to release its registrations when a city or menu object is retired. [Lifecycle manager](../../FrostFramework/Core/LifecycleManager.lua) · [Native mod loader](../../FrostFramework/Developer/AppEntry/Native/ModLoader.m)

The macOS AppEntry path verifies the configured game and framework, prepares an isolated resource plan and lets AUTO compose the active mods at launch. Restoration is part of the installation and session lifecycle. On Windows the host and adapter have separate integration code and validation. [AUTO startup](../../FrostFramework/Developer/AppEntry/auto_start.py) · [Windows host](../../FrostFramework/Windows/) · [Installation](../install.md)

## How the macOS entry point works

Liquid Engine mounts `~/Library/Application Support/11bitstudios/Frostpunk/` as `project`. In the first local tests on 8 December, the engine loaded a Lua file from that mount and read a changed version when the file was executed again during the same session. During the normal startup sequence, the game already loads `scripts/gamemain.lua` from its `common` resources.

On 9 December, a Finder startup verified that the engine follows the `Repository` field in the user configuration file `config.bin` to an external archive directory. Liquid read a `common_001.dat` and `common_001.idx` supplement there. The supplement supplied the startup script with one additional call to `gLua:ExecuteFile("FrostFramework/Bootstrap/entry", "project")`. Two startup passes were observed. The bootstrap guard initialized the core once. The historical validation copy matched its 3,801-entry application inventory after startup. [Configuration reader](../../FrostFramework/Tools/repository_config.py) · [Supplement generator](../../FrostFramework/Tools/frostinstall.py) · [Bootstrap](../../FrostFramework/Bootstrap/entry.lua)

The current installer generates that supplement from the locally installed Steam resources. It sets `Repository` to the framework's resource directory and creates a link from the user-data directory so that `project/FrostFramework` resolves to the local framework. AppEntry prepares the session, while the Lua bootstrap starts the core and its content APIs inside the engine. A recovery journal tracks the settings and resources managed by the installer. [Installation](../install.md) · [Lua loader](../../FrostFramework/loader.lua) · [Session resource preparation](../../FrostFramework/Developer/AppEntry/gameplay_resources.py)

## Archives and Lua

A resource index maps IDs to byte ranges in a data archive. In the Tent case the game used the first numbered supplement on the tested build, so the framework had to combine HUD and template changes before launch. The [cost experiment](../progress.md#why-the-first-cost-test-failed) documents the resulting price and inventory deduction. [Resource composer](../../FrostFramework/Developer/AppEntry/gameplay_resources.py)

Static analysis identified 704 distinct Lua–C++ bridges across 712 registration sites. A registered bridge identifies a route into the engine. Availability still depends on the loaded scene, the lifecycle of the target and the types accepted by that binding. Start authoring with the framework registry and the public SDK. [Gameplay examples](../../examples/) · [Lua content registry](../../FrostFramework/Core/Content.lua)

## Combining mods on macOS

The [session composer](../../FrostFramework/Developer/AppEntry/session_composer.py) collects changes to updates, gameplay content, the world, campaigns and menus in memory. Each mod claims a resource, a key or a byte range. Compatible changes share the first numbered supplement for each archive family. A conflicting claim reports `MOD_CONFLICT` with the affected domain, key and both owners. That error identifies the pair to review before another launch.

An offline test with Frost162 1.0.0 enabled exercised all **149 experimental configuration templates**. Seven had previously overlapped the update. The reader now checks the original 1.6.1 input before applying supported changes to the updated data. A combined project grouped the 149 changes into 70 resources. The result establishes composition for those inputs. The gameplay effect of each change needs separate testing.

The macOS framework sizes its resource budgets according to physical memory. Capacity tests included a set of 66 packages, one with 65 dependencies and a five-domain composition with more than 144 MiB of textures. These were isolated tests. The [recorded game session](play-tests.md#building-materials-after-a-reload) exercised a smaller selection of mods.

## Diagnostics and provenance

Correlate a crash report with the actual capture time, game build, session state and the last confirmed lifecycle event. Report filename time and the transfer order of logs may differ from the event time. An aligned timeline supports diagnosis. Establishing causality requires a tied code path or a controlled reproduction.

The report dates distinguish game builds, framework releases and later analysis of the same recording. Locally generated caches and repackaged copies derive from the same observation and count once. Research indices and game-data verification serve separate purposes from the packages a player installs. [Coverage methodology](../progress.md) · [Check the public packages](../../FrostFramework/README.md#verify-the-published-files)

[Research library](README.md)
