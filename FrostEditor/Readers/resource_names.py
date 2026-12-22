import struct

from collections import defaultdict

from frostarchive import check, murmur2, read_index, read_script

CONFIGS = """
abilities achievements agentstatistics alignment analytics automatons behavioursystem blueprints
buildings cinematics citizenneeds customscenarios debug diary difficulty dilemmas economy effects
endlessmode environment envlight evacuation fse game gameerrors gameevents gameplaystatistics
graphics hints interaction messages modifiers patchnotes placeactivity population quests scenarios
scene sequences settings snowrendering socialcomments society sound street technologies timelapse
tutorial ui unlocks worldmap
""".split()

def template_index(b):
    return template_layout(b)[0]

def template_layout(b):
    """Catálogo y posiciones para extender una carpeta sin reescribir las demás."""

    magic,n=struct.unpack_from('<II',b)
    check(magic==0xc0deeeef,magic)
    pos=8
    names={}
    records={}
    for _ in range(n):
        end=b.index(0,pos)
        key,kind=struct.unpack_from('<16sI',b,end+1)
        check(key not in names,key)
        records[key]=pos
        names[key]=dict(name=b[pos:end].decode('utf8','backslashreplace'),kind=kind,key=key.hex())
        pos=end+21
    end_of_records=pos
    folders=defaultdict(list)
    def number():
        nonlocal pos
        pos+=4
        return struct.unpack_from('<I',b,pos-4)[0]
    def folder(prefix):
        nonlocal pos
        check(len(prefix)<128,'Jerarquía de carpetas excesiva')
        size=number()
        check(0<size<=len(b)-pos,'Longitud de carpeta inválida')
        part=b[pos:pos+size-1].decode('utf8','backslashreplace')
        pos+=size
        check(b[pos-1]==0,pos)
        path=prefix+[part]
        folders["/".join(path)].append(pos)
        for _ in range(number()):
            key=b[pos:pos+16];pos+=16
            names[key].setdefault('folders',[]).append('/'.join(path))
        for _ in range(number()):
            folder(path)
    folder([])
    check(pos==len(b),(pos,len(b)))
    return names,records,end_of_records,folders
