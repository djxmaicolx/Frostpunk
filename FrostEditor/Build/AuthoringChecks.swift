import SwiftUI
import WebKit

// Start each authoring route in a clean Studio and keep its outputs in the isolated test directory.
@main @MainActor struct AuthoringChecks {
    typealias Row = [String:Any]
    typealias Files = [String:Data]
    static let output = EditorRuntime.temporary
    static let soup = "a8f0a068cfd0afa65342787d4f0c4074"

    static func main() async {
        setbuf(stdout,nil)
        do {
            NSApplication.shared.appearance = NSAppearance(named:.darkAqua)
            let engine = try Engine(EditorRuntime.cache)
            let art = GameInterface(folder:EditorRuntime.cache)
            let lang = EditorLanguage.shared
            let initial = lang.english
            defer { lang.english = initial }
            var failures = [String]()
            func check(_ name:String,_ task:() async throws -> Void) async {
                lang.english = false
                do { try await task() }
                catch {
                    print("JOURNEY_FAILURE",name,error.localizedDescription,error)
                    failures.append(name)
                }
            }
            await check("navigation") { try routes(engine) }
            await check("erasePlaced") { try erasePlaced(engine) }
            await check("eraseType") { try eraseType(engine) }
            await check("eraseAsset") { try await eraseAsset(engine,art) }
            await check("house") { try await house(engine,art) }
            await check("recipe") { try await production(engine) }
            await check("factory") { try await factory(engine) }
            await check("law") { try await law(engine,art) }
            await check("event") { try event(engine) }
            await check("scenario") { try campaign(engine) }
            guard failures.isEmpty else { throw Problem(failures.joined(separator:", ")) }
            print("JOURNEYS_OK · 5 recorridos · 6 ZIP · VERIFIED_OFFLINE")
        } catch {
            print("JOURNEYS_FAILED",error.localizedDescription,error)
            exit(1)
        }
    }

    static func reopen(_ s:Studio,_ name:String) throws -> Studio {
        let path = output.appendingPathComponent(name+".frostmod")
        _ = try s.work.save(path,s.engine,previous:nil)
        let fresh = Studio(s.engine)
        try fresh.loadWorkspace(path)
        guard fresh.project == s.project, fresh.maps.now == s.maps.now, fresh.extra == s.extra,
              fresh.active == s.active else { throw Problem("La reapertura cambió el proyecto · "+name) }
        return fresh
    }

    // Selection may move to the next item after removal. Compare only the actual data.
    static func verifyRemoval(_ s:Studio,_ name:String,map:MapFile,extra:Extras,files:Files,
                              remove:() -> Bool) throws {
        let before = s.work
        func matches(_ current:Studio,_ scene:MapFile,_ data:Extras,_ bytes:Files) -> Bool {
            current.maps.now == scene && current.extra == data && current.binaries == bytes &&
            current.project == before.project && current.active == before.active && current.mode == before.mode
        }
        guard remove(), matches(s,map,extra,files) else { throw Problem("Retirada selectiva · "+name) }
        s.undo()
        guard matches(s,before.map,before.extras,before.binaries) else { throw Problem("Deshacer · "+name) }
        s.undo(true)
        guard matches(s,map,extra,files) else { throw Problem("Rehacer · "+name) }
        let fresh = try reopen(s,name)
        guard matches(fresh,map,extra,files) else { throw Problem("Persistencia tras retirar · "+name) }
        print("JOURNEY_ERASE_OK",name,"3 → 2 → 3 → 2 · reapertura")
    }

    static func erasePlaced(_ engine:Engine) throws {
        let s = Studio(engine)
        for _ in 0..<3 { try s.useBuildingFromLibrary(ObjectRole.house,action:.place) }
        var scene = s.maps.now
        var layout = scene.layout
        guard layout.objects.count == 3 else { throw Problem("Se esperaban tres casas en la escena.") }
        let first = layout.objects.removeFirst()
        scene.setDesign(layout)
        s.selected = first.id
        s.extra.locked = [first.id]
        let locked = s.extra
        let original = s.maps.now
        let history = s.scenePast.count
        guard !s.erasePlaced(first.id), s.maps.now == original, s.extra == locked,
              s.scenePast.count == history else { throw Problem("Se retiró un objeto bloqueado o cambió el historial.") }
        s.extra.locked = []
        guard let target=BuildingProfile.destinations(s.city.id,[first]).keys.first else {throw Problem("Destino de la regla")}
        s.extra.behaviors = "{\"template\":\""+target+"\"}"
        guard !s.erasePlaced(first.id) else {throw Problem("Se ha borrado el destino de una regla")}
        s.extra.behaviors = nil
        s.selected = first.id
        s.extra.aligned = [first.id,layout.objects[0].id]
        s.extra.hidden = [layout.objects[1].id,first.id]
        var expected=s.extra
        expected.aligned.removeFirst()
        expected.hidden.removeLast()
        try verifyRemoval(s,"erasePlaced",map:scene,extra:expected,files:s.binaries) { s.erasePlaced(first.id) }
    }

    static func eraseType(_ engine:Engine) throws {
        let s = Studio(engine)
        for _ in 0..<3 { try s.useBuildingFromLibrary(ObjectRole.house,action:.derive) }
        var expected = s.extra
        var types = expected.definitions
        guard types.count == 3 else { throw Problem("Se esperaban tres tipos derivados de Casa.") }
        let chosen = types.remove(at:1)
        expected.types = types
        s.openType(chosen)
        let test = Studio(engine)
        try test.useBuildingFromLibrary(ObjectRole.house,action:.derive)
        guard let owner=test.currentType else {throw Problem("Falta tipo para comprobar su uso")}
        try test.placeBuilding(ObjectRole.house,model:"86688d49",type:owner)
        guard let placed=test.activeObject,!test.eraseType(owner.id),test.erasePlaced(placed.id),test.eraseType(owner.id)
        else {throw Problem("Vínculo de la instancia con el tipo")}
        try verifyRemoval(s,"eraseType",map:s.maps.now,extra:expected,files:s.binaries) { s.eraseType(chosen.id) }
    }

    static func eraseAsset(_ engine:Engine,_ art:GameInterface) async throws {
        let s = Studio(engine)
        // Identical names with distinct IDs and data. The third mesh is in use.
        let assets = (0..<3).map { _ in LocalAsset(name:"Modelo",png:false) }
        for (index,asset) in assets.enumerated() {
            let r = Float(index+1)
            let triangle:[Float] = [-r,0,-1,0,1,0,0,0, 0,0,2,0,1,0,0,1, r,0,-1,0,1,0,1,0]
            s.binaries[asset.id] = triangle.withUnsafeBytes { Data($0) }
        }
        s.extra.assets = assets
        guard Set(assets.map{s.assetLabel($0)}).count==3 else {throw Problem("Modelos homónimos indistinguibles")}
        let node=FBNode(type:"ff_type_asset",fields:["ASSET":assets[0].id])
        let graph=FBWorkspace(nodes:[node.id:node],roots:[node.id])
        let patch=BlockProperty(id:"test",key:"asset",before:try BlockProperty.bytes(assets[1].id),after:try encode(""))
        s.extra.typeBlocks=["test":BlockDraft(workspace:try graph.serialized(),base:"",fields:[:],pending:true,programs:[],properties:[patch])]
        guard !s.eraseAsset(assets[0].id),!s.eraseAsset(assets[1].id) else {throw Problem("Modelo de un bloque eliminado")}
        s.extra.typeBlocks=nil
        s.section = .map
        for x in [12.0,24.0,36.0] {
            guard s.placeImport(assets[2].id,[x,12]) else { throw Problem("No se pudo colocar la malla de ensayo.") }
        }
        var expected = s.extra
        let instance = expected.instances.removeFirst()
        s.selected = instance.id
        try verifyRemoval(s,"eraseInstance",map:s.maps.now,extra:expected,files:s.binaries) { s.erasePlaced(instance.id) }

        s.section = .workshop
        s.workshopTab = 2
        s.selected = nil
        s.assetSelection = assets[2].id
        let history = s.scenePast.count
        var files = s.binaries
        guard !s.eraseAsset(assets[2].id), s.extra == expected, s.binaries == files,
              s.scenePast.count == history else { throw Problem("Se retiró una malla que todavía tiene instancias.") }
        let first = expected.assets.removeFirst()
        files[first.id] = nil
        s.assetSelection = first.id
        let panel=window(NSHostingView(rootView:Workspace(s:s,art:art)))
        defer {panel.orderOut(nil)}
        try await capture(panel,"AssetsES",1030,625)
        try verifyRemoval(s,"eraseAsset",map:s.maps.now,extra:expected,files:files) { s.eraseAsset(first.id) }
    }

    // runCook checks the manifest and reads back the digest of every ZIP member.
    static func export(_ s:Studio,_ name:String) throws -> Files {
        let copy = try reopen(s,name)
        guard copy.extra.pendingBlocks == 0 else { throw Problem("Quedaron bloques sin aplicar · "+name) }
        let files = try copy.work.cookFiles(s.engine)
        let prefix = "Mods/"+copy.active+"/"
        guard files[prefix+"mod.json"] != nil, files.keys.allSatisfy({ $0.hasPrefix(prefix) }) else {
            throw Problem("Paquete incompleto o fuera del proyecto · "+name)
        }
        let zip = output.appendingPathComponent(name+".zip")
        print(try runCook(s.engine.folder,files,.zip,zip))
        guard try Data(contentsOf:zip).starts(with:[0x50,0x4b,0x03,0x04]) else { throw Problem("ZIP vacío · "+name) }
        print("JOURNEY_ZIP_OK",name,files.count)
        return Dictionary(uniqueKeysWithValues:files.map { (String($0.key.dropFirst(prefix.count)),$0.value) })
    }

    static func object(_ files:Files,_ key:String) throws -> Row {
        guard let data = files[key], let row = try JSONSerialization.jsonObject(with:data) as? Row else {
            throw Problem("Falta "+key)
        }
        return row
    }

    static func window(_ host:NSView) -> NSWindow {
        let panel = NSWindow(contentRect:NSRect(x:-3800,y:-3800,width:1160,height:755),
                             styleMask:.borderless,backing:.buffered,defer:false)
        panel.isReleasedWhenClosed = false
        panel.contentView = host
        panel.orderBack(nil)
        return panel
    }

    static func capture(_ panel:NSWindow,_ key:String,_ w:Int,_ h:Int) async throws {
        panel.setContentSize(NSSize(width:w,height:h))
        try await Task.sleep(nanoseconds:500_000_000)
        guard let host = panel.contentView else { throw Problem("Vista ausente · "+key) }
        host.layoutSubtreeIfNeeded()
        guard host.bounds.size == NSSize(width:w,height:h),
              let image = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:w,pixelsHigh:h,bitsPerSample:8,
                    samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)
        else { throw Problem("Tamaño incorrecto · "+key+" "+String(describing:host.bounds)) }
        image.size = host.bounds.size
        host.cacheDisplay(in:host.bounds,to:image)
        guard let data = image.representation(using:.png,properties:[:]) else { throw Problem("Captura · "+key) }
        try data.write(to:output.appendingPathComponent(key+".png"))
        print("JOURNEY_VIEW",key,w,h)
    }

    static func routes(_ engine:Engine) throws {
        let routes: [CreationTask:SectionID] = [
            .buildings:.editor, .production:.blocks, .people:.systems, .laws:.laws, .research:.research,
            .events:.events, .maps:.map, .land:.land, .campaign:.guide, .systems:.systems, .menu:.menu, .rules:.blocks,
        ]
        for task in CreationTask.allCases {
            let s = Studio(engine)
            s.launch(task)
            guard s.section == routes[task], s.creationChoice == task, !s.dirty else {
                throw Problem("Ruta inesperada o con cambios · "+task.rawValue)
            }
        }
        let statuses = CreationTask.statuses
        if FileManager.default.fileExists(atPath:EditorRuntime.code.appendingPathComponent("Authoring.plist").path) {
            guard statuses.count == routes.count, statuses.keys.allSatisfy({ CreationTask(rawValue:$0) != nil }) else {
                throw Problem("Mapa de evidencias sin tareas reconocibles")
            }
        }
        print("JOURNEY_ROUTES_OK",routes.count,"evidencia",statuses.count)
    }

    static func house(_ engine:Engine,_ art:GameInterface) async throws {
        let s = Studio(engine)
        let index = try ResourceIndex(folder:engine.folder)
        let model = "86688d49"
        let linked = index.rows.filter { $0.id == model && $0.buildingModelID == model }
        let owners = s.buildingsForModel(model)
        guard linked.count == 3, owners.count == 2, owners.contains(ObjectRole.house),
              linked.allSatisfy({ s.libraryBuildingKeys($0) == owners }),
              let template = index.rows.first(where:{ $0.entityMember == "f0f69cff" }),
              s.libraryBuildingKeys(template) == [ObjectRole.house] else {
            throw Problem("La miniatura, la geometría y la malla de Casa deben remitir a sus dos edificios.")
        }
        let placement = Studio(engine)
        try placement.useBuildingFromLibrary(ObjectRole.house,action:.inspect)
        guard placement.originalSheet != nil, !placement.dirty else { throw Problem("Inspección de Casa") }
        placement.originalSheet = nil
        try placement.useBuildingFromLibrary(ObjectRole.house,action:.place)
        guard placement.activeObject?.buildingID == ObjectRole.house, placement.section == .map,
              placement.extra.definitions.isEmpty else { throw Problem("Instancia de Casa") }
        let panel = window(NSHostingView(rootView:Workspace(s:s,art:art)))
        defer { panel.orderOut(nil) }
        func views(_ key:String) async throws {
            let before = s.extra
            try await capture(panel,key+"ES",1512,768)
            EditorLanguage.shared.english = true
            try await capture(panel,key+"EN",1030,625)
            EditorLanguage.shared.english = false
            guard s.extra == before else { throw Problem("Cambio de idioma alteró el proyecto · "+key) }
        }
        s.section = .workshop
        try await views("Project")
        let title = "Diseño ártico"
        guard try s.newMod(title,id:Studio.folderID(title),version:"1.0.0",dependencies:""),
              s.section == .create, s.active == "diseno_artico", s.projectLabel == title else {
            throw Problem("Se perdió el nombre público o el destino de creación.")
        }
        let pristine = s.extra
        s.creationChoice = .buildings
        try await Task.sleep(nanoseconds:1_500_000_000)
        try await views("Create")
        s.launch(.buildings)
        guard s.section == .editor, s.picked == ObjectRole.house else { throw Problem("Crear → Edificios no abrió Casa.") }
        try s.useBuildingFromLibrary(ObjectRole.house,action:.edit)
        guard s.picked == ObjectRole.house, s.currentType == nil, s.extra == pristine else { throw Problem("Abrir Casa escribió cambios") }
        try await views("House")
        try s.useBuildingFromLibrary(ObjectRole.house,action:.derive)
        guard var type = s.currentType, type.base == ObjectRole.house, type.id != type.base,
              type.costs["wood"] == 35 else { throw Problem("Falta la derivación de Casa") }
        type.title = "Vivienda del puerto"
        type.costs["wood"] = 50
        s.extra.types = [type]
        try await views("NewHouse")
        s.section = .review
        try await views("Review")
        try s.useBuildingFromLibrary(ObjectRole.house,action:.derive)
        s.extra.types?[1].title="Casas del canal"
        try s.useBuildingFromLibrary(ObjectRole.house,action:.derive)
        s.extra.types?[2].title="Refugio de los mineros"
        s.openType(type)
        try await views("Delete")
        s.section = .review
        try await views("Selection")
        guard s.eraseType(type.id),s.extra.definitions.count==2 else {throw Problem("Retirar en la revisión")}
        s.undo()
        guard s.extra.definitions.first==type else {throw Problem("Deshacer en la revisión")}
        for added in s.extra.definitions.dropFirst() {s.eraseType(added.id)}
        let files = try export(s,"house")
        guard let data = files["Buildings/Types.json"],
              try JSONDecoder().decode([BuildingType].self,from:data) == [type],
              type.menuEnabled != false, s.total == 0, files.count == 2,
              try object(files,"mod.json")["typesProfile"] == nil,
              try object(files,"mod.json")["name"] as? String == title else {
            throw Problem("La casa derivada perdió su coste, alteró el original o activó dev1.")
        }
    }

    static func apply(_ rule:RuleDraft,_ s:Studio) async throws -> String {
        let session = BlockSession(s)
        guard session.catalog != nil else { throw Problem(session.message) }
        let composer = NSHostingView(rootView:RuleComposer(s:session,startInProduction:rule.recipe != nil))
        let panel = window(composer)
        defer { panel.orderOut(nil) }
        let key = rule.recipe == nil ? "Output":"Recipe"
        let size = composer.fittingSize
        try await capture(panel,key+"ES",Int(size.width),Int(size.height))
        EditorLanguage.shared.english = true
        try await capture(panel,key+"EN",Int(size.width),Int(size.height))
        EditorLanguage.shared.english = false
        try session.addRule(rule)
        let limit = Date().addingTimeInterval(25)
        while !session.ready && !session.failed && Date() < limit {
            try await Task.sleep(nanoseconds:40_000_000)
        }
        guard session.ready, session.stored?.pending == true, let lab = session.output?.lab, !lab.isEmpty else {
            throw Problem("Falta la regla validada · "+session.message)
        }
        let before = session.graph
        var invalid = RuleDraft.output
        invalid.amount = "0"
        let conflicts = rule.recipe == nil ? [invalid,RuleDraft.factory] : [invalid,rule]
        for conflict in conflicts {
            var rejected = false
            do { try session.addRule(conflict) } catch { rejected = true }
            guard rejected, session.graph == before else { throw Problem("Inserción parcial de una regla inválida") }
        }
        try session.apply()
        guard session.stored?.pending == false else { throw Problem("Borrador pendiente después de aplicar") }
        return lab
    }

    static func production(_ engine:Engine) async throws {
        // The native recipe is global. Per-type logic uses a separate profile.
        let city = Studio(engine)
        city.launch(.production)
        guard city.section == .blocks, city.ruleRequest == true, city.blockScope.building == nil else { throw Problem("Crear → Producción perdió el destino.") }
        let recipe = RuleDraft.factory
        let lab = try await apply(recipe,city)
        var trial = try BlockTrial().run(lab,.start).run(lab,.advance)
        guard trial.minutes == 60, trial.log.first?.contains(recipe.message) == true else {
            throw Problem("Falta el aviso de escasez · "+trial.log.joined())
        }
        trial.materials["rawFood"] = 100
        trial = try trial.run(lab,.update).run(lab,.advance)
        guard trial.minutes == 120, trial.log.first?.contains("Sin avisos") == true else {
            throw Problem("El aviso no respetó el umbral.")
        }
        let food = try export(city,"recipe")
        let id = "925cc17cc4c067ae0248aaef7ff14ed5"
        guard let data = food["Gameplay/Gameplay.json"], try engine.load(data) == city.project,
              city.mod.changes[id+".consumption.raw_food"]?.after == 3,
              city.mod.changes[id+".production.food_rations"]?.after == 7,
              food["Behaviors/main.json"] != nil, try object(food,"mod.json")["typesProfile"] == nil else {
            throw Problem("Receta, consumo o perfil global incorrecto.")
        }

    }

    static func factory(_ engine:Engine) async throws {
        let s = Studio(engine)
        try s.useBuildingFromLibrary("20e819887723898b4b46612b11d272f6",action:.derive)
        guard var type = s.currentType else { throw Problem("Fábrica independiente") }
        type.title = "Fábrica de tablones"
        type.description = "Añade dos unidades de madera cada hora mientras la reserva sea inferior a cien."
        s.extra.types = [type]
        s.openTypeBlocks(type)
        let local = try await apply(.output,s)
        var batch = try BlockTrial().run(local,.start).run(local,.advance)
        guard batch.materials["wood"] == 52 else { throw Problem("Producción por tipo · "+batch.log.joined()) }
        batch.materials["wood"] = 100
        batch = try batch.run(local,.update).run(local,.advance)
        guard batch.materials["wood"] == 100, s.developmentNotice != nil else {
            throw Problem("La fábrica no respetó su umbral o su perfil.")
        }
        let files = try export(s,"factory_dev1")
        let manifest = try object(files,"mod.json")
        let behavior = try object(files,"Behaviors/main.json")
        guard manifest["typesProfile"] as? String == "Frost162/1.0.0+MacTypes/dev1",
              let docs = behavior["documents"] as? [String:Row], docs.count == 1,
              docs[type.id]?["template"] as? String == type.id, files["Gameplay/Gameplay.json"] == nil else {
            throw Problem("La lógica de fábrica perdió su destino o la marca dev1.")
        }
    }

    static func law(_ engine:Engine,_ art:GameInterface) async throws {
        let s = Studio(engine)
        guard let law=AuthoringOriginal.all.first(where:{$0.key == soup}),
              AuthoringOriginal.matches(law.es).contains(where:{$0.id == law.id}) else {throw Problem("Búsqueda de Sopa")}
        s.openOriginal(law)
        guard s.section == .laws else { throw Problem("No se abrió el libro de leyes") }
        let host = NSHostingView(rootView:TreePane(s:s).environment(\.gameArt,art))
        let panel = window(host)
        defer { panel.orderOut(nil) }
        func web(_ v:NSView) -> WKWebView? {
            if let browser = v as? WKWebView { return browser }
            for child in v.subviews { if let page = web(child) { return page } }
            return nil
        }
        // Use the same commands as the duplicate button and law inspector.
        var page:WKWebView?
        for _ in 0..<100 {
            try await Task.sleep(nanoseconds:150_000_000)
            if let candidate = web(host),
               (try? await candidate.evaluateJavaScript("typeof mode==='string' && mode==='law'")) as? Bool == true {
                page = candidate
                break
            }
        }
        guard let page else { throw Problem("El libro de leyes no cargó · "+s.report) }
        let script = """
        (() => {
            const donor = '\(soup)';
            if (selected !== donor) throw Error("Selección de la ley desde Crear");
            create(donor);
            if (selected === donor || !changes.has(selected)) throw Error('Copia de ley');
            edit(selected,{display:{$text:'Raciones de emergencia'},frustration:0.03});
            return selected;
        })()
        """
        guard let newID = try await page.evaluateJavaScript(script) as? String else { throw Problem("Nueva ley") }
        for _ in 0..<50 {
            if s.extra.trees?.contains("Raciones de emergencia") == true { break }
            try await Task.sleep(nanoseconds:40_000_000)
        }
        let files = try export(s,"law")
        let result = try object(files,"Laws/"+s.active+".frosttree.json")
        guard let rows = result["changes"] as? [Row], rows.count == 1, let row = rows.first,
              row["copy"] as? String == soup, row["id"] as? String == newID, newID != soup,
              let fields = row["set"] as? Row, fields["frustration"] as? Double == 0.03,
              (fields["display"] as? Row)?["$text"] as? String == "Raciones de emergencia" else {
            throw Problem("La nueva ley perdió su identidad, su nombre o el efecto de descontento.")
        }
    }

    static func event(_ engine:Engine) throws {
        let s = Studio(engine)
        s.launch(.campaign)
        s.beginCampaign(false,scene:"13c36b98",owner:"ayuda",title:"La petición del puerto")
        guard s.extra.campaign != nil else { throw Problem(s.report) }
        let chain = CampaignEpisode.shelter()
        guard chain.count == 3 else { throw Problem("Falta el ejemplo de decisiones") }
        let first = chain[0]
        guard try CampaignEpisode.path(chain,answers:[first.id:1]) == [first,chain[1]],
              try CampaignEpisode.path(chain,answers:[first.id:2]) == [first,chain[2]] else {
            throw Problem("Ramas de respuesta cruzadas")
        }
        s.extra.campaign?.chapters = chain
        let files = try export(s,"event")
        let plan = try object(files,"Campaigns/ayuda.frostcampaign.json")
        guard let trees = plan["trees"] as? [Row], trees.count == 6,
              let question = trees.first?["set"] as? Row, let choices = question["choices"] as? [Row],
              choices.count == 2, let effects = choices[0]["effects"] as? [Row],
              (effects.first?["addition"] as? Row)?["value"] as? Int == first.delta,
              let flag = effects.last?["variable"] as? String else { throw Problem("Dilema sin respuestas o sin consecuencia") }
        for answer in 1...2 {
            guard let branch = trees[answer*2+1]["set"] as? Row, let conditions = branch["conditions"] as? [Row],
                  (conditions.last?["left"] as? Row)?["variable"] as? String == flag,
                  (conditions.last?["right"] as? Row)?["value"] as? Int == answer else {
                throw Problem("La condición de la rama no se conservó en la campaña.")
            }
        }
    }

    static func campaign(_ engine:Engine) throws {
        let s = Studio(engine)
        s.launch(.campaign)
        s.beginCampaign(false,scene:"13c36b98",owner:"puerto",title:"Puerto del norte")
        guard s.extra.campaign != nil else { throw Problem(s.report) }
        s.extra.campaign?.weather = "814a3248"
        s.extra.campaign?.population = "06a7bdeb"
        s.extra.campaign?.laws.insert(soup)
        let files = try export(s,"scenario")
        let plan = try object(files,"Campaigns/puerto.frostcampaign.json")
        guard files.count == 2, let scenario = plan["scenario"] as? Row, let fields = scenario["fields"] as? Row,
              scenario["displayName"] as? String == "Puerto del norte", scenario["baseScenario"] as? String == "DEFAULT",
              let weather = CampaignDraft.bases["814a3248"], let people = CampaignDraft.bases["06a7bdeb"],
              fields["weather"] as? [String] == [weather.0], fields["populations"] as? [String] == [people.1],
              (scenario["laws"] as? Row)?["starting"] as? [String] == [soup] else {
            throw Problem("El escenario independiente perdió el clima, la población o la ley de inicio.")
        }
    }
}
