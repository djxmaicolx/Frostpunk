import UniformTypeIdentifiers
import SwiftUI
import AppKit

@main final class App:NSObject,NSApplicationDelegate,NSWindowDelegate {
    var window:NSWindow!
    var studio:Studio!
    var preparing=false
    @objc func openBlocks() { if !studio.busy { studio.programSelection() } }
    var art = GameInterface()
    var depots=[String]()
    static func main(){
        let app=NSApplication.shared
        let delegate=App()
        app.delegate=delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate){app.run()}
    }
    func applicationDidFinishLaunching(_ notification:Notification) {
        NotificationCenter.default.addObserver(self,selector:#selector(refreshLanguage),name:EditorLanguage.changed,object:nil)
        begin()
    }
    @objc func refreshLanguage(){
        window?.title=Self.title
        menus()
    }
    static var title:String {
        let version=Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "0.40.0"
        return "FrostEditor \(version)"
    }
    @objc func selectLanguage(_ sender:NSMenuItem){EditorLanguage.shared.english=sender.tag==1}
    func showEditor() throws {
            studio=Studio(try Engine(EditorRuntime.cache))
            studio.section = .create
            NSApp.appearance=NSAppearance(named:.darkAqua)
            menus()
            window=NSWindow(contentRect:NSRect(x:0,y:0,width:1160,height:755),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
            window.title=Self.title
            window.delegate=self
            window.isReleasedWhenClosed=false
            window.contentView=NSHostingView(rootView:Workspace(s:studio,art:art))
            window.setContentSize(NSSize(width:1160,height:755))
            window.center()
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps:true)

    }
    func menus(){
        let menu = NSMenu()
        func submenu(_ title:String)->NSMenu {
            let item = menu.addItem(withTitle:tr(title),action:nil,keyEquivalent:"")
            let sub = NSMenu(title:tr(title));item.submenu=sub;return sub
        }
        let app = submenu("FrostEditor")
        app.addItem(withTitle:tr("Acerca de FrostEditor"),action:#selector(NSApplication.orderFrontStandardAboutPanel(_:)),keyEquivalent:"")
        app.addItem(.separator())
        for (name,selector) in [("Instalación y caché…",#selector(installationInfo)),
                               ("Elegir Frostpunk…",#selector(selectGame)),
                               ("Referencias…",#selector(selectReferences)),
                               ("Desactivar referencias",#selector(resetReferences)),
                               ("Regenerar caché al abrir",#selector(refreshCache)),
                               ("Elegir FFmpeg…",#selector(selectFFmpeg)),
                               ("Elegir Blender…",#selector(selectBlender)),
                               ("Elegir LuaJIT…",#selector(selectLua))] {
            app.addItem(withTitle:tr(name),action:selector,keyEquivalent:"").target=self
        }
        app.addItem(.separator())
        app.addItem(withTitle:tr("Ocultar FrostEditor"),action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        app.addItem(withTitle:tr("Salir de FrostEditor"),action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let language=submenu("Idioma / Language")
        for (i,title) in ["Español","English"].enumerated(){
            let choice=language.addItem(withTitle:title,action:#selector(selectLanguage(_:)),keyEquivalent:"")
            choice.tag=i;choice.target=self;choice.state=(i==1)==EditorLanguage.shared.english ? .on:.off
        }
        let scripting=submenu("Programar")
        scripting.addItem(withTitle:tr("Programar con bloques…"),action:#selector(openBlocks),keyEquivalent:"b").target=self
        let edit=submenu("Edición")
        edit.addItem(withTitle:tr("Deshacer"),action:#selector(back),keyEquivalent:"z").target=self
        let redo=edit.addItem(withTitle:tr("Rehacer"),action:#selector(forward),keyEquivalent:"Z");redo.target=self
        edit.addItem(.separator())
        for (t,a,k) in [("Cortar","cut:","x"),("Copiar","copy:","c"),("Pegar","paste:","v"),("Seleccionar todo","selectAll:","a")] {edit.addItem(withTitle:tr(t),action:Selector(a),keyEquivalent:k)}
        let win=submenu("Ventana")
        win.addItem(withTitle:tr("Minimizar"),action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        win.addItem(withTitle:tr("Cerrar"),action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        NSApp.windowsMenu=win;NSApp.mainMenu=menu
    }
    @objc func back(){if NSApp.keyWindow==window{studio.undo()}}
    @objc func forward(){if NSApp.keyWindow==window{studio.undo(true)}}
    func canClose()->Bool {
        if studio?.busy==true { _=dialog("Operación en curso","Espera a que termine antes de cerrar FrostEditor.");return false }
        return studio?.dirty != true || dialog("¿Salir sin guardar?","Se perderán los cambios pendientes del editor o del mapa.","Salir sin guardar")
    }
    func windowShouldClose(_ sender:NSWindow)->Bool{canClose()}
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {true}
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        if preparing { return .terminateCancel }
        return window?.isVisible != true || canClose() ? .terminateNow:.terminateCancel
    }
}

extension App {
    func begin() {
        preparing = true
        NSApp.appearance = NSAppearance(named:.darkAqua)
        window=NSWindow(contentRect:NSRect(x:0,y:0,width:530,height:164),styleMask:[.titled],backing:.buffered,defer:false)
        window.title=Self.title
        window.isReleasedWhenClosed=false
        let status=NSTextField(labelWithString:tr("Buscando Frostpunk en Steam…"))
        status.font = .systemFont(ofSize:16,weight:.semibold)
        status.lineBreakMode = .byTruncatingTail
        let note=NSTextField(wrappingLabelWithString:tr("La primera preparación puede tardar varios minutos. Mantén el editor abierto hasta que termine. La caché se guarda junto a la aplicación."))
        note.textColor = .secondaryLabelColor
        let bar=NSProgressIndicator()
        bar.isIndeterminate=true
        bar.startAnimation(nil)
        let stack=NSStackView(views:[status,bar,note])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing=14
        stack.frame=NSRect(x:28,y:25,width:474,height:114)
        bar.widthAnchor.constraint(equalToConstant:474).isActive=true
        status.widthAnchor.constraint(equalToConstant:474).isActive=true
        note.preferredMaxLayoutWidth=474
        window.contentView?.addSubview(stack)
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        DispatchQueue.global(qos:.userInitiated).async {
            let result = Result {
                let info = try Startup.prepare { text in
                    DispatchQueue.main.async { status.stringValue=tr(text) }
                }
                DispatchQueue.main.async { status.stringValue=tr("Montando la interfaz de Frostpunk…") }
                return (info,GameInterface(folder:URL(fileURLWithPath:info.folder)))
            }
            DispatchQueue.main.async {
                self.preparing=false
                self.window.orderOut(nil)
                do {
                    let (info,art)=try result.get()
                    self.art=art
                    EditorRuntime.app=URL(fileURLWithPath:info.app)
                    EditorRuntime.cache=URL(fileURLWithPath:info.folder)
                    UserDefaults.standard.removeObject(forKey:"Refresh")
                    self.depots=info.depots
                    try self.showEditor()
                    if let i = CommandLine.arguments.firstIndex(of:"--mapa"), CommandLine.arguments.indices.contains(i+1) {
                        let url = URL(fileURLWithPath:CommandLine.arguments[i+1])
                        do {
                            switch url.pathExtension.lowercased() {
                            case "frostmod": try self.studio.loadWorkspace(url)
                            case "zip","frostscene": self.studio.openCustom(url)
                            default: throw Problem("Formato de mapa no reconocido.")
                            }
                        } catch { inform(error) }
                    }
                } catch {
                    let alert=NSAlert()
                    alert.messageText=tr("No se pudo abrir la instalación")
                    alert.informativeText=error.localizedDescription
                    for title in ["Elegir Frostpunk.app…","Elegir FFmpeg…","Restablecer detección","Salir"] { alert.addButton(withTitle:tr(title)) }
                    switch alert.runModal() {
                    case .alertFirstButtonReturn:self.selectGame()
                    case .alertSecondButtonReturn:self.selectFFmpeg()
                    case .alertThirdButtonReturn:
                        for k in ["SteamApp","References","FROST_FFMPEG"] { UserDefaults.standard.removeObject(forKey:k) }
                    default:NSApp.terminate(nil);return
                    }
                    self.begin()
                }
            }
        }
    }

    private func select(_ key:String, title:String, directory:Bool=false, app:Bool=false) {
        let panel=NSOpenPanel()
        panel.title=tr(title)
        panel.canChooseDirectories=directory
        panel.canChooseFiles = !directory
        if app {panel.allowedContentTypes=[.application]}
        guard panel.runModal() == .OK, let url=panel.url else {return}
        let path = key=="FROST_BLENDER" ? url.appendingPathComponent("Contents/MacOS/Blender") : url
        UserDefaults.standard.set(path.path,forKey:key)
        if studio != nil { _=dialog("Preferencia guardada","\(path.path)\n\nLos cambios de instalación y referencias se aplican al volver a abrir FrostEditor.") }
    }
    @objc func selectGame() { select("SteamApp",title:"Selecciona Frostpunk.app",app:true) }
    @objc func selectReferences() { select("References",title:"Carpeta con las capturas de mapas o menús",directory:true) }
    @objc func selectFFmpeg() { select("FROST_FFMPEG",title:"Selecciona el ejecutable ffmpeg") }
    @objc func selectBlender() { select("FROST_BLENDER",title:"Selecciona Blender.app",app:true) }
    @objc func selectLua() { select("FROST_LUAJIT",title:"Selecciona la biblioteca compatible de LuaJIT") }
    @objc func resetReferences() {
        UserDefaults.standard.removeObject(forKey:"References")
        _=dialog("Referencias desactivadas","El cambio se aplicará en la próxima apertura.")
    }
    @objc func refreshCache() {
        UserDefaults.standard.set(true,forKey:"Refresh")
        _=dialog("Caché local","Los recursos se regenerarán al volver a abrir FrostEditor.")
    }
    @objc func installationInfo() {
        let ids = depots.isEmpty ? "Sin datos en el manifiesto" : depots.joined(separator:", ")
        guard let studio else {return}
        _=dialog("Frostpunk \(studio.engine.displayVersion) · Steam","\(EditorRuntime.app.path)\n\nCaché local\n\(EditorRuntime.cache.path)\n\n\(art.status)\n\nDepósitos DLC declarados por Steam\n\(ids)\nEl manifiesto local no confirma licencias. Steam y Frostpunk gestionan el acceso.")
    }
}
