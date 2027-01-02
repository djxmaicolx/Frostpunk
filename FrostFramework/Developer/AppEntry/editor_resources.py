"""Private map editor resources for a verified native mod. No city on startup."""
from io import BytesIO
from pathlib import Path
import re
import sys
import tempfile
import threading
import time
import zipfile
import zlib

import integration as api

ID = 'FrostMapEditor'
CONTROLLER = Path(__file__).with_name('MapDocuments')


def compose(framework, plan, layer, compiled, expected_update):
    import mods
    import frostupdates
    enabled = [row for row in plan['load'] if row['id'] == ID]
    if not enabled:
        return frostupdates.compose(layer, compiled), None
    vanilla = expected_update is None and not any(layer) and not getattr(layer, 'records', None)
    supported = len(layer[2]) == 1 and layer[2][0]['id'] == 'frost162' and layer[2][0]['sha256'] == expected_update
    api.require(len(enabled) == 1 and (vanilla or supported), 'EDITOR_FROST162')
    folder = api.safe_path(framework, 'Mods/' + ID)
    spec, _ = mods.manifest(folder)
    api.require(spec.get('sha256') == enabled[0]['sha256'] and spec.get('id') == ID
                and spec.get('version') in ('0.2.0','0.3.0','0.4.0') and spec.get('mainMenu', {}).get('prefix') == 'FFME',
                'EDITOR_MOD_IDENTITY')
    payload, info = compiled
    api.require(not payload, 'EDITOR_GAMEPLAY_CONFLICT')
    api.require(not vanilla or 'mapRecipe' in spec, 'EDITOR_FROST162')
    if 'mapRecipe' in spec:
        paths = sys.path[:]
        try:
            sys.path.insert(0,str(CONTROLLER))
            import map_recipe
            if vanilla:
                map_recipe.verify_base(framework,spec)
            map_recipe.ensure_local(framework,folder,spec)
        finally:
            sys.path[:] = paths

    payload, info = {}, dict(info)
    compiled = payload, info
    for name in ('textures-s3.dat', 'textures-s3.idx'):
        path = 'Story/' + name
        api.require(api.file_record(folder/'Local'/path)['sha256'] == spec['localFiles'][path],
                    'EDITOR_STORY_CHANGED')
    raw, record = api.read_verified(folder/'Local/Session.zip', max_bytes=160*1024**2)
    api.require(record['sha256'] == spec.get('mapEditor'), 'EDITOR_PACKAGE_CHANGED')
    try:
        with zipfile.ZipFile(BytesIO(raw)) as archive:
            entries = archive.infolist()
            api.require(1 < len(entries) <= 256 and sum(x.file_size for x in entries) <= 512*1024**2
                        and len({x.filename for x in entries}) == len(entries), 'EDITOR_PACKAGE_SIZE')
            for item in entries:
                name = item.filename
                api.require(name == item.orig_filename and item.compress_type in (0, 8)
                            and item.file_size <= 96*1024**2, 'EDITOR_MEMBER_SIZE')
                if name == 'Models.json':
                    api.require(item.file_size <= 131072, 'EDITOR_MODELS')
                    continue
                api.require(re.fullmatch(r'(common|templates|textures-s3|scenes)/[a-f0-9]{8}', name),
                            'EDITOR_MEMBER_NAME')
                family, key = name.split('/')
                payload.setdefault(family, {})[int(key, 16)] = archive.read(item)
            models = api.parse_json(archive.read('Models.json'))
    except (zipfile.BadZipFile, KeyError, EOFError) as error:
        raise ValueError('EDITOR_INVALID_PACKAGE') from error
    api.require(isinstance(models, list) and
                set(payload) == {'common','templates','scenes','textures-s3'} and
                set(payload['common']) == {0xe4b887d4} and len(payload['scenes']) == 28 and
                0xfdf27723 in payload['templates'], 'EDITOR_PACKAGE_PROFILE')
    import gameplay_resources as gp
    for family, members in payload.items():
        if family == 'common':
            continue
        idx = api.read_verified(api.resources(framework)/(family+'.idx'))[0]
        ids = {key for key, *_ in gp.ENTRY.iter_unpack(idx[11:])}
        api.require(ids.intersection(members) == ({0xfdf27723} if family == 'templates' else set()),
                    'EDITOR_ORIGINAL_COLLISION')
    result = frostupdates.compose(layer, compiled)
    if vanilla:
        files, backups = gp.slots(framework, dict(scenes=result[0]['scenes']))
        api.require(not backups and {k:api.sha(v) for k,v in files.items()} == spec['sceneFiles'],
                    'EDITOR_RECIPE_SCENES')
    else:
        api.require(not result[1]['updatePriority'], 'EDITOR_UPDATE_CONFLICT')
    info['mapEditor'] = record['sha256']
    return result, models


def prepare(framework, output, plan, menus, layer, compiled, expected_update):
    import frostupdates
    try:
        combined, models = compose(framework, plan, layer, compiled, expected_update)
        worker = Controller(framework, output, models) if models is not None else None
        return combined, worker
    except (OSError, ValueError, RuntimeError, TypeError, KeyError, ImportError, zlib.error) as error:


        plan['load'][:] = [row for row in plan['load'] if row['id'] != ID]
        plan['skipped'].append(dict(id=ID, reason=str(error)[:160]))
        menus[:] = [entry for entry in menus if entry.get('prefix') != 'FFME']
        print('Skipped mod', ID, str(error)[:160], flush=True)
        return frostupdates.compose(layer, compiled), None


class Controller:
    """One mailbox in the lifetime of the existing AUTO process."""
    def __init__(self, framework, output, models=()):

        if api.platform_io:
            api.require(framework.resolve(strict=True) == framework and
                        re.fullmatch('[a-f0-9]{32}', output.name) and
                        api.safe_path(framework, 'MapSessions/' + output.name) == output and
                        output.is_dir() and output.resolve(strict=True) == output, 'EDITOR_SESSION')
            api.require(api.safe_path(framework, 'Runtime/MapDocuments') == CONTROLLER and
                        CONTROLLER.resolve(strict=True) == CONTROLLER, 'EDITOR_CONTROLLER')
        path = str(CONTROLLER)
        if path not in sys.path:
            sys.path.append(path)
        from controller import Documents
        if api.platform_io:
            api.require(Path(sys.modules[Documents.__module__].__file__) == CONTROLLER/'controller.py',
                        'EDITOR_CONTROLLER')
        self.scratch = tempfile.TemporaryDirectory(prefix='FrostMapEditor-')
        try:
            self.documents = Documents(framework, output, None, framework/'Maps',
                                       Path(self.scratch.name).resolve(), models)
        except BaseException:
            self.scratch.cleanup()
            raise
        self.stop = threading.Event()
        self.failure = None
        self.thread = threading.Thread(target=self.process, name='MapDocuments', daemon=True)
        self.thread.start()

    def process(self):
        try:
            active_until = 0
            while not self.stop.is_set():
                if self.documents.process():
                    active_until = time.monotonic() + 2
                else:
                    self.stop.wait(.012 if time.monotonic() < active_until else .12)
        except Exception as error:
            self.failure = error
            print('Map editor stopped', str(error)[:160], file=sys.stderr, flush=True)

    def close(self):
        self.stop.set()
        self.thread.join(timeout=45)
        api.require(not self.thread.is_alive(), 'EDITOR_WORKER_TIMEOUT')
        try:
            self.documents.cleanup()
        finally:
            self.scratch.cleanup()
        if self.failure:
            raise RuntimeError('EDITOR_WORKER_FAILED') from self.failure
