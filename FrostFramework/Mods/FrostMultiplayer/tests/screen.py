"""Verifica el registro y compone la pantalla de FrostMultiplayer sin publicarla."""
import ctypes as ct
from hashlib import sha256
import json
from pathlib import Path
import re
import struct
import subprocess
import sys
import tempfile
import zipfile
import zlib

source=Path(__file__).resolve().parents[3]
sys.path[:0]=[str(source/'AppEntry/tests'),str(source/'SDK'),str(source/'AppEntry')]
from test_auto import AutoMenuTests

app,framework,package=map(Path,sys.argv[1:])
repo=app/'Contents/Resources'
exe=app/'Contents/MacOS/Frostpunk'
if not __debug__:
    raise RuntimeError('Ejecutar con comprobaciones activadas')
assert sha256(framework.read_bytes()).hexdigest() in {
    '9c2f6bf5daef80a6d9534af21c067901af483758d87698b6c71f6a225fd22b89',
    '091370fff39a136b68f7f8b4acdf592f384e15eb46cf6763450c0ec5494b3bb0'}
assert sha256(package.read_bytes()).hexdigest() in {
    '618dc51eff664c6409508241a58b8b45b1f75ce78363edd8f1e230b90f0aecb4',
    '3b76c42d3a95d8f36d3dce55c2d1f791302b888b348d7322b269ff90e18bc6af'}


def registration():
    image=exe.read_bytes()
    assert sha256(image).hexdigest()=='1c239d4a3c61ec97bac3f1e624cf9353d5a119e6e4f491ea5b0a39cb2c92ec7a'
    def code(start,end):
        return subprocess.check_output(['xcrun','llvm-objdump','--arch=x86_64','-d','-C',
            '--no-show-raw-insn','--start-address='+hex(start),'--stop-address='+hex(end),exe],text=True)
    records={}
    name=number=None
    for line in code(0x1002ea042,0x1002ea380).splitlines():
        p=re.search(r'leaq.*%rsi\s+## (0x[0-9a-f]+)',line)
        if p:
            addr=int(p[1],16)-0x100000000
            name=image[addr:addr+64].split(b'\0')[0].decode('ascii')
        n=re.search(r'movl\s+\$(0x[0-9a-f]+), %esi',line)
        if n: number=int(n[1],16)
        factory=re.search(r'callq\s+(0x[0-9a-f]+).*::CreatePanel<([^>]+)>',line)
        if factory:
            assert name and number is not None and 0<=number<100 and number not in records
            records[number]=(name,factory[2],factory[1])
            name=number=None
    assert len(records)==15 and len(set(t for _,t,_ in records.values()))==14
    assert records[91]==('EXT_SCENARIOS_PANEL','FrostpunkUIMainMenuScenariosPanel','0x1002eb408')
    assert records[88][0]=='EXT_MAIN_MENU_PANEL'
    factory=code(0x1002eb408,0x1002eb7d0)
    assert all(k in factory for k in ('InitializeElement','InitializeInternal','0x70(%rbx,%r15,8)',
                                      '0xc8(%r14)','0x50(%r14)','*0x8(%rax)'))
    assert '$0x64, %r15' in code(0x1000f522e,0x1000f529e)
    assert '0x3c8(%rbx)' in code(0x1000f563c,0x1000f5a30)
    print('PASS 15 paneles de 14 tipos, registro, límite y pila')
    # Una posición vacía en una instancia no acredita un ID sin semántica.
    def literal(address):
        offset=address-0x100000000
        assert 0<=offset<len(image)-64
        return image[offset:offset+64].split(b'\0')[0].decode('ascii')
    values=struct.unpack_from('<101Q',image,0x176a770)
    assert values[-1]==0
    names=[literal(p) for p in values[:-1]]
    assert len(set(names))==100 and all(names)
    assert names[88]=='Main Menu Main' and names[91]=='Main Menu Scenarios'
    menu_ids={i for i,name in enumerate(names) if name.startswith('Main Menu ')}
    assert menu_ids==set(range(88,100)) and menu_ids<=records.keys()
    controller=code(0x1002ea380,0x1002ea790)
    opened=code(0x1002ed99c,0x1002edcc9)
    for address,key,slot in [(0x1015f24b2,'WATERMARK',0x468),(0x1015f24cb,'PRIVACY_POLICY',0x470),
                              (0x1015f24da,'SUPPORT',0x478)]:
        assert literal(address)==key and hex(address) in controller
        assert hex(slot)+'(%rbx)' in controller and hex(slot)+'(%rbx)' in opened
    assert literal(0x1015e9bd4)=='FADE_IN' and literal(0x1015e9be6)=='FADE_OUT'
    for marker in ('## 0x1015e9bd4','## 0x1015e9be6','$0x58, %r14d','::SetEnable','::ApplyRecipePreset'):
        assert opened.count(marker)==3,marker
    assert 'FocusOnPositionMarker' in opened and '$0x60, %r12' in opened
    print('PASS 100 nombres de eUIPanel, 12 de menú ocupados, transición de versión, privacidad y asistencia')
    # Evidencia local vinculada al SHA del ejecutable. Las posiciones son
    # virtuales de la imagen sin slide y se usan únicamente para leer el archivo.
    def method(vptr,offset):
        return struct.unpack_from('<Q',image,vptr+offset-0x100000000)[0]
    base,scenario=0x1018ef280,0x101882490
    assert method(base,0x170)==0x100bf7180 and method(base,0x180)==0x100bf74c2
    assert method(scenario,0x8)==0x10086f1f0 and method(scenario,0x168)==0x10086f218
    assert method(base,0xf8)==method(scenario,0xf8)==0x100bf744a
    assert method(base,0x100)==method(scenario,0x100)==0x100bf7320
    assert [hex(n) for n in range(0,0x188,8) if method(base,n)!=method(scenario,n)]==[
        '0x0','0x8','0x108','0x118','0x168','0x170','0x178','0x180']
    assert 'operator delete(void*)' in code(0x10086f1f0,0x10086f218)
    init=code(0x1000199f0,0x100019ada)
    assert all(x in init for x in ('SafePtr<UIElement>::Set','UIUtility::InitializeAllButtons',
                                   'UIElement::SetVisible','*0x170(%rax)'))
    menu=code(0x100bf7180,0x100bf7218)
    assert all(x in menu for x in ('0x1015d991d','$0x181, %ecx','UIUtility::InitializeButton',
                                   '$0x14, %esi','RegisterLogicKeyCallback'))
    assert image[0x15d991d:0x15d9929]==b'BACK_BUTTON\0'
    for start,end in [(0x100bf74c2,0x100bf74ce),(0x100bf76a0,0x100bf76d2)]:
        assert 'FrostpunkUIPanelControllerBase::Close(bool)' in code(start,end)
    closed=code(0x1000f5f5a,0x1000f612b)
    assert all(x in closed for x in ('0x50(%rax)','0x3c8(%rbx)','0x3d0(%rbx)',
                                     '*0xf8(%rcx)','RemoveAllActions','SetVisible'))
    release=code(0x1000f5166,0x1000f522e)
    assert all(x in release for x in ('::Release()','::CloseAllPanels()','::RemoveAllScreens(bool)'))
    destroy=code(0x1000f4b40,0x1000f4bf6)
    assert all(x in destroy for x in ('$0x388, %r14d','*0x8(%rax)','$-0x8, %r14',
                                      '$0x68, %r14','SafePtr<UIElement>::~SafePtr'))
    print('PASS menú base, Volver, cierre, pila y destrucción de los propietarios')
    gameplay=code(0x1003303c0,0x100332ae8).splitlines()
    ids=[]
    for i,line in enumerate(gameplay):
        if 'callq' not in line or '::CreatePanel<' not in line: continue
        chunk='\n'.join(gameplay[i-5:i])
        args=re.findall(r'movl\s+\$(0x[0-9a-f]+), %esi',chunk)
        if not args: assert re.search(r'xorl\s+%esi, %esi',chunk)
        ids.append(int(args[-1],16) if args else 0)
    assert len(set(ids))==len(ids)==84
    assert set(ids)&records.keys()=={3,63,81}
    assert [names[i] for i in sorted(set(range(100))-set(ids)-records.keys())]==[
        'Gameover','Resources side','World map access','In-game menu credits']
    init=code(0x1000f4bf6,0x1000f4e98)
    assert all(x in init for x in ('0x30(%r14)','0x38(%r14)','UIScreen::InitScreen',
        'UIElement::AddChild','Game::AppendUIScreen'))
    assert '0x2f0' in code(0x100ed0b90,0x100ed0ba1) and '0x2f0' in release
    assert 'SafePtrRoot::SafePtrNode::AddRef' in code(0x100d8c9a0,0x100d8ca58)
    assert 'SafePtrRoot::SafePtrNode::ReleaseRef' in code(0x100d8c910,0x100d8c994)
    assert method(0x101921488,-8)==0x101921930
    print('PASS 84 altas en partida, 3 compartidas, UIScreen, AddChild y SafePtr de la pila')
    return records


def probe(folder,root,screen,registered,pages):
    # Memoria simulada con nombres y relaciones derivados de los recursos reales.
    script=folder/'probe.c'
    script.write_text('#include "FrostUIScreenController.h"\nint scan(FFMenuReader r,intptr_t s,const char *name,int *id)'
                      '{return FFScreenProbe(r,NULL,s,name,id);}\n'
                      'int active(FFMenuReader r,intptr_t s,int id) {'
                      'FFScreenProfile main={88,0x1017f2020,0x1017f21a8,"EXT_MAIN_MENU_PANEL"};'
                      'FFScreenProfile panel={id,0x101882490,0x101882618,"EXT_SCENARIOS_PANEL"};'
                      'return FFScreenActive(r,NULL,s,id==88?&main:&panel);}\n')
    with script.open('a') as out:
        out.write('int inspect(FFMenuReader r,intptr_t s,const char *name,int id,int top) {'
                  'FFScreenProfile p={id,0x104000100,0x104000300,name};'
                  'return FFScreenInspect(r,NULL,s,&p,top);}\n')
    with script.open('a') as out:
        out.write('#include "FrostUIScreenHost.h"\n'
                  'static FFScreenHost host;\n'
                  'int dispatch(FFMenuReader r,FFHostVisible v,intptr_t s,const char *name,int event) {'
                  'return FFHostDispatch(&host,r,v,NULL,s,name,event)?1+host.phase:0;}\n')
        out.write('uintptr_t page(FFMenuReader r,intptr_t s,const char *name) {'
                  'uintptr_t p=0; return FFHostFindPage(&host,r,NULL,s,name,&p)?p:0;}\n')
    lib=folder/'probe.dylib'
    subprocess.run(['/usr/bin/clang','-arch','x86_64','-std=c11','-Wall','-Wextra','-Werror',
                    '-I',source/'SDK','-I',source/'AppEntry/Native','-c',script,'-o',folder/'probe.o'],check=True)
    subprocess.run(['/usr/bin/clang','-dynamiclib','-Wall','-Wextra','-Werror','-I',source/'SDK',
                    '-I',source/'AppEntry/Native',script,'-o',lib],check=True)
    reader=ct.CFUNCTYPE(ct.c_bool,ct.c_void_p,ct.c_uint64,ct.c_void_p,ct.c_size_t)
    library=ct.CDLL(str(lib))
    inspect=library.inspect
    inspect.argtypes=[reader,ct.c_int64,ct.c_char_p,ct.c_int,ct.c_int]
    inspect.restype=ct.c_int
    active=library.active
    active.argtypes=[reader,ct.c_int64,ct.c_int]
    active.restype=ct.c_int
    scan=library.scan
    scan.argtypes=[reader,ct.c_int64,ct.c_char_p,ct.POINTER(ct.c_int)]
    scan.restype=ct.c_int
    test=AutoMenuTests()
    test.fixture()
    put=test.put
    def typed(ptr,vptr,ti):
        put(ptr,'<Q',vptr+test.slide)
        put(vptr+test.slide-16,'<QQ',0,ti+test.slide)
    scene=0x600000
    put(test.controller+0x38,'<Q',scene-8)
    put(scene-8,'<Q',scene)
    typed(scene,0x1019057c0,0x101906018)
    siblings=[x['name'] for x in root['recipes'] if x['depth']==1]
    children=[scene+(i+1)*4096 for i in range(len(siblings))]
    put(scene+0x220,'<QQ',children[0],children[-1])
    for i,(name,ptr) in enumerate(zip(siblings,children)):
        typed(ptr,0x1019057c0,0x101906018)
        put(ptr+0x230,'<QQQ',scene,children[i-1] if i else 0,children[i+1] if i+1<len(children) else 0)
        put(ptr+0x1d8,'<Q',ptr+0x500)
        put(ptr+0x500,'64s',name.encode())
    slots=[0]*100
    def add(number,name):
        ptr=test.panel if number==88 else 0x900000+number*4096
        if number==91: typed(ptr,0x101882490,0x101882618)
        slots[number]=ptr
        put(ptr+0xc8,'<i',number)
        put(ptr+0x50,'<Q',test.controller)
        put(ptr+0xa8,'<Q',ptr+0x500)
        put(ptr+0x500,'<Q',children[siblings.index(name)])
        put(test.controller+0x70,'<100Q',*slots)
    for number,(name,_,_) in registered.items():
        add(number,name)
    def memory_reader(unstable=False):
        seen=0
        def read(_,address,target,count):
            nonlocal seen
            if unstable and address==test.controller+0x70:
                seen+=1
                if seen==2: return False
            for base,data in test.memory.items():
                offset=address-base
                if 0<=offset<=len(data)-count:
                    ct.memmove(target,data[offset:offset+count],count)
                    return True
            return False
        return reader(read)
    def observe(expected,owner=-1,unstable=False):
        actual=ct.c_int(-2)
        state=scan(memory_reader(unstable),test.slide,screen.element.encode(),ct.byref(actual))
        assert (state,actual.value)==(expected,owner),(state,actual.value,expected,owner)
    target=children[siblings.index(screen.element)]
    observe(2)
    put(0x102dbb4a0+test.slide,'<Q',scene-32)
    put(scene-32,'<Q',test.controller)
    def top(id):
        return active(memory_reader(),test.slide,id)
    assert top(88) and not top(91) and not top(100) and not top(-1)
    put(test.stack,'<ii',88,91)
    put(test.controller+0x3d0,'<i',2)
    put(slots[91]+0x30,'<B',1)
    assert top(91) and not top(88)
    observe(0)
    put(slots[91]+0x50,'<Q',0)
    assert not top(91)
    put(slots[91]+0x50,'<Q',test.controller)
    put(slots[91]+0x30,'<B',0)
    assert not top(91)
    put(test.controller+0x3d0,'<i',1)
    assert top(88) and not top(91)
    print('PASS 88 → 91 → 88, propietario ajeno, cierre y límites')
    observe(0,unstable=True)
    put(target+0x500,'64s',b'ANOTHER')
    observe(1)
    put(target+0x500,'64s',screen.element.encode())
    # El registro de FrostUI trabaja con una raíz sin propietario eUIPanel.
    # No se asigna ni siquiera un ID de prueba durante este recorrido.
    native=0x720000
    put(test.controller+0x30,'<Q',native-8)
    put(native-8,'<Q',native)
    typed(native,0x101921488,0x101921930)
    put(scene+0x230,'<Q',native)
    main=children[siblings.index('EXT_MAIN_MENU_PANEL')]
    put(main+0x270,'<IB',9,0)
    put(target+0x270,'<IB',8,0)
    lookup=library.page
    lookup.argtypes=[reader,ct.c_int64,ct.c_char_p]
    lookup.restype=ct.c_uint64
    children_private=[native+0x1000*(i+1) for i in range(len(pages))]
    put(target+0x220,'<QQ',children_private[0],children_private[-1])
    for i,(entry,ptr) in enumerate(zip(pages,children_private)):
        typed(ptr,0x1019057c0,0x101906018)
        put(ptr+0x230,'<QQQ',target,children_private[i-1] if i else 0,
            children_private[i+1] if i+1<len(pages) else 0)
        put(ptr+0x1d8,'<Q',ptr+0x500)
        put(ptr+0x500,'64s',entry['name'].encode())
    saved=test.memory[test.controller+0x70]
    visible=ct.CFUNCTYPE(ct.c_bool,ct.c_void_p,ct.c_uint64,ct.c_bool)
    dispatch=library.dispatch
    dispatch.argtypes=[reader,visible,ct.c_int64,ct.c_char_p,ct.c_int]
    moves=[]
    blocked=set()
    @visible
    def show(_,node,state):
        moves.append((node,state))
        if node in blocked or node not in (main,target): return False
        put(node+0x270,'<IB',8+state,0)
        return True
    def event(action,expected,unstable=False,key=screen.element):
        actual=dispatch(memory_reader(unstable),show,test.slide,key.encode(),action)
        assert actual==expected,(action,expected,actual,moves)
        assert test.memory[test.controller+0x70]==saved
    put(children_private[0]+0x500,'64s',b'NOT_FFMP')
    event(0,0)
    put(children_private[0]+0x500,'64s',pages[0]['name'].encode())
    event(0,0,True)
    event(0,2)
    event(0,0)
    event(1,0,key='EXT_OTHER_PANEL')
    blocked.add(target)
    event(1,0)
    assert moves==[(main,False),(target,True),(main,True)]
    blocked.clear()
    assert not lookup(memory_reader(),test.slide,b'FFMP_BOARD')
    event(1,3)
    for entry,ptr in zip(pages,children_private):
        assert lookup(memory_reader(),test.slide,entry['name'].encode())==ptr
    assert not lookup(memory_reader(),test.slide,b'FFMP_LOBBY_BUTTON')
    put(children_private[0]+0x500,'64s',pages[1]['name'].encode())
    assert not lookup(memory_reader(),test.slide,b'FFMP_BOARD')
    put(children_private[0]+0x500,'64s',pages[0]['name'].encode())
    event(1,0)
    event(2,4)
    event(4,0)
    event(7,3)
    event(2,4)
    put(test.stack,'<ii',88,91)
    put(test.controller+0x3d0,'<i',2)
    put(slots[91]+0x30,'<B',1)
    event(3,5)
    event(4,0)
    put(test.controller+0x3d0,'<i',1)
    put(slots[91]+0x30,'<B',0)
    event(4,3)
    put(scene+0x230,'<Q',0)
    event(5,0)
    put(scene+0x230,'<Q',native)
    blocked.add(main)
    event(5,0)
    blocked.clear()
    event(5,2)
    event(5,0)
    event(6,1)
    assert all(ptr in (main,target) for ptr,_ in moves)
    assert test.memory[main+0x270]==struct.pack('<IB',9,0)
    assert test.memory[target+0x270]==struct.pack('<IB',8,0)
    print('PASS registro FrostUI, apertura, cancelación, 88 → 91 → 88, retorno, recuperación y baja sin tocar 100 posiciones')
    free=[i for i in range(100) if not slots[i]]
    # Dos propietarios ficticios solo para probar ambigüedad. Ninguna reserva.
    # Perfil solo del banco, sin eUIPanel elegido en el producto.
    fid=free[0]
    def phase(top,expected,unstable=False):
        actual=inspect(memory_reader(unstable),test.slide,screen.element.encode(),fid,top)
        assert actual==expected,(top,actual,expected)
    phase(88,0)
    add(fid,screen.element)
    saved=test.memory[test.controller+0x70]
    event(0,0)
    observe(3,fid)
    def stack(*ids):
        put(test.stack,'<'+str(len(ids))+'i',*ids)
        put(test.controller+0x3d0,'<i',len(ids))
    put(slots[fid]+0x30,'<B',0)
    phase(88,0)
    typed(slots[fid],0x104000100,0x104000300)
    phase(88,1)
    phase(88,0,unstable=True)
    stack(88,fid)
    phase(fid,0)
    put(slots[fid]+0x30,'<B',1)
    phase(fid,2)
    phase(88,0)
    stack(88,91,fid)
    phase(fid,0)
    stack(88,fid,91)
    put(slots[91]+0x30,'<B',1)
    phase(91,3)
    phase(fid,0)
    stack(88,fid)
    put(slots[91]+0x30,'<B',0)
    phase(fid,2)
    put(slots[fid]+0x30,'<B',0)
    phase(fid,0)
    stack(88)
    phase(88,1)
    put(scene-32,'<Q',0)
    phase(88,0)
    put(scene-32,'<Q',test.controller)
    put(slots[fid]+0x500,'<Q',0)
    phase(88,0)
    put(slots[fid]+0x500,'<Q',target)
    print('PASS 88 → FFMP → 91 → FFMP → 88, cambio de tabla, tipo incorrecto y liberación simulada')
    add(free[1],screen.element)
    phase(88,0)
    observe(0)
    print('PASS raíz ausente, sin controlador, cambio de registro, propietario simulado y ambigüedad')


def verify(folder,records):
    import frost_ui_screens as f
    from resource_names import template_layout
    with zipfile.ZipFile(package) as z:
        menu=json.loads(z.read('FrostMultiplayer/mod.json'))['mainMenu']
        menu=f.ui.frost_ui.bind(menu,z.read('FrostMultiplayer/mod.dylib'))
    screen=f.Screen('FFMP','MODES')
    assert screen.element not in {x[0] for x in records.values()}
    def unpack(pair):
        data,index=pair
        assert index[:3]==f.ui.HEADER and len(index)==11+struct.unpack_from('<Q',index,3)[0]*f.ui.ROW.size
        pos=0
        items={}
        for key,size,n,at,flag in f.ui.ROW.iter_unpack(index[11:]):
            assert at==pos and flag==1 and key not in items
            items[key]=zlib.decompress(data[at:at+size],31)
            assert len(items[key])==n
            pos+=size
        assert len(data)==pos
        return items
    baseline=unpack(f.ui.compile_menu(repo,[menu]))
    pair=f.compile_screen(repo,[menu],screen)
    assert pair==f.compile_screen(repo,[menu],screen)
    out=unpack(pair)
    assert len(out)==6
    for key in (0x27f609fb,0x4172fc94): assert out[key]==baseline[key]
    stock=f.archive.read_index(repo/'templates.idx')
    original=f.read_one(stock,f.ROOT,f.ROOT_HASH)
    original_info=f.read_one(stock,f.INFO,f.INFO_HASH)
    root=f.parse(out[f.resource_id(f.ROOT)])
    main=f.parse(out[f.ui.PANEL])
    private=f.parse(out[screen.key])
    external=f.ui.find(root,'FRAME/'+screen.element)
    assert f.value(external,'Hidden') and f.value(external,'Recipe template')==screen.path
    assert f.value(external,'Sub recipe name')=='FRAME'
    assert private['guid_raw']==screen.guid.hex()
    assert {x['name'] for x in main['recipes'] if x['depth']==1 and x['name'].startswith('FFMP_')}=={'FFMP_LOBBY_BUTTON','FFMP_INK'}
    pages=[x for x in private['recipes'] if x['depth']==1]
    assert {x['name'] for x in pages}=={'FFMP_'+n for n in [*menu['pages'],'BOARD']}
    assert [x['name'] for x in pages if not f.value(x,'Hidden')]==['FFMP_MODES']
    assert len([x for x in private['recipes'] if x['class_name']=='UITextInputRecipe'])==3
    assert all(x['name']!='INK_PANEL' for x in private['recipes'])
    # Comparar todos los descendientes, textos, eventos, imágenes y presets
    # de las cinco páginas con los del ZIP, salvo la selección inicial y su Volver.
    before=f.parse(baseline[f.ui.PANEL])
    initial=f.ui.find(private,'FRAME/FFMP_MODES')
    initial['properties']['Hidden']['value']=True
    back=f.ui.find(private,'FRAME/FFMP_MODES/BACK_BUTTON')
    assert sum(x['name']=='BACK_BUTTON' for x in private['recipes'])==1
    assert back['class_name']=='UIButtonRecipe' and not f.value(back,'Hidden')
    back['name']='FF_BACK'
    def branches(tree):
        from copy import deepcopy
        result=deepcopy(tree)
        keep={x['offset'] for x in result['recipes'] if x['depth']==0 or
              x['path'].split('/')[1] in {node['name'] for node in pages}}
        result['recipes']=[x for x in result['recipes'] if x['offset'] in keep]
        result['presets']=[x for x in result['presets'] if x['owner_offset'] in keep|{result['screen']['offset']}]
        result['guid_raw']=screen.guid.hex()
        return f.serialize(result)
    assert f.serialize(private)==branches(before)
    probe(folder,root,screen,records,pages)
    def reject(fn,*args):
        try:fn(*args)
        except ValueError:return
        raise AssertionError('Se aceptó una colisión o una entrada inválida')
    reject(f.attach_screen,root,screen)
    reject(f.compile_screen,repo,[menu,menu],screen)
    reject(f.Screen,'../F','MODES')
    reject(f.split_panel,main,menu,screen)
    conflict=f.parse(baseline[f.ui.PANEL])
    f.ui.find(conflict,'FRAME/FFMP_HOME/FF_BACK')['name']='BACK_BUTTON'
    reject(f.split_panel,conflict,menu,screen)
    root['recipes'].remove(external)
    root['presets']=[p for p in root['presets'] if p['owner_offset']!=external['offset']]
    assert f.serialize(root)==original
    info=out[f.resource_id(f.INFO)]
    reject(f.extend_catalog,info,screen)
    names,positions,_,folders=template_layout(info)
    assert list(positions)==sorted(positions,key=lambda key:int.from_bytes(key,'little'))
    at=folders[f.FOLDER][0]
    count,=f.U32.unpack_from(info,at)
    ids=[k for k, in struct.iter_unpack('16s',info[at+4:at+4+16*count])]
    assert ids==sorted(ids,key=lambda k:names[k]['name'])
    cut=at+4+ids.index(screen.guid)*16
    begin=positions[screen.guid]
    restored=(info[:4]+f.U32.pack(len(names)-1)+info[8:begin]+info[info.index(0,begin)+21:at]+
              f.U32.pack(count-1)+info[at+4:cut]+info[cut+16:])
    assert restored==original_info
    print('PASS 5 páginas, 3 campos, composición aislada, colisiones y reversión exacta')
    print(json.dumps(dict(path=screen.path,key=hex(screen.key),guid=screen.guid.hex(),
                          entries=len(names),bytes=len(out[screen.key]),candidate=sha256(b''.join(pair)).hexdigest(),
                          occupied=records),indent=2))


with tempfile.TemporaryDirectory(prefix='ff-screen-') as tmp:
    folder=Path(tmp)
    # Solo los códecs de la entrega verificada. El compilador es el del árbol activo.
    with zipfile.ZipFile(framework) as z:
        for name in ('recipe_reader.py','recipe_roundtrip.py','frost_ids.py'):
            (folder/name).write_bytes(z.read('FrostFramework/Developer/AppEntry/'+name))
    sys.path.append(str(folder))
    verify(folder,registration())
