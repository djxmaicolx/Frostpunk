import Foundation

enum ChecksCampaignBase {
    private static let dreadnought = "e08c51c49b50198e13420fa7a7804a4a"
    private static let station = "bc7e5aaf42593cb4c74dcf4745eab327"

    static func prepareWinterhome(_ draft:inout CampaignDraft) throws {
        guard let sites = LandVisit.sites[draft.scene], sites.count == 26,
              sites.contains(dreadnought), sites.contains(station) else {
            throw Problem("Invernia · faltan los destinos de la variante activa")
        }
        draft.weather = draft.scene
        draft.population = draft.scene
        draft.resources = draft.scene
        let meeting = LandVisit.Meeting(title:"El acorazado",message:"Quedan provisiones junto al casco.",
                                        accept:"Recogerlas",decline:"Volver",delta:2,illustration:"scout")
        draft.world.save(LandVisit(encounter:meeting,reveals:[station]),at:dreadnought)
    }

    static func checkWinterhome(_ data:Data?) throws {
        typealias Row = [String:Any]
        guard let data, let recipe = try JSONSerialization.jsonObject(with:data) as? Row,
              let world = recipe["worldmap"] as? Row,
              let named = world["variations"] as? [String:[String:String]],
              named["Winterhome"]?["name"]?.hasSuffix("_V3") == true,
              let scenario = recipe["scenario"] as? Row, let fields = scenario["fields"] as? Row,
              fields["weather"] as? [String] == ["24b1241a42435cae4645bacef5421027"],
              fields["populations"] as? [String] == ["f872e20d320b7495e6419a9744e7278f"],
              fields["resources"] as? [String] == ["29975bc7cfa42ca6a64e397825b88b54"],
              let trees = recipe["trees"] as? [Row] else {
            throw Problem("Invernia · variantes o perfiles incorrectos al reabrir el proyecto")
        }
        let triggers = trees.compactMap { ($0["set"] as? Row)?["triggers"] as? [Row] }.flatMap { $0 }
        guard triggers.contains(where:{ $0["kind"] as? String == "FrostpunkExpeditionSiteStateChangedEventTrigger" &&
                                         $0["template"] as? String == dreadnought }) else {
            throw Problem("Invernia · falta la visita al acorazado en la receta")
        }
    }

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
        try require(scenes.count == 6 && Set(scenes) == Set(CampaignDraft.bases.keys),"bases y perfiles disponibles")
        var identifiers = Set<String>(), prefixes = Set<String>()
        for scene in scenes {
            try require(CampaignBase.usesNamedVariations(scene) == (scene == "f3b88360"),"aviso de compatibilidad")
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
                      let tech = doc["technology"] as? [String:String], let group = doc["group"] as? [String:String],
                      let edited = renamed["scenario"] as? [String:Any], let editedGroup = renamed["group"] as? [String:String],
                      let id = scenario["id"] as? String, let groupID = group["id"] else {
                    throw Problem("FrostCampaign/1 · documento incompleto")
                }
                try require(edited["id"] as? String == id && editedGroup["id"] == groupID &&
                            edited["displayName"] as? String == "Otro título" && editedGroup["label"] == "Otro grupo",
                            "edición de texto sin perder la identidad")
                try require(identifiers.insert(groupID).inserted && city["baseScene"] == scene,"grupo y ciudad")
                let variants:[[String:String]]
                if scene == "f3b88360" {
                    let names = ["Random A","Random B","Winterhome"]
                    guard scenario["baseScenario"] as? String == "WINTERHOME",
                          world["baseScene"] as? String == "56ff6540",
                          let named = world["variations"] as? [String:[String:String]],
                          Set(named.keys) == Set(names), let token = world["name"] as? String else {
                        throw Problem("FrostCampaign/1 · Invernia debe declarar las tres variantes por nombre")
                    }
                    variants = names.compactMap { named[$0] }
                    try require(variants.compactMap { $0["name"] } == (1...3).map { token + "_V" + String($0) },
                                "Invernia debe usar la tercera variante de Tierrahelada")
                } else {
                    guard let indexed = world["variations"] as? [[String:String]],
                          indexed.count == (scene == "5c086a66" ? 1 : 2) else {
                        throw Problem("FrostCampaign/1 · debe mantenerse el formato de las bases anteriores")
                    }
                    variants = indexed
                }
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
