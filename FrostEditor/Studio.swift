import SwiftUI
import AppKit
import UniformTypeIdentifiers

enum SectionID:String,CaseIterable {
    case workshop = "Proyecto", guide = "Guía", blocks = "Bloques", editor = "Edificios", systems = "Sistemas", map = "Mapa", events = "Eventos", research = "Investigaciones", laws = "Leyes", menu = "Menú", land = "Tierrahelada", library = "Biblioteca", create = "Crear", review = "Probar y exportar"
    var icon:String { switch self {case .create:return "pencil";case .review:return "play.fill";case .systems:return "dial.medium";case .guide:return "book.closed.fill";case .blocks:return "puzzlepiece.extension";case .land:return "location.north.circle";case .menu:return "menubar.rectangle";case .laws:return "book";case .research:return "gearshape.2";case .events:return "bubble.left.and.bubble.right";case .workshop:return "shippingbox";case .editor:return "slider.horizontal.3";case .map:return "map";case .library:return "books.vertical"} }
}
func dialog(_ title:String,_ message:String,_ action:String? = nil)->Bool {
    let a = NSAlert()
    a.messageText = tr(title); a.informativeText = tr(message)
    if let action { a.addButton(withTitle:tr(action)); a.addButton(withTitle:tr("Cancelar")).keyEquivalent = "\u{1b}" }
    return a.runModal() == .alertFirstButtonReturn
}
func inform(_ e:Error){ _ = dialog("No se pudo completar la operación",e.localizedDescription) }
let tentID = "6373a47b5aae7aad2d40767fbe2a88e2"
let campaignOrder = ["Nuevo hogar","Las arcas","Refugiados","La caída de Invernia","El último otoño","Al límite"]
let modes = ["Endurance":"Resistencia","Serenity":"Apacible","Builders":"Constructores"]
final class Studio:ObservableObject {
    weak var blockView: BlockSession?
    var libraryStart = ""
    @Published var ruleRequest: Bool?
    var libraryBookmark: LibraryBookmark?
    @Published var creationChoice = CreationTask.buildings
    @Published var creationSearch = ""
    @Published var newProjectSheet = false
    @Published var templateSheet = false
    @Published var templateCanvas = UUID()
    func finishTemplate() { templateSheet = false }
    @Published var systemGroup = 0
    @Published var systemID = ""
    var treeRequest:String?
    @Published var lastTool:SectionID?
    @Published var validationStamp:UUID?
    @Published var validationSummary = ""
    @Published var validationFailed = false
    var library: ProjectLibrary { ProjectLibrary(resources:engine.folder) }
    @Published var shelf = [ProjectLibrary.Entry]()
    var mapShelf: [ProjectLibrary.Entry] { shelf.filter(\.hasMap) }
    @Published var shelfError: String?
    func refreshProjects() {
        do { shelf = try library.scan(); shelfError = nil }
        catch { shelf = []; shelfError = error.localizedDescription }
    }
    @Published var trial=TestCity()
    @Published var trialLayout=MapDesign()
    @Published var trialDifficulty=1
    @Published var trialChoice=""
    @Published var trialMessage=""
    var trialTimer:Timer?
    var trialBindings=[String:String]()
    var trialSites=[String:String]()
    var trialBuildings=Set<String>()
    var trialLots=[String:Lot]()
    var trialPrograms=[String:String]()
    deinit {trialTimer?.invalidate()}
    var panelSessions=[String:PanelSession]()
    @Published var mapSession = UUID() { didSet { if trial.active {endTrial()};panelSessions.removeAll() } }
    // La escena y los activos comparten una cronología. Los demás documentos
    // (Lua, árboles y menú) conservan sus propios historiales.
    struct SceneEdit {
        let map: MapFile
        let instances: [Placed]
        let assets: [LocalAsset]
        let logic: [String:String]?
        let blocks: [String:BlockDraft]?
        let types: [BuildingType]?
        let files: [String:Data]
        let selected: String?
        let asset: String
        let hidden, aligned: [String]
    }
    var scenePast = [SceneEdit](), sceneFuture = [SceneEdit]()
    var restoringScene = false
    @Published var typeSelection: String?
    @Published var assetSelection = ""
    var revision = UUID()
    func invalidate() {
        revision = UUID()
        validationStamp = nil
        validationSummary = ""
        validationFailed = false
        verified = nil
        report = "Pendiente de validar"
    }
    func snapshot(_ file:MapFile, _ data:Extras) -> SceneEdit {
        let ids = Set(data.assets.map(\.id))
        return SceneEdit(map:file,instances:data.instances,assets:data.assets,logic:data.typeLogic,blocks:data.typeBlocks,types:data.types,
                         files:binaries.filter { ids.contains($0.key) },
                         selected:selected,asset:assetSelection,hidden:data.hidden,aligned:data.aligned)
    }
    func remember(_ file:MapFile, _ data:Extras) {
        guard !restoringScene else { return }
        if scenePast.count >= 100 { scenePast.removeFirst() }
        scenePast.append(snapshot(file,data))
        sceneFuture.removeAll()
    }
    func undoScene(_ redo:Bool) {
        guard let next = redo ? sceneFuture.last : scenePast.last else { return }
        let removed = Set(extra.assets.map(\.id)).subtracting(next.assets.map(\.id))
        let keys=Set((next.types ?? []).map(\.id))
        if removed.contains(where: { extra.textures.values.contains($0) || extra.menu?.contains($0) == true || draftUsesAsset($0,owners:keys) }) {
            report = authorText("Desvincula el recurso del terreno, menú o bloques.","Unlink the asset from terrain, menu or blocks.")
            return
        }
        let current = snapshot(maps.now,extra)
        let focusedType = typeSelection ?? removedType
        if redo { sceneFuture.removeLast(); scenePast.append(current) }
        else { scenePast.removeLast(); sceneFuture.append(current) }
        restoringScene = true
        defer { restoringScene = false }
        for key in removed { binaries[key] = nil }
        binaries.merge(next.files) { _, restored in restored }
        maps.now = next.map
        var restored = extra
        // Restore attributes only for instances entering or leaving the scene.
        let oldIDs=Set((current.map.layout.objects+current.instances).map(\.id))
        let newIDs=Set((next.map.layout.objects+next.instances).map(\.id))
        if oldIDs != newIDs {
            let removedIDs=oldIDs.subtracting(newIDs)
            let addedIDs=newIDs.subtracting(oldIDs)
            func reconcile(_ now:[String],_ target:[String]) -> [String] {
                var result=now.filter{ !removedIDs.contains($0) }
                for (i,key) in target.enumerated() where addedIDs.contains(key) && !result.contains(key) {
                    result.insert(key,at:min(i,result.count))
                }
                return result
            }
            restored.hidden=reconcile(extra.hidden,next.hidden)
            restored.aligned=reconcile(extra.aligned,next.aligned)
            restored.locked.removeAll{removedIDs.contains($0)}
        }
        var logic=(extra.typeLogic ?? [:]).filter{keys.contains($0.key)}
        for (key,value) in next.logic ?? [:] where !extra.definitions.contains(where:{$0.id==key}) && keys.contains(key) { logic[key]=value }
        restored.typeLogic=logic.isEmpty ? nil : logic
        var blocks = (extra.typeBlocks ?? [:]).filter { keys.contains($0.key) }
        for (key,value) in next.blocks ?? [:] where !extra.definitions.contains(where:{$0.id==key}) && keys.contains(key) { blocks[key] = value }
        restored.typeBlocks = blocks.isEmpty ? nil : blocks
        restored.types = next.types
        restored.assets = next.assets
        restored.instances = next.instances
        extra = restored
        assetSelection = next.asset
        selected = next.selected
        if section == .editor, let key=focusedType {
            if let type=extra.definitions.first(where:{$0.id==key}) {
                if typeSelection != key || picked != type.base { openType(type) }
            } else {
                typeSelection=nil
                if picked.isEmpty { picked=tentID }
                removedType=key
            }
        }
    }
    @Published var extra=Extras() {
        didSet {
            if oldValue.types != extra.types || oldValue.assets != extra.assets || oldValue.instances != extra.instances {
                remember(maps.now, oldValue)
            }
            if oldValue != extra { invalidate() }
            if trial.active && oldValue.typeLogic != extra.typeLogic { updatePrograms() }
        }
    }
    @Published var redoBrush=[BrushStroke]()
    @Published var guideStep=0
    @Published var workshopTab=0
    @Published var workURL:URL?
    @Published var brush=BrushStroke(tool:.block,radius:5,strength:1,material:0,path:[])
    @Published var outliner=false
    @Published var painting=false
    @Published var busy=false
    @Published var report=""
    var stamp:String?
    var savedExtra=Extras()
    var savedScene:String?
    var binaries=[String:Data]() { didSet { invalidate() } }
    var work:ModWorkspace {
        ModWorkspace(project:project,active:active,map:maps.now,mode:mode,extras:extra,binaries:binaries,focusedBuilding:currentType?.id)
    }
    let engine:Engine
    var logicSlot:String?
    var logicFocus=""
    @Published var editingLogic = false
    @Published var section = SectionID.workshop { didSet {
        if section.isTool { lastTool = section }
        if section != .editor { editingLogic=false }
        if section != oldValue {treeSelection="";landSelection="";treeRequest=nil}
    } }
    var systemHistory = History<[String:Double]?>(nil)
    var behaviorHistory = History<String?>(nil)
    var landHistory = History<String?>(nil)
    var menuHistory = History<String?>(nil)
    var treeHistory = History<String?>(nil)
    @Published var projects:History<Project> { didSet { if oldValue.now != projects.now { invalidate() } } }
    @Published var maps:History<MapFile> {
        didSet {
            if oldValue.now != maps.now {
                remember(oldValue.now,extra)
                invalidate()
            }
        }
    }
    @Published var active = "mi_mod" { didSet { if oldValue != active { invalidate() } } }
    @Published var landSelection=""
    @Published var landAtlasVisible=true
    @Published var atlasPlace="all"
    var landBookmarks=[String:(variant:String,site:String)]()
    @Published var landRoute=(city:"",variant:"",site:"")
    @Published var treeSelection=""
    @Published var originalSheet:OriginalRequest?
    @Published var originalScenario = ""
    @Published var picked = tentID { didSet { if oldValue != picked { originalScenario="" } } }
    @Published var query = ""
    @Published var category = "Todas las categorías"
    @Published var focusedRecipe: String?
    @Published var blockScope = BlockScope()
    var blockRoute: BlockRoute { BlockRoute(session:mapSession,scope:blockScope) }
    @Published var mode = "Endurance" { didSet { if oldValue != mode { invalidate() } } }
    @Published var selected:String? {
        didSet {
            if let o = activeObject {
                typeSelection = nil
                assetSelection = engine.assets[o.asset] == nil ? o.asset : ""
            }
        }
    }
    @Published var filter = "Todos"
    @Published var sceneVariants = [String:String]()
    var variantKey:String { city.id + (city.preset == nil && rules.mode == "Builders" ? "-builders":"") }
    var sceneVariant:String {
        if extra.customGround != nil {return "Var2"}
        let options=city.variants ?? []
        return sceneVariants[variantKey] ?? (variantKey.hasSuffix("-builders") ? "Builders1":
            options.contains("resources") ? "resources":options.first ?? "")
    }
    var activePoints:[Marker] {
        if extra.mapOrigin?.blank == true {return []}
        let points = city.activePoints(sceneVariant)
        guard let custom = extra.customGround else { return points }
        let visible = Set(custom.roots)
        return points.filter { visible.contains($0.id) }
    }
    // FrostCity plans use full donors. Original maps expose extraction sites in place of donor pivots.
    var mapMarkers:[Marker] {
        guard extra.customGround==nil, let sites=city.sites else {return activePoints}
        return activePoints.flatMap { sites[$0.id] ?? [$0] }
    }
    func hiddenMarker(_ p:Marker)->Bool {extra.hidden.contains(p.id) || extra.hidden.contains(p.owner)}
    func lockedMarker(_ p:Marker)->Bool {extra.locked.contains(p.id) || extra.locked.contains(p.owner)}
    func marker(_ id:String?)->Marker? {
        guard let id else {return nil}
        return mapMarkers.first{$0.id==id} ?? activePoints.first{$0.id==id}
    }
    @Published var showGrid=true
    @Published var trialGridVisible=false
    var drawGrid:Bool {
        trial.active ? trialGridVisible || tool == .streets || (!trialChoice.isEmpty && choiceAreas==nil):showGrid || tool == .streets
    }
    @Published var streetArc=false
    @Published var streetWarning=""
    @Published var tool=MapTool.maps
    @Published var objectQuery=""
    @Published var compatibleOnly=false
    @Published var assetGroup="Todas"
    @Published var zone=0
    @Published var vertex:Int?
    @Published var anchor:String?
    @Published var guide = 0
    @Published var search = ""
    @Published var verifying = false
    @Published var verified:MapFile?
    @Published var projectURL:URL?
    @Published var mapURL:URL?
    var project:Project { projects.now }
    var mod:Mod { project.mods[active]! }
    var items:[String:Item] { engine.catalog.objects }
    var city:City { engine.maps.first{$0.id==maps.now.scene}! }
    var mapTab:Bool { section == .map }
    var dirty:Bool { projects.dirty || maps.dirty || extra != savedExtra || (workURL != nil && savedScene != sceneStamp) }
    var total:Int { project.mods.values.reduce(0){$0+$1.changes.count} }
    init(_ engine:Engine) {
        self.engine = engine
        projects = History(Project(profile:engine.catalog.profile))
        let c = engine.maps.first{$0.name("Endurance")=="Nuevo hogar"}!
        maps = History(MapFile(scene:c.id,sha:c.sha))
    }
    func selectItem(_ id:String){
        let owner = recipeOwner(id)
        let target = owner ?? id
        if owner != nil || activeObject?.buildingID != target { selected = nil }
        typeSelection = nil
        removedType = nil
        editingLogic = false
        section = .editor
        query = "";category = "Todas las categorías";picked = target
        focusedRecipe = owner == nil ? nil : id
    }
    func resolveActive() {
        if project.mods[active]==nil {active = project.mods.keys.sorted().first!}
        if let key = mod.changes.keys.sorted().first {selectItem(String(key.prefix(32)))}
    }
    var editingScene:Bool {
        mapTab || section == .review || (section == .workshop && workshopTab == 2) ||
            (section == .editor && (typeSelection != nil || cardObject != nil || removedType != nil || removedInstance))
    }
    @Published var removedInstance=false
    @Published var removedType:String? { didSet {removedInstance=false} }
    func undoBehavior(_ redo:Bool) {
        if redo { behaviorHistory.redo() } else { behaviorHistory.undo() }
        activeLogic = behaviorHistory.now
        invalidate()
    }
    func undo(_ redo:Bool=false){
        if section == .blocks {
            blockView?.undo(redo)
            return
        }
        if editingScene && trial.active {trialMessage="El historial pertenece al proyecto. Termina la prueba para deshacer cambios de diseño.";return}
        if section == .systems {
            if redo {systemHistory.redo()} else {systemHistory.undo()}
            extra.systems = systemHistory.now
            return
        }
        if editingLogic { undoBehavior(redo) }
        else if section == .land {
            if redo { landHistory.redo() } else { landHistory.undo() }
            extra.land = landHistory.now
            invalidate()
        } else if section == .menu {
            if redo { menuHistory.redo() } else { menuHistory.undo() }
            extra.menu = menuHistory.now
            invalidate()
        } else if [.laws,.research,.events].contains(section) {
            if redo { treeHistory.redo() } else { treeHistory.undo() }
            extra.trees = treeHistory.now
            invalidate()
        } else if mapTab && painting {
            if redo {if let b=redoBrush.popLast(){extra.brushes.append(b)}}
            else if let b=extra.brushes.popLast(){redoBrush.append(b)}
        } else if editingScene {
            undoScene(redo)
        } else if section == .editor {
            if redo {projects.redo()}else{projects.undo()}
            if project.mods[active]==nil { resolveActive() }
        }
    }
    func allowDiscard(_ isMap:Bool)->Bool {
        !(isMap ? maps.dirty:projects.dirty) || dialog("¿Descartar los cambios del \(isMap ? "mapa" : "proyecto")?","Los cambios sin guardar se perderán.","Descartar")
    }
    func chooseCity(_ c:City,reset:Bool=false) {
        if (reset || c.id != city.id || extra.customTitle != nil) && allowSceneChange() {
            maps = History(MapFile(scene:c.id,sha:c.sha));resetTools(); mapURL = nil; selected = nil; filter = "Todos"
        }
    }
    func open(){
        let panel = NSOpenPanel()
        panel.title = mapTab ? "Abrir proyecto de mapa" : "Abrir proyecto de mod"
        if mapTab {
            panel.directoryURL = library.folder
            panel.canChooseDirectories = true
            panel.message = "Selecciona un proyecto .frostmod, un mapa .frostscene, su ZIP o un diseño JSON."
            panel.allowedContentTypes = [.folder, .zip, .json] + [UTType(filenameExtension:"frostscene")].compactMap{$0}
        } else {
            panel.directoryURL = library.folder
            panel.canChooseDirectories = true
            panel.message = "Selecciona un proyecto .frostmod o un catálogo .frostproject.json."
            panel.allowedContentTypes = [.folder, .json]
        }
        if let type=UTType(filenameExtension:"frostproject") {panel.allowedContentTypes.append(type)}
        guard panel.runModal() == .OK,let url = panel.url else {return}
        do {
            if url.pathExtension.lowercased()=="frostproject" { try importMap(url); return }
            if url.pathExtension.lowercased()=="frostmod" {
                try loadWorkspace(url)
                return
            }
            if mapTab {
                switch url.pathExtension.lowercased() {
                case "zip","frostscene": openCustom(url); return
                case "json": break
                default: throw Problem("Selecciona la carpeta .frostmod completa o un archivo de mapa.")
                }
            }
            let data = try readSmall(url)
            if mapTab {
                let file = try engine.loadMap(data)
                guard allowSceneChange() else {return}
                if let preset=file.design?.rules, modes[preset.mode] != nil {mode=preset.mode}
                maps = History(file);resetTools();mapURL = url.lastPathComponent.hasSuffix(file.suffix) ? url:nil;filter = "Todos";selected = file.moves.keys.sorted().first
            } else {
                let p = try engine.load(data)
                guard allowProjectChange() else {return}
                projects = History(p);active = p.mods.keys.sorted().first!
                projectURL = url.lastPathComponent.hasSuffix(".frostproject.json") ? url : nil
                selectItem(tentID);resolveActive()
            }
        } catch { inform(error) }
    }
    func save(copy:Bool=false,export:Bool=false,movesOnly:Bool=false,looseMap:Bool=false){
        if export && (workURL != nil || extra != Extras() || maps.now.hasContent) {cook(.zip);return}
        if !export && !movesOnly && !looseMap && (copy || workURL != nil || extra != Extras() || (mapTab ? mapURL == nil : projectURL == nil || maps.now.hasContent)) {saveWorkspace(copy:copy);return}
        let map = mapTab
        do {
            let bytes:Data
            let file=movesOnly ? maps.now.compatible:maps.now.withStreetMode(city,mode)
            if map {
                if movesOnly { try city.checkFramework(maps.now) }
                if movesOnly && maps.now.design != nil && !dialog("Exportar solo traslados","Este archivo incluye solo los recursos movidos. Las calles, los objetos nuevos, las zonas y las condiciones se conservan en el diseño. Guarda también el diseño con ⌘S.","Exportar traslados") {return}
                if !movesOnly {
                    let layout=grid
                    try layout.validateStreets()
                    for o in layout.objects where o.polar != nil {
                        if let issue=layout.conflict(o) {throw Problem(o.name+" · "+issue+". Reajusta el edificio antes de guardar.")}
                    }
                }
                bytes = try encode(file); _ = try engine.loadMap(bytes)
            } else {
                bytes = try encode(project); _ = try engine.load(bytes,export:export)
            }
            var url = (copy || export || movesOnly) ? nil : (map ? mapURL : projectURL)
            if map,url?.lastPathComponent.hasSuffix(file.suffix) != true {url=nil}
            if url == nil {
                let panel = NSSavePanel()
                panel.title = movesOnly ? "Exportar para 0.5":export ? "Exportar mod" : "Guardar proyecto"
                panel.allowedContentTypes = export ? [.zip] : [.json]
                panel.nameFieldStringValue = export ? active+"-"+mod.version+".zip" : map ? city.name(mode)+file.suffix : active+".frostproject.json"
                guard panel.runModal() == .OK else {return}
                url = panel.url
            }
            guard let url else {return}
            if export { try engine.package(project,to:url); NSWorkspace.shared.activateFileViewerSelecting([url]);return }
            if map && !url.lastPathComponent.hasSuffix(file.suffix) {throw Problem("Conserva la extensión "+file.suffix+" para identificar el formato.")}
            try bytes.write(to:url,options:.atomic)
            if movesOnly || looseMap {return}
            if map { mapURL = url; maps.saved = maps.now }
            else { projectURL = url; projects.saved = project }
        } catch { inform(error) }
    }
    func edit(_ id:String,_ field:Field,_ value:Double)throws {
        let k = field.key(id)
        if let other = project.mods.first(where:{$0.key != active && $0.value.changes[k] != nil}) {
            throw Problem("Este valor ya lo modifica \(other.key). Restaura su cambio antes de editarlo en \(active).")
        }
        removedType=nil
        var p = project
        p.mods[active]?.changes[k] = value == field.base ? nil : Delta(before:field.base,after:value)
        projects.push(try engine.load(encode(p)))
    }
    func configure(_ action:String,_ name:String,_ version:String,_ deps:String)throws {
        var p = action=="Nuevo proyecto" ? Project(profile:engine.catalog.profile,mods:[:]) : project
        var item = Mod()
        if action=="Editar mod" {
            item = p.mods.removeValue(forKey:active)!
            for key in Array(p.mods.keys) {
                let updated = p.mods[key]!.dependencies.map { $0.id==active ? Dependency(id:name,version:$0.version) : $0 }
                p.mods[key]?.dependencies = updated
            }
        }
        guard p.mods[name]==nil else {throw Problem("El proyecto ya contiene un mod con ese nombre.")}
        item.version = version
        item.dependencies = try deps.split(separator:",").map { part in
            let pair = part.trimmingCharacters(in:.whitespacesAndNewlines).split(separator:"@")
            guard pair.count==2 else {throw Problem("Usa el nombre y la versión mínima, por ejemplo madera@1.0.0.")}
            return Dependency(id:String(pair[0]),version:">="+pair[1])
        }
        p.mods[name] = item
        p = try engine.load(encode(p))
        if action=="Nuevo proyecto" {
            guard allowProjectChange() else {return}
            projects = History(p);projectURL = nil;selectItem(tentID)
        } else { projects.push(p) }
        active = name
    }
    func removeMod(){
        guard project.mods.count>1,dialog("¿Retirar \(active) del proyecto?","Se eliminarán sus cambios y las dependencias de este proyecto que lo requieran.","Retirar") else {return}
        var p = project
        p.mods.removeValue(forKey:active)
        for id in Array(p.mods.keys){p.mods[id]?.dependencies.removeAll{$0.id==active}}
        projects.push(p);resolveActive()
    }
    func move(_ marker:Marker,to target:[Double],together:Bool=false){
        guard !trial.active else {return}
        guard !lockedMarker(marker) else{return}
        do {
            var f = maps.now
            if let sites=city.sites?[marker.owner],(together || marker.site==nil),
               sites.contains(where:lockedMarker) {
                throw Problem(authorText("Desbloquea primero las parcelas del yacimiento en Jerarquía.","Unlock the deposit sites in Hierarchy first."))
            }
            if marker.site != nil {
                try f.moveSite(marker,to:target,in:city,together:together)
            } else {
                try f.move(marker,to:target)
            }
            try Polar(extra.construction(engine,city),city,f,mode,imported:extra.instances).validateStreets()
            guard try encode(f).count<=1048576 else {throw Problem("El diseño supera 1 MB.")}
            maps.now = f
        }
        catch {inform(error)}
    }
    func verify(design:Bool=false) {
        if extra.customGround != nil {
            do {
                try work.validate(engine,strict:true)
                _ = dialog("Mapa personalizado verificado","Se han comprobado el proyecto, los objetos y las calles para la edición local.")
            } catch { inform(error) }
            return
        }
        let file = maps.now
        let layout=grid
        let token = revision
        verifying = true
        DispatchQueue.global(qos:.userInitiated).async {
            let result=Result { ()throws->String in
                try file.checkSites()
                if design {try layout.validateStreets()}
                let check=try checkScene(design ? file:file.compatible)
                guard let geometry=check.geometry,let d=file.design else{return ""}
                var lines=["Se reconstruyeron y restauraron en memoria \(check.moves) traslados y \(geometry.positions) posiciones de inicio o de contornos."]
                if geometry.anchors<d.anchors.count {lines.append("Las referencias sin entidad original se conservan solo en el diseño.")}
                if d.zones != nil && !geometry.zones {lines.append("Ha cambiado el número de contornos o vértices. Estas zonas quedan en el diseño local.")}
                if check.setup != nil {lines.append("Se releyeron hora, población, recursos y tecnologías en la configuración de campaña.")}
                if d.rules != nil {lines.append("Temperatura, modo y edificios adicionales se guardan en el diseño.")}
                let solid=layout.objects.filter{$0.enabled && $0.solid}
                let issues=solid.compactMap{o in layout.warnings(o).first.map{o.name+" · "+$0}}
                lines.append("\(solid.count) huellas activas · \(issues.count) con avisos geométricos.")
                lines+=issues.prefix(5)
                if !layout.plans.isEmpty {
                    lines.append("\(layout.plans.count) trazos de calle · \(layout.contacts) de \(solid.compactMap(\.polar).count) edificios ajustados con contacto geométrico.")
                }
                lines.append("FrostMaps 0.5 lee los sectores y las calles. El acceso de los ciudadanos debe probarse en el juego.")
                return lines.joined(separator:"\n")
            }
            DispatchQueue.main.async {
                self.verifying = false
                guard self.revision == token, self.maps.now == file else {return}
                switch result {
                case .success(let report):
                    self.verified=file
                    if !report.isEmpty {_=dialog("Revisión del diseño",report)}
                case .failure(let error):inform(error)
                }
            }
        }
    }
}
