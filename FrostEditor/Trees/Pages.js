'use strict';
// Las páginas son datos de autoría. Sus botones solo cambian la previsualización.
let page='main',pageIndex=0,projectArt=[],motion=!matchMedia('(prefers-reduced-motion: reduce)').matches;
const pageDefaults=UI.pages,menuText=UI.labels;
const pending=new Map();
let listening=null;
function resetPreview(){pending.clear();listening=null}
const localArt=Object.entries({'da62f79f':'Pase de temporada','f1e73ccd':'Fosas','251f9d26':'El último otoño','f55b20b6':'Al límite','34853e3d':'Nuevo hogar','af54bae3':'Las arcas','110a58ea':'Refugiados','272c9697':'Invernia','74250831':'Cañón','527a5ffd':'Llanura','d958ce74':'Riscos'}).map(([id,name])=>({id,name,url:'cover-'+id+'.png'}));
function previewOnly(){return document.body.classList.contains('wide')}
const screens={main:'Principal',stories:'Campañas',modes:'Infinito',news:'Novedades',dlc:'Expansiones',settings:'Ajustes'};
// La ficha de la instalación es independiente de las páginas editadas del mod.
// No copiar los textos del parche a FrostMenu/1 al cambiar Ajustes o Expansiones.
let installedNotes=false;
function openPage(k,i=0){
 installedNotes=k==='news'&&!!UI.release.news;
 if(page!==k)resetPreview();
 listening=null;page=k;pageIndex=i;body.scrollTop=0;
 $('.pageScroll')?.scrollTo(0,0);renderMenu()
}
function menuTabs(){
 for(const [k,name] of Object.entries(screens))button(nav,name,()=>visitPanel(k),page===k||k==='modes'&&['maps','difficulty'].includes(page)||k==='stories'&&['story','storyOptions'].includes(page)?'active':'');
 const extra=select(nav,[['','Más…'],...Object.entries(otherPanels).map(([k,[name]])=>[k,name])],otherPanels[page]?page:'',k=>{if(k)visitPanel(k);else openPage('main')});
 extra.setAttribute('aria-label','Otras pantallas');
 button(nav,motion?'Ⅱ  Pausar':'▷  Animar',()=>{motion=!motion;renderMenu()})
}
// El encuadre y los controles permanecen fijos. Solo se vuelve a pintar la nieve.
const snow=el('canvas'),flakes=Array.from({length:470},()=>({
 x:Math.random()*1320,y:Math.random()*824,depth:.18+Math.random()**3
}));
snow.width=1280;snow.height=804;snow.setAttribute('aria-hidden','true');
let snowFrame=null;
function stopSnow(){
 if(snowFrame!==null)cancelAnimationFrame(snowFrame);
 snowFrame=null
}
function startSnow(scene){
 scene.append(snow);
 const ctx=snow.getContext('2d');
 let last=null;
 function frame(now){
  if(last===null||now-last>=32){
   const dt=last!==null?Math.min(.08,(now-last)/1000):0;last=now;
   ctx.clearRect(0,0,snow.width,snow.height);
   ctx.strokeStyle='#e7f6ff';ctx.lineCap='round';
   for(const p of flakes){
    const d=p.depth;
    p.x=(p.x+1320-d*dt*212)%1320;p.y=(p.y+d*dt*117)%824;
    ctx.globalAlpha=.12+.34*d;ctx.lineWidth=.5+d*1.35;
    ctx.beginPath();ctx.moveTo(p.x-20,p.y-10);ctx.lineTo(p.x-20+d*16,p.y-10-d*9);ctx.stroke()
   }
  }
  snowFrame=requestAnimationFrame(frame)
 }
 frame(performance.now())
}
function menuScene(){
 cleanStage();view.className='mainScreen';
 const z=Math.min(view.clientWidth/1280,view.clientHeight/804);
 const scene=el('div',map,null,'mainScene '+page);
 scene.style.transform='scale('+z+') translate(-50%,-50%)';
 el('div',scene,null,'inkMask');
 scene.classList.toggle('moving',motion);
 if(['main','settings','news','stories'].includes(page)){
  const kid=page==='settings',who=page==='stories'?'Colin':kid?'Claire':'Desmond',tag=el('div',scene,null,'bio');
  el('span',tag,menuText[page==='stories'?'COLIN':kid?'CLAIRE':'ANN']);
  el('b',tag,menuText['Characters/'+who+'1']);
  el('small',tag,menuText['Characters/'+who+'2'])
 }
 if(motion){el('div',scene,null,'flurry');startSnow(scene)}
 return {scene,z}
}
function pageData(){
 if(page==='news'&&installedNotes)return UI.release.news;
 const list=(menu.pages||pageDefaults)[page];
 pageIndex=Math.min(Math.max(0,pageIndex),list.length-1);return list[pageIndex]
}
function changePage(fn,rebuild=true){
 const next=clone(menu.pages||pageDefaults);
 fn(next[page],next[page][pageIndex]);
 if(new TextEncoder().encode(JSON.stringify(next)).length>1000000){hint('No hay espacio para más texto. Acorta una sección.',true);return}
 resetPreview();menu.pages=next;commitMenu(rebuild)
}
function renderPage(){
 if(otherPanels[page]){renderPanel();return}
 if(pickerPages.includes(page)){renderSelection();return}
 if(page==='news'&&UI.release.news){
  if(installedNotes){
   const data=UI.release.news;
   button(tools,'Editar notas del mod…',()=>{installedNotes=false;pageIndex=0;renderMenu()});
   el('div',head,'Versión del juego','over');el('h1',head,data.name);
   el('h3',body,UI.release.header);el('p',body,data.description);
   for(const section of data.sections){el('h3',body,section.name);el('p',body,section.text)}
   drawPage();return
  }
  button(tools,'‹ '+UI.release.version,()=>openPage('news'))
 }
 const list=(menu.pages||pageDefaults)[page],data=pageData();
 const addTitle={news:'Versión',dlc:'Expansión',settings:'Pestaña'}[page];
 button(tools,'+ '+addTitle,()=>changePage(a=>{
  const item={news:{name:'Versión nueva',heading:'¿Qué novedades hay?',description:'',sections:[{name:'Novedades',text:''}]},
   dlc:{name:'Mi expansión',description:'',features:'',action:'Jugar',art:'34853e3d'},settings:{name:'Mi mod',options:[{name:'Opción',value:'Sí'}]}}[page];
  if(page==='news'){a.unshift(item);pageIndex=0}else{a.push(item);pageIndex=a.length-1}
 }),'gold');
 select(tools,list.map((p,i)=>[i,p.name||'Sin nombre']),pageIndex,i=>{pageIndex=+i;renderMenu()});
 for(const [delta,text] of [[-1,'↑'],[1,'↓']]){
  button(tools,text,()=>changePage(a=>{const [r]=a.splice(pageIndex,1);pageIndex+=delta;a.splice(pageIndex,0,r)})).disabled=!list[pageIndex+delta]
 }
 spacer(tools);button(tools,'Restaurar pantalla',()=>changePage(a=>{a.splice(0,a.length,...clone(pageDefaults[page]));pageIndex=0}));
 el('div',head,addTitle+'   ·   '+(pageIndex+1)+' / '+list.length,'over');
 el('h1',head,data.name);
 button(head,'Eliminar',()=>changePage(a=>a.splice(pageIndex,1)),'tiny danger').disabled=list.length===1;
 function input(parent,key,title,lines=1,field,index){
  const box=el('label',parent,title,'muted'),a=el('textarea',box);a.rows=lines;a.maxLength=lines>1?8192:90;
  a.value=(field?data[field][index]:data)[key];
  a.oninput=()=>{
   if(!field&&key==='name'){head.querySelector('h1').textContent=a.value;tools.querySelector('option:checked').textContent=a.value}
   changePage((_,d)=>{(field?d[field][index]:d)[key]=a.value},false)
  }
 }
 input(body,'name',page==='news'?'Nombre de la versión en las notas':'Nombre');
 if(page==='news')input(body,'heading','Título');
 if(page!=='settings')input(body,'description','Descripción',4);
 if(page==='settings'){
  const group=pageDefaults.settings.find(x=>x.name===data.name);
  if(group){
   const missing=group.options.filter(o=>!data.options.some(v=>v.name===o.name));
   if(missing.length)button(body,'Añadir '+missing.length+' opciones originales',()=>changePage((_,d)=>d.options.push(...clone(missing))),'full')
  }
 }
 if(page==='dlc'){
  if(!list.some(x=>x.art==='da62f79f'))button(body,'Añadir pase de temporada',()=>changePage(a=>{a.unshift(clone(pageDefaults.dlc[0]));pageIndex=0}),'full');
  input(body,'features','Características · una por línea',5);input(body,'action','Texto del botón');
  el('h3',body,'Portada');
  select(body,[['','Sin portada'],...[...projectArt,...localArt].map(x=>[x.id,x.name])],data.art,v=>changePage((_,d)=>{d.slot??=d.art;d.art=v})).className='full';
  el('p',body,'Importa un PNG en Proyecto → Activos propios para usarlo aquí. La ficha y su botón son una vista previa.')
 }else{
  const news=page==='news',key=news?'sections':'options';
  data[key].forEach((item,i)=>{
   const panel=block(body,item.name||'Sin título',i===0);
   input(panel,'name','Título',1,key,i);input(panel,news?'text':'value',news?'Contenido':'Valor',news?5:1,key,i);
   button(panel,'Quitar',()=>changePage((_,d)=>d[key].splice(i,1)),'tiny danger')
  });
  button(body,news?'+ Sección':'+ Opción',()=>changePage((_,d)=>d[key].push(news?{name:'Nueva sección',text:''}:{name:'Opción',value:''})),'full')
 }
 el('p',body,page==='settings'?'Ajustes solo de vista previa.':page==='news'?'Se exporta la primera versión sobre el bloque 1.6.0. Las secciones a partir de la cuarta comparten espacio. La versión exterior la decide Frostpunk.':'Se exportan nombre, descripción y características de las fichas originales en español. El pase no tiene características. El botón, el orden, la portada y las fichas nuevas son locales.');
 drawPage()
}
// Reconstruir el panel conservando la posición solo dentro de la misma página.
function editRow(i){
 if(previewOnly()){document.body.classList.remove('wide');renderMenu()}
 const control=body.querySelectorAll('details')[i];
 control.open=true;control.scrollIntoView({block:'nearest'});control.querySelectorAll('textarea')[1].focus()
}
function pagePanel(scene,cls,title){
 const p=el('div',scene,null,'pagePanel '+cls);
 el('h2',p,title);return p
}
function backButton(p,text=menuText['Buttons/Back']){
 button(p,text,returnMenu,'return')
}
function ornament(p){
 const bar=el('div',p,null,'flourish');
 tile(bar,'Textures/96e1329a',1,0,2,2,'victorian')
}
function pagesBar(parent,list){
 const bar=el('div',parent,null,'pageTabs');
 list.forEach((x,i)=>{
  const b=button(bar,x.name||'Sin nombre',()=>openPage(page,i),i===pageIndex?'active':'');
  if(x.art==='da62f79f'){
   b.classList.add('season');el('small',b,'Vista previa');
   b.title='La licencia se comprueba en Steam'
  }
 });
 const current=bar.children[pageIndex];
 bar.scrollTop=current.offsetTop+current.offsetHeight/2-bar.clientHeight/2;
 bar.scrollLeft=current.offsetLeft+current.offsetWidth/2-bar.clientWidth/2;
 return bar
}
function scrollControls(p,list){
 const rail=el('div',p,null,'scrollRail');
 const step=dir=>{list.scrollBy(0,dir*list.clientHeight*.65);sync()};
 for(const dir of [-1,1]){
  const b=button(rail,'',()=>step(dir),dir<0?'up':'down');
  b.setAttribute('aria-label',dir<0?'Subir':'Bajar')
 }
 const track=el('div',rail,null,'track'),thumb=el('div',track,null,'thumb');
 let grab=null;
 function sync(){
  const max=list.scrollHeight-list.clientHeight;
  rail.hidden=max<=1;
  if(rail.hidden)return;
  thumb.style.height=Math.max(26,track.clientHeight*list.clientHeight/list.scrollHeight)+'px';
  thumb.style.top=(track.clientHeight-thumb.offsetHeight)*list.scrollTop/max+'px'
 }
 function drag(e){
  const r=track.getBoundingClientRect();
  const t=((e.clientY-r.top)*track.clientHeight/r.height-grab)/(track.clientHeight-thumb.offsetHeight);
  list.scrollTop=t*(list.scrollHeight-list.clientHeight);sync()
 }
 track.onpointerdown=e=>{
  if(e.button!==0)return;
  grab=e.target===thumb?e.offsetY:thumb.offsetHeight/2;track.setPointerCapture(e.pointerId);drag(e)
 };
 track.onpointermove=e=>{if(grab!==null&&track.hasPointerCapture(e.pointerId))drag(e)};
 track.onlostpointercapture=()=>grab=null;
 list.onscroll=sync;list.tabIndex=0;sync();
 p.onwheel=e=>{if(!e.target.closest('.pageScroll,.pageTabs,h2')){e.preventDefault();list.scrollBy(0,e.deltaY)}}
}
function newsPanel(scene,data){
 const p=pagePanel(scene,'patch',data.heading),list=el('div',p,null,'pageScroll');
 if(installedNotes){
  el('small',list,data.name,'patchNumber');
  el('div',list,UI.release.header,'newsHeading');
  const cover=el('img',list,null,'patchArt');cover.src='Textures/'+UI.release.art+'.png';cover.alt=UI.release.header;
 }else if(data.name===pageDefaults.news[0].name){
  const nodes=UI.panels.faae2b7c.nodes;
  el('small',list,nodes.find(n=>n.path.endsWith('PATCHNOTES_1.6.0/VERSION_TEXT')).text,'patchNumber');
  el('div',list,menuText.NewScenarioHeader,'newsHeading');
  const cover=el('img',list,null,'patchArt');cover.src='Patch.png';cover.alt='';
  el('h4',list,menuText.Patch_1_6_notes_0_name);
 }else el('small',list,data.name,'patchNumber');
 el('p',list,data.description,'intro');
 data.sections.forEach((s,i)=>{
  if(installedNotes||previewOnly())el('div',list,s.name,'newsHeading');
  else button(list,s.name,()=>editRow(i),'newsHeading').title='Editar sección';
  el('p',list,s.text.replace(/^• /gm,'♦ '));
 });
 const dlc=(menu.pages||pageDefaults).dlc,index=dlc.findIndex(x=>x.art==='f55b20b6');
 if(installedNotes)button(list,menuText.FullPatchNotesButton,()=>{
  const dialog=$('#storeDialog'),link=dialog.querySelector('a');
  dialog.querySelector('h2').textContent=data.name;
  dialog.querySelector('p').textContent='Consulta las notas completas del parche en Steam.';
  link.hidden=false;link.href=UI.release.link;
  dialog.querySelector('button').onclick=link.onclick=()=>dialog.close();dialog.showModal()
 },'store');
 else if(index>=0&&data.name===pageDefaults.news[0].name)
  button(list,menuText['DownloadableContent/OpenDLCMenu'],()=>openPage('dlc',index),'store');
 ornament(p);backButton(p,menuText.Continue);scrollControls(p,list)
}
function expansionPanels(scene,data,entries){
 const p=pagePanel(scene,'expansion',data.name),list=el('div',p,null,'pageScroll');
 const cover=[...localArt,...projectArt].find(x=>x.id===data.art);
 if(cover&&data.art==='da62f79f'){
  const seal=el('div',list,null,'seal');
  for(const id of ['da62f79f','551e8730','a8622410','46f793ef','c6dddcd5','08314754']){
   const layer=el('img',seal);layer.alt='';layer.src='cover-'+id+'.png'
  }
 }else if(cover){
  const img=el('img',list,null,'bannerArt');
  const native=['f1e73ccd','251f9d26','f55b20b6'].includes(data.art);
  img.src=native?'banner-'+data.art+'.png':cover.url;
  if(!native)img.classList.add('customArt');
  img.alt=data.name;ornament(list)
 }
 el('p',list,data.description);
 if(data.features.trim()){
  el('h4',list,menuText['DownloadableContent/FeaturesHeader']);el('p',list,data.features,'features')
 }
 if(data.action)button(list,data.action,()=>{
  if(!previewOnly()){const a=body.querySelectorAll('textarea')[3];a.focus();a.select()}
  else{
   const dialog=$('#storeDialog'),link=dialog.querySelector('a');
   const original=pageDefaults.dlc.find(d=>d.name===data.name&&d.action===data.action&&d.art===data.art);
   dialog.querySelector('h2').textContent=data.name;
   dialog.querySelector('p').textContent=original?'Puedes consultar la ficha de esta expansión en tu navegador.':'Vista previa de «'+data.action+'». Esta ficha personalizada no tiene un enlace externo.';
   link.hidden=!original;
   if(original)link.href=UI.store[original.art];else link.removeAttribute('href');
   dialog.querySelector('button').onclick=()=>dialog.close();
   link.onclick=()=>dialog.close();dialog.showModal()
  }
 },'store');
 const right=pagePanel(scene,'expansionList',menuText['DownloadableContent/DLCHeader']);
 pagesBar(right,entries);backButton(right);scrollControls(p,list)
}
function drawPage(){
 if(otherPanels[page]){drawPanel();return}
 if(pickerPages.includes(page)){drawSelection();return}
 const scroll=$('.pageScroll')?.scrollTop||0;
 const {scene}=menuScene(),data=pageData(),pages=menu.pages||pageDefaults;
 if(page==='news')newsPanel(scene,data);
 else if(page==='dlc')expansionPanels(scene,data,pages.dlc);
 else settingsPanel(scene,data,pages.settings);
 const list=$('.pageScroll');list.scrollTop=scroll;list.onscroll();
 for(const b of scene.querySelectorAll('.store')){b.prepend(el('span'));el('span',b)}
 hint(page==='settings'?(pending.size?'Cambios pendientes. Aplicar los guarda en el diseño. Volver los descarta.':'Ajustes de la vista previa · Las preferencias del juego permanecen intactas.'):
  page==='dlc'?'Vista previa local · El estado del pase es simulado. Recorrer permite consultar las fichas de Steam.':
  installedNotes?'Notas de la instalación · Continuar para regresar al menú.':previewOnly()?'Continuar o Esc para regresar al menú.':'Pulsa un encabezado para editar la sección.')
}

// Aplicar agrupa los cambios de las cuatro pestañas en una sola entrada de historial.
function settingValue(o){return pending.get(o)??o.value}
function stageSetting(o,value){
 if(value===o.value)pending.delete(o);else pending.set(o,value)
}
function ruleFor(o){
 if(Object.hasOwn(UI.rules,o.name)&&!/^\d+\s*%$/.test(o.value))return UI.rules[o.name];
 if(['Sí','No'].includes(o.value))return {choices:['No','Sí']};
 if(/^\d+\s*%$/.test(o.value))return {choices:Array.from({length:21},(_,i)=>i*5+' %')};
 return {}
}
function applySettings(groups){
 changePage(next=>groups.forEach((g,i)=>g.options.forEach((o,j)=>{
  if(pending.has(o))next[i].options[j].value=pending.get(o)
 })));
 if(!pending.size)hint('Ajustes aplicados al diseño local. Puedes deshacerlos.')
}
function keySlots(o){
 const [a,b]=settingValue(o).split(/\s+\/\s+/);
 return [a||menuText['Settings/KeyNotSet'],b||menuText['Settings/KeyNotSet']]
}
function captureSlot(o,j){
 if(listening)listening.node.textContent=keySlots(listening.o)[listening.j];
 const node=document.activeElement;
 listening={o,j,node};node.textContent='…';
 hint('Pulsa una tecla. Esc cancela la asignación y Retroceso la borra.')
}
document.addEventListener('keydown',e=>{
 if(!listening||kind!=='menu'||page!=='settings'||$('dialog[open]')||e.metaKey||e.ctrlKey)return;
 const {o,j,node}=listening;
 if(node!==document.activeElement||!node.isConnected){listening=null;return}
 e.preventDefault();e.stopImmediatePropagation();
 if(e.repeat)return;
 const slots=keySlots(o),empty=menuText['Settings/KeyNotSet'];
 if(e.key!=='Escape'){
  const hardware={ArrowUp:'Up Arrow',ArrowDown:'Down Arrow',ArrowLeft:'Left Arrow',ArrowRight:'Right Arrow',
   PageUp:'Page Up',PageDown:'Page Down',' ':'Space',Alt:e.location===2?'Right Alt':'Left Alt',Shift:e.location===2?'Right Shift':'Left Shift'};
  const key=/^Numpad\d$/.test(e.code)?'Numpad '+e.code.slice(-1):hardware[e.key]||e.key;
  const name=key==='Backspace'?empty:UI.hardware[key]||(key.length===1?key.toUpperCase():key);
  if(name!==empty&&pageData().options.some(item=>ruleFor(item).binding&&keySlots(item).some((v,n)=>v===name&&(o!==item||n!==j)))){
   hint('Esta tecla ya está asignada. Elige otra o pulsa Esc.',true);return
  }
  slots[j]=name;stageSetting(o,slots[1]===empty?slots[0]:slots.join(' / '))
 }
 listening=null;drawPage()
},true);
function settingsPanel(scene,data,groups){
 const p=pagePanel(scene,'preferences',menuText['MainPanel/Settings']);
 const tabs=pagesBar(p,groups);
 const active=tabs.children[pageIndex];
 const underline=el('div',p,null,'tabUnderline');
 tabs.onscroll=()=>underline.style.backgroundPosition=(active.offsetLeft+active.offsetWidth/2-tabs.scrollLeft-512)+'px 0';
 tabs.onscroll();
 const list=el('div',p,null,'pageScroll');
 const defaults=pageDefaults.settings.find(x=>x.name===data.name);
 const controls=data.options.some(o=>ruleFor(o).binding);
 p.classList.toggle('bindings',controls);
 data.options.forEach((o,i)=>{
  const rule=ruleFor(o),value=settingValue(o),line=el('div',list,null,'option');
  line.classList.toggle('pending',pending.has(o));
  line.classList.toggle('detail',!!rule.detail);
  const title=button(line,o.name,()=>{
   if(!previewOnly())editRow(i);
   else (line.querySelector('.next,.key,.settingValue'))?.click()
  },'settingName');
  title.title=(previewOnly()?'Cambiar ':'Editar ')+o.name;
  if(rule.binding){
   const slots=el('div',line,null,'keys');
   keySlots(o).forEach((key,j)=>{
    if(j)el('span',slots,'/');
    const b=button(slots,key,()=>{b.focus();captureSlot(o,j)},'key');
    b.onblur=()=>{if(listening?.node===b){listening=null;b.textContent=key}};
    b.title=o.name+' · '+(j+1)
   });
   return
  }
  if(!rule.choices){button(line,value,()=>editRow(i),'settingValue');return}
  const mute=' · '+menuText['Settings/Volume/Mute'];
  const muted=rule.audio&&value.endsWith(mute);
  const current=muted?value.slice(0,-mute.length):value;
  const choices=rule.choices;
  function cycle(dir){
   const index=choices.indexOf(current);
   const next=index<0?0:rule.audio?Math.min(10,Math.max(0,index+dir)):(index+dir+choices.length)%choices.length;
   stageSetting(o,choices[next]+(muted?mute:''));
   for(const other of data.options){
    const r=ruleFor(other);
    if(rule.quality&&r.detail&&r.levels[next])stageSetting(other,r.levels[next]);
    if(rule.detail&&r.quality)stageSetting(other,menuText['Settings/Custom'])
   }
   const focus=document.activeElement.className;
   drawPage();
   if(['prev','next','settingValue'].includes(focus))document.querySelectorAll('.option')[i]?.querySelector('.'+focus)?.focus({preventScroll:true})
  }
  const slider=el('div',line,null,'settingSlider');
  function arrow(dir,cls){
   const b=button(slider,'',()=>cycle(dir),cls);
   b.setAttribute('aria-label',(dir<0?'Anterior · ':'Siguiente · ')+o.name)
  }
  arrow(-1,'prev');button(slider,current,()=>cycle(1),'settingValue');arrow(1,'next');
  if(rule.audio){
   const toggle=button(list,'',()=>{stageSetting(o,muted?current:current+mute);drawPage()},'mute');
   toggle.setAttribute('aria-pressed',String(muted));
   el('span',toggle,menuText['Settings/Volume/GroupDisable'].replace('{SettingName}',o.name));
   el('span',toggle,menuText['Settings/Volume/Mute']+(muted?'  ☑':'  ☐'))
  }
 });
 if(controls)button(p,menuText['Buttons/RestoreDefaults'],()=>{
  for(const o of data.options){
   const original=defaults?.options.find(x=>x.name===o.name);
   if(original&&ruleFor(o).binding)stageSetting(o,original.value)
  }
  drawPage()
 },'resetKeys');
 const actions=el('div',p,null,'settingActions');
 button(actions,menuText['Buttons/Apply'],()=>applySettings(groups),'apply').disabled=!pending.size;
 backButton(actions);scrollControls(p,list)
}
