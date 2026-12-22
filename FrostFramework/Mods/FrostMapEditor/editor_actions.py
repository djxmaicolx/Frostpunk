"""Entrada de comandos del editor. Una instancia por documento, llamadas en serie.

El anfitrión elige el perfil, la carpeta de proyectos y el documento inicial.
No se aceptan rutas, nombres de archivo, scripts ni datos binarios en los comandos.
dispatch recibe un dict o un objeto JSON UTF-8 y devuelve un dict serializable.
Cada orden acepta además revision para rechazar cambios de una interfaz atrasada.

  {"op":"status"}                          {"op":"list"}
  {"op":"generator","x":20,"z":0}
  {"op":"resource","kind":"Wood","amount":45,"x":76,"z":57}
  {"op":"move","id":"…","x":75,"z":57}   {"op":"remove","id":"…"}
  {"op":"brush","tool":"raise","x":30,"z":20,"radius":4,"strength":0.5}
  {"op":"stroke","tool":"smooth","points":[[30,20],[35,22]],"radius":4,"strength":0.5}
  {"op":"undo"}                            {"op":"save"}
  {"op":"reopen","discard":true}           {"op":"test"}

Las clases de recurso son Wood, Coal, Steel y Steam Cores. Las herramientas de
altura son raise, lower, level y smooth. level usa la altura del primer punto.
smooth limita el ajuste al promedio de vecinos según strength en metros.
save escribe Design.frostproject. reopen sin discard protege cambios pendientes.
test compone una copia privada del último guardado. take_test devuelve al
anfitrión (files, extras, ground, report) una sola vez. No instala ni inicia el juego.
"""
from collections import deque
from pathlib import Path
import struct
import zipfile

from project import Project, compile_saved
import frostmaps
import frostterrain
import gameplay_resources as gp
from integration import parse_json, read_json, read_verified, require, resources, sha


FIELDS = {
    'status': (), 'list': (), 'undo': (), 'save': (), 'reopen': (), 'test': (),
    'structure': ('key', 'x', 'z'),
    'generator': ('x', 'z'), 'resource': ('kind', 'x', 'z'),
    'remove': ('id',), 'move': ('id', 'x', 'z'),
    'brush': ('tool', 'x', 'z', 'radius'),
    'stroke': ('tool', 'points', 'radius'),
}
OPTIONAL = {'resource': {'amount'}, 'brush': {'strength'}, 'stroke': {'strength'}, 'reopen': {'discard'}}
EDIT = {'structure', 'generator', 'resource', 'remove', 'move', 'brush', 'stroke'}


def _command(value):
    if isinstance(value, (str, bytes)):
        require(len(value) <= 16384, 'EDITOR_COMMAND_SIZE')
        value = parse_json(value)
    require(type(value) is dict and type(value.get('op')) is str and value['op'] in FIELDS,
            'EDITOR_COMMAND')
    op = value['op']
    required = {'op', *FIELDS[op]}
    require(required <= value.keys() <= required | OPTIONAL.get(op, set()) | {'revision'},
            'EDITOR_COMMAND_FIELDS')
    for key in ('x', 'z', 'radius', 'strength'):
        if key in value:
            require(frostmaps.number(value[key], -10000, 10000), 'EDITOR_COMMAND_NUMBER')
    for key in ('id', 'kind', 'tool', 'key'):
        if key in value:
            require(type(value[key]) is str and 0 < len(value[key]) <= 64, 'EDITOR_COMMAND_TEXT')
    if op == 'stroke':
        points = value['points']
        require(type(points) is list and 1 <= len(points) <= 256, 'EDITOR_STROKE_POINTS')
        for point in points:
            frostmaps.point(point)
    if 'discard' in value:
        require(type(value['discard']) is bool, 'EDITOR_COMMAND_DISCARD')
    return value


class EditorActions:
    def __init__(self, framework, folder, project, *, destination=None):
        self.destination = destination
        self.framework = Path(framework).absolute()
        self.folder = Path(folder).absolute()
        require(self.folder.resolve() == self.folder and self.folder.is_dir()
                and self.framework != self.folder and self.framework not in self.folder.parents,
                'EDITOR_PROJECT_FOLDER')
        from story import SCENES
        require(isinstance(project, Project) and project.scene in SCENES and
                not project.endless, 'EDITOR_INCOMPATIBLE_SCENE')
        self.project = project
        self.revision = 0
        self._token = 0
        self._saved = 0 if project._saved else None
        self._saved_revision = self._saved
        self._prior = deque(maxlen=64)
        self._pending = None

    @property
    def path(self):
        return self.folder / 'Design.frostproject'

    @property
    def dirty(self):
        return self._saved != self._token

    def _bind(self):
        p = self.project
        if p._height is not None:
            return
        profile = read_json(self.framework / 'Developer/AppEntry/TerrainProfile.json')
        key, digest = profile[p.scene]['entries']['H']
        base = resources(self.framework)
        index = read_verified(base / 'textures-s3.idx')[0]
        from frost_ui import TEXTURE_INDEX
        require(sha(index) == TEXTURE_INDEX, 'TERRAIN_INDEX')
        entries = {k: row for k, *row in gp.ENTRY.iter_unpack(index[11:])}
        with (base / 'textures-s3.dat').open('rb') as stream:
            raw = frostterrain.original(stream, entries, int(key, 16), digest, True)
        p.bind_height(raw, profile)

    def _edit(self, op, cmd):
        p = self.project
        if op == 'structure':
            from placement import add
            ident=add(p,cmd['key'],cmd['x'],cmd['z'])
            return dict(id=ident,pos=p._objects[-1]['pos'].copy())
        if op == 'resource':
            ident = p.place_resource(cmd['kind'], cmd['x'], cmd['z'], cmd.get('amount', 1))
            return dict(id=ident)
        if op == 'generator':
            p.set_generator(cmd['x'], cmd['z'])
        elif op == 'move':
            return dict(id=cmd['id'], pos=p.move(cmd['id'], cmd['x'], cmd['z']))
        elif op == 'remove':
            p.remove(cmd['id'])
        elif op == 'brush':
            self._bind()
            p.brush(cmd['tool'], cmd['x'], cmd['z'], cmd['radius'], cmd.get('strength', 1))
        elif op == 'stroke':
            self._bind()
            p.stroke(cmd['tool'], cmd['points'], cmd['radius'], cmd.get('strength', 1))
        return {}

    def _test(self):
        import preview
        from project_publish import private_ground
        self._pending = None
        p = self.project.saved_copy()
        require(p.scene == frostmaps.BUILDERS and p.variant == 'Var1', 'EDITOR_INCOMPATIBLE_SCENE')
        profile = p.profile
        base = preview.originals(self.framework, profile, preview.scene_index(self.framework, profile))
        files, extras, images, report = compile_saved(p, self.framework, self.folder, base=base)
        files, extras, ground = private_ground(self.framework, files, extras, images)
        self._pending = (files, extras, ground, report)
        return dict(prepared=True, playable=False, testedRevision=self._saved_revision,
                    testedObjects=report['design']['objects'], terrain=ground['guid'])

    def take_test(self):
        require(self._pending is not None, 'EDITOR_NO_TEST')
        result, self._pending = self._pending, None
        return result

    def _run(self, cmd):
        op = cmd['op']
        if 'revision' in cmd:
            require(type(cmd['revision']) is int and cmd['revision'] == self.revision,
                    'EDITOR_STALE_REVISION')
        if op == 'status':
            return {}
        if op == 'list':
            return dict(items=[{k: obj[k] for k in ('id', 'name', 'asset', 'enabled', 'amount')}
                               | {'pos': list(obj['pos'])} for obj in self.project._objects])
        if op == 'test':
            return self._test()
        result = {}
        if op in EDIT:
            result = self._edit(op, cmd)
            self._prior.append(self._token)
            self._token = self.revision + 1
        elif op == 'undo':
            require(self.project.undo(), 'EDITOR_NO_UNDO')
            self._token = self._prior.pop() if self._prior else self.revision + 1
        elif op == 'save':
            target = self.destination(self.revision + 1) if self.destination else self.path
            self.project.save(target)
            self._saved = self._token
            self._saved_revision = self.revision + 1
            self._pending = None
        elif op == 'reopen':
            require(self._saved is not None, 'EDITOR_SAVE_FIRST')
            require(not self.dirty or cmd.get('discard'), 'EDITOR_UNSAVED')
            self.project = self.project.saved_copy()
            self._prior.clear()
            self._token = self._saved
            self._pending = None
        self.revision += 1
        return result

    def dispatch(self, command):
        op = None
        try:
            cmd = _command(command)
            op = cmd['op']
            result = dict(ok=True, **self._run(cmd))
        except RuntimeError as err:
            # No exponer rutas locales ni contenido arbitrario en la interfaz.
            code = str(err).split(' ', 1)[0]
            if not code.startswith(('EDITOR_', 'MAP_', 'CANVAS_', 'ROLE_', 'TERRAIN_')):
                code = 'EDITOR_VALIDATION'
            result = dict(ok=False, error=code)
        except KeyError:
            result = dict(ok=False, error='EDITOR_UNKNOWN_OBJECT' if op in ('move', 'remove')
                          else 'EDITOR_INVALID_DATA')
        except FileExistsError:
            result = dict(ok=False, error='EDITOR_PROJECT_EXISTS')
        except OSError:
            result = dict(ok=False, error='EDITOR_IO')
        except (ValueError, TypeError, RecursionError, struct.error, zipfile.BadZipFile):
            result = dict(ok=False, error='EDITOR_INVALID_DATA')
        p = self.project
        net = p._network()
        point = p.doc['design']['anchors'].get(net['id'], None if p.blank else net['center'])
        return dict(result, op=op, revision=self.revision, dirty=self.dirty, blank=p.blank,
                    saved=self._saved is not None, objects=len(p._objects), canUndo=bool(p._history),
                    generator=list(point) if point is not None else None)
