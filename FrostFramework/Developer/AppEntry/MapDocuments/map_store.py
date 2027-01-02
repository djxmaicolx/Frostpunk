"""Única carpeta de proyectos del editor instalado. La importación se hace una vez."""
import os
from pathlib import Path
import tempfile

import integration as api

EXAMPLE = 'Colonia de otoño - calles.frostdesign.json'
FORMATS = ('.frostproject', '.frostdesign.json', '.frostmap.json', '.zip')


def owned(path):
    if api.platform_io:
        # Windows carece de geteuid. Rechazar puntos de reanálisis, nombres
        # reservados y componentes indirectos. read_verified comprueba el fichero.
        return (path.resolve(strict=True) == path and
                api.safe_path(path.parent, path.name) == path)
    return path.lstat().st_uid == os.geteuid()


def directory(framework):
    root = api.safe_path(framework, 'Maps')
    root.mkdir(mode=0o700, exist_ok=True)
    api.require(root.is_dir() and owned(root), 'EDITOR_DESTINATION')
    return root


def initial(framework, project=None):
    """Resolver --project dentro de Maps. Sin ejemplo, el editor crea un lienzo vacío."""
    root = directory(framework)
    path = root / ('Ejemplos/' + EXAMPLE if project is None else Path(project))
    api.require(path.is_relative_to(root) and path.resolve() == path, 'EDITOR_MAPS_ONLY')
    parts = path.relative_to(root).parts
    api.require(len(parts) in (1, 2) and all(not n.startswith('.') for n in parts)
                and path.name.endswith(FORMATS), 'EDITOR_MAPS_ONLY')
    if project is None and not path.exists():
        return None
    api.require(path.is_file(), 'EDITOR_PROJECT_MISSING')
    return path


def destination(framework, run, key, revision):
    root = directory(framework)
    api.require(Path(run).name == run and not run.startswith('.') and run
                and Path(key).name == key and not key.startswith('.') and key
                and type(revision) is int and revision >= 0, 'EDITOR_DESTINATION')
    folder = api.safe_path(root, run)
    folder.mkdir(mode=0o700, exist_ok=True)
    api.require(folder.is_dir() and owned(folder), 'EDITOR_DESTINATION')
    return api.safe_path(folder, f'{key}-{revision}.frostproject')


def import_previous(framework, root, sample):
    """Copiar proyectos y ejemplos compatibles sin publicar cambios en la campaña.

    FrostFramework aplica automáticamente los JSON sueltos en la raíz de Maps.
    Los ejemplos viven en su propio directorio. Se conserva la fecha original,
    se verifica cada copia y nunca se reemplaza un archivo existente.
    """
    from designs import Designs, _children, _stamp, _ERRORS
    from preview import live_catalog
    from project import LIMIT, Project
    from story import SCENES

    maps = directory(framework)
    profile = api.read_json(Path(api.__file__).with_name('MapProfile.json'))
    assets = live_catalog(profile, Project.new(SCENES[0], profile))
    reader = Designs(profile, maps, assets)
    candidates = []
    for folder in _children(root/'Development/MapProjects'):
        if not folder.name.startswith('.') and folder.name != 'Modelos':
            candidates.extend((p, folder.name) for p in _children(folder)
                              if p.suffix == '.frostproject' and not p.name.startswith('.'))
    candidates.extend((p, 'Ejemplos') for p in _children(sample.parent)
                      if p.name.endswith('.frostdesign.json') and not p.name.startswith('.'))
    pending = []
    for src, name in candidates:
        try:
            stamp = _stamp(src)
            _, digest = reader._read(src, stamp)
        except _ERRORS as err:
            print('Se omite el mapa incompatible', src.name, type(err).__name__, flush=True)
            continue
        target = api.safe_path(maps, name + '/' + src.name)
        if os.path.lexists(target):
            api.require(api.read_verified(target, max_bytes=LIMIT)[1]['sha256'] == digest,
                        'EDITOR_IMPORT_CONFLICT ' + target.name)
        else:
            pending.append((src, target, digest, stamp[-1]))
    copied = []
    for src, target, digest, modified in pending:
        raw, record = api.read_verified(src, max_bytes=LIMIT)
        api.require(record['sha256'] == digest, 'EDITOR_PROJECT_CHANGED')
        parent = api.safe_path(maps, target.parent.name)
        parent.mkdir(mode=0o700, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=parent) as work:
            stage = Path(work)/target.name
            with stage.open('xb') as stream:
                if not api.platform_io:
                    os.fchmod(stream.fileno(), 0o600)
                stream.write(raw)
            os.utime(stage, ns=(modified, modified))
            os.link(stage, target)
        api.require(api.read_verified(target, None if api.platform_io else 0o600, LIMIT)[1]['sha256'] == digest,
                    'EDITOR_IMPORT_VERIFY')
        copied.append(target)
    api.safe_path(maps, 'Modelos').mkdir(mode=0o700, exist_ok=True)
    return copied
