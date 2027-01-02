'use strict';
const $=id=>document.getElementById(id),{sin,cos,sqrt,PI,min,max,hypot}=Math;
const {sceneData,plane,sample,matrix,colors,decode}=campaignModel(atlas);
const canvas=$('render'),layer=$('overlay'),ctx=layer.getContext('2d');
const press=(id,on)=>$(id).setAttribute('aria-pressed',String(on));
const palette={'Mineral de hierro':'#ff9630','Madera subterránea':'#ffd93d','Veta de carbón':'#8181ee','Decoración':'#92969c','Carbón':'#ebf2f6','Madera':'#ffb769','Acero':'#8addfb','Árboles':'#54d4ab','Núcleos de vapor':'#cf8ef9','Restos':'#ff8199'};
const visible=k=>!$('isolate').checked||!['rock','forest','pine'].includes(k);
$('isolate').onchange=()=>{if(scene){gpu.draw(cam,true,elapsed,$('hour').value);redraw()}};
$('top').onclick=()=>{if(cam){free();stopZoom();cam[2]=.99999;cam[0]=0;redraw()}};
$('focus').onclick=()=>{
  const item=state?.points.find(p=>p.id===state.selected||p.source===state.selected);
  if(!item)return;
  free();stopZoom();
  // Encuadrar el volumen transformado. El pivote de una pieza puede quedar fuera de su geometría.
  const lo=[Infinity,Infinity,Infinity],hi=[-Infinity,-Infinity,-Infinity];
  for(const [key,,m,,id] of scene.nodes){
    if(id!==item.id)continue;
    const v=scene.meshes.get(key)?.v;
    if(!v)continue;
    for(let i=0;i<v.length;i+=3)for(let k=0;k<3;k++){
      const n=v[i]*m[k]+v[i+1]*m[3+k]+v[i+2]*m[6+k]+m[9+k];
      lo[k]=min(lo[k],n);hi[k]=max(hi[k],n);
    }
  }
  let [x,z]=local(position(item)),y=altitude(x,z),scale=18;
  if(Number.isFinite(lo[0])){
    [x,y,z]=lo.map((a,i)=>(a+hi[i])/2);
    scale=max(1.35,min(42,canvas.height*.64/max(1,hypot(...lo.map((a,i)=>hi[i]-a)))));
  }
  cam[5]=x;cam[6]=z;cam[1]=scale;
  cam[7]=canvas.height/2+scale*sqrt(1-cam[2]*cam[2])*y/max(.2,1-scale*cam[2]*y/cam[4]);
  redraw();
};
const warn=t=>$('note').textContent=t;
let map,scene,cam,state,gpu,drag,frame,hits=[],pins=false,mix=false,index=0,objects,zoomWidth=1512;
let animated=!matchMedia('(prefers-reduced-motion: reduce)').matches,network=false;
let elapsed=0,previous=0,wakeup=0,hot=false;
$('heat').onclick=()=>{
  hot=!hot;press('heat',hot);
  gpu.atmosphere(scene,hot);redraw();
};
press('motion',animated);press('network',network);
$('network').onclick=()=>{network=!network;press('network',network);redraw()};
$('streets').onclick=()=>{
  if(!state)return;
  cancel();compare(false);
  window.webkit.messageHandlers.marker.postMessage({scene:map.id,revision:state.revision,streetTool:!state.streetTool});
};
$('motion').onclick=()=>{animated=!animated;press('motion',animated);previous=0;redraw()};
$('hour').onchange=redraw;
document.addEventListener('visibilitychange',()=>{
  clearTimeout(wakeup);previous=0;
  if(!document.hidden)redraw();
});
const clock=t=>Math.floor(t/60)+':'+String(t%60).padStart(2,'0');
function unpackLocal(text){
  const bytes=Uint8Array.from(atob(text),c=>c.charCodeAt(0)),a=new Float32Array(bytes.buffer);
  const n=a.length/8,v=new Float32Array(3*n),uv=new Float32Array(2*n),normals=new Int8Array(3*n),f=new Uint32Array(n);
  for(let i=0;i<n;i++){
    f[i]=i;
    for(let j=0;j<3;j++){v[3*i+j]=a[i*8+j];normals[3*i+j]=Math.round(127*min(1,max(-1,a[i*8+3+j])))}
    uv[2*i]=a[i*8+6];uv[2*i+1]=a[i*8+7];
  }
  return {v,uv,normals,f};
}
function place(o){
  const [x,z]=local(o.pos),y=altitude(x,z)+o.height;
  const a=o.turn*PI/180,c=cos(a)*o.scale,s=sin(a)*o.scale;
  objects.set(o.id,[o.kind,o.name,[x,y,z]]);
  for(const [key,base] of o.parts){
    if(!scene.meshes.has(key))scene.meshes.set(key,decode(key));
    const m=[];
    for(let i=0;i<12;i+=3)m.push(c*base[i]-s*base[i+2],base[i+1]*o.scale,s*base[i]+c*base[i+2]);
    if(o.align){
      const dx=altitude(x-.5,z)-altitude(x+.5,z),dz=altitude(x,z-.5)-altitude(x,z+.5);
      const n=hypot(dx,1,dz),u=dx/n,v=1/n,w=dz/n;
      for(let i=0;i<12;i+=3){
        const a=m[i],b=m[i+1],d=m[i+2],k=u*a+w*d;
        m[i]=a+u*(b-k/(1+v));m[i+1]=v*b-k;m[i+2]=d+w*(b-k/(1+v));
      }
    }
    m[9]+=x;m[10]+=y;m[11]+=z;
    scene.nodes.push([key,o.kind,m,o.name,o.id]);
  }
}
// Las matrices de Scene están en coordenadas mundiales. El visor usa el centro de la ciudad.
function buildMap(next){
  const base=next.base,known=atlas.maps.find(m=>m.id===next.scene&&m.sha===next.sha);
  Object.assign(atlas.meshes,base.models);
  Object.assign(atlas.textures,base.images);
  const cam=base.camera.slice(),ox=cam[5],oz=cam[6],groups=new Map();
  cam[5]=cam[6]=0;
  const keep=known&&!base.blank;
  // El atlas conserva las luces y el pivote de la entidad. La escena completa
  // puede añadir varias lámparas o accesorios con el mismo GUID de raíz.
  const excluded=new Set(base.excluded),modules=new Set(Object.values(atlas.street).flat());
  const objects=keep?known.objects.filter(o=>!excluded.has(o[4])).map(o=>{
    const copy=o.slice();copy[3]=o[3].slice();return copy;
  }):[];
  const loaded=new Map(objects.map(o=>[o[4],o]));
  for(const [id,key,m,group] of base.nodes){
    // La red editable se tesela una sola vez, a partir de sus tramos reales.
    if(modules.has(key))continue;
    const t=[...m.slice(0,3),...m.slice(4,7),...m.slice(8,11),m[12]-ox,m[13],m[14]-oz];
    const root=loaded.get(id);
    if(root){
      // Las matrices del atlas están redondeadas. Compartir malla no implica
      // compartir instancia: se compara también la transformación completa.
      const duplicate=root[3].some(([k,p])=>k===key&&p.every((v,i)=>Math.abs(v-t[i])<.0005));
      if(!duplicate)root[3].push([key,t]);
      continue;
    }
    const kind=group==='cliffs'?'rock':group==='forest'?'forest':'city';
    if(!groups.has(id))groups.set(id,[kind,id,t.slice(9),[],id,[]]);
    groups.get(id)[3].push([key,t]);
  }
  objects.push(...groups.values());
  const source=known||atlas.maps[0];
  const result={id:next.scene,sha:next.sha,title:next.title,origin:[ox,0,oz],
    views:[{cam}],rings:next.rings.map(r=>r.map(([x,z])=>[x-ox,0,z-oz])),
    streets:{nodes:[],links:[],center:[0,0],radius:12},water:known?.water,
    lights:base.lights.map(l=>({...l,p:[l.p[0]-ox,l.p[1],l.p[2]-oz]})),
    lighting:{presets:base.presets,initial:base.initial},chapters:[[0]],seconds:0,
    ...(keep?known:{}),objects,baseTextures:new Set(Object.keys(base.images)),blank:base.blank,original:keep?known.land:null,color:source.land.color};
  for(const id of ['first','second','compare'])$(id).hidden=!keep;
  return result;
}
// Misma topología que street_graph de FrostMaps. Un cruce necesita un nodo
// compartido para que el atlas elija la pieza de unión en vez de dos rectas.
function streetGraph(net){
  if(!net)return {center:[0,0],radius:map.streets.radius,nodes:[],links:[]};
  if(!net.changed&&map.streets.links.length)return map.streets;
  const center=local(net.center),nodes=[],links=[],rings=new Map(),arcs=[];
  const radius=r=>net.base+r*net.step;
  function vertex(r,a){
    if(!rings.has(r))rings.set(r,[]);
    const ring=rings.get(r),near=ring.find(p=>Math.abs((p.angle-a+540)%360-180)<.0001);
    if(near)return near.id;
    const theta=a*PI/180,id=nodes.length;
    nodes.push([center[0]+radius(r)*cos(theta),center[1]+radius(r)*sin(theta)]);
    ring.push({angle:a,id});
    return id;
  }
  for(const [inner,outer,start,span] of net.lines){
    let first=vertex(inner,start);
    if(span){
      arcs.push({r:inner,start,span,first,last:vertex(inner,(start+span)%360)});
    }else{
      for(let r=inner+1;r<=outer;r++){
        const last=vertex(r,start);
        links.push([first,last,0]);first=last;
      }
    }
  }
  for(const {r,start,span,first,last} of arcs){
    const cuts=rings.get(r).map(({angle,id})=>({delta:(angle-start+360)%360,id}))
      .filter(p=>p.delta>.0001&&p.delta<span-.0001).sort((a,b)=>a.delta-b.delta);
    let prev=first;
    for(const {id} of cuts){links.push([prev,id,radius(r)]);prev=id}
    links.push([prev,last,radius(r)]);
  }
  return {center,radius:net.base,nodes,links};
}
// Las plantillas nombran las parcelas y las mallas por separado. Asignar solo
// piezas visuales de la misma raíz según su centro geométrico en la posición
// original. Conservar todas las piezas y al menos una en cada extremo del par.
function splitDeposits(items,pairs){
  if(!pairs?.length)return items;
  const groups=new Map(),centers=new Map();
  for(const p of pairs){
    if(!groups.has(p.source))groups.set(p.source,[]);
    groups.get(p.source).push(p);
  }
  function center(key){
    if(centers.has(key))return centers.get(key);
    const {v}=decode(key),c=[0,0,0];
    for(let i=0;i<v.length;i++)c[i%3]+=v[i];
    for(let j=0;j<3;j++)c[j]/=v.length/3;
    centers.set(key,c);return c;
  }
  return items.flatMap(o=>{
    const [kind,name,origin,parts,id,effects]=o,sites=groups.get(id);
    if(sites?.length!==2||parts.length<2)return [o];
    const [a,b]=sites.map(p=>local(p.pos));
    const ranked=parts.map(([key,m],i)=>{
      const [x,y,z]=center(key);
      const u=m[9]+m[0]*x+m[3]*y+m[6]*z,w=m[11]+m[2]*x+m[5]*y+m[8]*z;
      return {i,delta:hypot(u-a[0],w-a[1])-hypot(u-b[0],w-b[1])};
    }).sort((l,r)=>l.delta-r.delta);
    const cut=max(1,min(parts.length-1,ranked.filter(t=>t.delta<0).length));
    const left=new Set(ranked.slice(0,cut).map(t=>t.i));
    return sites.map((site,n)=>[kind,name,origin,parts.filter((_,i)=>left.has(i)===(n===0)),site.id,n?[]:effects]);
  });
}
function receive(next){
  next.hidden??=[];next.locked??=[];next.added??=[];next.zones??=[];
  next.points.push(...next.added.map(o=>({id:o.id,pos:o.pos,kind:o.name,added:true,symbol:!o.parts.length})));
  const change=!!next.base;
  if((drag||streetStart)&&state?.revision!==next.revision)cancel();
  if(change){
    map=buildMap(next);
    map.objects=splitDeposits(map.objects,next.pairs);
  }
  if(map?.id!==next.scene)throw Error('Escena incompatible');
  if(next.land){
    const l=next.land;
    map.land=map.original&&!l.changed?map.original:{...l,x:l.x-map.origin[0],z:l.z-map.origin[2],color:map.color};
  }
  map.sun=next.sun;map.fog=next.fog;
  if(!gpu)gpu=renderer(canvas);
  if(change||next.land||['albedos','hidden','moves','added','roadNet'].some(k=>JSON.stringify(next[k])!==JSON.stringify(state[k]))){
    objects=new Map(map.objects.map(o=>[o[4],o]));
    // Los pozos sin malla (WallDrillSlot) también tienen identidad y altura.
    for(const p of next.points)if(p.source){
      const [x,z]=local(p.pos);
      const item=objects.get(p.id);
      objects.set(p.id,['deposit',p.kind,[x,p.height,z],item?.[3]||[],p.id,[]]);
    }
    const hidden=new Set(next.hidden);
    scene=sceneData({...map,streets:streetGraph(next.roadNet),
      objects:map.objects.filter(o=>!hidden.has(o[4]))},!map.blank,!!next.roadNet,next.moves);
    if(map.land.paint)scene.paint=Uint8Array.from(atob(map.land.paint),c=>c.charCodeAt(0));
    // Al retirar una instancia no se debe perder el material usado por el terreno.
    for(const key of Object.keys(state?.png||{}))if(!map.baseTextures.has(key))delete atlas.textures[key];
    for(const [key,png] of Object.entries(next.png||{}))atlas.textures[key]=png;
    for(const [id,bytes] of Object.entries(next.meshes||{})){
      const mesh=unpackLocal(bytes),key=next.albedos[id];
      if(key)mesh.parts=[[0,mesh.f.length,key]];
      scene.meshes.set(id,mesh);
    }
    Object.assign(atlas.meshes,next.models||{});
    next.added.forEach(place);
    if(change)hot=['06a7bdeb','f3b88360'].includes(map.id);
    $('heat').hidden=!scene.generator.size;press('heat',hot);
    gpu.load(scene,hot);
    drag=null;
  }
  if(change){
    navigate(0,0);
    elapsed=previous=0;
    const {presets,initial}=map.lighting;
    $('hour').replaceChildren(...Object.keys(presets).sort().map(h=>new Option(h+':00'+(initial===h?' · Inicio':''),h)));
    $('hour').value=initial;
    $('first').textContent='Vídeo '+clock(map.chapters[0][0]);
    $('second').textContent='Vídeo '+clock(map.seconds);
    pins=!!next.selected;reference(0);compare(false);
  }
  if(next.selected&&next.selected!==state?.selected)pins=true;
  if((change||next.filter!==state?.filter)&&next.filter!=='Todos'){pins=true;compare(false)}
  if(next.drawing&&!state?.drawing){pins=false;network=false;press('network',false);compare(false)}
  $('pins').disabled=$('compare').disabled=!!next.drawing;
  $('network').disabled=!scene.paths.length;
  if(next.streetTool!==state?.streetTool){
    press('streets',!!next.streetTool);
    $('streets').textContent=next.streetTool?'Terminar trazado':'Dibujar calles';
  }
  if(next.trial!==undefined){
    if(hot!==next.trialHeat){hot=next.trialHeat;gpu.atmosphere(scene,hot)}
    if(map.lighting.presets[next.trialHour])$('hour').value=next.trialHour;
  }
  $('focus').disabled=!next.selected;
  $('heat').disabled=$('hour').disabled=next.trial!==undefined;
  press('heat',hot);
  delete next.land;delete next.base;
  state=next;
  press('pins',pins);redraw();
  return map.id;
}
function fit(){
  if(!cam)return;
  if(drag)cancel();
  // Conservar todo el alto y ampliar el campo lateral en ventanas anchas.
  const h=index?949:982,scale=min(innerWidth/1512,innerHeight/h);
  if(!scale)return;
  zoomWidth=mix?1512:min(3200,2*Math.round(innerWidth/scale/2));
  $('stage').style.width=zoomWidth*scale+'px';$('stage').style.height=h*scale+'px';
  if(canvas.width!==zoomWidth||canvas.height!==h){
    canvas.width=zoomWidth;canvas.height=h;layer.width=zoomWidth*2;layer.height=h*2;
  }
  redraw();
}
window.onresize=fit;
function reference(i){
  if(!map)return;
  stopZoom();index=i;cam=map.views[i].cam.slice();
  const picture=[map.photo,map.frame,map.detail][i];
  if(picture)$('photo').src=picture;
  else { $('photo').removeAttribute('src'); if(mix)compare(false) }
  $('compare').title=picture?'Comparar con la referencia':'Elige una carpeta en FrostEditor → Referencias…';
  ['home','first','second'].forEach((id,j)=>press(id,i===j));
  fit();redraw();
}
function compare(on){
  if(!map)return;
  navigate(0,0);
  if(on&&![map.photo,map.frame,map.detail][index]){warn('Elige una carpeta en FrostEditor → Referencias…');return}
  warn('');mix=on;press('compare',on);
  $('opacity').hidden=$('photo').hidden=!on;
  canvas.style.opacity=on?$('opacity').value/100:1;
  if(on)reference(index);
  fit();redraw();
}
function free(){
  if(mix)compare(false);
  for(const id of ['home','first','second'])press(id,false);
}
function overview(){
  if(!map)return;
  free();stopZoom();cam=map.views[0].cam.slice();
  const coords=map.rings.flat(),x=coords.map(p=>p[0]),z=coords.map(p=>p[2]);
  if(!coords.length){redraw();return}
  cam[2]=.93;cam[5]=(min(...x)+max(...x))/2;cam[6]=(min(...z)+max(...z))/2;
  cam[1]=5;cam[7]=canvas.height/2;
  while(cam[1]>1.35&&coords.some(p=>{const q=project(p);return !q||q[0]<65||q[0]>1447||q[1]<98||q[1]>900}))cam[1]*=.95;
  redraw();
}
function redraw(){if(!frame)frame=requestAnimationFrame(draw)}
function local([x,z]){return [x-map.origin[0],z-map.origin[2]]}
function position(p){return state.moves[p.id]?.after||p.pos}
function altitude(x,z){return sample(map.land,scene.meshes.get('land'),x,z)}
function marker(p){
  const [x,z]=local(position(p)),y=max(objects.get(p.id)?.[2][1]??0,altitude(x,z))+1;
  const q=project([x,y,z]);if(!q)return;
  const [a,b]=q,selected=p.id===state.selected||p.source===state.selected;
  if(absent(a,b))return;
  hits.push({p,a,b,y});
  ctx.beginPath();ctx.arc(a,b,selected?14:p.source?12:9,0,2*PI);
  ctx.fillStyle=palette[p.kind]||'#7af6cf';ctx.fill();
  if(p.symbol){
    ctx.font='600 19px -apple-system';ctx.textAlign='center';ctx.fillStyle='white';ctx.fillText(p.kind,a,b-21);
  }
  ctx.strokeStyle='#061521';ctx.lineWidth=3.5;ctx.stroke();
  if(p.shared){
    ctx.save();ctx.textAlign='center';ctx.textBaseline='middle';
    ctx.fillStyle='#061521';ctx.font='800 16px -apple-system';ctx.fillText(String(p.number),a,b+1);ctx.restore();
  }
  if(selected||state.moves[p.id]){
    ctx.beginPath();ctx.arc(a,b,selected?20:14,0,2*PI);ctx.strokeStyle=selected?'white':'#ffba63';ctx.stroke();
  }
}
function absent(x,y){return Math.abs(x-756)>zoomWidth/2||y<0||y>canvas.height}
// Proyectar una vez por cámara o cambio de proyecto, incluso con la animación activa.
let polarLayer=null,polarKey='',polarState=null;
function polarOverlay(grid){
  const key=[...cam,zoomWidth,layer.width,layer.height].join(',');
  if(polarState!==grid||polarKey!==key){
    polarState=grid;polarKey=key;
    polarLayer??=document.createElement('canvas');
    polarLayer.width=layer.width;polarLayer.height=layer.height;
    const g=polarLayer.getContext('2d');
    g.setTransform(ctx.getTransform());
    const [cx,cz]=local(grid.center);
    function at(r,a){
      const x=cx+r*cos(a),z=cz+r*sin(a);
      return project([x,altitude(x,z)+.45,z]);
    }
    function line(points,close){
      let last=false,complete=true;
      for(const q of points){
        if(q)last?g.lineTo(...q):g.moveTo(...q);
        else complete=false;
        last=!!q;
      }
      if(close&&complete)g.closePath();
      return complete;
    }
    function polygon(points){
      return line(points.map(p=>{
        const [x,z]=local(p);
        return project([x,altitude(x,z)+.45,z]);
      }),true);
    }
    function surface(points,fill,edge){
      g.beginPath();const complete=polygon(points);
      if(complete){g.fillStyle=fill;g.fill()}
      g.strokeStyle=edge;g.lineWidth=2;g.stroke();
    }
    g.save();
    g.beginPath();if(polygon(grid.zones[0]))g.clip();
    for(const z of grid.zones.slice(1)){
      g.beginPath();g.rect(-zoomWidth,-2000,zoomWidth*3,5000);
      if(polygon(z))g.clip('evenodd');
    }
    g.beginPath();
    for(let i=0;i<grid.steps;i++){
      const radius=grid.firstRadius+i*grid.step;
      line(Array.from({length:121},(_,j)=>at(radius,j*PI/60)),false);
    }
    g.lineWidth=1.35;g.strokeStyle='#a1eaff72';g.stroke();
    g.beginPath();
    for(const [inner,outer,start,span,n] of grid.bands){
      for(let j=0;j<=n;j++){
        const a=(start+span*j/n)*PI/180;
        const u=at(inner,a),v=at(outer,a);
        if(u&&v){g.moveTo(...u);g.lineTo(...v)}
      }
    }
    g.lineWidth=1;g.strokeStyle='#a1eaff52';g.stroke();
    g.restore();
    surface(grid.hole,'#bd352f50','#ff7a66ee');
    for(const area of grid.taken)surface(area,'#ea872458','#ffb96cb0');
    for(const area of grid.newLots)surface(area,'#5beeac45','#79f6cf');
    for(const path of grid.roads){
      g.beginPath();
      line(path.map(p=>{const [x,z]=local(p);return project([x,altitude(x,z)+.5,z])}),false);
      g.strokeStyle='#ffcb74cc';
      g.lineWidth=state.drawing?max(3,2*zoomWidth/max(1,layer.clientWidth)):2.8;g.stroke();
    }
  }
  ctx.save();ctx.resetTransform();ctx.drawImage(polarLayer,0,0);ctx.restore();
}

let cursor,vertices=[];
function screen(pos){
  const [x,z]=local(pos);
  return project([x,altitude(x,z)+.35,z]);
}
function ring(pos,r){
  return Array.from({length:49},(_,i)=>[pos[0]+r*cos(i*PI/24),pos[1]+r*sin(i*PI/24)]);
}
function toolsOverlay(){
  vertices=[];
  ctx.save();
  if(pins)for(const [id,{before,after}] of Object.entries(state.moves)){
    if(state.points.some(p=>p.source===id))continue;
    const a=screen(before),b=screen(after);if(!a||!b)continue;
    ctx.beginPath();ctx.setLineDash([9,7]);ctx.moveTo(...a);ctx.lineTo(...b);
    ctx.strokeStyle='#ffcb87';ctx.lineWidth=3;ctx.stroke();ctx.setLineDash([]);
    ctx.beginPath();ctx.arc(...a,7,0,2*PI);ctx.stroke();
  }
  for(const {path,radius,tool} of state.masks||[]){
    ctx.beginPath();
    for(const [i,p] of path.entries()){
      const q=screen(p);if(!q)continue;
      if(!i){ctx.moveTo(...q);ctx.lineTo(q[0]+.01,q[1])}else ctx.lineTo(...q);
    }
    ctx.lineWidth=max(3,cam[1]*radius*2);ctx.lineJoin=ctx.lineCap='round';
    ctx.strokeStyle=tool==='Excluir'?'#ff634e70':tool==='Construible'?'#47e6bd70':'#ced8e550';ctx.stroke();
  }
  if(state.editZone!==undefined){
    const paths=state.zones.length?state.zones:state.rings;
    (paths[state.editZone]||[]).forEach((p,i)=>{
      const q=screen(drag?.vertex===i?drag.target:p);if(!q)return;
      vertices.push({i,q});
      ctx.beginPath();ctx.arc(...q,10,0,2*PI);ctx.fillStyle='#ffcb87';ctx.fill();
      ctx.strokeStyle='#061521';ctx.lineWidth=3;ctx.stroke();
    });
  }
  for(const p of state.parcels||[]){
    const q=screen(p);if(!q)continue;
    ctx.beginPath();ctx.arc(...q,9,0,2*PI);ctx.fillStyle='#80ffe4bc';ctx.fill();
    ctx.strokeStyle='#132434';ctx.lineWidth=2;ctx.stroke();
  }
  if(state.brush&&cursor){
    streetOverlay([ring(cursor,state.brush.radius)],'#ffe1a3');
    if(drag?.stroke)streetOverlay([drag.stroke],'#ffe1a3');
  }
  ctx.restore();
}
function draw(){
  frame=0;if(!state)return;
  const now=performance.now();
  clearTimeout(wakeup);
  if(animated&&!mix&&!document.hidden){
    if(previous)elapsed+=min(.1,(now-previous)/1000);
    previous=now;
    // Acotar la actividad en reposo. El teclado y el ratón solicitan sus propios cuadros.
    wakeup=setTimeout(redraw,40);
  }else previous=0;
  gpu.draw(cam,false,elapsed,$('hour').value);hits=[];
  ctx.setTransform(2,0,0,2,0,0);ctx.clearRect(0,0,zoomWidth,canvas.height);ctx.translate((zoomWidth-1512)/2,0);
  $('note').classList.toggle('editing',pins&&!mix);
  if(mix)return;
  if(state.snow||state.smoke){
    ctx.save();ctx.fillStyle='#edfbffcf';
    for(let i=0;i<600*state.snow;i++){
      const u=(i*437.31+sin(elapsed+i)*13)%zoomWidth+756-zoomWidth/2;
      const v=(i*71.37+elapsed*(state.rain?550+i%190:40+i%120))%canvas.height;
      if(state.rain){ctx.fillStyle='#cef1ff88';ctx.fillRect(u,v,1,14)}
      else {ctx.beginPath();ctx.arc(u,v,1+i%3*.55,0,PI*2);ctx.fill()}
    }
    const source=project([0,altitude(0,0)+10,0]);
    if(source&&state.smoke)for(let i=0;i<30;i++){
      const t=(elapsed*.19+i/30)%1;
      ctx.fillStyle='rgba(77,83,91,'+state.smoke*(1-t)*.27+')';
      ctx.beginPath();ctx.arc(source[0]+t*t*150,source[1]-t*200,8+38*t,0,PI*2);ctx.fill();
    }
    ctx.restore();
  }
  if(state.grid)polarOverlay(state.grid);
  toolsOverlay();
  if(state.grid&&state.streets?.length)streetOverlay(state.streets,'#6be8ffb8');
  if(network){
    const {highlight,pulse}=atlas.environment;
    ctx.beginPath();
    for(const path of scene.paths){
      let started=false;
      for(const [x,z] of path){
        const q=project([x,altitude(x,z)+.35,z]);
        if(q)started?ctx.lineTo(...q):ctx.moveTo(...q);
        started=!!q;
      }
    }
    ctx.lineJoin=ctx.lineCap='round';
    ctx.lineWidth=max(3,cam[1]*.92)+3;ctx.strokeStyle='#071b24a1';ctx.stroke();
    ctx.lineWidth-=3;ctx.strokeStyle='rgba('+highlight.join(',')+','+(.81+.1*sin(2*PI*elapsed/pulse))+')';ctx.stroke();
  }
  const draft=drag?.street?drag:streetStart;
  if(draft){
    const color=draft.preview?.issue?'#ff8b72':'#ffffff';
    const path=draft.preview?.path.length?draft.preview.path:
      draft.target?streetPreview(draft.street,draft.target):[draft.street];
    if(path.length>1)streetOverlay([path],color);
    ctx.save();
    for(const p of [path[0],path.at(-1)]){
      const q=screen(p);if(!q)continue;
      ctx.beginPath();ctx.arc(...q,10,0,2*PI);ctx.fillStyle=color;ctx.fill();
      ctx.lineWidth=3;ctx.strokeStyle='#09141b';ctx.stroke();
    }
    ctx.restore();
  }
  if(state.bounds)(state.zones.length?state.zones.map(r=>r.map(p=>{
    const [x,z]=local(p);return [x,altitude(x,z),z];
  })):map.rings).forEach((ring,i)=>{
    ctx.beginPath();let last=null;
    for(const [x,y,z] of [...ring,ring[0]]){
      const q=project([x,max(y,altitude(x,z))+.3,z]);
      if(q)last?ctx.lineTo(...q):ctx.moveTo(...q);last=q;
    }
    ctx.lineWidth=6;ctx.strokeStyle='#06152196';ctx.stroke();
    ctx.lineWidth=3;ctx.strokeStyle=i?'#ffa551':'#7dddff';ctx.stroke();
  });
  if(state.references){
    ctx.font='500 21px -apple-system, sans-serif';ctx.textAlign='center';
    for(const m of state.landmarks){
      const [x,z]=local(m.pos),q=project([x,altitude(x,z)+1,z]);if(!q||absent(...q))continue;
      const [u,v]=q,w=ctx.measureText(m.name).width+26;
      ctx.fillStyle='#061521c2';ctx.beginPath();ctx.roundRect(u-w/2,v+17,w,33,8);ctx.fill();
      ctx.fillStyle='#e6f4fa';ctx.fillText(m.name,u,v+40);
    }
  }
  const deposits=!state.drawing&&!state.brush&&state.trial===undefined&&state.editZone===undefined&&state.anchor===undefined;
  for(const p of state.points){
    if(p.id===state.selected)continue;
    if(p.symbol||(pins||deposits&&p.source)&&matchesFilter(p))marker(p);
  }
  const picked=state.points.find(p=>p.id===state.selected);if(picked&&(pins||picked.symbol||deposits&&picked.source))marker(picked);
  if(pins&&picked?.added&&!state.locked.includes(picked.id)){
    const o=state.added.find(o=>o.id===picked.id),h=hits.find(h=>h.p.id===picked.id);
    if(o.free&&h){
      ctx.save();ctx.textAlign='center';ctx.font='bold 22px -apple-system';
      for(const [kind,x,y,label,color] of [['turn',52,0,'↻','#fed18a'],['scale',0,52,'↔','#8cdffc'],['up',0,-52,'↑','#86f4bf']]){
        const a=h.a+x,b=h.b+y;ctx.strokeStyle=color;ctx.lineWidth=2;ctx.beginPath();ctx.moveTo(h.a,h.b);ctx.lineTo(a,b);ctx.stroke();
        ctx.beginPath();ctx.arc(a,b,17,0,PI*2);ctx.fillStyle='#122531';ctx.fill();ctx.stroke();ctx.fillStyle=color;ctx.fillText(label,a,b+7);
        hits.push({...h,a,b,gizmo:kind,object:o});
      }
      ctx.restore();
    }
  }
  if(drag?.hit&&drag.to){
    ctx.strokeStyle='#ffcb87';ctx.lineWidth=4;ctx.beginPath();ctx.moveTo(drag.hit.a,drag.hit.b);
    ctx.lineTo(...drag.to);ctx.stroke();
    ctx.beginPath();ctx.arc(...drag.to,14,0,2*PI);ctx.fillStyle=palette[drag.hit.p.kind]||'#7af6cf';ctx.fill();
    ctx.lineWidth=3;ctx.strokeStyle='white';ctx.stroke();ctx.beginPath();ctx.arc(...drag.to,13,0,2*PI);ctx.stroke();
  }
}
function point(e){
  const r=layer.getBoundingClientRect(),k=zoomWidth/r.width;
  return [(e.clientX-r.left)*k-(zoomWidth-1512)/2,(e.clientY-r.top)*k];
}
function nearest(x,y){
  let best=12*zoomWidth/layer.clientWidth,hit;
  for(const h of hits){const d=hypot(h.a-x,h.b-y);if(d<=best){best=d;hit=h}}
  return hit;
}
function matchesFilter(p){
  return state.filter==='Todos'||state.filter===p.kind||state.filter==='Cambios'&&state.moves[p.id];
}
// Una malla compartida identifica la raíz. Solo entonces se resuelve su parcela
// más próxima al clic, sin fusionar entidades que tengan otro GUID.
function meshPoint(x,y){
  const id=gpu.pick(cam,x+(zoomWidth-1512)/2,y);
  if(!id)return;
  let best=Infinity,hit;
  for(const p of state.points){
    if(p.id===id)return p;
    if(p.source!==id||!matchesFilter(p))continue;
    const q=screen(position(p));if(!q)continue;
    const d=hypot(q[0]-x,q[1]-y);
    if(d<best){best=d;hit=p}
  }
  return hit;
}
const previewID=p=>p.shared?p.id:(p.source||p.id);
function pick(x,y){
  if(mix)return;
  const marker=nearest(x,y);
  if(marker&&(pins||marker.p.source))return marker;
  if(!pins)return;
  const p=meshPoint(x,y);
  if(!p||!matchesFilter(p))return;
  const [u,v]=local(position(p));
  return {p,a:x,b:y,y:max(objects.get(p.id)?.[2][1]??0,altitude(u,v))+1};
}
function streetOverlay(paths,color){
  ctx.save();ctx.beginPath();
  for(const path of paths){
    let last=false;
    for(const p of path){
      const [x,z]=local(p),q=project([x,altitude(x,z)+.6,z]);
      if(q)last?ctx.lineTo(...q):ctx.moveTo(...q);
      last=!!q;
    }
  }
  ctx.lineJoin=ctx.lineCap='round';
  ctx.lineWidth=max(4,cam[1]*.72,2.4*zoomWidth/max(1,layer.clientWidth))+3;ctx.strokeStyle='#042130d0';ctx.stroke();
  ctx.lineWidth-=3;ctx.strokeStyle=color;ctx.stroke();ctx.restore();
}
function terrainPoint(a,b){
  let [x,z]=plane(cam,a,b,0);
  for(let i=0;i<6;i++)[x,z]=plane(cam,a,b,altitude(x,z));
  return [x+map.origin[0],z+map.origin[2]];
}
// Primer cuadro aproximado mientras Swift comprueba anclajes y colisiones.
function streetPreview(from,to){
  const {center:[x,z],base,step,arc}=state.drawing;
  const radius=([a,b])=>base+step*max(0,Math.round((hypot(a-x,b-z)-base)/step));
  const angle=([a,b])=>Math.atan2(b-z,a-x);
  const point=(r,t)=>[x+r*cos(t),z+r*sin(t)];
  const r=radius(from),s=radius(to),a=angle(from),b=angle(to);
  if(!arc)return [point(r,r>s?a:b),point(s,r>s?a:b)];
  const d=Math.atan2(sin(b-a),cos(b-a));
  return Array.from({length:61},(_,i)=>point(r,a+i*d/60));
}
let streetStart=null;
function previewStreet(draft){
  if(!draft.target||draft.request)return;
  draft.request=true;
  queueMicrotask(async()=>{
    const {street,target}=draft;
    if(!target||draft!==drag&&draft!==streetStart){draft.request=0;return}
    try{
      const result=await window.webkit.messageHandlers.streetPreview.postMessage({
        scene:map.id,revision:state.revision,street,target});
      if(result&&draft.target===target&&(draft===drag||draft===streetStart)){
        draft.preview=result;
        warn(result.issue||'');redraw();
      }
    }catch(error){
      console.warn('streetPreview',error);
    }finally{
      draft.request=0;
      if(target!==draft.target&&(draft===drag||draft===streetStart))previewStreet(draft);
    }
  });
}
function start(e){
  if(mix||!state)return;
  navigate(0,0);stopZoom();const [x,y]=point(e),pan=e.shiftKey;
  if(e.button===2){
    if(streetStart){cancel();return}
    drag={x,y,cam:cam.slice(),right:true};return;
  }
  if(state.drawing&&!pan){
    const street=terrainPoint(x,y);
    if(street.every(Number.isFinite)){
      drag={x,y,street:streetStart?.street||street,second:!!streetStart};
      streetStart=null;warn('');redraw();
    }
    layer.style.cursor='crosshair';return;
  }
  if(!pan){
    const target=terrainPoint(x,y);
    if(!target.every(Number.isFinite))return;
    if(state.trial!==undefined||state.anchor){
      drag={x,y,cam:cam.slice(),tap:true};return;
    }
    if(state.brush){cursor=target;drag={x,y,stroke:[target]};redraw();return}
    const v=vertices.find(({q})=>hypot(q[0]-x,q[1]-y)<16*zoomWidth/layer.clientWidth);
    if(v){drag={x,y,vertex:v.i,target};return}
  }
  drag={x,y,cam:cam.slice(),pan,hit:pan?null:pick(x,y)};
  if(drag.hit&&state.locked.includes(drag.hit.p.id))drag=null;
  layer.style.cursor=drag?'grabbing':'not-allowed';
}
function move(e){
  const [x,y]=point(e);
  if(!state)return;
  if((state.brush&&!drag)||drag?.stroke||drag?.vertex!==undefined){
    const p=terrainPoint(x,y);
    if(!p.every(Number.isFinite)||absent(x,y))return;
    layer.style.cursor='crosshair';cursor=p;
    if(drag?.stroke){
      const a=drag.stroke.at(-1);
      if(drag.stroke.length<2048&&hypot(a[0]-p[0],a[1]-p[1])>.15)drag.stroke.push(p);
    }else if(drag)drag.target=p;
    warn('X '+p[0].toFixed(1)+'   Z '+p[1].toFixed(1));redraw();return;
  }
  if(drag?.street||(!drag&&streetStart)){
    const draft=drag||streetStart;
    const target=terrainPoint(x,y);
    draft.target=target.every(Number.isFinite)&&!absent(x,y)?target:null;
    draft.preview=null;previewStreet(draft);
    redraw();return;
  }
  if(!drag&&state?.drawing){layer.style.cursor='crosshair';return}
  if(!drag){
    const hit=nearest(x,y);layer.style.cursor=mix?'default':hit?'pointer':'grab';
    warn(hit?hit.p.kind+' · X '+position(hit.p)[0].toFixed(1)+'   Z '+position(hit.p)[1].toFixed(1):'');
    return;
  }
  const dx=x-drag.x,dy=y-drag.y;
  if((drag.right||drag.tap)&&!drag.looking){
    if(hypot(dx,dy)*layer.clientWidth/zoomWidth<=3)return;
    drag.looking=true;
  }
  if(drag.hit?.gizmo){
    const {object:o,gizmo:g}=drag.hit;
    const turn=g==='turn'?(o.turn+dx*.5)%360:o.turn;
    const scale=g==='scale'?max(.05,min(20,o.scale*Math.exp(dx*.008))):o.scale;
    const height=g==='up'?max(-1000,min(1000,o.height-dy/cam[1])):o.height;
    drag.transform=[turn,scale,height];drag.to=[x,y];
    warn('Giro '+turn.toFixed(1)+'° · Escala '+scale.toFixed(2)+' · Altura '+height.toFixed(2));
  }else if(drag.hit){
    const h=drag.hit;drag.to=[h.a+dx,h.b+dy];
    const end=plane(cam,...drag.to,h.y),begin=plane(cam,h.a,h.b,h.y);
    drag.target=position(h.p).map((v,i)=>v+end[i]-begin[i]);
    if(!drag.target.every(v=>Number.isFinite(v)&&Math.abs(v)<=10000)||
       x<756-zoomWidth/2||x>756+zoomWidth/2||y<0||y>canvas.height){
      drag.target=null;drag.to=null;gpu.preview(previewID(h.p),0,0);warn('Suelta para cancelar');redraw();return;
    }
    gpu.preview(previewID(h.p),end[0]-begin[0],end[1]-begin[1]);
    warn(h.p.kind+' · X '+drag.target[0].toFixed(1)+'   Z '+drag.target[1].toFixed(1));
  }else{
    free();
    const [a,s,e,,,cx,cz]=drag.cam;
    if(drag.pan){
      const c=cos(a*PI/180),r=sin(a*PI/180);
      cam[5]=cx-(dx*c+dy*r/e)/s;cam[6]=cz-(dx*r-dy*c/e)/s;
    }else{
      cam[0]=a+dx*.23;cam[2]=min(.99999,max(.36,e+dy*.00085));
    }
  }
  redraw();
}
function finish(e){
  if(drag?.stroke||drag?.vertex!==undefined||drag?.tap&&!drag.looking){
    const [x,y]=point(e);
    if(absent(x,y)){cancel();return}
    const msg={scene:map.id,revision:state.revision,target:terrainPoint(x,y)};
    if(drag.stroke){move(e);msg.stroke=drag.stroke}
    else if(drag.vertex!==undefined)msg.vertex=drag.vertex;
    else if(state.trial!==undefined){
      msg.trial=state.trial;
      // Al construir, el destino resaltado tiene prioridad sobre la roca que lo cubre.
      let limit=11*zoomWidth/layer.clientWidth,parcel;
      for(const pos of state.parcels||[]){
        const q=screen(pos);if(!q)continue;
        const d=hypot(q[0]-x,q[1]-y);
        if(d<limit){parcel=pos;limit=d}
      }
      if(parcel)msg.target=parcel;
      else {
        const id=nearest(x,y)?.p.id??gpu.pick(cam,x+(zoomWidth-1512)/2,y);
        if(state.points.some(p=>p.id===id))msg.id=id;
      }
    }
    if(msg.target.every(Number.isFinite))window.webkit.messageHandlers.marker.postMessage(msg);
    cancel();return;
  }
  if(drag?.right&&!drag.looking&&!state.drawing){
    const {x,y}=drag;
    const id=nearest(x,y)?.p.id??meshPoint(x,y)?.id;
    if(id)window.webkit.messageHandlers.marker.postMessage({scene:map.id,revision:state.revision,id});
  }
  if(drag?.street){
    const [x,y]=point(e);
    if(!drag.second&&!absent(x,y)&&hypot(x-drag.x,y-drag.y)*layer.clientWidth/zoomWidth<=3){
      streetStart={street:drag.street};drag=null;
      warn('Elige el segundo punto · Esc cancela');redraw();return;
    }
    move(e);
    if(drag.target)window.webkit.messageHandlers.marker.postMessage({
      scene:map.id,revision:state.revision,street:drag.street,target:drag.target});
  }
  if(drag?.hit){
    const p=drag.hit.p,[x,y]=point(e);
    const msg={scene:map.id,revision:state.revision,id:p.id,from:position(p)};
    if(hypot(x-drag.x,y-drag.y)*layer.clientWidth/zoomWidth>3){move(e);if(drag.transform)msg.transform=drag.transform;else msg.target=drag.target}
    window.webkit.messageHandlers.marker.postMessage(msg);
  }
  cancel();
}
function cancel(){
  if(drag?.hit)gpu.preview(previewID(drag.hit.p),0,0);
  drag=streetStart=null;layer.style.cursor=state?.drawing?'crosshair':'grab';warn('');redraw()}
window.addEventListener('keydown',e=>{if(e.key==='Escape'&&(drag||streetStart))cancel()});
window.addEventListener('blur',cancel);
document.addEventListener('visibilitychange',()=>{if(document.hidden&&(drag||streetStart))cancel()});
layer.onpointerdown=e=>{if(!mix){layer.setPointerCapture(e.pointerId);start(e)}};
layer.onpointerleave=()=>{cursor=null;redraw()};layer.onpointermove=move;layer.onpointerup=finish;
layer.onlostpointercapture=()=>{if(drag)cancel()};
layer.onpointercancel=cancel;layer.oncontextmenu=e=>e.preventDefault();
layer.ondblclick=()=>{if(!mix&&!pins&&!state?.drawing&&!state?.brush&&state?.trial===undefined&&!state?.anchor)reference(0)};
function zoom(k){if(!cam||drag)return;free();zoomBy(k,42)}
layer.onwheel=e=>{e.preventDefault();zoom(Math.exp(-e.deltaY*.002))};
$('plus').onclick=()=>zoom(1.25);$('minus').onclick=()=>zoom(.8);
$('general').onclick=overview;
$('pins').onclick=()=>{cancel();pins=!pins;press('pins',pins);compare(false)};
$('compare').onclick=()=>compare(!mix);
$('opacity').oninput=()=>canvas.style.opacity=$('opacity').value/100;
['home','first','second'].forEach((id,i)=>$(id).onclick=()=>reference(i));

// El desplazamiento usa la base de la cámara sobre XZ, también durante el zoom.
let walking=0,axis=[0,0,0],lastStep=0;
function navigate(x,y,turn=0){
  axis=[x,y,turn];
  if((!x&&!y&&!turn)||!cam||mix||drag||document.hidden){
    cancelAnimationFrame(walking);walking=0;return;
  }
  if(!walking){free();lastStep=performance.now();walking=requestAnimationFrame(walk)}
}
function walk(now){
  const dt=min(.08,max(0,(now-lastStep)/1000));
  lastStep=now;
  const {stops,keyboard}=atlas.camera,d=cam[4]/cam[1];
  let i=1;
  while(i<stops.length-1&&stops[i][0]<d)i++;
  const t=min(1,max(0,(d-stops[i-1][0])/(stops[i][0]-stops[i-1][0])));
  const [speed,limit]=keyboard[i-1].map((v,j)=>v+(keyboard[i][j]-v)*t);
  const [x,y,turn]=axis;
  // La sensibilidad de Liquid no especifica unidades. En el editor 7,5 equivale a 90°/s.
  const delta=turn*atlas.camera.orbit*12*dt;
  const a=(cam[0]+delta/2)*PI/180;
  cam[0]=(cam[0]+delta+360)%360;
  const step=dt*speed*Number($('speed').value);
  cam[5]+=step*(x*cos(a)+y*sin(a));
  cam[6]+=step*(x*sin(a)-y*cos(a));
  const k=x||y?min(1,limit/max(.001,hypot(cam[5],cam[6]))):1;
  cam[5]*=k;cam[6]*=k;
  redraw();walking=requestAnimationFrame(walk);
}
window.addEventListener('blur',()=>navigate(0,0));
document.addEventListener('visibilitychange',()=>navigate(0,0));

// Arrastre desde el catálogo de SwiftUI. Reproyectar sobre la altura de la malla.
layer.addEventListener('dragover',e=>{
  if(!mix&&state&&Array.from(e.dataTransfer.types).includes('text/plain'))e.preventDefault();
});
layer.addEventListener('drop',e=>{
  e.preventDefault();
  if(mix||!state)return;
  const token=e.dataTransfer.getData('text/plain');
  if(!token.startsWith('frostasset:'))return;
  const [a,b]=point(e);
  const target=terrainPoint(a,b);
  if(!target.every(Number.isFinite))return;
  window.webkit.messageHandlers.marker.postMessage({scene:map.id,revision:state.revision,asset:token.slice(11),target});
});
