import Foundation

// Each building and mod owns its canvas. Palette filters leave document IDs intact.
enum BlockArea: String, CaseIterable {
    case all = "Todos", catalog = "Edificios", map = "Mapa", events = "Eventos", stories = "Historias"
    case research = "Investigaciones", laws = "Leyes", code = "Lógica"
    var symbol: String {
        switch self {
        case .all: return "square.grid.2x2"
        case .catalog: return "building.2"
        case .map: return "map"
        case .events: return "bolt"
        case .stories: return "text.book.closed"
        case .research: return "gearshape.2"
        case .laws: return "book"
        case .code: return "function"
        }
    }
}

struct BlockScope: Hashable {
    var building: String?
    var area = BlockArea.all
    var focus: String?
}

struct BlockRoute: Hashable {
    let session: UUID
    let scope: BlockScope
}

extension Studio {
    func openProjectBlocks(_ area: BlockArea = .all, focus: String? = nil) {
        blockScope = BlockScope(area:area,focus:focus)
        section = .blocks
    }
    func openCatalogBlocks(_ id: String) { openProjectBlocks(.catalog,focus:id) }
    func openTypeBlocks(_ type: BuildingType) {
        blockScope = BlockScope(building:type.id)
        section = .blocks
    }
    func programSelection() {
        switch section {
        case .editor:
            if let type = currentType { openTypeBlocks(type) }
            else { openCatalogBlocks(focusedRecipe ?? picked) }
        case .map:
            if let type = extra.definitions.first(where: { $0.id == activeObject?.previewType }) { openTypeBlocks(type) }
            else { openProjectBlocks(.map) }
        case .research: openProjectBlocks(.research,focus:treeSelection)
        case .events: openProjectBlocks(.events,focus:treeSelection)
        case .laws: openProjectBlocks(.laws,focus:treeSelection)
        case .blocks: break
        default: openProjectBlocks()
        }
    }
    func blockDraft(_ building: String?) -> BlockDraft? {
        if let building { return extra.typeBlocks?[building] }
        return extra.blocks
    }
    func setDraft(_ draft: BlockDraft?, building: String?) {
        guard let building else { extra.blocks = draft; return }
        guard extra.definitions.contains(where: { $0.id == building }) else { return }
        var docs = extra.typeBlocks ?? [:]
        docs[building] = draft
        extra.typeBlocks = docs.isEmpty ? nil : docs
    }
}

// Preserve unrelated card edits when recompiling or removing blocks.
struct BlockProperty: Codable, Equatable {
    let id, key: String
    let before: Data?
    let after: Data

    static func bytes(_ value: Any?) throws -> Data? {
        guard let value else { return nil }
        return try JSONSerialization.data(withJSONObject:value, options:[.sortedKeys,.fragmentsAllowed])
    }

    static func write(_ value: Any, id:String, key:String, to row:inout [String:Any], changes:inout [BlockProperty]) throws {
        guard !changes.contains(where: { $0.id == id && $0.key == key }),
              let data = try bytes(value) else { throw FBError("Dos bloques cambian el mismo campo · " + key) }
        changes.append(BlockProperty(id:id,key:key,before:try bytes(row[key]),after:data))
        row[key] = value
    }

    func restore(_ row:inout [String:Any]) throws {
        guard try Self.bytes(row[key]) == after else {
            throw FBError("Se editó «" + key + "» fuera del lienzo. Revisa la ficha o desvincula los bloques antes de aplicar.")
        }
        row[key] = try before.map { try JSONSerialization.jsonObject(with:$0, options:.fragmentsAllowed) }
    }
}

extension BuildingType {
    var blockName: String { title.isEmpty ? "Edificio sin nombre · " + id.prefix(6) : title }
    mutating func program(_ commands:[FBCommand], previous:[BlockProperty], studio:Studio) throws -> [BlockProperty] {
        var row = try JSONSerialization.jsonObject(with:JSONEncoder().encode(self)) as! [String:Any]
        var prices = (row["costs"] as? [String:Any]) ?? [:]
        let editable = ["menuEnabled","categoryOverride","requirementOverride","asset"]
        for patch in previous {
            if patch.id == "costs", costs[patch.key] != nil { try patch.restore(&prices) }
            else if patch.id == id, editable.contains(patch.key) { try patch.restore(&row) }
            else { throw FBError("La función de este edificio ha cambiado. Revisa los costes vinculados.") }
        }
        var changes = [BlockProperty]()
        for cmd in commands {
            guard cmd.owner == studio.active else { throw FBError("Este edificio pertenece al mod activo.") }
            let f = cmd.fields
            let key: String, value: Any
            switch cmd.type {
            case "ff_type_cost":
                guard let resource = f["RESOURCE"], let price = costs[resource], price != 0 else {
                    throw FBError("Elige un recurso de la función nativa de este edificio.")
                }
                let field = Field(group:"construction",resource:resource,type:resource=="hours" ? "float32":"int32",base:price)
                let amount = try field.parse(f["VALUE"] ?? "")
                try BlockProperty.write(amount,id:"costs",key:resource,to:&prices,changes:&changes)
                continue
            case "ff_type_visible":
                key = "menuEnabled"
                value = try ProjectTreeBlocks.flag(f)
            case "ff_type_category":
                guard let category = f["CATEGORY"], category != "Recetas", !category.isEmpty,
                      studio.items.values.contains(where: { $0.visible && $0.category == category }) else { throw FBError("Categoría no válida.") }
                key = "categoryOverride"
                value = category
            case "ff_type_research":
                guard let tech = f["TECH"], studio.engine.technologies[tech] != nil else { throw FBError("Investigación desconocida.") }
                key = "requirementOverride"
                value = tech
            case "ff_type_asset":
                guard let asset = f["ASSET"], studio.extra.assets.contains(where: { $0.id == asset && !$0.png }) else {
                    throw FBError("Importa un modelo en Proyecto y elígelo en el bloque.")
                }
                key = "asset"
                value = asset
            default: throw FBError("Usa el destino «Mod completo» para editar el mapa o los originales.")
            }
            try BlockProperty.write(value,id:id,key:key,to:&row,changes:&changes)
        }
        row["costs"] = prices
        self = try JSONDecoder().decode(Self.self,from:JSONSerialization.data(withJSONObject:row))
        return changes
    }
}

// Read the single JSON object in Base.js without executing it, using the same IDs and names as the cards.
struct ProjectTreeBlocks {
    typealias Row = [String:Any]
    static let shared = ProjectTreeBlocks()
    var campaignTrees = [String:CampaignTree]()
    var names = [String:[String:String]]()
    var options = [String:[(String,String)]]()
    init() {
        guard let text = try? String(contentsOf:EditorRuntime.cache.appendingPathComponent("Trees/Base.js"),encoding:.utf8),
              text.hasPrefix("const DATA="), text.hasSuffix(";"),
              let data = try? JSONSerialization.jsonObject(with:Data(text.dropFirst(11).dropLast().utf8)) as? Row,
              let rows = data["catalog"] as? [String:[Row]] else { return }
        campaignTrees=CampaignTree.read(data,rows)
        let labels = data["labels"] as? [String:String] ?? [:]
        // Optional text may be null. Only the first title matters.
        func localized(_ row:Row) -> String {
            let first = (row["texts"] as? [Any])?.first as? String
            return (labels[first ?? (row["display"] as? String ?? "")] ?? "")
                .trimmingCharacters(in:.whitespacesAndNewlines)
        }
        let dilemmas = (rows["dilemma"] ?? []).reduce(into:[String:String]()) { result,row in
            if let id = row["id"] as? String { result[id] = localized(row) }
        }
        // Nested effects can lead to multiple dilemmas. Avoid assigning a misleading single title.
        func collect(_ effects: [Row], into ids: inout Set<String>) {
            for effect in effects {
                if let id = effect["dilemma"] as? String { ids.insert(id) }
                if let children = effect["effects"] as? [Row] { collect(children,into:&ids) }
            }
        }
        for kind in ["tech","law","event","dilemma"] {
            var dict = [String:String]()
            for row in rows[kind] ?? [] {
                guard let id = row["id"] as? String, let name = row["name"] as? String else { continue }
                let title = localized(row)
                dict[id] = title.isEmpty ? name : title
                if kind == "event", let effects = row["effects"] as? [Row] {
                    var ids = Set<String>()
                    collect(effects,into:&ids)
                    if ids.count == 1, let key = ids.first, let text = dilemmas[key], !text.isEmpty {
                        dict[id] = text + " · " + name
                    }
                }
            }
            let duplicates = Dictionary(grouping:dict.keys,by:{ dict[$0]! })
            for (name,ids) in duplicates where ids.count > 1 {
                for id in ids { dict[id] = name + " · " + id.prefix(6) }
            }
            names[kind] = dict
            options[kind] = dict.map { ($0.key,$0.value) }.sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }
        }
    }
    static func flag(_ fields:[String:String]) throws -> Bool {
        guard let state = fields["STATE"], ["on","off"].contains(state) else { throw FBError("Elige Sí o No.") }
        return state == "on"
    }
    static func apply(_ commands:[FBCommand], previous:[BlockProperty], trees:inout String?) throws -> [BlockProperty] {
        if commands.isEmpty && previous.isEmpty { return [] }
        var rows = [Row]()
        if let raw = trees {
            guard let plan = try JSONSerialization.jsonObject(with:Data(raw.utf8)) as? Row, plan["schema"] as? String == "FrostTrees/1",
                  let original = plan["changes"] as? [Row] else { throw FBError("Documento de eventos incompatible.") }
            rows = original
        }
        for patch in previous {
            guard let index = rows.firstIndex(where: { $0["id"] as? String == patch.id }),
                  var set = rows[index]["set"] as? Row,
                  ["hours","signable","enabled","modal","probability","display","description"].contains(patch.key)
            else { throw FBError("Se ha retirado una entrada del lienzo desde otra ficha.") }
            try patch.restore(&set)
            rows[index]["set"] = set
            if set.isEmpty && rows[index]["copy"] == nil && (rows[index]["campaigns"] as? Row ?? [:]).isEmpty { rows.remove(at:index) }
        }
        var result = [BlockProperty]()
        for cmd in commands {
            let f = cmd.fields, n = Double(f["VALUE"] ?? "") ?? .nan
            let kind:String, key:String, value:Any
            switch cmd.type {
            case "ff_tree_hours":
                guard n.isFinite && (0...100000).contains(n) else { throw FBError("Duración de investigación no válida.") }
                (kind,key,value) = ("tech","hours",n)
            case "ff_tree_sign": (kind,key,value) = ("law","signable",try flag(f))
            case "ff_tree_law": (kind,key,value) = ("law","enabled",try flag(f))
            case "ff_tree_event": (kind,key,value) = ("event","enabled",try flag(f))
            case "ff_tree_chance":
                guard (0...100).contains(n) else { throw FBError("La probabilidad debe estar entre 0 y 100 %.") }
                (kind,key,value) = ("event","probability",n/100)
            case "ff_tree_pause": (kind,key,value) = ("dilemma","modal",try flag(f))
            case "ff_tree_title","ff_tree_body":
                guard let text = f["VALUE"], !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
                      text.count <= 8192, !text.contains("\0") else { throw FBError("Revisa el texto del dilema.") }
                (kind,key,value) = ("dilemma",cmd.type == "ff_tree_title" ? "display":"description",["$text":text])
            default: throw FBError("Acción de historia desconocida.")
            }
            guard let id = f[kind.uppercased()], shared.names[kind]?[id] != nil else { throw FBError("Elige una entrada del catálogo actual.") }
            let index = rows.firstIndex(where: { $0["id"] as? String == id }) ?? rows.count
            if index == rows.count { rows.append(["type":kind,"id":id,"set":Row()]) }
            guard rows[index]["type"] as? String == kind, var set = rows[index]["set"] as? Row else { throw FBError("Tipo de entrada incorrecto.") }
            try BlockProperty.write(value,id:id,key:key,to:&set,changes:&result)
            rows[index]["set"] = set
        }
        let data = try JSONSerialization.data(withJSONObject:["schema":"FrostTrees/1","changes":rows],options:[.sortedKeys,.withoutEscapingSlashes])
        guard data.count <= 1_048_576 else { throw FBError("El documento de historias supera 1 MiB.") }
        trees = rows.isEmpty ? nil : String(decoding:data,as:UTF8.self)
        return result
    }
}

// Validate copies before committing any changes. Preview and Apply follow the same path.
struct ProjectBlockEdit {
    var map: MapFile
    var extra: Extras
    var patch: ProjectMapPatch?
    var properties: [BlockProperty] = []

    init(studio: Studio, building: String?, draft: BlockDraft, commands: [FBCommand]) throws {
        map = studio.maps.now
        extra = studio.extra
        guard commands.allSatisfy({ $0.owner == studio.active }) else {
            throw FBError("Las acciones de proyecto deben ir bajo el inicio de " + studio.active + ".")
        }
        if let building {
            guard let index = extra.definitions.firstIndex(where:{ $0.id == building }) else { throw FBError("El edificio ya no existe.") }
            var item = extra.definitions[index]
            properties = try item.program(commands, previous:draft.properties ?? [], studio:studio)
            extra.types?[index] = item
        } else {
            if let prior = draft.mapPatch { try ProjectMapBlocks.restore(prior,to:&map,studio:studio) }
            let maps = commands.filter { $0.type.hasPrefix("ff_map_") }
            let trees = commands.filter { $0.type.hasPrefix("ff_tree_") }
            let campaign=commands.filter{$0.type.hasPrefix("ff_campaign_")}
            let prior=draft.properties ?? []
            let linked=prior.filter{$0.id.hasPrefix("campaign/")}
            guard maps.count + trees.count + campaign.count == commands.count else { throw FBError("Selecciona un edificio propio para aplicar estos bloques.") }
            if !maps.isEmpty { patch = try ProjectMapBlocks.apply(maps,to:&map,studio:studio) }
            properties = try ProjectTreeBlocks.apply(trees,previous:prior.filter{!$0.id.hasPrefix("campaign/")},trees:&extra.trees)
            if !campaign.isEmpty || !linked.isEmpty {
                guard var current=extra.campaign else {throw FBError("Abre o crea una campaña en Guía.")}
                properties += try current.program(campaign,previous:linked)
                try CampaignEpisode.validate(current.chapters)
                extra.campaign=current
            }
            if extra.campaign != nil, maps.contains(where:{!["ff_map_time","ff_map_technology"].contains($0.type) || ["available","unavailable"].contains($0.fields["STATE"] ?? "")}) {
                throw FBError("Elige en Guía los perfiles de esta campaña. El mapa de origen se conserva.")
            }
        }
    }
}
