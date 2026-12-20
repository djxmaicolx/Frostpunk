"""FrostSerializer F4. Directorios, dilemas, elecciones y resultados de F1."""
import tree_abilities as abilities
import tree_effects as effects
from tree_scenarios import ZERO
import tree_society as society
from tree_tables import check, string, u

HEAD = dict(name="name", id="id")
RESULT = dict(result_text="name", result_title="name", foreground="tile", background="tile")
TREASURE = dict(parameter="name", prefix="name", separator="name", empty_text="name", hide_empty="bool")
ICONS = dict(icons="bool", show_count="bool", show_name="bool", color="color")
SCHEMAS = {
    **{k:effects.SCHEMAS[k] for k in ("case","possibility","time")},
    **{k:abilities.SCHEMAS[k] for k in ("space","amount","union_part")},
    "config": dict(templates="*+template", categories="*+category", center="bool",
                   directories="*+directory", types="*+choice_type", settings="settings"),
    "template": dict(HEAD, subject="int", intro="name", outro="name", modal="bool", ignorable="bool",
                     dilemma_type="int", settlement="id", infinite="bool", countdown="interval",
                     time_to_countdown="interval", max_occurrences="int", flags="empty", tracker="bool",
                     foreground="tile", background="tile", tracker_image="tile"),
    "category": dict(id="id", name="name", display="name", icon="tile"),
    "choice_type": dict(id="id", name="name", icon="tile"),
    "directory": dict(HEAD, entries="*+dilemma"),
    "dilemma": dict(HEAD, template="id", subject="int", sequence="?sequence", outro="?sequence", modal="?bool",
                    dilemma_type="int", settlement="id", ignorable="?bool", infinite="?bool",
                    countdown="?interval", time_to_countdown="?interval", max_occurrences="?int",
                    variables="*variable", initial="*effect", choices="*+choice", ignored="*effect",
                    flags="empty", template_flags="bool", after_choice="bool", display="name",
                    subtitle="name", description="name", categories="*id", tracker="?bool", sfx="id",
                    conditional="*+conditional", icon="tile", settlement_icon="tile", foreground="?tile",
                    background="?tile", tracker_image="?tile", type_text="name", parameters="*parameter",
                    background_preset="name", button_preset="name", max_shown="?int", greeting="name"),
    "survivor":dict(count="int", social_class="id", statistics="id"),
    "custom_space":dict(count="integer", labels="label_group"),
    "sequence": dict(name="name"),
    "variable": dict(variable="name", value="expression"),
    "conditional": dict(sfx="id", requirements="*requirement"),
    "choice": dict(HEAD, choice_type="id", default="bool", sequence="name", quest="id",
                   show="*condition", conditions="*condition", effects="*effect", outcomes="*+outcome",
                   text="name", description="name", effect_text="name", disabled="name", subtitle="name",
                   diary="id", hidden="bool", panel="panel", second_screen="bool", keep_open="bool",
                   **RESULT, priority="int"),
    "outcome": dict(name="name", weight="float", conditions="*condition", effects="*effect", **RESULT),
    "settings": dict(template="id", marker="id", tracker="id", preloaded="*id", quest_type="id",
                     close="float", open="float", delay="float"),
    "color": dict(r="byte", g="byte", b="byte", a="byte", intensity="float")
}


def combine(group):
    result = {}
    for module in (society, abilities, effects):
        result.update(module.POLY.get(group,{}))
    return result


EFFECTS = combine("effect")
for excluded in ("PutFlag","RepairPlaceMalfunction","StartGameAct","UpgradeSnowStage","SetSiteVariant",
                 "SetSnowfall","SetLayerVisible"):
    del EFFECTS["Frostpunk"+excluded+"Effect"]
EFFECTS.update(effects.variants("Effect", {
    "AbandonOutpost":dict(ignore="bool"), "DismantleOutpost":{}, "DestroyEntity":{},
    "ActivateSociotech":dict(law="id", ignore_requirements="bool", ignore_cooldown="bool",
                             ignore_attitudes="bool", in_progress="bool"),
    "ChangeAlignment":dict(alignment="id", change="float", duration="interval", reason="id"),
    "ChangeExpeditionResources":dict(resources="*amount"), "ChangePlayerSelection":dict(change_type="int"),
    "CreateAgent":dict(count="int", parameters="id", social_class="id", effects="*effect"),
    "CreateManifestation":dict(manifestation="id", effects="*effect"),
    "CreatePlaceForAgent":dict(template="id", global_location="bool", effects="*effect"),
    "CreateWorldMapEntity":dict(template="id", effects="*effect"),
    "DestroyStationingExpedition":dict(loss="id", template="id", disappeared="bool"),
    "EndGame":dict(ending="id", cinematic="id"),
    "GiveRandomTechnologyToStationingExpedition":dict(unresearched="bool", technologies="id"),
    "HackShowSociotechPanel":dict(law="id", category="id"),
    "KillAgentsInSettlement":dict(agent="id", count="int"),
    "ModifyCamera":dict(zoom="bool", yaw="bool", cache="bool", level="int", angle="float"),
    "ModifyGameplayStatisticValue":dict(statistic="id", value="integer"),
    "ModifyWorldMap":dict(unlock_map="bool", transition="int", cache="bool", setups="empty", clear="bool"),
    "OrderSettlementImprovement":dict(improvement="id", settlement="id"),
    "OrderStationingExpeditionToPerformTask":dict(task="int"),
    "PlaySound":dict(sound="id", at_entity="bool"), "ResearchTechnology":dict(technology="id", ignore_requirements="bool", ignore_cost="bool"),
    "ResetAbilityCooldown":dict(ability="id"), "ResetSociotechActivationCooldown":{},
    "RetrieveArtifact":dict(artifact="id"), "RevealWorldMapEntity":{},
    "SeasonalGimmickProgress":dict(gimmick="id", finish="bool", require_active="bool"),
    "SendExpedition":dict(abilities.EFFECTS["FrostpunkSendExpeditionEffect"], custom="*custom_space"),
    "SendTransport":dict(template="id", resources="*amount", survivors="*survivor", target="selector"),
    "SetSettlementTier":dict(tier="int"), "SetSiteMarked":dict(quest="id", marked="bool", skip_visited="bool", skip_unvisited="bool"),
    "SetVariable":dict(is_global="bool", variable="name", operator="int", value="expression"),
    "ShowTechnologyPanel":dict(technology="id", category="id"),
    "UnassignAgents":dict(role="int", conditions="*condition", max_count="int"),
    "WriteToDiary":dict(diary="id")
}))
CONDITIONS = combine("condition")
for excluded in ("EnumerationComparison","MalfunctionCheck","BuildingIsActive","CurrentTimeOfDayCheck"):
    del CONDITIONS["Frostpunk"+excluded+"Expression"]
CONDITIONS.update(effects.variants("Expression", {
    "AgentActivityGroupPreferenceCheck":dict(group="id"), "AgentActivityPreferenceCheck":dict(activity="id"),
    "AgentAssignmentConditionsComparison":dict(role="int", comparison="int", assignment="int"),
    "AgentIsWorking":dict(negate="bool"), "CitizenIsOfGender":dict(gender="int"),
    "CitizenIsOfSocialClass":dict(social_class="id", negate="bool"),
    "CurrentScenarioParametersCheck":dict(city="id", world="id", population="id", weather="id"),
    "CurrentTimeComparison":dict(comparison="int", time="int"),
    "EntityTemperatureLevelComparison":dict(comparison="int", temperature="id"),
    "FoodQualityCheck":dict(quality="int", comparison="int"),
    "SettlementHasImprovement":dict(improvement="id"), "TechnologyIsResearched":dict(technology="id", negate="bool"),
    "WorkSafetyLevelComparison":dict(comparison="int", safety="id"),
    "WorkplaceWorkSafetyCheck":dict(safety="id", negate="bool", base="bool")
}))
SELECTORS = combine("selector")
SELECTORS.update(effects.variants("Selector", {
    "AgentsInArea":dict(agent="int", radius="float", dead="int"), "City":{}, "CurrentContext":{},
    "EntitiesByName":dict(entity="name"), "EntitiesWithTag":dict(tag="id"), "ExpeditionsAtLocation":{},
    "Flags":dict(flag="id"), "RescuedSurvivors":dict(agent="int", dead="int"), "ResourceSource":dict(source="id")
}))
INTEGER = combine("integer")
INTEGER.update(effects.variants("Expression", {
    "AgentsOnWorkplaceCount":{}, "EventExecutionCount":dict(event="id"),
    "ExpeditionResourceAmountCarried":dict(resource="id"), "FoodRationAmount":dict(quality="int"),
    "ResourceAmount":dict(resource="id"), "UnloadedAgentsCount":dict(social_class="id", incoming="bool"),
    "WorkersOnStrikeWorkplacesCount":{}
}))
INTEGER.update(ArithmeticIntegerExpression=dict(operator="int", operands="*int_operand"),
               RoundExpression=dict(mode="int", value="real"))
AVERAGE = dict(selector="selector", conditions="*condition", null_value="float")
REAL = dict(combine("real"),FrostpunkAverageCitizenHopeExpression=AVERAGE,
            FrostpunkAverageCitizenDiscontentExpression=AVERAGE, FrostpunkEntityFractionExpression=AVERAGE,
            FrostpunkGeneratorStressExpression={})
POLY = {
    "condition":CONDITIONS, "effect":EFFECTS, "selector":SELECTORS, "requirement":abilities.subset(society.POLY["requirement"], ("FrostpunkScenarioRequirement",)),
    "filter":dict(combine("filter"), FrostpunkCitizenNutritionFilter=dict(first="id",second="id")),
    "integer":{k:v for k,v in INTEGER.items() if k not in ("FrostpunkWorkplacesOnStrikeCountExpression",
               "FrostpunkAbilityUseCountExpression","FrostpunkWorkersOnStrikeWorkplacesCountExpression")},
    "real":abilities.subset({**INTEGER,**REAL}, ("ArithmeticFloatExpression","ArithmeticIntegerExpression",
           "ConstantFloatExpression","CountExpression","FrostpunkAverageCitizenDiscontentExpression",
           "FrostpunkAverageCitizenHopeExpression","FrostpunkDilemmaChoiceSelectionCountExpression",
           "FrostpunkEventExecutionCountExpression","FrostpunkFinishedQuestCountExpression",
           "FrostpunkGeneratorStressExpression","FrostpunkResourceAmountExpression")),
    "int_operand":abilities.subset(INTEGER, ("ArithmeticIntegerExpression","ConstantIntegerExpression",
                   "CountExpression","FrostpunkDilemmaChoiceSelectionCountExpression",
                   "FrostpunkResourceAmountExpression","FrostpunkVariableValueIntegerExpression","RoundExpression")),
    "operand":abilities.subset({**INTEGER,**REAL}, ("ArithmeticFloatExpression","ConstantFloatExpression",
               "ConstantIntegerExpression","CountExpression","FrostpunkResourceAmountExpression",
               "FrostpunkWorkersOnStrikeWorkplacesCountExpression")),
    "expression":dict(IntegerComparisonExpression=CONDITIONS["IntegerComparisonExpression"],
                      FrostpunkCityNameExpression={}, FrostpunkEnumerationValueExpression=dict(value="id"),
                      **abilities.subset({**INTEGER,**REAL}, ("ArithmeticIntegerExpression","ConstantFloatExpression",
                          "ConstantIntegerExpression","CountExpression","FrostpunkEntityFractionExpression",
                          "FrostpunkResourceAmountExpression","RoundExpression"))),
    "panel":effects.variants("PanelOpenRequest",dict(Construction=dict(tab="id"),Technology=dict(technology="id"),
                                                    Sociotech=dict(law="id",category="id"))),
    "parameter":effects.variants("TextParameter",dict(ExpeditionSiteName=dict(parameter="name"),
                SelectionName=dict(parameter="name"),ExpeditionSiteReveals=TREASURE,ExpeditionSiteTechnology=TREASURE,
                ExpeditionSiteResources=dict(TREASURE,resource_type="int",**ICONS),
                ExpeditionSiteSurvivors=dict(TREASURE,**ICONS)))
}
SHORT = society.SHORT | {"expression","panel"}
SPANS = {"template","category","choice_type","directory","dilemma","choice","outcome","case","possibility","settings"}


def name_bytes(value):
    check(value.replace("’","").isascii(), "cadena fuera del perfil")
    return value.encode("cp1252")


class Reader(society.Decoder):
    def string(self):
        at = self.pos
        try:
            text = super().string()
            check(text is None or text.isascii(), f"cadena fuera del perfil en {at}")
            return text
        except UnicodeDecodeError:
            # F1 conserva 0x92 en varios nombres y claves. No convertir la clave a UTF-8.
            raw = self.data[at+1:self.pos-1]
            check(raw.replace(b"\x92",b"").isascii(), f"cadena desconocida en {at}")
            return raw.decode("cp1252")

    def get(self, kind, depth=0):
        check(depth < 60, "profundidad")
        at = self.pos
        if kind == "byte":
            return self.take(1)[0]
        if kind in POLY:
            cls = self.take(self.take(1)[0]).decode("ascii") if kind in SHORT else self.string()
            if kind=="panel" and not cls:
                return None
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
                raise ValueError(f"{kind}.{field} en {at}: {exc}") from exc
        if kind in POLY or kind in SPANS:
            obj.update(at=at, end=self.pos)
        return obj


def encode(kind, obj, depth=0):
    check(depth < 60, "profundidad")
    if kind == "name" and obj is not None:
        raw = name_bytes(obj)
        check(len(raw) <= 4096 and b"\0" not in raw, "nombre")
        return b"\1"+raw+b"\0"
    if kind == "byte":
        return bytes([obj])
    if kind.startswith("*"):
        check(len(obj) <= society.LIMIT, "contador")
        return u(len(obj)) + b"".join(encode(kind[1:], x, depth+1) for x in obj)
    if kind.startswith("+"):
        return b"\1" + encode(kind[1:], obj, depth+1)
    if kind.startswith("?"):
        return b"\0" if obj is None else b"\1" + encode(kind[1:], obj, depth+1)
    if kind=="panel" and obj is None:
        return b"\0"
    lead = b""
    if kind in POLY:
        cls = obj["kind"]
        check(cls in POLY[kind], f"{kind} desconocido {cls!r}")
        lead = bytes([len(cls)]) + cls.encode("ascii") if kind in SHORT else string(cls)
        spec = POLY[kind][cls]
    elif kind in SCHEMAS:
        spec = SCHEMAS[kind]
    else:
        return society.encode(kind, obj, depth)
    return lead + b"".join(encode(codec, obj[k], depth+1) for k,codec in spec.items())


def indexes(model):
    idx = {k:society.index(model[k]) for k in ("templates","categories","types","directories")}
    idx["dilemmas"] = society.index(x for g in model["directories"] for x in g["entries"])
    idx["choices"] = society.index(y for x in idx["dilemmas"].values() for y in x["choices"])
    rows = society.index(x for group in idx.values() for x in group.values())
    check(all(idx.values()) and all(x["name"] for x in rows.values()), "nombre o tabla vacía")
    return idx


def validate(model):
    idx = indexes(model)
    settings = model["settings"]
    check(settings["template"] in idx["templates"], "plantilla global")
    check(settings["quest_type"] in idx["types"], "tipo global")
    check(all(k in idx["directories"] for k in settings["preloaded"]), "directorio de precarga")
    for x in idx["dilemmas"].values():
        check(x["template"] == ZERO or x["template"] in idx["templates"], "plantilla")
        check(all(k in idx["categories"] for k in x["categories"]), "categoría")
        check(sum(y["default"] for y in x["choices"]) <= 1, "elección predeterminada múltiple")
        check(x["max_shown"] is None or x["max_shown"] > 0, "límite visible")
    for y in idx["choices"].values():
        check(y["choice_type"] == ZERO or y["choice_type"] in idx["types"], "tipo de elección")
        outcomes = y["outcomes"]
        if outcomes:
            check(len(outcomes) <= 32 and all(z["weight"] >= 0 for z in outcomes)
                  and any(z["weight"] > 0 for z in outcomes), "pesos de resultado")
    for x in (*idx["templates"].values(), *idx["dilemmas"].values()):
        check(x["max_occurrences"] is None or x["max_occurrences"] > 0, "ocurrencias")
        for field in ("countdown","time_to_countdown"):
            t = x[field]
            if t:
                sentinel = field=="countdown" and x["infinite"] and t==dict(value=-1,unit=2)
                check(t["unit"] in (0,1,2) and (t["value"] >= 0 or sentinel), "intervalo")
    for n in society.walk(model):
        for k in ("dilemma","choice"):
            if k in n:
                check(n[k] in idx[k+"s"], f"{k} sin destino")
        if "comparison" in n:
            check(n["comparison"] in range(6), "comparación")
        if "children" in n:
            check(n["operator"] in (0,1,2) and n["children"] and
                  (n["operator"] != 2 or len(n["children"])==1), "operador o aridad")
        if "operands" in n:
            check(n["operator"] in range(4) and n["operands"], "aritmética")
        for k in ("probability","max_fraction","decay"):
            if n.get(k) is not None:
                check(0 <= n[k] <= 1, "probabilidad o fracción")
    return model


def parse(data):
    q = Reader(data)
    model = q.get("config")
    q.end()
    return validate(model)


def serialize(model):
    return encode("config", validate(model))
