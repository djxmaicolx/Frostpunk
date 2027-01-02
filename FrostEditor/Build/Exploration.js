'use strict';
const $=q=>document.querySelector(q),view=$('#view'),map=$('#map'),head=$('#head'),body=$('article'),tools=$('#tools');
const mode='land', terrain=new ExpeditionTerrain($('#ground'));
let WORLDS=[],matrices={},titles={},names={},en=false,land,region,variant,site,landCamera,landLink=false,landDrag=null,adding=false,tilt=0;
const t=(es,english)=>en?english:es;
const send=data=>window.webkit.messageHandlers.exploration.postMessage({city:region.city,...data});
function el(tag,parent,text,cls){
 const node=document.createElement(tag);if(cls)node.className=cls;if(text!=null)node.textContent=text;
 parent.append(node);return node
}
function button(parent,text,fn,cls){const b=el('button',parent,text,cls);b.onclick=fn;return b}
function place(b,x,y){b.style.left=x+'px';b.style.top=y+'px';return b}
function landKey(){return [region.id,region.layoutSha,variant.bit].join(':')}
function originalSites(){return region.points.filter(p=>p.mask&variant.bit)}
function sites(){return land.maps[landKey()]??originalSites()}
function info(p){return names[[region.id,variant.bit,p.id].join(':')]}
function number(p){return p.source.match(/RandomizationPoint_(\d+)$/)?.[1]}
function symbol(p){
 const no=number(p);
 if(no)return (p.source.startsWith('Var01_')?'V':'')+String(+no);
 return {OtherCity:'◆',Town1:'T1',Town2:'T2',SnowCliff:'▲',FreshSprings:'≈',Dreadnought:'⚓',CaveUnderHill:'∩'}[p.source]||'+'
}
function siteName(p){
 if(p.name)return p.name;
 const no=number(p);
 if(no)return t('Punto ','Site ')+(p.source.startsWith('Var01_')?'V':'')+no;
 const special={OtherCity:t('Otra ciudad','Other city'),Town1:t('Asentamiento 1','Settlement 1'),Town2:t('Asentamiento 2','Settlement 2'),
  SnowCliff:t('Acantilado nevado','Snow cliff'),FreshSprings:t('Manantiales','Fresh springs'),
  CaveUnderHill:t('Cueva bajo la colina','Cave under the hill'),Dreadnought:t('Acorazado','Dreadnought')};
 return special[p.source]||p.source
}
function candidates(p){
 const c=info(p);
 return c?[...new Set([...c.names,...c.before])]:[]
}
function configure(raw,matricesIn,titlesIn,english) {
 WORLDS=JSON.parse(raw);matrices=matricesIn;titles=titlesIn;en=english;
 if(WORLDS.length!==14||WORLDS.some(w=>!titles[w.city]||!matrices[w.city]))throw Error('Worlds');
 document.documentElement.lang=en?'en':'es';
 $('#local').textContent=t('Diseño local · Se guarda en el proyecto y en JSON. Queda fuera del ZIP.','Local design · Saved in the project and JSON. Excluded from the ZIP.');
 $('#variant').setAttribute('aria-label',t('Variante','Variant'));
 $('#variant').onchange=e=>{variant=region.variants.find(v=>v.bit===+e.target.value);resetView()};
 $('#reset').textContent=t('Restaurar variante','Restore variant');
 $('#reset').onclick=()=>{landCamera=null;saveSites(null,null)};
 $('#search').placeholder=t('Buscar por número, nombre o destino posible…','Search by number, name or possible destination…');
 $('#close').onclick=()=>$('#picker').close();
 $('#search').oninput=fillList;
 $('#close').setAttribute('aria-label',t('Cerrar','Close'))
}
function setNames(raw){
 names=JSON.parse(raw);
 if(region){
  const scroll=body.scrollTop;
  if(!['INPUT','SELECT'].includes(document.activeElement.tagName)&&!landDrag){inspect();body.scrollTop=scroll;drawLand()}
  if($('#picker').open)fillList()
 }
}
function loadLand(raw,city,bit,point,changed){
 land=raw?JSON.parse(raw):{schema:'Frostland/1',maps:{}};
 if(changed||!region){
  $('#picker').close();
  region=WORLDS.find(w=>w.city===city);
  variant=region.variants.find(v=>String(v.bit)===bit)||region.variants[0];
  site=point;landCamera=null;tilt=0;
  terrain.load(matrices[city],null);
  $('#loading').textContent=t('Leyendo relieve…','Loading terrain…');
  send({grid:region.grid.file.split('.')[0]})
 }
 landDrag=null;adding=landLink=false;renderLand()
}
function setRelief(city,raw){
 if(city!==region?.city)return;
 const samples=raw?new Float32Array(Uint8Array.from(atob(raw),c=>c.charCodeAt(0)).buffer):null;
 terrain.load(matrices[city],samples);
 $('#loading').textContent=samples&&terrain.gl?'':t('Relieve no disponible · Plano de puntos','Terrain unavailable · Location plan');
 if(!landDrag)drawLand();
 const toggle=$('#tilt');if(toggle)toggle.disabled=!samples||!terrain.gl
}
function saveSites(rows,id=site){
 const maps={...land.maps};
 if(rows)maps[landKey()]=rows;else delete maps[landKey()];
 const design=Object.keys(maps).length?JSON.stringify({...land,maps}):'';
 if(new TextEncoder().encode(design).length>2097152){
  renderLand();hint(t('Diseño superior a 2 MiB. Restaura una variante para liberar espacio.','Design exceeds 2 MiB. Reset a variant to free space.'),true);return
 }
 land.maps=maps;site=id;adding=landLink=false;
 send({design});renderLand()
}
function changeSite(patch){saveSites(sites().map(p=>p.id===site?{...p,...patch}:p))}
function pickSite(p){
 if(landLink&&site!==p.id){
  const targets=sites().find(x=>x.id===site).reveals;
  changeSite({reveals:targets.includes(p.source)?targets.filter(t=>t!==p.source):[...targets,p.source]});return
 }
 site=p.id;landLink=adding=false;renderLand()
}
function resetView(){site=landCamera=landDrag=null;adding=landLink=false;renderLand()}
function addSite(x,z){
 const id=crypto.randomUUID().replaceAll('-',''),n=sites().filter(p=>p.source.startsWith('FE_')).length+1;
 const y=Math.round(terrain.height(x,z)*100)/100;
 saveSites([...sites(),{id,source:'FE_'+id,name:t('Nuevo punto ','New site ')+n,x,z,y,resources:1,people:1,bonus:1,road:false,start:false,reveals:[]}],id)
}
function hint(text,notice=false){$('#hint').textContent=text;$('#hint').className=notice?'notice':''}
function variantLabel(v){
 const match=v.name.match(/^(Var|End)(\d+)(v2)?$/);
 if(match)return (match[1]==='End'?t('Resistencia','Endurance'):t('Apacible / Constructores','Serenity / Builders'))+' · '+match[2]+(match[3]?' v2':'');
 if(v.name==='StoryMode'||v.name==='Winterhome')return t('Historia','Story');
 return t('Variante ','Variant ')+v.name.replace(/^.*Random /,'')
}
function goTo(p){
 if(!landLink){landCamera.x=p.x;landCamera.z=p.z-(tilt?terrain.height(p.x,p.z)*Math.tan(tilt):0)}
 pickSite(p)
}
function fillList(){
 const norm=x=>x.toLowerCase().normalize('NFD').replace(/\p{M}/gu,'');
 const list=$('#results'),q=norm($('#search').value.trim());list.replaceChildren();
 for(const p of sites().slice().sort((a,b)=>siteName(a).localeCompare(siteName(b)))){
  const title=siteName(p),words=candidates(p).join(' · ');
  if(!norm([title,words,p.source,p.id].join(' ')).includes(q))continue;
  const b=button(list,(p.start?'◆ ':'')+title,()=>{$('#picker').close();goTo(p)});
  if(words)el('small',b,t('Posibles · ','Possible · ')+words)
 }
 if(!list.childElementCount)el('p',list,t('Sin coincidencias en esta variante.','No matches in this variant.'))
}
function check(title,value,action){
 const line=el('label',body),c=el('input',line);c.type='checkbox';c.checked=value;c.onchange=()=>action(c.checked);
 el('span',line,title)
}
function inspect(){
 const rows=sites(),p=rows.find(x=>x.id===site);
 head.replaceChildren();body.replaceChildren();
 el('div',head,t('Exploración','Exploration')+'  ·  '+variantLabel(variant),'over');
 el('h2',head,p?siteName(p):t('Variante vacía','Empty variant'));
 if(!p)return;
 const name=el('input',head);name.maxLength=80;name.value=siteName(p);name.setAttribute('aria-label',t('Nombre del punto','Site name'));
 name.onchange=()=>changeSite({name:name.value.trim()});
 const group=info(p), labels=candidates(p);
 const shared=rows.filter(q=>q!==p&&p.x===q.x&&p.z===q.z);
 if(shared.length)el('p',body,t('Misma posición que ','Same position as ')+shared.map(siteName).join(', ')+t('. Símbolos separados para poder elegirlos.','. Markers offset for selection.'),'amber');
 if(labels.length){
  el('h3',body,t('Destinos posibles','Possible destinations'));
  const box=el('div',body);
  el('p',box,labels.slice(0,3).join(' · '));
  if(labels.length>3){const more=el('details',box);el('summary',more,t('Ver más','Show more')+' ('+(labels.length-3)+')');el('p',more,labels.slice(3).join(' · '))}
  el('small',box,t('El juego sortea el contenido. Algunos nombres cambian tras la visita.','The game rolls the contents. Some names change after a visit.'))
 } else if(!p.source.startsWith('FE_')){
  el('p',body,t('El escenario define la posición. El destino se decide en la partida.','The scenario defines the position. The destination is assigned in play.'))
 }
 el('h3',body,t('Descubrimiento','Discovery'));
 check(t('Visible al inicio','Visible at start'),p.start,v=>changeSite({start:v}));
 check(t('Conexión con la ciudad','Connection to city'),p.road,v=>changeSite({road:v}));
 const incoming=rows.filter(q=>q.id!==p.id&&q.reveals.includes(p.source));
 el('h3',body,t('Revelado desde','Revealed from'));
 if(!incoming.length)el('p',body,p.start?t('Visible desde el inicio.','Visible at start.'):t('Sin enlace de entrada en esta variante.','No incoming link in this variant.'));
 for(const q of incoming)button(el('div',body,null,'row'),siteName(q),()=>goTo(q));
 el('h3',body,t('Al descubrirlo revela','Reveals on discovery'));
 if(!p.reveals.length)el('p',body,t('Pulsa Conectar y elige otro punto.','Press Connect and choose another site.'));
 for(const source of p.reveals){
  const q=rows.find(x=>x.source===source),bar=el('div',body,null,'row');
  if(q&&q!==p)button(bar,siteName(q),()=>goTo(q));
  else {
   const other=region.points.find(x=>x.source===source);
   const why=q===p?t('Autoenlace','Self link'):other?t('Otra variante','Other variant'):t('Sin destino','Missing target');
   el('small',bar,why+' · '+siteName(other||{source}),'amber').style.flex=1
  }
  button(bar,t('Quitar','Remove'),()=>changeSite({reveals:p.reveals.filter(n=>n!==source)}),'danger')
 }
 for(const [title,fields,min,max] of [[t('Posición','Position'),{x:'X',z:'Z',y:t('Altura','Height')},-100000,100000],
  [t('Multiplicadores','Multipliers'),{resources:t('Recursos','Resources'),bonus:t('Bonificación','Bonus'),people:t('Supervivientes','Survivors')},0,100]]){
  el('h3',body,title);
  for(const [k,n] of Object.entries(fields)){
   const a=el('input',el('label',body,n));a.type='number';a.min=min;a.max=max;a.step='any';a.value=p[k];
   a.onchange=()=>{if(a.value!==''&&a.checkValidity()){if(k==='x'||k==='z')landCamera=null;changeSite({[k]:+a.value})}else a.value=p[k]}
  }
 }
 const origin=el('details',body);el('summary',origin,t('Origen y etiquetas','Source and tags'));
 el('p',origin,[region.id,region.layout,p.source,p.id,...group?.tags||[]].join(' · '),'code');
 button(body,t('Eliminar punto','Delete site'),()=>saveSites(rows.filter(x=>x.id!==site).map(x=>({...x,reveals:x.reveals.filter(n=>n!==p.source)})),null),'danger')
}
function renderLand(){
 const rows=sites(),p=rows.find(x=>x.id===site)||rows.find(x=>x.start)||rows[0];site=p?.id;
 const selector=$('#variant');selector.replaceChildren();
 for(const v of region.variants)selector.add(new Option(variantLabel(v)+(land.maps[[region.id,region.layoutSha,v.bit].join(':')]?' •':''),String(v.bit)));
 selector.value=String(variant.bit);selector.disabled=region.variants.length===1;
 $('h1').textContent=titles[region.city];
 const active=new Set(rows.map(x=>x.source));
 const links=rows.reduce((n,x)=>n+x.reveals.filter(r=>active.has(r)&&r!==x.source).length,0);
 $('#counts').textContent=rows.length+t(' puntos  ·  ',' sites  ·  ')+rows.filter(x=>x.start).length+t(rows.filter(x=>x.start).length===1?' inicial  ·  ':' iniciales  ·  ',' initial  ·  ')+links+t(' enlaces',' links');
 $('#reset').disabled=!land.maps[landKey()];
 tools.replaceChildren();
 button(tools,adding?t('Cancelar','Cancel'):t('+ Punto','+ Site'),()=>{adding=!adding;landLink=false;renderLand()},adding?'active':'gold').id='add';
 button(tools,landLink?t('Cancelar','Cancel'):t('Conectar','Connect'),()=>{landLink=!landLink;adding=false;renderLand()},landLink?'active':'').disabled=!p;
 button(tools,t('Localizar…','Find…'),()=>{$('#search').value='';fillList();$('#picker').showModal();$('#search').focus()}).id='locate';
 el('span',tools,null,'space');
 const rotate=button(tools,tilt?t('Cenital','Top-down'):t('Relieve 3D','3D terrain'),()=>{const whole=landCamera?.whole;tilt=tilt?0:.69;landCamera=null;drawLand(whole);renderLand()});
 rotate.id='tilt';rotate.disabled=!terrain.samples||!terrain.gl;
 button(tools,t('Mapa entero','Whole map'),()=>{landCamera=null;drawLand(true)}).id='extent';
 button(tools,'−',()=>landZoom(.8));button(tools,t('Ajustar puntos','Fit sites'),()=>{landCamera=null;drawLand()});button(tools,'+',()=>landZoom(1.25));
 inspect();drawLand();
 send({region:region.id,bit:String(variant.bit),site:site||''})
}

function project(p,c=landCamera){
 const h=tilt?terrain.height(p.x,p.z):0;
 return [view.clientWidth/2+(p.x-c.x)*c.s,view.clientHeight/2+((p.z-c.z)*Math.cos(tilt)-h*Math.sin(tilt))*c.s]
}
function groundPoint(x,y,c=landCamera){
 const X=c.x+(x-view.clientWidth/2)/c.s,flat=c.z+(y-view.clientHeight/2)/c.s/Math.cos(tilt);
 let z=flat;
 if(tilt&&terrain.samples){
  // Intersección con el terreno más cercano al observador en la vista inclinada.
  const tan=Math.tan(tilt),diff=a=>a-flat-terrain.height(X,a)*tan;
  let upper=flat+5200;
  for(let lower=upper-45;lower>=flat-1800;lower-=45){
   if(diff(lower)<=0){
    for(let n=0;n<12;n++){const m=(upper+lower)/2;if(diff(m)>0)upper=m;else lower=m}
    z=(upper+lower)/2;break
   }
   upper=lower
  }
 }
 return [X,z]
}
const clamp=v=>Math.max(-100000,Math.min(100000,Math.round(v*100)/100));
function landPoint(x,y){return groundPoint(x,y).map(clamp)}
function landZoom(f,x=view.clientWidth/2,y=view.clientHeight/2){
 landCamera.manual=true;landCamera.whole=false;
 const [a,b]=groundPoint(x,y);
 landCamera.s=Math.max(.0005,Math.min(.6,landCamera.s*f));
 const [cx,cy]=project({x:a,z:b});landCamera.x+=(cx-x)/landCamera.s;landCamera.z+=(cy-y)/landCamera.s/Math.cos(tilt);
 drawLand()
}
function drawLand(whole=false){
 if(!region)return;
 const rows=sites(),w=view.clientWidth,h=view.clientHeight;
 if(!w||!h)return;
 if(!landCamera){
  const extent=[region.center,...rows];
  if(whole){
   const [x,z,u,v,r,t]=matrices[region.city];
   extent.push({x,z},{x:x+u,z:z+v},{x:x+r,z:z+t},{x:x+u+r,z:z+v+t})
  }
  const values=k=>extent.map(p=>p[k]),bounds=k=>[Math.min(...values(k)),Math.max(...values(k))];
  const [a,b]=bounds('x'),[c,d]=bounds('z');
  landCamera={x:(a+b)/2,z:(c+d)/2,whole,s:Math.max(.0005,Math.min((w-(whole?32:105))/(b-a+800),(h-(whole?48:125))/((d-c)*Math.cos(tilt)+(tilt?3000:600)),.4))}
 }
 terrain.draw(landCamera,w,h,tilt);
 view.className=adding?'placing':landLink?'linking':'';
 map.replaceChildren();
 const ns='http://www.w3.org/2000/svg',svg=document.createElementNS(ns,'svg');map.append(svg);
 const keyed=new Map(rows.map(p=>[p.source,p])),centers=new Map(),used=[];
 const compact=landCamera.whole || (landCamera.manual&&landCamera.s<.008);
 map.classList.toggle('compact',compact);
 function path(d,cls){
  const node=document.createElementNS(ns,'path');svg.append(node);node.setAttribute('d',d);node.setAttribute('class',cls)
 }
 // Los símbolos se separan si ocupan el mismo píxel, sin mover su anclaje real.
 function locate(p){
  const [x,y]=project(p);
  let u=x,v=y;
  const width=compact?10:26;
  for(let k=0;k<200&&used.some(q=>Math.hypot(u-q[0],v-q[1])<width);k++){
   const radius=(width+1)*(1+Math.floor(k/10)),a=(k%10)*Math.PI/5;
   u=x+radius*Math.cos(a);v=y+radius*Math.sin(a);
   if(x>=0&&x<w&&y>=0&&y<h&&(u<15||u>w-15||v<14||v>h-33)){u=x;v=y}
  }
  if(x!==u||y!==v)path('M'+x+' '+y+'L'+u+' '+v,'leader');
  centers.set(p,[u,v]);used.push([u,v])
 }
 locate(region.center);rows.forEach(locate);
 function route(p,q,road=false){
  if(!q||q===p)return;
  const [a,b]=centers.get(p),[c,d]=centers.get(q),r=Math.atan2(d-b,c-a);
  const lit=p.id===site||q.id===site;
  path('M'+a+' '+b+'L'+c+' '+d,(road?'road ':'')+(lit?'lit':''));
  if(lit&&!road){
   path('M-6 -4 L5 0 L-6 4Z','arrow');
   svg.lastChild.setAttribute('transform','translate('+[(a+c)/2,(b+d)/2].join(' ')+') rotate('+r*180/Math.PI+')')
  }
 }
 for(const p of rows){
  for(const name of p.reveals)route(p,keyed.get(name));
  if(p.road)route(region.center,p,true)
 }
 place(el('div',map,'♜','capital'),...centers.get(region.center)).title=titles[region.city];
 for(const p of rows){
  const [x,y]=centers.get(p);
  const b=place(button(map,symbol(p),e=>{if(!e.detail)pickSite(p)},'site'+(p.id===site?' chosen':'')+(p.start?' known':'')+(p.source.startsWith('FE_')?' custom':'')),x,y);
  const possible=candidates(p).slice(0,4);
  b.title=siteName(p)+(possible.length?'\n'+t('Posibles · ','Possible · ')+possible.join(' · '):'');
  b.dataset.site=p.id;b.setAttribute('aria-label',siteName(p));b.setAttribute('aria-pressed',String(p.id===site));
 }
 // Solo situamos rótulos donde no ocultan un símbolo, ni siquiera en la ventana pequeña.
 const occupied=used.map(([x,y])=>[x-17,y-17,x+17,y+17]);
 const visibleLabels=[rows.find(p=>p.id===site),...rows.filter(p=>!compact&&p.id!==site&&(p.name||p.start||!number(p)))].filter(Boolean);
 for(const p of visibleLabels){
  const [x,y]=centers.get(p),chosen=p.id===site;
  if(x<0||x>w||y<0||y>h)continue;
  const label=el('span',map,siteName(p),'caption'+(chosen?' selected':''));
  const rw=label.offsetWidth/2+3,rh=label.offsetHeight/2+2;
  let placed=false;
  for(const [u,v] of [[x,y+rh+18],[x,y-rh-18],[x+rw+18,y],[x-rw-18,y]]){
   if(u-rw<2||u+rw>w-2||v-rh<2||v+rh>h-38)continue;
   if(occupied.some(([a,b,c,d])=>u+rw>a&&u-rw<c&&v+rh>b&&v-rh<d))continue;
   occupied.push([u-rw,v-rh,u+rw,v+rh]);place(label,u,v);placed=true;break
  }
  if(!placed)label.remove()
 }
 const legend=$('#legend');legend.replaceChildren();
 el('b',legend,t('♜ Ciudad','♜ City'));el('i',legend,t('● Inicial','● Initial'));el('span',legend,t('○ Por descubrir','○ Undiscovered'));
 el('span',legend,t('┄ Revela','┄ Reveals'));el('i',legend,t('━ Conexión','━ City link'));
 hint(adding?t('Pulsa en el terreno para colocar el nuevo punto. Esc para cancelar.','Click the terrain to place a site. Esc to cancel.'):landLink?t('Elige el punto que se revelará. Si ya está conectado, se quitará el enlace.','Choose the site to reveal. Selecting an existing link removes it.'):t('Arrastra un punto para moverlo o el terreno para desplazarte. Usa la rueda para acercar.','Drag a site to move it or the ground to pan. Scroll to zoom.'),adding||landLink)
}
function cancelMove(){
 landDrag=null;adding=landLink=false;
 if(region)renderLand()
}
view.addEventListener('wheel',e=>{
 e.preventDefault();if(landDrag||!landCamera)return;
 const r=view.getBoundingClientRect();landZoom(Math.exp(-e.deltaY*.004),e.clientX-r.left,e.clientY-r.top)
},{passive:false});
view.addEventListener('pointerdown',e=>{
 if(!landCamera||landDrag||e.button)return;
 const b=e.target.closest('.site');
 landDrag={pointer:e.pointerId,b,x:e.clientX,y:e.clientY,cam:{...landCamera},p:sites().find(p=>p.id===b?.dataset.site)};
 view.setPointerCapture(e.pointerId)
});
view.addEventListener('pointermove',e=>{
 if(!landDrag||landDrag.pointer!==e.pointerId)return;
 const {b,x,y,cam,p}=landDrag,dx=e.clientX-x,dy=e.clientY-y;
 if(Math.hypot(dx,dy)<3&&!landDrag.moved)return;
 landDrag.moved=true;
 if(b){
  if(landLink||adding)return;
  const [px,py]=project(p,cam),[x1,z1]=groundPoint(px+dx,py+dy,cam);
  landDrag.pos={x:clamp(x1),z:clamp(z1)};b.style.translate=dx+'px '+dy+'px'
 }else{landCamera.manual=true;landCamera.x=cam.x-dx/cam.s;landCamera.z=cam.z-dy/cam.s/Math.cos(tilt);drawLand()}
});
view.addEventListener('pointerup',e=>{
 if(!landDrag||landDrag.pointer!==e.pointerId)return;
 const {p,pos,moved}=landDrag;landDrag=null;
 if(pos){site=p.id;changeSite(pos)}
 else if(!moved&&adding){
  const r=view.getBoundingClientRect();addSite(...landPoint(e.clientX-r.left,e.clientY-r.top))
 }else if(!moved&&p)pickSite(p)
});
for(const event of ['pointercancel','lostpointercapture'])view.addEventListener(event,e=>{if(landDrag?.pointer===e.pointerId)cancelMove()});
document.addEventListener('keydown',e=>{if(e.key==='Escape'&&!$('#picker').open)cancelMove()});
new ResizeObserver(()=>{if(region&&!landDrag){const whole=landCamera?.whole;if(!landCamera?.manual)landCamera=null;drawLand(whole)}}).observe(view);
