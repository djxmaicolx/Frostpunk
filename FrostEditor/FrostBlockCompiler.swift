import Foundation

// The host validates and applies these edits to the project.
struct FBCommand: Equatable, Codable {
    let owner: String
    let type: String
    let fields: [String:String]
}

/// An empty string means the program has no output in that format.
struct FBOutput: Equatable {
    let json: String
    let lua: String
    let lab: String
    let panels: String
    let commands: [FBCommand]

    static func checkSize(json: String, lua: String) throws {
        if json.utf8.count > 128 * 1024 { throw FBError("El JSON supera 128 KiB.") }
        if lua.utf8.count > 64 * 1024 { throw FBError("Lua supera 64 KiB.") }
    }
}

extension FBWorkspace {
    static let materials = ["coal", "wood", "steel", "steamCores", "rawFood", "foodRations"]
    static let observations = materials + ["temperature", "weatherIndex", "paused", "scenario"]

    func compile(_ catalog: FBCatalog, building: String? = nil) throws -> FBOutput {
        try validate(catalog)
        if let building {
            guard building.range(of: #"\A[a-f0-9]{32}\z"#, options: .regularExpression) != nil,
                  building != String(repeating: "0", count: 32) else {
                throw FBError("Selecciona un tipo de edificio válido.")
            }
        }
        return try FBCompiler(workspace: self, catalog: catalog, building: building).run()
    }
}

// FrostFramework handles templates_001 composition.
private struct FBCompiler {
    let workspace: FBWorkspace
    let catalog: FBCatalog
    let building: String?

    private func json(_ object: Any, pretty: Bool = true) throws -> String {
        var options: JSONSerialization.WritingOptions = [.sortedKeys, .withoutEscapingSlashes]
        if pretty { options.insert(.prettyPrinted) }
        let bytes = try JSONSerialization.data(withJSONObject: object, options: options)
        return String(decoding: bytes, as: UTF8.self) + (pretty ? "\n" : "")
    }

    private func literal(_ text: String) -> String {
        // Never interpolate project text as executable code.
        let escaped = text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    private func text(_ block: FBNode, key: String = "VALUE") throws -> String {
        let value = block.fields[key] ?? ""
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !value.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }) else {
            throw FBError("Texto vacío o no válido en \(block.type).")
        }
        return value
    }

    private func name(_ block: FBNode) throws -> String {
        try text(block, key: "NAME").trimmingCharacters(in: .whitespaces)
    }

    private func decimal(_ value: Double) -> String {
        if let n = Int64(exactly: value) { return String(n) }
        return String(value)
    }

    private func operation(_ block: FBNode) throws -> String {
        guard let template = catalog.templates[block.type] else {
            throw FBError("Tipo de bloque desconocido · \(block.type)")
        }
        return template.operation
    }

    // Evaluate postfix expressions iteratively. Links take precedence over field values.
    private func amount(_ block: FBNode, _ variables: [String:Double]) throws -> Double {
        enum Task {
            case operand(FBNode, String)
            case combine(String)
        }
        var tasks: [Task] = [.operand(block, "VALUE")]
        var values: [Double] = []
        while let task = tasks.popLast() {
            switch task {
            case let .operand(input, key):
                guard let link = input.links[key] else {
                    let raw = (input.fields[key] ?? "").trimmingCharacters(in: .whitespaces)
                        .replacingOccurrences(of: ",", with: ".")
                    guard raw.utf8.allSatisfy({ "0123456789.+-eE".utf8.contains($0) }),
                          let number = Double(raw), number.isFinite else {
                        throw FBError("Cantidad no válida · \(raw)")
                    }
                    values.append(number)
                    continue
                }
                guard let child = workspace.nodes[link], child.enabled else {
                    throw FBError("Conecta una cantidad activa.")
                }
                let op = try operation(child)
                switch op {
                case "variable":
                    let key = try name(child)
                    guard let value = variables[key] else {
                        throw FBError("Variable sin definir · \(key)")
                    }
                    values.append(value)
                case "sum", "multiply":
                    tasks.append(.combine(op))
                    tasks.append(.operand(child, "RIGHT"))
                    tasks.append(.operand(child, "VALUE"))
                default:
                    throw FBError("Se esperaba una operación numérica.")
                }
            case .combine(let op):
                guard let right = values.popLast(), let left = values.popLast() else {
                    throw FBError("Falta un operando.")
                }
                let result = op == "sum" ? left + right : left * right
                guard result.isFinite else { throw FBError("Resultado numérico fuera de rango.") }
                values.append(result)
            }
        }
        guard let result = values.first else { throw FBError("Falta una cantidad.") }
        return result
    }

    private func chain(_ block: FBNode, _ slot: String) -> [FBNode] {
        var result: [FBNode] = []
        var cursor = block.links[slot]
        while let id = cursor, let node = workspace.nodes[id] {
            if node.enabled { result.append(node) }
            cursor = node.links["NEXT"]
        }
        return result
    }

    // Functions share caller variables. Check all functions for indirect recursion, including unused ones.
    private struct Procedure {
        let body: [FBNode]
        let cost: Int
    }

    private func definitions(_ roots: [FBNode]) throws -> [String:Procedure] {
        var bodies: [String:Procedure] = [:]
        var callers: [String:[String]] = [:]
        var waiting: [String:Int] = [:]
        for root in roots where root.type == "ff_define" {
            let key = try name(root)
            guard bodies[key] == nil else { throw FBError("Función repetida · \(key)") }
            let body = chain(root, "BODY")
            guard !body.isEmpty else { throw FBError("Función vacía · \(key)") }
            // Include nested operators and actions in each expansion.
            bodies[key] = Procedure(body: body, cost: workspace.descendants(root.id).count - 1)
            waiting[key] = 0
            for call in body where call.type == "ff_call" {
                callers[try name(call), default: []].append(key)
                waiting[key, default: 0] += 1
            }
        }
        for key in callers.keys.sorted() where bodies[key] == nil {
            throw FBError("Función desconocida · \(key)")
        }
        var ready = waiting.keys.filter { waiting[$0] == 0 }
        while let key = ready.popLast() {
            waiting.removeValue(forKey: key)
            for caller in callers[key] ?? [] {
                waiting[caller, default: 0] -= 1
                if waiting[caller] == 0 { ready.append(caller) }
            }
        }
        if let key = waiting.keys.sorted().first { throw FBError("Función recursiva · \(key)") }
        return bodies
    }

    // Repeated calls can expand exponentially even from a small JSON document. Avoid materializing the
    // expansion.
    private func expand(_ hat: FBNode, _ bodies: [String:Procedure], budget: inout Int,
                        visit: (FBNode) throws -> Void) throws {
        var stack = [chain(hat, "NEXT").makeIterator()]
        while !stack.isEmpty {
            guard let block = stack[stack.count - 1].next() else {
                stack.removeLast()
                continue
            }
            if block.type == "ff_call" {
                let key = try name(block)
                guard let procedure = bodies[key] else { throw FBError("Función desconocida · \(key)") }
                budget -= procedure.cost
                guard budget >= 0 else { throw FBError("La expansión de funciones supera el presupuesto de seguridad.") }
                stack.append(procedure.body.makeIterator())
            } else {
                try visit(block)
            }
        }
    }

    private struct Behavior {
        var nodes: [[String:Any]] = []
        var exits: [(Int,String)] = []
        var hourlyExits: [(Int,String)] = []
        var handlers = Set<String>()
        var observed: [String] = []
        var interval = 60
        var buttons: [[String:String]] = []
        var counter = false
        var changesStock = false

        mutating func begin(_ event: String) throws {
            guard handlers.insert(event).inserted else {
                throw FBError("Este evento ya existe. Junta las acciones en un solo bloque · \(event)")
            }
            let index = nodes.count
            exits = [(index, "next")]
            changesStock = false
            nodes.append(["id":"n\(index)", "event":event, "op":"on", "x":20, "y":20 + 80 * index])
        }

        func document(building: String?) -> [String:Any] {
            var doc: [String:Any] = ["api":1, "version":1, "component":"Clock", "template":building ?? "$city",
                                     "interval":interval, "script":"", "nodes":nodes]
            if !observed.isEmpty { doc["observe"] = observed }
            if counter { doc["defaults"] = ["value":0] }
            if counter || !buttons.isEmpty {
                doc["panel"] = ["title":"Operación", "lines":[counter ? "Contador · {value}" : "Acciones disponibles"],
                                "buttons":buttons] as [String:Any]
                if building != nil { doc["sheet"] = "Operación" }
            }
            return doc
        }
    }

    // Preserve the hourly chain of older actions across newly inserted receivers.
    private func behavior(_ block: FBNode, _ variables: [String:Double], into graph: inout Behavior) throws {
        if !block.isEvent {
            if graph.hourlyExits.isEmpty { try graph.begin("tick") }
            else { graph.exits = graph.hourlyExits }
            try emit(block, variables, into: &graph, implicit: true)
            graph.hourlyExits = graph.exits
            return
        }
        let body = chain(block, "BODY")
        guard !body.isEmpty else { throw FBError("Añade una acción dentro del evento.") }
        let event: String
        switch block.type {
        case "ff_on_create":
            event = "create"
        case "ff_on_remove":
            guard building != nil else { throw FBError("La retirada se aplica a edificios propios. Elige un edificio.") }
            event = "remove"
        case "ff_on_tick":
            let minutes = try amount(block, variables)
            guard let interval = Int(exactly: minutes), (1...14400).contains(interval) else {
                throw FBError("El intervalo debe ser un número entero de 1 a 14 400 minutos.")
            }
            event = "tick"
            graph.interval = interval
        case "ff_on_change":
            let key = try text(block, key: "RESOURCE")
            guard FBWorkspace.observations.contains(key) else { throw FBError("Observación desconocida · \(key)") }
            event = "world:" + key
            graph.observed.append(key)
        case "ff_on_button":
            let title = try text(block).trimmingCharacters(in: .whitespaces)
            let limit = building == nil ? 12 : 2
            guard graph.buttons.count < limit else { throw FBError("Este panel admite hasta \(limit) botones.") }
            guard title.utf8.count <= 96, building == nil ||
                    (title.unicodeScalars.count <= 20 && title.rangeOfCharacter(from: CharacterSet(charactersIn:"<>[]").union(.controlCharacters)) == nil) else {
                throw FBError("Acorta el título del botón. En edificios se admiten 20 caracteres sin < > [ ].")
            }
            guard !graph.buttons.contains(where: { $0["label"] == title }) else {
                throw FBError("Usa nombres distintos para los botones.")
            }
            event = "action\(graph.buttons.count + 1)"
            graph.buttons.append(["event":event, "label":title])
        default:
            throw FBError("Evento desconocido · \(block.type)")
        }
        try graph.begin(event)
        for action in body { try emit(action, variables, into: &graph, implicit: false) }
    }

    private func material(_ block: FBNode) throws -> String {
        let key = try text(block, key: "RESOURCE")
        guard FBWorkspace.materials.contains(key) else { throw FBError("Recurso desconocido · \(key)") }
        return key
    }

    // Both branches rejoin at the next action. Loop ends return control to BehaviorLab.
    private func emit(_ block: FBNode, _ variables: [String:Double], into graph: inout Behavior, implicit: Bool) throws {
        enum Task {
            case statement(FBNode, Int)
            case endIf(Int)
            case endLoop(Int)
        }
        var tasks: [Task] = [.statement(block, 0)]
        var loops = 0
        while let task = tasks.popLast() {
            switch task {
            case .endIf(let index):
                graph.exits.append((index, "otherwise"))
            case .endLoop(let index):
                loops -= 1
                graph.exits = [(index, "next")]
            case let .statement(step, depth):
                let index = graph.nodes.count
                guard index < 256 else { throw FBError("Cada programa admite hasta 256 nodos de comportamiento.") }
                let id = "n\(index)"
                for (prior, key) in graph.exits { graph.nodes[prior][key] = id }
                graph.exits = [(index, "next")]
                var node: [String:Any] = ["id":id, "x":20 + 140 * depth, "y":20 + 80 * index]
                let op = try operation(step)
                if implicit && !["notify", "repeat", "if_coal"].contains(op) {
                    throw FBError("Coloca esta acción dentro de un evento, por ejemplo «Cada 60 minutos».")
                }
                switch op {
                case "notify":
                    let message = try text(step)
                    guard message.utf8.count <= 512 else { throw FBError("El aviso supera 512 bytes.") }
                    node["op"] = "notify"
                    node["value"] = literal(message)
                case "change":
                    let key = try material(step)
                    let value = try amount(step, variables)
                    guard value.rounded() == value, value != 0, abs(value) <= 50 else {
                        throw FBError("Usa un entero entre −50 y +50, distinto de cero.")
                    }
                    guard key != "steamCores" || value == 1 || value == 5 else {
                        throw FBError("Solo se pueden añadir 1 o 5 núcleos de vapor.")
                    }
                    guard !graph.changesStock, loops == 0 else {
                        throw FBError("Solo se puede cambiar un material por evento y fuera de repeticiones.")
                    }
                    graph.changesStock = true
                    // Stop if the adapter rejects the adjustment.
                    node["op"] = "if"
                    node["value"] = "api.change(\(literal(key)), \(decimal(value)))"
                case "count", "reset":
                    graph.counter = true
                    node["op"] = "set"
                    node["key"] = "value"
                    node["value"] = op == "reset" ? "0" : "(e.value or 0) + (\(decimal(try amount(step, variables))))"
                case "repeat", "if_coal", "if_stock", "if_counter":
                    let value = try amount(step, variables)
                    let children = chain(step, "BODY")
                    guard !children.isEmpty else { throw FBError("Completa el bloque de control.") }
                    if op == "repeat" {
                        guard value.rounded() == value, (0...256).contains(value) else {
                            throw FBError("BehaviorLab admite de 0 a 256 repeticiones por ciclo.")
                        }
                        node["op"] = "repeat"
                        node["value"] = decimal(value)
                        loops += 1
                        guard loops < 24 else { throw FBError("Hay demasiadas repeticiones anidadas.") }
                        graph.exits = [(index, "body")]
                        tasks.append(.endLoop(index))
                    } else {
                        node["op"] = "if"
                        if op == "if_counter" {
                            graph.counter = true
                            node["value"] = "(e.value or 0) >= \(decimal(value))"
                        } else {
                            let key = op == "if_coal" ? "coal" : try material(step)
                            node["value"] = "type(api.world.\(key)) == \"number\" and api.world.\(key) < \(decimal(value))"
                        }
                        tasks.append(.endIf(index))
                    }
                    for child in children.reversed() { tasks.append(.statement(child, depth + 1)) }
                default:
                    throw FBError("Solo se pueden anidar acciones de BehaviorLab.")
                }
                graph.nodes.append(node)
            }
        }
    }

    func run() throws -> FBOutput {
        if let missing = workspace.nodes.values.first(where: { $0.type == "ff_unknown" || catalog.templates[$0.type] == nil }) {
            let label = missing.fields["LABEL"] ?? missing.type
            throw FBError("El bloque «\(label)» ya no está disponible. Conserva una copia del proyecto y sustituye o retira el bloque antes de aplicar.")
        }
        let roots = workspace.roots.compactMap { workspace.nodes[$0] }.filter(\.enabled)
        let bodies = try definitions(roots)
        let hats = roots.filter { $0.type == "ff_start" }
        guard (1...64).contains(hats.count) else { throw FBError("Añade entre 1 y 64 inicios de mod.") }
        var budget = 64 * 1024
        var ids = Set<String>(), prefixes = Set<String>()
        var mods: [String:Any] = [:]
        var owners: [String:String] = [:]
        var behaviors: [[String:Any]] = [], panels: [[String:Any]] = []
        var commands: [FBCommand] = []
        var shortestInterval: Int?
        var lines: [String] = []
        for hat in hats {
            let id = hat.fields["OWNER"] ?? ""
            guard id.range(of: #"\A[a-z][a-z0-9_]{0,63}\z"#, options: .regularExpression) != nil,
                  ids.insert(id).inserted else { throw FBError("Identificador no válido o repetido · \(id)") }
            var variables: [String:Double] = [:]
            var changes: [String:Double] = [:]
            var calls: [String] = []
            var graph = Behavior()
            let priorLines = lines.count
            let priorCommands = commands.count
            try expand(hat, bodies, budget: &budget) { block in
                guard let template = catalog.templates[block.type] else {
                    throw FBError("Bloque desconocido · \(block.type)")
                }
                let op = template.operation
                if op == "set" {
                    variables[try name(block)] = try amount(block, variables)
                } else if template.target == "BehaviorLab" {
                    try behavior(block, variables, into: &graph)
                } else if template.target == "FrostProject/1" {
                    var fields = block.fields
                    if template.inputs.contains(where: { $0.name == "VALUE" && $0.type == "Number" }) {
                        fields["VALUE"] = decimal(try amount(block, variables))
                    }
                    if op.hasPrefix("campaign_") {
                        guard Set(fields.keys) == Set(template.inputs.map(\.name)) else {
                            throw FBError("Campos incompatibles en \(block.type). Sustituye el bloque por uno de Historias.")
                        }
                        if let episode = fields["EPISODE"], UUID(uuidString: episode) == nil {
                            throw FBError("Selecciona un evento de la campaña en el bloque de Historias.")
                        }
                        if let answer = fields["ANSWER"], !["1", "2"].contains(answer) {
                            throw FBError("Elige la respuesta 1 o 2.")
                        }
                    }
                    commands.append(FBCommand(owner:id, type:block.type, fields:fields))
                } else if template.target == "FrostGameplay/1" {
                    let target = block.fields["BUILDING"] ?? ""
                    let resource = block.fields["RESOURCE"] ?? ""
                    let value = try amount(block, variables)
                    guard let field = catalog.groups[op]?[target]?[resource],
                          value >= Double(Float.leastNormalMagnitude), value <= 16777215,
                          !field.integer || value.rounded() == value else {
                        throw FBError("Cantidad incompatible · \(target) / \(resource)")
                    }
                    if let other = owners[field.key] {
                        throw FBError("Conflicto en \(field.key) entre \(other) y \(id).")
                    }
                    owners[field.key] = id
                    changes[field.key] = value
                    let module = field.module == "FrostBuildings" ? "B" : "E"
                    let key = resource == "hours" ? "timeMultiplier" : resource
                    let factor = resource == "hours" ? value / field.base : value
                    guard factor.isFinite else { throw FBError("Duración fuera de rango.") }
                    calls.append("  \(module).modify(\(literal(target)), {\(op)={\(key)=\(decimal(factor))}})")
                } else if op == "selector" {
                    let title = try text(block)
                    guard title.utf8.count <= 64 else { throw FBError("El título supera 64 bytes.") }
                    lines.append("local selector = FFCore.get(\"FrostUI\").selector({template=\(literal(catalog.selector)), title=\(literal(title)), options={")
                    lines.append(#"  {action="accept", title="Aceptar", light="ui/menu/endless/city_choise_buildeers_left.texture"},"#)
                    lines.append(#"  {action="cancel", title="Cancelar", light="ui/menu/endless/city_choise_buildeers_right.texture"}}})"#)
                } else if op == "hud" {
                    let prefix = try text(block)
                    guard prefix.range(of: #"\A[A-Z][A-Z0-9_]{1,9}\z"#, options: .regularExpression) != nil,
                          prefixes.insert(prefix).inserted else { throw FBError("Prefijo de HUD inválido o repetido.") }
                    var panel = catalog.hud
                    guard var hud = panel["cityHUD"] as? [String:Any] else { throw FBError("Plantilla de HUD no disponible.") }
                    hud["prefix"] = prefix
                    panel["cityHUD"] = hud
                    panels.append(panel)
                    lines.append("-- FrostUI v4 · cityHUD para el manifiesto nativo")
                    lines.append("-- " + (try json(panel, pretty: false)))
                } else {
                    throw FBError("Operación desconocida · \(op)")
                }
            }
            if !changes.isEmpty {
                mods[id] = ["enabled":false, "changes":changes] as [String:Any]
                lines.append("B.apply(\(literal(id)), {")
                lines.append(calls.joined(separator: ",\n"))
                lines.append("})")
            }
            if !graph.nodes.isEmpty {
                guard behaviors.count < 16 else { throw FBError("BehaviorLab admite hasta 16 programas.") }
                let program = graph.document(building: building)
                guard try json(program, pretty: false).utf8.count <= 128 * 1024 else {
                    throw FBError("El comportamiento supera 128 KiB.")
                }
                behaviors.append(["id":id, "behavior":program])
                shortestInterval = min(shortestInterval ?? graph.interval, graph.interval)
            } else if lines.count == priorLines && priorCommands == commands.count {
                throw FBError("Conecta una acción a \(id).")
            }
        }
        let plan: [String:Any] = ["schema":"FrostGameplay/1", "profile":catalog.profile, "mods":mods]
        let headers = [#"local B = FFCore.get("FrostBuildings")"#, #"local E = FFCore.get("FrostEconomy")"#]
        let gameplay = mods.isEmpty ? "" : try json(plan)
        let lua = lines.isEmpty ? "" : (headers + lines + [""]).joined(separator: "\n")
        try FBOutput.checkSize(json: gameplay, lua: lua)
        // BehaviorLab uses a test inventory. Exercise building scope and a stock change between samples.
        let frames: [[String:Any]] = [0,1].map { step in
            var sample: [String:Any] = ["city":"demo", "minutes":step * (shortestInterval ?? 60), "canSpend":true,
                                       "temperature":-20 - step * 10, "weatherIndex":step, "paused":step == 0]
            for key in FBWorkspace.materials { sample[key] = 50 + step }
            if let building { sample["entities"] = [["id":"demo_1", "template":building]] }
            return sample
        }
        let lab = behaviors.isEmpty ? "" : try json(["mods":behaviors, "frames":frames])
        return FBOutput(json: gameplay, lua: lua, lab: lab, panels: panels.isEmpty ? "" : try json(panels), commands: commands)
    }
}
