'use strict';
const commonEffects=new Map();
for(const e of catalog.effect){
 const match=/^GOLD \[Common\] (Hope|Discontent) (rise|fall) - (slightly|moderately|greatly)$/i.exec(e.name.trim());
 if(match)commonEffects.set(e.id,(match[1]==='Hope'?'Esperanza':'Descontento')+(match[2]==='rise'?' ↑ ':' ↓ ')+({slightly:'leve',moderately:'moderado',greatly:'intenso'}[match[3]]))
}
let storyFilter='',showTechnical=false,storyOffset=0,answer=0;
const storyPage=10;
const triggerText={
 GameStarted:'Al empezar la partida',Time:'En una fecha concreta',Periodic:'A intervalos',RandomTimeOfDay:'A una hora aleatoria',
 PriorityGroup:'Por prioridad',BuildingActivation:'Al activar un edificio',SequenceSignal:'Durante una secuencia',
 QuestFinished:'Al terminar una misión',QuestStarted:'Al iniciar una misión',WeatherChanged:'Al cambiar el tiempo',
 BuildingWork:'Durante el trabajo',SettlementImprovementAdded:'Al mejorar un asentamiento',
 GeneratorConstructionProgress:'Al construir el generador',ResourceSourceDepleted:'Al agotar un depósito',
 SurvivorGroupReachedCity:'Al llegar supervivientes',AgentLost:'Al perder a un habitante',
 ResourceAmountChanged:'Al cambiar las reservas',TechnologyResearch:'Al investigar una tecnología',ConsoleCommand:'Por consola'
};
function when(t){
 if(t.moment?.time){const m=t.moment;return 'Día '+m.day+' · '+[m.time.hour,m.time.minute].map(n=>String(n).padStart(2,'0')).join(':')}
 const key=t.kind.replace(/^Frostpunk|EventTrigger$/g,'');return triggerText[key]||label(key)
}
function technical(r){
 return r.enabled===false||/debug|forart|backup|unused|not used|\btest\b|\[temp folder\]|^utility|^sequence|^achivments|timelapse/i.test(dir(r)[0]+' '+r.name+' '+display(r.display))||
   r.triggers?.some(t=>t.kind==='FrostpunkConsoleCommandEventTrigger')
}
function decisions(r){
 const ids=new Set();
 function find(v){
  if(v&&typeof v==='object'){
   if(v.dilemma&&type(v.dilemma)==='dilemma')ids.add(v.dilemma);
   for(const child of Object.values(v))find(child)
  }
 }
 find(r.effects);return [...ids].map(row)
}
function words(t){return String(t||'').replace(/\|[^|]*\|/g,'').trim()}
function storyTitle(r){
 const t=r.triggers?decisions(r)[0]:r;
 const label=words(title(t||r));
 return !label||label.startsWith('@')?r.name:label.replace(/^(?:\[[^\]]+\]\s*|[A-Z]:\s*)+/,'')
}
function stories(){
 const q=norm(query),scope=campaigns.find(x=>x.id===storyFilter);
 const rows=all(kind).filter(r=>{
  if(world==='mine')return changes.has(r.id);
  if(!showTechnical&&technical(r))return false;
  if(world!=='all'&&dir(r)[1]!== (world==='world'))return false;
  if(scope&&!scope.directories.includes(dir(r)[2]))return false;
  return true
 }).filter(r=>!q||norm([r.name,r.id,dir(r)[0],storyTitle(r),display(r.description),...(r.triggers||[]).map(when)].join(' ')).includes(q));
 function score(r){return changes.has(r.id)?0:r.triggers?(decisions(r).length?1:2):DATA.art[r.foreground?.texture]?1:2}
 const buckets=[[],[],[]];for(const r of rows)buckets[score(r)].push(r);
 return buckets.flat()
}
function switchStories(k,w){
 kind=k;world=w;storyOffset=answer=0;selected=null;storyFilter=query='';render()
}
function storyTools(){
 for(const [key,name] of [['city','Ciudad'],['world','Frostland'],['all','Todos'],['mine','Mis cambios']])
  button(nav,name,()=>switchStories(kind,key),world===key?'active':'');
 if(world!=='mine'){
  if(kind==='event')select(nav,[['','Todas las carpetas'],...campaigns.map(x=>[x.id,x.name])],storyFilter,v=>{storyFilter=v;selected=null;render()}).title='Carpetas vinculadas por el escenario';
  button($('#actions'),showTechnical?'Ocultar técnicos':'Ver técnicos',()=>{showTechnical=!showTechnical;selected=null;render()},showTechnical?'active':'')
 }
 for(const k of ['event','dilemma'])button(tools,titles[k]+'s',()=>switchStories(k,world),kind===k?'active':'');
 const input=el('input',tools);input.type='search';input.placeholder='Buscar en historias…';input.value=query;
 input.oninput=()=>{query=input.value;answer=storyOffset=0;selected=visible()[0]?.id;draw();inspect()};
 spacer(tools);
 button(tools,'Usar plantilla',()=>chooseRow(kind,create,visible())).disabled=!visible().length;
 button(tools,kind==='event'?'+ Crear evento':'+ Crear dilema',()=>kind==='event'?eventWizard():newStory(),'gold')
}
function eventWizard(){
 const dlg=$('dialog'),out=$('#results'),q=$('#query');q.hidden=true;dlg.onclose=()=>{q.hidden=false;dlg.onclose=null};
 $('#close').onclick=()=>dlg.close();out.replaceChildren();
 el('h1',out,'Crear un evento');
 el('p',out,'Elige una campaña. El evento abrirá un nuevo dilema con dos respuestas. Puedes cambiar la hora y añadir consecuencias después.');
 const options=campaigns.map(x=>[x.id,x.name]),scope=select(line(out,'Campaña'),options,storyFilter||campaigns[0].id,()=>{});
 const name=el('input',line(out,'Título'));name.value='Una petición de ayuda';name.maxLength=80;
 const day=el('input',line(out,'Día'));day.type='number';day.min=1;day.max=999;day.value=2;
 const hour=el('input',line(out,'Hora'));hour.type='time';hour.value='08:00';
 button(out,'Crear evento y dilema',()=>{
  if(!day.value||!day.reportValidity()||!hour.value||!name.value.trim())return;
  const [h,m]=hour.value.split(':').map(Number);
  dlg.close();newStory(scope.value,name.value.trim(),{day:+day.value,time:{hour:h,minute:m}})
 },'full gold');dlg.showModal();name.select()
}
function blankChoice(index){
 const seed=row('ae5cb5dd8ece8a9dba4f1ce32bfb22e1');
 return {...clone(seed.choices[0]),id:uid(),name:'Answer_'+uid().slice(0,8),default:index===0,text:{$text:['Aceptamos','No podemos ayudar'][index]||'Nueva respuesta'}}
}
function newStory(scope,name='Una petición de ayuda',moment){
 const id=uid(),eid=uid();
 const decision={id,type:'dilemma',copy:'ae5cb5dd8ece8a9dba4f1ce32bfb22e1',set:{
  name:'Story_'+id.slice(0,10),display:{$text:name},subtitle:{$text:''},description:{$text:'Un grupo de vecinos pide ayuda a la ciudad. ¿Cómo respondemos?'},
  choices:[blankChoice(0),blankChoice(1)],foreground:{...clone(catalog.dilemma[0].foreground),texture:null}
 }};
 if(scope){
  const scenario=campaigns.find(s=>s.id===scope);
  const candidates=catalog.event.filter(r=>scenario.directories.includes(dir(r)[2])&&!technical(r));
  const source=candidates.find(r=>/Quest|Main Scenario/.test(dir(r)[0]))||candidates[0];
  if(!source){hint('No se encontró una carpeta de campaña.',true);return}
  changes.set(eid,{id:eid,type:'event',copy:source.id,set:{name:"Event_"+eid.slice(0,12),comments:null,enabled:true,probability:1,conditions:[],
    triggers:[{kind:'FrostpunkTimeEventTrigger',id:uid(),moment}],effects:[{kind:'FrostpunkCreateDilemmaEffect',dilemma:id}]}})
 }
 changes.set(id,decision);
 if(!post()){changes.delete(id);changes.delete(eid);return}
 answer=0;focusRow(scope?eid:id)
}
function illustration(p,r){
 const art=el('div',p,null,'illustration');
 for(const k of ['background','foreground']){
  const id=DATA.art[r[k]?.texture];if(!id)continue;
  const img=el('img',art,null,k);img.src='Gallery/'+id+'.png';img.alt=''
 }
 if(!art.children.length)el('small',art,r.foreground?.texture||r.background?.texture?'Ilustración no localizada':'Sin ilustración directa')
}
function drawStory(rows){
 view.className='stories';const shelf=el('div',map,null,'shelf'),preview=el('div',map,null,'preview');
 const idx=rows.findIndex(x=>x.id===selected);
 if(idx>=0)storyOffset=idx-idx%storyPage;else storyOffset=0;
 const bar=el('div',shelf,null,'row');
 button(bar,'‹',()=>go(storyOffset-storyPage)).disabled=!storyOffset;
 el('span',bar,rows.length?(storyOffset+1)+'–'+Math.min(rows.length,storyOffset+storyPage)+' de '+rows.length:'Sin resultados');
 button(bar,'›',()=>go(storyOffset+storyPage)).disabled=storyOffset+storyPage>=rows.length;
 function go(i){selected=rows[i].id;answer=0;body.scrollTop=0;draw();inspect()}
 for(const [i,r] of rows.slice(storyOffset,storyOffset+storyPage).entries()){
  const b=button(shelf,(changes.has(r.id)?'◆ ':'')+storyTitle(r),()=>go(storyOffset+i),'story'+(selected===r.id?' active':''));
  b.id='n'+r.id;
  el('small',b,kind==='event'?(r.triggers.map(when).join(' · ')||'Sin desencadenante'):r.choices.length+(r.choices.length===1?' respuesta':' respuestas'));
  if(showTechnical)b.title=dir(r)[0]+' · '+r.name
 }
 const r=rows[idx];
 if(!r){
  el('h1',preview,'Sin historias en esta selección');
  el('p',preview,'Prueba con Todos, cambia el filtro o crea una historia.');
  hint('Los elementos de prueba y de consola están en Ver técnicos.');return
 }
 const event=kind==='event',linked=event?decisions(r):[],d=event?linked[0]:r;
 if(event){
  const flow=el('div',preview,null,'flow');
  el('div',flow,r.triggers.map(when).join(' · ')||'Sin desencadenante');
  el('small',flow,r.conditions.length+(r.conditions.length===1?' condición':' condiciones')+'   →   '+r.effects.length+(r.effects.length===1?' efecto':' efectos'));
  if(!d){
   el('h1',preview,storyTitle(r));for(const fx of r.effects)el('p',preview,label(fx.kind));
   button(preview,'Añadir dilema…',()=>pickDecision(r))
  }
 }
 if(d){
  illustration(preview,d);el('h1',preview,storyTitle(d));
  if(d.subtitle)el('strong',preview,words(display(d.subtitle)));
  el('p',preview,words(display(d.description)));
  d.choices.forEach((v,i)=>{
   const b=button(preview,words(display(v.text))||v.name,()=>{answer=i;if(event)focusRow(d.id);else{draw();inspect();body.scrollTop=0}},'answer'+(!event&&i===answer?' active':''));
   const effects=v.effects.map(f=>commonEffects.get(f.reference)).filter(Boolean);
   if(effects.length)el('small',b,effects.join('  ·  '));
   b.title=words(display(v.description))||'Editar respuesta'
  });
  if(event)for(const x of linked)button(preview,'Editar «'+storyTitle(x)+'» →',()=>{answer=0;focusRow(x.id)},'full')
 }
 hint(event?'El desencadenante inicia el evento. Sus efectos pueden abrir uno o varios dilemas.':'Pulsa una respuesta para editar su texto, sus condiciones y sus consecuencias.')
}
function pickDecision(r){
 chooseRow('dilemma',id=>{
  if(decisions(r).some(x=>x.id===id)){hint('Este dilema ya está vinculado.',true);return}
  edit(r.id,{effects:[...r.effects,{kind:'FrostpunkCreateDilemmaEffect',dilemma:id}]})
 },all('dilemma').filter(x=>showTechnical||!technical(x)))
}
function chooseArt(r,key){
 const dlg=$('dialog'),q=$('#query'),out=$('#results');
 q.placeholder='Buscar por título de dilema…';q.value='';
 const list=new Map();
 for(const x of catalog.dilemma){
  const layer=x[key],id=DATA.art[layer?.texture];if(!id)continue;
  if(!list.has(id))list.set(id,{layer,titles:[]});list.get(id).titles.push(storyTitle(x))
 }
 function refresh(){
  out.replaceChildren();out.classList.add('gallery');
  for(const [id,x] of list)if(norm(x.titles.join(' ')).includes(norm(q.value))){
   const b=button(out,'',()=>{dlg.close();edit(r.id,{[key]:clone(x.layer)})});
   const img=el('img',b);img.loading='lazy';img.src='Gallery/'+id+'.png';img.alt=x.titles[0];el('small',b,x.titles[0])
  }
 }
 dlg.onclose=()=>{out.classList.remove('gallery');dlg.onclose=null};
 $('#close').onclick=()=>dlg.close();q.oninput=refresh;refresh();dlg.showModal();q.focus()
}
function storyInspector(r,show,done){
 if(type(r.id)==='event'){
  el('h3',body,'1 · Cuándo ocurre');
  const scope=campaigns.filter(s=>s.directories.includes(dir(r)[2])).map(s=>s.name);
  if(scope.length)el('p',body,scope.join(' · '));
  show(body,'enabled','probability');
  for(const [i,t] of r.triggers.entries()){
   el('p',body,when(t));
   if(t.kind==='FrostpunkTimeEventTrigger'){
    const day=el('input',line(body,'Día'));day.type='number';day.min=1;day.value=t.moment.day;
    day.onchange=()=>{if(day.value&&day.checkValidity())update(['triggers',i,'moment','day'],+day.value,true)};
    const h=el('input',line(body,'Hora'));h.type='time';h.value=when(t).slice(-5);
    h.onchange=()=>{if(h.value){const [hour,minute]=h.value.split(':').map(Number);update(['triggers',i,'moment','time'],{hour,minute},true)}}
   }
  }
  show(body,'conditions');
  el('h3',body,'2 · Qué ocurre');
  for(const d of decisions(r))button(body,'Editar «'+storyTitle(d)+'» →',()=>{answer=0;focusRow(d.id)},'full');
  button(body,'+ Vincular dilema…',()=>pickDecision(r),'full');
  const rules=block(body,'Editar desencadenantes y efectos');show(rules,'triggers','effects');
 }else{
  const parents=all('event').filter(e=>decisions(e).some(d=>d.id===r.id)&&(showTechnical||!technical(e)));
  for(const e of parents.slice(0,3))button(body,'← '+storyTitle(e),()=>focusRow(e.id),'tiny');
  el('h3',body,'Relato');show(body,'display','description');
  const art=el('div',body,null,'row');
  for(const key of ['foreground','background'])button(art,key==='foreground'?'Ilustración…':'Fondo…',()=>chooseArt(r,key));
  el('h3',body,'Respuestas');
  answer=Math.min(answer,Math.max(0,r.choices.length-1));
  const bar=el('div',body,null,'row');
  if(r.choices.length)select(bar,r.choices.map((x,i)=>[i,(i+1)+' · '+(words(display(x.text))||x.name)]),answer,v=>{answer=+v;draw();inspect()});
  button(bar,'+',()=>{answer=r.choices.length;edit(r.id,{choices:[...r.choices,blankChoice(answer)]})}).title='Añadir respuesta';
  const x=r.choices[answer];
  if(x){
   for(const k of ['text','description','effect_text'])field(body,['choices',answer,k],x[k],x);
   for(const [i,fx] of x.effects.entries())if(commonEffects.has(fx.reference)){
    const line=el('div',body,null,'row');el('span',line,commonEffects.get(fx.reference));
    button(line,'Quitar',()=>update(['choices',answer,'effects'],x.effects.filter((_,j)=>i!==j),true),'tiny danger')
   }
   button(body,'+ Esperanza o descontento…',()=>{
    $('#query').placeholder='Buscar consecuencia…';
    openPicker([...commonEffects],key=>update(['choices',answer,'effects'],[...x.effects,{kind:'FrostpunkPredefinedEffect',reference:key}],true))
   },'full');
   const detail=block(body,'Condiciones y demás consecuencias');
   for(const k of ['conditions','effects','outcomes'])field(detail,['choices',answer,k],x[k],x);
   button(body,'Quitar respuesta',()=>edit(r.id,{choices:r.choices.filter((_,i)=>i!==answer)}),'tiny danger').disabled=r.choices.length<2
  }
  const timing=block(body,'Tiempo y aparición');show(timing,'subtitle','countdown','initial','ignored','max_occurrences');
  button(body,'Vincular a otro evento…',()=>chooseRow('event',id=>{
   const target=row(id);if(!decisions(target).some(x=>x.id===r.id))edit(id,{effects:[...target.effects,{kind:'FrostpunkCreateDilemmaEffect',dilemma:r.id}]},false);
   focusRow(id)
  },all('event').filter(x=>showTechnical||!technical(x))),'full')
 }
}
