import SwiftUI

@main @MainActor struct ChecksCampaign {
    typealias Row=[String:Any]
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
        let ui=ProcessInfo.processInfo.environment["FROSTEDITOR_BLOCK_CAPTURES"].map{URL(fileURLWithPath:$0)} ?? dir
        func require(_ value:Bool,_ what:String) throws {if !value {throw Problem(what)}}
        func rejects(_ action:() throws -> Void) throws {
            do {try action()} catch {return}
            throw Problem("Se aceptó una operación inválida")
        }
        let base=try SiteKit.read()
        let source=base[SiteKit.recipe]!
        let pin=digest(base["mod.json"]!)
        let current=SiteKit.hosted(pin)
        var sample=CampaignDraft(site:true,scene:"0d8ed6c5",owner:SiteKit.id,summary:"Prueba")
        let legacy=try JSONDecoder().decode(CampaignDraft.self,from:JSONEncoder().encode(sample))
        try require(legacy.sitePin==SiteKit.pin && legacy.workshop.count==9,"Proyecto Mac sin revisión")
        sample.referencePin=pin
        let stock=try JSONSerialization.jsonObject(with:source) as! Row
        guard let stockScenario=stock["scenario"] as? Row, let stockBuildings=stockScenario["buildings"] as? Row,
              let permissions=stockBuildings["unlockGuids"] as? [String] else {throw Problem("Permisos de Site113")}
        let buildingOptions=SiteKit.buildingOptions(permissions)
        try require(permissions.count==26 && buildingOptions.count==24 && Set(buildingOptions)==Set(permissions) &&
                    SiteKit.buildingOptions(["b","a","b"])==["b","a"],"Un control por edificio en orden de receta")
        let stockTrees=stock["trees"] as! [Row]
        let tech=stock["technology"] as! Row
        let stockTabs=tech["phaseTabs"] as! Row
        let defaults=try sample.phaseLists([:])
        try require(base.count==(current ? 201:143) && base["Config/templates_f5b71d1c.frostconfig.json"] != nil,"Marcadores de Tierrahelada")
        try require(EditorLanguage.translate("archivos verificados") == "verified files","Traducción del recuento de archivos")
        try require(CampaignDraft.phases.allSatisfy{stockTabs[$0] as? [String] == defaults[$0]} &&
                    defaults["constructionTabs"]?.contains("Builders_Heat")==true &&
                    defaults["winterTabs"]?.contains(current ? "Builders_Site113Heating":"Heating")==true,"Fases de la beta")
        let research=stockTrees.filter{$0["type"] as? String == "tech"}
        let ids=["261def2d1d405590b7a6be75b5b7eb6c","7452028e88aa5f18b31dcad708e1c62c"]
        func gate(_ row:Row, _ gathering:String) -> Bool {
            guard let needs=row["needs"] as? [Row] else { return false }
            return needs.count==2 && needs.allSatisfy{$0["kind"] as? String == "FrostpunkTechnologyRequirement"} &&
                   needs.compactMap{$0["id"] as? String} == ["ae4ab761365f5bbefd4822639a66ddf5",gathering]
        }
        guard stockTrees.count==(current ? 186:61),research.count==(current ? 85:2),
              research.prefix(2).compactMap({$0["id"] as? String})==ids,
              let extraTechs=tech["extraTechs"] as? [String],extraTechs.count==(current ? 84:2),
              Array(extraTechs.prefix(2))==ids,
              let construction=research[0]["set"] as? Row,construction["name"] as? String == "Site113_Provisioning",
              construction["cell"] as? [Int] == [10,2],gate(construction,"d91ba7c0ad34dc8e7e4f360a1dea561c"),
              let winter=research[1]["set"] as? Row,winter["name"] as? String == "Site113_WinterProvisioning",
              winter["cell"] as? [Int] == [2,2],gate(winter,"92da3881367fc48b0a4addd41c8c979c"),
              winter["tab"] as? String == "27bd02ddb7af8dbe2b40a7feaad6e865",
              let templates=stock["templates"] as? [Row],templates.count==(current ? 137:85),
              Set(templates.compactMap{$0["name"] as? String}).isSuperset(of:["WinterApron","ShaftLift","Site113RailwayStation",
                  "Site113StationSlot","Site113RailwayAnchor","RailwayTrack","Site113Rails","StationTerrain",
                  "Site113StationGate","Site113StationOpen","Site113Works00","Site113Works15","Site113Works30",
                  "Site113Telegraph","Site113Scouts","Site113OutpostTeam",
                  "Site113Works50","Site113Works70","Site113Works90","Site113Ridge4","Site113Rails4"]),
              let city=stock["city"] as? Row, let stages=city["terrain"] as? [String:String],
              Set(stages.keys)==Set(["hm","hm_low","hm_stage1","hm_stage2"]),
              stages.values.allSatisfy({base[$0]?.prefix(6)==Data("FTER01".utf8)}),
              let moves=city["entityMoves"] as? [Row],moves.count==(current ? 118:18),
              !moves.contains(where:{$0["guid"] as? String=="d893ce4ea77e0487ad4f4d28567d640f"}),
              base["Campaigns/Assets/frenchscout.dds"]?.prefix(4)==Data("DDS ".utf8),
              base["Config/common_7ba8d72d.frostconfig.json"] != nil
        else {throw Problem("Aprovisionamiento y plantillas de obra e invierno")}
        try ChecksCampaignBase.run()
        try ChecksCampaignEpisodes.run()
        if pin == SiteKit.v28 {
            try require((stock["localization"] as? [String:[String:String]])?.count == 16,"Idiomas de la v28")
        }
        try ChecksCampaignWorld.run(source,current:current)
        try ChecksCampaignStories.run(source,current:current)
        if current {
            try ChecksCampaignRail.run(base)
            try ChecksWinter.run(engine,dir,pin)
        }
        print("BASES WORLD STORIES OK")
        if let file=ProcessInfo.processInfo.environment["FROSTEDITOR_BLEND_TERRAIN"] {
            let w=try BlenderTerrain.read(URL(fileURLWithPath:file),engine)
            let url=dir.appendingPathComponent("terreno.frostmod")
            _=try w.save(url,engine,previous:nil)
            let loaded=try ModWorkspace.open(url,engine).0
            try require(loaded.extras.brushes.first?.field?.samples.count==65536,"Muestras de Blender")
            print("BLENDER TERRAIN 65536 SAVE OPEN")
            let files=try loaded.cookFiles(engine)
            print(try runCook(engine.folder,files,.zip,dir.appendingPathComponent("ciudad.zip")))
        }
        let studio=Studio(engine)
        studio.section = .guide
        let host=NSHostingView(rootView:Workspace(s:studio,art:GameInterface(folder:EditorRuntime.cache)))
        let window=NSWindow(contentRect:NSRect(x:-3500,y:-2500,width:1160,height:755),styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false
        window.contentView=host
        window.orderBack(nil)
        defer {window.orderOut(nil)}
        func show(_ step:Int,_ key:String,_ width:Int=1160,_ height:Int=755) throws {
            studio.guideStep=step
            window.setContentSize(NSSize(width:width,height:height))
            RunLoop.main.run(until:Date().addingTimeInterval(0.42))
            host.layoutSubtreeIfNeeded()
            guard Int(host.bounds.width)==width,Int(host.bounds.height)==height else {throw Problem("Dimensiones · "+key)}
            guard ProcessInfo.processInfo.environment["FROSTEDITOR_NO_CAPTURES"] != "1" else {return}
            guard
                  let bitmap=host.bitmapImageRepForCachingDisplay(in:host.bounds) else {throw Problem("Dimensiones · \(key) · \(host.bounds)")}
            host.cacheDisplay(in:host.bounds,to:bitmap)
            try bitmap.representation(using:.png,properties:[:])!.write(to:ui.appendingPathComponent("Guia"+key+".png"))
        }
        try show(0,"Inicio",1030,625)
        studio.beginCampaign(true,expected:pin)
        try require(studio.extra.campaign?.site==true,studio.report)
        for i in 1...7 {try show(i,String(i))}
        if current {
            try show(8,"8")
            for i in [1,4,5,7,8] {try show(i,"Min"+String(i),1030,625)}
        }
        let blankURL=dir.appendingPathComponent("referencia.frostmod")
        _=try studio.work.save(blankURL,engine,previous:nil)
        let fresh=try ModWorkspace.open(blankURL,engine).0
        try require(fresh.extras.campaign?.referencePin==pin,"Se perdió la revisión de Site113 al reabrir")
        let ref=try fresh.cookFiles(engine)
        let prefix="Mods/"+SiteKit.id+"/"
        try require(ref.count==base.count,"Cantidad inesperada de archivos")
        for (k,v) in base {try require(ref[prefix+k]==v,"Difiere "+k)}
        print("SITE113 EXACT \(ref.count)/\(base.count)")
        let copy=try SiteKit.destination(dir)
        try SiteKit.publish(ref,to:copy)
        try require(try SiteKit.read(copy,expected:pin)==base,"La copia difiere")
        try rejects{_=try SiteKit.read(copy,expected:current ? SiteKit.pin:SiteKit.v28)}
        if current {
            let dllURL=copy.appendingPathComponent(SiteKit.windowsLibrary)
            try Data("invalid".utf8).write(to:dllURL)
            try rejects{_=try SiteKit.read(copy)}
            try base[SiteKit.windowsLibrary]!.write(to:dllURL)
            try require(try SiteKit.read(copy)==base,"No se recuperó la DLL de referencia")
        }
        try rejects{try SiteKit.publish(ref,to:copy)}
        try rejects{_ = try SiteKit.destination(SiteKit.folder)}
        try rejects{_ = try SiteKit.destination(gameFolder)}
        print(try runCook(engine.folder,ref,.check,nil))
        try rejects{_=try sample.phaseLists(["Builders_Generator":"excludedTabs","Builders_Health_Food_Exploration":"winterTabs","Builders_Resources":"excludedTabs","Builders_Heat":"excludedTabs"])}
        let customTitle="Invierno en la estación"
        if current {
            studio.extra.name="   "
            try rejects{_=try studio.work.cookFiles(engine)}
            studio.extra.name=customTitle
        }
        let movedTab=current ? "Builders_Site113Industry":"Exploration_Industry"
        studio.extra.campaign?.tabs=[movedTab:"excludedTabs"]
        let event=CampaignEpisode()
        studio.extra.campaign?.chapters.append(event)
        let before=studio.extra.campaign!
        studio.openProjectBlocks(.stories,focus:event.id.uuidString)
        let session=BlockSession(studio)
        guard let catalog=session.catalog,let root=session.graph.roots.first else {throw Problem(session.message)}
        session.edit { graph in
            var parent=root
            let inputs:[(String,[String:String])]=[
                ("materials",["STATE":"off"]),("upkeep",["VALUE":"2"]),("route",["VISIT":"1"]),
                ("profile",["SCENE":"06a7bdeb","PROFILE":"resources"]),
                ("date",["VALUE":"5"]),("reward",["VALUE":"-25"]),("text",["VALUE":"Rescate"]),
                ("reward",["ANSWER":"2","STOCK":"Carbón","VALUE":"8"])]
            for (name,fields) in inputs {
                guard let template=catalog.templates["ff_campaign_"+name],var node=session.paletteNode(template) else {throw Problem("Falta "+name)}
                node.fields.merge(fields){_,new in new}
                try graph.insert(node,at:FBSlot(parent:parent,key:"NEXT"),catalog:catalog)
                parent=node.id
            }
        }
        let deadline=Date().addingTimeInterval(15)
        while !session.ready && !session.failed && Date()<deadline {RunLoop.main.run(until:Date().addingTimeInterval(0.04))}
        guard session.ready else {throw Problem(session.message)}
        try session.apply()
        guard var applied=studio.extra.campaign,applied.chapters.first?.day==5,applied.chapters.first?.title=="Rescate",
              applied.chapters.first?.alternateResource=="Carbón",applied.chapters.first?.alternateDelta==8,
              applied.chapters.first?.delta == -25,!applied.materials,applied.upkeep==2,applied.world.parents[1] == -1,
              let links=studio.extra.blocks?.properties else {throw Problem("Bloques incompletos")}
        var conflict=applied
        conflict.chapters[0].alternateDelta=9
        try rejects{_=try conflict.program([],previous:links)}
        conflict=applied
        conflict.upkeep=3
        try rejects{_=try conflict.program([],previous:links)}
        _=try applied.program([],previous:links)
        try require(applied==before,"Restauración del programa")
        var old=before
        let legacyReward=FBCommand(owner:old.owner,type:"ff_campaign_reward",fields:["EPISODE":event.id.uuidString,"STOCK":"Acero","VALUE":"6"])
        let legacyLinks=try old.program([legacyReward],previous:[])
        try require(old.chapters.first?.resource=="Acero" && old.chapters.first?.delta==6 && old.chapters.first?.alternateDelta==nil,"Recompensa antigua")
        _=try old.program([],previous:legacyLinks)
        try require(old==before,"Restauración de la recompensa antigua")
        try rejects{_=try old.program([legacyReward,legacyReward],previous:[])}
        print("CAMPAIGN_BLOCKS 7/7 + RESTORE + CONFLICT OK · RESPUESTAS 1 Y 2 + LEGADO")
        studio.extra.campaign?.stories.texts["93d6426a/Site113/Train/Description"]="Expedición de prueba"
        var rules=studio.rules;rules.minute=15
        studio.updateDesign{$0.rules=rules}
        let url=dir.appendingPathComponent("variante.frostmod")
        _=try studio.work.save(url,engine,previous:nil)
        let opened=try ModWorkspace.open(url,engine).0
        try require(studio.extra==opened.extras && studio.maps.now==opened.map,"Reapertura de la variante")
        let edited=try opened.cookFiles(engine)
        let recipe=try JSONSerialization.jsonObject(with:edited[prefix+SiteKit.recipe]!) as! Row
        let plotPath="Campaigns/Assets/site113stationslot.bin"
        guard let plot=base[plotPath], edited[prefix+plotPath]==plot,
              let editedCity=recipe["city"] as? Row,
              let copies=editedCity["reslistCopies"] as? [[String:String]],
              copies.filter({$0["to"]=="templates/system/sys_slotmarker_outpost"}).count==1,
              copies.filter({$0["to"]=="templates/system/sys_slotmarker_settlementdepot"}).count==1
        else {throw Problem("Falta el indicador de la estación o su referencia anterior en la variante.")}
        let scenario=recipe["scenario"] as! Row
        guard let fields = scenario["fields"] as? Row, let originalFields = stockScenario["fields"] as? Row,
              let gathered = fields["overrides"] as? String, gathered == originalFields["overrides"] as? String,
              fields["time"] != nil, fields["resources"] != nil,
              base["Config/common_e4b887d4.frostconfig.json"] != nil,
              base["Config/common_178fb6fb.frostconfig.json"] != nil else {
            throw Problem("Se perdió el perfil de recolección o los intercambios al editar la variante.")
        }
        let editedTech=recipe["technology"] as! Row
        let tabs=editedTech["phaseTabs"] as! Row
        let trees=recipe["trees"] as! [Row]
        try require(tabs["constructionTabs"] as? [String] == defaults["constructionTabs"] &&
                    Set(tabs["excludedTabs"] as! [String]) == Set(defaults["excludedTabs"]! + [movedTab]) &&
                    tabs["winterTabs"] as? [String] == defaults["winterTabs"]?.filter{$0 != movedTab},"Fases del Taller")
        var routed=stock, route=WorldEdits()
        route.start(at:1)
        try route.apply(to:&routed)
        try require(editedTech["extraTechs"] as? [String] == extraTechs &&
                    NSArray(array:trees.filter{$0["type"] as? String == "tech"}).isEqual(to:research),"Cambio en Aprovisionamiento")
        try require(ChecksCampaignWorld.sameTrees(routed["trees"] as! [Row],Array(trees.prefix(stockTrees.count))),"Cambio en los eventos de Site113")
        try require(NSArray(array:templates).isEqual(to:recipe["templates"] as? [Row] ?? []),"Cambio en las plantillas de Site113")
        try require((scenario["startingUnlocks"] as? [String])==["af529418e02a46a85740dc68a1d80858"] && trees.count==stockTrees.count+2,"HUD o dilema")
        try require(!edited.keys.contains(where:{$0.contains("/Maps/")}),"Modificación accidental de la base")
        for (k,v) in base where k != SiteKit.recipe && k != "mod.json" {try require(edited[prefix+k]==v,"Cambió "+k)}
        var manifest=try JSONSerialization.jsonObject(with:base["mod.json"]!) as! Row
        var hashes=manifest["content"] as! [String:String]
        hashes[SiteKit.recipe]=digest(edited[prefix+SiteKit.recipe]!)
        manifest["content"]=hashes
        if current {
            manifest["name"]=customTitle
            try require(scenario["displayName"] as? String == customTitle && scenario["titleFrames"] == nil,
                        "El título personalizado quedó oculto por el título animado de la referencia")
        }
        let actual=try JSONSerialization.jsonObject(with:edited[prefix+"mod.json"]!) as! Row
        try require(NSDictionary(dictionary:actual).isEqual(to:manifest),"Se alteraron las firmas, dependencias o huellas")
        print(try runCook(engine.folder,edited,.check,nil))
        if current {
            print(try runCook(engine.folder,edited,.zip,dir.appendingPathComponent(SiteKit.label(pin)+".zip")))
            var badDLL=edited
            badDLL[prefix+SiteKit.windowsLibrary]=Data("invalid".utf8)
            try rejects{_=try runCook(engine.folder,badDLL,.check,nil)}
        }
        var invalid=edited
        invalid[prefix+"Native/Mod.m"]=Data("invalid".utf8)
        try rejects{_ = try runCook(engine.folder,invalid,.check,nil)}
        try require(try SiteKit.read()==base,"Se tocó la beta")
        print("VARIANT SAVE OPEN COMPILE OK")
        for (index,scene) in CampaignBase.scenes.enumerated() {
            let item=Studio(engine)
            item.beginCampaign(false,scene:scene,owner:"prueba_"+scene,title:"Campaña de prueba")
            try require(item.extra.campaign?.site==false,item.report)
            let chain=CampaignEpisode.shelter()
            let first=chain[0],next=chain[1],other=chain[2]
            try require(try CampaignEpisode.path(chain,answers:[first.id:1])==[first,next],"Rama de aceptación")
            try require(try CampaignEpisode.path(chain,answers:[first.id:2])==[first,other],"Rama de rechazo")
            try rejects {try CampaignEpisode.validate([next])}
            item.extra.campaign?.chapters=chain
            if scene=="f3b88360",var draft=item.extra.campaign {
                try ChecksCampaignBase.prepareWinterhome(&draft)
                item.extra.campaign=draft
            } else {
                item.extra.campaign?.weather="13c36b98"
                item.extra.campaign?.population="06a7bdeb"
                item.extra.campaign?.resources="814a3248"
            }
            if index==0 {item.extra.campaign?.laws.insert("a8f0a068cfd0afa65342787d4f0c4074")}
            try ChecksCampaignProgression.prepare(item,index)
            let url=dir.appendingPathComponent(scene+".frostmod")
            _=try item.work.save(url,engine,previous:nil)
            let restored=try ModWorkspace.open(url,engine).0
            let files=try restored.cookFiles(engine)
            try ChecksCampaignProgression.check(files["Mods/"+restored.active+"/Campaigns/"+restored.active+".frostcampaign.json"],item,index)
            try require(restored.extras.campaign==item.extra.campaign,"La campaña cambió al reabrir "+scene)
            if scene=="f3b88360" {
                try ChecksCampaignBase.checkWinterhome(files["Mods/"+restored.active+"/Campaigns/"+restored.active+".frostcampaign.json"])
            }
            try require(files.count==2 && !files.keys.contains(where:{$0.contains("Native")}),"Paquete de datos")
            let zip=dir.appendingPathComponent(scene+".zip")
            print(scene,try runCook(engine.folder,files,.zip,zip))
            if let output=ProcessInfo.processInfo.environment["FROSTEDITOR_CAMPAIGN_TEST_OUTPUT"] {
                try FileManager.default.copyItem(at:zip,to:URL(fileURLWithPath:output).appendingPathComponent(zip.lastPathComponent))
            }
            if index==0 {
                let fresh=Studio(engine)
                try fresh.loadWorkspace(url)
                try require(fresh.section == .guide && fresh.guideStep==1,"Ruta de apertura")
                let another=NSHostingView(rootView:Workspace(s:fresh,art:GameInterface(folder:EditorRuntime.cache)))
                fresh.guideStep=5
                window.contentView=another
                RunLoop.main.run(until:Date().addingTimeInterval(0.55))
                if ProcessInfo.processInfo.environment["FROSTEDITOR_NO_CAPTURES"] != "1", let bitmap=another.bitmapImageRepForCachingDisplay(in:another.bounds) {
                    another.cacheDisplay(in:another.bounds,to:bitmap)
                    try bitmap.representation(using:.png,properties:[:])!.write(to:ui.appendingPathComponent("GuiaProgresion.png"))
                }
                fresh.guideStep=4
                RunLoop.main.run(until:Date().addingTimeInterval(0.48))
                if ProcessInfo.processInfo.environment["FROSTEDITOR_NO_CAPTURES"] != "1", let bitmap=another.bitmapImageRepForCachingDisplay(in:another.bounds) {
                    another.cacheDisplay(in:another.bounds,to:bitmap)
                    try bitmap.representation(using:.png,properties:[:])!.write(to:ui.appendingPathComponent("GuiaEvento.png"))
                }
            }
        }
        print("CAMPAIGN_STUDIO_OK")
    }
}
