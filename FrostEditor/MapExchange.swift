import SwiftUI
import UniformTypeIdentifiers

struct MapOrigin: Codable, Equatable {
    var id, name: String
    var blank: Bool
    var variant: String?
    var terrain: Bool
    var endless: [String:String]?
    var layers: [Int]
    static let key = "mapTerrain"
    static var maps: URL { gameFolder.appendingPathComponent("FrostFramework/Maps",isDirectory:true) }

    static func read(_ source: URL, _ engine: Engine) throws -> ModWorkspace {
        let fm = FileManager.default
        let dir = EditorRuntime.temporary.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false)
        defer { try? fm.removeItem(at:dir) }
        _ = try editorTool(engine.folder,["read-map",source.path,dir.path])
        let meta = try JSONDecoder().decode(Self.self,from:readSmall(dir.appendingPathComponent("Info.json")))
        let scene = try engine.loadMap(readSmall(dir.appendingPathComponent("Scene.frostdesign.json")))
        let mode = scene.layout.rules?.mode == "Builders" ? "Builders" : "Endurance"
        let owner = meta.id.lowercased().replacingOccurrences(of:"-",with:"_")
        let project = Project(profile:engine.catalog.profile,mods:[owner:Mod()])
        var files = [String:Data]()
        if meta.terrain { files[key] = try Data(contentsOf:dir.appendingPathComponent("Scene.frostterrain")) }
        var extra = Extras()
        extra.mapOrigin = meta
        extra.name = meta.name
        if meta.terrain { extra.exportTerrain = true }
        let work = ModWorkspace(project:project,active:owner,map:scene,mode:mode,extras:extra,binaries:files)
        try work.validate(engine)
        return work
    }
}

extension ModWorkspace {
    func terrainDelta(_ folder: URL) throws -> Data {
        let initial = binaries[MapOrigin.key]
        if let initial, !extras.brushes.contains(where:{!$0.mask}) { return initial }
        return try TerrainPatch.encode(folder,map,extras.brushes,initial:initial)
    }
    func writeMap(_ url: URL, _ variant: String, _ engine: Engine) throws {
        guard extras.customGround == nil, !extras.instances.contains(where:{$0.enabled}),
              !map.layout.objects.contains(where:{$0.previewType != nil || $0.previewScenario != nil})
        else { throw Problem("FrostMapEditor requiere una escena original sin tipos de prueba ni modelos externos activos.") }
        guard let city = engine.maps.first(where:{$0.id == map.scene}) else { throw Problem("Escena desconocida.") }
        try validate(engine)
        try city.checkFramework(map)
        try checkObjectLayers(engine,city,variant:variant)
        var scene = map.withStreetMode(city,mode)
        if scene.design == nil { scene.setDesign(MapDesign()) }
        let fm = FileManager.default
        let dir = EditorRuntime.temporary.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false)
        defer { try? fm.removeItem(at:dir) }
        let title = extras.name.isEmpty ? active : extras.name
        var info = extras.mapOrigin ?? MapOrigin(id:active,name:title,blank:false,terrain:false,layers:[])
        info.name = title
        info.variant = variant.isEmpty ? nil : variant
        info.terrain = binaries[MapOrigin.key] != nil || extras.brushes.contains(where:{!$0.mask})
        if info.terrain { try terrainDelta(engine.folder).write(to:dir.appendingPathComponent("Scene.frostterrain")) }
        try encode(info).write(to:dir.appendingPathComponent("Info.json"))
        try encode(scene).write(to:dir.appendingPathComponent("Scene.frostdesign.json"))
        let out = dir.appendingPathComponent("Map.frostproject")
        _ = try editorTool(engine.folder,["write-map",out.path,dir.path])
        try Data(contentsOf:out).write(to:url,options:.atomic)
    }
}

extension Studio {
    func importMap(_ url: URL) throws {
        let next = try MapOrigin.read(url,engine)
        guard presentWorkspace(next) else { return }
        section = .map
        showGrid = false
        report = "FrostMapEditor · " + url.lastPathComponent + " · Guarda una copia editable con ⌘S."
    }
    func selectMapProject() {
        let picker = NSOpenPanel()
        picker.directoryURL = MapOrigin.maps
        picker.title = "Abrir una revisión de FrostMapEditor"
        picker.message = "Abre el .frostproject guardado en el juego o un ZIP de mapa. El original se conserva."
        picker.allowedContentTypes = [.zip,.json] + [UTType(filenameExtension:"frostproject")].compactMap{$0}
        guard picker.runModal() == .OK, let url = picker.url else { return }
        do { try importMap(url) } catch { inform(error) }
    }
    func exportMapProject() {
        let panel = NSSavePanel()
        panel.directoryURL = MapOrigin.maps
        panel.nameFieldStringValue = active + ".frostproject"
        panel.message = "Solo mapa y relieve. Los sistemas, scripts, máscaras y otros ajustes del mod se conservan en el .frostmod. Elige un nombre nuevo para conservar la revisión anterior."
        if let type = UTType(filenameExtension:"frostproject") { panel.allowedContentTypes = [type] }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try work.writeMap(url,sceneVariant,engine)
            report = "Mapa verificado para FrostMapEditor · " + url.lastPathComponent
        } catch { inform(error) }
    }
}
