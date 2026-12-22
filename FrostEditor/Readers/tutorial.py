"""FrostSerializer F4. Eventos y condiciones de FrostpunkTutorialConfig."""
import gameevents as base
import society
from tables import check, string, u

ACTIVATED = "FrostpunkTutorialHookActivatedExpression"
SIMPLE = "FrostpunkTutorialSimpleHook"
BOOLEAN = "BooleanOperationExpression"
SCHEMAS = {
    "config":dict(events="*+event",enabled="bool"),
    "event":dict(name="name",id="id",conditions="*condition",enabled="bool",wait_world_map="bool",
                 effects="*effect",silent_scenarios="*id")
}
HOOKS = {"FrostpunkTutorial"+key+"Hook":spec for key,spec in {
    "GameTime":dict(moment="moment"), "Simple":dict(signal="int"),
    "Message":dict(message="id"), "Quest":dict(quest="id"),
    "BuildingBuilt":dict(template="id"), "BuildingSelected":dict(template="id"),
    "ResourceAvailable":dict(resources="*amount"), "SociotechActivated":dict(law="id"),
    "AgentStatisticChanged":dict(change="change_filter"), "AgentLabelAdded":dict(label="id"),
    "AbilityUsed":dict(ability="id"), "AverageHope":dict(threshold="float"),
    "AverageDiscontent":dict(threshold="float"), "DilemmaResolved":dict(dilemma="id"),
    "UnlockAdded":dict(unlock="id")
}.items()}
CONDITIONS = {k:base.CONDITIONS[k] for k in (BOOLEAN,"FrostpunkCurrentScenarioCheckExpression",
              "FrostpunkUnlockCheckExpression","FrostpunkEvacuationLaunchableExpression")}
CONDITIONS[ACTIVATED] = dict(hook="hook")
EFFECTS = {k:base.EFFECTS[k] for k in ("FrostpunkCreateTutorialMessageEffect",
           "FrostpunkCreateMessageEffect","FrostpunkTimedEffect")}
POLY = dict(condition=CONDITIONS,effect=EFFECTS,hook=HOOKS)


class Reader(base.Reader):
    def get(self, kind, depth=0):
        check(depth<60,"profundidad")
        at = self.pos
        if kind in POLY:
            cls = self.take(self.take(1)[0]).decode("ascii") if kind=="hook" else self.string()
            check(cls in POLY[kind], f"{kind} desconocido {cls!r} en {at}")
            spec,obj = POLY[kind][cls], dict(kind=cls,codec=kind)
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


def encode(kind,obj,depth=0):
    check(depth<60,"profundidad")
    if kind.startswith("*"):
        check(len(obj)<=society.LIMIT,"contador")
        return u(len(obj))+b"".join(encode(kind[1:],x,depth+1) for x in obj)
    if kind.startswith("+"):
        return b"\1"+encode(kind[1:],obj,depth+1)
    lead = b""
    if kind in POLY:
        cls = obj["kind"]
        check(cls in POLY[kind] and obj["codec"]==kind,f"{kind} desconocido {cls!r}")
        lead = bytes([len(cls)])+cls.encode("ascii") if kind=="hook" else string(cls)
        spec = POLY[kind][cls]
    elif kind in SCHEMAS:
        spec = SCHEMAS[kind]
    else:
        return base.encode(kind,obj,depth)
    return lead+b"".join(encode(codec,obj[k],depth+1) for k,codec in spec.items())


# Solo las señales simples observadas. Las etiquetas corresponden a eTutorialHookType de 1.6.1.
SIGNALS = {0:"World map enter",1:"Scouts sent",3:"Expedition reached site",
           4:"Resources found by expedition",6:"Artifacts found by expedition",
           7:"Survivors found by expedition",10:"Camera moved",11:"Camera rotated",12:"Camera zoomed",
           16:"Outpost site available",17:"Scouts ordered to move",21:"Automaton added",
           27:"Generator powered on for the first time",28:"Gameplay time speed changed",
           30:"Building built without street connection",32:"Building outside required heatzone",
           33:"All unconnected buildings got connected",35:"Workers assigned",
           36:"StreetSegmentAdded",37:"Sick absence"}
TYPES = {"FrostpunkTutorial"+name+"Hook":i for name,i in dict(
    Message=13,Quest=14,GameTime=15,SociotechActivated=20,AgentStatisticChanged=22,AgentLabelAdded=23,
    AverageDiscontent=24,AverageHope=25,AbilityUsed=26,BuildingBuilt=29,BuildingSelected=31,
    ResourceAvailable=34,DilemmaResolved=40,UnlockAdded=41).items()}


def validate(model):
    entries = society.index(model["events"])
    check(entries,"tabla de tutoriales vacía")
    for x in entries.values():
        check(x["name"] and (not x["enabled"] or (x["conditions"] and x["effects"])),"evento incompleto")
        check(all(k!=base.ZERO for k in x["silent_scenarios"]),"escenario nulo")
        for z in society.walk(x):
            if z["kind"]==BOOLEAN:
                check(z["operator"] in (0,1) and z["children"],"operación booleana")
            if z["kind"]==SIMPLE:
                check(z["signal"] in SIGNALS or (z["signal"]==-1 and not x["enabled"]),"señal")
            if "moment" in z:
                check(z["moment"]["day"]>0,"día")
                base.clock(z["moment"]["time"])
            if "resources" in z:
                check(z["resources"] and all(r["amount"]>=0 and r["resource"]!=base.ZERO
                                             for r in z["resources"]),"recursos")
            if "threshold" in z:
                check(0<=z["threshold"]<=1,"umbral")
            if "delay" in z:
                for t in (z["delay"],z["spread"]):
                    check(t["value"]>=0 and t["unit"] in range(3),"demora")
            for k in ("message","scenario","unlock","law","quest","ability","label","dilemma","second"):
                check(z.get(k)!=base.ZERO,"referencia nula en "+k)
    return model


def parse(data):
    reader = Reader(data)
    model = reader.get("config")
    reader.end()
    return validate(model)


def serialize(model):
    return encode("config",validate(model))
