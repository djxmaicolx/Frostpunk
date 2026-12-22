'use strict';
// Cargar los originales una vez. Los proyectos solo conservan las propiedades que se apartan de la plantilla.
const $=q=>document.querySelector(q), zero='0'.repeat(32), clone=structuredClone;
const {catalog,labels,campaigns,dirs}=DATA;
const originals=new Map(), types=new Map();
for(const [k,rows] of Object.entries(catalog)) for(const r of rows){originals.set(r.id,r);types.set(r.id,k)}
const titles={modifier:'Modificador',effect:'Efecto predefinido',law:'Ley',tech:'Investigación',category:'Libro',tab:'Pestaña',event:'Evento',dilemma:'Dilema'};
const textKeys=new Set('label display description short texts positive negative popup subtitle text effect_text disabled result_text result_title type_text greeting error_text'.split(' '));
const names={duration:'Duración',priority:'Prioridad',shared:'Compartido',expire:'Efectos al terminar',stacks:'Acumulaciones',efficiency:'Eficiencia',active_temperature:'Temperatura en uso',temperature:'Temperatura',heat:'Calor',capacity:'Capacidad',upkeep:'Mantenimiento',speed:'Velocidad',costs:'Costes',construction_time:'Tiempo de construcción',stress_increase:'Aumento del estrés',stress_decrease:'Reducción del estrés',generator_radius:'Radio del generador',reference:'Efecto predefinido',unlock:'Desbloqueo',name:'Nombre interno',display:'Nombre visible',description:'Descripción',short:'Resumen',label:'Nombre visible',texts:'Textos',positive:'Ventajas',negative:'Desventajas',popup:'Aviso',hope:'Esperanza',frustration:'Descontento',enabled:'Activa',signable:'Se puede firmar',base_time:'Tiempo entre leyes',unit:'Unidad',value:'Valor',difficulty_affected:'Depende de la dificultad',dilemma:'Dilema',effects:'Efectos',conditions:'Condiciones',requirements:'Requisitos',needs:'Requisitos',show_requirements:'Visibilidad',generator_missing:'Sin generador',exclusion:'Exclusión',special:'Especial',grid:'Posición',cell:'Posición',category:'Libro',tab:'Pestaña',group:'Grupo',mode:'Unidad de tiempo',hours:'Duración',state:'Estado',cost:'Coste',tag:'Tipo de entrada',icon:'Icono',icon_tile:'Casilla de icono',picture:'Ilustración',ornament:'Ornamento',settings:'Escena y sonido',comments:'Comentarios',hope_reason:'Motivo de esperanza',entity_modifiers:'Modificadores de entidades',places:'Modificadores de lugares',global_ids:'Modificadores globales',other:'Otros modificadores',end_fields:'Campos finales',expressions:'Visibilidad de la pestaña',triggers:'Desencadenantes',probability:'Probabilidad',choices:'Respuestas',initial:'Efectos al abrir',ignored:'Efectos al ignorar',text:'Respuesta',effect_text:'Texto de efecto',subtitle:'Subtítulo',outcomes:'Resultados',countdown:'Tiempo para decidir',time_to_countdown:'Demora',max_occurrences:'Máximo de apariciones',default:'Predeterminada',modal:'Pausa el juego',policy:'Política',law:'Ley',event:'Evento',children:'Condiciones del grupo',operator:'Operador',op:'Operador',error_text:'Mensaje de error',modifier:'Modificador',entity:'Entidad',nameplate:'Título',id:'Referencia',hidden:'Oculta',weight:'Peso',choice:'Respuesta',show:'Mostrar si',infinite:'Sin límite de tiempo',ignorable:'Se puede ignorar',foreground:'Primer plano',background:'Fondo',template:'Plantilla',sequence:'Secuencia',x:'X',y:'Y'};
const materials={Wood:'Madera',Steel:'Acero',SteamCore:'Núcleo de vapor','70d293b013abfa917740e9288fac3f55':'Placas de acero','8a6c636316bf2186d44671d9f1ae484c':'Herramientas de vapor'};
const view=$('#view'),map=$('#map'),head=$('#head'),body=$('article'),tools=$('#tools'),nav=$('nav');
let changes=new Map(), kind='law',group=catalog.category[1].id,selected=null,link=null,world='city',query='',camera=null,drag=null,mode='',memo={},picker;
function el(tag,parent,text,cls){
 const node=document.createElement(tag);if(cls)node.className=cls;if(text!=null)node.textContent=text;
 if(parent)parent.append(node);return node
}
function button(parent,text,fn,cls){const b=el('button',parent,text,cls);b.onclick=fn;return b}
function spacer(parent){el('span',parent,null,'spacer')}
function hint(msg,notice=false){$('#hint').textContent=msg;$('#hint').className=notice?'notice':''}
function uid(){return crypto.randomUUID().replaceAll('-','')}
function base(id){return originals.get(changes.get(id)?.copy||id)}
function row(id){const r=base(id);return r?{...r,...changes.get(id)?.set,id}:null}
function type(id){return changes.get(id)?.type||types.get(id)}
function all(k){return [...catalog[k].map(x=>row(x.id)),...[...changes.values()].filter(c=>c.type===k&&c.copy).map(c=>row(c.id))]}
function display(v){return v?.$text??labels[v]??v??''}
function title(x){return x?(display(x.texts?.[0]??x.display??x.label)||x.name):'Sin asignar'}
function label(x){return names[x]??String(x).replace(/^Frostpunk/,'').replace(/([a-z])([A-Z])/g,'$1 $2').replaceAll('_',' ')}
function norm(x){return String(x).normalize('NFD').replace(/\p{M}/gu,'').toLowerCase()}
function dir(x){return dirs[changes.get(x.id)?.copy||x.id]||['',false]}
function isGraph(){return kind==='law'||kind==='tech'}
function parentType(){return kind==='law'?'category':'tab'}
function parentField(){return kind==='law'?'category':'tab'}
function coords(r){return r.grid?[r.grid.x,r.grid.y]:r.cell}
function requires(r){return r.requirements||r.needs||[]}
function edges(list){return list.flatMap(x=>x.children?edges(x.children):x.kind==='FrostpunkSociotechRequirement'?[x.law]:x.kind==='FrostpunkTechnologyRequirement'?[x.id]:[])}
function ref(id){return row(id)?title(row(id)):id}
function post(){
 const raw=changes.size?JSON.stringify({schema:'FrostTrees/1',changes:[...changes.values()]}):'';
 if(new TextEncoder().encode(raw).length>1048576){hint('El proyecto de árboles supera 1 MiB. Deshaz el último cambio.',true);return false}
 window.webkit.messageHandlers.trees.postMessage(raw);return true
}
function edit(id,fields,refresh=true,states){
 const c=clone(changes.get(id)||{id,type:type(id),set:{}});
 for(const [k,v] of Object.entries(fields)){
  if(JSON.stringify(v)===JSON.stringify(base(id)[k]))delete c.set[k];else c.set[k]=v
 }
 if(states)c.campaigns=states;
 const old=changes.get(id);
 if(!c.copy&&!Object.keys(c.set).length&&!Object.keys(c.campaigns||{}).length)changes.delete(id);else changes.set(id,c);
 if(!post()){if(old)changes.set(id,old);else changes.delete(id);return}
 if(refresh)render();else{document.getElementById('n'+id)?.classList.toggle('changed',changes.has(id));header()}
}
function treeLoad(section,raw,city,covers=[]){
 try{
 if(mode!==section){
  for(const d of document.querySelectorAll('dialog[open]'))d.close();
  drag=landDrag=null;document.body.classList.remove('wide');books=false;fitted=false;
  if(section==='menu'){page='main';pageIndex=0}
 }
 if(section==='land'||section==='menu'){
  if(mode&&mode!=='menu'&&mode!=='land')memo[mode]={kind,group,selected,camera,world,query};
  mode=kind=section;drag=link=camera=landDrag=null;
  if(section==='land'){loadLand(raw,city);return}
  projectArt=covers;loadMenu(raw);return
 }
 const p=raw?JSON.parse(raw):{changes:[]};
 changes=new Map(p.changes.map(c=>[c.id,c]));
 if(mode!==section){
  if(mode)memo[mode]={kind,group,selected,camera,world,query};
  mode=section;const m=memo[mode];kind=m?.kind||section;group=m?.group||(kind==='law'?catalog.category[1].id:catalog.tab[0].id);
  selected=m?.selected;camera=m?.camera;world=m?.world||'city';query=m?.query||'';
 }
 link=null;drag=null;render()
 }catch(e){hint('No se pudo leer el proyecto · '+e.message,true)}
}
function openPicker(items,choose){
 const dlg=$('dialog'),input=$('#query'),out=$('#results');
 function results(){
  out.replaceChildren();let n=0;const q=norm(input.value);
  for(const [id,name,sub] of items){
   if(!norm([name,sub,id].join(' ')).includes(q))continue;
   const b=button(out,name,()=>{dlg.close();choose(id)},'pick');if(sub)el('small',b,sub);
   if(++n===140){el('p',out,'Escribe para acotar la lista.');break}
  }
  if(!n)el('p',out,'Sin coincidencias')
 }
 $('#close').onclick=()=>dlg.close();input.oninput=results;input.value='';results();dlg.showModal();input.focus()
}
function chooseRow(k,fn,rows=all(k)){
 $('#query').placeholder='Buscar '+titles[k].toLowerCase()+' o plantilla…';
 openPicker(rows.map(x=>[x.id,title(x),[dir(x)[0],x.name!==title(x)?x.name:'',isGraph()&&x[parentField()]?ref(x[parentField()]):''].filter(Boolean).join(' · ')]),fn)
}
function focusRow(id,center=true){
 const r=row(id);if(!r)return;
 const t=type(id);
 if(t==='event'||t==='dilemma'){
  if(type(selected)!=='event')answer=0;
  kind=t;world=changes.has(id)?'mine':dir(r)[1]?'world':'city';query='';storyFilter='';
  if(technical(r))showTechnical=true
 }
 if(t==='law'){branch=side(r)||branch;if(!r.enabled)retired=true}
 if(t==='tech'||t==='law'){
  if(t==='tech'&&campaign&&(!available(r)||r.tab===zero))campaign=null;
  books=false;

  kind=t;if(group!==r[parentField()]){group=r[parentField()];camera=null}
 }
 selected=id;link=null;body.scrollTop=0;render();
 if(isGraph()&&center&&t===kind){
  const [x,y]=pos(r);camera={z:1,x:view.clientWidth/2-x,y:view.clientHeight/2-y};transform()
 }else if(!isGraph())document.getElementById('n'+id)?.scrollIntoView({block:'center'})
}
function create(src){
 const model=row(src),k=type(src),id=uid();
 const c={id,type:k,copy:changes.get(src)?.copy||src,set:clone(changes.get(src)?.set||{})};
 c.set.name='Editor_'+id.slice(0,12);
 const name='Nueva '+(k==='tech'?'investigación':k==='law'?'ley':k==='tab'?'pestaña':'decisión');
 if(k==='tab'){campaign=null;c.set.label={$text:name};c.set.expressions=[];group=id;camera=null}
 if(k==='event')c.set.name='Evento_'+id.slice(0,8);
 if(k==='law'||k==='dilemma')c.set.display={$text:name};
 if(k==='tech'){
  c.set.texts=clone(model.texts);c.set.texts[0]={$text:name};
  const donor=changes.get(src)?.copy||src;
  c.campaigns=Object.fromEntries(campaigns.filter(s=>changes.get(src)?.campaigns?.[s.id]?.available??s.available.includes(donor)).map(s=>[s.id,{available:true}]));
 }
 if(k==='law'||k==='tech'){
  const positions=new Set(all(k).filter(x=>x[parentField()]===group).map(x=>coords(x).join()));
  if(k==='law')positions.add('0,0');
  let [x,y]=model[parentField()]===group?coords(model):[2,0];
  if(positions.has([x,y].join())){
   const spots=[];
   for(let j=k==='tech'?0:-16;j<=(k==='tech'?10:16);j+=2)for(let i=k==='tech'?2:-16;i<=(k==='tech'?20:16);i+=2)
    if(!positions.has([i,j].join()))spots.push([i,j]);
   spots.sort((a,b)=>Math.hypot(a[0]-x,a[1]-y)-Math.hypot(b[0]-x,b[1]-y));
   [x,y]=spots[0]||[x+2,y]
  }
  if(k==='tech'){c.set.cell=[x,y];c.set.tab=group}
  else {c.set.grid={x,y};c.set.category=group}
 }
 changes.set(id,c);if(!post()){changes.delete(id);return}
 focusRow(id);hint('Copia creada a partir de «'+title(model)+'». Revisa sus efectos, requisitos y campañas.',true)
}
function connect(parent,id){
 if(parent===id){link=null;render();return}
 const r=row(id),list=clone(requires(r));
 if(edges(list).includes(parent))return disconnect(id,parent);
 const seen=new Set();
 function cycle(i){if(i===id)return true;if(seen.has(i))return false;seen.add(i);return edges(requires(row(i))).some(cycle)}
 if(cycle(parent)){hint('Ese camino formaría un ciclo. Elige otro destino.',true);return}
 list.push(kind==='law'?{kind:'FrostpunkSociotechRequirement',law:parent,error:zero,error_text:null}:{kind:'FrostpunkTechnologyRequirement',id:parent});
 selected=id;link=null;edit(id,{[kind==='law'?'requirements':'needs']:list})
}
function disconnect(id,parent){
 function strip(list){return list.filter(x=>x.children||!edges([x]).includes(parent)).map(x=>x.children?{...x,children:strip(x.children)}:x).filter(x=>x.children?.length!==0)}
 link=null;selected=id;edit(id,{[kind==='law'?'requirements':'needs']:strip(requires(row(id)))})
}
let branch='Left',retired=false;
function side(r){return /^Builders \[(Left|Right) -/.exec(base(r.id).name)?.[1]}
function lawShown(r){
 if(r.category!==catalog.category[2].id)return true;
 return (retired||r.enabled)&&(!side(r)||side(r)===branch)
}
function visible(){
 if(kind==='land')return sites();
 if(isGraph())return all(kind).filter(r=>r[parentField()]===group&&(kind==='tech'?available(r):lawShown(r)));
 return stories()
}
document.addEventListener('keydown',e=>{if(e.key==='Escape'&&link&&!$('dialog').open){link=null;render()}});
function render(){
 if(kind==="land"){renderLand();return}
 if(kind==='menu'){renderMenu();return}
 if(kind==='tech'&&group===zero)campaign=null;
 const graph=isGraph();
 view.className='';document.body.dataset.mode=kind;
 if(kind==='tech'&&campaign&&!techTabs().some(t=>t.id===group)){group=techTabs()[0]?.id||zero;camera=null}
 if(graph&&group!==zero&&!row(group))group=catalog[parentType()][0].id;
 const rows=visible(),current=rows.find(x=>x.id===selected);
 if(!current&&!['modifier','effect'].includes(type(selected))&&!(graph&&selected===group&&row(group))){
  selected=(graph?rows.slice().sort((a,b)=>Math.hypot(...coords(a))-Math.hypot(...coords(b)))[0]:rows[0])?.id||(graph&&group!==zero?group:null)
 }
 nav.replaceChildren();tools.replaceChildren();$('#actions').replaceChildren();view.classList.toggle('list',!graph);
 if(graph){
  const groups=kind==='tech'?techTabs():all(parentType());
  if(kind==='tech'){
   select(nav,[...campaigns.map(s=>[s.id,s.name]),['','Catálogo completo']],campaign?.id||'',v=>{
    campaign=campaigns.find(s=>s.id===v);if(campaign&&group===zero)group=techTabs()[0]?.id;camera=selected=link=null;render()
   });
   if(!campaign)groups.push({id:zero,name:'Niveles'});
  }else button(nav,'Libro de leyes',()=>{books=!books;link=null;render()},books?'active':'');

  for(const x of groups){
   const b=button(nav,(x.name.startsWith('Builders_')?'Otoño · ':'')+title(x),()=>pickGroup(x.id),!books&&group===x.id?'active':'');
   el('span',b,all(kind).filter(y=>y[parentField()]===x.id&&(kind==='tech'?available(y):lawShown(y))).length)
  }
  if(kind==='tech')button($('#actions'),'+ Pestaña',()=>create(catalog.tab[0].id));
  viewButtons();
  if(kind==='law'&&group===catalog.category[2].id&&!books){
   select(tools,[['Left','Obreros'],['Right','Ingenieros']],branch,v=>{branch=v;selected=link=camera=null;render()});
   button(tools,retired?'Ocultar inactivas':'Ver inactivas',()=>{retired=!retired;selected=link=camera=null;render()},retired?'active':'')
  }
  button(tools,'Buscar…',()=>chooseRow(kind,id=>focusRow(id),all(kind).filter(x=>kind!=='law'||retired||x.enabled)));
  if(group!==zero)button(tools,kind==='tech'?'Editar pestaña':'Editar libro',()=>focusRow(group,false));
  if(type(selected)===kind)button(tools,link?'Cancelar enlace':'Conectar',()=>{link=link?null:selected;render()},link?'gold':'');
  spacer(tools);button(tools,'−',()=>zoom(.82));button(tools,'Ajustar',()=>{camera=null;fitted=true;draw()});button(tools,'+',()=>zoom(1.22));
  button(tools,'+ '+(kind==='tech'?'Investigación':'Ley'),()=>chooseRow(kind,id=>create(id),all(kind).filter(x=>kind==='law'?(retired||x.enabled):x.tag==='TECH_ENTRY')),'gold');
  hint(link?'Elige qué desbloquea «'+ref(link)+'». Si ya existe el camino, se quitará.' :books?'Elige un libro para editar sus leyes.':vanilla?'Arrastra para mover · Rueda para acercar · Atenuación orientativa · Doble clic en el fondo para centrar.':'Arrastra para mover · Rueda para acercar · El número indica las alternativas.',!!link);
 }else{
  storyTools()
 }
 document.documentElement.style.setProperty('--top',$('header').offsetHeight+'px');draw();inspect()
}
function step(){return kind==='law'&&group===catalog.category[2].id?(vanilla?[88,56]:[156,138]):vanilla?UI.sizes[kind]:[77,71]}
function pos(r){const [x,y]=coords(r),[w,h]=step();return [x*w,y*h]}
function transform(){
 if(!camera)return;
 const {x,y,z}=camera;map.style.transform='translate('+x+'px,'+y+'px) scale('+z+')';
 if(!$('#grid'))return;
 $('#grid').style.backgroundSize=(77*z)+'px '+(71*z)+'px';$('#grid').style.backgroundPosition=(x-38.5*z)+'px '+(y-35.5*z)+'px'
}
function zoom(f,x=view.clientWidth/2,y=view.clientHeight/2){
 if(!camera)return;const z=Math.max(.15,Math.min(2,camera.z*f));camera={x:x+(camera.x-x)*z/camera.z,y:y+(camera.y-y)*z/camera.z,z};transform()
}
const sprites={law:new Image(),tech:new Image()};
for(const [k,img] of Object.entries(sprites)){
 img.onload=()=>{if(mode&&kind===k)draw()};img.src=k+'.png'
}
function draw(){
 if(kind==="land"){drawLand();return}
 if(kind==='menu'){drawMenu();return}
 cleanStage();
 const rows=visible();map.replaceChildren();$('#grid')?.remove();
 if(!isGraph()){
  camera=null;drawStory(rows);return
 }
 if(books&&kind==='law'){drawBooks();return}
 if(vanilla){drawVanilla(rows);return}
 const grid=el('div');grid.id='grid';view.prepend(grid);
 if(!camera){
  const xs=rows.map(r=>pos(r)[0]),ys=rows.map(r=>pos(r)[1]);if(!xs.length){xs.push(0);ys.push(0)}
  const left=Math.min(...xs),top=Math.min(...ys),w=Math.max(...xs)-left,h=Math.max(...ys)-top;
  const z=Math.min(1.15,view.clientWidth/(w+180),view.clientHeight/(h+155));camera={z,x:view.clientWidth/2-z*(left+w/2),y:view.clientHeight/2-z*(top+h/2)}
 }
 transform();
 if(!rows.length)el('p',map,'Pestaña vacía. Pulsa + Investigación y elige una plantilla.','help');
 const groups=new Map();
 for(const r of rows){
  const p=pos(r).join();if(!groups.has(p))groups.set(p,[]);groups.get(p).push(r)
 }
 const ns='http://www.w3.org/2000/svg',svg=document.createElementNS(ns,'svg');map.append(svg);
 const paths=new Set();
 for(const r of rows)for(const parent of edges(requires(r))){
  const src=row(parent);if(!src||src[parentField()]!==group)continue;
  const [a,b]=pos(src),[x,y]=pos(r),key=[a,b,x,y].join(),hot=[parent,r.id].includes(selected);
  if(!hot&&paths.has(key))continue;paths.add(key);
  const p=document.createElementNS(ns,'path'),mid=(b+y)/2;
  p.setAttribute('d','M'+a+' '+b+(kind==='tech'?' C'+[a,mid,x,mid,x,y].join(' '):' L'+x+' '+y));
  p.setAttribute('stroke',hot?'#ffcd82':'#89acbf');p.setAttribute('stroke-width',hot?'5':'3');p.setAttribute('fill','none');if(hot)svg.append(p);else svg.prepend(p);
  const arrow=document.createElementNS(ns,'path');arrow.setAttribute('d','M-8 -7 L6 0 L-8 7 Z');
  arrow.setAttribute('transform','translate('+[(x+a)/2,(y+b)/2].join(' ')+') rotate('+(Math.atan2(kind==='tech'&&x!==a?0:y-b,x-a)*180/Math.PI)+')');arrow.setAttribute('fill',hot?'#ffcd82':'#a6cddf');svg.append(arrow)
 }
 for(const pack of groups.values()){
  const r=pack.find(x=>x.id===selected)||pack.find(x=>edges(requires(x)).includes(selected))||pack[0];
  const [x,y]=pos(r),b=button(map,'',e=>{if(e.detail===0)activate(r)},'node '+kind+(selected===r.id?' selected':'')+(changes.has(r.id)?' changed':'')+((r.enabled===false||r.state===0)?' off':''));
  b.id='n'+r.id;b.dataset.node=r.id;b.title=pack.map(title).join(' / ');b.style.left=x+'px';b.style.top=y+'px';
  const coin=el('span',b,null,'coin');
  const [i,j,den]=kind==='law'?[r.ornament.x,r.ornament.y,3]:[...r.icon,19];
  if(kind==='law')el('span',coin,title(r).split(' ').filter(x=>x.length>2).slice(0,2).map(x=>x[0]).join('').toUpperCase(),'letter');
  const canvas=el('canvas',coin),sprite=sprites[kind];
  if(sprite.naturalWidth){
   const w=sprite.naturalWidth/(den+1),h=sprite.naturalHeight/(den+1);
   canvas.width=canvas.height=132;
   canvas.getContext('2d').drawImage(sprite,i*w,j*h,w,h,0,0,132,132)
  }
  if(pack.length>1)el('small',coin,pack.length);el('b',b,title(r))
 }
}
function activate(r){
 if(link){
  const variants=visible().filter(x=>coords(x).join()===coords(r).join());
  if(variants.length>1)chooseRow(kind,id=>connect(link,id),variants);else connect(link,r.id)
 }else focusRow(r.id,false)
}
view.onwheel=e=>{if(isGraph()){e.preventDefault();if(drag)return;const rect=view.getBoundingClientRect();zoom(Math.exp(-e.deltaY*.005),e.clientX-rect.left,e.clientY-rect.top)}};
view.onpointerdown=e=>{
 if(!isGraph()||books||drag||e.button!==0||e.target.closest('.decoration,.level,.crest'))return;
 const node=e.target.closest('.node');drag={pointer:e.pointerId,node,x:e.clientX,y:e.clientY,start:{...camera},moved:false};view.setPointerCapture(e.pointerId)
};
view.onpointermove=e=>{
 if(!drag||drag.pointer!==e.pointerId)return;
 const {node,start}=drag,dx=e.clientX-drag.x,dy=e.clientY-drag.y;
 if(!drag.moved&&Math.hypot(dx,dy)<4)return;drag.moved=true;
 if(node&&!link){
  const [w,h]=step(),[a,b]=coords(row(node.dataset.node)),x=a+Math.round(dx/(w*start.z)),y=b+Math.round(dy/(h*start.z));
  node.style.left=x*w+'px';node.style.top=y*h+'px';drag.xy=[x,y];hint('Casilla '+x+' · '+y,true)
 }else{camera={...start,x:start.x+dx,y:start.y+dy};transform()}
};
function cancelDrag(e){
 const active=drag||landDrag;
 if(!active||(e?.pointerId!=null&&active.pointer!==e.pointerId))return;
 drag=landDrag=null;
 if(active.xy)render();
 else if(active.pos)drawLand()
}
view.onpointercancel=view.onlostpointercapture=cancelDrag;
window.addEventListener('blur',cancelDrag);
window.addEventListener('keydown',e=>{if(e.key==='Escape')cancelDrag()});
view.onpointerup=e=>{
 if(!drag||drag.pointer!==e.pointerId)return;const {node,moved,xy}=drag;drag=null;
 if(!node)return;const id=node.dataset.node;
 if(!moved){activate(row(id));return}
 if(xy){
  const [x,y]=xy;selected=id;
  if(kind==='law'&&!x&&!y){draw();hint('El centro está reservado al emblema del libro.',true);return}
  if(Math.abs(x)>100||Math.abs(y)>100){draw();hint('Fuera de la cuadrícula.',true);return}
  edit(id,kind==='law'?{grid:{x,y}}:{cell:xy})
 }
};
new ResizeObserver(()=>{if(!drag&&!landDrag&&mode){if(kind==='land'){landCamera=null;drawLand()}else if(isGraph()){camera=null;draw()}else if(kind==='menu')drawMenu()}}).observe(view);
new ResizeObserver(()=>document.documentElement.style.setProperty('--top',$('header').offsetHeight+'px')).observe($('header'));
let origin=null;
function inspectShared(id){
 origin=selected;selected=id;body.scrollTop=0;inspect()
}
function revertField(p,path){
 if(path.length!==1||!Object.hasOwn(changes.get(selected)?.set||{},path[0]))return;
 const original=base(selected)[path[0]];
 if(changes.get(selected)?.copy&&['display','description','subtitle'].includes(path[0])&&type(selected)==='dilemma')return;
 button(p,'Restaurar '+label(path[0]).toLowerCase(),()=>update(path,original,true),'tiny')
}
function header(){
 const r=row(selected);head.replaceChildren();if(!r)return;
 const t=type(selected),c=changes.get(selected);
 el('div',head,titles[t]+'   ·   '+(c?.copy?'Creación propia':c?'Modificada':'Original'),'over');
 el('h1',head,type(selected)==='event'?storyTitle(r):title(r));
 const actions=el('div',head,null,'row');
 if(t==='modifier'||t==='effect'){
  button(actions,'← Volver',()=>{selected=origin;origin=null;render()})
 }
 if(t===kind){
  button(actions,'Duplicar',()=>create(selected));
  if(isGraph())button(actions,link?'Cancelar':'Conectar desde aquí',()=>{link=link?null:selected;render()});
 }
 if(c)button(actions,c.copy?'Eliminar':'Restaurar',()=>{
  const id=selected;
  if(c.copy&&[...changes.values()].some(x=>x.id!==id&&JSON.stringify(x).includes(id))){hint('Quita primero las referencias a esta creación.',true);return}
  changes.delete(id);post();render()
 },'danger')
}
function block(p,name,open=false){
 const d=el('details',p);el('summary',d,name);d.open=open;return d
}
function line(p,name){const l=el('label',p,null,'line');el('span',l,name);return l}
function select(p,options,value,fn){
 const s=el('select',p);
 for(const [v,name] of options){const o=el('option',s,name);o.value=v}
 s.value=value;s.onchange=()=>fn(s.value);return s
}
function check(p,name,value,fn){
 const c=el('input',line(p,name));c.type='checkbox';c.checked=value;c.onchange=()=>fn(c.checked)
}
function update(path,v,refresh=false){
 const r=row(selected),[k,...tail]=path;
 let value=v;
 if(tail.length){
  value=clone(r[k]);let target=value;
  for(const key of tail.slice(0,-1))target=target[key];
  target[tail.at(-1)]=v
 }
 if(path.length===1&&k===parentField()){group=value;camera=null}
 edit(r.id,{[k]:value},refresh)
}
function campaignSettings(p,r){
 const d=block(p,'Campañas · estado inicial',!!changes.get(r.id)?.copy);
 el('p',d,kind==='tech'?'Disponible la incluye en el árbol de esa campaña. Investigada la concede al comenzar.':'Firmada y bloqueada afectan al inicio. El libro y sus requisitos siguen condicionando la ley.');
 for(const s of campaigns){
  const flags=kind==='tech'?['available','starting']:['starting','locked'];
  const state=changes.get(r.id)?.campaigns?.[s.id]||{};
  function set(k,on){
   const states=clone(changes.get(r.id)?.campaigns||{}),v=states[s.id]??={};
   v[k]=on;
   if(kind==='tech'){
    if(k==='starting'&&on)v.available=true;
    if(k==='available'&&!on)v.starting=false
   }else if(on)v[k==='locked'?'starting':'locked']=false;
   edit(r.id,{},true,states)
  }
  el('h3',d,s.name);const l=el('div',d,null,'row');
  for(const k of flags)check(l,k==='starting'?(kind==='law'?'Firmada':'Investigada'):k==='locked'?'Bloqueada':'Disponible',state[k]??s[k].includes(r.id),on=>set(k,on))
 }
}
function templateArray(key,list,fn){
 $('#query').placeholder='Buscar un ejemplo para '+label(key).toLowerCase()+'…';
 const fieldName=key,choices=new Map(),t=type(selected);
 for(const r of all(t))for(const item of r[key]||[]){
  const name=item?.kind||item?.name||title(r);if(!choices.has(name))choices.set(name,item)
 }
 if(list.length&&!choices.size)choices.set('Copiar la última entrada',list.at(-1));
 if(key==='effects'&&t==='event')choices.set('Abrir un dilema',{kind:'FrostpunkCreateDilemmaEffect',dilemma:catalog.dilemma[0].id});
 if(!choices.size){hint('No hay plantillas para este tipo de dato.',true);return}
 openPicker([...choices.keys()].map(x=>[x,label(x)]),key=>{
  const item=clone(choices.get(key));
  if(['triggers','choices'].includes(fieldName))item.id=uid();
  fn(item)
 })
}
function field(p,path,v,context={},custom){
 const key=path.at(-1),first=path[0],k=typeof key==='number'?path.at(-2):key;
 const name=custom||(typeof key==='number'?'Elemento '+(key+1):label(key));
 const set=(val,reload=false)=>update(path,val,reload);
 const currentValue=()=>path.reduce((x,k)=>x[k],row(selected));
 if(Array.isArray(v)){
  if(k==='texts'){
   for(let j=0;j<v.length;j++)field(p,[...path,j],v[j],v,['Nombre visible','Descripción','Resumen'][j]);return
  }
  const d=block(p,name+' · '+v.length,['cost','effects','triggers'].includes(k)&&path.length===1);
  const fixed=['cell','end_fields','icon','vector','color','agents','work','position','angles'].includes(k);
  for(const [i,x] of v.entries()){
   const sub=el('div',d,null,'item'),top=el('div',sub,null,'row');
   if(!fixed){
    el('span',top,x?.kind?label(x.kind):x?.name||'#'+(i+1),'muted');
    if(i>0)button(top,'↑',()=>{const a=clone(currentValue());[a[i-1],a[i]]=[a[i],a[i-1]];set(a,true)},'tiny');
    button(top,'Quitar',()=>set(currentValue().filter((_,j)=>i!==j),true),'tiny danger')
   }
   if(k==='cost'){
    select(sub,Object.entries(materials),x[0],val=>update([...path,i,0],val,true));
    field(sub,[...path,i,1],x[1],x,'Cantidad')
   }else if(Array.isArray(x)){
    x.forEach((y,j)=>field(sub,[...path,i,j],y,x,j?'Modificador':'Entidad'))
   }else if(x&&typeof x==='object'&&!('$text' in x)){
    const inner=k==='choices'?block(sub,display(x.text)||x.name):sub;
    const keys=Object.keys(x).sort((a,b)=>Number(textKeys.has(b))-Number(textKeys.has(a)));
    for(const f of keys)if(f!=='kind'&&!(f==='id'&&['triggers','choices'].includes(k)))field(inner,[...path,i,f],x[f],x)
   }else field(sub,[...path,i],x,v,fixed?['X','Y','Indicador'][i]:undefined)
  }
  if(!fixed)button(d,'+ Añadir',()=>{
   const append=x=>set([...currentValue(),x],true);
   if(k==='global_ids')chooseRow('modifier',id=>append(id));
   else if(k==='cost')append(['Wood',1]);else if(k==='positive'||k==='negative')append({$text:''});
   else if(k==='effects'&&path.length>1){
    const choices=new Map();
    for(const e of catalog.event)for(const fx of e.effects)if(!choices.has(fx.kind))choices.set(fx.kind,fx);
    openPicker([...choices.keys()].map(id=>[id,label(id)]),id=>append(clone(choices.get(id))))
   }else templateArray(k,v,append)
  },'full');
  return
 }
 if(textKeys.has(k)&&!(typeof v==='string'&&/^[0-9a-f]{32}$/.test(v))&&(v==null||typeof v==='string'||v?.$text!==undefined)){
  const l=el('label',p,name,'muted'),a=el('textarea',l);a.rows=['description','short','popup'].includes(name==='Descripción'?'description':k)?3:1;
  a.value=display(v);a.placeholder='Sin texto';a.oninput=()=>set({$text:a.value});a.onchange=()=>{draw();header();if(['tab','category'].includes(type(selected)))render()};return
 }
 if(v&&typeof v==='object'){
  const d=block(p,name,['base_time','grid'].includes(k));
  for(const [f,x] of Object.entries(v))if(f!=='kind')field(d,[...path,f],x,v);
  return
 }
 if(typeof v==='boolean'){check(p,name,v,val=>set(val,true));return}
 const shared=type(v)==='modifier'||type(v)==='effect'?type(v):null;
 if(shared){
  el('div',p,name,'muted');
  button(p,row(v).name,()=>chooseRow(shared,id=>set(id,true)),'pick');
  if(!['modifier','effect'].includes(type(selected))){
   const bar=el('div',p,null,'row');
   button(bar,'Editar original',()=>inspectShared(v),'tiny');
   button(bar,'Crear copia propia',()=>{
    const id=uid(),src=changes.get(v);
    changes.set(id,{id,type:shared,copy:src?.copy||v,set:{...clone(src?.set||{}),name:'Editor_'+id.slice(0,12)}});
    set(id,true);if(changes.has(id))inspectShared(id)
   },'tiny')
  }
  return
 }
 const unlockKey=k==='unlock'||k==='id'&&context.kind==='FrostpunkUnlockRequirement';
 const optionsByID=unlockKey?DATA.unlocks:DATA.entities;
 if(typeof v==='string'&&optionsByID[v]){
  el('div',p,name,'muted');button(p,optionsByID[v],()=>openPicker(Object.entries(optionsByID),id=>set(id,true)),'pick');return
 }
 const refKey=k==='id'&&context.kind==='FrostpunkTechnologyRequirement'?'tech':k==='id'&&context.kind==='FrostpunkPolicyRequirement'?'policy':k;
 if(['law','tech','dilemma','event','forced_event','policy'].includes(refKey)&&typeof v==='string'){
  el('div',p,name,'muted');
  const list=()=>refKey==='policy'?Object.entries(DATA.policies):all(refKey==='forced_event'?'event':refKey).map(r=>[r.id,title(r),r.name]);
  button(p,v===zero?'Sin asignar…':DATA.policies[v]||ref(v),()=>openPicker([[zero,'Sin asignar'],...list()],id=>set(id,true)),'pick');
  if(type(v)===kind||type(v)==='dilemma'&&kind==='event')button(p,'Abrir ↗',()=>focusRow(v),'tiny');
  return
 }
 const l=line(p,name);
 if(path.length===1&&(k==='category'||k==='tab')){
  const opts=all(k).map(x=>[x.id,title(x)]);if(k==='tab')opts.push([zero,'Niveles']);
  select(l,opts,v,val=>set(val,true));return
 }
 let options;
 if((k==='unit'||k==='mode'&&type(selected)==='tech')&&typeof v==='number')options=['Segundos reales','Días','Horas'];
 if((k==='op'||k==='operator')&&context.children)options=['Todas','Alguna','Negar'];
 if(k==='state'&&type(selected)==='tech')options=['Inactiva','Activa'];
 if(options){select(l,options.map((name,i)=>[i,name]),v,val=>set(+val,true));return}
 if(k==='exclusion'&&typeof v==='string'){
  const input=el('input',l);input.value=v;input.oninput=()=>set(input.value||null);return
 }
 if(v===null){
  const sample=all(type(selected)).map(x=>x[k]).find(x=>x!=null);
  button(l,'Sin definir  +',()=>set(clone(sample??''),true),'tiny');return
 }
 const a=el('input',l);a.type=typeof v==='number'?'number':'text';a.step='any';a.value=v;
 a.oninput=()=>{
  if(a.type==='number'&&!Number.isFinite(a.valueAsNumber))return;
  if(k==='name'&&/[^ -~]/.test(a.value)){
   a.value=a.value.normalize('NFD').replace(/[^ -~]/g,'');hint('El identificador interno admite caracteres ASCII. Los títulos visibles admiten tildes.',true)
  }
  set(a.type==='number'?a.valueAsNumber:a.value)
 };
 a.onchange=()=>{if(a.type==='number'&&a.value==='')a.value=v;draw()};
}
function inspect(){
 const r=row(selected),prev=body.dataset.id===selected,scroll=prev?body.scrollTop:0;
 const opened=prev?[...body.querySelectorAll('details')].map(d=>d.open):[];
 body.dataset.id=selected;body.replaceChildren();header();
 if(!r)return;
 const t=type(r.id),done=new Set(['id','kind']);
 function show(p,...keys){for(const k of keys)if(k in r&&!done.has(k)){field(p,[k],r[k],r);done.add(k);revertField(p,[k])}}
 if(t===kind&&isGraph()){
  const variants=visible().filter(x=>coords(x).join()===coords(r).join());
  if(variants.length>1){
   el('h3',body,'Alternativas en esta casilla');
   for(const x of variants)button(body,title(x),()=>focusRow(x.id,false),'pick'+(x.id===selected?' active':'')).title=x.name
  }
  if(changes.has(r.id)&&changes.get(r.id).copy)el('p',body,'Basada en '+title(base(r.id))+'. Revisa los efectos y las campañas que hereda.');
  el('h3',body,'Caminos de entrada');
  if(!edges(requires(r)).length)el('p',body,'Sin requisito directo. Usa Conectar en otra casilla para enlazarla con esta.');
  for(const id of new Set(edges(requires(r)))){
   const l=el('div',body,null,'row');button(l,ref(id),()=>focusRow(id));button(l,'Quitar',()=>disconnect(selected,id),'tiny danger')
  }
  button(body,'+ Requisito de otra casilla…',()=>chooseRow(kind,parent=>connect(parent,r.id),all(kind).filter(x=>x.id!==r.id&&!edges(requires(r)).includes(x.id))),'full');
  el('h3',body,'En el juego');
  show(body,'display','description','short','texts','category','tab','enabled','signable','state','base_time','hours','mode','cost','hope','frustration','difficulty_affected');
  campaignSettings(body,r);
  if(t==='tech'&&!r.global_ids.length&&!r.places.length&&!r.other.length)
   el('p',body,'Sin modificadores directos. Los edificios que dependen del identificador original no se desbloquean al duplicarla. Puedes añadir modificadores propios.');
  show(body,'effects','positive','negative','global_ids','places','other','entity_modifiers','dilemma','popup')
 }else if(t==='modifier'||t==='effect'){
  el('p',body,changes.get(r.id)?.copy?'Solo se ha vinculado esta copia a la entrada elegida.':'Este original se comparte. Editarlo afecta a todas sus referencias. Para aislar los cambios usa Crear copia propia.');
  show(body,'name','display','description','duration','effects','initial','expire','efficiency','speed','temperature','heat','upkeep','costs','capacity','conditions','stacks')
 }else if(t==='event'||t==='dilemma'){
  storyInspector(r,show,done)
 }else show(body,'label','display','description','short','expressions','requirements');
 const advanced=block(body,'Todos los campos · detalles técnicos');
 el('p',advanced,r.id,'muted').style.userSelect='text';
 for(const key of Object.keys(r))if(!['bonuses','building_modifiers','global_modifiers','conditional','flags'].includes(key)||r[key]?.length)show(advanced,key);
 if(prev&&isGraph())[...body.querySelectorAll('details')].forEach((d,i)=>{if(i<opened.length)d.open=opened[i]});
 body.scrollTop=scroll
}
