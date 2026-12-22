'use strict';
// Los controles del grafo y el contrato de proyecto son los mismos de la aplicación Mac.
(() => {
  let data,model,mods,id,extra,map,mode,dirty=false,page,selectedID,selectedPoint,revision=0;
  const area=$('workspace');
  const names=()=>Object.fromEntries(Object.entries(data.objects).map(([k,v])=>[k,v.name]));
  const byName=(a,b)=>a[1].localeCompare(b[1],'es');
  const mark=()=>{dirty=true;revision++;say('Cambios sin guardar · Ctrl+S para guardar el proyecto.')};
  const guard=()=>!dirty||confirm('Hay cambios sin guardar. ¿Descartarlos?');
  const article=title=>{const a=el(area,'article');el(a,'h2',title);return a};
  const edit=(a,label,obj,key,type='text')=>{
    const input=field(a,label,obj[key],v=>{obj[key]=type==='number'?Number(v):v;mark()});
    input.type=type;return input;
  };
  const select=(a,label,value,options,fn)=>field(a,label,value,fn,options);
  const typeNames=()=>Object.fromEntries((extra.types||[]).map(t=>[t.id,t.title]));
  const newMap=scene=>({schema:'FrostMap/1',scene,sha:data.maps[scene].sha,moves:{}});
  function choose(accept,fn,cancel=()=>{}){
    const input=document.createElement('input');input.type='file';input.accept=accept;input.oncancel=cancel;
    input.onchange=async()=>{try{const file=input.files[0];if(file.size>8388608)throw Error('Máximo de 8 MiB.');await fn(file)}catch(e){cancel();say(e.message,true)}};
    input.click();
  }
  async function post(action,body={}){
    const resp=await fetch(action,{method:'POST',body:body instanceof Blob?body:JSON.stringify(body)});
    if(!resp.ok)throw Error((await resp.json()).error||'Error de validación.');
    return resp;
  }
  function load(state){
    const next=model.read(JSON.stringify(state.project));
    if(state.extras.behaviors)parseFrostJSON(state.extras.behaviors,1048576);
    mods=next;id=[...mods.keys()][0];extra=state.extras;map=state.scene;mode=state.mode;
    dirty=false;revision++;selectedPoint=null;selectedID=null;show('Proyecto');say('Proyecto abierto · '+id);
  }
  function fresh(){
    load({project:JSON.parse(model.write(new Map([['mi_mod',new Map()]]))),mode:'Endurance',scene:newMap('13c36b98'),
      extras:{name:'',author:'',aligned:[],assets:[],brushes:[],hidden:[],instances:[],locked:[],rows:[],textures:{},climate:{fog:0,smoke:0,snow:0,sun:276}}});
  }
  function info(){
    const a=article('Proyecto de mod');
    el(a,'p','Un ZIP para macOS con Frost162 y Windows Steam 1.6.2. Instala FrostFramework 0.6 b12 en cada equipo.');
    const version=mods.get(id).release??'1.0.0';
    const line=row(a);
    const key=field(line,'Identificador',id,v=>{const changes=mods.get(id);mods=new Map([[v,changes]]);id=v;mark()});
    key.pattern='[a-z][a-z0-9_]{0,63}';key.required=true;
    field(line,'Versión',version,v=>{mods.get(id).release=v;mark()});
    edit(a,'Nombre del mod',extra,'name').maxLength=96;edit(a,'Autor',extra,'author').maxLength=128;
    el(a,'p',`${mods.get(id).size} valores cambiados · ${extra.types?.length||0} edificios nuevos · ${Object.keys(map.moves).length} posiciones · ${extra.behaviors?'Con':'Sin'} lógica`);
    const help=article('Archivos y límites de esta edición');
    el(help,'p','Guardar proyecto → .frostmod.zip editable. Extrae la carpeta para abrirla en Mac. Exportar mod → ZIP para jugar. Copia solo este último en FrostFramework/Mods con el juego cerrado.');
    el(help,'p','Edición de datos, sin vista 3D, activos externos, pestañas de MacHome ni pruebas dentro del juego. Windows no puede gastar carbón ni cambiar la temperatura del motor. Prueba los cambios en una ciudad desechable.');
  }
  function catalog(){
    const a=article('Edificios y recetas');
    const options=Object.entries(names()).sort(byName);
    if(!selectedID)selectedID=options[0][0];
    const search=field(a,'Buscar por nombre o identificador','',filter);
    const list=select(a,'Original',selectedID,options,k=>{selectedID=k;details()});
    const card=el(a,'section');
    function filter(){
      const q=search.value.toLowerCase();list.replaceChildren();
      for(const [k,name] of options)if((name+' '+k).toLowerCase().includes(q))list.add(new Option(name,k));
      selectedID=list.value;details();
    }
    function details(){
      card.replaceChildren();if(!selectedID)return;
      const k=selectedID,changes=mods.get(id),base=data.types[k];
      el(card,'p',k+(base?' · '+base.panel+' · '+base.access:''));
      const grid=el(card,'div','','grid');
      for(const f of data.objects[k].fields){
        const key=[k,f.group,f.resource].join('.'),v=changes.get(key)??f.base;
        const input=field(grid,`${f.group} · ${f.resource} (base ${f.base})`,v,value=>{
          const n=f.type==='float32'?Math.fround(Number(value)):Number(value);
          if(n===f.base)changes.delete(key);else changes.set(key,n);mark();
        });input.type='number';input.step=f.type==='float32'?'any':'1';input.min='0';
      }
      const line=row(card);
      button(line,'Restablecer original',()=>{for(const key of changes.keys())if(key.startsWith(k+'.'))changes.delete(key);mark();details()});
      if(base)button(line,'Crear edificio a partir de esta base',()=>{
        if(extra.types?.length>=16)return say('Máximo de 16 tipos.',true);
        (extra.types??=[]).push({id:crypto.randomUUID().replaceAll('-',''),base:k,title:names()[k]+' adicional',description:'',asset:'',costs:{...base.costs}});
        mark();show('Mis edificios');
      },'primary');
    }
    details();
  }
  function types(){
    if(!extra.types?.length)el(article('Mis edificios'),'p','Elige un original en Edificios y recetas y pulsa Crear edificio.');
    for(const t of extra.types||[]){
      const a=article(names()[t.base]);const base=data.types[t.base];
      el(a,'p',base.access+' · '+base.panel+' · '+t.id);
      edit(a,'Nombre',t,'title').maxLength=64;edit(a,'Descripción',t,'description').maxLength=160;
      const grid=el(a,'div','','grid');
      for(const k in t.costs)edit(grid,k,t.costs,k,'number').step=k==='hours'?'any':'1';
      function option(label,key,values){select(a,label,t[key]||'',[['','Heredar'],...values.map(v=>[v,v])],v=>{if(v)t[key]=v;else delete t[key];mark()})}
      option('Categoría','categoryOverride',data.tabs);
      if(base.scenarios.length)option('Escenario','scenario',base.scenarios);
      const line=row(a);
      button(line,'Editar lógica del mod',()=>show('Comportamientos'));
      button(line,'Quitar edificio',()=>{if(confirm('¿Retirar '+t.title+'?')){extra.types=extra.types.filter(v=>v!==t);mark();show(page)}},'danger');
    }
  }
  function terrain(){
    const a=article('Mapa · recursos y puntos de escena');
    select(a,'Escena',map.scene,Object.entries(data.maps).map(([k,m])=>[k,m.title]).sort(byName),k=>{
      if(!Object.keys(map.moves).length||confirm('Cambiar el mapa descarta las posiciones editadas.')){map=newMap(k);selectedPoint=null;mark()}
      show(page);
    });
    const points=data.maps[map.scene].points,keys=Object.keys(points);
    selectedPoint??=keys[0];
    const cols=el(a,'div','','grid'),canvas=el(cols,'canvas'),fields=el(cols,'div');
    canvas.width=canvas.height=700;
    const ctx=canvas.getContext('2d'),pos=k=>map.moves[k]?.after||points[k].pos;
    const scale=320/Math.max(1,...keys.flatMap(k=>points[k].pos.map(Math.abs)));
    const display=k=>pos(k).map(n=>350+scale*n);
    function draw(){
      ctx.clearRect(0,0,700,700);
      for(let r=50;r<=350;r+=50){ctx.strokeStyle='#234252';ctx.beginPath();ctx.arc(350,350,r,0,7);ctx.stroke()}
      for(const k of [...keys,selectedPoint]){ctx.fillStyle=k===selectedPoint?'#ffd17a':map.moves[k]?'#ff9567':'#99d7f7';ctx.beginPath();ctx.arc(...display(k),k===selectedPoint?7:2.6,0,7);ctx.fill()}
    }
    function controls(){
      fields.replaceChildren();draw();const key=selectedPoint;
      select(fields,'Punto',key,keys.map(k=>[k,points[k].label+' · '+k.slice(0,8)]),k=>{selectedPoint=k;controls()});
      el(fields,'p','Haz clic para seleccionar. Arrastra para mover o edita las coordenadas X y Z. Se muestran todas las variantes.');
      const coords=[...pos(key)];
      for(const i of [0,1]){const input=field(fields,i?'Z':'X',coords[i],v=>{coords[i]=Math.fround(Number(v));move(key,coords)});input.type='number';input.step='any'}
      button(fields,'Restablecer posición',()=>{delete map.moves[key];mark();controls()});
    }
    function move(key,after){const before=points[key].pos;if(after.every((n,i)=>n===before[i]))delete map.moves[key];else map.moves[key]={before,after};mark();draw()}
    const xy=e=>{const r=canvas.getBoundingClientRect();return [(e.clientX-r.left)*700/r.width,(e.clientY-r.top)*700/r.height]};
    let start=null;
    canvas.onpointerdown=e=>{const [x,y]=start=xy(e);const dist=k=>Math.hypot(display(k)[0]-x,display(k)[1]-y);selectedPoint=keys.reduce((a,b)=>dist(a)<dist(b)?a:b);canvas.setPointerCapture(e.pointerId);controls()};
    canvas.onpointerup=e=>{const end=xy(e);if(start&&Math.hypot(end[0]-start[0],end[1]-start[1])>4)move(selectedPoint,end.map(v=>Math.fround((v-350)/scale)));start=null;controls()};
    controls();
  }
  function menu(){
    const a=article('Menú principal');
    const plan=extra.menu?JSON.parse(extra.menu):{schema:'FrostMenu/1',x:638,y:369,scale:95,gap:2,items:data.buttons.map(id=>({id,text:'',visible:!['CONTINUE_BUTTON','CUSTOM_SCENARIO_BUTTON'].includes(id)}))};
    const sync=()=>{extra.menu=JSON.stringify(plan);extra.exportMenu=true;mark()};
    const grid=el(a,'div','','grid');
    for(const k of ['x','y','scale','gap'])field(grid,k,plan[k],v=>{plan[k]=Number(v);sync()}).type='number';
    for(const item of plan.items){const r=row(a);const box=el(r,'input');box.type='checkbox';box.checked=item.visible;box.onchange=()=>{item.visible=box.checked;sync()};field(r,item.id,item.text,v=>{item.text=v;sync()}).maxLength=56}
    button(a,'Retirar cambios del menú',()=>{delete extra.menu;delete extra.exportMenu;mark();show(page)});
  }
  let treeFrame,treeKind='law';
  window.frostTrees=(source,raw)=>{
    if(!treeFrame?.isConnected||treeFrame.contentWindow!==source)return;
    if(raw)extra.trees=raw;else delete extra.trees;mark();
  };
  window.frostGraphReady=source=>{
    if(treeFrame?.isConnected&&treeFrame.contentWindow===source)source.treeLoad(treeKind,extra.trees||'',map.scene);
  };
  function treesPage(){
    const line=row(area);
    for(const [k,title] of [['law','Leyes'],['tech','Tecnologías'],['event','Eventos'],['dilemma','Dilemas']]){
      button(line,title,()=>{treeKind=k;const frame=treeFrame?.contentWindow;if(frame?.treeLoad)window.frostGraphReady(frame);else show('Árboles')});
    }
    button(line,'JSON avanzado',()=>{treeFrame?.remove();treeFrame=null;if(!area.querySelector('textarea'))treeJSON()});
    treeFrame=el(area,'iframe');treeFrame.title='Editor de árboles';treeFrame.src='trees.html';
  }
  function treeJSON(){
    const a=article('Leyes, tecnologías, eventos y campañas · FrostTrees/1');
    el(a,'p','Pega el documento de cambios en JSON. El framework comprobará los identificadores y efectos al validar el mod. Deja el campo vacío para quitarlo.');
    const box=el(a,'textarea');box.value=extra.trees||'';box.placeholder='{"schema":"FrostTrees/1","changes":[{"type":"law","id":"bc488c39c99517b38f4755d3645b289f","set":{"hope":0.1}}]}';
    box.oninput=()=>{if(box.value.trim())extra.trees=box.value;else delete extra.trees;mark()};
  }
  function logic(){
    loadBehavior(extra.behaviors||'',names(),typeNames(),map.scene,data.maps[map.scene].title,'');
  }
  const sections={'Proyecto':info,'Edificios y recetas':catalog,'Mis edificios':types,'Mapa':terrain,'Menú':menu,'Árboles':treesPage,'Comportamientos':logic};
  function show(name){
    page=name;area.replaceChildren();$('sections').replaceChildren();
    for(const k in sections)button($('sections'),k,()=>show(k),name===k?'active':'');
    if(name==='Comportamientos'&&extra.behaviors)button($('sections'),'Quitar lógica',()=>{if(confirm('¿Retirar la lógica?')){delete extra.behaviors;mark();show(page)}},'danger');
    area.hidden=sections[name]===logic;$('logic').hidden=!area.hidden;sections[name]();
  }
  async function message(action,raw){
    if(action==='behavior'){if(raw)extra.behaviors=raw;else delete extra.behaviors;mark();return}
    if(action==='openCapture')return choose('.json',async f=>receiveBehavior(await f.text(),true),()=>receiveBehavior('',true));
    const isLive=action==='latest';
    try{receiveBehavior(await (await post(action,raw?JSON.parse(raw):{})).text(),isLive)}catch(e){receiveBehavior(e.message,isLive)}
  }
  window.frostWindows={messageHandlers:Object.fromEntries(['behavior','simulate','openCapture','latest'].map(k=>[k,{postMessage:v=>message(k,v)}]))};
  async function output(action){
    const rev=revision;
    try{
      const state={project:JSON.parse(model.write(mods)),extras:extra,scene:map,mode};
      say('Comprobando el proyecto…');const response=await post(action==='check'?'export':action,state);
      const file=await response.blob();if(rev!==revision)throw Error('Proyecto modificado. Repite la operación.');
      if(action==='check')return say('Composición verificada en el lector Windows · Prueba en juego pendiente.');
      const link=document.createElement('a');link.href=URL.createObjectURL(file);link.download=id+(action==='save'?'.frostmod.zip':'-'+state.project.mods[id].version+'.zip');link.click();setTimeout(()=>URL.revokeObjectURL(link.href),30000);
      if(action==='save')dirty=false;
      say(action==='save'?'Proyecto preparado · Comprueba la carpeta de descargas.':'ZIP de datos preparado · Copia una sola versión del ZIP en Mods.');
    }catch(e){say(e.message,true)}
  }
  async function init(){
    data=await (await fetch('catalog')).json();model=frostProject(data);fresh();
    $('new').onclick=()=>{if(guard())fresh()};
    $('open').onclick=()=>{if(guard())choose('.zip',async f=>load(await (await post('open',f)).json()))};
    $('folder').onclick=()=>{
      if(!guard())return;
      const picker=document.createElement('input');picker.type='file';picker.webkitdirectory=true;
      picker.onchange=async()=>{
        try{
          const files=[...picker.files].filter(f=>f.name!=='.DS_Store'&&!f.name.startsWith('._'));
          if(files.length<3||files.length>4||files.some(f=>f.size>1048576||!/^[^/]+\.frostmod\/(Manifest|Overrides\/(Editor|Project|Scene\.frostmap))\.json$/.test(f.webkitRelativePath)))throw Error('Selecciona una carpeta .frostmod de datos básicos.');
          const payload=Object.fromEntries(await Promise.all(files.map(async f=>[f.webkitRelativePath,await f.text()])));
          load(await (await post('folder',payload)).json());
        }catch(e){say(e.message,true)}
      };
      picker.click();
    };
    for(const action of ['save','export','check'])$(action).onclick=()=>output(action);
    $('quit').onclick=async()=>{if(guard()){await post('close');dirty=false;document.body.textContent='Sesión cerrada. Puedes cerrar esta pestaña.'}};
    setInterval(()=>post('ping').catch(()=>say('Sin conexión con el editor local. Vuelve a abrir FrostEditor.exe.',true)),30000);
    window.addEventListener('beforeunload',e=>{if(dirty){e.preventDefault();e.returnValue=''}});
    window.addEventListener('keydown',e=>{if((e.ctrlKey||e.metaKey)&&e.key.toLowerCase()==='s'){e.preventDefault();output('save')}});
  }
  init().catch(e=>say(e.message,true));
})();