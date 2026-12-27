import Foundation

// Use a separate Studio to preserve the test window's selection, scene and history.
enum ChecksProjectMap {
    static func run(_ s: Studio) throws {
        let studio = Studio(s.engine)
        let catalog = try FBCatalog(folder: EditorRuntime.code.appendingPathComponent("BlocksSDK/Catalog"))
        let home = studio.maps.now
        let point = studio.activePoints[0]
        let beacon = "b2a6e82ee3c091bde745fdafe81388a6"
        let tent = "6373a47b5aae7aad2d40767fbe2a88e2"
        var graph = try catalog.project([:],owner:studio.active)
        var previous = graph.roots[0]
        func add(_ type: String, _ fields: [String:String] = [:]) throws {
            var node = try catalog.make("ff_map_" + type)
            node.fields.merge(fields) { _, value in value }
            try graph.insert(node, at:FBSlot(parent:previous,key:"NEXT"), catalog:catalog)
            previous = node.id
        }
        try add("stock",["RESOURCE":"Coal","VALUE":"117"])
        try add("population",["GROUP":"Workers","VALUE":"65"])
        try add("temperature",["VALUE":"-30"])
        try add("time",["UNIT":"hour","VALUE":"9"])
        try add("time",["UNIT":"minute","VALUE":"15"])
        try add("technology",["TECH":beacon,"STATE":"researched"])
        try add("building",["BUILDING":tent,"VALUE":"1"])
        try add("move",["POINT":point.id,"AXIS":"x","VALUE":"93.5"])
        let actions = try FBWorkspace.load(graph.serialized(),catalog:catalog).compile(catalog).commands
        var file = home
        guard actions.count == 8,
              let patch = try ProjectMapBlocks.apply(actions,to:&file,studio:studio),
              let rules = file.layout.rules, rules.supplies["Coal"] == 117, rules.population["Workers"] == 65,
              rules.temperature == -30, rules.hour == 9, rules.minute == 15, rules.researched.contains(beacon),
              rules.buildings[tent] == 1, rules.available == studio.rules.available,
              file.moves[point.id]?.after == [93.5,point.pos[1]],
              try JSONDecoder().decode(ProjectMapPatch.self,from:encode(patch)) == patch else {
            throw Problem("Fallo al programar el inicio y los puntos del mapa.")
        }
        let applied = file
        try ProjectMapBlocks.restore(patch,to:&file,studio:studio)
        guard file == home else { throw Problem("No se recuperó la escena vacía.") }

        // These unrelated changes must survive removal.
        file = applied
        file.design?.rules?.supplies["Steel"] = 73
        try file.move(point,to:[93.5,27.5])
        try ProjectMapBlocks.restore(patch,to:&file,studio:studio)
        var expected = home
        var other = studio.rules
        other.supplies["Steel"] = 73
        expected.setDesign(MapDesign(rules:other))
        try expected.move(point,to:[point.pos[0],27.5])
        guard file == expected else { throw Problem("La retirada pisó cambios ajenos al lienzo.") }

        // Imported projects may list technologies in another order.
        var original = home
        other.available.reverse()
        other.researched = Array(other.available.prefix(3))
        original.setDesign(MapDesign(rules:other))
        file = original
        let removal = [FBCommand(owner:studio.active,type:"ff_map_technology",
                                 fields:["TECH":other.available[1],"STATE":"unavailable"]),
                       FBCommand(owner:studio.active,type:"ff_map_technology",
                                 fields:["TECH":other.available[2],"STATE":"unresearched"])]
        guard let restore = try ProjectMapBlocks.apply(removal,to:&file,studio:studio),
              file.layout.rules?.available.contains(other.available[1]) == false,
              file.layout.rules?.researched.contains(other.available[2]) == false else {
            throw Problem("Los dos estados de tecnología no se aplicaron por separado.")
        }
        try ProjectMapBlocks.restore(restore,to:&file,studio:studio)
        guard file == original else { throw Problem("Cambió el orden de las tecnologías.") }
        file = applied
        file.design?.rules?.supplies["Coal"] = 120
        let conflicting = file
        guard (try? ProjectMapBlocks.restore(patch,to:&file,studio:studio)) == nil, file == conflicting else {
            throw Problem("No se detectó una edición manual del carbón.")
        }
        func reject(_ invalid: [FBCommand]) throws {
            var candidate = studio.maps.now
            do { try ProjectMapBlocks.apply(invalid,to:&candidate,studio:studio) }
            catch {
                guard candidate == studio.maps.now else { throw Problem("La validación de mapa dejó escrituras parciales.") }
                return
            }
            throw Problem("Se aceptó un programa de mapa inválido.")
        }
        try reject([actions[0],actions[0]])
        try reject([actions[0],FBCommand(owner:studio.active,type:"ff_map_time",fields:["UNIT":"hour","VALUE":"24"])])
        try reject([FBCommand(owner:studio.active,type:"ff_map_temperature",fields:["VALUE":"-17"])])
        try reject([FBCommand(owner:"otro",type:actions[0].type,fields:actions[0].fields)])
        try reject([FBCommand(owner:studio.active,type:"ff_map_population",fields:["GROUP":"Workers","VALUE":"2.5"])])
        try reject([FBCommand(owner:studio.active,type:"ff_map_building",fields:["BUILDING":beacon,"VALUE":"2"])])
        studio.extra.locked = [point.id]
        try reject([actions[7]])
        studio.extra.locked = []

        // Test all 14 scenes, including eight Endless maps that reject campaign rules.
        for city in studio.engine.maps {
            let base = MapFile(scene:city.id,sha:city.sha)
            studio.maps = History(base)
            let marker = studio.activePoints[0]
            var commands = [FBCommand(owner:studio.active,type:"ff_map_move",
                fields:["POINT":marker.id,"AXIS":"z","VALUE":String(marker.pos[1] + 1)])]
            if city.preset == nil { try reject([actions[0]]) }
            else { commands.append(actions[0]) }
            if city.id == "5c086a66" {
                try reject([FBCommand(owner:studio.active,type:"ff_map_time",fields:["UNIT":"hour","VALUE":"6"])])
            }
            var changed = base
            guard let undo = try ProjectMapBlocks.apply(commands,to:&changed,studio:studio),
                  try studio.engine.loadMap(encode(changed)) == changed else { throw Problem("Mapa ilegible · " + city.id) }
            try ProjectMapBlocks.restore(undo,to:&changed,studio:studio)
            guard changed == base else { throw Problem("Retirada incompleta · " + city.id) }
        }

        // Reopen the project and check that removal bindings survive.
        studio.maps = History(home)
        let draft = BlockDraft(workspace:try graph.serialized(),base:try studio.blockFingerprint(),
                               fields:[:],pending:true,programs:[])
        try studio.applyBlocks(plan:nil,programs:[:],draft:draft,commands:actions)
        let project = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".frostmod")
        defer { try? FileManager.default.removeItem(at:project) }
        _ = try studio.work.save(project,studio.engine,previous:nil)
        let (reopened,_) = try ModWorkspace.open(project,studio.engine)
        guard reopened.map == applied, let saved = reopened.extras.blocks, !saved.pending,
              saved.mapPatch == patch else { throw Problem("Se perdió el vínculo del mapa al guardar.") }
        try studio.applyBlocks(plan:nil,programs:[:],draft:saved)
        guard studio.maps.now == home else { throw Problem("La retirada dejó cambios de mapa en el proyecto.") }
        let files = try reopened.cookFiles(studio.engine)
        guard let data = files["Mods/" + studio.active + "/Maps/" + studio.active + ".frostdesign.json"],
              try studio.engine.loadMap(data) == applied else { throw Problem("Falta el diseño de mapa en el paquete.") }
        let zip = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
        defer { try? FileManager.default.removeItem(at:zip) }
        print(try runCook(studio.engine.folder,files,.zip,zip))
        print("PROJECT_MAP_BLOCKS_OK · 7 plantillas · 14 mapas · retirada, conflictos y ZIP")
    }
}
