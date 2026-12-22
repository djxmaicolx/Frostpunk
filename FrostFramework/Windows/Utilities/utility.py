"""Entrada de los paneles de Windows. Usa exclusivamente el runtime instalado de b12."""
import ctypes, hashlib, io, json, os, re, secrets, struct, sys, tempfile, threading, time, zipfile, zlib
from pathlib import Path
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

TOOL=Path(sys.argv[0]).resolve()
MOD=TOOL.parent
HOME=MOD.parents[1]
RUNTIME=HOME/'Runtime'
IDENT=MOD.name
MANIFEST='48211db73704e3bceeea2fd2bca19f7f055c467f3d315f98630dda002f674106'
if IDENT not in ('FrostTrainer','FrostMapEditor') or MOD.parent.name!='Mods' or HOME.name!='FrostFramework':
    raise RuntimeError('Extrae la carpeta del mod dentro de FrostFramework/Mods.')
package=(HOME/'Package.json').read_bytes()
if hashlib.sha256(package).hexdigest()!=MANIFEST:
    raise RuntimeError('Se requiere FrostFramework 0.6 b12 para Windows x64.')
# El manifiesto de b12 vincula los lectores y los perfiles que usarán los dos paneles.
for name,digest in json.loads(package)['files'].items():
    if name.startswith('FrostFramework/Runtime/'):
        path=RUNTIME/Path(name).name
        if path.is_symlink() or hashlib.sha256(path.read_bytes()).hexdigest()!=digest:
            raise RuntimeError('Archivo de b12 alterado · '+path.name)
sys.path.insert(0,str(RUNTIME))
import platform_windows as platform
from platform_windows import api, mods, gp, win, sha, require
import runtime


def encode(data):
    return json.dumps(data,ensure_ascii=False,sort_keys=True,separators=(',',':'),allow_nan=False).encode()


def bundle(key,title,files):
    require(re.fullmatch('[a-z][a-z0-9_]{0,45}',key) and files,'Añade un cambio antes de exportar.')
    spec=dict(id=key,name=title,version='1.0.0',framework='>=0.6',gameVersion='1.6.1',
              type='bundle',dependencies=[],content={k:sha(v) for k,v in files.items()})
    buf=io.BytesIO()
    with zipfile.ZipFile(buf,'w') as z:
        for name,data in sorted({**files,'mod.json':encode(spec)}.items()):
            item=zipfile.ZipInfo(key+'/'+name,(2026,12,22,0,0,0));item.create_system=3
            z.writestr(item,data,zipfile.ZIP_DEFLATED)
    raw=buf.getvalue()
    require(len(raw)<=64*1024**2,'ZIP demasiado grande.')
    folder=mods.read_archive(raw)
    packages=list(mods.resolve([(folder,folder.spec)],[]))
    payload,info=gp.compile_content(HOME,packages,legacy=False)
    require(payload and info['packages']==[key],'Sin cambios efectivos.')
    win.pack(payload)
    return raw


def verify(pin,check_dll=True):
    require(pin is None or mods.HASH.fullmatch(pin),'Huella de mod.json no válida.')
    spec,digest=mods.manifest(MOD,pin)
    mods.validate(spec,win.EXE)
    require(spec['id']==IDENT and platform.read_verified(TOOL)[1]['sha256']==spec['tool_sha256'],
            'Paquete alterado.')
    if check_dll:
        require(platform.read_verified(MOD/'mod.dll')[1]['sha256']==spec['sha256'],'DLL alterada.')
    return digest


def authorize(enable):
    # La orden contiene la huella de la entrega. Una DLL dañada se puede desactivar.
    require(len(sys.argv)==3,'Usa Activar.cmd o Desactivar.cmd.')
    with runtime.lock():
        runtime.closed()
        require(not os.path.lexists(HOME/'Active'),'Hay una sesión pendiente. Usa Retirar.cmd antes de continuar.')
        win.clean_slots(HOME.parent)
        root=MOD.parent
        require(platform.safe_path(HOME,'Mods/'+IDENT)==MOD,'Carpeta de mod no válida.')
        digest=verify(sys.argv[2],enable)
        path=platform.safe_path(root,'Enabled.json')
        def current():return platform.read_verified(path,max_bytes=16384)[0] if os.path.lexists(path) else None
        old=current()
        config=mods.enabled(root)
        require(all(k==IDENT or k.casefold()!=IDENT.casefold() for k in config),'Identificador duplicado.')
        previous=config.get(IDENT,{})
        require(type(previous) is dict and previous.get('sha256',digest)==digest,'Ya hay otra autorización para este mod.')
        config[IDENT]=dict(previous,enabled=enable,sha256=digest)
        body=encode(config)
        require(len(config)<=mods.LIMIT and len(body)<=16384,'Límite de Enabled.json.')
        if old!=body:
            with tempfile.TemporaryDirectory(dir=root,prefix='.config-') as temp:
                stage=Path(temp)/'Enabled.json'
                stage.write_bytes(body)
                require(mods.enabled(Path(temp))==config,'Error de escritura.')
                if old is not None:
                    backup=platform.safe_path(HOME,'Enabled-'+sha(old)+'.bak')
                    if not backup.exists():
                        with backup.open('xb') as stream:stream.write(old)
                    require(platform.read_verified(backup)[0]==old,'Respaldo no válido.')
                runtime.closed()
                require(current()==old,'Enabled.json cambió mientras se editaba.')
                if old is None:
                    # rename en Windows falla si otro escritor ya creó el destino.
                    if os.name=='nt':os.rename(stage,path)
                    else:
                        os.link(stage,path)
                        stage.unlink()
                else:os.replace(stage,path)
                require(current()==body,'No se pudo verificar Enabled.json.')
        print(IDENT,'activado' if enable else 'desactivado')


class Handler(BaseHTTPRequestHandler):
    def log_message(self,*args):pass

    def setup(self):
        super().setup()
        self.connection.settimeout(20)

    def reply(self,data,kind='application/json',status=200):
        self.send_response(status)
        self.send_header('Content-Type',kind)
        self.send_header('Content-Length',str(len(data)))
        self.send_header('Cache-Control','no-store')
        self.send_header('Referrer-Policy','no-referrer')
        self.send_header('X-Content-Type-Options','nosniff')
        self.send_header('Content-Security-Policy',"default-src 'self'; frame-ancestors 'none'; object-src 'none'; base-uri 'none'; form-action 'none'")
        self.end_headers()
        self.wfile.write(data)

    def route(self):
        if self.headers.get_all('Host')==[self.server.host] and self.path.startswith(self.server.prefix):
            return self.path[len(self.server.prefix):]

    def do_GET(self):
        route=self.route()
        name='index.html' if route=='' else route
        if name not in self.server.assets:return self.send_error(404)
        kind={'.html':'text/html','.js':'text/javascript','.css':'text/css'}[Path(name).suffix]
        self.reply(self.server.assets[name],kind+'; charset=utf-8')

    def do_POST(self):
        route=self.route()
        if route not in ('ping','close','edit','open','save','export','catalog') or self.headers.get_all('Origin')!=['http://'+self.server.host]:
            return self.send_error(403)
        self.server.active=time.monotonic()
        if route in ('ping','close'):
            self.reply(b'{}')
            if route=='close':self.server.done=True
            return
        try:
            with self.server.lock:
                require('Transfer-Encoding' not in self.headers and len(self.headers.get_all('Content-Length',[]))==1,
                        'Longitud de petición no válida.')
                size=int(self.headers['Content-Length'])
                require(0<=size<=(50*1024**2 if route=='open' else 65536),'Petición demasiado grande.')
                data=self.rfile.read(size)
                require(len(data)==size,'Petición truncada.')
                result=self.server.app.action(route,data if route=='open' else api.parse_json(data))
                if isinstance(result,bytes):return self.reply(result,'application/zip')
                self.reply(encode(result))
        except (ValueError,RuntimeError,OSError,KeyError,TypeError,IndexError,OverflowError,AttributeError,
                zipfile.BadZipFile,zlib.error,struct.error,EOFError,StopIteration,ArithmeticError,RecursionError) as error:
            self.reply(encode(dict(error=str(error)[:350] or 'Datos incompatibles.')),status=400)


def serve(app):
    parent=None
    if '--parent' in sys.argv:
        from ctypes import wintypes as w
        pid=int(sys.argv[2])
        api32=ctypes.WinDLL('kernel32',use_last_error=True)
        api32.OpenProcess.argtypes=(w.DWORD,w.BOOL,w.DWORD)
        api32.OpenProcess.restype=w.HANDLE
        parent=api32.OpenProcess(0x100000,False,pid)
        require(parent,'Frostpunk ya no está disponible.')
    try:
        if parent:runtime.verify_parent(pid)
        with ThreadingHTTPServer(('127.0.0.1',0),Handler) as server:
            with zipfile.ZipFile(TOOL) as archive:
                assets=['index.html','panel.js','style.css']
                if IDENT=='FrostMapEditor':assets.append('terrain.js')
                server.assets={n:archive.read(n) for n in assets}
            server.app=app;server.timeout=1;server.lock=threading.Lock()
            server.done=False;server.active=time.monotonic()
            server.host='127.0.0.1:'+str(server.server_port)
            server.prefix='/'+secrets.token_hex(24)+'/'
            url='http://'+server.host+server.prefix
            if sys.stdout:print(url,flush=True)
            if '--no-browser' not in sys.argv:os.startfile(url)
            while not server.done and time.monotonic()-server.active<600:
                if parent and api32.WaitForSingleObject(w.HANDLE(parent),0)!=258:break
                server.handle_request()
    finally:
        if parent:api32.CloseHandle(w.HANDLE(parent))


def main():
    args=sys.argv[1:]
    require(args==['--no-browser'] or (len(args)==2 and args[0] in ('open','enable','disable','--parent')),
            'Usa Abrir.cmd, Activar.cmd o Desactivar.cmd.')
    platform.initialize(HOME.parent,HOME)
    if args[0] in ('enable','disable'):
        authorize(args[0]=='enable')
        return
    verify(args[1] if args[0]=='open' else None)
    from tool import Tool
    serve(Tool())
