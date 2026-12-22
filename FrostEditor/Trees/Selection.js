'use strict';
// Los textos pertenecen al proyecto. La dificultad y las opciones de la partida son una simulación.
const routes={SCENARIO_BUTTON:'stories',ENDLESS_BUTTON:'modes',SETTINGS_BUTTON:'settings',DLC_BUTTON:'dlc'};
const pickerPages=['stories','story','modes','maps','difficulty','storyOptions'];
const selection=UI.selection;
const levelNames=['Easy','Medium','Hard','Very Hard'].map(k=>menuText['ScenariosPanel/Difficulty/Levels/'+k]);
let modeIndex=0,storyIndex=0;
const mapIndexes=[0,0,0],trials=new Map();
function captionFor(key){return menu.labels?.[key]??selection.texts[key]??selection.preview?.[key]}
function returnMenu(){
 if((otherPanels[page]||page==='settings')&&panelParent==='pause'){visitPanel('pause');return}
 if(page==='maps')openPage('modes',modeIndex);
 else if(page==='difficulty')openPage('maps',mapIndexes[modeIndex]);
 else if(page==='storyOptions')openPage('story',storyIndex);
 else if(page==='story')openPage('stories',storyIndex);
 else openPage('main')
}
function bindRoute(item,target){
 if(item.target)menu.items.find(x=>x.id===item.target).visible=item.previous!==false;
 delete item.previous;delete item.target;
 if(target){
  const original=menu.items.find(x=>x.id===target);
  item.target=target;item.previous=original.visible;original.visible=false;item.visible=true
 }
}
function routePanel(item,original){
 if(!original){
  const options=Object.keys(routes).filter(k=>!menu.items.some(x=>x!==item&&x.target===k));
  select(line(body,'Acción'),[['','Solo rótulo'],...options.map(k=>[k,UI.buttons.find(b=>b.id===k).label])],
   item.target||'',v=>{bindRoute(item,v);commitMenu()});
  el('p',body,item.target?'Este botón ocupa el lugar del original y conserva su acción.':'Sin acción de juego. Elige un destino para trasladar aquí su botón original.')
 }
 const key=previewRoutes[item.target||item.id];
 if(key)button(body,otherPanels[key]?'Ver pantalla →':'Editar esta pantalla →',()=>visitPanel(key),'full')
}
function setCaption(key,value){
 if(value===selection.texts[key]){
  if(menu.labels){delete menu.labels[key];if(!Object.keys(menu.labels).length)delete menu.labels}
 }else (menu.labels??={})[key]=value;
}
function selectionField(parent,key,title,rows=1){
 const box=el('label',parent,title,'muted'),input=el('textarea',box);
 input.rows=rows;input.maxLength=rows===1?80:1500;input.value=captionFor(key);
 input.oninput=()=>{
  setCaption(key,input.value);
  if(key===selectedCard().name){
   $('aside h1').textContent=input.value;
   const option=$('#tools select option:checked');if(option)option.textContent=input.value
  }
  commitMenu(false)
 };
 input.onchange=()=>{if(!input.value.trim()){setCaption(key,selection.texts[key]);commitMenu()}};
}
function selectionList(){
 if(page==='modes')return selection.modes;
 return page.startsWith('stor')?selection.stories:selection.modes[modeIndex].maps
}
function selectedCard(){return selectionList()[pageIndex]}
function trial(){
 const story=page.startsWith('stor'),mode=selection.modes[modeIndex];
 const index=story?'s'+storyIndex:'m'+modeIndex+':'+pageIndex;
 const sliders=story?selection.stories[storyIndex].sliders:mode.sliders;
 if(!trials.has(index))trials.set(index,{levels:sliders.map(()=>1),flags:story?[false]:mode.switches.map(x=>x.enabled),active:0});
 return {sliders,state:trials.get(index),index,story,mode}
}
function renderSelection(){
 const list=selectionList(),card=selectedCard(),options=page==='difficulty'||page==='storyOptions';
 if(page==='modes')modeIndex=pageIndex;
 if(page.startsWith('stor'))storyIndex=pageIndex;
 if(page==='maps'||page==='difficulty')mapIndexes[modeIndex]=pageIndex;
 button(tools,'‹ Volver',returnMenu);
 select(tools,list.map((v,i)=>[i,captionFor(v.name)]),pageIndex,i=>openPage(page,+i));
 if(page==='modes')button(tools,'Ver mapas →',()=>openPage('maps',mapIndexes[modeIndex]),'gold');
 if(page==='stories')button(tools,'Ver escenario →',()=>openPage('story',storyIndex),'gold');
 if(page==='maps'||page==='story')button(tools,'Personalizar',()=>openPage(page==='maps'?'difficulty':'storyOptions',pageIndex),'gold');
 spacer(tools);
 el('div',head,(page==='maps'||page==='difficulty'?captionFor(selection.modes[modeIndex].name):screens[page]||'Campaña')+'   ·   '+(pageIndex+1)+' / '+list.length,'over');
 el('h1',head,captionFor(card.name));
 const keys=[];
 function field(parent,key,label,n){keys.push(key);selectionField(parent,key,label,n)}
 if(!options){
  field(body,card.name,'Nombre');
  if(card.subtitle)field(body,card.subtitle,'Subtítulo');
  field(body,card.description,'Descripción',6);
  if(card.info)field(body,card.info,'Detalles del mapa',5);
  el('p',body,'El ZIP incluye los textos modificados en español. La escena y los requisitos de acceso se mantienen.')
 }else{
  const {sliders,state,story}=trial();
  el('p',body,'Los textos se comparten entre las fichas que usan la misma clave. Los niveles y las casillas solo sirven para probar la vista.');
  sliders.forEach((s,i)=>{
   const panel=block(body,captionFor(s.name),i===state.active);
   if(selection.preview?.[s.name]){el('p',panel,'Textos originales del clima. Ajusta el nivel en la vista previa.');return}
   field(panel,s.name,'Nombre del control');
   s.levels.forEach((k,j)=>field(panel,k,levelNames[j],3))
  });
  if(!story)for(const option of selection.modes[modeIndex].switches){
   const panel=block(body,captionFor(option.name));field(panel,option.name,'Nombre');field(panel,option.description,'Descripción',3)
  }
 }
 button(tools,'Restaurar textos',()=>{for(const key of keys)setCaption(key,selection.texts[key]);commitMenu()});
 drawSelection()
}
function drawSelection(){
 const {scene}=menuScene(),list=selectionList(),card=selectedCard();
 const stage=el('div',scene,null,'chooser selector');
 function back(parent){button(parent,menuText['Buttons/Back'],returnMenu,'goBack')}
 if(page==='modes'){
  el('h2',stage,menuText['EndlessMode/EndlessMode']);
  const grid=el('div',stage,null,'modeDeck');
  list.forEach((row,i)=>{
   const b=button(grid,'',()=>{modeIndex=i;openPage('maps',mapIndexes[i])},'modeCard');
   const art=el('span',b,null,'modeArt');
   art.style.backgroundImage='url(Textures/'+row.picture+'.png)';
   b.onmouseenter=b.onfocus=()=>{for(const c of grid.children)c.classList.toggle('selected',c===b)};
   b.classList.toggle('selected',i===pageIndex);
   el('strong',b,captionFor(row.name));el('small',b,captionFor(row.subtitle));
   el('p',b,captionFor(row.description))
  });
  back(stage);
  hint('Pasa el puntero por la ciudad y elige un modo. Para editar su texto, usa el selector superior.');return
 }
 const {story,mode,state}=trial();
 const options=page==='difficulty'||page==='storyOptions';
 if(page!=='stories'){
  const art=el('div',stage,null,'scenery');
  art.style.backgroundImage='url('+card.art+'.png)'
 }
 const panel=el('div',stage,null,'choiceInfo');
 const heading=el('h2',panel,menuText[story?'MainPanel/Scenarios':'EndlessMode/EndlessMode'],'choiceHeader');
 if(!story)el('strong',heading,captionFor(mode.name));
 const foot=el('div',panel,null,'choiceFooter');
 button(foot,menuText['Buttons/Start'],()=>{
  if(page==='stories'){openPage('story',storyIndex);return}
  hint('Vista previa · '+captionFor(card.name)+' · '+(story&&state.flags[0]?menuText.Iron_man_mode_name:trial().sliders.map((s,i)=>captionFor(s.name)+': '+levelNames[state.levels[i]]).join(' · '))+'. No se inicia una partida.')
 },'startTrial');
 back(foot);
 if(page==='stories'){
  const entries=el('div',panel,null,'scenarioList');
  list.forEach((row,i)=>{
   const b=button(entries,captionFor(row.name),()=>openPage('story',i),i===storyIndex?'current':'');
   if(row.main)el('small',b,menuText['ScenariosPanel/MainStory'])
  });
  hint('Elige un escenario para ver su ilustración, descripción y ajustes.');return
 }
 if(options){drawDifficulty(panel);return}
 const dots=el('div',panel,null,'choiceDots');
 list.forEach((x,i)=>{const b=button(dots,'',()=>openPage(page,i),i===pageIndex?'current':'');b.title=captionFor(x.name);b.setAttribute('aria-label',b.title)});
 const bar=el('div',panel,null,'choiceName');
 const slide=d=>openPage(page,(pageIndex+list.length+d)%list.length);
 button(bar,'‹',()=>slide(-1)).ariaLabel='Anterior';
 el('h2',bar,captionFor(card.name));
 button(bar,'›',()=>slide(1)).ariaLabel='Siguiente';
 const desc=el('div',panel,null,'synopsis');
 el('p',desc,captionFor(card.description));
 if(card.info){el('small',desc,menuText['EndlessMode/MapInfo']);el('p',desc,captionFor(card.info),'mapInfo')}
 const next=button(panel,menuText[story?'Buttons/CustomizeScenario':'EndlessMode/Customise'],()=>openPage(story?'storyOptions':'difficulty',pageIndex),'nextStage');
 if(story){
  const toggle=line(panel,menuText.Iron_man_mode_name);toggle.classList.add('survival');
  const box=el('input',toggle);box.type='checkbox';box.checked=state.flags[0];
  const info=el('p',panel,menuText.Iron_man_mode_description,'ironTip');
  function update(){next.disabled=state.flags[0]=box.checked;info.hidden=!box.checked}
  box.onchange=update;update();toggle.title=menuText.Iron_man_mode_description
 }
 hint('Usa las flechas o los puntos para cambiar de ficha. Comenzar solo simula la selección en el editor.')
}
function drawDifficulty(panel){
 const {sliders,state,index,story,mode}=trial();
 const help=el('div',panel,null,'levelTip');
 const name=el('b',help),tip=el('p',help);
 function describe(title,text){name.textContent=title;tip.textContent=text;help.scrollTop=0}
 const group=el('div',panel,null,'challenges');
 const scale=el('div',group,null,'levelScale');
 levelNames.forEach(x=>el('span',scale,x));
 const controls=[];
 function sync(){
  for(const {i,range,area} of controls){
   const mixed=i<0&&!state.levels.every(v=>v===state.levels[0]);
   const value=state.levels[Math.max(0,i)];
   range.value=value;range.setAttribute('aria-valuetext',mixed?'Personalizada':levelNames[value]);
   area.classList.toggle('mixed',mixed)
  }
 }
 function slider(row,i){
  const area=el('div',group,null,i<0?'globalLevel':'challenge');
  const title=i<0?menuText['ScenariosPanel/ScenarioDifficulty']:captionFor(row.name);
  el('span',area,title);
  function show(){
   if(i<0)describe(title,new Set(state.levels).size===1?levelNames[state.levels[0]]:'Personalizada');
   else {state.active=i;const v=state.levels[i];describe(title+' · '+levelNames[v],captionFor(row.levels[v]))}
  }
  function set(value){
   value=Math.min(3,Math.max(0,value));
   if(i<0)state.levels.fill(value);else state.levels[i]=value;
   sync();show()
  }
  button(area,'‹',()=>set(+range.value-1)).ariaLabel='Reducir '+title;
  const range=el('input',area);range.type='range';range.min=0;range.max=3;range.step=1;
  range.setAttribute('aria-label',title);range.oninput=()=>set(+range.value);
  button(area,'›',()=>set(+range.value+1)).ariaLabel='Aumentar '+title;
  area.onmouseenter=range.onfocus=show;
  controls.push({i,range,area})
 }
 if(story)slider(null,-1);
 sliders.forEach(slider);sync();
 if(!story){
  const boxes=mode.switches.map((x,i)=>{
   const label=line(group,captionFor(x.name)),box=el('input',label);box.type='checkbox';box.checked=state.flags[i];
   const show=()=>describe(captionFor(x.name),captionFor(x.description));
   label.onmouseenter=box.onfocus=show;
   box.onchange=()=>{
    state.flags[i]=box.checked;
    if(box.checked&&x.requires!==null)state.flags[x.requires]=true;
    if(!box.checked)mode.switches.forEach((other,j)=>{if(other.requires===i)state.flags[j]=false});
    boxes.forEach((control,j)=>control.checked=state.flags[j]);show()
   };
   return box
  });
  if(mode.disclaimer)el('p',group,menuText['EndlessMode/Serenity_Disclaimer_Warning']+' '+menuText['EndlessMode/Serenity_Disclaimer'],'disclaimer')
 }
 const row=sliders[state.active],level=state.levels[state.active];
 describe(captionFor(row.name)+' · '+levelNames[level],captionFor(row.levels[level]));
 button(panel,menuText['Buttons/RestoreDefaults'],()=>{trials.delete(index);drawSelection()},'resetTrial');
 hint('Vista previa de dificultad · '+captionFor(selectedCard().name)+' · No cambia la partida ni los ajustes del juego.')
}

// Pantallas sin proveedor de partida. Las muestras solo existen durante la visita.
const otherPanels={
 start:['Inicio','1ecf0428'],pause:['Pausa','ad64cd45'],load:['Cargar partida','0f050e10'],
 save:['Guardar partida','0ea7bb7f'],credits:['Créditos','db9b7924']
};
const previewRoutes={...routes,NEWGAME_BUTTON:'stories',CREDITS_BUTTON:'credits',LOADGAME_BUTTON:'load'};
let panelParent='main',sampleSlot=0;
function visitPanel(k,parent='main'){
 panelParent=parent;sampleSlot=0;openPage(k)
}
function renderPanel(){
 const [title,key]=otherPanels[page];
 const panel=UI.panels[key];
 button(tools,'‹ Volver',returnMenu);
 select(tools,Object.entries(otherPanels).map(([id,[label]])=>[id,label]),page,k=>visitPanel(k));
 el('div',head,'Vista previa · '+panel.nodes.length+' controles','over');
 el('h1',head,title);
 el('p',body,'El contenido dinámico es de ejemplo. Estas pantallas no modifican partidas, créditos ni opciones del juego.','muted');
 button(body,'Ver plantilla',recipes,'full');
 const details=block(body,'Controles de la plantilla',true);
 for(const n of panel.nodes.filter(n=>n.text?.startsWith('UI/Menu/'))){
  el('p',details,menuText[n.text.slice(8)]||n.text.slice(8),'code')
 }
 drawPanel()
}
function drawPanel(){
 const {scene}=menuScene(),[title,key]=otherPanels[page];
 const stage=el('div',scene,null,'chooser');
 const panel=pagePanel(stage,'auxiliary',title);
 const list=el('div',panel,null,'auxList');
 if(page==='pause'){
  const dest={SaveGame:'save',LoadGame:'load',Settings:'settings'};
  for(const n of UI.panels[key].nodes.filter(x=>x.text?.startsWith('UI/Menu/MainPanel/'))){
   const code=n.text.split('/').pop();
   const b=button(list,menuText['MainPanel/'+code],()=>{
    if(dest[code])visitPanel(dest[code],'pause');else returnMenu()
   });
   b.disabled=!dest[code]&&code!=='Resume'
  }
 }else if(page==='start'){
  el('strong',list,'Frostpunk');button(list,menuText['MainPanel/PressStart'],returnMenu)
 }else if(page==='credits'){
  el('strong',list,UI.panels['7314271c'].nodes.find(n=>n.path.endsWith('/TITLE')).text);
  el('p',list,'11 bit studios');el('small',list,'Muestra de créditos')
 }else{
  for(const [i,row] of selection.stories.slice(0,3).entries()){
   const b=button(list,'',()=>{sampleSlot=i;drawPanel()},i===sampleSlot?'sample selected':'sample');
   el('span',b,captionFor(row.name));el('small',b,'Ejemplo '+(i+1))
  }
  const actions=el('div',list,null,'row');
  for(const k of [page==='save'?'Save':'Load','Delete'])button(actions,menuText['Buttons/'+k],()=>{}).disabled=true
 }
 button(panel,menuText['Buttons/Back'],returnMenu,'return');
 hint('Vista previa · Los ejemplos no leen, guardan ni eliminan partidas.')
}
