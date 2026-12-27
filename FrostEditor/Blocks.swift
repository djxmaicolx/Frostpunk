import AppKit
import SwiftUI
import UniformTypeIdentifiers

// Overrides/Editor.json stores the editable canvas and its base inside the .frostmod project.
struct BlockDraft: Codable, Equatable {
    var workspace: String
    var base: String
    var fields: [String:[String]]
    var pending: Bool
    var programs: [String]
    var mapPatch: ProjectMapPatch?
    var properties: [BlockProperty]?
    var previous: Data?
    var linkedBase: String?
}

extension Studio {
    func blockFingerprint(building: String? = nil) throws -> String {
        if let building {
            guard extra.definitions.contains(where:{$0.id == building}) else { throw Problem("Este edificio ya no existe.") }
            return digest(try encode([building,extra.typeLogic?[building] ?? ""]))
        }
        var bytes = try encode(project)
        bytes.append(try encode(extra.blockPrograms))
        bytes.append(try encode(extra.behaviors))
        bytes.append(try encode(active))
        return digest(bytes)
    }

    // Only changes to fields owned by the canvas create conflicts.
    func linkedFingerprint(_ fields:[String:[String]], _ programs:[String]) throws -> String {
        var entries = [active]
        for (id,keys) in fields.sorted(by:{$0.key < $1.key}) where !keys.isEmpty {
            for key in keys.sorted() {
                let value = project.mods[id]?.changes[key]?.after
                entries.append(id+"."+key+"="+(value.map { String($0) } ?? ""))
            }
        }
        for id in programs.sorted() {
            let code = id == active ? extra.behaviors : extra.blockPrograms?[id]
            entries.append(id+"="+(code ?? ""))
        }
        return digest(try encode(entries))
    }

    // Preserve the version, dependencies, assets and fields outside the canvas.
    func applyBlocks(plan: String?, programs: [String:String], draft: BlockDraft,
                     building: String? = nil, commands: [FBCommand] = []) throws {
        guard draft.base == (try blockFingerprint(building:building)) else {
            throw Problem("El proyecto cambió. Revisa los cambios antes de volver a aplicar.")
        }
        var edit = try ProjectBlockEdit(studio:self,building:building,draft:draft,commands:commands)
        var written = [String:[String]]()
        var result = project
        if let building {
            guard plan == nil, programs.keys.allSatisfy({$0 == active}), draft.fields.isEmpty else {
                throw Problem("Usa el destino «Mod completo» para cambiar los originales.")
            }
            var docs = extra.typeLogic ?? [:]
            if !programs.isEmpty || !draft.programs.isEmpty {
                guard docs[building] == nil || !draft.programs.isEmpty else {
                    throw Problem("El edificio ya tiene un programa avanzado. No se ha sustituido.")
                }
                docs[building] = programs[active]
                edit.extra.typeLogic = docs.isEmpty ? nil : docs
            }
        } else {
            for (id,keys) in draft.fields {
                for key in keys { result.mods[id]?.changes[key] = nil }
            }
            if let plan {
                let edits = try engine.load(Data(plan.utf8))
                for (id,mod) in edits.mods {
                    written[id] = mod.changes.keys.sorted()
                    var target = result.mods[id] ?? Mod()
                    target.changes.merge(mod.changes) { _, value in value }
                    result.mods[id] = target
                }
            }
            var logic = extra.blockPrograms ?? [:]
            var main = extra.behaviors
            for id in draft.programs where programs[id] == nil {
                if id == active {main = nil} else {logic[id] = nil}
            }
            for (id,raw) in programs {
                if id == active {
                    if main != nil && !draft.programs.contains(id) {
                        throw Problem("El mod ya tiene lógica. Conserva su programa o usa otro identificador.")
                    }
                    main = raw
                } else {
                    if logic[id] != nil && !draft.programs.contains(id) { throw Problem("El mod " + id + " ya tiene otro programa.") }
                    logic[id] = raw
                    if result.mods[id] == nil { result.mods[id] = Mod() }
                }
            }
            result = try engine.load(encode(result))
            edit.extra.behaviors = main
            edit.extra.blockPrograms = logic.isEmpty ? nil : logic
        }
        if result != project { projects.push(result) }
        if edit.extra.trees != extra.trees { treeHistory.push(edit.extra.trees) }
        if edit.extra.behaviors != extra.behaviors && logicSlot == nil { behaviorHistory.push(edit.extra.behaviors) }
        if edit.map != maps.now { maps.now = edit.map }
        if edit.extra != extra { extra = edit.extra }
        var saved = draft
        saved.base = try blockFingerprint(building:building)
        saved.programs = programs.keys.sorted()
        saved.fields = written
        saved.mapPatch = edit.patch
        saved.properties = edit.properties.isEmpty ? nil : edit.properties
        saved.pending = false
        saved.previous = nil
        saved.linkedBase = building == nil ? try linkedFingerprint(written,saved.programs) : nil
        setDraft(saved,building:building)
        report = "Bloques aplicados · Pendiente de validar"
    }
}

// Validate each SDK request in an isolated process without opening sockets.
enum FrostHostBridge {
    static func run(_ input: Data) throws -> [String:Any] {
        let task = Process(), request = Pipe(), response = Pipe()
        task.executableURL = URL(fileURLWithPath:"/usr/bin/python3")
        task.arguments = ["-IB",EditorRuntime.code.appendingPathComponent("FrostHostBridge.py").path]
        task.environment = EditorRuntime.environment
        task.standardInput = request
        task.standardOutput = response
        try task.run()
        try request.fileHandleForWriting.write(contentsOf:input)
        try request.fileHandleForWriting.close()
        let raw = response.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0, let result = try JSONSerialization.jsonObject(with:raw) as? [String:Any]
        else {throw Problem("No se pudo validar con el SDK local.")}
        return result
    }
}

// Python checks the SDK contract and runs BehaviorLab on behalf of the native editor.
extension FrostHostBridge {
    static func check(_ output: FBOutput) throws -> [String:Any] {
        var request: [String:Any] = ["method":"export"]
        if !output.json.isEmpty { request["json"] = output.json }
        if !output.lab.isEmpty {
            request["lab"] = try JSONSerialization.jsonObject(with: Data(output.lab.utf8))
        }
        let result = try run(JSONSerialization.data(withJSONObject: request))
        if let message = result["error"] as? String { throw FBError(message) }
        guard output.json.isEmpty || result["json"] is String else { throw FBError("El SDK no devolvió un plan.") }
        return result
    }
}

final class BlockSession: ObservableObject {
    let studio: Studio
    let scope: BlockScope
    var building: String? { scope.building }
    var item: BuildingType? { studio.extra.definitions.first { $0.id == building } }
    var stored: BlockDraft? { studio.blockDraft(building) }
    var title: String { item?.blockName ?? studio.active }
    private var mapPatch: ProjectMapPatch?
    private var properties: [BlockProperty]?
    @Published var area: BlockArea
    @Published var focus: String?
    @Published var inspector = 0
    @Published var stale = false
    var buildingChoices = [String:[(String,String)]]()
    var references = [String:[String:String]]()
    var mapChoices = [String:[(String,String)]]()
    var catalog: FBCatalog!
    private(set) var graph = FBWorkspace()
    private var base = ""
    private var fields = [String:[String]]()
    private var managed = [String]()
    private struct Snapshot {
        var graph: FBWorkspace
        var fields: [String:[String]]
        var programs: [String]
        var patch: ProjectMapPatch?
        var properties: [BlockProperty]?
    }
    private var snapshot: Snapshot { Snapshot(graph:graph, fields:fields, programs:managed, patch:mapPatch, properties:properties) }
    private var past = [Snapshot](), future = [Snapshot]()
    private var baseline: FBWorkspace?
    private var baselineDraft: BlockDraft?
    private var job: DispatchWorkItem?
    private let queue = DispatchQueue(label: "FrostEditor.Blocks.validation", qos: .userInitiated)
    private var generation = 0
    @Published var output: FBOutput?
    @Published var plan: String?
    @Published var message = ""
    @Published var failed = false
    @Published var ready = false
    @Published var advanced = false
    @Published var search = ""
    @Published var selected: String?
    @Published var preview = true
    @Published var tab = 0
    @Published var zoom: CGFloat = 1
    @Published var revision = 0
    weak var canvas: BlockCanvas?
    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }
    var orphanCount: Int { graph.roots.filter { graph.nodes[$0]?.isHat == false }.count }

    init(_ studio: Studio) {
        self.studio = studio
        scope = studio.blockScope
        area = studio.blockScope.area
        focus = studio.blockScope.focus
        do {
            catalog = try FBCatalog(folder: EditorRuntime.code.appendingPathComponent("BlocksSDK/Catalog"))
            indexFields()
            try loadProject()
        } catch { failure(error) }
    }

    func failure(_ error: Error) {
        message = error.localizedDescription
        failed = true
    }

    func loadProject(rebuild: Bool = false) throws {
        let fresh = try studio.blockFingerprint(building:building)
        if !rebuild, let draft = stored {
            graph = try FBWorkspace.load(draft.workspace, catalog: catalog)
            base = draft.base
            if building == nil, !draft.pending, base != fresh, let linked = draft.linkedBase,
               try studio.linkedFingerprint(draft.fields,draft.programs) == linked {
                base = fresh
            }
            fields = draft.fields
            managed = draft.programs
            mapPatch = draft.mapPatch
            properties = draft.properties
        } else {
            graph = try catalog.project(building != nil ? [:] : studio.project.mods.mapValues { $0.changes.mapValues(\.after) }, owner: studio.active)
            base = fresh
            fields = building != nil ? [:] : studio.project.mods.mapValues { $0.changes.keys.sorted() }
            managed = []
            mapPatch = nil
            properties = nil
            if rebuild { studio.setDraft(nil,building:building) }
        }
        baseline = graph
        baselineDraft = stored
        past.removeAll()
        future.removeAll()
        advanced = graph.nodes.values.contains { catalog.templates[$0.type]?.tier == "advanced" }
        selected = graph.roots.first
        canvas?.resetView()
        update()
    }

    private func draft() throws -> BlockDraft {
        var result = BlockDraft(workspace: try graph.serialized(), base: base, fields: fields, pending: true, programs: managed, mapPatch:mapPatch,properties:properties)
        if let prior = baselineDraft { result.previous = prior.pending ? prior.previous : try JSONEncoder().encode(prior) }
        return result
    }

    private func persist() throws {
        if graph == baseline { studio.setDraft(baselineDraft,building:building) }
        else { studio.setDraft(try draft(),building:building) }
    }

    func edit(independent: Bool = false, _ body: (inout FBWorkspace) throws -> Void) {
        do {
            var next = graph
            try body(&next)
            try next.validate(catalog)
            guard next != graph else { return }
            past.append(snapshot)
            future.removeAll()
            graph = next
            if independent {
                // Examples and imports write only the fields they contain.
                fields = [:]
                managed = []
                mapPatch = nil
                properties = nil
            }
            try persist()
            update()
        } catch { failure(error) }
    }

    func undo(_ redo: Bool) {
        if redo {
            guard let next = future.popLast() else { return }
            past.append(snapshot)
            graph = next.graph
            fields = next.fields
            managed = next.programs
            properties = next.properties
            mapPatch = next.patch
        } else {
            guard let prev = past.popLast() else { return }
            future.append(snapshot)
            graph = prev.graph
            fields = prev.fields
            managed = prev.programs
            properties = prev.properties
            mapPatch = prev.patch
        }
        do { try persist(); update() } catch { failure(error) }
    }

    func change(_ id: String, _ key: String, _ value: String) {
        edit { try $0.change(id, field: key, value: value, catalog: catalog) }
    }

    func replace(_ next: FBWorkspace) {
        edit(independent:true) { $0 = next }
        advanced = advanced || graph.nodes.values.contains { catalog.templates[$0.type]?.tier == "advanced" }
        selected = graph.roots.first
        canvas?.resetView()
    }

    func example(_ name: String) throws {
        try replace(catalog.example(name, owner: studio.active))
    }

    func update() {
        revision += 1
        if let id = selected, graph.nodes[id] == nil { selected = nil }
        job?.cancel()
        generation += 1
        let current = generation
        ready = false
        failed = false
        output = nil
        plan = nil
        canvas?.needsDisplay = true
        do {
            stale = try studio.blockFingerprint(building:building) != base
            if !stale && (graph.nodes.isEmpty || (graph.nodes.count == 1 && graph.nodes.values.first?.type == "ff_start")) {
                message = "Añade una acción bajo el inicio o elige un ejemplo."
                return
            }
            if building != nil {
                let starts = graph.nodes.values.filter { $0.type == "ff_start" }
                guard starts.count == 1, starts.first?.fields["OWNER"] == studio.active else {
                    throw FBError("Usa un único inicio con el nombre del mod activo · " + studio.active)
                }
            }
            let product = try graph.compile(catalog,building:building)
            output = product
            if stale { throw FBError("El proyecto cambió. Revisa los cambios antes de aplicar.") }
            if building != nil && (!product.json.isEmpty || !product.lua.isEmpty) {
                throw FBError("Los cambios de originales e interfaz pertenecen al destino «Mod completo».")
            }
            _ = try ProjectBlockEdit(studio:studio,building:building,draft:draft(),commands:product.commands)
            if !product.json.isEmpty { _ = try studio.engine.load(Data(product.json.utf8)) }
            if !product.commands.isEmpty && product.json.isEmpty && product.lab.isEmpty {
                ready = true
                message = "Ajustes de proyecto · " + String(product.commands.count)
                return
            }
            guard !product.json.isEmpty || !product.lab.isEmpty else {
                message = "Guarda la interfaz por separado para su controlador nativo."
                return
            }
            message = "Validando con el SDK…"
            let validation = DispatchWorkItem { [weak self] in
                let result = Result { try FrostHostBridge.check(product) }
                DispatchQueue.main.async {
                    guard let self, self.generation == current else { return }
                    switch result {
                    case .success(let check):
                        self.plan = check["json"] as? String
                        self.ready = true
                        let count = check["changes"] as? Int ?? 0
                        var notes = [String]()
                        if !product.commands.isEmpty { notes.append("Ajustes · " + String(product.commands.count)) }
                        if count > 0 { notes.append(count == 1 ? "1 cambio" : "\(count) cambios") }
                        if let frames = check["frames"] as? Int { notes.append("\(frames) pasos en BehaviorLab") }
                        self.message = notes.joined(separator:" · ")
                    case .failure(let error): self.failure(error)
                    }
                }
            }
            job = validation
            queue.asyncAfter(deadline: .now()+0.16, execute: validation)
        } catch { failure(error) }
    }

    func apply() throws {
        guard ready, let output else { throw FBError("Espera a que termine la validación.") }
        var programs = [String:String]()
        if !output.lab.isEmpty {
            guard let lab = try JSONSerialization.jsonObject(with: Data(output.lab.utf8)) as? [String:Any],
                  let mods = lab["mods"] as? [[String:Any]] else { throw FBError("Programa incompleto.") }
            for mod in mods {
                guard let id = mod["id"] as? String, let logic = mod["behavior"] as? [String:Any] else {
                    throw FBError("Falta la lógica del mod.")
                }
                programs[id] = String(decoding: try JSONSerialization.data(withJSONObject: logic, options: .sortedKeys), as: UTF8.self)
            }
        }
        try studio.applyBlocks(plan: plan, programs: programs, draft: draft(),building:building,commands:output.commands)
        guard let saved = stored else { throw FBError("No se guardó el lienzo.") }
        // Undo affects the diagram. Keep bindings to the fields actually applied to the project.
        for i in past.indices {
            past[i].fields = saved.fields
            past[i].programs = saved.programs
            past[i].patch = saved.mapPatch
            past[i].properties = saved.properties
        }
        for i in future.indices {
            future[i].fields = saved.fields
            future[i].programs = saved.programs
            future[i].patch = saved.mapPatch
            future[i].properties = saved.properties
        }
        baseline = graph
        baselineDraft = saved
        base = saved.base
        fields = saved.fields
        managed = saved.programs
        mapChoices.removeAll()
        mapPatch = saved.mapPatch
        properties = saved.properties
        failed = false
        message = "Aplicado al mod. Ya puedes validar y exportar el ZIP."
        if !output.panels.isEmpty || output.lua.contains(".selector(") { message += " Guarda la interfaz por separado." }
    }

    // Detaching keeps the applied data and leaves a draft. Check conflicts again on the next apply.
    func detach() throws {
        base = try studio.blockFingerprint(building:building)
        if stale { managed = [] }
        fields = [:]
        mapPatch = nil
        properties = nil
        past.removeAll()
        future.removeAll()
        baseline = nil
        studio.setDraft(try draft(),building:building)
        update()
    }

    func confirmDetach() {
        if dialog("¿Desvincular lo aplicado?", "Se conserva el dibujo como borrador y se dejan los cambios aplicados en sus fichas. Para volver a aplicar la lógica tendrás que resolver cualquier programa existente.", "Desvincular") {
            do { try detach() } catch { failure(error) }
        }
    }

    func clear() throws {
        guard !fields.values.allSatisfy(\.isEmpty) || !managed.isEmpty || mapPatch != nil || properties?.isEmpty == false else {
            throw FBError("No hay cambios del lienzo que retirar.")
        }
        try studio.applyBlocks(plan: nil, programs: [:], draft: draft(),building:building)
        studio.setDraft(nil,building:building)
        try loadProject()
    }

    func revertDraft() throws {
        guard let draft = stored, draft.pending else { return }
        let prior = try draft.previous.map { try JSONDecoder().decode(BlockDraft.self,from:$0) }
        if let prior {
            guard !prior.pending, prior.previous == nil else { throw FBError("La copia del programa es incompatible.") }
            _ = try FBWorkspace.load(prior.workspace,catalog:catalog)
        }
        studio.setDraft(prior,building:building)
        try loadProject()
    }

    func discard() -> Bool {
        stored == nil ||
        dialog("¿Sustituir este lienzo?", "Se conserva lo aplicado en las fichas. Guarda una copia si quieres conservar el dibujo y sus vínculos.", "Continuar")
    }

    func open() throws {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "frostblocks") ?? .data, .json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let next = try FBWorkspace.load(String(contentsOf: url, encoding: .utf8), catalog: catalog)
        if discard() { replace(next) }
    }

    var source: String {
        guard let output else { return "" }
        switch tab {
        case 0: return output.json
        case 1: return output.lua
        case 2: return output.lab
        case 3: return output.panels
        default:
            guard !output.commands.isEmpty,let data = try? encode(output.commands) else { return "" }
            return String(decoding:data,as:UTF8.self)
        }
    }

    func save(copy: Bool) throws {
        let panel = NSSavePanel()
        let value: String
        if copy {
            panel.nameFieldStringValue = studio.active + (building.map { "-" + String($0.prefix(8)) } ?? "") + ".frostblocks"
            value = try graph.serialized()
        } else {
            panel.nameFieldStringValue = ["Gameplay.json","Gameplay.lua","BehaviorLab.json","FrostUI.json","ProjectCommands.json"][tab]
            value = tab == 0 ? (plan ?? "") : source
        }
        guard !value.isEmpty, panel.runModal() == .OK, let url = panel.url else { return }
        try Data(value.utf8).write(to: url, options: .atomic)
    }
}

