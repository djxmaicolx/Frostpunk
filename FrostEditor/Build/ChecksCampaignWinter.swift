import Foundation

enum ChecksWinter {
    typealias Row=[String:Any]
    @MainActor static func run(_ engine:Engine,_ dir:URL,_ pin:String) throws {
        func expect(_ success:Bool,_ what:String) throws {if !success {throw Problem(what)}}
        func rejects(_ work:() throws -> Void) throws {
            do {try work()} catch {return}
            throw Problem("Se admitió una combinación de invierno inválida.")
        }
        let env=ProcessInfo.processInfo.environment
        let studio=Studio(engine)
        studio.beginCampaign(true,expected:pin)
        guard var draft=studio.extra.campaign,
              let original=try SiteKit.read(expected:pin)[SiteKit.recipe],
              let doc=try JSONSerialization.jsonObject(with:original) as? Row else {throw Problem(studio.report)}
        let items=try WinterLayout.entries(doc)
        func entry(_ suffix:String) throws -> WinterLayout.Entry {
            guard let item=items.first(where:{$0.name.hasSuffix(suffix)}) else {throw Problem(suffix)}
            return item
        }
        var layout=WinterLayout()
        try layout.check(items)
        try expect(items.count==70 && items.filter(\.fixed).count==2,"Catálogo de invierno")
        let hub=try entry("SteamHub")
        let range=try entry("Steamhub Upgrade - range")
        let boiler=try entry("BrazierCoalOpt1")
        var changes=hub.baseline
        changes.column=boiler.baseline.column
        changes.level=boiler.baseline.level
        layout.changes[hub.id]=changes
        try rejects{try layout.check(items)}
        var occupied=hub.baseline
        occupied.column=boiler.baseline.column
        let suggestion=layout.closestSlot(to:occupied,for:hub,in:items)
        try expect(suggestion != nil && suggestion!.column != occupied.column,"Falta una alternativa libre")
        changes.level=5
        layout.changes[hub.id]=changes
        try rejects{try layout.check(items)}
        changes=hub.baseline
        changes.extra=range.id
        layout.changes[hub.id]=changes
        try rejects{try layout.check(items)}
        changes.extra=boiler.id
        changes.hours=12;changes.wood=38
        layout.changes[hub.id]=changes
        var upgrade=range.baseline
        upgrade.level=4;upgrade.column=3
        layout.changes[range.id]=upgrade
        try layout.check(items)
        draft.winterLayout=layout
        var rail=CampaignRailEdits()
        rail.arrival=49;rail.review=57;rail.graceDays=7;rail.wood=55;rail.station.hours=12
        rail.engineers=4;rail.scoutWood=30;rail.convoySpeed=110
        draft.railway=rail
        var e=CampaignEpisode()
        e.alternateDelta=9;e.alternateResource="Carbón"
        let second=e.followUp(2)
        draft.chapters=[e,second]
        try expect(try CampaignEpisode.path(draft.chapters,answers:[e.id:2])==[e,second],"Requisito de la segunda rama")
        var linked=studio.extra
        linked.campaign=draft
        try rejects {try linked.checkEpisodeRemoval(e.id)}
        try linked.checkEpisodeRemoval(second.id)
        var story=UniversalStoryItem("T10")
        story.episode=second.followUp(1)
        linked.campaign?.universalStories=[story]
        try rejects {try linked.checkEpisodeRemoval(second.id)}
        linked.campaign?.universalStories=nil
        let property=BlockProperty(id:"campaign/"+draft.owner,key:second.id.uuidString+"/title",before:nil,after:Data())
        linked.blocks=BlockDraft(workspace:"",base:"",fields:[:],pending:false,programs:[],properties:[property])
        try rejects {try linked.checkEpisodeRemoval(second.id)}
        linked.blocks?.properties=nil
        try linked.checkEpisodeRemoval(second.id)
        let legacy=try JSONDecoder().decode(CampaignEpisode.self,from:JSONEncoder().encode(second))
        try legacy.validateEffects()
        try expect(legacy.outcome(2).amount==0,"Una decisión antigua adquirió un segundo efecto")
        for value in [Int.max,Int.min,10000,-10000] {
            var invalid=e
            invalid.alternateDelta=value
            try rejects {_=try CampaignEpisode.path([invalid],answers:[invalid.id:2])}
            studio.extra.campaign?.chapters=[invalid]
            try rejects {_=try studio.work.contents(engine)}
        }
        studio.extra.campaign=draft
        try studio.work.validate(engine)
        draft.expansionCard=["title":"El relevo","titleEN":"Relief"]
        if let source=env["FROSTEDITOR_COVER_TEST"] {
            draft.coverPNG=try Data(contentsOf:URL(fileURLWithPath:source))
        }
        try rejects {try CampaignCover.validate(Data("PNG".utf8))}
        studio.extra.campaign=draft
        studio.extra.name="La última entrega"
        let url=dir.appendingPathComponent("NuevaHistoria.frostmod")
        _=try studio.work.save(url,engine,previous:nil)
        let reopened=try ModWorkspace.open(url,engine).0
        try expect(reopened.extras.campaign==draft,"Se perdió parte de la variante de Site113")
        let files=try reopened.cookFiles(engine)
        guard let data=files["Mods/"+SiteKit.id+"/"+SiteKit.recipe],
              let edited=try JSONSerialization.jsonObject(with:data) as? Row,
              let trees=edited["trees"] as? [Row],let last=trees.dropLast().last?["set"] as? Row,
              last["name"] != nil else {throw Problem("Receta incompleta")}
        let updated=try WinterLayout.entries(edited)
        try expect(updated.first{$0.id==hub.id}?.parents.contains(boiler.id)==true,"Requisito adicional")
        try expect(updated.first{$0.id==range.id}?.parents.contains(WinterLayout.tiers[3])==true,"Nuevo nivel de la mejora")
        try expect(updated.first{$0.id==range.id}?.parents.contains(WinterLayout.tiers[2])==false,"Quedó un nivel antiguo")
        try expect(updated.first{$0.id==hub.id}?.baseline.wood==38,"Coste del Taller")
        guard let decision=trees[trees.count-4]["set"] as? Row,let options=decision["choices"] as? [Row],
              let effects=options[1]["effects"] as? [Row],let amount=effects.first?["addition"] as? Row,
              effects.first?["resource"] as? String==CampaignEpisode.amounts["Carbón"],amount["value"] as? Int==9
              else {throw Problem("La segunda respuesta perdió el efecto.")}
        print("INVIERNO · 70 entradas, nivel, coste, dependencias, segunda rama, tren y ficha")
        print(try runCook(engine.folder,files,.zip,dir.appendingPathComponent("NuevaHistoria.zip")))
    }
}
