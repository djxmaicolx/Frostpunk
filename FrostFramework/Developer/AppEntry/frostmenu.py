"""Aplicar un único diseño declarativo sobre los miembros originales verificados de 1.6.1."""
from pathlib import Path
import integration as api
import menu_catalog as catalog
import menu_recipe as recipe
import tree_tables as tables
import ui

require=api.require
SPANISH=0x93d6426a
PROFILE=dict(indices={'templates':'e3745cf6a8ddcb3572d3fd4851e042c51a1b88f2328f458a81383225b248d434'},
             members={'3763b071':['templates',recipe.BASE,'ada4dcf8fd6ae7bc429872b3e9b08d2896812cfff9e80abcf3592315243edabe'],
                      'faae2b7c':['templates','7e68bdd186c16102466128319b3cba55ec5135209db58ddcb1adac95ddf760b2',
                                  '923826953f75b62191e1ebb1abf5d4c4cc392ce5d285b21457dcfdcf1da974f7']})
DLC={
    'da62f79f':'Generated/GameConfig/Downloadable content entries/Season Pass/',
    'f1e73ccd':'Generated/GameConfig/Downloadable content entries/The Rifts/',
    '251f9d26':'UI/Menu/DownloadableContent/TheLastAutumn/',
    'f55b20b6':'UI/Menu/DownloadableContent/OnTheEdge/'
}
NEWS='UI/Menu/Patch_1_6_notes_'
SECTIONS=[('1_changes_header','2_changes'),('3_features_header','4_features'),
          ('5_mechanics_header','6_mechanics'),('7_mechanics_endless_header','8_mechanics_endless')]

def text(value,limit=8192):
    require(isinstance(value,str) and len(value)<=limit and not any(ord(c)<32 and c not in '\n\r\t' for c in value),
            'MENU_TEXT')
    return value

def changes(plan,lang):
    updates={}
    def change(key,value):
        original=lang[key.encode()]
        if text(value) not in (original,catalog.clean(original),original.replace('|old|','').replace('|Point|','•').strip()):
            updates[key.encode()]=value.replace('•','|Point|')
    allowed=catalog.catalog(lambda k:lang[k.encode()])['texts']
    titles=plan.get('labels',{})
    require(isinstance(titles,dict) and titles.keys()<=allowed.keys(),'MENU_UNKNOWN_LABEL')
    for key,value in titles.items():
        change(key,value)
    pages=plan.get('pages')
    version=None
    if pages is not None:
        news=pages['news'][0]
        if text(news['name'],90)!='Frostpunk 1.6.1':
            version=news['name']
        change('UI/Menu/whats_new_header',news['heading'])
        change(NEWS+'0_description',news['description'])
        sections=news['sections']
        require(isinstance(sections,list) and len(sections)<=100,'MENU_NEWS')
        for i,(name,body) in enumerate(SECTIONS):
            entry=sections[i] if i<len(sections) else dict(name='',text='')
            change(NEWS+name,entry['name'])
            value=text(entry['text'])
            if i==3:
                for extra in sections[4:]:
                    value+='\n\n'+text(extra['name'])+'\n'+text(extra['text'])
            change(NEWS+body,value)
        seen=set()
        for item in pages['dlc']:
            slot=item.get('slot',item['art'])
            if slot not in DLC: continue
            require(slot not in seen,'MENU_DLC_DUPLICATE')
            seen.add(slot)
            prefix=DLC[slot]
            change(prefix+('Display name' if prefix.startswith('Generated') else 'Name'),item['name'])
            change(prefix+'Description',item['description'])
            if slot!='da62f79f':
                change(prefix+'Features',item['features'])
    return updates,version

def apply(framework,members,payload,path,digest):
    raw,info=api.read_verified(path,max_bytes=1048576)
    require(info['sha256']==digest,'MENU_CHANGED')
    plan=api.parse_json(raw)
    require(isinstance(plan,dict) and plan.get('schema')=='FrostMenu/1' and
            set(plan)<=set('schema items x y scale gap pages labels'.split()),'MENU_SCHEMA')
    base=members(framework,PROFILE,{'3763b071':[]})['templates'][0x3763b071]
    try:
        composed=recipe.compose(base,plan)
        keys=[i['name'] for i in recipe.layout(ui.parse(base))['children'] if i['name']!='DOTS_UNDERLINE']
        initial=[dict(id=k,text='',visible=k not in ('CONTINUE_BUTTON','CUSTOM_SCENARIO_BUTTON')) for k in keys]
        main=plan['items']!=initial or [plan[k] for k in ('x','y','scale','gap')]!=[638,369,95,2]
        notices=sum(i['visible'] and i['id'].startswith('FE_') and not i.get('target') for i in plan['items'])
        updates,version={},None
        if plan.get('pages') or plan.get('labels'):
            profile=api.read_json(Path(__file__).with_name('TreeProfile.json'))
            original=members(framework,profile,{'93d6426a':[]})['localizations'][SPANISH]
            current=payload.get('localizations',{}).get(SPANISH,original)
            rows=tables.parse_lang(current)
            require(tables.encode_lang(rows)==current,'MENU_LANGUAGE_BASE')
            updates,version=changes(plan,{k:v for _,k,v in rows})
    except (AttributeError,IndexError,KeyError,TypeError) as error:
        raise ValueError('MENU_INVALID_DATA') from error
    require(main or updates or version is not None,'Menú sin cambios compatibles. Revisa los elementos solo de vista previa.')
    templates={}
    if main:
        templates[0x3763b071]=composed
    if version is not None:
        base=members(framework,PROFILE,{'faae2b7c':[]})['templates'][0xfaae2b7c]
        tree=ui.parse(base)
        require(ui.serialize(tree)==base,'MENU_SPLASH_BASE')
        node,=[n for n in ui.walk(tree['screen']) if n['name']=='VERSION_TEXT' and
               n['properties']['Text']['value']==('Frostpunk 1.6.2' if api.platform_io else 'Frostpunk 1.6.0')]
        recipe.assign(node,'Text',version)
        out=ui.serialize(tree)
        require(ui.serialize(ui.parse(out))==out,'MENU_SPLASH_RESULT')
        templates[0xfaae2b7c]=out
    if templates:
        target=payload.setdefault('templates',{})
        require(templates.keys().isdisjoint(target),'MENU_TEMPLATE_CONFLICT')
        target.update(templates)
    if updates:
        out=tables.encode_lang([(a,k,updates.get(k,v)) for a,k,v in rows])
        require(tables.encode_lang(tables.parse_lang(out))==out,'MENU_LANGUAGE_RESULT')
        payload.setdefault('localizations',{})[SPANISH]=out
    return dict(templates=[format(k,'08x') for k in templates],spanish=len(updates),decorative=notices)
