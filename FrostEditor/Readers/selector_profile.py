"""Lector de selectores para el perfil 381A9DB7 de Steam. Nunca carga la imagen.

Los patrones acotados solo se aplican a las dos huellas admitidas. Se coteja
además el resultado completo con la huella de la prueba de referencia.
"""
from collections import defaultdict
from bisect import bisect_right
from pathlib import Path
import ctypes
import os
import re
import struct

import frost
import selection

ORIGINAL='e3c9d56e44c9452cc42f6d5a93600eeec230ec9de3dd6dd17ea514ab10a86c95'
BASE=1<<32
I32=struct.Struct('<i')
# Referencias LEA RIP, saltos y llamadas relativas entre símbolos de esta revisión.
REF=re.compile(rb'[\x48-\x4f]\x8d[\x05\x0d\x15\x1d\x25\x2d\x35\x3d]')
CALL=re.compile(rb'[\xe8\xe9]')


class SelectorImage:
    def __init__(self):
        exe=Path(os.environ['FROSTPUNK_APP'])/'Contents/MacOS/Frostpunk'
        self.data=exe.read_bytes()
        frost.require(frost.digest(self.data) in (ORIGINAL,frost.EXECUTABLE),'Ejecutable sin perfil de selección')
        pos=32
        starts=set()
        for _ in range(struct.unpack_from('<8I',self.data)[4]):
            cmd,size=struct.unpack_from('<II',self.data,pos)
            if cmd==2:
                _,_,base,count,st,n=struct.unpack_from('<6I',self.data,pos)
            if cmd==0x19:
                for i in range(struct.unpack_from('<I',self.data,pos+64)[0]):
                    name,seg,addr,span,offset=struct.unpack_from('<16s16sQQI',self.data,pos+72+80*i)
                    if name.rstrip(b'\0')==b'__cstring':
                        frost.require(offset+BASE==addr,'Desplazamiento de literales')
                        self.strings=range(addr,addr+span)
            if cmd==0x26:
                start,span=struct.unpack_from('<II',self.data,pos+8)
                addr=BASE
                delta=shift=0
                for c in self.data[start:start+span]:
                    delta|=(c&127)<<shift
                    if c&128:
                        shift+=7
                        continue
                    if not delta:break
                    addr+=delta
                    starts.add(addr)
                    delta=shift=0
            pos+=size
        abi=ctypes.CDLL('/usr/lib/libc++abi.dylib')
        demangle=getattr(abi,'__cxa_demangle')
        demangle.restype=ctypes.c_void_p
        free=ctypes.CDLL(None).free
        free.argtypes=[ctypes.c_void_p]
        strings=self.data[st:st+n]
        self.symbols=defaultdict(list)
        self.rows=[]
        for i in range(count):
            ix,t,sect,desc,addr=struct.unpack_from('<IBBHQ',self.data,base+16*i)
            if t&0xe0 or t&14!=14:continue
            if sect==1:starts.add(addr)
            symbol=strings[ix:strings.index(0,ix)]
            if b'Frostpunk' not in symbol:continue
            ptr=demangle(symbol[1:],None,None,None)
            if not ptr:continue
            try:name=ctypes.string_at(ptr).decode('utf-8')
            finally:free(ptr)
            self.symbols[addr].append(name)
            if sect==1:self.rows.append((addr,name))
        self.starts=sorted(starts)
        self.rows.sort(key=lambda t:t[1])

    def refs(self,address):
        raw=self.data
        start=address-BASE
        end=self.starts[bisect_right(self.starts,address)]-BASE
        result=[]
        for regex,size in ((REF,7),(CALL,5)):
            for match in regex.finditer(raw,start,end):
                i=match.start()
                target=BASE+i+size+I32.unpack_from(raw,i+size-4)[0]
                if size==7 and target in self.strings:
                    name=raw[target-BASE:raw.index(0,target-BASE)].decode('utf-8','replace')
                    result.append((i+BASE,'text',target,name))
                elif target in self.symbols or target in RECEIVERS or target==0x1002e2c57:
                    result.append((i+BASE,'lea' if size==7 else 'call',target,' | '.join(self.symbols[target])))
        return sorted(result)

RECEIVERS=(0x1002e2bf6,0x100c35fb0,0x100e146c0)

def registry(image,start,table):
    entries={}
    slot=None
    for site,kind,target,name in image.refs(start):
        if kind=='text' and name.removesuffix('_SUBPANEL') in table:
            route=name.removesuffix('_SUBPANEL')
            slot=table.index(route)
            address=site
            owner=None
        elif slot is not None:
            match=re.fullmatch(r'(FrostpunkUI\w+)::\1\(UIElement\*\)',name)
            if match:owner=match[1]
            if name.startswith('vtable for FrostpunkUI'):owner=name.removeprefix('vtable for ')
            if name.startswith('UniquePtr<FrostpunkUISelectionSubPanel>::Set('):
                frost.require(owner and route not in entries,'Registro de selección · '+route)
                entries[route]=dict(slot=slot,owner=owner,site=hex(address),world=table is selection.WORLD)
                slot=None
    frost.require(entries.keys()==set(table),'Registro de paneles incompleto')
    return entries

# Sitios de creación mediante una subreceta, una columna o un NameString.
DYNAMIC={
    0x100488e59:'BUTTON_TAB',0x1003a52cf:'TAB_BUTTON',0x100870b81:'BLUEPRINT_ENTRY',
    0x100adb327:'STEAM_LEVEL_BUTTON',0x100adaf78:'BUTTON_ACTIVATE',
    0x100786027:'ITEM',0x1004c2817:'IMPROVEMENT_BUTTON',0x1007a1e5d:'IMPROVEMENT_BUTTON',
}

def receivers(image,owners):
    out={}
    for address,symbol in image.rows:
        owner=symbol.split('::')[0]
        if owner not in owners:continue
        refs=image.refs(address)
        for i,(site,kind,target,name) in enumerate(refs):
            if kind!='lea':continue
            handler=re.fullmatch(r'(FrostpunkUI\w+)::(\w+)\(UIAdditionalEventInfo\*\)',name)
            if not handler or handler[1]!=owner:continue
            call=next((x for x in refs[i+1:] if x[1]=='call'),None)
            if not call or call[2] not in RECEIVERS:continue
            if site in DYNAMIC:key=DYNAMIC[site]
            else:
                text=next((x for x in reversed(refs[:i]) if x[1]=='text'),None)
                if not text or site-text[0]>200 or not re.fullmatch('[A-Z_0-9]+',text[3]):continue
                key=text[3]
            calls=[]
            for _,op,_,function in image.refs(target):
                if op!='call' or not function.startswith('Frostpunk') or '::' not in function:continue
                dest=function.split('(')[0]
                if dest not in calls:calls.append(dest)
            out.setdefault(owner,{}).setdefault(key,[]).append(dict(
                method=handler[2],address=hex(target),site=hex(site),receiver=hex(call[0]),calls=calls))
    return out


def initializers(image):
    result={}
    for address in (0x100343910,0x10086ff70,0x1008e4470):
        cls=image.symbols[address][0].split('::')[0]
        refs=image.refs(address)
        site=next(x[0] for x in refs if x[1]=='call' and x[2]==0x1002e2c57)
        label=next(x for x in reversed(refs) if x[1]=='text' and x[0]<site)
        result[cls]={label[3]:dict(owner=cls,site=hex(site),literal=hex(label[0]))}
    return result


def generate(*,shared=True,pointer=False):
    image=SelectorImage()
    entries=registry(image,0x10062a810,selection.CITY)|registry(image,0x10095aab0,selection.WORLD)
    owners={r['owner'] for r in entries.values()}
    owners.update(s.split('::')[0] for _,s in image.rows if re.match(r'^FrostpunkUI\w+Control::',s))
    owners.update(('FrostpunkUIScrollBar','FrostpunkUIEntityListTable','FrostpunkUIWorldMapSelectionPanel'))
    validated=dict(image=ORIGINAL,registry=entries,bindings=receivers(image,owners),initializers=initializers(image))
    frost.require(frost.identity(validated)=='c9ba27433d012c5e3e0bf143d57c568079670a25bc605739f17153a196813875',
                  'El registro local de selectores difiere del perfil comprobado para Steam 381A9DB7')
    if shared:
        validated['bindings'].setdefault('FrostpunkUIWorldMapSelectionPanel',{}).update(world_close(image))
    if pointer:
        validated['pointer']=tooltip_profile(image)
    return validated


def relative(image,site,opcode=b'\xe8'):
    offset=site-BASE
    frost.require(image.data.startswith(opcode,offset),'Instrucción del selector · '+hex(site))
    return site+len(opcode)+4+I32.unpack_from(image.data,offset+len(opcode))[0]


def tooltip_profile(image):
    """Receptores al entrar y salir. La ayuda de un elemento no acredita un clic."""
    def code(site,pattern):
        frost.require(image.data.startswith(bytes.fromhex(pattern),site-BASE),'Ayuda · '+hex(site))

    def call(site,target,opcode=b'\xe8'):
        frost.require(relative(image,site,opcode)==target,'Destino de ayuda · '+hex(site))

    # Initialize del selector de ciudad recorre los hijos y hermanos del panel.
    code(0x10062c012,'ba01000000')
    call(0x10062c017,0x1000f514a)
    call(0x1000f515e,0x100411684,b'\xe9')
    code(0x100411762,'4584ff74254d8bb620020000')
    code(0x100411779,'ba01000000')
    call(0x10041177e,0x100411684)
    code(0x100411783,'4d8bb640020000')
    # GetTooltipLocalizedTextFromRecipe usa Tooltip (+58) y Tooltip localized (+12a).
    code(0x1004116ac,'49837c245800')
    call(0x1004116bf,0x1002e4095)
    code(0x1002e40c4,'4180bf2a01000000498b7758')
    for site in (0x10041171b,0x10041174b):call(site,0x100410f38)

    # InitButtons reutiliza el SafePtr del botón único (+2f8) para dos ayudas.
    call(0x100343c8d,0x100343d20)
    code(0x100343948,'488dbbf8020000')
    code(0x100343e92,'8b9818030000488b80f8020000')
    code(0x100343eac,'83fb010f94c04408f0')
    call(0x100343ebf,0x100c36530)
    rigor=[]
    for read,site,binding in [(0x100344113,0x100344129,0x100344152),(0x100344278,0x10034428e,0x1003442b7)]:
        code(read,'488b89f8020000')
        target=relative(image,site,b'\x48\x8d\x35')
        frost.require(target in image.strings,'Literal de turno')
        label=image.data[target-BASE:image.data.index(0,target-BASE)].decode()
        frost.require(label.startswith('@') and label.endswith('RigorTooltip'),'Ayuda de turno')
        call(binding,0x1000f691e)
        rigor.append(dict(key=label[1:],site=hex(binding)))
    call(0x1000f692f,0x100410f38,b'\xe9')

    # SetSimpleTooltip → SetTooltip. La primera alta registra los dos eventos
    # con el propio elemento como dato de usuario. La baja quita ambos.
    call(0x100410fed,0x100411024)
    owner='FrostpunkTooltipController'
    receivers=[]
    for event,site,opcode,argument,binding,action in [
            (7,0x10041113c,b'\x48\x8d\x15',0x100411148,0x100411151,0x1004113b9),
            (8,0x10041115d,b'\x4c\x8d\x3d',0x10041116c,0x100411175,0x1004113f1)]:
        address=relative(image,site,opcode)
        if event==8:code(0x100411167,'4c89fa')
        code(argument,'41b8'+event.to_bytes(4,'little').hex()+'4989f9')
        call(binding,0x100c35fb0)
        handler,=image.symbols[address]
        dest,=image.symbols[relative(image,action)]
        method='OnElementWithTooltipMouseOver'+('Begin' if event==7 else 'End')
        frost.require(handler==owner+'::'+method+'(UIAdditionalEventInfo*)' and
                      dest.startswith(owner+('::ShowTooltip(' if event==7 else '::HideTooltip(')),
                      'Receptor de puntero')
        receivers.append(dict(owner=owner,method=method,event=event,address=hex(address),
                              site=hex(site),receiver=hex(binding),calls=[dest.split('(')[0]]))
    return dict(receivers=receivers,rigor=rigor)


def world_close(image):
    """Registro común de cierre por búsqueda recursiva y puntero a método virtual."""
    raw=image.data
    owner='FrostpunkUIWorldMapSelectionPanel'
    # El NameString estático se construye con el literal que figura en la receta.
    literal=relative(image,0x10001bc04,b'\x48\x8d\x35')-BASE
    name=raw[literal:raw.index(0,literal)].decode()
    frost.require(name=='CLOSE_BUTTON' and
                  relative(image,0x10001bbfd,b'\x48\x8d\x1d')==relative(image,0x100019a21,b'\x48\x8d\x35'),
                  'El nombre de cierre no coincide con InitializeInternal')
    # InitializeAllButtons recoge los hijos, desciende y registra cada coincidencia.
    frost.require(relative(image,0x100019a36)==0x1002e2b73 and
                  relative(image,0x1002e2b99)==relative(image,0x1002e2a7a)==0x1002e2a00 and
                  relative(image,0x1002e2bd9)==0x100c35fb0,'Registro común de cierre')
    # ABI Itanium x86_64. ECX contiene 1 + desplazamiento respecto al punto
    # de dirección de la vtable, R8 es el ajuste nulo del puntero this.
    site=0x100019a28
    frost.require(raw[site-BASE]==0xb9 and raw[site+8-BASE:site+11-BASE]==b'\x45\x31\xc0',
                  'Receptor virtual de cierre')
    slot=I32.unpack_from(raw,site+1-BASE)[0]-1
    table,=[k for k,v in image.symbols.items() if 'vtable for '+owner in v]
    address=struct.unpack_from('<Q',raw,table+16+slot-BASE)[0]
    symbol,=image.symbols[address]
    frost.require(slot==0x110 and symbol==owner+'::OnCloseButtonClicked(UIAdditionalEventInfo*)',
                  'Destino del cierre de Tierrahelada')
    calls=[func.split('(')[0] for _,op,_,func in image.refs(address) if op=='call']
    frost.require(calls==['FrostpunkUIPanelControllerBase::Close'],'Llamada de cierre')
    return {name:[dict(method=symbol.split('::')[1].split('(')[0],address=hex(address),
                       site=hex(site),receiver=hex(0x1002e2bd9),calls=calls)]}
