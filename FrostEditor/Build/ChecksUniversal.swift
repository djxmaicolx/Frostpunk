import SwiftUI
import SceneKit

@main @MainActor struct ChecksUniversal {
    static func main() {
        do {try run()} catch {
            print("FAILED · "+error.localizedDescription)
            exit(1)
        }
    }
    static func run() throws {
        NSApplication.shared.appearance=NSAppearance(named:.darkAqua)
        let engine=try Engine(EditorRuntime.cache)
        let dir=URL(fileURLWithPath:CommandLine.arguments[1]).standardizedFileURL.resolvingSymlinksInPath()
        func require(_ value:Bool,_ what:String) throws {if !value {throw Problem(what)}}
        let codes=(1...57).map{String(format:"T%02d",$0)}
        try require(UniversalCatalog.all.map(\.id)==codes && UniversalCatalog.filtered(0,"").map(\.id)==UniversalCatalog.priority,"Orden")
        for code in codes {
            let paths=[UniversalLand.supports(code),UniversalStory.supports(code),UniversalBuilding.supports(code),UniversalTools.codes.contains(code),UniversalLab.supports(code)]
            try require(paths.filter{$0}.count==1 && UniversalCatalog.filtered(0,code).first?.id==code,code)
        }
        try require(!UniversalCatalog.priority.contains(where:UniversalLab.supports),"Prioridad")
        print("57 destinos únicos · 10 prioritarios")
        let buildings=Studio(engine)
        try UniversalBuilding.check(buildings)
        let types=dir.appendingPathComponent("Edificios.frostmod")
        _=try buildings.work.save(types,engine,previous:nil)
        let restored=try ModWorkspace.open(types,engine).0
        try require(restored.extras.typeLogic==buildings.extra.typeLogic && restored.extras.definitions==buildings.extra.definitions,"Reabrir T32/T34/T35")
        guard let house=buildings.templateCard(ObjectRole.house),
              house.templateOnly,house.tabKeys==["RESIDENTS_DETAILS"],house.labels.count==1,
              house.population==10,house.capacity==10,house.authorTitle==nil
        else {throw Problem("T23 · La base de Casa ha cambiado")}
        let keys=buildings.engine.buildings.keys.sorted()
        var count=0
        for key in keys {
            for variant in buildings.engine.buildings[key]?.variants ?? [] {
                guard let card=buildings.templateCard(key,variant.scenario) else {
                    throw Problem("Falta ficha de "+key+" · "+variant.scenario)
                }
                try require(card.templateOnly && card.labels.count==card.tabKeys.count && card.route?.pages==card.tabKeys,
                            "Pestañas de "+key)
                count+=1
            }
        }
        for city in CampaignBase.scenes {
            try require(TemplateArt.relief(city) != nil,"Falta relieve de "+city)
        }
        guard let gen=NativeRoute.byName["Generator"],buildings.templateCard(gen)?.source.panel=="GENERATOR"
            else {throw Problem("T38 · Generador del escenario incorrecto")}
        print("Fichas con páginas contrastadas",count,"· Casa, 10 plazas y una página OK")
        try UniversalStory.check(Studio(engine))
        print("Sucesos OK")
        _=try SiteKit.read()
        try UniversalLand.check(Studio(engine))
        print("Tierrahelada OK")
        let combined=try CampaignDraft.create(engine,site:false,scene:"13c36b98",owner:"autor",title:"Guardia")
        guard var d=combined.extras.campaign,let destinations=LandVisit.sites[d.scene],destinations.count>1 else {throw Problem("Destinos")}
        let meeting=LandVisit.Meeting(title:"Huella",message:"Seguimos la pista.",accept:"Sí",decline:"Volver",delta:2,illustration:"scout",subtitle:"Primera llegada")
        let legacyMeeting=try JSONDecoder().decode(LandVisit.Meeting.self,from:Data(#"{"title":"Casa","message":"Prueba","accept":"Sí","decline":"No","resource":"Madera","delta":0}"#.utf8))
        try require(legacyMeeting.illustration==nil && legacyMeeting.subtitle==nil,"Compatibilidad de T01")
        for (key,path) in UniversalStory.images {
            try require(TemplateArt.picture(path) != nil,"Falta la imagen "+key)
        }
        d.world.save(LandVisit(encounter:meeting,reveals:[destinations[1]]),at:destinations[0])
        d.universalStories=["T10","T12","T13","T16"].enumerated().map { index,code in
            var item=UniversalStoryItem(code)
            item.episode.day=2+index
            item.subtitle="Turno de guardia"
            return item
        }
        let campaignFile=dir.appendingPathComponent("Campaña.frostmod")
        let merged=UniversalLand.candidate(combined,d)
        _=try merged.save(campaignFile,engine,previous:nil)
        let reopened=try ModWorkspace.open(campaignFile,engine).0
        let exported=try reopened.cookFiles(engine)
        let recipeKey="Mods/autor/Campaigns/autor.frostcampaign.json"
        let original=try merged.cookFiles(engine)
        try require(exported[recipeKey] != nil && exported[recipeKey]==original[recipeKey] && reopened.extras.campaign==d,"T01/T02 y cuatro sucesos")
        guard let data=exported[recipeKey],let recipe=try JSONSerialization.jsonObject(with:data) as? TemplateArt.Row,
              let trees=recipe["trees"] as? [TemplateArt.Row] else {throw Problem("Receta de campaña")}
        let panels=trees.compactMap{$0["set"] as? TemplateArt.Row}
        let first=panels.first{StoryIndex.string($0["subtitle"])=="Primera llegada"}
        try require((first?["foreground"] as? TemplateArt.Row)?["texture"] as? String==UniversalStory.images["scout"],"Retrato de T01")
        try require(panels.contains{StoryIndex.string($0["subtitle"])=="Turno de guardia"},"Subtítulo del evento")
        print("Reapertura, ilustraciones, subtítulos y edificios OK")
        if ProcessInfo.processInfo.environment["FROSTEDITOR_TEMPLATE_ZIP"]=="1" {
            print("T01/T02/T10/T12/T13/T16",try runCook(engine.folder,exported,.zip,dir.appendingPathComponent("Guardia.zip")))
            print("T25/T32/T34/T35",try runCook(engine.folder,restored.cookFiles(engine),.check,nil))
        }
        let w=try CampaignDraft.create(engine,site:true,scene:"",owner:"",title:"")
        guard var campaign=w.extras.campaign,let tab=CampaignDraft.workshop.first else {throw Problem("T50")}
        campaign.tabs=[tab.0:"excludedTabs"]
        campaign.materials=false
        let output=try UniversalLand.candidate(w,campaign).cookFiles(engine)
        guard let data=output["Mods/"+w.active+"/"+SiteKit.recipe],
              let recipe=try JSONSerialization.jsonObject(with:data) as? [String:Any],
              let technology=recipe["technology"] as? [String:Any],
              let tabs=technology["phaseTabs"] as? [String:Any],(tabs["excludedTabs"] as? [String])?.contains(tab.0)==true,
              let scenario=recipe["scenario"] as? [String:Any],let unlocks=scenario["startingUnlocks"] as? [String],
              !unlocks.contains(SiteKit.materials) else {throw Problem("T50/T54")}
        let study=Studio(engine)
        guard let research=ProjectMapBlocks.choices("ff_map_technology","TECH",studio:study).first?.0 else {throw Problem("T49")}
        try UniversalTools.blocks(study,.map,[("ff_map_technology",["TECH":research,"STATE":"available"],false),("ff_map_technology",["TECH":research,"STATE":"researched"],false)])
        try require(study.rules.researched.contains(research),"T49 · activación")
        print("T49/T50/T54 OK")
        let s=Studio(engine)
        guard let law=ProjectTreeBlocks.shared.options["law"]?.first?.0,
              let tech=ProjectTreeBlocks.shared.options["tech"]?.first?.0 else {throw Problem("Leyes / investigación")}
        try UniversalTools.blocks(s,.laws,[("ff_tree_law",["LAW":law,"STATE":"on"],false),("ff_tree_sign",["LAW":law,"STATE":"off"],false)])
        try UniversalTools.blocks(s,.research,[("ff_tree_hours",["TECH":tech,"VALUE":"7"],false)])
        try require(s.extra.treeCount==2,"T46/T47")
        try UniversalTools.blocks(s,.map,[("ff_map_stock",["RESOURCE":"Coal","VALUE":"345"],false)])
        try require(s.rules.supplies["Coal"]==345,"T21")
        let old=s.extra
        do {try UniversalTools.blocks(s,.map,[("ff_map_stock",["RESOURCE":"Coal","VALUE":"-9"],false)])} catch {}
        try require(old==s.extra && s.rules.supplies["Coal"]==345,"T21 · Reversión")
        try UniversalTools.blocks(s,.events,[("ff_on_tick",["VALUE":"60"],false),("ff_change",["RESOURCE":"wood","VALUE":"2"],true)])
        try require(s.extra.blocks?.workspace.contains("ff_change")==true,"T22")
        let b=BlockSession(s)
        let deadline=Date().addingTimeInterval(30)
        while !b.ready && !b.failed && Date()<deadline {RunLoop.main.run(until:Date().addingTimeInterval(0.1))}
        try require(b.ready,"T22 · "+b.message)
        try b.apply()
        try require(s.extra.behaviors != nil,"T22 · behavior")
        try require(TemplateMenu.Profile.current != nil,"T53 · Perfil del menú")
        let raw=try UniversalTools.menu(nil,x:465,y:320,scale:95,gap:3)
        try MenuDesign.validate(raw)
        let edited=try UniversalTools.menu(raw,x:465,y:320,scale:95,gap:3,edits:["EXIT_BUTTON":"Dejar la ciudad"])
        let menu=try JSONDecoder().decode(MenuDesign.self,from:Data(edited.utf8))
        try require(menu.items.first{$0.id=="EXIT_BUTTON"}?.text=="Dejar la ciudad","T53 · Rótulos")
        s.extra.menu=raw
        print("Bloques y menú OK")
        let trials=UniversalLab.codes.sorted().map{UniversalLab(code:$0,title:"Ensayo "+$0)}
        try UniversalLab.validate(trials)
        for t in trials {_=t.preview}
        s.extra.templateTrials=trials
        let path=dir.appendingPathComponent("Pruebas.frostmod")
        _=try s.work.save(path,engine,previous:nil)
        let loaded=try ModWorkspace.open(path,engine).0
        try require(loaded.extras.templateTrials==trials && loaded.extras.menu==raw,"Persistencia")
        let files=try loaded.cookFiles(engine)
        try require(!files.values.contains{$0.range(of:Data("Ensayo T".utf8)) != nil},"Ensayos en el paquete")
        print("\(trials.count) ensayos locales · persistencia y exclusión OK")
        if ProcessInfo.processInfo.environment["FROSTEDITOR_NO_CAPTURES"]=="1" {return}
        let art=GameInterface(folder:EditorRuntime.cache)
        var failures=[String]()
        for code in UniversalCatalog.priority + codes.filter({!UniversalCatalog.priority.contains($0)}) {
            if let filter=ProcessInfo.processInfo.environment["FROSTEDITOR_ONLY"],!filter.contains(code) {continue}
            let studio=Studio(engine)
            let site=["T03","T04","T05","T06","T07","T08","T50","T54"].contains(code)
            if code=="T01" || code=="T02" {
                try require(studio.presentWorkspace(reopened),code+" · Guardia")
            } else if site || UniversalLand.supports(code) || UniversalStory.supports(code) {
                let project=try CampaignDraft.create(engine,site:site,scene:"13c36b98",owner:"ensayo_autoria",title:"Guardia")
                try require(studio.presentWorkspace(project),code)
            }
            if code=="T56" {
                var custom=UniversalBuilding.Draft()
                custom.choose(studio,"T23",ObjectRole.house)
                try custom.apply(studio,"T23")
            }
            studio.section = .create
            let size=CGSize(width:1170,height:770)
            if code=="T12" {
                guard let source=try SiteKit.read()[SiteKit.recipe],
                      let example=try StoryIndex(source).entries.first(where:{$0.row["name"] as? String=="Site113_FrenchArrivalNotice"}),
                      TemplateArt.layer(example.row["foreground"]) != nil else {throw Problem("Ilustración del aviso de Site113")}
                let guide=Studio(engine)
                let project=try CampaignDraft.create(engine,site:true,scene:"",owner:"",title:"")
                try require(guide.presentWorkspace(project),"Avisos de Site113")
                let stage=CampaignStories(s:guide,source:source,compactOnly:true).stage(example)
                    .frame(width:920).environment(\.gameArt,art).preferredColorScheme(.dark)
                let sample=NSHostingView(rootView:stage)
                let frame=NSWindow(contentRect:NSRect(x:-3500,y:-2500,width:920,height:480),styleMask:.borderless,backing:.buffered,defer:false)
                frame.contentView=sample
                frame.orderBack(nil)
                RunLoop.main.run(until:Date().addingTimeInterval(0.35))
                if let bitmap=sample.bitmapImageRepForCachingDisplay(in:sample.bounds) {
                    sample.cacheDisplay(in:sample.bounds,to:bitmap)
                    try bitmap.representation(using:.png,properties:[:])?.write(to:dir.appendingPathComponent("Site113.png"))
                }
                frame.orderOut(nil)
            }
            let targets=Targets()
            let host=NSHostingView(rootView:UniversalPicker(s:studio,initial:code,size:size).onPreferenceChange(SceneRects.self){targets.rects=$0}.environment(\.gameArt,art).preferredColorScheme(.dark))
            let window=NSWindow(contentRect:NSRect(x:-3500,y:-2500,width:1170,height:770),styleMask:.borderless,backing:.buffered,defer:false)
            window.contentView=host
            window.orderBack(nil)
            RunLoop.main.run(until:Date().addingTimeInterval(0.6))
            if ["T56","T57"].contains(code) {
                func viewport(_ view:NSView)->ModelViewport? {
                    if let v=view as? ModelViewport {return v}
                    for child in view.subviews {if let v=viewport(child) {return v}}
                    return nil
                }
                let until=Date().addingTimeInterval(10)
                while viewport(host)==nil && Date()<until {RunLoop.main.run(until:Date().addingTimeInterval(0.1))}
                if let view=viewport(host),let scene=view.scene {
                    let parts=scene.rootNode.childNodes.filter{$0.geometry != nil}
                    try require(!parts.isEmpty && (code != "T57" || parts.contains(where:{$0.isHidden})),code+" · Piezas")
                    if let data=view.snapshot().tiffRepresentation,let bitmap=NSBitmapImageRep(data:data) {
                        try bitmap.representation(using:.png,properties:[:])?.write(to:dir.appendingPathComponent(code+"-3D.png"))
                    }
                } else {throw Problem(code+" · Visor 3D ausente")}
            }
            host.layoutSubtreeIfNeeded()
            try require(host.bounds.size==CGSize(width:1170,height:770),code+" · Tamaño del selector")
            guard let bitmap=host.bitmapImageRepForCachingDisplay(in:host.bounds) else {throw Problem("Selector")}
            host.cacheDisplay(in:host.bounds,to:bitmap)
            try bitmap.representation(using:.png,properties:[:])?.write(to:dir.appendingPathComponent(code+".png"))
            RunLoop.main.run(until:Date().addingTimeInterval(0.18))
            do {try editScene(window,studio,dir,destinations[0],code,targets)}
            catch {
                failures.append(code+" · "+error.localizedDescription+" · "+targets.rects.keys.sorted().joined(separator:","))
                print(failures.last!)
            }
            window.orderOut(nil)
            print(code+" · "+String(describing:host.bounds))
        }
        if !failures.isEmpty {throw Problem(failures.joined(separator:"\n"))}
    }
    final class Targets {var rects=[String:CGRect]()}
    static func editScene(_ window:NSWindow,_ studio:Studio,_ dir:URL,_ site:String,_ code:String,_ targets:Targets) throws {
        var rects:[String:CGRect] {targets.rects}
        func click(_ x:CGFloat,_ y:CGFloat) {
            for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
                if let event=NSEvent.mouseEvent(with:type,location:NSPoint(x:x,y:770-y),modifierFlags:[],
                    timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,
                    context:nil,eventNumber:1,clickCount:1,pressure:1) {
                    window.sendEvent(event)
                    RunLoop.main.run(until:Date().addingTimeInterval(0.08))
                }
            }
        }
        if code=="T56" {
            let fixture=dir.appendingPathComponent("Prisma.obj")
            let prism="""
            v -1 0 -1
            v 1 0 -1
            v 0 2 -1
            v -1 0 1
            v 1 0 1
            v 0 2 1
            vt 0 0
            vt 1 0
            vt 0.5 1
            f 3/3 2/2 1/1
            f 4/1 5/2 6/3
            f 1/1 2/2 5/3
            f 5/3 4/2 1/1
            f 2/1 3/2 6/3
            f 6/3 5/2 2/1
            f 3/1 1/2 4/3
            f 4/3 6/2 3/1
            """
            try prism.write(to:fixture,atomically:true,encoding:.utf8)
            let paint=URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("Build/Editor.png")
            guard let id=studio.currentType?.id else {throw Problem("Falta el tipo de la malla")}
            func load(_ file:URL,_ mesh:String?=nil) throws {
                studio.importFile(file,forType:id,albedoOf:mesh)
                let deadline=Date().addingTimeInterval(60)
                while studio.busy && Date()<deadline {RunLoop.main.run(until:Date().addingTimeInterval(0.06))}
                guard !studio.busy,studio.report.hasPrefix("Importado") else {throw Problem(studio.report)}
            }
            try load(fixture)
            guard let mesh=studio.currentType?.asset,!mesh.isEmpty else {throw Problem("T56 · Asignación")}
            try load(paint,mesh)
            let url=dir.appendingPathComponent("Edición-T56.frostmod")
            _=try studio.work.save(url,studio.engine,previous:nil)
            let result=try ModWorkspace.open(url,studio.engine).0
            guard let material=result.extras.assets.first(where:{$0.id==mesh})?.albedo,
                  result.binaries[material] != nil,result.binaries[mesh] != nil,
                  result.extras.definitions.first(where:{$0.id==id})?.asset==mesh else {throw Problem("T56 · Modelo y material")}
            print("T56 · Malla, albedo y reapertura OK")
            return
        }
        let switches=["T02":"remove.","T18":"weather.","T39":"map.","T40":"map.",
                      "T41":"map.","T42":"map.","T46":"node.","T49":"node.","T50":"phase.","T54":"material."]
        if let prefix=switches[code] {
            guard let match=rects.filter({$0.key.hasPrefix(prefix)}).min(by:{$0.value.minY<$1.value.minY}) else {throw Problem("Falta "+prefix)}
            let box=match.value
            if prefix=="map." {
                for (i,type) in [NSEvent.EventType.leftMouseDown,.leftMouseDragged,.leftMouseUp].enumerated() {
                    let p=NSPoint(x:box.midX+(i==0 ? 20:80),y:770-box.midY-29)
                    if let event=NSEvent.mouseEvent(with:type,location:p,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                        windowNumber:window.windowNumber,context:nil,eventNumber:i+1,clickCount:1,pressure:1) {
                        window.sendEvent(event)
                        RunLoop.main.run(until:Date().addingTimeInterval(0.10))
                    }
                }
            } else {click(box.midX,box.midY)}
            guard rects[match.key]==nil else {throw Problem("No cambió "+match.key)}
            print(code+" · Interacción verificada · "+prefix)
            return
        }
        let title="Un trineo bajo la nieve"
        let story="Una lona congelada cubre el cargamento. Queda madera seca bajo el hielo."
        let answer="Cargar los tablones"
        let edits:[(String,String)]
        var save=true
        switch code {
        case "T01":edits=[("title",title),("story",story),("answer0",answer)]
        case "T23": edits=[("buildingName","Casa del norte")]
        case "T34","T35": edits=[("panelName","Turno de noche")]
        case "T20","T36","T38": edits=[("system","7")]
        case "T24","T25","T26","T27","T29":
            if code=="T25",let icon=rects["recipe"] {click(icon.midX,icon.midY)}
            if code=="T25",let host=window.contentView,let bitmap=host.bitmapImageRepForCachingDisplay(in:host.bounds) {
                host.cacheDisplay(in:host.bounds,to:bitmap)
                try bitmap.representation(using:.png,properties:[:])?.write(to:dir.appendingPathComponent("Receta.png"))
            }
            let amounts=rects.keys.filter{$0.hasPrefix("quantity.")}.sorted()
            guard !amounts.isEmpty,code != "T25" || amounts.count==2 else {throw Problem("T25 · Faltan las dos cantidades")}
            edits=amounts.map{($0,"7")}
        default:
            save=false
            let fields=["T11":"title","T03":"answer1","T04":"local.Name","T05":"cargo","T06":"cargo","T07":"title",
                "T08":"local.Displayname","T21":"stock","T22":"interval","T32":"buildingName","T44":"terrain",
                "T45":"scenarioTitle","T47":"duration","T53":"menu.SCENARIO_BUTTON"]
            if let field=fields[code] {
                edits=[(field,["cargo","stock","duration","interval"].contains(field) ? "12":"Guardia")]
            } else if UniversalLab.supports(code) {edits=[("trialName","Ensayo de guardia")]}
            else if UniversalStory.eventCodes.contains(code),code != "T18" {edits=[("title",title)]}
            else {return}
        }
        for (key,text) in edits {
            let header=rects["card"].map{CGRect(x:$0.midX-120,y:$0.minY+259,width:240,height:22)}
            guard let box=rects[key] ?? (key=="panelName" ? header:nil) else {throw Problem("Falta "+key)}
            click(box.midX,box.midY)
            guard let field=window.firstResponder as? NSTextView else {
                throw Problem(code+" · Sin foco en "+text+" · "+String(describing:window.firstResponder))
            }
            field.selectAll(nil)
            field.insertText(text,replacementRange:field.selectedRange())
            RunLoop.main.run(until:Date().addingTimeInterval(0.12))
        }
        if !save {
            guard let editor=window.firstResponder as? NSTextView,editor.string.contains(edits.last!.1) else {throw Problem("Texto no recibido")}
            print(code+" · Campo editado por clic · "+edits.last!.0)
            return
        }
        guard let apply=rects["apply"] else {throw Problem("Falta Aplicar")}
        click(apply.midX,apply.midY)
        if code != "T01" {
            let url=dir.appendingPathComponent("Edición-"+code+".frostmod")
            _=try studio.work.save(url,studio.engine,previous:nil)
            let work=try ModWorkspace.open(url,studio.engine).0
            let good:Bool
            switch code {
            case "T23":good=work.extras.definitions.contains{$0.title=="Casa del norte" && $0.base==ObjectRole.house}
            case "T34","T35":good=work.extras.typeLogic?.values.contains(where:{$0.contains("Turno de noche")})==true
            case "T20","T36","T38":good=work.extras.systems?[UniversalBuilding.systemIDs[code]!] == 7
            default:good=work.project.mods[work.active]?.changes.values.filter{$0.after==7}.count==edits.count
            }
            guard good else {throw Problem(code+" · El proyecto reabierto no conserva la edición")}
            _=try work.cookFiles(studio.engine)
            print(code+" · Edición en ficha, aplicación, reapertura y compilación OK")
            return
        }
        let url=dir.appendingPathComponent("Encuentro.frostmod")
        _=try studio.work.save(url,studio.engine,previous:nil)
        let verified=try ModWorkspace.open(url,studio.engine).0
        guard let visit=verified.extras.campaign?.world.journeys?[site],
              visit.encounter?.title==title,visit.encounter?.message==story,visit.encounter?.accept==answer,
              visit.encounter?.delta==2,visit.reveals.count==1 else {
            throw Problem("T01 · No se conservó la edición sobre la escena")
        }
        _=try verified.cookFiles(studio.engine)
        if let host=window.contentView,let bitmap=host.bitmapImageRepForCachingDisplay(in:host.bounds) {
            host.cacheDisplay(in:host.bounds,to:bitmap)
            try bitmap.representation(using:.png,properties:[:])?.write(to:dir.appendingPathComponent("Encuentro.png"))
        }
        print("T01 · Clic, edición de título, relato y respuesta, aplicación, reapertura y compilación OK")
    }

}
