"""Ejercita las dos entregas reales en una instalación temporal y exporta el árbol simulado."""
from unittest.mock import patch
import hashlib
import json
from pathlib import Path
import plistlib
import struct
import subprocess
import sys
import tempfile
import zipfile
import zlib

game,framework,package,out=[Path(x).resolve() for x in sys.argv[1:5]]
class Writer:
    @staticmethod
    def write_bytes(p,data):
        with p.open('xb') as f:
            f.write(data)
        p.chmod(0o600)


def fixture(t,scenario=False,city=False,prefix=''):
    objects={}
    paths={}
    types={'UITextInputRecipe':(0x10190d5c0,0x10190d9f0),'UILayoutRecipe':(0x1019277e8,0x101927c00),'UITextRecipe':(0x101902be0,0x101903010),'UIElementRecipe':(0x1019057c0,0x101906018),
           'UITemplateViewRecipe':(0x101905be8,0x101906050),'UIButtonRecipe':(0x10190f728,0x10190fb40),
           'UIPictureRecipe':(0x10191a270,0x10191a688)}
    rows=t['recipes']
    ids={x['offset']:(0x8000000 if city else 0x5000000 if scenario else 0xd00000)+n*0x1000 for n,x in enumerate(rows)}
    def setmem(ptr,fmt,*args):
        objects[str(ptr)]=struct.pack('<'+fmt,*args)
    if not scenario and not city:
        setmem(0x9500a8,'Q',0xcf0000)
        setmem(0xcf0000,'Q',0xd00000)
        # Reproducir la relación de la plantilla exterior con el panel 88.
        entries=menu_templates.ROW.iter_unpack((game/'templates.idx').read_bytes()[11:])
        _,size,length,offset,flag=next(x for x in entries if x[0]==0x8c39d5fb)
        with (game/'templates.dat').open('rb') as f:
            f.seek(offset)
            raw=zlib.decompressobj(31).decompress(f.read(size),length+1)
        assert hashlib.sha256(raw).hexdigest()=='35c5c7e2402ad10deccf283e7583817fc73ad891ae106c11efa8780afdecb573'
        frame=[x for x in parse(raw)['recipes'] if x['depth']==1]
        parent=0x4000000
        siblings=[0xd00000 if x['name']=='EXT_MAIN_MENU_PANEL' else parent+(i+1)*4096 for i,x in enumerate(frame)]
        setmem(parent+0x220,'Q',siblings[0])
        setmem(parent+0x228,'Q',siblings[-1])
        for i,(p,x) in enumerate(zip(siblings,frame)):
            setmem(p+0x230,'QQQ',parent,siblings[i-1] if i else 0,siblings[i+1] if i+1<len(frame) else 0)
            if p==0xd00000: continue
            setmem(p+0x1d8,'Q',p+0x500)
            objects[str(p+0x500)]=x['name'].encode()+bytes(32)
            if x['name'] not in ('TERMS_CONTAINER','BACKGROUND','WATERMARK'): continue
            paths['SCREEN/'+x['name']]=p
            vp,ti=types[x['class_name']]
            setmem(p,'Q',vp)
            setmem(vp-16,'QQ',0,ti)
            setmem(p+0x270,'I',8 if value(x,'Hidden') else 9)
            setmem(p+0x274,'B',0)
    for x in rows:
        if not scenario and not city and x['depth']>2 and not x['path'].startswith('FRAME/FFMP_BOARD/'): continue
        ptr=ids[x['offset']]
        children=[ids[c['offset']] for c in rows if c['parent_offset']==x['offset']]
        setmem(ptr+0x220,'Q',children[0] if children else 0)
        setmem(ptr+0x228,'Q',children[-1] if children else 0)
        for i,child in enumerate(children):
            setmem(child+0x230,'QQQ',ptr,children[i-1] if i else 0,children[i+1] if i+1<len(children) else 0)
        vp,ti=types.get(x['class_name'],(0,0))
        # UITextRecipe::CreateDefaultUIElementWithoutChildren, 1.6.1 macOS.
        if x['class_name']=='UITextRecipe' and (value(x,'Wrap text') or value(x,'Line breaking')):
            vp,ti=0x1019268e0,0x101926d10
        if x['class_name']=='UIExternRecipe' and x['name']=='EXT_RESOURCES_PANEL':
            vp,ti=types['UIElementRecipe']
        if x['class_name']=='UITextInputRecipe':
            setmem(ptr+0x678,'Qii',ptr+0x800,0,value(x,'Max input length'))
            setmem(ptr+0x688,'i',0)
            setmem(ptr+0x800,'H',0)
        if value(x,'Class name')=='FrostpunkUISlider':
            vp,ti=0x101791da8,0x1017921c0
            setmem(ptr+0x314,'iii',*([1,0,3] if '/MAIN_DIFFICULTY_SLIDER/' in x['path'] else [0,0,0]))
        if vp:
            setmem(ptr,'Q',vp)
            setmem(vp-16,'QQ',0,ti)
        name='EXT_MAIN_MENU_PANEL' if x['depth']==0 else x['name'] or ''
        setmem(ptr+0x1d8,'Q',ptr+0x500)
        objects[str(ptr+0x500)]=name.encode()+bytes(32)
        props=x['properties']
        flags=8+int(not props['Hidden']['value'])+512*int(props.get('Bi-state',{}).get('value',False))
        setmem(ptr+0x270,'I',flags)
        setmem(ptr+0x274,'B',0)
        paths[x['path']]=ptr
    if city:
        setmem(0x806ca8,'Q',0x7f00000)
        setmem(0x7f00000,'Q',paths['FRAME/HUD/TOP/EXT_RESOURCES_PANEL'])
        (out/(prefix+'hud.plist')).write_bytes(plistlib.dumps(objects))
        (out/(prefix+'hud_paths.plist')).write_bytes(plistlib.dumps(paths))
        return
    if scenario:
        for field,key in [(0xf0,'SCENARIO_TITLE'),(0xe8,'SCENARIO_DETAILS'),(0xe0,'SCENARIO_CUSTOMISATION'),
                          (0xf8,'PICTURE_PARENT'),(0x110,'START_BUTTON'),(0x138,'SCENARIOS_ARROW_LEFT'),
                          (0x140,'SCENARIOS_ARROW_RIGHT'),(0x158,'IRON_MAN_MODE_BUTTON'),(0x148,'MAIN_DIFFICULTY_SLIDER/SLIDER')]:
            setmem(0x960000+field,'Q',0x4900000+field)
            setmem(0x4900000+field,'Q',paths[menu_templates.find(t,key)['path']])
        (out/'scenario.plist').write_bytes(plistlib.dumps(objects))
        (out/'scenario_paths.plist').write_bytes(plistlib.dumps(paths))
        return
    (out/'widgets.plist').write_bytes(plistlib.dumps(objects))
    (out/'paths.plist').write_bytes(plistlib.dumps(paths))


with tempfile.TemporaryDirectory() as work:
    root=Path(work).resolve()
    fw=root/'FrostFramework'
    subprocess.run(['/usr/bin/unzip','-qq',framework,'-d',root],check=True)
    # FrostFramework creates these directories during installation.
    for folder in ('Runtime','Logs','Repository'):
        (fw/folder).mkdir(mode=0o700,exist_ok=True)
    repo=fw/'Repository'
    base=root/'Frostpunk.app/Contents/Resources'
    base.parent.mkdir(parents=True)
    base.symlink_to(game,target_is_directory=True)
    for ext in ('.idx','.dat'):
        for name in ('templates','textures-s3'):
            (repo/(name+ext)).symlink_to(base/(name+ext))
    sys.path.insert(0,str(fw/'Developer/AppEntry'))
    import integration,mods,menu_resources,menu_templates
    from recipe_reader import parse,value
    from recipe_roundtrip import serialize
    if json.loads((fw/'Developer/AppEntry/Manifest.json').read_bytes()).get('localBuild'):
        import manage
        paths=integration.paths_for_game(root)
        paths.runtime.mkdir(mode=0o700,parents=True,exist_ok=True)
        manage.prepare_native(paths)
    integration.module_manifest()
    source=fw/'Mods/FrostMultiplayer'
    with zipfile.ZipFile(package) as z:
        assert len(z.namelist())==3 and not z.testzip()
        z.extractall(fw/'Mods')
    def start():
        menus=[]
        stage=Path(tempfile.mkdtemp(dir=root))
        plan=mods.prepare(fw,stage,Writer,'381A9DB7-5849-39B1-85BC-208861544E41',menus)
        return plan,menus,menu_resources.prepare(fw,menus,plan)
    plan,menus,result=start()
    assert len(menus)==1 and result=='PREPARED' and not plan['skipped'],(plan,result,(fw/'Logs/FrostFramework.log').read_text())
    data,index=(repo/'templates_001.dat',repo/'templates_001.idx')
    stamp=data.stat().st_ino,data.stat().st_mtime_ns
    def read():
        buf=data.read_bytes()
        rows=list(menu_templates.ROW.iter_unpack(index.read_bytes()[11:]))
        assert [x[0] for x in rows]==[0x27f609fb,0x3763b071,0x4172fc94]
        tables={}
        end=0
        for key,size,n,at,flag in rows:
            assert flag==1 and at==end
            end=at+size
            raw=zlib.decompress(buf[at:end],31)
            tree=parse(raw)
            assert len(raw)==n and serialize(tree)==raw
            tables[key]=tree
        assert end==len(buf)
        tr=tables[0x27f609fb]
        source=list(menu_templates.inputs(repo,True,True))[2]
        find=lambda path:menu_templates.find(tr,path)
        assert value(find('START_BUTTON/FFMP_CREATE'),'Text')=='CREAR SALA'
        assert value(find('START_BUTTON/FFMP_LOCK'),'Text')=='BLOQUEADO'
        dots=find('SCENARIO_TITLE/carousel_points_container/FFMP_DOTS')
        children=[x for x in tr['recipes'] if x['parent_offset']==dots['offset']]
        assert [x['name'] for x in children]==['FF_POINT_'+str(i) for i in range(14)]
        assert not value(dots,'Wrap') and sum(value(x,'Size')[0] for x in children)+13*value(dots,'Horizontal')<=value(dots,'Size')[0]
        for i in range(14):
            assert value(find('FF_POINT_'+str(i)+'/FF_MARK/circle_selection'),'Texture')==value(find('DOT_ITEM/circle_selection_parent/circle_selection'),'Texture')
            assert value(find('FFMP_NAMES/FF_NAME_'+str(i)),'Localized')
            assert value(find('FFMP_ART/FF_SLIDE_'+str(i)),'Texture')
        for i in range(4):
            assert value(find('FFMP_OPTIONS/FF_ROW_'+str(i)+'/SLIDER'),'Class name')=='FrostpunkUISlider'
        for i in range(2):
            assert value(find('FFMP_MODES/FF_MODE_'+str(i)),'Bi-state')
            assert value(find('FF_TOGGLE_'+str(i)+'/PARAMETER_TOGGLE_BUTTON'),'Bi-state')
        assert value(find('FFMP_OPTIONS/FF_RESET'),'Bi-state')
        fixture(tr,True)
        extra=[x for x in tr['recipes'] if (x['name'] or '').startswith('FFMP_')]
        assert len(extra)==8 and all(value(x,'Hidden') for x in extra)
        ids={x['offset'] for x in extra}
        for x in tr['recipes']:
            if x['parent_offset'] in ids: ids.add(x['offset'])
        tr['recipes']=[x for x in tr['recipes'] if x['offset'] not in ids]
        tr['presets']=[x for x in tr['presets'] if x['owner_offset'] not in ids]
        assert serialize(tr)==serialize(source)
        city=tables[0x4172fc94]
        for suffix,count in [('FFMP_TOOLS',4),('FFMP_CITY',15),('FFMP_PLAN',10)]:
            group=menu_templates.find(city,'FRAME/HUD/'+suffix)
            assert value(group,'Hidden')
            assert sum(x['parent_offset']==group['offset'] and x['class_name']=='UIButtonRecipe' for x in city['recipes'])==count
        base='FRAME/HUD/FFMP_PLAN/FF_PLOT'
        assert value(menu_templates.find(city,base),'Clip children')
        for prefix,total in [('SITE',512),('X',70),('Y',34)]:
            parts=[x for x in city['recipes'] if x['path'].startswith(base+'/FF_'+prefix+'_')]
            assert len(parts)==total and all(value(x,'Hidden') and not value(x,'Focusable with mouse') for x in parts)
        for group in ('TOOLS','PLAN'):
            base='FRAME/HUD/FFMP_'+group+'/'
            assert value(menu_templates.find(city,base+'FF_PEER/FF_NAME/TEXT'),'Wrap text')
            if hasattr(menu_templates.frost_ui,'hud_texture'):
                arrow=menu_templates.find(city,base+'FF_PEER/FF_ARROW')
                assert value(arrow,'Texture').endswith('pointer.dds') and not value(arrow,'Focusable with mouse')
                if group=='TOOLS':
                    btn=menu_templates.find(city,base+'FF_ROW_0')
                    assert value(btn,'Texture').endswith('badge.dds') and value(btn,'Size')[:2]==[108,26]
            for name in ('FF_PIN','FF_PEER'):
                assert value(menu_templates.find(city,base+name),'Hidden')
        print('PASS native plot, 512 buildings, 104 grid lines, pointer and pin')
        fixture(city,city=True)
        for t,base,indices in [(city,'FRAME/HUD/FFMP_CITY/',[8]),(tables[0x3763b071],'FRAME/FFMP_BOARD/',[2,4,8])]:
            for i in indices:
                field=menu_templates.find(t,base+'FF_INPUT_'+str(i))
                assert field['class_name']=='UITextInputRecipe'
                assert value(field,'Max input length')==(240 if t is city else 32)
                assert value(field,'Hidden') and not value(field,'Upper case') and not value(field,'Localized')
                assert not value(field,'Focusable with mouse') and not value(field,'Text')
                assert value(menu_templates.find(t,base+'FF_FOCUS_'+str(i)),'Hidden')
        ids={x['offset'] for x in city['recipes'] if x['path'].startswith('FRAME/HUD/FFMP_')}
        city['recipes']=[x for x in city['recipes'] if x['offset'] not in ids]
        city['presets']=[x for x in city['presets'] if x['owner_offset'] not in ids]
        assert hashlib.sha256(serialize(city)).hexdigest()==menu_templates.frost_ui.CITY[1]
        return tables[0x3763b071]
    tree=read()
    print("PASS native UITextInput, city and toolbar, byte-identical city after removal")
    tex,idx=(repo/'textures-s3_001.dat',repo/'textures-s3_001.idx')
    assets=[data,index,tex,idx]
    initial=[file.read_bytes() for file in assets]
    from frost_ids import murmur2
    hud=getattr(menu_templates.frost_ui,'hud_texture',None)
    extra={murmur2(('ui/frostui/_hud/'+name+'.texture').encode()):hud(name)
           for name in ('pointer','badge')} if hud else {}
    assert initial[3][:11]==menu_templates.HEADER+struct.pack('<Q',2+len(extra))
    entries=menus[0]['frostUI']['pages']['HOME']
    ids=[0xe36567da,0x5380c777]
    offset=0
    rows=list(menu_templates.ROW.iter_unpack(initial[3][11:]))
    assert [r[0] for r in rows]==sorted(ids+list(extra))
    for key,size,n,at,flag in rows:
        assert at==offset and flag==1
        offset+=size
        payload=zlib.decompress(initial[2][at:offset],31)
        assert len(payload)==n==1048720
        assert payload[:144]==struct.pack('<4I2HI',512,512,21,1,512,512,1048576)+bytes(120)
        if key in extra:assert payload[144:]==extra[key]
        else:assert hashlib.sha256(payload[144:]).hexdigest()==entries[ids.index(key)]['sha256']
        assert min(payload[147::4])==0 and max(payload[147::4])>240
    assert offset==len(initial[2])
    notice=menu_templates.find(tree,'FRAME/FFMP_HOME/FF_NOTICE')
    assert value(notice,'Hidden') and value(notice,'Wrap text') and not value(notice,'Focusable with mouse')
    assert value(notice,'Text')==menus[0]['frostUI']['notices']['HOME']
    for i,art in enumerate(entries):
        for state,alpha in [('IDLE','c2'),('HOT','ff'),('DIM','7a')]:
            pic=menu_templates.find(tree,'FRAME/FFMP_HOME/FF_ART_'+state+'_'+str(i))
            assert pic['class_name']=='UIPictureRecipe'
            assert value(pic,'Texture').replace(chr(92),'/')=='UI/FrostUI/ffmp/'+art['key']+'.dds'
            assert value(pic,'Position')==[[354,926][i],art['y'],0,3]
            assert value(pic,'Size')[:2]==[274,274] and value(pic,'Anchor by')==0
            assert value(pic,'Color')[:8]=='ffffff'+alpha and value(pic,'Hidden')==(state!='IDLE')
            assert not any(value(pic,k) for k in ('Transparent','Focusable with mouse','Focusable with gamepad','Clickable with gamepad'))
    print('PASS FrostUI textures, signed pixels, native positions, three brightness states and notice')
    assert start()[2]=='UNCHANGED' and (data.stat().st_ino,data.stat().st_mtime_ns)==stamp
    # Regresión de la captura del 13-12-2026. La jerarquía recibía clics
    # aunque ni el encabezado ni las opciones se dibujaban.
    def check_label(path,expected):
        x=menu_templates.find(tree,path)
        assert x['class_name']=='UITextRecipe' and value(x,'Text')==expected,path
        assert not value(x,'Localized') and not value(x,'Focusable with mouse')
        for node in [x]+[p for p in tree['presets'] if p['owner_offset']==x['offset']]:
            for key in ('Hidden','Transparent','Color'):
                if node is not x and key not in node['active_properties']: continue
                v=node['properties'][key]['value']
                assert (v[6:8]=='ff' if key=='Color' else not v),(path,key,v)
    def preset(node,name):
        state,=[p for p in tree['presets'] if p['owner_offset']==node['offset'] and p['name']==name]
        assert 'Color' in state['active_properties']
        return state['properties']['Color']['value'][:8]
    assert menus[0]['schema']==6
    for name,item in menus[0]['pages'].items():
        page_path='FRAME/FFMP_'+name+'/'
        check_label(page_path+'FF_TITLE',item['title'])
        line=menu_templates.find(tree,page_path+'FF_LINE')
        assert line['class_name']=='UIPictureRecipe' and value(line,'Anchor by')==0
        assert value(line,'Position')[0]==640 and not value(line,'Transparent')
        centers=[]
        for i,choice in enumerate(item['choices']):
            path=page_path+'FF_ACTION_'+str(i)
            option=menu_templates.find(tree,path)
            x,y=value(option,'Position')[:2]
            centers.append(x)
            w,h=value(option,'Size')[:2]
            assert not option['events'] and not option['animations']
            if name!='HOME':
                light=menu_templates.find(tree,page_path+'FF_LIGHT_'+str(i))
                city=menu_templates.find(tree,page_path+'FF_CITY')
                assert value(light,'Hidden') and not value(light,'Transparent')
                assert not light['events'] and not value(light,'Focusable with mouse')
                assert value(light,'Position')[:2]==value(city,'Position')[:2]==[31,-162]
                for prop in ['Scale','Size','Anchor by','Color']:
                    assert value(light,prop)==value(city,prop)
            else:
                assert not any(n['path'].startswith(page_path) and (n['name'] or '').startswith(('FF_LIGHT_','FF_CITY')) for n in tree['recipes'])
            ring=menu_templates.find(tree,path+'/ornaments_and_stroke')
            stroke=menu_templates.find(tree,ring['path']+'/stroke')
            cx,cy=[a+b*c for a,b,c in zip(value(ring,'Position'),value(ring,'Scale'),value(stroke,'Position'))][:2]
            assert abs(cx-w/2)<.001 and abs(y-h/2+cy-512)<.001
            path=page_path+'FF_IDLE_'+str(i)
            hover=page_path+'FF_HOT_'+str(i)
            assert value(menu_templates.find(tree,hover),'Hidden') and not value(menu_templates.find(tree,path),'Hidden')
            labels=[]
            for field,text in zip(('FF_NAME','FF_DETAIL','FF_HINT'),choice):
                check_label(path+'/'+field,text)
                label=menu_templates.find(tree,path+'/'+field)
                assert value(label,'Horizontal alignment')==value(label,'Vertical alignment')==2
                assert abs(value(label,'Position')[0]-cx)<.001
                labels.append(label)
            assert abs(value(labels[0],'Position')[1]+2-cy)<.001
            assert value(labels[2],'Wrap text') and value(labels[2],'Position')[1]+value(labels[2],'Size')[1]/2<h
            for node in labels:
                bright=menu_templates.find(tree,hover+'/'+node['name'])
                assert value(bright,'Color')!=value(node,'Color') and value(bright,'Position')==value(node,'Position')
        assert centers==[1280-x for x in reversed(centers)]
        page=menu_templates.find(tree,'FRAME/FFMP_'+name)
        assert value(page,'Hidden') and 'OnShow' in page['events']
        buttons=[x for x in tree['recipes'] if x['parent_offset']==page['offset'] and (x['name'].startswith('FF_ACTION_') or x['name']=='FF_BACK')]
        assert len(buttons)==len(item['choices'])+1
        for b in buttons:
            assert value(b,'Bi-state') and {s['Event id']['value'] for s in b['sounds']}=={5,7}
            if b['name']!='FF_BACK':
                assert not b["events"]
    board=menu_templates.find(tree,'FRAME/FFMP_BOARD')
    controls=[x for x in tree['recipes'] if x['parent_offset']==board['offset'] and x['name'].startswith('FF_ROW_')]
    assert len(controls)==15
    for btn in controls:
        check_label(btn['path']+'/TEXT',' ')
    for name in [*menus[0]['pages'],'BOARD']:
        bg=menu_templates.find(tree,'FRAME/FFMP_'+name+'/FF_BACKDROP')
        assert value(bg,'Texture')==r'UI\White_Box_01.dds' and not value(bg,'Transparent')
    print('PASS centered strokes, titles, details and hints, distinct colors, independent hover layers, board and backdrop')
    native=menu_templates.find(tree,'FRAME/FFMP_INK')
    assert value(native,'Template name')==value(menu_templates.find(tree,'FRAME/SFX_FADE_OUT'),'Template name')
    assert value(native,'Start immediately') and value(native,'Hidden')
    assert not any(x['name']=='FFMP_MAPS' or value(x,'Class name')=='FrostpunkUISlider' for x in tree['recipes'])
    print('PASS 14 native dots and endless controls on 91, original template byte-identical after removing hidden branches')
    fixture(tree)
    print('PASS native pages',len(tree['recipes']),len(tree['presets']),data.stat().st_size)
    # La geometría y los estados del botón anterior se mantienen íntegros.
    ids={x['offset'] for x in tree['recipes'] if x['path'].split('/')[1:2] in [['FFMP_BOARD'],['FFMP_INK']]+[['FFMP_'+k] for k in menus[0]['pages']]}
    tree['recipes']=[x for x in tree['recipes'] if x['offset'] not in ids]
    tree['presets']=[x for x in tree['presets'] if x['owner_offset'] not in ids]
    assert hashlib.sha256(serialize(tree)).hexdigest()==menu_resources.LEGACY
    second=dict(menus[0],schema=1,prefix='TEST',title='TEST',pages={'HOME':menus[0]['pages']['HOST']})
    second.pop('frostUI')
    assert menu_resources.sync(fw,menus+[second])=='PREPARED'
    assert menu_templates.find(read(),'FRAME/TEST_LOBBY_BUTTON')
    assert menu_templates.find(read(),'FRAME/TEST_HOME/FF_LIGHT_0')
    assert start()[2]=='PREPARED'
    # Otra extensión puede reutilizar las ilustraciones con su prefijo,
    # tres columnas y una sola textura para dos opciones.
    from copy import deepcopy
    other=deepcopy(dict(menus[0]))
    other.update(schema=4,prefix='DEMO',board=False,pages={'MENU':other['pages']['GUEST']})
    other['frostUI']={'version':1,'pages':{'MENU':[entries[1],entries[0],entries[1]]}}
    menu_templates.validate(other)
    bind=menu_templates.frost_ui.bind
    demo=bind(other,(source/'mod.dylib').read_bytes())
    assert menu_resources.sync(fw,menus+[demo])=='PREPARED'
    combined=read()
    assert len(list(menu_templates.ROW.iter_unpack(idx.read_bytes()[11:])))==4+len(extra)
    for i,x in enumerate((242,640,1038)):
        pic=menu_templates.find(combined,'FRAME/DEMO_MENU/FF_ART_HOT_'+str(i))
        assert value(pic,'Position')[0]==x and 'demo' in value(pic,'Texture')
    with patch('frost_ids.murmur2',return_value=0x27518d82):
        assert menu_resources.prepare(fw,menus,plan)=='BLOCKED'
    assert len(list(menu_templates.ROW.iter_unpack(idx.read_bytes()[11:])))==4+len(extra)
    assert start()[2]=='PREPARED' and [p.read_bytes() for p in assets]==initial
    print('PASS second native menu, three choices, shared textures and conflict with a base resource')
    plain=dict(menus[0])
    plain.pop('frostUI')
    journal=fw/'Runtime/MenuResources.json'
    assert menu_resources.sync(fw,[plain])=='PREPARED'
    assert not tex.exists() and not idx.exists() and json.loads(journal.read_bytes())['schema']==1
    assert start()[2]=='PREPARED' and json.loads(journal.read_bytes())['schema']==2
    idx.unlink()
    assert start()[2]=='PREPARED'
    publish=menu_resources.publish
    failed=[]
    def interrupt(path,*args):
        if path==index and not failed:
            failed.append(path)
            raise OSError('simulated publish failure')
        publish(path,*args)
    with patch.object(menu_resources,'publish',interrupt):
        assert menu_resources.prepare(fw,[plain],plan)=='BLOCKED'
    assert failed==[index] and [p.read_bytes() for p in assets]==initial
    assert start()[2]=='UNCHANGED' and len(json.loads(journal.read_bytes())['pairs'])==1
    print('PASS migration, retirement, recovery of partial texture pair and rollback of interrupted update')
    enabled=fw/'Mods/Enabled.json'
    enabled.write_text('{"FrostMultiplayer":{"enabled":false}}')
    assert start()[2]=='REMOVED' and not index.exists() and not data.exists()
    assert not any(f.exists() for f in [*assets,journal])
    enabled.unlink()
    assert start()[2]=='PREPARED'
    index.unlink()
    assert start()[2]=='PREPARED'
    source.rename(root/'out')
    assert start()[2]=='REMOVED' and start()[2]=='NONE'
    assert not data.exists() and not index.exists()
    (root/'out').rename(source)
    raw=(source/'mod.json').read_bytes()
    spec=json.loads(raw)
    spec['mainMenu']['frostUI']['pages']['HOME'][0]['sha256']='0'*64
    (source/'mod.json').write_text(json.dumps(spec))
    assert start()[0]['skipped'] and not any(p.exists() for p in assets)
    spec=json.loads(raw)
    spec['mainMenu']['prefix']='../INVALID'
    (source/'mod.json').write_text(json.dumps(spec))
    assert start()[0]['skipped'] and not data.exists()
    # Una declaración inválida no puede ocupar la ranura del siguiente mod.
    good=source.parent/'Second'
    good.mkdir()
    manifest=json.dumps(dict(json.loads(raw),id='Second')).encode()
    (good/'mod.json').write_bytes(manifest)
    (good/'mod.dylib').write_bytes((source/'mod.dylib').read_bytes())
    enabled.write_text(json.dumps({'FrostMultiplayer':dict(enabled=True,sha256=hashlib.sha256((source/'mod.json').read_bytes()).hexdigest())}))
    plan,_,result=start()
    assert result=='PREPARED' and len(plan['skipped'])==1 and len(plan['load'])==1
    assert plan['load'][0]['id']=='Second' and plan['load'][0]['slot']==0
    good.rename(root/'Second')
    enabled.unlink()
    assert start()[2]=='REMOVED'
    (source/'mod.json').write_bytes(raw)
    tex.write_bytes(b'foreign')
    assert start()[2]=='BLOCKED' and tex.read_bytes()==b'foreign' and not data.exists()
    assert menu_resources.sync(fw,[plain])=='PREPARED'
    assert menu_resources.sync(fw,[])=='REMOVED' and tex.read_bytes()==b'foreign'
    tex.unlink()
    idx.symlink_to(repo/'textures-s3.idx')
    assert start()[2]=='BLOCKED' and idx.is_symlink()
    idx.unlink()
    priority=repo/'textures-s3_002.idx'
    priority.write_bytes(b'foreign')
    assert start()[2]=='BLOCKED' and priority.read_bytes()==b'foreign'
    priority.unlink()
    print('PASS invalid pixels, unrelated textures, symlink and competing priority')
    data.write_bytes(b'other')
    assert start()[2]=='BLOCKED' and data.read_bytes()==b'other'
    data.unlink()
    index.symlink_to(repo/'templates.idx')
    assert start()[2]=='BLOCKED' and index.is_symlink()
    index.unlink()
    original=serialize(tree)
    blob=zlib.compressobj(9,zlib.DEFLATED,31)
    compressed=blob.compress(original)+blob.flush()
    legacy=(compressed,menu_templates.HEADER+(1).to_bytes(8,'little')+
            menu_templates.ROW.pack(menu_templates.PANEL,len(compressed),len(original),0,1))
    data.write_bytes(legacy[0]); index.write_bytes(legacy[1])
    assert start()[2]=='PREPARED'
    assert menu_templates.find(read(),'FRAME/FFMP_MODES')
    print('PASS legacy identity, adoption, no rewrite, two mods, disable, partial pair, removal, invalid manifest, foreign DAT and symlink')

    if len(sys.argv)>5:
        with zipfile.ZipFile(sys.argv[5]) as trainer:
            assert trainer.testzip() is None
            hud_version=json.loads(trainer.read('FrostTrainer/mod.json'))['cityHUD']['version']
            assert hud_version in (2,3)
            trainer.extractall(fw/'Mods')
        plan,both,result=start()
        assert result=='PREPARED' and not plan['skipped'] and len(both)==2,(result,plan)
        def city_tree():
            key,n,total,offset,flag=next(r for r in menu_templates.ROW.iter_unpack(index.read_bytes()[11:])
                                         if r[0]==menu_templates.frost_ui.CITY[0])
            return parse(zlib.decompress(data.read_bytes()[offset:offset+n],31))
        mixed=city_tree()
        for suffix,count in [('FFTR_CARD',74),('FFTR_TOOLS',1),('FFMP_TOOLS',4),('FFMP_CITY',15)]:
            group=menu_templates.find(mixed,'FRAME/HUD/'+suffix)
            assert value(group,'Hidden')
            buttons=[x for x in mixed['recipes'] if x['parent_offset']==group['offset'] and x['class_name']=='UIButtonRecipe']
            assert len(buttons)==count and all(value(b,'Bi-state') for b in buttons)
            if suffix=='FFTR_CARD':
                assert [b['name'] for b in buttons]==['FF_ROW_'+str(i) for i in range(count)]
        if hud_version==3 and hasattr(menu_templates.frost_ui,'add_settings_button'):
            strip='FRAME/HUD/TOP_LEFT_static/TOP_LEFT_BUTTONS/'
            gear=menu_templates.find(mixed,strip+'INGAME_MENU_BUTTON')
            tool=menu_templates.find(mixed,strip+'FFTR_SETTINGS')
            assert tool['parent_offset']==gear['parent_offset'] and value(tool,'Bi-state') and value(tool,'Hidden')
            for key in ('Size','Scale','Anchor by','Anchor','Dock','Color','Focusable with mouse'):
                assert value(tool,key)==value(gear,key),key
            x,y=value(gear,'Position')[:2]
            assert value(tool,'Position')[:2]==[x,y+28]
            for part in ('blur','bg','stroke','left_clip/big_stroke','right_clip/move_element/big_stroke'):
                old=menu_templates.find(mixed,gear['path']+'/'+part)
                new=menu_templates.find(mixed,tool['path']+'/'+part)
                assert all(value(old,k)==value(new,k) for k in old['properties']),part
            glyph=menu_templates.find(mixed,tool['path']+'/icon')
            assert value(glyph,'Texture').endswith('ButtonsAtlas.dds')
            assert (value(glyph,'Tile index X'),value(glyph,'Tile index Y'))==(3,3)
            assert value(glyph,'Position')==value(menu_templates.find(mixed,gear['path']+'/icon'),'Position')
            print('PASS native Settings template, same parent, both rings and centered hammer')
        find_card=lambda name:menu_templates.find(mixed,'FRAME/HUD/FFTR_CARD/FF_ROW_'+name)
        assert value(find_card('0'),'Size')[:2]==[26,26]
        assert value(find_card('0'),'Position')[:2]==[21,46]
        assert value(find_card('4/TEXT'),'Wrap text') and not value(find_card('4/TEXT'),'Upper case')
        assert not value(find_card('60'),'Focusable with mouse')
        if hud_version==2:
            assert value(find_card('4/TEXT'),'Color')==value(find_card('4/TEXT'),'Bottom color')=='f3f5f4ff0000803f'
            assert value(find_card('4/TEXT'),'Font')=='robotoslab-regular.ttf'
            assert value(find_card('4'),'Texture').endswith('rail.dds')
            assert all(max(value(find_card(str(i)),'Size')[:2])<=388 for i in range(74))
        else:
            card=menu_templates.find(mixed,'FRAME/HUD/FFTR_CARD')
            width,height=value(card,'Size')[:2]
            assert 0<width<=460 and 0<height<=644,(width,height)
            # Check the binary result. The dylib depends on the numeric order
            # of the buttons, including the amount controls numbered 60 through 73.
            fonts={value(x,'Font').lower() for t in menu_templates.inputs(repo,True,True,True,True)
                   for x in t['recipes'] if x['properties'].get('Font') and value(x,'Font')}
            for i in range(74):
                button=find_card(str(i))
                w,h=value(button,'Size')[:2]
                assert 0<w<=width and 0<h<=height,(i,w,h)
                action=i in (0,2) or (4<=i<60 and i%4!=0 and i!=49)
                assert value(button,'Focusable with mouse')==action,i
                label=find_card(str(i)+'/TEXT')
                assert not value(label,'Focusable with mouse'),i
                assert value(label,'Font').lower() in fonts,(i,value(label,'Font'))
                if 4<=i<60 and i%4==0:
                    assert value(label,'Color')==value(label,'Bottom color')=='ffffffff0000803f',i
            assets_in_game={r[0] for r in menu_templates.ROW.iter_unpack((game/'textures-s3.idx').read_bytes()[11:])}
            used=set()
            for node in mixed['recipes']:
                if not node['path'].startswith('FRAME/HUD/FFTR_') or 'Texture' not in node['properties']:
                    continue
                texture=value(node,'Texture')
                if not texture: continue
                name=texture.replace(chr(92),'/').lower()
                assert name.endswith('.dds') and murmur2((name[:-4]+'.texture').encode()) in assets_in_game,texture
                used.add(name)
            assert used
            print('PASS native trainer, 74 ordered buttons, local fonts and',len(used),'game textures')
        def unpack_art(dat,table):
            return {k:zlib.decompress(dat[at:at+size],31) for k,size,_,at,_ in menu_templates.ROW.iter_unpack(table[11:])}
        base_art=unpack_art(*initial[2:])
        combined_art=unpack_art(tex.read_bytes(),idx.read_bytes())
        assert len(combined_art)==len(base_art)+(4 if hud_version==2 else 0)
        assert all(combined_art[k]==v for k,v in base_art.items())
        # Keep the standalone HUD fixture for tests/view.py.
        fixture(mixed,city=True,prefix='mixed_')
        assert start()[2]=='UNCHANGED'
        assert menu_resources.sync(fw,list(reversed(both)))=='UNCHANGED'
        assert menu_resources.sync(fw,[both[1]])=='PREPARED'
        assert len(index.read_bytes())==40
        if hud_version==2:
            card_art=unpack_art(tex.read_bytes(),idx.read_bytes())
            assert len(card_art)==4 and (card_art|base_art)==combined_art
        else:
            assert not idx.exists() and not tex.exists()
        assert not any((x['name'] or '').startswith('FFMP_') for x in city_tree()['recipes'])
        assert menu_resources.sync(fw,[both[0]])=='PREPARED' and [p.read_bytes() for p in assets]==initial
        second=dict(both[0],schema=4,prefix='OTHER')
        second=menu_templates.frost_ui.bind(second,(source/'mod.dylib').read_bytes())
        assert menu_resources.sync(fw,[*both,second])=='PREPARED'
        mixed=city_tree()
        assert menu_templates.find(mixed,'FRAME/HUD/OTHER_TOOLS')
        assert menu_templates.find(mixed,'FRAME/HUD/FFTR_TOOLS')
        assert menu_templates.find(mixed,'FRAME/HUD/FFMP_TOOLS')
        assert menu_resources.sync(fw,[])=='REMOVED'
        bad=fw/'Mods/FrostTrainer/mod.json'
        spec=json.loads(bad.read_bytes())
        spec['cityHUD']['rows'][0][1]=99
        bad.write_text(json.dumps(spec))
        plan,_,result=start()
        assert result=='PREPARED' and [m['id'] for m in plan['skipped']]==['FrostTrainer']
        assert [p.read_bytes() for p in assets]==initial
        print('PASS native HUD isolation, mixed order, removal, invalid icon, two v3 providers and cityHUD')
