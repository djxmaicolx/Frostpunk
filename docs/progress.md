# What we know about Frostpunk on macOS

**18 December 2026 · Steam 1.6.1 · 14 recorded sessions**

Can a mod change what a city pays for a building? **Yes, for one tested cost.** With the five-wood tent preset enabled in *A New Home*, the menu showed five wood and the city charged five. Dismantling the completed tent returned four. [See the two runs](#why-the-first-cost-test-failed).

Can we do that for every building, recipe or scenario? That still requires individual tests. A field can be readable, editable and reversible in a file while the game uses a different value in a particular scenario.

## How we measure research coverage

The current **79.64% technical coverage score** averages four equally weighted measures for each of 200 identified systems. Each system counts equally. The score tracks evidence gathered about those systems. It cannot tell you how much of Frostpunk you can mod or when a feature will ship.

| Measure | Score | What earns credit |
| --- | ---: | --- |
| Discovery | 99.9% | System declarations and expected entry points. All 200 declarations and 954 of 955 entry points are accounted for. |
| Structure | 93.8% | Registration, initialization, direct calls between systems and clues about which object or timer a method uses. 750 of 800 checks. |
| Tool support | 99.5% | Queries and targeted reads for all 200 systems, plus data editing in 197 areas. Includes in-memory experiments. 597 of 600 checks. |
| Evidence from play | 25.4% | A signal in a session, a repeated call stack label across sessions, a measured gameplay effect and a matching control run. 203 of 800 checks. |

The last row is the main constraint. Signals appeared for 195 systems, but only five had the same stack label in two sessions. The tent experiment contributed three checks across inventory, cost and construction. A matching r4.21 control run without the preset is still pending. Including console-only diagnostics would raise the overall score to 80.98%. We keep them separate because a diagnostic can identify a configuration without proving that the relevant code ran.

The earlier 55% figure was a subjective estimate across 17 broader goals, including multiplayer and a standalone editor. It has no common scale with this series. The current measure uses unrounded values, with the original tracking method moving from 65.8% to 79.64%.

## What mod authors can use

* **418 numeric fields** in the r4.21 gameplay profile passed offline preparation and restoration checks. They cover costs, time, storage, gathering and recipes. [Try the four Lua examples](../examples/) or [combine presets](gameplay.md#combine-presets).
* **232 balance parameters** were tested separately by name and identifier in a local research tool. They are outside the public preset format. Do not add them to the 418.
* **Four reversible data models** cover patrol waypoints, steam level references, entrances and monuments. They operate on synthetic data in memory. There is no public save editor.

## Recorded results

These are counts from the local FrostLibrary research corpus and FrostDecompiler checks. The public distribution includes aggregate results. Raw captures, game data and decompiled output stay outside the repository.

| Measurement | Result | Interpretation |
| --- | ---: | --- |
| Indexed resources | 30,844 | Entries in the resource index |
| Resources with candidate names | 29,883 | 961 remain without a candidate |
| Native entries processed | 127,055 | Static analysis input |
| Entries with recovered pseudocode | 127,054 | One empty result. Recovery does not prove semantic accuracy |
| Identified game systems | 200 | System inventory |
| Lua function registration sites | 712 | Multiple sites can share a bridge |
| Distinct Lua–C++ bridges | 704 | Deduplicated bindings |
| Configurations analyzed | 395 / 395 | Reconstructed byte for byte through end of file |
| Entity templates reconstructed | 1,549 | Offline reconstruction |
| Binary scenes reconstructed | 38 / 38 | Offline scene coverage |
| Graphics templates reconstructed | 2,560 | Offline reconstruction |
| Entities in scenes | 29,868 | Instances across scenes |
| Technical topics documented | 50 | Internal research notes |
| Direct construction starts | 514 | Includes confirmed placements with an observed start |
| Building upgrades | 97 | Tracked separately from direct starts |
| Stage completions | 8 | Tracked separately from upgrades |
| Confirmed dismantlements | 117 | Across 20 building templates |
| Serialization blocks | 213 | Ten sessions with comparable data across 193 intervals |

### Following a building through play

Of the **514 starts**, 460 finished, 53 were cancelled and one had no observed outcome. Two recent sessions added 248 starts and 52 upgrades to the previous count. The later session followed *A New Home* through victory on day 40. Some recordings include missed events or incomplete shutdowns. These totals count what could be matched across the available sessions.

An upgrade can change a building’s appearance and function while keeping its identity. In one session, five tents became bunkhouses and later houses. Counting each new appearance as a fresh placement would overstate construction.

One **On The Edge** sample started with 4 buildings. Adding 63 starts and subtracting 22 removals gives 45 at the end. Twenty upgrades retained the same building identities. Three trade routes were observed. This is a useful check on counting upgrades without counting the same building twice.

### What changes between saves?

Ten sessions contained 213 complete reports of the sizes of 195 systems during serialization. Of 203 consecutive pairs, 193 stayed within a continuous segment and advanced in time. Timelapse grew in 153 and stayed the same in 40. It accounted for 99.38% of the net increase in reported bytes across those intervals. That percentage describes changes in size across this sample. Actual disk use and changes that leave a block the same size need separate checks.

### Why the first cost test failed

| Test | Displayed cost | Wood before and after placement |
| --- | ---: | --- |
| r4.20 with HUD and the change in `templates_002` | 10 | 30 → 20 |
| r4.21 with the change merged into `templates_001` | 5 | 30 → 25 |

The first run produced a valid preset but the game still used the original price. On the tested build, the loader picked up the first numbered supplement alongside the base package. The HUD already occupied that supplement. r4.21 composes gameplay and interface changes there and preserves the bootstrap. The second test confirmed both the displayed price and the actual deduction.

Dismantling the **completed** tent took the balance from 25 to 29. Four wood returned. That is consistent with a 75% refund rounded up. One observation cannot establish the rounding rule for every cost. Cancelling an unfinished order is a separate test.

## Verification and roadmap

The in-game observations came from development builds. The tent cost test preceded the English packaging pass. The English preview passed isolated installation and removal checks, native mod discovery, signature checks and an offline cost cycle of 10 → 5 → 10. Tests covered one field, an eleven-field example and all 418 mapped numeric fields, as well as conflicts, changed base data, HUD preservation and twenty simulated interruptions. Offline success establishes that the files can be prepared and restored. It leaves in-game effects to be measured.

1. Repeat the cost test with unfinished cancellation, different costs and difficulty settings. Measure construction time with the same workforce.
2. Check storage limits, gathering, recipe inputs and actual outputs separately. Compare the displayed rate with stock changes over a controlled interval.
3. Repeat call stack observations across independent sessions. Separate upgrades, reloads and cancellations from genuinely new orders.
4. Extend FrostTech, FrostLaws and FrostScenarios from validated descriptions to carefully scoped runtime tests. Investigate authoritative multiplayer only after checking divergence and recovery.
5. Check whether data changes between saves when the reported block size stays the same.

[Back to the project](../README.md) · [Try the tent test](gameplay.md)
