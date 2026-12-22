"""FrostSerializer F4. Misiones, objetivos, plazos y calendarios de F1."""
import gameevents as base
import society
from effects import variants
from scenarios import ZERO
from tables import check, string, u

HEAD = dict(id="id", name="name")
SCHEMAS = {
    "config":dict(directories="*+directory", schedules="*+schedule"),
    "directory":dict(name="name", id="id", entries="*+quest"),
    "quest":dict(HEAD, timeout="timeout", complete_on_timeout="bool", quest_type="int",
                 max_occurrences="int", simultaneous="int", objectives="*objective",
                 initial="*effect", success="*effect", failure="*effect", problem="id", settlement="id",
                 display="name", description="name", time_left="name", priority="float", hide_timer="bool",
                 change_color="bool", icon="tile", ignore_height="bool"),
    "schedule":dict(HEAD, stages="*stage", start="moment", display="name", description="name", icon="tile"),
    "stage":dict(quest="id", finish="moment", weights="*weight", text="name", icon="tile"),
    "weight":dict(objective_type="int", weight="float")
}
TIMEOUTS = variants("Timeout", {
    "FixedDuration":dict(duration="interval"), "AbsoluteTime":dict(moment="moment"),
    "GameActTime":dict(moment="moment"), "QuestExpireTime":dict(quest="id")
})
COMMON = dict(id="id", conditions="*condition", update="bool", text="name", description="name",
              remaining="bool", hidden="bool", mandatory="bool", icon="tile", highlights="*highlight")
ACTIVE = dict(count="int", existing="bool", keep="bool", asleep="bool")
GATHER = dict(amount="integer", existing="bool", decrease="bool")
DESTINATIONS = dict(expedition="id", destinations="*id")
UNLOAD = dict(amount="integer", expedition="id", existing="bool", incoming="bool")
OBJECTIVES = variants("QuestObjective", {
    "ActivateBuildingOfCategory":dict(category="id", **ACTIVE),
    "ActivateBuildingOfType":dict(buildings="*id", **ACTIVE),
    "ActivateSociotech":dict(laws="*id"),
    "AddLabelToAgents":dict(count="int", agent="int", labels="label_group", label="id", decrease="bool"),
    "ApplyDiscontentBonus":dict(reason="id", absent="bool"),
    "AssignAgents":dict(agent="int", count="integer", existing="bool", role="int", minimum="int",
                        reduce_alive="bool", label="id"),
    "BuildSettlement":dict(expedition="id", sites="*id"), "BuildSettlementRoad":dict(settlement="id"),
    "CompleteQuest":dict(quest="id"), "ConstructBuildingOfType":dict(buildings="*id", count="int", existing="bool"),
    "Custom":dict(custom="name", quantity="int", bound="bool"),
    "DeconstructBuildingOfType":dict(buildings="*id", count="int"),
    "DisbandExpedition":dict(outposts="bool", fail_loss="bool"),
    "EmployAutomatons":dict(fraction="float"),
    "EmployWorkersInWorkplace":dict(agent="int", count="int", workplaces="*id", existing="bool"),
    "EndGame":dict(endings="*id", victory="int", iron_man="int", ending_conditions="*condition"),
    "EvacuationCapacityTier":dict(tier="int", incoming="bool"),
    "ExploreExpeditionSite":{}, "FormExpedition":dict(expeditions="*id"),
    "GatherFoodRations":dict(quality="int", **GATHER),
    "GatherResource":dict(resource="id", **GATHER),
    "GatherResourcePerAgent":dict(agent="int", labels="label_group", resource="id", amount="uint",
                                  existing="bool", update_max="bool"),
    "GeneratorConstructionStepFinished":dict(step="id"),
    "HeatBuildingOfCategory":dict(category="id", temperature="id", count="integer", existing="bool", fail_drop="bool"),
    "HeatHousesWithSingleHeater":dict(heater="id", residents="int"),
    "ImproveSettlement":dict(improvement="id", settlement="id"),
    "IncreasePopulation":dict(agent="int", count="int", existing="bool"),
    "Produce":dict(quantity="int", blueprints="*id"),
    "RaiseAverageHope":dict(minimum="float"), "ReachEfficiencyInPlace":dict(minimum="float"),
    "ReachExpeditionDestination":DESTINATIONS,
    "ReachStatisticLevelForAgents":dict(filter="filter", count="integer", reduce_alive="bool"),
    "ReduceAverageDiscontent":dict(maximum="float"),
    "RemoveLabelFromAgents":dict(agent="int", labels="label_group", label="id", goal="int", count="int", decrease="bool"),
    "RenameCity":dict(expected="name"),
    "RescueSurvivors":dict(agent="int", count="int", escorted="bool", existing="bool", reached_city="bool", site="id"),
    "ResearchTechnology":dict(technology="id"), "RetrieveArtifact":dict(artifact="id", existing="bool", fail_frozen="bool"),
    "RetrieveExpeditionSiteReveals":dict(sites="*id"),
    "SatisfyCitizenNeed":dict(need="id", count="integer", keep="bool", existing="bool", fail_drop="bool",
                              reduce_alive="bool", reduce_present="bool"),
    "SendExpedition":dict(expedition="id", destination="id"), "SendImproveSettlement":dict(improvement="id"),
    "ShelterPeople":dict(count="int"), "UnloadAgents":dict(classes="*id", **UNLOAD, update_max="bool"),
    "UnloadResource":dict(resource="id", **UNLOAD), "UseAbility":dict(ability="id", count="int"),
    "WorkplaceReachWorkSafetyLevel":dict(safety="id")
})
POLY = dict(timeout=TIMEOUTS, objective={k:dict(COMMON, **v) for k,v in OBJECTIVES.items()},
            highlight={k:base.SELECTORS[k] for k in ("FrostpunkBuildingsSelector","FrostpunkExpeditionSitesSelector")})


class Reader(base.Reader):
    def get(self, kind, depth=0):
        check(depth < 60, "profundidad")
        at = self.pos
        if kind == "uint":
            return int.from_bytes(self.take(4),"little")
        if kind in POLY:
            if kind == "timeout":
                length = self.take(1)[0]
                if not length:
                    return None
                cls = self.take(length).decode("ascii")
            else:
                cls = self.string()
            check(cls in POLY[kind], f"{kind} desconocido {cls!r} en {at}")
            spec,obj = POLY[kind][cls], dict(kind=cls, codec=kind)
        elif kind in SCHEMAS:
            spec,obj = SCHEMAS[kind], {}
        else:
            return super().get(kind,depth)
        for field,codec in spec.items():
            try:
                obj[field] = self.get(codec,depth+1)
            except ValueError as exc:
                raise ValueError(f"{obj.get('kind',kind)}.{field} en {at}: {exc}") from exc
        obj.update(at=at,end=self.pos)
        return obj


# Valores de GetObjectiveType verificados contra la imagen del perfil de F1.
TYPES = {
    "FrostpunkCustomQuestObjective":1,
    "FrostpunkEndGameQuestObjective":2,
    "FrostpunkGatherResourceQuestObjective":3,
    "FrostpunkGatherResourcePerAgentQuestObjective":4,
    "FrostpunkGatherFoodRationsQuestObjective":5,
    "FrostpunkResearchTechnologyQuestObjective":6,
    "FrostpunkActivateSociotechQuestObjective":7,
    "FrostpunkUseAbilityQuestObjective":9,
    "FrostpunkCompleteQuestQuestObjective":10,
    "FrostpunkReachEfficiencyInPlaceQuestObjective":11,
    "FrostpunkHeatHousesWithSingleHeaterQuestObjective":13,
    "FrostpunkEmployWorkersInWorkplaceQuestObjective":14,
    "FrostpunkEmployAutomatonsQuestObjective":15,
    "FrostpunkProduceQuestObjective":16,
    "FrostpunkConstructBuildingOfTypeQuestObjective":19,
    "FrostpunkDeconstructBuildingOfTypeQuestObjective":20,
    "FrostpunkActivateBuildingOfTypeQuestObjective":21,
    "FrostpunkActivateBuildingOfCategoryQuestObjective":22,
    "FrostpunkHeatBuildingOfCategoryQuestObjective":23,
    "FrostpunkIncreasePopulationQuestObjective":24,
    "FrostpunkAddLabelToAgentsQuestObjective":25,
    "FrostpunkRemoveLabelFromAgentsQuestObjective":26,
    "FrostpunkAssignAgentsQuestObjective":27,
    "FrostpunkReachStatisticLevelForAgentsQuestObjective":29,
    "FrostpunkSatisfyCitizenNeedQuestObjective":31,
    "FrostpunkApplyDiscontentBonusQuestObjective":32,
    "FrostpunkReduceAverageDiscontentQuestObjective":33,
    "FrostpunkRaiseAverageHopeQuestObjective":34,
    "FrostpunkFormExpeditionQuestObjective":35,
    "FrostpunkDisbandExpeditionQuestObjective":36,
    "FrostpunkExploreExpeditionSiteQuestObjective":37,
    "FrostpunkRetrieveExpeditionSiteRevealsQuestObjective":38,
    "FrostpunkRescueSurvivorsQuestObjective":39,
    "FrostpunkRetrieveArtifactQuestObjective":40,
    "FrostpunkShelterPeopleQuestObjective":42,
    "FrostpunkReachExpeditionDestinationQuestObjective":43,
    "FrostpunkSendExpeditionQuestObjective":44,
    "FrostpunkUnloadResourceQuestObjective":45,
    "FrostpunkUnloadAgentsQuestObjective":46,
    "FrostpunkEvacuationCapacityTierQuestObjective":47,
    "FrostpunkImproveSettlementQuestObjective":48,
    "FrostpunkSendImproveSettlementQuestObjective":49,
    "FrostpunkGeneratorConstructionStepFinishedQuestObjective":51,
    "FrostpunkWorkplaceReachWorkSafetyLevelQuestObjective":52,
    "FrostpunkBuildSettlementQuestObjective":53,
    "FrostpunkBuildSettlementRoadQuestObjective":54,
    "FrostpunkRenameCityQuestObjective":55,
}


def encode(kind, obj, depth=0):
    check(depth < 60, "profundidad")
    if kind == "uint":
        check(type(obj) is int and 0 <= obj <= 0xffffffff, "entero sin signo")
        return u(obj)
    if kind.startswith("*"):
        check(len(obj) <= society.LIMIT, "contador")
        return u(len(obj))+b"".join(encode(kind[1:],x,depth+1) for x in obj)
    if kind.startswith("+"):
        return b"\1"+encode(kind[1:],obj,depth+1)
    if kind == "timeout" and obj is None:
        return b"\0"
    lead = b""
    if kind in POLY:
        cls = obj["kind"]
        check(cls in POLY[kind], f"{kind} desconocido {cls!r}")
        lead = bytes([len(cls)])+cls.encode("ascii") if kind=="timeout" else string(cls)
        spec = POLY[kind][cls]
    elif kind in SCHEMAS:
        spec = SCHEMAS[kind]
    else:
        return base.encode(kind,obj,depth)
    return lead+b"".join(encode(c,obj[k],depth+1) for k,c in spec.items())


def indexes(model):
    idx = {k:society.index(model[k]) for k in ("directories","schedules")}
    idx["quests"] = society.index(x for d in model["directories"] for x in d["entries"])
    idx["objectives"] = society.index(o for x in idx["quests"].values() for o in x["objectives"])
    society.index(x for table in idx.values() for x in table.values())
    check(idx["directories"] and idx["quests"], "tabla vacía")
    # El nombre es local a la misión. Hay objetivos sin nombre que solo tienen GUID.
    custom = {}
    for x in idx["quests"].values():
        for o in x["objectives"]:
            if o.get("custom"):
                key = (x["id"],o["custom"])
                check(key not in custom, "objetivo personalizado ambiguo")
                custom[key] = o
    idx["custom"] = custom
    return idx


def minute(moment):
    time = moment["time"]
    base.clock(time)
    check(0 <= moment["day"] <= 65535, "día")
    return (moment["day"]*24+time["hour"])*60+time["minute"]


def stage_weights(stage, quest):
    """GetWeight devuelve uno si falta el tipo. Los pesos se suman por instancia."""
    weights = {}
    for row in stage["weights"]:
        key = row["objective_type"]
        check(key in TYPES.values() and key not in weights and row["weight"] >= 0, "peso o tipo de objetivo")
        weights[key] = row["weight"]
    kinds = [TYPES[o["kind"]] for o in quest["objectives"]]
    check(set(weights)<=set(kinds), "peso sin objetivo")
    values = [weights.get(k,1.0) for k in kinds]
    total = sum(values)
    check(total > 0, "etapa sin peso")
    return [dict(id=o["id"],kind=o["kind"],objective_type=k,weight=w,share=w/total)
            for o,k,w in zip(quest["objectives"],kinds,values)]


def validate(model):
    idx = indexes(model)
    for x in idx["quests"].values():
        check(x["name"] and x["quest_type"] in range(12), "nombre o tipo de misión")
        for field in ("max_occurrences","simultaneous"):
            check(x[field]==-1 or x[field]>0, "límite de misión")
        check(x["timeout"] or not x["complete_on_timeout"], "cierre sin plazo")
        for n in society.walk(x):
            if "quest" in n:
                check(n["quest"] in idx["quests"] or
                      (n["quest"]==ZERO and n["kind"]=="FrostpunkSetSiteMarkedEffect"), "misión sin destino")
                if "objective" in n:
                    check((n["quest"],n["objective"]) in idx["custom"], "objetivo personalizado sin destino")
            if "schedule" in n:
                check(n["schedule"] in idx["schedules"], "calendario sin destino")
            if n["kind"]=="FrostpunkFixedDurationTimeout":
                t = n["duration"]
                check(t["value"]>0 and t["unit"] in (0,1,2), "duración")
            if "moment" in n:
                minute(n["moment"])
            if "comparison" in n:
                check(n["comparison"] in range(6), "comparación")
            if "children" in n:
                check(n["operator"] in (0,1,2) and n["children"] and
                      (n["operator"]!=2 or len(n["children"])==1), "operador o aridad")
            if "operands" in n:
                check(n["operator"] in range(4) and n["operands"], "aritmética")
            for k in ("probability","max_fraction"):
                if n.get(k) is not None:
                    check(0<=n[k]<=1, "fracción")
    for schedule in model["schedules"]:
        last = minute(schedule["start"])
        check(schedule["stages"], "calendario vacío")
        for stage in schedule["stages"]:
            check(stage["quest"] in idx["quests"], "misión de etapa")
            finish = minute(stage["finish"])
            check(finish>last, "orden de etapas")
            stage_weights(stage,idx["quests"][stage["quest"]])
            last = finish
    return model


def parse(data):
    q = Reader(data)
    model = q.get("config")
    q.end()
    return validate(model)


def serialize(model):
    return encode("config",validate(model))
