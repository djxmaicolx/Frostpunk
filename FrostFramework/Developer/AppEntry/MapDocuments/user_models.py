"""Mallas de una pieza en FrostFramework/Maps/Modelos/<nombre>/Assets."""

import frostmesh
import gameplay_resources as gp
import integration as api


MODELS = 'Maps/Modelos'
# El límite corresponde a las fichas del editor, no al motor de mallas.
MAX_MODELS = 8


def load(fw, profile):
    """Compilar en memoria. El publicador unifica el catálogo con el terreno."""
    root = api.safe_path(fw, MODELS)
    if not root.exists():
        return [], {}
    api.require(root.is_dir(), 'EDITOR_MODELS_DIRECTORY')
    folders = sorted((p for p in root.iterdir() if not p.name.startswith('.') and p.is_dir()),
                     key=lambda p: (p.name.casefold(), p.name))
    api.require(len(folders) <= MAX_MODELS, 'MESH_MODEL_LIMIT')
    if not folders:
        return [], {}

    packages = {}
    pair = (frostmesh.MESH, frostmesh.ALBEDO)
    for folder in folders:
        folder = api.safe_path(root, folder.name)
        api.require(folder.name.isprintable() and 0 < len(folder.name.strip()) <= 64,
                    'EDITOR_MODEL_NAME')
        content = {}
        for key in pair:
            path = api.safe_path(folder, key)
            api.require(path.is_file(), 'EDITOR_MODEL_PAIR ' + folder.name)
            record = api.read_verified(path, max_bytes=frostmesh.LIMITS[key])[1]
            content[key] = record['sha256']
        asset = 'ff_static_' + api.identity(content)[:32]
        api.require(asset not in packages, 'EDITOR_MODEL_DUPLICATE ' + folder.name)
        packages[asset] = (folder, content, {asset: pair})

    # Los cuatro donantes de frostmaps.steel_templates se leen del perfil
    # comprobado. compile_static verifica de nuevo ambos archivos de cada modelo.
    keys = ('fdf27723', 'e6e18f50', '5dd5174d', '746fcfb5')
    source = gp.members(fw, profile, dict.fromkeys(keys, []))['templates']
    extras = {}
    result = frostmesh.compile_static(fw, packages, lambda key: source[int(key, 16)],
                                      profile, extras)
    extras['templates'].pop(frostmesh.CATALOG)
    rows = []
    for asset, (folder, _, _) in packages.items():
        parts = result[asset][0][asset]
        api.require(len(parts) == 1, 'EDITOR_MODEL_PARTS ' + folder.name)
        guid, label = parts[0]
        rows.append(dict(key=asset, asset=asset, name=folder.name, category='Mis modelos',
                         template=guid, label=label))
    return rows, extras
