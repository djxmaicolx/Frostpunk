import Foundation

// Export the same mod with its main canvas, all three canvases and finally both custom buildings.
@MainActor enum ChecksFullMod {
    private typealias Row = [String:Any]
    private typealias Step = (String,[String:String])
    private static let technology="7159e69c056a85879c42ae9ebf1656e9"
    private static let law="a8f0a068cfd0afa65342787d4f0c4074"
    private static let event="69fe018ddb532f8438441a5205c52106"

    private static func wait(_ session:BlockSession) throws {
        let deadline=Date().addingTimeInterval(20)
        while !session.ready && !session.failed && Date()<deadline {
            RunLoop.main.run(until:Date().addingTimeInterval(0.03))
        }
        guard session.ready && !session.failed else {
            throw Problem("Validación de "+session.title+" · "+session.message)
        }
    }

    private static func program(_ studio:Studio, _ steps:[Step], action:Step) throws -> BlockSession {
        let session=BlockSession(studio)
        guard let catalog=session.catalog,let root=session.graph.roots.first else {throw Problem(session.message)}
        session.edit { graph in
            var parent=root
            for (index,step) in (steps+[action]).enumerated() {
                var node=try catalog.make(step.0)
                node.fields.merge(step.1) {_,new in new}
                let slot=FBSlot(parent:parent,key:index==steps.count ? "BODY":"NEXT")
                try graph.insert(node,at:slot,catalog:catalog)
                parent=node.id
            }
        }
        try wait(session)
        guard session.stored?.pending==true else {throw Problem("El borrador no quedó en su destino.")}
        try session.apply()
        guard session.stored?.pending==false else {throw Problem("El programa no se aplicó.")}
        return session
    }

    private static func reopen(_ studio:Studio, _ out:URL, _ name:String) throws -> Studio {
        let url=out.appendingPathComponent(name+".frostmod")
        _=try studio.work.save(url,studio.engine,previous:nil)
        let copy=Studio(studio.engine)
        try copy.loadWorkspace(url)
        guard copy.extra==studio.extra,copy.project==studio.project,copy.maps.now==studio.maps.now else {
            throw Problem("El proyecto cambió al reabrir "+name)
        }
        return copy
    }

    private static func export(_ studio:Studio, _ out:URL, _ name:String, global:Bool, types:Bool) throws {
        let files=try studio.work.cookFiles(studio.engine)
        let base="Mods/"+studio.active+"/"
        func object(_ relative:String) throws -> Row {
            guard let data=files[base+relative], let row=try JSONSerialization.jsonObject(with:data) as? Row else {
                throw Problem("Archivo ausente o inválido · "+relative)
            }
            return row
        }
        let manifest=try object("mod.json")
        let logic=try object("Behaviors/main.json")
        var city=logic
        if types {
            guard manifest["typesProfile"] as? String=="Frost162/1.0.0+MacTypes/dev1",
                  logic["schema"] as? String=="FrostBehaviors/2",
                  let docs=logic["documents"] as? [String:Row], docs.count==(global ? 3:2),
                  let data=files[base+"Buildings/Types.json"],
                  try JSONDecoder().decode([BuildingType].self,from:data)==studio.extra.definitions else {
                throw Problem("Falta el perfil dev1 de los dos tipos.")
            }
            for type in studio.extra.definitions {
                guard let doc=docs[type.id],doc["template"] as? String==type.id,doc["sheet"] != nil,
                      let nodes=doc["nodes"] as? [Row],nodes.first?["event"] as? String==(type.base==ObjectRole.house ? "action1":"tick") else {
                    throw Problem("Se cruzaron las acciones de "+type.title)
                }
            }
            city=docs["main"] ?? [:]
        } else if manifest["typesProfile"] != nil {throw Problem("Perfil dev1 innecesario.")}
        if global {
            let tree=try object("Campaigns/"+studio.active+".frosttree.json")
            guard let rows=tree["changes"] as? [Row],rows.count==4,
                  let gameplay=files[base+"Gameplay/Gameplay.json"],try studio.engine.load(gameplay)==studio.project,
                  let scene=files[base+"Maps/"+studio.active+".frostdesign.json"],
                  try studio.engine.loadMap(scene).layout.rules?.supplies["Wood"]==125,
                  city["template"] as? String=="$city",let nodes=city["nodes"] as? [Row],
                  nodes.first?["event"] as? String=="create",nodes.last?["op"] as? String=="notify" else {
                throw Problem("Falta parte del programa global en "+name)
            }
            let edits=Dictionary(uniqueKeysWithValues:rows.compactMap { row -> (String,Row)? in
                guard let id=row["id"] as? String,let fields=row["set"] as? Row else {return nil}
                return (id,fields)
            })
            guard edits[technology]?["hours"] as? Double==3.5,edits[law]?["signable"] as? Bool==false,
                  edits[event]?["probability"] as? Double==0.25 else {throw Problem("Ajustes de árbol incorrectos.")}
        } else {
            guard city.isEmpty,files.count==3 else {throw Problem("La retirada dejó contenido del lienzo global.")}
        }
        // The built-in exporter checks each ZIP member against the manifest.
        let zip=out.appendingPathComponent(name+".zip")
        print(try runCook(studio.engine.folder,files,.zip,zip))
        guard try Data(contentsOf:zip).starts(with:[0x50,0x4b,0x03,0x04]) else {throw Problem("Falta el ZIP · "+name)}
        print("BLOCK_ZIP_OK",name,files.count)
    }

    private static func reject(_ studio:Studio, _ operation:() throws -> Void) throws {
        let project=studio.project, map=studio.maps.now, extra=studio.extra
        do {try operation()} catch {
            guard studio.project==project,studio.maps.now==map,studio.extra==extra else {
                throw Problem("Un conflicto dejó cambios parciales.")
            }
            print("BLOCK_CONFLICT_OK",error.localizedDescription)
            return
        }
        throw Problem("Se sobrescribió un cambio ajeno al lienzo.")
    }

    private static func testModel(_ source:Studio,_ out:URL,_ path:URL) throws {
        let studio = Studio(source.engine)
        let (fixture,_) = try ModWorkspace.open(path,studio.engine)
        guard let mesh = fixture.extras.assets.first(where:{ !$0.png }) else { throw Problem("Modelo de prueba ausente.") }
        studio.extra.assets = fixture.extras.assets
        studio.binaries = fixture.binaries
        studio.selectItem(BuildingType.hub)
        studio.createType()
        let original = studio.currentType!
        studio.openTypeBlocks(original)
        let session = try program(studio,[
            ("ff_type_asset",["ASSET":mesh.id]),
            ("ff_type_category",["CATEGORY":"Recursos"]),
            ("ff_type_research",["TECH":technology]),
            ("ff_type_visible",["STATE":"on"]),
            ("ff_on_button",["VALUE":"Registrar"])
        ],action:("ff_count",["VALUE":"1"]))
        let copy = try reopen(studio,out,"Modelo")
        guard let t = copy.currentType, t.asset == mesh.id, t.menuEnabled == true, t.categoryOverride == "Recursos",
              t.requirementOverride == technology else { throw Problem("Falta el modelo o sus reglas.") }
        let files = try copy.work.cookFiles(copy.engine)
        guard files.keys.contains(where:{$0.hasSuffix(".mesh")}),files.keys.contains(where:{$0.hasSuffix(".dds")}) else { throw Problem("Falta la malla o el albedo.") }
        print(try runCook(copy.engine.folder,files,.zip,out.appendingPathComponent("Modelo.zip")))
        try session.clear()
        guard studio.currentType == original, studio.binaries == fixture.binaries else { throw Problem("Retirada del modelo") }
        print("BLOCK_MODEL_OK · malla, albedo, investigación, categoría, menú y contador")
    }

    static func run(_ s:Studio,_ out:URL) throws {
        if let source=ProcessInfo.processInfo.environment["FROSTEDITOR_BLOCK_MODEL"] {
            try testModel(s,out,URL(fileURLWithPath:source))
        }
        let starter = Studio(s.engine)
        let example = BlockSession(starter)
        example.start(.winter)
        try wait(example)
        try example.apply()
        let files = try starter.work.cookFiles(starter.engine)
        guard starter.total == 2,starter.rules.supplies["Wood"] == 125,starter.extra.treeCount == 1,
              let lab = example.output?.lab, try BlockTrial().run(lab,.sample).log.first?.contains("carbón") == true else {
            throw Problem("Programa de Primer invierno")
        }
        var trial = try BlockTrial().run(lab,.start).run(lab,.advance)
        guard trial.materials["coal"] == 50,trial.minutes == 60,trial.log.first?.contains("carbón") == true else {
            throw Problem("Falta el aviso de escasez en el primer intervalo.")
        }
        trial.materials["coal"] = 100
        trial = try trial.run(lab,.update).run(lab,.advance)
        guard trial.minutes == 120,trial.log.first?.contains("Sin avisos") == true else {
            throw Problem("Se avisó de escasez con 100 de carbón.")
        }
        print("BLOCK_THRESHOLD_OK · 50 avisa y 100 no avisa")
        print(try runCook(starter.engine.folder,files,.zip,out.appendingPathComponent("PrimerInvierno.zip")))
        print("BLOCK_STARTER_OK · Primer invierno")
        let studio=Studio(s.engine)
        let initialMap=studio.maps.now
        studio.openProjectBlocks()
        _=try program(studio,[
            ("ff_construction",["BUILDING":"Tent","RESOURCE":"wood","VALUE":"8"]),
            ("ff_production",["BUILDING":"recipe/Canteen_FoodRations_standard","RESOURCE":"food_rations","VALUE":"7"]),
            ("ff_map_stock",["RESOURCE":"Wood","VALUE":"125"]),
            ("ff_tree_hours",["TECH":technology,"VALUE":"3.5"]),
            ("ff_tree_sign",["LAW":law,"STATE":"off"]),
            ("ff_tree_chance",["EVENT":event,"VALUE":"25"]),
            ("ff_tree_event",["EVENT":event,"STATE":"off"]),
            ("ff_tree_law",["LAW":law,"STATE":"on"]),
            ("ff_tree_pause",[:]),
            ("ff_tree_title",[:]),
            ("ff_tree_body",[:]),
            ("ff_on_create",[:])
        ],action:("ff_notify",["VALUE":"Comienza el turno"]))
        let global=try reopen(studio,out,"Ciudad")
        guard global.total==2,global.rules.supplies["Wood"]==125 else {throw Problem("Faltan datos de la ciudad.")}
        try export(global,out,"Ciudad",global:true,types:false)

        global.selectItem(ObjectRole.house)
        global.createType()
        guard let house=global.currentType else {throw Problem("Casa adicional")}
        global.openTypeBlocks(house)
        _=try program(global,[
            ("ff_type_cost",["RESOURCE":"wood","VALUE":"31"]),
            ("ff_on_button",["VALUE":"Registrar"])
        ],action:("ff_count",["VALUE":"1"]))
        global.selectItem(BuildingType.hub)
        global.createType()
        guard let hub=global.currentType else {throw Problem("Caldera adicional")}
        global.openTypeBlocks(hub)
        _=try program(global,[
            ("ff_type_cost",["RESOURCE":"steel","VALUE":"15"]),
            ("ff_on_tick",["VALUE":"30"])
        ],action:("ff_count",["VALUE":"2"]))
        let combined=try reopen(global,out,"Combinado")
        guard combined.extra.definitions.map(\.id)==[house.id,hub.id],
              combined.extra.definitions[0].costs["wood"]==31,combined.extra.definitions[1].costs["steel"]==15,
              combined.extra.typeBlocks?.count==2,combined.extra.pendingBlocks==0 else {throw Problem("Aislamiento de tipos")}
        try export(combined,out,"Combinado",global:true,types:true)

        combined.openProjectBlocks()
        let main=BlockSession(combined)
        try wait(main)
        let before=combined.maps.now
        var external=before.layout
        external.rules?.supplies["Wood"]=135
        combined.maps.now.setDesign(external)
        try reject(combined) {try main.apply()}
        combined.maps.now=before
        let originalTrees=combined.extra.trees
        combined.extra.trees=originalTrees?.replacingOccurrences(of:"3.5",with:"6.5")
        try reject(combined) {try main.clear()}
        combined.extra.trees=originalTrees
        try main.clear()
        guard combined.extra.blocks==nil,combined.extra.trees==nil,combined.extra.behaviors==nil,
              combined.total==0,combined.maps.now==initialMap,combined.extra.typeLogic==global.extra.typeLogic,
              combined.extra.typeBlocks==global.extra.typeBlocks else {throw Problem("Retirada del programa de ciudad")}
        let types=try reopen(combined,out,"DosTipos")
        try export(types,out,"DosTipos",global:false,types:true)

        types.openTypeBlocks(house)
        let first=BlockSession(types)
        try wait(first)
        types.extra.types?[0].costs["wood"]=32
        try reject(types) {try first.clear()}
        types.extra.types?[0].costs["wood"]=31
        try first.clear()
        guard types.extra.definitions[0]==house, types.extra.typeBlocks?[house.id]==nil,
              types.extra.typeLogic?[house.id]==nil, types.extra.definitions[1]==global.extra.definitions[1],
              types.extra.typeLogic?[hub.id]==global.extra.typeLogic?[hub.id] else {throw Problem("Retirar Casa afectó a Caldera.")}
        types.openTypeBlocks(hub)
        let second=BlockSession(types)
        try wait(second)
        try second.clear()
        guard types.extra.definitions==[house,hub],types.extra.typeBlocks==nil,types.extra.typeLogic==nil else {
            throw Problem("Quedaron cambios de bloques en los tipos.")
        }
        print("FULL_MOD_OK · tres proyectos reabiertos, tres ZIP, tres conflictos y retirada por destino")
    }
}
