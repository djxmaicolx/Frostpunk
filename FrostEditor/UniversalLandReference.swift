import SwiftUI

struct LandReferenceForm: View {
    typealias Row = [String:Any]
    @ObservedObject var s:Studio
    let code:String
    let source:Data
    @State private var document = Row()
    @State private var stories = StoryEdits()
    @State private var world = WorldEdits()
    @State private var place = ""
    @State private var showPact = false
    @State private var language = "93d6426a"
    @State private var error = ""
    @State private var status = ""

    private var line:LandCargo? { LandCargo.lines.first { $0.stop == place } }
    private var strings:[String:String] {
        (document["localization"] as? [String:[String:String]])?[language] ?? [:]
    }
    private func shipmentText(_ line:LandCargo,_ key:String,_ value:Int) -> String {
        var labels = strings
        guard let source = labels[key] else {return name(line.stop)}
        labels[key] = line.replacing(source,ship:true,value:value)
        if let rail = s.extra.campaign?.railway {
            do {
                try rail.validate()
                try rail.updateText(&labels,english:language=="781880b4")
            } catch {return error.localizedDescription}
        }
        let updated = stories.texts[language+"/"+key] ?? labels[key] ?? source
        let start = "|#if Site113FrenchPact|", end = "|#endif|"
        guard updated.hasPrefix(start), updated.hasSuffix(end) else {return updated}
        let parts = updated.dropFirst(start.count).dropLast(end.count).components(separatedBy:"|#else|")
        return parts.count == 2 ? parts[showPact ? 0:1] : updated
    }
    private var places:[String] {
        switch code {
        case "T01","T03": return WorldEdits.visits
        case "T04": return WorldEdits.outposts
        case "T05","T06": return LandCargo.lines.map(\.stop)
        case "T07": return ["Spring"]
        case "T08": return ["Site113Scouts","Site113OutpostTeam"]
        default: return []
        }
    }
    private func name(_ item:String) -> String {
        if let i = WorldEdits.visits.firstIndex(of:item) { return tr(WorldEdits.names[i]) }
        if item == "Spring" { return tr("Manantial de comida") }
        let path = code == "T04" ? "Site113/WinterOutposts/"+item+"/Name" : "Site113/"+item+"/Displayname"
        return strings[path] ?? item
    }
    private var notice:String {
        switch code {
        case "T01": return authorText("Explorar abre el encuentro en el lugar elegido. Se conservan las ilustraciones y los efectos que no se muestran aquí.",
                                     "Explore opens the encounter at this site. Illustration and effects not listed here are preserved.")
        case "T03": return authorText("Edita la opción de aplazar y los textos de revisita disponibles. El diario conserva las condiciones de cierre y el control de entregas.",
                                     "Edit the defer option and available revisit text. The journal retains completion conditions and delivery tracking.")
        case "T04": return authorText("El requisito de estación afecta al descubrimiento. Se conservan el invierno, la ruta, la mercancía y las existencias.",
                                     "The station requirement affects discovery. Winter, route, goods and stock remain unchanged.")
        case "T05": return authorText("Tres lotes por lugar. El equipo lleva la mercancía hasta la ciudad. El puesto añade un 50 % o un 75 % con la mejora.",
                                     "Three loads per site. The team takes goods back to the city. Outpost teams get 50% more, or 75% with the upgrade.")
        case "T06": return authorText("Cambia la cantidad del transporte de vuelta. Se conservan el coste, la espera y el reembolso si falta el destino.",
                                     "Change the return shipment. Price, cooldown and refund for a missing destination are preserved.")
        case "T07": return authorText("Solo se editan los textos y la respuesta al pasar de cueva a manantial. La sustitución y su condición pertenecen a la referencia.",
                                     "Only text and the response to the cave becoming a spring are editable. The reference controls the swap and trigger.")
        default: return authorText("La revisión periódica de mejoras es común a los equipos. Salida, activación de la estación, plazas y funciones conservan sus reglas.",
                                   "Teams share the periodic upgrade check. Departure, station activation, capacity and roles retain their rules.")
        }
    }

    var body: some View {
        VStack(alignment:.leading,spacing:10) {

            if !document.isEmpty {
                if places.count > 1 {
                    Picker(authorText("Seleccionar","Select"),selection:$place) {
                        ForEach(places,id:\.self) { Text(name($0)).tag($0) }
                    }
                }
                if !["T01","T05"].contains(code) {
                    Picker(authorText("Idioma de los textos locales","Localization language"),selection:$language) {
                        Text("Español").tag("93d6426a")
                        Text("English").tag("781880b4")
                    }
                    Text(authorText("Las respuestas directas se comparten entre idiomas.",
                                    "Direct answers are shared across languages.")).font(.caption)
                }
                if places.contains(place) {
                    if code=="T06",let line {
                        HStack(alignment:.top,spacing:22) {
                            station
                            VStack(spacing:18) {
                                let key="Site113/Trade/"+line.stop+"/Title"
                                let units=world.shipments?[line.key(true)] ?? line.original(true)
                                if strings["Site113/Economy/PactPlus"] != nil {
                                    Toggle(authorText("Vista previa con pacto francés","Preview with French pact"),isOn:$showPact)
                                }
                                Text(shipmentText(line,key,units))
                                    .font(.custom("Rockwell-Bold",size:20))
                                GameRule()
                                controls
                                Text(notice).foregroundStyle(ice)
                            }.padding(16).background(ink.opacity(0.8))
                        }.background(GameSurface(texture:"0d8ed6c5",strength:0.42))
                    } else if ["T04","T08"].contains(code) {
                        HStack(alignment:.top,spacing:22) {
                            VStack(spacing:10) {
                                if code=="T08" {
                                    ProfileImage(image:TemplateArt.tile("864978e4",place=="Site113Scouts" ? 0:1,0,4,4))
                                        .frame(width:88,height:88)
                                }
                                ScrollView {VStack(spacing:10){localFields}}
                            }.frame(width:284,height:465).frame(width:348,height:560).background(ExpeditionFrame())
                            VStack {controls;Text(notice).foregroundStyle(ice)}
                        }.background(GameSurface(texture:"0d8ed6c5",strength:0.32))
                    } else {
                        controls
                    if let id = dilemmaID, let tree = (document["trees"] as? [Row])?.first(where:{
                        ($0["set"] as? Row)?["name"] as? String == id
                    }), let key = tree["id"] as? String, let data = tree["set"] as? Row {
                        let donor=StoryIndex.originals.0[tree["copy"] as? String ?? ""] ?? [:]
                        dilemma(key,donor.merging(data){_,new in new})
                    }
                    localFields
                    Text(notice).font(.callout).foregroundStyle(ice)
                    }
                }
                Text(authorText("Un campo vacío recupera el texto heredado. Se aplican juntos todos los cambios de esta ficha.",
                                "Clear a field to restore inherited text. All edits on this form are applied together."))
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button(authorText("Aplicar al proyecto","Apply to project"),action:commit).buttonStyle(GameButton(primary:true))
                    Button(authorText("Descartar pendientes","Discard pending edits"),action:restore).buttonStyle(GameButton())
                }
            }
            if !status.isEmpty { Text(status).foregroundStyle(ice) }
            if !error.isEmpty { Text(error).foregroundStyle(amber) }
        }.textFieldStyle(.roundedBorder)
        .onAppear {
            do {
                guard let original = try JSONSerialization.jsonObject(with:source) as? Row else { throw Problem(tr("Falta la receta de Site113.")) }
                document = original
                place = places.first ?? ""
                restore()
            } catch { self.error = error.localizedDescription }
        }
        .onChange(of:world) { _,_ in status = "" }
        .onChange(of:stories) { _,_ in status = "" }
    }

    @ViewBuilder private var station:some View {
        if let card=stationCard {
            card.frame(width:348)
        }
    }
    private var stationCard:PlayerCard? {
        guard var card=s.templateCard("52376a5eead13785b84d727cda2cf4d2") else {return nil}
        card.session=s.panelSession("template:station")
        card.title=strings["Site113/RailwayStation/Name"] ?? tr("Estación de tren")
        card.description=strings["Site113/RailwayStation/Description"] ?? card.description
        return card
    }

    private var dilemmaID:String? {
        switch code {
        case "T01","T03": return "Site113_French_"+place
        case "T05": return line?.key(false)
        case "T07": return "Site113_SpringFishing"
        default:return nil
        }
    }

    @ViewBuilder private var controls:some View {
        if code == "T04" {
            Toggle(authorText("Descubrir sin exigir la estación construida","Discover without requiring a completed station"),
                   isOn:Binding(get:{ world.independentPosts?.contains(place) == true },set:{ enabled in
                var edited = world.independentPosts ?? []
                if enabled { edited.insert(place) } else { edited.remove(place) }
                world.independentPosts = edited.isEmpty ? nil : edited
            }))
        } else if code == "T08" {
            Picker(authorText("Intervalo entre revisiones","Time between checks"),
                   selection:Binding(get:{ world.teamInterval ?? 1 },set:{ world.teamInterval = $0 == 1 ? nil : $0 })) {
                ForEach([1,2,4,8],id:\.self) { Text("× \($0)").tag($0) }
            }
        } else if let line {
            cargo(line,ship:code == "T06")
        }
    }

    private func cargo(_ line:LandCargo, ship:Bool) -> some View {
        let key = line.key(ship), original = line.original(ship)
        let amount = Binding<Int>(get:{ world.shipments?[key] ?? original },set:{ value in
            var edits = world.shipments ?? [:]
            edits[key] = value == original ? nil : value
            world.shipments = edits.isEmpty ? nil : edits
        })
        let n = min(9999,max(0,amount.wrappedValue))
        return VStack(alignment:.leading,spacing:6) {
            HStack {
                ProfileImage(image:TemplateArt.tile("f3db7952",1,3,11,22)).frame(width:38,height:38)
                Text(name(line.stop)).font(.custom("Rockwell-Bold",size:18))
                Spacer()
                GameIcon(name:["Madera":"wood","Acero":"steel","Carbón":"coal"][line.resource] ?? "wood",size:36)
                TextField(tr(line.resource),value:amount,format:.number.grouping(.never))
                    .textFieldStyle(.plain).font(.custom("Rockwell-Bold",size:19))
                    .foregroundStyle(treeGold).frame(width:65).sceneRect("cargo")
                Stepper(tr(line.resource),value:amount,in:ship ? 1...9999 : 4...240,step:ship ? 1 : 4).labelsHidden()
            }.padding(16).background(GamePlate(color:ice,fill:ink))
            if !ship {
                Text(authorText("Puesto · \(n*3/2)   Con mejora · \(n*7/4)","Outpost · \(n*3/2)   Upgraded · \(n*7/4)"))
            } else {
                let key = "Site113/Trade/"+line.stop+"/Description"
                if strings[key] != nil { Text(shipmentText(line,key,n)).font(.callout) }
            }
            if n != original {
                Button(authorText("Restaurar cantidad · \(original)","Restore quantity · \(original)")) { amount.wrappedValue = original }
                    .buttonStyle(GameButton())
            }
            Text(authorText("Si ya personalizaste los textos de carga en Guía, revisa allí las cifras.",
                            "If you customized cargo text in Guide, check those figures there.")).font(.caption)
        }
    }

    private func field(_ label:String,_ key:String,_ original:String) -> some View {
        let inherited = original.hasPrefix("@") ? "" : original
        return VStack(alignment:.leading,spacing:3) {
            Text(label).font(.caption).foregroundStyle(ice)
            let field=String(key.split(separator:"/").last ?? "")
            let role:CanvasLine.Role = ["text","FormTeam","Action"].contains(field) ? .answer :
                ["display","Name","Displayname"].contains(field) ? .heading : .detail
            SceneText(value:Binding(get:{ stories.texts[key] ?? inherited },set:{ text in
                stories.texts[key] = text == inherited ? nil : text
            }),label:label,size:role == .heading ? 17:13,bold:role == .heading,upper:role == .answer)
                .sceneRect("local."+field).padding(4).background {if role == .answer {GamePlate(color:ice,fill:ink)}}
        }
    }

    private func inline(_ object:Any?) -> String {
        (object as? Row)?["$text"] as? String ?? object as? String ?? ""
    }

    private func sceneText(_ key:String,_ raw:Any?)->Binding<String> {
        let inherited=StoryIndex.string(raw)
        return Binding(get:{stories.texts[key] ?? inherited},set:{stories.texts[key]=$0==inherited ? nil:$0})
    }
    private func scene(_ id:String,_ data:Row)->some View {
        let choices=data["choices"] as? [Row] ?? []
        let editable=Set(choices.indices.filter{code != "T03" || choices[$0]["name"] as? String == place+"Later"})
        let answers=choices.map{sceneText(($0["id"] as? String ?? "")+"/text",$0["text"])}
        var description=sceneText(id+"/description",data["description"])
        if code=="T05",let line,stories.texts[id+"/description"]==nil {
            let amount=world.shipments?[line.key(false)] ?? line.original(false)
            description = .constant(line.replacing(description.wrappedValue,ship:false,value:amount))
        }
        let train=place=="Train" ? TemplateArt.picture(#"UI\Site113\TrainStopAbsent.dds"#):nil
        return DilemmaStage(title:sceneText(id+"/display",data["display"]),story:description,
            answers:answers,illustration:TemplateArt.layer(data["foreground"]) ?? train,
            city:"0d8ed6c5",expedition:data["dilemma_type"] as? Int==3,
            locked:code=="T03",lockStory:code=="T05",editableAnswers:editable)
    }
    @ViewBuilder private func dilemma(_ id:String,_ data:Row) -> some View {
        scene(id,data)
        if let choices = data["choices"] as? [Row] {
            ForEach(choices.indices,id:\.self) { i in
                let choice = choices[i]
                if let cid = choice["id"] as? String, code != "T03" || choice["name"] as? String == place+"Later" {
                    response(choice,cid,i)
                }
            }
        }
    }

    @ViewBuilder private func response(_ choice:Row,_ id:String,_ index:Int) -> some View {
        Text(authorText("Respuesta ","Answer ")+String(index+1)).captionStyle()
        if choice["result_text"] is Row || choice["result_text"] is String {
            field(authorText("Resultado","Result"),id+"/result_text",inline(choice["result_text"]))
        }
        if let requirement = StoryEdits.requirement(choice) {
            let names = ["Site113TerminalSeen":authorText("terminal","terminal"),"Site113RailsSeen":authorText("raíles","rails"),
                         "Site113Verified":authorText("verificación","verification"),"Site113StationSeen":authorText("estación","station")]
            Toggle(authorText("Quitar requisito de ","Remove requirement for ")+(names[requirement] ?? requirement),
                   isOn:Binding(get:{ stories.freeChoices.contains(id) },set:{ free in
                if free { stories.freeChoices.insert(id) } else { stories.freeChoices.remove(id) }
            }))
        }
        if let (base,_) = StoryEdits.reward(choice) {
            let n = stories.rewards[id] ?? base
            Stepper(authorText("Cooperación · \(n)","Cooperation · \(n)"),
                    value:Binding(get:{ stories.rewards[id] ?? base },set:{ stories.rewards[id] = $0 == base ? nil : $0 }),in:0...6)
        }
    }

    @ViewBuilder private var localFields:some View {
        let captions = [
            "Name":authorText("Nombre","Name"),"Distant":authorText("A distancia","From afar"),
            "Story":authorText("Historia","Story"),"Output":authorText("Producción","Output"),
            "Empty":authorText("Agotado","Depleted"),"Title":authorText("Subtítulo","Subtitle"),
            "Action":authorText("Acción","Action"),"Fishing":authorText("Pesca","Fishing"),"Camp":authorText("Campamento","Camp"),
            "Displayname":authorText("Nombre","Name"),"Description":authorText("Descripción","Description"),
            "FormTeam":authorText("Botón de la estación","Station button"),"Outcome":authorText("Resultado","Outcome"),
            "DepletedDescription":authorText("Al completar","On completion"),"VisitedDescription":authorText("Tras la visita","After visiting")]
        ForEach(localKeys,id:\.self) { path in
            if let original = strings[path], let last = path.split(separator:"/").last {
                field(captions[String(last)] ?? String(last),language+"/"+path,original)
            }
        }
    }

    private var localKeys:[String] {
        switch code {
        case "T03": return ["Description","VisitedDescription","DepletedDescription","Outcome"].map { "Site113/"+place+"/"+$0 }
        case "T04": return ["Name","Distant","Title","Story","Action","Output","Empty"].map { "Site113/WinterOutposts/"+place+"/"+$0 }
        case "T07": return ["Name","Distant","Fishing","Camp","Empty"].map { "Site113/Spring/"+$0 }
        case "T08": return ["Displayname","Description"].map { "Site113/"+place+"/"+$0 } + ["Site113/RailwayStation/FormTeam"]
        default: return []
        }
    }

    private func restore() {
        stories = s.extra.campaign?.stories ?? StoryEdits()
        world = s.extra.campaign?.world ?? WorldEdits()
        error = ""
        status = ""
    }
    private func commit() {
        guard var draft = s.extra.campaign, draft.site else { return }
        var copy = stories
        copy.texts = stories.texts.filter { !$0.value.isEmpty }
        draft.stories = copy
        draft.world = world
        do {
            try UniversalLand.commit(draft,s)
            error = ""
            status = authorText("Cambios aplicados y exportación comprobada en memoria.","Changes applied and export checked in memory.")
        } catch { self.error = error.localizedDescription; status = "" }
    }
}
