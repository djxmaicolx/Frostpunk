import SwiftUI
import WebKit

struct TreePane: View {
    @ObservedObject var s: Studio
    private var history: History<String?> {
        s.section == .land ? s.landHistory : s.section == .menu ? s.menuHistory : s.treeHistory
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(s.extra.name.isEmpty ? s.active : s.extra.name).bold().lineLimit(1)
                if s.dirty { Circle().fill(amber).frame(width: 7, height: 7) }
                if s.section == .menu {
                    Toggle(tr("Incluir en ZIP y prueba"), isOn: Binding(get:{ s.extra.exportMenu == true },set:{ s.extra.exportMenu = $0 }))
                        .toggleStyle(.checkbox).help(tr("0.5 · Botones y textos compatibles. Los ajustes y las portadas son locales."))
                } else {
                Text(tr(s.section == .land ? "Diseño local" : "\(s.extra.treeCount) entradas editadas")).foregroundStyle(dim)
                }
                Button { s.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                    .buttonStyle(.borderless).disabled(history.past.isEmpty).help(tr("Deshacer"))
                Button { s.undo(true) } label: { Image(systemName: "arrow.uturn.forward") }
                    .buttonStyle(.borderless).disabled(history.future.isEmpty).help(tr("Rehacer"))
                Spacer()
                if [.laws,.research,.events].contains(s.section) {
                    Button { s.programSelection() } label: { Label(tr("Bloques"),systemImage:"puzzlepiece.extension") }
                }
                Button(tr("Comportamiento original")) {s.originalSheet=s.currentOriginal ?? OriginalRequest(id:"")}
                    .help(tr("Consultar la plantilla vinculada o buscar en el inventario"))
                Button(tr("Guardar proyecto")) { s.saveWorkspace() }.keyboardShortcut("s")
                if s.section == .menu {
                    Menu(tr("Diseño")) {
                        Button(tr("Diseño JSON…")) { s.exportDesign() }
                        Button(tr("Plantilla principal…")) { s.exportMenu() }
                    }.fixedSize().disabled(s.extra.menu == nil)
                    Button(tr("Validar")) { s.cook(.check) }.disabled(!s.extra.includesMenu)
                    Button(tr("Exportar ZIP…")) { s.cook(.zip) }.buttonStyle(GameButton(primary:true)).disabled(!s.extra.includesMenu)
                } else if s.section == .land {
                    Button(tr("Exportar diseño JSON…")) { s.exportDesign() }.disabled(s.extra.land == nil)
                } else {
                    Button(tr("Validar con FrostFramework")) { s.cook(.check) }
                    Button(tr("Exportar ZIP…")) { s.cook(.zip) }.buttonStyle(GameButton(primary:true))
                }
            }.buttonStyle(GameButton()).padding(.horizontal, 15).frame(height: 44).background(GameSurface())
            TreeWeb(s: s).id(EditorLanguage.shared.english)
            if !s.report.isEmpty {
                Text(tr(s.report)).lineLimit(3).foregroundStyle(ice).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(8)
            }
        }.background(ink)
    }
}

struct TreeWeb: NSViewRepresentable {
    @ObservedObject var s: Studio
    final class Bridge: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        let studio: Studio
        static let storeLinks: Set<String> = [
            "https://store.steampowered.com/bundle/11780", "https://store.steampowered.com/app/1125020",
            "https://store.steampowered.com/app/1146960", "https://store.steampowered.com/app/1147010",
            "https://store.steampowered.com/news/app/323190/view/3325369912538283865"
        ]
        var ready = false
        var last: String?
        var current = ""
        var folder: URL { studio.engine.folder.appendingPathComponent("Trees") }
        init(_ s: Studio) { studio = s }
        func userContentController(_ handler: WKUserContentController, didReceive msg: WKScriptMessage) {
            guard msg.frameInfo.isMainFrame, let raw = msg.body as? String, raw.utf8.count <= 1_048_576 else { return }
            if msg.name=="originalSelection" {
                guard let split=raw.firstIndex(of:"|"),raw[..<split]==current,current==mode else {return}
                let selected=String(raw[raw.index(after:split)...])
                let id=current=="menu" ? OriginalRecord.screens[selected] ?? "":selected
                let key=OriginalRecord.index[id]==nil ? "":id
                if current=="land" {if studio.landSelection != key {studio.landSelection=key}}
                else if studio.treeSelection != key {studio.treeSelection=key}
                return
            }
            let value = raw.isEmpty ? nil : raw
            if msg.name == "land" {
                if let value {
                    do { try LandDesign.validate(value) }
                    catch { studio.report = error.localizedDescription; return }
                }
                if current == "land" { last = value }
                studio.landHistory.push(value)
                studio.extra.land = value
            } else if msg.name == "menu" {
                if let value {
                    do { try MenuDesign.validate(value) }
                    catch { studio.report = error.localizedDescription; return }
                }
                if current == "menu" { last = value }
                studio.menuHistory.push(value)
                studio.extra.menu = value
            } else {
                if current != "menu" && current != "land" { last = value }
                studio.treeHistory.push(value)
                studio.extra.trees = value
            }
            studio.invalidate()
        }
        func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) {
            ready = true
            sync(view)
        }
        var mode:String {
            switch studio.section {
            case .land:return "land"
            case .menu:return "menu"
            case .laws:return "law"
            case .research:return "tech"
            case .events:return "event"
            default:return ""
            }
        }
        func sync(_ view: WKWebView) {
            let mode=self.mode
            guard !mode.isEmpty else {return}
            let value = mode == "land" ? studio.extra.land : mode == "menu" ? studio.extra.menu : studio.extra.trees
            guard ready, mode != current || last != value else { return }
            let firstLoad = current.isEmpty
            current = mode
            last = value
            var covers = [[String:String]]()
            if mode == "menu" {
                for asset in studio.extra.assets where asset.png {
                    guard let data = studio.binaries[asset.id], let image = NSImage(data:data) else { continue }
                    let size = image.size
                    let factor = min(1,600/max(1,max(size.width,size.height)))
                    let thumb = NSImage(size:NSSize(width:max(1,size.width*factor),height:max(1,size.height*factor)))
                    thumb.lockFocus()
                    image.draw(in:NSRect(origin:.zero,size:thumb.size))
                    thumb.unlockFocus()
                    if let tiff = thumb.tiffRepresentation, let png = NSBitmapImageRep(data:tiff)?.representation(using:.png,properties:[:]) {
                        covers.append(["id":asset.id,"name":asset.name,"url":"data:image/png;base64,"+png.base64EncodedString()])
                    }
                }
            }
            // Traducir solo los dos rótulos propios de la interfaz de la caché 0.21.3.
            // Se conservan el esquema Frostland/1, los nombres técnicos y los textos del autor.
            let load = """
                if (firstLoad) {
                    const addButton = button, showHint = hint, showLand = renderLand, showItem = inspect, showMenu = renderMenu;
                    // Notificar la última selección de cada pasada, sin escribir en el proyecto.
                    let queued = false;
                    const reportSelection = () => {
                        if (queued) return;
                        queued = true;
                        queueMicrotask(() => {
                            queued = false;
                            const screens = {main:'MainMenuPanel', stories:'MainMenuScenarios', story:'MainMenuScenarios',
                                storyOptions:'MainMenuScenarios', modes:'MainMenuEndlessModeSelection', news:'MainMenuSplashScreen',
                                settings:'MainMenuSettings', dlc:'MainMenuDLC', maps:'MainMenuEndlessConfiguration', difficulty:'MainMenuEndlessConfiguration'};
                            const id = mode === 'land' ? [region.id,variant.bit,site].join(':') :
                                mode === 'menu' ? screens[page] : base(selected)?.id;
                            window.webkit.messageHandlers.originalSelection.postMessage(mode+'|'+(id || ''));
                        });
                    };
                    inspect = function(...args) {const result=showItem(...args);reportSelection();return result};
                    renderMenu = function(...args) {const result=showMenu(...args);reportSelection();return result};
                    renderLand = function() {
                        showLand();
                        reportSelection();
                    };
                    button = (parent, text, ...args) =>
                        addButton(parent, parent === nav && text === 'Frostland' ? landName : text, ...args);
                    hint = (text, ...args) =>
                        showHint(typeof text === 'string' ? text.replace(/^Frostland supera /, landName + ' supera ') : text, ...args);
                }
                treeLoad(section, raw, city, covers);
                if (requestedID && row(requestedID)) focusRow(requestedID);
                """
            let target = studio.treeRequest ?? ""
            studio.treeRequest=nil
            view.callAsyncJavaScript(load, arguments: ["section":mode,"raw":last ?? "","city":studio.city.id,
                "covers":covers,"requestedID":target,"firstLoad":firstLoad,"landName":SectionID.land.rawValue],
                in: nil, in: .page) { [weak self] result in
                if case .failure(let e) = result { self?.studio.report = e.localizedDescription }
            }
        }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            // Solo las fichas de Steam y las notas verificadas tras un clic del usuario.
            if current == "menu", action.navigationType == .linkActivated, action.sourceFrame.isMainFrame,
               let url = action.request.url, Self.storeLinks.contains(url.absoluteString) {
                decisionHandler(.cancel)
                if !NSWorkspace.shared.open(url) { studio.report = "No se pudo abrir la ficha de Steam." }
                return
            }
            decisionHandler(action.request.url?.standardizedFileURL == folder.appendingPathComponent("index.html").standardizedFileURL ? .allow : .cancel)
        }
    }
    func makeCoordinator() -> Bridge { Bridge(s) }
    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.userContentController.add(context.coordinator, name: "land")
        config.userContentController.add(context.coordinator, name: "originalSelection")
        config.websiteDataStore = .nonPersistent()
        let bridge = context.coordinator
        config.userContentController.add(bridge, name: "menu")
        config.userContentController.add(bridge, name: "trees")
        EditorLanguage.localizePanel(config,game:true)
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = bridge
        view.loadFileURL(bridge.folder.appendingPathComponent("index.html"), allowingReadAccessTo: bridge.folder)
        return view
    }
    func updateNSView(_ view: WKWebView, context: Context) { context.coordinator.sync(view) }
    static func dismantleNSView(_ view: WKWebView, coordinator: Bridge) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "land")
        view.configuration.userContentController.removeScriptMessageHandler(forName: "originalSelection")
        view.configuration.userContentController.removeScriptMessageHandler(forName: "menu")
        view.configuration.userContentController.removeScriptMessageHandler(forName: "trees")
    }
}

extension Studio {
    func exportDesign() {
        guard let raw = section == .land ? extra.land : extra.menu else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = section == .land ? "Tierrahelada.json" : "Menu.json"
        panel.message = "Diseño privado con referencias locales. Guarda el .frostmod para conservar los activos. El juego no carga este JSON."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Data(raw.utf8).write(to:url,options:.atomic)
            guard try String(contentsOf:url,encoding:.utf8) == raw else { throw Problem("Copia incompleta.") }
            report = "Diseño exportado."
        } catch { inform(error) }
    }
    func exportMenu() {
        guard let raw = extra.menu else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "mainmenupanel.binarytemplate"
        panel.message = "Plantilla de investigación para uso privado. No se instala en el juego. Los botones nuevos necesitan una acción de mod."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let stage = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(at: stage) }
            try Data(raw.utf8).write(to: stage.appendingPathComponent("menu.json"))
            let result = try editorTool(engine.folder, ["menu", stage.path])
            let bytes = try Data(contentsOf: stage.appendingPathComponent("mainmenupanel.binarytemplate"))
            try bytes.write(to: url, options: .atomic)
            guard try Data(contentsOf: url) == bytes else { throw Problem("No se pudo verificar la copia.") }
            report = result
        } catch { inform(error) }
    }
}
