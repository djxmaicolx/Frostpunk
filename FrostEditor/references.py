"""Referencias voluntarias. La preparación básica nunca exige grabaciones."""
import base64
import os
from pathlib import Path
import subprocess
from unicodedata import normalize

def folders(prefix):
    location=os.environ.get('FROST_REFERENCES')
    if not location:
        return []
    root=Path(location)
    return [root]+[p for p in root.iterdir() if p.is_dir() and not p.is_symlink() and p.name.startswith(prefix)]

def frame(path, height, seconds=None):
    seek=[] if seconds is None else ['-ss',str(seconds)]
    data=subprocess.check_output(['ffmpeg','-nostdin','-loglevel','error',*seek,'-i',str(path),
        '-frames:v','1','-vf',f'scale=1512:{height}','-q:v','2','-f','image2pipe','-c:v','mjpeg','-'],timeout=60)
    if not data.startswith(b'\xff\xd8'):
        raise ValueError(f'No hay imagen en {path.name} a los {seconds} s')
    return 'data:image/jpeg;base64,'+base64.b64encode(data).decode('ascii')

def attach(city):
    for root in folders('Capturas de los mapas'):
        for p in sorted(root.iterdir()):
            if p.is_symlink():continue
            if p.is_file() and p.stem==city['id'] and p.suffix.lower() in ('.png','.jpg','.jpeg'):
                city['photo']=frame(p,982)
            if not p.is_dir() or not normalize('NFC',p.name).endswith(' - '+city['title']):continue
            photo=next(iter(sorted(p.glob('C*Referencia*'))),None)
            video=next(iter(sorted(p.glob('*.mov'))),None)
            if photo:city['photo']=frame(photo,982)
            if video:
                city['frame']=frame(video,949,city['chapters'][0][0])
                city['detail']=frame(video,949,city['seconds'])
