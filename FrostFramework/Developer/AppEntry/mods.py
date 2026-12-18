'Discover trusted native mods on launch and respect optional overrides.'
import os
import re
import subprocess
import integration as api

LIMIT = 16
MAX_BINARY = 4 * 1024 * 1024
ID = re.compile(r'[A-Za-z][A-Za-z0-9_-]{0,47}')
HASH = re.compile(r'[0-9a-f]{64}')


def validate(spec, game_uuid):
    api.require(isinstance(spec, dict) and isinstance(spec.get('id'), str) and ID.fullmatch(spec['id'])
                and isinstance(spec.get('version'), str) and re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+', spec['version'])
                and len(spec['version']) <= 24, 'INVALID_MOD_IDENTITY')
    api.require(type(spec.get('api')) is int and spec['api'] == 1, 'INCOMPATIBLE_MOD_API')
    api.require(spec.get('game_uuid') == game_uuid, 'INCOMPATIBLE_GAME')


def enabled(root):
    path = api.safe_path(root, 'Enabled.json')
    if not os.path.lexists(path):
        return {}
    config = api.parse_json(api.read_verified(path, max_bytes=16384)[0])
    api.require(isinstance(config, dict) and len(config) <= LIMIT, 'INVALID_MOD_LIST')
    return config


def package(folder, game_uuid, pin=None):
    raw, record = api.read_verified(folder / 'mod.json', max_bytes=4096)
    api.require(pin is None or pin == record['sha256'], 'MOD_MANIFEST_CHANGED')
    spec = api.parse_json(raw)
    validate(spec, game_uuid)
    binary, info = api.read_verified(folder / 'mod.dylib', max_bytes=MAX_BINARY)
    api.require(info['sha256'] == spec.get('sha256'), 'MOD_BINARY_CHANGED')
    return spec, binary, record['sha256']


def prepare(framework, output, reader, game_uuid, menus=None):
    root = framework / 'Mods'
    plan, skipped = [], []
    errors = (OSError, RuntimeError, ValueError, RecursionError, subprocess.SubprocessError)
    try:
        config = enabled(root)

        names = {name.casefold() for name in config}
        api.require(len(names)==len(config), 'DUPLICATE_MOD_ID')
        found = []
        discovered = set()
        if root.exists():
            for path in sorted(root.iterdir(),key=lambda item:item.name):
                name = path.name
                if name.startswith('.') or name.casefold() in names or name == 'Enabled.json':
                    continue
                if path.is_symlink():
                    skipped.append(dict(id=name[:48],reason='INDIRECT_MOD_PATH'))
                elif path.is_dir():
                    if name.casefold() in discovered:
                        raise ValueError('DUPLICATE_MOD_ID')
                    discovered.add(name.casefold())
                    found.append(name)
                elif name.lower().endswith('.zip'):
                    skipped.append(dict(id=name[:48],reason='Extract the ZIP into Mods'))
    except errors as error:
        return dict(run=output.name, load=[], skipped=[dict(id='Enabled.json',reason=str(error)[:200])])
    for name in [*config,*found]:
        try:
            api.require(ID.fullmatch(name), 'INVALID_MOD_ID')
            pin = None
            if name in config:
                entry = config[name]
                api.require(isinstance(entry,dict) and type(entry.get('enabled')) is bool, 'INVALID_MOD_ENTRY')
                if not entry['enabled']:
                    continue
                pin = entry.get('sha256')
                api.require(isinstance(pin, str) and HASH.fullmatch(pin), 'INVALID_MOD_PIN')
            slot = len(plan)
            api.require(slot < LIMIT, 'MOD_LIMIT_REACHED')
            spec, binary, _ = package(api.safe_path(root, name), game_uuid, pin)
            api.require(spec['id'] == name, 'MOD_ID_MISMATCH')
            contributions=[]
            if menus is not None and ('mainMenu' in spec or 'cityHUD' in spec):
                import menu_templates
                if 'mainMenu' in spec:
                    menu_templates.validate(spec['mainMenu'])
                    contributions.append(menu_templates.frost_ui.bind(spec['mainMenu'],binary))
                if 'cityHUD' in spec:
                    hud=spec['cityHUD']
                    menu_templates.frost_ui.validate_hud(hud)
                    contributions.append(dict(prefix=hud['prefix'],cityHUD=hud))
                combined=menus+contributions
                api.require(len({m['prefix'] for m in combined})==len(combined) and
                            sum('cityHUD' in m for m in combined)<=6 and
                            sum('schema' in m for m in combined)<=6,
                            'MENU_SLOT_CONFLICT')
            dest = output / ('Mod-%d.dylib' % slot)

            reader.write_bytes(dest, binary)
            try:
                subprocess.run(['/usr/bin/codesign', '--verify', '--strict', str(dest)],
                               check=True, capture_output=True, timeout=5)
            except errors:
                dest.unlink(missing_ok=True)
                raise
            if menus is not None:
                menus.extend(contributions)
            plan.append(dict(id=name, version=spec['version'], sha256=spec['sha256'], slot=slot))
        except errors as error:
            skipped.append({'id': name[:48], 'reason': str(error)[:200]})
    return {'run': output.name, 'load': plan, 'skipped': skipped}
