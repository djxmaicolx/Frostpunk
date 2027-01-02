import Foundation

enum ChecksCampaignWorld {
    static func sameTrees(_ left:[[String:Any]],_ right:[[String:Any]]) throws -> Bool {
        let expected = try JSONSerialization.data(withJSONObject:left,options:[.sortedKeys])
        return try JSONSerialization.data(withJSONObject:right,options:[.sortedKeys]) == expected
    }

    static func run(_ source: Data, current:Bool = false) throws {
        typealias Row = [String:Any]
        guard let original = try JSONSerialization.jsonObject(with:source) as? Row else { throw Problem("Falta Site113.") }
        var doc = original
        try WorldEdits().apply(to:&doc)
        guard NSDictionary(dictionary:original) == NSDictionary(dictionary:doc) else { throw Problem("Cambio sin editar el mapa.") }

        var edits = WorldEdits()
        edits.points[0].swapAt(0,5)
        edits.points[1].swapAt(1,2)
        edits.coordinates = [[-5700,8925],[-7500,8420]]
        edits.start(at:1)
        edits.parents[3] = 0
        let saved = try JSONDecoder().decode(WorldEdits.self,from:JSONEncoder().encode(edits))
        guard edits == saved else { throw Problem("No se recuperaron los siete lugares.") }
        try saved.apply(to:&doc)
        let data = try JSONSerialization.data(withJSONObject:doc,options:[.sortedKeys])
        guard let reopened = try JSONSerialization.jsonObject(with:data) as? Row,
              let world = reopened["worldmap"] as? Row, let random = world["randomization"] as? Row,
              let added = random["addedPoints"] as? [Row], let variants = random["variants"] as? [Row],
              let trees = reopened["trees"] as? [Row], variants.count == 2,
              let templates = original["templates"] as? [Row],
              NSArray(array:templates).isEqual(to:reopened["templates"] as? [Row] ?? []),
              let baseWorld = original["worldmap"] as? Row, let baseRandom = baseWorld["randomization"] as? Row,
              let fixed = baseRandom["addedPoints"] as? [Row], let baseVariants = baseRandom["variants"] as? [Row],
              added.count == (current ? 18:14), try sameTrees(Array(added.dropFirst(2)),Array(fixed.dropFirst(2))),
              added[0]["x"] as? Int == -5700, added[1]["z"] as? Int == 8420
        else { throw Problem("Faltan coordenadas o variantes del mapa.") }
        for v in 0...1 {
            guard let slots = variants[v]["slots"] as? [Row],
                  let initial = baseVariants[v]["slots"] as? [Row], slots.count == (current ? 16:13),
                  try sameTrees(Array(slots.dropFirst(7)),Array(initial.dropFirst(7))),
                  slots.prefix(7).compactMap({$0["point"] as? Int}) == edits.points[v] else { throw Problem("Intercambio de puntos incorrecto.") }
            for i in edits.parents.indices {
                let targets = edits.parents.indices.filter { edits.parents[$0] == i }.map { edits.points[v][$0] }
                guard slots[i]["initiallyRevealed"] as? Bool == (i == 1),
                      slots[i]["revealsPoints"] as? [Int] == targets else { throw Problem("Conexión de mapa incorrecta.") }
            }
        }
        func unchanged(_ rows:[Row]) -> [Row] {
            rows.filter { row in
                let name = (row["set"] as? Row)?["name"] as? String ?? ""
                return !name.hasPrefix("Site113_Visit")
            }
        }
        guard let sourceTrees = original["trees"] as? [Row],
              let editedTrees = doc["trees"] as? [Row],
              NSArray(array:unchanged(sourceTrees)).isEqual(to:unchanged(editedTrees)),
              try sameTrees(unchanged(sourceTrees),unchanged(trees)) else {
            throw Problem("Cambió un evento, dilema o investigación ajeno a la ruta francesa.")
        }
        let visits = trees.compactMap { $0["set"] as? Row }
        guard let rail = visits.first(where: { $0["name"] as? String == "Site113_VisitRails" }),
              let actions = rail["effects"] as? [Row], let cases = actions.first?["cases"] as? [Row],
              let branch = cases.first?["effects"] as? [Row], branch.count == 2,
              let selector = branch[1]["selector"] as? Row,
              let plateau = visits.first(where:{ $0["name"] as? String == "Site113_VisitPlateau" }),
              let conditions = plateau["conditions"] as? [Row],
              let destination = selector["site_type"] as? String, destination == conditions.last?["template"] as? String
        else { throw Problem("El evento de llegada no descubre la nueva ruta.") }

        func reject(_ action: (inout WorldEdits) -> Void) throws {
            var broken = edits, copy = original
            action(&broken)
            do { try broken.apply(to:&copy) }
            catch {
                guard NSDictionary(dictionary:copy) == NSDictionary(dictionary:original) else { throw Problem("Cambio parcial de campaña.") }
                return
            }
            throw Problem("Se aceptó una ruta incompatible.")
        }
        try reject { $0.points[0][0] = 63 }
        try reject { $0.points[1][0] = $0.points[1][2] }
        try reject { $0.parents[0] = 3 }
        try reject { $0.parents[2] = -1 }
        try reject { $0.parents = [] }
        try reject { $0.coordinates[1] = [Int.max,0] }
        try reject { $0.coordinates[0] = [-2750,7350] }
        if current {
            var trade=WorldEdits(), campaign=original
            trade.shipments=["Site113_TradeDispatchStation":35,"Site113_TradeDispatchStore":75,
                             "Site113_TradeDispatchTerminal":21]
            try trade.apply(to:&campaign)
            guard let source=original["localization"] as? [String:[String:String]],
                  let languages=campaign["localization"] as? [String:[String:String]],
                  languages.keys==source.keys, languages["93d6426a"] != nil, languages["781880b4"] != nil else {
                throw Problem("Falta un idioma del comercio.")
            }
            for strings in languages.values {
                func quantities(_ key:String)->[Int] {
                    (strings["Site113/"+key] ?? "").matches(of:#/\b[0-9]+\b/#).compactMap{Int($0.output)}
                }
                guard strings["Site113/Trade/Station/Title"]?.hasPrefix("|#if Site113FrenchPact|")==true,
                      quantities("Trade/Station/Title")==[53,35],
                      quantities("Economy/PactPlus")==[53,113,32],
                      quantities("Economy/IndependentPlus")==[35,75,21],
                      quantities("Trade/Terminal/Title")==[32,21],
                      quantities("Trade/Terminal/Description")==[25,50,32,24,25,25,50,21,24] else {
                    throw Problem("Se perdió una cantidad, cuota o plazo al editar los pedidos.")
                }
            }
            try reject { $0.shipments = ["Site113_TradeDispatchTerminal":0] }
            try reject { $0.coordinates[0] = [-2350,1400] }
            try reject { $0.coordinates[1] = [-4500,4700] }
        }
        var legacy = original
        var rows = original["trees"] as! [Row]
        let index = rows.firstIndex { ($0["set"] as? Row)?["name"] as? String == "Site113_VisitRails" }!
        var visit = rows[index]["set"] as! Row
        visit["triggers"] = [["kind":"FrostpunkExpeditionDestinationReachedEventTrigger"]]
        rows[index]["set"] = visit
        legacy["trees"] = rows
        guard (try? edits.apply(to:&legacy)) == nil else { throw Problem("Se aceptó una llegada sin el lugar como sujeto.") }
        var missing = original
        missing["trees"] = [Row]()
        guard (try? edits.apply(to:&missing)) == nil else { throw Problem("Ruta creada sin eventos de llegada.") }
        print("CAMPAIGN_WORLD_OK · 2 variantes · 7 paradas · 6 puestos · 2 coordenadas · eventos sincronizados")
    }
}
