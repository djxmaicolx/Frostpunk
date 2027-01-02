import Foundation

// Store only the field written so both point axes and technology states remain independently editable.
struct ProjectMapPatch: Codable, Equatable {
    fileprivate enum Key: Codable, Hashable {
        case stock(String), people(String), buildings(String), hour, minute, temperature
        case available(String), researched(String), x(String), z(String)
    }

    fileprivate struct Change: Codable, Equatable {
        let key: Key
        let previous: Double?
        let written: Double?
        let previousIndex: Int?
    }

    let scene: String
    fileprivate let hadDesign: Bool
    fileprivate let hadRules: Bool
    fileprivate let changes: [Change]
}

enum ProjectMapBlocks {
    private typealias Key = ProjectMapPatch.Key

    // Generate this compact list from the FrostMaps profile.
    private struct Options: Decodable {
        struct Weather: Decodable {
            let minute: Int
            let degrees: [Int]
        }
        let weather: [String:[Weather]]
        let buildings: [String]
    }

    private static let options: Options? = {
        let path = EditorRuntime.code.appendingPathComponent("BlocksSDK/MapChoices.json")
        guard let data = try? readSmall(path) else { return nil }
        return try? JSONDecoder().decode(Options.self, from: data)
    }()
    static func startingDegrees(_ city:String)->[Int] {
        options?.weather[city]?.first?.degrees ?? []
    }
    private static let people = ["Workers":"Obreros", "Specialists":"Ingenieros", "Children":"Niños", "Automaton":"Autómatas"]

    static func choices(_ type: String, _ key: String, studio: Studio) -> [(String,String)] {
        switch (type, key) {
        case ("ff_map_stock","RESOURCE"):
            return initialStock.map { ($0.key,$0.value) }.sorted { $0.1 < $1.1 }
        case ("ff_map_population","GROUP"):
            return people.map { ($0.key,$0.value) }.sorted { $0.1 < $1.1 }
        case ("ff_map_time","UNIT"):
            return [("hour","Horas"),("minute","Minutos")]
        case ("ff_map_technology","STATE"):
            return [("researched","Investigada"),("unresearched","Sin investigar"),
                    ("available","Disponible"),("unavailable","No disponible")]
        case ("ff_map_technology","TECH"):
            let names = studio.engine.technologies
            let counts = Dictionary(grouping: names.keys, by: { names[$0] ?? "" })
            let current = Set(studio.rules.available)
            return names.map { id, title in
                let duplicate = (counts[title]?.count ?? 0) > 1
                let label = duplicate ? title + " · " + id.prefix(6) : title
                return (id, label)
            }.sorted {
                let left = current.contains($0.0), right = current.contains($1.0)
                return left != right ? left : $0.1.localizedStandardCompare($1.1) == .orderedAscending
            }
        case ("ff_map_building","BUILDING"):
            return (options?.buildings ?? []).compactMap { id -> (String,String)? in
                guard let item = studio.items[id], item.visible else { return nil }
                return (id,item.name)
            }.sorted { $0.1 < $1.1 }
        case ("ff_map_move","AXIS"):
            return [("x","X"),("z","Z")]
        case ("ff_map_move","POINT"):
            var counts = [String:Int]()
            return studio.activePoints.compactMap { point in
                guard point.local != true else { return nil }
                counts[point.kind, default:0] += 1
                let pos = studio.maps.now.moves[point.id]?.after ?? point.pos
                let name = point.kind + " " + String(counts[point.kind]!)
                return (point.id, name + " · " + String(format:"%.1f / %.1f", pos[0], pos[1]))
            }
        default: return []
        }
    }

    private static func parse(_ command: FBCommand) throws -> (Key,Double?) {
        let fields = command.fields
        func field(_ key: String) throws -> String {
            guard let value = fields[key], !value.isEmpty else { throw FBError("Completa la selección en el bloque de mapa.") }
            return value
        }
        if command.type == "ff_map_technology" {
            let tech = try field("TECH")
            switch fields["STATE"] {
            case "available": return (.available(tech),1)
            case "unavailable": return (.available(tech),0)
            case "researched": return (.researched(tech),1)
            case "unresearched": return (.researched(tech),0)
            default: throw FBError("Elige el estado inicial de la tecnología.")
            }
        }
        let value = try decimal(field("VALUE"))
        switch command.type {
        case "ff_map_stock": return (.stock(try field("RESOURCE")),value)
        case "ff_map_population": return (.people(try field("GROUP")),value)
        case "ff_map_building": return (.buildings(try field("BUILDING")),value == 0 ? nil : value)
        case "ff_map_temperature": return (.temperature,value)
        case "ff_map_time":
            switch fields["UNIT"] {
            case "hour": return (.hour,value)
            case "minute": return (.minute,value)
            default: throw FBError("Indica si el reloj de inicio cambia las horas o los minutos.")
            }
        case "ff_map_move":
            let point = try field("POINT")
            switch fields["AXIS"] {
            case "x": return (.x(point),Double(Float(value)))
            case "z": return (.z(point),Double(Float(value)))
            default: throw FBError("Elige el eje X o Z del punto de mapa.")
            }
        default: throw FBError("Bloque de mapa desconocido.")
        }
    }

    // Validate all changes and removals together on a copy before replacing the map.
    private struct Edit {
        let studio: Studio
        let city: City
        let points: [String:Marker]
        var file: MapFile
        var rules: InitialRules
        var usesRules = false

        init(_ file: MapFile, _ studio: Studio) throws {
            guard !studio.trial.active else { throw FBError("Termina la prueba de ciudad para cambiar el mapa.") }
            guard file.scene == studio.city.id, file.sha == studio.city.sha else {
                throw FBError("El mapa ha cambiado. Revisa la escena del proyecto.")
            }
            self.studio = studio
            self.file = file
            city = studio.city
            points = Dictionary(uniqueKeysWithValues: city.points.map { ($0.id,$0) })
            rules = file.layout.rules ?? city.preset ?? InitialRules(scenario:"custom",mode:studio.mode)
        }

        func index(_ key: Key) -> Int? {
            switch key {
            case .available(let id): return rules.available.firstIndex(of:id)
            case .researched(let id): return rules.researched.firstIndex(of:id)
            default: return nil
            }
        }

        func title(_ key: Key) -> String {
            switch key {
            case .stock(let id): return initialStock[id] ?? id
            case .people(let id): return people[id] ?? id
            case .buildings(let id): return studio.items[id]?.name ?? id
            case .hour: return "Hora inicial"
            case .minute: return "Minuto inicial"
            case .temperature: return "Temperatura inicial"
            case .available(let id), .researched(let id): return studio.engine.technologies[id] ?? id
            case .x(let id), .z(let id):
                return (points[id]?.kind ?? "Punto") + (key == .x(id) ? " · X" : " · Z")
            }
        }

        mutating func write(_ key: Key, _ value: Double?, at index: Int? = nil) throws -> Double? {
            switch key {
            case .x(let id), .z(let id):
                guard let point = points[id], point.local != true, let value,
                      studio.extra.customGround?.roots.contains(id) != false else {
                    throw FBError("El punto no pertenece a esta escena. Selecciona otro en Mover.")
                }
                guard !studio.extra.locked.contains(id) else { throw FBError("Desbloquea primero el punto en la jerarquía del mapa.") }
                let axis = key == .x(id) ? 0 : 1
                var position = file.moves[id]?.after ?? point.pos
                let previous = position[axis]
                position[axis] = value
                try file.move(point, to: position)
                return previous
            default: break
            }

            guard let preset = city.preset else {
                throw FBError("Las condiciones iniciales solo se exportan en campaña. En Infinito puedes mover puntos del mapa.")
            }
            guard preset.scenario == rules.scenario, rules.mode == "campaign" else {
                throw FBError("En Mapa → Inicio selecciona las reglas de " + city.name(studio.mode) + ".")
            }
            usesRules = true
            func integer(_ range: ClosedRange<Int>, _ label: String) throws -> Int {
                guard let value, let result = Int(exactly:value), range.contains(result) else {
                    throw FBError("\(label) admite enteros entre \(range.lowerBound) y \(range.upperBound).")
                }
                return result
            }
            func count() throws -> Int? {
                if value == nil { return nil }
                return try integer(0...1_000_000,"La cantidad")
            }
            switch key {
            case .stock(let id):
                guard initialStock[id] != nil else { throw FBError("Recurso inicial desconocido.") }
                let previous = rules.supplies[id]
                rules.supplies[id] = try count()
                return previous.map(Double.init)
            case .people(let id):
                guard people[id] != nil else { throw FBError("Grupo de población desconocido.") }
                let previous = rules.population[id]
                rules.population[id] = try count()
                return previous.map(Double.init)
            case .buildings(let id):
                guard options?.buildings.contains(id) == true, studio.items[id]?.visible == true else {
                    throw FBError("Ese edificio necesita colocación manual. Elige otro en Edificios adicionales.")
                }
                let previous = rules.buildings[id]
                rules.buildings[id] = try count()
                return previous.map(Double.init)
            case .hour:
                let previous = rules.hour
                rules.hour = try integer(0...23,"La hora")
                return Double(previous)
            case .minute:
                let previous = rules.minute
                rules.minute = try integer(0...59,"El minuto")
                return Double(previous)
            case .temperature:
                let previous = rules.temperature
                rules.temperature = try integer(-200...60,"La temperatura")
                return Double(previous)
            case .available(let id), .researched(let id):
                guard studio.engine.technologies[id] != nil else { throw FBError("La tecnología no figura en el catálogo.") }
                let path = key == .available(id) ? \InitialRules.available : \InitialRules.researched
                let selected = try integer(0...1,"El estado") == 1
                let previous = rules[keyPath:path].contains(id)
                if selected && !previous {
                    // Imported documents may have a different order.
                    let ids = rules[keyPath:path]
                    let pos = index ?? ids.firstIndex(where:{ $0 > id }) ?? ids.count
                    rules[keyPath:path].insert(id,at:max(0,min(pos,ids.count)))
                } else if !selected && previous {
                    rules[keyPath:path].removeAll { $0 == id }
                }
                return previous ? 1 : 0
            case .x, .z: throw FBError("Coordenada incompatible.")
            }
        }

        mutating func finish(removing patch: ProjectMapPatch? = nil) throws -> MapFile {
            if usesRules {
                var layout = file.layout
                if patch?.hadRules == false && rules == city.preset {
                    layout.rules = nil
                } else {
                    guard let timeline = options?.weather[city.id] else {
                        throw FBError("Falta el perfil de clima de la campaña. Revisa el paquete del editor.")
                    }
                    guard let weather = timeline.last(where: { $0.minute <= rules.hour * 60 + rules.minute }) else {
                        let time = timeline.map(\.minute).min() ?? 0
                        throw FBError("La campaña admite horas desde las " + String(format:"%02d:%02d.",time/60,time%60))
                    }
                    guard weather.degrees.contains(rules.temperature) else {
                        let temperatures = weather.degrees.map(String.init).joined(separator:", ")
                        throw FBError("Temperaturas admitidas en " + city.name(studio.mode) + " · " + temperatures + " °C.")
                    }
                    guard rules.buildings.values.reduce(layout.objects.count,+) <= 65_535 else {
                        throw FBError("Reduce la cantidad de edificios iniciales.")
                    }
                    layout.rules = rules
                }
                if patch?.hadDesign == false && layout == MapDesign() { file = file.compatible }
                else { file.setDesign(layout) }
            }
            try city.checkFramework(file)
            if let layout = file.design { try studio.engine.validateDesign(layout, city:city) }
            try Polar(studio.extra.construction(studio.engine,city),city,file,studio.mode,
                      imported:studio.extra.instances).validateStreets()
            guard try encode(file).count <= 1_048_576 else { throw FBError("El diseño del mapa supera 1 MB.") }
            return file
        }
    }

    @discardableResult
    static func apply(_ commands: [FBCommand], to map: inout MapFile, studio: Studio) throws -> ProjectMapPatch? {
        let actions = commands.filter { $0.type.hasPrefix("ff_map_") }
        guard !actions.isEmpty else { return nil }
        var edit = try Edit(map,studio)
        var changes = [ProjectMapPatch.Change]()
        var seen = Set<Key>()
        for action in actions {
            guard action.owner == studio.active else {
                throw FBError("El mapa pertenece al mod activo · " + studio.active)
            }
            let (key,value) = try parse(action)
            guard seen.insert(key).inserted else { throw FBError("Dos bloques cambian el mismo dato del mapa · " + edit.title(key)) }
            let index = edit.index(key)
            let previous = try edit.write(key,value)
            changes.append(.init(key:key, previous:previous, written:value, previousIndex:index))
        }
        let patch = ProjectMapPatch(scene:map.scene, hadDesign:map.design != nil,
                                    hadRules:map.layout.rules != nil, changes:changes)
        map = try edit.finish()
        return patch
    }

    static func restore(_ patch: ProjectMapPatch, to map: inout MapFile, studio: Studio) throws {
        guard map.scene == patch.scene else { throw FBError("El lienzo se aplicó en otro mapa. Revisa la escena antes de continuar.") }
        var edit = try Edit(map,studio)
        for change in patch.changes.reversed() {
            let current = try edit.write(change.key,change.previous,at:change.previousIndex)
            guard current == change.written else {
                throw FBError("Se modificó «" + edit.title(change.key) + "» en Mapa. Revisa el cambio o desvincula el lienzo antes de aplicar.")
            }
        }
        map = try edit.finish(removing:patch)
    }
}
