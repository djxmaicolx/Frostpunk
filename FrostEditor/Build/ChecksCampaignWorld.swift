import Foundation

enum ChecksCampaignWorld {
    static func run(_ source: Data) throws {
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
              added.count == 2, added[0]["x"] as? Int == -5700, added[1]["z"] as? Int == 8420
        else { throw Problem("Faltan coordenadas o variantes del mapa.") }
        for v in 0...1 {
            guard let slots = variants[v]["slots"] as? [Row],
                  slots.compactMap({$0["point"] as? Int}) == edits.points[v] else { throw Problem("Intercambio de puntos incorrecto.") }
            for i in slots.indices {
                let targets = edits.parents.indices.filter { edits.parents[$0] == i }.map { edits.points[v][$0] }
                guard slots[i]["initiallyRevealed"] as? Bool == (i == 1),
                      slots[i]["revealsPoints"] as? [Int] == targets else { throw Problem("Conexión de mapa incorrecta.") }
            }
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
        var missing = original
        missing["trees"] = [Row]()
        guard (try? edits.apply(to:&missing)) == nil else { throw Problem("Ruta creada sin eventos de llegada.") }
        print("CAMPAIGN_WORLD_OK · 2 variantes · 7 destinos · 2 coordenadas · eventos sincronizados")
    }
}
