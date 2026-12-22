"""Catálogo privado de la instalación local. El ZIP de proyecto lleva únicamente deltas."""
from pathlib import Path
import json
import re
import sqlite3
import struct
import subprocess
import sys
import tempfile

src=Path(__file__).resolve().parent
sys.path[:0]=[str(src/'Readers'),str(src)]
import laws,missions,gameevents,dilemmas,tables,modifiers,effects,unlocks


def sprite(db,key,path,preview=False,raw=None):
    row=db.execute("select * from resource where pack='textures-s3' and id=?",(key,)).fetchone()
    if raw is None: raw=laws.frost.ARCHIVE.read(row)
    w,h,fmt,n=struct.unpack_from('<4I',raw)
    x,y,length=struct.unpack_from('<HHI',raw,16+8*(n-1))
    if fmt==21:
        if length!=x*y*4:raise ValueError('Longitud BGRA')
        pixels=(32,65,0,32,0xff0000,0xff00,0xff,0xff000000)
    elif fmt in (int.from_bytes(b'DXT1','little'),int.from_bytes(b'DXT5','little')):
        block=8 if fmt==int.from_bytes(b'DXT1','little') else 16
        if length!=((x+3)//4)*((y+3)//4)*block:raise ValueError('Longitud de textura comprimida')
        pixels=(32,4,fmt,0,0,0,0,0)
    else:raise ValueError('Formato de textura no previsto')
    header=b'DDS '+struct.pack('<31I',124,0x81007,y,x,length,0,1,*[0]*11,*pixels,4096,0,0,0,0)
    with tempfile.NamedTemporaryFile(suffix='.dds') as file:
        file.write(header+raw[-length:])
        file.flush()
        filters=['-vf','scale=512:512:force_original_aspect_ratio=decrease'] if preview else []
        subprocess.run(['ffmpeg','-loglevel','error','-y','-i',file.name,'-frames:v','1',*filters,str(path)],check=True)
    return [x,y]


def export(folder):
    folder.mkdir(exist_ok=True)
    lib=laws.resources()
    langs=laws.translations(lib)
    s,_=laws.decoded(lib[laws.CURRENT])
    source=missions.resources()[missions.CURRENT]
    sc,_,idx,_=missions.decode(missions.CURRENT,source)
    tech=tables.parse_tech(missions.frost.load(source['technologies']),'M')
    for row in tech['entries']:
        for k in ('source','sha','scenarios','tab_name'):
            row.pop(k)
    catalog=dict(law=s['laws'],category=s['categories'],tab=tech['tabs'],tech=tech['entries'])
    labels={}
    def clean(x):
        if isinstance(x,dict):
            return {k:clean(v) for k,v in x.items() if k not in ('at','end','codec')}
        if isinstance(x,(tuple,list)):
            return list(map(clean,x))
        if isinstance(x,str) and x.startswith('@'):
            for lang in ('spanish','english'):
                values=langs[lang].get(x[1:].encode())
                if values and values[0]:
                    labels[x]=values[0]
                    break
        return x
    dirs={}
    with laws.frost.db_open() as db:
        db.row_factory=sqlite3.Row
        for kind,codec,key in [('event',gameevents,'51306bed'),('dilemma',dilemmas,'5ee5324d')]:
            data=db.execute("select * from resource where pack='common' and id=?",(key,)).fetchone()
            rows=catalog[kind]=[]
            for d in codec.parse(laws.frost.load(data))['directories']:
                for row in d['entries']:
                    rows.append(row)
                    tags=' '.join(x['kind'] for x in laws.s.walk(row))
                    world=bool(re.search(r'world.?map|frostland|expedition|scout|settlement|outpost|exploration|world.?site',d['name']+' '+row['name']+' '+tags,re.I))
                    dirs[row['id']]=[d['name'],world,d['id']]
        def data_for(key,codec):
            row=db.execute("select * from resource where pack='common' and id=?",(key,)).fetchone()
            return codec.parse(laws.frost.load(row))
        catalog['modifier']=data_for('be751249',modifiers)['entries']
        catalog['effect']=data_for('38894864',effects)['effects']
        unlock_names={x['id']:x['name'] for x in data_for('75c34e75',unlocks)['entries']}
        import vanilla_assets, world_assets
        names=dict(DEFAULT='Nuevo hogar',TechHaven='Las arcas',REFUGEES='Refugiados',WINTERHOME='La caída de Invernia',
                   BUILDERS='El último otoño',Reconquest='Al límite')
        worlds=world_assets.export(db,folder,sc,idx,langs['spanish'],names)
        (folder/'Worlds.js').write_text('const WORLDS='+json.dumps(worlds,ensure_ascii=False,separators=(',',':'))+';')
        art={}
        textures=laws.frost.Textures(db.execute("select * from resource where pack='textures-s3'"))
        gallery=folder/'Gallery'
        gallery.mkdir(exist_ok=True)
        for r in catalog['dilemma']:
            for layer in ('foreground','background'):
                t=(r.get(layer) or {}).get('texture')
                if not t or t in art: continue
                key=textures.get(t.lower().replace(chr(92),'/').removesuffix('.dds')+'.texture')
                if not key: continue
                key=key['id']
                if key not in art.values(): sprite(db,key,gallery/(key+'.png'),preview=True)
                art[t]=key
        print(len(set(art.values())),'imágenes de dilemas')

        vanilla_assets.export(db,folder,laws.frost.ARCHIVE,sprite,langs,sc)
        sprite(db,'476dca10',folder/'tech.png')
        sprite(db,'49d3b6d7',folder/'law.png')
    campaigns=[]
    for r in sc['scenarios']:
        if not r['enabled']:
            continue
        config=idx['technologies'][r['technologies'][0]]
        law=idx['laws'][r['laws'][0]] if r['laws'] else dict(starting=[],locked=[])
        campaigns.append(dict(id=r['id'],name=names[r['name']],starting=law['starting']+config['starting'],
                              directories=[g for k in r['events'] for g in idx['events'][k]['directories']],locked=law['locked'],available=idx['sets'][config['tech_set']]['ids']))
    catalog=clean(catalog)
    objects=folder.parent/'Catalog.json'
    entities={k:x['name'] for k,x in json.loads(objects.read_bytes())['objects'].items()} if objects.exists() else {}
    data=dict(art=art,catalog=catalog,labels=labels,dirs=dirs,campaigns=campaigns,unlocks=unlock_names,entities=entities,
              policies={p['id']:p['name'] for x in s['issues'] for p in x['policies']})
    (folder/'Base.js').write_text('const DATA='+json.dumps(data,separators=(',',':'),ensure_ascii=False)+';')
    print({k:len(v) for k,v in catalog.items()},len(labels),'textos',sum(d[1] for d in dirs.values()),'posibles eventos y dilemas de Frostland')


if __name__=='__main__':
    export(Path(sys.argv[1]))
