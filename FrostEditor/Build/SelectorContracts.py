"""Verificación estática de los selectores y receptores del ejecutable original 381A9DB7.

Requires external analysis helpers and Capstone. Reads the file without loading the image.
Solo genera identificadores y referencias para el compilador de recetas.
"""
import json, os, re, sys, hashlib
from pathlib import Path
src=Path(__file__).resolve().parents[1]
sys.path[:0]=[str(src/'Readers'),os.environ['FROST_ANALYSIS_TOOLS']]
import selection, static_engine, frost

def registry(image, start, table):
    rec,body=image.body(start)
    chunks=body.split('UniquePtr<FrostpunkUISelectionSubPanel>::Set(')
    assert len(chunks)==len(table)+1
    entries={}
    for chunk in chunks[:-1]:
        name,=re.findall(r"; '([A-Z_]+SUBPANEL[A-Z_]*)'",chunk)
        route=name.removesuffix('_SUBPANEL')
        # El índice se multiplica por el tamaño de UniquePtr. Los dos
        # constructores en línea escriben la vtable de la clase derivada.
        delta=re.findall(r'(?:mov\s+(?:r1[25]d|eax), |add\s+r1[23], |sub\s+r12, )(-?0x[0-9a-f]+|8)\s*$',chunk,re.M)
        assert len(delta)<=1,(route,delta)
        offset=abs(int(delta[0],0)) if delta else 0
        assert offset%8==0 and route==table[offset//8],(route,offset)
        owners=re.findall(r'; (FrostpunkUI\w+)::\1\(UIElement\*\)',chunk)
        inline=re.findall(r'; vtable for (FrostpunkUI\w+)',chunk)
        owner,=inline or owners
        site,=[v['site'] for v in rec['references'] if v['symbol']==repr(name)]
        entries[route]=dict(slot=offset//8,owner=owner,site=site,world=table is selection.WORLD)
    assert set(entries)==set(table)
    return entries

# En estas funciones el elemento se fabrica a partir de una subreceta,
# una columna o una constante NameString. Se coteja el sitio del receptor.
DYNAMIC={
    0x100488e59:'BUTTON_TAB',0x1003a52cf:'TAB_BUTTON',0x100870b81:'BLUEPRINT_ENTRY',
    0x100adb327:'STEAM_LEVEL_BUTTON',0x100adaf78:'BUTTON_ACTIVATE',
    0x100786027:'ITEM',0x1004c2817:'IMPROVEMENT_BUTTON',0x1007a1e5d:'IMPROVEMENT_BUTTON',
}
def receivers(image,owners):
    out={}
    for addr,t,symbol in image.symbol_rows:
        owner=symbol.split('::')[0]
        if t not in ('T','t') or owner not in owners:continue
        rec,_=image.body(addr)
        refs=rec['references']
        for ref in refs:
            match=re.fullmatch(r'(FrostpunkUI\w+)::(\w+)\(UIAdditionalEventInfo\*\)',ref['symbol'])
            if not match or match[1]!=owner:continue
            site=int(ref['site'],16)
            call=next((e for e in rec['edges'] if int(e['site'],16)>site),None)
            if not call or call['target'] not in ('0x1002e2bf6','0x100c35fb0','0x100e146c0'):continue
            if site in DYNAMIC:
                key=DYNAMIC[site]
            else:
                literals=[x for x in refs if x['symbol'].startswith("'") and int(x['site'],16)<site]
                if not literals or site-int(literals[-1]['site'],16)>200:continue
                key=literals[-1]['symbol'][1:-1]
                if not re.fullmatch('[A-Z_0-9]+',key):continue
            handler,_=image.body(int(ref['target'],16))
            calls=[]
            for e in handler['edges']:
                desc=e['symbol']
                if not desc.startswith('Frostpunk') or '::' not in desc:continue
                dest=desc.split('(')[0]
                if dest not in calls:calls.append(dest)
            out.setdefault(owner,{}).setdefault(key,[]).append(dict(
                method=match[2],address=ref['target'],site=ref['site'],receiver=call['site'],calls=calls))
    return out

def initialization(image):
    # SafePtr a UIButton sin callback en esta sobrecarga. No equivale a una acción de usuario.
    result={}
    for address,literal,site in [
        (0x100343910,'SINGLE_BUTTON_RIGOR',0x100343943),
        (0x10086ff70,'RESOURCE_CHECK_MESSAGE',0x1008700b1),
        (0x1008e4470,'BUTTON',0x1008e4580)]:
        record,_=image.body(address)
        cls=image.describe(address).split('::')[0]
        last=[r for r in record['references'] if r['symbol'].startswith("'") and int(r['site'],16)<site][-1]
        assert last['symbol']==repr(literal)
        assert any(e['site']==hex(site) and e['target']=='0x1002e2c57' for e in record['edges'])
        result[cls]={literal:dict(owner=cls,site=hex(site),literal=last['site'])}
    # Vtable colocada por SelectedCitizensDetailsControl::CreationFunc, 0x10083ba3a.
    assert image.read(0x10187b848,8*135).find((0x10083718a).to_bytes(8,'little')) in range(0,8*135,8)
    assert 'FrostpunkUICitizensDetailsControl::OnInstantiation' in image.describe(0x10083718a)
    return result

def main():
    image=static_engine.Image()
    current=Path(os.environ['FROSTPUNK_APP'])/'Contents/MacOS/Frostpunk'
    raw=current.read_bytes()
    assert hashlib.sha256(raw).hexdigest() in (frost.EXECUTABLE,static_engine.EXPECTED)
    for sec in image.sections:
        if sec['section'] in ('__text','__cstring'):
            region=slice(sec['offset'],sec['offset']+sec['size'])
            assert raw[region]==image.blob[region]
    registry_data=registry(image,0x10062a810,selection.CITY)|registry(image,0x10095aab0,selection.WORLD)
    owners={r['owner'] for r in registry_data.values()}
    owners.update(s.split('::')[0] for _,t,s in image.symbol_rows if re.match(r'^FrostpunkUI\w+Control::',s))
    owners.update(('FrostpunkUIScrollBar','FrostpunkUIEntityListTable','FrostpunkUIWorldMapSelectionPanel'))
    bindings=receivers(image,owners)
    for name,key in [('BuildingHeaderControl','BUTTON_TURN_OFF'),('GeneratorSelection','STEAM_LEVEL_BUTTON'),
                     ('ExpeditionSiteSelection','BUILD_OUTPOST_BUTTON'),('PlaceForCitizensControl','BUTTON_PLUS'),
                     ('ProductionControl','BLUEPRINT_ENTRY'),('ScrollBar','SCROLL_DECREASE_BUTTON')]:
        assert key in bindings['FrostpunkUI'+name],(name,key)
    print(len(registry_data),'ranuras',sum(len(v) for v in bindings.values()),'pares clase y control')
    profile=dict(image=static_engine.EXPECTED,registry=registry_data,bindings=bindings,initializers=initialization(image))
    output=Path(sys.argv[1]) if len(sys.argv)>1 else src/'Build/SelectorContracts.json'
    output.write_text(json.dumps(profile,ensure_ascii=False,sort_keys=True,indent=2)+'\n')

if __name__=='__main__':main()
