# The 200-system catalog

**Steam Frostpunk 1.6.1 for macOS · 27 December 2026.** The 200 engine systems have three independent classifications. Each column gives the strongest recorded evidence for that system. The 149 configuration templates in FrostEditor are a separate inventory.

- **Play evidence** ranges from a specific result to a recorded class registration. Editor-only entries belong to tools outside campaign play.
- **Engine evidence** distinguishes a method observed in a session from statically traced relationships and class identification.
- **Mod evidence** distinguishes a change observed in a game session from an offline or in-memory test and a read-only result. A mod can exercise several rows.

The review found specific play results for **83 systems**, recorded a method for **62** and observed mod changes in **20**. For example, the housing and heat tests account for separate rows even though they came from the same city. [Housing and heating](city.md#building-authoring-and-instance-tests) · [Coverage and methodology](../progress.md) · [Research library](README.md)

| ID | Engine class | Play evidence | Engine evidence | Mod evidence |
| --- | --- | --- | --- | --- |
| 000 | `FrostpunkValidationSystem` | No attributed signal | Traced relationships | Lab only |
| 001 | `FrostpunkVersionCompatibilitySystem` | Recorded execution | Observed method | Lab only |
| 002 | `FrostpunkDifficultySystem` | Observed result | Observed method | Lab only |
| 003 | `FrostpunkTimeSystem` | Observed result | Observed method | Lab only |
| 004 | `FrostpunkCheatSystem` | Class registration | Traced relationships | Lab only |
| 005 | `FrostpunkGameplayInputSystem` | Observed result | Observed method | Lab only |
| 006 | `FrostpunkMainMenuInputSystem` | Observed result | Traced relationships | Lab only |
| 007 | `FrostpunkGameplayCameraSystem` | Observed result | Traced relationships | Lab only |
| 008 | `FrostpunkTimelapseCameraSystem` | Reported use | Traced relationships | Lab only |
| 009 | `FrostpunkCameraEffectsSystem` | Reported use | Traced relationships | Lab only |
| 010 | `FrostpunkSequenceSupportSystem` | Observed result | Traced relationships | Lab only |
| 011 | `FrostpunkScenarioSystem` | Observed result | Traced relationships | Observed in play |
| 012 | `FrostpunkScene` | Observed result | Traced relationships | Observed in play |
| 013 | `FrostpunkWeatherSystem` | Observed result | Traced relationships | Lab only |
| 014 | `FrostpunkSoundManager` | State change | Traced relationships | Lab only |
| 015 | `FrostpunkAmbientSystem` | Class registration | Traced relationships | Lab only |
| 016 | `FrostpunkFSESystem` | Observed result | Observed method | Lab only |
| 017 | `FrostpunkCollisionMarkerSystem` | Class registration | Traced relationships | Lab only |
| 018 | `FrostpunkGameErrorSystem` | Recorded execution | Observed method | Lab only |
| 019 | `FrostpunkMessageSystem` | Observed result | Traced relationships | Lab only |
| 020 | `FrostpunkMessageProducerSystem` | State change | Traced relationships | Lab only |
| 021 | `FrostpunkModifierSystem` | Observed result | Observed method | Lab only |
| 022 | `FrostpunkEffectExecutor` | Observed result | Observed method | Lab only |
| 023 | `FrostpunkRequirementSystem` | Recorded context | Traced relationships | Lab only |
| 024 | `FrostpunkBlueprintSystem` | Observed result | Traced relationships | Observed in play |
| 025 | `FrostpunkPolicySystem` | Observed result | Traced relationships | Lab only |
| 026 | `FrostpunkPrincipleSystem` | State change | Traced relationships | Lab only |
| 027 | `FrostpunkUnlocksSystem` | Observed result | Traced relationships | Observed in play |
| 028 | `FrostpunkTutorialSystem` | Observed result | Observed method | Lab only |
| 029 | `FrostpunkAchievementsSystem` | Observed result | Observed method | Lab only |
| 030 | `FrostpunkDLCSystem` | Observed result | Observed method | Lab only |
| 031 | `FrostpunkDiarySystem` | Class registration | Traced relationships | Lab only |
| 032 | `FrostpunkPersistentNotificationSystem` | Class registration | Traced relationships | Lab only |
| 033 | `FrostpunkSociotechSystem` | Observed result | Observed method | Lab only |
| 034 | `FrostpunkOverlaySystem` | Class registration | Traced relationships | Lab only |
| 035 | `FrostpunkPatrolSystem` | State change | Traced relationships | Lab only |
| 036 | `FrostpunkTemperatureOverlaySystem` | Recorded context | Traced relationships | Lab only |
| 037 | `FrostpunkWorkSafetyOverlaySystem` | Recorded context | Traced relationships | Lab only |
| 038 | `FrostpunkCinematicsSystem` | Class registration | Traced relationships | Lab only |
| 039 | `FrostpunkHintsSystem` | Observed result | Observed method | Lab only |
| 040 | `FrostpunkStatisticsSystem` | State change | Traced relationships | Lab only |
| 041 | `FrostpunkGameplayStatisticsSystem` | State change | Traced relationships | Lab only |
| 042 | `FrostpunkAgentActivityEffectsSystem` | Class registration | Traced relationships | Lab only |
| 043 | `FrostpunkStreetBuildingPlacementSystem` | Class registration | Traced relationships | Lab only |
| 044 | `FrostpunkDrawingSystem` | Class registration | Traced relationships | Lab only |
| 045 | `FrostpunkUISupportSystem` | State change | Traced relationships | Lab only |
| 046 | `FrostpunkRandomizationSystem` | Class registration | Located class | Read only |
| 047 | `FrostpunkAnalyticsSystem` | Class registration | Traced relationships | Lab only |
| 048 | `FrostpunkJobSystem` | Observed result | Observed method | Read only |
| 049 | `FrostpunkEnvLightSystem` | Class registration | Traced relationships | Lab only |
| 050 | `FrostpunkPhotoModeSystem` | Recorded context | Traced relationships | Lab only |
| 051 | `FrostpunkHousingAssignmentSystem` | Observed result | Traced relationships | Observed in play |
| 052 | `FrostpunkWorkAssignmentSystem` | Recorded context | Traced relationships | Lab only |
| 053 | `FrostpunkShelterAssignmentSystem` | Recorded context | Traced relationships | Lab only |
| 054 | `FrostpunkTimelapseSystem` | Observed result | Observed method | Lab only |
| 055 | `FrostpunkEditorSupportSystem` | Editor only | Traced relationships | Lab only |
| 056 | `FrostpunkEditorInputSystem` | Editor only | Traced relationships | Lab only |
| 057 | `FrostpunkDebugSystem` | Observed result | Observed method | Lab only |
| 058 | `FrostpunkCollisionSystem` | State change | Traced relationships | Lab only |
| 059 | `FrostpunkGrid` | State change | Traced relationships | Lab only |
| 060 | `FrostpunkCellBlockerSystem` | Class registration | Traced relationships | Lab only |
| 061 | `FrostpunkWalkingSquareSystem` | State change | Traced relationships | Lab only |
| 062 | `FrostpunkEconomy` | Observed result | Traced relationships | Observed in play |
| 063 | `FrostpunkDilemmaSystem` | Observed result | Observed method | Lab only |
| 064 | `FrostpunkTechnologySystem` | Observed result | Traced relationships | Observed in play |
| 065 | `FrostpunkAbilitySystem` | State change | Traced relationships | Lab only |
| 066 | `FrostpunkAlignmentSystem` | State change | Traced relationships | Lab only |
| 067 | `FrostpunkFlagSystem` | State change | Traced relationships | Lab only |
| 068 | `FrostpunkTagSystem` | State change | Traced relationships | Lab only |
| 069 | `FrostpunkDamageSystem` | State change | Traced relationships | Lab only |
| 070 | `FrostpunkAreaDisplaySystem` | State change | Traced relationships | Lab only |
| 071 | `FrostpunkLinearMovementSystem` | State change | Traced relationships | Lab only |
| 072 | `FrostpunkCustomRangeMarkerSystem` | Class registration | Traced relationships | Lab only |
| 073 | `FrostpunkPathFindingSystem` | Observed result | Observed method | Lab only |
| 074 | `FrostpunkCameraBoundsPointSystem` | Class registration | Traced relationships | Lab only |
| 075 | `FrostpunkSelectionSystem` | Observed result | Traced relationships | Observed in play |
| 076 | `FrostpunkUIEntityTrackerSystem` | State change | Traced relationships | Lab only |
| 077 | `FrostpunkCompoundElementReplacerSystem` | State change | Traced relationships | Lab only |
| 078 | `FrostpunkAnimationSystem` | Observed result | Observed method | Lab only |
| 079 | `FrostpunkAnimatedSceneSystem` | Recorded execution | Observed method | Lab only |
| 080 | `FrostpunkTimedAppearanceSystem` | State change | Traced relationships | Lab only |
| 081 | `FrostpunkAISignalDependentAppearanceSystem` | State change | Traced relationships | Lab only |
| 082 | `FrostpunkAlignmentDependentAppearanceSystem` | Class registration | Traced relationships | Lab only |
| 083 | `FrostpunkTechnologyDependentAppearanceSystem` | Class registration | Traced relationships | Lab only |
| 084 | `FrostpunkConstrainedAppearanceSystem` | State change | Traced relationships | Lab only |
| 085 | `FrostpunkAppearanceSystem` | Recorded execution | Observed method | Lab only |
| 086 | `FrostpunkSoundSourceSystem` | Recorded execution | Observed method | Lab only |
| 087 | `FrostpunkGameEntitySystem` | State change | Traced relationships | Lab only |
| 088 | `FrostpunkPlacementBlockerSystem` | Class registration | Traced relationships | Lab only |
| 089 | `FrostpunkPlacementAreaSystem` | Recorded execution | Observed method | Lab only |
| 090 | `FrostpunkAdaptivePropSystem` | State change | Traced relationships | Lab only |
| 091 | `FrostpunkDestructableDoodadSystem` | Class registration | Traced relationships | Lab only |
| 092 | `FrostpunkTemperatureSystem` | State change | Traced relationships | Lab only |
| 093 | `FrostpunkEnvironmentGradientsSystem` | Class registration | Traced relationships | Lab only |
| 094 | `FrostpunkWorldMapAppearanceSystem` | Recorded execution | Observed method | Lab only |
| 095 | `FrostpunkWorldMapSystem` | Observed result | Observed method | Observed in play |
| 096 | `FrostpunkWorldMapMarkerSystem` | Class registration | Traced relationships | Lab only |
| 097 | `FrostpunkWorldMapSightSystem` | State change | Traced relationships | Lab only |
| 098 | `FrostpunkWorldMapRandomizationSystem` | Recorded execution | Observed method | Lab only |
| 099 | `FrostpunkCitySystem` | Class registration | Traced relationships | Lab only |
| 100 | `FrostpunkExpeditionSiteSystem` | Observed result | Observed method | Lab only |
| 101 | `FrostpunkExpeditionUnloadPointSystem` | Observed result | Observed method | Observed in play |
| 102 | `FrostpunkFrostlandShelterSystem` | Observed component | Traced relationships | Lab only |
| 103 | `FrostpunkExpeditionSystem` | Observed result | Observed method | Observed in play |
| 104 | `FrostpunkExpeditionHostSystem` | Observed result | Observed method | Lab only |
| 105 | `FrostpunkOutpostSystem` | Recorded execution | Observed method | Lab only |
| 106 | `FrostpunkOutpostTransportSystem` | Observed result | Observed method | Lab only |
| 107 | `FrostpunkSettlementSystem` | Observed result | Observed method | Lab only |
| 108 | `FrostpunkSurvivorGroupSystem` | Observed result | Observed method | Lab only |
| 109 | `FrostpunkWorldMapStormSystem` | Cross-checked identity | Traced relationships | Lab only |
| 110 | `FrostpunkArtifactSystem` | Class registration | Traced relationships | Lab only |
| 111 | `FrostpunkPlaceActivitySystem` | Observed result | Observed method | Lab only |
| 112 | `FrostpunkPlaceDeteriorationSystem` | Observed component | Traced relationships | Lab only |
| 113 | `FrostpunkPlaceMalfunctionSystem` | Observed result | Traced relationships | Lab only |
| 114 | `FrostpunkPlaceMalfunctionRepairSystem` | Observed result | Traced relationships | Lab only |
| 115 | `FrostpunkGeneratorConstructionSystem` | State change | Traced relationships | Lab only |
| 116 | `FrostpunkWorkSafetySystem` | Observed result | Observed method | Lab only |
| 117 | `FrostpunkLabourStrikeSystem` | Observed result | Observed method | Lab only |
| 118 | `FrostpunkToxicGasesSystem` | Recorded context | Traced relationships | Lab only |
| 119 | `FrostpunkPlaceMarkersSystem` | Recorded execution | Observed method | Lab only |
| 120 | `FrostpunkBurialSystem` | State change | Traced relationships | Lab only |
| 121 | `FrostpunkCitizenStateModificationSystem` | State change | Traced relationships | Lab only |
| 122 | `FrostpunkWorkplaceAppearanceSystem` | State change | Traced relationships | Lab only |
| 123 | `FrostpunkWorkSystem` | State change | Traced relationships | Lab only |
| 124 | `FrostpunkManpowerSystem` | Observed result | Traced relationships | Lab only |
| 125 | `FrostpunkCanteenSystem` | State change | Traced relationships | Lab only |
| 126 | `FrostpunkFuelingStationSystem` | Observed result | Traced relationships | Lab only |
| 127 | `FrostpunkProductionSystem` | Observed result | Observed method | Observed in play |
| 128 | `FrostpunkResourceExtractionSystem` | Observed result | Traced relationships | Observed in play |
| 129 | `FrostpunkResourceGatheringSystem` | Observed result | Traced relationships | Observed in play |
| 130 | `FrostpunkHuntSendingSystem` | Cross-checked identity | Traced relationships | Lab only |
| 131 | `FrostpunkHuntSystem` | Observed result | Traced relationships | Lab only |
| 132 | `FrostpunkMedicalTreatmentSystem` | Cross-checked identity | Traced relationships | Lab only |
| 133 | `FrostpunkBrothelSystem` | State change | Traced relationships | Lab only |
| 134 | `FrostpunkAgentAugmentationSystem` | State change | Traced relationships | Lab only |
| 135 | `FrostpunkBuildingAppearanceSystem` | Cross-checked identity | Traced relationships | Lab only |
| 136 | `FrostpunkBuildingConnectorSystem` | Recorded execution | Observed method | Lab only |
| 137 | `FrostpunkBuildingEconomicsSystem` | Observed result | Observed method | Observed in play |
| 138 | `FrostpunkBuildingSystem` | Observed result | Observed method | Observed in play |
| 139 | `FrostpunkBuildingPlacementSystem` | Observed result | Observed method | Lab only |
| 140 | `FrostpunkBuildingWorkSystem` | Observed result | Observed method | Observed in play |
| 141 | `FrostpunkBuildingWorkAppearanceSystem` | Class registration | Traced relationships | Lab only |
| 142 | `FrostpunkGeneratorSystem` | Observed result | Traced relationships | Observed in play |
| 143 | `FrostpunkSteamSystem` | Observed result | Traced relationships | Lab only |
| 144 | `FrostpunkPassiveEffectsSystem` | State change | Traced relationships | Lab only |
| 145 | `FrostpunkPlaceEntranceSystem` | State change | Traced relationships | Lab only |
| 146 | `FrostpunkVisitorStatisticsSystem` | State change | Traced relationships | Lab only |
| 147 | `FrostpunkMonumentSystem` | Class registration | Located class | Lab only |
| 148 | `FrostpunkHeatAppearanceSystem` | Cross-checked identity | Traced relationships | Lab only |
| 149 | `FrostpunkHeatSystem` | Observed result | Traced relationships | Observed in play |
| 150 | `FrostpunkHeatSensorSystem` | Cross-checked identity | Traced relationships | Lab only |
| 151 | `FrostpunkHeatSensorAppearanceSystem` | Cross-checked identity | Traced relationships | Lab only |
| 152 | `FrostpunkCitizenAppearanceSystem` | State change | Traced relationships | Lab only |
| 153 | `FrostpunkAgentSystem` | State change | Traced relationships | Lab only |
| 154 | `FrostpunkCitizenSystem` | Observed result | Traced relationships | Lab only |
| 155 | `FrostpunkAutomatonSystem` | Observed result | Traced relationships | Lab only |
| 156 | `FrostpunkAutomatonIdleSpotsSystem` | State change | Traced relationships | Lab only |
| 157 | `FrostpunkCitizenFamilySystem` | State change | Traced relationships | Lab only |
| 158 | `FrostpunkCitizenActionSubsystem` | Observed result | Observed method | Lab only |
| 159 | `FrostpunkSocialCommentsSystem` | State change | Traced relationships | Lab only |
| 160 | `FrostpunkRiotSystem` | Class registration | Traced relationships | Lab only |
| 161 | `FrostpunkSocialProblemSystem` | Observed result | Observed method | Lab only |
| 162 | `FrostpunkCitizenWarmthSystem` | State change | Traced relationships | Lab only |
| 163 | `FrostpunkCitizenSafetySystem` | State change | Traced relationships | Lab only |
| 164 | `FrostpunkCitizenNutritionSystem` | Cross-checked identity | Traced relationships | Lab only |
| 165 | `FrostpunkCitizenHealthSystem` | Cross-checked identity | Traced relationships | Lab only |
| 166 | `FrostpunkCitizenNeedsSystem` | Observed result | Observed method | Lab only |
| 167 | `FrostpunkCitizenDiscontentSystem` | Observed result | Traced relationships | Lab only |
| 168 | `FrostpunkCitizenHopeSystem` | Observed result | Traced relationships | Observed in play |
| 169 | `FrostpunkCitizenStabilitySystem` | State change | Traced relationships | Lab only |
| 170 | `FrostpunkAutomatonFuelSystem` | Cross-checked identity | Traced relationships | Lab only |
| 171 | `FrostpunkAutomatonMaintenanceSystem` | Observed result | Traced relationships | Lab only |
| 172 | `FrostpunkAgentStateSystem` | Observed result | Observed method | Lab only |
| 173 | `FrostpunkAgentLabelsSystem` | Observed result | Observed method | Lab only |
| 174 | `FrostpunkCitizenDebugLogSystem` | State change | Traced relationships | Lab only |
| 175 | `FrostpunkAgentAISystem` | Observed result | Observed method | Lab only |
| 176 | `FrostpunkPlaceForAgentSystem` | Observed result | Observed method | Lab only |
| 177 | `FrostpunkAISystem` | Observed result | Observed method | Lab only |
| 178 | `FrostpunkMovementSystem` | Observed result | Observed method | Lab only |
| 179 | `FrostpunkCitizenMovementSystem` | Observed result | Observed method | Lab only |
| 180 | `FrostpunkAutomatonMovementSystem` | State change | Traced relationships | Lab only |
| 181 | `FrostpunkLostAgentSystem` | Observed result | Observed method | Lab only |
| 182 | `FrostpunkAbsentCitizenSystem` | Observed result | Traced relationships | Lab only |
| 183 | `FrostpunkResourceSourceSystem` | Observed result | Traced relationships | Lab only |
| 184 | `FrostpunkResourceSourceAppearanceSystem` | State change | Traced relationships | Lab only |
| 185 | `FrostpunkResourceDropOffSystem` | Class registration | Traced relationships | Lab only |
| 186 | `FrostpunkUndesignatedResourceDepotSystem` | State change | Traced relationships | Lab only |
| 187 | `FrostpunkRadialStreetAppearanceSystem` | Class registration | Traced relationships | Lab only |
| 188 | `FrostpunkStreetSystem` | Observed result | Observed method | Lab only |
| 189 | `FrostpunkStreetPlacementSystem` | Observed result | Observed method | Lab only |
| 190 | `FrostpunkStreetDecorSystem` | State change | Traced relationships | Lab only |
| 191 | `FrostpunkBuildingStreetConnectionSystem` | Recorded execution | Observed method | Lab only |
| 192 | `FrostpunkStreetWorkSystem` | Observed result | Observed method | Lab only |
| 193 | `FrostpunkCurvedAreaSystem` | Recorded execution | Observed method | Lab only |
| 194 | `FrostpunkSnowSystem` | Observed result | Traced relationships | Lab only |
| 195 | `FrostpunkEconomicEstimatesSystem` | State change | Traced relationships | Lab only |
| 196 | `FrostpunkShipmentRequestSystem` | Observed result | Traced relationships | Lab only |
| 197 | `TimelapseCaptureSystem` | Observed result | Traced relationships | Lab only |
| 198 | `FrostpunkQuestSystem` | Observed result | Observed method | Lab only |
| 199 | `FrostpunkGameEventSystem` | Observed result | Observed method | Lab only |
