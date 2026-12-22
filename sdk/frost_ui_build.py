"""Empaquetado de ilustraciones en la biblioteca nativa del mod."""
from pathlib import Path
import hashlib
import json
import re
import subprocess


def compile_images(work, sources):
    tool=work/'FrostUITexture'
    subprocess.run(['/usr/bin/clang','-Wall','-Wextra','-Werror','-O2',
                    Path(__file__).with_name('FrostUITexture.c'),'-framework','CoreGraphics',
                    '-framework','ImageIO','-framework','CoreFoundation','-o',tool],check=True)
    records={}
    header=[]
    for key,(path,fade) in sources.items():
        if not re.fullmatch('[a-z][a-z0-9_]{0,23}',key):
            raise ValueError('FROSTUI_INVALID_KEY')
        pixels=subprocess.check_output([tool,path,fade])
        if len(pixels)!=512*512*4:
            raise ValueError('FROSTUI_INVALID_IMAGE')
        records[key]=pixels
        header.append('static const unsigned char FFUI_'+key+'[] __attribute__((used))={'+
                      ','.join(map(str,pixels))+'};\n')
    return ''.join(header),records


def bind_images(folder,records):
    path=folder/'mod.json'
    spec=json.loads(path.read_bytes())
    binary=(folder/'mod.dylib').read_bytes()
    if hashlib.sha256(binary).hexdigest()!=spec['sha256']:
        raise ValueError('FROSTUI_BINARY_CHANGED')
    used=set()
    for entries in spec['mainMenu']['frostUI']['pages'].values():
        for image in entries:
            key=image['key']
            pixels=records[key]
            offset=binary.find(pixels)
            if offset<0:
                raise ValueError('FROSTUI_MISSING_IMAGE')
            image.update(offset=offset,sha256=hashlib.sha256(pixels).hexdigest())
            used.add(key)
    if used!=set(records):
        raise ValueError('FROSTUI_UNUSED_IMAGE')
    path.write_text(json.dumps(spec,ensure_ascii=False,indent=2)+'\n')
