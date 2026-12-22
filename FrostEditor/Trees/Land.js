'use strict';
// Una copia por variante modificada. La escena de ciudad activa no se sustituye al explorar.
let land,region,variant,site,landCamera,landLink,landDrag,landCity;
function landKey(){return [region.id,region.layoutSha,variant.bit].join(':')}
function sites(){return land.maps[landKey()]??region.points.filter(p=>p.mask&variant.bit)}
function loadLand(raw,city){
 land=raw?JSON.parse(raw):{schema:'Frostland/1',maps:{}};
 if(city!==landCity||!region){
  landCity=city;region=WORLDS.find(w=>w.city===city)||WORLDS[0];variant=region.variants[0];site=landCamera=null
 }
 landDrag=landLink=null;renderLand()
}
function saveSites(rows,id=site){
 const maps={...land.maps};
 if(rows)maps[landKey()]=rows;else delete maps[landKey()];
 const raw=Object.keys(maps).length?JSON.stringify({...land,maps}):'';
 if(new TextEncoder().encode(raw).length>1048576){drawLand();hint('Frostland supera 1 MiB. Restaura una variante para liberar espacio.',true);return}
 land.maps=maps;site=id;landLink=null;window.webkit.messageHandlers.land.postMessage(raw);renderLand()
}
function changeSite(patch){saveSites(sites().map(p=>p.id===site?{...p,...patch}:p))}
function siteName(p){
 return p.name||p.source.replace(/^.*RandomizationPoint_/,'Puesto ').replace(/^Town/,'Asentamiento ')
}
function pickSite(p){
 if(landLink&&site!==p.id){
  const from=sites().find(x=>x.id===site),targets=from.reveals;
  changeSite({reveals:targets.includes(p.source)?targets.filter(t=>t!==p.source):[...targets,p.source]});return
 }
 site=p.id;landLink=null;renderLand()
}
function renderLand(){
 document.body.dataset.mode='land';
 for(const x of [nav,tools,$('#actions'),head,body])x.replaceChildren();
 const rows=sites(),p=rows.find(x=>x.id===site)||rows.find(x=>x.start)||rows[0];site=p?.id;
 function reset(){landCamera=landLink=site=null;renderLand()}
 select(nav,WORLDS.map(w=>[w.id,w.name]),region.id,v=>{region=WORLDS.find(w=>w.id===v);variant=region.variants[0];reset()});
 select(nav,region.variants.map(v=>[v.bit,v.name]),variant.bit,v=>{variant=region.variants.find(x=>x.bit===+v);reset()});
 button(nav,'Mi mapa',()=>{region=WORLDS.find(w=>w.city===landCity);variant=region.variants[0];reset()});
 button($('#actions'),'Restaurar variante',()=>saveSites(null)).disabled=!land.maps[landKey()];
 button(tools,'+ Lugar',()=>{
  const id=uid(),[x,z]=landPoint(view.clientWidth/2+32,view.clientHeight/2);
  saveSites([...rows,{id,source:'FE_'+id,name:'Nuevo lugar',x,z,y:0,resources:1,people:1,bonus:1,road:false,start:false,reveals:[]}],id)
 },'gold');
 button(tools,landLink?'Cancelar enlace':'Conectar',()=>{landLink=!landLink;renderLand()},landLink?'active':'').disabled=!p;
 button(tools,'Localizar…',()=>openPicker(rows.map(x=>[x.id,siteName(x),x.source]),id=>{
  const q=rows.find(x=>x.id===id);landCamera.x=q.x;landCamera.z=q.z;pickSite(q)
 }));
 spacer(tools);button(tools,'−',()=>landZoom(.8));button(tools,'Ajustar',()=>{landCamera=null;drawLand()});button(tools,'+',()=>landZoom(1.25));
 el('div',head,region.name+'   ·   '+rows.length+' lugares','over');
 el('h1',head,p?siteName(p):'Variante vacía');
 if(p){
  const name=el('input',head,null,'full');name.maxLength=80;name.value=siteName(p);
  name.onchange=()=>changeSite({name:name.value.trim()});
  el('h3',body,'Exploración');
  check(body,'Visible al inicio',p.start,v=>changeSite({start:v}));
  check(body,'Conexión con la ciudad',p.road,v=>changeSite({road:v}));
  el('h3',body,'Al descubrir este lugar');
  if(!p.reveals.length)el('p',body,'Pulsa Conectar y elige qué lugar revelar.');
  for(const name of p.reveals){
   const t=rows.find(x=>x.source===name),bar=el('div',body,null,'row');
   button(bar,t?siteName(t):name,()=>pickSite(t)).disabled=!t;
   button(bar,'Quitar',()=>changeSite({reveals:p.reveals.filter(n=>n!==name)}),'tiny danger')
  }
  for(const [title,fields,min,max] of [['Multiplicadores',{resources:'Recursos',bonus:'Bonificación',people:'Supervivientes'},0,100],['Posición',{x:'X',z:'Z',y:'Altura'},-100000,100000]]){
   el('h3',body,title);
   for(const [k,n] of Object.entries(fields)){
    const a=el('input',line(body,n));a.type='number';a.min=min;a.max=max;a.step='any';a.value=p[k];
    a.onchange=()=>{if(a.value!==''&&a.checkValidity())changeSite({[k]:+a.value});else a.value=p[k]}
   }
  }
  button(body,'Eliminar lugar',()=>saveSites(rows.filter(x=>x.id!==site).map(x=>({...x,reveals:x.reveals.filter(n=>n!==p.source)})),null),'danger');
  el('p',block(body,'Origen'),region.id+' · '+region.layout+' · '+p.source+' · '+p.id,'code')
 }
 el('p',body,'Los puntos son emplazamientos de la variante. El juego sortea su contenido. El nombre es una etiqueta del proyecto. El ZIP de jugabilidad excluye este diseño.');
 document.documentElement.style.setProperty('--top',$('header').offsetHeight+'px');drawLand()
}
function landPoint(x,y){
 return [Math.round(landCamera.x+(x-view.clientWidth/2)/landCamera.s),Math.round(landCamera.z+(y-view.clientHeight/2)/landCamera.s)].map(v=>Math.max(-100000,Math.min(100000,v)))
}
function landZoom(f,x=view.clientWidth/2,y=view.clientHeight/2){
 const [a,b]=landPoint(x,y);landCamera.s=Math.max(.001,Math.min(.6,landCamera.s*f));
 const [c,d]=landPoint(x,y);landCamera.x+=a-c;landCamera.z+=b-d;drawLand()
}
function drawLand(){
 cleanStage();view.className='tundra';
 const rows=sites(),w=view.clientWidth,h=view.clientHeight,grid=region.grid;
 if(!landCamera){
  const values=k=>[region.center,...rows].map(p=>p[k]),bounds=k=>[Math.min(...values(k)),Math.max(...values(k))];
  const [a,b]=bounds('x'),[c,d]=bounds('z');
  landCamera={x:(a+b)/2,z:(c+d)/2,s:Math.max(.001,Math.min(w/(b-a+3000),h/(d-c+3000)))}
 }
 const {x,z,s}=landCamera,X=p=>w/2+(p.x-x)*s,Y=p=>h/2+(p.z-z)*s;
 const bg=place(el('img',map),X(grid),Y(grid));bg.src=grid.file;bg.draggable=false;
 bg.style.width=grid.width*s+'px';bg.style.height=grid.depth*s+'px';
 const ns='http://www.w3.org/2000/svg',svg=document.createElementNS(ns,'svg');map.append(svg);
 const keyed=new Map(rows.map(p=>[p.source,p]));
 function route(p,q){
  if(!q)return;
  const path=document.createElementNS(ns,'path');svg.append(path);
  const a=X(p),b=Y(p),c=X(q),d=Y(q),r=Math.atan2(d-b,c-a);
  path.setAttribute('d','M'+a+' '+b+'L'+c+' '+d);
  if(p.id===site||q.id===site){
   path.classList.add('lit');
   const arrow=document.createElementNS(ns,'path');svg.append(arrow);arrow.setAttribute('d','M-5 -3 L3 0 L-5 3Z');
   arrow.setAttribute('transform','translate('+[(a+c)/2,(b+d)/2].join(' ')+') rotate('+r*180/Math.PI+')');arrow.classList.add('arrow')
  }
 }
 for(const p of rows){
  for(const name of p.reveals)route(p,keyed.get(name));
  if(p.road)route(region.center,p)
 }
 place(el('div',map,'♜','capital'),X(region.center),Y(region.center)).title=region.name;
 for(const p of rows){
  const b=place(button(map,p.start?'◆':'',e=>{if(!e.detail)pickSite(p)},'site'+(p.id===site?' chosen':'')+(p.start?' known':'')),X(p),Y(p));
  b.title=siteName(p);b.dataset.site=p.id;b.setAttribute('aria-label',b.title);
  if(p.id===site)el('span',b,b.title)
 }
 hint(landLink?'Elige otro punto para añadir o quitar el enlace de descubrimiento.':'Arrastra un lugar o el terreno  ·  Rueda para acercar  ·  ◆ Visible al inicio  ·  Relieve aproximado',!!landLink)
}
view.addEventListener('wheel',e=>{
 if(kind!=='land')return;e.preventDefault();if(landDrag)return;const r=view.getBoundingClientRect();landZoom(Math.exp(-e.deltaY*.004),e.clientX-r.left,e.clientY-r.top)
},{passive:false});
view.addEventListener('pointerdown',e=>{
 if(kind!=='land'||landDrag||e.button)return;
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
  if(landLink)return;
  landDrag.pos={x:Math.round(p.x+dx/cam.s),z:Math.round(p.z+dy/cam.s)};
  b.style.translate=dx+'px '+dy+'px'
 }else{landCamera.x=cam.x-dx/cam.s;landCamera.z=cam.z-dy/cam.s;drawLand()}
});
view.addEventListener('pointerup',e=>{
 if(!landDrag||landDrag.pointer!==e.pointerId)return;
 const {p,pos}=landDrag;landDrag=null;
 if(pos&&Math.max(Math.abs(pos.x),Math.abs(pos.z))<=100000){site=p.id;changeSite(pos)}
 else if(p)pickSite(p)
});
