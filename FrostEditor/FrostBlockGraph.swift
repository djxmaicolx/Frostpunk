import Foundation

// Atomic canvas operations use document coordinates independent of zoom, pan or the window system.
struct FBSlot: Hashable {
    let parent: String
    let key: String
}

extension FBNode {
    var isExpression: Bool { ["ff_sum", "ff_multiply", "ff_variable"].contains(type) }
    var isHat: Bool { type == "ff_start" || type == "ff_define" }
    var isEvent: Bool { type.hasPrefix("ff_on_") }
}

extension FBWorkspace {
    func parent(of id: String) -> FBSlot? {
        for node in nodes.values {
            if let key = node.links.first(where: { $0.value == id })?.key {
                return FBSlot(parent: node.id, key: key)
            }
        }
        return nil
    }

    func descendants(_ id: String) -> Set<String> {
        var stack = [id], seen = Set<String>()
        while let current = stack.popLast() {
            if seen.insert(current).inserted, let node = nodes[current] {
                stack.append(contentsOf: node.links.values)
            }
        }
        return seen
    }

    func accepts(_ child: FBNode, at slot: FBSlot, catalog: FBCatalog) -> Bool {
        guard let parent = nodes[slot.parent], !child.isHat else { return false }
        if slot.key == "NEXT" {
            return !parent.isExpression && parent.type != "ff_define" && !child.isExpression
        }
        let input = catalog.templates[parent.type]?.inputs.first { $0.name == slot.key }
        switch input?.type {
        case "Number": return child.isExpression
        case "Statements":
            guard !child.isExpression else { return false }
            if parent.type == "ff_define" || child.type == "ff_unknown" { return true }
            return !child.isEvent && catalog.templates[child.type]?.target == "BehaviorLab"
        default: return false
        }
    }

    func validate(_ catalog: FBCatalog) throws {
        guard schema == "FrostBlocks/1" else { throw FBError("Formato de bloques incompatible.") }
        var seen = Set<String>()
        var pending = roots.map { ($0, false) }
        while let (id, inEvent) = pending.popLast() {
            guard !id.isEmpty, let node = nodes[id], node.id == id, seen.insert(id).inserted,
                  node.x.isFinite, node.y.isFinite else {
                throw FBError("El lienzo contiene una conexión repetida, circular o incompleta.")
            }
            guard node.type == "ff_unknown" || catalog.templates[node.type] != nil else {
                throw FBError("Falta la plantilla de \(node.type).")
            }
            if inEvent && node.isEvent {
                throw FBError("Coloca los eventos uno debajo de otro, fuera de las condiciones y de otros eventos.")
            }
            if inEvent && node.type != "ff_unknown" && catalog.templates[node.type]?.target != "BehaviorLab" {
                throw FBError("Dentro de un control solo se pueden colocar acciones de eventos.")
            }
            for (key, target) in node.links {
                guard let child = nodes[target], accepts(child, at: FBSlot(parent: id, key: key), catalog: catalog) else {
                    throw FBError("Conexión incompatible en \(node.type) · \(key).")
                }
                let inner = key == "BODY" ? node.type != "ff_define" : key == "NEXT" && inEvent
                pending.append((target, inner))
            }
        }
        guard nodes.count == seen.count else { throw FBError("Hay bloques sin raíz o con un ciclo.") }
    }

    private mutating func detach(_ id: String, successor: String? = nil) {
        if let source = parent(of: id) {
            nodes[source.parent]?.links[source.key] = successor
        } else if let i = roots.firstIndex(of: id) {
            if let next = successor {
                roots[i] = next
                if let old = nodes[id] {
                    nodes[next]?.x = old.x
                    nodes[next]?.y = old.y
                }
            } else {
                roots.remove(at: i)
            }
        }
    }

    private mutating func attach(_ id: String, at slot: FBSlot?, catalog: FBCatalog) throws {
        guard let first = nodes[id] else { throw FBError("Falta el bloque que se quiere colocar.") }
        if let slot {
            guard accepts(first, at: slot, catalog: catalog), !descendants(id).contains(slot.parent) else {
                throw FBError("Estos bloques no encajan.")
            }
            if let previous = nodes[slot.parent]?.links[slot.key] {
                guard !first.isExpression else { throw FBError("Retira primero el operador de esa entrada.") }
                var last = id
                while let next = nodes[last]?.links["NEXT"] { last = next }
                nodes[last]?.links["NEXT"] = previous
            }
            nodes[slot.parent]?.links[slot.key] = id
        } else {
            roots.append(id)
        }
        try validate(catalog)
    }

    mutating func insert(_ node: FBNode, at slot: FBSlot?, catalog: FBCatalog) throws {
        guard nodes[node.id] == nil, node.links.isEmpty else { throw FBError("Bloque nuevo inválido.") }
        var copy = self
        copy.nodes[node.id] = node
        try copy.attach(node.id, at: slot, catalog: catalog)
        self = copy
    }

    mutating func move(_ id: String, to slot: FBSlot?, catalog: FBCatalog) throws {
        var copy = self
        copy.detach(id)
        try copy.attach(id, at: slot, catalog: catalog)
        self = copy
    }

    mutating func remove(_ id: String) throws {
        guard let node = nodes[id] else { throw FBError("Falta el bloque.") }
        detach(id, successor: node.links["NEXT"])
        nodes[id]?.links["NEXT"] = nil
        for key in descendants(id) { nodes.removeValue(forKey: key) }
    }

    mutating func change(_ id: String, field: String, value: String, catalog: FBCatalog) throws {
        guard var node = nodes[id], let template = catalog.templates[node.type],
              let input = template.inputs.first(where: { $0.name == field && $0.type != "Statements" })
        else { throw FBError("El campo no existe.") }
        let group = catalog.groups[template.operation]
        if input.type == "Building" {
            guard let resources = group?[value], let first = resources.keys.sorted().first else {
                throw FBError("Edificio desconocido.")
            }
            if resources[node.fields["RESOURCE"] ?? ""] == nil { node.fields["RESOURCE"] = first }
        } else if input.type == "Resource" && group?[node.fields["BUILDING"] ?? ""]?[value] == nil {
            throw FBError("Recurso incompatible con el edificio.")
        } else if input.type == "Choice", template.target == "BehaviorLab", field == "RESOURCE",
                  !(node.type == "ff_on_change" ? Self.observations : Self.materials).contains(value) {
            throw FBError("Elige un recurso o una observación compatible.")
        }
        node.fields[field] = value
        nodes[id] = node
    }

    func fragment(_ id: String) -> FBWorkspace {
        var part = FBWorkspace()
        part.roots = [id]
        let copied = descendants(id)
        part.nodes = nodes.filter { copied.contains($0.key) }
        return part
    }

    mutating func paste(_ fragment: FBWorkspace, at slot: FBSlot?, catalog: FBCatalog) throws -> String {
        try fragment.validate(catalog)
        guard fragment.roots.count == 1, let root = fragment.roots.first else {
            throw FBError("Selecciona una sola pila.")
        }
        let ids = fragment.nodes.mapValues { _ in UUID().uuidString }
        var copy = self
        for (old, var node) in fragment.nodes {
            node.id = ids[old]!
            node.links = node.links.mapValues { ids[$0]! }
            copy.nodes[node.id] = node
        }
        let id = ids[root]!
        try copy.attach(id, at: slot, catalog: catalog)
        self = copy
        return id
    }
}
