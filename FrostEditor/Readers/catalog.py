import hashlib

import frostarchive as archive

def read_one(pair, path, expected=None):
    dat, index = pair
    entry, = index[archive.murmur2(path.encode())]
    data = archive.read_script(dat, entry)
    if expected and hashlib.sha256(data).hexdigest() != expected:
        raise ValueError(f"Perfil no verificado para {path}")
    return data
