import Foundation

enum ChecksCampaignBase {
    static func run() throws {
        func require(_ value:Bool,_ what:String) throws {
            if !value { throw Problem("FrostCampaign/1 · " + what) }
        }
        func build(_ scene:String,_ owner:String = "prueba",_ title:String = "Expedición",
                   _ group:String = "Campañas",_ summary:String = "Descripción") throws -> [String:Any] {
            try CampaignBase.make(scene:scene,owner:owner,title:title,summary:summary,group:group)
        }
        func reject(_ action:() throws -> [String:Any]) throws {
            do { _ = try action() } catch is Problem { return }
            throw Problem("FrostCampaign/1 · se aceptó una campaña incoherente")
        }
        let scenes = CampaignBase.scenes
        try require(scenes.count == 5 && Set(scenes).count == scenes.count,"bases disponibles")
        var identifiers = Set<String>(), prefixes = Set<String>()
        for scene in scenes {
            for owner in ["prueba", "prueba_2"] {
                let doc = try build(scene,owner)
                let bytes = try JSONSerialization.data(withJSONObject:doc,options:.sortedKeys)
                let repeated = try JSONSerialization.data(withJSONObject:build(scene,owner),options:.sortedKeys)
                try require(bytes == repeated,"generación determinista")
                let renamed = try build(scene,owner,"Otro título","Otro grupo","Otra descripción")
                guard doc["schema"] as? String == "FrostCampaign/1", doc["id"] as? String == owner,
                      let scenario = doc["scenario"] as? [String:Any],
                      let laws = scenario["laws"] as? [String:String], let buildings = scenario["buildings"] as? [String:String],
                      let city = doc["city"] as? [String:String], let world = doc["worldmap"] as? [String:Any],
                      let variants = world["variations"] as? [[String:String]], !variants.isEmpty,
                      let tech = doc["technology"] as? [String:String], let group = doc["group"] as? [String:String],
                      let edited = renamed["scenario"] as? [String:Any], let editedGroup = renamed["group"] as? [String:String],
                      let id = scenario["id"] as? String, let groupID = group["id"] else {
                    throw Problem("FrostCampaign/1 · documento incompleto")
                }
                try require(edited["id"] as? String == id && editedGroup["id"] == groupID &&
                            edited["displayName"] as? String == "Otro título" && editedGroup["label"] == "Otro grupo",
                            "edición de texto sin perder la identidad")
                try require(identifiers.insert(groupID).inserted && city["baseScene"] == scene,"grupo y ciudad")
                let ids = [id,laws["id"],buildings["id"],city["id"],world["id"] as? String,
                           tech["techSetId"],tech["setupId"]] + variants.map { $0["id"] }
                for value in ids {
                    guard let key = value, key.count == 32, key.allSatisfy({ $0.isHexDigit }),
                          identifiers.insert(key).inserted else { throw Problem("FrostCampaign/1 · GUID ausente o compartido") }
                }
                for map in [city as [String:Any],world] {
                    guard let path = map["sceneName"] as? String, let prefix = map["vfsPrefix"] as? String,
                          path.lowercased() == prefix, prefixes.insert(prefix).inserted else {
                        throw Problem("FrostCampaign/1 · ruta de escena incoherente")
                    }
                    for key in ["baseScene","baseGi","baseOpt","baseReslist"] {
                        let ref = map[key] as? String ?? ""
                        try require(ref.count == 8 && ref.allSatisfy({ $0.isHexDigit }),"referencia de escena")
                    }
                }
            }
        }
        try reject { try build("ffffffff") }
        try reject { try build("f3b88360") }
        for owner in ["../prueba","el_ultimo_otono_whatif","",String(repeating:"x",count:65)] {
            try reject { try build("13c36b98",owner) }
        }
        for group in ["Principales","   ","A\nB",String(repeating:"á",count:32)] {
            try reject { try build("13c36b98","prueba","Título",group) }
        }
        try reject { try build("13c36b98","prueba"," ") }
        try reject { try build("13c36b98","prueba","Título","Grupo"," ") }
    }
}
