"""Lector de datos Frost162 para el editor. Nunca importa módulos de la instalación."""
import json
import frost

# El perfil de autoría no consume vídeos ni depende de la versión del contenedor.
DATA_PROFILE='617a861b5510ab5aaa539bcbc3df912f43a1ccd72fad2d9df044dc36c5766425'


def compatible(source):
    doc=json.loads(source)
    if doc.get('id')!='frost162' or doc.get('gameVersion')!='1.6.1' or doc.get('schema')!='FrostUpdate/2':
        return False
    rows=[r for r in doc['resources'] if r['family']!='videos']
    return frost.digest(json.dumps(rows,sort_keys=True,separators=(',',':')).encode())==DATA_PROFILE


def read(*,menu=False):
    result={name:{} for name in ('templates','textures-s3','common')}
    if menu:result['spanish']={}
    directory=frost.ARCHIVE.base.parents[2]/'FrostFramework/updates/v1.6.2'
    if not directory.exists():
        return result
    meta=directory/'update.json'
    frost.require(not directory.is_symlink() and meta.is_file() and not meta.is_symlink()
                  and meta.stat().st_size<=1024*1024,'Falta el manifiesto local de Frost162')
    source=meta.read_bytes()
    frost.require(compatible(source),'Perfil de recursos no reconocido de Frost162.')
    for entry in json.loads(source)['resources']:
        family,key=entry['family'],entry['key']
        if menu and family=='localizations' and key=='93d6426a':
            # El perfil de datos ya está cotejado con la huella de la entrega.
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
