"""Servidor local compartido. Solo atiende la sesión de la ventana abierta."""
import io, re, json, struct, time, zipfile, zlib
from pathlib import Path
from http.server import BaseHTTPRequestHandler
import integration as api
from integration import require


def encode(data):
    return json.dumps(data,ensure_ascii=False,sort_keys=True,separators=(',',':'),allow_nan=False).encode()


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


def make_bundle(HOME,key,title,files):
    from platform_windows import gp,mods,sha,win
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


