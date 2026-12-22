"""Separa los datos de autor de los descriptores de Liquid. Solo interviene en la compilación."""
import json
from pathlib import Path
import struct
import sys
import tempfile
import zipfile

def extract(source,folder):
    sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'Readers'))
    import custom_city,graphics,scenes
    folder.mkdir()
    with tempfile.TemporaryDirectory() as work:
        path=Path(work)/'motion.zip'
        custom_city.build_motion(source,path)
        with zipfile.ZipFile(path) as archive:
            parts={k:archive.read(k) for k in archive.namelist()}
    raw=parts.pop('iv04_elevacion')
    codec=scenes.entities.Codec(scenes.profile.schema())
    fx=graphics.decode_template(raw,dict(key=raw[:16].hex(),id='iv04_elevacion',kind=7),codec)
    tracks={}
    for e in fx['Element definitions']['Element definitions']:
        name=e['Description']
        tracks[name]={channel:[e[channel]['Constant value'],e[channel]['Keys']] for channel in ('Position','Rotation')}
        mesh=parts.pop(name)
        count,stride=struct.unpack_from('<II',mesh,445)
        assert stride==36 and 0<count<=65535
        end=473+count*stride
        n=struct.unpack_from('<I',mesh,end)[0]
        # Cajas XYZ y UV propias, contador, vértices del modelo Blender e índices de las caras.
        geo=mesh[56:88]+mesh[293:325]+struct.pack('<II',count,n)+mesh[473:end]+mesh[end+20:end+20+n*6]
        (folder/(name+'.vertices')).write_bytes(geo)
    assert len(tracks)==33 and len(parts)==2
    (folder/'Invernia.tracks').write_text(json.dumps(tracks,separators=(',',':'),allow_nan=False))
    for channel in ('ALB','NOR'):
        # Colores y normales procedurales del script del autor, sin el encabezado del juego.
        (folder/(channel+'.bc3')).write_bytes(parts['FF_Invernia04_'+channel+'_00.texture'][144:])

if __name__=='__main__':extract(*map(Path,sys.argv[1:]))
