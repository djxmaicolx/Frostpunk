"""Índice de autoría local. Selección estática del perfil Steam macOS."""
import re
import base64
import json
from pathlib import Path
import buildings
import selection as selector
import sqlite3

import abilities
import atlas
import campaigns
import frost
import ui
from tree_assets import sprite

SCENARIOS = {'Default':'Un nuevo hogar', 'Endless':'Infinito', 'TechHaven':'Las Arcas',
             'Builders':'El último otoño', 'Refugees':'Refugiados', 'Winterhome':'La caída de Invernia',
             'Reconquest':'Al límite'}
def short(key):
    return key.removeprefix('Frostpunk').removesuffix('ComponentTemplate')

def generate(db,folder,idx,report,catalog,lang,tech):
    db.row_factory=sqlite3.Row
    def raw(key):
        return frost.load(db.execute('select * from resource where id=?',(key,)).fetchone())
    def local(value,default=''):
        if not value: return default
        return (lang['spanish'].get(value.lstrip('@').encode()) or [default])[0].strip()
    actions={a['id']:local(a['display'],a['name']) for a in abilities.parse(raw('178fb6fb'))['entries']}
    config=raw('0c67454b')
    window=ui.parse(raw('b30fcbf7'))['screen']
    tabs={}
    for n in ui.walk(window):
        key=n['name'] or ''
        if '_SUBPANEL' in key and not key.startswith('EXT_'):
            tabs[key.removesuffix('_SUBPANEL')]=[p['name'][8:] for p in ui.walk(n)
                if (p['name'] or '').startswith('EXT_TAB_')]
    captions={}
    for tab in ui.walk(ui.parse(raw('c47309dd'))['screen']):
        if (tab['name'] or '').startswith('TAB_'):
            for title in ui.walk(tab):
                if title['name']=='TAB_TITLE_DUMMY':
                    key=title['properties']['Text']['value']
                    captions[tab['name'][4:]]='Presos' if (key or '').endswith('ConvictTabName') else local(key,key.split('/')[-1] if key else '')
                    break
    for alias,key in [('PATIENTS_DETAILS','PATIENT_DETAILS'),('RESIDENTS_DETAILS','RESIDENT_DETAILS'),
                      ('COUNCI_SQUARE','COUNCIL_SQUARE')]:
        captions[alias]=captions.get(key,'')
    schema=dict(campaigns.scenes.profile.schema())
    schema.update(json.loads(Path(__file__).with_name('BuildingLayout.json').read_bytes()))
    codec=campaigns.scenes.entities.Codec(schema)
    binary=frost.ARCHIVE.unpack('common',frost.key('componentsets.bin'))
    groups=codec.parse(binary,'ComponentSetContainer')
    frost.require(codec.encode('ComponentSetContainer',groups)==binary,'Reconstrucción de conjuntos')
    sets={g['GUID']:g for g in groups['Component sets']}
    def inherited(keys,seen):
        for key in keys:
            if key in seen: continue
            seen.add(key)
            group=sets[key]
            yield group
            yield from inherited(group['Component sets'],seen)
    refs={r['key']:r for r in campaigns.spatial.graphics.inventory(db)}
    paths={p:refs[k] for k,p in db.execute('select key,path from template') if p and k in refs}
    patch=add_statue(db,folder,codec,idx,report,catalog,lang,refs,paths)
    def body(row):
        return codec.decode_template(patch.get(row['id']) or frost.load(row),row)['body']
    def meshes(b,parents=(),matrix=campaigns.spatial.IDENTITY):
        for el in atlas.walk(b):
            if el['$type']!='CompoundTemplateElement': continue
            slot=el['Name'].lower().lstrip('~')
            if not parents and slot not in ('mesh','def_mesh','main','mesh_one'): continue
            if parents and (slot.startswith('mesh__') or el['HiddenInGame'] or slot.startswith(('scene_', 'fx'))): continue
            ref=paths.get(el['Template name'].lower().replace('\\','/')+'.binarytemplate')
            if not ref or ref['label']=='BlackBox': continue
            local=campaigns.spatial.rows(el['Location matrix'])
            world=[campaigns.spatial.transform(v,matrix) for v in local]
            if ref['kind']==1:
                yield [ref['id'],[x for v in world for x in v[:3]]]
            elif ref['kind'] in (5,1281):
                frost.require(ref['key'] not in parents,'Ciclo de modelo')
                yield from meshes(body(ref),parents+(ref['key'],),world)
    def requirement(node):
        if 'children' in node:
            return 'Grupo '+str(node['operator'])+' ('+' · '.join(map(requirement,node['children']))+')'
        values=[]
        for kind,label in [('technology','Investigación'),('law','Ley'),('building','Edificio'),
                           ('scenario','Escenario'),('category','Categoría'),('unlock','Desbloqueo'),('policy','Política')]:
            if kind not in node: continue
            guid=node[kind]
            value=report['targets'][kind].get(guid) or guid
            if kind=='technology': value=tech.get(guid,value)
            if kind=='scenario': value=SCENARIOS.get(str(value).title(),value)
            if kind=='building': value=catalog['objects'].get(guid,{}).get('name',value)
            values.append(label+' · '+str(value))
        for key in ('comparison','count','active','constructed','negate'):
            if key not in node: continue
            if key=='count': values.append('cantidad '+str(node[key]))
            if key=='comparison': values.append('comparador '+str(node[key]))
            if key=='active' and node[key]: values.append('solo activos')
            if key=='constructed' and node[key]: values.append('solo terminados')
            if key=='negate' and node[key]: values.insert(0,'Excluir')
        return ' '.join(values) or node['kind']
    result={}
    pictures=folder/'Interiors'
    pictures.mkdir(exist_ok=True)
    for guid,entry in idx['entries'].items():
        if not entry['enabled']: continue
        row=refs[guid]
        b=body(row)
        parts=list(meshes(b))
        frost.require(bool(parts),'Modelo ausente '+row['label'])
        groups=list(inherited(b['Component sets'],set()))
        comps={short(v['$type']):v for v in b['Components']}
        for g in groups:
            for v in g['Components']: comps.setdefault(short(v['$type']),v)
        selection=comps.get('Selection',{})
        group=selection.get('Selection group','0'*32)
        match=re.search(rb'\x01([ -~]+)\0'+re.escape(bytes.fromhex(group)),config) if int(group,16) else None
        groupName=match[1].decode() if match else 'Sin grupo directo'
        custom=selection.get('Custom selection subpanel',-1)
        route=selector.city(comps,custom,home=selector.has_home(comps),
                            remove_costs=bool(comps.get('BurialPlace',{}).get('Remove single body costs')))
        base=idx['templates'][guid]['components']
        def variant(scenario,overrides):
            diff={short(c['kind']):c for c in overrides}
            building=diff.get('Building',base['building'])
            econ=diff.get('BuildingEconomics',base['economics'])
            req=[label+' · '+requirement(node) for key,label in [('show','Visibilidad'),('construction','Obra'),
                 ('conversion','Conversión'),('deconstruction','Desmontaje')] for node in building[key]]
            costs={idx['goods'][a['resource']]['name'].lower().replace(' ','_'):a['amount'] for a in econ['construction']}
            costs['hours']=building['build_time']['value']
            work=diff.get('Workplace',comps.get('Workplace',{}))
            facts=[]
            if scenario:
                for key in ('PlaceForAgent','ResourceGathering','ExpeditionSending'):
                    if key in diff:
                        for field,title in [('points','Puntos de actividad'),('sources','Fuentes de recursos'),('pois','Puntos de actividad')]:
                            if isinstance(diff[key].get(field),list): facts.append(title+' · '+str(len(diff[key][field])))
            if 'generator' in base:
                facts.append('Fase del generador · %g h'%base['generator']['duration']['value'])
            if work:
                facts.append('Personal mínimo declarado · '+str(work.get('workers',work.get('Required workers'))))
                for shift in work.get('Work shifts',[]):
                    facts.append('Turno · '+' – '.join('%02d:%02d'%(shift[k]['Hour'],shift[k]['Minute']) for k in ('Start time','End time')))
            if 'TemperatureModification' in comps:
                for t in comps['TemperatureModification']['Temperature modifications']:
                    facts.append('Modificación térmica · %+.1f'%t['Temperature modification'])
            if 'heater' in base:
                for level in base['heater']['levels']:
                    facts.append('Radio %g · '%level['radius']+', '.join('%g %s'%(a['amount'],idx['goods'][a['resource']]['name']) for a in level['upkeep']))
            if row['label']=='SteamHub':
                facts.append('Encendido y horario por unidad · depende de la central')
            access='Sobre una calle' if building['streets'] else ('Conexión a calle' if 'BuildingStreetConnection' in comps else 'Sin conexión directa declarada')
            if 'PlacementAreaBinding' in comps: access+=' · área específica'
            for key,label in [('min_ring','Anillo mínimo'),('max_ring','Anillo máximo')]:
                if building[key] is not None: access+=' · '+label+' '+str(building[key])
            if not building['constructible']: facts.append('Construcción directa desactivada')
            if building['deconstructible']: facts.append('Desmontaje · %g h'%building['remove_time']['value'])
            ids=diff['Abilities']['abilities'] if 'Abilities' in diff else comps.get('Abilities',{}).get('Abilities',[])
            image=frost.key(building['interior']['texture'].lower().replace('\\','/').removesuffix('.dds')+'.texture')
            dest=pictures/(image+'.png')
            if not dest.exists(): sprite(db,image,dest,preview=True,raw=patch.get(image))
            return dict(scenario=scenario,changes=sorted(diff),costs=costs,access=access,requirements=req,
                description=local(building['selection']) or local(building['description']),image=image,
                facts=facts,actions=list(dict.fromkeys(actions.get(key,key) for key in ids)))
        variants=[variant('',[])]
        for groupRow in idx['overrides'].values():
            for override in groupRow['entries']:
                if override['template']==guid:
                    variants.append(variant(SCENARIOS[groupRow['name']],override['components']))
        result[guid]=dict(entry=entry['name'],template=row['label'],member=row['id'],models=parts,
            components=sorted(comps),sets=[g['Name'] for g in groups],group=groupName,selector=custom,
            panel=route,tabs=tabs[route],captions=[{'RESOURCE_PROCESSING_NO_INFINITE':'Producción','CEMETERY_PANEL':'Cementerio','CONVICTS':'Presos','CONVICT_TAB':'Presos'}.get(t) or captions.get(t) or t.replace('_',' ').capitalize() for t in tabs[route]],variants=variants,
            locked=[SCENARIOS[g['name']] for g in report['locks'] if guid in g['locked']])
    frost.require(set(result)=={k for k,v in catalog['objects'].items() if v['category']!='Recetas'},'Catálogo incompleto')
    return result

def add_statue(db,folder,codec,idx,report,catalog,lang,refs,paths):
    # El perfil opcional de Frost162 se lee como datos. Sin el parche queda el catálogo Steam.
    root=frost.ARCHIVE.base.parents[2]/'FrostFramework/updates/v1.6.2'
    manifest=root/'update.json'
    if not manifest.is_file() or manifest.stat().st_size>8*1024*1024: return {}
    raw=manifest.read_bytes()
    if frost.digest(raw)!='d94980a97191c3abc355a12d1c3d8853cc980fb347cf8a0ba2cae4873f92e9ab': return {}
    profile={r['key']:r for r in json.loads(raw)['resources']}
    def member(key):
        row=profile[key]
        path=root/(row['family']+'-'+key+'.bin')
        frost.require(path.stat().st_size<=32*1024*1024,'Tamaño de suplemento')
        data=path.read_bytes()
        frost.require(frost.digest(data)==row['result'],'Recurso de Frost162 distinto · '+key)
        return data
    data=frost.ARCHIVE.unpack('common','7ba8d72d')
    for start,length,hexdata in reversed(profile['7ba8d72d']['edits']):
        data=data[:start]+bytes.fromhex(hexdata)+data[start+length:]
    frost.require(frost.digest(data)==profile['7ba8d72d']['result'],'Buildings de Frost162')
    model=buildings.parse(data)
    entry,=[e for e in model['entries'] if e['template'] not in idx['entries']]
    key=entry['template']
    binary=member('faefc19a')
    ref=refs[key]=dict(id='faefc19a',key=key,label='Statue',kind=1281)
    obj=codec.decode_template(binary,ref)
    frost.require(codec.serialize(obj)==binary,'Reconstrucción de Statue')
    fields={k:buildings.component(binary,v) for k,v in [('building',buildings.BUILDING),('economics',buildings.ECONOMICS)]}
    idx['templates'][key]=dict(components=fields)
    idx['entries'][key]=entry
    report['targets']['unlock'][fields['building']['show'][0]['unlock']]='UnlockStatue · Infinito'
    report['targets']['building'][key]='Statue'
    for k,value in profile['93d6426a']['edits'].items():
        lang['spanish'][k.encode()]=[value]
    title=lang['spanish'][fields['building']['display'][1:].encode()][0].strip()
    catalog['objects'][key]=dict(name=title+' · Frost162',category='Público',visible=True,fields=[])
    path='graphics/buildings/statue/bld_statue.binarytemplate'
    meshID=frost.key(path)
    blob=member(meshID)
    row=paths[path]=dict(id=meshID,label='BLD_Statue',key=blob[:16].hex(),kind=1)
    class Palette(campaigns.Palette):
        def color(self,block):
            for token in re.findall(rb'[ -~]{3,170}\.dds',block,re.I):
                if b'_alb_' not in token.lower(): continue
                name=token.decode().lower()[:-4]+'.texture'
                identity=frost.key(name)
                return self.texture(dict(id=identity,resolved=name),raw=member(identity))
    palette=Palette(db)
    mesh=campaigns.geometry(row,codec,palette,preview=True,raw=blob)
    models=folder/'Supplement'
    models.mkdir(exist_ok=True)
    (models/(meshID+'.json')).write_text(json.dumps(mesh,allow_nan=False))
    for image,value in palette.images.items():
        (models/(image+'.image')).write_bytes(base64.b64decode(value,validate=True))
    return {'faefc19a':binary,'bd9afe0a':member('bd9afe0a')}
