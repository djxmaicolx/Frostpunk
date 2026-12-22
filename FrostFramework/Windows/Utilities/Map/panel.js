'use strict';
const $ = id => document.getElementById(id);
const canvas = $('map'), ctx = canvas.getContext('2d');
const relief = document.createElement('canvas'), pixels = 512;
relief.width = relief.height = pixels;
let catalog, state, selected, active = 'select', busy = false, dirty = false, closed = false;
let view, gesture, cursor, original = [], heights;
let terrain, spatial = false;
const brushes = ['raise','lower','level','smooth'];
const messages = {
  MAP_POLAR_BLOCKED:'La parcela se solapa con una calle, una pila, otra parcela o el límite del mapa.',
  MAP_POLAR_RESERVED_OR_DEPTH:'Esa parcela cae dentro de la reserva del centro o fuera de los anillos.',
  EDITOR_BRUSH_OUTSIDE:'El trazo se sale del mapa.',
  EDITOR_BRUSH_NO_CHANGE:'El trazo no cambió el relieve.',
  EDITOR_CENTER_IN_USE:'Retira las construcciones radiales y las calles antes de trasladar el centro.',
  MAP_NO_GAME_CHANGES:'Haz un cambio de relieve, posición u objetos antes de exportar.',
  MAP_PROFILE_MISMATCH:'El proyecto no corresponde al perfil de este juego.',
  EDITOR_ARCHIVE_DIGEST:'El contenido no coincide con la huella del proyecto.',
  ROLE_AMOUNT:'Indica una cantidad entera entre 1 y 1 000 000.',
  MAP_INVALID_COUNT:'Indica una cantidad entera entre 1 y 1 000 000.',
  EDITOR_ENDLESS_HEIGHT:'Modifica el relieve o retira la ficha antes de guardar.',
  ENDLESS_LABEL:'Completa los tres textos de la ficha sin usar la barra vertical.'
};
function report(text, error = false) {
  $('status').classList.toggle('error', error);
  $('status').textContent = text;
}
async function request(route, data = {}) {
  const response = await fetch(route, {method:'POST', body:route === 'open' ? data :
    JSON.stringify({...data,revision:state?.revision})});
  if (!response.ok) {
    const reason = (await response.json()).error;
    throw new Error(messages[reason] || reason);
  }
  return response.headers.get('Content-Type').startsWith('application/zip') ? response.blob() : response.json();
}
async function run(label, fn) {
  if (busy || closed) return;
  busy = true;
  document.body.classList.add('busy');
  report(label);
  try { await fn(); }
  catch (e) { report(e.message || 'El editor no responde.', true); }
  finally { busy = false; document.body.classList.remove('busy'); }
}
function option(parent, value, text) { parent.add(new Option(text, value)); }
function object(id) {
  if (id === 'center') return {name:'Centro de la ciudad',pos:state.center};
  if (state.points[id]) return {name:state.points[id].label,pos:state.moves[id]?.after || state.points[id].pos};
  return state.objects.find(o => o.id === id);
}
function choose(id) {
  const target = object(id);
  selected = target ? id : null;
  $('objects').value = selected || '';
  const fixed = !target || (id === 'center' && state.fixed) || (state.blank && !!state.points[id]);
  for (const [index, field] of ['x','z'].entries()) {
    $(field).value = target ? Number(target.pos[index].toFixed(3)) : '';
    $(field).disabled = fixed;
  }
  $('move').disabled = fixed;
  $('quantity').hidden = target?.role?.kind !== 'Recurso';
  $('units').value = target?.amount ?? '';
  $('remove').disabled = !target || id === 'center' || !!state.points[id];
  $('reset').disabled = fixed || !(state.moves[id] || id === 'center');
  paint();
}
function update(next, full, saved = false) {
  const previous = state;
  state = full ? next : {...state, ...next};
  if (next.samples) shade(next.samples);
  if (full) {
    $('scene').value = state.scene;
    $('originals').checked = true;
    original = Object.entries(state.points).map(([id,p]) => ({
      id,label:p.label,color:/forest/i.test(p.label) ? '#46766d' : '#688498'
    }));
    $('card').hidden = state.scene !== 'fb7bd11e';
    $('card').open = !!state.endless;
    fit();
    mode('select');
  }
  if (full || previous.name !== state.name) $('name').value = state.name;
  if (full || JSON.stringify(previous.endless) !== JSON.stringify(state.endless)) {
    $('title').value = state.endless?.name || state.name;
    $('description').value = state.endless?.description || '';
    $('info').value = state.endless?.info || '';
  }
  $('detach').disabled = !state.endless;
  $('undo').disabled = !state.undo;
  $('active').textContent = state.name;
  const added=state.objects.length, moved=Object.keys(state.moves).length;
  const addedLabel=added+(added===1?' añadido':' añadidos');
  const base=catalog.scenes.find(s => s.key===state.scene);
  $('stats').textContent = (state.endless ? 'Ficha propia' : state.name===base.title ? (base.campaign?'Historia':'Infinito') : base.title)
    + ' · ' + addedLabel + ' · ' + moved + (moved===1?' movido':' movidos');
  $('scope').textContent = state.endless ? 'Se añadirá una ficha nueva al selector de Infinito.' :
    'El ZIP modifica la escena base y conserva sus objetos originales.';
  $('warning').textContent = [
    state.outside.length ? 'Hay pilas fuera del límite de construcción. Revisa los puntos rojos antes de exportar.' : '',
    state.blank ? 'Proyecto de lienzo vacío de Mac. El ZIP de Windows incorpora el diseño a la escena original.' : '',
    state.shared.length ? 'El relieve también se usa en ' + state.shared.join(', ') + '.' : ''
  ].filter(Boolean).join(' ');
  $('count').textContent = 'Selección · ' + addedLabel;
  const list = $('objects');
  list.replaceChildren();
  option(list,'','Selecciona un objeto');
  option(list,'center',state.fixed ? 'Centro fijo' : 'Centro de la ciudad');
  for (const [i,o] of state.objects.entries()) option(list,o.id,(i+1)+' · '+o.name+(o.amount>1 ? ' × '+o.amount : '')+(state.outside.includes(o.id)?' · Exterior':''));
  for (const id of Object.keys(state.moves)) option(list,id,'Movido · '+state.points[id].label);
  const target = full ? null : next.selected || selected;
  dirty = !saved;
  selectTarget(target);
}
function selectTarget(id) {
  if (state.points[id] && !state.moves[id]) {
    const list = $('objects');
    if (list.lastElementChild.dataset.temporary) list.lastElementChild.remove();
    option(list,id,'Base · '+state.points[id].label);
    list.lastElementChild.dataset.temporary = 'yes';
  }
  choose(id);
}
function edit(op, fields = {}) {
  run('Aplicando el cambio…',async () => {
    update(await request('edit',{op,...fields}), false);
    report('Cambio aplicado. Guarda el proyecto para conservarlo.');
  });
}
function canDiscard() { return !dirty || confirm('Se perderán los cambios sin guardar. ¿Continuar?'); }
async function create() {
  update(await request('edit',{op:'new',scene:$('scene').value}), true, true);
  report('Usa la rueda para acercar, arrastra para mover y selecciona una herramienta para editar.');
}
function mode(tool) {
  active = tool;
  const brush = brushes.includes(tool);
  for (const b of $('tools').children) b.setAttribute('aria-pressed', b.dataset.tool === tool);
  for (const key of ['resource','structure']) $(key).hidden = tool !== key;
  $('brush').hidden = !brush;
  $('power').hidden = tool === 'level';
  $('tips').textContent = brush ?
    (tool === 'level' ? 'Arrastra para igualar el terreno a la altura inicial.' : 'Haz clic o arrastra. Cada trazo se deshace en un paso.') :
    ({select:'Arrastra un objeto o un punto original. Usa las coordenadas para afinar la posición.',
      pan:'Arrastra el plano. La rueda acerca y aleja desde el puntero.',
      resource:'Pulsa en el mapa para añadir una pila con la cantidad indicada.',
      structure:'Pulsa para colocar. Los edificios se ajustan a parcelas libres del anillo más cercano.'})[tool];
  paint();
}
function assets() {
  $('asset').replaceChildren();
  for (const row of catalog.structures) if (row.category === $('category').value) option($('asset'),row.key,row.name);
}
function download(route) {
  const isSave = route === 'save';
  if (!isSave && state?.blank && !confirm('En Windows este diseño se superpone a la escena original con sus objetos. ¿Exportar así?')) return;
  run(isSave ? 'Comprobando el proyecto…' : 'Validando el ZIP en el compilador de b12…',async () => {
    const blob = await request(route);
    const link = document.createElement('a');
    link.download = state.id + (isSave ? '.frostproject' : '.zip');
    link.href = URL.createObjectURL(blob);
    link.click();
    setTimeout(() => URL.revokeObjectURL(link.href),30000);
    if (isSave) dirty = false;
    report(isSave ? 'Descarga iniciada. Abre el archivo .frostproject para continuar editando.' :
      'ZIP comprobado. Con el juego cerrado copia el ZIP sin extraer en FrostFramework\\Mods.');
  });
}

// El perfil usa alturas binary16. La vista sombrea la pendiente a escala en metros.
function shade(samples) {
  const bytes = atob(samples), n = pixels, amplitude = state.frame[1], step = 64*state.frame[0]/n;
  heights = new Float32Array(n*n);
  for (let i=0;i<heights.length;i++) {
    const h = bytes.charCodeAt(2*i+1)*256 + bytes.charCodeAt(2*i);
    const e = (h>>10)&31, m = h&1023;
    heights[i] = (h&32768 ? -1 : 1)*amplitude*(e ? (1+m/1024)*2**(e-15) : m*2**-24);
  }
  const c = relief.getContext('2d'), img = c.createImageData(n,n);
  for (let i=0;i<heights.length;i++) {
    const h = heights[i], coast = h < -1;
    const dx = (heights[i%n === n-1 ? i : i+1] - heights[i%n ? i-1 : i])/step;
    const dz = (heights[i+n<heights.length ? i+n : i] - heights[i>=n ? i-n : i])/step;
    const light = (dx+dz-.4*Math.hypot(dx,dz)) / Math.sqrt(1+dx*dx+dz*dz);
    const level = Math.min(1,Math.max(0,Math.abs(h)/amplitude));
    const contour = Math.floor(h/4)!==Math.floor((heights[i+1]??h)/4) || Math.floor(h/4)!==Math.floor((heights[i+n]??h)/4);
    const v = light*(coast ? 25 : 74) + level*(coast ? -43 : 48) - (contour ? 14 : 0);
    img.data[4*i] = (coast ? 53 : 148)+v;
    img.data[4*i+1] = (coast ? 102 : 174)+v;
    img.data[4*i+2] = (coast ? 122 : 184)+v;
    img.data[4*i+3] = 255;
  }
  c.putImageData(img,0,0);
}
function fit() {
  if (!state) return;
  const [scale,,x,z] = state.frame;
  const ratio = Math.min(canvas.clientWidth,canvas.clientHeight)/(64*scale);
  view = {x,z,ratio,initial:ratio};
  cursor = null;
  paint();
}
function screen([x,z]) {
  const [u,v]=spatial ? terrain.project(x,z) : [x-view.x,z-view.z];
  return [canvas.clientWidth/2+u*view.ratio,canvas.clientHeight/2+v*view.ratio];
}
function world([x,z]) {
  const u=(x-canvas.clientWidth/2)/view.ratio, v=(z-canvas.clientHeight/2)/view.ratio;
  return spatial ? terrain.pick(u,v) : [view.x+u,view.z+v];
}
function zoom(factor, at = [canvas.clientWidth/2, canvas.clientHeight/2]) {
  if (!view) return;
  const r=view.ratio;
  view.ratio = Math.max(.5*view.initial,Math.min(16*view.initial,view.ratio*factor));
  const shift=(1/r-1/view.ratio);
  const dx=(at[0]-canvas.clientWidth/2)*shift, dz=(at[1]-canvas.clientHeight/2)*shift;
  const [x,z]=spatial ? terrain.plane(dx,dz) : [dx,dz];
  view.x+=x;view.z+=z;
  paint();
}
function orbit(delta) {
  if (!spatial || gesture) return;
  terrain.angle=(terrain.angle+delta+360)%360;
  terrain.pitch=Number($('pitch').value);
  terrain.time=Number($('sun').value);
  cursor=null;
  paint();
}
function depth(enabled) {
  if (!view || gesture) return;
  if (enabled && !terrain) {
    try { terrain=new TerrainView($('surface'),pixels); }
    catch(e) { report(e.message,true);return; }
  }
  spatial=enabled;
  $('orbit').hidden=$('surface').hidden=!enabled;
  $('depth').setAttribute('aria-pressed',String(enabled));
  $('depth').textContent=enabled ? 'Plano' : '3D';
  cursor=null;
  if (enabled) {
    orbit(0);
    report('Relieve 3D · Gira con Q/E. La luz es orientativa y los objetos se muestran como marcadores.');
  } else {
    paint();
    report('Plano · Rueda para acercar, botón secundario para desplazar.');
  }
}
$('depth').onclick=()=>depth(!spatial);
$('left').onclick=()=>orbit(-15);
$('right').onclick=()=>orbit(15);
$('pitch').oninput=$('sun').onchange=()=>orbit(0);
$('surface').addEventListener('webglcontextlost',event=>{
  event.preventDefault();
  gesture=null;terrain=null;depth(false);
  report('Se perdió la vista 3D. El mapa se conserva en el plano.',true);
});
function circle(point,r,fill,stroke,width=1) {
  ctx.beginPath();
  ctx.arc(...point,r,0,2*Math.PI);
  if (fill) {ctx.fillStyle=fill;ctx.fill();}
  if (stroke) {ctx.strokeStyle=stroke;ctx.lineWidth=width;ctx.stroke();}
}
function paint() {
  if (!state || !view) return;
  const w = canvas.clientWidth, h = canvas.clientHeight, d = devicePixelRatio || 1;
  if (canvas.width!==Math.round(w*d) || canvas.height!==Math.round(h*d)) {
    canvas.width=Math.round(w*d);canvas.height=Math.round(h*d);
  }
  ctx.setTransform(d,0,0,d,0,0);
  ctx.clearRect(0,0,w,h);
  const [scale,,x,z]=state.frame, side=64*scale, ratio=view.ratio;
  if (spatial) terrain.draw(view,state.frame,heights,w,h,d);
  else ctx.drawImage(relief,...screen([x-side/2,z-side/2]),side*ratio,side*ratio);
  if ($('limits').checked) for (const ring of state.bounds) {
    ctx.beginPath();
    for (const pos of ring) ctx.lineTo(...screen(pos));
    ctx.closePath();ctx.setLineDash([6,4]);ctx.strokeStyle='#202e37b8';ctx.lineWidth=1.5;ctx.stroke();ctx.setLineDash([]);
  }
  if ($('rings').checked) for (let r=state.base; r<side; r+=state.step) {
    if (!spatial) circle(screen(state.center),r*ratio,null,'#3b586767');
    else {
      ctx.beginPath();
      for (let i=0;i<144;i++) {
        const a=i*Math.PI/72;
        ctx.lineTo(...screen([state.center[0]+r*Math.cos(a),state.center[1]+r*Math.sin(a)]));
      }
      ctx.closePath();ctx.strokeStyle='#3b586767';ctx.lineWidth=1;ctx.stroke();
    }
  }
  if ($('originals').checked) for (const p of original) {
    const moved = state.moves[p.id];
    circle(screen(moved?.after || state.points[p.id].pos),moved ? 4 : 2.5,moved ? '#dd8c2f' : p.color,'#0e2736a3');
  }
  const center=screen(state.center);
  circle(center,9,'#152a38','#f5f6e8',2);
  circle(center,4,'#ffb94e');
  for (const o of state.objects) {
    const pos = screen(o.pos);
    if (o.polar && !spatial) {
      ctx.save();ctx.translate(...pos);ctx.rotate(o.rotation*Math.PI/180);
      const [a,b,c,d]=o.footprint;
      ctx.fillStyle='#192e3d99';ctx.fillRect(a*ratio,b*ratio,(c-a)*ratio,(d-b)*ratio);ctx.restore();
    }
    circle(pos,5,state.outside.includes(o.id) ? '#ff6847' : o.enabled ? '#ffb34e' : '#62737f','#112631',1.5);
  }
  const current=selected && object(selected);
  if (current) {
    const pos=screen(gesture?.moving && gesture.pos ? gesture.pos : current.pos);
    circle(pos,12,null,'#fff',2);circle(pos,10,null,'#142d37');
    ctx.font='13px "Segoe UI", sans-serif';
    const width=ctx.measureText(current.name).width+14;
    const left=Math.max(0,Math.min(w-width,pos[0]-width/2));
    ctx.fillStyle='#112430ed';ctx.fillRect(left,pos[1]-40,width,21);
    ctx.fillStyle='#fff';ctx.fillText(current.name,left+7,pos[1]-25);
  }
  if (cursor && brushes.includes(active)) {
    const r=Math.max(1,Math.min(20,Number($('radius').value))*ratio);
    if (gesture?.path) {
      ctx.beginPath();for (const pos of gesture.path) ctx.lineTo(...screen(pos));
      ctx.lineWidth=2*r;ctx.lineCap='round';ctx.lineJoin='round';ctx.strokeStyle='#ffe2a650';ctx.stroke();
    }
    if (spatial) {
      ctx.beginPath();
      for (let i=0;i<48;i++) {
        const a=i*Math.PI/24;
        ctx.lineTo(...screen([cursor[0]+r/ratio*Math.cos(a),cursor[1]+r/ratio*Math.sin(a)]));
      }
      ctx.closePath();ctx.fillStyle='#fff3d639';ctx.fill();
      ctx.strokeStyle='#ffeabd';ctx.lineWidth=2;ctx.stroke();
    } else {
      circle(screen(cursor),r,'#fff3d639','#142b39',2);
      circle(screen(cursor),r-1,null,'#ffeabd',1);
    }
  }
}
function hit(point) {
  let nearest=12,id=null;
  function check(key) {
    const [x,y]=screen(object(key).pos), dist=Math.hypot(x-point[0],y-point[1]);
    if (dist<=nearest) {nearest=dist;id=key;}
  }
  if ($('originals').checked) for (const o of original) check(o.id);
  check('center');
  for (const o of state.objects) check(o.id);
  return id;
}
function locate(event) {
  const rect=canvas.getBoundingClientRect();
  return [event.clientX-rect.left,event.clientY-rect.top];
}
canvas.onpointerdown = e => {
  if (!view || busy || gesture || !e.isPrimary) return;
  const start=locate(e),pos=world(start);
  canvas.setPointerCapture(e.pointerId);
  gesture={start,pos,x:view.x,z:view.z,id:e.pointerId};
  if (active==='pan' || e.button!==0) gesture.pan=true;
  else if (active==='select') {
    selectTarget(hit(start));
    gesture.moving=!!selected && !(selected==='center' && state.fixed) && !(state.blank && state.points[selected]);
    gesture.pan=!selected;
    if (selected) report(object(selected).name);
  } else if (!pos) {gesture=null;report('Pulsa sobre el terreno.',true);return;}
  else if (brushes.includes(active)) gesture.path=[pos];
  cursor=pos;
  paint();
};
canvas.onpointermove = e => {
  if (!view || busy || !e.isPrimary) return;
  const point=locate(e), g=gesture;
  if (g?.pan) {
    const dx=(point[0]-g.start[0])/view.ratio, dz=(point[1]-g.start[1])/view.ratio;
    const [x,z]=spatial ? terrain.plane(dx,dz) : [dx,dz];
    view.x=g.x-x;view.z=g.z-z;
  }
  cursor=world(point);
  if (!cursor) { $('coords').textContent='Fuera del relieve';paint();return; }
  if (g) {
    g.pos=cursor;
    if (g.path && g.path.length<255) {
      const [x,z]=g.path.at(-1);
      if (Math.hypot(x-cursor[0],z-cursor[1])*view.ratio>3) g.path.push(cursor);
    }
  }
  $('coords').textContent='X '+cursor[0].toFixed(1)+'  ·  Z '+cursor[1].toFixed(1)+' m';
  if (g || brushes.includes(active)) paint();
};
canvas.onpointerup = e => {
  const g=gesture;
  if (!g || g.id!==e.pointerId) return;
  gesture=null;
  const end=locate(e),pos=world(end);
  if (g.pan) return;
  if (!pos) {report('Termina el gesto sobre el terreno.',true);paint();return;}
  if (g.path) edit('stroke',{tool:active,points:[...g.path,pos],radius:+$('radius').value,strength:+$('strength').value});
  else if (g.moving && Math.hypot(end[0]-g.start[0],end[1]-g.start[1])>3) edit('move',{id:selected,pos});
  else if (active==='resource') edit('resource',{key:$('kind').value,amount:+$('amount').value,pos});
  else if (active==='structure') edit('structure',{key:$('asset').value,pos});
  paint();
};
canvas.onpointercancel=()=>{gesture=null;paint();};
canvas.onpointerleave=()=>{cursor=null;paint();};
canvas.oncontextmenu=e=>e.preventDefault();
canvas.onwheel=e=>{e.preventDefault();zoom(e.deltaY<0?1.18:1/1.18,locate(e));};
new ResizeObserver(fit).observe(canvas);
$('plus').onclick=()=>zoom(1.3);
$('minus').onclick=()=>zoom(1/1.3);
$('fit').onclick=fit;
for (const id of ['rings','originals','limits']) $(id).onchange=paint;
for (const button of $('tools').children) button.onclick=()=>mode(button.dataset.tool);
$('category').onchange=assets;
$('objects').onchange=()=>choose($('objects').value);
$('move').onclick=()=>edit('move',{id:selected,pos:[$('x').valueAsNumber,$('z').valueAsNumber]});
$('applyUnits').onclick=()=>edit('amount',{id:selected,amount:$('units').valueAsNumber});
$('reset').onclick=()=>edit('move',{id:selected,pos:selected==='center'?state.originalCenter:state.points[selected].pos});
$('remove').onclick=()=>edit('remove',{id:selected});
$('rename').onclick=()=>edit('rename',{name:$('name').value});
$('attach').onclick=()=>edit('endless',{enabled:true,name:$('title').value,description:$('description').value,info:$('info').value});
$('detach').onclick=()=>edit('endless',{enabled:false});
$('undo').onclick=()=>edit('undo');
$('new').onclick=()=>{if(canDiscard())run('Leyendo escena y relieve…',create);};
$('save').onclick=()=>download('save');
$('export').onclick=()=>download('export');
$('open').onclick=()=>$('file').click();
$('file').onchange=()=>{
  const file=$('file').files[0];
  $('file').value='';
  if (!file || !canDiscard()) return;
  run('Verificando el archivo…',async()=>{
    if(file.size>50*1024*1024)throw new Error('El archivo supera los 50 MiB.');
    update(await request('open',file),true,true);
    report('Proyecto abierto. El original se conserva.');
  });
};
$('close').onclick=()=>{if(canDiscard())run('Cerrando…',async()=>{
  await request('close');closed=true;dirty=false;
  document.querySelector('main').inert=true;document.querySelector('header').inert=true;
  report('Editor cerrado. Puedes cerrar esta pestaña.');
});};
window.addEventListener('beforeunload',e=>{if(dirty){e.preventDefault();e.returnValue='';}});
window.addEventListener('keydown',e=>{
  if (!state || busy || closed || e.target.matches('input,select'))return;
  const key=e.key.toLowerCase();
  if (e.ctrlKey || e.metaKey) {
    if (key==='z'||key==='s') {e.preventDefault();$(key==='z'?'undo':'save').click();}
  } else if (key==='delete') $('remove').click();
  else if (key==='escape') {gesture=null;mode('select');choose(null);}
  else if (key==='q'||key==='e') orbit(key==='q'?-15:15);
  else if (key==='b'||key==='g') mode(key==='b'?'structure':'resource');
});
setInterval(()=>{if(!closed)request('ping').catch(()=>report('Se perdió la conexión con el editor local.',true));},30000);
run('Leyendo el catálogo y el relieve…',async()=>{
  catalog=await request('catalog');
  for (const s of catalog.scenes) option($('scene'),s.key,(s.campaign?'Historia · ':'Infinito · ')+s.title);
  for (const [key,label] of Object.entries(catalog.resources)) option($('kind'),key,label);
  $('kind').value='Wood';
  for (const name of new Set(catalog.structures.map(o=>o.category))) option($('category'),name,name);
  assets();
  if (catalog.current) {update(catalog.current,true);report('Se recuperó el mapa de esta sesión.');}
  else await create();
});
