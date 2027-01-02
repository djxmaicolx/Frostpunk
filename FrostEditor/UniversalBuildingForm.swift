import SwiftUI

struct UniversalBuildingForm: View {
    @ObservedObject var s:Studio
    let code:String
    @State private var draft = UniversalBuilding.Draft()
    @State private var ids:[String] = []
    @State private var message = ""
    @State private var blocked = false
    @State private var ready = false
    @State private var preview = 0
    @State private var showCosts = false

    private var isPanel:Bool { UniversalBuilding.panel(code) }
    private var isCatalog:Bool { UniversalBuilding.groupsByCode[code] != nil }
    private var isSystem:Bool { UniversalBuilding.systemIDs[code] != nil }
    private var supportedTypes:[BuildingType] { s.extra.definitions.filter { !$0.base.isEmpty } }
    private var selectedType:BuildingType? { supportedTypes.first { $0.id == draft.existing } }
    private var base:BuildingVariant? { s.engine.buildings[draft.id]?.variant(draft.scenario) }

    private func start() {
        guard !ready else { return }
        ready = true
        showCosts = code == "T32"
        if isSystem {
            if let row = UniversalBuilding.system(code) {
                draft.systemValue = number(s.extra.systems?[row.id] ?? row.before)
            } else {
                blocked = true
                message = authorText("Falta este ajuste en el catálogo.", "This system is missing from the catalog.")
            }
            return
        }
        ids = UniversalBuilding.choices(s,code)
        var preferred = [s.activeObject.flatMap{s.selectorID($0)} ?? "",s.section == .map || s.picked==tentID ? "":s.picked,ObjectRole.house,tentID]
        if isPanel && s.activeObject==nil && s.picked==tentID {
            preferred.insert("ef89bf3e0a1a40bfa149355bdc4e83b5",at:0)
        }
        if code == "T25" {
            preferred = [s.focusedRecipe ?? ""] + s.recipeIDs(s.picked) + ["925cc17cc4c067ae0248aaef7ff14ed5"]
        }
        if let key = preferred.first(where: { ids.contains($0) }) ?? ids.first {
            draft.choose(s,code,key,variant:key == s.picked ? s.originalScenario : nil)
        }
        let current = s.section == .map ? s.activeObject?.previewType : s.typeSelection
        if isPanel, let id = current, supportedTypes.contains(where: { $0.id == id }) {
            selectType(id)
        }
    }

    private func selectType(_ id:String) {
        message = ""
        blocked = false
        do {
            try draft.chooseType(s,id)
            preview = Int(draft.design.start) ?? 0
        } catch {
            blocked = true
            message = tr(error.localizedDescription)
        }
    }

    private func apply() {
        do {
            try draft.apply(s,code)
            s.finishTemplate()
        } catch {
            message = tr(error.localizedDescription)
        }
    }

    private func note(_ text:String, warning:Bool = false) -> some View {
        Text(text).font(.callout).foregroundStyle(warning ? amber : dim)
            .fixedSize(horizontal:false,vertical:true)
    }
    private func entry(_ title:String, _ value:Binding<String>, width:CGFloat? = nil) -> some View {
        HStack {
            Text(title).frame(minWidth:125,alignment:.leading)
            if width != nil { Spacer(minLength:4) }
            TextField(title,text:value).labelsHidden().frame(width:width)
        }
    }
    private func quantity(_ label:String, key:String, original:Double,icon:String) -> some View {
        let binding = Binding(get:{ draft.values[key] ?? "" },set:{ draft.values[key] = $0 })
        return HStack {
            TemplateResource(resource:icon=="hours" ? "clock":icon,size:24)
            Text(label)
            Spacer()
            Text(number(original)).foregroundStyle(dim).monospacedDigit()
            Image(systemName:"arrow.right").foregroundStyle(dim)
            TextField(label,text:binding).labelsHidden().sceneRect("quantity."+icon).frame(width:72).font(.title3.bold()).foregroundStyle(treeGold).textFieldStyle(.plain).padding(5).background(ice.opacity(0.10))
            Button { draft.values[key] = number(original) } label: { Image(systemName:"arrow.uturn.backward") }
                .help(authorText("Restaurar original","Restore original"))
                .accessibilityLabel(authorText("Restaurar ","Restore ") + label)
        }
    }

    @ViewBuilder private var destination:some View {
        if ids.isEmpty {
            note(authorText("No hay destinos compatibles en el catálogo.", "No compatible targets in this catalog."),warning:true)
        } else {
            Picker(code == "T25" ? authorText("Receta","Recipe") : authorText("Base","Base"),
                   selection:Binding(get:{ draft.id },set:{ key in
                       draft.choose(s,code,key)
                       message = ""
                   })) {
                ForEach(ids,id:\.self) { id in
                    Text(UniversalBuilding.label(s,id,code) + " · " + id.prefix(6)).tag(id)
                }
            }
        }
    }

    private var catalogScope:String {
        switch code {
        case "T24":return authorText("Afecta a todas las obras del tipo original. La duración de las fases del generador se hereda.",
                                      "Changes all construction for the original type. Generator stages inherit their duration.")
        case "T25":return authorText("Cantidades por tanda de la receta original. Si varias instalaciones la comparten, todas cambian. Se conserva la duración.",
                                      "Amounts per batch of the original recipe. All buildings sharing it change together. Duration stays the same.")
        case "T26":return authorText("Capacidad aportada por cada depósito asignado al recurso. El límite inicial y las mejoras se conservan.",
                                      "Capacity added by each depot assigned to the resource. Initial storage and upgrades stay unchanged.")
        case "T27":return authorText("Tasa de la fuente elegida. Compara a igual eficiencia y radio de recolección.",
                                      "Rate for this source. Compare at the same efficiency and gathering radius.")
        default:return authorText("Coste de funcionamiento del tipo original. Comprueba el consumo en actividad y en reposo.",
                                   "Running cost of the original type. Compare consumption during operation and at rest.")
        }
    }

    @ViewBuilder private var amounts:some View {
        if let item = s.items[draft.id] {
            VStack(spacing:8) {
                ForEach(UniversalBuilding.groupsByCode[code] ?? [],id:\.self) { group in
                    let rows = item.fields.filter { $0.group == group }
                    if !rows.isEmpty {
                        if group=="production" {
                            Image(systemName:"arrow.down.circle.fill").font(.title2).foregroundStyle(treeGold).frame(maxWidth:.infinity)
                        }
                        Text(tr(groups[group] ?? group)).captionStyle()
                        ForEach(rows,id:\.resource) { field in
                            quantity(tr(field.title),key:field.key(draft.id),original:field.base,icon:field.resource)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var catalog:some View {
        destination
        if let item=s.items[draft.id] {
            Text(tr(item.name)).font(.custom("Rockwell-Bold",size:19))
            if previewCard == nil {amounts}
            else {
                note(code=="T25" ? authorText("Pulsa el icono de Recursos y escribe las cantidades sobre la receta.","Click the resource icon and edit the amounts on the recipe.") :
                     authorText("Pulsa una cifra de la ficha para editarla.","Click a number in the panel to edit it."))
                DisclosureGroup(tr("Valores originales")) { amounts }
            }
            note(catalogScope)
            note(authorText("Original → propuesta · Todas las cantidades se aplican juntas en ",
                            "Original → proposed · All amounts apply together in ") + s.active + " · FrostGameplay/1")
        }
    }

    @ViewBuilder private var settings:some View {
        if let row = UniversalBuilding.system(code) {
            let resource = code == "T20" ? authorText("Horas de construcción del pozo","Shaft construction hours") :
                code == "T36" ? authorText("Comida cruda por salida","Raw food per hunt") :
                authorText("Carbón de activación","Activation coal")
            Text(tr(row.scenario) + " · 1.6.1 · sys_" + row.id).captionStyle()
            note(code == "T20" ?
                 authorText("Cambia el tiempo base de obra del Pozo del Generador. La torre, el encendido y el calor siguen las reglas del escenario.",
                            "Change the generator shaft build time. The scenario still controls the tower, activation and heat.") :
                 code == "T36" ?
                 authorText("Cantidad base de la expedición de caza. La duración y la producción horaria se mantienen.",
                            "Base amount per hunting trip. This leaves duration and hourly production unchanged.") :
                 authorText("Coste de activación de la entrada Steam levels/3 del perfil. Se conservan el mantenimiento y las demás entradas.",
                            "Activation cost for Steam levels/3 in this profile. Upkeep and other entries stay unchanged."))
            if previewCard == nil {
                HStack {
                    GameIcon(name:code=="T20" ? "clock":code=="T36" ? "raw_food":"coal",size:30)
                    Text(resource).font(.custom("Baskerville",size:20))
                    Spacer()
                    Text(number(row.before)).foregroundStyle(ice)
                    Image(systemName:"arrow.right")
                    SceneText(value:$draft.systemValue,label:resource,size:21,bold:true).frame(width:80).background(GamePlate(color:ice,fill:ink))
                }
            }
            HStack {
                Text(number(row.minimum) + " – " + number(row.maximum)).foregroundStyle(dim)
                Spacer()
                Button(authorText("Ejemplo ","Example ") + number(row.example)) { draft.systemValue = number(row.example) }
                Button(authorText("Original ","Original ") + number(row.before)) { draft.systemValue = number(row.before) }
            }
            note(authorText("Experimental · El valor original retira el ajuste. Al exportar se comprueban la versión y los bytes de origen.",
                            "Experimental · The original value removes this change. Export checks the version and original bytes."),warning:true)
        }
    }

    @ViewBuilder private var rules:some View {
        if let item = s.items[draft.id] {
            let categories = Set(s.items.values.map(\.category)).subtracting(["Recetas",item.category]).sorted()
            Picker(authorText("Categoría","Category"),selection:$draft.category) {
                Text(tr(item.category)).tag("")
                ForEach(categories,id:\.self) { Text(tr($0)).tag($0) }
            }
            Picker(authorText("Investigación adicional","Extra research"),selection:$draft.research) {
                Text(authorText("Ninguna","None")).tag("")
                ForEach(s.engine.technologies.keys.sorted { (s.engine.technologies[$0] ?? "") < (s.engine.technologies[$1] ?? "") },id:\.self) { id in
                    Text(tr(s.engine.technologies[id] ?? id) + " · " + id.prefix(6)).tag(id)
                }
            }
        }
    }

    @ViewBuilder private var create:some View {
        destination
        if let source = s.engine.buildings[draft.id], let variant = base {
            if source.variants.count > 1 {
                Picker(authorText("Variante","Variant"),selection:Binding(get:{ draft.scenario },set:{ name in
                    draft.choose(s,code,draft.id,variant:name)
                    message = ""
                })) {
                    ForEach(source.variants,id:\.scenario) { Text(tr($0.label)).tag($0.scenario) }
                }
            }
            if let step = s.engine.generatorSteps[draft.id] {
                Text(tr(step.scenario) + " · " + String(step.count) + " × " + number(step.hours) + " h").captionStyle()
                note(authorText("La fase conserva las piezas, las horas base por pieza y el cierre nativo. Personaliza sus materiales. Para otra fase crea otro tipo.",
                                "This stage inherits piece count, base hours per piece and native completion. Customize its materials. Create another type for each additional stage."))
            } else {
                note(tr(variant.access) + " · " + authorText("Se heredan la función, el modelo y los requisitos de la base.",
                                                             "Role, model and requirements are inherited from this base."))
            }
            VStack {
                if previewCard == nil || previewCard?.header.isEmpty==true {
                    SceneText(value:$draft.title,label:tr("Nombre"),size:18,bold:true)
                }
                if previewCard?.authorDescription==nil {
                    SceneText(value:$draft.description,label:tr("Descripción"),size:14)
                }
                if let step=s.engine.generatorSteps[draft.id] {
                    HStack(spacing:3) {
                        ForEach(0..<min(32,step.count),id:\.self){_ in
                            Rectangle().fill(ice.opacity(0.6)).frame(height:7)
                        }
                    }.accessibilityLabel(String(step.count))
                }
            }
            if code == "T23" { rules }
            DisclosureGroup(authorText("Coste del nuevo tipo","New type cost"),isExpanded:$showCosts) {
                VStack(spacing:8) {
                    ForEach(variant.costs.keys.sorted(),id:\.self) { key in
                        if let value = variant.costs[key], !(key == "hours" && value == 0) {
                            quantity(tr(resources[key] ?? key),key:key,original:value,icon:key)
                        }
                    }
                }.padding(.top,8)
            }
        }
    }

    private func advance() {
        do {
            _ = try draft.design.program("preview")
            let value = preview.addingReportingOverflow(Int(draft.design.increment) ?? 0)
            if value.overflow { return }
            preview = draft.design.loop && value.partialValue >= (Int(draft.design.threshold) ?? 0)
                ? (Int(draft.design.start) ?? 0) : value.partialValue
            message = ""
        } catch { message = tr(error.localizedDescription) }
    }
    @State private var test=false
    private var sample:some View {
        VStack(spacing:7) {
            SceneText(value:$draft.design.header,label:tr("Título"),size:15,bold:true,limit:2).sceneRect("panelName")
                .background(GamePlate(color:ice,fill:ink))
            HStack {
                SceneText(value:$draft.design.counter,label:tr("Indicador"),size:13,bold:true,limit:2)
                Text(String(preview)).monospacedDigit().font(.title.bold()).foregroundStyle(treeGold)
            }
            ForEach(0..<3,id:\.self) { i in
                if !test || !draft.design.notes[i].isEmpty {
                    SceneText(value:$draft.design.notes[i],label:authorText("Línea opcional ","Optional line ")+String(i+1),size:12,limit:2)
                }
            }
            HStack {
                if test {
                    Button(draft.design.button,action:advance).buttonStyle(GameButton(primary:true))
                    if draft.design.reset {
                        Button(draft.design.resetButton) {preview=Int(draft.design.start) ?? 0}.buttonStyle(GameButton())
                    }
                } else {
                    SceneText(value:$draft.design.button,label:tr("Botón"),size:13,bold:true,upper:true,limit:2)
                        .padding(6).background(GamePlate(color:ice,fill:ink))
                    if draft.design.reset {
                        SceneText(value:$draft.design.resetButton,label:tr("Reiniciar"),size:13,bold:true,upper:true,limit:2)
                            .padding(6).background(GamePlate(color:ice,fill:ink))
                    }
                }
            }
        }.frame(width:302).padding(.top,10)
    }

    private var previewKey:String {
        switch code {
        case "T20":return "a8876e2569228abae3459dc16c06041b"
        case "T36":return "6f7cb92029258c8b78442cf5bbcd7b0e"
        case "T38":return NativeRoute.byName["Generator"] ?? ""
        case "T25":return s.recipeOwner(draft.id) ?? draft.id
        default:return selectedType?.base ?? draft.id
        }
    }
    private var previewCard:PlayerCard? {
        let scenario=selectedType != nil ? selectedType?.scenario:(draft.scenario.isEmpty || isCatalog ? nil:draft.scenario)
        guard var card=s.templateCard(previewKey,scenario,selectedType) else {return nil}
        if !isCatalog && !isSystem && selectedType==nil {card.authorTitle=$draft.title}
        card.authorMode=code
        if isSystem || isCatalog {
            let operation=TemplateOperation(s:s,session:card.session,code:code,draft:$draft,limit:card.limit)
            card.authorPage=AnyView(operation)
            if code=="T25" {card.recipeDetails=AnyView(operation.details)}
        } else if isPanel && !blocked {
            card.authorTab=$draft.design.tab
            card.authorPage=AnyView(ScrollView {sample})
        } else if code=="T32" {card.authorDescription=$draft.description}
        return card
    }
    @ViewBuilder private var building:some View {
        if let card=previewCard {
            card.frame(width:348).sceneRect("card").id(card.identity+draft.existing+draft.id).onAppear {
                card.session.work(false)
                card.session.recipeOpen=false
                if code=="T25" {card.session.engineers=0;card.session.staff=0}
                if card.authorTab != nil {card.session.selectPage(card.tabKeys.count)}
            }
        } else if let model=s.engine.buildings[previewKey]?.variants.first {
            ProfileImage(image:TemplateArt.load("Interiors/"+model.image+".png")).scaledToFit().frame(width:320)
        }
    }

    private var counter:some View {
        VStack(alignment:.leading,spacing:9) {
            VStack {
                entry(authorText("Inicio","Start"),$draft.design.start,width:76)
                entry(authorText("Incremento","Increment"),$draft.design.increment,width:76)
            }
            Toggle(authorText("Segundo botón para volver al inicio","Second button to reset"),isOn:$draft.design.reset)
            Toggle(authorText("Volver al inicio al alcanzar el umbral","Reset at the threshold"),isOn:$draft.design.loop)
            if draft.design.loop { entry(authorText("Umbral","Threshold"),$draft.design.threshold,width:98) }
            Toggle(authorText("Sumar también por tiempo de juego","Also increment with game time"),isOn:$draft.design.timed)
            if draft.design.timed { entry(authorText("Minutos entre incrementos","Minutes between increments"),$draft.design.minutes,width:98) }
        }.onChange(of:draft.design.start) { _,value in preview = Int(value) ?? 0 }
    }

    @ViewBuilder private var panel:some View {
        Picker(authorText("Destino","Target"),selection:Binding(get:{ draft.existing },set:selectType)) {
            Text(authorText("Crear otro tipo desde una base","Create a new type from a base")).tag("")
            ForEach(supportedTypes) { type in
                Text(type.title + " · " + type.id.prefix(6)).tag(type.id)
            }
        }
        if let type = selectedType {
            note(authorText("Programa compartido por el tipo. Cada ejemplar lleva su cuenta.",
                            "The type shares one program. Each instance has its own counter."))
            if blocked {
                Button(authorText("Abrir la ficha del edificio","Open building details")) {
                    s.openType(type)
                    s.finishTemplate()
                }
            }
        } else {
            create
        }
        if !blocked {
            Text(authorText("Pestaña nueva del mod","New mod tab")).captionStyle()
            if previewCard==nil {VStack(spacing:5) {
                SceneText(value:$draft.design.tab,label:tr("Pestaña"),size:13,bold:true,upper:true)
                    .frame(width:190,height:32).background(SelectorArt.bar(190,33))
                sample
            }.padding(12).frame(maxWidth:.infinity).background(ink.opacity(0.88))
            }
            HStack {
                Toggle(authorText("Probar botones","Test buttons"),isOn:$test).toggleStyle(.switch)
                Button(authorText("Desde el inicio","Start over")) {preview=Int(draft.design.start) ?? 0}
            }
            DisclosureGroup(tr("Contador por instancia")) {counter}

        }
    }

    private var action:String {
        if isSystem { return authorText("Aplicar ajuste","Apply setting") }
        if isCatalog { return authorText("Aplicar cantidades","Apply amounts") }
        if isPanel {
            return draft.existing.isEmpty ? authorText("Crear tipo y panel","Create type and panel") :
                authorText("Guardar panel","Save panel")
        }
        return code == "T32" ? authorText("Crear variante de fase","Create stage variant") :
            authorText("Crear tipo independiente","Create independent type")
    }

    var body:some View {
        HStack(alignment:.top,spacing:18) {
            if ready {building}
            VStack(alignment:.leading,spacing:12) {

            if isPanel || code == "T32" {
                note(authorText("Experimental · Requiere MacTypes/dev1. No lo instales en el perfil ordinario.",
                                "Experimental · Requires MacTypes/dev1. Do not install in the standard profile."),warning:true)
            }
            if ready {
                if isSystem { settings }
                else if isCatalog { catalog }
                else if isPanel { panel }
                else { create }
            }
            if !message.isEmpty { note(message,warning:true) }
            Button(action,action:apply).sceneRect("apply").buttonStyle(GameButton(primary:true))
                .disabled(blocked || !ready || s.busy || s.trial.active || (!isSystem && draft.existing.isEmpty && ids.isEmpty))
        }.frame(maxWidth:.infinity,alignment:.leading).padding(10).background(ink.opacity(0.7))
        }.textFieldStyle(.roundedBorder).onAppear(perform:start)
    }
}
