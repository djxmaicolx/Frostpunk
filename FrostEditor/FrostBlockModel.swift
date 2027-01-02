import Foundation

// Shared data contract with no paths or UI types.
struct FBError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct FBNode: Codable, Equatable {
    var id = UUID().uuidString
    var type: String
    var fields: [String: String] = [:]
    var links: [String: String] = [:]
    var enabled = true
    var x: Double = 30
    var y: Double = 38
}

struct FBWorkspace: Codable, Equatable {
    var schema = "FrostBlocks/1"
    var nodes: [String: FBNode] = [:]
    var roots: [String] = []

    func serialized() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(self), as: UTF8.self)
    }

    static func load(_ text: String, catalog: FBCatalog) throws -> FBWorkspace {
        let data = Data(text.utf8)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw FBError("Archivo de bloques inválido.")
        }
        var workspace = FBWorkspace()
        if let schema = object["schema"] {
            guard schema as? String == workspace.schema else {
                throw FBError("Esta versión de FrostEditor no reconoce el formato de bloques.")
            }
            workspace = try JSONDecoder().decode(Self.self, from: data)
            try workspace.recoverUnknown(catalog)
            for (id, node) in workspace.nodes where node.type == "ff_campaign_reward" && node.fields["ANSWER"] == nil {
                workspace.nodes[id]?.fields["ANSWER"] = "1"
            }
        } else {
            // Build 62 projects and their copies used nested trees.
            guard let container = object["blocks"] as? [String: Any],
                  let stacks = container["blocks"] as? [[String: Any]] else {
                throw FBError("Falta el programa de bloques.")
            }
            for stack in stacks {
                let id = try workspace.readLegacy(stack, catalog)
                workspace.roots.append(id)
            }
        }
        try workspace.validate(catalog)
        return workspace
    }
}

struct FBInput: Decodable {
    let name: String
    let type: String
    let initial: String
    let dependsOn: String?
    let shadowBlock: String?

    private enum CodingKeys: String, CodingKey {
        case name, type, dependsOn, shadowBlock, initial = "default"
    }

    init(from decoder: Decoder) throws {
        let row = try decoder.container(keyedBy: CodingKeys.self)
        name = try row.decode(String.self, forKey: .name)
        type = try row.decode(String.self, forKey: .type)
        dependsOn = try row.decodeIfPresent(String.self, forKey: .dependsOn)
        shadowBlock = try row.decodeIfPresent(String.self, forKey: .shadowBlock)
        if type == "Number" {
            initial = fbDecimal(try row.decode(Double.self, forKey: .initial))
        } else {
            initial = try row.decode(String.self, forKey: .initial)
        }
    }
}

private func fbDecimal(_ value: Double) -> String {
    if let integer = Int64(exactly: value) { return String(integer) }
    return String(value)
}

struct FBTemplate: Decodable {
    let templateVersion: Int
    let blockId, operation, category, messageEs, target, tier, verificationStatus: String
    let inputs: [FBInput]

    private static let campaignFields = [
        "campaign_date": ["UNIT", "EPISODE", "VALUE"],
        "campaign_materials": ["STATE"],
        "campaign_profile": ["PROFILE", "SCENE"],
        "campaign_reward": ["EPISODE", "ANSWER", "STOCK", "VALUE"],
        "campaign_route": ["VISIT"],
        "campaign_text": ["TEXT", "EPISODE", "VALUE"],
        "campaign_upkeep": ["VALUE"]
    ]

    func checkCampaignTemplate() throws {
        guard operation.hasPrefix("campaign_") else { return }
        guard target == "FrostProject/1", category == "Campaña",
              Self.campaignFields[operation] == inputs.map(\.name),
              inputs.allSatisfy({ input in
                  let type = input.name == "VALUE" ? (operation == "campaign_text" ? "Text" : "Number") : "Choice"
                  return input.type == type && (input.name != "ANSWER" || input.initial == "1")
              }) else {
            throw FBError("Plantilla de campaña incompatible · " + blockId)
        }
    }
}

struct FBField: Decodable {
    let key: String
    let base: Double
    let integer: Bool
    let module: String
}

struct FBCatalog {
    typealias Groups = [String: [String: [String: FBField]]]
    private struct Profile: Decodable {
        let groups: Groups
        let profile, selector: String
    }

    let templates: [String: FBTemplate]
    let groups: Groups
    let profile: String
    let selector: String
    let hud: [String: Any]

    init(folder: URL) throws {
        let data = try Data(contentsOf: folder.appendingPathComponent("catalog.json"))
        let decoder = JSONDecoder()
        let catalog = try decoder.decode(Profile.self, from: data)
        groups = catalog.groups
        profile = catalog.profile
        selector = catalog.selector
        guard let raw = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let panel = raw["hud"] as? [String: Any], panel["cityHUD"] is [String: Any] else {
            throw FBError("Falta la plantilla del HUD.")
        }
        hud = panel
        var entries: [String: FBTemplate] = [:]
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        for name in names.sorted() where name.hasPrefix("ff_") && name.hasSuffix(".json") {
            let path = folder.appendingPathComponent(name)
            let row = try decoder.decode(FBTemplate.self, from: Data(contentsOf: path))
            let inputs = row.inputs
            guard name == row.blockId + ".json", row.blockId == "ff_" + row.operation,
                  row.templateVersion == 1, entries[row.blockId] == nil,
                  !row.category.isEmpty, !row.messageEs.isEmpty,
                  ["basic", "advanced"].contains(row.tier),
                  ["play_verified", "offline_verified", "experimental"].contains(row.verificationStatus),
                  ["FrostGameplay/1", "BehaviorLab", "Lua", "FrostProject/1"].contains(row.target),
                  Set(inputs.map(\.name)).count == inputs.count else {
                throw FBError("Plantilla de bloques inválida o duplicada · " + name)
            }
            try row.checkCampaignTemplate()
            for input in inputs {
                switch input.type {
                case "Number" where input.shadowBlock == "ff_number",
                     "Text" where input.shadowBlock == "ff_text",
                     "Building", "Resource", "Statements", "Owner", "Choice": break
                default: throw FBError("Entrada no admitida en " + name + " · " + input.name)
                }
            }
            if let group = groups[row.operation] {
                guard inputs.map(\.type) == ["Building", "Resource", "Number"],
                      inputs.map(\.name) == ["BUILDING", "RESOURCE", "VALUE"],
                      inputs[1].dependsOn == inputs[0].name,
                      group[inputs[0].initial]?[inputs[1].initial] != nil else {
                    throw FBError("Plantilla incompatible con el perfil · " + name)
                }
            }
            entries[row.blockId] = row
        }
        guard entries["ff_start"]?.operation == "start" else { throw FBError("Falta la plantilla de inicio.") }
        templates = entries
    }

    func make(_ type: String) throws -> FBNode {
        guard let template = templates[type] else { throw FBError("Bloque desconocido · " + type) }
        var node = FBNode(type: type)
        for input in template.inputs where input.type != "Statements" {
            node.fields[input.name] = input.initial
        }
        return node
    }

    private func action(_ op: String, _ target: String, _ resource: String, _ value: Double) throws -> FBNode {
        guard groups[op]?[target]?[resource] != nil, value.isFinite,
              let template = templates.values.first(where: { $0.operation == op }) else {
            throw FBError("Falta un campo del catálogo · " + target + " / " + resource)
        }
        var node = try make(template.blockId)
        node.fields = ["BUILDING": target, "RESOURCE": resource, "VALUE": fbDecimal(value)]
        return node
    }

    private func append(_ actions: [FBNode], owner: String, y: Double, to workspace: inout FBWorkspace) throws {
        var head = try make("ff_start")
        head.fields["OWNER"] = owner
        head.y = y
        workspace.roots.append(head.id)
        var last = head
        for action in actions {
            last.links["NEXT"] = action.id
            workspace.nodes[last.id] = last
            last = action
        }
        workspace.nodes[last.id] = last
    }

    func example(_ name: String, owner: String) throws -> FBWorkspace {
        let kitchen = "recipe/Canteen_FoodRations_standard"
        var steps: [FBNode]
        switch name {
        case "Tent":
            steps = [try action("construction", "Tent", "wood", 5)]
        case "Depot":
            steps = [try action("capacity", "ResourceDepot", "wood", 600)]
        case "Kitchen":
            steps = [try action("production", kitchen, "food_rations", 7)]
        case "WinterBalance":
            steps = try [action("construction", "Tent", "wood", 5), action("construction", "Tent", "hours", 0.75)]
            guard let capacity = groups["capacity"]?["ResourceDepot"] else { throw FBError("Falta el depósito.") }
            for (resource, field) in capacity.sorted(by: { $0.key < $1.key }) {
                steps.append(try action("capacity", "ResourceDepot", resource, field.base * 2))
            }
            steps += try [action("gathering", "Sawmill", "wood", 10), action("consumption", kitchen, "raw_food", 3),
                          action("production", kitchen, "food_rations", 7),
                          action("production", "recipe/[Reconquest]Vault_Multitasking", "steel", 6)]
        default: throw FBError("Ejemplo desconocido · " + name)
        }
        var workspace = FBWorkspace()
        try append(steps, owner: owner, y: 38, to: &workspace)
        return workspace
    }

    func project(_ mods: [String: [String: Double]], owner: String) throws -> FBWorkspace {
        var index: [String: (String, String, String)] = [:]
        for (op, buildings) in groups {
            for (target, fields) in buildings {
                for (resource, field) in fields {
                    index[field.key] = (op, target, resource)
                }
            }
        }
        var workspace = FBWorkspace()
        var y = 38.0
        for (id, changes) in mods.sorted(by: { $0.key < $1.key }) where !changes.isEmpty {
            let steps = try changes.sorted(by: { $0.key < $1.key }).map { key, value -> FBNode in
                guard let (group, target, resource) = index[key] else { throw FBError("Campo desconocido · " + key) }
                return try action(group, target, resource, value)
            }
            try append(steps, owner: id, y: y, to: &workspace)
            y += 110 + Double(steps.count) * 64
        }
        if workspace.roots.isEmpty { try append([], owner: owner, y: y, to: &workspace) }
        return workspace
    }
}

// Retired templates remain inactive. Show unknown operator inputs as roots instead of inventing a value.
private extension FBWorkspace {
    mutating func recoverUnknown(_ catalog: FBCatalog) throws {
        let retired = Set(nodes.values.filter { $0.type != "ff_unknown" && catalog.templates[$0.type] == nil }.map(\.id))
        guard !retired.isEmpty else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        for id in nodes.keys.sorted() {
            guard var node = nodes[id], node.id == id else { throw FBError("Identidad de bloque incorrecta.") }
            let missing = retired.contains(id)
            if missing {
                let data = try encoder.encode(node)
                node.fields = ["LABEL": node.type, "DATA": String(decoding: data, as: UTF8.self)]
                node.type = "ff_unknown"
            }
            for (slot, target) in node.links.sorted(by: { $0.key < $1.key }) where slot != "NEXT" {
                if missing || (slot != "BODY" && retired.contains(target)) {
                    node.links[slot] = nil
                    roots.append(target)
                }
            }
            nodes[id] = node
        }
    }

    typealias Legacy = [String: Any]

    mutating func readLegacy(_ raw: Legacy, _ catalog: FBCatalog) throws -> String {
        guard let type = raw["type"] as? String else { throw FBError("Bloque antiguo sin tipo.") }
        let fields = raw["fields"] as? Legacy ?? [:]
        var node: FBNode
        if catalog.templates[type] == nil {
            var original = raw
            original["next"] = nil
            let data = try JSONSerialization.data(withJSONObject: original, options: [.sortedKeys, .withoutEscapingSlashes])
            node = FBNode(type: "ff_unknown", fields: [
                "LABEL": fields["LABEL"] as? String ?? type,
                "DATA": String(decoding: data, as: UTF8.self)
            ])
        } else {
            node = try catalog.make(type)
            for (key, value) in fields {
                node.fields[key] = try Self.legacyValue(value)
            }
        }
        if let id = raw["id"] as? String { node.id = id }
        guard !node.id.isEmpty, nodes[node.id] == nil else { throw FBError("Identificador de bloque vacío o repetido.") }
        if let x = raw["x"] as? Double { node.x = x }
        if let y = raw["y"] as? Double { node.y = y }
        node.enabled = raw["enabled"] as? Bool != false && raw["disabled"] as? Bool != true &&
            (raw["disabledReasons"] as? [String] ?? []).isEmpty
        // Reserve the ID before reading descendants to prevent reuse.
        nodes[node.id] = node
        if node.type != "ff_unknown", let inputs = raw["inputs"] as? [String: Legacy] {
            for (slot, input) in inputs.sorted(by: { $0.key < $1.key }) {
                // Keep the fallback value even when an operator is connected.
                for source in ["shadow", "block"] {
                    guard let child = input[source] as? Legacy else { continue }
                    if let type = child["type"] as? String, ["ff_number", "ff_text"].contains(type) {
                        guard let literal = (child["fields"] as? Legacy)?["VALUE"] else {
                            throw FBError("Falta el valor del bloque · " + slot)
                        }
                        node.fields[slot] = try Self.legacyValue(literal)
                    } else {
                        let id = try readLegacy(child, catalog)
                        if nodes[id]?.type == "ff_unknown" && slot != "BODY" {
                            roots.append(id)
                        } else {
                            node.links[slot] = id
                        }
                    }
                }
            }
        }
        if let next = (raw["next"] as? Legacy)?["block"] as? Legacy {
            node.links["NEXT"] = try readLegacy(next, catalog)
        }
        nodes[node.id] = node
        return node.id
    }

    static func legacyValue(_ value: Any) throws -> String {
        if let text = value as? String { return text }
        if let number = value as? Double, number.isFinite { return fbDecimal(number) }
        throw FBError("Valor de bloque incompatible.")
    }
}
