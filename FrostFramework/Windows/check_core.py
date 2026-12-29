"""Check the package on a temporary copy of the game data."""
from pathlib import Path
import subprocess,json,shutil,sys,tempfile,zlib
home,root=map(lambda s:Path(s).resolve(),sys.argv[1:])
sys.path.insert(0,str(home/'Runtime'))
import platform_windows as p
from platform_windows import gp,api,win,menu_recipe,ui,sha


def reject(fn,*args):
    try:fn(*args)
    except (RuntimeError,ValueError,OSError):return
    raise AssertionError('Unexpectedly accepted an incompatible state')


def get(files,family,key):
    dat=files[family+'_001.dat']
    row,=[r for r in gp.ENTRY.iter_unpack(files[family+'_001.idx'][11:]) if r[0]==key]
    return zlib.decompress(dat[row[3]:row[3]+row[1]],31)


def check_badge(raw):
    tree=ui.parse(raw)
    frame,=[n for n in ui.walk(tree['screen']) if n['name']=='FRAME']
    label,=[n for n in frame['children'] if n['name']=='FF_READY']
    props={key:v['value'] for key,v in label['properties'].items()}
    assert label['class_name']=='UITextRecipe' and props['Text']==p.READY
    assert not label['presets'] and not label['events'] and not label['animations']
    assert all(not props[k] for k in ('Transparent','Hidden','Localized','Focusable with mouse',
                                     'Focusable with gamepad','Clickable with gamepad'))
    assert props['Anchor by']==0 and props['Horizontal alignment']==props['Vertical alignment']==2
    assert all(props[k][6:8]=='ff' for k in ('Color','Bottom color'))
    x,y=props['Position'][:2]
    w,h=props['Size'][:2]
    assert 0<=x-w/2<x+w/2<=1280 and 0<=y-h/2<y+h/2<=720
    assert 16<=props['Font size']<=h


def dump(path,item):
    path.parent.mkdir(exist_ok=True,parents=True)
    raw=json.dumps(item).encode()
    path.write_bytes(raw)
    return sha(raw)


with tempfile.TemporaryDirectory() as work:
    fw=Path(work).resolve()/'FrostFramework'
    shutil.copytree(home,fw)
    (fw/"Mods").mkdir(exist_ok=True)
    for name in ['steam_appid.txt','Frostpunk.exe']+[k+e for k in win.INDEX for e in ('.idx','.dat')]:
        subprocess.run(['/bin/cp','-c',root/name,fw.parent/name],check=True)
    root=fw.parent
    files,info,native=p.prepare(root,fw)
    assert len(files)==4 and not native
    assert b'FrostFramework/Bootstrap/entry' in get(files,'common',p.MAIN)
    raw=get(files,'templates',p.PANEL)
    check_badge(raw)
    assert info['menu_template_sha256']==sha(raw)
    reject(p.badge,raw)
    for path in ('../bad','C:/bad','foo:bar','NUL','a/../b','a\\bad'):
        reject(p.safe_path,fw,path)
    # Verify profile members against the original local DAT and IDX files.
    for name in ('GameplayResearch','MapProfile','TreeProfile','EndlessProfile'):
        profile=api.read_json(home/'Runtime'/(name+'.json'))
        data=gp.members(fw,profile,dict.fromkeys(profile['members'],[]),terrain_sources=True)
        assert sum(map(len,data.values()))==len(profile['members'])
        if name=='TreeProfile':
            events=data['common'][0x51306bed]
            assert p.tree_gameevents.serialize(p.tree_gameevents.parse(events))==events
        if name=='MapProfile':
            assert len(profile['cities'])==14
            for city in profile['cities'].values():
                key,start,end=city['reslist']
                body=data['scenes'][int(key,16)]
                pos=0
                for group in range(3):
                    if group==2:assert pos==start
                    count,=gp.struct.unpack_from('<I',body,pos)
                    pos+=4
                    names=[]
                    for _ in range(count):
                        stop=body.index(0,pos+1)
                        if group==2:
                            assert body[pos]==1 and body[pos+1:stop].startswith(b'templates/')
                            names.append(body[pos+1:stop])
                        pos=stop+9
                assert pos==end and names==sorted(set(names)) and names
            print('14 template lists verified')
        print(name,len(profile['members']))
    game=api.read_json(home/'Runtime/GameplayProfile.json')
    field=next(iter(game['fields']))
    key,offset,fmt,base=game['fields'][field]
    plan=dict(schema='FrostGameplay/1',profile=api.identity(game),mods=dict(probe=dict(enabled=True,changes={field:base+1})))
    dump(fw/'Mods/Gameplay.json',plan)
    files,info,_=p.prepare(root,fw)
    assert info['fields']==1 and gp.struct.unpack_from(fmt,get(files,'templates',int(key,16)),offset)[0]==base+1
    (fw/'Mods/Gameplay.json').unlink()
    names=[n['name'] for n in menu_recipe.layout(ui.parse(raw))['children'] if n['name']!='DOTS_UNDERLINE']
    items=[dict(id=k,text='PRUEBA' if k=='LOADGAME_BUTTON' else '',visible=k not in ('CONTINUE_BUTTON','CUSTOM_SCENARIO_BUTTON')) for k in names]
    folder=fw/'Mods/layout'
    rel='Menu/panel.frostmenu.json'
    digest=dump(folder/rel,dict(schema='FrostMenu/1',items=items,x=638,y=369,scale=95,gap=2))
    spec=dict(id='layout',name='Layout',version='1.0.0',type='bundle',framework='>=4.46',
              gameVersion='1.6.1',dependencies=[],content={rel:digest})
    dump(folder/'mod.json',spec)
    files,info,_=p.prepare(root,fw)
    menu=get(files,'templates',p.PANEL)
    assert b'PRUEBA' in menu
    check_badge(menu)
    spec['framework']='>=0.5'
    dump(folder/'mod.json',spec)
    assert p.prepare(root,fw)[0]==files
    dump(folder/'mod.json',dict(spec,framework='>=0.6'))
    assert p.prepare(root,fw)[0]==files
    dump(folder/'mod.json',dict(spec,framework='>=0.7'))
    reject(p.prepare,root,fw)
    spec['dependencies']=[dict(id='missing',version='>=1.0.0')]
    dump(folder/'mod.json',spec)
    reject(p.prepare,root,fw)
    folder.rename(folder.with_suffix('.disabled'))
    src=win.originals(root)[0][0x10c5b7d5]
    new=src[:-1]+bytes([src[-1]^1])
    resource=dict(family='common',key='10c5b7d5',index=win.INDEX['common'],base=sha(src),
        stream='df42f967b00eb97cbe0933bd2917c3068b36dea0e68a4aa03412c03e4466f66a',
        edits=[[len(src)-1,1,new[-1:].hex()]],result=sha(new))
    update=fw/'updates/test/update.json'
    for version in (1,2):
        doc=dict(schema=f'FrostUpdate/{version}',id='test',order=10,gameVersion='1.6.2',
                 version='1.0.0',resources=[resource])
        dump(update,doc)
        files,info,_=p.prepare(root,fw)
        assert get(files,'common',0x10c5b7d5)==new and info['updates'][0]['id']=='test'
    for bad in (dict(result='0'*64),dict(key='962dd588'),dict(index='0'*64)):
        dump(update,dict(doc,resources=[dict(resource,**bad)]))
        reject(p.prepare,root,fw)
    print('Menu, gameplay, updates, reservations, dependencies and paths OK')
