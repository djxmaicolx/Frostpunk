import Foundation

@MainActor enum ChecksCampaignProgression {
    typealias Row=[String:Any]

    static func prepare(_ s:Studio,_ index:Int) throws {
        guard ["paso_2","otro"].allSatisfy(CampaignBase.validID),
              !["con","nul","aux","com1","Luz","el_ultimo_otono_whatif"].contains(where:CampaignBase.validID) else {throw Problem("ID reservado")}
        guard let tree=ProjectTreeBlocks.shared.campaignTrees[s.rules.scenario],
              let key=tree.roster.first(where:{(2...5).contains(tree.affected($0,restoring:false).count)}) else {
            throw Problem("Falta el árbol de la base")
        }
        let branch=tree.affected(key,restoring:false)
        guard branch.allSatisfy({tree.affected($0,restoring:true).contains(key)}) else {throw Problem("Deshacer una rama")}
        var tech=Row(),book=Row()
        func reject(_ edit:CampaignProgression,_ laws:Set<String>=[],_ start:Set<String>=[]) throws {
            do {try tree.apply(edit,laws:laws,researched:start,tech:&tech,book:&book)}
            catch {return}
            throw Problem("Se aceptó un árbol incoherente")
        }
        try tree.apply(CampaignProgression(),laws:[],researched:Set(s.rules.researched),tech:&tech,book:&book)
        guard tech.isEmpty,book.isEmpty else {throw Problem("Cambio de progresión por defecto")}
        try reject(CampaignProgression(omitted:[key]))
        try reject(CampaignProgression(omitted:branch),[],[key])
        try reject(CampaignProgression(omitted:Set(tree.roster)))
        try reject(CampaignProgression(blocked:["unknown"]))
        guard let group=Dictionary(grouping:tree.exclusions.keys,by:{tree.exclusions[$0]!}).values.first(where:{$0.count>1}) else {throw Problem("Faltan alternativas de ley")}
        try reject(CampaignProgression(blocked:[]),Set(group.prefix(2)))
        try reject(CampaignProgression(blocked:[group[0]]),[group[0]])
        if index==0 {s.extra.campaign?.progression=CampaignProgression(omitted:branch,blocked:[group.first(where:{$0 != s.extra.campaign?.laws.first})!])}
        if index==3 {
            guard tree.signed.count==5 else {throw Problem("Leyes heredadas de Invernia")}
            s.extra.campaign?.progression=CampaignProgression(explicitStart:true)
        }
        if index==4 {
            guard tree.locked.count==49 else {throw Problem("Bloqueos heredados del Otoño")}
            s.extra.campaign?.progression=CampaignProgression(blocked:tree.locked.subtracting(tree.locked.prefix(1)))
        }
    }

    static func check(_ input:Data?,_ s:Studio,_ index:Int) throws {
        guard let input,let doc=try JSONSerialization.jsonObject(with:input) as? Row,
              let tech=doc["technology"] as? Row,let scenario=doc["scenario"] as? Row,
              let laws=scenario["laws"] as? Row, let tree=ProjectTreeBlocks.shared.campaignTrees[s.rules.scenario] else {throw Problem("Falta el perfil exportado")}
        let changes=s.extra.campaign?.progression
        if let hidden=changes?.omitted,!hidden.isEmpty {
            guard tech["extraTechs"] as? [String]==tree.roster.filter({!hidden.contains($0)}) else {throw Problem("Rama o secuencia incorrecta")}
        } else if tech["extraTechs"] != nil {throw Problem("El árbol heredado cambió")}
        guard tech["starting"]==nil,laws["locked"] as? [String]==changes?.blocked?.sorted(),
              (laws["starting"] as? [String])?.count==(index==0 ? 1 : (index==3 ? 0:nil)) else {throw Problem("Se perdieron o regalaron avances")}
        print("CAMPAIGN_PROGRESSION_OK",index,tree.roster.count,tree.signed.count,tree.locked.count)
    }
}
