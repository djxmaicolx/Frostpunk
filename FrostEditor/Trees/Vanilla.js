'use strict';
// Catálogo y perfiles proceden del mismo lector F4. Las vistas nunca escriben en la base.
let vanilla=true,books=false,fitted=false,campaign=campaigns.find(x=>x.name==='Nuevo hogar');
let menu,chosen='SCENARIO_BUTTON';
function available(r){return !campaign||(changes.get(r.id)?.campaigns?.[campaign.id]?.available??campaign.available.includes(r.id))}
function techTabs(){
 const tabs=all('tab');
 if(!campaign)return tabs;
 const used=new Set(all('tech').filter(available).map(x=>x.tab));
 return tabs.filter(t=>used.has(t.id)||changes.get(t.id)?.copy)
}
function pickGroup(id){group=id;books=fitted=false;camera=selected=link=null;render()}
function cleanStage(){
 stopSnow();
 for(const n of view.querySelectorAll(':scope > :not(#map)'))n.remove();
 view.className=isGraph()?'':'list';map.style.transform='none';map.replaceChildren()
}
function place(n,x,y){n.style.left=x+'px';n.style.top=y+'px';return n}
function tile(parent,name,i,j,cols,rows,cls){
 const s=el('span',parent,null,'tile '+cls);
 s.style.backgroundImage='url('+name+'.png)';
 s.style.backgroundSize=cols*100+'% '+rows*100+'%';
 s.style.backgroundPosition=i*100/(cols-1)+'% '+j*100/(rows-1)+'%';return s
}
function compare(){
 const dlg=$('#reference'),bar=$('#shots'),refs=UI.refs[kind];
 if(!refs?.length)return;
 bar.replaceChildren();
 function show(i){
  const r=refs[i];dlg.querySelector('img').src=r.file;
  $('#stamp').textContent='Capturas Menús    /    '+r.title+'    ·    '+r.time.toLocaleString('es')+' s';
  [...bar.children].forEach((b,j)=>b.classList.toggle('active',i===j))
 }
 refs.forEach((r,i)=>button(bar,r.title,()=>show(i)));
 const idx=kind==='menu'?refs.findIndex(r=>r.title===({news:'Portada',dlc:'Expansiones',settings:['Gráficos','Gráficos','Audio','Controles'][pageIndex]}[page]||'Principal')):kind==='tech'?catalog.tab.findIndex(x=>x.id===group):kind==='law'&&!books?(group===catalog.category[0].id?3:1):0;
 show(idx>=0&&idx<refs.length?idx:0);dlg.querySelector('.row button').onclick=()=>dlg.close();dlg.showModal()
}
function recipes(){
 const d=$('#recipes'),s=d.querySelector('select'),input=d.querySelector('input'),out=$('#controls');
 d.querySelector('button').onclick=()=>d.close();s.replaceChildren();
 for(const [id,p] of Object.entries(UI.panels)){el('option',s,p.name).value=id}
 el('option',s,'Todas las texturas').value='art';
 s.value={menu:({stories:'27f609fb',story:'27f609fb',storyOptions:'27f609fb',modes:'34f4f70d',maps:'fee9c48e',difficulty:'fee9c48e',news:'faae2b7c',dlc:'4e4ff079',settings:'7b92216d'}[page]||otherPanels[page]?.[1]||'3763b071'),tech:'e0396796',law:'e92f3284'}[kind];input.value='';
 function list(){
  out.replaceChildren();const p=UI.panels[s.value],q=norm(input.value);
  function resource(name,parent){
   const image=UI.textures[name];
   if(!image){el('small',parent,'Sin correspondencia en textures-s3');return}
   const link=button(parent,'',()=>{s.value='art';input.value=name;list()},'swatch');
   const img=el('img',link);img.loading='lazy';img.alt=name;img.src='Textures/'+image.id+'.png';
   el('small',parent,image.id+'   ·   '+image.size.join(' × '))
  }
  if(!p){
   let count=0;
   for(const [name,image] of Object.entries(UI.textures)){
    const uses=Object.values(UI.panels).filter(x=>x.nodes.some(n=>n.texture===name)).map(x=>x.name);
    if(!norm([name,image?.id,uses].join(' ')).includes(q))continue;
    const b=el('div',out,null,'recipe atlas');resource(name,b);el('b',b,name);
    el('div',b,uses.join(' · '));if(image)el('small',b,'SHA-256 del original  '+image.sha);count++
   }
   d.querySelector('p').textContent=count+' referencias · Texturas locales · Pulsa la imagen para aislar sus usos.';
   out.scrollTop=0;return
  }
  const nodes=p.nodes.filter(n=>norm([n.path,n.kind,n.texture,UI.textures[n.texture]?.id,n.text,n.font,n.states].join(' ')).includes(q));
  d.querySelector('p').textContent=s.value+'   ·   '+nodes.length+' / '+p.nodes.length+' elementos   ·   X, Y, ancho, alto locales   ·   SHA-256 '+p.sha;
  for(const n of nodes){
   const b=el('div',out,null,'recipe');if(n.texture)resource(n.texture,b);el('b',b,n.path);
   el('div',b,n.kind+'   ·   '+n.rect.map(x=>+x.toFixed(2)).join('  /  ')+(n.hidden?'   ·   oculto en plantilla':''));
   if(n.texture)el('div',b,n.texture+'   ·   '+n.tile.join(' / '));
   if(n.text||n.font)el('div',b,[n.text,n.font,n.size].filter(Boolean).join('   ·   '));
   if(n.states.length)el('small',b,n.states.join('   ·   '))
  }
  out.scrollTop=0
 }
 s.onchange=input.oninput=list;list();d.showModal()
}
function referenceButtons(){
 const actions=$('#actions');
 if(UI.refs[kind].length)button(actions,'Capturas',compare);
 button(actions,'Plantillas',recipes);
 button(actions,document.body.classList.contains('wide')?'Inspector':kind==='menu'?'Recorrer':'Ampliar',()=>{
  document.body.classList.toggle('wide');render()
 })
}
function viewButtons(){
 button(tools,vanilla?'Vanilla':'Plano',()=>{vanilla=!vanilla;camera=null;books=fitted=false;render()},'active').title='Alternar entre el juego y la cuadrícula de edición';
 referenceButtons()
}
view.ondblclick=e=>{if(isGraph()&&!e.target.closest('button')){camera=null;fitted=false;draw()}};
document.addEventListener('keydown',e=>{
 if(e.key!=='Escape'||e.defaultPrevented||$('dialog[open]'))return;
 if(kind==='menu'&&page!=='main'&&previewOnly()){returnMenu();return}
 if(document.body.classList.contains('wide')){document.body.classList.remove('wide');render()}
});
function drawBooks(){
 camera=null;view.className='codex';el('div',view,null,'snowEdge');
 const deck=el('div',map,null,'deck'),index=catalog.category.findIndex(x=>x.id===group),start=index<2?0:2;
 for(let i=start;i<start+2;i++){
  const r=row(catalog.category[i].id),b=button(deck,'',()=>pickGroup(r.id),'book');
  const art=el('span',b,null,'portrait');art.style.backgroundImage='url('+r.name.toLowerCase()+'.png)';
  el('span',b,null,'light').style.backgroundImage='url(glow'+i+'.png)';
  el('strong',b,title(r));el('span',b,display(r.short),'excerpt')
 }
 el('div',map,'Libro de leyes','bookTitle');
 button(map,start?'Ver Propósito y Adaptación':'Ver El último otoño',()=>{group=catalog.category[start?1:2].id;selected=null;render()},'otherBook')
}
function drawVanilla(rows){
 const law=kind==='law';
 view.className=law?'codex':'science';
 view.classList.toggle('labour',law&&group===catalog.category[2].id);
 const decor=el('div',view,null,'decoration');
 if(law){
  el('div',view,null,'snowEdge');
  const h=button(decor,'',()=>{books=true;link=null;render()},'chapter');
  el('span',h,title(row(group)));el('small',h,'‹   LIBRO DE LEYES')
 }else{
  for(let i=0;i<3;i++)for(let j=0;j<3;j++)if(i!==1||j!==1){
   tile(decor,'trim',6+i,6+j,12,12,'trim col'+i+' row'+j)
  }
  const header=el('div',decor,'Árbol tecnológico','banner');
  for(const side of ['left','right'])tile(header,'flower',3,5,8,8,side);
  const tabs=el('div',decor,null,'researchTabs');
  const groups=techTabs();
  if(!campaign)groups.push({id:zero,name:'Niveles'});
  for(const t of groups)button(tabs,title(t),()=>pickGroup(t.id),group===t.id?'active':'');
  if(groups.length>5)tabs.querySelector('.active')?.scrollIntoView({block:'nearest',inline:'center'})
 }
 if(!camera){
  const w=view.clientWidth,h=view.clientHeight;
  const z=Math.min(w/1280,h/782);
  camera=law?{x:w*.5,y:h*.45,z:z*1.04}:{x:(w-1280*z)/2+134*z,y:(h-782*z)/2+164*z,z};
  if((fitted||group===zero||law&&group===catalog.category[2].id)&&rows.length){
   const xs=rows.map(r=>pos(r)[0]),ys=rows.map(r=>pos(r)[1]);
   const a=Math.min(0,...xs),b=Math.max(law?0:1040,...xs),c=Math.min(0,...ys),d=Math.max(law?0:480,...ys);
   const isWork=law&&group===catalog.category[2].id;
   const fit=Math.min(w/(b-a+260),h*(isWork?.96:.82)/(d-c+165));
   camera={x:w/2-(a+b)*fit/2,y:h*(isWork?.48:.57)-(c+d)*fit/2,z:fit}
  }
 }
 transform();
 const levels=law||group===zero?[]:all('tech').filter(r=>r.tag==='GOAL_ENTRY'&&available(r));
 if(!law&&group!==zero){
  for(let i=1;i<=5;i++)place(el('div',map,null,'tier'),-18,i*96-36);
  const workshop=place(el('div',map,null,'workshop'),-65,1);tile(workshop,'buildings',5,3,16,8,'building');
  for(const level of levels){
   const i=level.cell[1]/2;
   const b=place(button(map,'',()=>focusRow(level.id),'level'+(i!==1?' mutedTier':'')),-63,level.cell[1]*48);
   tile(b,'tech',17,17,20,20,'plate dark');tile(b,'tech',16,17,20,20,'plate');if(i===1)tile(b,'tech',16,16,20,20,'plate');
   el('span',b,['','I','II','III','IV','V'][i]||i,'numeral');el('b',b,title(level))
  }
 }
 const groups=new Map();
 for(const r of rows){
  const key=coords(r).join();if(!groups.has(key))groups.set(key,[]);
  groups.get(key).push(r)
 }
 const ns='http://www.w3.org/2000/svg',svg=document.createElementNS(ns,'svg');map.append(svg);
 const paths=new Set(),shown=new Set(rows.map(r=>r.id));
 function route(a,b,x,y,hot,dim){
  const key=[a,b,x,y].join();if(paths.has(key)||x===a&&y===b)return;paths.add(key);
  if(law){
   const length=Math.hypot(x-a,y-b),dx=(x-a)/length,dy=(y-b)/length;
   const start=a===0&&b===0?36:20;
   a+=start*dx;b+=start*dy;x-=20*dx;y-=20*dy
  }
  const path='M'+a+' '+b+(law||a===x||b===y?' L'+x+' '+y:' V'+((b+y)/2)+' H'+x+' V'+y);
  for(const width of law?[4,2]:[1.6]){
   const p=document.createElementNS(ns,'path');svg.append(p);p.setAttribute('d',path);
   p.setAttribute('fill','none');p.setAttribute('stroke-width',width);
   p.setAttribute('stroke',width===2?'#101519':hot?'#ffe9b7':'#dddfe1');p.setAttribute('opacity',hot?'.78':dim?'.13':'.58')
  }
 }
 for(const pack of groups.values()){
  const r=pack.find(x=>x.id===selected)||pack.find(x=>edges(requires(x)).includes(selected))||pack[0];
  const [x,y]=pos(r),parents=new Set(pack.flatMap(n=>edges(requires(n))).filter(id=>shown.has(id)));
  const active=pack.some(n=>n.id===selected),hot=active||parents.has(selected);
  const dim=law?parents.size>0:y>0||r.state===0;
  if(law&&!parents.size)route(0,0,x,y,active,false);
  for(const id of parents)route(...pos(row(id)),x,y,active||id===selected,dim);
  const b=place(button(map,'',e=>{if(e.detail===0)activate(r)},'node original '+kind+(active?' selected':'')+(dim&&!active?' future':'')+(pack.some(n=>changes.has(n.id))?' changed':'')),x,y);
  b.id='n'+r.id;b.dataset.node=r.id;b.title=pack.map(title).join(' / ');
  const coin=el('span',b,null,'coin');
  if(law){
   const {x:i,y:j}=r.ornament;
   const ornament=tile(coin,'law',i,j,4,4,'filigree');
   if(x)ornament.style.transform+=' translate(-50%,-50%) rotate('+(x<0?-90:90)+'deg)';
   tile(coin,'nodes',pack.length>1?1:0,6,8,8,'ring')
  }else{
   tile(coin,'tech',2,0,10,10,'gear dark');
   tile(coin,'tech',1,0,10,10,'gear stroke');
   const buildings=UI.icons[r.id]||[],winter=campaign?.name==='La caída de Invernia';
   const building=buildings.find(b=>b.name.startsWith('[Winterhome]')===winter)||buildings[0];
   if(building&&r.icon.join()==='0,2')tile(coin,'buildings',...building.tile,16,8,'structure');
   else tile(coin,'tech',...r.icon,20,20,'symbol');
   if(active)tile(coin,'tech',3,0,10,10,'gear activeGear')
  }
  const text=el('b',b,law&&pack.length===2?pack.map(title).join('   ·   '):title(r));
  if(law){
   const nearest=Math.min(...rows.map(n=>pos(n)).filter(([a,b])=>a!==x&&Math.abs(b-y)<63).map(([a])=>Math.abs(a-x)));
   text.style.maxWidth=Math.min(group===catalog.category[2].id?230:166,Math.max(52,nearest-8))+'px'
  }
  if(law&&pack.length===2)b.title+=' · Elige una alternativa en el inspector';
  if(!law)b.title+=' · '+[r.hours+' h',...r.cost.map(([key,n])=>n+' '+(materials[key]||key))].join(' · ');
  if(pack.length>(law?2:1))el('small',coin,pack.length)
 }
 if(law){
  const root=place(button(map,'',()=>focusRow(group,false),'crest'),0,0);
  tile(root,'nodes',0,0,2,2,'shield');tile(root,'nodes',0,4,2,8,'ribbon');el('span',root,title(row(group)),'ribbonText')
 }
 if(!rows.length)el('p',decor,'Pestaña vacía. Pulsa + Investigación para añadir una plantilla.','empty')
}

// El menú tiene su propio historial. Las previsualizaciones no ejecutan acciones del juego.
function loadMenu(raw){
 resetPreview();menu=raw?JSON.parse(raw):clone(UI.plan);renderMenu()
}
function menuTitle(item){return item.text.trim()||UI.buttons.find(b=>b.id===item.id)?.label||'Nuevo botón'}
function autoStory(){
 return menu.items.find(x=>x.id==='NEWGAME_BUTTON')?.visible && menu.items.find(x=>x.id==='CONTINUE_BUTTON')?.visible===false
}
function menuOption(item){
 const automatic=autoStory()&&['NEWGAME_BUTTON','CONTINUE_BUTTON'].includes(item.id);
 return menuTitle(item)+(automatic?'   ·   según partida':item.visible?'':'   ·   oculto')
}
function commitMenu(rebuild=true){
 const raw=JSON.stringify(menu);
 if(new TextEncoder().encode(raw).length>1048576){hint('El diseño supera 1 MiB. Acorta el contenido antes de guardar.',true);return}
 window.webkit.messageHandlers.menu.postMessage(raw===JSON.stringify(UI.plan)?'':raw);
 if(rebuild)renderMenu();else if(page!=='main')drawPage();else drawMenu()
}
function renderMenu(){
 document.body.dataset.mode='menu';
 nav.replaceChildren();tools.replaceChildren();$('#actions').replaceChildren();head.replaceChildren();body.replaceChildren();
 const item=menu.items.find(x=>x.id===chosen)||menu.items[0];chosen=item.id;
 const index=menu.items.indexOf(item),original=UI.buttons.find(x=>x.id===chosen);
 menuTabs();referenceButtons();
 if(page!=='main'){renderPage();return}
 const add=button(tools,'+ Botón',()=>{
  chosen='FE_'+uid().slice(0,12).toUpperCase();
  menu.items.splice(index+1,0,{id:chosen,visible:true,text:'Nuevo botón'});commitMenu()
 },'gold');add.disabled=menu.items.length>=20;
 function move(delta){menu.items.splice(index,1);menu.items.splice(index+delta,0,item);commitMenu()}
 button(tools,'↑ Subir',()=>move(-1)).disabled=index===0;
 button(tools,'↓ Bajar',()=>move(1)).disabled=index===menu.items.length-1;
 spacer(tools);
 button(tools,'Centrar',()=>{menu.x=UI.plan.x;menu.y=UI.plan.y;commitMenu()});
 button(tools,'Restaurar menú',()=>{menu={...clone(UI.plan),...(menu.pages?{pages:menu.pages}:{}),...(menu.labels?{labels:menu.labels}:{})};commitMenu()}).disabled=JSON.stringify(menu)===JSON.stringify(UI.plan);
 el('div',head,original?'Control original':'Botón propio · sin acción','over');
 el('h1',head,menuTitle(item));
 const input=el('input',head,null,'full');input.maxLength=56;input.value=item.text;input.placeholder=original?.label||'Nombre';
 input.oninput=()=>{
  if(!original&&!input.value.trim()){input.value=item.text;return}
  item.text=input.value;head.querySelector('h1').textContent=menuTitle(item);
  const option=body.querySelector('option:checked');if(option)option.textContent=menuOption(item);
  commitMenu(false)
 };
 const list=line(body,'Control');
 select(list,menu.items.map(x=>[x.id,menuOption(x)]),chosen,id=>{chosen=id;renderMenu()});
 const story=['NEWGAME_BUTTON','CONTINUE_BUTTON'].includes(item.id);
 if(story)el('p',body,autoStory()?'Selecciona Continuar para previsualizarlo. Frostpunk elige la opción según la partida guardada.':'Frostpunk puede cambiar la visibilidad de este botón según la partida guardada.');
 const actions=el('div',body,null,'row');
 button(actions,item.visible?'Ocultar':'Mostrar',()=>{item.visible=!item.visible;commitMenu()}).disabled=menu.items.some(x=>x.target===item.id)||item.visible&&menu.items.filter(x=>x.visible).length===1;
 if(original)button(actions,'Texto original',()=>{item.text='';commitMenu()}).disabled=!item.text;
 else button(actions,'Eliminar',()=>{bindRoute(item,'');menu.items.splice(index,1);chosen=menu.items[0].id;commitMenu()},'danger').disabled=item.visible&&menu.items.filter(x=>x.visible).length===1;
 routePanel(item,original);
 el('p',body,[chosen,original?.key].filter(Boolean).join('   ·   '),'code');
 el('h3',body,'Distribución');
 for(const [key,name,min,max] of [['x','Centro X',220,1060],['y','Centro Y',140,580],['gap','Separación',0,20],['scale','Escala',45,125]]){
  const row=el('label',body,null,'slider');el('span',row,name);const slide=el('input',row),read=el('b',row,menu[key]);
  slide.type='range';slide.min=min;slide.max=max;slide.value=menu[key];
  slide.oninput=()=>{read.textContent=menu[key]=+slide.value;drawMenu()};
  slide.onchange=()=>commitMenu(false)
 }
 el('p',body,'El proyecto conserva el diseño. Exportar plantilla crea un archivo privado para investigación, separado del ZIP. El juego controla la visibilidad al iniciar. Marca Incluir en ZIP y prueba para aplicar los cambios con r4.46.');
 document.documentElement.style.setProperty('--top',$('header').offsetHeight+'px');drawMenu()
}
function drawMenu(){
 if(page!=='main'){drawPage();return}
 const {scene,z}=menuScene();
 button(scene,UI.release.watermark,()=>openPage('news'),'version');
 const list=place(el('div',scene,null,'menuList'),640+(menu.x-UI.plan.x),402+(menu.y-UI.plan.y));
 list.style.transform='translate(-50%,-50%) scale('+menu.scale/100+')';
 list.style.gap=(8+2*menu.gap)+'px';
 const resume=chosen==='CONTINUE_BUTTON'&&!previewOnly()&&autoStory();
 const items=menu.items.filter(x=>resume&&['NEWGAME_BUTTON','CONTINUE_BUTTON'].includes(x.id)?x.id===chosen:x.visible);
 for(const item of items){
  const b=button(list,menuTitle(item),e=>{if((previewOnly()||e.detail>=2)&&previewRoutes[item.target||item.id]){visitPanel(previewRoutes[item.target||item.id]);return}
   if(previewOnly()){hint('Este botón no ejecuta acciones en la vista previa. Esc recupera el inspector.');return}
   chosen=item.id;renderMenu()},!previewOnly()&&chosen===item.id?'lit':'');
  if(previewRoutes[item.target||item.id]){
   b.ondblclick=()=>visitPanel(previewRoutes[item.target||item.id])
  }
  b.title=item.id;if(item.id==='LOADGAME_BUTTON')b.classList.add('inactive')
 }
 const a=scene.getBoundingClientRect(),outside=[...list.children].some(b=>{
  const r=b.getBoundingClientRect();return r.top<a.top||r.bottom>a.bottom||r.left<a.left||r.right>a.right||b.getBoundingClientRect().width>=479*z*menu.scale/100
 });
 hint(previewOnly()?'Abre Campañas, Infinito, Ajustes, Expansiones o la versión. Esc recupera el inspector.':outside?'Hay texto fuera del marco. Reduce la escala, acorta el título o centra el menú.':
  items.length+' visibles de '+menu.items.length+'   ·   Selecciona un botón para editarlo. Los ocultos están en Control.',outside)
}
