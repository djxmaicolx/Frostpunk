"""Prueba del Tool.pyz instalado en una raíz aislada con los datos de Steam 20303936.

python3.12 -IB check_map.py .../FrostFramework/Mods/FrostMapEditor/Tool.pyz [proyecto.frostproject ...]
Lee el paquete y los recursos. No escribe en el juego, en Mods ni en los proyectos.
"""
from base64 import b64decode
from io import BytesIO
import math
from pathlib import Path
import struct
import sys
import zipfile


def check_samples(samples, field):
    raw = b64decode(samples, validate=True)
    assert len(raw) == 2*512*512
    for x, z in [(0, 0), (1, 0), (373, 78), (200, 465), (256, 256), (511, 511)]:
        src = 144 + 2*((8*z+4)*4096 + 8*x+4)
        assert struct.unpack_from('<e', raw, 2*(z*512+x)) == struct.unpack_from('<e', field.data, src)


def check(pyz, samples):
    sys.argv[0] = str(pyz.resolve())
    sys.path.insert(0, sys.argv[0])
    import utility as u
    u.platform.initialize(u.HOME.parent, u.HOME)
    u.verify(None)
    from tool import Tool
    app = Tool()

    def call(route='edit', **data):
        return app.action(route, dict(data, revision=app.revision))

    def reject(action):
        revision = app.revision
        try:
            action()
        except (ValueError, KeyError, RuntimeError, zipfile.BadZipFile):
            assert app.revision == revision
        else:
            raise AssertionError('Se aceptó un estado incompatible.')

    catalog = call('catalog')
    assert len(catalog['scenes']) == 14 and len(catalog['structures']) == 146
    from tool import MISSING_ROCKS
    for key in MISSING_ROCKS:
        assert key not in app.rows
        guid = bytes.fromhex(app.profile['assets'][key][3])
        assert guid not in u.platform.current[0][0xfdf27723]
    total = 0
    for row in catalog['scenes']:
        state = call(op='new', scene=row['key'])
        check_samples(state['samples'], app.project._height)
        total += len(state['points'])
        x, z = state['center']
        guid, first = next(iter(state['points'].items()))
        pos = [x+30.1, z+20.1]
        moved = call(op='move', id=guid, pos=pos)['moves'][guid]
        assert moved['before'] == list(first['pos']) and math.dist(moved['after'],pos) < .001
        call(op='resource', key='Wood', pos=[x+30,z], amount=45)
        raw = call('export')
        opened = app.action('open',raw)
        assert opened['moves'][guid] == moved and opened['objects'][0]['amount'] == 45
        assert call('export') == raw
    print('14 escenas ·', total, 'puntos · relieve, movimiento, pila y ZIP reabierto',flush=True)
    assert total == 4978

    scene = '0d8ed6c5'
    initial = call(op='new', scene=scene)
    reject(lambda: call('export'))
    reject(lambda: call(op='move', id='center', pos=[1e6,0]))
    reject(lambda: call(op='resource', key='Wood', amount=0, pos=[20,0]))
    reject(lambda: call(op='structure', key='unknown', pos=[0,5]))
    for key in MISSING_ROCKS:
        reject(lambda: call(op='structure', key=key, pos=[20,0]))
    reject(lambda: call(op='stroke', tool='raise', points=[[5,2],[999,999]], radius=5, strength=1))
    reject(lambda: call(op='endless', enabled=True))
    reject(lambda: app.action('edit',dict(op='undo',revision=0)))
    reject(lambda: app.action('open',b'PK'))
    assert not app.project.undo()
    obj = call(op='resource', key='Wood', pos=[80,20], amount=45)['selected']
    assert obj in call(op='amount', id=obj, amount=60)['outside']
    assert call(op='move', id=obj, pos=[36,-24])['outside'] == []
    assert call(op='undo')['objects'][0]['amount'] == 60
    reject(lambda: call(op='amount', id=obj, amount=0))
    assert call(op='undo')['objects'][0]['amount'] == 45
    assert not call(op='undo')['objects']
    for i, key in enumerate(catalog['resources']):
        obj = call(op='resource', key=key, pos=[30,15*i], amount=i+10)['selected']
        assert call(op='move', id=obj, pos=[35,15*i])['objects'][-1]['pos'] == [35,15*i]
        call(op='remove', id=obj)
        assert call(op='undo')['objects'][-1]['id'] == obj
    assert len(call('export')) > 0
    call(op='new', scene=scene)
    raised = call(op='stroke', tool='raise', points=[[46,-30],[50,-35]], radius=5, strength=2)
    assert raised['samples'] != initial['samples']
    check_samples(raised['samples'],app.project._height)
    for tool in ('smooth','lower','level'):
        changed = call(op='stroke', tool=tool, points=[[47,-30],[50,-34]], radius=5, strength=1)
        assert changed['samples'] != raised['samples']
        assert call(op='undo')['samples'] == raised['samples']
    assert call(op='undo')['samples'] == initial['samples']
    print('4 recursos · 4 pinceles · deshacer y rechazos OK',flush=True)

    # Posiciones del banco canónico MapEditor/test_structures.py en el mismo escenario.
    angles = {'41215161':42, 'c17907e8':56, 'e5668414':112, 'd23f4f20':70, '7853f4fd':126,
              '86688d49':140, '423053c3':203, '5b1cd890':217, '8e69b712':147, 'f3afc41c':161,
              'f8e7d530':231, '81037a91':266, '8c59d3f0':238, '740303b2':245}
    for i, row in enumerate(catalog['structures']):
        key = row['key']
        if key in angles:
            a = math.radians(angles[key])
            pos = [85*math.cos(a),85*math.sin(a)]
        else:
            pos = [180+i/10,180+i/10]
        call(op='structure',key=key,pos=pos)
        if key in angles:
            reject(lambda: call(op='structure',key=key,pos=pos))
    assert len(app.project._objects) == 146
    saved = call('save')
    raw = call('export')
    assert len(app.action('open',saved)['objects']) == 146 and call('export') == raw
    print('146 estructuras · 14 parcelas · proyecto y ZIP reproducibles',flush=True)

    call(op='new',scene='fb7bd11e')
    call(op='stroke',points=[[55,44]],radius=4,tool='raise',strength=2)
    relief = call('export')
    assert app.action('open',relief)['modifiedHeight']
    call(op='endless',enabled=True,name='Boreal',description='Prueba',info='Info')
    extra = call('export')
    assert app.action('open',extra)['endless']['name'] == 'Boreal'
    assert call('export') == extra
    damaged = BytesIO()
    with zipfile.ZipFile(BytesIO(call('save'))) as src, zipfile.ZipFile(damaged,'w') as dst:
        for entry in src.namelist():
            dst.writestr(entry,src.read(entry)+(b'x' if entry=='Scene.frostterrain' else b''))
    reject(lambda: app.action('open',damaged.getvalue()))
    assert call('export') == extra
    print('Llanura · relieve solo, ficha propia y rechazo de proyecto alterado OK',flush=True)

    for path in samples:
        state = app.action('open',path.read_bytes())
        raw = call('export')
        reopened = app.action('open',call('save'))
        assert state['objects'] == reopened['objects'] and state['samples'] == reopened['samples']
        assert call('export') == raw
        print(path.name,'· proyecto, relieve y ZIP OK')


if __name__ == '__main__':
    check(Path(sys.argv[1]),list(map(Path,sys.argv[2:])))
