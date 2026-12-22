import AppKit
import SceneKit

// Cada exportación se verifica en su propio directorio temporal.
private final class CatalogExport: Operation, @unchecked Sendable {
    let folder,output:URL
    let files:[String:Data]
    var result:Result<String,Error>?
    init(_ folder:URL,_ files:[String:Data],_ output:URL) {
        self.folder=folder
        self.files=files
        self.output=output
    }
    override func main() {
        result=Result { try runCook(folder,files,.zip,output) }
    }
}

@main @MainActor struct ChecksAuthoring {
    static func main() throws {
        let out=URL(fileURLWithPath:CommandLine.arguments[1])
        let source=URL(fileURLWithPath:CommandLine.arguments[2])
        let engine=try Engine(EditorRuntime.cache)
        let s=Studio(engine)
        let house=ObjectRole.house
        let hub=BuildingType.hub
        func reject(_ text:String,_ job:() throws -> Void) throws {
            do { try job() }
            catch { guard error.localizedDescription.contains(text) else { throw error }; return }
            throw Problem("Se admitió un error · "+text)
        }
        let catalog = engine.catalog.objects.filter{$0.value.visible && $0.value.category != "Recetas"}
        var rows=["categoría\toriginal\tGUID\tplantilla\tmiembro\tvariante\tmallas\tsubpanel estimado\tperfil ZIP\tprueba en partida"]
        precondition(engine.generatorSteps.count==12 && Set(engine.generatorSteps.values.map(\.step)).count==6)
        var released=0
        var batch=[BuildingType]()
        var phases=[BuildingType]()
        let queue=OperationQueue()
        queue.maxConcurrentOperationCount=3
        var checks=[CatalogExport]()
        func schedule(_ files:[String:Data],_ output:URL) {
            let job=CatalogExport(engine.folder,files,output)
            checks.append(job)
            queue.addOperation(job)
        }
        func flush() throws {
            guard !batch.isEmpty else { return }
            let project=Studio(engine)
            project.extra.types=batch
            let files=try project.work.cookFiles(engine)
            schedule(files,out.appendingPathComponent("catalogo-\(released).zip"))
            var docs=[String:String]()
            for (i,t) in batch.enumerated() {
                let source=engine.buildings[t.base]!
                precondition(NativeRoute.all[source.panel] != nil)
                var doc:[String:Any]=["api":1,"version":1,"component":"Prueba","template":t.id,"interval":5,
                    "nodes":[["id":"start","op":"on","event":"tick","next":"n"],["id":"n","op":"add","key":"n","value":String(i+1)]],
                    "defaults":["n":0],"panel":["title":"Prueba","lines":["Contador {n}"],"buttons":[]] as [String:Any]]
                doc["sheet"]="Prueba"
                docs[t.id]=String(decoding:try JSONSerialization.data(withJSONObject:doc),as:UTF8.self)
            }
            project.extra.typeLogic=docs
            let program=try project.work.cookFiles(engine)
            schedule(program,out.appendingPathComponent("logica-\(released).zip"))
            batch.removeAll()
        }
        let examples=["Puesto médico":"f8e7d530","Enfermería":"064030c9","Residencia":"b90d620f","Casa":"86688d49",
            "Caldera de vapor":"2e1c4cca","Cárcel":"02315c97","Mina de carbón":"d9fb2883","Carpa · El último otoño":"740303b2"]
        precondition(catalog.count==113 && Set(catalog.values.map(\.category)).count==10)
        precondition(Set(examples.keys).isSubset(of:catalog.values.map(\.name)))
        let scratch=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:scratch,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:scratch) }
        for key in catalog.keys.sorted() {
            let item=catalog[key]!, native=engine.buildings[key]!
            if let expected=examples[item.name] { precondition(native.models.first?.key==expected) }
            let test=Studio(engine)
            test.selectItem(key)
            let preview=try OriginalPreview.load(BuildingCard(s:test).original,engine.folder)
            precondition(preview.rootNode.childNodes.filter{$0.geometry != nil}.count==native.models.count)
            for variant in native.variants {
                test.selectItem(key)
                test.originalScenario=variant.scenario
                test.editingLogic=true
                test.editingLogic=false
                precondition(BuildingCard(s:test).variant.scenario==variant.scenario)
                let node=OriginalRecord.identity(key,variant.scenario)
                let record=OriginalRecord.index[node]!
                let original=test.player(key,variant.scenario,nil,nil)!
                precondition(original.labels.count==max(1,original.tabKeys.count))
                for i in native.tabs.indices {
                    original.session.page=i
                    precondition(original.tab==native.tabs[i] && original.route?.controls[original.tab] != nil)
                }
                let simulated=Studio(engine)
                let model=native.models.first!.key
                precondition(engine.assets[model] != nil)
                let sc=variant.scenario.isEmpty ? nil : variant.scenario
                try simulated.placeBuilding(key,model:model,scenario:sc)
                let first=simulated.activeObject!
                let firstPanel=simulated.player(key,sc,nil,first)!
                firstPanel.session.toggle()
                try simulated.placeBuilding(key,model:model,scenario:sc)
                let second=simulated.activeObject!
                let secondPanel=simulated.player(key,sc,nil,second)!
                simulated.selected=first.id
                precondition(first.id != second.id && secondPanel.session.power && !simulated.player(key,sc,nil,simulated.activeObject)!.session.power)
                precondition(firstPanel.variant.scenario==variant.scenario && simulated.activeObject==first)
                let facts=BuildingCard.activityRules[key]![variant.scenario]!
                precondition(facts.count>=2 && facts.allSatisfy{ $0.count==3 && !$0[2].isEmpty })
                precondition(facts.allSatisfy{record.edges.contains($0)})
                test.createType(scenario:variant.scenario.isEmpty ? nil : variant.scenario)
                let i=test.extra.definitions.count-1
                let t=test.currentType!
                precondition(t.base==key && t.costs==variant.costs && !t.description.isEmpty)
                precondition(NSImage(contentsOf:engine.folder.appendingPathComponent("Interiors/"+variant.image+".png")) != nil)
                test.extra.types?[i].title="Ensayo "+String(key.prefix(8))
                test.extra.types?[i].description="Edificio de prueba"
                if let resource=t.costs.keys.sorted().first(where:{$0 != "hours"}) {
                    test.extra.types?[i].costs[resource]! += 1
                }
                let url=scratch.appendingPathComponent(t.id+".frostmod")
                _=try test.work.save(url,engine,previous:nil)
                let opened=Studio(engine)
                try opened.loadWorkspace(url)
                precondition(opened.currentType==test.currentType && opened.currentType?.id==t.id)
                precondition(opened.scenePast.isEmpty && opened.sceneFuture.isEmpty)
                let files=try opened.work.cookFiles(engine)
                precondition(files["Mods/mi_mod/Buildings/Types.json"] != nil)
                let spec=try JSONSerialization.jsonObject(with:files["Mods/mi_mod/mod.json"]!) as! [String:Any]
                if t.costs["hours"] != 0 {
                    precondition(spec["typesProfile"]==nil)
                    released += 1
                    batch.append(opened.currentType!)
                    if batch.count==16 { try flush() }
                } else {
                    precondition(spec["typesProfile"] as? String=="Frost162/1.0.0+MacTypes/dev1")
                    phases.append(opened.currentType!)
                    opened.extra.types?[i].costs["hours"]=1
                    try reject("depende del generador"){ _=try opened.work.cookFiles(engine) }
                }
                rows.append([item.category,item.name,key,native.template,native.member,variant.label,
                    native.models.map(\.key).joined(separator:","),native.panel,t.costs["hours"] != 0 ? "b7" : "dev1","Pendiente · construcción y selección por instancia"].joined(separator:"\t"))
            }
        }
        try flush()
        precondition(rows.count==126 && released==113 && phases.count==12)
        batch=phases
        released+=phases.count
        try flush()
        queue.waitUntilAllOperationsAreFinished()
        for job in checks {
            guard let result=job.result else { throw Problem("Falta resultado de " + job.output.lastPathComponent) }
            print(try result.get())
        }
        try rows.joined(separator:"\n").write(to:out.appendingPathComponent("Cobertura.tsv"),atomically:true,encoding:.utf8)
        print("OK · 113 plantillas, 125 casos de edición y reapertura, 10 categorías, 113 registros b7, 12 fases dev1, 125 combinaciones con lógica dev1")
        let probe=Studio(engine)
        probe.selectItem(house)
        probe.createType()
        let identity=probe.currentType!.id
        probe.changeBase(hub)
        precondition(probe.currentType?.id==identity && probe.currentType?.costs["steel"]==20)
        probe.undo()
        precondition(probe.currentType?.base==house)
        probe.undo(true)
        precondition(probe.currentType?.base==hub)
        probe.extra.types?[0].categoryOverride="Recursos"
        _=try probe.work.cookFiles(engine)
        probe.extra.types?[0].accessOverride="Conexión a calle"
        try reject("geometría"){ _=try probe.work.cookFiles(engine) }
        probe.undo()
        probe.undo()
        probe.extra.types?[0].description=""
        try reject("Revisa nombre"){ _=try probe.work.cookFiles(engine) }
        try s.placeBuilding(house,model:BuildingType.models[house]!)
        for key in [house,hub] {
            let model=engine.assets[BuildingType.models[key]!]!
            let preview=try OriginalPreview.load(model,engine.folder)
            precondition(preview.rootNode.childNodes.contains { $0.geometry?.firstMaterial?.diffuse.contents is NSImage })
            let view=SCNView(frame:NSRect(x:0,y:0,width:400,height:310))
            view.autoenablesDefaultLighting=true
            view.scene=preview
            let snapshot=view.snapshot()
            let bitmap=NSBitmapImageRep(data:snapshot.tiffRepresentation!)!
            let bytes=bitmap.representation(using:.png,properties:[:])!
            try bytes.write(to:out.appendingPathComponent(model.id+".png"))
        }
        var free=s.activeObject!
        precondition(free.polar != nil && s.work.excluded(engine).isEmpty)
        _=try s.work.cookFiles(engine)
        free.polar=nil
        s.storeObject(free)
        try reject("Ajustar aquí"){ _=try s.work.cookFiles(engine) }
        free.role=nil
        s.storeObject(free)
        precondition(!s.work.excluded(engine).isEmpty)
        s.undo();s.undo();s.undo()
        precondition(s.allObjects.isEmpty && !s.sceneFuture.isEmpty)
        let session=s.mapSession
        try s.configure("Nuevo proyecto","ensayo_autoria","1.0.0","")
        precondition(s.mapSession != session && s.selected==nil && s.sceneFuture.isEmpty)
        s.section = .map
        s.undo(true)
        precondition(s.allObjects.isEmpty)
        let meshURL=out.appendingPathComponent("portatil.mesh")
        _=try editorTool(engine.folder,["convert",source.appendingPathComponent("GeneradorPortatil.obj").path,meshURL.path])
        let png=LocalAsset(name:"Cobre.png",png:true)
        let asset=LocalAsset(name:"GeneradorPortatil.obj",png:false,albedo:png.id)
        let data=try Data(contentsOf:meshURL)
        let image=try Data(contentsOf:source.appendingPathComponent(png.name))
        for (a,bytes) in [(png,image),(asset,data)] {
            try AssetCodec.validate(a,bytes)
            s.binaries[a.id]=bytes
            s.extra.assets.append(a)
        }
        precondition(s.placeImport(asset.id,s.grid.point(19,0)))
        var copy=s.activeObject!
        copy.role=ObjectRole(kind:.building,template:BuildingProfile.workshop)
        s.storeObject(copy)
        s.fitBuilding(copy,search:true)
        copy=s.activeObject!
        precondition(copy.polar != nil && s.assetSelection==asset.id)
        let key=BuildingProfile.destinations(s.city.id,s.allObjects).keys.first!
        let raw=#"{"template":"\#(key)","script":"api.heat(1)"}"#
        precondition(BuildingProfile.capabilityWarning(raw).contains("api.heat"))
        func check(_ input:String) throws {
            try BuildingProfile.checkTargets(input,scene:s.city.id,objects:s.allObjects,catalog:engine.catalog,types:[])
        }
        try check(raw)
        s.report="Verificado"
        copy.enabled=false
        s.storeObject(copy)
        precondition(s.report=="Pendiente de validar")
        try reject("huérfano"){try check(raw)}
        try check(#"{"template":"$city","templates":["\#(house)"]}"#)
        s.undo()
        try check(raw)
        s.undo()
        try reject("huérfano"){try check(raw)}
        s.undo();s.undo()
        precondition(s.allObjects.isEmpty)
        s.undo();s.undo()
        precondition(s.extra.assets.isEmpty && s.binaries.isEmpty)
        for _ in 0..<6 {s.undo(true)}
        precondition(s.extra.instances==[copy] && s.binaries[asset.id]==data)
        s.undo()
        s.returnToBuilding()
        precondition(s.picked==BuildingProfile.workshop && s.cardObject?.id==copy.id)
        copy.role=ObjectRole(kind:.generator,template:"")
        copy.polar=nil
        s.storeObject(copy)
        precondition(s.activeObject==copy)
        s.createEmitter(from:copy)
        precondition(s.currentType?.asset==asset.id && s.extra.instances.first?.enabled==false)
        _=try s.work.cookFiles(engine)
        s.undo()
        precondition(s.extra.instances==[copy] && s.extra.definitions.isEmpty)
        s.undo(true)
        precondition(s.currentType?.asset==asset.id)
        let typeKey=s.currentType!.id
        try BuildingProfile.checkTargets(#"{"template":"\#(typeKey)"}"#,scene:s.city.id,objects:s.allObjects,catalog:engine.catalog,types:s.extra.definitions)
        try reject("huérfano"){ try check(#"{"template":"\#(typeKey)"}"#) }
        let delivered=source.appendingPathComponent("casa_y_portatil.frostmod")
        if FileManager.default.fileExists(atPath:delivered.path) {
            let opened=Studio(engine)
            opened.section = .editor
            try opened.loadWorkspace(delivered)
            precondition(opened.currentType?.title=="Casa adicional" && opened.scenePast.isEmpty && opened.sceneFuture.isEmpty)
            let files=try opened.work.cookFiles(engine)
            print(try runCook(engine.folder,files,.zip,out.appendingPathComponent("entrega.zip")))
        }
        print("OK · Historial, cambio de proyecto, destinos, selección, revisión, API y sector")
        let studio=Studio(engine)
        try studio.configure("Nuevo proyecto","casa_y_portatil","1.0.0","")
        studio.selectItem(house)
        studio.createType()
        studio.extra.types?[0].costs["wood"]=36
        studio.selectItem(hub)
        studio.createType()
        let focus=studio.currentType!.id
        func imported(_ file:String,_ link:String? = nil) throws {
            studio.importFile(source.appendingPathComponent(file),forType:focus,albedoOf:link)
            let deadline=Date().addingTimeInterval(60)
            while studio.busy && Date()<deadline { RunLoop.main.run(until:Date().addingTimeInterval(0.05)) }
            guard !studio.busy, studio.currentType?.id==focus, studio.report.hasPrefix("Importado") else {
                throw Problem(studio.report)
            }
        }
        try imported("GeneradorPortatil.obj")
        let assigned=studio.currentType!.asset
        precondition(studio.binaries[assigned]==data)
        try imported("Cobre.png",assigned)
        precondition(studio.extra.assets[0].albedo==studio.extra.assets[1].id)
        studio.undo()
        precondition(studio.extra.assets.count==1 && studio.extra.assets[0].albedo.isEmpty)
        studio.undo(true)
        precondition(studio.extra.assets.count==2)
        studio.extra.types?[1].costs["steel"]=15
        studio.extra.name="Casa adicional y Generador portátil"
        func export(_ id:String) throws {
            let url=out.appendingPathComponent(id+".frostmod")
            _=try studio.work.save(url,engine,previous:nil)
            let reopened=try ModWorkspace.open(url,engine).0
            precondition(reopened.extras.definitions==studio.extra.definitions && reopened.map.layout.objects.isEmpty)
            let files=try reopened.cookFiles(engine)
            precondition(!files.keys.contains{$0.hasSuffix("Gameplay.json")})
            print(try runCook(engine.folder,files,.check,nil))
            print(try runCook(engine.folder,files,.zip,out.appendingPathComponent(id+".zip")))
        }
        try export("casa_y_portatil")
        studio.cook(.check)
        studio.extra.types?[1].title="Otro título"
        let deadline=Date().addingTimeInterval(60)
        while studio.busy && Date()<deadline { RunLoop.main.run(until:Date().addingTimeInterval(0.05)) }
        precondition(!studio.busy && studio.report=="Pendiente de validar")
        studio.undo()
        var rules=studio.rules
        rules.researched=["2a644c9a14b42682904f57bc2f153432","6a330b7d72d2e0a06a454943cf2980a1"]
        rules.supplies["Wood"]=240
        rules.supplies["Steel"]=180
        rules.supplies["Coal"]=700
        studio.updateDesign{$0.rules=rules}
        try export("prueba_autoria")
        let lab=Studio(engine)
        try lab.configure("Nuevo proyecto","prueba_fichas","1.0.0","")
        lab.selectItem(house)
        lab.createBuilding()
        let draft=lab.currentType!
        precondition(draft.base.isEmpty && draft.title.isEmpty && draft.description.isEmpty && draft.costs.isEmpty)
        let draftURL=scratch.appendingPathComponent("vacio.frostmod")
        _=try lab.work.save(draftURL,engine,previous:nil)
        let empty=try ModWorkspace.open(draftURL,engine).0
        precondition(empty.extras.definitions==[draft])
        try reject("función nativa"){ _=try empty.cookFiles(engine) }
        lab.changeBase("f6a831d9683c3d9b904cd09ded358f8a")
        precondition(lab.currentType?.id==draft.id && lab.currentType?.title=="")
        lab.extra.types?[0].title="Puesto del norte"
        lab.extra.types?[0].description="Atención médica básica para cinco pacientes."
        lab.extra.types?[0].costs["wood"]=17
        for (key,title) in [(house,"Casa del norte"),(tentID,"Carpa del norte"),("98c676299c50c1841a4568ff11d61bde","Enfermería del norte"),(hub,"Caldera del norte")] {
            lab.selectItem(key)
            lab.createType()
            let i=lab.extra.definitions.count-1
            lab.extra.types?[i].title=title
            if key=="98c676299c50c1841a4568ff11d61bde" { lab.extra.types?[i].description="Atención hospitalaria para diez pacientes." }
            for key in lab.extra.definitions[i].costs.keys {
                lab.extra.types?[i].costs[key] = key=="hours" ? 0.25 : 1
            }
        }
        var play=lab.rules
        play.researched=rules.researched+["6afafac429500daec3418c38d51a4138"]
        play.supplies=rules.supplies
        play.supplies["Steam Cores"]=5
        play.population=["Workers":10,"Children":0,"Specialists":5,"Automaton":0]
        lab.updateDesign{$0.rules=play}
        let trial=out.appendingPathComponent("prueba_fichas.frostmod")
        _=try lab.work.save(trial,engine,previous:nil)
        let testFiles=try ModWorkspace.open(trial,engine).0.cookFiles(engine)
        print(try runCook(engine.folder,testFiles,.check,nil))
        print(try runCook(engine.folder,testFiles,.zip,out.appendingPathComponent("prueba_fichas.zip")))
        let custom=Studio(engine)
        custom.selectItem("f6a831d9683c3d9b904cd09ded358f8a")
        custom.createType(scenario:"El último otoño")
        custom.extra.types?[0].categoryOverride="Gente"
        custom.extra.types?[0].menuEnabled=false
        custom.extra.types?[0].accessOverride="Sin calle"
        custom.extra.types?[0].requirementOverride=rules.researched[0]
        print(try runCook(engine.folder,try custom.work.cookFiles(engine),.zip,out.appendingPathComponent("reglas.zip")))
    }
}
