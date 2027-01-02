"""Adaptador local para Frostpunk Steam 1.6.2 x64, compilación 20303936."""
import os
import re
import stat
import struct
import zlib

import frostcity
import frostmaps
import gameplay_resources as gp
import mods
from integration import require, sha

EXE='031dbfe529256b7bf532aa11bfaf8ef75ef0618aa0492a970e532566342ba19d'
INDEX={
    'scenes':'327460897bc50b766dd248f0902b3e4867a99c8915d1386761bfb6df16801a6c',
    'templates':'3532632fac11b786708f3c8642214c5dc0bd34bfcee117f83e1ac91f22f017b3',
    'common':'d56ca58a5241d7e1bef85f713fb22bcf64a256daebf739a4f38fbff1176cef4d',
    'textures-s3':'a26ef4d6276804af63adad263cee1565faca0b48ce99ccce38c56ec42986eb12',
    'localizations':'86497124ae941b393a18815b08e3399b3d6cd2816cf85758801fabe4199fe823'
}
MAIN=0x962dd588
PANEL=0x3763b071
BASE={
    MAIN:'4b54d96889c23b25aa1d75238a7425c53ced2ac8054179be76ba612bca070b54',
    PANEL:'202400bbad4ed4aa483928b168ba89e5408f0d32d38edab539853be4fa2489c8',
    0xdd232be3:'ce84363ba4e2ae3c5335a5d589e14354633e8dc9f73a18ddf00c6ee1c06cde12',
    0x10c5b7d5:'97bbb0290a4c03e4ecdc23fb09557a45791ca3f3dd11c1a792e02d322463d780',
    0xe4b887d4:'e1dacd463e9523133ccccb26f2898b39403975039076afcaa7839c8f241ca511',
    0xfdf27723:'e8beb14a32bb2c87f23ca75ce4fb478052bae70979450526f9e069f16522295e',
    0x93d6426a:'3f00933c14fd20c39c52661edc86241e5d15d0d41584dbe4da829652431986f6'
}


STEEL={
    0xe6e18f50:'948d6a18bc5294931a9ca95bbd72ffbce75cf25b80be20b37767d1f34ed740a3',
    0x5dd5174d:'6ba6d4b52c04310c7dc8ff2fea4433e207ea5dd22c44491be1edf8e78cab0d00',
    0x746fcfb5:'859d6cf6aae8e6de28cbf837e4a67b4efcab0dc814ecf014d309e21512d062b2'
}
OUTPUT={k+'_001.'+ext for k in INDEX for ext in ('idx','dat')}


def direct(path, directory=False):
    mode=path.lstat()
    require(not getattr(mode,'st_file_attributes',0)&0x400 and
            (stat.S_ISDIR(mode.st_mode) if directory else stat.S_ISREG(mode.st_mode)),
            'Ruta indirecta o no válida · '+path.name)
    return path


def read(path,maximum):
    with direct(path).open('rb') as f:
        raw=f.read(maximum+1)
    require(len(raw)<=maximum,'Archivo demasiado grande · '+path.name)
    return raw


def originals(root):
    require(sha(read(root/'Frostpunk.exe',48636416))==EXE and
            read(root/'steam_appid.txt',32).strip()==b'323190','Se requiere Steam 1.6.2 · 20303936')
    expected={**BASE,**STEEL}
    result,occupied={},{}
    for family,digest in INDEX.items():
        idx=read(root/(family+'.idx'),1024**2)
        require(sha(idx)==digest,'Índice incompatible · '+family)
        occupied[family]=set()
        with direct(root/(family+'.dat')).open('rb') as f:
            length=os.fstat(f.fileno()).st_size
            for key,size,n,at,flag in gp.ENTRY.iter_unpack(idx[11:]):
                require(at+size<=length,'DAT truncado · '+family)
                occupied[family].add(key)
                if key not in expected:continue
                require(flag==1 and max(size,n)<=gp.LIMIT,'Miembro incompatible.')
                f.seek(at)
                raw=zlib.decompressobj(31).decompress(f.read(size),n+1)
                require(len(raw)==n and sha(raw)==expected[key],'Recurso modificado · %08x'%key)
                result[key]=raw
    require(result.keys()==expected.keys() and struct.unpack_from('<III',result[0xdd232be3])==(1,6,2),
            'Versión de Windows incorrecta.')
    return result,occupied


def compile_city(raw,base,occupied):
    city=mods.CityArchive(raw)
    digest,=city.spec['content'].values()
    data,labels=frostcity.read(city.packed,digest,city.name)
    require(labels[0]==city.spec['name'],'CITY_LABEL')
    original={'templates':{0xfdf27723:base[0xfdf27723]},
              'common':{k:base[k] for k in (0x10c5b7d5,0xe4b887d4)}}
    def steel(catalog):
        return frostmaps.steel_templates(lambda key:base[int(key,16)],windows=True)
    payload={}
    info=frostcity.compose(payload,data,labels,city.name,original,occupied,base[0x93d6426a],steel,windows=True)
    require(payload.keys()==INDEX.keys(),'CITY_FAMILIES')
    return pack(payload),dict(id=city.name,version=city.spec['version'],schema=info['schema'],zip=sha(raw))


def pack(payload):
    files={}
    for family,items in payload.items():
        stem=family+'_001'
        # El límite es común. Conservar la compresión de los suplementos anteriores.
        limit=gp.slot_limit(family+'_001.dat')
        dat,idx=gp.pack(items,limit,compression=6 if family in ('textures-s3','localizations') else 9)
        # zlib escribe el sistema anfitrión en cada cabecera gzip. Preservar el
        # byte de las exportaciones 0.33.0 para obtener el mismo DAT en ambos bancos.
        dat=bytearray(dat)
        restored={}
        for key,size,n,at,flag in gp.ENTRY.iter_unpack(idx[11:]):
            require(dat[at:at+4]==bytes.fromhex('1f8b0800'),'Cabecera gzip incompatible.')
            dat[at+9]=19
            body=zlib.decompress(dat[at:at+size],31)
            require(len(body)==n and flag==1,'Datos incompletos.')
            restored[key]=body
        require(restored==items,'Error al releer '+family)
        files[stem+'.dat']=bytes(dat)
        files[stem+'.idx']=idx
    return files


def prepare(root,folder):
    base,occupied=originals(root)
    candidates=[p for p in direct(folder/'Mods',True).iterdir() if p.suffix.lower()=='.zip' and not p.name.startswith('.')]
    require(len(candidates)<=1,'Deja un solo ZIP de FrostCity en Mods.')
    if not candidates:return {},None
    return compile_city(read(candidates[0],64*1024**2),base,occupied)


def clean_slots(root):
    for p in root.iterdir():
        if re.fullmatch(r'(.+)_\d{3}\..+',p.name.lower()) and p.name.lower().rsplit('_',1)[0] in INDEX:
            raise RuntimeError('Suplemento sin registro de sesión · '+p.name+
                               ' · Carga bloqueada. Conserva los DAT/IDX y consulta LEEME.txt.')
