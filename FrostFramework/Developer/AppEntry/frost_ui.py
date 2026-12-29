"""FrostUI v4. Páginas, campos y elementos del HUD."""
import hashlib
import re
import struct
import zlib

SIDE=512
LENGTH=SIDE*SIDE*4
TEXTURE_INDEX='95c51889f3791c514b03158e158fb72aad6b6ad1d07c98014da7cd17c23fac86'
TEXTURE_HEADER=struct.pack('<4I2HI',SIDE,SIDE,21,1,SIDE,SIDE,LENGTH)+bytes(120)


class BoundMenu(dict):
    """Los píxeles proceden de los mismos bytes que pasaron la firma del mod."""


def require(condition,reason='INVALID_FROSTUI'):
    if not condition:
        raise ValueError(reason)


def validate(menu):
    if 'frostUI' not in menu:
        return
    spec=menu['frostUI']
    require(menu['schema']>=4 and isinstance(spec,dict) and set(spec)-{'notices','city'}=={'version','pages'})
    require(type(spec['version']) is int and spec['version'] in (1,2,3))
    if spec['version']>=2:
        require(menu.get('board') is True and type(spec.get('city',False)) is bool)
    else:
        require('city' not in spec)
    groups=spec['pages']
    require(isinstance(groups,dict) and groups and groups.keys()<=menu['pages'].keys())
    notices=spec.get('notices',{})
    require(isinstance(notices,dict) and notices.keys()<=menu['pages'].keys())
    for message in notices.values():
        require(isinstance(message,str) and message.isprintable() and 0<len(message)<=88)
        message.encode('utf-8')
    for name,entries in groups.items():
        require(isinstance(entries,list) and len(entries)==len(menu['pages'][name]['choices']))
        for item in entries:
            require(isinstance(item,dict) and set(item)=={'key','size','y','offset','sha256'})
            require(isinstance(item['key'],str) and re.fullmatch('[a-z][a-z0-9_]{0,23}',item['key']))
            require(isinstance(item['sha256'],str) and re.fullmatch('[a-f0-9]{64}',item['sha256']))
            require(type(item['offset']) is int and 0<=item['offset']<=4*1024*1024-LENGTH)
            require(type(item['size']) is int and 32<=item['size']<=336 and type(item['y']) is int)
            require(108+item['size']/2<=item['y']<=475-item['size']/2)


def bind(menu,binary):
    if 'frostUI' not in menu:
        return menu
    out=BoundMenu(menu)
    out.pixels={}
    for entries in menu['frostUI']['pages'].values():
        for item in entries:
            start=item['offset']
            pixels=binary[start:start+LENGTH]
            require(len(pixels)==LENGTH and hashlib.sha256(pixels).hexdigest()==item['sha256'],
                    'FROSTUI_IMAGE_CHANGED')
            key=item['key']
            require(key not in out.pixels or out.pixels[key]==pixels,'FROSTUI_KEY_CONFLICT')
            out.pixels[key]=pixels
    return out


def path(prefix,key):
    return 'UI/FrostUI/'+prefix.lower()+'/'+key


def add_pictures(builder,root,prefix,entries):
    width=536 if len(entries)==2 else 362
    for i,art in enumerate(entries):
        x=640+(i-(len(entries)-1)/2)*(width+36)
        for state,alpha in [('IDLE','c2'),('HOT','ff'),('DIM','7a')]:
            picture=builder.clone(builder.selector,'city_base',root,'FF_ART_'+state+'_'+str(i))
            builder.set(picture,Texture=path(prefix,art['key']).replace('/','\\')+'.dds',
                        Position=(x,art['y'],0,3),Size=(art['size'],art['size']),Scale=(1.,1.,1.),
                        Color='ffffff'+alpha+'0000803f',Hidden=state!='IDLE',Transparent=False,
                        **{'Anchor by':0,'Focusable with mouse':False,'Focusable with gamepad':False,
                           'Clickable with gamepad':False})



CARD_SIZES={'crown':(388,42),'rail':(388,28),'foot':(388,30),'key':(44,22)}


def hud_texture(name):
    """Polígonos en coordenadas lógicas. La textura del motor usa BGRA recto."""
    pixels=bytearray(LENGTH)
    width,height=CARD_SIZES.get(name,(32,32) if name=='pointer' else (108,26))
    def fill(tint,*points):
        r,g,b,a=bytes.fromhex(tint)
        ink=bytes((b,g,r,a))
        for row in range(SIDE):
            y=(row+.5)*height/SIDE
            cuts=sorted(round(((y-y1)*(x2-x1)/(y2-y1)+x1)*SIDE/width)
                        for (x1,y1),(x2,y2) in zip(points,points[1:]+points[:1])
                        if min(y1,y2)<=y<max(y1,y2))
            for x1,x2 in zip(cuts[::2],cuts[1::2]):
                start=4*(row*SIDE+x1)
                pixels[start:start+4*(x2-x1)]=ink*(x2-x1)
    if name=='pointer':

        fill('03101b70',(3,3),(30,19),(20,21),(25,29),(17,32),(12,24),(5,30))
        fill('091b28ff',(1,1),(29,17),(18,19),(23,27),(16,31),(11,22),(3,29))
        fill('fff4d5ff',(3,4),(24,16),(15,18),(20.8,26.5),(16.6,29),(11.2,19),(4.5,25))
        fill('efb964ff',(4.5,6.6),(20.8,15.6),(13.5,17),(19,26),(17,27),(11.2,17),(5.6,22))
        fill('ffe3a2ff',(4.5,6.6),(20.8,15.6),(12.3,15.9))
        fill('bd7436ff',(4.5,6.6),(12.3,15.9),(5.6,22))
    elif name=='badge':
        fill('091825ec',(0,0),(99,0),(108,13),(99,26),(0,26))
        fill('7496a7cd',(0,1),(98.5,1),(106.8,13),(98.5,25),(0,25))
        fill('102737f2',(0,1.7),(98,1.7),(105.8,13),(98,24.3),(0,24.3))
        fill('213d4bf4',(0,1.7),(98,1.7),(105.8,13),(0,13))
        fill('f6cf89ff',(0,1),(2,1),(2,25),(0,25))
        fill('ffdd9cff',(8,9),(11,13),(8,17),(5,13))
        fill('ffdd9cff',(97,11),(99,13),(97,15),(95,13))
    elif name in CARD_SIZES:
        w,h=width,height
        def strip(ink,x,y,dx,dy):
            fill(ink,(x,y),(x+dx,y),(x+dx,y+dy),(x,y+dy))
        def gem(x,y,r,ink):
            fill(ink,(x-r,y),(x,y-r),(x+r,y),(x,y+r))
        if name=='key':
            for gap,ink in [(0,'98bfceff'),(1,'0e1e2bfa')]:
                fill(ink,(gap,11),(6+gap,gap),(38-gap,gap),(44-gap,11),(38-gap,22-gap),(6+gap,22-gap))
            fill('203947ef',(2,11),(7,2),(37,2),(42,11))
        elif name=='rail':
            strip('0b1722f4',0,0,w,h)
            strip('425460aa',10,h-0.8,w-20,0.8)
            for x in (0,w-1):
                strip('a9bcc5e6',x,0,1,h)
        else:
            top=name=='crown'
            for gap,ink in [(0,'b3c2caff'),(1,'0a131ff8'),(3,'405363ff'),(3.6,'101f2ffa')]:
                pts=((gap,h),(gap,11),(11,gap),(w-11,gap),(w-gap,11),(w-gap,h))
                fill(ink,*[(x,y if top else h-y) for x,y in pts])
            y=h-1.6 if top else .7
            strip('b5cfdbcf',9,y,w-18,.85)
            gem(w/2,y+.4,1.9,'78d9ffff')
            for x in (8,w-8):
                gem(x,h/2,1.8,'e1e5dfea')
            if top:
                for x in (40,288):
                    strip('8da4aebb',x,21,60,.9)
                    gem(x+30,21.5,3,'b3d3deff')
                    gem(x+30,21.5,1.7,'172736ff')
                    for dx in (21,39):
                        gem(x+dx,21.5,1.3,'b3d3deff')
    else:
        raise ValueError('UNKNOWN_HUD_IMAGE')
    return bytes(pixels)


def compile_textures(repo,menus,row,header,*,composer=None,owner=None,pack=True):

    if composer is None:
        from frost_ids import murmur2
    index=(repo/'textures-s3.idx').read_bytes()
    require(hashlib.sha256(index).hexdigest()==TEXTURE_INDEX,'UNSUPPORTED_TEXTURE_BASE')
    occupied={r[0] for r in row.iter_unpack(index[11:])}
    blocks={}
    keys=set()
    shared_hud=False
    cards=False
    for menu in menus:
        images={}
        shared_keys=set()
        mod_owner=owner or menu.get('owner') or menu.get('prefix') or menu.get('cityHUD',{}).get('prefix') or 'frostui'
        if menu.get('cityHUD',{}).get('version')==2 and not cards:
            cards=True
            for key in CARD_SIZES:
                p=path('_card',key)
                images[p]=hud_texture(key)
                shared_keys.add(p)
        elif 'frostUI' in menu:
            require(isinstance(menu,BoundMenu),'UNBOUND_FROSTUI')
            images={path(menu['prefix'],key):value for key,value in menu.pixels.items()}
        if menu.get('frostUI',{}).get('city') and menu['frostUI']['version']==3 and not shared_hud:
            shared_hud=True
            for name in ('pointer','badge'):
                p=path('_hud',name)
                images[p]=hud_texture(name)
                shared_keys.add(p)
        for key,pixels in images.items():
            virtual=key.lower()+'.texture'
            raw=TEXTURE_HEADER+pixels
            if composer is not None:
                img_owner='frostui' if key in shared_keys else mod_owner
                ident=composer.add_ui_texture(virtual,raw,img_owner,occupied)
            else:
                ident=murmur2(virtual.encode('ascii'))
                require(ident not in occupied and ident not in keys,'FROSTUI_ID_CONFLICT')
            keys.add(ident)
            if not pack or ident in blocks:
                continue
            codec=zlib.compressobj(6,zlib.DEFLATED,31)
            blocks[ident]=codec.compress(raw)+codec.flush()
    if not pack:
        return
    data=bytearray()
    idx=bytearray(header+struct.pack('<Q',len(blocks)))
    for ident,block in sorted(blocks.items()):
        idx.extend(row.pack(ident,len(block),len(TEXTURE_HEADER)+LENGTH,len(data),1))
        data.extend(block)
    return bytes(data),bytes(idx)


def compose_textures(repo,menus,composer,*,row=None,header=b'\x00\x02\x01',owner=None):
    """Encadenar texturas FrostUI directamente sobre SessionComposer sin escribir *_001 en disco."""
    if row is None:
        row=struct.Struct('<IQQQB')
    return compile_textures(repo,menus,row,header,composer=composer,owner=owner,pack=False)


def claim_hud_nodes(composer,menus,*,owner=None):
    """Reclamar propiedad atómica de ranuras HUD y nodos UI en templates/4172fc94."""
    for menu in menus:
        if 'cityHUD' in menu:
            spec=menu['cityHUD']
            validate_hud(spec)
            prefix=spec['prefix']
            mod_owner=owner or menu.get('owner') or prefix
            composer.claim('menu:hud_slot',prefix,mod_owner)
            composer.claim('ui:node',f'4172fc94:FRAME/HUD/{prefix}_TOOLS',mod_owner)
            composer.claim('ui:node',f'4172fc94:FRAME/HUD/{prefix}_CARD',mod_owner)
        elif menu.get('frostUI',{}).get('city'):
            prefix=menu['prefix']
            mod_owner=owner or menu.get('owner') or prefix
            composer.claim('menu:hud_slot',prefix,mod_owner)
            for suffix in ('TOOLS','PLAN','CITY'):
                composer.claim('ui:node',f'4172fc94:FRAME/HUD/{prefix}_{suffix}',mod_owner)


INPUT=(0x403d5415,'6b6654998c5f9fd579b8160cc25e1598dcab7703ade7248dafbebd8280cfe93c')
CITY=(0x4172fc94,'72a5c52788282a043b31acfd137742bc006664b12a6ccac78bd547a64d9f5417')


def style_button(b,node):
    b.set(node,Texture=r'UI\White_Box_01.dds',Transparent=False,Color='1d3344ed0000803f',
          **{'Mapping scale X':1.,'Mapping scale Y':1.})
    for preset in b.owned[node['offset']][1:]:
        tint={'HIGHLIGHTED':'375367','PRESSED':'496578'}.get(preset['name'],'1d3344')
        preset['properties']['Color']['value']=tint+'ed0000803f'
        if 'Color' not in preset['active_properties']:
            preset['active_properties'].append('Color')


def add_fields(b,root,boxes,city):
    for row in ([8] if city else [2,4,8]):
        x,y,w,h,_=boxes[row]
        field=b.clone(b.editor,'SAVE_NAME_INPUT',root,'FF_INPUT_'+str(row))

        b.set(field,Text='',Localized=False,Hidden=True,Transparent=False,Dock=0,
              Position=(x-w/2+164,y-h/2,0,8),Size=(w-180,h),Scale=(1.,1.,1.),
              Color='fff2d4ff0000803f',**{'Bottom color':'fff2d4ff0000803f',
              'Anchor by':1,'Max input length':240 if city else 32,'Upper case':False,
              'Horizontal alignment':0,'Vertical alignment':2,'Can select text':False,
              'Unselectable by tap':True,'Limit to width':False,'Wrap text':False,'Line breaking':False,
              'Font size':17,'Focusable with mouse':False,'Focusable with gamepad':False,
              'Clickable with gamepad':False})
        caption=b.label(root,'BACK_BUTTON/TEXT','FF_CAPTION_'+str(row),
                        ('Escribir' if city else {2:'SteamID64',4:'Nombre',8:'ID o IP'}[row]),
                        (x-w/2+77,y,0,8),(142,h))
        b.set(caption,Hidden=True,Dock=0,Color='9edce4ff0000803f',
              **{'Font size':15,'Vertical alignment':2,'Wrap text':True})
        line=b.clone(b.selector,'city_base',root,'FF_FOCUS_'+str(row))
        b.set(line,Texture=r'UI\White_Box_01.dds',Position=(x,y+h/2-1,0,9),Size=(w,2),
              Scale=(1.,1.,1.),Hidden=True,Transparent=False,Color='ffda90ff0000803f',
              **{'Anchor by':0,'Focusable with mouse':False,'Focusable with gamepad':False,
                 'Clickable with gamepad':False})


def add_city(b,hud,prefix,version=2,slot=0):
    def group(name):
        x=b.clone(b.selector,'CONTENT',hud,prefix+'_'+name)
        b.set(x,Hidden=True,Transparent=True,Position=(0,0,0,24),Size=(1280,720),
              Scale=(1.,1.,1.),**{'Anchor by':1,'Focusable with mouse':False,'Focusable with gamepad':False})
        x['events']={}
        return x
    bar=group('TOOLS')
    if slot:
        b.set(bar,Position=(slot*216,0,0,24))
    first=(64,108,108,26,12) if version==3 else (63,114,106,32,15)
    b.rows(bar,[first,(112,153,204,34,14),(112,191,204,34,14),
                (1068,129,392,62,14)],True)
    if version==3:
        button=next(x for x in b.target['recipes'] if x.get('parent_offset')==bar['offset'] and x['name']=='FF_ROW_0')
        b.set(button,Texture=r'UI\FrostUI\_hud\badge.dds',Color='ffffffff0000803f')
        for preset in b.owned[button['offset']][1:]:
            tint={'HIGHLIGHTED':'ffebbc','PRESSED':'a6dced'}.get(preset['name'],'ffffff')
            preset['properties']['Color']['value']=tint+'ff0000803f'
    plan=group('PLAN')
    boxes=[(288,32,545,40,19),(936,32,244,40,15),(1164,32,182,40,15)]
    boxes.extend((110+i*212,75,204,30,14) for i in range(6))
    boxes.append((640,694,1190,36,14))
    b.rows(plan,boxes,True)
    board=group('CITY')
    for parent in (plan,board):
        backdrop(b,parent)
    b.board(board,True,True)
    if version==3:
        add_plot(b,plan)
        for parent in (bar,plan):
            add_pointer(b,parent)


def backdrop(b,board):
    bg=b.clone(b.selector,'BACKGROUND',board,'FF_BACKDROP')
    b.set(bg,Texture=r'UI\White_Box_01.dds',Position=(640,360,0,0),Size=(2800,1600),
          Color='08111bea0000803f',Hidden=False,Transparent=False,**{'Anchor by':0,
          'Mapping scale X':1.,'Mapping scale Y':1.,'Focusable with mouse':True})


def surface(b,parent,name,y,layer,size,hidden):
    node=b.clone(b.selector,'CONTENT',parent,name)
    b.set(node,Position=(0,y,0,layer),Size=size,Scale=(1.,1.,1.),Hidden=hidden,
          Transparent=True,**{'Anchor by':1,'Clip children':not hidden,
          'Focusable with mouse':False,'Focusable with gamepad':False,'Clickable with gamepad':False})
    node['events']={}
    return node


def tile(b,parent,name,x,y,w,h,tint,layer,hidden=False):
    node=b.clone(b.selector,'city_base',parent,name)
    b.set(node,Texture=r'UI\White_Box_01.dds',Position=(x,y,0,layer),Size=(w,h),Dock=0,
          Scale=(1.,1.,1.),Color=tint+'0000803f',Hidden=hidden,Transparent=False,
          **{'Anchor by':0,'Mapping scale X':1.,'Mapping scale Y':1.,'Focusable with mouse':False,
             'Focusable with gamepad':False,'Clickable with gamepad':False})
    node['events']={}


def add_plot(b,plan):
    tile(b,plan,'FF_PAPER',640,384,1280,576,'142935ff',1)
    plot=surface(b,plan,'FF_PLOT',96,2,(1280,576),False)

    for prefix,count,w,h,layer,tint in [('X',70,1,576,1,'294b59ff'),('Y',34,1280,1,1,'294b59ff'),
                                       ('SITE',512,8,8,2,'d9eef2ff')]:
        for i in range(count):
            tile(b,plot,'FF_'+prefix+'_'+str(i),0,0,w,h,tint,layer,True)


def add_pointer(b,parent):
    pin=surface(b,parent,'FF_PIN',0,7,(32,32),True)
    for i,(x,y) in enumerate([(0,-11),(0,11),(-11,0),(11,0)]):
        tile(b,pin,'ARM_'+str(i),x,y,3 if y else 10,10 if y else 3,'91f1ffff',1)
    cursor=surface(b,parent,'FF_PEER',0,8,(24,24),True)

    arrow=b.clone(b.selector,'city_base',cursor,'FF_ARROW')
    b.set(arrow,Texture=r'UI\FrostUI\_hud\pointer.dds',Position=(11,11,0,3),Size=(24,24),
          Scale=(1.,1.,1.),Color='ffffffff0000803f',Hidden=False,Transparent=False,Dock=0,
          **{'Anchor by':0,'Mapping scale X':1.,'Mapping scale Y':1.,'Focusable with mouse':False,
             'Focusable with gamepad':False,'Clickable with gamepad':False})
    arrow['events']={}
    tag=b.clone(b.selector,'BACK_BUTTON',cursor,'FF_NAME')
    b.set(tag,Position=(90,26,0,2),Size=(128,20),Hidden=False,Transparent=False,
          Texture=r'UI\White_Box_01.dds',Color='0b202fe00000803f',**{'Anchor by':0,
          'Focusable with mouse':False,'Focusable with gamepad':False,'Clickable with gamepad':False})
    tag['sounds']=[]
    tag['events']={}
    text=b.label(tag,'BACK_BUTTON/TEXT','TEXT',' ',(64,10),(126,20))
    b.set(text,Dock=0,Color='ffe3b4ff0000803f',**{'Font size':11,'Vertical alignment':2,'Wrap text':True})



ATLASES={'resources':(r'UI\Elements\Resources_Icos.dds',4,4),
         'icons':(r'UI\Tiles\Icons.dds',16,16),
         'buttons':(r'UI\Tiles\ButtonsAtlas.dds',4,8),
         'hud':(r'UI\Tiles\VariousHUDPanelsAtlas.dds',24,24)}


def validate_hud(hud):
    require(isinstance(hud,dict) and type(hud.get('version')) is int and hud['version'] in (1,2,3),
            'INVALID_CITY_HUD')
    extra={'title','split'} if hud['version']==3 else set()
    require(set(hud)=={'version','prefix','icon','rows'} | extra and isinstance(hud['prefix'],str) and
            re.fullmatch('[A-Z][A-Z0-9_]{1,9}',hud['prefix']) and
            isinstance(hud['rows'],list) and 1<=len(hud['rows'])<=14,'INVALID_CITY_HUD')
    if extra:
        title=hud['title']
        require(type(hud['split']) is int and 0<hud['split']<len(hud['rows']) and
                isinstance(title,str) and 1<=len(title)<=20 and title.strip()==title and
                title.isprintable() and not set('<>[]')&set(title),'INVALID_CITY_SHEET')
    for cell in [hud['icon'],*hud['rows']]:
        require(isinstance(cell,list) and len(cell)==3 and isinstance(cell[0],str) and cell[0] in ATLASES and
                all(type(i) is int and 0<=i<n for i,n in zip(cell[1:],ATLASES[cell[0]][1:])),
                'INVALID_HUD_ICON')


def add_card(b,hud,spec,slot,sheet=None):
    prefix=spec['prefix']
    def pict(parent,name,cell,x,y,size,color):
        texture,n,m=ATLASES[cell[0]]
        pic=b.clone(b.selector,'city_base',parent,name)
        b.set(pic,Texture=texture,Position=(x,y,0,8),Size=(size,size),Scale=(1.,1.,1.),Dock=0,
              Color=color+'ff0000803f',Hidden=False,Transparent=False,
              **{'Anchor by':0,'Focusable with mouse':False,'Tile count X':n,'Tile count Y':m,
                 'Tile index X':cell[1],'Tile index Y':cell[2],'Mapping scale X':1.,'Mapping scale Y':1.})
        pic['events']={}

    if spec['version']==3:
        return add_selection_card(b,hud,spec,slot,pict,sheet)
    if spec['version']==2:
        return add_floating_card(b,hud,spec,slot,pict)
    tools=surface(b,hud,prefix+'_TOOLS',0,25,(1280,720),True)
    card=surface(b,hud,prefix+'_CARD',0,28,(1280,720),True)


    def button(root,i,x,y,w,h,points,static=False):
        btn=b.clone(b.selector,'BACK_BUTTON',root,'FF_ROW_'+str(i))
        b.set(btn,Position=(x,y,0,2 if i==0 else 6),Size=(w,h),Dock=0,Transparent=static,
              **{'Bi-state':True,'Anchor by':0,'Focusable with mouse':not static,
                 'Focusable with gamepad':False,'Clickable with gamepad':False})
        b.runtime_visibility(btn)
        btn['events']={}
        if static:
            btn['sounds']=[]
        elif root is card and i:
            style_button(b,btn)
        label=b.label(btn,'BACK_BUTTON/TEXT','TEXT',' ',(w/2,h/2),(w,h))
        b.set(label,Dock=0,**{'Font size':points,'Wrap text':True,'Vertical alignment':2})
        for item in b.owned[label['offset']]:
            color='ffda90' if item['name']=='HIGHLIGHTED' or i==1 else 'e6edf2'
            item['properties']['Color']['value']=color+'ff0000803f'
        return btn

    tool=button(tools,0,21+slot*32,57,28,28,12)
    b.set(tool,Transparent=True)
    pict(tool,'RING',('hud',13,6),14,14,26,'e6edf2')
    pict(tool,'ICON',spec['icon'],14,14,19,'ffffff')

    shade=button(card,0,640,360,2800,1600,12)
    b.set(shade,Texture=r'UI\White_Box_01.dds',Transparent=False,Color='101823550000803f')
    title=button(card,1,201,96,378,40,18,True)
    button(card,2,416,96,38,28,18)
    bottom=button(card,3,226,144+32*len(spec['rows']),428,34,13,True)
    for parent,x,w in ((title,214,428),(bottom,214,428)):
        tile(b,parent,'BASE',x,18,w,38,'0e1b28fa',-2)
        tile(b,parent,'LINE',x,1,w-12,1,'96b2c5bd',-1)
    for row,cell in enumerate(spec['rows']):
        i=4+4*row
        y=132+32*row
        name=button(card,i,151,y,222,32,14,True)
        tile(b,name,'BASE',186,16,428,32,'12202df2' if row%2 else '101d29f2',-2)
        pict(name,'ICON',cell,-11,16,21,'ffc95d' if cell[0]=='resources' else '91dfff')
        for j in range(3):
            button(card,i+j+1,289+j*58,y,54,26,14)


def add_floating_card(b,hud,spec,slot,pict):


    prefix=spec['prefix']
    tools=surface(b,hud,prefix+'_TOOLS',0,25,(216,62),True)
    card=surface(b,hud,prefix+'_CARD',0,28,(398,528),True)

    def button(root,i,x,y,w,h,points,skin=None,static=False,tint='edf3f4',label_x=None,label_w=None):
        btn=b.clone(b.selector,'BACK_BUTTON',root,'FF_ROW_'+str(i))
        b.set(btn,Position=(x,y,0,1 if static and skin else 6),Size=(w,h),Dock=0,
              Transparent=not skin,Scale=(1.,1.,1.),Color='ffffffff0000803f',
              **{'Bi-state':True,'Anchor by':0,'Focusable with mouse':not static,
                 'Focusable with gamepad':False,'Clickable with gamepad':False,
                 'Mapping scale X':1.,'Mapping scale Y':1.})
        if skin:
            b.set(btn,Texture='UI\\FrostUI\\_card\\'+skin+'.dds')
        b.runtime_visibility(btn)
        btn['events']={}
        if static:
            btn['sounds']=[]
        elif skin:
            for preset in b.owned[btn['offset']][1:]:
                color={'HIGHLIGHTED':'ffda88','PRESSED':'81ccff'}.get(preset['name'],'ffffff')
                preset['properties']['Color']['value']=color+'ff0000803f'
                if 'Color' not in preset['active_properties']:
                    preset['active_properties'].append('Color')
        label=b.label(btn,'BACK_BUTTON/TEXT','TEXT',' ',(label_x or w/2,h/2,0,9),(label_w or w,h))
        align=0 if label_x else 2
        b.set(label,Dock=0,Font='robotoslab-regular.ttf',Color=tint+'ff0000803f',
              **{'Font size':points,'Upper case':i==1,'Bottom color':tint+'ff0000803f',
                 'Wrap text':True,'Line breaking':False,'Horizontal alignment':align,
                 'Vertical alignment':2,'Shadow position':(1,1)})
        for item in b.owned[label['offset']][1:]:
            color='ffdc94' if not static and item['name']=='HIGHLIGHTED' else tint
            for prop in ('Color','Bottom color'):
                if prop not in item['properties']: continue
                item['properties'][prop]['value']=color+'ff0000803f'
                if prop not in item['active_properties']:
                    item['active_properties'].append(prop)
        return btn

    for root in (tools,card):
        tool=button(root,0,21+slot*32,46,26,26,10)
        pict(tool,'DISC',('hud',13,7),13,13,32,'090e14')
        pict(tool,'RING',('hud',13,6),13,13,32,'b8c2c7')
        pict(tool,'ICON',spec['icon'],13,13,17,'88deff' if root is card else 'eef3f6')
    button(card,1,203,84,388,42,13,'crown',True,'fff0cd',label_w=212)
    button(card,2,372,84,24,22,15,'key')
    button(card,3,203,120+28*len(spec['rows']),388,30,11,'foot',True,'cedbe2')
    for row,cell in enumerate(spec['rows']):
        i=4+4*row
        y=119+28*row
        material=cell[0]=='resources'
        name=button(card,i,203,y,388,28,11 if material else 12,'rail',True,'f3f5f4' if material else '99e1ff',110,154)
        pict(name,'ICON',cell,19,14,19,'ffc95d' if material else '91dfff')
        for j in range(3):
            button(card,i+j+1,269+j*48,y,44,22,12,'key',False,'dde4e7' if not j else '98e4ff')

    for row in range(len(spec['rows'])):
        button(card,4+4*len(spec['rows'])+row,219,119+28*row,54,24,12,None,True,'fff1d2')




def selection_sources(repo,b,row,header):
    import ui
    sources=((0xb30fcbf7,200424,'7f68fef983d099301a4d3f9cd16eb1413584967da06f67d94e15e69ac4b1246f'),
             (0xb3c346e9,3432240,'8db09c9972e8134336f51fd6e77ea5df56908d79a020edb7a4238259c714dac8'))
    index=(repo/'templates.idx').read_bytes()
    require(index[:3]==header and len(index)==11+row.size*int.from_bytes(index[3:11],'little'),
            'INVALID_SHEET_INDEX')
    result=[]
    with (repo/'templates.dat').open('rb') as data:
        for ident,size,digest in sources:
            match,=[r for r in row.iter_unpack(index[11:]) if r[0]==ident]
            _,length,total,offset,flag=match
            require(total==size and 0<length<=300000 and flag==1,'INVALID_SHEET_SOURCE')
            data.seek(offset)
            raw=zlib.decompressobj(31).decompress(data.read(length),size+1)
            require(len(raw)==size and hashlib.sha256(raw).hexdigest()==digest,'UNSUPPORTED_CITY_SHEET')
            tree=ui.parse(raw)
            require(ui.serialize(tree)==raw,'SHEET_ROUNDTRIP')


            nodes=list(ui.walk(tree['screen']))
            for node in nodes:
                b.presets[id(nodes),node['offset']].extend(node.pop('presets'))
                node.pop('children')
            result.append(nodes)
    return result


def add_settings_button(b,spec,slot):


    path='FRAME/HUD/TOP_LEFT_static/TOP_LEFT_BUTTONS'
    parent,=[x for x in b.target['recipes'] if x['path']==path]
    gear,=[x for x in b.base['recipes'] if x['path']==path+'/INGAME_MENU_BUTTON']
    require(gear['class_name']=='UIButtonRecipe','CITY_SETTINGS_BUTTON')
    props=gear['properties']
    x,y,z,layer=props['Position']['value']
    step=round(props['Size']['value'][1]*props['Scale']['value'][1])+4
    first=len(b.target['recipes'])
    tool=b.clone(b.base,gear,parent,spec['prefix']+'_SETTINGS',deep=True)
    b.set(tool,Position=(x+32*slot,y+step,z,layer),**{'Bi-state':True,
          'Displayed shortcut':0,'Focusable with gamepad':False,'Clickable with gamepad':False})
    b.runtime_visibility(tool)


    tool['events']={k:v for k,v in tool['events'].items()
                    if k in ('OnEnable','OnHighlight','OnPress','OnUnPress')}
    children=b.target['recipes'][first+1:]
    icon,=[n for n in children if n['parent_offset']==tool['offset'] and n['name']=='icon']
    label,=[n for n in children if n['name']=='menu_tag_text']
    b.set(label,Text=spec['title'],Localized=False,**{'Font size':10})
    atlas,col,row=spec['icon']
    texture,n,m=ATLASES[atlas]
    b.set(icon,Texture=texture,Size=(22,22),**{'Tile count X':n,'Tile count Y':m,
          'Tile index X':col,'Tile index Y':row})


def add_selection_card(b,hud,spec,slot,pict,sheet):
    frame,parts=sheet
    add_settings_button(b,spec,slot)
    require(frame[3]['name']=='Background' and parts[1017]['name']=='interior_picture_sfx_clip'
            and parts[1027]['name']=='ENTITY_TEXT_NAME' and parts[1089]['name']=='graphic'
            and parts[3309]['name']=='BUTTON_SELECT_ALL' and parts[3319]['name']=='TEXT','CITY_SHEET_LAYOUT')
    prefix=spec['prefix']
    tools=surface(b,hud,prefix+'_TOOLS',0,25,(216,62),True)
    card=surface(b,hud,prefix+'_CARD',0,28,(460,644),True)
    count=len(spec['rows'])
    split=spec['split']

    def place(table,index,parent,key,x,y,w,h,z,anchor=1):
        obj=b.clone(table,table[index],parent,key)
        b.set(obj,Position=(x,y,0,z),Size=(w,h),Dock=0,Scale=(1.,1.,1.),Anchor=(0,0),
              Hidden=False,Tooltip=None,Disabled=0,**{'Anchor by':anchor,'Anchor left':False,
              'Anchor top':False,'Anchor right':False,'Anchor bottom':False,'Focusable with mouse':False,
              'Focusable with gamepad':False,'Clickable with gamepad':False,'Displayed shortcut':0})
        obj['events']={}
        return obj

    def button(root,i,x,y,w,h,active=False):
        btn=place(parts,3309,root,'FF_ROW_'+str(i),x,y,w,h,7 if active else 2,0)
        b.set(btn,Transparent=True,Color='ffffffff0000803f',
              **{'Bi-state':True,'Focusable with mouse':active})
        if not active:
            btn['sounds']=[]
        b.runtime_visibility(btn)
        return btn

    def label(btn,x,y,w,h,points,tint='ffffff',left=False,title=None):

        text=place(parts,1027 if title else 3319,btn,'HEADING' if title else 'TEXT',x,y,w,h,1,0)
        b.set(text,Text=title or ' ',Localized=False,Transparent=False,Color=tint+'ff0000803f',
              **{'Font size':points,'Horizontal alignment':0 if left else 2,'Vertical alignment':2,
                 'Character spacing':1. if title else 0.,'Bottom color':tint+'ff0000803f',
                 'Wrap text':True,'Line breaking':False,'Upper case':bool(title),'Adjust width':False,
                 'Adjust height':False,'Shadow position':(1,1.5),'Shadow color':'000000ff0000803f'})

    def key(i,x,y,w,points):
        btn=button(card,i,x,y,w,24,True)


        for layer in range(3):
            for side,(at,width) in enumerate(((0,9),(9,w-18),(w-9,9))):
                inset=2 if layer==2 else 0
                piece=place(parts,3310+layer*3+side,btn,('BASE','EDGE','LIGHT')[layer]+str(side),
                            at,inset,width,24-2*inset,12-layer)
                if layer==2:
                    continue
                tones=({'ENABLED':'040910db','HIGHLIGHTED':'284451ff','PRESSED':'386070ff'},
                       {'ENABLED':'fffffff0','HIGHLIGHTED':'ffdb97ff','PRESSED':'a6edffff'})[layer]
                for item in b.owned[piece['offset']]:
                    item['properties']['Color']['value']=tones.get(item['name'],tones['ENABLED'])+'0000803f'
        label(btn,w/2,12,w-3,23,points)

    def panel(btn,section,top,height):


        for first,color in ((15,'0e1e2bfa'),(25,'ffffffa6')):
            for j in range(3):
                if first==25 and section==1 and j==1:
                    continue
                index=first+3*section+j-int(first==25 and (section==2 or (section==1 and j==2)))
                x,width=((0,63),(63,334),(397,63))[j]
                piece=place(frame,index,btn,('INK_' if first==15 else 'RIM_')+str(section)+str(j),
                            x,top,width,height,18 if first==15 else 17)
                b.set(piece,Color=color+'0000803f')

    for root in (tools,card):
        tool=button(root,0,21+slot*32,46,26,26,True)
        pict(tool,'DISC',('hud',13,7),13,13,32,'090e14')
        pict(tool,'RING',('hud',13,6),13,13,32,'b8c2c7')
        pict(tool,'ICON',spec['icon'],13,13,17,'88deff' if root is card else 'eef3f6')
        label(tool,13,13,20,20,10)

    head=button(card,1,230,135,460,142)
    panel(head,0,0,56)
    panel(head,1,56,86)
    mask=place(parts,1017,head,'INTERIOR_MASK',30,8,400,112,12)

    photo=place(parts,1018,mask,'INTERIOR_PICTURE',0,-43,400,192,9)
    b.set(photo,Texture=r'UI\BuildingInteriors\ResourceProcessing\Factory.dds',Color='ffffffff0000803f')
    place(parts,1025,head,'SHADE',30,8,400,70,7)
    label(head,230,28,296,32,20,title=spec['title'])
    for i in range(3):
        part=place(parts,1091+i,head,'RIBBON_'+str(i),21,89,418,56,5-i)
        b.set(part,Color=('050b12fb' if i==0 else 'ffffffad')+'0000803f')
    icon=place(parts,1018,head,'FACTORY',63,96,44,44,2)
    b.set(icon,Texture=r'UI\Tiles\buldings_dds.dds',Color='ffffffff0000803f',
          **{'Tile count X':16,'Tile count Y':8,'Tile index X':6,'Tile index Y':1})
    label(head,240,117,256,28,14)
    key(2,404,93,30,17)
    foot=button(card,3,230,227+26*(count+1),460,42)
    panel(foot,2,0,42)
    label(foot,230,16,372,26,11,'c9d9e3')

    def baseline(r):
        return 219+26*(r+int(r>=split))

    for r,cell in enumerate(spec['rows']):
        i=4+4*r
        y=baseline(r)
        name=button(card,i,230,y,460,26)
        panel(name,1,0,26)
        pict(name,'ICON',cell,44,13,20,'ffc96c' if r<split else '9fe4ff')
        label(name,132,13,146,26,11 if r<split else 12,left=True)
        for j in range(3):
            if r==split and j==0:
                band=button(card,i+1,230,y-26,460,26)
                panel(band,1,0,26)
                for k,idx in enumerate((1091,1092,1093)):
                    place(parts,idx,band,'DIVIDER_'+str(k),30,-2,400,30,6-k)
                label(band,230,13,240,24,11)
            else:
                key(i+j+1,296+51*j,y,48,12)
    for r in range(count):
        amount=button(card,4+4*count+r,238,baseline(r),64,26)
        label(amount,32,13,64,26,12,'ffe4ad' if r<split else 'b2eaff')
