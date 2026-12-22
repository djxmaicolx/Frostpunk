import frost

import society as s

from tables import check, parse_lang, tech

CURRENT = "1.6.1"

PATH = "configs/frostpunksocietyconfig.bin"

def decoded(item):
    raw = frost.load(item)
    model = s.parse(raw)
    check(s.serialize(model) == raw, f'reconstrucción distinta en {item["id"]}')
    return model, raw

def translations(inputs):
    langs = {}
    for lang in ("spanish", "english"):
        groups = {}
        for _, key, value in parse_lang(frost.load(inputs[lang+".lang"])):
            groups.setdefault(key, []).append(value)
        langs[lang] = groups
    return langs

def title(law, langs):
    key = law["display"].removeprefix("@").encode()
    return {lang: rows.get(key, []) for lang, rows in langs.items()}

def resources():
    return {CURRENT:frost.row('common', PATH), **{k:frost.row('localizations', k) for k in ('spanish.lang','english.lang')}}
