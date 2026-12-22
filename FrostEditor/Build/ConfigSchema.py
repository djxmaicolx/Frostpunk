"""Actualización de mantenimiento del esquema del lector. No interviene al preparar la caché."""
import json
from pathlib import Path
import sys


def main(source, destination):
    schema=json.loads(source.read_bytes())
    common=json.loads(destination.with_name('Layout.json').read_bytes())['classes']
    types={}
    for name,row in schema['classes'].items():
        fields={'base':row['base'],'fields':[p[:2] for p in row['fields']]}
        if name in common:
            if common[name]!=fields:raise ValueError('Discrepancia en el esquema común · '+name)
        else:
            types[name]=fields
    reduced=dict(classes=types,roots=schema['roots'])
    destination.write_text(json.dumps(reduced,ensure_ascii=False,separators=(',',':'),sort_keys=True)+'\n')

if __name__=='__main__':main(*map(Path,sys.argv[1:]))
