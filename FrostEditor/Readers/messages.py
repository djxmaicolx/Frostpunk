"""FrostSerializer F4. Mensajes, confirmaciones y tutoriales del perfil de F1."""
import gameevents as base
from dilemmas import TREASURE
import society
from scenarios import ZERO
from tables import check, string, u

NORMAL = "FrostpunkMessageEntry"
TUTORIAL = "FrostpunkTutorialMessageEntry"
CONFIRM = "FrostpunkConfirmationMessageEntry"
SCHEMAS = {
    "config": dict(categories="empty", gameplay="*id", confirmations="*id", directories="*+directory"),
    "directory": dict(name="name", id="id", entries="*message")
}
COMMON = dict(name="name", id="id", enabled="bool", category="id", message_type="int",
              parameters="*text_parameter", title="name", description="name", image="tile", icon="tile",
              important="bool", duration="int", world_map="bool", cooldown="interval")
PARAMETERS = {"Frostpunk"+k+"TextParameter":dict(parameter="name") for k in (
    "CitizenMadeIllCount", "ExpeditionName", "ExpeditionTreasure", "KilledAgentCount",
    "ExpeditionSiteName", "SelectionName")}
PARAMETERS.update(FrostpunkIntegerTextParameter=dict(parameter="name", value="integer"),
                  FrostpunkExpeditionSiteRevealsTextParameter=TREASURE)
POLY = {
    "message": {NORMAL:COMMON, TUTORIAL:dict(COMMON,fields="*field"),
                CONFIRM:dict(COMMON,buttons="int",yes="name",no="name",ok="name")},
    "field": dict(FrostpunkTutorialMessageTextDescriptionField=dict(text="name"),
                  FrostpunkTutorialMessageCustomDescriptionField=dict(recipe="name",video="name")),
    "text_parameter": PARAMETERS
}


class Reader(base.Reader):
    def get(self, kind, depth=0):
        check(depth < 60, "profundidad")
        at = self.pos
        if kind in POLY:
            cls = self.string()
            check(cls in POLY[kind], f"{kind} desconocido {cls!r} en {at}")
            spec, obj = POLY[kind][cls], dict(kind=cls,codec=kind)
        elif kind in SCHEMAS:
            spec, obj = SCHEMAS[kind], {}
        else:
            return super().get(kind,depth)
        for field, codec in spec.items():
            try:
                obj[field] = self.get(codec, depth+1)
            except ValueError as exc:
                raise ValueError(f"{obj.get('kind',kind)}.{field} en {at}: {exc}") from exc
        obj.update(at=at,end=self.pos)
        return obj


def encode(kind, obj, depth=0):
    check(depth < 60, "profundidad")
    if kind.startswith("*"):
        check(len(obj) <= society.LIMIT, "contador")
        return u(len(obj))+b"".join(encode(kind[1:],x,depth+1) for x in obj)
    if kind.startswith("+"):
        return b"\1"+encode(kind[1:],obj,depth+1)
    lead = b""
    if kind in POLY:
        cls = obj["kind"]
        check(cls in POLY[kind] and obj["codec"]==kind, f"{kind} desconocido {cls!r}")
        spec, lead = POLY[kind][cls], string(cls)
    elif kind in SCHEMAS:
        spec = SCHEMAS[kind]
    else:
        return base.encode(kind,obj,depth)
    return lead+b"".join(encode(codec,obj[k],depth+1) for k,codec in spec.items())


# Tablas EnumInfo de la imagen 1.6.1. En archives se conservan los índices.
TYPES = ("Notification", "Openable notification", "Modal", "Modal naming city", "Modal opposition",
         "Modal scouts", "Modal storm", "Modal milestone", "Tutorial", "ResearchFinished",
         "Newsflash", "Newsflash milestone", "Confirmation")
DURATIONS = ("Normal", "Long", "Permanent")
BUTTONS = ("OK", "YES_NO")
SLOTS = {
    "gameplay": ("CitizenDied GatheredResourceDepleted GeneratorDown EmergencyRawFoodConsumption "
                 "ExpeditionLost ExpeditionReturned ExpeditionReturnsWithTreasure ExpeditionReturnsWithoutTreasure "
                 "ExpeditionSiteAdded ExpeditionSiteDiscovered ExpeditionSiteExploitationBegan "
                 "ExpeditionSiteExploitationFinished ExpeditionSiteVisited OutpostDepleted OldExpeditionNotPossible "
                 "OldExpeditionReady OldExpeditionReturned OldExpeditionSentAutomatically OutOfCoal OutOfOtherResource "
                 "ResourceLow ResourceRunningOut ResourceSourceDepleted ResourceTotalCapReached RestingWithoutHome "
                 "SteamOff TechnologyResearched WeatherChangeApproaching WeatherChanged WeatherDamage WeatherStormEnded "
                 "AutomatonDied CitizenEscaped CitizenExiled").split(),
    "confirmations": ("QuitGame", "OverwriteSave", "DeleteSave", "SignInToXboxLive", "RequiresRestart",
                      "RestoreDefaultBindings", "OverwriteIronmanSave", "IncompatibleSave", "Unavailable DLC",
                      "Maybe play Main Scenario", "SignInToGameCenter")
}


def indexes(model):
    ds = society.index(model["directories"])
    xs = society.index(x for d in ds.values() for x in d["entries"])
    check(ds and xs and ds.keys().isdisjoint(xs), "directorios o mensajes inválidos")
    return dict(directories=ds,messages=xs,directory={x["id"]:d for d in ds.values() for x in d["entries"]})


def validate(model):
    xs = indexes(model)["messages"]
    for field,kind in (("gameplay",NORMAL),("confirmations",CONFIRM)):
        check(len(model[field])==len(SLOTS[field]), "longitud de "+field)
        for key in model[field]:
            check(key==ZERO or (key in xs and xs[key]["kind"]==kind), "destino de "+field)
    for x in xs.values():
        check(x["name"] and x["category"]==ZERO, "nombre o categoría fuera del perfil")
        check(x["message_type"] in range(-1,len(TYPES)), "tipo de mensaje")
        check(x["duration"] in range(len(DURATIONS)), "duración")
        check(x["cooldown"]["value"]>=0 and x["cooldown"]["unit"] in range(3), "intervalo")
        if x["kind"]==CONFIRM:
            check(x["buttons"] in range(len(BUTTONS)), "botones")
        check((x["kind"]==TUTORIAL)==(x["message_type"]==8), "tipo de tutorial")
    return model


def parse(data):
    reader = Reader(data)
    model = reader.get("config")
    reader.end()
    return validate(model)


def serialize(model):
    return encode("config",validate(model))
