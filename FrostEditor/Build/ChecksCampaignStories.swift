import Foundation

enum ChecksCampaignStories {
    static func run(_ source:Data) throws {
        typealias Row = StoryEdits.Row
        var doc = try JSONSerialization.jsonObject(with:source) as! Row
        let base = doc
        try StoryEdits().apply(to:&doc)
        guard NSDictionary(dictionary:doc).isEqual(to:base) else { throw Problem("Se modificó el relato al abrirlo.") }
        let trees = doc["trees"] as! [Row], hooks = doc["scenarioHooks"] as! [Row]
        let choices = trees.compactMap { $0["set"] as? Row }.flatMap { $0["choices"] as? [Row] ?? [] }
        let rewards = choices.filter { StoryEdits.reward($0) != nil }
        let requirements = choices.filter { StoryEdits.requirement($0) != nil }
        guard let decision = CampaignDecision(hooks), rewards.count == 8, requirements.count == 5,
              choices.count == 26, hooks.filter({ $0["mode"] as? String == "replace_choice" }).count == 7 else {
            throw Problem("La estructura de los dilemas ha cambiado.")
        }
        for mask in 0..<64 {
            let done = Set(decision.phases.enumerated().filter { mask & (1 << $0.offset) != 0 }.map(\.element))
            let expected = mask == 63 ? "c3645b44ffbe5ae1900033f357dc2f97":"f15b8fe22cbb5550adce81bb0e340b53"
            guard decision.outcome(done) == expected else { throw Problem("Decisión incorrecta en la fase de obra.") }
        }
        var changes = StoryEdits()
        let key = "Site113/Train/Description"
        let report = hooks.first(where:{ $0["mode"] as? String == "replace_choice" })!["choice"] as! Row
        changes.texts[(report["id"] as! String) + "/text"] = "Entregar informe"
        changes.texts["93d6426a/" + key] = "Prueba de expedición"
        changes.texts[decision.success + "/display"] = "Regreso"
        for c in rewards { changes.rewards[c["id"] as! String] = 3 }
        for c in requirements { changes.freeChoices.insert(c["id"] as! String) }
        let saved = try JSONDecoder().decode(StoryEdits.self,from:JSONEncoder().encode(changes))
        try saved.apply(to:&doc)
        let next = doc["trees"] as! [Row]
        let captions = next.compactMap { $0["set"] as? Row }.flatMap { $0["choices"] as? [Row] ?? [] }
        let loc = doc["localization"] as! [String:[String:String]]
        let updated = doc["scenarioHooks"] as! [Row]
        let success = next.first(where:{ $0["id"] as? String == decision.success })!["set"] as! Row
        let newButton = updated.first(where:{ $0["mode"] as? String == "replace_choice" })!["choice"] as! Row
        guard saved == changes, captions.filter({ StoryEdits.reward($0)?.0 == 3 }).count == 8,
              captions.allSatisfy({ StoryEdits.requirement($0) == nil }),
              loc["93d6426a"]?[key] == "Prueba de expedición", loc["781880b4"]?[key] != "Prueba de expedición",
              (success["display"] as? [String:String])?["$text"] == "Regreso",
              (newButton["text"] as? [String:String])?["$text"] == "Entregar informe" else {
            throw Problem("No se guardaron los cambios del relato.")
        }
        for invalid in [0,1,2] {
            var bad = StoryEdits(), copy = base
            if invalid == 0 { bad.texts[decision.success + "/display"] = String(repeating:"A",count:8193) }
            if invalid == 1 { bad.freeChoices.insert(decision.success) }
            if invalid == 2 { bad.rewards[rewards[0]["id"] as! String] = -1 }
            do { try bad.apply(to:&copy) } catch {
                guard NSDictionary(dictionary:copy).isEqual(to:base) else { throw Problem("Aplicación parcial.") }
                continue
            }
            throw Problem("Cambio de campaña inválido aceptado.")
        }
        print("CAMPAIGN_STORIES_OK · 64 decisiones · 8 recompensas · 5 requisitos")
    }
}
