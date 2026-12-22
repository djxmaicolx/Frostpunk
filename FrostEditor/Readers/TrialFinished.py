"""Mallas de partida de las plantillas terminadas. No activa estados posteriores de otras obras."""
from contextlib import closing
from functools import lru_cache
import json
import math
from pathlib import Path
import sqlite3

import entities
import frost
import scenes
import spatial
import supplement

check=frost.require
PHASE='FrostpunkGeneratorConstructionComponentTemplate'
TARGETS=('Finished construction template','Finished construction template if last in step')


def generate(folder):
    folder=Path(folder)
    cards=json.loads((folder/'BuildingCards.json').read_bytes())
    assets={r['id']:r for r in json.loads((folder/'Assets.json').read_bytes())}
    schema=dict(scenes.profile.schema())
    schema.update(json.loads(Path(__file__).with_name('BuildingLayout.json').read_bytes()))
    codec=entities.Codec(schema)
    patches=supplement.read()['templates']
    with closing(frost.db_open()) as db:
        db.row_factory=sqlite3.Row
        rows={r['key']:r for r in entities.inventory(db)}
        catalog=scenes.templates(db)
    by_file={r['id']:k for k,r in catalog.items() if r['id']}

    @lru_cache(maxsize=None)
    def body(key):
        row=rows[key]
        raw=patches.get(int(row['id'],16)) or frost.load(row)
        model=codec.decode_template(raw,row)
        check(codec.serialize(model)==raw,'Relectura de plantilla de construcción · '+row['id'])
        return model['body']

    def pieces(key,trail=(),parent=spatial.IDENTITY):
        check(key not in trail,'Ciclo de plantilla terminada')
        b=body(key)
        check(not b['Ignore parent rotation'] and not b['Ignore parent scale'],
              'Base de pieza sin perfil · '+key)
        groups=[b,*b.get('Element groups',[])]
        if not trail:
            # Excluir marcadores, colisiones y luces del propio controlador.
            groups=[g for g in groups if g.get('Name')=='GFX']
            check(len(groups)==1,'Grupo gráfico ausente o ambiguo · '+key)
        for group in groups:
            for e in group['Elements']:
                if e['HiddenInGame']:continue
                path=e['Template name']
                check(bool(path),'Elemento sin plantilla · '+key)
                member=frost.key(path.replace(chr(92),'/').lower()+'.binarytemplate')
                target=by_file[member]
                kind=catalog[target]['kind']
                if kind not in (1,5,1281):continue
                check(not e['Parent bone name'] and not e['Children'],'Anclaje de pieza sin perfil · '+member)
                matrix=[spatial.transform(v,parent) for v in spatial.rows(e['Location matrix'])]
                if kind!=1:
                    yield from pieces(target,trail+(key,),matrix)
                    continue
                asset=assets.get(member)
                check(asset is not None and (not asset.get('external') or (folder/'Models'/(member+'.json')).is_file()),
                      'Malla terminada sin recurso local · '+member)
                flat=[x for v in matrix for x in v[:3]]
                check(len(flat)==12 and all(map(math.isfinite,flat)),'Matriz no finita · '+member)
                yield [member,flat]

    result={}
    phases=0
    for key,card in cards.items():
        if key not in rows:continue
        for c in body(key)['Components']:
            if c['$type']!=PHASE:continue
            check(card['member']==rows[key]['id'],'Identidad de fase distinta')
            phases+=1
            for field in TARGETS:
                target=c[field]
                if target=='0'*32:continue
                parts=list(pieces(target))
                check(parts and target not in result,'Destino terminado ausente o repetido · '+target)
                result[target]=parts
    check((phases,len(result))==(12,13),'Número de destinos terminados incompatible')
    (folder/'TrialFinished.json').write_text(json.dumps(result,allow_nan=False,separators=(',',':'),sort_keys=True))
    print('Fases',phases,'destinos',len(result),'piezas',sum(map(len,result.values())),flush=True)
