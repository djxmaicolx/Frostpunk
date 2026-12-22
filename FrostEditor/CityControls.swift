import SwiftUI

struct TrialClock:View {
    @ObservedObject var s:Studio
    @State private var more=false
    func stockBar(compact:Bool)->some View {
        HStack(spacing:compact ? 14:12) {
            ForEach(["wood","steel","coal","raw_food","food_rations","steam_cores"],id:\.self) { k in
                let name=resources[k] ?? k
                let value=String(s.trial.stock[k,default:0])
                HStack(spacing:4) {
                    if compact {Image(systemName:materialIcons[k] ?? "cube").foregroundStyle(ice)}
                    else {Text(name).foregroundStyle(dim)}
                    Text(value).bold()
                }.accessibilityElement(children:.ignore).accessibilityLabel(name+" "+value)
                    .help(name+" · "+value+" / "+String(s.trial.capacity[k,default:0]) +
                          " · En tránsito "+String(s.trial.inTransit[k,default:0])+" · Reservas "+String(s.trial.reserved[k,default:0]))
            }
        }
    }
    var body:some View {
        VStack(spacing:6) {
            if s.trial.active {
                HStack(spacing:9) {
                    Text(s.trial.clock).bold().monospacedDigit()
                    Button(s.trial.paused ? "Reanudar":"Pausa") {s.trial.paused.toggle()}.trialTarget("Reloj")
                    Picker("Velocidad",selection:$s.trial.speed) {
                        ForEach([1,5,15],id:\.self) { Text("\($0)×").tag($0) }
                    }.labelsHidden().frame(width:68).help("1× avanza dos minutos de ciudad por segundo")
                    ForEach([1,15,60],id:\.self) { n in
                        Button(n==60 ? "+1 h":"+\(n) min") {s.stepTrial(n)}.trialTarget(n==60 ? "+1 h":"+\(n) min")
                    }
                    Spacer()
                    Button("Ciudad"){more.toggle()}.popover(isPresented:$more) { TrialEconomy(s:s) }
                    Menu {
                        Button("Reiniciar ciudad de prueba"){s.beginTrial()}
                        Button("Terminar prueba"){s.endTrial()}.trialTarget("Salir de la prueba")
                    } label:{Image(systemName:"arrow.counterclockwise")}.menuStyle(.borderlessButton).frame(width:36)
                }
                HStack(spacing:10) {
                    Text("\(s.trial.temperature) °C").foregroundStyle(ice)
                    Label("\(s.trial.workers) obr. · \(s.trial.engineers) ing. · \(s.trial.automata) aut.",systemImage:"person.2")
                        .help("Personal disponible")
                    Divider().frame(height:14)
                    ViewThatFits(in:.horizontal) {
                        stockBar(compact:false).fixedSize()
                        stockBar(compact:true).fixedSize()
                        ScrollView(.horizontal) {stockBar(compact:true)}
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }.monospacedDigit()
            } else {
                HStack {
                    Label("Ciudad de prueba",systemImage:"clock").bold()
                    Text("Temporal · Sin guardado").foregroundStyle(dim)
                    Spacer()
                    Picker("Dificultad",selection:$s.trialDifficulty) {
                        ForEach(Array(["Fácil","Media","Difícil","Extrema"].enumerated()),id:\.offset){ i,t in Text(t).tag(i) }
                    }.frame(width:184)
                    Button("Iniciar prueba"){s.beginTrial()}.trialTarget("Iniciar prueba").buttonStyle(.borderedProminent)
                }
            }
        }.controlSize(.small).font(.callout).padding(.horizontal,14).padding(.vertical,7).background(ink.opacity(0.82))
    }
}

struct TrialEconomy:View {
    @ObservedObject var s:Studio
    @State private var resource="wood"
    @State private var delta=10
    @State private var filter=""
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            Text("Ciudad · "+s.trial.clock).font(.title2)
            Text("\(s.trial.people) habitantes · \(s.trial.beds) plazas · \(s.trial.ill) enfermos · \(s.trial.hungry) con hambre")
            if !s.trial.generatorHint.isEmpty {
                Text(s.trial.generatorHint).font(.callout).foregroundStyle(ice)
                if let id=TestCityGenerator.paths[s.trial.mode]?.first?.initial.first, s.trial.unlocks[id] != nil {
                    Button("Dar señal inicial de prueba · "+s.trial.signalTitle(id)){s.trial.trigger(id)}
                }
            }
            Picker("Generador",selection:Binding(get:{s.trial.generator},set:{s.trial.heat($0)})) {
                Text("Apagado").tag(0)
                ForEach(1...4,id:\.self){Text("Nivel \($0)").tag($0)}
            }.pickerStyle(.segmented)
                .disabled(["BUILDERS","RECONQUEST"].contains(s.trial.mode) || (s.trial.mode=="Builders" && !s.trial.generatorCompleted))
            Divider()
            Text("Existencias · Ajuste manual de prueba").captionStyle()
            HStack {
                Picker("Recurso",selection:$resource) {
                    ForEach(Set(s.trial.stock.keys).union(resources.keys).subtracting(["hours"]).sorted(),id:\.self){ k in
                        Text((resources[k] ?? k)+" · "+String(s.trial.stock[k,default:0])).tag(k)
                    }
                }.labelsHidden()
                TextField("Cantidad",value:$delta,formatter:NumberFormatter()).frame(width:70)
                Button("Aplicar"){s.trial.supply(resource,delta)}.disabled(!(-100000...100000).contains(delta))
            }
            Text("Investigación · "+(s.trial.techs[s.trial.research] ?? "Sin proyecto")).bold()
            if !s.trial.research.isEmpty {ProgressView(value:s.trial.discovery)}
            Search(text:$filter,prompt:"Buscar ley, tecnología o señal")
            HStack(alignment:.top) {
                options("Investigar",s.trial.techs){s.trial.investigate($0)}
                options("Firmar",s.trial.laws){s.trial.sign($0)}
                options("Señal de prueba",s.trial.unlocks){s.trial.trigger($0)}
            }
            HStack {
                Text(s.trial.notice).foregroundStyle(amber).lineLimit(2)
                Spacer()
                Menu("Historial") {
                    ForEach(Array(s.trial.events.enumerated().reversed()),id:\.offset){ _,event in Text(event) }
                }.frame(width:105)
            }
            if s.trial.cooldown>0 {Text("Próxima ley en "+String(s.trial.cooldown)+" min")}
            if s.trial.generator>0 && !s.trial.heatAvailable {Text("Falta carbón para alimentar el generador").foregroundStyle(amber)}
            Text("Simulación manual. El clima usa calendarios locales. Salud, calor, transporte y necesidades son aproximaciones.").foregroundStyle(dim)
        }.padding(16).frame(width:598).font(.callout)
    }
    func options(_ title:String,_ entries:[String:String],run:@escaping(String)->Void)->some View {
        VStack(alignment:.leading) {
            Text(title).bold()
            ScrollView {
                LazyVStack(alignment:.leading) {
                    ForEach(entries.keys.filter{filter.isEmpty || $0.localizedCaseInsensitiveContains(filter) || entries[$0]!.localizedStandardContains(filter)}.sorted{entries[$0]!<entries[$1]!},id:\.self){ id in
                        Button(entries[id]!){run(id)}.lineLimit(2).help(id)
                    }
                }
            }.frame(height:168)
        }
    }
}

struct TrialSidebar:View {
    @ObservedObject var s:Studio
    @State private var query=""
    var selected:Placed? {s.activeObject}
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Button("Construir"){s.selected=nil;s.tool = .assets}
                Button("Calles"){s.tool = .streets;s.selected=nil;s.trialChoice=""}
                Spacer()
                Button("Salir de la prueba"){s.endTrial()}.trialTarget("Salir de la prueba")
            }.controlSize(.small)
            Divider()
            if s.tool == .streets {
                Toggle("Tramo en arco",isOn:$s.streetArc)
                Text("Arrastra desde la red central hasta el sector. El trazado se comprueba sobre la ciudad de prueba.").foregroundStyle(dim)
                Text("\(s.grid.contacts) edificios con acceso")
            } else if let id=s.selected,let key=s.trialSites[id] {
                ScrollView {
                    s.player(key,nil,nil,nil,site:id).id(id)
                    Button("Comportamiento original"){s.originalSheet=s.currentOriginal}
                }
            } else if let id=s.selected,s.trial.heaps[id] != nil {
                TrialSiteControls(s:s,id:id,tab:"")
            } else if let o=selected,let key=s.selectorID(o),s.trial.units[o.id] != nil {
                let t=s.extra.definitions.first{$0.id==o.previewType}
                if let u=s.trial.units[o.id],u.needsStreet && !u.street && o.polar != nil {
                    Button("Conectar a la red"){s.connectTrial(o.id)}
                        .trialTarget("Conectar a la red")
                        .help("Prueba los laterales y un arco de acceso. No se descuenta madera por las calles de prueba.")
                }
                ScrollView {
                    s.player(key,t?.scenario ?? o.previewScenario,t,o).id(o.id)
                    Button("Comportamiento original"){s.originalSheet=s.currentOriginal}
                }
            } else {
                Text("Construcción").font(.title2)
                if !s.trial.generatorHint.isEmpty {
                    Text(s.trial.generatorHint).font(.caption).foregroundStyle(ice).lineLimit(3).help(s.trial.generatorHint)
                }
                Search(text:$query,prompt:"Edificio o tipo propio")
                if let slots=s.choiceAreas {
                    Text(slots.isEmpty ? "Sin parcela libre compatible en este mapa.":"Parcelas libres · "+String(slots.count)+" · Elige una posición o busca la más cercana al centro.").font(.caption).foregroundStyle(slots.isEmpty ? amber:dim)
                } else {
                    Text("Elige un tipo y pulsa en el terreno en Metal o en el plano o busca un sector libre.").font(.caption).foregroundStyle(dim)
                }
                Button("Construir en hueco libre"){s.buildChoice()}.trialTarget("Construir en hueco libre").disabled(s.trialChoice.isEmpty)
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:5) {
                        ForEach(s.extra.definitions.filter{!$0.base.isEmpty}) {t in
                            choice(t.id,"Mod · "+t.title,t.costs)
                        }
                        ForEach(s.engine.buildings.keys.sorted{(s.items[$0]?.name ?? "") < (s.items[$1]?.name ?? "")},id:\.self) {key in
                            if let source=s.engine.buildings[key],let item=s.items[key] {
                                let v=source.variant(NativeRoute.scenarios[s.rules.scenario]) ?? source.variants[0]
                                choice(key,item.name,v.costs)
                            }
                        }
                    }
                }
            }
            Spacer(minLength:0)
            if s.trial.heaps.values.contains(where:{$0.manual}) {
                Menu("Recogida manual") {
                    ForEach(s.trial.heaps.keys.sorted(),id:\.self) { id in
                        if let h=s.trial.heaps[id],h.manual {
                            Button((resources[h.key] ?? h.key)+" · "+String(h.remaining)+" · "+String(h.distance)+" m") {
                                s.selected=id;s.tool = .assets;s.trialChoice=""
                            }
                        }
                    }
                }
            }
            if let generator=s.trialSites.first(where:{NativeRoute.entities[$0.value]?.panel=="GENERATOR"}) {
                Button("Generador"){s.selected=generator.key;s.trialChoice="";s.tool = .assets}.trialTarget("Generador")
            }
            if !s.trial.units.isEmpty {
                Divider()
                Menu("Seleccionar instancia · \(s.trial.units.count)") {
                    ForEach(s.trialObjects.filter{s.trial.units[$0.id] != nil}) { o in
                        Button(o.name+" · "+String(o.id.prefix(6))){s.showInstance(o)}
                    }
                }
            }
        }.padding(12).frame(width:selected==nil && s.trialSites[s.selected ?? ""]==nil ? 292:384).background(GameSurface())
    }
    @ViewBuilder func choice(_ id:String,_ name:String,_ baseCosts:[String:Double])->some View {
        let key=s.extra.definitions.first{$0.id==id}?.base ?? id
        let phase=s.engine.generatorSteps[key]
        let costs=phase.map{baseCosts.merging(["hours":$0.hours]){_,b in b}} ?? baseCosts
        if query.isEmpty || name.localizedStandardContains(query) || id.contains(query) {
            Button {s.trialChoice=id} label:{
                VStack(alignment:.leading,spacing:3) {
                    Text(name+(phase.map{" · "+$0.scenario+" · tiempo base"} ?? "")).bold()
                    Text(costs.keys.sorted().map{number(costs[$0]!)+" "+($0=="hours" ? "h":resources[$0] ?? $0)}.joined(separator:" · "))
                        .font(.caption).foregroundStyle(dim)
                }.frame(maxWidth:.infinity,alignment:.leading).padding(7)
                    .background(s.trialChoice==id ? ice.opacity(0.2):soft,in:RoundedRectangle(cornerRadius:5))
            }.buttonStyle(.plain)
        }
    }
}

// La vista toma una copia de lectura de la unidad en cada dibujo. Las órdenes llevan siempre su ID.
struct TrialUnitControls:View {
    @ObservedObject var s:Studio
    let u:TestCity.Unit
    let tab:String
    let primary,schedule:Bool
    let confirmChange:Bool
    func order(_ action:TestCity.Action) {s.order(u.id,action)}
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:7) {
                if !u.building && !u.dismantling {TrialCommunity(s:s,u:u,tab:tab)}
                if !u.building && !u.dismantling && s.trial.mode=="BUILDERS" {
                    custody
                }
                if let target=u.finishedTemplate {
                    Text("Pieza terminada").bold()
                    Text(s.trial.signalTitle(target))
                    Text(s.trial.generatorHint).foregroundStyle(ice)
                    Text(target).font(.caption.monospaced()).textSelection(.enabled)
                } else if tab=="FOOD_ECONOMY" {
                    ledger(["raw_food","food_rations"])
                    Text("Habitantes · "+String(s.trial.people))
                    Text("Sin ración al último cierre · "+String(s.trial.hungry))
                    Text("El balance de alimentación se calcula al cierre diario.").foregroundStyle(dim)
                } else if ["RESOURCE_DEPOT_LIST","RESOURCES_TRANSPORT","TAB_RESOURCES_TRANSPORT"].contains(tab) {
                    ledger(s.trial.stock.keys.sorted())
                } else if tab=="WORKER_DETAILS" {
                    if u.building || u.dismantling {
                        if (u.plan.phase ?? 0)>0 && !u.dismantling {
                            staffing("Obreros",u.workers,TestCity.Action.workers)
                            staffing("Ingenieros",u.engineers,TestCity.Action.engineers)
                        } else {
                            Text("En la obra").bold()
                            Text("Obreros · "+String(u.builders))
                            Text("Ingenieros · "+String(u.specialists))
                        }
                        Text("Eficiencia · "+String(Int(u.efficiency*100))+" %")
                    } else {
                        Text("Personal asignado · "+String(u.staff)+" / "+String(u.limit)).bold()
                        if !u.specialized {Text("Obreros · "+String(u.workers))}
                        Text("Ingenieros · "+String(u.engineers))
                        if u.acceptsAutomata {Text("Autómatas · "+String(u.automata))}
                        if u.crew>0 {Text("Presos · "+String(u.crew))}
                        if !u.shift.isEmpty {Text(u.shift)}
                    }
                    Divider()
                    Text("Disponibles en la ciudad").bold()
                    if u.specialized && !u.building && !u.dismantling {Text(String(s.trial.engineers)+" ingenieros")}
                    else {Text(String(s.trial.workers)+" obreros · "+String(s.trial.engineers)+" ingenieros")}
                    if u.acceptsAutomata {Text(String(s.trial.automata)+" autómatas")}
                } else if tab=="PATIENTS_DETAILS" {
                    Text("Pacientes · \(u.patients) / \(u.plan.patients)")
                } else if tab.contains("RESIDENT") {
                    Text("Residentes · \(u.residents) / \(u.plan.beds)")
                    Text("Nivel térmico estimado · \(u.warmth) de 5")
                } else if primary {
                    if u.workRadius>0 {
                        Text("Puestos con mejora de trabajo · "+String(u.workRecipients)).bold()
                        Text("Zona visible · "+number(u.workDisplayRadius)+" m    Alcance · "+number(u.workRadius)+" m")
                            .foregroundStyle(ice)
                    }
                    if u.workBoost>1 {
                        Text(u.workSource+" · +"+String(Int(((u.workBoost-1)*100).rounded()))+" %").foregroundStyle(ice)
                        if u.workOverlap {Text("Al coincidir dos tipos solo se aplica una mejora en la prueba.").foregroundStyle(amber)}
                    }
                    if confirmChange && !u.recipes.isEmpty { dockRecipes }
                    if u.limit>0 {
                        Text("Personal · \(u.staff) / \(u.limit)    Eficiencia · \(Int(u.efficiency*100)) %").bold()
                        if !u.specialized {staffing("Obreros",u.workers,TestCity.Action.workers)}
                        staffing("Ingenieros",u.engineers,TestCity.Action.engineers)
                        if u.acceptsAutomata {staffing("Autómatas",u.automata,TestCity.Action.automata)}
                    }
                    if schedule && u.shifts.count>1 {
                        Picker("Turno",selection:Binding(get:{u.shift},set:{order(.shift($0))})) {
                            ForEach(u.shifts,id:\.self) { Text($0).tag($0) }
                        }
                    }
                    if let levels=u.plan.heaters,!levels.isEmpty {
                        Picker("Alcance",selection:Binding(get:{u.range},set:{order(.range($0))})) {
                            ForEach(levels.indices,id:\.self) { i in Text("Nivel "+String(i+1)).tag(i) }
                        }
                        Text("Radio "+number(u.radius)+" · Carbón/h "+String(u.heater))
                    }
                    if !confirmChange && !u.recipes.isEmpty { recipes }
                    if u.hasBoiler {
                        Toggle("Calefactor",isOn:Binding(get:{u.boiler},set:{order(.boiler($0))}))
                        if u.boilerHeat>0 {
                            Text("+\(u.boilerHeat) niveles · \(u.boilerCoal) carbón/h en actividad").font(.caption)
                        } else {Text("Requiere investigar calefactores").font(.caption)}
                    }
                    if u.hasEmergency {
                        let time=max(0,u.emergencyUntil-s.trial.minutes)
                        let wait=max(0,u.emergencyReady-s.trial.minutes)
                        Button(time>0 ? "Turno de emergencia · \(time) min":wait>0 ? "Disponible en \(wait) min":"Turno de emergencia") {order(.emergency)}.disabled(wait>0)
                    }
                    if !u.storage.isEmpty {
                        Picker("Almacenar",selection:Binding(get:{u.reservoir},set:{order(.storage($0))})) {
                            Text("Sin asignar").tag("")
                            ForEach(u.storage.keys.sorted(),id:\.self){Text(resources[$0] ?? $0).tag($0)}
                        }
                    }
                    if u.plan.components.contains("TechnologyResearch") {
                        Text(s.trial.techs[s.trial.research] ?? "Elige la investigación en Ciudad")
                        if !s.trial.research.isEmpty {ProgressView(value:s.trial.discovery)}
                    }
                    if u.plan.beds>0 {Text("Residencia · \(u.residents) / \(u.plan.beds)")}
                    if u.needsStreet {Text(u.street ? "Conectado a la red":"Falta una calle conectada").foregroundStyle(ice)}
                    if !u.produced.isEmpty {
                        Text("Producción acumulada").bold()
                        ForEach(u.produced.keys.sorted(),id:\.self){k in
                            Text((resources[k] ?? k)+" · "+String(u.produced[k]!))
                        }
                    }
                }
            }.frame(maxWidth:.infinity,alignment:.leading).padding(10)
        }.buttonStyle(.bordered).controlSize(.small).font(.callout).frame(maxHeight:268)
    }
    func ledger(_ keys:[String])->some View {
        VStack(alignment:.leading,spacing:6) {
            ForEach(keys,id:\.self) {key in
                let cap=s.trial.capacity[key,default:0]
                let amount=s.trial.stock[key,default:0]
                HStack {
                    Text(resources[key] ?? key).bold()
                    Spacer()
                    Text(String(amount)+" / "+String(cap)).monospacedDigit()
                }
                ProgressView(value:min(1,Double(amount)/Double(max(1,cap))))
                Text("En tránsito · "+String(s.trial.inTransit[key,default:0])+"    Reservas · "+String(s.trial.reserved[key,default:0])).foregroundStyle(dim)
            }
        }
    }
    func staffing(_ label:String,_ n:Int,_ action:@escaping(Int)->TestCity.Action)->some View {
        HStack {
            Text(label)
            Spacer()
            Button("−"){order(action(n-1))}.trialTarget("Retirar "+label).disabled(n==0)
            Text(String(n)).monospacedDigit().frame(width:22)
            Button("+"){order(action(n+1))}.disabled(u.staff>=u.limit)
            Button("Máx."){order(action(label=="Autómatas" ? 1:n+u.limit-u.staff))}
                .trialTarget("Máx. "+label).disabled(u.staff>=u.limit || (label=="Autómatas" && n>0))
        }
    }
    func flow(_ recipe:TestCityRules.Recipe)->String {
        let inputs=recipe.cost.keys.sorted().map{String(recipe.cost[$0]!)+" "+(resources[$0] ?? $0)}
        let outputs=recipe.outputs.map{String($0.count)+" "+(resources[$0.key] ?? $0.key)+($0.steps>1 ? " cada "+String($0.steps)+" ciclos":"")}
        return (inputs.isEmpty ? "":inputs.joined(separator:" + ")+" → ")+outputs.joined(separator:" + ")
    }
    func dockLabel(_ key:String)->String {
        guard let product=s.trial.blueprint(key)?.outputs.first,product.key.hasPrefix("pile_"),
              let name=resources[String(product.key.dropFirst(5))] else {return s.trial.recipeTitle(key)}
        return name
    }
    @ViewBuilder var dockRecipes:some View {
        if u.recipeWait>0 {
            Text("Cambio a "+dockLabel(u.recipe)+" · "+String(u.recipeWait)+" min").bold()
            ProgressView(value:1-Double(u.recipeWait)/max(1,u.plan.delay*60))
        } else if !u.pendingRecipe.isEmpty {
            Text(dockLabel(u.recipe)+" → "+dockLabel(u.pendingRecipe)+" · "+number(u.plan.delay)+" h")
                .trialTarget("Aviso de cambio")
            HStack {
                Button("Cancelar"){order(.decideRecipe(false))}.trialTarget("Cancelar receta")
                Button("Confirmar cambio"){order(.decideRecipe(true))}.trialTarget("Confirmar receta")
            }
        } else {
            HStack {
                ForEach(u.recipes,id:\.self) {key in
                    Button(dockLabel(key)){order(.chooseRecipe(key))}
                        .disabled(u.recipe==key).trialTarget("Receta "+key)
                }
            }
            if let rule=s.trial.blueprint(u.recipe),let output=rule.outputs.first {
                Text("Pila de "+dockLabel(u.recipe).lowercased()+" · "+String(output.count)+" por "+number(rule.hours)+" h al 100 %")
                    .font(.caption).foregroundStyle(ice)
            }
        }
    }
    @ViewBuilder var recipes:some View {
        Picker("Receta",selection:Binding(get:{u.recipe},set:{order(.recipe($0,-1))})) {
            if u.recipe.isEmpty { Text("Elige receta").tag("") }
            ForEach(u.recipes,id:\.self){key in
                Text(s.trial.recipeTitle(key)).tag(key)
            }
        }
        if !u.recipe.isEmpty {
            HStack {
                Text("Cola · "+(u.amount<0 ? "∞":String(u.amount)))
                Button("−"){order(.recipe(u.recipe,max(0,u.amount-1)))}.disabled(u.amount==0)
                Button("+"){order(.recipe(u.recipe,max(0,u.amount)+1))}
                Button("Continua"){order(.recipe(u.recipe,-1))}.disabled(u.amount<0)
                Spacer()
                Text("\(Int(100*u.cycle)) %").monospacedDigit()
            }
            ProgressView(value:min(1,max(0,u.cycle)))
            if let rule=s.trial.blueprint(u.recipe) {
                let minutes=rule.rate.map{$0>0 ? 60/$0:0} ?? (rule.hours*60)
                Text(flow(rule)+" · "+number(minutes)+" min por ciclo al 100 %").foregroundStyle(ice).font(.caption)
            }
        }
    }
}

extension TrialUnitControls {
    @ViewBuilder private var custody:some View {
        let city=s.trial
        let colony=u.identity==TestCity.Custody.colony
        if colony && tab=="CONVICTS" {
            Text("Presos alojados · \(u.residents) / \(TestCity.Custody.places)").bold()
            Text(u.guarded ? "Bajo vigilancia":"Falta un puesto de seguridad activo a menos de 43 m")
        }
        if (colony && tab=="CONVICTS") || (u.identity==TestCity.Custody.tower && tab=="PANOPTICON_DETAILS") {
            Text("Presos en la ciudad · \(city.convicts)    Libres · \(city.freeConvicts)")
            if let rule=TestCity.Custody.toggles[u.identity],city.known.contains(rule.law),
               NativeRoute.all[colony ? "PENAL_COLONY":"PANOPTICON"]?.handles("ABILITY","OnAbilityButtonClicked")==true {
                Button((u.custodyOn ? "Desactivar · ":"Activar · ")+rule.title) {order(.custody(!u.custodyOn))}
                    .trialTarget(rule.title).disabled(!city.canUseCustody(u))
                if colony {
                    Text("Centros con restricción · \(city.units.values.filter{$0.medicalRestriction}.count)")
                } else {
                    Text("Puestos con seguridad −3 · \(city.units.values.filter{$0.safetyChange == -3}.count)")
                    Text("Se actualiza al avanzar un minuto.").foregroundStyle(dim)
                }
            }
        } else if TestCity.Custody.accepts(u) && tab=="WORKER_DETAILS" {
            Text("Dotación manual de prueba · \(city.freeConvicts) disponibles")
            staffing("Presos",u.crew,TestCity.Action.convictCrew)
            if !u.guarded {Text("Fuera de la vigilancia del puesto").foregroundStyle(amber)}
            if u.safetyChange != 0 {Text("Panopticón · seguridad −3").foregroundStyle(amber)}
        } else if u.medicalRestriction {
            Text("Atención sanitaria racionada · modificador activo").foregroundStyle(amber)
        }
    }
}

// El banco mide el centro real del control tras el diseño de SwiftUI, sin sustituir sus acciones.
extension View {
    @ViewBuilder func trialTarget(_ key:String)->some View {
        #if TRIAL_CHECKS
        background(GeometryReader { proxy in
            Color.clear.preference(key:TrialFrames.self,value:[key:proxy.frame(in:.global)])
        }.allowsHitTesting(false))
        #else
        self
        #endif
    }
}
