"""Panel opcional de una DLL autorizada. Nunca se buscan módulos en Mods."""
import os
from pathlib import Path
import secrets
import threading
import time
from http.server import ThreadingHTTPServer
from platform_windows import api, gp, mods, require, safe_path, read_verified
from panel_server import Handler, encode, make_bundle

RUNTIME=Path(__file__).resolve().parent
HOME=RUNTIME.parent
FILES={'tool.py','index.html','panel.js','style.css'}


def bundle(key,title,files):
    return make_bundle(HOME,key,title,files)


def verify_panel(folder,manifest):
    # Enabled.json fija el mod.json completo, incluidas las cuatro huellas.
    require(isinstance(manifest,dict) and set(manifest)==FILES,'PANEL_MANIFEST')
    assets={}
    for name in sorted(FILES):
        raw,record=read_verified(safe_path(folder,name),max_bytes=1024**2)
        require(record['sha256']==manifest[name],'PANEL_CHANGED '+name)
        assets[name]=raw
    return folder.name,compile(assets.pop('tool.py'),folder.name+'/tool.py','exec'),assets


def controller(panel):
    name,code,_=panel
    namespace={'__name__':name+'.tool'}
    exec(code,namespace)
    return namespace['Tool']()


def serve(panel,log):
    # El enlace privado dura hasta pulsar Salir, el cierre del juego o 10 min de inactividad.
    with ThreadingHTTPServer(('127.0.0.1',0),Handler) as server:
        server.assets=panel[2]
        server.app=controller(panel)
        server.lock=threading.Lock()
        server.timeout=1
        server.done=False
        server.active=time.monotonic()
        server.host='127.0.0.1:'+str(server.server_port)
        server.prefix='/'+secrets.token_hex(24)+'/'
        log(panel[0]+' PANEL OPEN')
        os.startfile('http://'+server.host+server.prefix)
        while not server.done and time.monotonic()-server.active<600:
            server.handle_request()
        log(panel[0]+' PANEL CLOSED')
