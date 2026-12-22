"""Activación reversible del núcleo y los mods sobre Steam 1.6.2. No hay servicios residentes."""
from contextlib import contextmanager
import ctypes
from datetime import datetime
import json
import os
from pathlib import Path
import sys
import tempfile

import subprocess
import uuid
from release import RELEASE
from platform_windows import prepare
from city_windows import OUTPUT, clean_slots, direct, read
from integration import parse_json, require, sha

HOME=Path(__file__).resolve().parents[1]
GAME=HOME.parent


def log(text):
    line=datetime.now().isoformat(timespec='seconds')+' · '+text
    print(line,flush=True)
    with (HOME/'FrostFramework.log').open('a',encoding='utf-8') as f:
        f.write(line+'\n')


def game_pid(exclude=None):
    from ctypes import wintypes as w
    class Process(ctypes.Structure):
        _fields_=[('size',w.DWORD),('usage',w.DWORD),('pid',w.DWORD),('heap',ctypes.c_size_t),
                  ('module',w.DWORD),('threads',w.DWORD),('parent',w.DWORD),('priority',w.LONG),
                  ('flags',w.DWORD),('name',w.WCHAR*260)]
    api=ctypes.WinDLL('kernel32',use_last_error=True)
    snapshot=api.CreateToolhelp32Snapshot
    snapshot.argtypes=(w.DWORD,w.DWORD)
    snapshot.restype=w.HANDLE
    handle=snapshot(2,0)
    if handle==ctypes.c_void_p(-1).value:raise ctypes.WinError(ctypes.get_last_error())
    try:
        row=Process()
        row.size=ctypes.sizeof(row)
        first,next_row=api.Process32FirstW,api.Process32NextW
        first.argtypes=next_row.argtypes=(w.HANDLE,ctypes.POINTER(Process))
        ok=first(handle,ctypes.byref(row))
        parent_seen=False
        while ok:
            if row.name.casefold()=='frostpunk.exe':
                if row.pid!=exclude:return row.pid
                parent_seen=True
            ok=next_row(handle,ctypes.byref(row))
        if ctypes.get_last_error()!=18:raise ctypes.WinError(ctypes.get_last_error())
        require(exclude is None or parent_seen,'El proceso de Frostpunk ya no existe.')
        return None
    finally:
        api.CloseHandle(w.HANDLE(handle))


def closed(parent=None):
    require(not game_pid(parent),'Cierra Frostpunk antes de continuar.')


@contextmanager
def lock():
    import msvcrt
    with (HOME/'session.lock').open('a+b') as f:
        f.seek(0)
        msvcrt.locking(f.fileno(),msvcrt.LK_NBLCK,1)
        try:yield
        finally:
            f.seek(0)
            msvcrt.locking(f.fileno(),msvcrt.LK_UNLCK,1)


def valid_pairs(names):
    return bool(names) and names<=OUTPUT and all(
        {name[:-3]+'idx',name[:-3]+'dat'}<=names for name in names)


def recover(root,home,token=None):
    active=home/'Active'
    if not os.path.lexists(active):return False
    direct(active,True)
    receipt=parse_json(read(active/'Session.json',256*1024))
    if token and receipt.get('token')!=token:return False
    names=set(receipt['files'])
    plugins=receipt.get('plugins',{})
    extra=set()
    if 'behavior_sha256' in receipt:
        extra.add('Behaviors.json')
        require(sha(read(active/'Behaviors.json',1024*1024))==receipt['behavior_sha256'],'BEHAVIOR_CHANGED')
    require(receipt['schema'] in ('FrostSession/1','FrostSession/2') and valid_pairs(names) and
            len(plugins)<=16 and set(plugins)=={f'Mod-{i}.dll' for i in range(len(plugins))} and
            {p.name for p in active.iterdir()}==names|set(plugins)|extra|{'Session.json'},'Registro de sesión incompleto.')
    for name,digest in plugins.items():
        require(sha(read(active/name,4*1024**2))==digest,'DLL alterada.')
    # Comprobar todos antes de retirar el primero. No retirar un archivo ajeno ni por coincidencia de hash.
    links=[]
    for name in sorted(names):
        src,dest=active/name,root/name
        require(sha(read(src,144*1024**2))==receipt['files'][name],'Recurso modificado · '+name)
        if os.path.lexists(dest):
            require(direct(dest).samefile(src),'Se ha sustituido '+name)
            links.append(dest)
    for dest in links:
        require(direct(dest).samefile(active/dest.name),'Cambio durante la retirada.')
        dest.unlink()
    with tempfile.TemporaryDirectory(dir=home,prefix='retired-') as tmp:
        active.rename(Path(tmp)/'verified')
    return True


def publish(root,home,files,info,plugins=()):
    require(valid_pairs(set(files)) and not os.path.lexists(home/'Active'),'Sesión pendiente.')
    clean_slots(root)
    with tempfile.TemporaryDirectory(dir=home,prefix='prepare-') as tmp:
        stage=Path(tmp)/'verified'
        stage.mkdir()
        record=dict(schema='FrostSession/2',report=info,token=uuid.uuid4().hex,files={},plugins={})
        if getattr(plugins,'behaviors',None):
            record['behavior_sha256']=sha(plugins.behaviors)
            require(record['behavior_sha256']==info['behaviors'],'BEHAVIOR_CHANGED')
            (stage/'Behaviors.json').write_bytes(plugins.behaviors)
            require(read(stage/'Behaviors.json',1024*1024)==plugins.behaviors,'BEHAVIOR_WRITE')
        for i,raw in enumerate(plugins):
            name=f'Mod-{i}.dll'
            (stage/name).write_bytes(raw)
            require(read(stage/name,4*1024**2)==raw,'Error de escritura de DLL.')
            record['plugins'][name]=sha(raw)
        for name,raw in files.items():
            (stage/name).write_bytes(raw)
            require((stage/name).read_bytes()==raw,'Error de escritura · '+name)
            record['files'][name]=sha(raw)
        receipt=json.dumps(record,sort_keys=True).encode()
        require(len(receipt)<=256*1024,'Informe demasiado grande.')
        (stage/'Session.json').write_bytes(receipt)
        require(read(stage/'Session.json',256*1024)==receipt,'Error de escritura del registro.')
        stage.rename(home/'Active')
    try:
        # Los enlaces físicos en el mismo volumen se crean sin reemplazar archivos existentes.
        for name in sorted(files,key=lambda n:n.endswith('.idx')):
            src=home/'Active'/name
            os.link(src,root/name)
            require(src.samefile(root/name),'No se pudo publicar '+name)
    except BaseException:
        recover(root,home)
        raise
    return record['token']


def verify_parent(parent):
    from ctypes import wintypes as w
    require(parent and parent>0 and os.getppid()==parent,'El preparador requiere el inicio desde Frostpunk.')
    api=ctypes.WinDLL('kernel32',use_last_error=True)
    api.OpenProcess.restype=w.HANDLE
    api.OpenProcess.argtypes=(w.DWORD,w.BOOL,w.DWORD)
    query=api.QueryFullProcessImageNameW
    query.argtypes=(w.HANDLE,w.DWORD,w.LPWSTR,ctypes.POINTER(w.DWORD))
    handle=api.OpenProcess(0x1000,False,parent) # PROCESS_QUERY_LIMITED_INFORMATION
    if not handle:raise ctypes.WinError(ctypes.get_last_error())
    try:
        path=ctypes.create_unicode_buffer(32768)
        size=w.DWORD(len(path))
        if not query(handle,0,path,ctypes.byref(size)):raise ctypes.WinError(ctypes.get_last_error())
        require((GAME/'Frostpunk.exe').samefile(path.value),'El inicio corresponde a otra instalación.')
    finally:
        api.CloseHandle(w.HANDLE(handle))


def watch(parent,token):
    # El auxiliar hereda solo un identificador de sincronización del proceso verificado.
    # No vuelve a abrir un PID que Windows podría haber reutilizado.
    from ctypes import wintypes as w
    api=ctypes.WinDLL('kernel32',use_last_error=True)
    api.OpenProcess.restype=w.HANDLE
    api.OpenProcess.argtypes=(w.DWORD,w.BOOL,w.DWORD)
    handle=api.OpenProcess(0x100000,True,parent)
    if not handle:raise ctypes.WinError(ctypes.get_last_error())
    try:
        startup=subprocess.STARTUPINFO()
        startup.lpAttributeList={'handle_list':[handle]}
        subprocess.Popen([sys.executable,'-I','-B','-X','utf8',str(Path(__file__).resolve()),
                          'exit',str(handle),token],startupinfo=startup,close_fds=True,
                         creationflags=subprocess.CREATE_NO_WINDOW,cwd=HOME)
    finally:
        api.CloseHandle(w.HANDLE(handle))


def on_exit(handle,token):
    from ctypes import wintypes as w
    api=ctypes.WinDLL('kernel32',use_last_error=True)
    try:
        if api.WaitForSingleObject(w.HANDLE(handle),w.DWORD(0xffffffff))!=0:
            raise ctypes.WinError(ctypes.get_last_error())
    finally:
        api.CloseHandle(w.HANDLE(handle))
    with lock():
        if not game_pid() and recover(GAME,HOME,token):
            log('EXIT OK · sesión retirada · '+token)


def auto(parent):
    verify_parent(parent)
    with lock():
        closed(parent)
        if recover(GAME,HOME):log('Sesión anterior retirada.')
        clean_slots(GAME)
        files,info,plugins=prepare(GAME,HOME)
        closed(parent)
        token=publish(GAME,HOME,files,info,plugins)
        try:
            watch(parent,token)
            label='Sin mods' if not any(info.get(k) for k in ('packages','native','mods','maps','trees')) else 'Mods'
            log(f'AUTO OK · Steam 1.6.2 · {label} · {len(files)//2} pares DAT/IDX · {token} · '+json.dumps(info))
        except BaseException:
            recover(GAME,HOME,token)
            raise
        return len(plugins)


def run(action,parent=None):
    require(action in ('auto','start','prepare','check','remove'),'Acción desconocida.')
    log('FrostFramework '+RELEASE+' · Windows x64 · '+action+(' · PID '+str(parent) if parent else ''))
    if action=='auto':return auto(parent)
    if action=='start':
        closed()
        os.startfile('steam://rungameid/323190')
        log('Inicio solicitado a Steam. Comprueba el registro AUTO.')
        return
    with lock():
        closed()
        if action=='remove':
            log('Sesión retirada.' if recover(GAME,HOME) else 'Sin sesión activa.')
            return
        files,info,plugins=prepare(GAME,HOME)
        log('Steam 1.6.2 verificado · '+(json.dumps(info) if info else 'Sin mods'))
        if action=='check':return
        closed()
        if recover(GAME,HOME):log('Sesión anterior retirada.')
        clean_slots(GAME)
        if files:
            closed()
            publish(GAME,HOME,files,info,plugins)
            log(f'Preparación manual · {len(files)//2} pares DAT/IDX. Usa Retirar.cmd para deshacerla.')


if __name__=='__main__':
    try:
        if sys.argv[1]=='exit':
            on_exit(int(sys.argv[2]),sys.argv[3])
        else:
            count=run(sys.argv[1],int(sys.argv[2]) if len(sys.argv)==3 else None)
            if count:sys.exit(100+count)
    except Exception as error:
        log('ERROR · '+type(error).__name__+' · '+str(error)[:450])
        sys.exit(1)
