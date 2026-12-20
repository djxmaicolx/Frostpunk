"""FrostSerializer F4. Directorios, eventos, disparadores y grupos de prioridad."""
import struct

import tree_dilemmas as base
import tree_society as society
from tree_scenarios import ZERO
from tree_tables import check, string, u

SCHEMAS = {
    **{k:base.SCHEMAS[k] for k in ("case","possibility","time","space","amount","union_part","custom_space","survivor")},
    "config": dict(directories="*+directory", defaults="*id", groups="*+group"),
    "directory": dict(base.HEAD, entries="*+event"),
    "event": dict(base.HEAD, comments="name", enabled="bool", probability="float",
                  triggers="*trigger", conditions="*condition", effects="*effect"),
    "group": dict(base.HEAD, times="*time"),
    "moment": dict(day="day", time="time"),
}
PERIOD = dict(period="interval", delay="interval")
ASSIGNMENT = dict(role="int", change="int")
IMPROVEMENT = dict(settlement="id", improvement="id")
TRIGGERS = base.effects.variants("EventTrigger", {
    "BeforeGameStarted":{}, "GameStarted":{}, "Time":dict(moment="moment"),
    "GameActTime":dict(moment="moment", act="id"), "Periodic":PERIOD,
    "RandomTimeOfDay":dict(earliest="time", latest="time", days="int"),
    "LocalPeriodic":dict(template="id", **PERIOD),
    "PriorityGroup":dict(priority_group="id", priority="real"),
    "ConsoleCommand":dict(command="name"), "MessageClosed":dict(message="id"),
    "SequenceSignal":dict(signal="id"), "QuestStarted":dict(quest="id"),
    "QuestFinished":dict(quest="id", result="int"),
    "ScheduleQuestDeadlineMissed":dict(deadline="int", schedule="id"),
    "WeatherChanged":dict(after="id", before="id"),
    "ResourceAmountChanged":dict(resource="id", change="int", amount="int"),
    "ResourceCapacityReached":dict(resource="id"), "ResourceSourceDepleted":dict(template="id"),
    "RigorChanged":dict(after="id", before="id"), "PlaceDeterioration":dict(template="id"),
    "BuildingWork":dict(template="id", work="int", change="int"),
    "BuildingActivation":dict(template="id", change="int"),
    "GeneratorStressLevelChanged":dict(level="id"), "CitizenAssignmentChanged":ASSIGNMENT,
    "PlaceAssignmentChanged":ASSIGNMENT, "AgentStatisticLevelChanged":dict(change="change_filter"),
    "CitizenNeedSatisfaction":dict(need="id", change="int"),
    "AgentLost":dict(loss="id", agent="int", death_only="bool", absent="int", corpse="int"),
    "AgentLabel":dict(label="id", change="int"), "AIEvent":dict(event_type="id"),
    "TechnologyResearch":dict(technology="id", change="int"), "TechnologyUnlocked":dict(technology="id"),
    "SociotechActivated":dict(law="id"), "SocialAttitudes":dict(change="int", parameter="int", threshold="float"),
    "ExpeditionSent":{}, "ExpeditionReturned":dict(escorting="bool", technology_only="bool"),
    "ExpeditionDestinationReached":{}, "ExpeditionTask":dict(task="int", change="int", target="name"),
    "ExpeditionSiteStateChanged":dict(template="id", change="int"), "OutpostAbandoned":{},
    "OutpostTransportReachedTarget":dict(template="id"), "SurvivorGroupReachedCity":dict(escorted="int"),
    "WorldMapStormReachedDestination":{}, "SettlementImprovementAdded":IMPROVEMENT,
    "SettlementImprovementOrdered":IMPROVEMENT, "GeneratorConstructionStepFinished":dict(step="id"),
    "GeneratorConstructionProgress":dict(step="id", progress="float"),
    "WorkSafetyAccident":dict(template="id"), "WorkSafetyChanged":dict(reason="int"),
    "AbilityUsed":dict(ability="id"), "ShipmentOrdered":{}, "OrderedShipmentReachedCity":{}
})
TRIGGERS.update(FrostpunkMaxSupportLimitReached={}, FrostpunkBodyRemovedFromBurialPlace={},
                FrostpunkSourceGatheringStartedTrigger={}, FrostpunkSourceExtractionStartedTrigger={},
                FrostpunkToxicGasesChangedTrigger=dict(ascending="bool"),
                FrostpunkAgentDisplayNameChangedTrigger=dict(agent_name="wide"))
TRIGGERS = {k:dict(id="id", **v) for k,v in TRIGGERS.items()}

EFFECTS = {**base.combine("effect"), **base.EFFECTS, **base.effects.variants("Effect", {
    "ModifyGameplayStatisticValue":dict(statistic="id", value="real"),
    "ModifyWorldMap":dict(base.EFFECTS["FrostpunkModifyWorldMapEffect"], setups="*name"),
    "AddCameraBoundsPoint":{}, "AddPlaceMalfunction":dict(malfunction="id"),
    "AddSiteReveals":dict(sites="*id"), "AddUnloadPoint":{},
    "ConsolePrint":dict(message="name", level="int", context="bool", parameters="*parameter"),
    "CreateBuilding":dict(template="id", construction="bool", effects="*effect"),
    "CreateSurvivoursDilemma":dict(dilemma="id"),
    "CreateTutorialMessage":dict(message="id", remove="*condition", context="bool"),
    "DebugDisableAnselCameraLimits":{}, "DebugSetWeather":dict(weather="id"),
    "ExploreSite":dict(state_only="bool"), "ModifyCitizenNeed":dict(need="id", change="float"),
    "Preload":dict(dilemmas="*id"), "ProfileProgress":dict(progress="id"),
    "RemoveLocalizationTag":dict(tag="name"), "RemoveTag":dict(tag="id"),
    "SetSelectable":dict(selectable="bool"), "TimelapseSegmentStart":dict(segment="id")
})}
ELAPSED = dict(comparison="int", time="interval")
INCOMING = dict(incoming="bool")
NEGATE = dict(negate="bool")
CONDITIONS = {"ConstantBooleanExpression":dict(value="bool"), **base.combine("condition"), **base.CONDITIONS, **base.effects.variants("Expression", {
    "AgentTargetActivityCheck":dict(activity="id"), "ArtifactWasRetrieved":dict(artifact="id", **NEGATE),
    "AverageAgentStatisticCheck":dict(selector="selector", conditions="*condition", filter="filter"),
    "BuildingIsOfCategory":dict(category="id", **NEGATE), "CurrentGameActCheck":dict(act="id", **NEGATE),
    "DifficultyComparison":dict(comparison="int", difficulty="id"), "EntityIsInsideHeatZone":NEGATE,
    "EvacuationLaunchable":INCOMING, "ExpeditionSiteStateCheck":dict(state="int", **NEGATE),
    "ExpeditionSitesOfTypeStateCheck":dict(site_type="id", state="int", **NEGATE),
    "GeneratorConstructionStepIsFinished":dict(step="id", **NEGATE), "GeneratorIsActive":NEGATE,
    "LabourStrikeRiskComparison":dict(comparison="int", risk="id"),
    "PlacementAreaHasBoundEntities":dict(conditions="*condition"),
    "ProductionBlueprintIsActive":dict(blueprint="id", **NEGATE),
    "SeasonalGimmickIsActive":dict(gimmick="id"),
    "SociotechActivationCooldownIsExpired":NEGATE, "SteamLevelCheck":dict(comparison="int", level="id"),
    "TechnologyIsBeingResearched":dict(technology="id", **NEGATE),
    "TimeSinceImprovementAddComparison":dict(improvement="id", settlement="id", **ELAPSED),
    "TimeSinceLastEventExecutionComparison":dict(event="id", **ELAPSED),
    "TimeSinceLastQuestFinishComparison":dict(quest="id", **ELAPSED), "TimeSinceLastStrikeComparison":ELAPSED,
    "TimeSinceSociotechActivationComparison":dict(law="id", **ELAPSED),
    "TimeToGlobalTemperatureChangeComparison":dict(change="int", **ELAPSED),
    "VariableValueBoolean":dict(is_global="bool", variable="name"), "WeatherCheck":NEGATE
})}
SELECTORS = {**base.SELECTORS, **base.effects.variants("Selector", {
    "AgentsOnExpedition":dict(agent="int"), "ExpeditionsMovingToLocation":{},
    "Expeditions":dict(expedition="id", sent="int"), "Troublemakers":{}
})}
INTEGER = {**base.INTEGER, **base.effects.variants("Expression", {
    "QuestScheduleStatusCheck":dict(schedule="id", **NEGATE),
    "AgentsAssignedToPlace":dict(role="int", labels="label_group", **NEGATE),
    "EvacuationCapacityTier":INCOMING, "POISpace":dict(space="int", activity="id", minimum="int"),
    "RecentlyResolvedManifestationCount":dict(problem="id", resolution="int"),
    "TransportedAgentsCount":dict(labels="label_group"), "UnloadedResourceAmount":dict(resource="id", **INCOMING)
})}
REAL = {**INTEGER, **base.REAL, **base.effects.variants("Expression", {
    "AverageCitizenNeedFrustration":dict(need="id", **base.AVERAGE), "CitizenDiscontent":{},
    "CitizenNeedFrustration":dict(need="id"), "ConvertIntegerToFloat":dict(value="integer"),
    "EvacuationMaxCapacityFillPercentage":INCOMING, "EvacuationProvisionsFillPercentage":INCOMING,
    "EvacuationProvisionsUsagePercentage":INCOMING, "GameplayStatisticValue":dict(statistic="id"),
    "PlaceEfficiency":{}
})}
LEVELS = dict(first="id", second="id")
# Solo se admiten las combinaciones de clase y contexto constatadas en F1.
for name in ("AbandonOutpost ChangeExpeditionResources ChangePlayerSelection DestroyStationingExpedition "
             "DismantleOutpost FinishTask GiveRandomTechnologyToStationingExpedition HackShowSociotechPanel "
             "KillAgentsInSettlement OrderStationingExpeditionToPerformTask RepairPlaceMalfunction "
             "ResetAbilityCooldown ResetSociotechActivationCooldown ResolveManifestation RetrieveArtifact "
             "SeasonalGimmickProgress SetSiteVariant ShowTechnologyPanel UpgradeSnowStage").split():
    del EFFECTS["Frostpunk"+name+"Effect"]
for name in ("AgentActivityGroupPreferenceCheck","AgentActivityPreferenceCheck"):
    del CONDITIONS["Frostpunk"+name+"Expression"]
for name in ("CitizenAssignedPlace","ExpeditionsAtLocation"):
    del SELECTORS["Frostpunk"+name+"Selector"]


def expressions(source, names):
    return base.abilities.subset(source, (k if k in source else "Frostpunk"+k+"Expression" for k in names.split()))


POLY = {
    "trigger":TRIGGERS, "condition":CONDITIONS, "effect":EFFECTS, "selector":SELECTORS,
    "filter":dict(base.POLY["filter"], FrostpunkCitizenWarmthFilter=LEVELS),
    "change_filter":dict(FrostpunkCitizenHealthChangeFilter=LEVELS, FrostpunkCitizenNutritionChangeFilter=LEVELS),
    "integer":expressions(INTEGER, "ArithmeticIntegerExpression ConstantIntegerExpression CountExpression "
              "AbilityUseCount ActiveQuestCount AgentsAssignedToPlace DilemmaChoiceSelectionCount EventExecutionCount "
              "FinishedQuestCount FoodRationAmount QuestScheduleStatusCheck RecentlyResolvedManifestationCount "
              "ResourceAmount TransportedAgentsCount UnloadedAgentsCount UnloadedResourceAmount VariableValueInteger "
              "WorkplacesOnStrikeCount RoundExpression"),
    "real":expressions(REAL, "ArithmeticFloatExpression ConstantFloatExpression ConstantIntegerExpression CountExpression "
           "ActiveQuestCount AverageCitizenDiscontent AverageCitizenHope AverageCitizenNeedFrustration CitizenDiscontent "
           "CitizenNeedFrustration DilemmaChoiceSelectionCount EntityFraction EvacuationCapacityTier "
           "EvacuationMaxCapacityFillPercentage EvacuationProvisionsFillPercentage EvacuationProvisionsUsagePercentage "
           "EventExecutionCount FinishedQuestCount GameplayStatisticValue GeneratorStress PlaceEfficiency ResourceAmount "
           "SettlementStatistic"),
    "operand":expressions(REAL, "ArithmeticFloatExpression ConstantFloatExpression CountExpression "
              "AverageCitizenNeedFrustration ConvertIntegerToFloat EntityFraction POISpace"),
    "int_operand":expressions(INTEGER, "ArithmeticIntegerExpression ConstantIntegerExpression CountExpression "
                  "VariableValueInteger RoundExpression"),
    "enumeration":base.combine("enumeration"),
    "expression":expressions({**REAL, **base.POLY["expression"], **CONDITIONS},
                 "ArithmeticIntegerExpression ConstantBooleanExpression ConstantFloatExpression ConstantIntegerExpression "
                 "EnumerationValue TransportedAgentsCount"),
    "parameter":expressions(REAL, "AverageCitizenHope AverageCitizenNeedFrustration QuestScheduleStatusCheck")
}
SHORT = base.abilities.SHORT | {"expression", "change_filter"}


class Reader(base.Reader):
    def get(self, kind, depth=0):
        check(depth < 60, "profundidad")
        at = self.pos
        if kind == "day":
            return struct.unpack("<H", self.take(2))[0]
        if kind == "wide":
            while self.take(2) != b"\0\0":
                check(self.pos-at <= 8192, "texto UTF-16")
            return self.data[at:self.pos-2].decode("utf-16le")
        if kind in POLY:
            cls = self.take(self.take(1)[0]).decode("ascii") if kind in SHORT else self.string()
            check(cls in POLY[kind], f"{kind} desconocido {cls!r} en {at}")
            spec, obj = POLY[kind][cls], dict(kind=cls, codec=kind)
        elif kind in SCHEMAS:
            spec, obj = SCHEMAS[kind], {}
        else:
            return super().get(kind, depth)
        for field, codec in spec.items():
            try:
                obj[field] = self.get(codec, depth+1)
            except ValueError as exc:
                raise ValueError(f"{obj.get('kind',kind)}.{field} en {at}: {exc}") from exc
        if kind in POLY or kind in ("directory","event","group"):
            obj.update(at=at, end=self.pos)
        return obj


def encode(kind, obj, depth=0):
    check(depth < 60, "profundidad")
    if kind == "day":
        check(type(obj) is int and 0 <= obj <= 65535, "día")
        return struct.pack("<H", obj)
    if kind == "wide":
        raw = obj.encode("utf-16le")
        check(len(raw) <= 8192 and "\0" not in obj, "texto UTF-16")
        return raw+b"\0\0"
    if kind == "byte":
        check(type(obj) is int and 0 <= obj <= 255, "byte")
        return bytes([obj])
    if kind.startswith("*"):
        check(len(obj) <= society.LIMIT, "contador")
        return u(len(obj)) + b"".join(encode(kind[1:], x, depth+1) for x in obj)
    if kind.startswith("+"):
        return b"\1"+encode(kind[1:],obj,depth+1)
    if kind.startswith("?"):
        return b"\0" if obj is None else b"\1"+encode(kind[1:],obj,depth+1)
    lead = b""
    if kind in POLY:
        cls = obj["kind"]
        check(cls in POLY[kind], f"{kind} desconocido {cls!r}")
        lead = bytes([len(cls)])+cls.encode("ascii") if kind in SHORT else string(cls)
        spec = POLY[kind][cls]
    elif kind in SCHEMAS:
        spec = SCHEMAS[kind]
    else:
        return base.encode(kind, obj, depth)
    return lead + b"".join(encode(c,obj[k],depth+1) for k,c in spec.items())


def indexes(model):
    idx = {k:society.index(model[k]) for k in ("directories","groups")}
    idx["events"] = society.index(x for y in model["directories"] for x in y["entries"])
    idx["triggers"] = society.index(t for x in idx["events"].values() for t in x["triggers"])
    society.index(x for group in idx.values() for x in group.values())
    check(all(idx.values()), "tabla vacía")
    return idx


def clock(t):
    check(0 <= t["hour"] < 24 and 0 <= t["minute"] < 60, "hora")


def validate(model):
    idx = indexes(model)
    check(all(k in idx["directories"] for k in model["defaults"]), "directorio predeterminado")
    for group in model["groups"]:
        for t in group["times"]:
            clock(t)
    for x in idx["events"].values():
        # En el propio archivo existen probabilidades 8 y 100.
        check(x["probability"] >= 0, "probabilidad del evento")
        for n in society.walk(x):
            if "priority_group" in n:
                check(n["priority_group"] in idx["groups"], "grupo de prioridad")
            for field in ("event","forced_event"):
                if n.get(field,ZERO) != ZERO:
                    check(n[field] in idx["events"], "evento sin destino")
            if "moment" in n:
                clock(n["moment"]["time"])
            for field in ("earliest","latest","begin","end_time"):
                if field in n:
                    clock(n[field])
            if "days" in n:
                check(n["days"] > 0, "periodo en días")
            for field in ("period","delay","spread","time"):
                t = n.get(field)
                if isinstance(t,dict) and "unit" in t:
                    check(t["unit"] in (0,1,2) and t["value"] >= 0, "intervalo")
            if "comparison" in n:
                check(n["comparison"] in range(6), "comparación")
            if "children" in n:
                check(n["operator"] in (0,1,2) and n["children"] and
                      (n["operator"] != 2 or len(n["children"])==1), "operador o aridad")
            if "operands" in n:
                check(n["operator"] in range(4) and n["operands"], "aritmética")
            for field in ("probability","max_fraction","decay"):
                if n.get(field) is not None:
                    special = (field == "max_fraction" and n["kind"] == "FrostpunkAssignAgentsEffect"
                               and n[field] == 999)
                    check(0 <= n[field] <= 1 or special, "fracción")
    return model


def parse(data):
    q = Reader(data)
    model = q.get("config")
    q.end()
    return validate(model)


def serialize(model):
    return encode("config",validate(model))
