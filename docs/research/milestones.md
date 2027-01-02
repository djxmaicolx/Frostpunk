# Frostpunk modding milestones

This record follows the original Steam edition of Frostpunk and distinguishes public downloads from the development versions that established each result. The 27 December 2026 review covers FrostFramework 0.6 and FrostEditor 0.40.0 on macOS. FrostMapEditor remains at 0.4.0 for macOS. Windows packages retain their earlier experimental versions. See the [current downloads](../../README.md#source-and-downloads) and the [research library](README.md) for all 52 research topics and the 200-system catalog.

## 25–27 December 2026

| Area | Result | Evidence |
| --- | --- | --- |
| FrostLibrary 2.0 | The system review added seven specific results and seven areas with a mod change. The new inventory tracks 58 capabilities across eight areas. | The scored review covered 92 sessions. The index now holds 101. [Coverage and counts](../progress.md) |
| FrostFramework 0.6 on macOS | One session can combine updates, gameplay data, world changes, campaigns and menus. The loader detects overlapping edits and prepares one supplement per archive family. | All 149 configuration templates passed offline with Frost162 enabled. A separate [day-one game test](play-tests.md#building-materials-after-a-reload) verified counters, a reload, menu switching and clean exit. |
| Campaigns and blocks | Five campaign bases, branching events and a native block editor with 55 templates passed local checks. The authoring review separates applied changes from drafts. | [Campaign examples](campaigns.md#campaign-authoring) and [program tests](city.md#block-programs-and-project-review) explain which exports still need play tests. |
| FrostEditor 0.40.0 on macOS | The 3D editor distinguishes 192 extraction plots and supports radial streets and arcs. The bilingual resource library indexed 40,408 entries on the reference installation. | Offline checks covered [22 street networks and 61 map variants](maps.md#streets-and-extraction-sites), [map exchange](maps.md#exchanging-map-revisions) and [library navigation](interface.md#the-local-resource-library). |

## Startup, configuration and mod loading

| Period | Result | Evidence |
| --- | --- | --- |
| 8 December | Liquid Engine mounted the macOS user-data directory as `project`. The Lua runtime read an external script there and picked up a changed version during the same session when asked to execute it again. A city experiment exercised the resource API. | Observed in the macOS 1.6.1 development copy. [Startup and Lua](engine.md#how-the-macos-entry-point-works) |
| 9 December | The game's `Repository` configuration field enabled a separate archive location. A numbered `common` supplement supplied the GameMain entry that loaded the framework through `project`. Two entries initialized one core. FrostBridge separately demonstrated a session-scoped command and restoration of the original callback on stop. | Observed at Finder startup. An inventory audit matched 3,801 application entries in that historical copy. [Engine notes](engine.md#how-the-macos-entry-point-works) |
| First public framework | AppEntry, FrostShell, native mod discovery, an in-game readiness indicator and reversible installation shipped for macOS. | [Initial repository revision](https://github.com/djxmaicolx/Frostpunk/commit/2e8e336a70b5238271221781700111e2693de063) |
| r4.20–r4.35 | Presets grew into per-mod manifests with dependency and conflict checks. AUTO learned to compose gameplay, menu, map, law, research and event changes in a session. r4.35 began generating the startup archive pair locally from the Steam install. | The Tent cost was isolated in play. Later Winterhome campaign trials covered storage, gathering range, generator coal upkeep, production, construction, research and evacuation. [Gameplay test record](play-tests.md) [Cost test](../progress.md#why-the-first-cost-test-failed) · [Preset guide](../gameplay.md) |
| 0.6 b12 | A compatible single-mod data ZIP goes directly into `Mods` on macOS and Windows. The loader selects platform data profiles for the local Steam build. | Nine existing export packages passed both data readers. Native modules use their platform ABI. [Platform tests](tools.md#framework-and-platform-scope) |

## Authoring cities, maps and original assets

| Milestone | What was demonstrated | Test scope |
| --- | --- | --- |
| Campaign atlas | Six campaign layouts with interactive 3D views, terrain, street placement, lighting and selectable resources. Later Metal work extended map previews to the six campaign and eight Endless maps. | Local editor and asset checks. Rendering fidelity is evaluated per scene. [Maps and rendering](maps.md) |
| Resource placement and streets | The editor recovered nine steel piles and four wood deposits that earlier profiles missed. Radial streets, arcs and lots could be composed into the initial layout. | Offline checks covered 4,978 resource destinations and 24 Endless map/mode combinations. Development play confirmed selected street connections in The Last Autumn. [Map preparation](../../FrostFramework/Developer/AppEntry/frostmaps.py) |
| Bóreas 01, r4.40–r4.42 | An original model exported through FrostEditor rendered in Frostpunk. A follow-up loaded Bóreas and a lighthouse together under their own resource identifiers. A later test loaded Bóreas with its custom material maps. | In play on macOS. The first run used existing references, the paired assets were static, and material appearance still has separate visual checks. [Model experiments](maps.md#original-3d-models) |
| Custom terrain and cities | Height-map authoring and scene export expanded from changes to existing terrain to complete FrostCity scenes. Pass of the Dreadnought included a later in-game animation test. | Terrain composition and rollback checked across 14 map profiles. Selected terrain changes and the Dreadnought animation observed in development sessions. [Map formats](maps.md#custom-terrain-and-cities) |
| Universal FrostCity | Test Canyon and Pass of the Dreadnought used the same ZIP format for macOS and Windows, with game resources composed for each build. | Both cities loaded separately in Endurance on a Windows ROG Ally on 21 December with r4.60. Both exports also passed the macOS composition bank with Frost162. Construction and save/reload verification for those Windows runs remain open. [Platform tests](tools.md#framework-and-platform-scope) |
| FrostMapEditor in Frostpunk | Development runs exercised raising, lowering and leveling terrain, placing and moving objects, undo, saving and reopening a project, and opening an edited scene in a city. | Observed in The Last Autumn on macOS. The earlier 0.4.0 installer generated six campaign layouts and 150 entries and passed isolated installation and AUTO mounting checks. Its clean-install interactive play test remains open. [In-game map editor](maps.md#in-game-map-editor) |

## Authoring behavior and observing the game

| Area | Result | Boundary |
| --- | --- | --- |
| FrostEditor data and projects | The editor grew from asset and system inspection into saved mod projects with map layouts, recipes, laws, technology, events, UI composition, behavior graphs and export validation. Supported Windows projects can be opened in the macOS editor. | The Windows 0.39.0 edition covers supported data projects and BehaviorLab. The macOS editor also includes Metal previews and TestCity. [FrostEditor scope](../../FrostEditor/README.md) · [Simulation](city.md#simulation) |
| New building types and behaviors | Historical macOS runs exercised construction of selected derived types and a custom building tab. Bank tests covered two types with independent behavior documents, round-trip project authoring and several dozen target routes. | These are selected trials. Catalog-wide behavior, native panel fidelity, all scenario variants and save/reload for the latest builds still need acceptance. [Behavior SDK](../../sdk/Behaviors/) · [City systems](city.md#abilities-modifiers-and-behavior-programs) |
| FrostSimulator | A separate model exercised 1,000,000 campaign attempts and 98,304 Endless attempts. FrostEditor's TestCity runs selected city and mod behavior locally in minute steps. | The model runs and the editor simulation provide controlled evidence. Game sessions establish which effects and controls work in Liquid Engine. [Simulation](city.md#simulation) |
| Frost162 | The community data update adapts selected Windows 1.6.2 resources to Steam macOS 1.6.1. Development checks included the Endless monument, selected localization and scenario corrections. | The public generator builds 1.0.0. The 1.0.1 download fixed the Winterhome introduction in a Mac play test. The official macOS game build remains Steam 1.6.1. [Update guide](../../FrostFramework/Updates/Frost162/) |
| FrostTrainer 1.4.0 | One ZIP contains both native modules. Tests covered city controls on Mac and nine resource and morale actions on a Windows ROG Ally. | Windows camera behavior and ×2 rates still need testing. [Trainer notes](tools.md#frosttrainer) |
| FrostTrace and FrostLibrary | Session instrumentation supported analysis of construction, resource changes, scene transitions, objectives and saves. FrostLibrary relates those observations to 200 systems, 395 round-tripped configurations, 38 reconstructed scenes and 704 distinct Lua–C++ bridges. | Public notes summarize versioned evidence. The 88.79% composite research score measures discovery, understanding, tooling and play evidence. [Coverage and catalog](../progress.md) |
| FrostMultiplayer | The macOS alpha supports two independently running cities with session messaging and selected resource exchanges. A shared-city prototype explored a subset of city operations. | Local transport and selected operations were exercised. An end-to-end two-Mac playthrough and synchronized simulation remain open. [Multiplayer guide](../multiplayer.md) |

## Research coverage by subject

The inventory below gives a finding or contract for each of the 52 FrostLibrary topics. Static findings describe the studied files or build. A play claim identifies its scenario or test elsewhere in the library.

### [Engine and resources](engine.md)

| Topic | What the research established |
| --- | --- |
| Corpus | A local Steam catalog links archive members, scenario variants and editor inputs. Later editor builds generate their cache locally. |
| Configuration atlas | 51 reference configurations and 344 from other cuts round-tripped exactly. Auxiliary members were measured separately. |
| Engine lifecycle | Startup, active state, input, update, render and shutdown have distinct execution phases and ownership. |
| Native analysis | Static inspection identifies game classes, registrations and bounded entry points by build. Runtime observations verify selected paths separately. |
| Native integration | AppEntry prepares the session and coordinates menu readiness, package activation and exit recovery on macOS. |
| Events and lifetime | Sender and receiver bookkeeping constrain callback registration, scene changes and retirement. |
| Lua API | The inventory records 712 registration sites for 704 distinct bridges. Availability depends on object, scene and phase. |
| Virtual filesystem | `project` resolves the user-data directory. `Repository` selects archive storage and numbered supplements can supply local overrides. |
| Crash diagnostics | Crash reports, exit codes, closure events and captures are correlated by build and session time. An orderly close leaves the trigger open when the evidence stops at the close request. |
| Provenance | Versioned assets and observations keep their original source, target build and validation scope through repackaging. |
| Installation | The installer produces local startup inputs and records the managed changes for restoration. Windows and macOS have separate installation checks. |

### [City systems](city.md)

| Topic | What the research established |
| --- | --- |
| Abilities | Ability data connects actions, availability requirements and effects. The reader exposes those relationships for inspection. |
| Agent statistics | Typed records resolve shared references and can be reconstructed from the supported configuration. |
| Behaviors | The SDK tests timers, state transitions and competing inventory requests. Selected construction and native tab behaviors were witnessed in macOS development runs. |
| Blueprints | Recipe inputs, outputs and cycle time are distinct from transport and the stock actually delivered. |
| Buildings | Template, cost, placement, construction, completion and dismantling are separately observable. The Tent cost experiment ties menu display to the stock deduction. |
| Difficulty | Effective values combine scenario defaults, scenario overrides and the difficulty selected for the run. |
| Economy | A city placement measured the Tent charge at five wood and later returned four on dismantling. Simultaneous income and consumption need an interval-based comparison. |
| Population | Initial groups round-trip for the studied profiles. Matching a change in headcount to its event requires arrivals, departures and deaths to be tracked. |
| Weather | Environment configurations round-trip and expose schedules and map-specific sequences. Local heat and global weather have separate observations. |
| Modifiers | The inspected build exposes separate paths from place modifiers into thermal state. Instance context remains part of any runtime check. |
| FrostSimulator | Campaign and Endless model runs provide repeatable comparisons. TestCity provides a separate editor-side minute-step environment for selected city operations. |

### [Campaign rules](campaigns.md)

| Topic | What the research established |
| --- | --- |
| Scenarios | The catalog relates city and world scenes to mode, variant and starting-condition profiles. |
| Laws | The studies distinguish availability, activation, cooldown state and the update that clears it. |
| Unlocks | Recorded references link construction, technologies and progression. Earlier candidate references were resolved separately from still-unknown grants. |
| Requirements and effects | Context links a condition or effect to its receiver. The same definition can have different consumers. |
| Effects | Readers reconstruct typed effect records. A runtime test can follow the action to the resulting state. |
| Game events | Events reference conditions, effects and sequences. Queueing and completing an event are separate observable steps. |
| Dilemmas | A dilemma carries choices, requirements, text and effect branches. The authoring tools handle supported definitions and localization. |
| Quests | Nine configuration members round-tripped through the end of file, covering 2,096 quest and 3,005 objective records across the inputs. Recorded Fall of Winterhome sessions separately tracked evacuation milestones. |
| Messages | Tutorial prompts, messages and gameplay effects can refer to distinct state. The message reader preserves those references. |
| Tutorial | The configuration reader separates tutorial definitions and triggers from the gameplay state that activates them. |

### [Maps, entities and rendering](maps.md)

| Topic | What the research established |
| --- | --- |
| Binary scenes | 38 reference scenes round-tripped byte for byte. Scene files distinguish entity identity, hierarchy, layers and instance data. |
| Entity templates | Templates identify reusable components, while instances carry state. Construction and upgrade observations track the identity across stage changes. |
| Rendering | Local Metal previews and selected Liquid Engine play tests cover terrain, resource markers, custom meshes and materials with different evidence for each. |
| Animation | Static transform, clip or sequence movement, and visual effects apply through different paths. An animated Dreadnought sequence was seen in a development city. |

### [Menus, HUD and input](interface.md)

| Topic | What the research established |
| --- | --- |
| Main menu | Campaign and Endless selectors, return navigation, settings and menu content were tested in local previews. Selected native menu changes were witnessed separately. |
| HUD | The implementation composes supported gameplay controls and textures. Trainer tests link selected controls to city actions. |
| Input | Focus and active screen determine which object receives a pointer or keyboard event. Map-to-city transitions exercise that ownership. |
| Panels | Template, controller and instance state matter when opening, closing and rebinding a panel. A development trial displayed an additional building tab. |
| UI recipes | Recipe identities, children and layout state are rebuilt for supported menus. The generated list can have a different count from the stored template children. |
| UI properties | Bound text and other properties are updated through their listeners and context. Matching a property name alone does not establish a working control. |
| Localization | Modified text can require registration in multiple language tables. The Windows data reader and macOS preparation were compared across the tested language entries. |
| Audio | Static analysis traced selected producer, playback and shutdown operations. Interactive sound behavior remains scoped to the scene and asset tested. |

### [Tools and observations](tools.md)

| Topic | What the research established |
| --- | --- |
| Game systems | The [200-system catalog](systems.md) records structural, play and modification evidence as independent classifications. |
| FrostFramework | The macOS entry point led to modular manifests and reversible resource composition. The platform data readers accept compatible portable exports. |
| FrostTrainer | The original Windows tool prepared changes for a later launch. [Version 1.4.0](../../FrostFramework/Mods/FrostTrainer/) opens a native panel in the running city on both platforms. |
| FrostMultiplayer | The alpha tracks transport and selected operations between separate simulations. Shared-city experiments cover a subset of operations. |
| Bridge and transport | The historical local bridge demonstrated session binding, command responses and stopping the callback. FrostShell separately handles session lifecycle and late replies. |
| Save system | Comparisons use chronological intervals, build and entity identity to distinguish saves, reloads, additions, upgrades and removals. |
| Observation | A later 63-session construction index recorded 904 linked starts and 803 completions. Its denominator differs from the earlier 14-session sample. |
| Community | The Solitude 5.1 comparison reconstructed 49 of 51 selected configurations with a local profile. Automatons and Modifiers remain separate format gaps. |

[Research library](README.md) · [Coverage and evidence](../progress.md)
