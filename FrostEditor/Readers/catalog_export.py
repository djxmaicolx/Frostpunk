import frost
from frost import require
def catalog(game, profile):
    fingerprint = frost.identity(profile)
    require(fingerprint == '932c7dd828096d52088ca0b7ae5397bc396e00bd7a6cee53e94a955f9f7929c6',
            'La economía no coincide con el perfil de FrostFramework')
    objects = {}
    seen = set()
    for module, entries in game.profile.items():
        for name, row in entries.items():
            guid = row['id']
            item = objects.setdefault(guid, dict(name=name, fields=[]))
            require(item['name'] == name, 'Nombre ambiguo para ' + guid)
            for tag in ('enabled', 'overrides', 'steps'):
                if tag in row:
                    item[tag] = row[tag]
            for group, values in row.items():
                if group in ('id', 'enabled', 'overrides', 'steps'):
                    continue
                for resource, base in values.items():
                    key = '.'.join((guid, group, resource))
                    _, _, fmt, original = profile['fields'][key]
                    require(key not in seen and base == original and fmt in ('<i', '<f'),
                            'Campo incompatible ' + key)
                    seen.add(key)
                    item['fields'].append(dict(group=group, resource=resource, module=module,
                                               type='int32' if fmt == '<i' else 'float32', base=base))
    require(seen == profile['fields'].keys() and len(seen) == 418, 'Perfil incompleto')
    return dict(schema='FrostCatalog/1', game='1.6.1', platform='macOS', framework='r4.31',
                profile=fingerprint, objects=objects)

def export():
    from gameplay import Gameplay, startup_profile
    game = Gameplay(frost.ARCHIVE.base)
    return catalog(game, startup_profile(game, frost.ARCHIVE.base))

if __name__ == '__main__':
    import json
    print(json.dumps(export(),sort_keys=True,allow_nan=False))
