import SwiftUI

// Stable keys survive record reordering. Write inherited titles only when the author replaces them.
struct StoryEdits: Codable, Equatable {
    var texts = [String:String]()
    var rewards = [String:Int]()
    var freeChoices = Set<String>()
    var count: Int { texts.count + rewards.count + freeChoices.count }

    static let headings = ["display","description","subtitle","type_text"]
    static let captions = ["text","description","disabled","result_title","result_text","effect_text"]
    static let requirements = ["Site113TerminalSeen","Site113RailsSeen","Site113Verified","Site113StationSeen"]
    typealias Row = [String:Any]

    static func requirement(_ choice:Row) -> String? {
        guard let list = choice["conditions"] as? [Row], list.count == 1, let test = list.first,
              test["kind"] as? String == "IntegerComparisonExpression", test["comparison"] as? Int == 0,
              let left = test["left"] as? Row, left["kind"] as? String == "FrostpunkVariableValueIntegerExpression",
              let key = left["variable"] as? String, requirements.contains(key),
              let right = test["right"] as? Row, right["kind"] as? String == "ConstantIntegerExpression",
              right["value"] as? Int == 1 else { return nil }
        return key
    }

    // Both delivery points share one redemption condition. Change only the amount.
    static func reward(_ choice:Row, replacing amount:Int? = nil) -> (Int,Row)? {
        guard var effects = choice["effects"] as? [Row], let first = effects.first,
              first["kind"] as? String == "FrostpunkSwitchEffect", var cases = first["cases"] as? [Row],
              let branch = cases.first, var actions = branch["effects"] as? [Row], let add = actions.first,
              add["kind"] as? String == "FrostpunkSetVariableEffect", add["operator"] as? Int == 1,
              add["variable"] as? String == "Site113Cooperation", var value = add["value"] as? Row,
              value["kind"] as? String == "ConstantIntegerExpression", let points = value["value"] as? Int
        else { return nil }
        guard let amount else { return (points,choice) }
        value["value"] = amount
        actions[0]["value"] = value
        cases[0]["effects"] = actions
        effects[0]["cases"] = cases
        var output = choice
        output["effects"] = effects
        return (points,output)
    }

    func apply(to document:inout Row) throws {
        guard count > 0 else { return }
        guard document["schema"] as? String == "FrostCampaign/1", var trees = document["trees"] as? [Row],
              var hooks = document["scenarioHooks"] as? [Row],
              var localization = document["localization"] as? [String:[String:String]]
        else { throw Problem("Falta el documento de campaña.") }
        var pending = self
        func text(_ key:String) throws -> String? {
            guard let value = pending.texts.removeValue(forKey:key) else { return nil }
            guard !value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
                  value.unicodeScalars.count <= 8192, !value.contains("\0") else {
                throw Problem("Usa textos de 1 a 8192 caracteres. Revisa " + key)
            }
            return value
        }
        func edit(_ choice:inout Row) throws {
            guard let id = choice["id"] as? String else { return }
            for field in Self.captions where choice[field] is String || choice[field] is Row {
                if let value = try text(id + "/" + field) { choice[field] = ["$text":value] }
            }
            if pending.freeChoices.remove(id) != nil {
                guard Self.requirement(choice) != nil else { throw Problem("El requisito de la respuesta ha cambiado.") }
                choice["conditions"] = [Row]()
            }
            if let value = pending.rewards.removeValue(forKey:id) {
                guard (0...6).contains(value), let (_,updated) = Self.reward(choice,replacing:value) else {
                    throw Problem("Revisa los puntos de cooperación de la respuesta.")
                }
                choice = updated
            }
        }
        for i in trees.indices where trees[i]["type"] as? String == "dilemma" {
            guard let id = trees[i]["id"] as? String, var row = trees[i]["set"] as? Row else { continue }
            for field in Self.headings {
                if let value = try text(id + "/" + field) { row[field] = ["$text":value] }
            }
            if var choices = row["choices"] as? [Row] {
                for j in choices.indices { try edit(&choices[j]) }
                row["choices"] = choices
            }
            trees[i]["set"] = row
        }
        for i in hooks.indices where hooks[i]["mode"] as? String == "replace_choice" {
            if var choice = hooks[i]["choice"] as? Row {
                try edit(&choice)
                hooks[i]["choice"] = choice
            }
        }
        let english=localization["781880b4"]
        for (language,entries) in localization {
            for key in entries.keys {
                if let value = try text(language + "/" + key) { localization[language]?[key] = value }
            }
        }
        if let english { SiteKit.refreshFallbacks(&localization,from:english) }
        guard pending.count == 0 else { throw Problem("La campaña ya no contiene una de las respuestas editadas.") }
        document["trees"] = trees
        document["scenarioHooks"] = hooks
        document["localization"] = localization
    }
}

struct CampaignDecision {
    let phases:[String]
    let success, failure:String
    init?(_ hooks:[StoryEdits.Row]) {
        typealias Row = StoryEdits.Row
        guard let hook = hooks.first(where:{ $0["id"] as? String == "ba0513f9b5b218a2ea410dbd405fd95f" }),
              hook["mode"] as? String == "wrap_effects", let effect = (hook["effects"] as? [Row])?.first,
              let cases = effect["cases"] as? [Row], cases.count == 2,
              let conditions = cases[0]["conditions"] as? [Row], conditions.count == 6,
              conditions.allSatisfy({ $0["kind"] as? String == "FrostpunkGeneratorConstructionStepIsFinishedExpression" && $0["negate"] as? Bool == false }),
              let yes = (cases[0]["effects"] as? [Row])?.first?["dilemma"] as? String,
              let no = (cases[1]["effects"] as? [Row])?.first?["dilemma"] as? String else { return nil }
        phases = conditions.compactMap { $0["step"] as? String }
        guard Set(phases).count == 6 else { return nil }
        success = yes
        failure = no
    }
    func outcome(_ done:Set<String>) -> String { done.isSuperset(of:phases) ? success : failure }
}

struct StoryIndex {
    typealias Row = StoryEdits.Row
    struct Entry: Identifiable {
        let id, title, group:String
        let row:Row
        let choices:[Row]
    }
    var entries = [Entry]()
    var localized = [String:[String:String]]()
    var decision:CampaignDecision?
    static let places = ["Rails":"Raíles","Crossing":"Cruce","Terminal":"Terminal","Store":"Almacén",
                         "Train":"Tren","Station":"Estación","Plateau":"Meseta","Spring":"Manantial"]
    static let originals: ([String:Row],[String:String]) = {
        guard let text = try? String(contentsOf:EditorRuntime.cache.appendingPathComponent("Trees/Base.js"),encoding:.utf8),
              text.hasPrefix("const DATA="), text.hasSuffix(";"),
              let data = try? JSONSerialization.jsonObject(with:Data(text.dropFirst(11).dropLast().utf8)) as? Row,
              let rows = data["catalog"] as? [String:[Row]] else { return ([:],[:]) }
        var result = [String:Row]()
        for row in rows["dilemma"] ?? [] {
            if let key = row["id"] as? String { result[key] = row }
        }
        return (result, data["labels"] as? [String:String] ?? [:])
    }()

    static func string(_ value:Any?) -> String {
        if let translated = (value as? Row)?["$text"] as? String { return translated }
        guard let key = value as? String else { return "" }
        return originals.1[key] ?? (key.hasPrefix("@") ? "" : key)
    }
    init(_ bytes:Data, english:Bool = EditorLanguage.shared.english) throws {
        guard let doc = try JSONSerialization.jsonObject(with:bytes) as? Row,
              let trees = doc["trees"] as? [Row], let hooks = doc["scenarioHooks"] as? [Row] else {
            throw Problem("No se pudieron leer los eventos de la campaña.")
        }
        decision = CampaignDecision(hooks)
        localized = doc["localization"] as? [String:[String:String]] ?? [:]
        let fallback=localized["781880b4"] ?? [:]
        let primary=english ? fallback : localized["93d6426a"] ?? [:]
        func translated(_ source:Row,_ fields:[String]) -> Row {
            var result=source
            for field in fields {
                guard let ref=source[field] as? String, ref.hasPrefix("@") else { continue }
                let key=String(ref.dropFirst())
                if let text=primary[key] ?? fallback[key] { result[field]=["$text":text] }
            }
            return result
        }
        for tree in trees {
            guard let id = tree["id"] as? String, var row = tree["set"] as? Row else { continue }
            let name = row["name"] as? String ?? ""
            let town = Self.places.first(where:{ name.hasSuffix($0.key) })?.value
            if tree["type"] as? String == "dilemma" {
                let base = Self.originals.0[tree["copy"] as? String ?? ""]
                for field in StoryEdits.headings + ["foreground","background","dilemma_type"] where row[field] == nil { row[field] = base?[field] }
                let fallback = id == decision?.failure ? "Obra inacabada" : town ?? "Dilema"
                row=translated(row,StoryEdits.headings)
                let title = Self.string(row["display"])
                let choices=(row["choices"] as? [Row] ?? []).map { translated($0,StoryEdits.captions) }
                entries.append(Entry(id:id,title:title.isEmpty ? fallback:title,group:"Dilemas",row:row,choices:choices))
            } else if tree["type"] as? String == "event" {
                let title:String
                switch name {
                case "Site113_FrenchComplete": title = "Fin de la ruta francesa"
                case "Site113_ReadJournal": title = "Leer diario"
                case "Site113_ReturnToCamp": title = "Regreso al campamento"
                case "Site113_RestoreResearch": title = "Recuperar investigaciones"
                case "Site113_LastSignal": title = "La última transmisión"
                case "Site113_FrenchArrival": title = "Los franceses han llegado"
                case "Site113_BearArrival": title = "Llegada a la cueva de los osos polares"
                default: title = town.map { "Llegada · " + $0 } ?? name
                }
                entries.append(Entry(id:id,title:title,group:"Eventos",row:row,choices:[]))
            }
        }
        for hook in hooks where hook["mode"] as? String == "replace_choice" {
            guard let id = hook["id"] as? String, let choice = hook["choice"] as? Row else { continue }
            let title = Self.string(Self.originals.0[id]?["display"])
            entries.append(Entry(id:id,title:(title.isEmpty ? "Informe" : title) + " · " + id.prefix(5),
                                 group:"Informes",row:[:],choices:[translated(choice,StoryEdits.captions)]))
        }
    }

    static func variable(_ key:String) -> String {
        let name = key.replacingOccurrences(of:"Site113",with:"")
        let labels = ["Verified":"Envío verificado","ReturnRequested":"Regreso solicitado","Winter":"Invierno",
                      "ShipmentNoticeClosed":"Número de envío comprobado","MentionClosed":"Aviso sobre los núcleos entregado",
                      "Report":"Informe","Notified":"Aviso enviado","Cooperation":"Cooperación","GameEndingStarted":"Fin de la partida"]
        if let label = labels[name] { return label }
        for (base,place) in places where name.hasPrefix(base) {
            let status = String(name.dropFirst(base.count))
            return place + " · " + (["Point":"punto obtenido","Seen":"visitado","Closed":"cerrado","Opened":"abierto","Read":"leído"][status] ?? status)
        }
        return name
    }

    func lines(_ rows:[Row], depth:Int = 0) -> [String] {
        guard depth < 16 else { return [] }
        var result = [String]()
        let terms = ["FrostpunkPriorityGroupEventTrigger":"Al recibir la orden de regreso",
            "FrostpunkExpeditionDestinationReachedEventTrigger":"Al llegar la expedición",
            "FrostpunkExpeditionSiteStateChangedEventTrigger":"Al cambiar el estado del lugar",
            "FrostpunkExploreSiteEffect":"Explorar el lugar",
            "FrostpunkPeriodicEventTrigger":"A intervalos",
            "FrostpunkCurrentScenarioCheckExpression":"En esta campaña",
            "FrostpunkAddUnlockEffect":"Activar permiso","FrostpunkEndGameEffect":"Finalizar partida",
            "FrostpunkRevealWorldMapEntityEffect":"Revelar destino en Tierrahelada",
            "FrostpunkStartQuestEffect":"Iniciar misión","FrostpunkSetAppearanceStatusEffect":"Cambiar aspecto",
            "FrostpunkSelectEffect":"Seleccionar objetivo","FrostpunkDestroyBuildingEffect":"Retirar edificio",
            "FrostpunkChangePolicyEffect":"Cambiar política","FrostpunkSetSelectableEffect":"Permitir selección",
            "FrostpunkRemoveLocalizationTagEffect":"Retirar etiqueta","FrostpunkDestroyStationingExpeditionEffect":"Retirar expedición",
            "FrostpunkOrderStationingExpeditionToPerformTaskEffect":"Asignar tarea a la expedición"]
        for row in rows {
            guard let kind = row["kind"] as? String else { continue }
            let prefix = String(repeating:"   ",count:depth)
            var title = terms[kind] ?? kind
            switch kind {
            case "FrostpunkSwitchEffect":
                for branch in row["cases"] as? [Row] ?? [] {
                    let checks = lines(branch["conditions"] as? [Row] ?? [])
                    result.append(prefix + (checks.isEmpty ? "En otro caso" : "Si " + checks.joined(separator:" y ")))
                    result += lines(branch["effects"] as? [Row] ?? [],depth:depth+1)
                }
                continue
            case "IntegerComparisonExpression", "FrostpunkSetVariableEffect":
                let compare = kind == "IntegerComparisonExpression"
                let left = compare ? row["left"] as? Row : row
                let rhs = row[compare ? "right":"value"] as? Row
                let op = compare ? " = " : (row["operator"] as? Int == 1 ? " + " : " ← ")
                let target = left?["kind"] as? String == "FrostpunkEventExecutionCountExpression"
                    ? "Ejecuciones del evento" : Self.variable(left?["variable"] as? String ?? "")
                title = target + op + String(rhs?["value"] as? Int ?? 0)
            case "FrostpunkExpeditionSitesOfTypeStateCheckExpression":
                let type = row["site_type"] as? String ?? ""
                let visit = entries.first { item in
                    (item.row["triggers"] as? [Row])?.first?["template"] as? String == type
                }
                let place = (visit?.row["name"] as? String)?.replacingOccurrences(of:"Site113_Visit",with:"") ?? ""
                title = (Self.places[place] ?? String(type.prefix(8))) + " · " + (row["state"] as? Int == 2 ? "agotado" : "visitado")
            case "BooleanOperationExpression":
                title = lines(row["children"] as? [Row] ?? []).joined(separator:row["operator"] as? Int == 1 ? " o " : " y ")
            case "FrostpunkCreateDilemmaEffect","FrostpunkInvokeEventPriorityGroupEffect":
                let key = (row["dilemma"] ?? row["forced_event"]) as? String
                title = "Abrir · " + (entries.first(where: { $0.id == key })?.title ?? key ?? "Destino")
            case "FrostpunkEntityTemplateCheckExpression","FrostpunkUnlockCheckExpression":
                title = kind.contains("Entity") ? "Destino de expedición" : "Permiso habilitado"
                title += " · " + String(((row["template"] ?? row["unlock"]) as? String ?? "").prefix(8))
            default: break
            }
            result.append(prefix + title)
            if let inner = row["effects"] as? [Row] { result += lines(inner,depth:depth+1) }
        }
        return result
    }
}

struct CampaignStories: View {
    @ObservedObject var s:Studio
    let source:Data
    var compactOnly=false
    @State private var book:StoryIndex?
    @State private var error = ""
    @State private var query = ""
    @State private var group = "Dilemas"
    @State private var selected = ""
    @State private var language = "93d6426a"
    @State private var done = Set<String>()
    @State private var outcome:String?
    private typealias Row = StoryEdits.Row
    private var edits:StoryEdits { s.extra.campaign?.stories ?? StoryEdits() }

    private func binding<T>(_ get:@escaping (StoryEdits)->T, _ set:@escaping (inout StoryEdits,T)->Void) -> Binding<T> {
        Binding(get:{ get(edits) },set:{ value in
            guard var draft = s.extra.campaign else { return }
            set(&draft.stories,value)
            s.extra.campaign = draft
        })
    }

    private func field(_ label:String,_ key:String,_ original:String,limit:Int = 4) -> some View {
        let value = binding({ $0.texts[key] ?? original }, { $0.texts[key] = $1 == original ? nil : $1 })
        return VStack(alignment:.leading,spacing:4) {
            HStack {
                Text(tr(label)).foregroundStyle(dim)
                if value.wrappedValue.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ||
                    value.wrappedValue.unicodeScalars.count > 8192 { Text(tr("Usa de 1 a 8192 caracteres")).foregroundStyle(amber) }
                Spacer()
                if edits.texts[key] != nil { Button(tr("Restaurar")) { value.wrappedValue = original }.buttonStyle(.link) }
            }.font(.caption)
            TextField(tr(label),text:value,axis:.vertical).textFieldStyle(.roundedBorder).lineLimit(1...limit)
        }
    }

    @ViewBuilder private func details(_ book:StoryIndex, _ row:Row) -> some View {
        let keys = ["triggers","show","conditions","initial","effects"]
        let titles = ["triggers":"Cuándo ocurre","show":"Mostrar si","conditions":"Requisitos","initial":"Al abrir","effects":"Efectos"]
        ForEach(keys,id:\.self) { key in
            if let nodes = row[key] as? [Row], !nodes.isEmpty {
                DisclosureGroup(tr(titles[key] ?? key)) {
                    Text(tr(book.lines(nodes).joined(separator:"\n"))).font(.callout).textSelection(.enabled)
                        .frame(maxWidth:.infinity,alignment:.leading).fixedSize(horizontal:false,vertical:true).padding(6)
                }.foregroundStyle(ice)
            }
        }
    }

    @ViewBuilder private func choice(_ book:StoryIndex, _ row:Row,_ number:Int) -> some View {
        if let id = row["id"] as? String {
            VStack(alignment:.leading,spacing:9) {
                Text(tr("Respuesta \(number)")).font(.headline)
                ForEach(StoryEdits.captions,id:\.self) { key in
                    if row[key] is String || row[key] is Row {
                        let label = ["text":"Botón","disabled":"Aviso si faltan requisitos","description":"Descripción",
                                     "result_title":"Título del resultado","result_text":"Resultado","effect_text":"Efecto"]
                        field(label[key] ?? key,id + "/" + key,StoryIndex.string(row[key]))
                    }
                }
                if let requirement = StoryEdits.requirement(row) {
                    Toggle(tr("Exigir · " + StoryIndex.variable(requirement)),isOn:binding({ !$0.freeChoices.contains(id) },{ edits,on in
                        if on { edits.freeChoices.remove(id) } else { edits.freeChoices.insert(id) }
                    })).toggleStyle(.switch).controlSize(.small)
                }
                if let (points,_) = StoryEdits.reward(row) {
                    let amount = binding({ $0.rewards[id] ?? points },{ $0.rewards[id] = $1 == points ? nil : $1 })
                    Stepper(tr("Cooperación  +\(amount.wrappedValue)"),value:amount,in:0...6).fixedSize()
                    Text(tr("Se concede una vez por objetivo. Las entregas en el tren y la estación comparten el mismo objetivo.")).font(.caption).foregroundStyle(dim)
                }
                let adjusted = edits.rewards[id].flatMap { StoryEdits.reward(row,replacing:$0)?.1 } ?? row
                details(book,edits.freeChoices.contains(id) ? adjusted.filter { $0.key != "conditions" } : adjusted)
            }.padding(14).background(Color.black.opacity(0.19),in:RoundedRectangle(cornerRadius:10))
        }
    }

    private func caption(_ item:StoryIndex.Entry) -> String {
        edits.texts[item.id + "/display"] ?? item.title
    }

    func stage(_ item:StoryIndex.Entry)->some View {
        func text(_ row:Row,_ key:String)->Binding<String> {
            let path=(row["id"] as? String ?? item.id)+"/"+key
            let raw=StoryIndex.string(row[key])
            return binding({$0.texts[path] ?? raw},{$0.texts[path]=$1==raw ? nil:$1})
        }
        let kind=item.row["dilemma_type"] as? Int
        let sub=StoryIndex.string(item.row["subtitle"])
        return DilemmaStage(title:text(item.row,"display"),story:text(item.row,"description"),
            subtitle:sub.isEmpty ? nil:text(item.row,"subtitle"),answers:item.choices.map{text($0,"text")},
            illustration:TemplateArt.layer(item.row["foreground"]),city:s.extra.campaign?.scene ?? "city",
            full:kind==0,expedition:kind==3,backdrop:kind==0 ? TemplateArt.layer(item.row["background"]):nil)
    }

    @ViewBuilder private func entry(_ book:StoryIndex,_ item:StoryIndex.Entry) -> some View {
        VStack(alignment:.leading,spacing:10) {
            if item.group == "Dilemas" {
                stage(item)
                DisclosureGroup(tr("Textos y restauración")) {
                ForEach(StoryEdits.headings,id:\.self) { key in
                    let raw = StoryIndex.string(item.row[key])
                    if !raw.isEmpty || ["description","display"].contains(key) {
                        let label = ["display":"Título","description":"Relato","subtitle":"Subtítulo","type_text":"Tipo de aviso"]
                        field(label[key] ?? key,item.id + "/" + key,raw,limit:key == "description" ? 14:3)
                    }
                }
            }
            }
            if item.group == "Informes" {
                Text(tr("Esta respuesta sustituye a la opción original solo en esta campaña.")).foregroundStyle(dim)
            }
            details(book,item.row)
            ForEach(Array(item.choices.enumerated()),id:\.offset) { index,row in choice(book,row,index+1) }
        }.id(item.id)
    }

    @ViewBuilder private func simulation(_ book:StoryIndex) -> some View {
        if let decision = book.decision {
            Text(tr("Día 45 · 14:58")).font(.title2.bold())
            Text(tr("Simulación local de la decisión. La hora se hereda de El último otoño. Las casillas no alteran la partida ni los requisitos de la campaña.")).foregroundStyle(dim)
            HStack {
                ForEach(Array(decision.phases.enumerated()),id:\.element) { index,key in
                    Toggle(tr("Fase \(index+1)"),isOn:Binding(get:{ done.contains(key) },set:{ on in
                        if on { done.insert(key) } else { done.remove(key) }
                        outcome = nil
                    })).help(tr(key))
                }
            }
            HStack {
                Button(tr("Completar las seis")) { done = Set(decision.phases); outcome = nil }
                Button(tr("Reiniciar")) { done.removeAll(); outcome = nil }
                Spacer()
                Button(tr("Resolver decisión")) { outcome = decision.outcome(done) }.buttonStyle(.borderedProminent)
            }
            if let id = outcome, let item = book.entries.first(where:{ $0.id == id }) {
                Text(tr(id == decision.success ? "Obra terminada · regreso posible" : "Obra incompleta · derrota")).foregroundStyle(amber)
                Text(tr(caption(item))).font(.headline)
                Text(tr(edits.texts[id + "/description"] ?? StoryIndex.string(item.row["description"])))
                if let button = item.choices.first, let key = button["id"] as? String {
                    Text(tr(edits.texts[key + "/text"] ?? StoryIndex.string(button["text"]))).bold().foregroundStyle(ice)
                    details(book,button)
                }
                Button(tr("Editar este desenlace")) { query = ""; selected = id; group = "Dilemas" }
            }
        } else { Text(tr("No se reconoce la decisión de las seis fases.")).foregroundStyle(amber) }
    }

    @ViewBuilder private func locations(_ book:StoryIndex) -> some View {
        Picker(tr("Idioma"),selection:$language) {
            Text(tr("Español")).tag("93d6426a")
            Text(tr("Inglés")).tag("781880b4")
        }.frame(width:250)
        let rows = book.localized[language] ?? [:]
        ForEach(rows.keys.sorted(),id:\.self) { key in
            let parts = key.split(separator:"/").map(String.init)
            let place = parts.count > 1 ? StoryIndex.places[parts[1]] ?? parts[1] : ""
            let label = ["UnvisitedDescription":"Antes de llegar","Description":"Descripción","Outcome":"Resultado",
                         "DepletedDescription":"Tras explorar","Name":"Nombre","Distant":"Antes de llegar",
                         "Fishing":"Pesca","Camp":"Campamento de pesca","Empty":"Tras agotar las reservas"][parts.last ?? ""] ?? key
            let path = language + "/" + key
            if query.isEmpty || (place + label + (edits.texts[path] ?? rows[key] ?? "")).localizedStandardContains(query) {
                field(place + " · " + label,path,rows[key] ?? "")
            }
        }
    }

    private func matches(_ item:StoryIndex.Entry) -> Bool {
        guard item.group == group, !compactOnly || item.row["dilemma_type"] as? Int == 1 else { return false }
        if query.isEmpty || caption(item).localizedStandardContains(query) { return true }
        for row in [item.row] + item.choices {
            let id = row["id"] as? String ?? item.id
            for key in StoryEdits.headings + StoryEdits.captions {
                if (edits.texts[id + "/" + key] ?? StoryIndex.string(row[key])).localizedStandardContains(query) { return true }
            }
        }
        return false
    }

    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text(tr("Relato y decisiones")).font(.title2.bold())
                Spacer()
                Text(tr("\(edits.count) cambios")).foregroundStyle(dim)
            }
            if !compactOnly {Picker(tr("Contenido"),selection:$group) {
                ForEach(["Dilemas","Eventos","Informes","Tierrahelada","Día 45"],id:\.self) { Text(tr($0)) }
            }.labelsHidden().pickerStyle(.segmented).onChange(of:group) { _,_ in query = "" }}
            if let book {
                if group == "Día 45" { simulation(book) }
                else {
                    TextField(tr("Buscar en " + group),text:$query).textFieldStyle(.roundedBorder)
                    if group == "Tierrahelada" { locations(book) }
                    else {
                        let list = book.entries.filter(matches)
                        if let current = list.first(where:{ $0.id == selected }) ?? list.first {
                            HStack {
                                Picker(tr("Entrada"),selection:Binding(get:{current.id},set:{selected = $0})) {
                                    ForEach(list) { item in Text(tr(caption(item))).tag(item.id) }
                                }
                                Text(tr("\(list.count) disponibles")).foregroundStyle(dim)
                            }
                            entry(book,current)
                        } else { Text(tr("Sin coincidencias.")).foregroundStyle(dim) }
                    }
                }
            } else if !error.isEmpty { Text(tr(error)).foregroundStyle(amber) }
        }.onChange(of:source,initial:true) { _,bytes in
            do { book = try StoryIndex(bytes); error = "" }
            catch { book = nil; self.error = error.localizedDescription }
        }
    }
}
