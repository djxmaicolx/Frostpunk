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

In A New Home, a macOS 0.6 b5 trial put an original House and a derived House on the same road network. They cost 35 and 36 wood respectively, each with 25 steel. The derived House held **10 of 10 residents**. The day-two autosave restored the residents and both custom building types. Dismantling the extra House returned 27 wood and 19 steel. Homelessness rose from 60 to 70 while the original House stayed full.

The second custom type was a portable heat source. Two units cost 15 steel each. Turning one off lowered the daily fuel estimate for the three active heating units from 216 to 144 coal, a difference of **three coal per hour**. The other unit continued heating its area. Turning off the main generator disabled the dependent heat source as well. The estimate and heat overlay do not measure indoor temperature.

A separate trial displayed a [custom building tab](interface.md#input-panels-and-property-updates). Earlier 0.38.0 editor checks covered 125 building cases for import, zoom, saving and reopening. The downstream reader accepted 113 cases and blocked 12 generator phases in that test set.

## Block programs and project review

The macOS 0.40.0 editor keeps drafts for the city and individual building types. Its block editor includes 55 templates, seven for campaigns, and works with the 418 mapped SDK fields. A guided rule can combine an event, a stock or counter check and an action. In a simulated hour, a low-coal warning appeared at 50 units and stayed silent at 100. The simulator used sample stocks.

The authoring tests followed five workflows through saving, reopening and export. The new House example kept the original at 35 wood and set the extra House to **50 wood**. A separate Cookhouse change used **three raw food for seven rations**. These are offline results. The 36-wood House above and the [two-to-six Winterhome recipe](play-tests.md#storage-food-and-industry) came from other projects.

Four removal tests checked that deleting one creation, undoing the change and reapplying it preserved the others after reopening. Concurrent edits to a cost, a research setting or a map field were rejected before a partial update. Experimental per-type programs marked `dev1` are for offline testing only and must stay out of the game. [Rule composer](../../FrostEditor/RuleComposer.swift) · [Project review](../../FrostEditor/ReviewMod.swift)

## Simulation

FrostSimulator 0.1.1 ran 1,000,000 modeled campaign attempts and a separate set of 98,304 modeled Endless attempts. The model approximates city rules and provides a repeatable comparison across policies and starting conditions. FrostEditor 0.40.0 on macOS uses the minute-step TestCity model for selected construction, production, weather and behavior tasks. In a 3D trial, five workers turned 20 raw food into 40 rations. Exiting the test left the project unchanged. The Windows edition includes BehaviorLab for selected behavior programs. The shared project and export formats cover supported data changes. Engine effects, full scenario transitions, exact native panel behavior and persistence require separate game tests. [FrostEditor city test](../../FrostEditor/TestCity.swift) · [Play evidence](../progress.md)

[Research library](README.md)
