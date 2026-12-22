// swiftc CheckUI.swift -o <ejecutable> y pasar su ruta absoluta a check.py --web.
// FF_UI_CAPTURE_DIR permite conservar una captura por cliente en una carpeta temporal.
import AppKit
import WebKit

let args = CommandLine.arguments
guard args.count == 3, ["FrostMapEditor", "FrostTrainer"].contains(args[2]),
      let url = URL(string: args[1]), url.scheme == "http", url.host == "127.0.0.1",
      url.port != nil, url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
      url.path.range(of: "^/[0-9a-f]{48}/?$", options: .regularExpression) != nil else {
    print("Uso · CheckUI URL-local FrostMapEditor|FrostTrainer")
    exit(2)
}
let ident = args[2]
let test = #"""
const get = id => document.getElementById(id);
function check(ok, text) {
  if (!ok) throw Error(text + ' · ' + (get('result')?.textContent || get('status').textContent));
}
async function wait(until, label) {
  const end = Date.now() + 18000;
  while (!until() && Date.now() < end) await new Promise(resolve => setTimeout(resolve, 60));
  check(until(), label);
}
function set(id, v) {
  get(id).value = v;
  get(id).dispatchEvent(new Event('change'));
}
function press(selector) {
  const element = document.querySelector(selector);
  check(element && !element.disabled, 'Control no disponible ' + selector);
  element.click();
}
const files = [], blobs = new Map();
const linkClick = HTMLAnchorElement.prototype.click, createURL = URL.createObjectURL;
// Capturar el Blob final sin abrir un diálogo ni escribir en Descargas.
URL.createObjectURL = function(blob) {
  const href = createURL.call(URL, blob);
  blobs.set(href, blob);
  return href;
};
HTMLAnchorElement.prototype.click = function() {
  files.push({name:this.download, blob:blobs.get(this.href)});
};
async function download(id, suffix) {
  const index = files.length;
  press('#' + id);
  await wait(() => files.length > index, 'Falta descarga ' + id);
  const {name, blob} = files[index];
  check(name.endsWith(suffix) && blob && blob.size > 22, 'Archivo no válido ' + name);
  const head = new Uint8Array(await blob.slice(0, 4).arrayBuffer());
  check(head.join(',') === '80,75,3,4', 'Cabecera ZIP no válida');
  return new File([blob], name, {type:'application/zip'});
}
function reopen(file) {
  const transfer = new DataTransfer();
  transfer.items.add(file);
  get('file').files = transfer.files;
  get('file').dispatchEvent(new Event('change'));
}
async function trainer() {
  await wait(() => !get('save').disabled, 'Catálogo de ciudad');
  function choose(key, n) { press('[name="' + key + '"][value="' + n + '"]'); }
  choose('wood', 50);
  choose('hope', 5);
  choose('research', 2);
  choose('gathering', 2);
  set('scenario', 'BUILDERS');
  set('day', 12);
  set('repeat', 7);
  choose('steel_plates', 1);
  const summary = () => get('summary').innerText;
  const before = summary();
  for (const word of ['Madera +50', '×2', 'Aleaciones de acero +1', '12–18']) {
    check(before.includes(word), 'Resumen incompleto ' + word);
  }
  set('scenario', 'all');
  check(!summary().includes('Aleaciones'), 'Material fuera del escenario');
  press('#undo');
  check(summary() === before, 'Deshacer ajustes');
  const file = await download('save', '.frosttrainer.zip');
  press('#reset');
  check(get('export').disabled, 'Restablecer ajustes');
  reopen(file);
  await wait(() => summary() === before, 'Reabrir ajustes');
  await download('export', 'frosttrainer_ajustes.zip');
}
async function map() {
  const ready = () => !document.body.classList.contains('busy');
  await wait(() => ready() && get('stats').textContent, 'Catálogo del mapa');
  check(get('scene').options.length === 14, 'Escenas del catálogo');
  const scene = '0d8ed6c5';
  set('scene', scene);
  press('#new');
  await wait(ready, 'Crear mapa');
  check(get('scene').value === scene && !get('status').classList.contains('error'), 'Escena de otoño');
  const plan = get('map'), rect = plan.getBoundingClientRect();
  check(rect.width > 240 && rect.height > 240, 'Plano demasiado pequeño');
  // Un puntero sintético no puede adquirir captura real en WebKit.
  const capture = plan.setPointerCapture;
  plan.setPointerCapture = () => {};
  async function stroke(tool, a, b) {
    press('[data-tool="' + tool + '"]');
    for (const [type, point] of [['pointerdown',a], ['pointermove',b], ['pointerup',b]]) {
      const [x,y] = screen(point);
      plan.dispatchEvent(new PointerEvent(type, {clientX:rect.left+x,clientY:rect.top+y,
                          pointerId:41, isPrimary:true, button:0, pointerType:'mouse'}));
    }
    await wait(ready, tool);
    check(!get('status').classList.contains('error'), tool);
  }
  try {
    set('kind', 'Wood');
    set('amount', 45);
    await stroke('resource', [36,-24], [36,-24]);
    check(get('objects').selectedOptions[0].text.includes('45'), 'Pila de madera');
    press('#undo');
    await wait(ready, 'Deshacer pila');
    check(get('undo').disabled && get('objects').options.length === 2, 'Retirar pila');
    await stroke('resource', [36,-24], [36,-24]);
    const before = state.samples;
    await stroke('raise', [36,-24], [41,-23]);
    check(before !== state.samples, 'Trazo sin relieve');
    const changed = state.samples;
    press('#depth');
    check(spatial && !get('surface').hidden, 'WebGL 2');
    press('#right');
    set('sun', '18');
    press('#plus');
    const test = [36,-24], back = world(screen(test));
    check(back && Math.hypot(back[0]-test[0],back[1]-test[1])<.01, 'Selección en 3D');
    check(terrain.gl.getError() === 0, 'Error al dibujar la malla');
    await stroke('lower', test, [38,-23]);
    check(changed !== state.samples, 'Pincel 3D sin efecto');
    press('#undo');
    await wait(ready, 'Deshacer pincel 3D');
    check(changed === state.samples, 'No se recuperó la altura');
    press('#depth');
  } finally { plan.setPointerCapture = capture; }
  const after = state.samples;
  const file = await download('save', '.frostproject');
  press('#new');
  await wait(ready, 'Reiniciar escena');
  check(get('objects').options.length === 2, 'Mapa nuevo con restos de edición');
  reopen(file);
  await wait(ready, 'Reabrir mapa');
  check(after === state.samples && get('objects').options[2]?.text.includes('45'), 'Relieve o pila perdidos');
  await download('export', '.zip');
  set('objects', get('objects').options[2].value);
  press('#depth');
  press('#left');
  press('#plus');
}
try {
  if (ident === 'FrostTrainer') await trainer();
  else await map();
  check(document.documentElement.scrollWidth <= innerWidth, 'Desbordamiento horizontal');
  return files.map(f => f.name + ' (' + f.blob.size + ')').join(' · ');
} finally {
  HTMLAnchorElement.prototype.click = linkClick;
  URL.createObjectURL = createURL;
}
"""#

final class LocalCheck: NSObject, WKNavigationDelegate {
    func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) {
        view.callAsyncJavaScript(test, arguments: ["ident": ident], in: nil, in: .page) { result in
            switch result {
            case .failure(let error):
                let info = (error as NSError).userInfo
                print(ident, info["WKJavaScriptExceptionMessage"] ?? error.localizedDescription)
                exit(1)
            case .success(let value):
                print("WebKit ·", ident, "·", value)
            }
            guard let dir = ProcessInfo.processInfo.environment["FF_UI_CAPTURE_DIR"] else { exit(0) }
            let output = URL(fileURLWithPath: dir, isDirectory: true).appendingPathComponent(ident + ".png")
            view.takeSnapshot(with: nil) { image, _ in
                guard let tiff = image?.tiffRepresentation,
                      let rep = NSBitmapImageRep(data: tiff),
                      let data = rep.representation(using: .png, properties: [:]) else { exit(3) }
                do {
                    try data.write(to: output, options: .withoutOverwriting)
                    exit(0)
                } catch {
                    print("Error de captura ·", error.localizedDescription)
                    exit(3)
                }
            }
        }
    }
}

NSApplication.shared.setActivationPolicy(.prohibited)
let config = WKWebViewConfiguration()
config.websiteDataStore = .nonPersistent()
let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 1280, height: 900), configuration: config)
let delegate = LocalCheck()
view.navigationDelegate = delegate
view.load(URLRequest(url: url))
DispatchQueue.main.asyncAfter(deadline: .now() + 60) { print(ident, "· tiempo agotado"); exit(2) }
RunLoop.main.run()
