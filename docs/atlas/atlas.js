import { createMap, clamp, WIDTH, HEIGHT } from './world.js?v=start-1';
import { icon } from './icons.js';
import { anchors as models } from './terrain.js';
import { scenes } from './scenes.js';
import { detectScene } from './local-scenes.js';

const $ = (id) => document.getElementById(id);
const params = new URLSearchParams(location.search);
const es = params.get('lang') === 'es';
const t = (en, spanish) => (es ? spanish : en);
const title = t('Frostland', 'Tierra Helada');
const name = (p) => p[es ? 'es' : 'en'];
const type = {
  city: t('Cities & colonies', 'Ciudades y colonias'),
  outpost: t('Outposts', 'Puestos'),
  resource: t('Resources', 'Recursos'),
  community: t('Communities', 'Comunidades'),
  exploration: t('Exploration', 'Exploración'),
  scenario: t('Scenarios', 'Escenarios'),
};
const climates = {
  before: t('Before the frost', 'Antes del frío'),
  terrain: t('Snowfall', 'Nevada'),
  frozen: t('Full freeze', 'Congelación'),
};
const major = [
  ...models,
  'new-manchester',
  'tesla-city',
  'hot-springs',
  'shipwreck-camp',
  'royal-vault',
  'fortitude-base',
  'great-kiln',
  'weather-station',
  'barons-camp',
  'frozen-whales',
  'nansens-watch',
  'iec-smelter',
];
const glyph = (p) => (p.custom ? 'pin' : p.id === 'old-dreadnought' ? 'ship' : p.type);
const rank = (p) => (major.includes(p.id) ? major.indexOf(p.id) : p.type === 'resource' ? 40 : 30);
const sorted = (s) =>
  s
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .trim()
    .toLowerCase();
const coord = (p) => Math.round(p.x) + ' × ' + Math.round(p.y);
const dist = (a, b) => Math.hypot(a.x - b.x, a.y - b.y);
const cellName = t('Cell', 'Celda'),
  cells = t('cells', 'celdas');
const enabled = new Set(Object.keys(type));
const close =
  '<button class="close" aria-label="' + t('Close', 'Cerrar') + '">' + icon('close') + '</button>';
let places = [],
  routes = [],
  game = 'all',
  paths = true,
  labels = true,
  selected,
  origin,
  pinning = false,
  three = false;
let noticeTimer,
  loading = false;
const orbitControls =
  '<div class="orbit"><div class="row">' +
  '<button class="action" id="around">' +
  t('Surroundings', 'Entorno') +
  '</button>' +
  '<button class="action" id="center">' +
  t('Center', 'Centro') +
  '</button>' +
  '<button class="action" id="inside">' +
  t('Close-up', 'Interior') +
  '</button></div><div class="row">' +
  '<button class="action" id="rotate">' +
  icon('rotate') +
  t('Rotate', 'Girar') +
  '</button>' +
  '<button class="action" id="lighting"></button>' +
  '<button class="action" id="region">' +
  t('Region', 'Región') +
  '</button>' +
  '</div><div id="source" class="meta"></div></div>';
const marks = new Map();
const view = createMap(paint, tap, sceneStatus);
const s = view.state;
const byId = (id) => places.find((p) => p.id === id);
const visible = (p) =>
  (enabled.has(p.type) && (game === 'all' || game === p.game)) || p === selected || p === origin;

function notice(message, persist = false) {
  clearTimeout(noticeTimer);
  $('notice').textContent = message;
  $('notice').hidden = !message;
  if (!persist) noticeTimer = setTimeout(() => ($('notice').hidden = true), 3300);
}
function caption(id, label) {
  $(id).title = label;
  $(id).setAttribute('aria-label', label);
}
function button(id, glyph, label, fn, show = false) {
  caption(id, label);
  $(id).innerHTML = icon(glyph) + (show ? '<span>' + label + '</span>' : '');
  $(id).onclick = fn;
}
function togglePin(on) {
  pinning = on;
  $('map').classList.toggle('pinning', on);
  $('pin').setAttribute('aria-pressed', String(on));
  notice(on ? t('Tap the map to set your starting point', 'Toca el mapa para marcar tu posición') : '', true);
}
function toggleLayers(open) {
  $('layers').setAttribute('aria-expanded', String(open));
  $('layerPanel').hidden = !open;
  if (open) {
    togglePin(false);
    showDetail(null);
  }
  $('inset').hidden = open || !!selected;
}
function showDetail(p) {
  selected = p;
  s.selected = p;
  const panel = $('detail');
  panel.hidden = !p;
  document.body.classList.toggle('details', !!p);
  $('inset').hidden = !!p || !$('layerPanel').hidden;
  view.update();
  if (!p) return;
  const ref = origin || byId('new-london');
  const dx = (p.x - ref.x) / 10,
    dy = (p.y - ref.y) / 10;
  const number = (v) => (Math.round(Math.abs(v) * 10) / 10).toLocaleString(es ? 'es-ES' : 'en-GB');
  const delta = [dx ? number(dx) + (dx > 0 ? ' →' : ' ←') : '', dy ? number(dy) + (dy > 0 ? ' ↓' : ' ↑') : '']
    .filter(Boolean)
    .join('  ·  ');
  const nearby = places.filter((q) => q !== p && visible(q)).sort((a, b) => dist(p, a) - dist(p, b))[0];
  const approx = t('Approximate placement', 'Posición aproximada');
  const context = p.custom ? t('Map pin', 'Posición en el mapa') : p.game + ' · ' + type[p.type];
  const note = p.custom
    ? t('Choose a destination to measure from this point.', 'Elige un destino para medir desde aquí.')
    : p[es ? 'tipEs' : 'tipEn'];
  const hasModel = !p.custom && three;
  const meta = (p.cell ? cellName + ' ' + p.cell + '   ·   ' : p.custom ? '' : approx + '   ·   ') + coord(p);
  panel.innerHTML =
    '<div class="between"><div><small>' +
    context +
    '</small><h2>' +
    name(p) +
    '</h2></div>' +
    close +
    '</div>' +
    '<div class="meta">' +
    meta +
    '</div><p>' +
    note +
    '</p>' +
    (ref !== p && delta
      ? '<div class="bearing"><b>' +
        t('From ', 'Desde ') +
        name(ref) +
        '</b><br>' +
        delta +
        ' &nbsp; / &nbsp; ' +
        number(dist(ref, p) / 10) +
        ' ' +
        cells +
        '</div>'
      : '') +
    '<div class="row"><button id="use" class="action">' +
    icon('pin') +
    (origin === p ? t('Remove pin', 'Quitar marca') : t('Start here', 'Salir de aquí')) +
    '</button>' +
    '<button id="visit" class="action primary">' +
    icon(hasModel ? 'look' : 'search') +
    (hasModel
      ? models.includes(p.id)
        ? t('Explore in 3D', 'Explorar en 3D')
        : t('Explore terrain', 'Ver terreno')
      : t('Zoom in', 'Acercar')) +
    '</button></div>' +
    (hasModel && s.mode && s.zoom > 2.65 ? orbitControls : '') +
    (nearby
      ? '<button class="extra" id="near">' +
        t('Nearby · ', 'Cerca · ') +
        name(nearby) +
        icon('arrow') +
        '</button>'
      : '');
  panel.querySelector('.close').onclick = () => showDetail(null);
  $('use').onclick = () => {
    if (origin === p) {
      origin = null;
      showDetail(p.custom ? null : p);
      notice(t('Pin removed', 'Marca eliminada'));
    } else {
      origin = p;
      showDetail(p);
      notice(t('Starting point set. Choose a destination.', 'Posición marcada. Elige un destino.'));
    }
  };
  $('visit').onclick = () => {
    if (hasModel) {
      s.mode = true;
      modeLabel();
      go3D(p, 'center', true);
      addOrbit(p);
    } else view.focus(p, Math.min(s.zoom * 2.7, 14));
  };
  if ($('rotate')) bindOrbit(p);
  if (nearby) $('near').onclick = () => choose(nearby);
  panel.scrollTop = 0;
}
function addOrbit(p) {
  if (!$('rotate')) {
    $('visit').parentNode.insertAdjacentHTML('afterend', orbitControls);
    bindOrbit(p);
  }
}
function go3D(p, kind, entering = false) {
  const city = ['new-manchester', 'tesla-city'].includes(p.id);
  const wide = {
    'new-london': 37,
    winterhome: 36,
    'outpost-11': 29,
    'site-113': 31,
    'old-dreadnought': 30,
    'the-arks': 28,
    'the-refugees': 38,
  };
  const extent = wide[p.id] || (city ? 40 : 19);
  const width = kind === 'around' ? Math.max(58, extent * 2.35) : kind === 'inside' ? extent * 0.36 : extent;
  const zoom = Math.max(
    2.85,
    Math.min(innerWidth * (innerWidth < 760 ? 0.72 : 0.66), innerHeight * (innerWidth < 760 ? 0.38 : 0.66)) /
      width
  );
  // Use the site's own bearing on entry. A close-up must clear the crater rim.
  const bearing = {
    'old-dreadnought': -0.42,
    'new-london': -0.35,
    winterhome: 0.35,
    'outpost-11': -0.46,
    'the-arks': 0.3,
    'the-refugees': -0.32,
    'site-113': 0.25,
  };
  const angle = entering ? (bearing[p.id] ?? 0) : s.angle;
  const tilt = kind === 'around' ? 0.49 : kind === 'inside' ? 0.73 : 0.6;
  const limit = { 'the-arks': 0.45, 'outpost-11': 0.58, 'the-refugees': 0.6, winterhome: 0.43 };
  view.focus(p, zoom, angle, p.id === 'old-dreadnought' ? tilt + 0.15 : Math.min(tilt, limit[p.id] ?? tilt));
}
function sceneStatus(kind, p) {
  if (kind === 'progress') {
    const meter = $('sceneProgress');
    if (meter && p === selected) {
      const percent = view.detail.progress(p.id);
      if (percent === 100) meter.parentElement.textContent = t('Preparing 3D…', 'Preparando 3D…');
      else meter.textContent = percent + ' %';
    }
    return;
  }
  if (kind === 'failed')
    notice(
      t(
        'Could not load the 3D model. Select Retry to try again.',
        'No se pudo cargar el modelo 3D. Pulsa Reintentar.'
      )
    );
  if (kind === 'invalid')
    notice(
      t(
        'File does not match this scene. Loading the built-in model.',
        'El archivo no corresponde a esta escena. Se cargará el modelo integrado.'
      )
    );
  if (kind === 'error')
    notice(
      t(
        'Some detail could not load. Reload to try again.',
        'Faltan detalles. Recarga para volver a intentarlo.'
      )
    );
  const label = $('source');
  if (!label || !selected) return;
  const id = selected.id,
    detail = view.detail;
  label.replaceChildren();
  const caption = document.createElement('span');
  label.append(caption);
  if (!models.includes(id)) {
    caption.textContent = t('Regional terrain', 'Terreno regional');
    return;
  }
  const action = (title, fn) => {
    const button = document.createElement('button');
    button.textContent = title;
    button.onclick = fn;
    label.append(button);
    return button;
  };
  if (detail.failed(id)) {
    caption.textContent = t('3D model unavailable', 'Modelo 3D no disponible');
    action(t('Retry', 'Reintentar'), () => {
      detail.retry(id);
      go3D(selected, 'center');
      sceneStatus('switch');
    });
  } else if (detail.loaded(id)) {
    const ship = id === 'old-dreadnought';
    caption.textContent = detail.files.has(id)
      ? t('Local model', 'Modelo local')
      : ship
        ? t('Full ship', 'Acorazado completo')
        : t('Starting layout', 'Inicio de partida');
    if (!ship) {
      const light = detail.lightweight(id);
      const button = action(
        light ? t('Full terrain', 'Relieve completo') : t('Light terrain', 'Relieve ligero'),
        () => {
          detail.toggleGround(id);
          sceneStatus('switch');
        }
      );
      button.title = t('Change terrain detail only', 'Cambiar solo el detalle del terreno');
      button.setAttribute('aria-pressed', String(light));
    }
  } else if (!detail.focused(id)) {
    caption.textContent = t('Zoom in to see the model', 'Acércate para ver el modelo');
  } else if (detail.files.has(id)) {
    caption.textContent = t('Opening local model…', 'Abriendo modelo local…');
  } else if (detail.progress(id) === 100) {
    caption.textContent = t('Preparing 3D…', 'Preparando 3D…');
  } else {
    caption.textContent = t('Loading 3D', 'Cargando 3D') + ' ';
    const meter = document.createElement('b');
    meter.id = 'sceneProgress';
    meter.textContent = detail.progress(id) + ' %';
    caption.append(meter);
  }
}
function bindOrbit(p) {
  $('rotate').onclick = () => view.rotateAround(p, Math.PI / 4);
  for (const key of ['around', 'center', 'inside']) $(key).onclick = () => go3D(p, key);
  const light = () => {
    $('lighting').textContent = s.realistic ? t('Realistic', 'Realista') : t('Fast', 'Rápida');
    caption(
      'lighting',
      s.realistic
        ? t('Use fast lighting', 'Usar iluminación rápida')
        : t('Use realistic lighting', 'Usar iluminación realista')
    );
    $('lighting').setAttribute('aria-pressed', String(s.realistic));
  };
  $('lighting').onclick = () => {
    s.realistic = !s.realistic;
    light();
    view.update();
  };
  light();
  sceneStatus('show');
  $('region').onclick = () => {
    view.focus(p, view.homeZoom() * 1.25, 0, 0.65);
    $('rotate').closest('.orbit').remove();
  };
}
function choose(p, focus = true) {
  endSearch();
  togglePin(false);
  toggleLayers(false);
  showDetail(p);
  if (focus && $('rotate')) $('rotate').closest('.orbit').remove();
  if (focus) view.focus(p, clamp(s.zoom, view.homeZoom() * 1.18, view.homeZoom() * 2.5), 0, 0.65);
}
function custom(x, y) {
  return { x, y, id: 'pin', custom: true, en: 'My position', es: 'Mi posición' };
}
function tap(id, pt) {
  if (!$('results').hidden) {
    endSearch();
    return;
  }
  if (!$('layerPanel').hidden) {
    toggleLayers(false);
    return;
  }
  const place = id === 'pin' ? origin : byId(id);
  if (pinning) {
    if (!place && (pt.x < 0 || pt.x > WIDTH || pt.y < 0 || pt.y > HEIGHT)) return;
    origin = place || custom(Math.round(pt.x), Math.round(pt.y));
    choose(origin, false);
  } else if (place) choose(place);
  else showDetail(null);
}
function addMarker(p) {
  const b = document.createElement('button');
  b.dataset.id = p.id;
  b.className = 'mark';
  b.tabIndex = -1;
  b.innerHTML = '<span class="emblem">' + icon(glyph(p)) + '</span><span class="tag">' + name(p) + '</span>';
  b.title = name(p);
  b.setAttribute('aria-label', name(p));
  b.onclick = (e) => {
    if (e.detail === 0) tap(p.id, p);
  };
  $('markers').append(b);
  marks.set(p.id, b);
}
function paint({ w, h, lines, project, state }) {
  if (!places.length) return;
  const z = state.zoom;
  $('north').firstElementChild.style.transform = 'rotate(' + state.angle + 'rad)';
  const interval = [0.2, 0.5, 1, 2, 5, 10, 20, 50, 100, 200].find((n) => n * 10 * z >= 54) || 200;
  $('scale').textContent = interval + ' ' + (interval === 1 ? cellName.toLowerCase() : cells);
  $('scale').style.width = interval * 10 * z + 'px';
  $('inset').lastElementChild.textContent = coord(state);
  const inScene = state.mode && selected && view.detail?.loaded(selected.id);
  if (!inScene && paths && z > 0.28 && z < 4) {
    lines.globalAlpha = clamp(4 - z, 0, 1);
    lines.lineCap = 'round';
    lines.lineJoin = 'round';
    lines.beginPath();
    for (const route of routes) {
      route.forEach(([x, y], i) => {
        const [u, v] = project(x, y);
        if (!i) lines.moveTo(u, v);
        else lines.lineTo(u, v);
      });
    }
    lines.setLineDash([]);
    lines.strokeStyle = '#182a36a8';
    lines.lineWidth = z > 3 ? 4.5 : 3.3;
    lines.stroke();
    lines.strokeStyle = state.night ? '#ffc475' : '#ffdfaa';
    lines.lineWidth = z > 3 ? 2.8 : 1.75;
    lines.setLineDash([6, 4]);
    lines.stroke();
    lines.globalAlpha = 1;
  }
  if (!inScene && origin && selected && origin !== selected && z < 5) {
    lines.beginPath();
    lines.moveTo(...project(origin.x, origin.y));
    lines.lineTo(...project(selected.x, selected.y));
    lines.setLineDash([]);
    lines.lineWidth = 5;
    lines.strokeStyle = '#0d2532a0';
    lines.stroke();
    lines.setLineDash([7, 5]);
    lines.lineWidth = 2.8;
    lines.strokeStyle = '#76f6da';
    lines.stroke();
  }
  const occupied = [];
  const pinned = origin?.custom ? origin : null;
  marks.get('pin').hidden = !pinned;
  const list = [...new Set([selected, origin, ...places].filter(Boolean))];
  for (const p of list) {
    const b = marks.get(p.id);
    const [u, v] = project(p.x, p.y);
    const important = p === selected || p === origin;
    if (!visible(p) || u < 0 || v < 0 || u > w || v > h) {
      b.hidden = true;
      continue;
    }
    const r = rank(p),
      main = r < 8,
      land = r < 19;
    const near = state.mode && models.includes(p.id) && view.detail?.loaded(p.id) && z > 2.65;
    if (near) {
      b.hidden = true;
      continue;
    }
    const px = u,
      py = v;
    const size = main ? 20 : 14;
    const touching = (x, y, a, b) =>
      occupied.some((q) => Math.abs(x - q[0]) < a + q[2] && Math.abs(y - q[1]) < b + q[3]);
    if (!important && touching(px, py, 8, 8)) {
      b.hidden = true;
      continue;
    }
    const tiny = !important && !land && z < 1.38;
    const width = Math.ceil(name(p).length * (main ? (w <= 760 ? 3.9 : 4.7) : 3.6) + 9);
    const tagX = clamp(px, width + 7, w - width - 7);
    const above =
      py > h - 65 || (w < 630 && (p.id === 'old-dreadnought' || p.id === 'winterhome') && py > 205);
    const tagY = py + (above ? -34 : 34);
    const text =
      labels &&
      tagY > (w < 630 ? 180 : 92) &&
      (important || main || (land && z > 0.78) || z >= 1.8) &&
      (important || !touching(tagX, tagY, width, 13));
    b.lastElementChild.style.transform = 'translateX(' + (tagX - px).toFixed(1) + 'px)';
    occupied.push([px, py, tiny ? 6 : size, tiny ? 6 : size]);
    if (text) occupied.push([tagX, tagY, width, 13]);
    const cls =
      'mark ' +
      p.type +
      (above ? ' above' : '') +
      (main ? ' landmark' : '') +
      (tiny ? ' tiny' : '') +
      (!text ? ' muted' : '') +
      (p === selected ? ' selected' : '') +
      (p === origin ? ' origin' : '');
    if (b.className !== cls) b.className = cls;
    b.hidden = false;
    b.style.transform = 'translate(' + px.toFixed(1) + 'px,' + py.toFixed(1) + 'px)';
  }
}
function drawLayers() {
  const panel = $('layerPanel');
  const entry = (id, text, g, checked) =>
    '<label>' +
    icon(g) +
    text +
    '<input type="checkbox" id="' +
    id +
    '" ' +
    (checked ? 'checked' : '') +
    '></label>';
  panel.innerHTML =
    '<div class="between"><h2>' +
    t('Layers', 'Capas') +
    '</h2>' +
    close +
    '</div>' +
    '<select aria-label="' +
    t('Game', 'Juego') +
    '" id="game"><option value="all">' +
    t('Both games', 'Ambos juegos') +
    '</option><option value="FP1">Frostpunk</option><option value="FP2">Frostpunk 2</option></select><hr>' +
    Object.keys(type)
      .map((key) => entry(key, type[key], key, enabled.has(key)))
      .join('') +
    '<hr>' +
    entry('trails', t('Campaign trails', 'Rutas de campaña'), 'route', paths) +
    entry('labels', t('Names', 'Nombres'), 'look', labels) +
    '<hr><button class="action" id="extent">' +
    icon('home') +
    t('Show entire atlas', 'Ver el atlas entero') +
    '</button>';
  panel.querySelector('.close').onclick = () => toggleLayers(false);
  $('game').value = game;
  panel.onchange = () => {
    game = $('game').value;
    for (const key in type) $(key).checked ? enabled.add(key) : enabled.delete(key);
    paths = $('trails').checked;
    labels = $('labels').checked;
    view.update();
  };
  $('extent').onclick = () => {
    toggleLayers(false);
    view.fly({
      x: WIDTH / 2,
      y: HEIGHT / 2,
      angle: 0,
      tilt: 0.35,
      zoom: Math.min(innerWidth / WIDTH, innerHeight / HEIGHT) * 0.92,
    });
  };
}
function endSearch() {
  $('results').hidden = true;
  $('query').blur();
  $('query').value = '';
  $('clear').hidden = true;
}
function search() {
  const value = sorted($('query').value);
  const hits = places.filter((p) =>
    sorted([p.en, p.es, p.game, p.cell, p.region, type[p.type], p.id].join(' ')).includes(value)
  );
  const box = $('results');
  $('clear').hidden = false;
  box.hidden = false;
  box.innerHTML =
    '<small>' +
    hits.length +
    ' ' +
    t('locations', 'lugares') +
    '</small>' +
    (hits.length
      ? ''
      : '<p>' +
        t('Try a location, resource or cell number.', 'Prueba con un lugar, recurso o número de celda.') +
        '</p>');
  for (const p of hits) {
    const b = document.createElement('button');
    b.innerHTML =
      icon(glyph(p)) +
      '<span>' +
      name(p) +
      '</span><span class="meta" style="flex:none">' +
      p.game +
      (p.cell ? ' · ' + p.cell : '') +
      '</span>';
    b.onclick = () => choose(p);
    box.append(b);
  }
  box.scrollTop = 0;
}
function showGuide() {
  const guide = $('guide');
  guide.innerHTML =
    '<div class="between"><div><small>Frostpunk · Frostpunk 2</small><h2>' +
    t('Field guide', 'Guía de campo') +
    '</h2></div>' +
    close +
    '</div><hr>' +
    '<p>' +
    t(
      'Drag to pan. Pinch or scroll to zoom. Right-drag to rotate and tilt the terrain. Use the compass to restore north up.',
      'Arrastra para recorrer el mapa. Pellizca o usa la rueda para acercarte. Arrastra con el botón derecho para girar e inclinar el terreno. La brújula vuelve a orientar el mapa.'
    ) +
    '</p>' +
    '<p>' +
    t(
      'Search by name, resource or cell. Pick a gold marker to explore a settlement. Tap “Set pin” and then the map, or choose “Start here” on a location. Pick a second place for a straight-line measurement.',
      'Busca por nombre, recurso o celda. Pulsa una marca dorada para explorar un asentamiento. Pulsa «Marcar posición» y luego el mapa, o elige «Salir de aquí» en una ficha. Selecciona otro lugar para medir en línea recta.'
    ) +
    '</p>' +
    '<p>' +
    t(
      'The arrows refer to the unrotated map. Trails reflect one campaign. The dashed green line measures distance without checking obstacles or travel time.',
      'Las flechas corresponden al mapa sin girar. Las rutas reflejan una campaña. La línea verde discontinua mide distancia sin comprobar obstáculos ni tiempos de viaje.'
    ) +
    '</p>' +
    '<p class="meta">' +
    t(
      'Keyboard · / search, arrows pan, + and − zoom, Home reset, Esc close.',
      'Teclado · / buscar, flechas mover, + y − zoom, Inicio centrar, Esc cerrar.'
    ) +
    '</p><hr>' +
    '<p class="meta">' +
    t(
      'Unofficial fan atlas by djxmaicolx. Six scenarios use Frostpunk geometry and textures. Each scenario opens with its starting structures. The surrounding terrain, climate and 10 FP1 locations are interpretations. The 76 FP2 points follow the campaign grid. Frostpunk and Frostpunk 2 are by 11 bit studios.',
      'Atlas no oficial de djxmaicolx. Seis escenarios usan la geometría y las texturas de Frostpunk. Cada escenario se abre con sus construcciones iniciales. El terreno circundante, los climas y las 10 posiciones de FP1 son interpretaciones. Los 76 puntos de FP2 siguen la cuadrícula de campaña. Frostpunk y Frostpunk 2 son obras de 11 bit studios.'
    ) +
    '</p>' +
    '<a href="https://github.com/djxmaicolx/Frostpunk/tree/main/Frostland" target="_blank" rel="noopener">' +
    t('View sources on GitHub', 'Ver fuentes en GitHub') +
    '</a>';
  guide.querySelector('button').onclick = () => guide.close();
  guide.showModal();
}
function shareUrl() {
  const url = new URL(location.href);
  url.search = '';
  url.hash = '';
  const q = url.searchParams;
  if (es) q.set('lang', 'es');
  if (selected) q.set('place', selected.id);
  if (origin) q.set('from', origin.custom ? [origin.x, origin.y].join(',') : origin.id);
  q.set('width', innerWidth);
  // A link copied during a flight should open at its destination.
  const { x, y, zoom, angle, tilt } = view.destination;
  q.set('view', [x, y, zoom, angle, tilt].map((n) => Number(n.toFixed(3))).join(','));
  q.set('mode', s.mode ? '3d' : '2d');
  if (s.night) q.set('night', '1');
  if (three) q.set('light', s.realistic ? 'real' : 'fast');
  if (s.climate !== 'terrain') q.set('climate', s.climate);
  if (game !== 'all') q.set('game', game);
  if (enabled.size !== Object.keys(type).length) q.set('types', [...enabled].join(','));
  if (!paths) q.set('paths', '0');
  if (!labels) q.set('labels', '0');
  return url;
}
async function share() {
  const url = shareUrl().href;
  try {
    await navigator.clipboard.writeText(url);
    notice(t('Link to this view copied', 'Enlace a esta vista copiado'));
  } catch {
    const panel = $('link');
    panel.innerHTML =
      '<div class="between"><h2>' +
      t('Copy this link', 'Copia este enlace') +
      '</h2>' +
      close +
      '</div><p><input readonly aria-label="URL"></p>';
    panel.querySelector('button').onclick = () => panel.close();
    panel.showModal();
    const input = panel.querySelector('input');
    input.value = url;
    input.select();
  }
}
function modeLabel() {
  $('scenes').hidden = !three;
  $('mode').textContent = s.mode ? '2D' : '3D';
  $('mode').disabled = !three;
  caption(
    'mode',
    !three
      ? t('3D requires WebGL 2', '3D requiere WebGL 2')
      : s.mode
        ? t('Switch to 2D', 'Cambiar a 2D')
        : t('Switch to 3D', 'Cambiar a 3D')
  );
  if (!three) $('mode').textContent = '2D';
  $('night').innerHTML = icon(s.night ? 'sun' : 'moon');
  caption('night', s.night ? t('Daylight', 'Luz del día') : t('Polar night', 'Noche polar'));
  view.update();
}
function home() {
  endSearch();
  togglePin(false);
  toggleLayers(false);
  showDetail(null);
  view.reset();
}
function bindControls() {
  document.documentElement.lang = es ? 'es' : 'en';
  document.title = title + ' · ' + t('Frostpunk Atlas', 'Atlas de Frostpunk');
  $('brand').querySelector('b').textContent = title;
  $('brand').querySelector('small').textContent = t('Frostpunk Atlas', 'Atlas de Frostpunk');
  $('brand').onclick = home;
  $('query').placeholder = t('Search 86 locations or resources', 'Buscar en 86 lugares y recursos');
  caption('query', $('query').placeholder);
  caption('map', t('Interactive map', 'Mapa interactivo'));
  caption('controls', t('Map controls', 'Controles del mapa'));
  caption('inset', t('Go to a point on the overview', 'Ir a un punto del mapa general'));
  $('query').oninput = search;
  $('query').onfocus = search;
  $('searchBox').onkeydown = (e) => {
    const nodes = [...$('results').querySelectorAll('button')];
    const index = nodes.indexOf(document.activeElement);
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
      e.preventDefault();
      const next = index + (e.key === 'ArrowDown' ? 1 : -1);
      (nodes[next] || $('query')).focus();
    } else if (e.key === 'Enter' && e.target === $('query')) nodes[0]?.click();
  };
  document.addEventListener('pointerdown', (e) => {
    if (!e.target.closest('#searchBox') && !$('results').hidden) endSearch();
  });
  button('find', 'search', t('Search', 'Buscar'), () => $('query').focus());
  button('clear', 'close', t('Close search', 'Cerrar búsqueda'), endSearch);
  button('info', 'info', t('Field guide', 'Guía de campo'), showGuide);
  button('share', 'share', t('Share', 'Compartir'), share, true);
  $('lang').textContent = t('ES', 'EN');
  caption('lang', t('Cambiar a español', 'Switch to English'));
  $('lang').onclick = () => {
    const url = shareUrl();
    url.searchParams.set('lang', t('es', 'en'));
    location.assign(url);
  };
  button('layers', 'layers', t('Layers', 'Capas'), () => toggleLayers($('layerPanel').hidden), true);
  button(
    'pin',
    'pin',
    t('Set pin', 'Marcar posición'),
    () => {
      toggleLayers(false);
      showDetail(null);
      togglePin(!pinning);
    },
    true
  );
  button('scenes', 'scenario', t('Scenarios', 'Escenarios'), () => showScenes(), true);
  $('sceneFiles').onchange = () => {
    const entries = [];
    let skipped = 0;
    for (const f of $('sceneFiles').files) {
      const id = /^(old dreadnought|acorazado)\.glb$/i.test(f.name) ? 'old-dreadnought' : detectScene(f);
      if (id && f.size > 0 && f.size <= 48 * 1024 * 1024) entries.push([id, f]);
      else skipped++;
    }
    $('sceneFiles').value = '';
    view.detail.register(entries);
    showScenes(skipped);
    sceneStatus('switch');
  };
  button('plus', 'plus', t('Zoom in', 'Acercar'), () => view.zoomBy(1.55));
  button('minus', 'minus', t('Zoom out', 'Alejar'), () => view.zoomBy(1 / 1.55));
  button('home', 'home', t('Center on New London', 'Centrar en Nueva Londres'), home);
  caption('north', t('Reset orientation', 'Restablecer orientación'));
  $('north').onclick = () => {
    const { zoom, tilt } = view.destination;
    if (s.mode && selected && models.includes(selected.id) && zoom > 2.65)
      view.focus(selected, zoom, 0, Math.min(tilt, 0.65));
    else view.fly({ angle: 0, tilt: 0.65 });
  };
  $('mode').onclick = () => {
    s.mode = !s.mode;
    modeLabel();
    showDetail(selected);
  };
  $('night').onclick = () => {
    s.night = !s.night;
    modeLabel();
  };
  for (const [key, val] of Object.entries(climates)) {
    const b = document.createElement('button');
    b.innerHTML = icon(key) + val;
    b.setAttribute('aria-pressed', String(key === s.climate));
    b.onclick = async () => {
      if (loading || s.climate === key) return;
      loading = true;
      notice(t('Loading terrain…', 'Cargando terreno…'), true);
      try {
        await view.climate(key);
        notice('');
        $('climates').querySelector('[aria-pressed=true]').setAttribute('aria-pressed', 'false');
        b.setAttribute('aria-pressed', 'true');
      } catch {
        notice(t('Could not load climate. Try again.', 'No se pudo cargar el clima. Inténtalo otra vez.'));
      } finally {
        loading = false;
      }
    };
    $('climates').append(b);
  }
  document.addEventListener('keydown', (e) => {
    if (e.ctrlKey || e.altKey || e.metaKey || document.querySelector('dialog[open]')) return;
    if (e.key === 'Escape') {
      endSearch();
      togglePin(false);
      toggleLayers(false);
      showDetail(null);
      return;
    }
    if (e.target.closest('#searchBox,select,input')) return;
    const moves = { ArrowUp: [0, -72], ArrowDown: [0, 72], ArrowLeft: [-72, 0], ArrowRight: [72, 0] };
    if (moves[e.key]) view.move(...moves[e.key]);
    else if (e.key === '/') $('query').focus();
    else if (['+', '='].includes(e.key)) view.zoomBy(1.4);
    else if (e.key === '-') view.zoomBy(0.71);
    else if (e.key === 'Home') home();
    else return;
    e.preventDefault();
  });
}
async function init() {
  $('loader').querySelector('span').textContent = title;
  const requested = params.get('climate');
  const key = Object.hasOwn(climates, requested) ? requested : 'terrain';
  const [data] = await Promise.all([fetch('./data/places.json').then((r) => r.json()), view.climate(key)]);
  places = data.places.sort((a, b) => rank(a) - rank(b));
  routes = data.routes;
  places.forEach(addMarker);
  addMarker(custom(0, 0));
  const start = params.get('from') || '';
  origin = byId(start);
  if (/^\d{1,4},\d{1,4}$/.test(start)) {
    const [x, y] = start.split(',').map(Number);
    if (x <= WIDTH && y <= HEIGHT) origin = custom(x, y);
  }
  selected = params.get('place') === 'pin' ? origin : byId(params.get('place'));
  if (['FP1', 'FP2'].includes(params.get('game'))) game = params.get('game');
  if (params.has('types'))
    for (const k in type) if (!params.get('types').split(',').includes(k)) enabled.delete(k);
  paths = params.get('paths') !== '0';
  labels = params.get('labels') !== '0';
  s.night = params.get('night') === '1';
  const pos = (params.get('view') || '').split(',').map(Number);
  const shared = pos.length === 5 && pos.every((n) => isFinite(n) && Math.abs(n) < 10000);
  let reframe = false;
  if (shared) {
    [s.x, s.y, s.zoom, s.angle, s.tilt] = pos;
    const oldWidth = Number(params.get('width'));
    if (selected && oldWidth > 0 && Math.abs(oldWidth - innerWidth) > 130) {
      const close = s.zoom > 2.65 && models.includes(selected.id) && params.get('mode') !== '2d';
      s.zoom = clamp((s.zoom * innerWidth) / oldWidth, close ? 2.85 : 0.2, close ? 88 : 16);
      s.x = selected.x;
      s.y = selected.y;
      reframe = close;
    }
  } else if (selected) {
    s.x = selected.x;
    s.y = selected.y;
    s.zoom = view.homeZoom() * 1.3;
  }
  bindControls();
  drawLayers();
  modeLabel();
  showDetail(selected);
  $('loader').hidden = true;
  const lost = () => {
    three = false;
    s.mode = false;
    modeLabel();
    showDetail(selected);
  };
  if (
    window.WebGL2RenderingContext &&
    $('relief').getContext('webgl2', { alpha: true, antialias: true, powerPreference: 'low-power' })
  ) {
    try {
      await view.enable3D(places, lost);
      three = true;
      if (params.has('light')) s.realistic = params.get('light') === 'real';
      s.mode = params.get('mode') !== '2d';
      if (reframe) view.focus(selected, s.zoom, s.angle, s.tilt, false);
      modeLabel();
      showDetail(selected);
      if (params.get('close') === '1' && selected && !selected.custom && s.mode) $('visit').click();
      if (params.get('scenes') === '1') showScenes();
    } catch {
      lost();
    }
  }
}
init().catch(() => {
  $('loader').innerHTML =
    '<p>' +
    t('Unable to load the map.', 'No se pudo cargar el mapa.') +
    '</p><a href="">' +
    t('Retry', 'Reintentar') +
    '</a><a href="https://github.com/djxmaicolx/Frostpunk/tree/main/Frostland">' +
    t('View still maps', 'Ver mapas estáticos') +
    '</a>';
});
function showScenes(skipped = 0) {
  const dialog = $('library'),
    d = view.detail;
  const titles = {
    'new-london': t('A New Home', 'Un Nuevo Hogar'),
    winterhome: t('The Fall of Winterhome', 'La Caída de Invernia'),
    'old-dreadnought': 'Old Dreadnought',
    'outpost-11': t('On the Edge', 'Al Límite'),
    'the-arks': t('The Arks', 'Las Arcas'),
    'the-refugees': t('The Refugees', 'Los Refugiados'),
    'site-113': t('The Last Autumn', 'El Último Otoño'),
  };
  dialog.innerHTML =
    '<div class="between"><div><small>' +
    title +
    '</small><h2>' +
    t('3D scenarios', 'Escenarios 3D') +
    '</h2></div>' +
    close +
    '</div>' +
    '<p>' +
    t(
      'Choose a scenario to see its starting layout, or visit the Old Dreadnought. Only the selected model loads.',
      'Elige un escenario para verlo al inicio de la partida o visita el Viejo Acorazado. Solo se carga el modelo seleccionado.'
    ) +
    '</p>' +
    '<div class="destinations"></div><details ' +
    (d.files.size || skipped ? 'open' : '') +
    '><summary>' +
    t('Optional local models', 'Modelos locales opcionales') +
    '</summary><div class="row"><button id="pick" class="action primary">' +
    icon('scenario') +
    t('Choose GLB files', 'Elegir archivos GLB') +
    '</button>' +
    (d.files.size
      ? '<button id="unload" class="action">' + t('Clear local files', 'Quitar archivos') + '</button>'
      : '') +
    '</div>' +
    (skipped
      ? '<p role="alert">' +
        t('Unrecognized or oversized files skipped', 'Archivos omitidos por nombre o tamaño') +
        ' · ' +
        skipped +
        '</p>'
      : '') +
    '<p class="meta">' +
    t(
      'Compatible GLB files replace the built-in models in this tab. They are never uploaded. Reloading the page clears your selection.',
      'Los GLB compatibles sustituyen los modelos integrados en esta pestaña. No se suben a Internet. La selección se borra al recargar.'
    ) +
    '</p></details>';
  const list = dialog.querySelector('.destinations');
  for (const id of models) {
    const p = byId(id),
      has = d.files.has(id);
    const b = document.createElement('button');
    b.dataset.place = id;
    b.innerHTML =
      icon(glyph(p)) +
      '<span>' +
      name(p) +
      '<span class="meta">' +
      titles[id] +
      '</span></span><small>' +
      (has
        ? 'Local'
        : (scenes[id][1] / 1000000).toLocaleString(es ? 'es-ES' : 'en-US', {
            maximumFractionDigits: 1,
          }) + ' MB') +
      '</small>' +
      icon('arrow');
    b.onclick = () => {
      dialog.close();
      choose(p, false);
      if (d.failed(id)) d.retry(id);
      $('visit').click();
    };
    list.append(b);
  }
  dialog.querySelector('.close').onclick = () => dialog.close();
  $('pick').onclick = () => $('sceneFiles').click();
  if ($('unload'))
    $('unload').onclick = () => {
      d.clear();
      showScenes();
      sceneStatus('switch');
    };
  if (!dialog.open) dialog.showModal();
}
