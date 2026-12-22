'use strict';
// Este documento solo dibuja y edita el contrato. La compilación y el banco usan la VM de FrostFramework.
const $=id=>document.getElementById(id);
function el(parent,tag,text='',cls=''){
  const n=document.createElement(tag); n.textContent=text; n.className=cls; parent.append(n); return n;
}
function row(parent){return el(parent,'div','','row')}
function button(parent,label,fn,cls=''){
  const n=el(parent,'button',label,cls); n.onclick=fn; return n;
}
function field(parent,title,value,fn,options){
  const host=title?el(parent,'label'):parent;
  if(title)el(host,'span',title);
  const input=el(host,options?'select':'input');
  if(options)for(const [v,label] of options) {
    const item=el(input,'option',label);item.value=v;
  }
  input.value=value??'';
  input[options?'onchange':'oninput']=()=>fn(input.value,input);
  input.spellcheck=false; return input;
}
function say(text,error=false){
  $('status').textContent=text;$('status').title=text;$('status').className=error?'error':'';
}
const send=(name,msg)=>window.webkit.messageHandlers[name].postMessage(msg);
let ownedType=false, preferred='', doc, targets, scene, trees, mapTitle, workshops, tab='Grafo', selected='', link, frames=[], result, live, busy=false, original;
const nodeTypes={
  on:['Evento','event'],set:['Asignar','key','value'],add:['Sumar','key','value'],
  mul:['Multiplicar','key','value'],if:['Condición','value'],repeat:['Repetir','value'],
  after:['Temporizador','event','value'],transition:['Cambiar estado','value'],publish:['Publicar','event','value'],
  call:['Llamar','event'],emit:['Emitir evento','value'],notify:['Notificar','value'],spend:['Gastar carbón','value']
};
const labels={next:'Continuar',otherwise:'Si falla',body:'Cuerpo'};
const ports=n=>['if','spend'].includes(n.op)?['next','otherwise']:n.op==='repeat'?['body','next']:['next'];
function initial(){
  return {api:1,version:1,priority:0,template:preferred||'$city',component:'Counter',defaults:{value:0},
    interval:5,script:'',panel:{title:'Contador',lines:['Unidades · {value}'],buttons:[{label:'Reiniciar',event:'reset'}]},
    nodes:[{id:'tick',op:'on',event:'tick',next:'step',x:32,y:36},
      {id:'step',op:'add',key:'value',value:'1',x:260,y:36},
      {id:'reset',op:'on',event:'reset',next:'clear',x:32,y:200},
      {id:'clear',op:'set',key:'value',value:'0',x:260,y:200}]};
}
function loadBehavior(raw,catalog,objects,city,title,edits,candidates=[],focus='',owned=false){
  ownedType=owned;
  preferred=focus;
  workshops=new Set(candidates);
  targets=[...Object.entries(objects),...Object.entries(catalog).sort((a,b)=>a[1].localeCompare(b[1]))];
  scene=city;mapTitle=title;trees=edits?JSON.parse(edits).changes:[];
  original=raw;doc=raw?JSON.parse(raw):null;frames=[];result=null;validationError='';link=null;
  const missing=doc && [doc.template,...(Array.isArray(doc.templates)?doc.templates:[])].some(id=>id!=='$city'&&!targets.some(([k])=>k===id));
  if(doc && focus && !missing && ![doc.template,...(doc.templates||[])].includes(focus)){
    original='';doc=null;render();say('El documento pertenece a otro destino. Abre Lógica del mod para consultarlo.',true);return;
  }
  if(missing)tab='Componente';
  selected=doc?.nodes?.[0]?.id||'';render();
  if(missing){say('Destino huérfano. Reasigna o retira la referencia antes de exportar.',true);return}
  say(raw?'Cambios locales · Guarda el proyecto con ⌘S.':'Abre un proyecto o crea un comportamiento.');
}
function commit(){
  const raw=doc?JSON.stringify(doc):'';
  if(new TextEncoder().encode(raw).length>1048576){
    doc=original?JSON.parse(original):null;render();say('Cambio cancelado. El documento superaría 1 MiB.',true);return
  }
  if(raw===original)return;
  original=raw;send('behavior',raw);frames=[];result=null;validationError='';
  say(new TextEncoder().encode(raw).length>131072?'Supera 128 KiB. Puedes guardar el borrador, pero debes reducirlo para exportar.':'Cambios locales · La simulación se reiniciará. Guarda con ⌘S.');
}
function render(){
  const nav=$('tabs'),stage=$('stage');nav.replaceChildren();stage.replaceChildren();
  if(!doc){
    const area=el(stage,'section','','welcome');
    el(area,'h1','Comportamientos');
    el(area,'p','Define un componente por edificio o uno general para el mod y asígnalo a una o varias plantillas. El grafo y el script comparten las variables de cada entidad y el reloj de simulación.');
    const bar=row(area);
    el(area,'p','Destino inicial · '+(targets.find(([id])=>id===preferred)?.[1]||'Sistema de ciudad'));
    button(bar,'Crear contador editable',()=>{doc=initial();selected='tick';tab='Grafo';commit();render()},'primary');
    button(bar,'Importar JSON',()=>{tab='JSON';doc={};render()});
    button(bar,'Inspector de partida',()=>{doc={};tab='Inspector';render();request(true)});
    el(area,'p','El ejemplo cuenta intervalos de cinco minutos por destino. Puedes cambiar la plantilla, el ritmo, el panel y la lógica antes de exportar.');
    return;
  }
  if(!original){if(tab==="Inspector")inspect(stage);else source(stage);return}
  const pages={Grafo:graph,Lua:script,Componente:component,Variables:variables,Panel:panel,Simular:simulation,Inspector:inspect,JSON:source};
  for(const name of Object.keys(pages))button(nav,name,()=>{tab=name;link=null;render()},name===tab?'active':'');
  el(nav,'div','','pad');button(nav,'Validar lógica',()=>request(false,true),'primary');
  try { pages[tab](stage) } catch(e){say('Revisa la estructura en JSON · '+e.message,true);stage.replaceChildren();source(stage)}
}
function graph(stage){
  const rail=el(stage,'aside','','rail');
  el(rail,'h3','Añadir nodo');
  const board=el(stage,'section','','');board.id='board';
  const canvas=el(board,'div');canvas.id='canvas';
  const inspector=el(stage,'aside');
  const nodes=doc.nodes??[];
  if(!Array.isArray(nodes)||nodes.length>256)throw Error('Máximo de 256 nodos.');
  const defaultHeight=Math.ceil(nodes.length/5)*150+100;
  const height=Math.max(1580,defaultHeight,...nodes.map(n=>Math.min(10000,(+n.y||0)+180)));
  canvas.style.height=height+'px';
  for(const [op,[label]] of Object.entries(nodeTypes)){
    button(rail,'＋ '+label,()=>{
      let i=1;while(nodes.some(n=>n.id==='n'+i))i++;
      const n={id:'n'+i,op,x:Math.min(2100,board.scrollLeft+40+i%3*24),y:Math.min(height-180,board.scrollTop+40+i%6*56)};
      if(nodeTypes[op].includes('key'))n.key=Object.keys(doc.defaults||{})[0]||'value';
      if(nodeTypes[op].includes('event'))n.event='custom';
      if(nodeTypes[op].includes('value'))n.value=['emit','notify','transition'].includes(op)?'"custom"':op==='if'?'true':'1';
      nodes.push(n);doc.nodes=nodes;selected=n.id;link=null;commit();redraw();
    });
  }
  el(rail,'p','Arrastra títulos para mover. Pulsa una salida y el nodo de destino para conectar.');
  const pos=(n,i)=>[Number.isFinite(n.x)?n.x:28+(i%5)*208,Number.isFinite(n.y)?n.y:28+Math.floor(i/5)*150];
  const ns='http://www.w3.org/2000/svg';
  const svg=document.createElementNS(ns,'svg');svg.setAttribute('width','2310');svg.setAttribute('height',height);
  function lines(){
    svg.replaceChildren();
    nodes.forEach((n,i)=>{
      ports(n).forEach((port,j)=>{
        const k=nodes.findIndex(d=>d.id===n[port]);if(k<0)return;
        const [x,y]=pos(n,i),[u,v]=pos(nodes[k],k);
        const a=x+176,b=y+81+24*j,c=v+18;
        const path=document.createElementNS(ns,'path');
        path.setAttribute('d','M'+a+' '+b+' C'+(a+65)+' '+b+' '+(u-65)+' '+c+' '+u+' '+c+' m-7 -4 l7 4 -7 4');
        path.setAttribute('fill','none');path.setAttribute('stroke',j?'#dc9859':'#7ec0dc');path.setAttribute('stroke-width',2);svg.append(path);
      });
    });
  }
  function caption(n){return [n.event,n.key,n.value].filter(x=>x!=null).join(' · ')||'Sin configurar'}
  function redraw(){
    canvas.replaceChildren(svg);lines();inspector.replaceChildren();
    nodes.forEach((n,i)=>{
      const [x,y]=pos(n,i),card=el(canvas,'div','','node '+n.op+(selected===n.id?' selected':''));
      card.style.left=x+'px';card.style.top=y+'px';
      const header=el(card,'header',nodeTypes[n.op][0]);el(header,'small',n.id);
      const text=el(card,'b',caption(n));text.title=text.textContent;
      for(const port of ports(n)){
        const active=link?.n===n&&link.port===port;
        const p=el(card,'div',labels[port]+'  →  '+(n[port]||'○'),'port'+(active?' linking':''));
        p.onclick=e=>{e.stopPropagation();link=active?null:{n,port};redraw();say(link?'Selecciona el nodo de destino.':'Enlace cancelado.')};
      }
      card.onclick=()=>{
        if(link){
          if(n.op==='on'||n===link.n){say('Elige una acción distinta como destino.',true);return}
          link.n[link.port]=n.id;link=null;commit();
        }
        selected=n.id;redraw();
      };
      header.onpointerdown=e=>{
        if(link||e.button!==0)return;
        header.setPointerCapture(e.pointerId);
        header.onpointermove=t=>{
          n.x=Math.max(0,Math.min(2100,x+t.clientX-e.clientX));n.y=Math.max(0,Math.min(height-180,y+t.clientY-e.clientY));
          card.style.left=n.x+'px';card.style.top=n.y+'px';lines();
        };
        header.onlostpointercapture=()=>{header.onpointermove=null;commit()};
      };
      if(n.id!==selected)return;
      el(inspector,'h2',nodeTypes[n.op][0]);el(inspector,'code',n.id);
      for(const key of nodeTypes[n.op].slice(1)){
        field(inspector,{event:'Evento o función',value:'Expresión Lua',key:'Variable de destino'}[key],n[key],v=>{n[key]=v;text.textContent=caption(n);commit()});
      }
      for(const port of ports(n))field(inspector,labels[port],n[port]||'',v=>{
        if(v)n[port]=v;else delete n[port];link=null;commit();redraw()
      },[['','Fin'],...nodes.filter(o=>o!==n&&o.op!=='on').map(o=>[o.id,o.id+' · '+nodeTypes[o.op][0]])]);
      el(inspector,'p',({on:'Usa tick, create, remove, migrate o un evento propio.',repeat:'Ejecuta el cuerpo tantas veces como indique el valor. Termina el cuerpo en Fin.',call:'Llama por nombre a un evento del grafo.',after:'Dentro de los minutos indicados, envía el evento a esta entidad.',transition:'Actualiza e.state y emite transition con data.before y data.after. Escribe el nombre entre comillas.',publish:'Usa el nombre del tema sin comillas. El dato se evalúa como expresión Lua. Otros mods reciben message:tema.',emit:'El nombre del evento se escribe entre comillas.',notify:'Para texto literal usa comillas. Puedes concatenar con ..',spend:'La salida secundaria se activa si no se puede consumir carbón.',if:'La primera salida se activa al cumplirse la condición.'})[n.op]||'Escribe una expresión, por ejemplo e.value + dt. Usa texto entre comillas para estados.');
      button(inspector,'Eliminar nodo',()=>{
        nodes.splice(i,1);for(const d of nodes)for(const k of ports(d))if(d[k]===n.id)delete d[k];
        selected=nodes[0]?.id||'';link=null;commit();redraw()
      },'danger');
    });
    if(!inspector.children.length)el(inspector,'p','Selecciona un nodo para editarlo o añade un evento para empezar.');
    const list=field(inspector,'Ir al nodo',selected,v=>{
      const i=nodes.findIndex(n=>n.id===v);if(i<0)return;
      selected=v;const [x,y]=pos(nodes[i],i);board.scrollTo(x-25,y-25);redraw();
    },nodes.map(n=>[n.id,n.id+' · '+caption(n)]));list.disabled=!nodes.length;
  }
  redraw();
}
const groups={defaults:'Entidad',resources:'Recursos propios',city:'Ciudad',game:'Partida',global:'Global'};
const scope=k=>k==='defaults'?'e':k;
function bindings(){
  return Object.keys(groups).flatMap(k=>Object.keys(doc[k]||{}).map(name=>scope(k)+'.'+name));
}
const apiHelp=[
 ['api.notify("Mensaje")','Publica una notificación en el panel.'],
 ['api.emit("evento", {})','Emite para esta entidad. El receptor lee data.'],
 ['api.after(5, "evento", {})','Programa una llamada en minutos de simulación. Devuelve un identificador.'],
 ['api.cancel(token)','Cancela un temporizador de la entidad.'],
 ['api.transition("ready")','Cambia e.state y emite transition.'],
 ['api.component("Power", {level=0})','Crea o recupera otro componente de la entidad. Añade un tercer argumento para elegir otra entidad por ID.'],
 ['api.publish("tema", {})','Envía a otros mods. Recibe message:tema y consulta data.from y data.data.'],
 ['api.change("wood", 3)','Un ajuste por paso, sujeto al adaptador y capacidad. coal, wood, steel, rawFood, foodRations y steamCores (solo +1/+5). Incompatible con otro gasto en ese paso.'],
 ['api.spend(1)','Reserva carbón si el adaptador lo permite. Devuelve verdadero o falso.'],
 ['api.world.coal','Saldo descontando reservas. El resto de campos depende del adaptador.'],
 ['api.native','Datos disponibles del objeto observado.'],
 ['api.world.scenario','Escenario observado. Comprueba su valor en Inspector antes de usarlo como condición.'],
 ['api.create("tipo")','Crea una entidad virtual y devuelve su ID.'],
 ['api.remove(id)','Retira una entidad virtual.'],
 ['api.find(id)','Accede a las propiedades de una entidad del mod.'],
 ['api.list()','Identificadores en orden estable.'],
 ['api.template','Plantilla activa. Usa api.time para consultar el tiempo simulado.'],
 ['api.heat(1)','Reservada. Devuelve unavailable. Para emitir calor, crea un tipo a partir de Caldera de vapor.'],
 ['math.min(100, e.value + dt)','Ejemplo de límite. dt cuenta minutos en tick.'],
 ['if event == "tick" then\n    \nend','Ejecuta el bloque al cumplirse el intervalo.'],
 ['if event == "migrate" then\n    e.version = data\nend','data contiene la versión anterior.'],
 ['if e.mode == "idle" then\n    e.mode = "active"\nend','Transición de estado. Declara mode en Variables.']
];
function script(stage){
  const area=el(stage,'section','','script');
  el(area,'h2','Lua 5.4 · '+(doc.component||'Componente'));
  el(area,'p','El cuerpo se ejecuta después del grafo, una vez por evento y entidad. Tab completa la primera sugerencia.');
  const box=el(area,'textarea','','code');box.spellcheck=false;box.value=doc.script||'';
  const hints=el(area,'div','','hints');
  const help=el(stage,'aside','','wide');
  el(help,'h2','Referencia');
  const search=field(help,'Buscar en la API','',()=>refresh());
  const list=el(help,'div');
  const prefix=()=>box.value.slice(0,box.selectionStart).match(/[\w.]+$/)?.[0]||'';
  const candidates=()=>[...bindings(),...apiHelp.map(p=>p[0]),'dt','id','event','data','api.time','mod','math.max','math.floor','math.ceil','math.abs','math.sqrt','ipairs','pairs','tonumber','tostring','assert'].filter(v=>v.startsWith(prefix())).slice(0,6);
  function insert(text,replace=false){
    box.setRangeText(text,box.selectionStart-(replace?prefix().length:0),box.selectionEnd,'end');
    box.focus();box.oninput();
  }
  function suggest(){
    hints.replaceChildren();
    if(prefix())for(const text of candidates())button(hints,text.split('\n')[0],()=>insert(text,true));
    if(!hints.childElementCount)el(hints,'span','Línea '+box.value.slice(0,box.selectionStart).split('\n').length+' · '+new TextEncoder().encode(box.value).length+' / 65536 bytes');
  }
  box.oninput=()=>{doc.script=box.value;commit();suggest()};
  box.onkeyup=box.onclick=suggest;
  box.onkeydown=e=>{
    if(e.key==='Tab'&&!e.shiftKey){
      e.preventDefault();const choice=prefix()&&candidates()[0];insert(choice||'    ',!!choice);
    }
  };
  function refresh(){
    list.replaceChildren();
    for(const [text,info] of [...bindings().map(v=>[v,'Variable del mod']),...apiHelp]){
      if(!(text+' '+info).toLowerCase().includes(search.value.toLowerCase()))continue;
      button(list,text,()=>insert(text),'code');el(list,'p',info);
    }
  }
  refresh();suggest();
}
function targetError(){
  const keys=[doc.template,...(Array.isArray(doc.templates)?doc.templates:[])];
  if(scene!=='13c36b98')return 'Elige el mapa Un nuevo hogar.';
  if(!workshops.size)return 'En Mapa, asigna Construcción → Taller a un objeto activo y ajústalo a un sector.';
  if((doc.templates!==undefined&&!Array.isArray(doc.templates))||keys.length>8||new Set(keys).size!==keys.length||keys.some(k=>!workshops.has(k)))
    return 'Elige de 1 a 8 destinos distintos señalados como Taller del proyecto.';
  return '';
}
function buildingError(){
  if(!doc||!Object.hasOwn(doc,'building'))return '';
  const target=targetError();if(target)return target;
  const valid=(v,n)=>typeof v==='string'&&v.trim()&&[...v].length<=n&&!/[@\p{C}\p{Z}]/u.test(v.replaceAll(' ',''));
  if(!valid(doc.panel?.title,64))return 'Escribe un título de panel de hasta 64 caracteres, sin controles, saltos ni @.';
  if(!valid(doc.building?.description,160)||Object.keys(doc.building).some(k=>!['description','sheet'].includes(k)))return 'Escribe una descripción de hasta 160 caracteres, sin controles, saltos ni @.';
  if(Object.hasOwn(doc.building,'sheet')){
    const name=doc.building.sheet,lines=doc.panel.lines,buttons=doc.panel.buttons??[];
    const label=(v,n)=>valid(v,n)&&!/[<>\[\]]/.test(v);
    if(!label(name,12)||name.trim()!==name||['general','trabajadores'].includes(name.toLowerCase()))
      return 'Elige un nombre distinto de General y Trabajadores, de hasta 12 caracteres.';
    if(!Array.isArray(lines)||lines.length<1||lines.length>4||lines.some(v=>!label(v,64)))
      return 'En Panel, configura entre 1 y 4 indicadores de hasta 64 caracteres.';
    if(!Array.isArray(buttons)||buttons.length>2||buttons.some(b=>!label(b?.label,20)||!label(b?.event,64))||
       new Set(buttons.map(b=>b.event)).size!==buttons.length)
      return 'En Panel, usa hasta dos botones con rótulos de hasta 20 caracteres y eventos distintos.';
  }
  return '';
}
function buildingEditor(area){
  const box=el(area,'article');
  if(ownedType){
    const toggle=el(box,'input');toggle.type='checkbox';toggle.checked=Object.hasOwn(doc,'sheet');
    toggle.id='registerBuilding';toggle.onchange=()=>{if(toggle.checked)doc.sheet='Operación';else delete doc.sheet;commit();render()};
    el(box,'strong','Pestaña nativa del tipo · Mac dev1, solo banco');
    if(toggle.checked)field(box,'Título · 12',doc.sheet,v=>{doc.sheet=v;commit()}).maxLength=12;
    el(box,'p','Configura de 1 a 4 líneas y hasta 2 acciones en Panel. Valida el mod para comprobar la receta.');
    return ()=>{};
  }
  const label=el(box,'label','','row');
  const toggle=el(label,'input');toggle.type='checkbox';toggle.id='registerBuilding';toggle.style.width='auto';
  el(label,'strong','Edificio propio a partir de Taller · experimental (Mac + Frost162, Un nuevo hogar)');
  el(box,'p','Para Casa o Caldera de vapor, usa Crear tipo nuevo en Edificios y recetas. Ya incluyen su ficha y su función. Selecciónalos en Destinos si quieres añadir lógica.');
  toggle.checked=Object.hasOwn(doc,'building');
  toggle.onchange=()=>{
    if(toggle.checked){
      doc.building={description:''};
      if(!doc.panel)doc.panel={title:doc.component||'',lines:[],buttons:[]};
    }else delete doc.building;
    commit();render();
  };
  el(box,'p','El primer destino solicita una entrada en Tecnología del menú de construcción. Los demás comparten su identidad. Requiere FrostFramework 0.6 con edificios y Frost162. Excluye terreno personalizado e Infinito. La simulación prueba la lógica. Comprueba el menú en partida.');
  if(toggle.checked&&doc.building&&typeof doc.building==='object'){
    const fields=el(box,'div','','grid');
    const title=field(fields,'Título del panel y del edificio · 64',doc.panel?.title,v=>{
      (doc.panel??={lines:[],buttons:[]}).title=v;commit();refresh()
    });
    title.id='buildingTitle';
    const detail=field(fields,'Descripción · 160',doc.building.description,v=>{doc.building.description=v;commit();refresh()});
    detail.id='buildingDescription';
    const line=el(box,'label','','row');
    const native=el(line,'input');native.type='checkbox';native.id='useBuildingSheet';native.style.width='auto';
    el(line,'strong','Mostrar el panel en una pestaña nativa del edificio');
    native.checked=Object.hasOwn(doc.building,'sheet');
    native.onchange=()=>{
      if(native.checked)doc.building.sheet='Operación';else delete doc.building.sheet;
      commit();render();
    };
    if(native.checked){
      const name=field(box,'Nombre de la pestaña · 12',doc.building.sheet,v=>{doc.building.sheet=v;commit();refresh()});
      name.id='buildingSheet';name.maxLength=12;
      el(box,'p','Configura los indicadores y acciones en Panel. Se aplican al edificio seleccionado. Requiere FrostFramework 0.6 b4 o b5. La sesión oculta el panel flotante de comportamientos.');
    }
  }
  const status=el(box,'p');
  function refresh(){
    const message=toggle.checked?buildingError():targetError();
    toggle.disabled=!toggle.checked&&!!message;
    status.className=message&&toggle.checked?'error':'';
    status.textContent=message||(toggle.checked?'Destinos y textos válidos. Pulsa Validar mod para comprobar Frost162.':'Puedes activar el perfil para los destinos actuales.');
  }
  refresh();return refresh;
}
function component(stage){
  const area=el(stage,'section');
  el(area,'h2','Componente y sistema de actualización');
  const cols=el(area,'div','','grid');
  const config=el(cols,'article');
  field(config,'Nombre del componente',doc.component,v=>{doc.component=v;commit()});
  for(const [k,name,min,max] of [['interval','Intervalo · minutos',1,14400],['version','Versión de los datos',1,1000000],['priority','Prioridad',-100000,100000]]){
    const input=field(config,name,doc[k]??(k==='priority'?0:1),v=>{doc[k]=v===''?'':Number(v);commit()});
    input.type='number';input.min=min;input.max=max;
  }
  el(config,'p','Al aumentar la versión, trata el evento migrate para adaptar las propiedades guardadas.');
  const attach=el(cols,'article');
  el(attach,'h3','Destinos');
  const templates=[doc.template,...(Array.isArray(doc.templates)?doc.templates:[])];
  const options=[['$city','Sistema de ciudad · $city'],...targets.map(([k,label])=>[k,(workshops.has(k)?'Taller del proyecto · ':'')+label])];
  templates.forEach((v,i)=>{
    const line=row(attach);
    const input=field(line,'',v,t=>{templates[i]=t;write()});input.className='code';
    if(!options.some(([k])=>k===v))el(attach,'p','Destino huérfano · '+v+' · Reasigna o retira este destino.','error');
    if(templates.length>1)button(line,'Retirar',()=>{templates.splice(i,1);write();render()});
    else if(!options.some(([k])=>k===v)){
      const remove=button(line,'Retirar comportamiento',()=>{
        remove.textContent='Confirmar retirada';
        remove.onclick=()=>{doc=null;commit();render()};
      });
    }
    if(preferred && !templates.includes(preferred))button(line,'Usar selección',()=>{templates[i]=preferred;write();render()});
    const pick=field(attach,'',v,t=>{if(t){templates[i]=t;write();render()}},[['','Seleccionar plantilla…'],...options]);
    pick.style.marginBottom='12px';
  });
  function write(){doc.template=templates[0];doc.templates=templates.slice(1);commit();refreshBuilding()}
  button(attach,'＋ Destino',()=>{templates.push('');write();render()});
  el(attach,'p','Los objetos del mapa con función de edificio usan una plantilla propia. Cambiar de escena o de función requiere actualizar el destino. Un GUID del catálogo se aplica a todas las instancias detectadas.');
  if(ownedType){
    attach.replaceChildren();el(attach,'h3',targets.find(([id])=>id===preferred)?.[1]||preferred);
    el(attach,'p',preferred);
    button(attach,'Retirar lógica',()=>{doc=null;commit();render()});
  }
  const refreshBuilding=buildingEditor(area);
  const events=el(area,'article');
  el(events,'h3','Suscripciones al mundo');
  el(events,'p','Activa una propiedad para recibir world:nombre al cambiar. Lee data.before y data.after en el grafo o en Lua. Solo se emiten cambios que el adaptador pueda observar.');
  const buttons=el(events,'div','','hints');
  for(const name of ['temperature','weatherIndex','coal','wood','steel','rawFood','foodRations','steamCores','paused','scenario']){
    const subscribed=(doc.observe||[]).includes(name);
    button(buttons,(subscribed?'✓ ':'＋ ')+name,()=>{
      doc.observe=subscribed?doc.observe.filter(k=>k!==name):[...(doc.observe||[]),name];commit();render()
    },subscribed?'active':'');
  }
  const details=el(area,'article');
  el(details,'h3',mapTitle+' · '+scene);
  el(details,'p','Los mapas, modelos y cambios de árboles del proyecto se exportan juntos en el ZIP de datos compatible. La asociación con ciudadanos y eventos nativos depende del adaptador. Los cambios de leyes, eventos e investigaciones no emiten automáticamente eventos Lua.');
  if(trees.length)el(details,'pre',JSON.stringify(trees,null,2));
  button(area,'Quitar comportamiento',()=>{doc=null;commit();render()},'danger');
}
function variables(stage){
  const area=el(stage,'section');el(area,'h2','Variables y recursos');
  el(area,'p','Valores iniciales por ámbito. Escribe números, true, false, texto entre comillas, listas u objetos JSON. Editar el nombre no modifica las expresiones existentes.');
  const cols=el(area,'div','','grid');
  for(const [key,title] of Object.entries(groups)){
    const card=el(cols,'article');el(card,'h3',title+' · '+scope(key));
    const vars=doc[key]||{};
    function write(){doc[key]=vars;commit()}
    for(const [name,value] of Object.entries(vars)){
      const line=row(card);
      const input=field(line,'',name,()=>{});input.oninput=null;
      input.onchange=()=>{
        if(!/^[A-Za-z_]\w*$/.test(input.value)||input.value in vars){input.value=name;say('Elige un nombre de variable único.',true);return}
        vars[input.value]=vars[name];delete vars[name];write();render();
      };
      const val=field(line,'',JSON.stringify(value),()=>{});val.oninput=null;val.className='code';
      val.onchange=()=>{
        try{const x=JSON.parse(val.value);if(x===null)throw Error();vars[name]=x;write()}
        catch(e){val.value=JSON.stringify(vars[name]);say('Valor JSON inválido. Se conserva el valor anterior.',true)}
      };
      button(line,'−',()=>{delete vars[name];write();render()});
    }
    button(card,'＋ '+(key==='resources'?'Recurso':'Variable'),()=>{
      let i=1;while('v'+i in vars)i++;vars['v'+i]=0;write();render();
    });
  }
}
function panel(stage){
  const area=el(stage,'section');
  el(area,'h2','Panel por entidad');
  if(!doc.panel){
    button(area,'Crear panel',()=>{doc.panel={title:doc.component||'Panel',lines:[],buttons:[]};commit();render()},'primary');
    return;
  }
  const p=doc.panel;
  const native=doc.sheet!==undefined||doc.building?.sheet!==undefined;
  if(native)el(area,'p','Pestaña nativa · 1 a 4 indicadores y hasta 2 acciones. Usa textos breves y verifica su tamaño en partida.');
  const preview=el(stage,'aside','','wide');el(preview,'h3','Vista con valores iniciales');
  const card=el(preview,'article');
  function draw(){
    card.replaceChildren();el(card,'h2',p.title);
    if(native){
      el(card,'h3',doc.sheet||'General  ·  Trabajadores  ·  '+doc.building.sheet);
      const error=buildingError();if(error)el(card,'p',error,'error');
    }
    for(const line of p.lines||[])el(card,'p',line.replace(/{(.*?)}/g,(_,path)=>{
      const [k,v]=path.includes('.')?path.split('.'):['e',path];return doc[k==='e'?'defaults':k]?.[v]??'?';
    }));
    for(const b of p.buttons||[])el(card,'code',b.label+' → '+b.event+'\n').style.display='block';
  }
  function write(){commit();draw()}
  field(area,'Título',p.title,v=>{p.title=v;write()});
  el(area,'h3','Indicadores');
  (p.lines||[]).forEach((line,i)=>{
    const bar=row(area);bar.style.marginBottom='7px';
    field(bar,'',line,v=>{p.lines[i]=v;write()});
    button(bar,'−',()=>{p.lines.splice(i,1);commit();render()});
  });
  button(area,'＋ Línea',()=>{(p.lines??=[]).push('Indicador');commit();render()});
  el(area,'h3','Botones · etiqueta y evento');
  (p.buttons||[]).forEach((b,i)=>{
    const bar=row(area);bar.style.marginBottom='7px';
    for(const k of ['label','event'])field(bar,'',b[k],v=>{b[k]=v;write()});
    button(bar,'−',()=>{p.buttons.splice(i,1);commit();render()});
  });
  button(area,'＋ Botón',()=>{(p.buttons??=[]).push({label:'Acción',event:'action'});commit();render()});
  el(area,'hr');button(area,'Quitar panel',()=>{delete doc.panel;commit();render()},'danger');
  el(preview,'p','Añade una línea asociada a una variable. Prueba los botones en Simular.');
  const list=el(preview,'div','','hints');
  for(const k of bindings())button(list,'{'+k+'}',()=>{(p.lines??=[]).push(k+' · {'+k+'}');commit();render()});
  draw();
}
function source(stage){
  const area=el(stage,'section','','script');
  el(area,'h2','Behaviors/main.json');
  el(area,'p','Pega o edita el documento completo. Pulsa Aplicar antes de salir de esta vista.');
  const box=el(area,'textarea','','code');box.value=JSON.stringify(doc,null,2);box.spellcheck=false;
  const bar=row(area);
  button(bar,'Aplicar JSON',()=>{
    try{
      const data=JSON.parse(box.value);
      if(!data||data.api!==1||typeof data.component!=='string'||typeof data.template!=='string')throw Error('Se requieren API 1, componente y plantilla.');
      doc=data;selected=doc.nodes?.[0]?.id;commit();tab='Grafo';render();
    }catch(e){say(e.message,true)}
  },'primary');
  button(bar,'Cancelar',()=>{doc=original?JSON.parse(original):null;tab='Grafo';render()});
}
let pending, validationError='', inspectText='', sim={step:5,count:2,coal:100,spend:true,temperature:-20};
function request(isLive=false,check=false){
  if(busy)return;
  if(!isLive&&buildingError()){say(buildingError(),true);return}
  const raw=isLive?'':JSON.stringify({behavior:doc,frames:check?[]:frames});
  if(new TextEncoder().encode(raw).length>1048576){say('La simulación supera 1 MiB. Reinicia el banco.',true);return}
  pending={check,original};busy=true;validationError='';say(isLive?'Leyendo la última captura…':'Consultando BehaviorLab…');
  send(isLive==='openCapture'?'openCapture':isLive?'latest':'simulate',raw);
}
function receiveBehavior(output,isLive){
  busy=false;
  if(isLive&&!output){say('Lectura cancelada.');return}
  if(!isLive&&original!==pending.original){say('La lógica cambió durante la prueba. Repite con la revisión actual.',true);return}
  try{
    const parsed=JSON.parse(output);
    if(isLive){
      const o=parsed.output||parsed;
      if(o.state?.api!==1||typeof o.state.mods!=='object')throw Error('Captura incompatible');
      live=parsed.output?parsed:{run:'Archivo importado',city:o.state.city,minutes:o.state.minutes,output:o};
      say('Última captura publicada. Puede pertenecer a una sesión anterior.')}
    else if(pending.check){
      say('Compilación correcta · '+(doc.nodes?.length||0)+' nodos. Prueba los eventos en Simular.');
      return;
    }else{
      result=parsed;
      const errors=(parsed.log||[]).flatMap(r=>r.errors||[]);
      say(errors.length?errors.at(-1):'Banco local · '+frames.length+' muestras · Sin modificar el juego.',!!errors.length);
    }
  }catch(e){validationError=output;say(output,true);if(isLive)live=null}
  if((isLive&&tab==='Inspector')||(!isLive&&tab==='Simular'))render();
  if(pending.check&&validationError&&tab==='Lua'){
    const box=document.querySelector('textarea');
    const line=Number(validationError.match(/preview:(\d+):/)?.[1]);
    if(box&&line>=1){
      const offset=box.value.split('\n').slice(0,line-1).reduce((a,v)=>a+v.length+1,0);
      box.focus();box.setSelectionRange(offset,offset+(box.value.split('\n')[line-1]||'').length);
      box.scrollTop=Math.max(0,line*20-70);
    }
  }
}
function advance(dt,action){
  if(busy)return;
  if(buildingError()){say(buildingError(),true);return}
  if(frames.length>=100){say('Has alcanzado 100 muestras. Reinicia el banco.',true);return}
  const templates=[doc.template,...(doc.templates||[])].filter(t=>t!=='$city');
  const entities=templates.length?Array.from({length:sim.count},(_,i)=>({id:String(i+1),template:templates[i%templates.length]})):[];
  const stocks={coal:sim.coal,wood:50,steel:50,rawFood:50,foodRations:50,steamCores:1};
  for(const record of result?.log||[]){
    stocks.coal-=record.spend||0;
    if(record.change)stocks[record.change.name]+=record.change.delta;
  }
  const frame={minutes:(frames.at(-1)?.minutes||0)+dt,city:scene,entities,...stocks,coal:Math.max(0,stocks.coal),
    canSpend:sim.spend,temperature:sim.temperature,paused:dt===0};
  if(action)frame.action=action;
  if(!frames.length&&dt>0)frames.push({...frame,minutes:0,paused:true});
  frames.push(frame);request();
}
function simulation(stage){
  const rail=el(stage,'aside');el(rail,'h2','Banco local');
  el(rail,'p','Simulación sintética y repetible. No se escribe en la partida.');
  const controls=[['step','Minutos por paso',1,1440],['count','Instancias sintéticas',0,12],['coal','Carbón inicial',0,10000],['temperature','Temperatura',-150,20]];
  for(const [key,name,min,max] of controls){
    const t=field(rail,name,sim[key],v=>sim[key]=Math.max(min,Math.min(max,Math.trunc(Number(v)))));
    t.type='number';t.min=min;t.max=max;t.onchange=()=>t.value=sim[key];
    t.disabled=key==='count'&&doc.template==='$city'&&!doc.templates?.length;
  }
  field(rail,'Consumo de carbón',String(sim.spend),v=>sim.spend=v==='true',[['true','Permitido'],['false','No disponible']]);
  const actions=row(rail);
  button(actions,'Avanzar',()=>advance(sim.step),'primary');
  button(actions,'Pausa',()=>advance(0));
  el(rail,'p','Reduce las instancias y pulsa Pausa para probar la retirada sin avanzar el reloj.');
  button(rail,'Reiniciar',()=>{if(!busy){result=null;frames=[];advance(0)}});
  const area=el(stage,'section');
  const last=result?.results?.at(-1);
  if(validationError)el(area,'pre',validationError,'error');
  if(!last){el(area,'h2','Simular '+(doc.component||''));el(area,'p','Pulsa Avanzar para iniciar el reloj, o Pausa para inspeccionar el estado inicial.');return}
  el(area,'h2','Minuto '+last.state.minutes+' · '+last.ms+' ms por muestra');
  if(last.errors?.length)el(area,'pre',last.errors.join('\n'),'error');
  const cols=el(area,'div','','grid');
  for(const p of last.panels||[]){
    const card=el(cols,'article');
    el(card,'h3',p.title+' · '+p.id);
    for(const text of p.lines||[])el(card,'p',text);
    const bar=el(card,'div','','hints');
    for(const b of p.buttons||[])button(bar,b.label,()=>advance(0,{mod:p.mod,id:p.id,event:b.event}));
  }
  el(area,'h3','Consola · eventos y consumo');
  const trace=result.log.flatMap((r,i)=>{
    const f=frames[i];const prefix='+'+f.minutes+' min · ';
    return [prefix+(r.events||[]).map(e=>'['+e.id+'] '+e.event).join(' → ')+' · carbón −'+r.spend+(r.change?' · '+r.change.name+' '+r.change.delta:''),...(r.messages||[]),...(r.errors||[])];
  });
  const box=el(area,'pre',trace.join('\n'));box.style.maxHeight='160px';box.scrollTop=box.scrollHeight;
  el(area,'h3','Inventario de la muestra · entrada');el(area,'pre',JSON.stringify(frames.at(-1),null,2));
  el(area,'h3','Estado y componentes');el(area,'pre',JSON.stringify(last.state,null,2));
}
function inspect(stage){
  const rail=el(stage,'aside');el(rail,'h2','Inspector de partida');
  el(rail,'p','Última muestra guardada por FrostFramework. Puede ser de una sesión anterior. Solo lectura.');
  button(rail,'Leer captura local · Mac',()=>request(true),'primary');
  el(rail,'p','También puedes abrir latest.json de Windows o de otro Mac.');
  button(rail,'Abrir archivo…',()=>request('openCapture'));
  if(!original)button(rail,'Volver',()=>{doc=null;tab='Grafo';render()});
  const area=el(stage,'section');
  if(validationError)el(area,'pre',validationError,'error');
  if(!live){el(area,'p','Abre una partida de prueba con el adaptador y un mod de comportamientos activo.');return}
  el(rail,'pre','Sesión '+live.run+'\nCiudad '+live.city+'\nMinuto '+live.minutes);
  const output=live.output||{};
  function update(){
    area.replaceChildren();
    const matches=o=>!inspectText||JSON.stringify(o).toLowerCase().includes(inspectText.toLowerCase());
    const {entities,...world}=live.input||{};
    el(area,'h2','Simulación y rendimiento');
    el(area,'pre',JSON.stringify({world,ms:output.ms,mods:output.profile},null,2));
    el(area,'h3','Eventos y errores');el(area,'pre',JSON.stringify({errors:output.errors,messages:output.messages,events:output.events},null,2));
    for(const [id,mod] of Object.entries(output.state?.mods||{})){
      const {entities:items,...data}=mod;
      el(area,'h3',id);el(area,'pre',JSON.stringify(data,null,2));
      for(const [key,entity] of Object.entries(items||{})){
        if(matches([key,entity])){const card=el(area,'article');el(card,'strong',key);el(card,'pre',JSON.stringify(entity,null,2))}
      }
    }
    if(!Array.isArray(entities))return;
    el(area,'h3','Entidades nativas observadas');
    el(area,'pre',JSON.stringify((entities||[]).filter(matches),null,2));
  }
  field(rail,'Filtrar entidades y valores',inspectText,v=>{inspectText=v;update()});
  update();
}
