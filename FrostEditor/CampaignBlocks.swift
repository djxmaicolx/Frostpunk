import Foundation

// Only modified fields belong to the canvas. Report conflicts with edits made in the guide.
extension CampaignDraft {
    static func choices(_ key:String,studio:Studio)->[(String,String)] {
        switch key {
        case "PROFILE":return [("resources","Provisiones"),("population","Población"),("weather","Clima")]
        case "SCENE":return CampaignBase.scenes.map { id in
            (id,studio.engine.maps.first(where:{$0.id==id})?.name("Endurance") ?? id)
        }
        case "VISIT":return WorldEdits.names.enumerated().map{(String($0.offset),$0.element)}
        case "EPISODE":return (studio.extra.campaign?.chapters ?? []).enumerated().map{($0.element.id.uuidString,"\($0.offset+1) · "+$0.element.title)}
        case "UNIT":return [("day","Día"),("hour","Hora"),("minute","Minuto")]
        case "STOCK":return CampaignEpisode.amounts.keys.sorted().map{($0,$0)}
        case "TEXT":return [("title","Título"),("message","Relato"),("accept","Respuesta 1"),("decline","Respuesta 2")]
        case "STATE":return [("on","Sí"),("off","No")]
        default:return []
        }
    }
    mutating func program(_ commands:[FBCommand],previous:[BlockProperty]) throws -> [BlockProperty] {
        let root="campaign/"
        var values:Row=["weather":weather,"population":population,"resources":resources]
        if site {values["materials"]=materials; values["upkeep"]=upkeep; values["parents"]=world.parents}
        for e in chapters {
            let uid=e.id.uuidString+"/"
            for (key,value) in ["day":e.day,"hour":e.hour,"minute":e.minute,"delta":e.delta] {values[uid+key]=value}
            for (key,value) in ["resource":e.resource,"title":e.title,"message":e.message,"accept":e.accept,"decline":e.decline] {values[uid+key]=value}
        }
        for item in previous {
            guard item.id==root+owner,values[item.key] != nil else {throw FBError("La campaña o el evento cambió. Desvincula el programa antes de continuar.")}
            try item.restore(&values)
        }
        var changes=[BlockProperty]()
        for command in commands {
            let fields=command.fields
            func write(_ key:String,_ value:Any) throws {
                guard values[key] != nil else {throw FBError("Elige un destino de esta campaña.")}
                try BlockProperty.write(value,id:root+owner,key:key,to:&values,changes:&changes)
            }
            func number(_ range:ClosedRange<Int>) throws -> Int {
                guard let raw=fields["VALUE"],let value=Int(raw),range.contains(value) else {throw FBError("Escribe un entero entre \(range.lowerBound) y \(range.upperBound).")}
                return value
            }
            func episode() throws -> String {
                guard let uid=fields["EPISODE"],chapters.contains(where:{$0.id.uuidString==uid}) else {throw FBError("Elige un evento creado en Guía.")}
                return uid+"/"
            }
            switch command.type {
            case "ff_campaign_profile":
                guard let key=fields["PROFILE"],["weather","population","resources"].contains(key),let scene=fields["SCENE"],Self.bases[scene] != nil else {throw FBError("Selecciona un perfil de escenario.")}
                try write(key,scene)
            case "ff_campaign_materials" where site:try write("materials",ProjectTreeBlocks.flag(fields))
            case "ff_campaign_upkeep" where site:try write("upkeep",number(0...100))
            case "ff_campaign_route" where site:
                guard let index=Int(fields["VISIT"] ?? ""),WorldEdits.names.indices.contains(index),let parents=values["parents"] as? [Int] else {throw FBError("Selecciona el primer lugar de la ruta.")}
                var updated=world;updated.parents=parents;updated.start(at:index)
                try updated.validate()
                try write("parents",updated.parents)
            case "ff_campaign_date":
                guard let unit=fields["UNIT"],let range=["day":1...999,"hour":0...23,"minute":0...59][unit] else {throw FBError("Elige el día, hora o minuto.")}
                try write(episode()+unit,number(range))
            case "ff_campaign_reward":
                guard let key=fields["STOCK"],CampaignEpisode.amounts[key] != nil else {throw FBError("Elige el recurso de la primera respuesta.")}
                try write(episode()+"resource",key)
                try write(episode()+"delta",number(-9999...9999))
            case "ff_campaign_text":
                guard let key=fields["TEXT"],["title","message","accept","decline"].contains(key),
                      let text=fields["VALUE"],!text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
                      text.count<=2048,!text.contains("\0") else {throw FBError("Escribe un texto para la historia.")}
                try write(episode()+key,text)
            default:throw FBError("Este bloque requiere la variante de Site113.")
            }
        }
        let invalid=FBError("Datos de campaña incompatibles. Desvincula el lienzo.")
        guard let weather=values["weather"] as? String,let population=values["population"] as? String,let resources=values["resources"] as? String else {throw invalid}
        self.weather=weather;self.population=population;self.resources=resources
        if site {
            guard let materials=values["materials"] as? Bool,let upkeep=values["upkeep"] as? Int,let parents=values["parents"] as? [Int] else {throw invalid}
            self.materials=materials;self.upkeep=upkeep;world.parents=parents
            if !world.isTree {throw invalid}
        }
        for i in chapters.indices {
            let uid=chapters[i].id.uuidString+"/"
            guard let day=values[uid+"day"] as? Int,let hour=values[uid+"hour"] as? Int,let minute=values[uid+"minute"] as? Int,
                  let delta=values[uid+"delta"] as? Int,let resource=values[uid+"resource"] as? String,
                  let title=values[uid+"title"] as? String,let body=values[uid+"message"] as? String,
                  let accept=values[uid+"accept"] as? String,let decline=values[uid+"decline"] as? String else {throw invalid}
            chapters[i].day=day;chapters[i].hour=hour;chapters[i].minute=minute
            chapters[i].delta=delta;chapters[i].resource=resource;chapters[i].title=title;chapters[i].message=body
            chapters[i].accept=accept;chapters[i].decline=decline
        }
        return changes
    }
}
