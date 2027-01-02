import Foundation

extension UniversalStory {
    static func check(_ s:Studio) throws {
        func expect(_ ok:Bool,_ what:String) throws {if !ok {throw Problem("UniversalStory · "+what)}}
        var items=eventCodes.map(UniversalStoryItem.init)
        for i in items.indices {items[i].episode.day=2+i}
        items[0].episode.delta = -5
        items[1].episode.prerequisite=items[0].id
        items[1].episode.requiredAnswer=2
        items[5].secondMinimum=20
        let w=try CampaignDraft.create(s.engine,site:false,scene:"13c36b98",owner:"story_check",title:"Guardia")
        var extras=w.extras
        extras.campaign?.universalStories=items
        extras.campaign?.weather="06a7bdeb"
        guard let event=ProjectTreeBlocks.shared.options["event"]?.first?.0,
              let choice=ProjectTreeBlocks.shared.options["dilemma"]?.first?.0 else {throw Problem("UniversalStory · catálogo")}
        let patch=UniversalStoryPatch(id:event,field:"probability",chance:43)
        extras.trees=try patch.result(extras,owner:w.active)
        let other=UniversalStoryPatch(kind:"dilemma",id:choice,field:"display",text:"Mi relato")
        extras.trees=try other.result(extras,owner:w.active)
        try expect(extras.treeCount==2,"T11")
        extras.trees=try other.result(extras,owner:w.active,restore:true)
        try expect(extras.treeCount==1 && patch.current(extras) as? Double==0.43,"T11 · restaurar")
        let loaded=try JSONDecoder().decode(Extras.self,from:JSONEncoder().encode(extras))
        try expect(loaded==extras,"guardado")
        let work=ModWorkspace(project:w.project,active:w.active,map:w.map,mode:w.mode,extras:loaded,binaries:w.binaries)
        try work.validate(s.engine)
        let files=try work.cookFiles(s.engine)
        guard let data=files["Mods/story_check/Campaigns/story_check.frostcampaign.json"],
              files["Mods/story_check/Events/story_check.frosttree.json"] != nil,
              let doc=try JSONSerialization.jsonObject(with:data) as? Row,
              let scenario=doc["scenario"] as? Row,let guid=scenario["id"] as? String,
              let fields=scenario["fields"] as? Row,let weather=fields["weather"] as? [String],
              let rows=doc["trees"] as? [Row] else {throw Problem("UniversalStory · paquete incompleto")}
        try expect(weather.first==CampaignDraft.bases["06a7bdeb"]?.0,"T18")
        let nodes=rows.compactMap{$0["set"] as? Row}
        try expect(nodes.count==21 && Set(rows.compactMap{$0["id"] as? String}).count==21,"21 nodos distintos")
        let decisions=nodes.compactMap{$0["choices"] as? [Row]}
        let events=nodes.filter{$0["triggers"] != nil}
        try expect(events.count==11 && decisions.count==10,"eventos y dilemas")
        for event in events {
            let conditions=event["conditions"] as? [Row] ?? []
            try expect(conditions.first?["scenario"] as? String==guid,"ámbito")
        }
        try expect((decisions[0].first?["conditions"] as? [Row])?.count==1 &&
                   (events[1]["conditions"] as? [Row])?.count==2,"T10 · saldo y respuesta")
        try expect(decisions[1].count==1 && (decisions[1].first?["effects"] as? [Row])?.isEmpty==true,"T12")
        try expect(rows[4]["copy"] as? String=="68c324709a4bf6b84b4df1857d5f1a6e" &&
                   (nodes[4]["ignored"] as? [Row])?.isEmpty==true && decisions[2].count==2,"T13")
        try expect((events[4]["triggers"] as? [Row])?.count==3,"T15")
        let cases=(events[6]["effects"] as? [Row])?.first?["cases"] as? [Row]
        try expect(cases?.count==2 && (cases?.first?["conditions"] as? [Row])?.count==2,"T16")
        let raw=String(decoding:data,as:UTF8.self)
        try expect(!raw.contains("FrostpunkEndGameEffect") && !raw.contains("GameEndingStarted"),"final heredado")
        for key in ["BuildingActivationEventTrigger","AddUnlockEffect","SetSnowfallEffect","AverageCitizenHopeExpression"] {
            try expect(raw.contains("Frostpunk"+key),key)
        }
        var invalid=items
        invalid[0].episode.prerequisite=invalid[2].id
        try expect((try? validate(invalid,chapters:[]))==nil,"referencia futura")
        invalid=items;invalid[5].second=invalid[5].episode.resource
        try expect((try? validate(invalid,chapters:[]))==nil,"objetivo repetido")
        invalid=items;invalid[4].episode.day=999
        try expect((try? validate(invalid,chapters:[]))==nil,"fecha fuera del calendario")
    }
}
