import Foundation

enum ChecksCampaignStories {
    static func run(_ source:Data,current:Bool = false) throws {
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
              choices.count == (current ? 62:47), hooks.filter({ $0["mode"] as? String == "replace_choice" }).count == (current ? 8:7) else {
            throw Problem("La estructura de los dilemas ha cambiado.")
        }
        let names = trees.compactMap { ($0["set"] as? Row)?["name"] as? String }
        func epilogue(_ english:Bool) throws -> String {
            let entries=try StoryIndex(source,english:english).entries
            let answer=entries.flatMap(\.choices).first(where:{ $0["name"] as? String == "FrenchEpilogueDone" })
            return StoryIndex.string(answer?["text"])
        }
        guard names.contains("Site113_ReadJournal"), names.contains("Site113_FrenchComplete"), names.contains("Site113_RestoreResearch"),
              let answer = choices.first(where:{ $0["name"] as? String == "FrenchEpilogueDone" }),
              try epilogue(false) == "Ya veremos qué sucede.",
              (answer["effects"] as? [Row])?.isEmpty == true else {
            throw Problem("Falta el diario o el cierre de la ruta francesa.")
        }
        if answer["text"] is String, try epilogue(true) != "We’ll see what happens." {
            throw Problem("Falta el cierre de la ruta en inglés.")
        }
        let compact = trees.filter { $0["copy"] as? String == "9415db42e6b72e8b134ac23aa9cabc99" }
        var expected = ["Site113_Site113_Act2_Evacuation","Site113_FrenchEpilogue","Site113_LastSignalNotice",
                        "Site113_FrenchArrivalNotice","Site113_FrenchArrivalCoalNotice"]
        if current {
            expected += ["Site113_StormWarning","Site113_FrozenSeaNotice","Site113_ColdForecastNotice",
                         "Site113_RailwayInvite","Site113_RailwayAlone"]
        }
        guard compact.count == expected.count,
              Set(compact.compactMap { ($0["set"] as? Row)?["name"] as? String }) == Set(expected),
              compact.allSatisfy({ tree in
                  guard let row = tree["set"] as? Row, let buttons = row["choices"] as? [Row] else { return false }
                  return row["modal"] as? Bool == true && row["ignorable"] as? Bool == false &&
                         row["max_occurrences"] as? Int == 1 && row["sfx"] as? String == String(repeating:"0",count:32) &&
                         buttons.count == 1 && (buttons[0]["effects"] as? [Row])?.isEmpty == true
              }) else { throw Problem("Se perdió la pausa o el formato de los avisos de Site113.") }
        for mask in 0..<64 {
            let done = Set(decision.phases.enumerated().filter { mask & (1 << $0.offset) != 0 }.map(\.element))
            let expected = mask == 63 ? "c3645b44ffbe5ae1900033f357dc2f97":"f15b8fe22cbb5550adce81bb0e340b53"
            guard decision.outcome(done) == expected else { throw Problem("Decisión incorrecta en la fase de obra.") }
        }
        var changes = StoryEdits()
        var notices = [String]()
        guard names.contains("Site113_RailwayCleared") else { throw Problem("Falta el despeje de la vía.") }
        for name in ["Site113_LastSignal","Site113_FrenchArrival"] {
            guard let trigger = trees.first(where:{ ($0["set"] as? Row)?["name"] as? String == name }),
                  let actions = (trigger["set"] as? Row)?["effects"] as? [Row] else {
                throw Problem("Falta el evento " + name)
            }
            let index = current && name=="Site113_FrenchArrival" ? 1:0
            guard actions.indices.contains(index) else {throw Problem("Falta la acción de aviso.")}
            let cases = actions[index]["cases"] as? [Row] ?? []
            let branches = cases.isEmpty ? [actions] : cases.compactMap{$0["effects"] as? [Row]}
            let expected = name == "Site113_LastSignal" ? [name+"Notice"] : [name+"Notice",name+"CoalNotice"]
            guard branches.count == expected.count else { throw Problem("Ramas del aviso " + name) }
            for (branch,title) in zip(branches,expected) {
                guard let id = branch.last?["dilemma"] as? String,
                      let notice = trees.first(where:{ $0["id"] as? String == id && $0["type"] as? String == "dilemma" }),
                      (notice["set"] as? Row)?["name"] as? String == title else {
                    throw Problem("Falta la conexión del aviso " + title)
                }
                notices.append(id)
                changes.texts[id + "/display"] = "Prueba de aviso"
            }
        }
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
        let changed = next.filter { notices.contains($0["id"] as? String ?? "") }
        guard changed.count == 3, changed.allSatisfy({ (($0["set"] as? Row)?["display"] as? [String:String])?["$text"] == "Prueba de aviso" }),
              saved == changes, captions.filter({ StoryEdits.reward($0)?.0 == 3 }).count == 8,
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
