# Gameplay changes verified in Frostpunk

These results come from recorded Steam macOS 1.6.1 sessions. The isolated examples in this repository demonstrate how to export specific changes. The campaign trials used their own profiles and settings. The [system catalog](systems.md) records the affected systems independently of the example files.

## Building materials after a reload

A custom campaign based on The Last Autumn ran on Steam macOS 1.6.1 with Frost162 1.0.0 and FrostFramework 0.6. The test isolated the three construction counters on day one. FrostTrainer supplied the materials while the game was paused.

| Action | Structural Profiles | Steel Composites | Steam Exchangers |
| --- | ---: | ---: | ---: |
| Enter the city | 0 | 0 | 0 |
| Add materials and save in a new slot | 1 | 5 | 6 |
| Add five more profiles | 6 | 5 | 6 |
| Reload the saved city | 1 | 5 | 6 |

The return from six profiles to one distinguishes a restored value from the last displayed value. The three counters stayed visible after reload. A Workshop built after loading opened the technology tree. The save predates that building.

A follow-up run with the current macOS framework loaded the same day-one state, showed **1 / 5 / 6** and returned to the menu without saving. The scenario selector switched from 14 entries to the single custom entry and back to 14. Game and host exit codes were both zero. The game, framework and settings passed the integrity check.

This evidence covers the counters, saved quantities and menu transition. Normal material production and the [day-45 decision](campaigns.md#campaign-authoring) need separate play tests. The campaign was a development test case and is outside the downloads.

## The Fall of Winterhome

The comparison used a reference run with no active gameplay plan and two modified FrostInvernia runs on Medium. The 0.2.0 run used FrostFramework r4.23 AUTO. The 0.3.0 run used r4.24 AUTO and completed the campaign. The later 0.3.1 research curve passed a separate offline test.

### Gathering Post range and coal use

- **Gathering Post.** FrostInvernia 0.2.0 doubled the base radius from **30 to 60**, and the increased reach was confirmed in play. Version 0.3.0 set the radius to **90** and tripled the gathering rates. The surviving day 5 and day 6 saves from 0.2.0 were created after the last post was dismantled. The later 90-unit radius still needs a separate reach measurement.
- **Generator.** Across heat levels 1 through 4, FrostInvernia 0.3.0 changed activation costs from 6, 12, 18 and 24 to **1, 2, 3 and 4 coal**, and upkeep multipliers from 1, 2, 3 and 4 to **0.25, 0.5, 0.75 and 1**. The completed playthrough confirmed lower fuel consumption. The saved level-4 generator with two upgrades showed nominal upkeep of **19.2 coal per game hour**, from a base upkeep addition of 24 and an effective factor of 0.80. On day 20, **437 coal in recorded maintenance** accounted for the balance falling from **16,887 to 16,450**. The day included a generator outage and repair. Activation and continuous upkeep at each heat level still need isolated measurements.
- **Coal production.** The 0.3.0 playthrough included an observation that coal production doubled. The profile doubled industrial extraction rates and tripled rates for piles and ruins. The save analysis quantified the steel rate. Individual coal sources still need timed production tests.

### Storage, food and industry

| Change | Recorded result | Evidence and scope |
| --- | --- | --- |
| Standard Resource Depots · 0.2.0 | Assigning three depots increased capacity by **1,800 coal, 600 steel and 600 wood**, respectively. The wood capacity rose from 300 to 900 in the city, a 600-unit contribution from the depot. | FrostTrace city inventory before and after the assignments. The later depot upgrade increased the contribution of each depot by 50%, bringing city limits to 3,600 coal, 1,200 steel and 1,200 wood. The upgraded limits persisted in the checked saves. |
| Starting storage · 0.2.0 | The city still began with limits of 900 coal and 300 each for wood, steel, raw food and rations. | Starting capacity and a building's added capacity are different fields. Winterhome's starting profile explains the unchanged starting limits in this run. |
| Starting storage · 0.3.0 | The same starting stocks had ten times the reference capacity: **9,000 coal and 3,000 each for wood, steel, raw food and rations**. | Matched starting inventory samples. Four large depots and their upgrade later brought coal to 19,800 and wood, steel and rations to 6,600 each. Raw food stayed at 3,000. |
| Cookhouse · 0.2.0 | The day 5 and day 6 food histories recorded 396 raw food for 1,188 rations and 448 raw food for 1,344 rations after subtracting the recorded Trainer additions. | Both aggregate ratios give **2 raw food to 6 rations**. The histories overlap and were evaluated separately. Intervals without those additions show the same ratio. |
| Cookhouse · 0.3.0 | Two later snapshots recorded **1,206 raw food for 3,618 rations** and **880 for 2,640**. | Both histories again give 2 to 6. This is measured production in a played campaign from aggregate save histories. A per-batch timing test and the public seven-ration preset are separate checks. |
| Advanced Steelworks · 0.3.0 | Base extraction rate rose from 13 to 26 per hour. The active automaton at 90% efficiency yielded **23.4 steel per hour**. | Saved extraction rate and delivery queue matched five complete city history hours with 117 units. The other advanced steelworks was inactive in the checked sample. |

### Construction, research and evacuation

| Change | Recorded result | Evidence and scope |
| --- | --- | --- |
| Construction · reference and 0.2.0 | 64 qualifying stock windows covered 126 reference works. In 0.2.0, 21 qualifying windows covered 48 works of 11 types. The modified run matched 80 nominal construction intervals at half the reference duration. | Paused wood and steel samples around identified work starts. Nominal duration is recorded separately from time to actual completion. |
| Construction · 0.3.0 | 102 recorded nominal intervals across 15 templates matched the configured half-duration. 26 stock windows covered 49 works. | Twenty windows matched base tariffs. Six windows covered 17 Houses after a researched discount, at 18 wood and 8 steel each. |
| Repair Station and Evacuation Centre | In paused comparisons, Repair Station cost **50 wood and 20 steel → 30 and 12**, and Evacuation Centre cost **25 wood and 45 steel → 15 and 25**. | Same templates in the reference and 0.3.0 runs. Nominal durations changed from 5 to 2.5 hours and from 1.5 to 0.75 hours, respectively. |
| Infirmary · 0.3.0 | Six placements in three paused groups cost **24 wood, 12 steel and zero Steam Cores per building**. | Wood and steel changed while positive core balances stayed constant. Placement starting at zero cores and dismantling refunds remain separate tests. |
| Workshop research · 0.3.0 | 65 research starts were paired with completions within a continuous run segment. Early examples took 69, 90 and 110 game minutes, against modified base times of 3.5, 4.5 and 5.5 hours. | The data show apparent rates near 300% in those windows. A later upgrade took 276 minutes and exposed a low-efficiency curve issue. The 0.3.1 curve fix passed a model test. |
| Transport and evacuation · 0.3.0 | Recorded shipments included **3,000 cargo units**. The transport selector reached 60 people, and the final documented shipment carried 54. The completed evacuation had **500 people, 6,550 steel, 10 Steam Cores, 5,000 coal and 5,000 rations**. | Shipments and passenger counts were reconstructed from city state, saves and arrivals. The final objective completed on day 21. Individual deck thresholds and selector increments remain open. |

Eight recorded Trainer actions in the completed 0.3.0 run changed hope. Its record contains zero Trainer resource or speed actions. The earlier 0.2.0 run did include resource and rate adjustments. The stock and production comparisons above account for those interventions where they affect the measurement.

## The public SDK examples

| Example | Evidence for the exact example | Related play evidence |
| --- | --- | --- |
| [Tent](../../examples/Tent.lua) | In A New Home on r4.21, the menu showed five wood, the placement reduced wood from 30 to 25, and dismantling returned four. | Clearing a completed building and cancelling unfinished construction are separate operations. |
| [Depot](../../examples/Depot.lua) | The single-field export and preparation passed the offline SDK check. | The same 600-unit wood capacity contribution was measured on a standard depot in the 0.2.0 campaign profile. Coal and steel assignments and the upgrade were also measured. |
| [Kitchen](../../examples/Kitchen.lua) | The seven-ration output for two raw food passed the offline export and preparation check. | Both modified Winterhome revisions yielded an aggregate six-ration output for two raw food in played sessions. |
| [WinterBalance](../../examples/WinterBalance.lua) | The eleven-field combination passed offline export and preparation. | The Winterhome profiles provide play evidence for selected construction, storage and production mechanics under their own settings. |

## Other recorded gameplay checks

The game-session catalog also records matching resource balances after selected FrostTrainer actions, hope and research-state changes, laws and effects in A New Home, trade route creation in On The Edge, and weather and snow stage transitions in The Last Autumn. The [city research notes](city.md#building-authoring-and-instance-tests) cover the separate derived building and native panel trials. The [map research notes](maps.md) cover custom terrain, assets and live map editing. The [200-system catalog](systems.md) distinguishes evidence of a mod changing a system from observations of the original engine running the same system.

[Research library](README.md) · [Coverage and evidence](../progress.md) · [Preset guide](../gameplay.md)
