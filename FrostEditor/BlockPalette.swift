import AppKit
import SwiftUI

private let eventNames = ["steamCores":"Núcleos","rawFood":"Alimentos crudos","foodRations":"Raciones",
                          "temperature":"Temperatura","weatherIndex":"Clima","paused":"Pausa","scenario":"Escenario"]

extension BlockSession {
    var areas: [BlockArea] {
        building == nil ? BlockArea.allCases : [.all,.catalog,.events,.code]
    }
    var focusTitle: String? {
        guard let focus, !focus.isEmpty else { return nil }
        if scope.area == .catalog { return studio.items[focus]?.name }
        for kind in ["tech","law","event","dilemma"] {
            if let name = ProjectTreeBlocks.shared.names[kind]?[focus] { return name }
        }
        return nil
    }
    func options(_ type:String,_ key:String,fields:[String:String]) -> [(String,String)] {
        if type.hasPrefix("ff_campaign_") {return CampaignDraft.choices(key,studio:studio)}
        if studio.extra.campaign != nil && type=="ff_map_technology" && key=="STATE" {
            return [("researched","Investigada"),("unresearched","Sin investigar")]
        }
        if type.hasPrefix("ff_map_") {
            let code = type + "." + key
            if let cached = mapChoices[code] { return cached }
            let result = ProjectMapBlocks.choices(type,key,studio:studio)
            mapChoices[code] = result
            return result
        }
        if type.hasPrefix("ff_tree_"), key != "STATE" {
            return ProjectTreeBlocks.shared.options[key.lowercased()] ?? []
        }
        if let op = catalog.templates[type]?.operation, let group = catalog.groups[op] {
            if key == "BUILDING" { return buildingChoices[op] ?? [] }
            return (group[fields["BUILDING"] ?? ""] ?? [:]).keys.sorted().map { ($0,resources[$0] ?? $0) }
        }
        switch key {
        case "TECH": return ProjectMapBlocks.choices("ff_map_technology",key,studio:studio)
        case "CATEGORY":
            let names = Set(studio.items.values.filter { $0.visible && $0.category != "Recetas" && !$0.category.isEmpty }.map(\.category))
            return names.sorted().map { ($0,$0) }
        case "STATE":
            if type == "ff_tree_event" { return [("on","Activo"),("off","Inactivo")] }
            if type == "ff_tree_law" { return [("on","Activa"),("off","Inactiva")] }
            return [("on","Sí"),("off","No")]
        case "ASSET": return studio.extra.assets.filter { !$0.png }.map { ($0.id,$0.name) }
        case "RESOURCE":
            let keys: [String]
            if type == "ff_type_cost" { keys = (item?.costs ?? [:]).filter { $0.value > 0 }.keys.sorted() }
            else { keys = type == "ff_on_change" ? FBWorkspace.observations : FBWorkspace.materials }
            return keys.map { ($0,eventNames[$0] ?? resources[$0] ?? $0) }
        default: return []
        }
    }

    func indexFields() {
        for (op,group) in catalog.groups {
            var names = [String:String]()
            for (name,fields) in group {
                guard let key = fields.values.first?.key else { continue }
                let id = String(key.prefix(32))
                guard let record = studio.items[id], record.visible else { continue }
                names[name] = record.name
                references[op,default:[:]][id] = name
            }
            let grouped = Dictionary(grouping:names.keys,by:{ names[$0]! })
            for (name,keys) in grouped where keys.count > 1 {
                for key in keys { names[key] = name + " · " + key }
            }
            buildingChoices[op] = names.map { ($0.key,$0.value) }.sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }
        }
    }
    func label(_ node:FBNode,_ input:FBInput) -> String {
        let raw = node.fields[input.name] ?? input.initial
        if input.type == "Choice" || input.type == "Building" || input.type == "Resource" {
            if node.type.hasPrefix("ff_tree_"),input.name != "STATE" {
                return ProjectTreeBlocks.shared.names[input.name.lowercased()]?[raw] ?? "Elegir…"
            }
            if input.name == "TECH" { return studio.engine.technologies[raw] ?? "Elegir…" }
            if node.type.hasPrefix("ff_campaign_"),input.name == "EPISODE" {
                return options(node.type,input.name,fields:node.fields).first { $0.0 == raw }?.1 ?? "Elegir evento…"
            }
            return options(node.type,input.name,fields:node.fields).first { $0.0 == raw }?.1 ?? (raw.isEmpty ? "Elegir…" : raw)
        }
        return raw
    }
    func description(_ node:FBNode) -> String {
        guard let template = catalog.templates[node.type] else { return node.fields["LABEL"] ?? node.type }
        return tr(template.messageEs).split(separator:" ").compactMap { part -> String? in
            if part.first == "%",let index = Int(part.dropFirst()),index > 0,index <= template.inputs.count {
                let input = template.inputs[index-1]
                if input.type == "Statements" { return nil }
                return label(node,input)
            }
            return String(part)
        }.joined(separator:" ")
    }
    func group(_ t:FBTemplate) -> BlockArea {
        if t.operation.hasPrefix("type_") || catalog.groups[t.operation] != nil { return .catalog }
        if t.operation.hasPrefix("map_") { return .map }
        if t.target == "BehaviorLab" { return .events }
        if t.category == "Historias" || t.category == "Campaña" { return .stories }
        if t.category == "Investigaciones" { return .research }
        if t.category == "Leyes" { return .laws }
        return .code
    }

    // Target the selected item as soon as the user picks a palette example.
    func paletteNode(_ t:FBTemplate) -> FBNode? {
        let type = t.blockId
        if area != .all && group(t) != area { return nil }
        guard var node = try? catalog.make(type) else { return nil }
        if type == "ff_start" {
            if area == .all && !advanced && graph.nodes.values.contains(where:{$0.type=="ff_start"}) { return nil }
            node.fields["OWNER"] = studio.active
        }
        if building != nil {
            if catalog.groups[t.operation] != nil || t.target == "Lua" || type == "ff_start" && graph.nodes.values.contains(where:{$0.type=="ff_start"}) { return nil }
            if ![BlockArea.catalog,.events,.code].contains(group(t)) { return nil }
        } else if type.hasPrefix("ff_type_") || type == "ff_on_remove" { return nil }
        if type.hasPrefix("ff_campaign_") {
            guard let draft=studio.extra.campaign else {return nil}
            if ["ff_campaign_materials","ff_campaign_upkeep","ff_campaign_route"].contains(type) && !draft.site {return nil}
            if node.fields["EPISODE"] != nil {
                guard let first=draft.chapters.first else {return nil}
                node.fields["EPISODE"]=(draft.chapters.first(where:{$0.id.uuidString==focus}) ?? first).id.uuidString
            }
        }
        if type == "ff_type_cost" {
            let keys = options(type,"RESOURCE",fields:[:]).map(\.0)
            guard let first = keys.first else { return nil }
            node.fields["RESOURCE"] = keys.contains("wood") ? "wood" : first
        }
        if type == "ff_type_asset" {
            guard let first = studio.extra.assets.first(where: { !$0.png }) else { return nil }
            node.fields["ASSET"] = item?.asset.isEmpty == false ? item?.asset : first.id
        }
        if type.hasPrefix("ff_map_") {
            if studio.extra.customGround != nil { return nil }
            if studio.extra.campaign != nil && !["ff_map_time","ff_map_technology"].contains(type) {return nil}
            if type == "ff_map_move" {
                let options = options(type,"POINT",fields:[:])
                guard let point = options.first(where:{ $0.0 == studio.selected }) ?? options.first else { return nil }
                node.fields["POINT"] = point.0
            } else if studio.city.preset == nil { return nil }
            if type == "ff_map_temperature",studio.city.id == "0d8ed6c5" { node.fields["VALUE"] = "0" }
        }
        if let group = catalog.groups[t.operation] {
            if let focus, scope.area == .catalog {
                let ids = [focus] + studio.recipeIDs(focus)
                guard let key = ids.compactMap({ references[t.operation]?[$0] }).first, let fields = group[key] else { return nil }
                node.fields["BUILDING"] = key
                if fields[node.fields["RESOURCE"] ?? ""] == nil {
                    node.fields["RESOURCE"] = fields.keys.sorted().first
                }
            } else if !(buildingChoices[t.operation] ?? []).contains(where: { $0.0 == node.fields["BUILDING"] }) {
                guard let first = buildingChoices[t.operation]?.first?.0 else { return nil }
                node.fields["BUILDING"] = first
                node.fields["RESOURCE"] = group[first]?.keys.sorted().first
            }
        }
        if type.hasPrefix("ff_tree_"),let focus,!focus.isEmpty,
           let key = t.inputs.first?.name,ProjectTreeBlocks.shared.names[key.lowercased()]?[focus] != nil {
            node.fields[key] = focus
        }
        return node
    }

    var paletteTemplates:[FBTemplate] {
        let order = ["Inicio","Campaña","Mi edificio","Construcción","Economía","Mapa","Eventos","Acciones","Control",
                     "Historias","Investigaciones","Leyes","Variables","Operadores","Funciones","Interfaz"]
        let operations = ["construction","capacity","production","consumption","gathering","upkeep","map_stock",
                          "map_population","map_time","map_temperature","map_building","map_technology","map_move",
                          "type_cost","type_asset","on_create","on_tick","on_change","on_button","on_remove",
                          "notify","change","count","reset","set","variable","define","call"]
        func position(_ t:FBTemplate) -> (Int,Int,String) {
            (order.firstIndex(of:t.category) ?? 99,operations.firstIndex(of:t.operation) ?? 99,t.blockId)
        }
        return catalog.templates.values.sorted { position($0) < position($1) }
    }
}

// Keyboard search avoids scrolling through thousands of events.
struct BlockChoiceList: View {
    let choices:[(String,String)]
    let current:String
    let choose:(String)->Void
    @State private var query = ""
    @FocusState private var focused: Bool
    var body: some View {
        let rows = choices.filter { query.isEmpty || $0.1.localizedStandardContains(query) || $0.0.localizedStandardContains(query) }
        VStack(alignment:.leading,spacing:9) {
            TextField(tr("Buscar por nombre o identificador"),text:$query).focused($focused)
                .textFieldStyle(.roundedBorder).onSubmit { if let first = rows.first { choose(first.0) } }
            Text(tr("\(rows.count) resultados")).font(.caption).foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(alignment:.leading,spacing:3) {
                    ForEach(rows,id:\.0) { pair in
                        Button { choose(pair.0) } label: {
                            HStack {
                                Image(systemName:pair.0 == current ? "checkmark.circle.fill":"circle")
                                Text(tr(pair.1)).multilineTextAlignment(.leading).lineLimit(2)
                                Spacer()
                            }.padding(6).contentShape(Rectangle())
                        }.buttonStyle(.plain).help(tr(pair.0))
                    }
                }
            }
        }.padding(12).frame(width:370,height:330).onAppear { focused = true }
    }
}
