"""Aplicar deltas declarativos a las tablas verificadas de 1.6.1, antes de publicar la sesión."""
from copy import deepcopy
from graphlib import TopologicalSorter
from pathlib import Path
import math
import re
import struct
import uuid

import integration as api

require=api.require
ZERO='0'*32
TABLE={'law':'aee5c154','category':'aee5c154','tech':'7e91730e','tab':'7e91730e',
       'event':'51306bed','dilemma':'5ee5324d','campaign':'e4b887d4','modifier':'be751249','effect':'38894864'}
FIELD={'law':'laws','category':'categories','tab':'tabs','tech':'entries','modifier':'entries','effect':'effects'}
TEXT=set('label display description short texts positive negative popup subtitle text effect_text disabled result_text result_title type_text greeting error_text'.split())
MATERIALS={'Wood','Steel','SteamCore','70d293b013abfa917740e9288fac3f55','8a6c636316bf2186d44671d9f1ae484c'}


def paths(framework):
    folder=api.safe_path(framework,'Maps')
    if not folder.exists():
        return []
    return sorted(p for p in folder.iterdir() if not p.name.startswith('.') and p.name.lower().endswith('.frosttree.json'))


def clean(x):
    if isinstance(x,dict):
        return {k:clean(v) for k,v in x.items() if k not in ('at','end','codec')}
    if isinstance(x,(tuple,list)):
        return list(map(clean,x))
    return x


def same(x,y):
    if isinstance(x,dict):
        return isinstance(y,dict) and x.keys()==y.keys() and all(same(v,y[k]) for k,v in x.items())
    if isinstance(x,list):
        return isinstance(y,list) and len(x)==len(y) and all(same(a,b) for a,b in zip(x,y))
    if type(y)==float:
        return type(x) in (float,int) and math.isclose(x,y,rel_tol=1e-6)
    return type(x)==type(y) and x==y


def plans(files):
    changes={}
    for f in files:
        raw,info=api.read_verified(f,max_bytes=api.DOCUMENT_BYTES)
        if isinstance(files,dict) and files[f] is not None:
            require(files[f]==info['sha256'],'TREES_CHANGED '+f.name)
        p=api.parse_json(raw)
        require(isinstance(p,dict) and set(p)=={'schema','changes'} and p['schema']=='FrostTrees/1'
                and isinstance(p['changes'],list) and p['changes'],'Proyecto de árboles incompatible')
        for c in p['changes']:
            require(isinstance(c,dict) and set(c)<={'id','copy','type','set','campaigns'} and
                    c['type'] in (*FIELD,'event','dilemma') and isinstance(c['set'],dict)
                    and isinstance(c.get('campaigns',{}),dict) and (c['set'] or c.get('campaigns') or c.get('copy')),
                    'Cambio de árbol inválido')
            key=c['id']
            require(re.fullmatch('[a-f0-9]{32}',key) and key!=ZERO and key not in changes,
                    'Identificador repetido o incompatible en '+f.name)
            changes[key]=c
    return changes


def plan_entries(files, owners=None):
    """Leer múltiples proyectos FrostTrees/1 preservando el propietario para fusión por (tabla, guid, campo)."""
    entries=[]
    for f in files:
        raw,info=api.read_verified(f,max_bytes=api.DOCUMENT_BYTES)
        if isinstance(files,dict) and files[f] is not None:
            require(files[f]==info['sha256'],'TREES_CHANGED '+f.name)
        owner=(owners or {}).get(f) or f'legacy:{Path(str(f)).name}'
        p=api.parse_json(raw)
        require(isinstance(p,dict) and set(p)=={'schema','changes'} and p['schema']=='FrostTrees/1'
                and isinstance(p['changes'],list) and p['changes'],'Proyecto de árboles incompatible')
        for c in p['changes']:
            require(isinstance(c,dict) and set(c)<={'id','copy','type','set','campaigns'} and
                    c['type'] in (*FIELD,'event','dilemma') and isinstance(c['set'],dict)
                    and isinstance(c.get('campaigns',{}),dict) and (c['set'] or c.get('campaigns') or c.get('copy')),
                    'Cambio de árbol inválido')
            key=c['id']
            require(re.fullmatch('[a-f0-9]{32}',key) and key!=ZERO,
                    'Identificador repetido o incompatible en '+f.name)
            entries.append((owner,c))
    return entries


def localized(value,field,key,lang,depth=0):
    require(depth<50,'Demasiados niveles de efectos')
    if isinstance(value,list):
        return [localized(x,field,key+'/'+str(i),lang,depth+1) for i,x in enumerate(value)]
    if isinstance(value,dict):
        if '$text' in value:
            text=value['$text']
            require(set(value)=={'$text'} and field in TEXT and isinstance(text,str) and len(text)<=8192
                    and '\0' not in text,'Texto de árbol inválido')
            lang[key.encode()]=text
            return '@'+key
        require(not {'at','end','codec'}.intersection(value),'Metadatos internos')
        return {k:localized(v,k,key+'/'+k,lang,depth+1) for k,v in value.items()}
    return value


def toggle(items,key,on):
    require(type(on)==bool,'Estado de campaña inválido')
    if on and key not in items:
        items.append(key)
    elif not on and key in items:
        items.remove(key)


def campaign(sc,tech,c):
    kind,key=c['type'],c['id']
    def find(rows,id):
        return next(x for x in rows if x['id']==id)
    for sid,states in c.get('campaigns',{}).items():
        scene=find(sc['scenarios'],sid)
        require(scene['enabled'] and isinstance(states,dict) and states,'Campaña inválida')
        if kind=='tech':
            require(set(states)<={'available','starting'},'Estado de tecnología')
            config=find(sc['technologies'],scene['technologies'][0])
            group=find(tech['scenarios'],config['tech_set'])['ids']
            if 'available' in states:
                toggle(group,key,states['available'])
            if 'starting' in states:
                toggle(config['starting'],key,states['starting'])
            require(key not in config['starting'] or key in group,'Activa la investigación antes de darla por hecha')
        else:
            require(kind=='law' and set(states)<={'locked','starting'},'Estado de ley')
            if not scene['laws']:
                group=uuid.uuid5(uuid.NAMESPACE_URL,'FrostEditor/Laws/'+sid).hex
                sc['laws'].append(dict(name='Editor_'+sid,id=group,starting=[],locked=[]))
                scene['laws'].append(group)
            config=find(sc['laws'],scene['laws'][0])
            for field,on in states.items():
                toggle(config[field],key,on)
            require(key not in config['locked'] or key not in config['starting'],'Ley inicial bloqueada')


def check_graph(kind,doc,soc):
    law=kind=='law'
    rows=soc.index(doc['laws' if law else 'entries'])
    tabs=soc.index(doc['categories' if law else 'tabs'])
    graph=TopologicalSorter()
    for key,x in rows.items():
        require(isinstance(x['name'],str) and x['name'] and (x['category'] in tabs if law else x['tab'] in tabs or x['tab']==ZERO),
                'Falta el nombre, libro o pestaña')
        if law:
            require(x['base_time']['value']>=0 and all(abs(v)<=100 for v in x['grid'].values()),'Tiempo o posición de ley')
        else:
            require(len(x['texts'])==3 and x['hours']>=0 and x['mode'] in (0,1,2) and x['state'] in (0,1) and
                    all(abs(v)<=100 for v in x['cell']) and x['tag'] in ('TECH_ENTRY','GOAL_ENTRY')
                    and all(k in MATERIALS and v>=0 for k,v in x['cost']),'Coste, posición o tiempo de investigación')

        direct={id(n) for n in soc.walk(x['requirements' if law else 'needs'])}
        for leaf in soc.walk([x['requirements'],x['show_requirements'],x['generator_missing']] if law else [x['needs'],x['conditions']]):
            if leaf['kind']=='FrostpunkCompositeRequirement':
                op=leaf['operator' if law else 'op']
                require(op in (0,1,2) and leaf['children'] and (op!=2 or len(leaf['children'])==1),'Requisito compuesto incompleto')
            if leaf['kind']==('FrostpunkSociotechRequirement' if law else 'FrostpunkTechnologyRequirement'):
                parent=leaf['law' if law else 'id']
                require(parent in rows,'Requisito inexistente en '+x['name'])
                if id(leaf) in direct:
                    graph.add(key,parent)
    try:
        graph.prepare()
    except ValueError as e:
        raise ValueError('Camino circular en '+rows[e.args[1][0]]['name']) from e


def apply(framework,members,payload,files,*,composer=None,owners=None):
    try:
        if composer is not None:
            return build(framework,members,payload,plan_entries(files,owners),composer=composer)
        return build(framework,members,payload,plans(files))
    except (AttributeError,IndexError,KeyError,OverflowError,RecursionError,StopIteration,TypeError,struct.error) as error:
        raise ValueError('Estructura incompatible en los árboles · '+str(error)[:120]) from error


def build(framework,members,payload,changes,*,composer=None):
    import tree_modifiers as modifiers, tree_effects as effects
    import tree_society as soc, tree_scenarios as sc, tree_tables as tech
    import tree_dilemmas as dilemmas, tree_gameevents as events
    if isinstance(changes,dict):
        entries=[('frosttrees',c) for c in changes.values()]
    else:
        entries=list(changes)
    profile=api.read_json(Path(__file__).with_name('TreeProfile.json'))
    codecs={TABLE[k]:(m.parse,m.serialize) for k,m in [('law',soc),('event',events),('dilemma',dilemmas),('campaign',sc),('modifier',modifiers),('effect',effects)]}
    codecs[TABLE['tech']]=tech.parse_tech,tech.encode_tech
    modified={TABLE[c['type']] for _,c in entries}
    if any(c.get('campaigns') for _,c in entries):
        modified.add(TABLE['campaign'])
    needed=set(modified)
    if any(c['type'] in ('event','law') for _,c in entries):
        needed.add(TABLE['dilemma'])
    if any(c['type'] in ('law','tech','effect','event','dilemma') for _,c in entries):
        needed.update((TABLE['modifier'],TABLE['effect']))


    table_owners={}
    if composer is not None:
        for owner,c in entries:
            kind,key=c['type'],c['id']
            table_hex=TABLE[kind]
            table_owners.setdefault(table_hex,[]).append(owner)
            if 'copy' in c:
                composer.claim(f'ast:common/{table_hex}',f'{key}.__copy__',owner)
                composer.claim('campaign:tree_node',f'{kind}:{key}',owner)
            for field in sorted(c['set']):
                composer.claim(f'ast:common/{table_hex}',f'{key}.{field}',owner)
            for sid,states in sorted(c.get('campaigns',{}).items()):
                table_owners.setdefault(TABLE['campaign'],[]).append(owner)
                for state_key in sorted(states):
                    composer.claim(f'ast:common/{TABLE["campaign"]}',f'{sid}.{kind}.{key}.{state_key}',owner)

    common=composer.payload.setdefault('common',{}) if composer is not None else payload.setdefault('common',{})
    if composer is not None:
        def load_table(fam,ident):
            return members(framework,profile,{f'{ident:08x}':[]})[fam][ident]
        docs={k:codecs[k][0](composer.get_member('common',int(k,16),load_table)) for k in needed}
    else:
        original=members(framework,profile,{k:[] for k in needed if int(k,16) not in common}).get('common',{})
        docs={k:codecs[k][0]((common if int(k,16) in common else original)[int(k,16)]) for k in needed}

    ids,groups,lang={},{},{}
    lang_by_owner={}
    for kind,k in TABLE.items():
        if k not in docs or kind=='campaign':
            continue
        model=docs[k]
        lists=[model[FIELD[kind]]] if kind in FIELD else [x['entries'] for x in model['directories']]
        groups[kind]={x['id']:rows for rows in lists for x in rows}
        ids[kind]=soc.index(x for rows in lists for x in rows)

    for _,c in entries:
        if 'copy' in c:
            key,kind,src=c['id'],c['type'],c['copy']
            require(src in groups[kind] and all(key not in m for m in ids.values()),'Plantilla o identidad de copia inválida')
            row=deepcopy(ids[kind][src])
            row['id']=key
            groups[kind][src].append(row)
            ids[kind][key]=row
    for owner,c in entries:
        key,kind=c['id'],c['type']
        row=ids[kind][key]
        require(c['set'].keys()<=row.keys()-{'id','kind','at','end','codec'},'Propiedad de árbol desconocida')
        local_lang={}
        row.update(localized(c['set'],'','Generated/FrostEditor/'+key,local_lang))
        if local_lang:
            lang.update(local_lang)
            lang_by_owner.setdefault(owner,{}).update(local_lang)
        if 'copy' in c:
            for field in ('triggers','choices'):
                for j,part in enumerate(row.get(field,[])):
                    part['id']=uuid.uuid5(uuid.UUID(key),field+str(j)).hex

            for j,node in enumerate(soc.walk(row)):
                if 'guid' in node and node['kind']=='FrostpunkTimedEffect':
                    node['guid']=uuid.uuid5(uuid.UUID(key),'timer'+str(j)).hex
                if node['kind']=='FrostpunkRandomizedEffect' and 'id' in node:
                    node['id']=uuid.uuid5(uuid.UUID(key),'random'+str(j)).hex
                if kind=='tech' and node['kind']=='FrostpunkTechnologyRequirement' and node['id']==c['copy'] and node in list(soc.walk(row['conditions'])):
                    node['id']=key
        if kind=='tech':
            refs=row['global_ids']+[pair[1] for pair in row['places']+row['other']]
            require(all(k in ids['modifier'] for k in refs),'Modificador de investigación inexistente')
        if kind=='law':
            require(all(x['modifier'] in ids['modifier'] for x in row['entity_modifiers']),'Modificador de ley inexistente')
        for node in soc.walk(row):
            if node['kind']=='FrostpunkPredefinedEffect' and 'effect' in ids:
                require(node['reference'] in ids['effect'],'Efecto predefinido inexistente')
            if node['kind'] in ('FrostpunkApplyModifierEffect','FrostpunkRemoveModifierEffect'):
                require(node['modifier'] in ids['modifier'],'Modificador inexistente')
        if c.get('campaigns'):
            campaign(docs[TABLE['campaign']],docs.get(TABLE['tech']),c)
        if kind in ('law','event'):
            for node in soc.walk(row):
                target=node.get('dilemma',ZERO)
                require(target==ZERO or target in ids['dilemma'],'Dilema inexistente')
    for kind in ('law','tech'):
        if TABLE[kind] in modified:
            check_graph(kind,docs[TABLE[kind]],soc)
    for k in sorted(modified):
        read,write=codecs[k]
        output=write(docs[k])
        require(len(output)<=8388608,'Tabla demasiado grande')
        verify=read(output)
        require(same(clean(docs[k]),clean(verify)) and write(verify)==output,'Campo no representable en '+k)
        if composer is not None:
            owners_for_table=sorted(set(table_owners.get(k,['frosttrees'])))
            t_owner=owners_for_table[0] if len(owners_for_table)==1 else 'frosttrees'
            composer.put_member('common',int(k,16),output,allow_replace=True,owner=t_owner,mode='STRUCTURAL_CODEC')
        else:
            common[int(k,16)]=output
    if lang:
        if composer is not None:
            def load_lang(fam,ident):
                return members(framework,profile,{f'{ident:08x}':[]})[fam][ident]
            for lid in (0x93d6426a,0x781880b4):
                for owner,owner_texts in lang_by_owner.items():
                    composer.merge_lang(lid,owner_texts,owner,load_lang,additions=owner_texts.keys())
        else:
            pack=payload.setdefault('localizations',{})
            for k,b in members(framework,profile,{'93d6426a':[],'781880b4':[]})['localizations'].items():
                require(k not in pack,'Conflicto de idiomas')
                rows=tech.parse_lang(b)
                require(lang.keys().isdisjoint(key for _,key,_ in rows),'Texto duplicado')
                rows.extend((0,key,v) for key,v in sorted(lang.items()))
                out=tech.encode_lang(rows)
                require(tech.encode_lang(tech.parse_lang(out))==out,'Idioma no representable')
                pack[k]=out
    return dict(changes=len(entries),texts=len(lang),tables=sorted(modified))
