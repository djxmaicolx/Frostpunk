"""Compila las capas de los botones estáticos con sus estados, en coordenadas del padre."""
import json,struct

def layers(nodes,uid,states):
    result=[]
    def visit(key,x,y,sx,sy):
        node=nodes[key]
        attrs=node['attributes'].copy()
        if attrs['Disabled']:return
        for state in states:
            for preset in node['presets']:
                if preset['name']==state:
                    attrs.update({k:preset['properties'][k] for k in preset['active_properties']})
        if attrs['Hidden']:return
        if node['kind'] not in ('Button','Element','Picture') or any(attrs['Rotation'][:3]) or attrs['Dock']:
            raise ValueError('Transformación sin perfil '+key)
        if key!=uid and node['kind']=='Button':raise ValueError('Botón anidado '+key)
        w,h=attrs['Size'][:2]
        ax,ay=attrs['Anchor'][:2] if attrs['Anchor by'] else [w/2,h/2]
        px,py=attrs['Position'][:2]
        dx,dy=attrs['Scale'][:2]
        x+=(px-ax*dx)*sx
        y+=(py-ay*dy)*sy
        sx*=dx
        sy*=dy
        if key==uid:
            if min(sx,sy)<=0 or any(attrs['Selection frame'][:2]):raise ValueError('Área interactiva '+key)
            rect.extend([x,y,w*sx,h*sy])
            x=y=0
        if attrs.get('Texture'):
            name=attrs['Texture'].replace(chr(92),'/').split('/')[-1].lower().removesuffix('.dds')
            tile=[attrs['Tile '+k] for k in ('index X','index Y','count X','count Y')]
            r,g,b,a,gain=struct.unpack('<4Bf',bytes.fromhex(attrs['Color']))
            result.append(dict(node=key,texture=name,tile=tile,blur=attrs['Replace color with blur'],
                               color=[r*gain/255,g*gain/255,b*gain/255,a/255],rect=[x,y,w*sx,h*sy]))
        for child in node['children']:visit(child,x,y,sx,sy)
    rect=[]
    visit(uid,0,0,1,1)
    return rect,result

def compile_buttons(nodes,routes,folder):
    controls={}
    for route in routes.values():
        for button in route['buttons']:
            if not any(r['method'] in ('OnCancelButtonClicked','OnHoldButtonToggled','OnDeconstructButtonClicked','OnInfinityProductionQueueClicked','OnConfirmButtonClicked') for r in button['receivers']):continue
            uid=button['node']
            if uid in controls:continue
            states={}
            for status in ('UNSELECTED','SELECTED'):
                for event in ('ENABLED','HIGHLIGHTED','PRESSED','DISABLED'):
                    active=['ENABLED',status]
                    if event!='ENABLED':active.append(event)
                    rect,items=layers(nodes,uid,active)
                    assert rect and items
                    states[status+'_'+event]=items
            controls[uid]=dict(rect=rect,states=states)
    (folder/'ButtonLayers.json').write_text(json.dumps(controls,separators=(',',':'),allow_nan=False))

if __name__=='__main__':
    from pathlib import Path
    import sys
    out=Path(sys.argv[1])
    folder=out/'PanelArt'
    compile_buttons(json.loads((folder/'Tree.json').read_bytes())['nodes'],json.loads((out/'NativeRoutes.json').read_bytes()),folder)
