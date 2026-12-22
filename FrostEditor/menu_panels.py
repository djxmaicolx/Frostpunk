from sequences import strict_zip
"""Datos y capas del menú de 1.6.1 para el visor privado. No lee preferencias."""
import re
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory


def configuration(db,archive,lang):
    def read(key):
        row=db.execute("select * from resource where pack='common' and id=?",(key,)).fetchone()
        return archive.read(row)
    def tr(path):
        return lang[path.encode()][0].strip()
    def setting(key):
        return tr('UI/Menu/Settings/'+key)
    # Conservar orden y opciones declarados. Los valores elegidos son de demostración.
    raw=read('d0a0eebe')
    categories=re.findall(rb'@(Generated/SettingsConfig/Categories/[^\0]+)',raw)
    groups=[dict(name=tr(key.decode()),options=[]) for key in categories]
    if len(groups)!=4:raise ValueError('Categorías de Ajustes')
    rules={}
    def add(group,name,value,**rule):
        groups[group]['options'].append(dict(name=name,value=value))
        rules[name]=rule
    blocks=re.split(rb'FrostpunkSetting(?=[A-Z])',raw)[1:]
    if len(blocks)!=18:raise ValueError(('Ajustes',len(blocks)))
    for i,block in enumerate(blocks):
        path=re.search(rb'@(Generated/SettingsConfig/Settings/[^\0]+)',block)[1].decode()
        if block.startswith(b'Audio'):continue
        name=setting('RenderScale') if 'HardCoded355/' in path else tr(path)
        keys=re.findall(rb'@UI/Menu/Settings/([\w/]+)',block)
        levels=[setting(k.decode()) for k in keys]
        choices=list(dict.fromkeys(levels))
        if block.startswith(b'YesNo'):choices=[setting('No'),setting('Yes')]
        if i==0:
            choices=[setting('LanguageNames/'+k) for k in
                     'Default Spanish English French German Italian Polish Russian Brazilian Turkish Chinese Japanese Korean'.split()]
        if i==6:choices=['1280 × 720','1920 × 1080','2560 × 1440','3024 × 1898','3024 × 1964 (120 Hz)']
        if i==7:choices=['0.5x','0.75x','1.0x','1.25x','1.5x','2.0x']
        if i==8:choices.append(setting('Custom'))
        selected={2:1,4:2,5:1,6:4,7:2}.get(i,0)
        add(int(i>=4),name,levels[3] if len(levels)==5 else choices[selected],
            choices=choices,levels=levels if len(levels)==5 else [],quality=i==8,detail=i>8)
    for code in ('MasterVolume','Music','SFX','UI','Ambients'):
        add(2,setting('Volume/'+code),'10',choices=list(map(str,range(11))),audio=True)
    # Los dos primeros atajos editables son los que muestra la plantilla KEY_SLOT.
    bindings=read('74896b67')
    pattern=rb'([\x01-\x03])\0\0\0((?:\x01[^\0]+\0){1,3})\x01\0\x01@(Generated/InteractionConfig/Key bindings/[^\0]+)'
    hardware={k.decode('cp1252',errors='replace').split('/')[-1]:v[0] for k,v in lang.items() if k.startswith(b'General/HardwareKeyNames/')}
    for count,keys,key in re.findall(pattern,bindings):
        slots=[k.decode() for k in keys[:-1].split(b'\0\x01')]
        slots[0]=slots[0][1:]
        if len(slots)!=count[0]:raise ValueError(key)
        name=tr(key.decode())
        # La localización del juego repite «derecha» para ambas direcciones.
        if b'Pan left/' in key and name==tr(key.decode().replace('Pan left','Pan right')):name='Cámara izquierda'
        add(3,name,' / '.join(hardware.get(k,k) for k in slots[:2]+['']*(2-len(slots))).rstrip(' /'),
            binding=True)
    if len(groups[3]['options'])!=28:raise ValueError(('Controles',len(groups[3]['options'])))
    return groups,rules,hardware


def panel_assets(db,folder,sprite):
    # Recuperar el borde de la mancha sin dejar el texto sobre zonas transparentes.
    subprocess.run(['ffmpeg','-loglevel','error','-y','-i',folder/'splash.png','-vf',
                    "format=rgba,lut=r=0:g=0:b=0:a='clip((val-74)*9,0,255)'",
                    '-frames:v','1',folder/'MenuInk.png'],check=True)
    sprite(db,'e2aedff7',folder/'Flurry.png',preview=True)
    # on_the_edge contiene dos encuadres superpuestos. Usar solo la viñeta interior.
    with TemporaryDirectory() as tmp:
        for key,source,crop in [('f1e73ccd','4a2e81fe','600:300:220:85'),
                                ('251f9d26','6c71c0aa','930:465:40:18'),
                                ('f55b20b6','8221d3aa','2000:1000:920:425')]:
            png=Path(tmp)/(source+'.png')
            sprite(db,source,png)
            # WebKit puede ocultar la imagen si intenta cargar la máscara como recurso file:.
            # Combinar el alfa nativo al compilar y conservar una portada sin máscara para las notas.
            if key=='f55b20b6':
                subprocess.run(['ffmpeg','-loglevel','error','-y','-i',png,'-vf',
                                f'format=rgb24,crop={crop},scale=800:400','-frames:v','1',
                                folder/'Patch.png'],check=True)
            filters=(f'[0:v]format=rgb24,crop={crop},scale=1200:600,crop=1200:420:0:116[art];'
                     '[1:v]alphaextract,scale=2196:810,crop=1200:420:498:143[mask];'
                     '[art][mask]alphamerge')
            subprocess.run(['ffmpeg','-loglevel','error','-y','-i',png,'-i',folder/'Textures/885e5a09.png',
                            '-filter_complex',filters,'-frames:v','1',folder/('banner-'+key+'.png')],check=True)
    for key in ('da62f79f','551e8730','a8622410','46f793ef','c6dddcd5','08314754'):
        sprite(db,key,folder/('cover-'+key+'.png'))


def store_links(db,archive):
    row=db.execute("select * from resource where pack='common' and id='c2826038'").fetchone()
    entries=archive.read(row).split(b'DLCDefinitionEntry\0\x01')[1:]
    links={}
    for entry,key in strict_zip(entries,('da62f79f','f1e73ccd','251f9d26','f55b20b6')):
        target=entry.split(b'\x01\x09\0\0\0\x01',1)[1].split(b'\0',1)[0].decode('ascii')
        if target.isdigit():target='https://store.steampowered.com/app/'+target
        if not re.fullmatch(r'https://store[.]steampowered[.]com/(app|bundle)/[0-9]+',target):
            raise ValueError('Destino de Steam no reconocido')
        links[key]=target
    return links
