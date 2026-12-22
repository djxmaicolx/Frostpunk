"""Contrasta en desarrollo todos los campos usados por los lectores autónomos."""
import json
from pathlib import Path
import sqlite3
import sys

here=Path(__file__).resolve().parent
sys.path.insert(0,str(here.parent/'Readers'))
import config_index
import frost
import selector_profile


def compare(db,actual,query):
    source=db.execute(query)
    for row in actual:
        expected=next(source)
        assert all(expected[k]==v for k,v in row.items()),(row,dict(expected))
    assert next(source,None) is None
    print(len(actual),'registros equivalentes')


def check(reference):
    controls=selector_profile.generate(shared=False)
    assert controls==json.loads((here/'SelectorContracts.json').read_bytes())
    extended=selector_profile.generate()
    close=extended['bindings']['FrostpunkUIWorldMapSelectionPanel'].pop('CLOSE_BUTTON')
    assert close==[dict(method='OnCloseButtonClicked',address='0x10095b430',site='0x100019a28',
                        receiver='0x1002e2bd9',calls=['FrostpunkUIPanelControllerBase::Close'])]
    if not extended['bindings']['FrostpunkUIWorldMapSelectionPanel']:
        del extended['bindings']['FrostpunkUIWorldMapSelectionPanel']
    assert extended==controls
    print(len(controls['registry']),'selectores con receptores e inicializadores cotejados')
    templates=frost.template_index(frost.ARCHIVE.unpack('templates',frost.key('templateinfo.bin')))
    nodes,links=config_index.index({r['key'] for r in templates.values()})
    db=sqlite3.connect(reference.resolve(strict=True).as_uri()+'?mode=ro&immutable=1',uri=True)
    db.row_factory=sqlite3.Row
    try:
        compare(db,nodes,"select * from node join member using(mid) where version='1.6.1' order by nid")
        compare(db,links,"select * from link join member using(mid) where version='1.6.1' and status!='zero' order by nid,offset")
    finally:db.close()

if __name__=='__main__':check(Path(sys.argv[1]))
