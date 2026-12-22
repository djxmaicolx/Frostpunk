"""Conserva las referencias externas y la jerarquía, incluida la parte común del selector."""
import json
import selector_profile
import frost,ui

def prop(node,key):
    return node['properties'][key]['value']

def find(node,name):
    # UIElementRecipe::FindSubRecipeByName 0x1010784b0. Disabled y Hidden son independientes.
    if prop(node,'Disabled')!=0:return None
    if node['name']==name:return node
    for child in node['children']:
        match=find(child,name)
        if match is not None:return match

def external(screens,n):
    path=(prop(n,'Recipe template') or '').replace(chr(92),'/').lower()
    member=frost.key(path+'.binarytemplate')
    target=find(screens[member],prop(n,'Sub recipe name')) if member in screens else None
    return member,target

# UIExternRecipe::OverrideProperties, 0x10107ee10. Nunca modificar la plantilla compartida.
def override(source,target):
    keys=['Position','Dock','Anchor left','Anchor top','Anchor right','Anchor bottom',
          'Anchor no resize','Hidden','Ignore layout','Anchor by','Anchor']
    if not source['Use recipe size']:keys+=['Size','Scale','Selection frame']
    if source['Modal']:keys.append('Modal')
    return {**target,**{k:source[k] for k in keys}}

def expand(screens,node,stack=()):
    if prop(node,'Disabled'):return
    if node['class_name']=='UIExternRecipe':
        member,target=external(screens,node)
        if target:
            ref=(member,target['offset'])
            if ref in stack:raise ValueError('Referencia circular '+str(ref))
            children=expand(screens,target,stack+(ref,))
            root=next(children)
            props=override(compact(node['properties']),compact(root['properties']))
            yield dict(root,name=node['name'],properties={k:{'value':v} for k,v in props.items()})
            yield from children
            return
        # 0x10107ea93 y 0x10107edf1, elemento vacío con las propiedades del externo.
        node=dict(node,class_name='UIElementRecipe')
    yield node
    for child in node['children']:
        yield from expand(screens,child,stack)

# Llamadas directas a la inicialización de la base en OnInstantiation.
BASE={
    'BuildingHeader':'SelectionHeader','CitizenHeader':'SelectionHeader','WorldMapEntityHeader':'SelectionHeader',
    'SelectedCitizensDetails':'CitizensDetails',
    'ResidentsDetails':'CitizensDetails','WorkersDetails':'ResidentsDetails','PatientsDetails':'ResidentsDetails',
    'PrisonersDetails':'ResidentsDetails','ChildrenInKidsShelterDetails':'ResidentsDetails',
    'TroublemakersDetails':'CitizensDetails','ConstructionSiteConvictsDetails':'CitizensDetails',
}
PARENTS={'FrostpunkUI'+k+'Control':'FrostpunkUI'+v+'Control' for k,v in BASE.items()}

def compact(v):
    if isinstance(v,list):return [compact(item) for item in v]
    if not isinstance(v,dict):return v
    if set(v)=={'offset','end','value'}:return compact(v['value'])
    return {k:compact(x) for k,x in v.items()}

def compile_tree(screens,routes,folder,labels):
    profile=selector_profile.generate(pointer=True)
    registered=profile['registry']
    assert registered.keys()<=routes.keys()
    nodes={}
    missing=[]
    links=0
    def visit(member,n,stack=()):
        nonlocal links
        uid=member+':'+str(n['offset'])
        if uid in stack:raise ValueError('Ciclo '+uid)
        if uid in nodes:return uid
        p=compact(n['properties'])
        data=dict(name=n['name'] or '',kind=n['class_name'][2:-6],attributes=p,
                  presets=compact(n['presets']),events=compact(n['events']),
                  animations=compact(n['animations']),sounds=compact(n['sounds']))
        key=p.get('Text')
        if key:
            data['label']=(labels.get(key.lstrip('@').encode()) or [''])[0] if p.get('Localized') else key
        trail=stack+(uid,)
        data['children']=[visit(member,c,trail) for c in n['children']]
        if n['class_name']=='UIExternRecipe' and not p['Disabled']:
            k,target=external(screens,n)
            if target:
                data['link']=visit(k,target,trail)
                links+=1
            else:
                missing.append((uid,k,p['Sub recipe name']))
                data['fallback']='Element'
        nodes[uid]=data
        return uid
    roots={}
    for member in ('b30fcbf7','6df966a9'):
        roots[member]=visit(member,screens[member])
        panel,=[v for v in ui.walk(screens[member]) if v['name']=='PANEL']
        for n in panel['children']:
            if '_SUBPANEL' not in (n['name'] or ''):continue
            route=n['name'].removesuffix('_SUBPANEL')
            info=registered.get(route)
            dest=routes[route]
            dest.update(root=visit(member,n),world=member=='6df966a9',registration=info,buttons=[])
            if info:assert info['world']==dest['world']
            def descend(uid,parents,path):
                node=nodes[uid]
                attrs=node['attributes']
                if attrs['Disabled']:return
                owner=attrs['Class name']
                chain=[]
                while owner:
                    chain.append(owner)
                    owner=PARENTS.get(owner)
                chain+=parents
                key=node['name']
                if node['kind']=='Button':
                    receivers=[]
                    if info:
                        for cls in chain:
                            found=profile['bindings'].get(cls,{}).get(key)
                            if found:
                                receivers=[dict(owner=cls,**v) for v in found]
                                break
                    init=next((v for cls in chain if (v:=profile['initializers'].get(cls,{}).get(key))),None)
                    button=dict(name=key,node=uid,path=path,receivers=receivers,initializer=init)
                    # El registro de ayuda es independiente del receptor de la orden.
                    # El recorrido recursivo comprobado parte del panel de ciudad.
                    if info and not info['world']:
                        tips=[]
                        if attrs['Tooltip'] and attrs['Tooltip localized']:
                            tips=[dict(key=attrs['Tooltip'],site='0x10062c017')]
                        if init and init['owner']=='FrostpunkUIWorkRigorInfoControl' and key=='SINGLE_BUTTON_RIGOR':
                            tips=profile['pointer']['rigor']
                        if tips:
                            button['pointer']=dict(receivers=profile['pointer']['receivers'],tips=[
                                dict(v,text=(labels.get(v['key'].encode()) or [''])[0]) for v in tips])
                    dest['buttons'].append(button)
                if 'link' in node:descend(node['link'],chain,path+[-1])
                for i,child in enumerate(node['children']):descend(child,chain,path+[i])
            parents=[info['owner']] if info else []
            if info and info['world']:parents.append('FrostpunkUIWorldMapSelectionPanel')
            descend(dest['root'],parents,[])
    for n in nodes.values():
        if 'link' in n:
            target=nodes[n['link']]
            if 'link' in target:raise ValueError('Externo anidado sin verificar')
            n['instance']=override(n['attributes'],target['attributes'])
    print('Jerarquía',len(nodes),'nodos',links,'referencias externas. Sin destino',missing)
    textures={}
    fonts={}
    for n in nodes.values():
        a=n['attributes']
        if a['Disabled']:continue
        for p in [a]+[v['properties'] for v in n['presets'] if 'Texture' in v['active_properties']]:
            if p.get('Texture'):
                path=p['Texture'].replace(chr(92),'/').lower()
                key=frost.key(path.removesuffix('.dds')+'.texture')
                assert key in frost.ARCHIVE.entries('textures-s3'),path
                name=path.split('/')[-1].removesuffix('.dds')
                assert textures.setdefault(name,key)==key
        if a.get('Font'):
            font=a['Font'].lower()
            key=frost.key('fonts/'+font+'.binfont')
            assert key in frost.ARCHIVE.entries('common'),font
            fonts[font]=key
    # Las fuentes se resuelven por miembro. Hay binfont de más de 200 MiB.
    out=dict(roots=roots,nodes=nodes,missing=missing,textures=textures,fonts=fonts)
    (folder/'Tree.json').write_text(json.dumps(out,ensure_ascii=False,separators=(',',':'),allow_nan=False))
    from Build.ButtonLayers import compile_buttons
    compile_buttons(nodes,routes,folder)
    from Build.RecipeDrawing import compile_drawing
    compile_drawing(nodes,routes,folder)
    return textures
