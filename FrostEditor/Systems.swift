import SwiftUI

struct SystemRecipe: Decodable, Identifiable {
    let id, name, scenario, signal, field, kind: String
    let before, example, minimum, maximum: Double
    let wave: Int
    let overlap: Bool
    static let groups = ["Todos los sistemas", "Ciudad y clima", "Economía y trabajo",
        "Población y autómatas", "Construcción y calles", "Tierrahelada",
        "Menú e interfaz", "Imagen y sonido", "IA y diagnóstico"]
    static let catalog: [SystemRecipe] = {
        do {
            let raw = try readSmall(EditorRuntime.code.appendingPathComponent("Systems.json"))
            let rows = try JSONDecoder().decode([Self].self, from: raw)
            guard rows.count == 149, Set(rows.map(\.id)).count == rows.count,
                  rows.allSatisfy({ (1...8).contains($0.wave) }) else { return [] }
            return rows
        } catch { NSLog("Sistemas · %@",error.localizedDescription); return [] }
    }()
    func display(_ value: Double) -> String {
        kind == "bool" ? (value == 1 ? "Sí" : "No") : number(value)
    }
    func parsed(_ value: Double) throws -> Double {
        guard value.isFinite, (minimum...maximum).contains(value),
              kind == "float" || value.rounded() == value else {
            throw Problem("Usa " + (kind == "float" ? "un número" : "un entero") +
                " entre " + number(minimum) + " y " + number(maximum) + ".")
        }
        return kind == "float" ? Double(Float(value)) : value
    }
    static func validate(_ values: [String:Double]?) throws {
        guard let values else { return }
        guard !values.isEmpty else { throw Problem("La selección de sistemas está vacía.") }
        for (key,value) in values {
            guard let row = catalog.first(where: { $0.id == key }), try row.parsed(value) != row.before else {
                throw Problem("Revisa el sistema " + key + " o restaura el valor original.")
            }
        }
    }
    static func files(_ values: [String:Double]?, _ owner: String, _ folder: URL) throws -> [String:Data] {
        guard let values else { return [:] }
        try validate(values)
        let path = EditorRuntime.temporary.appendingPathComponent(UUID().uuidString)
        try encode(values).write(to:path,options:.withoutOverwriting)
        defer { try? FileManager.default.removeItem(at:path) }
        let raw = try editorTool(folder, ["systems",owner,path.path])
        let files = try JSONDecoder().decode([String:Data].self,from:Data(raw.utf8))
        guard !files.isEmpty, files.keys.allSatisfy({
            $0.range(of:"^Config/(common|templates)_[0-9a-f]{8}\\.frostconfig\\.json$",options:.regularExpression) != nil
        }) else { throw Problem("La compilación de sistemas no produjo archivos válidos.") }
        return files
    }
}

extension Studio {
    func applySystem(_ item: SystemRecipe, value: Double) throws {
        let v = try item.parsed(value)
        var values = extra.systems ?? [:]
        values[item.id] = v == item.before ? nil : v
        if systemHistory.now != extra.systems { systemHistory = History(extra.systems) }
        systemHistory.push(values.isEmpty ? nil : values)
        extra.systems = systemHistory.now
    }
}

struct SystemsPane: View {
    @ObservedObject var s: Studio
    @State private var search = ""

    @State private var modified = false
    private var values: [String:Double] { s.extra.systems ?? [:] }
    private var results: [SystemRecipe] {
        SystemRecipe.catalog.filter { r in
            (s.systemGroup == 0 || r.wave == s.systemGroup) && (!modified || values[r.id] != nil)
            && (search.isEmpty || [r.name,r.scenario,r.signal,r.id,r.field,tr(r.name),tr(r.signal),tr(r.scenario)].joined(separator:" ").localizedStandardContains(search))
        }
    }
    var body: some View {
        let results = self.results
        let current = results.first(where:{$0.id == s.systemID}) ?? results.first
        VStack(spacing:0) {
            HStack(spacing:12) {
                Text(tr("Sistemas")).font(.title2.bold())
                Text(tr("\(values.count) cambios en \(s.active)")).foregroundStyle(ice).lineLimit(1)
                Spacer()
                Button(tr("Guardar proyecto")) { s.saveWorkspace() }
                Button(tr("Validar mod")) { s.cook(.check) }
                Button(tr("Exportar ZIP…")) { s.cook(.zip) }.buttonStyle(GameButton(primary:true))
            }.padding(.horizontal,18).frame(height:58)
            Divider()
            HStack(spacing:0) {
                VStack(alignment:.leading,spacing:10) {
                    Search(text:$search,prompt:"Buscar efecto, escenario o nº")
                    Picker(tr("Categoría"),selection:$s.systemGroup) {
                        ForEach(SystemRecipe.groups.indices,id:\.self) { i in Text(tr(SystemRecipe.groups[i])).tag(i) }
                    }.labelsHidden().frame(maxWidth:.infinity)
                    HStack {
                        Toggle(tr("Solo cambios"),isOn:$modified).toggleStyle(.switch).controlSize(.small)
                        Spacer()
                        Text(tr("\(results.count) de \(SystemRecipe.catalog.count)")).foregroundStyle(dim)
                    }
                    Divider()
                    ScrollView {
                        LazyVStack(spacing:2) {
                            ForEach(results) { r in
                                Button { s.systemID = r.id } label: {
                                    HStack {
                                        Text(r.id).monospacedDigit().foregroundStyle(dim).font(.caption)
                                        Text(tr(r.name)).lineLimit(2).multilineTextAlignment(.leading)
                                        Spacer()
                                        if let v = values[r.id] { Text(tr(r.display(v))).foregroundStyle(amber) }
                                    }.padding(9).contentShape(Rectangle())
                                    .background((current?.id == r.id ? ice.opacity(0.16) : .clear),in:RoundedRectangle(cornerRadius:5))
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }.padding(14).frame(width:345).background(ink.opacity(0.75))
                Divider()
                if let r = current {
                    SystemInspector(s:s,row:r).id(r.id)
                } else {
                    ContentUnavailableView(tr(SystemRecipe.catalog.isEmpty ? "Falta el catálogo del SDK" : "Sin resultados"),
                                           systemImage:"magnifyingglass",description:Text(tr("Revisa los filtros y la búsqueda.")))
                        .frame(maxWidth:.infinity)
                }
            }
            Divider()
            HStack {
                if s.busy { ProgressView().controlSize(.small) }
                Text(tr(s.report.isEmpty ? "FrostFramework 0.6 · macOS 1.6.1 · Los cambios se aplican al mod activo." : s.report))
                    .lineLimit(3).textSelection(.enabled).help(tr(s.report))
                Spacer()
            }.padding(.horizontal,16).frame(height:58).foregroundStyle(ice)
        }
    }
}

private struct SystemInspector: View {
    @ObservedObject var s: Studio
    let row: SystemRecipe
    @State private var proposed = ""
    @State private var error = ""
    var value: Double? { s.extra.systems?[row.id] }
    func reset() { proposed = number(value ?? row.example); error = "" }
    func apply(_ original: Bool = false) {
        do {
            try s.applySystem(row,value:original ? row.before : decimal(proposed))
            reset()
        } catch { self.error = error.localizedDescription }
    }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                Text(tr(SystemRecipe.groups[row.wave].uppercased() + "  /  " + row.id)).captionStyle()
                Text(tr(row.name)).font(.largeTitle.bold())
                Label(tr(row.scenario),systemImage:"map").foregroundStyle(ice)
                VStack(alignment:.leading,spacing:12) {
                    HStack(spacing:20) {
                        Text(tr("Original   " + row.display(row.before))).foregroundStyle(dim)
                        Text(tr(value.map { "Aplicado   " + row.display($0) } ?? "Sin modificar")).foregroundStyle(amber)
                    }
                    Divider()
                    HStack {
                        if row.kind == "bool" {
                            Picker(tr("Valor"),selection:$proposed) {
                                Text(tr("No")).tag("0"); Text(tr("Sí")).tag("1")
                            }.pickerStyle(.segmented).frame(width:180)
                        } else {
                            TextField(tr("Valor"),text:$proposed).textFieldStyle(.roundedBorder)
                                .frame(width:140).onSubmit { apply() }
                        }
                        Button(tr("Aplicar al mod")) { apply() }.buttonStyle(GameButton(primary:true))
                        Button(tr("Restaurar original")) { apply(true) }.disabled(value == nil)
                    }
                    if !error.isEmpty { Text(tr(error)).foregroundStyle(amber) }
                    if row.kind != "bool" {
                        Text(tr((row.kind == "float" ? "Decimal" : "Entero") + " · Intervalo del editor de " +
                             number(row.minimum) + " a " + number(row.maximum))).font(.caption).foregroundStyle(dim)
                    }
                }.padding(16).frame(maxWidth:.infinity,alignment:.leading).card()
                HStack {
                    Text(tr("Ejemplo del SDK")).font(.headline)
                    Button(tr("Usar " + row.display(row.example))) { proposed = number(row.example); error = "" }
                }
                Text(tr(row.signal)).foregroundStyle(ice).fixedSize(horizontal:false,vertical:true)
                if row.overlap { Label(tr("Este ajuste se combina con Frost162."),systemImage:"square.stack.3d.up") }
                Label(tr("Experimental · Comprueba el efecto en una partida nueva."),systemImage:"exclamationmark.triangle").foregroundStyle(amber)
                DisclosureGroup(tr("Campo de origen")) { Text(row.field).textSelection(.enabled).foregroundStyle(dim) }
            }.frame(maxWidth:720,alignment:.leading).padding(26).frame(maxWidth:.infinity)
        }.onAppear { reset() }.onChange(of:value) { _,_ in reset() }
    }
}
