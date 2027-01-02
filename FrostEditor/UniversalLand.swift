import Foundation

struct LandVisit: Codable, Equatable {
    var id = UUID()
    var encounter: Meeting?
    var reveals = [String]()

    struct Meeting: Codable, Equatable {
        var title = "", message = "", accept = "", decline = ""
        var resource = "Madera", delta = 0
        var illustration:String?
        var subtitle:String?
    }

    private static let maps = [
        "13c36b98":"bc862bc3dc8b95ae614945068c33a9ff",
        "06a7bdeb":"e62f2e9e23e29e9ddb4b8e39013e3060",
        "814a3248":"e56253859755dc8b364092403628c7ef",
        "f3b88360":"65c68309e17c29b88344c6a8c099f2fb",
        "0d8ed6c5":"8775b37a17ec338db147a13637968a0a",
        "5c086a66":"becd53022676069556427d32ab2e2ab8"
    ]
    static let sites: [String:[String]] = maps.mapValues { world in
        let index = OriginalRecord.index
        guard let source = index[world], source.kind == "scenarios · worlds" else { return [] }
        var shared: Set<String>?
        for edge in source.edges where edge.count == 3 && edge[0] == "World map scene variations" {
            guard let setup = index[edge[2]] else { return [] }
            var sites = Set<String>()
            for ref in setup.edges where ref.count == 3 && ref[1] == "tables" {
                guard let table = index[ref[2]], table.kind == "scenarios · randomization" else { return [] }
                for entry in table.edges where entry.count == 3 && entry[1] == "templates" {
                    let key = entry[2]
                    if index[key]?.edges.contains(where:{ $0.count == 3 && $0[0] == "ExpeditionSite" && $0[1] == "Randomization tags" }) == true {
                        sites.insert(key)
                    }
                }
            }
            shared = shared?.intersection(sites) ?? sites
        }
        return (shared ?? []).sorted { name($0) < name($1) }
    }

    static func name(_ key:String) -> String {
        let title = OriginalRecord.index[key]?.name.replacingOccurrences(of:"_",with:" ") ?? ""
        return title + " · " + key.prefix(6)
    }

    func nodes(_ source:String, _ guid:String, _ base:InitialRules) throws -> [[String:Any]] {
        typealias Row = [String:Any]
        var chapter = CampaignEpisode()
        chapter.id = id
        if let m = encounter {
            guard (0...9999).contains(m.delta) else { throw Problem("La recompensa debe ser de 0 a 9999 unidades.") }
            chapter.title = m.title
            chapter.message = m.message
            chapter.accept = m.accept
            chapter.decline = m.decline
            chapter.resource = m.resource
            chapter.delta = m.delta
        }
        var pair = try chapter.nodes(guid,base)
        guard pair.count == 2, pair[1]["type"] as? String == "event",
              let eid = pair[1]["id"] as? String, var row = pair[1]["set"] as? Row,
              var conditions = row["conditions"] as? [Row], let decision = row["effects"] as? [Row] else {
            throw Problem("El evento de llegada no tiene la estructura esperada.")
        }
        if let encounter,var panel=pair[0]["set"] as? Row {
            if let key=encounter.illustration {
                guard let texture=UniversalStory.images[key] else {throw Problem("Ilustración desconocida")}
                panel["foreground"]=["texture":texture,"index":["x":0,"y":0],"count":["x":1,"y":1]] as Row
            }
            if let subtitle=encounter.subtitle {
                guard subtitle.count<=512 else {throw Problem("Subtítulo demasiado largo")}
                panel["subtitle"]=["$text":subtitle]
            }
            pair[0]["set"]=panel
        }
        var event = pair[1]
        let flag = "Land_" + eid.prefix(24)
        let trigger: Row = ["kind":"FrostpunkExpeditionSiteStateChangedEventTrigger",
                            "id":String(digest(Data((eid+"visit").utf8)).prefix(32)), "template":source, "change":1]
        conditions.append(["kind":"FrostpunkEntityTemplateCheckExpression","template":source,"negate":false])
        let unseen: Row = ["kind":"IntegerComparisonExpression","comparison":0,
            "left":["kind":"FrostpunkVariableValueIntegerExpression","is_global":true,"variable":flag] as Row,
            "right":["kind":"ConstantIntegerExpression","value":0] as Row]
        var actions: [Row] = [["kind":"FrostpunkSetVariableEffect","is_global":true,"variable":flag,"operator":0,
                               "value":["kind":"ConstantIntegerExpression","value":1] as Row]]
        for target in reveals {
            actions.append(["kind":"FrostpunkSelectEffect",
                            "selector":["kind":"FrostpunkExpeditionSitesSelector","site_type":target],
                            "conditions":[] as [Row],"probability":NSNull(),"max_count":NSNull(),"max_fraction":NSNull(),
                            "effects":[["kind":"FrostpunkRevealWorldMapEntityEffect"]]])
        }
        if encounter != nil { actions += decision }
        let branch: Row = ["name":"Yes","conditions":[unseen],"effects":actions]
        row["conditions"] = conditions
        row["triggers"] = [trigger]
        row["effects"] = [["kind":"FrostpunkSwitchEffect","cases":[branch]] as Row]
        event["set"] = row
        return encounter == nil ? [event] : [pair[0],event]
    }
}

extension WorldEdits {
    var derivedOnly: Bool {
        var copy = self
        copy.journeys = nil
        return copy == WorldEdits()
    }

    mutating func save(_ visit:LandVisit, at source:String) {
        var edited = journeys ?? [:]
        edited[source] = visit.encounter == nil && visit.reveals.isEmpty ? nil : visit
        journeys = edited.isEmpty ? nil : edited
    }

    func applyVisits(scene:String, guid:String, base:InitialRules, to doc:inout [String:Any]) throws {
        guard let journeys, !journeys.isEmpty else { return }
        let allowed = Set(LandVisit.sites[scene] ?? [])
        guard derivedOnly, Set(journeys.keys).isSubset(of:allowed),
              Set(journeys.values.map(\.id)).count == journeys.count else {
            throw Problem("Revisa los lugares de la campaña y sus identificadores.")
        }
        var active = Set<String>(), finished = Set<String>()
        func check(_ key:String) throws {
            guard !finished.contains(key), let item = journeys[key] else { return }
            let targets = Set(item.reveals)
            guard active.insert(key).inserted, targets.isSubset(of:allowed), targets.count == item.reveals.count,
                  item.encounter != nil || !targets.isEmpty else {
                throw Problem("Revisa los destinos. Evita ciclos y lugares repetidos o ajenos al mapa.")
            }
            for child in targets { try check(child) }
            active.remove(key)
            finished.insert(key)
        }
        var trees = doc["trees"] as? [[String:Any]] ?? []
        for source in journeys.keys.sorted() {
            try check(source)
            if let visit = journeys[source] { trees += try visit.nodes(source,guid,base) }
        }
        doc["trees"] = trees
    }
}
