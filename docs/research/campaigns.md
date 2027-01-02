# Campaign rules and progression

<!-- FrostLibrary topics: Scenarios, Laws, Unlocks, RequirementsAndEffects, Effects, GameEvents, Dilemmas, Quests, Messages, Tutorial -->

## Scenarios and variants

A scenario selects a base city, world map and variation together with scenario flags and conditions. Campaign and Endless presets can share resources while using different difficulty, event or street-network profiles. The readers verify the expected source profile before applying a change. Use the same mode and map when comparing two outputs. [Scenario reader](../../FrostEditor/Readers/scenarios.py) · [Scenario application](../../FrostFramework/Developer/AppEntry/frostendless.py)

## Campaign authoring

**[Build 99 for macOS](../../README.md#source-and-downloads).** The [illustrated campaign guides](../campaigns/) cover branching events, research and the return to camp on day 45. In offline tests, the updated readers accepted exports from all six starting scenarios, including The Fall of Winterhome. In-game testing of these exports on macOS and Windows is still pending.

**Earlier build 72.** Tests of FrostEditor 0.40.0 on macOS covered five starting points for a custom campaign. A New Home, The Arks, The Refugees, The Last Autumn and On The Edge each produced an export accepted by the framework reader. Each copy gets its own scenario identity and retains its original access and DLC requirements. The Fall of Winterhome needs a third variant that the reader used in those tests could not supply.

The branching example asks for ten wood on day two. Giving the wood and keeping it lead to different events on day three. The editor checked both sequences, rejected a missing link and reopened the edited project. The new events check the scenario identity. Changes to shared laws, technology and city rules can still reach other scenarios while a mod is active.

A separate development campaign tested all 64 combinations of six construction stages in a simulation. Only the complete set enabled the return option on day 45. Live evidence covers [day-one materials and a reload](play-tests.md#building-materials-after-a-reload). The winter transition, Workshop tabs and a save after that transition remain open.

[Campaign reader](../../FrostFramework/Developer/AppEntry/frostcampaign.py) · [Story editing](../../FrostEditor/CampaignStories.swift) · [Editor project guide](../../FrostEditor/README.md)

## Laws, technology and unlocks

Laws and policies use conditions, cooldowns and unlock effects. Research and construction unlocks have their own dependency lists. Read the base table and scenario overrides together. A correctly exported change should be checked in the game by observing availability, activation and the resulting state. [Society reader](../../FrostEditor/Readers/society.py) · [Unlocks reader](../../FrostEditor/Readers/unlocks.py) · [Runtime tree application](../../FrostFramework/Developer/AppEntry/frosttrees.py)

## Requirements, effects and dilemmas

Requirements describe what must hold before a choice or action becomes valid. An effect describes the requested result after execution. Context can change which entity or configuration a rule sees. A dilemma may combine requirements, text, multiple branches and effects. Compare both the selected option and its measured outcome before attributing a change. [Dilemma reader](../../FrostEditor/Readers/dilemmas.py) · [Effect reader](../../FrostEditor/Readers/effects.py)

## Game events, quests and tutorials

Event tables reference conditions and effects and may participate in a scenario-specific sequence. Quest definitions combine objectives and conditions. A report that an event was queued or an objective was listed has a narrower scope than a completed quest or a recorded city result. Tutorial triggers and messages can depend on separate states. Keep prompts, triggers and gameplay side effects distinct when testing edits. [Event reader](../../FrostEditor/Readers/gameevents.py) · [Quest reader](../../FrostEditor/Readers/quests.py) · [Tutorial reader](../../FrostEditor/Readers/tutorial.py) · [Message reader](../../FrostEditor/Readers/messages.py)

The unofficial Frost162 update adapts selected Windows 1.6.2 data to macOS 1.6.1. Its source verifies both Steam inputs and reconstructs a pinned update manifest. [Frost162 source and guide](../../FrostFramework/Updates/Frost162/)

## Campaign observations

The Fall of Winterhome was run with a reference profile and a modified profile to measure selected costs, stock limits and evacuation objectives. The recorded modified run reached the final evacuation on Medium with 500 places and the fifth deck completed. Its evidence includes checkpoints for expedition objectives, shipments, construction and research. A separate A New Home campaign reached victory on day 40, and an On The Edge run recorded a day-35 victory and three trade routes. These are scenario-specific observations that complement the configuration readers. [Winterhome gameplay test record](play-tests.md#the-fall-of-winterhome)

[Research library](README.md)
