import Foundation

enum UniversalBuilding {
    static let groupsByCode: [String:[String]] = [
        "T24":["construction"], "T25":["consumption","production"],
        "T26":["capacity"], "T27":["gathering"], "T29":["upkeep"]
    ]
    static let systemIDs = ["T20":"115", "T36":"130", "T38":"143"]
    static func supports(_ code:String) -> Bool {
        groupsByCode[code] != nil || systemIDs[code] != nil ||
            ["T23","T32","T34","T35"].contains(code)
    }
    static func panel(_ code:String) -> Bool { code == "T34" || code == "T35" }
    static func system(_ code:String) -> SystemRecipe? {
        guard let id = systemIDs[code] else { return nil }
        return SystemRecipe.catalog.first { $0.id == id }
    }

    static func fields(_ item:Item, _ code:String) -> [Field] {
        (groupsByCode[code] ?? []).flatMap { group in item.fields.filter { $0.group == group } }
    }
    static func label(_ s:Studio, _ id:String, _ code:String) -> String {
        guard let item = s.items[id] else { return id }
        let name = tr(item.name)
        if code == "T32", let step = s.engine.generatorSteps[id] {
            return tr(step.scenario) + " · " + name
        }
        if code == "T25", let owner = s.recipeOwner(id), let parent = s.items[owner] {
            return tr(parent.name) + " · " + name
        }
        return name
    }
    static func choices(_ s:Studio, _ code:String) -> [String] {
        let keys = s.items.compactMap { id, item -> String? in
            if groupsByCode[code] != nil {
                return item.visible && !fields(item,code).isEmpty ? id : nil
            }
            guard let source = s.engine.buildings[id], !source.variants.isEmpty,
                  (s.engine.generatorSteps[id] != nil) == (code == "T32") else { return nil }
            return id
        }
        return keys.map { ($0,label(s,$0,code)) }.sorted {
            if $0.1 == $1.1 { return $0.0 < $1.0 }
            return $0.1.localizedStandardCompare($1.1) == .orderedAscending
        }.map { $0.0 }
    }

    struct Draft {
        var id = "", scenario = "", existing = ""
        var title = "", description = "", category = "", research = ""
        var values = [String:String]()
        var design = Design()
        var systemValue = ""

        mutating func choose(_ s:Studio, _ code:String, _ key:String, variant:String? = nil) {
            id = key
            scenario = ""
            values = [:]
            category = ""
            research = ""
            guard let item = s.items[key] else { return }
            if groupsByCode[code] != nil {
                for field in fields(item,code) {
                    let k = field.key(key)
                    values[k] = number(s.mod.changes[k]?.after ?? field.base)
                }
                return
            }
            guard let source = s.engine.buildings[key],
                  let base = source.variant(variant) ?? source.variants.first else { return }
            scenario = base.scenario
            let type = BuildingType(key,item)
            title = authorText(type.title, tr(item.name) + " II")
            description = tr(type.description.isEmpty ? base.description : type.description)
            values = base.costs.mapValues(number)
        }

        mutating func chooseType(_ s:Studio, _ key:String) throws {
            existing = key
            design = Design()
            guard !key.isEmpty else { return }
            guard s.extra.definitions.contains(where: { $0.id == key && !$0.base.isEmpty }) else {
                throw Problem(authorText("Selecciona un tipo con función.", "Select a type with a native role."))
            }
            guard s.extra.typeBlocks?[key] == nil else { throw Design.protected }
            if let raw = s.extra.typeLogic?[key] { design = try Design.read(raw, id:key) }
        }

        func apply(_ s:Studio, _ code:String) throws {
            guard supports(code), s.project.mods[s.active] != nil, !s.busy, !s.trial.active else {
                throw Problem(authorText("Selecciona un mod y detén la prueba.", "Select a mod and stop the trial."))
            }
            guard s.extra.customGround == nil, s.extra.independent != true else {
                throw Problem(authorText("Usa un proyecto de mod separado de la ciudad independiente.",
                                         "Use a mod project separate from the independent city."))
            }
            if systemIDs[code] != nil {
                guard let row = system(code) else {
                    throw Problem(authorText("Falta el ajuste en el catálogo.", "This system is missing from the catalog."))
                }
                try s.applySystem(row,value:decimal(systemValue))
                s.systemGroup = 0
                s.systemID = row.id
                s.section = .systems
            } else if groupsByCode[code] != nil {
                try changeCatalog(s, code)
            } else {
                try addType(s, code)
            }
        }

        private func changeCatalog(_ s:Studio, _ code:String) throws {
            guard let item = s.items[id], item.visible, !fields(item,code).isEmpty else {
                throw Problem(authorText("Elige un destino compatible.", "Choose a supported target."))
            }
            var project = s.project
            for field in fields(item,code) {
                let key = field.key(id)
                let value = try field.parse(values[key] ?? "")
                if value == (s.mod.changes[key]?.after ?? field.base) { continue }
                guard s.extra.blocks?.fields[s.active]?.contains(key) != true else {
                    throw Problem(authorText("Este campo se controla en Bloques. Edítalo en el lienzo.",
                                             "Blocks controls this field. Edit it on the canvas."))
                }
                guard !project.mods.contains(where: { $0.key != s.active && $0.value.changes[key] != nil }) else {
                    throw Problem(authorText("Otro mod del proyecto ya cambia este campo.",
                                             "Another mod in the project already changes this field."))
                }
                project.mods[s.active]?.changes[key] = value == field.base ? nil : Delta(before:field.base,after:value)
            }
            guard project != s.project else {
                throw Problem(authorText("Cambia al menos una cantidad.", "Change at least one amount."))
            }
            s.projects.push(try s.engine.load(encode(project)))
            s.selectItem(id)
        }

        private func newType(_ s:Studio, _ code:String) throws -> BuildingType {
            guard let item = s.items[id], let source = s.engine.buildings[id]?.variant(scenario),
                  (s.engine.generatorSteps[id] != nil) == (code == "T32") else {
                throw Problem(authorText("Elige una base compatible.", "Choose a supported base."))
            }
            var type = BuildingType(id,item)
            s.applyBase(id, scenario:scenario.isEmpty ? nil : scenario, to:&type)
            type.title = try clean(title,64)
            type.description = try clean(description,160)
            if code == "T23" {
                type.categoryOverride = category.isEmpty || category == item.category ? nil : category
                type.requirementOverride = research.isEmpty ? nil : research
            }
            for (resource,base) in source.costs {
                if resource == "hours" && base == 0 { continue }
                let field = Field(group:"construction",resource:resource,type:resource == "hours" ? "float32":"int32",base:base)
                let value = try field.parse(values[resource] ?? "")
                guard value <= 16777215 else {
                    throw Problem(authorText("El coste máximo por campo es 16777215.", "The maximum cost per field is 16777215."))
                }
                type.costs[resource] = value
            }
            return type
        }

        private func addType(_ s:Studio, _ code:String) throws {
            var next = s.extra
            guard !next.instances.contains(where: { $0.enabled }) else {
                throw Problem(authorText("Separa los tipos nuevos de las instancias importadas activas.",
                                         "Separate new types from active imported instances."))
            }
            if let raw = next.behaviors,
               let doc = try JSONSerialization.jsonObject(with:Data(raw.utf8)) as? [String:Any], doc["building"] != nil {
                throw Problem(authorText("Separa el alta basada en Taller de los tipos adicionales.",
                                         "Keep Workshop-based registration separate from additional types."))
            }
            let type:BuildingType
            if panel(code), !existing.isEmpty {
                guard let owner = next.definitions.first(where: { $0.id == existing && !$0.base.isEmpty }),
                      next.typeBlocks?[existing] == nil else { throw Design.protected }
                if let raw = next.typeLogic?[existing] { _ = try Design.read(raw,id:existing) }
                type = owner
            } else {
                type = try newType(s, code)
                next.types = next.definitions + [type]
            }
            if panel(code) {
                var logic = next.typeLogic ?? [:]
                logic[type.id] = try design.program(type.id)
                next.typeLogic = logic
            }
            let candidate = ModWorkspace(project:s.project,active:s.active,map:s.maps.now,
                                         mode:s.mode,extras:next,binaries:s.binaries)
            try candidate.validate(s.engine)
            if next.types == s.extra.types && next != s.extra { s.remember(s.maps.now,s.extra) }
            s.extra = next
            s.openType(type)
        }
    }

    static func clean(_ input:String, _ maximum:Int) throws -> String {
        let value = input.trimmingCharacters(in:.whitespaces)
        let forbidden = CharacterSet.controlCharacters.union(CharacterSet(charactersIn:"@<>[]{}"))
        guard !value.isEmpty, value.unicodeScalars.count <= maximum,
              value.rangeOfCharacter(from:forbidden) == nil else {
            throw Problem(authorText("Usa de 1 a \(maximum) caracteres sin saltos ni @<>[]{}.",
                                     "Use 1 to \(maximum) characters without line breaks or @<>[]{}."))
        }
        return value
    }

    struct Design {
        var tab = authorText("Control","Controls")
        var header = authorText("Actividad del edificio","Building activity")
        var counter = authorText("Contador","Count")
        var notes = ["","",""]
        var button = authorText("Sumar","Add")
        var reset = true, timed = false, loop = false
        var resetButton = authorText("Reiniciar","Reset")
        var start = "0", increment = "1", minutes = "60", threshold = "10"

        static var protected:Problem {
            Problem(authorText("Este tipo ya tiene otra lógica. Consérvala y edítala en su herramienta, o crea otro tipo.",
                               "This type already has other logic. Edit it in its own tool or create another type."))
        }

        func program(_ id:String) throws -> String {
            let sheet = try clean(tab,12)
            guard !["general","trabajadores","workers"].contains(sheet.lowercased()) else {
                throw Problem(authorText("Elige otro nombre de pestaña.", "Choose another tab name."))
            }
            let title = try clean(header,64)
            let first = try clean(counter,54) + " · {value}"
            let lines = [first] + (try notes.filter { !$0.isEmpty }.map { try clean($0,64) })
            let label = try clean(button,20)
            var buttons = [["event":"action1","label":label]]
            if reset {
                let other = try clean(resetButton,20)
                guard other.lowercased() != label.lowercased() else {
                    throw Problem(authorText("Da nombres distintos a los botones.", "Give the buttons different names."))
                }
                buttons.append(["event":"action2","label":other])
            }
            guard let initial = Int(start), let by = Int(increment),
                  (0...999999).contains(initial), (1...999999).contains(by) else {
                throw Problem(authorText("Usa enteros de 0 a 999999 y un incremento positivo.",
                                         "Use integers from 0 to 999999 and a positive increment."))
            }
            let interval = timed ? (Int(minutes) ?? 0) : 60
            guard (1...14400).contains(interval) else {
                throw Problem(authorText("El intervalo admite de 1 a 14400 minutos enteros.",
                                         "Use an interval of 1 to 14400 whole minutes."))
            }
            let limit = loop ? (Int(threshold) ?? 0) : 0
            guard !loop || (limit > initial && limit <= 999999) else {
                throw Problem(authorText("Usa un umbral entero superior al inicio y hasta 999999.",
                                         "Use a whole threshold above the starting value and up to 999999."))
            }

            var nodes = [[String:Any]]()
            func handler(_ event:String, _ count:Bool) {
                let y = 20 + nodes.count * 80
                let expr = count ? "(e.value or 0) + (\(by))" : String(initial)
                nodes.append(["id":event,"op":"on","event":event,"next":event+"Set","x":20,"y":y])
                var set:[String:Any] = ["id":event+"Set","op":"set","key":"value","value":expr,"x":20,"y":y+80]
                if count && loop { set["next"] = event+"Test" }
                nodes.append(set)
                if count && loop {
                    nodes.append(["id":event+"Test","op":"if","value":"(e.value or 0) >= \(limit)",
                                  "next":event+"Reset","x":20,"y":y+160])
                    nodes.append(["id":event+"Reset","op":"set","key":"value","value":String(initial),"x":160,"y":y+240])
                }
            }
            handler("action1",true)
            if reset { handler("action2",false) }
            if timed { handler("tick",true) }
            let panel:[String:Any] = ["title":title,"lines":lines,"buttons":buttons]
            let doc:[String:Any] = ["api":1, "version":1, "component":"Clock", "template":id,
                                     "interval":interval,"defaults":["value":initial],"sheet":sheet,
                                     "panel":panel,"nodes":nodes,"script":""]
            return String(decoding:try JSONSerialization.data(withJSONObject:doc,options:[.sortedKeys]),as:UTF8.self)
        }

        static func read(_ raw:String, id:String) throws -> Design {
            guard let doc = try JSONSerialization.jsonObject(with:Data(raw.utf8)) as? [String:Any],
                  let sheet = doc["sheet"] as? String, let interval = doc["interval"] as? Int,
                  let panel = doc["panel"] as? [String:Any], let header = panel["title"] as? String,
                  let lines = panel["lines"] as? [String], (1...4).contains(lines.count),
                  let buttons = panel["buttons"] as? [[String:String]], (1...2).contains(buttons.count),
                  let label = buttons.first?["label"], let initial = (doc["defaults"] as? [String:Int])?["value"],
                  let nodes = doc["nodes"] as? [[String:Any]],
                  let change = nodes.first(where: { $0["id"] as? String == "action1Set" })?["value"] as? String
            else { throw protected }
            var result = Design()
            result.tab = sheet
            result.header = header
            result.counter = String(lines[0].dropLast(" · {value}".count))
            for (i,text) in lines.dropFirst().enumerated() { result.notes[i] = text }
            result.button = label
            result.reset = buttons.count == 2
            if result.reset { result.resetButton = buttons[1]["label"] ?? "" }
            result.start = String(initial)
            result.increment = String(change.dropFirst("(e.value or 0) + (".count).dropLast())
            result.timed = nodes.contains { $0["event"] as? String == "tick" }
            result.minutes = String(interval)
            if let test = nodes.first(where: { $0["id"] as? String == "action1Test" })?["value"] as? String {
                result.loop = true
                result.threshold = String(test.dropFirst("(e.value or 0) >= ".count))
            }
            let canonical = try JSONSerialization.data(withJSONObject:doc,options:[.sortedKeys])
            guard (try? result.program(id)) == String(decoding:canonical,as:UTF8.self) else { throw protected }
            return result
        }
    }

    static func check(_ s:Studio) throws {
        let recipe = "925cc17cc4c067ae0248aaef7ff14ed5"
        guard let item = s.items[recipe],
              let input = fields(item,"T25").first(where:{ $0.group == "consumption" }),
              let output = fields(item,"T25").first(where:{ $0.group == "production" }),
              let phase = choices(s,"T32").first else {
            throw Problem("T25/T32 · Falta la receta de cocina o la fase del generador.")
        }
        var batch = Draft()
        batch.choose(s,"T25",recipe)
        batch.values[input.key(recipe)] = "3"
        batch.values[output.key(recipe)] = "-1"
        let before = s.project
        do { try batch.apply(s,"T25") } catch { }
        guard s.project == before else { throw Problem("T25 · Se aplicó una receta incompleta.") }
        batch.values[output.key(recipe)] = "7"
        try batch.apply(s,"T25")
        guard s.mod.changes[input.key(recipe)]?.after == 3, s.mod.changes[output.key(recipe)]?.after == 7
        else { throw Problem("T25 · Faltan cantidades.") }

        var custom = Draft()
        custom.choose(s,"T23",tentID)
        custom.title = "Refugio de prueba"
        custom.description = "Edificio de prueba"
        try custom.apply(s,"T23")
        guard let owner = s.currentType else { throw Problem("T23 · Falta el tipo adicional.") }
        try custom.chooseType(s,owner.id)
        custom.design.loop = true
        custom.design.start = "2"
        custom.design.increment = "3"
        custom.design.threshold = "11"
        try custom.apply(s,"T34")
        var read = Draft()
        try read.chooseType(s,owner.id)
        read.design.timed = true
        read.design.notes[0] = "Prueba"
        try read.apply(s,"T35")
        try read.chooseType(s,owner.id)
        guard read.design.loop, read.design.timed, read.design.increment == "3", read.design.notes[0] == "Prueba",
              s.extra.definitions.count == 1 else { throw Problem("T34/T35 · Reapertura del panel.") }
        let prior = s.extra
        read.design.tab = "General"
        do { try read.apply(s,"T35") } catch { }
        guard s.extra == prior else { throw Problem("T35 · Pestaña reservada aceptada.") }

        var stage = Draft()
        stage.choose(s,"T32",phase)
        stage.title = "Fase de prueba"
        stage.description = "Prueba de materiales"
        guard let key = stage.values.keys.first(where:{ $0 != "hours" }) else {
            throw Problem("T32 · Falta un material.")
        }
        stage.values[key] = "17"
        try stage.apply(s,"T32")
        let root = "Mods/" + s.active + "/"
        let files = try s.work.cookFiles(s.engine)
        guard let data = files[root+"Buildings/Types.json"],
              let logic = files[root+"Behaviors/main.json"],
              let spec = files[root+"mod.json"],
              files[root+"Gameplay/Gameplay.json"] != nil,
              let types = try JSONSerialization.jsonObject(with:data) as? [[String:Any]],
              let costs = types.first(where:{ $0["base"] as? String == phase })?["costs"] as? [String:Double],
              costs["hours"] == 0, costs[key] == 17,
              let docs = try JSONSerialization.jsonObject(with:logic) as? [String:Any],
              docs["schema"] as? String == "FrostBehaviors/2",
              let programs = docs["documents"] as? [String:[String:Any]],
              programs[owner.id]?["template"] as? String == owner.id,
              let manifest = try JSONSerialization.jsonObject(with:spec) as? [String:Any],
              manifest["typesProfile"] as? String == "Frost162/1.0.0+MacTypes/dev1"
        else { throw Problem("T23–35 · Salida de edificio incompleta.") }
        for code in systemIDs.keys {
            guard let item = system(code) else { throw Problem(code+" · Ajuste ausente.") }
            var value = Draft()
            value.systemValue = number(item.example)
            try value.apply(s,code)
            guard s.extra.systems?[item.id] == item.example else { throw Problem(code+" · Ajuste no aplicado.") }
        }
    }
}
