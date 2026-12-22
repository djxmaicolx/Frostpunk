"""Actualización local desde un paquete extraído fuera del juego. No descarga código."""
import os
from pathlib import Path
import re
import sys
import tempfile

from integration import require,sha,parse_json
from platform_windows import safe_path,read_verified
from city_windows import direct,read,originals,clean_slots

MANIFEST='FrostFramework/Package.json'


def inventory(folder):
    raw=read_verified(safe_path(folder,MANIFEST))[0]
    meta=parse_json(raw)
    require(re.fullmatch(r'r?[0-9]+\.[0-9]+',meta['release']),'Versión inválida.')
    files=dict(meta['files'])
    require(0<len(files)<512 and MANIFEST not in files and
            {'dinput8.dll','dinput8.ini','FrostFramework/FrostFramework.asi','FrostFramework/Runtime/release.py'}<=files.keys(),
            'Paquete incompleto.')
    files[MANIFEST]=sha(raw)
    return files


def verify(folder,files):
    require(len({n.casefold() for n in files})==len(files),'Rutas duplicadas.')
    for name,digest in files.items():
        require(re.fullmatch(r'[a-zA-Z0-9_./-]+',name) and '..' not in name and
                all(x and x[-1]!='.' for x in name.split('/')),'Nombre inválido.')
        require(name in ('dinput8.dll','dinput8.ini') or
                name.startswith('FrostFramework/') and not name.lower().startswith(
                    ('frostframework/active/','frostframework/session.lock','frostframework/frostframework.log',
                     'frostframework/maps/')),'Ruta no gestionada.')
        if name.lower().startswith(('frostframework/mods/','frostframework/updates/')):
            require(name in ('FrostFramework/Mods/LEEME.txt','FrostFramework/updates/ejemplo.disabled/LEEME.txt'),
                    'No se actualizan mods desde el instalador.')
        require(sha(read(safe_path(folder,name),32*1024**2))==digest,'Archivo distinto · '+name)


def install(source,game,old,closed):
    require(source!=game and game not in source.parents and source not in game.parents,
            'Extrae el paquete fuera del juego.')
    closed()
    originals(game)
    clean_slots(game)
    require(not os.path.lexists(game/'FrostFramework/Active'),'Retira la sesión antes de actualizar.')
    # La guía de Mods se puede perder al vaciar la carpeta. Solo reponerla
    # cuando falta. Una copia editada o un enlace siguen bloqueando el cambio.
    guide='FrostFramework/Mods/LEEME.txt'
    if guide in old and not os.path.lexists(safe_path(game,guide)):
        old={k:v for k,v in old.items() if k!=guide}
    new=inventory(source)
    verify(source,new)
    verify(game,old)
    changed={k for k in old.keys()|new.keys() if old.get(k)!=new.get(k)}
    if not changed:return False
    for name in new.keys()-old.keys():
        require(not os.path.lexists(safe_path(game,name)),'Colisión · '+name)
    # Primero se valida la copia temporal. El cargador vuelve al final.
    changed.add('dinput8.dll')
    txn=Path(tempfile.mkdtemp(prefix='FF-update-',dir=game))
    backup=txn/'previous'
    prepared=txn/'next'
    removed,added=[],[]
    def move(src,dst,key):
        (dst/key).parent.mkdir(exist_ok=True,parents=True)
        require(not os.path.lexists(dst/key),'Colisión · '+key)
        (src/key).rename(dst/key)
    try:
        for name in changed & new.keys():
            target=prepared/name
            target.parent.mkdir(exist_ok=True,parents=True)
            data=read(source/name,32*1024**2)
            target.write_bytes(data)
            require(sha(target.read_bytes())==new[name],'Error de escritura.')
        closed()
        verify(game,old)
        for name in sorted(changed & old.keys(),key=lambda k:k!='dinput8.dll'):
            move(game,backup,name)
            removed.append(name)
        for name in sorted(changed & new.keys(),key=lambda k:k=='dinput8.dll'):
            move(prepared,game,name)
            added.append(name)
        verify(game,new)
    except BaseException:
        for name in reversed(added):move(game,prepared,name)
        for name in reversed(removed):move(backup,game,name)
        verify(game,old)
        raise
    print('Actualización verificada. Archivos sustituidos en',backup)
    return txn


if __name__=='__main__':
    from runtime import closed
    from release import RELEASE
    source=Path(__file__).resolve().parents[2]
    game=Path(sys.argv[1]).resolve()
    require(parse_json(read(source/MANIFEST,1024**2))['release']==RELEASE,'Versión incoherente.')
    result=install(source,game,inventory(game),closed)
    print(RELEASE,'instalada' if result else 'ya instalada')
