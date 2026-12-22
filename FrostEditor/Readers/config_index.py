"""Índice transitorio de las configuraciones de Steam. Mismo orden y enlaces que F4 4.20."""
import json
from bisect import bisect_right
from collections import defaultdict
from pathlib import Path

import atlas
import corpus
import frost
import profiles

ORDER="""worldmap game behavioursystem placeactivity citizenneeds evacuation alignment
socialcomments sequences diary endlessmode automatons analytics gameplaystatistics achievements
gameerrors scene sound ui hints street fse timelapse cinematics envlight graphics snowrendering
interaction settings debug patchnotes""".split()


def decode(classes,root,member):
    data=frost.ARCHIVE.unpack('common',member)
    codec=atlas.Codec(classes)
    value=codec.parse(data,root)
    frost.require(codec.encode(root,value)==data,'Configuración sin reconstrucción exacta · '+member)
    return value,codec,data


def auxiliary(classes):
    for name,root in [('soundconfig.bin','SoundConfig'),('componentsets.bin','ComponentSetContainer')]:
        value,_,_=decode(classes,root,frost.key(name))
        for item in atlas.walk(value):
            if item['$type'] in ('SoundEntry','SoundTagEntry','ComponentSet'):
                yield item['$type'],item['GUID']


def references(nodes,codec,raw):
    fields=[r[0] for r in codec.trace]
    stack=[]
    i=0
    for pos in sorted(codec.links.keys() | codec.guids.keys()):
        while i<len(nodes) and nodes[i]['start']<=pos:
            while stack and stack[-1]['end']<=nodes[i]['start']:stack.pop()
            stack.append(nodes[i])
            i+=1
        while stack and stack[-1]['end']<=pos:stack.pop()
        node=stack[-1]
        _,kind,key,_=codec.trace[bisect_right(fields,pos)-1]
        frost.require(node['kind']==kind and pos+16<=node['end'],'Enlace fuera de la configuración')
        guid=raw[pos:pos+16].hex()
        if key=='GUID' and pos in codec.guids:
            frost.require(guid==node['guid'],'Identidad de configuración incoherente')
        elif guid!=corpus.ZERO:
            yield dict(nid=node['nid'],field=key,offset=pos,expected=codec.links.get(pos),guid=guid)


def index(templates):
    schema=json.loads(Path(__file__).with_name('ConfigLayout.json').read_bytes())
    classes=frost.layout()['classes'] | schema['classes']
    aux=set(auxiliary(classes))
    roots=schema['roots']
    order=ORDER+sorted(roots.keys()-set(ORDER))
    frost.require(set(order)==set(roots)==set(frost.CONFIGS),'Esquema de configuraciones incompleto')
    nodes=[]
    links=[]
    targets=defaultdict(list)
    for name in order:
        member=frost.key('configs/frostpunk'+name+'config.bin')
        value,codec,raw=decode(classes,roots[name],member)
        ids={}
        first=len(nodes)
        for obj,parent,key,slot in corpus.objects(value):
            nid=len(nodes)+1
            ids[id(obj)]=nid
            label=obj.get('Name') or obj.get('Activity name')
            guid=obj.get('GUID')
            kind=obj['$type']
            nodes.append(dict(nid=nid,config=name,resource=member,parent=ids.get(id(parent)),field=key,
                              slot=slot,kind=kind,start=obj['$at'],end=obj['$end'],guid=guid,
                              name=label if isinstance(label,str) else None))
            if guid and guid!=corpus.ZERO:
                targets[guid].append(set(profiles.hierarchy(classes,kind)))
        for link in references(nodes[first:],codec,raw):
            link['config']=name
            links.append(link)
    for link in links:
        expected,guid=link['expected'],link['guid']
        if expected is None:
            frost.require(guid in templates,'Referencia a plantilla desconocida · '+guid)
            status='template_161'
        elif sum(expected in kinds for kinds in targets.get(guid,[]))==1:
            status='typed'
        else:
            frost.require((expected,guid) in aux,'Referencia no resuelta · '+guid+' · '+expected)
            status='external'
        link['status']=status
    frost.require((len(nodes),len(links))==(101216,39375),'Inventario de configuraciones incompleto')
    links.sort(key=lambda link:(link['nid'],link['offset']))
    return nodes,links
