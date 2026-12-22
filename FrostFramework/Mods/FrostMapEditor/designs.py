"""Proyectos compatibles de Maps. El panel elige por huella y no recibe rutas."""
from datetime import datetime
import math
import os
from pathlib import Path
import re
import stat
import struct
import zipfile
import zlib

from map_store import FORMATS
import frostmaps
import frostterrain
import integration as api
import live_objects
import structures
from project import LIMIT, Project
from project_terrain import SIDE


_ERRORS = (OSError, RuntimeError, ValueError, TypeError, KeyError, IndexError, OverflowError,
           struct.error, zipfile.BadZipFile, zlib.error, EOFError)
# SHA de los píxeles de Stage0/SnowTerrainBuilders.hm.texture sin su cabecera.
_HEIGHT = b'cc6399a13f3d0c0e315540bcfc10df610ab2eb2a8caae88f1369aa19a55535b2'


def _height(data, scene=frostmaps.BUILDERS):
    """La vista transfiere solo altura H. View comprueba la huella final al vincular."""
    if data is None:
        return
    # En el resto de escenas HeightField verifica ambos hashes al vincular.
    expected = _HEIGHT if scene==frostmaps.BUILDERS else data[79:143]
    api.require(len(data) >= 211 and data[78:79] == b'H' and data[79:143] == expected
                and re.fullmatch(b'[0-9a-f]{64}', data[143:207])
                and data[143:207] != expected, 'EDITOR_LIVE_MATERIALS')
    count, = struct.unpack_from('<I', data, 207)
    api.require(0 < count <= 1000000, 'TERRAIN_RUN_LIMIT')
    at, end = 211, 0
    for _ in range(count):
        start, length = frostterrain.RUN.unpack_from(data, at)
        endpos = at + 8 + 2 * length
        api.require(end <= start and length and start + length <= SIDE**2 and endpos <= len(data),
                    'TERRAIN_RANGE')
        at, end = endpos, start + length
    api.require(at == len(data), 'EDITOR_LIVE_MATERIALS')


def _stamp(path):
    api.require(path.resolve(strict=True) == path, 'EDITOR_DESIGN_LINK')
    s = path.lstat()
    api.require(stat.S_ISREG(s.st_mode) and s.st_nlink == 1 and s.st_uid == os.geteuid()
                and 0 < s.st_size <= LIMIT, 'EDITOR_DESIGN_FILE')
    return s.st_dev, s.st_ino, s.st_size, s.st_ctime_ns, s.st_mtime_ns


def _children(folder):
    try:
        if folder.resolve(strict=True) == folder and stat.S_ISDIR(folder.lstat().st_mode):
            return sorted(folder.iterdir(), key=lambda p: p.name.casefold())
    except (OSError, RuntimeError):
        pass
    return []


def _description(path, project, modified):
    from story import TITLES
    when = datetime.fromtimestamp(modified / 1e9)
    match = re.fullmatch(r'(?:new|custom|[a-f0-9]{8})-([0-9]{1,12})', path.stem)
    revision = int(match[1]) if match and project._saved else None
    name = project.name
    if revision is not None:
        name += f' · rev. {revision} · {when:%d/%m %H:%M}'
    return dict(name=name, title=project.name, scene=project.scene, scenario=TITLES[project.scene],
                modified=when.strftime('%d/%m/%y %H:%M'), revision=revision,
                objects=len(project._objects), terrain=project.terrain is not None)


class Designs:
    def __init__(self, profile, projects, assets):
        self.profile = profile
        self.projects = Path(projects).absolute()
        self.assets = frozenset(assets)
        self._cache = {}
        self._listed = None

    def _paths(self):
        for path in _children(self.projects):
            if path.name.startswith('.'):
                continue
            if path.name.endswith(FORMATS):
                yield path
            for child in _children(path):
                if not child.name.startswith('.') and child.name.endswith(FORMATS):
                    yield child

    def _read(self, path, stamp):
        api.require(path.name.endswith(FORMATS),
                    'EDITOR_FORMAT')
        p = Project.open(path, self.profile)
        from story import SCENES, variants
        api.require(p.scene in SCENES and p.variant == variants(p.scene,self.profile)[0] and not p.endless
                    and (p.blank or p.scene==frostmaps.BUILDERS),
                    'EDITOR_INCOMPATIBLE_SCENE')
        city = self.profile['cities'][p.scene]
        design = p.doc['design']
        anchors = design['anchors']
        api.require(anchors.keys() <= set(city['anchors']), 'MAP_UNKNOWN_ANCHOR')
        for point in anchors.values():
            frostmaps.point(point)
        if city['center'] in anchors:
            api.require('generator' in self.assets, 'EDITOR_MESH_UNSUPPORTED')
        if p.blank:
            api.require(not p.doc['moves'] and design.keys() <= {'anchors', 'objects', 'rules'}
                        and anchors.keys() <= {city['center']}, 'CANVAS_UNSUPPORTED_DESIGN')
        for obj in design['objects']:
            asset = obj['asset']
            api.require(type(obj.get('role', {})) is dict, 'ROLE_FORMAT')
            if asset in frostmaps.MARKERS:
                api.require('role' not in obj, 'EDITOR_MESH_UNSUPPORTED')
                continue
            api.require(asset in self.assets, 'EDITOR_MESH_UNSUPPORTED')
            if asset.startswith('ff_static_'):
                api.require('role' not in obj and 'polar' not in obj, 'EDITOR_MESH_UNSUPPORTED')
                continue
            api.require(structures.supported(self.profile, obj), 'EDITOR_MESH_UNSUPPORTED')
            if p.blank and obj['enabled'] and p.scene==frostmaps.BUILDERS:
                structures.validate_blank(self.profile, obj, anchors.get(city['center']))
        # Los donantes de otros modelos se cargarán una sola vez al crear View.
        for _, _, angle, scale in live_objects._objects(p):
            api.require(math.isfinite(angle) and math.isfinite(scale), 'EDITOR_LIVE_POSE')
        _height(p.terrain,p.scene)
        # Project.open ya guardó la huella de las revisiones, que pueden ser grandes.
        key = p._saved[1] if p._saved else api.read_verified(path, max_bytes=LIMIT)[1]['sha256']
        api.require(_stamp(path) == stamp, 'EDITOR_PROJECT_CHANGED')
        return p, key

    def rows(self):
        # Conservar solo los metadatos de esta enumeración. Nunca retener los
        # objetos mutables del editor ni los parches de altura en la caché.
        cache, listed, rows = {}, {}, []
        for path in self._paths():
            try:
                stamp = _stamp(path)
            except _ERRORS:
                continue
            cached = self._cache.get(path)
            if cached and cached[0] == stamp:
                _, key, data = cached
            else:
                try:
                    p, key = self._read(path, stamp)
                    data = _description(path, p, stamp[-1])
                except _ERRORS:
                    key = data = None
            cache[path] = stamp, key, data
        # Primero las revisiones más recientes, incluso si pertenecen a otra sesión.
        for path, (stamp, key, data) in sorted(cache.items(), key=lambda row: -row[1][0][-1]):
            if key and key not in listed:
                listed[key] = path, stamp
                rows.append(dict(key=key, **data))
        self._cache, self._listed = cache, listed
        return rows

    def open(self, key):
        api.require(type(key) is str and re.fullmatch('[0-9a-f]{64}', key), 'EDITOR_DESIGN_KEY')
        if self._listed is None:
            self.rows()
        api.require(key in self._listed, 'EDITOR_DESIGN_UNKNOWN')
        path, stamp = self._listed[key]
        try:
            api.require(_stamp(path) == stamp, 'EDITOR_PROJECT_CHANGED')
            project, digest = self._read(path, stamp)
            api.require(digest == key, 'EDITOR_PROJECT_CHANGED')
            return project
        except _ERRORS:
            raise RuntimeError('EDITOR_PROJECT_CHANGED') from None
