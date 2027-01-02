"""Activación reversible del núcleo y los mods sobre Steam 1.6.2. No hay servicios residentes."""
from contextlib import contextmanager
import ctypes
from datetime import datetime
import json
import os
from pathlib import Path
import sys
import tempfile

import uuid
import universal_log
import bridge_windows
from release import RELEASE
from platform_windows import prepare
from city_windows import OUTPUT, clean_slots, direct, read
from integration import ARCHIVE_BYTES, parse_json, require, sha

HOME=Path(__file__).resolve().parents[1]
GAME=HOME.parent


def log(text):
    line=datetime.now().isoformat(timespec='seconds')+' · '+text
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
    if 'scenario_sha256' in receipt:
        extra.add('ScenarioGroups.bin')
        require(sha(read(active/'ScenarioGroups.bin',1024*1024))==receipt['scenario_sha256'],'SCENARIO_CHANGED')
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
        require(sha(read(src,max(144*1024**2,ARCHIVE_BYTES)))==receipt['files'][name],'Recurso modificado · '+name)
        if os.path.lexists(dest):
            require(direct(dest).samefile(src),'Se ha sustituido '+name)
            links.append(dest)
    for dest in links:
        require(direct(dest).samefile(active/dest.name),'Cambio durante la retirada.')
        dest.unlink()
    # Windows impide borrar las DLL aún cargadas. Dejar el recibo completo
    # para el siguiente inicio, incluso si ya pudimos quitar los enlaces.
    if token and plugins and os.name=='nt':
        loaded=ctypes.WinDLL('kernel32').GetModuleHandleW
        loaded.argtypes=(ctypes.c_wchar_p,)
        loaded.restype=ctypes.c_void_p
        if any(loaded(str(active/name)) for name in plugins):
            raise PermissionError('Enlaces retirados, DLL de sesión todavía cargada.')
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
        if getattr(plugins,'scenarios',None):
            data=plugins.scenarios
            record['scenario_sha256']=sha(data)
            (stage/'ScenarioGroups.bin').write_bytes(data)
            require(read(stage/'ScenarioGroups.bin',1024*1024)==data,'SCENARIO_WRITE')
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


def verify_process(pid):
    require(pid==os.getpid() and (GAME/'Frostpunk.exe').samefile(sys.executable),
            'El inicio corresponde a otro proceso o instalación.')


_session=None


_panels={}
_documents=None


def start_documents(token):
    """Un buzón por sesión de un complemento autorizado. Los mapas se conservan aparte."""
    global _documents
    import editor_resources
    require(_documents is None and uuid.UUID(token).hex==token,'MAP_SESSION')
    sessions=HOME/'MapSessions'
    sessions.mkdir(exist_ok=True)
    output=direct(sessions,True)/token
    output.mkdir()
    _documents=editor_resources.Controller(HOME,output,())
    log('MAP DOCUMENTS OK · '+token)


def stop_documents():
    global _documents
    worker,_documents=_documents,None
    if worker is not None:
        try:
            worker.close()
            # No borrar proyectos ni solicitudes no recogidas en un cierre abrupto.
            box=worker.documents.box
            for path in (box,box.parent):
                if path.exists() and not any(direct(path,True).iterdir()):
                    path.rmdir()
        except Exception as error:
            log('MAP DOCUMENTS STOP · '+str(error)[:160])


def open_panel(slot):
    from panel_host import serve
    require(_session and slot in _panels,'Panel no autorizado.')
    serve(_panels[slot],log)


def on_exit():
    _panels.clear()
    global _session
    token=_session
    if not token:return
    try:
        with lock():
            stop_documents()
            bridge_windows.detach(token)
            if not recover(GAME,HOME,token):
                raise RuntimeError('Sesión ausente o sustituida.')
        _session=None
        log('EXIT OK · sesión retirada · '+token)
    except Exception as error:
        log(f'EXIT DEFERRED · recuperación al próximo inicio · {token} · {type(error).__name__} · {error}')


def auto(pid):
    global _session
    verify_process(pid)
    log(f'FrostFramework {RELEASE} · Windows x64 · PID {pid}')
    with lock():
        closed(pid)
        if recover(GAME,HOME):log('Sesión anterior retirada.')
        _session=None
        if (HOME/'Retirar.txt').is_file():
            log('REMOVE OK · sin sesión activa. Cierra el juego antes de desinstalar.')
            return 0
        (HOME/'Mods').mkdir(exist_ok=True)
        clean_slots(GAME)
        files,info,plugins=prepare(GAME,HOME)
        require(len(plugins)<=16,'Demasiados complementos nativos.')
        closed(pid)
        token=publish(GAME,HOME,files,info,plugins)
        try:
            bridge_windows.attach(HOME,token,pid)
            if getattr(plugins,'documents',None) is not None:
                try:
                    start_documents(token)
                except Exception as error:
                    stop_documents()
                    log('MAP DOCUMENTS UNAVAILABLE · '+str(error)[:160])
            universal_log.event(HOME,'Gameplay','PREPARED '+json.dumps(info,ensure_ascii=False))
            label='Sin mods' if not any(info.get(k) for k in ('packages','native','mods','maps','trees','configs')) else 'Mods'
            log(f'AUTO OK · Steam 1.6.2 · {label} · {len(files)//2} pares DAT/IDX · {token} · '+json.dumps(info))
            _panels.clear()
            _panels.update(getattr(plugins,"panels",{}))
            _session=token
        except BaseException:
            stop_documents()
            bridge_windows.detach(token)
            recover(GAME,HOME,token)
            raise
        return len(plugins)
