from pathlib import Path
import json,sys,os
root=Path(os.environ['TMPDIR']).resolve()
if any(root.glob('*.frostproject')):
    raise SystemExit('Usa un temporal sin proyectos previos.')
fw=Path(os.environ['FROSTPUNK_APP']).parent/'FrostFramework'
code=fw/'Developer/AppEntry'
native='--native' in sys.argv
if native:
    sys.path[:0]=[str(code/'MapDocuments.zip'),str(code)]
    from project import Project
else:
    sys.path[:0]=[os.environ['FROSTEDITOR_CODE'],str(code)]
    from Build.project import Project
profile=json.loads((code/'MapProfile.json').read_bytes())
terrain=json.loads((code/'TerrainProfile.json').read_bytes())
print(list(profile['roles']['resources']))
for scene in profile['cities']:
    p=Project.new(scene,profile,name='Intercambio')
    p.ident='prueba_mapa'
    p.place_resource(next(iter(profile['roles']['resources'])),80,70,7)
    if scene=='13c36b98':
        # The game opens A New Home as a blank canvas. A separate path
        # covers the standard scene required by the system ZIP.
        p.blank=native
        import frostterrain as ft, gameplay_resources as gp
        base=fw.parent/'Frostpunk.app/Contents/Resources'
        index=(base/'textures-s3.idx').read_bytes()
        entries={key:row for key,*row in gp.ENTRY.iter_unpack(index[11:])}
        k,digest=terrain[scene]['entries']['H']
        with (base/'textures-s3.dat').open('rb') as stream:
            raw=ft.original(stream,entries,int(k,16),digest,True)
        p.bind_height(raw,terrain)
        p.brush('raise',85,84,11,3)
    p.save(root/(scene+'.frostproject'))
