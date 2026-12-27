import SwiftUI

@main @MainActor struct ChecksCampaign {
    typealias Row=[String:Any]
    static func main() {
        do {try run()} catch {
            print("FALLO · "+error.localizedDescription)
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
        try ChecksCampaignBase.run()
        try ChecksCampaignWorld.run(source)
        try ChecksCampaignStories.run(source)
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
            guard Int(host.bounds.width)==width,Int(host.bounds.height)==height,
                  let bitmap=host.bitmapImageRepForCachingDisplay(in:host.bounds) else {throw Problem("Dimensiones · \(key) · \(host.bounds)")}
            host.cacheDisplay(in:host.bounds,to:bitmap)
            try bitmap.representation(using:.png,properties:[:])!.write(to:ui.appendingPathComponent("Guia"+key+".png"))
        }
        try show(0,"Inicio",1030,625)
        studio.beginCampaign(true)
        try require(studio.extra.campaign?.site==true,studio.report)
        for i in 1...7 {try show(i,String(i))}
        let ref=try studio.work.cookFiles(engine)
        let prefix="Mods/"+SiteKit.id+"/"
        try require(ref.count==base.count,"Cantidad inesperada de archivos")
        for (k,v) in base {try require(ref[prefix+k]==v,"Difiere "+k)}
        print("SITE113 EXACT 14/14")
        let copy=try SiteKit.destination(dir)
        try SiteKit.publish(ref,to:copy)
        try require(try SiteKit.read(copy)==base,"La copia difiere")
        try rejects{try SiteKit.publish(ref,to:copy)}
        try rejects{_ = try SiteKit.destination(SiteKit.folder)}
        try rejects{_ = try SiteKit.destination(gameFolder)}
        print(try runCook(engine.folder,ref,.check,nil))
        try rejects{_=try CampaignDraft.phaseLists(["Builders_Generator":"excludedTabs","Builders_Health_Food_Exploration":"winterTabs","Builders_Resources":"excludedTabs"])}
        studio.extra.campaign?.tabs=["Builders_Heat":"constructionTabs"]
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
                ("date",["VALUE":"5"]),("reward",["VALUE":"-25"]),("text",["VALUE":"Rescate"])]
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
              applied.chapters.first?.delta == -25,!applied.materials,applied.upkeep==2,applied.world.parents[1] == -1,
              let links=studio.extra.blocks?.properties else {throw Problem("Bloques incompletos")}
        var conflict=applied
        conflict.upkeep=3
        try rejects{_=try conflict.program([],previous:links)}
        _=try applied.program([],previous:links)
        try require(applied==before,"Restauración del programa")
        print("CAMPAIGN_BLOCKS 7/7 + RESTORE + CONFLICT OK")
        studio.extra.campaign?.stories.texts["93d6426a/Site113/Train/Description"]="Expedición de prueba"
        var rules=studio.rules;rules.minute=15
        studio.updateDesign{$0.rules=rules}
        let url=dir.appendingPathComponent("variante.frostmod")
        _=try studio.work.save(url,engine,previous:nil)
        let opened=try ModWorkspace.open(url,engine).0
        try require(studio.extra==opened.extras && studio.maps.now==opened.map,"Reapertura de la variante")
        let edited=try opened.cookFiles(engine)
        let recipe=try JSONSerialization.jsonObject(with:edited[prefix+SiteKit.recipe]!) as! Row
        let scenario=recipe["scenario"] as! Row
        let tabs=(recipe["technology"] as! Row)["phaseTabs"] as! Row
        try require((tabs["constructionTabs"] as! [String]).contains("Builders_Heat") && !(tabs["excludedTabs"] as! [String]).contains("Builders_Heat"),"Fases del Taller")
        try require((scenario["startingUnlocks"] as? [String])==["af529418e02a46a85740dc68a1d80858"] && (recipe["trees"] as? [Row])?.count==18,"HUD o dilema")
        try require(!edited.keys.contains(where:{$0.contains("/Maps/")}),"Modificación accidental de la base")
        for (k,v) in base where k != SiteKit.recipe && k != "mod.json" {try require(edited[prefix+k]==v,"Cambió "+k)}
        print(try runCook(engine.folder,edited,.check,nil))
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
            item.extra.campaign?.weather="13c36b98"
            item.extra.campaign?.population="06a7bdeb"
            item.extra.campaign?.resources="814a3248"
            if index==0 {item.extra.campaign?.laws.insert("a8f0a068cfd0afa65342787d4f0c4074")}
            let url=dir.appendingPathComponent(scene+".frostmod")
            _=try item.work.save(url,engine,previous:nil)
            let restored=try ModWorkspace.open(url,engine).0
            let files=try restored.cookFiles(engine)
            try require(files.count==2 && !files.keys.contains(where:{$0.contains("Native")}),"Paquete de datos")
            let zip=dir.appendingPathComponent(scene+".zip")
            print(scene,try runCook(engine.folder,files,.zip,zip))
            if index==0 {
                let fresh=Studio(engine)
                try fresh.loadWorkspace(url)
                try require(fresh.section == .guide && fresh.guideStep==1,"Ruta de apertura")
                let another=NSHostingView(rootView:Workspace(s:fresh,art:GameInterface(folder:EditorRuntime.cache)))
                fresh.guideStep=4
                window.contentView=another
                RunLoop.main.run(until:Date().addingTimeInterval(0.48))
                if let bitmap=another.bitmapImageRepForCachingDisplay(in:another.bounds) {
                    another.cacheDisplay(in:another.bounds,to:bitmap)
                    try bitmap.representation(using:.png,properties:[:])!.write(to:ui.appendingPathComponent("GuiaEvento.png"))
                }
            }
        }
        print("CAMPAIGN_STUDIO_OK")
    }
}
