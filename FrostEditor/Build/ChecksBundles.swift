// Banco de exportación sin interfaz. Solo lee los proyectos de entrada.
import Foundation

@main struct ChecksBundles {
    static func main() throws {
        let args = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath:$0) }
        let engine = try Engine(args[0])
        let out = args[1]
        func check(_ work: ModWorkspace, _ name: String, _ expected: Set<String>) throws {
            let files = try work.cookFiles(engine)
            let prefix = "Mods/" + work.active + "/"
            precondition(Set(files.keys) == Set(expected.union(["mod.json"]).map { prefix + $0 }))
            let spec = try JSONSerialization.jsonObject(with:files[prefix+"mod.json"]!) as! [String:Any]
            precondition(spec["id"] as? String == work.active && spec["type"] as? String == "bundle")
            let hashes = spec["content"] as! [String:String]
            precondition(Set(hashes.keys)==expected)
            for key in expected { precondition(hashes[key]==digest(files[prefix+key]!)) }
            print(name,try runCook(engine.folder,files,.zip,out.appendingPathComponent(name+".zip")))
        }
        let scene = try engine.loadMap(readSmall(args[2]))
        let base = Project(profile:engine.catalog.profile)
        // El almacén de Objetos es local. La posición del original sí se exporta.
        let autumn = engine.maps.first { $0.id == "0d8ed6c5" }!
        let store = autumn.landmarks.first { $0.name == "Almacén" }!
        let local = Placed(asset:"a48fad87", name:"Mi almacén", pos:[55,22], footprint:[-2,-2,2,2])
        var design = MapFile(scene:autumn.id,sha:autumn.sha)
        design.setDesign(MapDesign(objects:[local]))
        func workspace() -> ModWorkspace {
            ModWorkspace(project:base,active:"mi_mod",map:design,mode:"Builders",extras:Extras(),binaries:[:])
        }
        do { _ = try workspace().cookFiles(engine); fatalError("Se aceptó un mod sin cambios jugables") }
        catch let issue as Problem { precondition(issue.message.contains("Almacén")) }
        let resources = engine.assets.values.filter { $0.group == "Recursos" && engine.exportableAssets.contains($0.id) }.sorted { $0.id < $1.id }
        precondition(resources.count == 19 && resources.allSatisfy { engine.exportableAssets.contains($0.id) })
        let piles = resources.prefix(4).enumerated().map { i,a in
            Placed(asset:a.id,name:a.name,pos:[Double(60+i*10),30],footprint:[-2,-2,2,2])
        }
        design.setDesign(MapDesign(objects:[local]+piles))
        let projectURL = out.appendingPathComponent("almacen.frostmod")
        _ = try workspace().save(projectURL,engine,previous:nil)
        let (saved,_) = try ModWorkspace.open(projectURL,engine)
        precondition(saved.map == design && saved.excluded(engine) == ["Almacén"])
        let key = "Maps/mi_mod.frostdesign.json"
        let cooked = try engine.loadMap(saved.cookFiles(engine)["Mods/mi_mod/"+key]!)
        precondition(cooked.layout.objects == piles && cooked.layout.anchors.isEmpty)
        try check(saved,"cinco_objetos",[key])
        design.design!.objects[1].role = ObjectRole(kind:.housing,template:ObjectRole.house)
        precondition((try? workspace().cookFiles(engine)) == nil)
        let grid = Polar(engine.construction,autumn,design,"Builders")
        let fitted = try grid.snap(design.layout.objects[1],turn:0,search:true)
        design.design!.objects[1] = fitted
        let reassigned = try engine.loadMap(workspace().cookFiles(engine)["Mods/mi_mod/"+key]!)
        precondition(reassigned.layout.objects == [fitted] + Array(piles.dropFirst()))
        precondition(workspace().excluded(engine) == ["Almacén"])
        try check(workspace(),"vivienda",[key])
        design.setDesign(MapDesign(objects:[local],anchors:[store.id:local.pos]))
        let moved = try engine.loadMap(workspace().cookFiles(engine)["Mods/mi_mod/"+key]!)
        precondition(moved.layout.objects.isEmpty && moved.layout.anchors == [store.id:local.pos])
        try check(workspace(),"traslado_almacen",[key])
        design.setDesign(MapDesign(objects:[local]+piles))
        design.design!.objects[1].amount = 2
        do { _ = try workspace().cookFiles(engine); fatalError("Cantidad no admitida") }
        catch let issue as Problem { precondition(issue.message.contains("cantidad")) }
        let map = ModWorkspace(project:base,active:"mi_mod",map:scene,mode:"Builders",
                               extras:Extras(),binaries:[:])
        try check(map,"mapa",["Maps/mi_mod.frostdesign.json"])
        var mixed = base
        mixed.mods["mi_mod"]!.changes["6373a47b5aae7aad2d40767fbe2a88e2.construction.wood"] = Delta(before:10,after:5)
        var extras=Extras(name:"Ciudad de prueba",author:"Banco")
        extras.trees = #"{"schema":"FrostTrees/1","changes":[{"type":"law","id":"bc488c39c99517b38f4755d3645b289f","set":{"hope":0.1}}]}"#
        let city = ModWorkspace(project:mixed,active:"mi_mod",map:scene,mode:"Builders",extras:extras,binaries:[:])
        try check(city,"mixto",["Gameplay/Gameplay.json","Maps/mi_mod.frostdesign.json","Laws/mi_mod.frosttree.json"])
        for url in args.dropFirst(3) {
            let (work,_) = try ModWorkspace.open(url,engine)
            print("Proyecto anterior",work.active,work.extras.treeCount,work.excluded(engine))
            if let trees = work.extras.trees {
                let files = try work.cookFiles(engine)
                let file = files.first { $0.key.hasSuffix(".frosttree.json") }!
                precondition(file.value == Data(trees.utf8))
                try check(work,work.active,[String(file.key.dropFirst(("Mods/"+work.active+"/").count))])
            } else {
                precondition(work.extras.menu != nil && !work.excluded(engine).isEmpty)
                do { _ = try work.cookFiles(engine); fatalError("ZIP vacío") }
                catch let error as Problem { print("Solo diseño local",error.message) }
            }
        }
    }
}
