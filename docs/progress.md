# Frostpunk research coverage

**December 2026 · Steam Frostpunk 1.6.1 for macOS**

FrostLibrary tracks **200 game systems**. The latest review records **87.35% technical coverage**, with **99.50% tool support** and **56.25% on the play-evidence measure**. The research panel indexes 71 recorded sessions and tracks 41 historical sessions separately. The latest inventory retains the same scoring criteria. See the [200-system catalog](research/systems.md) and [research library](research/README.md).

## How coverage is measured

The technical score averages four equally weighted measures using unrounded values. Tool support includes scripts and lab experiments. Play evidence records runtime behavior and comparisons at the level of individual systems.

| Measure | Score | Evidence |
| --- | ---: | --- |
| Discovery | 99.92% | 200 system declarations and 954 of 955 expected entry points located. |
| Structural understanding | 93.75% | 750 of 800 checks across registration, initialization, direct relationships, and receiver or timing evidence. |
| Tool support | 99.50% | 597 of 600 checks for queries, targeted reads and editing experiments. |
| Evidence from play | 56.25% | 450 of 800 checks across attributed signals, repetition, observed results and comparisons. |

The play measure counts up to four checks per system. An attributed signal counts for 195 systems, repeated evidence for 147, a specific result for 76 and a comparison for 32. Categories can overlap. Two additional systems have reported use without a specific measured result. The public catalog classifies each system by its strongest play evidence, internal evidence and modification evidence.

- **Internal behavior.** All 200 classes are located. A method was observed in 62 systems, relationships were traced in another 132, and six have class-level identification.
- **Modification.** Changes have been observed in play in 13 areas. Another 184 have offline or in-memory trials, and three are documented at read-only scope. An observed change concerns a specific action or field and its tested scenario.
- **Historical figures.** The 25.4% figure came from the original play-evidence method using a 14-session snapshot. The current method counts repeated state and diagnostic evidence and records more measured results. Its 56.25% uses the latest reviewed set of checks.

## What the mod examples establish

| Example | Evidence | Scope |
| --- | --- | --- |
| Five-wood Tent | The menu showed five wood and the city balance changed from 30 to 25 on placement. | A New Home on macOS, with r4.21. |
| Winterhome storage and production | Three depots added 1,800 coal, 600 steel and 600 wood. Two modified campaign revisions returned six rations per two raw food in aggregate food histories. | [Campaign test record and exact preset scope](research/play-tests.md). |
| Gathering Post and generator coal | The 30 → 60 post radius was confirmed in a 0.2.0 playthrough. The 0.3.0 playthrough confirmed lower generator consumption. A saved level-4 generator with two upgrades showed nominal upkeep of 19.2 coal per game hour. | [Range and fuel evidence](research/play-tests.md#gathering-post-range-and-coal-use). |
| Workshop and resource changes | Resource balances and selected city actions were matched to recorded changes. | [FrostTrainer](../FrostFramework/Mods/FrostTrainer/), with close attention to simultaneous income and spend. |
| Custom maps and models | A development session confirmed that the game loaded a map with modified terrain and scenery. | The [macOS FrostMapEditor installer](../FrostFramework/Mods/FrostMapEditor/) was verified separately through local generation and AUTO in an isolated game copy. |
| Shared Windows and macOS data | Nine unchanged ZIPs passed both b12 readers. An earlier Windows build loaded two custom cities in Endurance on a ROG Ally. | The two FrostCity ZIPs also passed macOS composition checks. Current b12 in-game tests and native Windows utility tests remain open. [Platform evidence](research/tools.md#framework-and-platform-scope) |
| Laws, technology, events and scenarios | The editors read, compose and export supported data changes. | Compatibility depends on the selected game build, scenario and field. |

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
