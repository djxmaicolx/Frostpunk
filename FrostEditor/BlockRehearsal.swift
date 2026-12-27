import SwiftUI

// Resume the last sample with isolated VM state to avoid repeating clicks or spending materials twice.
struct BlockTrial {
    typealias Row = [String:Any]
    struct Action: Identifiable {
        let mod, target, event, label: String
        var id: String { mod + "/" + target + "/" + event }
    }
    enum Step { case start, sample, advance, update, press(Action), remove }
    static let names = ["coal":"Carbón", "wood":"Madera", "steel":"Acero", "steamCores":"Núcleos",
                        "rawFood":"Alimentos crudos", "foodRations":"Raciones"]
    var materials = [String:Int]()
    var temperature = -20
    var minutes = 0
    var interval = 60
    var actions = [Action]()
    var lines = [String]()
    var log = [String]()
    var building = false
    var removed = false
    private var frame = Row()
    private var state = Row()

    private static func execute(_ input: Row) throws -> Row {
        let data = try JSONSerialization.data(withJSONObject:input)
        let task = Process(), request = Pipe(), response = Pipe()
        task.executableURL = EditorRuntime.code.appendingPathComponent("BehaviorLab")
        task.environment = EditorRuntime.environment
        task.standardInput = request
        task.standardOutput = response
        task.standardError = FileHandle.nullDevice
        try task.run()
        let stop = DispatchWorkItem { if task.isRunning { task.terminate() } }
        DispatchQueue.global().asyncAfter(deadline:.now()+6, execute:stop)
        defer { stop.cancel(); try? request.fileHandleForWriting.close() }
        try request.fileHandleForWriting.write(contentsOf:data)
        try request.fileHandleForWriting.close()
        let bytes = response.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { throw FBError("La prueba se interrumpió o agotó los 6 segundos.") }
        guard let reply = try JSONSerialization.jsonObject(with:bytes) as? Row,
              let rows = reply["results"] as? [Row] else { throw FBError("Respuesta de simulación no válida.") }
        for row in [reply] + rows {
            if let error = (row["errors"] as? [String])?.first { throw FBError("Error de simulación · " + error) }
        }
        guard let last = rows.last else { throw FBError("No se recibió una muestra.") }
        return last
    }

    func run(_ lab:String, _ step:Step) throws -> Self {
        guard var request = try JSONSerialization.jsonObject(with:Data(lab.utf8)) as? Row,
              let examples = request["frames"] as? [Row], let first = examples.first, let second = examples.last
        else { throw FBError("No hay datos de prueba.") }
        var result = self
        var next = frame
        var frames = [Row]()
        var action: Action?
        switch step {
        case .start, .sample:
            result = Self()
            result.interval = max(1, second["minutes"] as? Int ?? 60)
            result.building = first["entities"] != nil
            if case .sample = step { frames = [first]; next = second } else { next = first }
        default:
            guard !state.isEmpty, !removed else { throw FBError("Reinicia la prueba para continuar.") }
            var restored = frame
            restored["restore"] = state
            frames = [restored]
            for (key,value) in materials { next[key] = value }
            next["temperature"] = temperature
            if case .advance = step { next["minutes"] = minutes + interval }
            if case .press(let button) = step { action = button }
            if case .remove = step { next["entities"] = [Row](); result.removed = true }
        }
        result.frame = next
        if let action { next["action"] = ["mod":action.mod,"id":action.target,"event":action.event] }
        frames.append(next)
        request["frames"] = frames
        let last = try Self.execute(request)
        guard let snapshot = last["state"] as? Row else { throw FBError("Falta el estado de la simulación.") }
        result.state = snapshot
        result.minutes = next["minutes"] as? Int ?? 0
        result.temperature = next["temperature"] as? Int ?? -20
        for key in FBWorkspace.materials { result.materials[key] = next[key] as? Int ?? 0 }
        var notes = last["messages"] as? [String] ?? []
        if let change = last["change"] as? Row, let key = change["name"] as? String, let delta = change["delta"] as? Int {
            result.materials[key, default:0] += delta
            notes.insert((Self.names[key] ?? key) + " " + (delta > 0 ? "+" : "") + String(delta), at:0)
        }
        result.lines = []
        result.actions = []
        let panels = last["panels"] as? [Row] ?? []
        for panel in panels {
            guard let mod = panel["mod"] as? String, let target = panel["id"] as? String else { continue }
            let prefix = panels.count > 1 ? mod + " · " : ""
            result.lines += (panel["lines"] as? [String] ?? []).map { prefix + $0 }
            for button in panel["buttons"] as? [[String:String]] ?? [] {
                guard let event = button["event"], let label = button["label"] else { continue }
                result.actions.append(Action(mod:mod,target:target,event:event,label:prefix + label))
            }
        }
        if notes.isEmpty {
            if result.removed { notes = ["Edificio retirado"] }
            else if let action { notes = [action.label + " · sin cambio de recursos"] }
            else { notes = ["Sin avisos"] }
        }
        let entry = notes.map { String(result.minutes) + " min · " + $0 }
        result.log = Array((entry + result.log).prefix(20))
        return result
    }
}

struct BlockRehearsal: View {
    let lab: String
    @State private var trial = BlockTrial()
    @State private var resource = "coal"
    @State private var busy = false
    @State private var error = ""

    private func test(_ step:BlockTrial.Step) {
        guard !busy else { return }
        busy = true
        error = ""
        let previous = trial, code = lab
        Task {
            do {
                trial = try await Task.detached(priority:.userInitiated) { try previous.run(code,step) }.value
            } catch { self.error = error.localizedDescription }
            busy = false
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:9) {
                HStack {
                    Label(tr("Prueba local"),systemImage:"play.circle.fill").font(.headline)
                    Spacer()
                    if busy { ProgressView().controlSize(.small) }
                    Button { test(.start) } label: { Image(systemName:"arrow.counterclockwise") }
                        .help(tr("Reiniciar la simulación")).accessibilityLabel(tr("Reiniciar"))
                }
                Text(tr("Solo afecta a esta simulación.")).font(.caption).foregroundStyle(dim)
                if !error.isEmpty { Text(tr(error)).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true) }
                HStack {
                    Text(tr("Minuto \(trial.minutes)")).monospacedDigit().foregroundStyle(amber)
                    Spacer()
                    Button(tr("+\(trial.interval) min")) { test(.advance) }
                        .buttonStyle(.borderedProminent).disabled(trial.removed)
                }
                ForEach(Array(trial.lines.enumerated()),id:\.offset) { _,line in Text(tr(line)).bold() }
                ForEach(trial.actions) { button in
                    Button { test(.press(button)) } label: { Text(tr(button.label)).frame(maxWidth:.infinity) }
                }
                Divider()
                if !trial.removed {
                    HStack {
                        Picker(tr("Recurso"),selection:$resource) {
                            ForEach(FBWorkspace.materials,id:\.self) { key in
                                Text(tr(BlockTrial.names[key] ?? key)).tag(key)
                            }
                        }.labelsHidden()
                        Stepper(tr("\(trial.materials[resource] ?? 0)"),value:Binding(
                            get:{ trial.materials[resource] ?? 0 },set:{ trial.materials[resource] = $0 }),
                            in:0...1_000_000,step:5).fixedSize()
                    }
                    Stepper(tr("Temperatura   \(trial.temperature) °C"),value:$trial.temperature,in:-150...30,step:5)
                    Button(tr("Probar estos valores")) { test(.update) }
                        .help(tr("Enviar los cambios al programa sin avanzar el reloj"))
                }
                HStack {
                    Button(tr("Ejemplo")) { test(.sample) }.help(tr("Reiniciar con las dos muestras del programa"))
                    if trial.building && !trial.removed { Button(tr("Retirar edificio")) { test(.remove) } }
                }
                Divider()
                Text(tr("Últimos resultados")).font(.caption.bold()).foregroundStyle(dim)
                ForEach(Array(trial.log.enumerated()),id:\.offset) { _,line in
                    Text(tr(line)).font(.caption).fixedSize(horizontal:false,vertical:true)
                }
            }.controlSize(.small).font(.callout).foregroundStyle(ice).disabled(busy)
              .padding(10).frame(maxWidth:.infinity,alignment:.leading)
        }.onAppear { test(.start) }
    }
}
