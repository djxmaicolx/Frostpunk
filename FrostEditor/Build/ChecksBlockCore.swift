// Exercise the bundled templates without a UI and emit SDK, Lua and BehaviorLab fixtures.
import Foundation

private struct Plan: Decodable {
    let schema: String
    let profile: String
    struct Mod: Decodable {
        let enabled: Bool
        let changes: [String: Double]
    }
    let mods: [String: Mod]
}

private struct CheckFailure: Error, CustomStringConvertible {
    let description: String
    init(_ text: String) { description = text }
}

@main
struct ChecksBlockCore {
    static func main() throws {
        guard CommandLine.arguments.count == 3 else {
            throw CheckFailure("Uso · checkblocks-core <catálogo> <directorio de salida>")
        }
        let catalog = try FBCatalog(folder: URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true))
        let out = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        var passed = 0
        func test(_ title: String, _ body: () throws -> Void) throws {
            do {
                try body()
                passed += 1
                print("OK · \(title)")
            } catch {
                throw CheckFailure("\(title) · \(error)")
            }
        }
        func expect(_ condition: Bool, _ why: String) throws {
            if !condition { throw CheckFailure(why) }
        }
        func rejects(_ why: String, _ body: () throws -> Void) throws {
            do { try body() } catch is CheckFailure { throw CheckFailure("Configuración inválida · \(why)") }
            catch { return }
            throw CheckFailure("Se aceptó \(why)")
        }
        func read(_ result: FBOutput) throws -> Plan {
            let plan = try JSONDecoder().decode(Plan.self, from: Data(result.json.utf8))
            try expect(plan.schema == "FrostGameplay/1" && plan.profile == catalog.profile, "Perfil diferente")
            try expect(plan.mods.values.allSatisfy { !$0.enabled }, "Mod activado al exportar")
            return plan
        }
        func roundTrip(_ ws: FBWorkspace) throws -> FBWorkspace {
            let text = try ws.serialized()
            let restored = try FBWorkspace.load(text, catalog: catalog)
            try expect(ws == restored && restored.schema == "FrostBlocks/1", "Lectura con pérdidas")
            return restored
        }
        func node(_ type: String, _ fields: [String: String] = [:]) throws -> FBNode {
            var n = try catalog.make(type)
            n.fields.merge(fields) { _, value in value }
            return n
        }
        func place(_ n: FBNode, in ws: inout FBWorkspace, under parent: FBNode? = nil, _ key: String = "NEXT") throws {
            try ws.insert(n, at: parent.map { FBSlot(parent: $0.id, key: key) }, catalog: catalog)
        }
        func add(_ ws: FBWorkspace, to target: inout FBWorkspace) throws {
            for (id, block) in ws.nodes {
                try expect(target.nodes[id] == nil, "Identificador repetido")
                target.nodes[id] = block
            }
            target.roots += ws.roots
        }
        let tentKey = "6373a47b5aae7aad2d40767fbe2a88e2.construction.wood"
        let samples: [(String, String, [Double])] = [
            ("Tent", "tent_test", [5]), ("Depot", "depot_wood", [600]), ("Kitchen", "kitchen_output", [7]),
            ("WinterBalance", "winter_balance", [0.75, 3, 5, 6, 7, 10, 600, 600, 600, 600, 1800])
        ]
        for (name, owner, values) in samples {
            try test(name) {
                let ws = try catalog.example(name, owner: owner)
                let result = try ws.compile(catalog)
                let plan = try read(result)
                try expect(plan.mods.count == 1 && plan.mods[owner]?.changes.values.sorted() == values, "Valores incorrectos")
                if name == "Tent" { try expect(plan.mods[owner]?.changes == [tentKey: 5], "Campo de madera incorrecto") }
                if name == "WinterBalance" { try expect(result.lua.contains("timeMultiplier"), "Falta el multiplicador") }
                let copy = try roundTrip(ws).compile(catalog)
                try expect(result.json == copy.json && result.lua == copy.lua, "Salida no reproducible")
                try Data(result.json.utf8).write(to: out.appendingPathComponent(name + ".json"))
                try Data(result.lua.utf8).write(to: out.appendingPathComponent(name + ".lua"))
            }
        }
        try test("Identidad del perfil y 418 campos") {
            try expect(catalog.profile == "932c7dd828096d52088ca0b7ae5397bc396e00bd7a6cee53e94a955f9f7929c6", "Huella inesperada")
            let keys = catalog.groups.values.flatMap { $0.values.flatMap { $0.values.map(\.key) } }
            try expect(keys.count == 418 && Set(keys).count == 418, "Campos ausentes o repetidos")
            for key in keys {
                let ws = try catalog.project(["ciudad": [key: 2]], owner: "ciudad")
                let plan = try read(ws.compile(catalog))
                try expect(plan.mods["ciudad"]?.changes == [key: 2], "No se recuperó \(key)")
            }
        }
        try test("Conversión de proyecto vacío y varios autores") {
            let empty = try catalog.project([:], owner: "helada")
            let root = empty.roots.first.flatMap { empty.nodes[$0] }
            try expect(root?.type == "ff_start" && root?.fields["OWNER"] == "helada", "Inicio incorrecto")
            let other = "5fed86e519e68f92f140c0bd1de72a7c.capacity.wood"
            let mods: [String: [String: Double]] = ["carpa": [tentKey: 5], "almacen": [other: 600]]
            let result = try catalog.project(mods, owner: "carpa").compile(catalog)
            try expect(read(result).mods.mapValues(\.changes) == mods, "No se preservaron los autores")
        }
        try test("Tent + WinterBalance y escrituras idénticas") {
            for sample in ["WinterBalance", "Tent"] {
                var ws = try catalog.example("Tent", owner: "uno")
                try add(catalog.example(sample, owner: "dos"), to: &ws)
                try ws.validate(catalog)
                try rejects("colisión \(sample)") { _ = try ws.compile(catalog) }
            }
        }
        try test("Propietarios duplicados o inválidos") {
            var ws = try catalog.example("Tent", owner: "mismo")
            try add(catalog.example("Depot", owner: "mismo"), to: &ws)
            try rejects("propietario duplicado") { _ = try ws.compile(catalog) }
            try rejects("identificador de ruta") { _ = try catalog.example("Tent", owner: "../foo").compile(catalog) }
        }
        try test("Contrato del SDK para 64 y 65 autores") {
            let keys = catalog.groups.values.flatMap { $0.values.flatMap { $0.values.map(\.key) } }.sorted()
            var mods = Dictionary(uniqueKeysWithValues: keys.prefix(64).enumerated().map { ("m\($0.offset)", [$0.element: 2.0]) })
            try expect(read(catalog.project(mods, owner: "m0").compile(catalog)).mods.count == 64, "Faltan propietarios")
            mods["m64"] = [keys[64]: 2]
            try rejects("65 propietarios") { _ = try catalog.project(mods, owner: "m0").compile(catalog) }
        }
        let start = try node("ff_start", ["OWNER": "ciudad"])
        let tent = try node("ff_construction", ["BUILDING": "Tent", "RESOURCE": "wood", "VALUE": "5"])
        var base = FBWorkspace()
        try place(start, in: &base)
        try place(tent, in: &base, under: start)
        try test("Rechazo de cantidades incompatibles") {
            for value in ["-3", "0.5", "nan", "inf", "2x", "16777216"] {
                var ws = base
                ws.nodes[tent.id]?.fields["VALUE"] = value
                try rejects(value) { _ = try ws.compile(catalog) }
            }
        }
        try test("Desplegable de recursos dependiente del edificio") {
            var ws = base
            try ws.change(tent.id, field: "BUILDING", value: "Brazier", catalog: catalog)
            let resource = ws.nodes[tent.id]?.fields["RESOURCE"] ?? ""
            let field = catalog.groups["construction"]?["Brazier"]?[resource]
            try expect(resource != "wood" && field != nil, "El recurso no se actualizó")
        }
        try test("Insertar, retirar y reconectar sucesores") {
            let depot = try node("ff_capacity")
            var ws = base
            try place(depot, in: &ws, under: start)
            try expect(ws.nodes[depot.id]?.links["NEXT"] == tent.id, "Se perdió un sucesor al insertar")
            try ws.remove(depot.id)
            try expect(ws == base, "No se reconectó al retirar")
        }
        try test("Separar una pila, desactivar huérfanos y volver a encajar") {
            var ws = base
            let depot = try node("ff_capacity")
            try place(depot, in: &ws, under: tent)
            try ws.move(depot.id, to: nil, catalog: catalog)
            try expect(ws.roots.contains(depot.id), "No se soltó el bloque")
            try expect(read(ws.compile(catalog)).mods["ciudad"]?.changes == [tentKey: 5], "Se ejecutó un huérfano")
            try ws.move(depot.id, to: FBSlot(parent: tent.id, key: "NEXT"), catalog: catalog)
            try expect(read(ws.compile(catalog)).mods["ciudad"]?.changes.count == 2, "No se reconectó el bloque")
        }
        try test("Tipos de conexión incompatibles") {
            var ws = base
            let sum = try node("ff_sum")
            try rejects("operador como acción") { try place(sum, in: &ws, under: tent) }
            try expect(ws == base, "Una inserción fallida alteró el lienzo")
            try rejects("acción como número") { try place(node("ff_notify"), in: &ws, under: tent, "VALUE") }
            try expect(ws == base, "El tipo incorrecto alteró el lienzo")
        }
        try test("Duplicar una pila, cambiar sus datos y moverla sin alterar el original") {
            var ws = base
            let sum = try node("ff_sum", ["VALUE": "2", "RIGHT": "3"])
            try place(sum, in: &ws, under: tent, "VALUE")
            let copy = try ws.paste(ws.fragment(tent.id), at: nil, catalog: catalog)
            guard let nested = ws.nodes[copy]?.links["VALUE"] else { throw CheckFailure("Operador ausente") }
            try expect(copy != tent.id && nested != sum.id, "Se reutilizaron identificadores")
            try ws.change(nested, field: "VALUE", value: "10", catalog: catalog)
            try expect(ws.nodes[sum.id]?.fields["VALUE"] == "2", "La copia alteró el original")
            let previous = ws
            try rejects("movimiento circular") {
                try ws.move(copy, to: FBSlot(parent: copy, key: "NEXT"), catalog: catalog)
            }
            try expect(previous == ws, "Un movimiento fallido modificó el documento")
            try ws.remove(tent.id)
            try ws.move(copy, to: FBSlot(parent: start.id, key: "NEXT"), catalog: catalog)
            try expect(read(roundTrip(ws).compile(catalog)).mods["ciudad"]?.changes == [tentKey: 13], "No se movió la expresión")
        }
        try test("Referencias perdidas, ciclos y propietarios de enlace duplicados") {
            var ws = base
            ws.nodes[tent.id]?.links["NEXT"] = "missing"
            try rejects("enlace roto") { try ws.validate(catalog) }
            ws.nodes[tent.id]?.links["NEXT"] = tent.id
            try rejects("ciclo") { try ws.validate(catalog) }
            ws = base
            ws.roots.append(tent.id)
            try rejects("enlace y raíz simultáneos") { try ws.validate(catalog) }
        }
        try test("Cálculo, variable y restauración del valor al desconectar") {
            var ws = base
            let sum = try node("ff_sum", ["VALUE": "2", "RIGHT": "6"])
            let product = try node("ff_multiply", ["RIGHT": "4"])
            let name = try node("ff_variable", ["NAME": "coste"])
            let assign = try node("ff_set", ["NAME": "coste"])
            try place(name, in: &ws, under: tent, "VALUE")
            try rejects("variable sin definir") { _ = try ws.compile(catalog) }
            try place(assign, in: &ws, under: start)
            try place(sum, in: &ws, under: assign, "VALUE")
            try place(product, in: &ws, under: sum, "RIGHT")
            try ws.change(product.id, field: "VALUE", value: "3", catalog: catalog)
            let plan = try read(roundTrip(ws).compile(catalog))
            try expect(plan.mods["ciudad"]?.changes == [tentKey: 14], "No se calculó 2 + 3 × 4")
            try ws.remove(name.id)
            try ws.remove(assign.id)
            try expect(ws == base, "Quedaron operandos huérfanos o se perdió el valor inicial")
        }
        try test("Funciones, nombres ausentes, repetidos y recursión") {
            let definition = try node("ff_define", ["NAME": "refugio"])
            let call = try node("ff_call", ["NAME": "refugio"])
            var ws = FBWorkspace()
            try place(start, in: &ws)
            try place(call, in: &ws, under: start)
            try rejects("función ausente") { _ = try ws.compile(catalog) }
            try place(definition, in: &ws)
            try rejects("función vacía") { _ = try ws.compile(catalog) }
            try place(tent, in: &ws, under: definition, "BODY")
            try expect(read(roundTrip(ws).compile(catalog)).mods["ciudad"]?.changes == [tentKey: 5], "No se expandió la función")
            var duplicate = ws
            let second = try node("ff_define", ["NAME": "refugio"])
            try place(second, in: &duplicate)
            try place(node("ff_capacity"), in: &duplicate, under: second, "BODY")
            try rejects("definición duplicada") { _ = try duplicate.compile(catalog) }
            try place(node("ff_call", ["NAME": "refugio"]), in: &ws, under: tent)
            try rejects("recursión") { _ = try ws.compile(catalog) }
        }
        try test("Condición, repetición y aviso en BehaviorLab") {
            var ws = FBWorkspace()
            let coal = try node("ff_if_coal", ["VALUE": "100"])
            let loop = try node("ff_repeat", ["VALUE": "2"])
            try place(start, in: &ws)
            try place(coal, in: &ws, under: start)
            try rejects("condición sin cuerpo") { _ = try ws.compile(catalog) }
            try rejects("cambio de perfil dentro de BehaviorLab") { try place(tent, in: &ws, under: coal, "BODY") }
            try place(loop, in: &ws, under: coal, "BODY")
            try place(node("ff_notify", ["VALUE": "Poco carbón"]), in: &ws, under: loop, "BODY")
            let result = try roundTrip(ws).compile(catalog)
            try expect(result.json.isEmpty && result.lab.contains("api.world.coal < 100") && result.lab.contains("Poco carbón"), "Condición omitida")
            try Data(result.lab.utf8).write(to: out.appendingPathComponent("condition.json"))
            ws.nodes[loop.id]?.fields["VALUE"] = "257"
            try rejects("257 repeticiones") { _ = try ws.compile(catalog) }
        }
        let building = "1234567890abcdef1234567890abcdef"
        var events = FBWorkspace()
        let create = try node("ff_on_create")
        let every = try node("ff_on_tick", ["VALUE":"5"])
        let observe = try node("ff_on_change", ["RESOURCE":"temperature"])
        let button = try node("ff_on_button", ["VALUE":"Abastecer"])
        let change = try node("ff_change", ["RESOURCE":"wood","VALUE":"-3"])
        let remove = try node("ff_on_remove")
        try test("Eventos de ciudad, acciones, condiciones y contador") {
            try place(start, in: &events)
            try place(create, in: &events, under: start)
            try place(node("ff_notify", ["VALUE":"Apertura"]), in: &events, under: create, "BODY")
            try place(every, in: &events, under: create)
            let count = try node("ff_count", ["VALUE":"2"])
            let limit = try node("ff_if_counter", ["VALUE":"2"])
            try place(count, in: &events, under: every, "BODY")
            try place(limit, in: &events, under: count)
            try place(node("ff_notify", ["VALUE":"Producción"]), in: &events, under: limit, "BODY")
            try place(observe, in: &events, under: every)
            try place(node("ff_notify", ["VALUE":"Clima"]), in: &events, under: observe, "BODY")
            try place(button, in: &events, under: observe)
            let stock = try node("ff_if_stock", ["RESOURCE":"coal","VALUE":"60"])
            try place(stock, in: &events, under: button, "BODY")
            try place(change, in: &events, under: stock, "BODY")
            try place(node("ff_reset"), in: &events, under: change)
            try place(node("ff_notify", ["VALUE":"Fin"]), in: &events, under: stock)
            let output = try roundTrip(events).compile(catalog)
            try expect(output.lab.contains("$city") && output.lab.contains("world:temperature") &&
                       !output.lab.contains("\"sheet\"") && output.commands.isEmpty, "Destino de ciudad incorrecto")
            try Data(output.lab.utf8).write(to: out.appendingPathComponent("events.json"))
        }
        try test("Tipo propio, pestaña nativa y retirada de la instancia") {
            var ws = events
            try place(remove, in: &ws, under: button)
            try place(node("ff_notify", ["VALUE":"Retirado"]), in: &ws, under: remove, "BODY")
            try rejects("retirar una ciudad") { _ = try ws.compile(catalog) }
            try rejects("tipo inválido") { _ = try ws.compile(catalog, building: "demo") }
            let output = try roundTrip(ws).compile(catalog, building: building)
            try expect(output.lab.contains(building) && output.lab.contains("\"sheet\"") &&
                       output.lab.contains("Abastecer"), "Destino de tipo incorrecto")
            try Data(output.lab.utf8).write(to: out.appendingPathComponent("building-events.json"))
        }
        try test("Límites de acciones de ficha nativa") {
            var ws = events
            for value in ["Abastecer", "Título de botón demasiado largo", "<label>"] {
                var invalid = ws
                let extra = try node("ff_on_button", ["VALUE":value])
                try place(extra, in: &invalid, under: button)
                try place(node("ff_reset"), in: &invalid, under: extra, "BODY")
                try rejects(value) { _ = try invalid.compile(catalog, building:building) }
            }
            for title in ["Segundo","Tercero"] {
                let extra = try node("ff_on_button", ["VALUE":title])
                try place(extra, in: &ws, under: button)
                try place(node("ff_reset"), in: &ws, under: extra, "BODY")
                if title == "Segundo" { _ = try ws.compile(catalog, building:building) }
            }
            try rejects("tres botones de edificio") { _ = try ws.compile(catalog, building:building) }
            _ = try ws.compile(catalog)
        }
        try test("Saldos compatibles y un ajuste por evento") {
            var ws = events
            for value in ["0","51","-51","0.5"] {
                ws.nodes[change.id]?.fields["VALUE"] = value
                try rejects(value) { _ = try ws.compile(catalog) }
            }
            for key in FBWorkspace.materials {
                try ws.change(change.id, field:"RESOURCE", value:key, catalog:catalog)
                for value in ["1","5"] {
                    ws.nodes[change.id]?.fields["VALUE"] = value
                    _ = try ws.compile(catalog)
                }
            }
            try ws.change(change.id, field:"RESOURCE", value:"steamCores", catalog:catalog)
            ws.nodes[change.id]?.fields["VALUE"] = "2"
            try rejects("dos núcleos") { _ = try ws.compile(catalog) }
            try rejects("editar temperatura como recurso") {
                try ws.change(change.id, field:"RESOURCE", value:"temperature", catalog:catalog)
            }
            ws.nodes[change.id]?.fields["RESOURCE"] = "wood');"
            try rejects("recurso ajeno a la lista") { _ = try ws.compile(catalog) }
            ws = events
            try place(node("ff_change"), in: &ws, under: change)
            try rejects("ajuste doble") { _ = try ws.compile(catalog) }
            ws = events
            let loop = try node("ff_repeat")
            try place(loop, in: &ws, under: create, "BODY")
            try place(node("ff_change"), in: &ws, under: loop, "BODY")
            try rejects("ajuste repetido") { _ = try ws.compile(catalog) }
        }
        try test("Intervalos y receptores de eventos") {
            var ws = events
            for value in ["0","-1","1.5","14401"] {
                ws.nodes[every.id]?.fields["VALUE"] = value
                try rejects(value) { _ = try ws.compile(catalog) }
            }
            ws = events
            let dup = try node("ff_on_tick")
            try rejects("evento anidado") { try place(dup, in: &ws, under: every, "BODY") }
            try place(dup, in: &ws, under: button)
            try rejects("evento sin cuerpo") { _ = try ws.compile(catalog) }
            try place(node("ff_reset"), in: &ws, under: dup, "BODY")
            try rejects("dos relojes") { _ = try ws.compile(catalog) }
            ws = base
            try place(change, in: &ws, under: tent)
            try rejects("ajuste sin evento") { _ = try ws.compile(catalog) }
        }
        try test("Órdenes del mapa, cálculo y coexistencia con eventos y catálogo") {
            var ws = FBWorkspace()
            let stock = try node("ff_map_stock", ["RESOURCE":"Wood"])
            let sum = try node("ff_sum", ["VALUE":"36","RIGHT":"4"])
            try place(start, in: &ws)
            try place(stock, in: &ws, under: start)
            try place(sum, in: &ws, under: stock, "VALUE")
            let onlyMap = try roundTrip(ws).compile(catalog)
            let expected = FBCommand(owner:"ciudad", type:"ff_map_stock", fields:["RESOURCE":"Wood","VALUE":"40"])
            try expect(onlyMap.json.isEmpty && onlyMap.lab.isEmpty && onlyMap.commands == [expected], "Falta la orden de mapa")
            ws = events
            try place(tent, in: &ws, under: start)
            try place(stock, in: &ws, under: tent)
            try place(sum, in: &ws, under: stock, "VALUE")
            let all = try roundTrip(ws).compile(catalog)
            try expect(!all.json.isEmpty && !all.lab.isEmpty && all.commands == [expected], "Pérdida de datos mixtos")
        }
        try test("BehaviorLab, HUD y selector FrostUI") {
            var ws = FBWorkspace()
            let notify = try node("ff_notify", ["VALUE": "Buenos días"])
            let panel = try node("ff_hud", ["VALUE": "FFT1HUD"])
            let selector = try node("ff_selector", ["VALUE": "Elegir"])
            try place(start, in: &ws)
            try place(notify, in: &ws, under: start)
            try place(panel, in: &ws, under: notify)
            try place(selector, in: &ws, under: panel)
            let result = try ws.compile(catalog)
            let panels = try JSONSerialization.jsonObject(with: Data(result.panels.utf8)) as? [[String: [String: Any]]]
            try expect(panels?.first?["cityHUD"]?["prefix"] as? String == "FFT1HUD", "Prefijo de HUD incorrecto")
            try expect(result.lua.contains("FrostUI") && result.lua.contains("Elegir"), "Selector ausente")
            try expect(result.lab.contains("Buenos días"), "Aviso ausente")
            try Data(result.lab.utf8).write(to: out.appendingPathComponent("lab.json"))
            try place(node("ff_hud", ["VALUE": "FFT1HUD"]), in: &ws, under: selector)
            try rejects("prefijo de HUD repetido") { _ = try ws.compile(catalog) }
        }
        try test("Tamaño UTF-8 de las salidas independientes") {
            let json = String(repeating: "ñ", count: 65536)
            let lua = String(repeating: "ñ", count: 32768)
            try FBOutput.checkSize(json: json, lua: lua)
            try rejects("JSON superior a 128 KiB") { try FBOutput.checkSize(json: json + "a", lua: lua) }
            try rejects("Lua superior a 64 KiB") { try FBOutput.checkSize(json: json, lua: lua + "a") }
        }
        try test("Migración de campos, sombras y operadores antiguos") {
            let original = """
            {"blocks":{"languageVersion":0,"blocks":[
              {"type":"ff_start","fields":{"OWNER":"carpa"},"x":42,"y":50,
               "next":{"block":{"type":"ff_construction","fields":{"BUILDING":"Tent","RESOURCE":"wood"},
                 "inputs":{"VALUE":{"shadow":{"type":"ff_number","fields":{"VALUE":5}},
                   "block":{"type":"ff_sum","inputs":{"VALUE":{"block":{"type":"ff_number","fields":{"VALUE":2}}},
                     "RIGHT":{"shadow":{"type":"ff_number","fields":{"VALUE":6}}}}}}}}}}
            ]}}
            """
            let ws = try roundTrip(FBWorkspace.load(original, catalog: catalog))
            try expect(read(ws.compile(catalog)).mods["carpa"]?.changes == [tentKey: 8], "Se perdió la operación antigua")
            let first = ws.roots.first.flatMap { ws.nodes[$0] }
            try expect(first?.x == 42 && first?.y == 50, "Posición perdida")
        }
        try test("Recuperación legible de tipos retirados") {
            let original = """
            {"blocks":{"blocks":[{"type":"ff_start","fields":{"OWNER":"carpa"},
              "next":{"block":{"type":"ff_construction","fields":{"BUILDING":"Tent","RESOURCE":"wood"},
                "inputs":{"VALUE":{"block":{"type":"retirado","fields":{"VALUE":41}}}}}}}]}}
            """
            let ws = try roundTrip(FBWorkspace.load(original, catalog: catalog))
            let backup = ws.nodes.values.first { $0.type == "ff_unknown" }
            try expect(backup?.fields["LABEL"]?.contains("retirado") == true, "Falta la etiqueta de recuperación")
            try expect(backup?.fields["DATA"]?.contains("41") == true, "No se conservó el dato")
            try rejects("exportación de bloque obsoleto") { _ = try ws.compile(catalog) }
        }
        try test("Versión de esquema desconocida") {
            let text = #"{"schema":"FrostBlocks/99","nodes":{},"roots":[]}"#
            try rejects("formato futuro") { _ = try FBWorkspace.load(text, catalog: catalog) }
        }
        try test("Tipo retirado en un documento nativo") {
            var ws = base
            ws.nodes[tent.id]?.type = "ff_retirado"
            let restored = try FBWorkspace.load(ws.serialized(), catalog: catalog)
            try expect(restored.nodes[tent.id]?.type == "ff_unknown", "Tipo retirado sin respaldo")
            try expect(restored.nodes[tent.id]?.fields["DATA"]?.contains("wood") == true, "Falta el recurso original")
            try rejects("exportación con tipo retirado") { _ = try restored.compile(catalog) }
        }
        print("BLOCK_CORE_OK · \(passed) pruebas · \(catalog.templates.count) plantillas")
    }
}
