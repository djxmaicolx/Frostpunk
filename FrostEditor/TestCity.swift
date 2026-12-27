import Foundation

// Sesión efímera. Sólo advance hace transcurrir tiempo. Las consultas y la selección son puras.
struct TestCity {
    typealias Rules=TestCityRules
    enum Action {
        case workers(Int), engineers(Int), automata(Int), power(Bool), street(Bool), hold(Bool)
        case cancel, dismantle, recipe(String,Int), shift(String), storage(String), range(Int)
        case logic(String), event(String), reset, boiler(Bool), emergency
        case shipment([String:Int])
        case expedition(ExpeditionOrder),community(Community.Order)
        case diplomacy(Diplomacy.Order)
        case custody(Bool),convictCrew(Int)
        case chooseRecipe(String),decideRecipe(Bool)
    }
    struct Unit {
        let id,key,identity,typeID:String
        let plan:Rules.Plan
        let costs:[String:Int]
        let position:[Double]
        let needsStreet:Bool
        let duration:Double
        var street:Bool
        var logic:String
        var lines=[String]()
        var workers=0, engineers=0, automata=0
        var staff:Int {workers+engineers+automata+crew}
        var crew=0,guarded=false,custodyOn=false,medicalRestriction=false
        var safetyChange=0
        fileprivate(set) var finishedTemplate:String?
        var currentTemplate:String {finishedTemplate ?? key}
        var limit:Int {finishedTemplate==nil ? plan.workforce:0}
        var recipes:[String] {plan.recipes}
        var storage:[String:Int] {plan.storage}
        var shifts:[String] {
            if heater>0 {return ["Turno 00:00–00:00","Turno 08:00–18:00"]}
            return (medical ? ["Turno 00:00–00:00"]:[]) + plan.shifts
        }
        var power=true, paused=false, dismantling=false, building=true
        var fixedPower:Bool {
            OriginalRecord.index[identity]?.edges.contains{$0[0]=="PlaceActivity" && $0[1]=="Can be turned off" && $0[2]=="False"}==true
        }
        var hasBoiler:Bool { !(abilities?.boilers.isEmpty ?? true)}
        var hasEmergency:Bool { !(abilities?.emergency.isEmpty ?? true)}
        fileprivate(set) var boiler=false,boilerHeat=0,boilerCoal=0,emergencyUntil=0,emergencyReady=0
        fileprivate var abilities:TestCityAbilities?
        fileprivate var workArea:TestCityAbilities.WorkArea?
        var workRadius:Double {workArea?.radius ?? 0}
        var workDisplayRadius:Double {workArea?.displayRadius ?? 0}
        fileprivate(set) var workRecipients=0,workBoost=1.0,workSource="",workOverlap=false
        fileprivate var boilerCredit=0
        var station:Telegraph?
        var expeditions=[Expedition]()
        var telegraph:Bool {plan.components.contains("ShipmentRequest")}
        var support:Int {station?.support ?? 0}
        var supportLimit:Int {station?.limit ?? 0}
        var supportWait:Int {station?.wait ?? 0}
        var shipmentClosed:Bool {station?.closed ?? true}
        var shipmentOptions:[ShipmentOption] {station?.options ?? []}
        var shipments:[String:Int] {station?.pending ?? [:]}
        var shipmentCount:Int {station?.orders ?? 0}
        var progress=0.0, cycle=0.0, efficiency=0.0
        var residents=0, patients=0, warmth=0, range=0
        var heater:Int {plan.heaters?.dropFirst(range).first?.coal ?? Int(plan.heater)}
        var brazier:Bool {heater>0 && !plan.components.contains("Steam")}
        var radius:Double {plan.heaters?.dropFirst(range).first?.radius ?? plan.radius}
        var workMinutes:Double {
            if dismantling,let time=plan.remove,time>=0 {return time*60}
            return duration
        }
        var shift="", reservoir="", recipe="", amount=0
        fileprivate(set) var pendingRecipe=""
        var recipeWait:Int {delay}
        var confirmsRecipe:Bool {
            OriginalRecord.index[identity]?.edges.contains(["Production","Confirm blueprint change","True"])==true
        }
        var produced=[String:Int]()
        fileprivate var work=0.0, credit=0.0, delay=0, cycles=0
        fileprivate var prepaid=[String:Int]()
        fileprivate var upkeepCredit=[String:Double]()
        fileprivate var start=480, end=1080
        var shiftHours:(Int,Int) {(start,end)}
        fileprivate var target="",radiusOfWork=0.0
        fileprivate(set) var builders=0, specialists=0
        fileprivate var working:Bool {finishedTemplate==nil && !building && !dismantling && power && (!needsStreet || street)}
        fileprivate var medical:Bool {plan.components.contains("MedicalTreatment")}
        fileprivate var lab:Bool {plan.components.contains("TechnologyResearch")}
        var specialized:Bool {plan.requiresEngineers(identity)}
        var acceptsAutomata:Bool {limit>0 && identity != Custody.post && !medical && !lab && plan.hunt==0}
        fileprivate var phase:Bool {(plan.phase ?? 0)>0}
        fileprivate func scheduled(_ minute:Int)->Bool {
            let time=minute%1440
            return minute<emergencyUntil || automata>0 || start==end || (start<end ? time>=start && time<end : time>=start || time<end)
        }
        fileprivate func heating(_ minute:Int)->Bool {
            boiler && boilerHeat>0 && working && (limit==0 || (staff>0 && scheduled(minute)))
        }
        fileprivate mutating func setShift(_ value:String) {
            guard shifts.contains(value) else {return}
            let numbers=value.split(whereSeparator:{!$0.isNumber}).compactMap{Int($0)}
            guard numbers.count==4 else {return}
            shift=value
            start=numbers[0]*60+numbers[1]
            end=numbers[2]*60+numbers[3]
        }
    }

    private(set) var active=false
    var paused=true, speed=1
    private(set) var units=[String:Unit]()
    private(set) var stock=[String:Int](), capacity=[String:Int](), piles=[String:Int]()
    private(set) var heaps=[String:Heap](), inTransit=[String:Int]()
    private(set) var notice="", events=[String]()
    private(set) var workers=0,engineers=0,automata=0,people=0,beds=0,ill=0,hungry=0
    private(set) var temperature=0, generator=0, minutes=0, difficulty=1
    private(set) var weatherID=""
    private(set) var techs=[String:String](), laws=[String:String](), known=Set<String>()
    private(set) var research="", discovery=0.0
    private var signals=Set<String>()
    private var policyOwners=[String:String]()
    var unlocks:[String:String] {
        Dictionary(uniqueKeysWithValues:signals.subtracting(known).map{key in
            (key,signalTitle(key))
        })
    }
    func signalTitle(_ key:String)->String {
        let label=OriginalRecord.index[key]?.name ?? key
        if let owner=policyOwners[key],let topic=OriginalRecord.index[owner] {
            return topic.name+" · "+label
        }
        return label
    }
    var cooldown:Int {max(0,lawTime-minutes)}
    private(set) var scenario="", mode=""
    var clock:String {String(format:"Día %d · %02d:%02d",minutes/1440+1,minutes/60%24,minutes%60)}
    var heatAvailable:Bool {generator>0 && funded}
    private var rules:Rules?, profile:Rules.Profile?
    var evacuationRules:EvacuationRules? {rules?.evacuation}
    var childCount:Int {roster["Children",default:0]}
    var cellSize:Double {rules?.gridSize ?? 0}
    var community=Community()
    var diplomacy=Diplomacy()
    private(set) var shipments=[Shipment]()
    private(set) var transportCount=0
    private(set) var shipmentEvents=[String:Int]()
    private var nextShipment=1
    var convicts:Int {roster["[Builders] Convicts",default:0]}
    var shipmentRoute:ShipmentRoute? {mode=="BUILDERS" ? rules?.shipment:nil}
    private var roster=[String:Int](), order=[String]()
    private(set) var reserved=[String:Int]()
    private var weatherIndex=0, lawTime=0, fuel=0, funded=false
    private var construction=TestCityGenerator()
    var completedSteps:Set<String> {construction.completed}
    var generatorCompleted:Bool {construction.done}
    var generatorHint:String {
        if generatorCompleted {return "Generador terminado"}
        guard let task=construction.current else {return ""}
        guard let signal=task.initial.first,known.contains(signal) else {return "Generador · falta la señal inicial"}
        let label="Generador · etapa "+String(construction.chapter+1)+" · "
        if let key=task.building,!construction.workplace {return label+"activa "+signalTitle(key)}
        if let key=task.resource,!construction.resource {return label+"reúne "+String(task.amount)+" "+item(key)}
        let missing=task.steps.subtracting(completedSteps).sorted().map(signalTitle)
        return label+missing.joined(separator:" · ")
    }
    private var exposure=0.0, treatment=0.0
    private var machines=[String:TestCityMachine]()
    private var timeline=0
    private var terrainMap:Terrain?
    private var gatheringRanges=[String:Double]()
    private var manualRates=[String:Double]()
    private var arrivals=[Int:[String:Int]]()
    private var heapIDs=[String]()
    private var manualIDs=[String]()

    func blueprint(_ key:String)->Rules.Recipe? {profile?.recipes[key]}

    mutating func start(scenario:String,difficulty:Int=1,population:[String:Int]=[:],supplies:[String:Int]=[:],
                        hour:Int=8,minute:Int=0,researched:[String]=[],mode:String="Endurance",changes:[String:Delta]=[:]) {
        self=Self()
        do {
            var data=try Rules.load()
            let key=scenario=="custom" ? mode:scenario
            guard let levels=data.profiles[key],levels.indices.contains(difficulty) else {
                throw Problem("Escenario o dificultad sin perfil de ciudad.")
            }
            var p=levels[difficulty]
            try data.apply(changes,to:&p)
            self.difficulty=difficulty
            rules=data
            profile=p
            self.scenario=p.scenario
            self.mode=p.mode
            construction.chapters=TestCityGenerator.paths[p.mode] ?? []
            minutes=max(0,min(hour,23))*60+max(0,min(minute,59))
            roster=population.isEmpty ? p.population : population
            people=roster.filter{$0.key != "Automaton"}.values.reduce(0,+)
            known=Set(p.known).union(researched)
            techs=p.tech.mapValues(\.title)
            laws=data.laws.mapValues(\.title).merging(Rules.lawTitles.filter{data.laws[$0.key] != nil}){_,local in local}
            // Solo admitimos señales declaradas. La selección de un estado de Policy es exclusiva
            // por asunto. Se inicializa una vez según la tabla sin activar una estrategia automática.
            func collect(_ nodes:[Rules.Requirement]) {
                for node in nodes {
                    if node.test=="unlock",let key=node.key {signals.insert(key)}
                    if node.test=="policy",let key=node.key,policyOwners[key]==nil,
                       let policy=OriginalRecord.index[key],
                       let topic=policy.edges.first(where:{$0[0]=="Declarado en society" && $0[1]=="Policies"})?[2],
                       let issue=OriginalRecord.index[topic] {
                        for row in issue.edges where row[0]=="Policies" {
                            let id=row[2]
                            policyOwners[id]=topic
                            signals.insert(id)
                            if OriginalRecord.index[id]?.edges.contains(["Datos","default","True"])==true {known.insert(id)}
                        }
                    }
                    if let children=node.children {collect(children)}
                }
            }
            for (id,plan) in data.plans where !p.locks.contains(String(id.prefix(32))) {collect(plan.gates)}
            for key in ExpeditionHost.policies.union(data.evacuation.policies.values).union(Diplomacy.policies(mode:p.mode)) {
                collect([Rules.Requirement(test:"policy",key:key,children:nil,comparison:nil,count:nil,
                                          active:nil,constructed:nil)])
            }
            for ability in TestCityAbilities.index.values {
                for shift in ability.emergency where policyOwners[shift.policy]==nil {
                    collect([Rules.Requirement(test:"policy",key:shift.policy,children:nil,comparison:nil,count:nil,
                                               active:nil,constructed:nil)])
                }
            }
            for recipe in p.recipes.values {collect(recipe.needs)}
            for law in data.laws.values {collect(law.needs)}
            stock=p.capacity.mapValues{_ in 0}
            for (resource,value) in supplies.isEmpty ? p.stock:supplies {
                stock[resource.lowercased().replacingOccurrences(of:" ",with:"_")]=max(0,value)
            }
            capacity=p.capacity
            readGathering(p)
            temperature=p.weather[0][1]
            updateWeather()
            active=true
            refresh()
            report("Ciudad en pausa · órdenes manuales")
        } catch {notice="No se pudo iniciar Mapa. Revisa la caché. "+error.localizedDescription}
    }

    private mutating func report(_ text:String) {
        notice=text
        events.append(clock+" · "+text)
        if events.count>32 {events.removeFirst(events.count-32)}
    }

    // Los precios originales son enteros por recurso. El tiempo es una magnitud independiente.
    private func missing(_ price:[String:Int])->String? {
        for k in price.keys.sorted() where stock[k,default:0]<price[k,default:0] {
            return "Falta "+item(k)+" · "+String(stock[k,default:0])+" / "+String(price[k,default:0])
        }
        return nil
    }
    private func item(_ key:String)->String { resources[key] ?? key }
    private mutating func commit(_ values:[String:Int],factor:Int) {
        for (k,v) in values {stock[k,default:0]+=v*factor}
    }
    func condition(_ node:Rules.Requirement)->String? {
        let key=node.key ?? ""
        let children=node.children ?? []
        switch node.test {
        case "0": return unmet(children)
        case "1":
            let failures=children.compactMap(condition)
            return failures.count==children.count ? failures.joined(separator:" o "):nil
        case "2": return unmet(children)==nil ? "Condición excluyente":nil
        case "technology": return known.contains(key) ? nil:"Requiere investigación · "+(techs[key] ?? key)
        case "law": return known.contains(key) ? nil:"Requiere ley · "+(laws[key] ?? key)
        case "scenario": return key==scenario ? nil:"Requiere otro escenario"
        case "Building","BuildingOfCategory":
            let count=units.values.filter { u in
                if node.constructed==true && u.building {return false}
                if node.active==true && !u.working {return false}
                return node.test=="Building" ? u.currentTemplate==key:(u.finishedTemplate==nil && u.plan.categories?.contains(key)==true)
            }.count
            guard let limit=node.count,let op=node.comparison,op==0 || op==1 else {
                return "Comparación de edificios pendiente"
            }
            // Proyección de los cupos y prerrequisitos de BuildingsConfig.
            if op==1 {return count<limit ? nil:"Límite de edificios · "+String(limit)}
            return count>=limit ? nil:"Faltan edificios · "+String(count)+" / "+String(limit)
        case "unlock","policy": return known.contains(key) ? nil:"Desbloqueo pendiente · "+signalTitle(key)
        case "group":
            return known.contains{rules?.laws[$0]?.exclusion==key} ? "Ley excluyente · "+key:nil
        default:return "Condición pendiente · "+key
        }
    }
    private func unmet(_ nodes:[Rules.Requirement])->String? {
        for node in nodes {if let result=condition(node) {return result}}
        return nil
    }

    mutating func place(id:String,key:String,variant:String,costs:[String:Double],street:Bool,existing:Bool=false,
                        logic:String?=nil,requirements:[String]?=nil,access:String?=nil,position:[Double]=[],
                        area:Bool=false,typeID:String?=nil) throws {
        guard active,let profile,let rules else {throw Problem("Inicia una ciudad de prueba.")}
        guard units[id]==nil,!id.isEmpty else {throw Problem("La unidad ya está en la ciudad.")}
        let identity=variant.isEmpty ? key:key+"@"+variant
        guard let plan=rules.plans[identity] else {throw Problem("Falta la regla de esta variante.")}
        if let logic,!logic.isEmpty,let typeID {try validateProgram(logic,for:typeID)}
        let road=access.map{$0 != "Sin calle" && $0.contains("calle")} ?? plan.street
        let hours=profile.phases?[key] ?? plan.phase.flatMap{$0>0 ? $0:nil} ?? costs["hours"] ?? 0
        var price=[String:Int]()
        for (k,v) in costs where k != "hours" {
            guard profile.capacity[k] != nil, v.isFinite, (0...Double(Int32.max)).contains(v), v==v.rounded()
                else {throw Problem("Coste no válido · "+item(k))}
            if v>0 {price[k]=Int(v)}
        }
        if !existing {
            guard (0.0...Double(Int32.max)).contains(hours),hours>0 else {throw Problem("Duración sin contrato para esta obra.")}
            guard !profile.locks.contains(key) else {throw Problem("Bloqueado por el escenario.")}
            if let reason=unmet(plan.gates) {throw Problem(reason)}
            for tech in requirements ?? [] where !known.contains(tech) {
                throw Problem("Investigación adicional · "+(techs[tech] ?? tech))
            }
            if plan.area && !area {throw Problem("Requiere un emplazamiento específico compatible.")}
            if (plan.phase ?? 0)>0 {
                guard let step=TestCityGenerator.pieces[key] else {throw Problem("Falta la regla de finalización del generador.")}
                guard units.values.filter({$0.key==key}).count<step.count else {throw Problem("Límite de piezas del paso del generador.")}
            }
            updateGenerator()
            if let reason=missing(price) {throw Problem(reason)}
            commit(price,factor:-1)
            for (k,v) in price {reserved[k,default:0]+=v}
        }
        // El producto float32 de dificultad y horas puede caer una fracción de ulp después
        // de un minuto entero. Evitar el salto al siguiente minuto para esas fases.
        let duration=hours*60
        let near=abs(duration-duration.rounded())<=Double(Float(duration).ulp)*2
        let nominal=(plan.phase ?? 0)>0 && near ? duration.rounded():duration
        var u=Unit(id:id,key:key,identity:identity,typeID:typeID ?? key,plan:plan,costs:price,position:position,
                   needsStreet:road,duration:nominal,street:street,logic:logic ?? "")
        u.building = !existing
        u.abilities=TestCityAbilities.index[identity]
        u.workArea=TestCityAbilities.workAreas[identity]
        if u.telegraph && mode=="BUILDERS" {
            u.station=Telegraph(key:identity,difficulty:difficulty)
            if let cutoff=u.station?.cutoff,minutes>=cutoff {u.station?.closed=true}
        }
        u.radiusOfWork=gatheringRanges[identity] ?? gatheringRanges[key] ?? 0
        u.progress=existing ? 1:0
        if plan.hunt>0 {u.start=1080;u.end=360}
        if let first=u.shifts.first {u.setShift(first)}
        if !existing && !(plan.activation ?? [:]).isEmpty {u.power=false}
        if let recipe=u.recipes.first(where:{r in
            guard let data=profile.recipes[r] else {return false}
            return unmet(data.needs)==nil
        }) {
            u.recipe=recipe
            u.amount=plan.template=="PrefabFactory" ? 0:-1
        }
        units[id]=u
        order.append(id)
        refresh()
        if existing {runLogic()}
        report(existing ? "Unidad inicial · "+plan.template:"Recursos reservados · "+plan.template)
    }

    mutating func supply(_ key:String,_ delta:Int) {
        guard active,let cap=capacity[key],(-1000000...1000000).contains(delta) else {return}
        let target=stock[key,default:0]+delta
        guard target>=0,delta<=0 || target+reserved[key,default:0]+inTransit[key,default:0]<=cap else {
            report("Fuera de las reservas o la capacidad disponible · "+item(key));return
        }
        stock[key]=target
        report("Ajuste manual · "+item(key)+" "+String(delta))
        updateGenerator()
    }
    mutating func deposit(_ key:String,_ count:Int) {
        guard active, capacity[key] != nil, count>0, count<=1000000 else {return}
        addHeap(id:"manual-"+key,key:key,source:"manual",position:[],count:count)
    }
    mutating func heat(_ level:Int) {
        guard active else {return}
        if level==0 {generator=0;funded=false;refresh();report("Generador apagado");return}
        guard mode != "BUILDERS",mode != "RECONQUEST",mode != "Builders" || generatorCompleted,let heat=rules?.steam[String(level)]
            else {report("Generador no disponible en este perfil.");return}
        if let reason=unmet(heat.needs) {report(reason);return}
        generator=level
        funded=stock["coal",default:0]>0
        refresh()
        report(funded ? "Potencia · "+String(level):"Falta carbón")
    }
    mutating func investigate(_ key:String) {
        guard let tech=profile?.tech[key],tech.hours>0,!known.contains(key) else {report("Investigación no disponible.");return}
        guard research.isEmpty else {report("Hay una investigación en curso.");return}
        if let reason=unmet(tech.needs) ?? missing(tech.cost) {report(reason);return}
        commit(tech.cost,factor:-1)
        research=key
        discovery=0
        report("Investigación · "+tech.title+" · requiere taller activo")
    }
    mutating func sign(_ key:String) {
        guard let law=rules?.laws[key], !known.contains(key) else {report("Ley no disponible.");return}
        guard minutes>=lawTime else {report("Nueva ley en "+String(lawTime-minutes)+" min");return}
        if let reason=unmet(law.needs) {report(reason);return}
        known.insert(key)
        lawTime=minutes+Int(ceil(law.hours*60))
        report("Ley aprobada · "+(laws[key] ?? law.title))
    }
    mutating func trigger(_ key:String) {
        guard active,signals.contains(key),!known.contains(key) else {
            report("Señal desconocida o ya recibida.");return
        }
        if let owner=policyOwners[key] {
            for (id,group) in policyOwners where group==owner {known.remove(id)}
        }
        known.insert(key)
        report("Señal de prueba · "+signalTitle(key))
        updateGenerator()
    }

    mutating func command(_ id:String,_ action:Action) {
        guard var u=units[id],let rules else {report("La unidad ya no está en la ciudad.");return}
        notice=""
        if u.finishedTemplate != nil {
            switch action {
            case .logic,.event,.reset,.street:break
            default:report("La pieza terminada ya no es un puesto de construcción.");return
            }
        }
        let open = !u.building && !u.dismantling
        let assignable = open || (u.phase && !u.dismantling)
        switch action {
        case .workers(let n):
            guard assignable,!u.specialized,u.automata==0,n>=0,n<=min(u.limit-u.engineers-u.crew,workers+u.workers)
                else {report(u.specialized ? "Requiere ingenieros":"Sin plazas o trabajadores disponibles");return}
            u.workers=n
        case .engineers(let n):
            guard assignable,u.automata==0,n>=0,n<=min(u.limit-u.workers-u.crew,engineers+u.engineers)
                else {report("Sin plazas o ingenieros disponibles");return}
            u.engineers=n
        case .automata(let n):
            guard assignable,(0...1).contains(n),u.acceptsAutomata,u.workers+u.engineers+u.crew==0,n<=automata+u.automata
                  else {report("Autómata no disponible o puesto incompatible.");return}
            u.automata=n
        case .street(let v): u.street=v
        case .custody(let on):
            guard let ability=Custody.toggles[u.identity],canUseCustody(u) else {
                report("Comprueba la ley, la calle y la cobertura del puesto.");return
            }
            u.custodyOn=on
            report(ability.title+(on ? " · activado":" · desactivado"))
        case .convictCrew(let n):
            guard open,mode=="BUILDERS",Custody.accepts(u),u.automata==0,n>=0,
                  n<=min(u.limit-u.workers-u.engineers,freeConvicts+u.crew),
                  n<=u.crew || (u.working && u.guarded) else {
                report("Comprueba las plazas, la cobertura y los presos disponibles.");return
            }
            u.crew=n
        case .diplomacy(let action):
            do {
                let event=try diplomacy.apply(action,to:u,mode:mode,known:known,minute:minutes)
                report(event)
            } catch {report(error.localizedDescription);return}
        case .expedition(let order):
            do {
                let change=try expeditionChange(u,order)
                u.expeditions=change.teams
                commit(change.cost,factor:change.factor)
                report(change.message)
            } catch {report(error.localizedDescription);return}
        case .community(let request):
            do {
                let message=try community.apply(request,to:u,minutes:minutes,known:known,workers:workers,
                    roster:&roster,people:&people,stock:&stock,gridSize:rules.gridSize,units:units)
                ill=min(ill,people)
                hungry=min(hungry,people)
                report(message)
            } catch {report(error.localizedDescription);return}
        case .shipment(let basket):
            do {
                let price=try shipmentPrice(id,basket)
                let route=rules.shipment
                guard var station=u.station,route.station==u.identity,let travel=route.duration else {
                    throw Problem("Falta la ruta regional de este pedido.")
                }
                let items=basket.filter{$0.value>0}
                var passengers=[String:Int](),cargo=[String:Int]()
                for option in station.options {
                    guard let n=items[option.key] else {continue}
                    if let key=option.passenger {passengers[key,default:0]+=n}
                    else if let key=option.resource,capacity[key] != nil {cargo[key,default:0]+=n}
                    else {throw Problem("Falta el destino de "+option.title)}
                }
                let duration=Int(ceil(travel))
                shipments.append(Shipment(id:nextShipment,office:id,departure:minutes,arrival:minutes+duration,
                                          passengers:passengers,cargo:cargo))
                shipmentEvents[route.sent,default:0]+=1
                station.support-=price
                station.orders+=1
                station.pending=items
                station.transport=nextShipment
                u.station=station
                report("Envío \(nextShipment) · −\(price) de apoyo · viaje de \(duration) min")
                nextShipment+=1
            } catch {report(error.localizedDescription);return}
        case .boiler(let v):
            guard open,u.hasBoiler else {report("Calefactor no disponible.");return}
            guard !v || u.boilerHeat>0 else {report("Requiere investigación de calefactores.");return}
            u.boiler=v
            report(v ? "Calefactor encendido":"Calefactor apagado")
        case .emergency:
            guard open,u.working,u.hasEmergency else {report("Turno de emergencia no disponible.");return}
            guard u.workers+u.engineers>0 else {report("Asigna personal antes de activar la emergencia.");return}
            guard u.emergencyReady<=minutes else {report("Nueva emergencia en "+String(u.emergencyReady-minutes)+" min");return}
            guard let enabled=u.abilities?.emergency.first(where:{known.contains($0.policy) && known.isDisjoint(with:$0.excluded)}) else {
                report("Política incompatible con el turno de emergencia.");return
            }
            guard known.contains(enabled.law) else {report("Requiere ley · "+(laws[enabled.law] ?? enabled.law));return}
            if enabled.rations>0 {
                let price=["food_rations":enabled.rations]
                if let reason=missing(price) {report(reason);return}
                commit(price,factor:-1)
            }
            u.emergencyUntil=minutes+enabled.minutes
            u.emergencyReady=minutes+enabled.cooldown
            report("Turno de emergencia · "+String(enabled.minutes/60)+" h")
        case .power(let v):
            guard open else {report("Obra en curso.");return}
            guard !u.fixedPower else {report("Esta plantilla impide el apagado manual.");return}
            if v && !u.power,let price=u.plan.activation {
                if let reason=missing(price) {report(reason);return}
                commit(price,factor:-1)
            }
            u.power=v
        case .hold(let v):
            guard !open else {report("No hay una obra activa.");return}
            u.paused=v
        case .cancel:
            if u.building {
                release(u)
                commit(refund(u.costs,rules.cancel),factor:1)
                remove(id)
                refresh()
                report("Obra cancelada · reserva devuelta")
                return
            }
            guard u.dismantling else {report("No hay una obra activa.");return}
            u.dismantling=false
            u.paused=false
            u.work=0
            u.progress=1
        case .dismantle:
            guard u.expeditions.isEmpty else {report("Libera primero los equipos.");return}
            guard open,u.plan.dismantle else {report("Desmontaje no disponible.");return}
            guard u.plan.last || units.values.contains(where:{$0.key==u.key && $0.id != id && !$0.building && !$0.dismantling})
                else {report("Debe quedar otra unidad de este tipo.");return}
            u.dismantling=true
            u.work=0
            u.progress=0
            u.workers=0
            u.engineers=0
            u.automata=0
            u.crew=0
            u.custodyOn=false
            u.safetyChange=0
            u.pendingRecipe=""
        case .storage(let key):
            guard open,key.isEmpty || u.storage[key] != nil else {report("Depósito incompatible.");return}
            u.reservoir=key
        case .range(let level):
            guard open,let levels=u.plan.heaters,levels.indices.contains(level) else {report("Alcance no disponible.");return}
            if let reason=unmet(levels[level].needs) {report(reason);return}
            u.range=level
        case .chooseRecipe(let key):
            guard open,u.confirmsRecipe,u.delay==0,u.pendingRecipe.isEmpty,key != u.recipe,
                  u.recipes.contains(key),let data=profile?.recipes[key] else {report("Cambio de receta no disponible.");return}
            if let reason=unmet(data.needs) {report(reason);return}
            if u.recipe.isEmpty {command(id,.recipe(key,-1));return}
            u.pendingRecipe=key
        case .decideRecipe(let accept):
            guard open,u.confirmsRecipe,!u.pendingRecipe.isEmpty else {report("Sin cambio pendiente.");return}
            if accept {command(id,.recipe(u.pendingRecipe,-1));return}
            u.pendingRecipe=""
        case .recipe(let key,let count):
            guard open,(-1...Int(Int32.max)).contains(count),u.recipes.contains(key),
                  let data=profile?.recipes[key] else {report("Receta o cantidad no válida.");return}
            guard u.delay==0, u.pendingRecipe.isEmpty || u.pendingRecipe==key,
                  !u.confirmsRecipe || u.recipe.isEmpty || u.recipe==key || u.pendingRecipe==key
                else {report("Hay que resolver primero el cambio de receta.");return}
            if let reason=unmet(data.needs) {report(reason);return}
            u.pendingRecipe=""
            if u.recipe != key {
                u.delay=u.recipe.isEmpty ? 0:Int((u.plan.delay*60).rounded())
                commit(u.prepaid,factor:1)
                u.prepaid=[:]
                u.recipe=key
                u.credit=0
                u.cycle=0
                u.cycles=0
            }
            u.amount=count==Int(Int32.max) ? -1:count
        case .shift(let value):
            guard u.shifts.contains(value) else {report("Turno no disponible.");return}
            u.setShift(value)
        case .logic(let program):
            guard program != u.logic else {return}
            if !program.isEmpty {
                do {try validateProgram(program,for:u.typeID)}
                catch {report(error.localizedDescription);return}
            }
            detach(id)
            u.logic=program
            u.lines=[]
        case .event(let event):
            guard open,!u.logic.isEmpty else {report("Sin lógica activa.");return}
            runLogic(target:id,event:event)
            return
        case .reset:
            detach(id)
            u.lines=[]
        }
        units[id]=u
        refresh()
        switch action {case .logic,.reset:runLogic();default:break}
    }

    private mutating func release(_ u:Unit) {
        for (k,v) in u.costs {reserved[k,default:0]-=v}
    }
    // Buildings · 0x10028d0a8. El factor local tiene precedencia incluso cuando es cero.
    private func refund(_ values:[String:Int],_ factor:Double)->[String:Int] {
        values.mapValues{Int((Float($0)*Float(factor)).rounded(.up))}
    }
    private mutating func remove(_ id:String) {
        detach(id)
        community.remove(id)
        units[id]=nil
        order.removeAll{$0==id}
    }

    private mutating func updateWeather() {
        guard let profile else {return}
        while weatherIndex<profile.weather.count && profile.weather[weatherIndex][0]<=minutes {
            let change=profile.weather[weatherIndex][1]
            if let ids=profile.weatherIDs,ids.indices.contains(weatherIndex) {weatherID=ids[weatherIndex]}
            if change != temperature {report("Temperatura · "+String(change)+" °C")}
            temperature=change
            weatherIndex+=1
        }
    }

    private mutating func completePiece(_ u:inout Unit) {
        guard let rule=TestCityGenerator.pieces[u.key] else {return}
        let n=units.values.filter{$0.key==u.key && $0.finishedTemplate != nil}.count+1
        let last=n==rule.count
        u.finishedTemplate=last && !rule.last.allSatisfy({$0=="0"}) ? rule.last:rule.finished
        u.workers=0
        u.engineers=0
        u.automata=0
        u.abilities=nil
        u.boiler=false
        u.boilerHeat=0
        u.boilerCoal=0
        if last && ((mode=="BUILDERS" && rule.mode=="Builders") || (mode=="Builders" && rule.mode=="Endless")) {
            construction.completed.insert(rule.step)
        }
        report(signalTitle(rule.step)+" · "+String(n)+" / "+String(rule.count)+" · "+signalTitle(u.currentTemplate))
    }

    // Los objetivos de actividad admiten edificios existentes y en reposo. keep=False y
    // decrease=False conservan el logro aunque se desconecte la fábrica o se gasten sus perfiles.
    private mutating func updateGenerator() {
        while let task=construction.current,let entry=task.initial.first,known.contains(entry) {
            if let key=task.building,!construction.workplace {
                construction.workplace=units.values.contains{$0.currentTemplate==key && $0.working}
            }
            if let key=task.resource,!construction.resource {
                construction.resource=stock[key,default:0]>=task.amount
            }
            guard task.building==nil || construction.workplace,task.resource==nil || construction.resource,
                  task.steps.isSubset(of:construction.completed) else {return}
            known.formUnion(task.success)
            construction.chapter+=1
            construction.workplace=false
            construction.resource=false
            if let next=construction.current {
                // El enlace de 0,1 s reales se resuelve en este límite de minuto simulado.
                known.formUnion(next.initial)
                report("Nuevo paso del generador · "+signalTitle(next.id))
            } else {report("Construcción del generador terminada")}
        }
    }

    private func warmth(_ u:Unit,_ hubs:[Unit])->Int {
        // engine.c localRisk. Distancia aproximada en XZ y radio de cada central local.
        let center=terrainMap?.center ?? [0,0]
        let central=u.position.count != 2 || hypot(u.position[0]-center[0],u.position[1]-center[1])<=32
        var zone=central && heatAvailable ? generator:0
        if u.position.count==2 {
            for h in hubs where h.position.count==2 && hypot(h.position[0]-u.position[0],h.position[1]-u.position[1])<=h.radius {
                if h.brazier && stock["coal",default:0]>0 {zone=max(zone,1)}
                if !h.brazier && heatAvailable {zone=max(zone,generator)}
            }
        }
        let base=Int(floor(Double(temperature+50)/10))+1
        let local=u.heating(minutes) && stock["coal",default:0]>0 ? u.boilerHeat:0
        return min(5,max(0,base+u.plan.insulation+local+zone))
    }
    private mutating func refresh() {
        guard let profile else {return}
        capacity=profile.capacity
        workers=roster["Workers",default:0]-manualIDs.reduce(0){$0+(heaps[$1]?.workers ?? 0)}
        engineers=roster["Specialists",default:0]
        automata=roster["Automaton",default:0]
        beds=0
        var hubs=[Unit]()
        var emitters=[Unit]()
        var covered=[String:Int]()
        for id in order {
            guard let u=units[id] else {continue}
            workers-=u.workers
            engineers-=u.engineers
            automata-=u.automata
            for team in u.expeditions {
                workers-=team.workers
                engineers-=team.engineers
                automata-=team.automata
            }
            if u.working && u.heater>0 && u.scheduled(minutes) {hubs.append(u)}
            if u.workArea != nil && u.working && u.position.count==2 {emitters.append(u)}
            if u.working,let amount=u.storage[u.reservoir] {capacity[u.reservoir,default:0]+=amount}
        }
        let guards=mode=="BUILDERS" && Custody.coverage && known.contains(Custody.law) ?
            units.values.filter{$0.identity==Custody.post && $0.working && $0.engineers>0 && $0.scheduled(minutes)}:[]
        var homeless=max(0,people-convicts),unhoused=convicts,waiting=ill
        let restricted=mode=="BUILDERS" && units.values.contains{$0.identity==Custody.colony && $0.custodyOn && $0.working}
        for id in order {
            guard var u=units[id] else {continue}
            u.builders=0
            u.specialists=0
            if (u.building || u.dismantling) && (!u.phase || u.dismantling) && !u.paused && temperature > -90 {
                // Hipótesis de city.h. Una cuadrilla de diez adultos completa la obra en el tiempo nominal.
                u.builders=min(workers,10)
                u.specialists=min(engineers,10-u.builders)
                workers-=u.builders
                engineers-=u.specialists
            }
            if let boiler=u.abilities?.boilers.first(where:{!known.isDisjoint(with:$0.technologies) && known.isDisjoint(with:$0.excluded)}) {
                u.boilerHeat=boiler.heat
                u.boilerCoal=max(0,boiler.coal+(known.isDisjoint(with:boiler.efficient) ? 0:boiler.saving))
            }
            u.warmth=warmth(u,hubs)
            u.guarded=guards.contains{Community.inRange($0.position,u.position,43)}
            u.medicalRestriction=restricted && Custody.medical.contains(u.identity) &&
                u.plan.categories?.contains("af557ce6eac3f5ac16457c04a585eb7d")==true
            if u.identity==Custody.colony {
                let places=u.working && u.guarded && temperature > -90 ? Custody.places:0
                u.residents=min(unhoused,places)
                unhoused-=u.residents
                beds+=places
            } else {
                u.residents=u.working ? min(homeless,u.plan.beds):0
                homeless-=u.residents
                if u.working {beds+=u.plan.beds}
            }
            u.efficiency=u.automata>0 ? 0.6:(u.limit>0 ? Double(u.staff)/Double(u.limit):1)
            if u.building || u.dismantling {
                if !u.phase || u.dismantling {u.efficiency=Double(u.builders+u.specialists)/10}
                else if !u.scheduled(minutes) || (u.needsStreet && !u.street) {u.efficiency=0}
                if u.paused || temperature <= -90 {u.efficiency=0}
            } else if !u.working || u.warmth<u.plan.temperature || (u.limit>0 && !u.scheduled(minutes)) {
                u.efficiency=0
            }
            u.workRecipients=0
            u.workBoost=1
            u.workSource=""
            u.workOverlap=false
            if u.efficiency>0,u.staff>0,u.position.count==2 {
                var applied:String?
                for source in emitters {
                    guard let aura=source.workArea,source.id != u.id,u.plan.categories?.contains(aura.category)==true,
                          Community.inRange(source.position,u.position,aura.radius) else {continue}
                    let factor=u.automata>0 ? aura.automaton:aura.citizen
                    guard factor>1 else {continue}
                    // Máximo 1 por modificador. El cruce de las dos ramas sociales en una
                    // ciudad de prueba se limita a una fuente hasta comprobar la combinación.
                    if let applied {
                        if applied != aura.modifier {u.workOverlap=true}
                        continue
                    }
                    applied=aura.modifier
                    u.workBoost=factor
                    u.workSource=aura.label
                    u.efficiency*=factor
                    covered[source.id,default:0]+=1
                }
            }
            u.patients=u.medical && u.efficiency>0 ? min(waiting,u.plan.patients):0
            waiting-=u.patients
            units[id]=u
        }
        for (id,count) in covered {units[id]?.workRecipients=count}
        updateGenerator()
    }

    func recipeTitle(_ key:String)->String {profile?.recipes[key]?.title ?? key}
    private func obstacle(_ u:Unit,_ data:Rules.Recipe)->String? {
        guard data.hours>0,!data.outputs.isEmpty else {return "Producto o cadencia pendiente"}
        if let reason=unmet(data.needs) {return reason}
        if u.prepaid.isEmpty,let reason=missing(data.cost) {return reason}
        for product in data.outputs where (u.cycles+1)%product.steps==0 {
            let k=product.key
            guard let cap=capacity[k] else {continue}
            let debit=u.prepaid.isEmpty ? data.cost[k,default:0]:0
            if stock[k,default:0]+reserved[k,default:0]+inTransit[k,default:0]-debit+product.count>cap {
                return "Almacén lleno · "+item(k)
            }
        }
        return nil
    }
    func status(_ id:String)->String {
        guard let u=units[id] else {return "Sin unidad"}
        if let target=u.finishedTemplate {return "Pieza terminada · "+signalTitle(target)}
        if u.building || u.dismantling {
            if u.paused {return "Obra en pausa"}
            if temperature <= -90 {return "Obra suspendida por tormenta"}
            if u.phase && u.building {
                if u.needsStreet && !u.street {return "Sin calle"}
                if !u.scheduled(minutes) {return "Fuera de turno"}
            }
            if u.efficiency<=0 {return "Sin constructores"}
            return (u.dismantling ? "Desmontaje":"Construcción")+" · "+String(Int(u.progress*100))+" %"
        }
        guard u.power else {return "Apagado"}
        if u.needsStreet && !u.street {return "Sin calle"}
        if u.identity==Custody.colony {
            return u.guarded ? "Presos · \(u.residents) / \(Custody.places)":"Sin cobertura de seguridad"
        }
        if u.warmth<u.plan.temperature {return "Temperatura insuficiente"}
        if u.brazier && stock["coal",default:0]==0 {return "Falta carbón"}
        if u.heater>0 && !u.brazier && !heatAvailable {return "Sin vapor del generador"}
        if u.heater>0 && !u.scheduled(minutes) {return "Fuera de turno"}
        if let price=u.plan.upkeep,!price.isEmpty,let reason=missing(upkeep(u,price)) {return reason}
        if temperature <= -90 && (u.plan.hunt>0 || !u.plan.gather.isEmpty || u.plan.template.contains("Plantation")) {
            return "Suspendido por tormenta"
        }
        if u.limit>0 && u.staff<max(1,u.plan.minimum) && u.automata==0 {return u.specialized ? "Sin ingenieros":"Sin personal"}
        if u.limit>0 && !u.scheduled(minutes) {return "Fuera de turno"}
        if u.lab && research.isEmpty {return "Sin investigación"}
        if !u.storage.isEmpty && u.reservoir.isEmpty {return "Selecciona un recurso"}
        if u.station != nil {
            return u.shipmentClosed ? "Fin de los pedidos":"Apoyo logístico · "+String(u.support)+" / "+String(u.supportLimit)
        }
        if u.workRadius>0 {return "Puestos con mejora de trabajo · "+String(u.workRecipients)}
        if !u.plan.gather.isEmpty && gatherTarget(u)==nil {return "Sin reservas accesibles o almacén lleno"}
        if !u.recipes.isEmpty {
            guard let data=profile?.recipes[u.recipe] else {return "Elige una receta desbloqueada"}
            if u.amount==0 {return "Cola vacía"}
            if u.delay>0 {return "Cambio de receta · "+String(u.delay)+" min"}
            if let reason=obstacle(u,data) {return reason}
        }
        if u.plan.beds>0 {return "Ocupación · "+String(u.residents)+" / "+String(u.plan.beds)}
        if u.medical {return "En tratamiento · "+String(u.patients)}
        if !u.logic.isEmpty || !u.recipes.isEmpty || u.plan.hunt>0 || !u.plan.gather.isEmpty || u.lab || !u.storage.isEmpty || u.heater>0 {
            return "En funcionamiento"
        }
        return "Construido · efecto específico pendiente"
    }

    private mutating func produce(_ u:inout Unit,_ data:Rules.Recipe) {
        if u.delay>0 {u.delay-=1;return}
        guard u.amount != 0,obstacle(u,data)==nil else {return}
        // Recupera la precisión decimal publicada de los float32. 0,1 h completa exactamente a los 6 min.
        let minutesPerCycle:Double
        if let rate=data.rate,rate>0 {minutesPerCycle=60/rate}
        else {minutesPerCycle=(Double(String(Float(data.hours))) ?? data.hours)*60}
        guard minutesPerCycle>0 else {return}
        if data.upfront && u.prepaid.isEmpty {
            commit(data.cost,factor:-1)
            u.prepaid=data.cost
        }
        u.credit+=u.efficiency
        while u.credit+1e-8 >= minutesPerCycle && u.amount != 0 {
            if obstacle(u,data) != nil {u.credit=min(u.credit,minutesPerCycle);break}
            if u.prepaid.isEmpty {commit(data.cost,factor:-1)}
            u.prepaid=[:]
            u.cycles+=1
            u.credit=max(0,u.credit-minutesPerCycle)
            if u.amount>0 {u.amount-=1}
            for p in data.outputs where u.cycles%p.steps==0 {
                if p.key.hasPrefix("pile_") {
                    let k=String(p.key.dropFirst(5))
                    let source=u.plan.template.hasPrefix("Dock") ? "dock":"pile"
                    addHeap(id:u.id+"-"+k,key:k,source:source,position:u.position,count:p.count)
                }
                else if p.key=="Automaton" {roster[p.key,default:0]+=p.count}
                else {stock[p.key,default:0]+=p.count}
                u.produced[p.key,default:0]+=p.count
            }
            if u.amount==0 {u.credit=0}
        }
        u.cycle=min(1,u.credit/minutesPerCycle)
    }

    private func gatherTarget(_ u:Unit)->String? {
        guard !u.plan.gather.isEmpty else {return nil}
        let source=u.plan.template.hasPrefix("Sawmill") ? "forest":u.plan.template.hasPrefix("Reloading") ? "dock":"pile"
        var nearby=u.radiusOfWork
        var target:String?
        for id in heapIDs {
            guard let heap=heaps[id],heap.remaining>0,heap.distance>=0,
                  u.plan.gather[heap.key] != nil,free(heap.key)>0 else {continue}
            if heap.source=="manual" {return id}
            guard heap.source==source,u.position.count==2,heap.position.count==2 else {continue}
            let distance=hypot(u.position[0]-heap.position[0],u.position[1]-heap.position[1])
            if distance<=nearby && (target==nil || distance<nearby) {target=id;nearby=distance}
        }
        return target
    }
    // Los mantenimientos son tasas por hora en float32. Reservar la próxima unidad y cargar
    // los enteros devengados cada minuto conserva las fracciones incluso si se apaga el edificio.
    private func upkeep(_ u:Unit,_ price:[String:Double])->[String:Int] {
        var required=[String:Int]()
        for (resource,rate) in price where rate>0 {
            let credit=u.upkeepCredit[resource,default:0]+rate
            required[resource]=max(1,Int(credit/60))
        }
        return required
    }
    private mutating func operate(_ u:inout Unit) {
        guard let profile,u.working,u.efficiency>0,u.automata>0 || u.staff>=u.plan.minimum else {return}
        if let price=u.plan.upkeep,!price.isEmpty {
            guard missing(upkeep(u,price))==nil else {return}
            for (resource,rate) in price {
                let credit=u.upkeepCredit[resource,default:0]+rate
                let due=Int(credit/60)
                stock[resource,default:0]-=due
                u.upkeepCredit[resource]=credit-Double(due)*60
            }
        }
        if temperature <= -90 && (u.plan.hunt>0 || !u.plan.gather.isEmpty || u.plan.template.contains("Plantation")) {return}
        if let data=profile.recipes[u.recipe] {produce(&u,data)}
        else if u.lab,let tech=profile.tech[research] {
            discovery+=u.efficiency/(tech.hours*60)
            if discovery+1e-8>=1 {
                known.insert(research)
                discovery=1
                research=""
                report("Investigación completada · "+tech.title)
            }
        } else if u.plan.hunt>0 && u.plan.duration>0 {
            u.credit+=1
            u.cycle=u.credit/(u.plan.duration*60)
            if u.cycle>=1 {
                let hunt=profile.activity[u.identity]?["hunt"] ?? u.plan.hunt
                let amount=min(free("raw_food"),Int(hunt*u.efficiency))
                stock["raw_food",default:0]+=amount
                u.produced["raw_food",default:0]+=amount
                u.credit=0
                u.cycle=0
            }
        } else if let source=gatherTarget(u),let key=heaps[source]?.key,let rate=profile.activity[u.identity]?[key] {
            if u.target != key {u.credit=0;u.target=key}
            u.credit+=rate*u.efficiency/60
            while u.credit+1e-8>=1 && send(source) {
                u.credit=max(0,u.credit-1)
                u.produced[key,default:0]+=1
            }
            u.cycle=u.credit
        }
    }

    private mutating func updateHealth() {
        guard let profile else {return}
        var homeless=people
        for id in order {
            guard let u=units[id] else {continue}
            homeless-=u.residents
            exposure+=Double(u.residents)*profile.risk[u.warmth]/1440
            treatment+=Double(u.patients)*u.efficiency/1440
        }
        exposure+=Double(max(0,homeless))*profile.risk[0]/1440
        if treatment>=1 {ill=max(0,ill-Int(treatment));treatment-=floor(treatment)}
        if (minutes+1)%1440==0 {
            let served=min(people,stock["food_rations",default:0])
            stock["food_rations",default:0]-=served
            hungry=people-served
            ill=min(people,ill+max(0,Int(exposure.rounded())))
            exposure=0
            report("Cierre diario · "+String(served)+" raciones · "+String(hungry)+" sin comer · "+String(ill)+" enfermos")
        }
    }

    private mutating func consumeFuel() {
        guard generator>0,let heat=rules?.steam[String(generator)] else {return}
        var cost=heat.coal
        for id in order {
            if let u=units[id],u.working,!u.brazier,u.scheduled(minutes) {cost+=u.heater}
        }
        let need=(fuel+cost)/60
        let available=stock["coal",default:0]
        if available<max(1,need) {
            if funded {report("Calefacción interrumpida · falta carbón")}
            funded=false
            return
        }
        funded=true
        fuel=(fuel+cost)%60
        stock["coal",default:0]-=need
    }

    mutating func advance(_ minutes:Int) {
        guard active,let rules,minutes>0 else {return}
        for _ in 0..<minutes {
            consumeFuel()
            refresh()
            updateHealth()
            gatherDirectly()
            // Se procesa siempre por orden de alta. Los saldos publicados están disponibles al siguiente consumidor.
            let previous=order
            var bulletin=[String]()
            for id in previous {
                guard var u=units[id] else {continue}
                if u.building || u.dismantling {
                    u.work+=u.efficiency
                    u.progress=min(1,u.work/max(1,u.workMinutes))
                    if u.work+1e-8>=u.workMinutes {
                        if u.dismantling {
                            commit(refund(u.costs,u.plan.refund ?? rules.dismantle),factor:1)
                            commit(u.prepaid,factor:1)
                            remove(id)
                            report("Desmontado · "+u.plan.template)
                            continue
                        }
                        release(u)
                        u.progress=1
                        u.building=false
                        if u.phase {completePiece(&u)}
                        else {report("Obra terminada · "+u.plan.template)}
                    }
                } else {
                    if stock["coal",default:0]>0,u.heating(self.minutes) || (u.brazier && u.working && u.scheduled(self.minutes)) {
                        u.boilerCredit+=u.brazier ? u.heater:u.boilerCoal
                        stock["coal",default:0]-=u.boilerCredit/60
                        u.boilerCredit%=60
                    }
                    operate(&u)
                }
                if u.station != nil {
                    let operating=u.working && units[id]?.building==false
                    if let message=u.station?.tick(self.minutes+1,operating:operating) {bulletin.append(message)}
                }
                units[id]=u
            }
            self.minutes+=1
            timeline+=1
            if mode=="BUILDERS",convicts>0 {
                // Los sucesos de 0,05 y 0,1 s se observan al siguiente minuto del banco.
                let active=units.values.contains{$0.identity==Custody.tower && $0.custodyOn && $0.working}
                for id in order where units[id]?.crew != 0 || units[id]?.safetyChange != 0 {
                    guard let u=units[id] else {continue}
                    units[id]?.safetyChange=active && u.crew>0 && u.crew==u.staff && Custody.safety ? -3:0
                }
            }
            for entry in bulletin {report(entry)}
            receive()
            if !shipments.isEmpty {receiveShipments(rules.shipment)}
            updateWeather()
            runLogic()
            updateGenerator()
        }
        refresh()
    }

    // Los tipos se ejecutan con la VM del SDK. Ningún código procede del árbol de datos.
    private func validateProgram(_ program:String,for type:String) throws {
        guard let doc=try JSONSerialization.jsonObject(with:Data(program.utf8)) as? [String:Any],
              doc["template"] as? String==type,(doc["templates"] as? [String] ?? []).isEmpty else {
            throw Problem("La lógica no pertenece exclusivamente a este tipo.")
        }
    }
    private mutating func detach(_ id:String) {
        guard let u=units[id],!u.logic.isEmpty,!u.building else {return}
        runLogic(excluding:id)
    }

    private mutating func runLogic(target:String?=nil,event:String?=nil,excluding:String?=nil) {
        var groups=[String:[String]](), keys=[String]()
        for id in order {
            guard id != excluding,let u=units[id],!u.logic.isEmpty,!u.building else {continue}
            let key=u.typeID+"\n"+u.logic
            if groups[key]==nil {keys.append(key)}
            groups[key,default:[]].append(id)
        }
        for old in machines.keys.sorted() where groups[old]==nil {keys.append(old)}
        guard !keys.isEmpty else {return}
        for key in keys {
            let ids=groups[key] ?? []
            if let target,!ids.contains(target) {continue}
            do {
                if machines[key]==nil,let first=ids.first,let u=units[first] {
                    machines[key]=try TestCityMachine(program:u.logic)
                }
                guard let machine=machines[key] else {continue}
                let held=reserved.merging(inTransit,uniquingKeysWith:+)
                let result=try machine.step(ids:ids,city:scenario,time:timeline,temperature:temperature,
                                            paused:paused,target:target,event:event,stock:stock,capacity:capacity,reserved:held)
                if let error=result.errors.first {report(error)}
                for panel in result.panels {units[panel.id]?.lines=panel.lines}
                if let note=result.messages.last {report(note)}
                if let change=result.change,let field=TestCityMachine.stocks[change.name] {
                    stock[field,default:0]+=change.delta
                }
                stock["coal",default:0]-=result.spend
                if ids.isEmpty {machines[key]=nil}
            } catch {
                if notice != error.localizedDescription {report(error.localizedDescription)}
                if ids.isEmpty {machines[key]=nil}
            }
        }
    }
}

extension TestCity {
    private mutating func readGathering(_ profile:Rules.Profile) {
        let url=EditorRuntime.cache.appendingPathComponent("BuildingLogic.json")
        if let data=try? Data(contentsOf:url),
           let rows=try? JSONDecoder().decode([String:[String:[[String]]]].self,from:data) {
            for (key,variants) in rows {
                for (variant,edges) in variants {
                    if let row=edges.first(where:{$0.count==3 && $0[0]=="ResourceGathering" && $0[1]=="Recolección"}),
                       let value=row[2].split(separator:" ").dropFirst().first.flatMap({Double($0)}) {
                        gatheringRanges[variant.isEmpty ? key:key+"@"+variant]=value
                    }
                }
            }
        }
        let autumn=profile.mode=="BUILDERS"
        for (resource,name) in ["wood":"WoodHeap_Wood","steel":"SteelHeap_Steel","coal":"CoalHeap_Coal","steam_cores":"SteamCoreHeap"] {
            let code=autumn && resource != "steam_cores" ? "[Builders] "+(resource=="steel" ? "SteelHeap":name):name
            if let recipe=profile.recipes.values.first(where:{$0.title==code}),recipe.hours>0 {
                manualRates[resource]=recipe.rate ?? (1/recipe.hours)
            }
        }
    }

    mutating func terrain(center:[Double],zones:[[[Double]]],markers:[Marker],moves:[String:Move],objects:[Placed]) {
        guard active,terrainMap==nil,center.count==2 else {return}
        terrainMap=Terrain(center:center,zones:zones)
        // city.h distingue la posición real de la cantidad estimada. Las pilas propias sí declaran su volumen.
        let fixtures=["Carbón":("coal",500),"Madera":("wood",120),"Acero":("steel",75),
                      "Núcleos de vapor":("steam_cores",1),"Árboles":("wood",120)]
        for marker in markers {
            guard let (key,amount)=fixtures[marker.kind] else {continue}
            addHeap(id:marker.id,key:key,source:marker.kind=="Árboles" ? "forest":"pile",
                    position:moves[marker.id]?.after ?? marker.pos,count:amount)
        }
        for u in objects where u.enabled && u.role?.kind == .resource {
            guard let name=u.role?.template,ObjectRole.gatherable.contains(name) else {continue}
            addHeap(id:u.id,key:name.lowercased().replacingOccurrences(of:" ",with:"_"),
                    source:"pile",position:u.pos,count:u.amount)
        }
        heapIDs.sort()
    }

    // Tras AreaUnblock cambian las distancias para las próximas recogidas.
    // Conservar cantidades, personal, trabajo acumulado y envíos que ya partieron.
    mutating func retrace(_ zones:[[[Double]]]) {
        guard let center=terrainMap?.center else {return}
        let next=Terrain(center:center,zones:zones)
        terrainMap=next
        for id in heapIDs {
            guard var heap=heaps[id],heap.source != "manual" else {continue}
            heap.distance=next.distance(heap.position)
            heaps[id]=heap
        }
    }

    private mutating func addHeap(id:String,key:String,source:String,position:[Double],count:Int) {
        guard count>0 else {return}
        if heaps[id] == nil {
            let d=source=="manual" ? 0:terrainMap?.distance(position) ?? 0
            heaps[id]=Heap(id:id,key:key,position:position,distance:d,source:source,remaining:0)
            heapIDs.append(id)
        }
        heaps[id]?.remaining+=count
        piles[key,default:0]+=count
    }

    mutating func collect(_ id:String,_ count:Int) {
        guard let heap=heaps[id],heap.manual,manualRates[heap.key] != nil else {
            report("Pila agotada, sin acceso o sin contrato de recogida directa.");return
        }
        guard count>=0,count<=min(workers+heap.workers,15) else {report("No hay suficientes obreros o plazas.");return}
        heaps[id]?.workers=count
        manualIDs=heapIDs.filter{(heaps[$0]?.workers ?? 0)>0}
        refresh()
        report(item(heap.key)+" · "+String(count)+" obreros en la pila")
    }

    private func free(_ key:String)->Int {
        max(0,capacity[key,default:0]-stock[key,default:0]-reserved[key,default:0]-inTransit[key,default:0])
    }

    private mutating func gatherDirectly() {
        guard temperature > -90,(480..<1080).contains(minutes%1440) else {return}
        for id in manualIDs {
            guard let h=heaps[id],h.workers>0,h.manual,free(h.key)>0,let rate=manualRates[h.key] else {continue}
            let progress=h.credit+rate*Double(h.workers)/15/60
            heaps[id]?.credit=progress
            if progress+1e-8>=1 && send(id) {heaps[id]?.credit=max(0,progress-1)}
        }
    }

    // Los cargamentos ocupan capacidad mientras viajan. Se descuentan una sola vez de la pila y
    // se suman a existencias al llegar. Velocidad aproximada de 90 m/h según city.h.
    private mutating func send(_ id:String)->Bool {
        guard let h=heaps[id],h.remaining>0,h.distance>=0,free(h.key)>0 else {return false}
        heaps[id]?.remaining-=1
        if h.remaining==1 {heaps[id]?.workers=0}
        piles[h.key,default:0]-=1
        if h.distance==0 {stock[h.key,default:0]+=1}
        else {
            let due=minutes+1+Int(ceil(Double(h.distance)*60/90))
            arrivals[due,default:[:]][h.key,default:0]+=1
            inTransit[h.key,default:0]+=1
        }
        return true
    }
    // El transporte sigue en la ciudad aunque se cierre, se apague o desaparezca la oficina.
    // Solo la referencia de la oficina originaria permite notificar el evento de recepción.
    private mutating func receiveShipments(_ route:ShipmentRoute) {
        guard shipments.contains(where:{$0.arrival<=minutes}) else {return}
        var pending=[Shipment]()
        for var trip in shipments {
            guard minutes>=trip.arrival else {pending.append(trip);continue}
            if let key=trip.cargo.keys.sorted().first(where:{free($0)<trip.cargo[$0,default:0]}) {
                if trip.waitingFor != key {report("Envío \(trip.id) en destino · falta espacio para "+item(key))}
                trip.waitingFor=key
                pending.append(trip)
                continue
            }
            if var station=units[trip.office]?.station,station.transport==trip.id {
                station.pending.removeAll()
                station.transport=nil
                station.delivered+=1
                units[trip.office]?.station=station
                shipmentEvents[route.arrived,default:0]+=1
                transportCount+=1
            }
            commit(trip.cargo,factor:1)
            for (key,n) in trip.passengers {
                roster[key,default:0]+=n
                people+=n
            }
            report("Envío \(trip.id) descargado · \(trip.passengers.values.reduce(0,+)) personas · \(trip.cargo.values.reduce(0,+)) recursos")
        }
        shipments=pending
    }

    private mutating func receive() {
        guard let load=arrivals.removeValue(forKey:minutes) else {return}
        for (key,n) in load {
            let amount=min(n,max(0,capacity[key,default:0]-reserved[key,default:0]-stock[key,default:0]))
            stock[key,default:0]+=amount
            inTransit[key,default:0]-=amount
            if amount<n {arrivals[minutes+1,default:[:]][key,default:0]+=n-amount}
        }
    }
}
