"""Composición de menús locales. Los mods declaran datos, nunca código de instalación."""
from collections import defaultdict
from copy import deepcopy
from itertools import count
import hashlib
import frost_ui
import re
import struct
import zlib

BASE = '28b359783464c4c41cb8a2bb0baea47ad0a281ab8d156da46decaf00d277464a'
ENDLESS = 'e3933d9b74878c9de7b1bc02675e09cc6bb0635764732bb510881f51ee11491a'
EDITOR_MENU = True
PANEL = 0x3763b071
SELECTOR = 0x34f4f70d
ROW = struct.Struct('<IQQQB')
HEADER = b'\x00\x02\x01'



LABEL_STYLE = {
    'Localized':False, 'Transparent':False, 'Hidden':False, 'Anchor by':0,
    'Horizontal alignment':2, 'Focusable with mouse':False,
    'Focusable with gamepad':False, 'Clickable with gamepad':False,
    'Shadow color':'000000dc0000803f'
}


def check(ok, reason='INVALID_MENU'):
    if not ok:
        raise ValueError(reason)


def validate(menu):
    def label(s,limit):
        check(isinstance(s,str) and 0<len(s)<=limit and s.isprintable())
        s.encode('utf-8')
    check(isinstance(menu,dict) and set(menu)-{'board','frostUI'}=={'schema','prefix','title','pages'} and type(menu.get('board',False)) is bool)
    check(menu['schema'] not in (5,6) or menu['prefix']=='FFMP')
    check(type(menu['schema']) is int and menu['schema'] in (1,2,3,4,5,6) and isinstance(menu['prefix'],str) and re.fullmatch('[A-Z][A-Z0-9_]{1,9}',menu['prefix']))
    label(menu['title'],18)
    pages=menu['pages']
    check(isinstance(pages,dict) and 1<=len(pages)<=6)
    for name,page in pages.items():
        check(name not in ('BOARD','LOBBY_BUTTON') and (menu['schema']<3 or name not in ('MAPS','INK')) and re.fullmatch('[A-Z][A-Z0-9_]{0,11}',name) and isinstance(page,dict) and set(page)=={'title','choices'})
        label(page['title'],40)
        check(isinstance(page['choices'],list) and len(page['choices']) in (2,3))
        for choice in page['choices']:
            check(isinstance(choice,list) and len(choice)==3)
            for s,n in zip(choice,(17,23,96 if menu['schema']>=2 else 48)):
                label(s,n)
    frost_ui.validate(menu)

def _recipe_codecs():
    try:
        import recipe_reader as rr
        import recipe_roundtrip as rt
    except ImportError:
        from pathlib import Path
        import sys
        archive = Path(__file__).resolve().parent.parent / 'Archive'
        if archive.is_dir() and str(archive) not in sys.path:
            sys.path.append(str(archive))
        import recipe_reader as rr
        import recipe_roundtrip as rt
    if 'UITextInputRecipe' not in rr.DERIVED:
        rr.DERIVED['UITextInputRecipe'] = rr.DERIVED['UITextRecipe'] + rr.spec(
            'Max input length|Can select text|Unselectable by tap|Limit to width', 'i b b b'
        )
    return rr.parse, rt.serialize


def inputs(repo,carousel=False,configuration=False,fields=False,city=False,*,digests=None):
    parse, serialize = _recipe_codecs()
    index=(repo/'templates.idx').read_bytes()
    check(index[:3]==HEADER and len(index)==11+ROW.size*int.from_bytes(index[3:11],'little'),'UNKNOWN_INDEX')
    entries=list(ROW.iter_unpack(index[11:]))
    with (repo/'templates.dat').open('rb') as dat:
        sources=[(PANEL,BASE),(SELECTOR,ENDLESS)]
        if carousel:
            sources.append((0x27f609fb,'f29ed973089e52e6546df871880107b2d072c43b27be7857d0c58bc562c8df6c'))
        if configuration:
            sources.append((0xfee9c48e,'fc660b2fa549a2010ae9b8555a57c2da823481fdfa9da3ef1eedeb0cda5a3c63'))
        if fields:
            sources.append(frost_ui.INPUT)
        if city:
            sources.append(frost_ui.CITY)
        for ident,expected in sources:
            if digests is not None: expected=digests[ident]
            entry,=[r for r in entries if r[0]==ident]
            _,size,length,offset,flag=entry
            check(size<=300000 and length<=300000 and flag==1)
            dat.seek(offset)
            raw=zlib.decompressobj(31).decompress(dat.read(size),length+1)
            check(len(raw)==length and hashlib.sha256(raw).hexdigest()==expected,'UNSUPPORTED_MENU_BASE')
            t=parse(raw)
            check(serialize(t)==raw,'MENU_ROUNDTRIP')
            yield t


def find(t,path):
    x,=[x for x in t['recipes'] if ('/'+x['path']).endswith('/'+path)]
    return x


class Builder:
    def __init__(self, base, selector, scenarios=None, editor=None, *, composer=None, ident=PANEL):
        self.composer,self.ident=composer,ident
        self.owners=[]
        self.target=(composer.ui_panel(ident,base,*_recipe_codecs()) if composer else deepcopy(base))
        self.frame=find(self.target,'FRAME')
        self.base,self.selector=base,selector
        self.ids=count(-1,-1)
        self.children=defaultdict(list)
        self.presets=defaultdict(list)
        self.editor=editor
        self.scenarios=scenarios
        seen_templates=set()
        for t in (base,selector,scenarios,editor):
            if t is None or id(t) in seen_templates: continue
            seen_templates.add(id(t))
            for x in t['recipes']:
                self.children[id(t),x['parent_offset']].append(x)
            for x in t['presets']:
                self.presets[id(t),x['owner_offset']].append(x)
        self.owned=defaultdict(list)

    def contribute(self,owner):
        self.owners.append(owner)

    def clone(self,t,src,parent,name=None,deep=False):
        if isinstance(src,str):
            src=find(t,src)
        node=deepcopy(src)
        node.update(offset=next(self.ids),parent_offset=parent['offset'])
        if name:
            node['name']=name
        if self.composer:
            node['path']=parent['path']+'/'+(node['name'] or '(unnamed)')
            self.composer.claim('ui:node',f"{self.ident:08x}:{node['path']}",self.owners[-1],
                                allow_same_owner=True)
        self.target['recipes'].append(node)
        self.owned[node['offset']].append(node)
        for original in self.presets[id(t),src['offset']]:
            preset=deepcopy(original)
            preset.update(offset=next(self.ids),owner_offset=node['offset'])
            self.target['presets'].append(preset)
            self.owned[node['offset']].append(preset)
        if deep:
            for child in self.children[id(t),src['offset']]:
                self.clone(t,child,node,deep=True)
        return node

    def set(self,node,**fields):
        for x in self.owned[node['offset']]:
            for k,v in fields.items():
                if k in x['properties']:
                    prop=x['properties'][k]
                    if isinstance(v,tuple):
                        prop['value'][:len(v)]=v
                    else:
                        prop['value']=v

    def runtime_visibility(self,node):


        self.set(node,Hidden=True)
        for preset in self.owned[node['offset']][1:]:
            active=preset['active_properties']
            if 'Hidden' in active:
                active.remove('Hidden')

    def label(self,parent,src,name,text,center,size):
        x=self.clone(self.selector,src,parent,name)
        self.set(x,Text=text,Position=center,Size=size,**LABEL_STYLE,**{'Shadow position':(1.5,2)})
        return x

    def choice_label(self,parent,src,name,text,center,size,points,normal,hot):
        x=self.label(parent,src,name,text,center,size)
        self.set(x,**{'Font size':points,'Vertical alignment':2,'Wrap text':True})
        for item in self.owned[x['offset']]:


            color={'HIGHLIGHTED':hot,'DISABLED':'949da6'}.get(item['name'],normal)
            for key in ('Color','Bottom color'):
                item['properties'][key]['value']=color+'ff0000803f'
                if item['name'] in ('ENABLED','HIGHLIGHTED','DISABLED') and key not in item['active_properties']:
                    item['active_properties'].append(key)

    def choice_light(self,option,key,x,width):


        light=self.clone(self.selector,key,option,'FF_LIGHT')
        left,top=light['properties']['Position']['value'][:2]
        self.set(light,Position=(left-x+width/2,top-120,0,0),Hidden=False,Transparent=False,
                 **{'Focusable with mouse':False,'Focusable with gamepad':False})
        light['events']={}
        for item in self.owned[light['offset']][1:]:
            if item['name']=='CITY_SHOW':
                item['name']='HIGHLIGHTED'
            elif item['name'] in ('ENABLED','DISABLED'):
                item['active_properties']=['Color']
                item['properties']['Color']['value']='ffffff000000803f'

    def entry(self,spec,slot):

        at=len(self.target['recipes'])
        prefix=spec['prefix']+'_'
        btn=self.clone(self.base,'LOADGAME_BUTTON',self.frame,prefix+'LOBBY_BUTTON',True)
        self.set(btn,Position=(802,349+slot*48),Size=(152,36),**{'Bi-state':True})
        for x in self.target['recipes'][at:]:
            if x['name']=='MENU_BUTTON_LAYOUT':
                self.set(x,Position=(-52,2))
            if x['name']=='MENU_OPTION_TEXT':
                self.set(x,Size=(152,),Text=spec['title'],Localized=False)
        for name,page in spec['pages'].items():
            ui=spec.get('frostUI',{})
            self.page(prefix+name,page,min(4,spec['schema']),ui.get('pages',{}).get(name),
                      spec['prefix'],ui.get('notices',{}).get(name))

        if spec['schema']>=3:
            ink=self.clone(self.base,'SFX_FADE_OUT',self.frame,prefix+'INK')
            self.set(ink,Position=(-4,0,0,40),Hidden=True)
            if spec['schema']==4:
                self.scenario_panel(prefix+'MAPS')
            elif spec['schema']==3:
                self.carousel(prefix+'MAPS')
        if spec.get('board'):
            self.page(prefix+'BOARD',None,fields=spec.get('frostUI',{}).get('version',0)>=2)

    def carousel(self,name):
        t,s=self.scenarios,self.selector
        root=self.clone(t,'PICTURE_PARENT',self.frame,name)
        self.set(root,Position=(640,360,0,28),Hidden=True)
        ink=next(x for x in t['recipes'] if x['path']=='FRAME/INK_PANEL/SFX_MASK')
        self.clone(t,ink,root,'FF_PAPER')
        def text(parent,src,key,title,y,width,h,size,localized=False):
            label=self.label(parent,src,key,title,(966,y,0,8),(width,h))
            self.set(label,Localized=localized,Dock=0,**{'Font size':size,'Vertical alignment':2,'Wrap text':True})
            if key in ('FF_CATEGORY','FF_INFO','FF_DLC'):
                color={'FF_CATEGORY':'d5e0e5','FF_INFO':'99ced8','FF_DLC':'ffda90'}[key]+'ff0000803f'
                self.set(label,Color=color,**{'Bottom color':color})
            return label
        text(root,'HEADER_LAYOUT/TEXT','FF_TITLE','SELECCIONAR ESCENARIO',124,540,48,30)
        stories=['DEFAULT','TechHaven','REFUGEES','WINTERHOME','BUILDERS','Reconquest']
        endless=['765','820','027','929','519','112','403','715']
        pictures=['New Home','TechHaven','Refugees','Winterhome','Builders','On_The_Edge',
                  'The_Bridges','Winterhome','Refugees','TechHaven','Points','Canyon','Circle Largest','New Home']
        for i,k in enumerate(stories+endless):
            x=966+(i-6.5)*16
            dot=self.clone(t,'stroke_unlocked_visibility_container/stroke',root,'FF_DOT_'+str(i))
            self.set(dot,Position=(x,191,0,5),Scale=(.56,.56),Color='ffffff880000803f')
            slide=self.clone(t,'PICTURE_PARENT',root,'FF_SLIDE_'+str(i))
            self.set(slide,Hidden=i!=0,**{'Focusable with mouse':False})
            mask=self.clone(t,'PICTURE_PARENT/SFX_MASK',slide)
            picture=self.clone(t,'PICTURE_A',mask)
            self.set(picture,Texture=r'UI\Menu\Scenarios_illustration_'+pictures[i]+'.dds')
            active=self.clone(t,'circle_selection',slide)
            self.set(active,Position=(x,191,0,7),Hidden=False)
            story=i<len(stories)
            key=('Generated/ScenariosConfig/Scenarios/'+k if story else
                 'Generated/EndlessModeConfig/Endless modes/Endurance/Maps/EndlessModeMapDefinition'+k)
            text(slide,'SUB_TITLE_TEXT','FF_CATEGORY','Historia' if story else 'Modo infinito · Resistencia',158,390,28,17)
            title=text(slide,'TITLE_TEXT','FF_NAME',key+('/DisplayName' if story else '/Display name'),224,254,48,22,True)
            self.set(title,Color='ffe3a2ff0000803f',**{'Bottom color':'ffd477ff0000803f'})
            desc=text(slide,'SUB_TITLE_TEXT','FF_DESCRIPTION',key+'/Description',353 if story else 325,345,195 if story else 147,16,True)
            self.set(desc,Color='f1eee9ff0000803f',**{'Bottom color':'f1eee9ff0000803f'})
            if not story:
                text(slide,'SHORT_DESCRIPTION_TEXT','FF_INFO',key+'/Info',448,346,90,14,True)
            if i in (4,5,6):
                text(slide,'SHORT_DESCRIPTION_TEXT','FF_DLC','Requiere la expansión en ambos equipos',505,372,31,13)
        for i,side in enumerate(('LEFT','RIGHT')):
            button=self.clone(t,'SCENARIOS_ARROW_'+side,root,'FF_ACTION_'+str(i))
            self.set(button,Position=(817+298*i,224,0,10),Size=(24,24),**{'Bi-state':True,'Focusable with mouse':True})
            button['sounds']=deepcopy(find(s,'BACK_BUTTON')['sounds'])
        for key,x,title in [('FF_ACTION_2',895,'ELEGIR'),('FF_BACK',1037,'VOLVER')]:
            button=self.clone(s,'BACK_BUTTON',root,key)
            self.set(button,Position=(x,569,0,10),Size=(130,44),**{'Bi-state':True})
            label=self.label(button,'BACK_BUTTON/TEXT','TEXT',title,(65,22),(130,44))
            self.set(label,Dock=0,**{'Font size':18})

    def scenario_panel(self,name):


        t,s=self.scenarios,self.selector
        root=self.clone(t,'INK_PANEL',self.frame,name)
        self.set(root,Position=(640,360,0,28),Hidden=True)
        bg=self.clone(s,'BACKGROUND',root,'FF_BACKDROP')
        self.set(bg,Texture=r'UI\White_Box_01.dds',Color='101922ff0000803f',
                 Position=(640,360,0,0),Size=(2800,1600),Transparent=False,
                 **{'Focusable with mouse':True},
                 **{'Mapping scale X':1.,'Mapping scale Y':1.})
        ink=next(x for x in t['recipes'] if x['path']=='FRAME/INK_PANEL/SFX_MASK')
        self.clone(t,ink,root,'FF_PAPER')
        def group(src,parent,key,z):
            node=self.clone(t,src,parent,key)
            self.set(node,Position=(640,360,0,z),Size=(1280,720),Hidden=False,
                     **{'Anchor by':0,'Focusable with mouse':False})
            return node
        def button(parent,key,label,x,y,w=130,size=17):
            btn=self.clone(s,'BACK_BUTTON',parent,key)
            self.set(btn,Position=(x,y,0,10),Size=(w,36),**{'Bi-state':True})
            txt=self.label(btn,'BACK_BUTTON/TEXT','TEXT',label,(w/2,18),(w,36))
            self.set(txt,Dock=0,**{'Font size':size})
        def heading(parent,title,y,size):
            txt=self.label(parent,'HEADER_LAYOUT/TEXT','FF_TITLE',title,(966,y,0,9),(534,48))
            self.set(txt,Dock=0,**{'Font size':size})
        browse=group('CONTENT',root,'FF_BROWSE',8)
        heading(browse,'SELECCIONAR ESCENARIO',119,30)
        title=self.clone(t,'SCENARIO_TITLE',browse)
        self.set(title,Position=(966,183))
        stories=['DEFAULT','TechHaven','REFUGEES','WINTERHOME','BUILDERS','Reconquest']
        endless=['765','820','027','929','519','112','403','715']
        pictures=['New Home','TechHaven','Refugees','Winterhome','Builders','On_The_Edge',
                  'The_Bridges','Winterhome','Refugees','TechHaven','Points','Canyon','Circle Largest','New Home']
        keys=['Generated/ScenariosConfig/Scenarios/'+k for k in stories]+[
              'Generated/EndlessModeConfig/Endless modes/Endurance/Maps/EndlessModeMapDefinition'+k for k in endless]
        def selector(parent,mode):
            layout=self.clone(t,'SCENARIO_SELECTOR',parent,'FF_MODE' if mode else 'SCENARIO_SELECTOR')
            self.set(layout,Position=(966,242,0,9) if mode else (175,35,0,9),
                     Hidden=mode,**{'Anchor by':0,'Ignore hidden children in layout':True})
            for side in ('LEFT','RIGHT'):
                if side=='RIGHT':
                    entries=['Resistencia','Constructores','Apacible'] if mode else [
                        k+('/DisplayName' if i<6 else '/Display name') for i,k in enumerate(keys)]
                    for i,k in enumerate(entries):
                        label=self.clone(t,'SCENARIO_SELECTOR/TITLE_TEXT',layout,('FF_VARIANT_' if mode else 'FF_NAME_')+str(i))
                        self.set(label,Text=k,Localized=not mode,Hidden=i!=0,Size=(218 if mode else 260,40),
                                 **{'Font size':18 if mode else 23})
                index=(4 if mode else 0)+int(side=='RIGHT')
                arrow=self.clone(t,'SCENARIOS_ARROW_'+side,layout,'FF_ACTION_'+str(index))
                self.set(arrow,Size=(16,16) if mode else (20,20),**{'Bi-state':True})
                arrow['sounds']=deepcopy(find(s,'BACK_BUTTON')['sounds'])
        for child in self.children[id(t),find(t,'SCENARIO_TITLE')['offset']]:
            if child['name']=='SCENARIO_SELECTOR':
                selector(title,False)
            elif child['name']=='carousel_points_container':
                container=self.clone(t,child,title)
                dots=self.clone(t,'CAROUSEL_DOTS_LAYOUT',container)
                for i in range(14):
                    dot=self.clone(t,'DOT_ITEM',dots,'FF_POINT_'+str(i))
                    self.clone(t,'stroke_unlocked_visibility_container',dot,deep=True)
                    mark=self.clone(t,'circle_selection_parent',dot,'FF_MARK_'+str(i))
                    self.set(mark,Hidden=i!=0)
                    self.set(self.clone(t,'circle_selection',mark),Hidden=False)
            else:
                self.clone(t,child,title,deep=True)
        selector(browse,True)
        details=group('SCENARIO_DETAILS',browse,'SCENARIO_DETAILS',4)
        for i,k in enumerate(keys):
            slide=group('PICTURE_PARENT',root,'FF_SLIDE_'+str(i),6)
            self.set(slide,Hidden=i!=0)
            mask=self.clone(t,'PICTURE_PARENT/SFX_MASK',slide)
            picture=self.clone(t,'PICTURE_A',mask)
            self.set(picture,Texture=r'UI\Menu\Scenarios_illustration_'+pictures[i]+'.dds')
            info=group('PICTURE_PARENT',details,'FF_INFO_'+str(i),4)
            self.set(info,Hidden=i!=0)
            story=i<6
            desc=self.clone(t,'DESCRIPTION_TEXT',info)
            self.set(desc,Position=(966,322 if story else 325),Size=(344,184 if story else 124),
                     Text=k+'/Description',Localized=True,**{'Font size':17 if story else 15,'Wrap text':True,'Vertical alignment':2})
            if not story:
                self.choice_label(info,'TITLE_TEXT','FF_DETAILS','Detalles del mapa',(966,398),(332,26),19,'ffda90','ffda90')
                label=self.label(info,'SHORT_DESCRIPTION_TEXT','FF_MAP_INFO',k+'/Info',(966,446),(360,73))
                self.set(label,Localized=True,Dock=0,Color='f1eee9ff0000803f',
                         **{'Font size':14,'Wrap text':True,'Vertical alignment':2,'Bottom color':'f1eee9ff0000803f'})
            if i in (4,5,6):
                self.choice_label(info,'SUB_TITLE_TEXT','FF_DLC','Requiere la expansión en ambos equipos',
                                  (966,491),(355,20),12,'ffda90','ffda90')
        for child in self.children[id(t),find(t,'SCENARIO_DETAILS')['offset']]:
            if child['name'] in ('Line','DOTS_UNDERLINE','CUSTOMIZE_BUTTON'):
                node=self.clone(t,child,details,deep=True)
                x,y=child['properties']['Position']['value'][:2]
                self.set(node,Position=(x+791,y+363))
                if child['name']=='CUSTOMIZE_BUTTON':
                    self.set(node,**{'Bi-state':True})
        button(browse,'FF_ACTION_2','ELEGIR',895,568)
        button(browse,'FF_BACK','VOLVER',1037,568)
        settings=group('SCENARIO_CUSTOMISATION',root,'SCENARIO_CUSTOMISATION',10)
        self.set(settings,Hidden=True)
        heading(settings,'PERSONALIZAR',119,30)
        layout=self.clone(t,'SCENARIO_CUSTOMISATION_LAYOUT',settings)
        self.set(layout,Position=(966,312),Size=(400,282),**{'Ignore hidden children in layout':True})
        self.clone(t,'CUSTOMISATION_CATEGORIES',layout,deep=True)
        for i,caption in enumerate(('Dificultad general','Necesidades de la gente','Economía','Clima','Actitud de la sociedad','Generador')):
            row=self.clone(t,'DIFFICULTY_SLIDER' if i else 'MAIN_DIFFICULTY_SLIDER',layout,'FF_ROW_'+str(i),True)
            self.set(row,Size=(360,42))
            text=next(x for x in self.target['recipes'] if x['parent_offset']==row['offset'] and x['name']=='TITLE_TEXT')
            self.set(text,Text=caption,Localized=False,**{'Font size':12,'Wrap text':True})
        button(settings,'FF_ACTION_10',' ',966,456,382,14)
        button(settings,'FF_ACTION_11',' ',966,489,382,14)
        button(settings,'FF_ACTION_9','RESTABLECER',966,527,255,14)
        button(settings,'FF_ACTION_7','APLICAR',895,568)
        button(settings,'FF_ACTION_8','VOLVER',1037,568)

    def unified_scenarios(self,endless):


        t=self.base
        def at(path):
            return find(self.target,path)
        def group(parent,name,hidden=True):
            node=self.clone(t,'DOT_ITEM',parent,name)
            self.set(node,Position=(0,0,0,9),Size=(350,280),Hidden=hidden)
            return node
        def text(src,path,parent,name,caption,xy,size,points,localized=False):
            label=self.clone(src,path,parent,name)
            self.set(label,Position=(*xy,0,4),Size=size,Text=caption,Localized=localized,
                     Hidden=False,Transparent=False,Dock=0,**{'Anchor by':0,
                     'Horizontal alignment':2,'Vertical alignment':2,'Font size':points,
                     'Wrap text':True,'Focusable with mouse':False,'Focusable with gamepad':False})
            return label
        title=at('SCENARIO_TITLE')
        points=self.clone(t,'CAROUSEL_DOTS_LAYOUT',at('carousel_points_container'),'FFMP_DOTS')
        self.set(points,Hidden=True,**{'Auto layout':True,'Wrap':False})
        for i in range(14):
            dot=self.clone(t,'DOT_ITEM',points,'FF_POINT_'+str(i))
            self.set(dot,Position=(44.5+19*i,0))
            self.clone(t,'stroke_unlocked_visibility_container',dot,deep=True)
            mark=self.clone(t,'circle_selection_parent',dot,'FF_MARK')
            self.set(mark,Hidden=True)
            self.set(self.clone(t,'circle_selection',mark),Hidden=False,Scale=(1.25,1.25))
        details=at('SCENARIO_DETAILS')
        art=at('PICTURE_PARENT/SFX_MASK')
        names=group(title,'FFMP_NAMES')
        cards=group(details,'FFMP_CARDS')
        slides=group(art,'FFMP_ART')
        self.set(slides,Size=(1280,720))

        stories=['DEFAULT','TechHaven','REFUGEES','WINTERHOME','BUILDERS','Reconquest']
        maps=['765','820','027','929','519','112','403','715']
        pictures=['New Home','TechHaven','Refugees','Winterhome','Builders','On_The_Edge',
                  'The_Bridges','Winterhome','Refugees','TechHaven','Points','Canyon','Circle Largest','New Home']
        for i,picture in enumerate(pictures):
            story=i<6
            key=('Generated/ScenariosConfig/Scenarios/'+stories[i] if story else
                 'Generated/EndlessModeConfig/Endless modes/Endurance/Maps/EndlessModeMapDefinition'+maps[i-6])
            suffix=str(i)
            name=text(t,'SCENARIO_SELECTOR/TITLE_TEXT',names,'FF_NAME_'+suffix,
                      key+('/DisplayName' if story else '/Display name'),(174,34),(238,40),22,True)
            self.runtime_visibility(name)
            slide=self.clone(t,'PICTURE_A',slides,'FF_SLIDE_'+suffix)
            self.set(slide,Texture=r'UI\Menu\Scenarios_illustration_'+picture+'.dds',Hidden=True)
            card=group(cards,'FF_CARD_'+suffix)
            text(endless,'ENDLESS_MAP_DESCRIPTION',card,'FF_DESCRIPTION',key+'/Description',
                 (175,86),(344,106),13 if i in (1,10,11) else 15,True)
            if not story:
                text(endless,'ENDLESS_MAP_INFO',card,'FF_INFO',key+'/Info',(175,228),(335,86),14,True)
        modes=group(details,'FFMP_MODES')
        self.set(modes,Position=(0,283,0,9),Size=(350,40))
        for i,caption in enumerate(('Resistencia','Constructores','Apacible')):
            label=text(t,'SCENARIO_SELECTOR/TITLE_TEXT',modes,'FF_VARIANT_'+str(i),caption,(175,18),(218,36),19)
            self.runtime_visibility(label)
        for i,side in enumerate(('LEFT','RIGHT')):
            arrow=self.clone(t,'SCENARIOS_ARROW_'+side,modes,'FF_MODE_'+str(i))
            self.set(arrow,Position=(46+258*i,18),Size=(18,18),**{'Bi-state':True})
        start=at('START_BUTTON')
        for name,caption in [('FFMP_CREATE','CREAR SALA'),('FFMP_LOCK','BLOQUEADO')]:
            label=self.clone(t,'START_BUTTON/TEXT',start,name)
            self.set(label,Text=caption,Localized=False,Hidden=True,**{'Font size':15})
        settings=group(at('SCENARIO_CUSTOMISATION'),'FFMP_OPTIONS')
        self.set(settings,Position=(0,62,0,8),Size=(350,300))
        categories=self.clone(t,'CUSTOMISATION_CATEGORIES',settings,'FF_CATEGORIES',True)
        self.set(categories,Position=(175,12))
        for i,caption in enumerate(('Necesidades de la gente','Economía','Actitud de la sociedad','Generador')):
            row=self.clone(endless,'DIFFICULTY_SLIDER',settings,'FF_ROW_'+str(i),True)
            self.set(row,Position=(175,45+36*i))
            label=next(x for x in self.target['recipes'] if x['parent_offset']==row['offset'] and x['name']=='TITLE_TEXT')
            self.set(label,Text=caption,Localized=False,**{'Font size':11,'Wrap text':True})
        for i,caption in enumerate(('Peligros aleatorios','Asentamientos')):
            toggle=self.clone(endless,'PARAMETER_TOGGLE',settings,'FF_TOGGLE_'+str(i),True)
            self.set(toggle,Position=(175,186+32*i))
            label=next(x for x in self.target['recipes'] if x['parent_offset']==toggle['offset'] and x['name']=='TITLE_TEXT')
            self.set(label,Text=caption,Localized=False,Position=(80,0),Size=(238,36),**{'Font size':14})
        reset=self.clone(t,'DEFAULTS_BUTTON',settings,'FF_RESET',True)
        self.set(reset,Position=(175,266),**{'Bi-state':True})

    def scenario_group_selector(self, *, empty=False):



        t=self.base
        content=find(self.target,'CONTENT')
        sel_layout=find(self.target,'SCENARIO_SELECTION_LAYOUT')



        sel_pos=[175.0,191.0,0.0,2.0]
        sel_layout['properties']['Position']['value']=list(sel_pos)
        for preset in self.target['presets']:
            if preset['owner_offset']==sel_layout['offset'] and 'Position' in preset['properties']:
                preset['properties']['Position']['value']=list(sel_pos)


        group=self.clone(t,'SCENARIO_TITLE',content,'FF_SCENARIO_GROUP_SELECTOR')
        pos=(175.0,-8.0,0.0,9.0)
        size=(280.0,28.0,0.0,0.0)
        self.set(group,Position=pos,Size=size,Hidden=True,Transparent=True,
                 **{'Anchor by':0,'Auto layout':False,'Focusable with mouse':False})
        for preset in self.owned[group['offset']][1:]:
            if preset['name']=='SELECTION':
                preset['properties']['Hidden']['value']=False
                preset['active_properties']=['Hidden']
            elif preset['name'] in ('DETAILS','CUSTOMISATION','ALL_HIDDEN'):
                preset['properties']['Hidden']['value']=True
                preset['active_properties']=['Hidden']
        back_sounds=deepcopy(find(t,'BACK_BUTTON')['sounds'])
        left=self.clone(t,'SCENARIOS_ARROW_LEFT',group,'FF_GROUP_ARROW_LEFT')
        self.set(left,Position=(24.0,14.0,0.0,3.0),Size=(16.0,16.0),Hidden=False,Transparent=False,
                 **{'Anchor by':0,'Bi-state':False,'Focusable with mouse':True})
        if not left.get('sounds'):
            left['sounds']=deepcopy(back_sounds)
        title=self.clone(t,'SCENARIO_SELECTOR/TITLE_TEXT',group,'FF_GROUP_TITLE')
        self.set(title,Position=(140.0,14.0,0.0,4.0),Size=(204.0,28.0),Hidden=False,Transparent=False,
                 Text='Principales',Localized=False,
                 **{'Anchor by':0,'Font size':18,'Horizontal alignment':2,'Vertical alignment':2,
                    'Focusable with mouse':False})
        right=self.clone(t,'SCENARIOS_ARROW_RIGHT',group,'FF_GROUP_ARROW_RIGHT')
        self.set(right,Position=(256.0,14.0,0.0,3.0),Size=(16.0,16.0),Hidden=False,Transparent=False,
                 **{'Anchor by':0,'Bi-state':False,'Focusable with mouse':True})
        if not right.get('sounds'):
            right['sounds']=deepcopy(back_sounds)
        if empty:

            notice=self.clone(t,'SCENARIO_DETAILS/DESCRIPTION_TEXT',content,'FF_GROUP_EMPTY')
            self.set(notice,Position=tuple(sel_pos),Size=(320.0,120.0),Text='',Localized=False,
                     Transparent=False,**{'Wrap text':True,'Vertical alignment':2,'Horizontal alignment':2,
                                          'Focusable with mouse':False,'Focusable with gamepad':False})
            self.runtime_visibility(notice)
        return group

    def board(self,root,fields=False,city=False):
        s=self.selector

        boxes=[(640,72,920,52,32),(640,154,980,42,21)]
        for row in range(4):
            boxes.extend([(526,234+row*62,730,50,18),(1020,234+row*62,190,50,16)])
        boxes.extend([(x,526,300,51,18) for x in (296,640,984)])
        boxes.extend([(640,594,1110,49,15),(640,670,240,40,17)])
        if city:
            boxes[2:10]=[(640,194+39*i,880,36,17) for i in range(8)]
        self.rows(root,boxes,fields)
        if fields:
            frost_ui.add_fields(self,root,boxes,city)

    def rows(self,root,boxes,fields):
        s=self.selector
        for i,(x,y,w,h,points) in enumerate(boxes):
            btn=self.clone(s,'BACK_BUTTON',root,'FF_ROW_'+str(i))
            static=(len(boxes)==15 and i in (0,1,13)) or (len(boxes)==10 and i not in (1,2))
            self.set(btn,Position=(x,y),Size=(w,h),Transparent=static,
                     **{'Bi-state':True,'Focusable with mouse':not static,
                        'Focusable with gamepad':not static,'Clickable with gamepad':not static})
            if fields:
                self.runtime_visibility(btn)
                self.set(btn,Position=(x,y,0,6),**{'Anchor by':0})
                if not static:
                    frost_ui.style_button(self,btn)
            if static:
                btn['sounds']=[]
            label=self.label(btn,'HEADER_LAYOUT/TEXT' if static else 'BACK_BUTTON/TEXT',
                             'TEXT',' ',(w/2,h/2),(w,h))
            self.set(label,Dock=0,**{'Font size':points})
            if fields:
                self.set(label,**{'Wrap text':True,'Vertical alignment':2})
            for prop in self.owned[label['offset']]:
                highlight=prop.get('name')=='HIGHLIGHTED'
                prop['properties']['Color']['value']=('ffda90ff' if highlight or i in (0,13) else 'e6edf2ff')+'0000803f'
            for preset in self.owned[btn['offset']][1:]:
                if preset['name']=='HIGHLIGHTED':
                    self.set_scale(preset,1.04)
                elif preset['name']=='PRESSED':
                    self.set_scale(preset,.98)

    @staticmethod
    def set_scale(preset,scale):
        preset['properties']['Scale']['value'][:2]=[scale,scale]

    def page(self,name,page,schema=1,artwork=None,prefix=None,notice=None,fields=False):
        s=self.selector
        root=self.clone(s,'CONTENT',self.frame,name)
        self.set(root,Position=(0,0,0,28),Size=(1280,720),Hidden=True,Transparent=True)

        for key,alpha in [('FF_DIM','40'),('FF_FULL','ff')]:
            preset=deepcopy(self.owned[root['offset']][1])
            preset.update(offset=next(self.ids),name=key,active_properties=['Color'])
            preset['properties']['Color']['value']='ffffff'+alpha+'0000803f'
            self.target['presets'].append(preset)
        show=deepcopy(find(s,'MODE_BUTTON')['events']['OnHighlight'])
        for frame,key,duration in zip(show['body']['presets'],('FF_DIM','FF_FULL'),(0,.32)):
            frame['Preset name']['value']=key
            frame['Time']['value']=duration
        root['events']['OnShow']=show
        if schema>=3:
            root['events']['OnShow']=deepcopy(find(s,'MODES_LAYOUT')['events']['OnShow'])
            for preset in self.target['presets']:
                if preset['owner_offset']==root['offset'] and preset['name'] in ('FF_DIM','FF_FULL'):
                    dim=preset['name']=='FF_DIM'
                    preset['name']='CATEGORY_SHOW_0' if dim else 'CATEGORY_SHOW_2'
                    preset['properties']['Color']['value']='ffffff'+('00' if dim else 'ff')+'0000803f'

        bg=self.clone(s,'BACKGROUND',root,'FF_BACKDROP')
        self.set(bg,Texture=r'UI\White_Box_01.dds',Color='101922ff0000803f',
                 Position=(640,360),Size=(2800,1600),Transparent=False,
                 **{'Mapping scale X':1.,'Mapping scale Y':1.})
        if schema==4:
            self.set(bg,Position=(640,360,0,0),**{'Focusable with mouse':True})
        hands=bool(artwork) or (schema>=3 and name.endswith('_HOME'))
        if (schema!=3 and not hands) or page is None:
            city=self.clone(s,'city_base',root,'FF_CITY')
        elif hands:
            self.set(bg,Color='0a1018ff0000803f')
        else:
            splash=next(x for x in s['recipes'] if x['path']=='FRAME/INK_PANEL/SFX_MASK')
            ink=self.clone(s,splash,root,'FF_SPLASH')
            self.set(ink,Position=(0,0,0,1),Hidden=False)
        if notice:
            msg=self.label(root,'HEADER_LAYOUT/TEXT','FF_NOTICE',notice,(640,670,0,9),(820,38))
            self.set(msg,Hidden=True,Color='ffda90ff0000803f',**{'Font size':16,
                     'Bottom color':'ffda90ff0000803f','Wrap text':True,'Vertical alignment':2})
        if artwork:
            frost_ui.add_pictures(self,root,prefix,artwork)
        if page is None:
            self.set(city,Color='646d77ab0000803f')
            self.board(root,fields)
            return
        n=len(page['choices'])
        lights=['CITY_ENDURANCE','CITY_SERENITY'] if n==2 else ['CITY_ENDURANCE','CITY_THE_BUILDERS','CITY_SERENITY']
        if schema==4 and not hands:
            self.set(city,Position=(31,-162,0,2),**{'Focusable with mouse':False})
            for i,key in enumerate(lights):
                light=self.clone(s,key,root,'FF_LIGHT_'+str(i))
                self.set(light,Position=(31,-162,0,3),Hidden=True,Color='ffffffff0000803f',
                         **{'Focusable with mouse':False,'Focusable with gamepad':False})
                light['events']={}
        if schema==1:

            for i,key in enumerate(lights):
                light=self.clone(s,key,root,'FF_LIGHT_'+str(i))
                self.set(light,Hidden=True,Transparent=False)
        self.label(root,'HEADER_LAYOUT/TEXT','FF_TITLE',page['title'],(640,69,0,10) if schema==4 else (640,69),(900,42))


        dots=find(s,'HEADER_LAYOUT/DOTS_UNDERLINE')
        picture,=[c for c in self.children[id(s),dots['offset']] if c['class_name']=='UIPictureRecipe']
        line=self.clone(s,picture,root,'FF_LINE')
        self.set(line,Position=(640,98,0,10) if schema==4 else (640,98),Transparent=False,**{'Anchor by':0})
        width=536 if n==2 else 362
        for i,(title,subtitle,hint) in enumerate(page['choices']):
            x=640+(i-(n-1)/2)*(width+36)
            option=self.clone(s,'MODE_BUTTON',root,'FF_ACTION_'+str(i))
            self.set(option,Position=(x,380),Size=(width,520),**{'Bi-state':True})
            if schema==3 and not hands and i==0:


                city=self.clone(s,'city_base',option,'FF_CITY')
                left,top=city['properties']['Position']['value'][:2]
                self.set(city,Position=(left-x+width/2,top-120,0,-1),
                         **{'Focusable with mouse':False,'Focusable with gamepad':False})
            if 2<=schema<=3 and not hands:
                self.choice_light(option,lights[i],x,width)

            cx,cy=width/2,392
            ornament=self.clone(s,'ornaments_and_stroke',option,deep=True)
            sx,sy=ornament['properties']['Scale']['value'][:2]
            ox,oy=find(s,'ornaments_and_stroke/stroke')['properties']['Position']['value'][:2]
            self.set(ornament,Position=(cx-sx*ox,cy-sy*oy),Transparent=True)

            if schema==4:
                self.set(option,Position=(x,380,0,6))
                option['events']={}
                option['animations']=[]
            for hot in range(2 if schema==4 else 1):
                parent=option
                if schema==4:
                    parent=self.clone(s,'CONTENT',root,('FF_HOT_' if hot else 'FF_IDLE_')+str(i))
                    self.set(parent,Position=(x-width/2,120,0,7),Size=(width,520),Hidden=bool(hot),
                             Transparent=True,**{'Focusable with mouse':False,'Focusable with gamepad':False})
                self.choice_label(parent,'TITLE_TEXT','FF_NAME',title,(cx,cy-2),(width-8,42),
                                  28 if len(title)<=12 else 24,'ffda90' if hot else 'e8e5de','ffda90')
                self.choice_label(parent,'SUB_TITLE_TEXT','FF_DETAIL',subtitle,(cx,cy+40),(width-8,28),
                                  19,'fff2d4' if hot else 'd3d8dc','fff2d4')
                self.choice_label(parent,'SHORT_DESCRIPTION_TEXT','FF_HINT',hint,(cx,cy+76),(278,60),
                                  13,'a9e4ed' if hot else '84b6c1','a9e4ed')
        back=self.clone(s,'BACK_BUTTON',root,'FF_BACK',True)
        self.set(back,**{'Bi-state':True})


def compile_menu(repo,menus,*,digests=None,composer=None):
    parse, serialize = _recipe_codecs()
    if composer:
        for menu in menus:
            if 'cityHUD' not in menu:
                composer.claim('menu:entry_prefix',menu['prefix'],menu['prefix'])
        frost_ui.claim_hud_nodes(composer,menus)
    check(len({m['prefix'] for m in menus})==len(menus),'MENU_SLOT_CONFLICT')
    cards=[m['cityHUD'] for m in menus if 'cityHUD' in m]
    for card in cards:
        frost_ui.validate_hud(card)
    menus=[m for m in menus if 'cityHUD' not in m]
    for menu in menus:
        validate(menu)
    vanilla=any(menu['schema']==5 for menu in menus)
    unified=any(menu['schema']==6 for menu in menus)
    check(not (vanilla and unified))
    fields=any(m.get('frostUI',{}).get('version',0)>=2 for m in menus)
    cities=[m for m in menus if m.get('frostUI',{}).get('city')]
    sources=list(inputs(repo,any(menu['schema']>=3 for menu in menus),vanilla or unified,fields,bool(cities or cards),digests=digests))
    city=sources.pop() if cities or cards else None
    editor=sources.pop() if fields else None
    b=Builder(*sources[:3],editor=editor,composer=composer if menus else None)
    for slot,menu in enumerate(menus):
        b.contribute(menu['prefix'])
        b.entry(menu,slot)
    panels={PANEL:b} if menus else {}
    if cities or cards:
        hud=Builder(city,b.selector,editor=editor,composer=composer,ident=frost_ui.CITY[0])
        root=find(hud.target,'FRAME/HUD')
        for slot,menu in enumerate(cities):
            hud.contribute(menu['prefix'])
            frost_ui.add_city(hud,root,menu['prefix'],menu['frostUI']['version'],slot)
        sheet=frost_ui.selection_sources(repo,hud,ROW,HEADER) if any(c['version']==3 for c in cards) else None
        for slot,card in enumerate(cards):
            hud.contribute(card['prefix'])
            frost_ui.add_card(hud,root,card,slot,sheet)
        panels[frost_ui.CITY[0]]=hud
    if unified:
        editor=Builder(sources[2],b.selector,sources[3],composer=composer,ident=0x27f609fb)
        editor.contribute('FFMP')
        editor.unified_scenarios(sources[3])
        panels[0x27f609fb]=editor
    if vanilla:


        for key,tr in zip((0x27f609fb,0xfee9c48e),sources[2:]):
            editor=Builder(tr,b.selector,None if tr is b.scenarios else b.scenarios,composer=composer,ident=key)
            editor.contribute('FFMP')
            start=find(editor.target,'START_BUTTON')
            label=editor.clone(tr,'START_BUTTON/TEXT',start,'FFMP_CREATE')
            editor.set(label,Text='CREAR SALA',Localized=False,Hidden=True,**{'Font size':15})
            if tr is not b.scenarios:
                title=find(editor.target,'ENDLESS_MODE_NAME')
                for i,side in enumerate(('LEFT','RIGHT')):
                    btn=editor.clone(b.scenarios,'SCENARIOS_ARROW_'+side,title,'FFMP_MODE_'+str(i))
                    editor.set(btn,Position=(54+i*404,16),Size=(20,20),Hidden=True,
                               **{'Bi-state':True,'Ignore layout':True})
            panels[key]=editor
    members={}
    for ident,builder in sorted(panels.items()):
        raw=serialize(builder.target)
        if ident == PANEL and any(m['prefix']=='FFME' and m['schema']==4 for m in menus):
            import editor_menu
            import sys
            raw=editor_menu.adapt_panel(raw, sys.modules[__name__])
        check(serialize(parse(raw))==raw and len(raw)<=(6000000 if ident==frost_ui.CITY[0] else 2000000),'MENU_LIMIT')
        members[ident]=raw
    if composer:
        for ident,raw in members.items():
            composer.put_ui_panel(ident,raw,panels[ident].owners)
        return
    data=b''
    index=HEADER+struct.pack('<Q',len(members))
    for ident,raw in members.items():
        codec=zlib.compressobj(9,zlib.DEFLATED,31)
        block=codec.compress(raw)+codec.flush()
        index+=ROW.pack(ident,len(block),len(raw),len(data),1)
        data+=block
    return data,index


def add_scenario_group_selector(raw, *, allow_chained=False, empty=False):
    import integration as api
    parse, serialize = _recipe_codecs()
    if not allow_chained:
        expected = (api.platform_io.MENU[0x27f609fb] if api.platform_io else
                    'f29ed973089e52e6546df871880107b2d072c43b27be7857d0c58bc562c8df6c')
        check(hashlib.sha256(raw).hexdigest()==expected,'UNSUPPORTED_MENU_BASE')
    base=parse(raw)
    check(serialize(base)==raw,'MENU_ROUNDTRIP')
    check(not any(x.get('name')=='FF_SCENARIO_GROUP_SELECTOR' for x in base['recipes']),'DUPLICATE_SCENARIO_GROUP_SELECTOR')
    editor=Builder(base,None)
    editor.scenario_group_selector(empty=empty)
    out=serialize(editor.target)
    check(serialize(parse(out))==out,'MENU_ROUNDTRIP')
    return out
