# Frostpunk research and modding progress

**18 December 2026 · Steam macOS 1.6.1 · Estimated overall progress 55%**

`███████████░░░░░░░░░`

The goal is to understand enough of Liquid Engine to create, combine and remove gameplay mods predictably. The strongest recent evidence is a change to the actual wood charged for a tent. A second line of work connects building orders to later events during ordinary play.

## Engineering estimates

These are subjective estimates of progress within each area. The overall estimate gives greater weight to engine behavior, simulation and the ability to change gameplay. No fixed weighting formula was recorded. The percentages do not predict a release date or the proportion of features that players can use.

| Area | Estimate | What limits the estimate |
| --- | ---: | --- |
| Resource extraction and identification | 97% | Candidate names still need confirmation |
| Executable decompilation | 99% | Measures recovery coverage. Names, types and semantics remain incomplete |
| Binary formats and configurations | 90% | A byte-exact round trip cannot explain every field |
| Lua and C++ integration | 75% | Call sites and life cycles still need runtime checks |
| FrostFramework and mod infrastructure | 75% | Compatibility is tied to one game build |
| Entities and components | 65% | Runtime ownership and transitions are only partly mapped |
| Buildings and economy | 60% | One cost confirmed in play. Other fields need controlled tests |
| Scenarios, laws, events and missions | 60% | Applying effects and prerequisites remains experimental |
| Interface and HUD | 50% | More layouts and combinations need testing |
| Citizen simulation and AI | 40% | Movement and assignments are sampled |
| Deep understanding of Liquid Engine | 35% | Scheduling, state transitions and system interactions remain open |
| Maps and terrain | 35% | Scene decoding precedes playable map authoring |
| Saving and restoration | 30% | Persistence and reload behavior vary |
| Rendering, physics and animation | 25% | Limited coverage outside the resource pipeline |
| Entirely new content | 25% | New models and original campaigns need more integration |
| Full multiplayer | 20% | Both computers still run local simulations |
| Standalone Frostpunk editor | 5% | Research tools and prototypes only |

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
| Direct construction starts | 266 | Previous snapshot 264, plus two tent tests |
| Building upgrades | 45 | Tracked separately from direct starts |

### Following a building through play

The F5 correlation pass covers 12 captures. Of 266 direct starts, 252 finished, 13 were cancelled and one was still unresolved at the observation boundary. Eight stage completions are tracked separately. The totals describe observed sessions and cannot establish coverage of every building or scenario.

One **On The Edge** sample started with 4 buildings. Adding 63 starts and subtracting 22 removals gives 45 at the end. Twenty upgrades retained the same building identities. Three trade routes were observed. This is a useful check on counting upgrades without counting the same building twice.

### Why the first cost test failed

| Test | Displayed cost | Wood before and after placement |
| --- | ---: | --- |
| r4.20 with HUD and the change in `templates_002` | 10 | 30 → 20 |
| r4.21 with the change merged into `templates_001` | 5 | 30 → 25 |

The first run produced a valid preset but the game still used the original price. On the tested build, the loader picked up the first numbered supplement alongside the base package. The HUD already occupied that supplement. r4.21 composes gameplay and interface changes there and preserves the bootstrap. The second test confirmed both the displayed price and the actual deduction.

Dismantling the **completed** tent took the balance from 25 to 29. Four wood returned. That is consistent with a 75% refund rounded up. One observation cannot establish the rounding rule for every cost. Cancelling an unfinished order is a separate test.

## Verification and roadmap

The in-game observations came from the development build before the English packaging pass. The English preview passed isolated installation and removal checks, native mod discovery, signature checks and an offline cost cycle of 10 → 5 → 10. Tests covered one field, an eleven-field example and all 418 mapped numeric fields, as well as conflicts, changed base data, HUD preservation and twenty simulated interruptions. Offline success establishes that the files can be prepared and restored. It leaves in-game effects to be measured.

1. Repeat the cost test with unfinished cancellation, different costs and difficulty settings. Measure construction time with the same workforce.
2. Check storage limits, gathering, recipe inputs and actual outputs separately. Compare the displayed rate with stock changes over a controlled interval.
3. Continue F5 correlation during normal play. Separate upgrades, reloads and cancellations from genuinely new orders.
4. Extend FrostTech, FrostLaws and FrostScenarios from validated descriptions to carefully scoped runtime tests. Investigate authoritative multiplayer only after checking divergence and recovery.
5. Evaluate Windows and possible Raspberry Pi tooling later. Neither platform has a supported build here.

[Back to the project](../README.md) · [Try the tent test](gameplay.md)
