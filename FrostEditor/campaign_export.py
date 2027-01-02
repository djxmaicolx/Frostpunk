"""Componer la variante de What If con su proveedor en una carpeta privada del editor."""
from hashlib import sha256
import json
from pathlib import Path
import struct
import subprocess
import zipfile

from installation import optional_tool

# Importar solo después de comprobar el manifiesto y los módulos de AppEntry.
import frostcampaign
import integration as api
import mods

HOST = 'WhatIf'
SELECTOR = 'Menu/Selector.frostselector.json'
ART = 'Menu/Assets/WhatIfExpansion.dds'
DLL = 'Native/mod.dll'
WINDOWS_GAME = '031dbfe529256b7bf532aa11bfaf8ef75ef0618aa0492a970e532566342ba19d'
# Contrato de What If 1.3.0. Solo se personalizan el texto y la textura.
PROFILES = {
    'c508b35a04805ab77fd2ab410aeec715668d66249187d4835b405d100f52af09',  # v27
    '2c001ab81c474672362b6890085eb891cb6240df068354378285a0bb2bbf019d',  # v28
}
FIELDS = {'title': ('Name', 'DLC_NAME', 'título', 48),
          'description': ('Description', 'DLC_DESCRIPTION', 'descripción', 512),
          'features': ('Features', 'DLC_FEATURES', 'características', 512)}
LANGUAGES = {'': ('93d6426a', 'ES'), 'EN': ('781880b4', 'EN')}
require = api.require


def checked_file(folder, name, limit, digest=None):
    data, record = api.read_verified(api.safe_path(folder, name), max_bytes=limit)
    require(digest is None or record['sha256'] == digest, 'Archivo modificado · ' + name)
    return data


def windows_binary(root, folder, spec, work):
    """El lector Mac no incluye la DLL en content. Comprobarla y verificar su firma por separado."""
    mods.check_windows_target(spec)
    target = spec['windows']
    require(target['game_uuid'] == WINDOWS_GAME, 'El adaptador no corresponde a Steam Windows 1.6.2.')
    data = checked_file(folder, DLL, mods.MAX_BINARY, target['sha256'])
    signature = work / (spec['id'] + '.sig')
    signature.write_bytes(bytes.fromhex(target['nativeSignature']))
    key = api.safe_path(root, 'Runtime/NativeTrust/' + spec['id'] + '.pem')
    if key.exists():
        public = api.read_verified(key, max_bytes=8192)[0]
    else:
        public = mods.release_author(spec['id']) if hasattr(mods, 'release_author') else None
        require(public is not None, 'Actualiza FrostFramework para verificar la firma de ' + spec['id'] + '.')
    require(public.startswith(b'-----BEGIN PUBLIC KEY-----'), 'Clave de confianza incorrecta.')
    pem = signature.with_suffix('.pem')
    pem.write_bytes(public)
    payload = mods.native_payload(dict(spec, game_uuid=target['game_uuid'],
                                       content={DLL: target['sha256']}), windows=True)
    check = subprocess.run(['/usr/bin/openssl', 'dgst', '-sha256', '-verify', str(pem),
                            '-signature', str(signature)], input=payload, capture_output=True, timeout=5)
    require(check.returncode == 0, 'Firma de Windows incorrecta · ' + spec['id'])
    return data


def cover(png):
    require(png[:8] == b'\x89PNG\r\n\x1a\n' and len(png) >= 33 and png[12:16] == b'IHDR',
            'La portada debe ser una imagen PNG.')
    width, height = struct.unpack_from('>2I', png, 16)
    require(0 < width <= 8192 and 0 < height <= 8192 and width * height <= 32_000_000,
            'La portada admite hasta 8192 px por lado y 32 megapíxeles.')
    # Redimensionar antes del recorte, sin alterar la proporción. Sin pirámide de mipmaps.
    tool = optional_tool('FROST_MAGICK', ['magick'])
    result = subprocess.run([tool, '-limit', 'thread', '4', '-limit', 'memory', '512MiB',
                             '-limit', 'disk', '0', 'png:-', '-gravity', 'center',
                             '-crop', '2:1', '+repage', '-resize', '2048x1024!', '-alpha', 'opaque',
                             '-define', 'dds:compression=dxt5', '-define', 'dds:mipmaps=0', 'dds:-'],
                            input=png, capture_output=True, timeout=60)
    dds = result.stdout
    require(result.returncode == 0 and len(dds) == 128 + 2048 * 1024
            and dds[:4] == b'DDS ' and dds[84:88] == b'DXT5'
            and struct.unpack_from('<II', dds, 12) == (1024, 2048),
            'No se pudo adaptar la portada. Elige un PNG estático de hasta 16 MiB.')
    return dds


def font_metrics(raw, em):
    # Avances y altura de la tabla binfont 9, como en la prueba de MainMenuDLC.
    _, version, pages, height = struct.unpack_from('<4I', raw)
    offset = 16 + 4096 * height * 4
    require(version == 9 and pages == 1 and offset + 16 <= len(raw)
            and len(raw) == offset + struct.unpack_from('<I', raw, offset)[0] * 32 + 16,
            'Falta la fuente original de Expansiones.')
    advances = {chr(code): advance / em for _, _, _, _, advance, _, _, code, page, _
                in struct.iter_unpack('<7fHBB', raw[offset + 4:-12]) if page == 0 or code == 32}
    return advances, struct.unpack_from('<f', raw, len(raw) - 12)[0] / em


def fit_text(text, label, props, metrics):
    advances, height = metrics
    size = props['Font size']['value']
    width, limit = (v / size for v in props['Size']['value'][:2])
    lines = 0
    for line in text.split('\n'):
        used = 0
        lines += 1
        for word in line.split(' '):
            for char in word:
                require(char in advances, 'La fuente de Expansiones no admite «' + char + '» en ' + label + '.')
            length = sum(advances[char] for char in word)
            require(length <= width, 'Acorta una palabra demasiado larga en ' + label + '.')
            if used + length > width:
                lines += 1
                used = 0
            used += length + advances[' ']
    require(lines * height <= limit, 'Acorta el texto de ' + label + ' para que quepa en Expansiones.')


def personalize(root, recipe, fields):
    import ui
    require(isinstance(fields, dict) and fields.keys() <= {k + lang for k in FIELDS for lang in LANGUAGES},
            'Campos desconocidos en la ficha de Expansiones.')
    stock = frostcampaign._read_stock_member
    panel = stock(root, 'templates', 0x4e4ff079)
    require(sha256(panel).hexdigest() == '00e8ac570bd96431d1380735fc15d64a5b5b45e5ea57ffc732b8a17ffbaca43f',
            'La plantilla de Expansiones no coincide con MainMenuDLC de Steam Mac.')
    def controls(node):
        yield node['name'], node['properties']
        for child in node['children']:
            yield from controls(child)
    layout = dict(controls(ui.parse(panel)['screen']))
    fonts = {'title': font_metrics(stock(root, 'common', 0xacce721d), 31.25),
             'body': font_metrics(stock(root, 'common', 0x3050d9b8), 64)}
    for suffix, (language, locale) in LANGUAGES.items():
        labels = recipe['localization'][language]
        for field, (key, control, title, limit) in FIELDS.items():
            value = fields.get(field + suffix, '')
            label = title + ' (' + locale + ')'
            require(isinstance(value, str), 'Se espera texto en ' + label + '.')
            value = value.strip()
            if value:
                require(len(value) <= limit and all(c.isprintable() or c == '\n' for c in value),
                        'Revisa los caracteres de ' + label + ' y el límite de ' + str(limit) + '.')
                fit_text(value, label, layout[control], fonts['title' if field == 'title' else 'body'])
                entry = 'WhatIf/Expansion/' + key
                if suffix == 'EN':
                    # La v28 ofrece inglés de reserva para los demás idiomas.
                    for code, table in recipe['localization'].items():
                        if code not in ('93d6426a', language) and table.get(entry) == labels[entry]:
                            table[entry] = value
                labels[entry] = value


def encoded(obj):
    return (json.dumps(obj, indent=2, ensure_ascii=False) + '\n').encode()


def provider(root, stage, work, child, game_uuid):
    """Leer únicamente las nueve entradas del proveedor. Nunca copiar otras campañas de Steam."""
    source = api.safe_path(root, 'Mods/' + HOST)
    require((source / 'mod.json').is_file(), 'Instala el proveedor What If 1.3.0 para validar la variante.')
    manifest = checked_file(source, 'mod.json', api.MANIFEST_BYTES)
    spec = api.parse_json(manifest)
    raw = checked_file(source, SELECTOR, api.MANIFEST_BYTES)
    recipe = api.parse_json(raw)
    frostcampaign.validate_selector(recipe)
    # La identidad incluye ambos adaptadores y los dos planos originales. Se admiten
    # portadas y textos ya personalizados, siempre con su huella real en el manifiesto.
    content = spec['content']
    profile = dict(spec, content={**content, ART: '', SELECTOR: ''})
    profile_recipe = dict(recipe, localization={lang: dict.fromkeys(labels, '')
                                               for lang, labels in recipe['localization'].items()})
    require(sha256(json.dumps([profile, profile_recipe], sort_keys=True, separators=(',', ':')).encode()).hexdigest() in PROFILES,
            'Esta campaña necesita la plantilla de Expansiones de What If 1.3.0.')
    files = {path: checked_file(source, path, 12 * 1024**2, digest) for path, digest in content.items()}
    require(files.get(SELECTOR) == raw and ART in files, 'El selector instalado ha cambiado.')
    files[DLL] = windows_binary(root, source, spec, work)
    folder, child_spec = child
    windows_binary(root, folder, child_spec, work)
    expansion = stage / 'Expansion'
    if (expansion / 'card.json').exists():
        fields = api.parse_json(checked_file(expansion, 'card.json', 64 * 1024))
        personalize(root, recipe, fields)
        if recipe != api.parse_json(raw):
            files[SELECTOR] = encoded(recipe)
    if (expansion / 'cover.png').exists():
        files[ART] = cover(checked_file(expansion, 'cover.png', 16 * 1024**2))
    for key in (SELECTOR, ART):
        content[key] = sha256(files[key]).hexdigest()
    files['mod.json'] = manifest if spec == api.parse_json(manifest) else encoded(spec)
    host = work / HOST
    for key, data in files.items():
        path = host / key
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
    parent = mods.manifest(host)[0]
    mods.contents(host, parent)
    query = mods.selector_recipe(host, SELECTOR, content[SELECTOR])['registerCampaigns']
    mods._hosted_campaign(folder, child_spec, parent, game_uuid, query['match'])
    print('Expansiones · What If 1.3.0 · selector y portada comprobados')
    return host, parent


def write_archive(out, child, provider, files):
    """Emitir un ZIP de extracción. El lector de ZIP directo no admite módulos nativos."""
    host, parent = provider
    folder, spec = child
    expected = {HOST + '/' + name: (host / name, digest) for name, digest in parent['content'].items()}
    expected[HOST + '/' + DLL] = host / DLL, parent['windows']['sha256']
    expected[HOST + '/mod.json'] = host / 'mod.json', sha256((host / 'mod.json').read_bytes()).hexdigest()
    # La carpeta humana solo es válida si coincide con el nombre del manifiesto.
    # Si el autor cambia el título, usar el ID (también lo reconoce AUTO en ambos sistemas).
    title = 'El último otoño_WhatIf'
    name = title if spec['name'] == title else folder.name
    prefix = 'Mods/' + folder.name + '/'
    for key, digest in files.items():
        require(key.startswith(prefix), 'Una variante solo puede contener su propia campaña.')
        rel = key[len(prefix):]
        expected[HOST + '/Campaign/' + name + '/' + rel] = folder / rel, digest
    with zipfile.ZipFile(out, 'x', zipfile.ZIP_DEFLATED) as archive:
        for key, (path, digest) in sorted(expected.items()):
            data = api.read_verified(path, max_bytes=mods.MAX_BINARY)[0]
            require(sha256(data).hexdigest() == digest, 'El contenido cambió durante la exportación · ' + key)
            entry = zipfile.ZipInfo(key, (2027, 1, 1, 0, 0, 0))
            entry.external_attr = (0o100755 if path.suffix == '.dylib' else 0o100644) << 16
            archive.writestr(entry, data, zipfile.ZIP_DEFLATED)
    with zipfile.ZipFile(out) as archive:
        require(len(archive.namelist()) == len(expected) and set(archive.namelist()) == expected.keys()
                and all(sha256(archive.read(k)).hexdigest() == digest for k, (_, digest) in expected.items()),
                'Falló la relectura del ZIP de Expansiones.')
    print('ZIP de', len(expected), 'archivos · firmas verificadas de Mac y Windows · prueba en juego pendiente')
    print('Extrae WhatIf en Mods. La variante sustituye al mismo ID. No combines las dos copias.')
