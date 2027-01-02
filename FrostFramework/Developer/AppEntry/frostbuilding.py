"""Altas de Tech en el mapa DEFAULT de macOS tras componer Frost162 1.0.0.
Perfil binario acotado al rol de construcción de EngineersLab. Sin escritura en disco.
Las dos tablas, los componentes y los enlaces de escena se contrastan con F4 en el banco.
"""
import re
import struct

from frost_ids import murmur2
import frostmaps
import integration as api
import tree_tables as lang

require=api.require
CITY=0x13c36b98
CATALOG=0xfdf27723
BUILDINGS=0x7ba8d72d
TAB=bytes.fromhex('9a9fdded110faa98de4746580f6e204c')
AREA=bytes.fromhex('d1e6320a87af198803452fc25b8d6aff')
HEAT=bytes.fromhex('d5ef6257df2488926544111aa32afce4')

COMPONENTS=(66,437,734,791,871,929,1004,1073,2473,2583,2782,2857,3095,3148,3243,3395)
PROFILE=dict(count=4091,root='573288e006aed9ba644e97598e40f0b8')
CONFIG_SHA='c97759b3ca37576dec63bc5320f31162ca6add2d1ce23df428df375626c49a0f'
TEMPLATE_SHA='3b70c6174db7a38a987d693d91f53d14f0d3a0ced00c700402cede9552846ee9'
KEY=re.compile(rb'FF[A-Za-z0-9]{1,32}')


def _parse_entries_span(raw):
    """Recorrer las filas de edificios en common/7ba8d72d preservando el resto del binario (p.ej. sys_139)."""
    require(12486<=len(raw)<=api.DOCUMENT_BYTES,'BUILDING_CONFIG_SIZE')
    count,=struct.unpack_from('<I',raw,1193)
    require(118<=count<=len(raw)//34,'BUILDING_CONFIG_COUNT')
    pos=1197
    names=set()
    guids=set()
    for _ in range(count):
        require(pos<len(raw) and raw[pos]==1,'BUILDING_CONFIG_ROW')
        end=raw.index(0,pos+1,min(len(raw),pos+128))
        name=raw[pos+1:end]
        require(bool(name) and end+34<=len(raw) and raw[end+33] in (0,1),'BUILDING_CONFIG_ROW')
        names.add(name.lower())
        guids.add(raw[end+17:end+33])
        pos=end+34
    return count,pos,names,guids


def _verify_buildings_codec(raw):
    """Verificar round-trip F4 en common/7ba8d72d cuando el codec buildings está disponible."""
    mod=None
    for name in ('tree_buildings','buildings'):
        try:
            mod=__import__(name)
            break
        except ImportError:
            continue
    if mod is not None and hasattr(mod,'parse') and hasattr(mod,'serialize'):
        require(mod.serialize(mod.parse(raw))==raw,'BUILDING_CONFIG_ROUNDTRIP')


def _entry(raw,key,guid):

    count,end_pos,names,guids=_parse_entries_span(raw)
    require(count<0xffffffff,'BUILDING_CONFIG_COUNT')
    require(key.lower() not in names,'BUILDING_DUPLICATE_KEY')
    require(guid not in guids and guid not in raw,'BUILDING_DUPLICATE_TEMPLATE')
    if api.sha(raw[:1193]+struct.pack('<I',118)+raw[1197:7615]+raw[end_pos:])!=CONFIG_SHA:

        _verify_buildings_codec(raw)
    row=b'\1'+key+b'\0'+TAB+guid+b'\1'
    out=raw[:1193]+struct.pack('<I',count+1)+raw[1197:end_pos]+row+raw[end_pos:]
    _verify_buildings_codec(out)
    return out


def _role(raw,guid,entity,fields,used):

    require(len(raw)>6771 and raw[:16]==guid and all(raw[i:i+16]==guid for i in
            (3424,3448,3472,3496)) and api.sha(raw[16:3516].replace(guid,bytes(16)))==TEMPLATE_SHA,
            'BUILDING_ROLE_PROFILE')
    body=entity.body
    require(entity.kind==1281 and entity.layer==2 and body[192:226]==
            b'\2\0\0\0\1FrostpunkCurvedAreaComponent\0' and body[226:242]==AREA and
            body[286:304]==b'\1HeatMapComponent\0' and body[304:320]==HEAT,'BUILDING_AREA_PROFILE')
    out=bytearray(raw)
    for pos in COMPONENTS:
        old=raw[pos:pos+16]
        new=bytes.fromhex(api.sha(guid+old)[:32])
        require(raw.count(old)==1 and new not in used and new not in raw and new!=bytes(16),
                'BUILDING_COMPONENT_CONFLICT')
        used.add(new)
        out[pos:pos+16]=new
        if pos==3095:
            body[226:242]=new
    title,description=(b'\1@'+key+b'\0' for key in fields)

    del out[511:691]
    out[382:384]=description+title
    out[263:300]=description
    out[229:259]=title
    out[82:102]=struct.pack('<I',3)
    out[26:30]=struct.pack('<I',16)
    return bytes(out)


def _translate(raw,fields):
    rows=lang.parse_lang(raw)
    names={key.lower() for key in fields}
    require(not any(k.lower() in names for _,k,_ in rows),'BUILDING_TEXT_CONFLICT')
    rows.extend((0,k,v) for k,v in fields.items())
    rows.sort(key=lambda row:row[1])
    out=lang.encode_lang(rows)
    require(len(out)<=8*1024*1024,'BUILDING_LANGUAGE_SIZE')
    return out


def apply(payload,spec):
    """Devolver una copia compuesta. Solo el primer rol obtiene una fila construible."""
    require(type(spec) is dict and set(spec)=={'key','title','description','templates'},
            'BUILDING_SPEC')
    key=spec['key']
    require(type(key) is str and key.isascii() and KEY.fullmatch(key.encode()),'BUILDING_KEY')
    key=key.encode()
    for name,limit in [('title',96),('description',1024)]:
        value=spec[name]
        require(type(value) is str and value.strip() and len(value)<=limit and '\0' not in value,
                'BUILDING_TEXT')
    ids=spec['templates']
    require(type(ids) is list and bool(ids) and all(type(g) is str and
            re.fullmatch('[a-f0-9]{32}',g) and int(g,16) for g in ids) and len(ids)==len(set(ids)),
            'BUILDING_TEMPLATES')
    root=b'Buildings/'+key+b'/'
    fields={root+b'Name':spec['title'],root+b'Description':spec['description']}
    out=dict(payload)
    for family,member in [('common',BUILDINGS),('templates',CATALOG),('scenes',CITY),('localizations',0x93d6426a)]:
        require(member in payload.get(family,{}),'BUILDING_MISSING_'+family)
        out[family]=dict(payload[family])
    templates=out['templates']
    table=templates[CATALOG]
    require(len(table)>=8 and struct.unpack_from('<I',table)[0]==0xc0deeeef,'BUILDING_CATALOG')
    out['common'][BUILDINGS]=_entry(out['common'][BUILDINGS],key,bytes.fromhex(ids[0]))
    scene=frostmaps.Scene(out['scenes'][CITY],PROFILE)
    used={bytes.fromhex(g) for g in ids}
    for target in ids:
        guid=bytes.fromhex(target)
        name='ff_role_'+target[:24]
        resource=murmur2(('graphics/'+name+'.binarytemplate').encode())
        record=name.encode()+b'\0'+guid+struct.pack('<I',1281)
        require(table.count(record)==1 and table.count(guid)==2 and resource in templates,
                'BUILDING_REGISTRATION')
        matches=[(k,v) for k,v in scene.items.items() if v.template==target]
        require(len(matches)==1 and matches[0][1].name==b'FrostMaps_'+matches[0][0].encode(),
                'BUILDING_INSTANCE')
        templates[resource]=_role(templates[resource],guid,matches[0][1],fields,used)
    out['scenes'][CITY]=scene.encode()
    out['localizations']={k:_translate(raw,fields) for k,raw in out['localizations'].items()}
    return out




WINDOW=0xb30fcbf7
TABS=0xc47309dd
SELECTOR=0x34f4f70d
SHEET_PROFILE=dict(indices={'templates':'e3745cf6a8ddcb3572d3fd4851e042c51a1b88f2328f458a81383225b248d434'},
    members={'b30fcbf7':['templates','7f68fef983d099301a4d3f9cd16eb1413584967da06f67d94e15e69ac4b1246f',
                         '46f4c03eef74c1a37090a06241935fcb90eefe524fa28d8fc3c0cfcb8baba3ac'],
             'c47309dd':['templates','4dea245a1595ceb7ea800099a747ae1441dd7709b99ffaf63caa206130865bcc',
                         '7361244d160d1619d8919e0028a8f9657f0b6082aed463ceb9c5ccef51f7b98b'],
             '34f4f70d':['templates','e3933d9b74878c9de7b1bc02675e09cc6bb0635764732bb510881f51ee11491a',
                         'eab138f639938df6fe7a493a12c5df7b238d56366ecfcac646de25c58409dc83']})


def supports_building_sheet():
    """La receta requiere también el control nativo de la ficha seleccionada."""
    if not api.platform_io:
        return True
    supports=getattr(api.platform_io,'supports_building_sheet',None)
    return callable(supports) and supports() is True


def sheet_size(panel,title):
    lines,buttons=panel.get('lines',[]),panel.get('buttons',[])
    def label(s,n):
        return type(s) is str and s.strip() and s.isprintable() and len(s)<=n and not set('<>[]')&set(s)
    require(label(title,12) and title==title.strip() and title.casefold() not in ('general','trabajadores'),
            'BUILDING_SHEET_TITLE')
    require(type(lines) is list and type(buttons) is list and 1<=len(lines)<=4 and len(buttons)<=2
            and all(label(line,64) for line in lines)
            and all(type(b) is dict and label(b.get('label'),20) and label(b.get('event'),64)
                    for b in buttons) and len({b['event'] for b in buttons})==len(buttons),'BUILDING_SHEET_FIELDS')
    return len(lines),len(buttons)


def add_sheet(framework,members,payload,panel,title,route='GENERIC_WORKPLACE_SUBPANEL',tab_name='FF_TAB_BEHAVIOR',*,composer=None,owner=None):
    import ui
    from copy import deepcopy
    lines,buttons=sheet_size(panel,title)
    owner_name=owner or 'frostbuilding'
    if composer is not None:
        composer.claim('menu:selection_tab',f'{route}/{tab_name}',owner_name)
        composer.claim('ui:node',f'b30fcbf7:{route}/{tab_name}',owner_name)
    base=members(framework,SHEET_PROFILE,{k:[] for k in SHEET_PROFILE['members']})['templates']
    if composer is not None:
        original=composer.get_member('templates',WINDOW,lambda *_: base[WINDOW])
    else:
        original=payload['templates'].get(WINDOW,base[WINDOW])
    window=ui.parse(original)
    tabs=ui.parse(base[TABS])
    controls=ui.parse(base[SELECTOR])
    require(ui.serialize(window)==original and ui.serialize(tabs)==base[TABS] and
            ui.serialize(controls)==base[SELECTOR],'BUILDING_SHEET_BASE')
    def one(tree,name,kind):
        node,=[x for x in ui.walk(tree['screen']) if x['name']==name and x['class_name']==kind]
        return node
    def configure(node,**kwargs):
        for k,v in kwargs.items():
            node['properties'][k]['value']=v
            for preset in node['presets']:
                if k in preset['properties']:
                    preset['properties'][k]['value']=v
    def content(doc):
        work=one(doc,route,'UILayoutRecipe')
        require(any(n['name']=='TAB_CONTROLLER' for n in work['children']),'SHEET_NO_TAB_CONTROLLER '+route)
        controller,=[n for n in work['children'] if n['name']=='TAB_CONTROLLER']
        body,=[n for n in controller['children'] if n['name']=='CONTENT']
        return body['children']


    work=one(window,route,'UILayoutRecipe')
    wrapped=not any(n['name']=='TAB_CONTROLLER' for n in work['children'])
    wrapper=False
    if wrapped:
        require(tab_name!='FF_TAB_BEHAVIOR','SHEET_NO_TAB_CONTROLLER '+route)
        children=work['children']
        if route=='SETTLEMENT_CONTROL_BUILDING_SUBPANEL':


            require([n['name'] for n in children]==['ornamental_holder','EXT_BUILDING_HEADER',
                    'container','tabs_container','Modifiers'],'SHEET_ADMIN_STRUCTURE')
            start,end=2,4
            externals=[n for child in children[start:end] for n in child['children']]
            require(all(n['class_name']=='UIExternRecipe' and
                        n['properties']['Recipe template']['value']=='UI/Controls/SelectionPanelControls'
                        for n in externals) and
                    [n['properties']['Sub recipe name']['value'] for n in externals]==[
                        'SETTLEMENT_CONTROL_BUILDING_SUBPANEL','IMPROVEMENTS_CATEGORY_ICONS',
                        'SETTLEMENT_CONTROL_ORBS','SETTLEMENT_CONTROL_TABS'],'SHEET_ADMIN_CONTROLS')
            wrapper=True
        else:
            require(len(children)>=2 and children[0]['name']=='EXT_BUILDING_HEADER','SHEET_NO_TAB_CONTROLLER '+route)
            start,end=1,2
            child=children[start]
            require(child['class_name']=='UIExternRecipe' and
                    child['properties']['Recipe template']['value']=='UI/Controls/SelectionPanelTabs','SHEET_SOURCE '+route)
            sub=child['properties']['Sub recipe name']['value']
            layout=one(tabs,sub,'UILayoutRecipe')
            wrapper=layout['properties']['Class name']['value']!='FrostpunkUITab'
            if wrapper:
                require(sub in ('CEMETERY_PANEL','EVACUATION_CENTER_PANEL','EXPEDITION_BUILDING_PANEL'),'SHEET_LAYOUT '+route)
        if wrapper:
            child=deepcopy(one(tabs,'TAB_GENERIC_EMPLOYMENT','UILayoutRecipe'))
            header=child['children'][0]
            configure(header,Text='General',Localized=False)
            child.update(name='FF_TAB_GENERAL',children=[header,*children[start:end]])
            configure(child,**{'User Tag':'FFOriginalTab'})
        donor=one(window,'GENERIC_WORKPLACE_SUBPANEL','UILayoutRecipe')
        ctrl,=[deepcopy(n) for n in donor['children'] if n['name']=='TAB_CONTROLLER']
        require(ctrl['properties']['Class name']['value']=='FrostpunkUITabControl','SHEET_CONTROLLER')
        body,=[n for n in ctrl['children'] if n['name']=='CONTENT']
        body['children']=[child]
        children[start:end]=[ctrl]
    siblings=content(window)
    tab=deepcopy(one(tabs,'TAB_GENERIC_EMPLOYMENT','UILayoutRecipe'))
    dummy=tab['children'][0]
    index=len(siblings)
    require(index and all(n['name']!=tab_name for n in siblings)
            and (tab_name!='FF_TAB_BEHAVIOR' or [n['name'] for n in siblings]==['EXT_TAB_GENERIC_EMPLOYMENT','EXT_TAB_WORKER_DETAILS'])
            and tab['properties']['Class name']['value']=='FrostpunkUITab'
            and dummy['name']=='TAB_TITLE_DUMMY','BUILDING_SHEET_TAB')
    tab.update(name=tab_name,children=[dummy])
    configure(dummy,Text=title,Localized=False)
    configure(tab,Hidden=True,**{'User Tag':'FFBehaviorTab','Use content size':False})
    root=deepcopy(one(tabs,'BUILDING_DETAILS','UIElementRecipe'))
    root.update(name='FF_BUILDING_SHEET',children=[],events={},presets=[],sounds=[],animations=[])
    configure(root,Hidden=True,Size=[331,222,0,0],Position=[0,0,0,16])
    source=one(controls,'BACK_BUTTON','UIButtonRecipe')
    for i in range(lines+buttons):
        action=i>=lines
        width=148 if action and buttons==2 else 304
        x=165.5 if width==304 else 87.5+156*(i-lines)
        y=lines*33+34 if action else i*33+24
        height=34 if action else 30
        row=deepcopy(source)
        text,=[x for x in row['children'] if x['name']=='TEXT']
        row.update(name='FF_ROW_'+str(i),children=[text],events={},sounds=[],animations=[])
        configure(row,Hidden=False,Position=[x,y,0,2],Size=[width,height,0,0],Transparent=not action,
                  **{'Bi-state':True,'Focusable with mouse':action,'Focusable with gamepad':False,
                     'Clickable with gamepad':False})
        if action:
            configure(row,Texture=r'UI\White_Box_01.dds',Color='264457f80000803f')
        for p in row['presets']:
            p['active_properties']=['Color'] if action else []
            tint={'HIGHLIGHTED':'41647c','PRESSED':'a5713d'}.get(p['name'],'264457')
            p['properties']['Color']['value']=tint+'f80000803f'
        color=('ffdb96' if not action and i in (0,3) else 'f2f7fb')+'ff0000803f'
        configure(text,Text=' ',Localized=False,Hidden=False,Transparent=False,Dock=0,
                  Position=[width/2,height/2,0,1],Size=[width,height,0,0],Color=color,
                  **{'Bottom color':color,'Upper case':False,'Font size':14 if action or i==0 else 13,
                     'Wrap text':True,'Horizontal alignment':2 if action else 0,'Vertical alignment':2})
        root['children'].append(row)
    from itertools import count
    ids=count(-1,-1)
    tab['children'].append(root)
    siblings.append(tab)
    for node in ui.walk(ctrl if wrapped else tab):
        node['offset']=next(ids)
        for preset in node['presets']:
            preset.update(offset=next(ids),owner_offset=node['offset'])
    out=ui.serialize(window)
    check=ui.parse(out)
    inserted=content(check).pop(index)
    if wrapped:
        previous,=content(check)
        if wrapper:
            require(previous['name']=='FF_TAB_GENERAL','SHEET_GENERAL')
            require(len(previous['children'])==1+end-start,'SHEET_GENERAL_CHILDREN')
        one(check,route,'UILayoutRecipe')['children'][start:start+1]=previous['children'][1:] if wrapper else [previous]
    caption,rows=inserted['children']
    require(inserted['name']==tab['name'] and caption['properties']['Text']['value']==title
            and rows['name']==root['name'] and len(rows['children'])==lines+buttons and
            ui.serialize(check)==original,'BUILDING_SHEET_ROUNDTRIP')
    if composer is not None:
        composer.put_member('templates',WINDOW,out,allow_replace=True,owner=owner_name,mode='UI_RECIPE_MERGE')
    else:
        payload['templates'][WINDOW]=out


HOUSE='a7377de655c61d9b3745e66c0f2ec651'
HUB='d3aee53d931e86bd204dab5ab7d320d1'


_bank_types=None

def use_editor_types(raw,expected):
    global _bank_types
    from pathlib import Path
    require(Path(__file__).parent.name=='Bank' and api.sha(raw)==expected,'TYPES_BANK_PROFILE')
    _bank_types=api.parse_json(raw)


def profile_data():
    from pathlib import Path
    if _bank_types is not None:return _bank_types
    registry=api.read_json(Path(__file__).with_name('BuildingTypes.json'))
    if api.platform_io:


        local=api.read_json(Path(__file__).with_name('BuildingWindows.json'))['templates']
        registry['types'].update(local['types'])
        registry['local_templates']=local
    return registry


def generator_signature(r):
    return struct.pack('<16sfI16s16s',bytes.fromhex(r['step']),r['hours'],2,
                       bytes.fromhex(r['finished']),bytes.fromhex(r['last']))


def register_generators(framework,members,common,requests,registry,*,composer=None,owner=None):
    """Enlazar los pasos compartidos de Builders e Infinito sin sustituir el tipo canónico."""
    import tree_difficulty as difficulty
    rows=[(row,registry['types'][row['base']]['generator']) for row in requests
          if registry['types'][row['base']]['phase']]
    if not rows:return
    profile=dict(indices={'common':'ab525e3d02bd8bbff5dbc0d77cdbea76f797f6319aba81250e6311bf6f884f9a'},
        members={'c988ece7':['common','19affcaf4502ed945bdd8b1550399dce2e5125351304a0e225fd8b94f4236846',
                             '679408214200b234691174a033d257e782fb4d34e4ccaf3d12c37ae92cb4184a'],
                 '5b8c693b':['common','31649796c15401dcd9674ecbc7e9aa5bbd21c7b9f2f771895bcd5ed6a30f7527',
                             'f37a8980fecda098482154e92e4995b2a8479d506828d232bccc357eac2dd05f']})
    if composer is not None:
        activity=composer.get_base_member('common',0xc988ece7,lambda fam,key: members(framework,profile,{'c988ece7':[]})[fam][key])
        raw=composer.get_member('common',0x5b8c693b,lambda fam,key: members(framework,profile,{'5b8c693b':[]})[fam][key])
    else:
        data=members(framework,profile,{name:[] for name in profile['members']})['common']
        require(common.keys().isdisjoint(data),'TYPES_GENERATOR_CONFLICT')
        activity=data[0xc988ece7]
        raw=data[0x5b8c693b]
    model=difficulty.parse(raw)
    require(difficulty.serialize(model)==raw,'TYPES_GENERATOR_DIFFICULTY')
    additions=[]
    for row,g in rows:
        if composer is not None:
            composer.claim('ast:common/5b8c693b',f"generator.{row['id']}",row.get('_owner') or owner or 'frostbuilding')



        step=bytes.fromhex(g['step'])
        require(activity.count(step)==1 and
                struct.unpack_from('<I16s',activity,activity.index(step)+16)==(g['count'],bytes.fromhex(g['canonical']))
                and (row['base']==g['canonical'])==(g['mode']=='Builders'),'TYPES_GENERATOR_SEQUENCE')
        matched=set()
        for setting,level in difficulty.levels(model):
            for m in level['modifications']:
                if (difficulty.CLASSES[m['kind']]!='GeneratorConstructionTime'
                        or row['base'] not in m['templates']):continue
                require(setting['name']=='Generator' and level['name'] not in matched
                        and row['id'] not in m['templates'] and m['templates'].count(row['base'])==1,
                        'TYPES_GENERATOR_MODIFIER')
                m['templates'].append(row['id'])
                additions.append((m['templates'],row['id']))
                matched.add(level['name'])
        require(matched=={'Easy','Hard','Frostbite'},'TYPES_GENERATOR_LEVELS')
    result=difficulty.serialize(model)
    require(difficulty.serialize(difficulty.parse(result))==result,'TYPES_GENERATOR_SERIALIZE')
    for targets,guid in reversed(additions):require(targets.pop()==guid,'TYPES_GENERATOR_ORDER')
    require(difficulty.serialize(model)==raw,'TYPES_GENERATOR_RESTORE')
    if composer is not None:
        composer.put_member('common',0x5b8c693b,result,allow_replace=True,owner=owner or 'frostbuilding',mode='STRUCTURAL_CODEC')
    else:
        common[0x5b8c693b]=result


def component_id(guid,prior):
    return bytes.fromhex(api.sha(guid+prior)[:32])


def labels(row):
    root='@Buildings/FF'+row['id']+'/'
    return dict(display=root+'Name',description=root+'Description',selection=root+'Description',title=root+'Name')


def rules(row,profile,registry):
    require(all(type(row[k]) is str for k in ('categoryOverride','accessOverride','scenario','requirementOverride') if k in row),'TYPES_OPTION')
    require(row.get('categoryOverride') in (None,*registry['tabs']) and
            row.get('requirementOverride') in (None,*registry['tech']) and
            row.get('scenario') in (None,*profile['scenarios']) and
            type(row.get('menuEnabled',True)) is bool,'TYPES_RULE')
    access=row.get('accessOverride')
    require(access is None or access==profile['access'].split(' · ')[0] or
            (access=='Sin calle' and profile['street'] and profile['access']=='Conexión a calle'),'TYPES_ACCESS')
    require(profile['phase']==('generator' in profile),'TYPES_GENERATOR_PROFILE')
    if profile['phase']:
        g=profile['generator']
        require(profile['panel']=='GENERATOR_CONSTRUCTION' and g['hours']>0 and
                g['mode'] in ('Builders','Endless') and not row.get('scenario')
                and g['step']!='0'*32 and g['finished']!='0'*32 and g['count']>0,
                'TYPES_GENERATOR_STEP')


def gate(row):
    return dict(kind='FrostpunkTechnologyRequirement',error='0'*32,error_text=None,
                technology=row['requirementOverride'])


def derive(raw,profile,spec,parts):
    import frostroles,tree_scenarios as sc
    guid=bytes.fromhex(spec['id'])
    require(api.sha(raw)==profile['sha'] and raw[:16].hex()==spec['base'] and guid not in raw,'TYPES_BASE')
    data=bytearray(raw)
    for pos in profile['components']+profile['points']:
        prior=raw[pos:pos+16]
        replacement=component_id(guid,prior)
        require(raw.count(prior)==1 and replacement not in data,'TYPES_COMPONENT')
        data[pos:pos+16]=replacement
    costs=spec['costs']
    require(type(costs) is dict and costs.keys()==profile['costs'].keys(),'TYPES_COSTS')
    for key,pos in profile['costs'].items():
        v=costs[key]
        if key=='hours' and profile['phase']:
            g=profile['generator']
            component=bytes.fromhex(g['component'])
            require(type(v) in (float,int) and v==0 and struct.unpack_from('<fI',raw,pos)==(0,2)
                    and raw.count(component+generator_signature(g))==1,'TYPES_GENERATOR_DURATION')
            continue
        require((type(v) is int or (key=='hours' and type(v) is float)) and 0<v<=16777215,'TYPES_COST')
        struct.pack_into('<f' if key=='hours' else '<i',data,pos,v)


    for pos in profile['references']:
        require(data[pos:pos+16].hex()==spec['base'],'TYPES_REFERENCE')
        data[pos:pos+16]=guid
    edits=[]
    if parts or spec['base']==HOUSE:
        for at in profile['variants']:
            data[at:at+16]=guid
    if parts:
        paths=['graphics/'+name for _,name in parts]
        matrix=struct.pack('<16f',*frostroles.IDENTITY)
        for start,end in profile['meshes']:
            edits.append((start,end,frostroles.name(paths[0])+matrix))
        at=profile['extra']
        count,=struct.unpack_from('<I',data,at)
        struct.pack_into('<I',data,at,count+len(paths)-1)
        for i,path in enumerate(paths[1:],1):
            data+=frostroles.name('ff_part_'+str(i))+frostroles.name(path)+matrix+b'\0\0\0\xff'+bytes(6)
    fields=profile['fields']
    for key,value in labels(spec).items():
        edits.append((*fields[key],frostroles.name(value)))
    edits.append((*fields['names'],bytes(4)))
    if spec.get('requirementOverride'):
        at,end=fields['show']
        count,=struct.unpack_from('<I',data,at)
        edits.append((at,end,struct.pack('<I',count+1)+data[at+4:end]+sc.encode('requirement',gate(spec))))
    if spec.get('accessOverride')=='Sin calle':
        n,=struct.unpack_from('<I',data,26)
        require(n==len(profile['components']),'TYPES_STREET_COUNT')
        struct.pack_into('<I',data,26,n-1)
        edits.append((*profile['street'],b''))
    for start,end,value in sorted(edits,reverse=True):
        data[start:end]=value
    if profile['phase']:
        g=profile['generator']
        signature=component_id(guid,bytes.fromhex(g['component']))+generator_signature(g)
        require(data.count(signature)==1,'TYPES_GENERATOR_LINK')
    return bytes(data)


def scenario_types(raw,rows,registry):
    import copy,tree_scenarios as sc
    model=sc.parse(raw)
    require(sc.serialize(model)==raw,'TYPES_SCENARIOS')
    groups={'El último otoño':'Builders','Las Arcas':'TechHaven'}
    for row in rows:
        base,guid=row['base'],row['id']
        chosen=groups.get(row.get('scenario'))
        require(bytes.fromhex(guid) not in raw,'TYPES_SCENARIO_COLLISION')
        generator=registry['types'][base].get('generator')
        if generator:
            require([g['name'] for g in model['buildings'] if base not in g['locked']]==[generator['mode']],
                    'TYPES_GENERATOR_SCENARIO')
        for group in model['buildings']:
            if base in group['locked'] or (chosen and chosen!=group['name']):
                group['locked'].append(guid)
        matched=False
        for group in model['overrides']:
            if chosen and chosen!=group['name']: continue
            for original in list(group['entries']):
                if original['template']!=base: continue
                matched=True
                clone=copy.deepcopy(original)
                clone['template']=guid
                for c in clone['components']:
                    c['id']=component_id(bytes.fromhex(guid),bytes.fromhex(c['id'])).hex()
                    for point in c.get('points',[]):
                        for node in [point]+point['spaces']:
                            node['id']=component_id(bytes.fromhex(guid),bytes.fromhex(node['id'])).hex()
                    if c['kind']=='FrostpunkBuildingComponentTemplate':
                        c.update(labels(row))
                        c['names']=[]
                        c['build_time']['value']=row['costs']['hours']
                        if row.get('requirementOverride'): c['show'].append(gate(row))
                    elif c['kind']=='FrostpunkBuildingEconomicsComponentTemplate':
                        for item in c['construction']:
                            key=registry['goods'][item['resource']]

                            if chosen: item['amount']=row['costs'][key]
                group['entries'].append(clone)
        require(not chosen or matched,'TYPES_OVERRIDE')
    out=sc.serialize(model)
    require(sc.serialize(sc.parse(out))==out,'TYPES_OVERRIDE_ROUNDTRIP')
    return out


def compile_types(framework,members,definitions,payload,*,composer=None):
    import frostmesh
    from pathlib import Path
    from gameplay_resources import ENTRY
    folder=Path(api.__file__).parent
    gameplay=api.read_json(folder/'GameplayProfile.json')
    maps=api.read_json(folder/'MapProfile.json')
    registry=profile_data()
    local=registry.get('local_templates')
    def load(key):
        profile=maps if key in maps['members'] else gameplay
        if local and key in local['members']:
            profile=local
        if composer is not None:
            return composer.get_base_member('templates',int(key,16),
                lambda fam,ident,p=profile,k=key: members(framework,p,{k:[]})[fam][ident])
        return members(framework,profile,{key:[]})['templates'][int(key,16)]
    profiles=registry['types']
    occupied={r[0] for r in ENTRY.iter_unpack((api.repository(framework)/'templates.idx').read_bytes()[11:])}
    packages={name:(path,files,pairs) for name,(_,path,files,pairs) in definitions.items() if pairs}
    extra={}
    models=frostmesh.compile_static(framework,packages,load,maps,extra,composer=composer) if packages else {}
    templates=composer.payload.setdefault('templates',{}) if composer is not None else payload.setdefault('templates',{})
    if composer is not None:
        table=composer.get_member('templates',CATALOG,lambda *_: load('fdf27723'))
    else:
        table=templates.get(CATALOG) or load('fdf27723')
    additions=[]
    if extra and composer is None:
        extra['templates'].pop(CATALOG)
        for family,rows in extra.items():
            dest=payload.setdefault(family,{})
            require(dest.keys().isdisjoint(rows),'TYPES_MESH_CONFLICT')
            dest.update(rows)
        for assets,_ in models.values():
            for refs in assets.values():
                additions.extend(refs)
    requests=[]
    kinds={}
    for owner,(rows,_,_,pairs) in definitions.items():
        require(type(rows) is list and bool(rows),'TYPES_LIMIT')
        used=set()
        owner_additions=[]
        owner_kinds={}
        for row in rows:
            require(type(row) is dict and {'id','base','title','description','costs','asset'} <= set(row)
                    and not set(row)-{'id','base','title','description','costs','asset','categoryOverride','accessOverride','menuEnabled','scenario','requirementOverride'}
                    and type(row['id']) is str and re.fullmatch('[a-f0-9]{32}',row['id']) and int(row['id'],16)
                    and type(row['base']) is str and row['base'] in profiles and type(row['asset']) is str,'TYPES_RECORD')
            for key,limit in [('title',64),('description',160)]:
                text=row[key]
                require(type(text) is str and text.strip() and text.isprintable() and len(text)<=limit
                        and not set('@<>[]')&set(text),'TYPES_TEXT')
            profile=profiles[row['base']]
            rules(row,profile,registry)
            guid=row['id']
            name='ff_type_'+guid
            member=murmur2(('graphics/'+name+'.binarytemplate').encode())
            if composer is not None:
                composer.claim('content:building_type',guid,owner)
                composer.claim('content:building_key','FF'+guid,owner)
                table=composer.get_member('templates',CATALOG,lambda *_: load('fdf27723'))
            require(member not in occupied and member not in templates and guid not in profiles and guid not in maps['dependencies'] and bytes.fromhex(guid) not in table,'TYPES_COLLISION')
            parts=[]
            if row['asset']:
                require(row['asset'] in pairs,'TYPES_MODEL')
                used.add(row['asset'])
                parts=models[owner][0][row['asset']]
            if profile['member']=='faefc19a' and not api.platform_io:
                if composer is not None and composer.has_base_update('templates',0xfaefc19a):
                    raw=composer.get_updated_member('templates',0xfaefc19a)
                else:
                    import frostupdates
                    raw=frostupdates.load(framework)[0].get('templates',{}).get(0xfaefc19a)
                require(raw is not None,'TYPES_FROST162')
            else:
                raw=load(profile['member'])
            derived=derive(raw,profile,row,parts)
            if composer is not None:
                composer.put_member('templates',member,derived,allow_replace=False,owner=owner,mode='FULL_REPLACE',is_new=True)
                owner_additions.append((guid,name))
                owner_kinds[guid]=1281
            else:
                templates[member]=derived
                additions.append((guid,name))
                kinds[guid]=1281
            req=dict(row)
            req['_owner']=owner
            requests.append(req)
        require(used==pairs.keys(),'TYPES_UNUSED_MODEL')
        if composer is not None and owner_additions:
            composer.merge_template_catalog(owner_additions,owner_kinds,owner,lambda *_: load('fdf27723'),windows=bool(api.platform_io))
    if composer is None:
        templates[CATALOG]=frostmesh.catalog(table,additions,kinds)
    common=composer.payload.setdefault('common',{}) if composer is not None else payload.setdefault('common',{})
    types_owner=next(iter(definitions)) if len(definitions)==1 else 'frostbuilding'
    if composer is not None:
        original=composer.get_member('common',0xe4b887d4,lambda fam,key: members(framework,maps,{'e4b887d4':[]})[fam][key])
    else:
        original=common.get(0xe4b887d4) or members(framework,maps,{'e4b887d4':[]})['common'][0xe4b887d4]
    adjusted=scenario_types(original,requests,registry)
    if adjusted!=original:
        if composer is not None:
            composer.put_member('common',0xe4b887d4,adjusted,allow_replace=True,owner=types_owner,mode='STRUCTURAL_CODEC')
        else:
            common[0xe4b887d4]=adjusted
    register_generators(framework,members,common,requests,registry,composer=composer,owner=types_owner)
    return requests


def register_types(payload,requests,*,composer=None,owner=None):
    out=composer.payload if composer is not None else dict(payload)
    config=out['common'][BUILDINGS]
    count,end_pos,existing_names,existing_guids=_parse_entries_span(config)
    require(count>=118 and requests and count+len(requests)<=0xffffffff,'TYPES_FROST162')
    if api.sha(config[:1193]+struct.pack('<I',118)+config[1197:7615]+config[end_pos:])!=CONFIG_SHA:
        _verify_buildings_codec(config)
    fields_by_owner={}
    all_fields={}
    rows=[]
    registry=profile_data()
    for spec in requests:
        spec_owner=spec.get('_owner') or owner or 'frostbuilding'
        key=b'FF'+spec['id'].encode()
        guid=bytes.fromhex(spec['id'])
        if composer is not None:
            composer.claim('content:building_type',spec['id'],spec_owner,allow_same_owner=True)
            composer.claim('content:building_key','FF'+spec['id'],spec_owner,allow_same_owner=True)
        tab=bytes.fromhex(registry['types'][spec['base']]['tab'])
        require(tab+bytes.fromhex(spec['base'])+b'\1' in config and guid not in existing_guids
                and key.lower() not in existing_names
                and out['templates'][CATALOG].count(guid)==2,'TYPES_REGISTRATION')
        existing_guids.add(guid)
        existing_names.add(key.lower())
        if 'categoryOverride' in spec: tab=bytes.fromhex(registry['tabs'][spec['categoryOverride']])
        rows.append(b'\1'+key+b'\0'+tab+guid+bytes([spec.get('menuEnabled',True)]))
        root=b'Buildings/'+key+b'/'
        pair={root+b'Name':spec['title'],root+b'Description':spec['description']}
        all_fields.update(pair)
        fields_by_owner.setdefault(spec_owner,{}).update(pair)
    new_config=config[:1193]+struct.pack('<I',count+len(rows))+config[1197:end_pos]+b''.join(rows)+config[end_pos:]
    _verify_buildings_codec(new_config)
    if composer is not None:
        reg_owner=owner or (next(iter(fields_by_owner)) if len(fields_by_owner)==1 else 'frostbuilding')
        composer.put_member('common',BUILDINGS,new_config,allow_replace=True,owner=reg_owner,mode='STRUCTURAL_CODEC')
        for lid,raw in list(composer.payload.get('localizations',{}).items()):
            for spec_owner,owner_fields in fields_by_owner.items():
                composer.merge_lang(lid,owner_fields,spec_owner,lambda *_,r=raw: r,
                                    additions=owner_fields.keys(),allow_same_owner=True)
        return composer.payload
    out['common']=dict(payload['common'])
    out['common'][BUILDINGS]=new_config
    out['localizations']={k:_translate(raw,all_fields) for k,raw in payload['localizations'].items()}
    return out
