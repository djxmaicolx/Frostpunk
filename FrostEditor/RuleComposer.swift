import SwiftUI

// Map every control to an installed block and keep one editable program per target.
private func ruleText(_ es: String, _ en: String) -> String {
    EditorLanguage.shared.english ? en : es
}

struct RuleDraft {
    enum Trigger: String, CaseIterable {
        case tick = "ff_on_tick", create = "ff_on_create", change = "ff_on_change"
        case button = "ff_on_button", remove = "ff_on_remove"
        var title: String {
            switch self {
            case .tick: return ruleText("Cada intervalo", "At regular intervals")
            case .create: return ruleText("Al iniciar", "On creation")
            case .change: return ruleText("Al cambiar un valor", "When a value changes")
            case .button: return ruleText("Al pulsar un botón", "When a button is pressed")
            case .remove: return ruleText("Al retirar el edificio", "When the building is removed")
            }
        }
    }

    var recipe: String?
    var costs = [String:String]()
    var yields = [String:String]()
    var event = true
    var trigger = Trigger.tick
    var minutes = "60"
    var watch = "temperature"
    var button = ruleText("Recoger", "Collect")
    var checkStock = true
    var observed = "coal"
    var threshold = "100"
    var checkCounter = false
    var minimum = "1"
    var change = false
    var material = "wood"
    var amount = "2"
    var count = false
    var increment = "1"
    var notify = true
    var message = ruleText("Quedan pocas reservas.", "Supplies are running low.")

    static var factory: Self {
        var value = Self()
        value.recipe = "recipe/Canteen_FoodRations_standard"
        value.costs = ["raw_food":"3"]
        value.yields = ["food_rations":"7"]
        value.observed = "rawFood"
        return value
    }

    static var output: Self {
        var value = Self()
        value.observed = "wood"
        value.change = true
        value.message = ruleText("Se ha añadido madera.", "Wood added.")
        return value
    }

    mutating func choose(_ id:String, catalog:FBCatalog) {
        recipe = id
        costs = catalog.groups["consumption"]?[id]?.mapValues { number($0.base) } ?? [:]
        yields = catalog.groups["production"]?[id]?.mapValues { number($0.base) } ?? [:]
        if let key = costs.keys.sorted().first(where:{ ["wood","steel","coal","raw_food"].contains($0) }) {
            observed = key == "raw_food" ? "rawFood" : key
        }
    }

    private func valid(_ text:String, _ range:ClosedRange<Int>, _ label:String) throws -> String {
        guard let value = Int(text.trimmingCharacters(in:.whitespaces)), range.contains(value) else {
            throw FBError(label + " · " + ruleText("Se necesita un entero entre ", "Enter a whole number between ") +
                          String(range.lowerBound) + ruleText(" y ", " and ") + String(range.upperBound))
        }
        return String(value)
    }

    // Insert into a copy while preserving existing nodes and settings.
    func assemble(in doc:inout FBWorkspace, catalog:FBCatalog, owner:String, building:String?) throws -> String {
        guard recipe == nil || building == nil else {
            throw FBError(ruleText("Las recetas afectan al mod completo.", "Recipes affect the whole mod."))
        }
        var root = doc.roots.first { doc.nodes[$0]?.type == "ff_start" && doc.nodes[$0]?.fields["OWNER"] == owner }
        if root == nil {
            var hat = try catalog.make("ff_start")
            hat.fields["OWNER"] = owner
            hat.y = (doc.nodes.values.map(\.y).max() ?? 0) + Double(doc.nodes.count)*62 + 40
            try doc.insert(hat, at:nil, catalog:catalog)
            root = hat.id
        }
        guard var end = root, doc.nodes[end]?.enabled == true else {
            throw FBError(ruleText("Activa el bloque de inicio de este mod.", "Enable the start block for this mod."))
        }
        var events = [FBNode]()
        while let next = doc.nodes[end]?.links["NEXT"], let node = doc.nodes[next] {
            if node.enabled && node.type == trigger.rawValue { events.append(node) }
            end = next
        }
        var first: String?
        var slot = FBSlot(parent:end,key:"NEXT")
        func append(_ type:String, _ fields:[String:String], nested:Bool = false) throws {
            var node = try catalog.make(type)
            node.fields.merge(fields) { _, value in value }
            try doc.insert(node, at:slot, catalog:catalog)
            if first == nil { first = node.id }
            slot = FBSlot(parent:node.id,key:nested ? "BODY" : "NEXT")
        }
        if let recipe {
            for (op,values) in [("consumption",costs),("production",yields)] {
                guard let fields = catalog.groups[op]?[recipe], !fields.isEmpty, Set(values.keys) == Set(fields.keys) else {
                    throw FBError(ruleText("Revisa la receta seleccionada.", "Check the selected recipe."))
                }
                for key in values.keys.sorted() {
                    let value = try valid(values[key] ?? "",1...16777215,tr(resources[key] ?? key))
                    if Double(value) == fields[key]?.base { continue }
                    guard !doc.nodes.values.contains(where:{ $0.enabled && $0.type == "ff_"+op &&
                        $0.fields["BUILDING"] == recipe && $0.fields["RESOURCE"] == key }) else {
                        throw FBError(ruleText("Esta receta ya tiene bloques. Ajusta sus cantidades en el lienzo.", "This recipe has blocks already. Edit their amounts on the canvas."))
                    }
                    try append("ff_"+op,["BUILDING":recipe,"RESOURCE":key,"VALUE":value])
                }
            }
            guard first != nil else {
                throw FBError(ruleText("Modifica una cantidad de la receta antes de añadirla.", "Change at least one recipe amount before adding it."))
            }
        }
        if event {
            var fields = [String:String]()
            switch trigger {
            case .tick: fields["VALUE"] = try valid(minutes,1...14400,ruleText("Minutos","Minutes"))
            case .button:
                guard !button.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {
                    throw FBError(ruleText("Pon un nombre al botón.", "Name the button."))
                }
                fields["VALUE"] = button
            case .change: fields["RESOURCE"] = watch
            default: break
            }
            guard change || count || notify else { throw FBError(ruleText("Elige al menos una acción.", "Choose at least one action.")) }
            let existing = events.first { node in
                trigger != .button && node.links["VALUE"] == nil && fields.allSatisfy { node.fields[$0.key] == $0.value }
            }
            if let existing {
                // Add a branch to the same event without changing its period or duplicating the handler.
                slot = FBSlot(parent:existing.id,key:"BODY")
                while let next = doc.nodes[slot.parent]?.links[slot.key] { slot = FBSlot(parent:next,key:"NEXT") }
            } else {
                if trigger == .tick && !events.isEmpty {
                    throw FBError(ruleText("Ya hay un intervalo. Usa el mismo valor o edita el bloque de tiempo.", "An interval exists. Use the same value or edit the timer block."))
                }
                try append(trigger.rawValue,fields,nested:true)
            }
            if checkStock {
                try append("ff_if_stock",["RESOURCE":observed,"VALUE":try valid(threshold,1...16777215,ruleText("Reserva","Stock"))],nested:true)
            }
            if checkCounter {
                try append("ff_if_counter",["VALUE":try valid(minimum,0...16777215,ruleText("Contador","Counter"))],nested:true)
            }
            if change {
                let value = try valid(amount,-50...50,ruleText("Ajuste","Change"))
                if value == "0" || (material == "steamCores" && !["1","5"].contains(value)) {
                    throw FBError(ruleText("Usa un ajuste distinto de cero. Para los núcleos solo se admite +1 o +5.", "Use a nonzero change. Steam cores only support +1 or +5."))
                }
                try append("ff_change",["RESOURCE":material,"VALUE":value])
            }
            if count {
                try append("ff_count",["VALUE":try valid(increment,-16777215...16777215,ruleText("Contador","Counter"))])
            }
            if notify {
                guard !message.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty, message.utf8.count <= 512 else {
                    throw FBError(ruleText("Escribe un aviso de hasta 512 bytes.", "Enter a notice of up to 512 bytes."))
                }
                try append("ff_notify",["VALUE":message])
            }
        }
        guard let first else { throw FBError(ruleText("Añade una acción.", "Add an action.")) }
        _ = try doc.compile(catalog,building:building)
        return first
    }
}

extension BlockSession {
    func addRule(_ rule: RuleDraft) throws {
        guard !stale else { throw FBError(ruleText("Revisa los vínculos del lienzo antes de continuar.", "Review the canvas links before continuing.")) }
        var candidate = graph
        let first = try rule.assemble(in:&candidate,catalog:catalog,owner:studio.active,building:building)
        edit { $0 = candidate }
        guard graph == candidate else { throw FBError(message) }
        if selected == nil || selected.flatMap({ graph.nodes[$0]?.type }) == "ff_start" {
            selected = first
            canvas?.select(first,reveal:true)
        }
    }
}

struct RuleComposer: View {
    @ObservedObject var s: BlockSession
    var startInProduction: Bool? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var rule = RuleDraft()
    @State private var factory = RuleDraft.factory
    @State private var production = false
    @State private var error = ""

    private var recipes: [(String,String)] {
        let inputs = s.catalog.groups["consumption"] ?? [:]
        return (s.buildingChoices["production"] ?? []).filter { inputs[$0.0] != nil }
    }

    private func title(_ text:String, _ symbol:String) -> some View {
        Label(text,systemImage:symbol).font(.system(size:14,weight:.bold,design:.serif)).foregroundStyle(amber)
    }

    private func quantity(_ name:String,_ value:Binding<String>) -> some View {
        TextField(name,text:value).frame(width:82).monospacedDigit().accessibilityLabel(name)
    }

    private func material(_ name:String,_ value:Binding<String>, _ observations:Bool = false) -> some View {
        let options = s.options(observations ? "ff_on_change" : "ff_change","RESOURCE",fields:[:])
        return Picker(name,selection:value) {
            ForEach(options,id:\.0) { option in Text(tr(option.1)).tag(option.0) }
        }.labelsHidden().frame(maxWidth:200).accessibilityLabel(name)
    }

    private func fields(_ op:String, _ values:Binding<[String:String]>) -> some View {
        let original = s.catalog.groups[op]?[factory.recipe ?? ""] ?? [:]
        return ForEach(original.keys.sorted(),id:\.self) { key in
            let name = tr(resources[key] ?? key)
            let base = number(original[key]?.base ?? 0)
            HStack {
                GameIcon(name:key,size:18,fallback:"shippingbox").foregroundStyle(ice)
                Text(name)
                Spacer()
                Text(tr("Original")+" · "+base).foregroundStyle(dim)
                Image(systemName:"arrow.right").foregroundStyle(ice)
                quantity(name, Binding(get:{values.wrappedValue[key] ?? ""},set:{values.wrappedValue[key] = $0}))
                Button(tr("Restaurar")) { values.wrappedValue[key] = base }
                    .disabled(values.wrappedValue[key] == base)
            }
        }
    }

    private var recipeForm: some View {
        VStack(alignment:.leading,spacing:9) {
            Picker(ruleText("Receta","Recipe"),selection:Binding(
                get:{factory.recipe ?? ""}, set:{factory.choose($0,catalog:s.catalog)})) {
                    ForEach(recipes,id:\.0) { item in Text(tr(item.1)).tag(item.0) }
            }
            Text(ruleText("Afecta a todos los edificios que usen la receta original. Se mantienen los requisitos y el ritmo de producción.",
                          "Affects every building using the original recipe. Requirements and production speed stay the same."))
                .foregroundStyle(ice).fixedSize(horizontal:false,vertical:true)
            Divider()
            title(ruleText("Consume por ciclo","Consumes per cycle"),"arrow.down.circle")
            fields("consumption",$factory.costs)
            title(ruleText("Produce por ciclo","Produces per cycle"),"arrow.up.circle")
            fields("production",$factory.yields)
            Divider()
            Toggle(ruleText("Añadir un aviso independiente de reservas","Add a separate stock warning"),isOn:$factory.event)
            if factory.event {
                HStack {
                    Text(ruleText("Cada","Every"))
                    quantity(ruleText("Minutos","Minutes"),$factory.minutes)
                    Text(ruleText("min, si","min, if"))
                    material(ruleText("Reserva","Stock"),$factory.observed)
                    Text("<")
                    quantity(ruleText("Umbral","Threshold"),$factory.threshold)
                }
                TextField(ruleText("Texto del aviso","Notice text"),text:$factory.message)
                Text(ruleText("Simular prueba el aviso. Los edificios producen durante la partida.",
                              "Simulation tests the notice. Buildings produce goods in the game."))
                    .foregroundStyle(dim)
            }
        }
    }

    private var triggerForm: some View {
        HStack {
            Picker(ruleText("Cuando","When"),selection:$rule.trigger) {
                ForEach(RuleDraft.Trigger.allCases.filter { $0 != .remove || s.building != nil },id:\.self) { trigger in
                    Text(trigger.title).tag(trigger)
                }
            }.frame(width:286)
            switch rule.trigger {
            case .tick:
                quantity(ruleText("Minutos","Minutes"),$rule.minutes)
                Text(ruleText("minutos · 1 a 14 400","minutes · 1 to 14,400")).foregroundStyle(ice)
            case .button:
                TextField(ruleText("Nombre del botón","Button name"),text:$rule.button)
            case .change:
                material(ruleText("Observación","Observe"),$rule.watch,true)
            default:
                EmptyView()
            }
        }
    }

    private var eventForm: some View {
        VStack(alignment:.leading,spacing:11) {
            triggerForm
            Divider()
            title(ruleText("Si se cumple todo lo marcado","If all selected conditions hold"),"arrow.triangle.branch")
            HStack {
                Toggle(ruleText("Reserva de","Stock of"),isOn:$rule.checkStock)
                if rule.checkStock {
                    material(ruleText("Reserva","Stock"),$rule.observed)
                    Text(ruleText("inferior a","below"))
                    quantity(ruleText("Umbral","Threshold"),$rule.threshold)
                }
            }
            HStack {
                Toggle(ruleText("Contador de al menos","Counter at least"),isOn:$rule.checkCounter)
                if rule.checkCounter { quantity(ruleText("Mínimo","Minimum"),$rule.minimum) }
            }
            Divider()
            title(ruleText("Entonces, en este orden","Then, in this order"),"list.number")
            HStack {
                Toggle(ruleText("Cambiar","Change"),isOn:$rule.change)
                if rule.change {
                    material(ruleText("Recurso","Resource"),$rule.material)
                    quantity(ruleText("Ajuste","Change"),$rule.amount)
                    Text(rule.material == "steamCores" ? "+1 / +5" : ruleText("−50 a +50","−50 to +50")).foregroundStyle(ice)
                }
            }
            if rule.change {
                Text(ruleText("Un valor negativo consume. Si falla el ajuste, se omiten las acciones siguientes.",
                              "Negative values spend stock. If the change fails, later actions are skipped."))
                    .foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            }
            HStack {
                Toggle(ruleText("Sumar al contador","Add to counter"),isOn:$rule.count)
                if rule.count { quantity(ruleText("Incremento","Increment"),$rule.increment) }
            }
            HStack {
                Toggle(ruleText("Mostrar aviso","Show a notice"),isOn:$rule.notify)
                if rule.notify { TextField(ruleText("Texto del aviso","Notice text"),text:$rule.message) }
            }
        }
    }

    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text(ruleText("Crear regla","Create rule")).font(.custom("Georgia",size:25))
                Spacer()
                if s.building == nil && !recipes.isEmpty {
                    Picker(ruleText("Modo","Mode"),selection:$production) {
                        Text(ruleText("Evento","Event")).tag(false)
                        Text(ruleText("Producción","Production")).tag(true)
                    }.labelsHidden().pickerStyle(.segmented).frame(width:252)
                }
            }
            if let item = s.item {
                Text(item.blockName + ruleText(" · dev1 · Solo para simular y validar. No instales el ZIP.",
                                              " · dev1 · Simulation and validation only. Do not install the ZIP."))
                    .foregroundStyle(amber).lineLimit(2)
            } else {
                Text(ruleText("Mod completo","Whole mod")+" · "+s.studio.active+" · "+ruleText("Ciudad","City"))
                    .foregroundStyle(ice).lineLimit(1)
            }
            ScrollView {
                Group {
                    if production { recipeForm }
                    else { eventForm }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(15)
            }.background(soft,in:RoundedRectangle(cornerRadius:7))
            if !error.isEmpty { Text(error).foregroundStyle(amber).lineLimit(3).help(error) }
            HStack {
                Text(ruleText("Se añade al borrador. Revisa los bloques antes de aplicar al mod.",
                              "Adds to the draft. Review the blocks before applying to the mod."))
                    .foregroundStyle(ice).font(.callout).fixedSize(horizontal:false,vertical:true)
                Spacer()
                Button(tr("Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(ruleText("Añadir al lienzo","Add to canvas")) {
                    do {
                        try s.addRule(production ? factory : rule)
                        dismiss()
                    } catch { self.error = tr(error.localizedDescription) }
                }.buttonStyle(GameButton(primary:true)).keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width:676,height:510).textFieldStyle(.roundedBorder)
            .background(GameSurface(texture:"metal",strength:0.22)).preferredColorScheme(.dark)
            .onAppear {
                if startInProduction == true && s.building == nil && !recipes.isEmpty { production = true }
                if startInProduction != false, let id = s.focus, let name = s.references["production"]?[id],recipes.contains(where:{$0.0 == name}) {
                    factory.choose(name,catalog:s.catalog)
                    production = true
                } else if let first = recipes.first, !recipes.contains(where:{$0.0 == factory.recipe}) {
                    factory.choose(first.0,catalog:s.catalog)
                }
            }
            .onChange(of:production) { _,_ in error = "" }
    }
}

struct RuleButton: View {
    @ObservedObject var s: BlockSession
    private struct Request: Identifiable {
        let id = UUID()
        let production: Bool?
    }
    @State private var request: Request?
    var body: some View {
        Button { request = Request(production:nil) } label: {
            Label(ruleText("Crear regla","Create rule"),systemImage:"plus.circle")
                .font(.system(size:12,weight:.semibold)).padding(.horizontal,10).padding(.vertical,7)
                .foregroundStyle(ink).background(amber,in:RoundedRectangle(cornerRadius:6)).contentShape(Rectangle())
        }.buttonStyle(.plain).fixedSize()
         .sheet(item:$request) { route in RuleComposer(s:s,startInProduction:route.production) }
         .onChange(of:s.studio.ruleRequest, initial:true) { _, value in
             if let production = value {
                 s.studio.ruleRequest = nil
                 request = Request(production:production)
             }
         }
    }
}
