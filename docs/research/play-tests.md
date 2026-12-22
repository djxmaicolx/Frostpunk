# Gameplay changes verified in Frostpunk

I recorded these tests while playing Steam Frostpunk 1.6.1 on macOS. I used separate campaign profiles and settings for the play tests. I use the isolated SDK examples to show how to export individual changes, and I track the systems affected by the campaign changes in the [system catalog](systems.md).

## The Fall of Winterhome

I played a reference run with the gameplay plan disabled and two modified FrostInvernia runs on Medium. I used FrostFramework r4.23 AUTO for 0.2.0 and finished the campaign with r4.24 AUTO and 0.3.0. I checked the later 0.3.1 research curve separately in the test bench.

### Gathering Post range and coal use

- **Gathering Post.** I changed the base radius from **30 to 60** in FrostInvernia 0.2.0 and confirmed the doubled reach while playing. I later set the radius to **90** and tripled the gathering rates in 0.3.0. My surviving day 5 and day 6 saves from 0.2.0 come after I dismantled the last post, so I recorded the doubled reach as a play observation. I still need a separate measurement using a pile between 60 and 90 for the later profile.
- **Generator.** I reduced the generator's coal requirements and played the completed 0.3.0 run with those changes active. Across heat levels 1 through 4, I changed the activation costs from 6, 12, 18 and 24 to **1, 2, 3 and 4 coal**, and the upkeep factors from 1, 2, 3 and 4 to **0.25, 0.5, 0.75 and 1**. I confirmed lower consumption in play. I read back **19.2 coal per game hour** as the nominal value at heat level 4 with two upgrades, from a base upkeep addition of 24 at an effective factor of 0.80. I also reconciled the day 20 coal balance from **16,887 to 16,450** with **437 coal in recorded maintenance**. That day included a generator outage and repair. I still need an isolated measurement of activation and continuous upkeep at each heat level.
- **Coal production.** I saw coal production double in the 0.3.0 run. In that profile I doubled the configured industrial extraction rates and tripled the rates for piles and ruins. I tracked the steel rate in the saves and recorded the coal result as a play observation. I still need a timed run for each individual coal source.

### Storage, food and industry

| Change | Recorded result | Evidence and scope |
| --- | --- | --- |
| Standard Resource Depots · 0.2.0 | I assigned three depots and increased capacity by **1,800 coal, 600 steel and 600 wood**, respectively. The wood capacity rose from 300 to 900 in the city, a 600-unit contribution from the depot. | FrostTrace city inventory before and after the assignments. The later depot upgrade increased the contribution of each depot by 50%, bringing city limits to 3,600 coal, 1,200 steel and 1,200 wood. The upgraded limits persisted in the checked saves. |
| Starting storage · 0.2.0 | I still started with limits of 900 coal and 300 each for wood, steel, raw food and rations. | Starting capacity and a building's added capacity are different fields. Winterhome's starting profile explains the unchanged starting limits in this run. |
| Starting storage · 0.3.0 | I started with the same stocks and ten times the reference capacity, **9,000 coal and 3,000 each for wood, steel, raw food and rations**. | Matched starting inventory samples. Four large depots and their upgrade later brought coal to 19,800 and wood, steel and rations to 6,600 each. Raw food stayed at 3,000. |
| Cookhouse · 0.2.0 | I read the day 5 and day 6 food histories and found 396 raw food for 1,188 rations and 448 raw food for 1,344 rations after subtracting the recorded Trainer additions. | Both aggregate ratios give **2 raw food to 6 rations**. The histories overlap and were evaluated separately. Intervals without those additions show the same ratio. |
| Cookhouse · 0.3.0 | I checked two later snapshots and found **1,206 raw food for 3,618 rations** and **880 for 2,640**. | Both histories again give 2 to 6. This is measured production in a played campaign from aggregate save histories. A per-batch timing test and the public seven-ration preset are separate checks. |
| Advanced Steelworks · 0.3.0 | I raised the base extraction rate from 13 to 26 per hour. My active automaton at 90% efficiency yielded **23.4 steel per hour**. | Saved extraction rate and delivery queue matched five complete city history hours with 117 units. The other advanced steelworks was inactive in the checked sample. |

### Construction, research and evacuation

| Change | Recorded result | Evidence and scope |
| --- | --- | --- |
| Construction · reference and 0.2.0 | I matched 64 qualifying stock windows to 126 reference works. In 0.2.0, I matched 21 qualifying windows to 48 works of 11 types. In that run I checked 80 nominal construction intervals at half the reference duration. | Paused wood and steel samples around identified work starts. Nominal duration is recorded separately from time to actual completion. |
| Construction · 0.3.0 | I matched 102 recorded nominal intervals across 15 templates to the configured half-duration, and 26 stock windows to 49 works. | Twenty windows matched base tariffs. Six windows covered 17 Houses after a researched discount, at 18 wood and 8 steel each. |
| Repair Station and Evacuation Centre | In my paused comparisons, Repair Station cost **50 wood and 20 steel → 30 and 12**, and Evacuation Centre cost **25 wood and 45 steel → 15 and 25**. | Same templates in the reference and 0.3.0 runs. Nominal durations changed from 5 to 2.5 hours and from 1.5 to 0.75 hours, respectively. |
| Infirmary · 0.3.0 | I placed six Infirmaries across three paused groups, at **24 wood, 12 steel and zero Steam Cores per building**. | Wood and steel changed while positive core balances stayed constant. Placement starting at zero cores and dismantling refunds remain separate tests. |
| Workshop research · 0.3.0 | I matched 65 research starts to completions within continuous run segments. Early examples took 69, 90 and 110 game minutes, against modified base times of 3.5, 4.5 and 5.5 hours. | The data show apparent rates near 300% in those windows. A later upgrade took 276 minutes and exposed a low-efficiency curve issue. The 0.3.1 curve fix passed a model test. |
| Transport and evacuation · 0.3.0 | I shipped **3,000 cargo units** in one transport and reached the 60-person selector value. My final documented shipment carried 54 people. I completed the evacuation with **500 people, 6,550 steel, 10 Steam Cores, 5,000 coal and 5,000 rations**. | Shipments and passenger counts were reconstructed from city state, saves and arrivals. The final objective completed on day 21. Individual deck thresholds and selector increments remain open. |

I used eight Trainer actions to change hope in the completed 0.3.0 run. I used no Trainer resource or speed actions in that run. I did adjust resources and rates in the earlier 0.2.0 run, and accounted for those interventions where they affect the stock and production measurements.

## The public SDK examples

| Example | Evidence for the exact example | Related play evidence |
| --- | --- | --- |
| [Tent](../../examples/Tent.lua) | In A New Home on r4.21, I saw five wood in the menu, paid five on placement and got four back when I dismantled the Tent. | Clearing a completed building and cancelling unfinished construction are separate operations. |
| [Depot](../../examples/Depot.lua) | I checked the single-field export and preparation in the SDK test bench. | I measured the same 600-unit wood contribution from a standard depot in the 0.2.0 campaign profile. I also checked coal, steel and the subsequent upgrade. |
| [Kitchen](../../examples/Kitchen.lua) | I checked the seven-ration export for two raw food in the test bench. | I measured six rations per two raw food across the saved food histories of both modified Winterhome runs. |
| [WinterBalance](../../examples/WinterBalance.lua) | I verified the eleven-field combination in the export and preparation bench. | I tested selected construction, storage and production changes in my Winterhome profiles under their own settings. |

## Other recorded gameplay checks

I also recorded matching resource balances after selected FrostTrainer actions, changes to hope and research state, laws and effects in A New Home, trade route creation in On The Edge, and weather and snow stage transitions in The Last Autumn. The [city research notes](city.md#building-authoring-and-instance-tests) cover the separate derived building and native panel trials. The [map research notes](maps.md) cover custom terrain, assets and live map editing. The [200-system catalog](systems.md) distinguishes evidence of a mod changing a system from observations of the original engine running the same system.

[Research library](README.md) · [Coverage and evidence](../progress.md) · [Preset guide](../gameplay.md)
