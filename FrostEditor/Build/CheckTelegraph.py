"""Contrato estático 381A9DB7 de envío, movimiento, descarga y contador de llegadas."""
import json
import math
import os
from pathlib import Path
import sqlite3
import struct
import sys

code=Path(os.environ['FROSTEDITOR_CODE'])
folder=Path(os.environ['FROSTEDITOR_RESOURCES'])
sys.path[:0]=[str(code/'Readers'),str(code)]
import scenes
import spatial
from selector_profile import SelectorImage, BASE


def contract():
    # SelectorImage exige una de las dos huellas admitidas. Comprobar destinos
    # relativos, campos y datos en la instalación, sin ejecutar el Mach-O.
    raw=SelectorImage().data
    def relative(at,opcode=0xe8):
        assert raw[at]==opcode,hex(at)
        return at+5+struct.unpack_from('<i',raw,at+1)[0]
    def has(at,pattern):
        assert raw.startswith(bytes.fromhex(pattern),at),hex(at+BASE)
    for site,target in {
        0x159dc8:0x9ccc80,0x9cccfe:0x9ccefa,0x9ccd33:0x9cd066,0x159df6:0x255330,
        0x9cd1ca:0x9cc5d4,0x9cc5fd:0x3fb6ae,0x9cd1de:0x863baa,0x863c2e:0x863602,
        0x8637e0:0xf0b4c0,0x863847:0x8638f4,0x9cbb34:0x9cd568,0x9cd43c:0x9cd568,0x9cd44b:0x9cd6c6,
        0x9cd89d:0x6e1280,0x9cd8c8:0xac2770,0x1599a4:0x3abc40,0x9cd8f5:0x103af0,
        0x9cda12:0xb6382e,0xb63939:0x8af1fc,0x764ad3:0x772de6,0x9575b5:0x95769c,0x957ea2:0x15a158
    }.items():
        assert relative(site)==target,hex(site+BASE)
    assert relative(0x9cbb47,0xe9)==0x9cd6c6
    # Referencia de transporte en +50, ciudad en +20f8, origen y destino en +140.
    has(0x159ac1,'488b4050')
    has(0x159d02,'488b80f8200000')
    has(0x159dd4,'4c8d7050')
    has(0x9ccf56,'0f598a40010000')
    has(0x9cd1b4,'4d8db42440010000')
    has(0xb1eef2,'baa8000000')
    has(0xaf8e75,'ba10020000')
    has(0x9cc60e,'f30f5980a8000000f30f5883d0210000f30f5983f0210000')
    # Máscara UNITXYZ, tiempo = módulo / velocidad y umbral 1. No restar
    # el desplazamiento de las expediciones de WorldMapConfig.
    def rip(at,size):return at+size+struct.unpack_from('<i',raw,at+size-4)[0]
    assert struct.unpack_from('<4f',raw,rip(0x863bda,7))==(1,1,1,0)
    has(0x863bf5,'f30f51caf30f5ec8')
    has(0x86379f,'f30f5ed1')
    assert struct.unpack_from('<f',raw,rip(0x8637f0,7))[0]==1
    has(0x8637f7,'7253')
    has(0x863804,'41c6476401')
    has(0x863836,'4981c6f0200000')
    has(0x9cb8ca,'bff0200000')
    # Cuota, evento TransportReachedTarget, igualdad y liberación antes del evento de la oficina.
    has(0x9cd690,'443b64010c0f9ec0')
    has(0x9cd8ae,'488db860210000')
    has(0x159882,'bf60210000')
    has(0x159984,'48391f7520')
    has(0x159995,'49c7465000000000')
    has(0x159965,'480528210000')
    has(0x53f628,'41bd28210000')
    has(0x54ba5a,'4881c7682d0000')
    has(0x543295,'4c8ba3682d0000')
    table=rip(0x772e22,7)
    assert table+struct.unpack_from('<i',raw,table+4)[0]==0x772e32
    has(0x772e32,'4501e6')
    # El controlador crea una fila por índice de plantilla, incluso bajo una ley pendiente.
    has(0x9575aa,'410fbfd6')
    has(0x957e75,'448bb000020000')
    for site,increment in [(0x95774b,-2**31),(0x9577a9,-10),(0x957800,-1),
                           (0x95784b,2**31-1),(0x9578a1,10),(0x9578f7,1)]:
        width=3 if increment<0 else 2
        assert struct.unpack_from('<i',raw,site+width)[0]==increment


def check():
    index=json.loads((folder/'OriginalIndex.json').read_bytes())
    station=index['52376a5eead13785b84d727cda2cf4d2']
    fields={name:value for component,name,value in station['edges'] if component=='ShipmentRequest'}
    place=fields['Transport starting place selector']
    assert place.startswith('Entity name ')
    name=place[len('Entity name '):]
    flag,=[i for i,row in index.items() if row['name']==name and row['kind']=='Plantilla 2']
    transport=fields['Transport template']
    rate,=[v for c,k,v in index[transport]['edges'] if c=='OutpostTransport' and k=='Base movement speed']
    assert rate=='Rate 9000.0 · Time unit 1'
    assert index['8ffb94e81f64b189a64111dc31ce255a']['name']=='U: Incoming transports count'
    for event,trigger in [('f9a0bcb4b6848d91314ac7519c27ad09','ShipmentOrderedEventTrigger'),
                          ('8ffb94e81f64b189a64111dc31ce255a','OrderedShipmentReachedCityEventTrigger')]:
        assert any(text.startswith('kind '+trigger+' ·') for _,_,text in index[event]['edges'])
    worlds=(folder/'Trees/Worlds.js').read_bytes()
    prefix=b'const WORLDS='
    assert worlds.startswith(prefix) and worlds.endswith(b';')
    world,=[w for w in json.loads(worlds[len(prefix):-1]) if w['city']=='0d8ed6c5']
    assert world['layout']==world['id']=='45ebc3de'
    db=scenes.frost.db_open()
    db.row_factory=sqlite3.Row
    try:
        catalog=scenes.templates(db)
        row=db.execute("select * from resource where pack='scenes' and id=?",(world['id'],)).fetchone()
        assert row['sha']==world['sha']
        model=scenes.read_scene(row,scenes.entities.Codec(scenes.profile.schema()),catalog)
    finally:
        db.close()
    positions=spatial.hierarchy(model,catalog)
    start,=[x for x in model['items'].values() if x['kind']==2 and x['name']==name and x['template']==flag]
    mask,=[o['Scene variation mask'] for o,*_ in scenes.corpus.objects(model['scene'])
           if o['$type']=='EntityLayer' and o['Id']==start['layer']]
    assert len(world['variants'])==2 and all(mask & v['bit'] for v in world['variants'])
    city=world['center']['id']
    a,b=(positions[i][3][:3] for i in [start['guid'],city])
    line=math.hypot(a[0]-b[0],a[2]-b[2])
    assert math.isclose(line,9077.2772,abs_tol=0.0001)
    print('OK · Dos variantes · origen',start['guid'],'destino',city,'transporte',transport)
    contract()
    route=json.loads((folder/'TestCityRules.json').read_bytes())['shipment']
    assert (route['origin'],route['destination'],route['carrier'])==(start['guid'],city,transport)
    assert route['start']==a and route['end']==b
    assert (route['rate'],route['factor'],route['hour'])==(9000,1,25)
    assert route['arrived']=='8ffb94e81f64b189a64111dc31ce255a' and route['sent']=='f9a0bcb4b6848d91314ac7519c27ad09'
    assert route['counter']=='[Builders]Transport'
    for key,op in [('dc3dfed1e601b381f64a25cd3a53a8ea',0),(route['arrived'],1)]:
        assert ['Acción','effects',f"kind SetVariableEffect · is_global True · variable {route['counter']} · operator {op} · value kind ConstantIntegerExpression · value {op}"] in index[key]['edges']
    distance=math.dist(a,b)
    travel=distance*1440/(route['factor']*route['rate'])
    assert 1452<travel<1453
    print('OK · Segmento XYZ',distance,'· umbral 1 · minutos',travel,'· minuto entero',math.ceil(travel))
    print('OK · Orden única, 0/−10/−1/máximo/+10/+1, capacidad, referencia, aviso, contador +1, recursos y pasajeros · estático')


if __name__=='__main__':
    check()
