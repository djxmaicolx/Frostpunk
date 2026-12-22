"""Lector de datos Frost162 para el editor. Nunca importa módulos de la instalación."""
import json
import frost

MANIFEST='d94980a97191c3abc355a12d1c3d8853cc980fb347cf8a0ba2cae4873f92e9ab'

def read(*,menu=False):
    result={name:{} for name in ('templates','textures-s3','common')}
    if menu:result['spanish']={}
    directory=frost.ARCHIVE.base.parents[2]/'FrostFramework/updates/v1.6.2'
    if not directory.exists():
        return result
    meta=directory/'update.json'
    frost.require(not directory.is_symlink() and meta.is_file() and not meta.is_symlink()
                  and meta.stat().st_size<=1024*1024,'Falta el manifiesto local de Frost162 1.0.0')
    source=meta.read_bytes()
    frost.require(frost.digest(source)==MANIFEST,'Versión no reconocida de Frost162. Se necesita 1.0.0.')
    for entry in json.loads(source)['resources']:
        family,key=entry['family'],entry['key']
        if menu and family=='localizations' and key=='93d6426a':
            # El manifiesto completo ya está cotejado con la huella de la entrega.
            result['spanish']={k:v for k,v in entry['edits'].items() if k.startswith('UI/Menu/')}
            continue
        if family not in result:continue
        if menu and key not in ('8c39d5fb','faae2b7c','a4aed5c3','2db34d5b','0c67454b'):continue
        frost.require(entry['index']==frost.INDICES[family] and
                      (entry['base'] is None)==(key not in frost.ARCHIVE.entries(family)),
                      'Índice incorrecto de Frost162 · '+key)
        if entry['edits'] is None:
            path=directory/(family+'-'+key+'.bin')
            frost.require(not path.is_symlink() and path.is_file() and path.stat().st_size<=64*1024**2,
                          'Recurso ausente o incompatible de Frost162 · '+path.name)
            data=path.read_bytes()
        else:
            data=frost.ARCHIVE.unpack(family,key)
            frost.require(frost.digest(data)==entry['base'],'Base de Frost162 distinta · '+key)
            for pos,count,value in reversed(entry['edits']):
                data=data[:pos]+bytes.fromhex(value)+data[pos+count:]
        frost.require(frost.digest(data)==entry['result'],'Recurso de Frost162 distinto · '+key)
        result[family][int(key,16)]=data
    return result
