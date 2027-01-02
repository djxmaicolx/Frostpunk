# Frostpunk research coverage

**27 December 2026 · Steam Frostpunk 1.6.1 for macOS**

FrostLibrary tracks [200 engine systems](research/systems.md). The latest review found a specific result in play for **83 systems** and documented mod changes in **20 systems**. Recent tests include [a saved city with persistent building materials](research/play-tests.md#building-materials-after-a-reload) and [a custom House with ten residents](research/city.md#building-authoring-and-instance-tests).

## How coverage is measured

The technical score rose from **87.35% to 88.79%**. It averages four measures with equal weights, using the unrounded values. Each check records evidence for a specific build and task. The score does not predict whether a given mod will work.

| Measure | Score | Evidence |
| --- | ---: | --- |
| Discovery | 100% | 200 system declarations and all 955 expected entry points located. |
| Structural understanding | 97.13% | 777 of 800 checks. All 200 registrations and 200 initialization paths, 196 relationships between systems and 181 receiver or timing checks. |
| Tool support | 99.67% | 598 of 600 checks for queries, targeted reads and editing experiments. |
| Evidence from play | 58.38% | 467 of 800 checks. 197 attributed signals, 150 repetitions, 83 specific results and 37 comparisons. |

The scored review used 92 sessions. The index now holds **101 sessions**, including 95 with at least one recording limitation. Only the captured portions contribute evidence. Another 41 historical sessions are tracked separately. A session can cover many systems, and repeated observations can support the same check.

- **Play.** The earlier review counted 450 checks. The extra 17 include two signals, three repetitions, seven specific results and five comparisons. A statue unlock and six diagnostic results account for the seven new results. Two further systems have reported use without a measured result.
- **Structure.** The last missing entry point belonged to the snow system. A review of branch targets resolved it. At least one method was observed for 62 systems, relationships were traced for 136 others and two have class identification only.
- **Modification.** Changes were observed in a game session for 20 systems, including seven additions across scenarios, scenes, unlocks, housing, selection, the world map and heat. Another 178 have offline or in-memory trials. Two remain read-only. One mod can affect several systems.

## Capability inventory

FrostLibrary 2.0 organizes [52 topics](research/milestones.md#research-coverage-by-subject) into eight areas. The 58 capabilities below describe particular operations, such as composing a campaign or reloading a resource counter. These counts are separate from the system scores above.

| Research area | In game | Offline | Partial | Blocked or rejected |
| --- | ---: | ---: | ---: | ---: |
| Buildings and economy | 2 | 2 | 2 | 0 |
| Campaigns and events | 2 | 4 | 2 | 0 |
| Recordings and telemetry | 1 | 3 | 0 | 0 |
| Engine and Lua | 1 | 3 | 1 | 0 |
| Framework and tools | 3 | 5 | 2 | 0 |
| Maps and rendering | 3 | 6 | 1 | 1 |
| Menus and interface | 4 | 3 | 2 | 1 |
| Research and laws | 0 | 4 | 0 | 0 |
| **Total** | **16** | **30** | **10** | **2** |

A capability can have narrower limits than its title suggests. The campaign selector and day-one counters worked in play. The day-45 transition still needs a game test. The [campaign notes](research/campaigns.md#campaign-authoring) and [map tests](research/maps.md#streets-and-extraction-sites) give examples of these boundaries.

## What the mod examples establish

| Example | Evidence | Scope |
| --- | --- | --- |
| Five-wood Tent | The menu showed five wood and the city balance changed from 30 to 25 on placement. | A New Home on macOS, with r4.21. |
| Winterhome storage and production | Three depots added 1,800 coal, 600 steel and 600 wood. Two modified campaign revisions returned six rations per two raw food in aggregate food histories. | [Campaign test record and exact preset scope](research/play-tests.md). |
| Gathering Post and generator coal | The 30 → 60 post radius was confirmed in a 0.2.0 playthrough. The 0.3.0 playthrough confirmed lower generator consumption. A saved level-4 generator with two upgrades showed nominal upkeep of 19.2 coal per game hour. | [Range and fuel evidence](research/play-tests.md#gathering-post-range-and-coal-use). |
| Workshop and resource changes | Resource balances and selected city actions were matched to recorded changes. | [FrostTrainer](../FrostFramework/Mods/FrostTrainer/), with close attention to simultaneous income and spend. |
| Custom maps and models | A development session confirmed that the game loaded a map with modified terrain and scenery. | The [macOS FrostMapEditor mod](install.md#frostmapeditor-for-macos) prepares its cache from local files. The menu and controller were checked in an isolated copy. |
| Shared Windows and macOS data | Nine unchanged ZIPs passed both b12 readers. An earlier Windows build loaded two custom cities in Endurance on a ROG Ally. | The two FrostCity ZIPs also passed macOS composition checks. The current Windows release loaded FrostTrainer automatically in a city on the Ally. The camera and speed multipliers still need testing. [Platform evidence](research/tools.md#framework-and-platform-scope) |
| Laws, technology, events and scenarios | The macOS editor exported five campaign bases and checked branching decisions offline. | Compatibility depends on the selected game build, scenario and field. |

## Why the first cost test failed

| Test | Displayed cost | Wood before and after placement |
| --- | ---: | --- |
| r4.20 with HUD and the change in `templates_002` | 10 | 30 → 20 |
| r4.21 with the change merged into `templates_001` | 5 | 30 → 25 |

The first run produced a valid preset but the game used the original price. On the tested build, the loader selected the first numbered supplement alongside the base package. The HUD occupied that supplement. r4.21 composed gameplay and interface changes into one pair. The next run confirmed both the displayed price and the actual deduction. Dismantling the completed tent returned four wood. Refund rounding for other prices and unfinished cancellation are separate tests.

## Offline results and replication

FrostLibrary reconstructed **395 configuration members byte for byte** across the recorded profiles. The macOS 1.6.1 scene corpus includes **38 binary scenes** verified to end of file. Static analysis mapped **704 distinct Lua–C++ bridges** across 712 registration sites. Those checks establish file and registration coverage for the studied inputs.

The public [preset guide](gameplay.md) reproduces the Tent change with a local copy of Frostpunk. The original numeric profile includes 418 mapped fields. Compare a menu value, action and resulting city state on the same scenario and difficulty when evaluating another field.

[Research library](research/README.md) · [Development milestones](research/milestones.md) · [The 200-system catalog](research/systems.md)
