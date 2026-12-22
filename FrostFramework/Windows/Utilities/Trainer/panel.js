'use strict';

const $ = id => document.getElementById(id);
const main = document.querySelector('main');
const historyStack = [];
let catalog, state, saved, timer, busy = false;

function el(parent, tag, text = '', className = '') {
  const item = document.createElement(tag);
  item.textContent = text;
  if (className) item.className = className;
  parent.append(item);
  return item;
}

async function post(route, data = {}) {
  const response = await fetch(route, {
    method: 'POST',
    body: data instanceof File ? data : JSON.stringify(data)
  });
  if (!response.ok) {
    const body = await response.json().catch(() => ({}));
    throw new Error(body.error || 'Abre de nuevo el panel desde FrostTrainer.');
  }
  return response.headers.get('Content-Type').startsWith('application/zip')
    ? response.blob() : response.json();
}

function saveAs(blob, filename) {
  const link = el(document.body, 'a');
  link.href = URL.createObjectURL(blob);
  link.download = filename;
  link.click();
  link.remove();
  setTimeout(() => URL.revokeObjectURL(link.href), 60000);
}

function dirty() {
  return state && JSON.stringify(state) !== saved;
}

function remember() {
  if (historyStack.length >= 100) historyStack.shift();
  historyStack.push(structuredClone(state));
}

function clock(h) { return String(h).padStart(2, '0') + ':00'; }
function signed(v) { return v > 0 ? '+' + v : String(v); }

function group(parent, key, title, help, steps, values, rate = false) {
  const row = el(parent, 'div', '', 'row');
  const label = el(row, 'div', title);
  if (help) el(label, 'small', help);
  const options = el(row, 'div', '', 'options');
  options.setAttribute('role', 'group');
  options.setAttribute('aria-label', title);
  for (const step of steps) {
    const choice = el(options, 'label');
    const radio = el(choice, 'input');
    radio.type = 'radio';
    radio.name = key;
    radio.value = step;
    radio.checked = values[key] === step;
    radio.classList.toggle('changed', step !== (rate ? 1 : 0));
    el(choice, 'span', rate ? '×' + step : signed(step));
    radio.onchange = () => {
      remember();
      values[key] = step;
      summary();
    };
  }
}

function render() {
  for (const key of ['scenario', 'day', 'hour', 'repeat']) $(key).value = state[key];
  for (const key of ['supplies', 'morale', 'rates']) $(key).replaceChildren();
  const autumn = state.scenario === 'BUILDERS';
  for (const [key, item] of Object.entries(catalog.resources)) {
    if (!item.builders || autumn) {
      group($('supplies'), key, item.title, 'Límite base ' + item.limit, item.steps, state.resources);
    }
  }
  const morale = autumn ? 'Motivación' : state.scenario === 'all' ? 'Esperanza o motivación' : 'Esperanza';
  group($('morale'), 'hope', morale, 'Puntos por habitante, hasta el máximo.', [0, 5, 10], state);
  for (const [key, item] of Object.entries(catalog.rates)) {
    group($('rates'), key, item.title, item.help, [1, 2, 4], state.rates, true);
  }
  summary();
}

function summary() {
  const out = $('summary');
  out.replaceChildren();
  $('result').textContent = '';
  const supplies = Object.entries(catalog.resources).filter(([k]) => state.resources[k])
    .map(([k, item]) => item.title + ' ' + signed(state.resources[k]));
  if (state.hope) supplies.push('Ánimo +' + state.hope);
  if (supplies.length) {
    const days = state.repeat === 1 ? 'Día ' + state.day
      : 'Días ' + state.day + '–' + (state.day + state.repeat - 1);
    el(out, 'small', 'Dilema · ' + days + ' · ' + clock(state.hour));
    el(out, 'p', catalog.scenarios[state.scenario]);
    el(out, 'p', supplies.join(' · '));
  }
  const rates = Object.entries(catalog.rates).filter(([k]) => state.rates[k] > 1)
    .map(([k, item]) => item.title + ' ×' + state.rates[k]);
  if (rates.length) {
    el(out, 'small', 'Todas las partidas');
    el(out, 'p', rates.join(' · '));
  }
  $('export').disabled = !(supplies.length || rates.length);
  if ($('export').disabled) el(out, 'p', 'Elige una cantidad o un multiplicador para preparar el mod.');
  $('undo').disabled = !historyStack.length;
  $('save').textContent = dirty() ? 'Guardar ajustes *' : 'Guardar ajustes';
}

async function run(action) {
  if (busy) return;
  busy = true;
  main.inert = true;
  document.querySelector('nav').inert = true;
  try {
    await action();
  } catch (error) {
    const target = main.hidden ? $('status') : $('result');
    target.textContent = error.message || 'No se pudo completar la operación.';
    target.scrollIntoView({block: 'nearest'});
  } finally {
    main.inert = false;
    document.querySelector('nav').inert = false;
    busy = false;
  }
}

function download(route) {
  if (!$('day').reportValidity()) return;
  run(async () => {
    const mod = route === 'export';
    $('result').textContent = mod ? 'Validando el mod con los datos del juego…' : 'Guardando…';
    const file = await post(route, state);
    saveAs(file, mod ? 'frosttrainer_ajustes.zip' : 'Ajustes.frosttrainer.zip');
    if (!mod) {
      saved = JSON.stringify(state);
      summary();
    }
    $('result').textContent = mod ? 'Mod validado. Comprueba la descarga y sigue estos pasos.'
      : 'Descarga iniciada. Abre este ZIP para seguir editando.';
  });
}

$('save').onclick = () => download('save');
$('export').onclick = () => download('export');
$('open').onclick = () => $('file').click();
$('file').onchange = () => {
  const file = $('file').files[0];
  $('file').value = '';
  if (!file) return;
  run(async () => {
    if (file.size > 8192) throw new Error('Selecciona el ZIP de ajustes de FrostTrainer.');
    const opened = await post('open', file);
    remember();
    state = opened.state;
    saved = JSON.stringify(state);
    render();
    $('result').textContent = 'Ajustes abiertos.';
  });
};
$('undo').onclick = () => {
  if (historyStack.length) { state = historyStack.pop(); render(); }
};
$('reset').onclick = () => {
  remember();
  state = structuredClone(catalog.state);
  render();
};
$('exit').onclick = () => run(async () => {
  if (dirty() && !confirm('Hay ajustes sin guardar. ¿Quieres salir?')) return;
  await post('close');
  clearInterval(timer);
  state = null;
  main.hidden = true;
  document.querySelector('nav').hidden = true;
  $('status').textContent = 'FrostTrainer cerrado. Puedes cerrar esta pestaña.';
});
window.addEventListener('beforeunload', event => {
  if (dirty()) { event.preventDefault(); event.returnValue = true; }
});

run(async () => {
  catalog = await post('catalog');
  state = structuredClone(catalog.state);
  saved = JSON.stringify(state);
  for (const [key, title] of Object.entries(catalog.scenarios)) $('scenario').add(new Option(title, key));
  for (let h = 0; h < 24; h++) $('hour').add(new Option(clock(h), h));
  for (const days of catalog.repeats) $('repeat').add(new Option(days === 1 ? 'Una vez' : days + ' días seguidos', days));
  for (const key of ['scenario', 'day', 'hour', 'repeat']) {
    $(key).onchange = () => {
      if (!$(key).reportValidity()) return;
      remember();
      state[key] = key === 'scenario' ? $(key).value : Number($(key).value);
      if (key === 'scenario' && state.scenario !== 'BUILDERS') {
        for (const [k, item] of Object.entries(catalog.resources)) if (item.builders) state.resources[k] = 0;
      }
      render();
    };
  }
  $('open').disabled = $('save').disabled = false;
  $('status').textContent = '';
  main.hidden = false;
  render();
  timer = setInterval(async () => {
    try { await post('ping'); }
    catch {
      clearInterval(timer);
      $('status').textContent = 'Se perdió la conexión local. Vuelve a abrir FrostTrainer.';
    }
  }, 30000);
});
