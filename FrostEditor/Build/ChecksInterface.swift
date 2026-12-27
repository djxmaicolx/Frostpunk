import SwiftUI
import WebKit

@main @MainActor struct ChecksInterface {
    static func checkStartupProgress() {
        var stream = Startup.Output()
        var messages = [String]()
        let text = "Comprobando la caché…\nPreparando Frostland…\n"
        for byte in text.utf8 { stream.append(Data([byte])) { messages.append($0) } }
        precondition(messages == ["Comprobando la caché…", "Preparando Tierrahelada…"])
        stream.append(Data("omitido\nEsperando a otra instancia…\nLeyendo mapas\n".utf8)) { messages.append($0) }
        precondition(messages.suffix(2) == ["Esperando a otra instancia…", "Leyendo mapas"])
        stream.append(Data(repeating: 65,count:40000)) { _ in preconditionFailure() }
        stream.append(Data("\nMetal listo\n".utf8)) { messages.append($0) }
        precondition(stream.log.count == 32768 && messages.last == "Metal listo")
        print("OK · Progreso por líneas, UTF-8 fragmentado y registro acotado")
    }

    static func main() throws {
        checkStartupProgress()
        let app = NSApplication.shared
        app.appearance = NSAppearance(named:.darkAqua)
        let dir = EditorRuntime.cache
        let out = URL(fileURLWithPath:CommandLine.arguments[1])
        let start = Date()
        let art = GameInterface(folder:dir)
        print(art.status, Date().timeIntervalSince(start))
        guard art.missing.isEmpty else { throw Problem(art.status) }
        let studio = Studio(try Engine(dir))
        for section in SectionID.allCases { precondition(art.images[section.icon] != nil) }
        precondition(SectionID.land.rawValue == "Tierrahelada")
        let summit = art.images[SectionID.land.icon]
        precondition(summit?.width == 64 && summit?.height == 64)
        precondition(GameInterface.covers.count == 10)
        for city in studio.engine.maps {
            precondition(art.landscape(city.id) != nil)
            if city.preset != nil { precondition(art.images[city.id] != nil) }
        }
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let trees = temp.appendingPathComponent("Trees")
        try FileManager.default.createDirectory(at:trees,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:temp) }
        let profile = trees.appendingPathComponent("Profile.js")
        try Data("const UI={;".utf8).write(to:profile)
        let empty = GameInterface(folder:temp)
        precondition(!empty.missing.isEmpty && empty.landscape("13c36b98") == nil)
        // Una portada disponible sigue siendo utilizable sin el atlas de iconos.
        try Data(contentsOf:dir.appendingPathComponent("Trees/Profile.js")).write(to:profile)
        let cover = "cover-34853e3d.png"
        try FileManager.default.copyItem(at:dir.appendingPathComponent("Trees/"+cover),
                                        to:trees.appendingPathComponent(cover))
        let partial = GameInterface(folder:temp)
        precondition(partial.images.count == 1 && partial.landscape("13c36b98") != nil)
        precondition(partial.missing.contains("Icons"))
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:1160,height:755),styleMask:.borderless,backing:.buffered,defer:false)
        window.setFrameOrigin(NSPoint(x:-3000,y:-3000))
        window.isReleasedWhenClosed=false
        let host = NSHostingView(rootView:Workspace(s:studio,art:art))
        window.contentView=host
        window.orderBack(nil)
        func snapshot(_ name:String,_ width:Int=1160,_ height:Int=755) throws {
            window.setContentSize(NSSize(width:width,height:height))
            RunLoop.main.run(until:Date().addingTimeInterval(0.35))
            let host = window.contentView!
            host.layoutSubtreeIfNeeded()
            guard Int(host.bounds.width)==width,Int(host.bounds.height)==height,
                  let bitmap=host.bitmapImageRepForCachingDisplay(in:host.bounds) else {
                throw Problem("Tamaño inesperado en \(name) · \(host.bounds)")
            }
            host.cacheDisplay(in:host.bounds,to:bitmap)
            guard let png=bitmap.representation(using:.png,properties:[:]) else { throw Problem("Captura") }
            try png.write(to:out.appendingPathComponent(name+".png"))
        }
        try snapshot("Proyecto")
        try snapshot("Minimo",1030,625)
        let city=studio.engine.maps.first{$0.id=="0d8ed6c5"}!
        studio.maps=History(MapFile(scene:city.id,sha:city.sha))
        try snapshot("Otono",1440,850)
        studio.section = .editor
        try snapshot("Catalogo")
        studio.selectItem(ObjectRole.house)
        try snapshot("Casa",1330,1070)
        studio.createBuilding()
        let newID=studio.currentType!.id
        try snapshot("Vacio")
        precondition(studio.currentType?.base=="" && studio.picked.isEmpty && studio.currentType?.costs.isEmpty==true)
        studio.category="Salud"
        try snapshot("Filtro")
        precondition(studio.currentType?.id==newID && studio.picked.isEmpty)
        studio.changeBase(ObjectRole.house)
        precondition(studio.currentType?.id==newID && studio.currentType?.title=="")
        studio.extra.types?[0].title="Casa de prueba"
        try snapshot("Adicional")
        func viewport(_ v:NSView)->ModelViewport? {
            if let w=v as? ModelViewport {return w}
            return v.subviews.compactMap{viewport($0)}.first
        }
        func exerciseZoom(_ name:String) throws {
            let deadline=Date().addingTimeInterval(10)
            while viewport(host)==nil && Date()<deadline {RunLoop.main.run(until:Date().addingTimeInterval(0.1))}
            guard let v=viewport(host),let camera=v.pointOfView?.camera, v.allowsCameraControl else {
                throw Problem("Falta visor "+name)
            }
            func wheel(_ y:Int32) {
                let event=CGEvent(scrollWheelEvent2Source:nil,units:.line,wheelCount:1,wheel1:y,wheel2:0,wheel3:0)!
                v.scrollWheel(with:NSEvent(cgEvent:event)!)
            }
            let start=camera.fieldOfView
            wheel(2)
            let near=camera.fieldOfView
            guard near != start else { throw Problem("La rueda no cambió el encuadre") }
            let img=v.snapshot()
            if let bitmap=NSBitmapImageRep(data:img.tiffRepresentation!),let bytes=bitmap.representation(using:.png,properties:[:]) {
                try bytes.write(to:out.appendingPathComponent(name+".png"))
            }
            wheel(-2)
            precondition(abs(camera.fieldOfView-start)<0.001)
            print("OK · Zoom",name,start,near,camera.fieldOfView)
        }
        try exerciseZoom("VisorCasa")
        studio.changeBase(tentID)
        try snapshot("Carpa")
        try exerciseZoom("VisorCarpa")
        studio.changeBase(studio.engine.buildings.first{$0.value.template=="MedicalPost"}!.key,scenario:"El último otoño")
        try snapshot("Medico",1030,625)
        precondition(studio.currentType?.scenario=="El último otoño")
        if let source=ProcessInfo.processInfo.environment["FROSTEDITOR_TEST_OBJ"] {
            studio.importFile(URL(fileURLWithPath:source),forType:studio.currentType!.id)
            let limit=Date().addingTimeInterval(45)
            while studio.busy && Date()<limit { RunLoop.main.run(until:Date().addingTimeInterval(0.1)) }
            guard !studio.currentType!.asset.isEmpty else {throw Problem(studio.report)}
            try snapshot("Importado",1160,890)
            try exerciseZoom("VisorImportado")
        }
        studio.changeBase(ObjectRole.house)
        studio.selectItem("238787e45f7b239f3c406cebb73f45b4")
        try snapshot("Recetas")
        precondition(studio.currentType==nil && studio.items[studio.picked]?.name=="Comedor" && studio.focusedRecipe == "238787e45f7b239f3c406cebb73f45b4")
        studio.selectItem(BuildingType.hub)
        studio.createType()
        try snapshot("Portatil")
        studio.extra.types=nil
        studio.selectItem(ObjectRole.house)
        studio.section = .library
        try snapshot("Biblioteca")
        studio.section = .workshop
        try snapshot("Lateral")
        window.contentView = NSHostingView(rootView:MapScreen(s:studio,preferred:.plan)
            .background(GameSurface(texture:"ice",strength:0.34)).environment(\.gameArt,art).preferredColorScheme(.dark))
        try snapshot("Mapa",1160,683)
        studio.painting=true
        studio.extra.exportTerrain=true
        try snapshot("Terreno",1160,720)
        studio.painting=false
        studio.extra=Extras()
        studio.binaries=[:]
        window.contentView = host
        studio.section = .land
        try snapshot("Tierrahelada")
        let timeout=Date().addingTimeInterval(6)
        while studio.landSelection.isEmpty && Date()<timeout {RunLoop.main.run(until:Date().addingTimeInterval(0.05))}
        guard let point=OriginalRecord.index[studio.landSelection],point.kind=="Tierrahelada · Sorteo" else{throw Problem("Selección de Tierrahelada")}
        print("OK · Punto de Tierrahelada",point.variant,studio.landSelection)
        window.contentView=NSHostingView(rootView:OriginalGraph(root:studio.landSelection).padding().frame(width:900,height:490).background(ink).preferredColorScheme(.dark))
        try snapshot("Sorteo",900,490)
        window.contentView=host
        studio.selectItem(ObjectRole.house)
        studio.createBuilding()
        studio.changeBase(studio.engine.buildings.first{$0.value.template=="MedicalPost"}!.key)
        let behaviorTarget=studio.currentType!.id
        if let source=ProcessInfo.processInfo.environment["FROSTEDITOR_TEST_OBJ"],
           let albedo=ProcessInfo.processInfo.environment["FROSTEDITOR_TEST_PNG"] {
            try studio.configure("Editar mod","consulta_norte","1.0.0","")
            studio.extra.types?[0].title="Consulta del norte"
            studio.extra.types?[0].description="Atiende a cinco pacientes y lleva un contador por unidad."
            studio.extra.types?[0].costs["wood"]=17
            for file in [source,albedo] {
                studio.importFile(URL(fileURLWithPath:file),forType:behaviorTarget,
                                  albedoOf:file==source ? nil : studio.currentType!.asset)
                let deadline=Date().addingTimeInterval(60)
                while studio.busy && Date()<deadline {RunLoop.main.run(until:Date().addingTimeInterval(0.05))}
                guard !studio.busy, studio.report.hasPrefix("Importado") else {throw Problem(studio.report)}
            }
            precondition(studio.currentType?.id==behaviorTarget && studio.extra.assets.count==2)
        }
        try snapshot("Consulta")
        studio.beginLogic()
        try snapshot("Comportamientos",1030,625)
        func web(_ v:NSView)->WKWebView? {
            if let w=v as? WKWebView { return w }
            return v.subviews.compactMap { web($0) }.first
        }
        guard var view=web(host) else { throw Problem("Falta WebKit") }
        func test(_ code:String,_ delay:Double = 0.1) throws {
            var ok:Bool?, failure:Error?
            view.evaluateJavaScript(code) { result,error in
                ok=result as? Bool ?? false
                failure=error
            }
            let until=Date().addingTimeInterval(6)
            while ok==nil && Date()<until { RunLoop.main.run(until:Date().addingTimeInterval(0.03)) }
            if let failure { throw failure }
            guard ok==true else {throw Problem("Error de interfaz · "+code)}
            RunLoop.main.run(until:Date().addingTimeInterval(delay))
        }
        try test("document.querySelector('.welcome button').click(); document.querySelectorAll('.node').length===4")
        precondition(studio.activeLogic != nil)
        try test("doc.template==='\(behaviorTarget)'")
        try test("document.querySelectorAll('.port')[0].click();document.querySelectorAll('.node')[3].click();doc.nodes[0].next==='clear'")
        studio.undo()
        RunLoop.main.run(until:Date().addingTimeInterval(0.2))
        try test("doc.nodes[0].next==='step'")
        try test("tab='Lua';render();const area=document.querySelector('textarea');area.value='e.total = (e.total or 0) + 1';area.oninput();doc.script===area.value")
        try test("tab='Simular';render(); advance(5);true",1.3)
        try test("result.results[0].panels[0].lines[0].endsWith('1') && result.results[0].state.mods.preview.entities['1'].e.total===2")
        try test("document.querySelector('article button').click();true",1.3)
        try test("result.results[0].panels[0].lines[0].endsWith('0') && result.results[0].panels[1].lines[0].endsWith('1')")
        try test("tab='Panel';render();document.querySelectorAll('input').length===4")
        let path=temp.appendingPathComponent("panel.frostmod")
        _=try studio.work.save(path,studio.engine,previous:nil)
        let reopened=Studio(studio.engine)
        try reopened.loadWorkspace(path)
        precondition(reopened.currentType?.id==behaviorTarget && reopened.extra.typeLogic==studio.extra.typeLogic)
        reopened.workURL=out.appendingPathComponent(reopened.active+".frostmod")
        reopened.stamp=nil
        if FileManager.default.fileExists(atPath:reopened.workURL!.path) {
            reopened.workURL=ProjectLibrary.destination(in:out,id:reopened.active)
        }
        reopened.saveWorkspace()
        guard reopened.report.hasPrefix("Proyecto guardado") else {throw Problem(reopened.report)}
        let saved=Studio(studio.engine)
        try saved.loadWorkspace(reopened.workURL!)
        precondition(saved.currentType==studio.currentType && saved.extra.typeLogic==studio.extra.typeLogic)
        saved.cook(.check)
        let checked=Date().addingTimeInterval(60)
        while saved.busy && Date()<checked { RunLoop.main.run(until:Date().addingTimeInterval(0.05)) }
        guard !saved.busy && saved.report.contains("Verificado con FrostFramework") else {throw Problem(saved.report)}
        print(saved.report)
        let inputs=try saved.work.cookFiles(studio.engine)
        print(try runCook(dir,inputs,.zip,out.appendingPathComponent("panel.zip")))
        reopened.extra.types=nil
        do {
            _=try reopened.work.cookFiles(studio.engine)
            throw Problem("Se aceptó un destino retirado")
        } catch { if !error.localizedDescription.contains("huérfano") { throw error } }
        try test("tab='Variables';render();document.querySelectorAll('article').length===5")
        try test("tab='Componente';render();targets.length>60")
        try test("!document.getElementById('registerBuilding').checked")
        try test("tab='Grafo';render();true")
        try test("Object.keys(nodeTypes).includes('after')&&Object.keys(nodeTypes).includes('publish')&&Object.keys(nodeTypes).includes('transition')")
        try test("tab='Inspector';receiveBehavior(JSON.stringify(result.results[0]),true);live.output.state.mods.preview.entities['2'].e.value===1")
        try test("tab='Grafo';render();true")
        var imageDone=false
        view.takeSnapshot(with:nil) { image,error in
            if let tiff=image?.tiffRepresentation,let png=NSBitmapImageRep(data:tiff)?.representation(using:.png,properties:[:]) {
                try? png.write(to:out.appendingPathComponent("Grafo.png"))
            }
            imageDone=true
        }
        let limit=Date().addingTimeInterval(6)
        while !imageDone && Date()<limit {RunLoop.main.run(until:Date().addingTimeInterval(0.05))}
        try test("tab='Componente';render();$('registerBuilding').click();doc.sheet==='Operación'")
        let firstLogic=studio.activeLogic
        studio.editingLogic=false
        studio.createBuilding()
        studio.changeBase("98c676299c50c1841a4568ff11d61bde")
        let second=studio.currentType!.id
        studio.extra.types?[1].title="Hospital del sur"
        studio.extra.types?[1].description="Atención quirúrgica"
        try snapshot("Segundo")
        studio.beginLogic()
        try snapshot("Destino")
        guard let next=web(host) else {throw Problem("Falta segundo editor")}
        view=next
        try test("!doc && preferred==='\(second)'")
        try test("document.querySelector('.welcome button').click(); doc.template==='\(second)'")
        try test("doc.nodes[1].value='7';doc.component='Cirugia';doc.sheet='Cirugía';commit();tab='Simular';render();advance(5);true",1.3)
        try test("result.results[0].panels[0].lines[0].endsWith('7')")
        precondition(studio.extra.typeLogic?[behaviorTarget]==firstLogic && studio.extra.typeLogic?.count==2)
        studio.editingLogic=false
        studio.openType(studio.extra.definitions[0])
        try snapshot("Volver")
        studio.beginLogic()
        try snapshot("DestinoInicial")
        guard let first=web(host) else {throw Problem("Falta primer editor")}
        view=first
        try test("doc.template==='\(behaviorTarget)' && doc.nodes[1].value==='1' && doc.sheet==='Operación'")
        studio.editingLogic=false
        let medical=studio.currentType!
        let original=medical.base
        let before=try studio.work.contents(studio.engine)
        let baseGraph=OriginalRecord.identity(original,"")
        let autumnGraph=OriginalRecord.identity(original,"El último otoño")
        guard let a=OriginalRecord.index[baseGraph],let b=OriginalRecord.index[autumnGraph],
              a.edges != b.edges,b.edges.contains(where:{$0[0]=="Sustitución"}) else {throw Problem("Grafo de escenario")}
        for (id,name) in [(baseGraph,"Original"),(autumnGraph,"OriginalOtono")] {
            window.contentView=NSHostingView(rootView:OriginalGraph(root:id).padding().frame(width:900,height:490).background(ink).preferredColorScheme(.dark))
            try snapshot(name,900,490)
        }
        let after=try studio.work.contents(studio.engine)
        precondition(before==after)
        window.contentView=host
        studio.selectItem(original)
        try snapshot("OriginalMedico",1380,1100)
        let card=studio.player(original,nil,nil,nil)!
        precondition(card.limit==5 && card.route?.controls[card.tab]?.contains("BUTTON_PLUS")==true)
        card.session.assign(2,limit:5)
        card.session.page=1
        try snapshot("PlantillaPersonal",1380,960)
        card.session.page=2
        try snapshot("PlantillaPacientes",1380,960)
        precondition(card.tab=="PATIENTS_DETAILS")
        let map=Studio(studio.engine)
        window.contentView=NSHostingView(rootView:MapScreen(s:map,preferred:.plan).environment(\.gameArt,art).background(ink).preferredColorScheme(.dark))
        try map.placeBuilding(original,model:card.source.models.first!.key)
        let unitA=map.activeObject!
        let unitView=map.player(original,nil,nil,unitA)!
        unitView.session.assign(2,limit:5)
        try snapshot("MapaOriginalA",1330,930)
        try map.placeBuilding(original,model:card.source.models.first!.key)
        let unitB=map.activeObject!
        let otherView=map.player(original,nil,nil,unitB)!
        precondition(unitA.id != unitB.id && otherView.session.staff==0)
        otherView.session.street=false
        try snapshot("MapaOriginalB",1330,930)
        map.selected=unitA.id
        precondition(map.activeObject==unitA && map.panelSession(unitA.id).staff==2)
        unitView.session.page=1
        try snapshot("MapaPersonalA",1330,930)
        window.contentView=host
        studio.openType(medical)
        try studio.placeBuilding(original,model:medical.asset,type:medical)
        let firstUnit=studio.activeObject!
        let firstSession=studio.panelSession(firstUnit.id)
        firstSession.page=3
        try snapshot("MapaPropio",1340,925)
        func waitPanel(_ session:PanelSession,_ value:String) throws {
            let deadline=Date().addingTimeInterval(12)
            while session.busy && Date()<deadline {RunLoop.main.run(until:Date().addingTimeInterval(0.05))}
            guard session.failure.isEmpty,session.lines.first?.hasSuffix(value)==true else {throw Problem("Panel "+session.failure+" · "+session.lines.description)}
        }
        try waitPanel(firstSession,"0")
        firstSession.simulate(firstLogic!,id:firstUnit.id,scene:studio.city.id,minutes:5)
        try waitPanel(firstSession,"1")
        try snapshot("MapaPropioA",1340,925)
        try studio.placeBuilding(original,model:medical.asset,type:medical)
        let nextUnit=studio.activeObject!
        let nextSession=studio.panelSession(nextUnit.id)
        nextSession.page=3
        try snapshot("MapaPropioB",1340,925)
        try waitPanel(nextSession,"0")
        studio.selected=firstUnit.id
        try snapshot("MapaRegresoA",1340,925)
        precondition(firstSession.lines.first?.hasSuffix("1")==true)
        firstSession.simulate(firstLogic!,id:firstUnit.id,scene:studio.city.id,event:"reset")
        try waitPanel(firstSession,"0")
        precondition(nextSession.history.count==1 && firstSession.history.count==3)
        print("OK · Mapa A/B/A",unitA.id,unitB.id,firstUnit.id,nextUnit.id,"· personal 2/0/2 · contador 1/0/1 → 0")
        studio.openType(medical)
        try snapshot("Retorno",1360,940)
        let pair=out.appendingPathComponent("doble.frostmod")
        _=try studio.work.save(pair,studio.engine,previous:nil)
        let opened=Studio(studio.engine)
        try opened.loadWorkspace(pair)
        precondition(opened.extra.typeLogic==studio.extra.typeLogic && opened.currentType?.id==behaviorTarget)
        let both=try opened.work.cookFiles(studio.engine)
        print(try runCook(dir,both,.check,nil))
        print(try runCook(dir,both,.zip,out.appendingPathComponent("doble.zip")))
        studio.beginLogic()
        try snapshot("Relectura")
        guard let lastWeb=web(host) else {throw Problem("Falta WebKit")}
        view=lastWeb
        try test("loadBehavior(JSON.stringify({...initial(),template:'b'}),{a:'A',b:'B'}, {},'13c36b98','Campaña','',[],'a');doc===null && preferred==='a'")
        try test("loadBehavior(JSON.stringify({...initial(),template:'abcd'}),{abc:'Casa'}, {},'13c36b98','Campaña','',[],'abc');tab==='Componente' && document.body.textContent.includes('Destino huérfano')")
        try test("[...document.querySelectorAll('button')].find(b=>b.textContent==='Usar selección').click();doc.template==='abc'")
        try test("loadBehavior(JSON.stringify(doc),{}, {},'13c36b98','Campaña','');const remove=[...document.querySelectorAll('button')].find(b=>b.textContent==='Retirar comportamiento');remove.click();remove.click();doc===null")
        precondition(studio.extra.behaviors == nil)
        print("OK · WebKit, grafo, enlaces, deshacer, Lua, dos instancias y botón de panel")
        if CommandLine.arguments.count > 2 {
            let mods=URL(fileURLWithPath:CommandLine.arguments[2])
            for name in ["acumulador_de_vapor","red_electrica"] {
                let w=try ModWorkspace.open(mods.appendingPathComponent(name+".frostmod"),studio.engine).0
                let raw=w.extras.behaviors!
                let json=String(decoding:try JSONEncoder().encode(raw),as:UTF8.self)
                try test("loadBehavior(\(json),{},{},'13c36b98','Campaña','');tab='Simular';render();advance(0);true",0.7)
                if name=="acumulador_de_vapor" {
                    try test("result.results[0].panels.length===2")
                    try test("document.querySelector('article button').click();true",0.7)
                    try test("advance(5);true",0.7)
                    try test("result.results[0].state.mods.preview.entities['1'].e.pressure===10 && result.results[0].state.mods.preview.entities['2'].e.pressure===0")
                    try test("document.querySelectorAll('article button')[1].click();true",0.7)
                    try test("result.results[0].state.mods.preview.resources.steam===10")
                    let candidates=BuildingProfile.candidates(w.extras.instances)
                    precondition(candidates.count == 2)
                    let keys=String(decoding:try JSONEncoder().encode(candidates.sorted()),as:UTF8.self)
                    try test("loadBehavior(\(json),{},{},'13c36b98','Campaña','',\(keys));tab='Componente';render();$('registerBuilding').click();!!doc.building && !!buildingError()")
                    try test("$('buildingDescription').value='Ensayo de presión';$('buildingDescription').oninput();!buildingError()")
                    try test("doc.panel.lines=['Presión {pressure}'];doc.panel.buttons=[{label:'Abrir',event:'open'}];$('useBuildingSheet').click();$('buildingSheet').value='General';$('buildingSheet').oninput();!!buildingError()")
                    try test("$('buildingSheet').value='Vapor';$('buildingSheet').oninput();!buildingError() && doc.building.sheet==='Vapor'")
                    try test("doc.panel.lines=Array(5).fill('Línea');!!buildingError()")
                    try test("doc.panel.lines=['Presión {pressure}'];$('useBuildingSheet').click();!('sheet' in doc.building) && !buildingError()")
                    guard let request=studio.extra.behaviors else { throw Problem("Falta el documento de construcción") }
                    try BuildingProfile.validate(request,scene:w.map.scene,objects:w.extras.instances)
                    for (scene,objects) in [(w.map.scene,[]),("0d8ed6c5",w.extras.instances)] {
                        do {
                            try BuildingProfile.validate(request,scene:scene,objects:objects)
                            preconditionFailure("Se aceptó una escena ajena")
                        } catch is Problem {}
                    }
                    try test("$('buildingTitle').value='@ajeno';$('buildingTitle').oninput();!!buildingError()")
                    do {
                        try BuildingProfile.validate(studio.extra.behaviors!,scene:w.map.scene,objects:w.extras.instances)
                        preconditionFailure("Se aceptó un título de referencia")
                    } catch is Problem {}
                    try test("$('buildingTitle').value='Á'.repeat(64);$('buildingTitle').oninput();$('buildingDescription').value='a'.repeat(160);$('buildingDescription').oninput();!buildingError()")
                    try test("doc.template=doc.templates[0];!!buildingError()")
                    try test("$('registerBuilding').click();!('building' in doc)")
                    print("OK · Perfil de construcción, destinos, límites y desactivación")
                } else {
                    try test("advance(15);true",0.7)
                    try test("result.results[0].state.mods.preview.resources.power===2")
                }
                print("OK · Proyecto reabierto y simulado en WebKit",name)
            }
        }
        studio.extra=Extras()
        studio.section = .workshop
        host.rootView=Workspace(s:studio,art:empty)
        try snapshot("Parcial",1030,625)
        window.close()
        print("OK · Interfaz, \(SectionID.allCases.count) secciones, 14 escenas y reserva sin perfil")
    }
}
