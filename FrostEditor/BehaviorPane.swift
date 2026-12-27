import SwiftUI
import WebKit
import CryptoKit
import UniformTypeIdentifiers

extension BuildingProfile {
    static let city = "13c36b98"
    static let root = "573288e006aed9ba644e97598e40f0b8"
    static let workshop = "ef89bf3e0a1a40bfa149355bdc4e83b5"
    static let roots: [String:String] = {
        guard let data = try? readSmall(gameFolder.appendingPathComponent("FrostFramework/Developer/AppEntry/MapProfile.json")),
              let profile = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              let cities = profile["cities"] as? [String:[String:Any]] else { return [city:root] }
        return cities.compactMapValues { $0["root"] as? String }
    }()
    static func destinations(_ scene:String,_ objects:[Placed]) -> [String:Placed] {
        guard let root = roots[scene] else { return [:] }
        var result = [String:Placed]()
        for o in objects where o.enabled && o.role != nil && o.polar != nil {
            if let key = o.buildingID, scene != "0d8ed6c5" || !ObjectRole.homes.contains(key) {
                result[BehaviorWeb.Bridge.template(root,o.id,key)] = o
            }
        }
        return result
    }
    static func checkTargets(_ raw:String, scene:String, objects:[Placed], catalog:Catalog, types:[BuildingType]) throws {
        guard let doc = try JSONSerialization.jsonObject(with:Data(raw.utf8)) as? [String:Any],
              let first = doc["template"] as? String,
              let rest = (doc["templates"] ?? [String]()) as? [String] else {
            throw Problem("Revisa los destinos en Edificios → Lógica del mod → Componente.")
        }
        let live = destinations(scene,objects)
        for key in [first]+rest where key != "$city" && live[key] == nil && !types.contains(where:{$0.id==key}) {
            guard let item = catalog.objects[key], item.category != "Recetas" else {
                throw Problem("Destino huérfano · \(key). Reasígnalo o retíralo en Edificios → Lógica del mod → Componente.")
            }
        }
    }
    static func capabilityWarning(_ raw:String?) -> String {
        guard let raw, let doc = try? JSONSerialization.jsonObject(with:Data(raw.utf8)) as? [String:Any] else { return "" }
        let expressions = (doc["nodes"] as? [[String:Any]] ?? []).compactMap { $0["value"] as? String }
        let lua = ([doc["script"] as? String ?? ""] + expressions).joined(separator:"\n")
        return lua.range(of:#"\bapi\s*(?:[.:]\s*heat\b|\[\s*['"]heat['"]\s*\])"#,options:.regularExpression) == nil ? "" :
            "\nAviso · api.heat está reservada en FrostFramework 0.6 (macOS y Windows). Devuelve unavailable y no emite calor."
    }
    static func candidates(_ objects:[Placed]) -> Set<String> {
        Set(objects.compactMap { o -> String? in
            guard o.enabled, o.role?.kind == .building, o.buildingID == workshop,
                  o.polar != nil else { return nil }
            return BehaviorWeb.Bridge.template(root,o.id,workshop)
        })
    }
    static func validate(_ raw:String, scene:String, objects:[Placed]) throws {
        guard let doc = try JSONSerialization.jsonObject(with:Data(raw.utf8)) as? [String:Any],
              let building = doc["building"] else { return }
        guard scene == city else { throw Problem("Edificio propio requiere Un nuevo hogar.") }
        let valid = candidates(objects)
        guard let first = doc["template"] as? String,
              let extra = (doc["templates"] ?? [String]()) as? [String],
              extra.count < 8, Set([first]+extra).count == 1+extra.count,
              Set([first]+extra).isSubset(of:valid) else {
            throw Problem("Selecciona de 1 a 8 destinos distintos del mapa, activos, con sector y función de Construcción derivada de Taller.")
        }
        func accepts(_ value:Any?, _ limit:Int) -> Bool {
            guard let text = value as? String else { return false }
            return !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty &&
                text.unicodeScalars.count <= limit && !text.contains("@") &&
                text.range(of:#"[\p{C}\p{Z}&&[^ ]]"#,options:.regularExpression) == nil
        }
        guard let data = building as? [String:Any],data.count == (profile(doc) == "MacHome/3" ? 2 : 1),
              accepts(data["description"],160),accepts((doc["panel"] as? [String:Any])?["title"],64) else {
            throw Problem("Edificio propio requiere título de panel y descripción de hasta 64 y 160 caracteres, sin saltos, controles ni @.")
        }
        if profile(doc) == "MacHome/3" {
            func label(_ value:Any?, _ limit:Int) -> Bool {
                accepts(value,limit) && (value as? String)?.rangeOfCharacter(from:CharacterSet(charactersIn:"<>[]")) == nil
            }
            guard let name = data["sheet"] as? String, label(name,12), name == name.trimmingCharacters(in:.whitespaces),
                  !["general","trabajadores"].contains(name.lowercased()) else {
                throw Problem("Elige otro nombre de pestaña de hasta 12 caracteres.")
            }
            guard let panel = doc["panel"] as? [String:Any],
                  let lines = panel["lines"] as? [String], (1...4).contains(lines.count),
                  let buttons = (panel["buttons"] ?? []) as? [[String:String]], buttons.count <= 2,
                  Set(buttons.compactMap { $0["event"] }).count == buttons.count,
                  lines.allSatisfy({ label($0,64) }),
                  buttons.allSatisfy({ label($0["label"],20) && label($0["event"],64) }) else {
                throw Problem("La pestaña nativa admite de 1 a 4 líneas de hasta 64 caracteres y hasta dos botones con rótulos de hasta 20 caracteres y eventos distintos.")
            }
        }
    }
}

struct BehaviorPane: View {
    @ObservedObject var s: Studio
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:12) {
                Text(s.extra.name.isEmpty ? s.active : s.extra.name).bold().lineLimit(1)
                if s.dirty { Circle().fill(amber).frame(width:7,height:7) }
                Button { s.undo() } label: { Image(systemName:"arrow.uturn.backward") }
                    .disabled(s.behaviorHistory.past.isEmpty).help(tr("Deshacer"))
                Button { s.undo(true) } label: { Image(systemName:"arrow.uturn.forward") }
                    .disabled(s.behaviorHistory.future.isEmpty).help(tr("Rehacer"))
                Button(tr("‹ " + (s.currentType?.title ?? s.activeObject?.name ?? s.items[s.picked]?.name ?? "Edificio"))) { s.editingLogic=false }.lineLimit(1)
                Spacer()
                Button(tr("Abrir proyecto…")) { s.openWorkspace() }.keyboardShortcut("o")
                Button(tr("Guardar proyecto")) { s.saveWorkspace() }.keyboardShortcut("s")
                Button(tr("Validar mod")) { s.cook(.check) }
                Button(tr("Exportar ZIP…")) { s.cook(.zip) }.buttonStyle(GameButton(primary:true))
            }.buttonStyle(GameButton()).padding(.horizontal,16).frame(height:45).background(GameSurface())
            ProjectStatus(s:s)
            BehaviorWeb(s:s).id(s.mapSession).id(EditorLanguage.shared.english)
        }.background(ink)
    }
}

struct BehaviorWeb: NSViewRepresentable {
    @ObservedObject var s: Studio

    final class Bridge: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        let studio: Studio
        let session: UUID
        let slot:String?
        let focus:String
        let folder = EditorRuntime.code.appendingPathComponent("Behaviors")
        var ready = false, started = false, pending = false
        var last: String?
        init(_ s:Studio) { studio = s; session = s.mapSession; slot=s.logicSlot; focus=s.logicFocus }
        func webView(_ view:WKWebView, didFinish navigation:WKNavigation!) {
            ready = true
            sync(view)
        }
        func webView(_ view:WKWebView, decidePolicyFor action:WKNavigationAction,
                     decisionHandler:@escaping (WKNavigationActionPolicy)->Void) {
            decisionHandler(action.request.url?.standardizedFileURL == folder.appendingPathComponent("index.html").standardizedFileURL ? .allow : .cancel)
        }
        func sync(_ view:WKWebView) {
            guard ready, !started || last != studio.activeLogic else { return }
            started = true
            last = studio.activeLogic
            var catalog = studio.items.filter { $0.value.category != "Recetas" }
                .mapValues { $0.name }
            for type in studio.extra.definitions { catalog[type.id] = type.title + " · Tipo nuevo" }
            let live = BuildingProfile.destinations(studio.city.id, studio.extra.customGround == nil ? studio.allObjects : [])
            let objects = live.mapValues { $0.name + " · " + String($0.id.prefix(8)) }

            let candidates = studio.city.id == BuildingProfile.city && studio.extra.customGround == nil
                ? Array(BuildingProfile.candidates(studio.allObjects).intersection(objects.keys)).sorted() : []
            view.callAsyncJavaScript("loadBehavior(raw, catalog, objects, city, title, trees, candidates, focus, owned)",
                arguments:["raw":last ?? "", "catalog":catalog, "objects":objects,
                    "candidates":candidates, "focus":focus,"owned":slot != nil,
                    "city":studio.city.id, "title":studio.city.name(studio.mode), "trees":studio.extra.trees ?? ""],
                in:nil,in:.page) { [weak self] result in
                if case .failure(let e) = result { self?.studio.report = e.localizedDescription }
            }
        }
        // El identificador se deriva de la misma identidad estable que publica frostroles.py.
        static func template(_ root:String,_ object:String,_ base:String) -> String {
            let key = object.lowercased().replacingOccurrences(of:"-",with:"")
            return SHA256.hash(data:Data("FrostRole/1/\(root)/\(key)/\(base)".utf8))
                .prefix(16).map { String(format:"%02x",$0) }.joined()
        }
        func userContentController(_ handler:WKUserContentController, didReceive msg:WKScriptMessage) {
            guard session == studio.mapSession, slot == studio.logicSlot, focus == studio.logicFocus, (studio.section == .editor && studio.editingLogic),
                msg.frameInfo.isMainFrame, let raw = msg.body as? String,
                raw.utf8.count <= 1_048_576 else { return }
            if msg.name == "behavior" {
                last = raw.isEmpty ? nil : raw
                studio.behaviorHistory.push(last)
                studio.activeLogic = last
                studio.invalidate()
                return
            }
            guard !pending, let view = msg.webView else { return }
            if msg.name == "openCapture" {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.json]
                panel.title = "Abrir captura de comportamientos · macOS o Windows"
                var output = ""
                if panel.runModal() == .OK, let url = panel.url {
                    do {
                        let handle = try FileHandle(forReadingFrom:url)
                        defer { try? handle.close() }
                        let raw = try handle.read(upToCount:2_097_153) ?? Data()
                        guard raw.count<=2_097_152,
                              let doc = try JSONSerialization.jsonObject(with:raw) as? [String:Any],
                              let state = (doc["output"] as? [String:Any] ?? doc)["state"] as? [String:Any],
                              state["api"] as? Int == 1, state["mods"] is [String:Any]
                        else { throw Problem("Se requiere latest.json de FrostFramework 0.6 de hasta 2 MiB.") }
                        output = String(decoding:raw,as:UTF8.self)
                    } catch { output = error.localizedDescription }
                }
                view.callAsyncJavaScript("receiveBehavior(output,true)",arguments:["output":output],
                                         in:nil,in:.page,completionHandler:nil)
                return
            }
            pending = true
            let revision = studio.revision
            let folder = studio.engine.folder
            let live = msg.name == "latest"
            DispatchQueue.global(qos:.userInitiated).async { [weak self,weak view] in
                let output: String
                do {
                    if live {
                        output = try editorTool(folder, ["inspect-behavior"])
                    } else {
                        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                        try Data(raw.utf8).write(to:file,options:.withoutOverwriting)
                        defer { try? FileManager.default.removeItem(at:file) }
                        output = try editorTool(folder, ["simulate-behavior",file.path])
                    }
                } catch {
                    output = error.localizedDescription
                }
                DispatchQueue.main.async { [weak self,weak view] in
                    self?.pending = false
                    guard let self, self.studio.mapSession == self.session, self.studio.revision == revision else { return }
                    view?.callAsyncJavaScript("receiveBehavior(output, live)",arguments:["output":output,"live":live],
                                              in:nil,in:.page,completionHandler:nil)
                }
            }
        }
    }

    func makeCoordinator() -> Bridge { Bridge(s) }
    static let channels = ["behavior","simulate","latest","openCapture"]
    func makeNSView(context:Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let bridge = context.coordinator
        for key in Self.channels { config.userContentController.add(bridge,name:key) }
        config.websiteDataStore = .nonPersistent()
        EditorLanguage.localizePanel(config)
        let view = WKWebView(frame:.zero,configuration:config)
        view.navigationDelegate = bridge
        view.loadFileURL(bridge.folder.appendingPathComponent("index.html"),allowingReadAccessTo:bridge.folder)
        return view
    }
    func updateNSView(_ view:WKWebView,context:Context) { context.coordinator.sync(view) }
    static func dismantleNSView(_ view:WKWebView,coordinator:Bridge) {
        for key in channels { view.configuration.userContentController.removeScriptMessageHandler(forName:key) }
    }
}

extension Studio {
    var activeLogic:String? {
        get { if let key=logicSlot { return extra.typeLogic?[key] }; return extra.behaviors }
        set {
            if let key=logicSlot {
                var docs=extra.typeLogic ?? [:]
                docs[key]=newValue
                extra.typeLogic=docs.isEmpty ? nil : docs
            } else { extra.behaviors=newValue }
        }
    }
    func beginLogic(global:Bool=false) {
        let live=BuildingProfile.destinations(city.id,allObjects)
        let key=currentType?.id ?? live.first{$0.value.id==selected}?.key ?? picked
        let doc=extra.behaviors.flatMap{try? JSONSerialization.jsonObject(with:Data($0.utf8)) as? [String:Any]}
        let linked=(doc?["template"] as? String)==key || (doc?["templates"] as? [String] ?? []).contains(key)
        if !global && currentType==nil && doc != nil && !linked {
            report="La lógica general ya tiene otro destino. Abre Lógica del mod para reasignarla."
            return
        }
        logicSlot=global || linked ? nil : currentType?.id
        logicFocus=global ? "" : key
        behaviorHistory=History(activeLogic)
        editingLogic=true
    }
}
