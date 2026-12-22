from sequences import strict_zip
"""Ensayo F7 en memoria. No produce paquetes ni escribe en la instalación."""
import math
import re
import struct
from spatial import scenes, hierarchy, rows, check


def checked_point(p):
    check(type(p) is list and len(p)==2 and all(type(x) in (float,int) and math.isfinite(x) and abs(x)<=10000 for x in p),'Punto XZ')
    return p


def layout(design,row,model,codec,catalog,view):
    world=hierarchy(model,catalog)
    items=model['items']
    originals=scenes.frost.load(row)
    changes={}
    def place(guid,target):
        x,z=checked_point(target)
        matrix=world[items[guid]['parent']]
        current=world[guid][3]
        dx,dz=x-current[0],z-current[2]
        if dx==dz==0:
            return
        a,b=matrix[0][0],matrix[0][2]
        c,d=matrix[2][0],matrix[2][2]
        det=a*d-b*c
        check(abs(det)>1e-6,'Marco degenerado')
        local=rows(items[guid]['body']['Local location matrix'])[3]
        changes[guid]=(local[:],target)
        local[0]+=(dx*d-dz*c)/det
        local[2]+=(dz*a-dx*b)/det

    anchors=0
    for guid,target in design['anchors'].items():
        if guid.startswith('new-'):
            continue
        item=items[guid]
        check(item['depth']==1 and re.fullmatch(r'Generator_(?:Builders_)?000|Stockpiles_\d+|PrimarySurvivorsSpawnFlag.*',item['name']),'Referencia inicial')
        place(guid,target)
        anchors+=1
    rings=[r for group in view['loops'] for r in group]
    zones=design.get('zones')
    # Si cambia la topología no se puede asociar una posición nueva por índice con certeza.
    same=zones is not None and list(map(len,rings))==list(map(len,zones))
    if same:
        for ring,edited in strict_zip(rings,zones):
            for guid,target in strict_zip(ring,edited):
                place(guid,target)
    binary=scenes.encode(model,codec)
    check(len(binary)==len(originals),'Tamaño de escena')
    restored=scenes.decode(binary,codec,catalog)
    after=hierarchy(restored,catalog)
    for guid,(before,target) in changes.items():
        p=after[guid][3]
        check(math.dist([p[0],p[2]],target)<0.002,'Precisión de posición')
        local=rows(restored['items'][guid]['body']['Local location matrix'])[3]
        local[:]=before
    check(scenes.encode(restored,codec)==originals,'Restauración de escena')
    return dict(anchors=anchors,positions=len(changes),zones=same,sceneChanged=binary!=originals)


def ordered(original,selected):
    # Conservar orden y repeticiones de las listas que ya tenía el escenario.
    return [k for k in original if k in selected]+sorted(set(selected)-set(original))


def conditions(rule):
    import missions as m
    sources=m.resources()[m.CURRENT]
    model,_,index,_=m.decode(m.CURRENT,sources)
    scenario=index['scenarios'][rule['scenario']]
    check(scenario['enabled'],'Escenario inactivo')
    def one(name):
        key,=scenario[name]
        return index[name][key]

    original=m.frost.load(sources['scenarios'])
    scenario['time']=dict(hour=rule['hour'],minute=rule['minute'])
    for table,field,key,amount,lookup,values in [
        ('populations','distribution','social_class','count','class',rule['population']),
        ('resources','amounts','resource','amount','resource',rule['supplies'])]:
        entries=one(table)[field]
        by_name={v['name']:k for k,v in index[lookup].items()}
        present={item[key]:item for item in entries}
        for name,value in values.items():
            check(type(value) is int and 0<=value<=1000000,'Cantidad')
            guid=by_name[name]
            if guid in present:
                present[guid][amount]=value
            elif value:
                entry={key:guid,amount:value}
                if field=='distribution':
                    entry['families']=0
                entries.append(entry)
    research=one('technologies')
    check(set(rule['researched']+rule['available'])<=index['tech'].keys(),'Tecnología')
    research['starting']=ordered(research['starting'],rule['researched'])
    binary=m.s.serialize(model)
    read=m.s.parse(binary)
    check(m.s.serialize(read)==binary and m.s.indexes(read)['scenarios'][scenario['id']]['time']==scenario['time'],'Relectura de Scenarios')
    # Restaurar en el modelo releído únicamente las filas modificadas.
    base=m.s.indexes(m.s.parse(original))
    for table in ('scenarios','populations','resources','technologies'):
        key=scenario['id'] if table=='scenarios' else one(table)['id']
        m.s.indexes(read)[table][key].update(base[table][key])
    check(m.s.serialize(read)==original,'Restauración de Scenarios')

    raw=m.frost.load(sources['technologies'])
    tech=m.tables.parse_tech(raw,'M')
    group=next(v for v in tech['scenarios'] if v['id']==research['tech_set'])
    initial=group['ids']
    group['ids']=ordered(initial,rule['available'])
    rebuilt=m.tables.encode_tech(tech)
    copy=m.tables.parse_tech(rebuilt,'M')
    back=next(v for v in copy['scenarios'] if v['id']==group['id'])
    check(back['ids']==group['ids'] and m.tables.encode_tech(copy)==rebuilt,'Relectura de Technologies')
    back['ids']=initial
    check(m.tables.encode_tech(copy)==raw,'Restauración de Technologies')
    return dict(scenarioChanged=binary!=original,techChanged=rebuilt!=raw)
