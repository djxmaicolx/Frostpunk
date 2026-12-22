"""Identidades de los selectores de Steam 1.6.1 compartidas entre visor y lector."""
import re
from hashlib import sha256

STORIES = ('DEFAULT','TechHaven','REFUGEES','WINTERHOME','BUILDERS','Reconquest')
MODES = {
    'Endurance': ('765 820 027 929 519 112 403 715','574 314 182','UI/Menu/EndlessMode/Endurance_ForSurvivalists'),
    'Builders': ('832 822 200 803 862 382 011 666','546 200 979 772',None),
    'Serenity': ('514 842 640 554 034 150 704 997','618 011 165','UI/Menu/EndlessMode/Serenity_ForCityBuilders')
}
ENDLESS='Generated/EndlessModeConfig/Endless modes/'
LEVELS=('Easy','Medium','Hard','Very Hard')
ART=['cover-34853e3d','cover-af54bae3','cover-110a58ea','cover-272c9697','banner-251f9d26','banner-f55b20b6']
MAP_ART=['banner-f1e73ccd',ART[3],ART[2],ART[1],'cover-d958ce74','cover-74250831','cover-527a5ffd',ART[0]]

def clean(s):
    return re.sub(r'\|(?:old|#color=[0-9A-Fa-f]+|#defaultcolor)\|','',s).replace('|Point|','•').strip()

def catalog(lookup):
    texts={}
    def ref(key):
        texts[key]=clean(lookup(key))
        return key
    def difficulty(prefix,numbers):
        result=[]
        for number in numbers.split():
            path=prefix+'DifficultySliderDefinition'+number+'/'
            result.append(dict(name=ref(path+'DifficultyName'),
                     levels=[ref(path+'Difficulty levels/'+level+'/Description') for level in LEVELS]))
        return result
    stories=[]
    for code,art in zip(STORIES,ART):
        path='Generated/ScenariosConfig/Scenarios/'+code+'/'
        stories.append(dict(code=code,art=art,name=ref(path+'DisplayName'),description=ref(path+'Description')))
    modes=[]
    for code,(numbers,sliders,subtitle) in MODES.items():
        path=ENDLESS+code+'/'
        maps=[]
        for number,art in zip(numbers.split(),MAP_ART):
            key=path+'Maps/EndlessModeMapDefinition'+number+'/'
            maps.append(dict(art=art,name=ref(key+'Display name'),description=ref(key+'Description'),info=ref(key+'Info')))
        modes.append(dict(code=code,name=ref(path+'Display name'),subtitle=ref(subtitle or path+'Subtitle text'),
                          description=ref(path+'Short description'),maps=maps,
                          sliders=difficulty(path+'Difficulty sliders/',sliders)))
    switches=[]
    for key in ('Random hazards/Values/Enable random hazards','Reconquest/Values/Settlements'):
        path='Generated/ScenariosConfig/Custom scenario parameters/'+key+'/'
        switches.append(dict(name=ref(path+'Display name'),description=ref(path+'Description')))
    return dict(stories=stories,modes=modes,switches=switches,texts=texts,
                campaign=difficulty('Generated/UIConfig/DifficultySliders/','652 475 019 583 931'))

def map_lists(raw):
    """Comprobar el orden del catálogo con la tabla original, incluidos los tres contadores."""
    if sha256(raw).hexdigest()!='97bbb0290a4c03e4ecdc23fb09557a45791ca3f3dd11c1a792e02d322463d780':
        raise ValueError('EndlessModeConfig incompatible')
    for code,(numbers,_,_) in MODES.items():
        prefix=(ENDLESS+code+'/Maps/EndlessModeMapDefinition').encode()
        entries=[]
        for number in numbers.split():
            path=prefix+number.encode()
            body=b''.join(b'\x01@'+path+b'/'+field+b'\0' for field in (b'Display name',b'Description',b'Info'))
            start=raw.index(body)-65
            end=raw.index(b'\0',start+65+len(body))+49
            if raw[start+64]!=1 or (entries and entries[-1][1]!=start):
                raise ValueError('Registro de mapa incompatible')
            entries.append((start,end))
        count=entries[0][0]-4
        if raw[count:count+4]!=b'\x08\0\0\0' or raw.count(prefix)!=24:
            raise ValueError('Contador de mapas incompatible')
        yield code,count,entries
