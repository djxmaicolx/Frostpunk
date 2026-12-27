"""Compile SDK recipes without bundling game files."""
import json
import struct
from pathlib import Path


def generate(sdk, output):
    from system_recipes import limits
    rows = []
    formats = {'bool': '?', 'byte': 'B', 'ushort': 'H', 'int': 'i', 'float': 'f'}
    for path in sorted(sdk.glob('Wave_*/*/bundle/mod.json')):
        meta = json.loads((path.parents[1] / 'TEMPLATE_META.json').read_bytes())
        fmt = '<' + formats[meta['kind']]
        doc = json.loads(next((path.parent / 'Config').glob('*.frostconfig.json')).read_bytes())
        target = doc['targets']['1.6.1']
        if (doc['id'] != meta['mod_id'] or doc['resourceId'] != meta['resourceId']
            or target['baseSha256'] != meta['baseSha256']
            or target['afterSha256'] != meta['afterSha256']
            or target['edits'] != [[meta['offset'], struct.calcsize(fmt), struct.pack(fmt,meta['after']).hex()]]):
            raise ValueError(path)
        row = {k:meta[k] for k in ('name','wave','scenario','field','kind','targetFamily','resourceId',
                                   'resourcePath','offset','baseSha256','afterSha256')}
        row.update(id=meta['system_id'], signal=meta['ui_signal'].replace('`',''),
                   before=float(meta['before']), example=float(meta['after']), overlap=meta['frost162_overlap'])
        row['minimum'],row['maximum']=limits(row)
        rows.append(row)
    if len(rows) != 149 or len({r['id'] for r in rows}) != len(rows):
        raise ValueError('Missing or duplicate catalog entries')
    output.write_text(json.dumps(rows,ensure_ascii=False,sort_keys=True,indent=2)+'\n')


if __name__ == '__main__':
    import sys
    sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
    generate(Path(sys.argv[1]), Path(sys.argv[2]))
