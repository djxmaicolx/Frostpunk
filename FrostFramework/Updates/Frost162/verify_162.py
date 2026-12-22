"""Verify the Steam data inputs for Frost162."""
import hashlib
import struct

import buildings
import frostarchive as arc
import gameevents
import quests
import unlocks


def member(pack, name):
    dat, index = pack
    entries = index.get(arc.murmur2(name.encode('ascii')), ())
    if len(entries) != 1:
        raise ValueError(f'{dat.name} requiere una entrada inequívoca para {name}')
    return arc.read_script(dat, entries[0])


def project_version(data):
    # Perfil observado del ProjectConfig de Steam para Mac y Windows.
    if not data.startswith(b'MainMenu\0\0\0\x80?Frostpunk\0', 12):
        raise ValueError('Estructura de project.configbin desconocida')
    return '.'.join(map(str, struct.unpack_from('<III', data)))


def check(ok, message):
    if not ok:
        raise ValueError(message)


def dlc_endings(games):
    # Los cuatro finales ya están definidos en ambos GameConfig.
    endings = []
    for label in ("Help", "Help Unfinished", "TakePopulation", "TakePopulation Unfinished"):
        marker = f"DLC3 - {label}\0".encode("ascii")
        check(all(b.count(marker) == 1 for b in games), f"Final ambiguo {label}")
        left, *others = [b.partition(marker)[2][:16] for b in games]
        check(len(left) == 16 and all(left == right for right in others), f"GUID distinto {label}")
        endings.append(left.hex())
    check(len(set(endings)) == 4, "Finales repetidos")

    return endings


def update_quests(model, endings):
    table = quests.indexes(model)["quests"]
    check(len(table) == 396, "Cantidad de misiones inesperada")
    changes = ["Economy: Unqualified labor", "Economy: Better than London", "Economy: Holy heal"]
    for title in changes:
        matches = [o for q in table.values() if q["name"] == title
                   for o in q["objectives"] if o["kind"] == "FrostpunkEndGameQuestObjective"]
        check(len(matches) == 1 and len(matches[0]["endings"]) == 3, title)
        matches[0]["endings"].extend(endings)
    return changes


def check_events(pair, game, unlock):
    source, target = pair("gameevents")
    # Solo se reconoce la condición extra para auditar el perfil Windows en memoria.
    from unittest.mock import patch
    with patch.dict(gameevents.CONDITIONS, FrostpunkStatueIsActiveExpression={"statue": "id"}):
        model = gameevents.parse(target)
        check(gameevents.serialize(model) == target, "Error de reserialización de GameEvents")
        extra = {}
        for folder in model["directories"]:
            for event in list(folder["entries"]):
                if event["name"] in ("Unlock Statue", "DebugUnlockStatue"):
                    check(event["name"] not in extra, "Evento repetido")
                    extra[event["name"]] = event
                    folder["entries"].remove(event)
        check(len(extra) == 2 and gameevents.serialize(model) == source, "Diferencias adicionales en GameEvents")
        condition = extra["Unlock Statue"]["conditions"][0]
        check(condition["kind"] == "FrostpunkStatueIsActiveExpression" and
              game.count(b"Statue\0" + bytes.fromhex(condition["statue"])) == 1, "Referencia a Statue")
        for event in extra.values():
            effect, = event["effects"]
            check(effect["kind"] == "FrostpunkAddUnlockEffect" and effect["unlock"] == unlock, "Destino UnlockStatue")
    return dict(solo_windows=list(extra), bytes_adicionales=len(target)-len(source),
                statue=condition["statue"], unlock=unlock)


def verify(mac, windows):
    packs = [arc.read_index(root / "common.idx") for root in (mac, windows)]
    versions = [project_version(member(pack, "project.configbin")) for pack in packs]
    check(versions == ["1.6.1", "1.6.2"], f"Versiones inesperadas {versions}")

    def pair(name):
        return [member(p, f"configs/frostpunk{name}config.bin") for p in packs]

    games = pair("game")
    endings = dlc_endings(games)
    results = {}
    for codec, count, entry in ((quests, 396, None), (buildings, 117, "Constructible building"),
                                (unlocks, 233, "UnlockStatue")):
        name = codec.__name__
        source, target = pair(name)
        model, reference = codec.parse(source), codec.parse(target)
        check(codec.serialize(model) == source and codec.serialize(reference) == target,
              f"Error de reserialización en {name}")
        if codec is quests:
            changes = update_quests(model, endings)
        else:
            check(len(model["entries"]) == count and len(reference["entries"]) == count + 1,
                  f"Cantidad de entradas inesperada en {name}")
            added = reference["entries"][-1]
            check(added["name"] == entry, f"Entrada inesperada en {name}")
            if codec is buildings:
                dat, index = arc.read_index(windows / "templates.idx")
                key = 0xfaefc19a
                check(len(index.get(key, ())) == 1, "Plantilla de la estatua ambigua")
                template = arc.read_script(dat, index[key][0])
                check(template[:16].hex() == added["template"] and b"Buildings/Cultural/Statue/" in template,
                      "La plantilla no corresponde a la estatua")
                check(key not in arc.read_index(mac / "templates.idx")[1], "Plantilla ya presente en Mac")
            changes = [entry]
            model["entries"].append(added)
        rebuilt = codec.serialize(model)
        check(rebuilt == target, f"Quedan diferencias en {name}")
        results[name] = dict(cambios=changes, bytes_adicionales=len(target) - len(source),
                             sha256_reconstruido=hashlib.sha256(rebuilt).hexdigest())
    results["gameevents"] = check_events(pair, games[1], unlocks.parse(pair("unlocks")[1])["entries"][-1]["id"])
    return results
