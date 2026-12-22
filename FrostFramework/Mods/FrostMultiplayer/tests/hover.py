"""Regresión de visibilidad en los DAT compilados del framework distribuido."""
from pathlib import Path
import collections, json, math, re, sys, tempfile, zipfile, zlib


def check(resources, package):
    import menu_templates as m, recipe_reader as reader
    with zipfile.ZipFile(package) as z:
        menu=m.frost_ui.bind(json.loads(z.read('FrostMultiplayer/mod.json'))['mainMenu'],
                             z.read('FrostMultiplayer/mod.dylib'))
    data,idx=m.compile_menu(resources,[menu])
    groups=collections.Counter()
    conflicts=[]
    for _,size,_,off,_ in m.ROW.iter_unpack(idx[11:]):
        tree=reader.parse(zlib.decompress(data[off:off+size],31))
        presets=collections.defaultdict(dict)
        for p in tree['presets']:
            presets[p['owner_offset']][p['name']]=p
        for n in tree['recipes']:
            if not re.fullmatch(r'FF_(ROW|NAME|VARIANT)_[0-9]+',n['name'] or ''):
                continue
            group=n['path'].split('/')[-2]
            if group not in ('FFMP_BOARD','FFMP_CITY','FFMP_PLAN','FFMP_TOOLS','FFMP_NAMES','FFMP_MODES'):
                continue
            groups[group]+=1
            assert reader.value(n,'Hidden'),n['path']
            states=presets[n['offset']]
            assert 'HIGHLIGHTED' in states
            if n['name'].startswith('FF_ROW_'):
                for key,scale in [('HIGHLIGHTED',1.04),('PRESSED',.98),('ENABLED',1.)]:
                    p=states[key]
                    assert 'Scale' in p['active_properties'],(n['path'],key,p['active_properties'])
                    if reader.value(n,'Focusable with mouse'):
                        assert 'Color' in p['active_properties']
                    assert math.isclose(reader.value(p,'Scale')[0],scale,abs_tol=1e-5)
            for key,p in states.items():
                if 'Hidden' in p['active_properties']:
                    conflicts.append((n['path'],key,reader.value(p,'Hidden')))
    print(package.name,dict(groups),len(conflicts),conflicts[:2])
    assert groups==dict(FFMP_BOARD=15,FFMP_CITY=15,FFMP_PLAN=10,FFMP_TOOLS=4,FFMP_NAMES=14,FFMP_MODES=3)
    return conflicts


if __name__=='__main__':
    if not __debug__:
        raise RuntimeError('Ejecutar con comprobaciones activadas')
    resources,framework,dist=map(Path,sys.argv[1:])
    with tempfile.TemporaryDirectory() as d:
        with zipfile.ZipFile(framework) as z:
            for name in z.namelist():
                if name.startswith('FrostFramework/Developer/AppEntry/') and name.endswith('.py'):
                    z.extract(name,d)
        sys.path.insert(0,str(Path(d)/'FrostFramework/Developer/AppEntry'))
        results=[check(resources,dist/f'FrostMultiplayer-0.{rev}.0-alpha-macOS.zip') for rev in (12,13,14,15)]
        assert not any(results),'un estado altera la visibilidad que controla el mod'
