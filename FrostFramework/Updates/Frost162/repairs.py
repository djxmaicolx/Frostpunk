"""Restaurar dos intervalos vacíos presentes en los DAT originales de Mac."""
import hashlib
from verify_162 import arc,check

INTRO = 0x40f078c3
ALBEDO = 0x8f0ecf18


def read_movie(root):
    dat,index=arc.read_index(root/'videos.idx')
    (size,n,pos,flag),=index[INTRO]
    check(flag==0 and size==n==132451272,'Formato del vídeo de Invernia')
    with dat.open('rb') as f:
        f.seek(pos)
        raw=f.read(size)
    check(len(raw)==size and raw.startswith(b'OggS'),'Vídeo incompleto')
    return raw


def patch(before,after,start,count):
    stop=start+count
    check(before[start:stop]==bytes(count) and any(after[start:stop]) and len(before)==len(after)
          and memoryview(before)[:start]==memoryview(after)[:start]
          and memoryview(before)[stop:]==memoryview(after)[stop:], 'Diferencia fuera del intervalo vacío')
    return [start,count,after[start:stop].hex()]


def repair(mac,windows,add_file):
    from content import texture
    before,after=[texture(arc.read_index(p/'textures-s3.idx'),ALBEDO) for p in (mac,windows)]
    patch(before,after,1430912,36864)
    check(hashlib.sha256(after).hexdigest()=='4b47df12c7446bbda5b80007d836913fcf1a1e8d246951b0fd53d06bbc67b3d9',
          'Referencia de evacuación')
    add_file('textures-s3',ALBEDO,after,True)
    before,after=map(read_movie,(mac,windows))
    sha=lambda data:hashlib.sha256(data).hexdigest()
    check(sha(before)=='bbd75b832efaeb1ebaaf625e92ed4909d26807ae8de654c4b6044f4f3e47f82e'
          and sha(after)=='34ee52092f3865c29a61bc21b7d29128001f8a21d2057dbc96c4e71f6dd5e65c',
          'Referencia de Invernia')
    return dict(family='videos',key=f'{INTRO:08x}',base=sha(before),stream=sha(before),
                result=sha(prebuffer(after)),index=sha((mac/'videos.idx').read_bytes()),
                edits=[patch(before,after,41848832,94208)])


def prebuffer(raw):
    """Adelantar páginas Vorbis enteras al inicio. Cada pista conserva su orden y sus tiempos."""
    import struct
    view = memoryview(raw)
    audio, video = [], []
    pos = 0
    while pos < len(raw):
        check(raw[pos:pos+4] == b'OggS', 'Cabecera Ogg')
        header = pos + 27 + raw[pos+26]
        end = header + sum(view[pos+27:header])
        granule, serial, seq = struct.unpack_from('<qII', raw, pos+6)
        if serial == 1385195012 and 2 <= seq <= 8:
            audio.append(view[pos:end])
        else:
            video.append(view[pos:end])
            if serial == 1698864200 and granule > 0:
                frame = (granule >> 6) + (granule & 63)
                if frame in (1, 42, 84, 126, 168):
                    video.extend([None] * (3 if frame == 1 else 1))
        pos = end
        if pos >= 17399645:
            break
    check(pos == 17399645 and len(audio) == video.count(None) == 7, 'Inicio de Invernia inesperado')
    pages = iter(audio)
    prefix = b''.join(next(pages) if p is None else p for p in video)
    check(len(prefix) == pos, 'Longitud Ogg')
    return prefix + raw[pos:]
