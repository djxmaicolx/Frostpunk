"""Check Swift revisions with the installed selector offline."""
from pathlib import Path
import json
import os
import sys

root=Path(os.environ['TMPDIR']).resolve()
code=Path(os.environ['FROSTPUNK_APP']).parent/'FrostFramework/Developer/AppEntry'
sys.path[:0]=[str(code/'MapDocuments.zip'),str(code)]
from project import Project
from designs import Designs
from story import SCENES
from preview import live_catalog

profile=json.loads((code/'MapProfile.json').read_bytes())
assets=live_catalog(profile,Project.new(SCENES[0],profile))
# Exclude the original map fixtures and system ZIPs.
returned=root/'Returned'
returned.mkdir()
for file in root.glob('????????-*.frostproject'):
    file.rename(returned/file.name)
assert len(list(returned.iterdir()))==15
selector=Designs(profile,returned,assets)
projects=[selector.open(row['key']) for row in selector.rows()]
assert {p.scene for p in projects}==set(SCENES) and len(projects)==7
assert all(p.blank and p._objects[0]['amount']==7 for p in projects)
home=[p for p in projects if p.scene=='13c36b98']
assert len(home)==2 and all(p.terrain for p in home) and home[0].terrain!=home[1].terrain
print('MAP_SELECTOR_OK',len(SCENES),'escenas de historia,',len(projects),'revisiones')
