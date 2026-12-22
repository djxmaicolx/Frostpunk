import Foundation

extension TestCityChecks {
    // Los suministros y la población de control permiten separar el coste de formar
    // el equipo de la disponibilidad del edificio en cada campaña.
    static func expeditionTrials(_ cards:[String:BuildingSource],_ rules:TestCityRules)throws ->[String:String] {
        let cash=["wood":500,"steel":500,"coal":500]
        let people=["Workers":60,"Specialists":60,"Children":10,"Automaton":2]
        let titles=["DEFAULT":"Un nuevo hogar","TECHHAVEN":"Las Arcas","WINTERHOME":"La caída de Invernia",
                    "BUILDERS":"El último otoño","RECONQUEST":"Al límite"]
        var result=[String:String]()
        for (identity,plan) in rules.plans.sorted(by:{$0.key<$1.key}) where plan.components.contains("ExpeditionSending") {
            let key=String(identity.prefix(32)),variant=String(identity.dropFirst(33))
            let depot=plan.template.hasPrefix("SettlementDepot")
            let beacon=plan.template=="Beacon",foragers=plan.template=="ForagersQuarters"
            let evacuation=plan.template=="EvacuationCenter"
            let arks=variant=="Las Arcas"
            let mode=arks ? "TECHHAVEN":(depot ? "RECONQUEST":(foragers ? "BUILDERS":((evacuation || plan.template.hasSuffix("_Winterhome")) ? "WINTERHOME":"DEFAULT")))
            guard let scenario=rules.profiles.first(where:{$0.value[1].mode==mode})?.key,
                  let price=cards[key]?.variants.first(where:{$0.scenario==variant})?.costs,
                  let host=TestCity.ExpeditionHost.index[identity] else {throw Problem("Falta expedición · "+identity)}
            func install(_ city:inout TestCity,_ id:String)throws {
                try city.place(id:id,key:key,variant:variant,costs:price,street:true,existing:true)
            }
            func start(_ research:[String]=[],_ population:[String:Int]=people,_ inventory:[String:Int]=cash)throws ->TestCity {
                var city=TestCity()
                city.start(scenario:scenario,population:population,supplies:inventory,researched:research)
                try install(&city,"A")
                return city
            }
            func free(_ city:TestCity)->[Int] {[city.workers,city.engineers,city.automata]}
            func teams(_ city:TestCity)->[TestCity.Expedition] {city.units["A"]!.expeditions}
            func rejected(_ city:inout TestCity,_ id:String,_ order:TestCity.ExpeditionOrder,_ reason:String)throws {
                let previous=city
                city.command(id,.expedition(order))
                try check(free(city)==free(previous) && city.people==previous.people && city.stock==previous.stock &&
                          city.units.mapValues(\.expeditions)==previous.units.mapValues(\.expeditions) && city.notice.contains(reason),
                          "Orden rechazada · "+identity+" · "+reason+" · "+city.notice)
            }
            var city=try start()
            let initial=city
            var note=titles[mode]!+" · "
            if evacuation {
                let ev=rules.evacuation
                guard let type=host.evacuation,let policy=ev.policies["Workers"] else {throw Problem("Sin ficha de evacuación")}
                try check(ev.limit==50 && ev.step==5 && ev.policies.count==3 && type.maximum==1 && !type.counts &&
                          type.destination.flatMap{OriginalRecord.index[$0]?.name}=="[dread01]_Dreadnought","Ruta de evacuación")
                try rejected(&city,"A",.manifest(["Workers":1]),"Requiere")
                city.trigger(policy)
                try rejected(&city,"A",.manifest(["Workers":5,"Specialists":5]),"Requiere")
                city.trigger(ev.policies["Specialists"]!)
                city.trigger(ev.policies["Children"]!)
                try rejected(&city,"A",.manifest(["Children":11]),"niños")
                try rejected(&city,"A",.manifest(["Workers":50,"Children":1]),"50")
                try rejected(&city,"A",.manifest(["Automaton":1]),"fuera de límite")
                try rejected(&city,"A",.manifest(["Specialists":-1]),"fuera de límite")
                let manifest=["Workers":35,"Specialists":5,"Children":10]
                city.command("A",.expedition(.manifest(manifest)))
                try check(free(city)==[25,55,2] && city.stock==initial.stock && city.people==initial.people &&
                          teams(city).first?.crew==manifest,"Manifiesto de 50 · "+city.notice)
                try rejected(&city,"A",.manifest(["Workers":1]),"Límite")
                note+="Reserva 35 obreros, 5 ingenieros y 10 niños tras tres políticas. Rechaza 51, clase ajena y segundo manifiesto. Sin baja de censo."
            } else {
                guard let type=host.types.first(where:{$0.blocked==nil}) else {throw Problem("Falta equipo · "+identity)}
                let order=TestCity.ExpeditionOrder.form(type.id)
                let priceExpected=depot ? ["wood":50,"steel":50]:(beacon ? ["wood":40]:(foragers ? ["wood":20,"steel":10]:["wood":40,"steel":20]))
                let crewExpected:[String:Int]
                if arks {crewExpected=beacon ? ["Specialists":5]:["Specialists":5,"Automaton":1]}
                else {crewExpected=["Workers":foragers ? 15:(beacon ? 5:10)]}
                try check(host.limit==(depot ? 10:1) && host.contact==(depot || beacon || foragers) &&
                          type.cost==priceExpected && type.crew==crewExpected && type.counts == !depot,
                          "Composición y coste · "+identity+" · "+type.title)
                try rejected(&city,"A",.form(key),"incompatible")
                if depot {
                    try check(type.maximum==4,"Cupo de colonos")
                    try rejected(&city,"A",order,"Requiere")
                    city.trigger(type.policy!)
                }
                city.command("A",.power(false))
                if city.units["A"]!.fixedPower {
                    try check(city.units["A"]!.power,"Sin apagado manual · "+identity)
                } else {
                    try rejected(&city,"A",order,"apagado")
                }
                city.command("A",.power(true))
                if city.units["A"]!.needsStreet {
                    city.command("A",.street(false))
                    try rejected(&city,"A",order,"calle")
                    city.command("A",.street(true))
                }
                var unfunded=try start([],people,["wood":1,"steel":500])
                var understaffed=try start([],["Workers":1,"Specialists":1])
                if let p=type.policy {unfunded.trigger(p);understaffed.trigger(p)}
                try rejected(&unfunded,"A",order,"Falta")
                try rejected(&understaffed,"A",order,"Faltan")
                city.command("A",.expedition(order))
                var expected=initial.stock
                for (resource,n) in priceExpected {expected[resource,default:0]-=n}
                let available=[60-(crewExpected["Workers"] ?? 0),60-(crewExpected["Specialists"] ?? 0),2-(crewExpected["Automaton"] ?? 0)]
                try check(free(city)==available && city.stock==expected && teams(city).first?.key==type.id &&
                          teams(city).first?.crew==crewExpected,"Coste y equipo · "+identity+" · "+city.notice)
                let count=type.maximum ?? 1
                for _ in 1..<count {city.command("A",.expedition(order))}
                try rejected(&city,"A",order,"Límite")
                if depot {
                    try install(&city,"B")
                    try rejected(&city,"B",order,"Límite")
                    try check(teams(city).count==4 && city.workers==20 && city.stock["wood"]==300 && city.stock["steel"]==300,
                              "Cuatro equipos, límite compartido por plantilla")
                    for team in teams(city).dropFirst() {city.command("A",.expedition(.disband(team.id)))}
                    note+="Política de asentamientos, 4 equipos de 10 obreros y 200 de madera y acero en total. Rechazo del quinto también en otro almacén."
                } else {
                    if beacon {
                        try check(host.shared==1,"Lista compartida")
                        var improved=try start(host.extra.keys.sorted())
                        for _ in 0..<3 {improved.command("A",.expedition(order))}
                        try check(teams(improved).count==3 && improved.stock["wood"]==380,"Límite con dos investigaciones")
                        if arks {
                            guard let auto=host.types.first(where:{$0.crew==["Automaton":1] && $0.counts}),
                                  let tech=auto.requirement?.split(separator:" ").last else {throw Problem("Falta autómata explorador")}
                            try rejected(&city,"A",.form(auto.id),"Requiere")
                            var mechanical=try start([String(tech)])
                            mechanical.command("A",.expedition(.form(auto.id)))
                            mechanical.command("A",.expedition(order))
                            try check(free(mechanical)==[60,55,1] && mechanical.stock["wood"]==400 &&
                                      mechanical.stock["steel"]==440 && mechanical.stock["coal"]==300,"Expedición mixta")
                            try rejected(&mechanical,"A",order,"Límite")
                            note+="Autómata tras investigación, otro equipo de ingenieros y rechazo del tercero. "
                        }
                    }
                    let staff=arks ? (beacon ? "5 ingenieros":"5 ingenieros y 1 autómata"):"\(crewExpected["Workers"]!) obreros"
                    note+="\(staff), \(priceExpected["wood"]!) de madera"+(priceExpected["steel"].map{" y \($0) de acero"} ?? "")+". Rechazo del segundo equipo base, sin fondos o sin personal."
                }
                try check(city.stock==expected && free(city)==available,"Reversión parcial")
            }
            let reserved=teams(city)
            guard let team=reserved.first else {throw Problem("Reserva ausente · "+identity)}
            if city.units["B"]==nil {try install(&city,"B")}
            try rejected(&city,"B",.disband(team.id),"no pertenece")
            city.command("A",.dismantle)
            try check(city.units["A"]?.dismantling==false && city.notice.contains("equipos"),"Protección de la reserva")
            let balance=city.stock
            city.advance(60)
            try check(teams(city)==reserved && city.stock==balance && city.people==initial.people,"Sin doble cargo ni viaje implícito · "+identity)
            city.command("A",.expedition(.disband(team.id)))
            try check(free(city)==free(initial) && city.stock==initial.stock && teams(city).isEmpty,"Liberación en ciudad · "+identity)
            try rejected(&city,"A",.disband(team.id),"no pertenece")
            result[identity]=note+" Una hora y liberación solo en origen. Viaje pendiente."
        }
        try check(result.count==11,"Cobertura de expediciones")
        print("PASS Expediciones · 11 variantes, límites de anfitrión y plantilla, recursos, personal, evacuación y liberación en ciudad")
        return result.merging(try administrationTrials(cards,rules)){old,_ in old}
    }

    static func administrationTrials(_ cards:[String:BuildingSource],_ rules:TestCityRules)throws ->[String:String] {
        typealias Talks=TestCity.Diplomacy
        var results=[String:String]()
        for key in Talks.centers.sorted() {
            guard let plan=rules.plans[key],let price=cards[key]?.variant(nil)?.costs,
                  let unlock=plan.gates.first(where:{$0.test=="unlock"})?.key else {throw Problem("Perfil de Administración")}
            let endless=OriginalRecord.index[unlock]?.name.hasPrefix("[Endless] ")==true
            let mode=endless ? "Endurance":"RECONQUEST"
            let sites=Talks.sites(mode)
            let springName=endless ? "[settlement] Ark Springs":"10. Ark Springs"
            guard let scenario=rules.profiles.first(where:{$0.value[1].mode==mode})?.key,
                  let spring=sites.first(where:{OriginalRecord.index[$0.id]?.name==springName}),
                  let foreign=Talks.sites(endless ? "RECONQUEST":"Endurance").first else {throw Problem("Contactos · "+key)}
            try check(sites.count==(endless ? 3:4) && spring.attitude==5,"Conjuntos de asentamientos y actitud inicial")
            var city=TestCity()
            city.start(scenario:scenario,supplies:["wood":200,"steel":100])
            func build()throws {try city.place(id:"A",key:key,variant:"",costs:price,street:true)}
            do {try build()} catch {}
            try check(city.units.isEmpty,"No admite la obra antes de su señal · "+key)
            for gate in plan.gates where gate.test=="policy" {
                if let p=gate.key,!city.known.contains(p) {city.trigger(p)}
            }
            city.trigger(unlock)
            try build()
            func send(_ event:Talks.Order) {city.command("A",.diplomacy(event))}
            func no(_ event:Talks.Order,_ expected:String)throws {
                let previous=city.diplomacy
                send(event)
                let after=city.diplomacy
                try check(previous.active==after.active && previous.enrolled==after.enrolled &&
                          previous.attitude==after.attitude && previous.requests==after.requests &&
                          city.notice.contains(expected),"Rechazo de comunicación · "+key+" · "+city.notice)
            }
            try no(.contact(spring.id),"inactiva")
            city.advance(90)
            try check(city.units["A"]?.building==false,"Obra de Administración")
            try no(.contact(foreign.id),"otro escenario")
            try no(.communicate(spring.id),"primero")
            let stock=city.stock
            for site in sites {
                send(.contact(site.id))
                try no(.communicate(site.id),"cerrada")
                city.trigger(site.policy)
                send(.communicate(site.id))
                try check(city.diplomacy.active["A"]==Talks.Conversation(contact:site.id,node:site.hub),"Dilema de cada contacto · "+site.id+" · "+city.notice)
                send(.close)
            }
            city.command("A",.street(false))
            try no(.communicate(spring.id),"inactiva")
            city.command("A",.street(true))
            send(.communicate(spring.id))
            func answer(_ name:String)throws ->Talks.Order {
                guard let turn=city.diplomacy.active["A"],
                      let key=OriginalRecord.index[turn.node]?.edges.first(where:{$0[0]=="Choices" && $0[1]==name})?[2] else {
                    throw Problem("Falta la respuesta · "+name+" · "+city.notice)
                }
                return .answer(turn.contact,turn.node,key)
            }
            let help=try answer("Help")
            send(help)
            try no(help,"otra conversación")
            let wood=try answer("Wood")
            let before=city.diplomacy.attitude
            send(wood)
            guard let request=city.diplomacy.requests.first else {throw Problem("Solicitud de madera · "+city.notice)}
            var expected=before
            expected[spring.id]=0
            try check(city.diplomacy.attitude==expected && request.contact==spring.id && request.resource=="wood" &&
                      request.amount==50 && request.origin==(endless ? spring.id:"DefaultRandomizationPoint_003") &&
                      request.minute==city.minutes && OriginalRecord.index[request.transport]?.name=="TestTransport",
                      "Orden de 50 de madera y actitud 5 → 0 en el contacto correcto")
            try no(wood,"otra conversación")
            send(try answer("Thank you"))
            try check(city.diplomacy.active.isEmpty && city.stock==stock,"Cierre sin abono")
            city.advance(60)
            try no(.contact(spring.id),"registrado")
            send(.communicate(spring.id))
            try no(help,"actitud")
            try check(city.diplomacy.requests==[request] && city.stock==stock,"Solicitud única y sin entrega ficticia")
            results[key]=(endless ? "Infinito, Resistencia":"Al límite")+" · Obra tras señales, \(sites.count) contactos de prueba, dilemas por política. Hot Springs pide 50 de madera para la ciudad, actitud 5 → 0. Rechazo de segunda petición, entrega pendiente."
        }
        try check(results.count==2,"Variantes de Administración")
        print("PASS Administración · 2 variantes, 7 contactos con señales de prueba, dilemas y dos órdenes de madera sin abono")
        return results
    }
}
