# City systems

<!-- FrostLibrary topics: Abilities, AgentStatistics, Behaviors, Blueprints, Buildings, Difficulty, Economy, Population, Weather, Modifiers, FrostSimulator -->

## Buildings, production and stocks

Building definitions connect cost, construction time and templates. A complete placement test observes both the displayed cost and the deducted stock. Cancellation, completed construction, upgrades and dismantling are separate operations. In the documented Tent test, placement consumed five wood and later dismantling returned four. The observation establishes the result for that Tent and that scenario. [Tent test](../progress.md#why-the-first-cost-test-failed)

Blueprints describe recipe inputs, outputs and cycle time. Extraction reads a rate per unit time while production often runs in cycles. To measure a mod, record starting inventory, workforce, active recipes and other income or expenses over the same interval. Size limits and transport can affect whether production reaches city inventory. [Preset workflow](../gameplay.md) · [Recipe and building examples](../../examples/)

The Winterhome campaign trials measured depot capacity before and after assignment, and compared Cookhouse inputs and output from saved city histories across two mod revisions. They also covered the doubled Gathering Post range, lower generator coal use, the output of an active Advanced Steelworks and construction debits while paused. [Recorded gameplay tests](play-tests.md)

## Population, difficulty and weather

The population tables reconstruct initial groups and parameters by profile. Agent-statistics records provide typed descriptors and shared references. A population change in a save can have several causes, including arrivals, departures and deaths. Track the relevant event alongside the total.

Difficulty combines scenario defaults and overrides with the selected difficulty. For economy comparisons, hold the scenario and workforce fixed and record which settings were chosen. Weather records carry schedules, visual states and map-specific sequences. Use a separate observation for local temperature or heat levels. A weather transition and a change to the heat of one place can share timing while having different inputs. [Population reader](../../FrostEditor/Readers/population.py) · [Difficulty reader](../../FrostEditor/Readers/difficulty.py) · [Environment reader](../../FrostEditor/Readers/environment.py)

## Abilities, modifiers and behavior programs

Ability definitions, entity components, requirements and effects work together. An editor can validate that references resolve, while an in-game check confirms the intended actor, availability and result. Modifiers can update a place or a heat zone. Record the scope and whether the effect persists after removal. [Ability reader](../../FrostEditor/Readers/abilities.py) · [Modifier reader](../../FrostEditor/Readers/modifiers.py)

The behavior SDK can run programs against a controlled host that supplies time, inventory and event inputs. Local tests covered state transitions, timers, capacity and contention between inventory requests. A macOS construction trial exercised selected behavior scenarios in play. This evidence is scoped to the tested host and program. [Behavior SDK](../../sdk/Behaviors/) · [Native host](../../FrostFramework/Developer/AppEntry/Native/BehaviorHost.m)

### Building authoring and instance tests

An earlier macOS development build exercised construction, occupancy, heating and reload for selected derived housing and heating types in A New Home. A separate run displayed a custom building tab. Later editor tests separated a new type from one derived from the catalog, and saved and exported two types with independent behavior documents. The 0.38.0 authoring bank covered 125 building cases for import, zoom, save and reopen. It recorded 113 cases in the downstream bank and 12 generator phases still blocked in that cut. Five base types were observed in city panels under the earlier macOS b7 runtime. Those numbers describe that test cut. Later local generator phase checks and map selection tests remain distinct from the public 0.39.0 package and its in-game acceptance.

## Simulation

FrostSimulator 0.1.1 ran 1,000,000 modeled campaign attempts and a separate set of 98,304 modeled Endless attempts. The model approximates city rules and provides a repeatable comparison across policies and starting conditions. FrostEditor 0.39.0 on macOS includes the minute-step TestCity model for parts of construction, production, weather and behavior. The Windows edition includes BehaviorLab for selected behavior programs. The shared project and export formats cover supported data changes. Engine effects, full scenario transitions, exact native panel behavior and persistence require separate game tests. [FrostEditor city test](../../FrostEditor/TestCity.swift) · [Play evidence](../progress.md)

[Research library](README.md)
