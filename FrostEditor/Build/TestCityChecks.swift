import Foundation

@main
struct TestCityChecks {
    static func check(_ result:Bool,_ message:String,_ line:Int=#line) throws {
        if !result {throw Problem("Línea \(line) · "+message)}
    }
    static func main() {
        do {try exercise()}
        catch {FileHandle.standardError.write(Data((error.localizedDescription+"\n").utf8));exit(1)}
    }
    static func exercise() throws {
        let data=try TestCityRules.load()
        let root=EditorRuntime.cache
        let cards=try JSONDecoder().decode([String:BuildingSource].self,from:Data(contentsOf:root.appendingPathComponent("BuildingCards.json")))
        if CommandLine.arguments.contains("--envios") {
            _=try telegraphTrials(cards,data)
            return
        }
        func find(_ name:String)->String {cards.first{$0.value.template==name}!.key}
        func costs(_ id:String)->[String:Double] {cards[id]!.variant(nil)!.costs}
        let home=data.profiles.first{$0.value.first?.mode=="DEFAULT"}!.key
        let cook=find("FoodProcessing"), greenhouse=find("FoodPlantation")
        var city=TestCity()
        city.start(scenario:home)
        try check(city.active && city.people==80 && city.workers==50 && city.engineers==15,city.notice)
        try check(city.stock["wood"]==30 && city.stock["raw_food"]==100,"Reservas de inicio")
        func place(_ id:String,_ key:String,_ street:Bool=true,_ existing:Bool=false) throws {
            try city.place(id:id,key:key,variant:"",costs:costs(key),street:street,existing:existing)
        }
        try place("c",cook,false)
        try check(city.stock["wood"]==10 && city.workers==40 && city.units["c"]!.building,"Reserva de obra")
        do {try place("b",cook)} catch {}
        try check(city.units["b"]==nil && city.stock["wood"]==10,"No cobrar al rechazar")
        city.advance(45)
        city.command("c",.hold(true))
        city.advance(30)
        try check(city.minutes==555 && city.units["c"]!.progress==0.5 && city.workers==50,"Pausa individual")
        city.command("c",.hold(false))
        city.advance(45)
        try check(city.minutes==600 && city.status("c")=="Sin calle" && city.workers==50,"Final y acceso")
        city.command("c",.workers(5))
        city.advance(60)
        try check(city.stock["food_rations"]==0 && city.workers==45,"Sin calle no produce")
        city.command("c",.street(true))
        let base=city
        city.advance(5)
        try check(city.stock["raw_food"]==100 && city.units["c"]!.cycle>0.8,"Ciclo parcial")
        city.advance(1)
        try check(city.stock["raw_food"]==98 && city.stock["food_rations"]==4,"Primer ciclo")
        city.advance(54)
        var hourly=base
        hourly.advance(60)
        try check(city.minutes==720 && city.stock==hourly.stock && city.stock["food_rations"]==40 && city.stock["raw_food"]==80,"Cadencia horaria")
        city.command("c",.workers(0))
        city.advance(15)
        city.command("c",.workers(5))
        city.command("c",.power(false))
        city.advance(15)
        try check(city.stock["food_rations"]==40 && city.workers==45,"Sin personal o apagado")
        city.command("c",.power(true))
        city.supply("raw_food",-78)
        city.advance(60)
        try check(city.stock["raw_food"]==0 && city.stock["food_rations"]==44 && city.status("c").hasPrefix("Falta"),"Agotamiento")
        city.supply("raw_food",20)
        city.command("c",.recipe(city.units["c"]!.recipe,2))
        city.advance(60)
        try check(city.stock["food_rations"]==52 && city.units["c"]!.amount==0,"Reabastecimiento y dos ciclos")
        let soup=city.units["c"]!.recipes.first{city.recipeTitle($0)=="Sopa"}!
        city.command("c",.recipe(soup,-1))
        try check(city.units["c"]!.recipe != soup && city.notice.contains("ley"),city.notice)
        let law=data.profiles[home]![1].recipes[soup]!.needs[0].key!
        city.sign(law)
        city.command("c",.recipe(soup,-1))
        city.advance(6)
        try check(city.stock["food_rations"]==57,city.notice+" · "+city.status("c"))
        city.command("c",.dismantle)
        city.advance(15)
        city.command("c",.cancel)
        try check(city.units["c"]?.dismantling==false && city.stock["wood"]==10,"Cancelar desmontaje")
        city.command("c",.dismantle)
        city.advance(29)
        try check(city.units["c"] != nil,"Desmontaje de media hora")
        city.advance(1)
        try check(city.units["c"]==nil && city.stock["wood"]==25,"Devolución al desmontar")
        try place("d",cook)
        city.command("d",.cancel)
        try check(city.units["d"]==nil && city.stock["wood"]==25,"Cancelar obra")
        print("PASS Comedor · 20 madera, 90 min, 5 trabajadores, 2 crudos → 4 raciones cada 6 min. 60 = 5+1+54. Ley, cola, pausa y devoluciones.")
        city.start(scenario:home)
        city.supply("wood",200)
        do {try place("f",greenhouse)} catch {}
        try check(city.units["f"]==nil,"Bloqueo de tecnología")
        guard let tech=data.plans[greenhouse]?.gates.first?.key else {throw Problem("Actualiza el lector TestCityRules.")}
        city.start(scenario:home,supplies:["wood":200,"steam_cores":1,"raw_food":0],researched:[tech])
        try place("f",greenhouse)
        try place("c",cook)
        city.advance(90)
        city.command("c",.workers(5))
        city.command("f",.workers(10))
        city.advance(60)
        try check(city.stock["raw_food"]==1 && city.stock["food_rations"]==4 && city.units["f"]!.produced["raw_food"]==3,"Cadena Invernadero → Comedor · "+city.status("f"))
        city.supply("food_rations",296)
        city.advance(60)
        try check(city.stock["food_rations"]==300 && city.status("c").contains("lleno"),"Capacidad finita")
        city.supply("coal",12)
        city.heat(1)
        city.advance(60)
        try check(city.stock["coal"]==6 && city.generator==1,"Coste del generador")
        city.heat(0)
        city.advance(60)
        try check(city.stock["coal"]==6,"Generador apagado")
        city.start(scenario:home)
        try place("lab",find("EngineersLab"),true,true)
        city.command("lab",.workers(5))
        try check(city.workers==50,"El taller requiere ingenieros")
        city.command("lab",.engineers(5))
        let saw=city.techs.first{$0.value=="Aserradero"}!.key
        city.investigate(saw)
        city.advance(420)
        try check(city.known.contains(saw) && city.stock["wood"]==20,"Investigación · "+city.status("lab"))
        try place("s",find("Sawmill"))
        city.deposit("wood",3)
        city.advance(90)
        city.command("s",.workers(10))
        city.advance(60)
        try check(city.stock["wood"]==13 && city.piles["wood"]==0,"Pila finita")
        print("PASS Invernadero → Comedor, límite de capacidad, combustible, taller y aserradero")
        try balance(home,cards,data)
        try abilities(home,cards,data)
        try effects(home,cards,data)
        try terrain(home,cards)
        try logic(home,cook,costs(cook))
        var variants=0
        for (key,card) in cards {
            for v in card.variants {
                let identity=key+(v.scenario.isEmpty ? "":"@"+v.scenario)
                try city.place(id:identity,key:key,variant:v.scenario,costs:v.costs,street:true,existing:true)
                try check(city.units[identity]!.identity==identity,identity)
                variants+=1
            }
        }
        city.advance(60)
        try check(variants==data.plans.count,"Cobertura del registro")
        print("PASS Registro sin construcción · \(variants) variantes y \(data.profiles.count*4) perfiles locales")
        if CommandLine.arguments.contains("--matrix") {try matrix(data,cards)}
    }

    static func balance(_ home:String,_ cards:[String:BuildingSource],_ rules:TestCityRules) throws {
        let url=EditorRuntime.cache.appendingPathComponent("Catalog.json")
        let objects=try JSONDecoder().decode(Catalog.self,from:Data(contentsOf:url)).objects
        var changes=[String:Delta]()
        for (key,item) in objects {
            for f in item.fields where f.group != "construction" {
                changes[f.key(key)]=Delta(before:f.base,after:Double(Float(f.base+1)))
            }
        }
        try check(changes.count==99,"Catálogo de balance de producción")
        for level in 0..<4 {
            var data=rules,p=data.profiles[home]![level]
            try data.apply(changes,to:&p)
            for (field,delta) in changes {
                let parts=field.components(separatedBy:".")
                let id=parts[0],group=parts[1],key=parts[2],amount=delta.after
                switch group {
                case "production":
                    let r=p.recipes[id]!
                    let expected=Int(r.produced?.apply(amount) ?? amount)
                    try check(r.outputs.first{$0.key==key}?.count==expected,field)
                case "consumption":
                    try check(p.recipes[id]?.cost[key]==Int(amount),field)
                default:
                    let plans=data.plans.filter{$0.key==id || $0.key.hasPrefix(id+"@")}
                    try check(!plans.isEmpty,field)
                    for (identity,plan) in plans {
                        switch group {
                        case "upkeep":try check(plan.upkeep?[key]==amount,field)
                        case "capacity":try check(plan.storage[key]==Int(amount),field)
                        case "gathering":
                            let expected=p.gathering?[identity]?[key]?.apply(amount) ?? amount
                            try check(plan.gather[key]==amount && p.activity[identity]?[key]==expected,field)
                        default:throw Problem("Campo pendiente · "+field)
                        }
                    }
                }
            }
        }
        func key(_ name:String)->String {cards.first{$0.value.template==name}!.key}
        var city=TestCity()
        func add(_ name:String,_ count:Int=0) throws {
            let id=key(name)
            try city.place(id:name,key:id,variant:"",costs:cards[id]!.variant(nil)!.costs,street:true,existing:true)
            if count>0 {city.command(name,.workers(count))}
        }
        let post=key("GatheringPost"),kiln=key("CharcoalKiln")
        let recipe=rules.plans[kiln]!.recipes[0]
        for level in 0..<4 {
            let p=rules.profiles[home]![level]
            let tech=p.tech.first{$0.value.title=="Aserradero"}!.value
            try check(tech.hours==[5.0,7,11,13][level] && tech.cost==["wood":10],"Coste y duración de investigación")
            city.start(scenario:home,difficulty:level,supplies:["wood":7])
            city.deposit("coal",100)
            try add("GatheringPost",10)
            try add("CoalMine",10)
            try add("CharcoalKiln",5)
            try add("FoodPlantation",10)
            let before=city
            city.advance(60)
            var single=before
            for _ in 0..<60 {single.advance(1)}
            try check(city.stock==single.stock && city.piles==single.piles && city.events==single.events,"Orden por minuto")
            let coal=[27,24,20,18][level]
            try check(city.units["GatheringPost"]?.produced["coal"]==coal && city.units["CoalMine"]?.produced["coal"]==coal,"Carbón por dificultad")
            try check(city.units["CharcoalKiln"]?.produced["coal"]==[24,21,17,15][level] && city.stock["wood"]==0,"Carbón vegetal por lote")
            try check(city.units["FoodPlantation"]?.produced["raw_food"]==[3,3,2,2][level],"Ajuste de horas por ciclo")
            city.start(scenario:home,difficulty:level,supplies:["wood":7],changes:[
                post+".gathering.coal":Delta(before:24,after:40),
                recipe+".production.coal":Delta(before:21,after:40)])
            city.deposit("coal",100)
            try add("GatheringPost",5)
            try add("CharcoalKiln",5)
            city.advance(60)
            let adjusted=[46,40,34,30][level]
            try check(city.units["GatheringPost"]?.produced["coal"]==adjusted/2 && city.units["GatheringPost"]?.efficiency==0.5,"Media dotación y ajuste del mod")
            try check(city.units["CharcoalKiln"]?.produced["coal"]==adjusted && city.blueprint(recipe)?.outputs.first?.count==adjusted,"Multiplicar el original editado")
        }
        let cook=rules.plans[key("FoodProcessing")]!.recipes[0]
        city.start(scenario:home,supplies:["coal":3,"raw_food":60],changes:[
            cook+".production.food_rations":Delta(before:4,after:7),
            cook+".consumption.raw_food":Delta(before:2,after:3),
            key("Bathhouse")+".upkeep.coal":Delta(before:3,after:1.5),
            key("ResourceDepot")+".capacity.food_rations":Delta(before:300,after:222)])
        try add("FoodProcessing",5)
        try add("Bathhouse")
        try add("ResourceDepot")
        city.command("ResourceDepot",.storage("food_rations"))
        city.advance(60)
        try check(city.stock["coal"]==2 && city.stock["raw_food"]==30 && city.stock["food_rations"]==70 && city.capacity["food_rations"]==522,"Receta, consumo y depósito editados")
        city.advance(60)
        try check(city.stock["coal"]==0 && city.stock["raw_food"]==0 && city.stock["food_rations"]==140,"Conservar mantenimiento fraccional")
        city.start(scenario:home)
        try check(city.blueprint(cook)?.outputs.first?.count==4 && city.blueprint(cook)?.cost["raw_food"]==2,"Reinicio sin cambios")
        print("PASS Balance · 99 campos × 4 niveles, turnos de 60×1 y 1×60 min, carbón, duración, costes, dotación y mantenimiento fraccional")
    }

    static func abilities(_ home:String,_ cards:[String:BuildingSource],_ rules:TestCityRules) throws {
        var city=TestCity()
        let cook=cards.first{$0.value.template=="FoodProcessing"}!.key
        let profile=rules.profiles[home]![1]
        let variants=TestCityAbilities.index.filter{rules.plans[$0.key] != nil}
        let heaters=variants.values.filter{!$0.boilers.isEmpty}.count
        let emergency=variants.values.filter{!$0.emergency.isEmpty}.count
        try check(heaters==74 && emergency>30,"Habilidades de plantilla · \(heaters) y \(emergency)")
        func add(_ id:String) throws {
            try city.place(id:id,key:cook,variant:"",costs:cards[cook]!.variant(nil)!.costs,street:true,existing:true)
            city.command(id,.workers(5))
        }
        city.start(scenario:home,hour:18)
        try add("A")
        try add("B")
        city.command("A",.boiler(true))
        try check(city.notice.contains("investigación") && city.units["A"]?.boiler==false,"Calefactor bajo tecnología")
        city.command("A",.emergency)
        try check(city.notice.contains("ley") && city.units["A"]?.emergencyUntil==0,"Emergencia bajo ley · "+city.notice)
        guard let shifts=variants[cook]?.emergency,let free=shifts.first(where:{$0.rations==0}),
              let paid=shifts.first(where:{$0.rations>0}) else {throw Problem("Perfiles de emergencia ausentes")}
        city.sign(free.law)
        city.command("A",.emergency)
        city.advance(60)
        try check(city.units["A"]?.produced["food_rations"]==40 && city.units["B"]?.produced.isEmpty==true,"Turno local de 18 a 19")
        city.trigger(paid.policy)
        city.command("B",.emergency)
        try check(city.stock["food_rations"]==35 && city.units["B"]!.emergencyUntil==city.minutes+1440,"Coste y temporizador independiente")
        city.command("A",.emergency)
        try check(city.notice.contains("Nueva emergencia") && city.stock["food_rations"]==35,"Espera de emergencia sin cobro duplicado")
        city.advance(1380)
        try check(city.units["A"]?.efficiency==0 && city.units["B"]?.efficiency==1 && city.units["A"]!.emergencyReady-city.minutes==1440,
                  "Restaurar el turno y mantener 24 h de espera")
        city.advance(60)
        try check(city.units["B"]?.efficiency==0,"Final del segundo turno")
        let names=["Calefactores","Calefactores mejorados","Calefactores avanzados","Calefactores: mejora de eficiencia"]
        var known=[String]()
        for i in names.indices {
            guard let tech=profile.tech.first(where:{$0.value.title==names[i]}) else {throw Problem("Tecnología de calefacción ausente")}
            known.append(tech.key)
            city.start(scenario:home,supplies:["coal":10],researched:known)
            try add("C")
            try check(city.units["C"]?.boilerHeat==[1,2,3,3][i] && city.units["C"]?.boilerCoal==[1,2,3,2][i],"Escala y eficiencia del calefactor · "+names[i])
            if i==0 {
                try check(city.weatherID==profile.weatherIDs?.first,"Clima al abrir")
                city.advance(profile.weather[1][0]-city.minutes)
                try check(city.weatherID==profile.weatherIDs?[1] && city.temperature==profile.weather[1][1],"Cambio de clima y temperatura al mismo minuto")
                city.advance(300)
            }
            let before=city.units["C"]!.warmth
            city.command("C",.boiler(true))
            city.advance(60)
            try check(city.stock["coal"]==[9,8,7,8][i] && city.units["C"]!.warmth==min(5,before+min(i+1,3)),"Producción térmica y carbón · "+names[i])
            city.command("C",.boiler(false))
            city.advance(60)
            try check(city.stock["coal"]==[9,8,7,8][i] && city.units["C"]!.warmth==before,"Apagado del calefactor")
        }
        print("PASS Habilidades · \(heaters) variantes con calefactor, \(emergency) con emergencia. 3 niveles, ahorro, ley, política, coste y restauración en 24 h")
    }

    // Aislar una orden en una unidad ya instalada. Estas pruebas no acreditan el emplazamiento
    // ni la disponibilidad de la variante en el escenario de control.
    static func effects(_ home:String,_ cards:[String:BuildingSource],_ rules:TestCityRules) throws {
        let p=rules.profiles[home]![1]
        guard let heating=p.tech.first(where:{$0.value.title=="Calefactores"})?.key,
              let saw=p.tech.first(where:{$0.value.title=="Aserradero"})?.key,
              let freeze=p.weather.first(where:{$0[1] == -60})?[0] else {throw Problem("Perfil de ensayo incompleto")}
        var day=TestCity(),night=TestCity(),cold=TestCity()
        day.start(scenario:home)
        day.advance(1440)
        night.start(scenario:home,hour:18)
        cold.start(scenario:home,population:["Workers":80,"Specialists":80],supplies:["coal":300],researched:[heating])
        cold.advance(freeze+max(0,480-freeze%1440)-cold.minutes)
        var counts=[String:Int]()
        let shipments=try telegraphTrials(cards,rules)
        let social=try communityTrials(cards,rules)
        let departures=try expeditionTrials(cards,rules)
        let custody=try custodyTrials(cards,rules)
        let progress=try phaseTrials(rules,cards)
        let boosts=try verifyWorkAreas(home,cards,rules)
        var output="GUID\tvariante\tefecto\tevidencia\n"
        for id in rules.plans.keys.sorted() {
            let parts=id.components(separatedBy:"@")
            let key=parts[0],variant=parts.count>1 ? parts[1]:""
            let v=cards[key]!.variants.first{$0.scenario==variant}!
            let plan=rules.plans[id]!
            var notes=[String](),pending=[String]()
            func record(_ kind:String,_ text:String) {
                counts[kind,default:0]+=1
                notes.append(text)
            }
            func sample(_ seed:TestCity)throws -> TestCity {
                var test=seed
                try test.place(id:"u",key:key,variant:variant,costs:v.costs,street:true,existing:true)
                if plan.workforce>0 {
                    test.command("u",.workers(min(plan.workforce,test.workers)))
                    if test.units["u"]!.staff==0 {test.command("u",.engineers(min(plan.workforce,test.engineers)))}
                }
                return test
            }
            if let abilities=TestCityAbilities.index[id] {
                if !abilities.boilers.isEmpty {
                    var test=try sample(cold)
                    if let recipe=test.units["u"]?.recipe,!recipe.isEmpty {test.command("u",.recipe(recipe,0))}
                    let before=test.units["u"]!.warmth
                    var control=test
                    control.advance(60)
                    test.command("u",.boiler(true))
                    test.advance(60)
                    let after=test.units["u"]!.warmth
                    try check(test.stock["coal"]==control.stock["coal"]!-1 && after==min(5,before+1),"Calefactor del tipo · "+id)
                    test.command("u",.boiler(false))
                    try check(test.units["u"]!.warmth==before,"Cese del calefactor · "+id)
                    record("calor","Calefactor 60 min a −60 °C, un carbón frente al control, nivel \(before) → \(after) → \(before)")
                }
                if let shift=abilities.emergency.first(where:{$0.rations==0}) {
                    var test=try sample(night)
                    test.command("u",.emergency)
                    try check(test.units["u"]!.emergencyUntil==0,"Emergencia sin ley · "+id)
                    if test.laws[shift.law]==nil {
                        try check(OriginalRecord.index[shift.law]?.edges.contains(["Estado","enabled","False"])==true,
                                  "Ley de emergencia ausente sin diagnóstico · "+id)
                        pending.append("Emergencia bloqueada, ley desactivada "+shift.law)
                        counts["inactiva",default:0]+=1
                    } else {
                        test.sign(shift.law)
                        test.command("u",.emergency)
                        let u=test.units["u"]!
                        try check(u.emergencyUntil-test.minutes==1440 && u.emergencyReady-test.minutes==2880 && u.efficiency>0,
                                  "Emergencia tras firmar · "+id+" · "+test.notice)
                        test.advance(1440)
                        try check(test.units["u"]!.efficiency==0 && test.units["u"]!.emergencyReady-test.minutes==1440,
                                  "Restauración de turno · "+id)
                        record("emergencia","Emergencia gratuita, rechazo antes de ley y turno 24 h tras firmarla, 24 h de espera restantes")
                    }
                }
            }
            if let evidence=boosts[id] {record("trabajo",evidence)}
            if let evidence=shipments[id] {record("telégrafo",evidence)}
            if let result=social[id] {record("comunidad",result)}
            if let result=departures[id] {record("expedición",result)}
            if let result=custody[id] {record("custodia",result)}
            if plan.beds>0 {
                var test=try sample(day)
                try check(test.beds==plan.beds && test.units["u"]!.residents==plan.beds,"Ocupación · "+id)
                test.command("u",.power(false))
                try check(test.beds==0 && test.units["u"]!.residents==0,"Desocupación · "+id)
                test.command("u",.power(true))
                try check(test.beds==plan.beds && test.units["u"]!.residents==plan.beds,"Reubicación · "+id)
                record("alojamiento","Ocupación \(plan.beds) → 0 → \(plan.beds) al apagar y encender")
            }
            if plan.patients>0 {
                var test=try sample(day)
                let initial=test.ill
                try check(initial>=plan.patients && test.units["u"]!.patients==plan.patients,"Admisión · "+id)
                test.advance(420)
                try check(test.ill==initial-plan.patients*420/1440,"Tratamiento · "+id)
                record("salud","\(plan.patients) pacientes, enfermos \(initial) → \(test.ill) en 7 h del modelo")
            }
            if !plan.storage.isEmpty {
                var test=try sample(day)
                for resource in plan.storage.keys.sorted() {
                    test.command("u",.storage(resource))
                    var expected=day.capacity
                    expected[resource,default:0]+=plan.storage[resource]!
                    try check(test.capacity==expected,"Depósito · "+id+" · "+resource)
                }
                test.command("u",.storage(""))
                try check(test.capacity==day.capacity,"Depósito vacío · "+id)
                record("depósito","Reasignación de \(plan.storage.count) recursos, capacidad inicial recuperada al liberar")
            }
            if plan.components.contains("TechnologyResearch") {
                var test=try sample(day)
                test.investigate(saw)
                test.advance(419)
                try check(!test.known.contains(saw) && test.discovery>0.99,"Investigación antes del término · "+id)
                test.advance(1)
                try check(test.known.contains(saw) && test.stock["wood"]==day.stock["wood"]!-10,"Investigación final · "+id)
                record("investigación","Aserradero con ingenieros, diez de madera, pendiente en 419 min y completada en 420")
            }
            if plan.hunt>0 {
                var test=try sample(night)
                test.advance(Int(plan.duration*60)-1)
                try check(test.units["u"]!.produced.isEmpty,"Caza antes del regreso · "+id)
                test.advance(1)
                let food=Int(p.activity[id]!["hunt"]!)
                try check(test.stock["raw_food"]==night.stock["raw_food"]!+food,"Regreso de caza · "+id)
                record("caza","Caza, \(food) crudos tras \(Int(plan.duration)) h de noche")
            }
            if let price=plan.activation?["coal"],let rate=plan.upkeep?["coal"] {
                var test=try sample(day)
                test.command("u",.power(false))
                test.command("u",.power(true))
                try check(!test.units["u"]!.power,"Encendido sin combustible · "+id)
                test.supply("coal",price+Int(rate))
                test.command("u",.power(true))
                try check(test.stock["coal"]==Int(rate),"Pago de activación · "+id)
                test.advance(60)
                try check(test.stock["coal"]==0 && test.status("u").hasPrefix("Falta"),"Mantenimiento completo · "+id)
                record("activación","Bloqueo sin carbón, \(price) al encender y \(Int(rate)) por hora")
            }
            if let level=plan.heaters?.first,let radius=level.radius {
                let tent=cards.first{$0.value.template=="Tent"}!
                var test=cold
                try test.place(id:"u",key:key,variant:variant,costs:v.costs,street:true,existing:true,position:[60,0])
                let independent=test.units["u"]!.brazier
                for (id,x) in [("in",radius-1),("out",radius+1)] {
                    try test.place(id:id,key:tent.key,variant:"",costs:tent.value.variant(nil)!.costs,street:true,existing:true,position:[60+x,0])
                }
                let baseline=test.units["out"]!.warmth
                if !independent {
                    try check(test.units["in"]!.warmth==baseline,"Central sin vapor")
                    test.heat(1)
                }
                test.command("u",.range(1))
                try check(test.units["u"]!.range==0,"Alcance sin tecnología")
                test.advance(60)
                try check(test.units["in"]!.warmth==baseline+1 && test.units["out"]!.warmth==baseline,"Radio de calor · "+id)
                let expected=cold.stock["coal"]!-level.coal-(independent ? 0:6)
                try check(test.stock["coal"]==expected,"Combustible de radio · "+id)
                test.command("u",.power(false))
                try check(test.units["in"]!.warmth==baseline,"Corte de calor · "+id)
                record("zona","Radio \(Int(radius)) m, +1 dentro y 0 fuera, \(level.coal) carbón/h "+(independent ? "sin generador":"más seis del generador"))
            }
            if notes.isEmpty && pending.isEmpty {continue}
            let status=notes.isEmpty ? "PENDING":"PARTIAL"
            let evidence=(notes+pending).joined(separator:" · ")
            let phase=progress[id].map{" · Ensayo independiente de obra · "+$0} ?? ""
            let context=social[id] != nil || departures[id] != nil || custody[id] != nil ? "ensayo dirigido por variante":
                (shipments[id]==nil ? "variante ya instalada en Un nuevo hogar Medio":"El último otoño")
            output+="\(key)\t\(v.label)\t\(status)\tBanco Swift, \(context) · \(evidence)\(phase)\n"
        }
        try check(counts["calor"]==74 && counts["emergencia"]==35 && counts["inactiva"]==9,"Cobertura de habilidades")
        print("PASS Efectos · "+counts.keys.sorted().map{"\($0) \(counts[$0]!)"}.joined(separator:", "))
        if let i=CommandLine.arguments.firstIndex(of:"--abilities") {
            guard CommandLine.arguments.indices.contains(i+1),CommandLine.arguments[i+1].hasSuffix(".tsv") else {throw Problem("Falta destino de habilidades TSV")}
            try output.write(to:URL(fileURLWithPath:CommandLine.arguments[i+1]),atomically:true,encoding:.utf8)
        }
    }

    static func telegraphTrials(_ cards:[String:BuildingSource],_ rules:TestCityRules)throws ->[String:String] {
        guard let (key,plan)=rules.plans.first(where:{$0.value.components.contains("ShipmentRequest")}),
              let signal=plan.gates.first(where:{$0.test=="unlock"})?.key,
              let scenario=rules.profiles.first(where:{$0.value[1].mode=="BUILDERS"})?.key else {throw Problem("Perfil de telégrafos ausente")}
        let price=cards[key]!.variant(nil)!.costs
        var city=TestCity()
        func place(_ existing:Bool=false)throws {
            try city.place(id:"office",key:key,variant:"",costs:price,street:true,existing:existing)
        }
        func station()->TestCity.Unit {city.units["office"]!}
        city.start(scenario:scenario)
        do {try place()} catch {}
        try check(city.units.isEmpty && city.stock["wood"]==35 && city.stock["steel"]==25,"Bloqueo de oficina antes de la señal")
        city.trigger(signal)
        try place()
        try check(station().telegraph && station().support==40 && station().supportLimit==120 && station().shipmentOptions.count==5,"Ficha de envíos")
        let options=station().shipmentOptions
        try check(options.map(\.cost)==[2,4,1,20,3] && options.compactMap(\.law).count==2,"Tarifas y condiciones del telégrafo")
        let worker=options[0].key,engineer=options[1].key,convict=options[2].key,core=options[3].key,part=options[4].key
        let basket=[worker:2,engineer:1,core:1]
        func reject(_ order:[String:Int],_ reason:String)throws {
            let before=station()
            let why=city.shipmentBlock("office",order)
            city.command("office",.shipment(order))
            try check(why != nil && city.notice==why && before.support==station().support &&
                      before.shipments==station().shipments && before.shipmentCount==station().shipmentCount,reason+" · "+city.notice)
        }
        try reject(basket,"Pedido durante la obra")
        city.advance(90)
        try check(!station().building && city.stock["wood"]==15 && city.stock["steel"]==0 && station().supportWait==66,"Obra de 90 minutos")
        city.command("office",.street(false))
        try reject(basket,"Sin calle")
        city.advance(90)
        try check(station().support==40 && station().supportWait==66,"Apoyo detenido al perder la calle")
        city.command("office",.street(true))
        for invalid in [[:],[worker:0],[worker:-1],[worker:Int.max],["unknown":1],[core:3],[worker:1,convict:1],[worker:1,part:1]] {
            try reject(invalid,"Rechazo atómico de cesta")
        }
        let people=city.people,stock=city.stock
        try check(city.shipmentBlock("office",basket)==nil,"Cesta mixta admisible")
        city.command("office",.shipment(basket))
        try check(station().support==12 && station().shipments==basket && station().shipmentCount==1,"Coste conjunto de 28")
        try reject([worker:1],"Un solo transporte por oficina aunque quede apoyo")
        let route=rules.shipment
        try check(city.shipments.count==1 && city.shipments[0].departure==city.minutes &&
                  city.shipments[0].arrival-city.minutes==1453 && city.shipmentEvents==[route.sent:1] &&
                  city.transportCount==0 && city.shipments[0].id==station().station?.transport,"Ruta y referencia")
        city.advance(65)
        try check(station().support==12 && station().supportWait==1,"Antes del incremento")
        city.advance(1)
        try check(station().support==13 && station().shipmentCount==1 && city.people==people && city.stock==stock,"Sin entrega automática")
        let original=city
        city.advance(1452-66)
        try check(city.people==people && city.stock["steam_cores"]==stock["steam_cores"] &&
                  city.transportCount==0 && city.shipments.count==1,"Minuto 1452 · aún en ruta")
        city.advance(1)
        try check(city.shipments.isEmpty && station().shipments.isEmpty && city.transportCount==1 &&
                  city.shipmentEvents==[route.sent:1,route.arrived:1] && city.people==people+3 &&
                  city.workers==77 && city.engineers==16 && city.stock["steam_cores"]==stock["steam_cores"]!+1,
                  "Minuto 1453 · recepción, población y núcleo")
        let delivered=city
        city.advance(1)
        try check(city.transportCount==1 && city.people==delivered.people && city.stock==delivered.stock,"Sin doble descarga")
        city=original
        let spare=city.capacity["steam_cores"]!-city.stock["steam_cores"]!
        city.supply("steam_cores",spare)
        city.advance(1453-66)
        try check(city.shipments.first?.waitingFor=="steam_cores" && city.people==people &&
                  city.transportCount==0 && city.shipmentEvents==[route.sent:1],"No descargar por partes")
        try reject([worker:1],"Ocupado durante la espera de espacio")
        city.supply("steam_cores",-1)
        city.advance(1)
        try check(city.people==people+3 && city.stock["steam_cores"]==city.capacity["steam_cores"] &&
                  city.transportCount==1 && city.shipments.isEmpty,"Reintento con espacio exacto")
        city=original
        try city.place(id:"B",key:key,variant:"",costs:price,street:true,existing:true)
        city.command("B",.shipment([engineer:1]))
        city.command("office",.power(false))
        try check(station().power,"La oficina impide el apagado manual")
        city.command("office",.street(false))
        city.advance(1453-66)
        try check(city.transportCount==1 && city.shipments.map(\.office)==["B"] &&
                  station().station?.delivered==1 && city.units["B"]!.station?.delivered==0,
                  "La pérdida de calle no cancela la entrega ni libera la otra oficina")
        city.advance(66)
        try check(city.people==people+4 && city.engineers==17 && city.transportCount==2 &&
                  city.shipments.isEmpty && city.units["B"]!.station?.delivered==1,"Segunda llegada independiente")
        let ready=options.compactMap(\.law)
        for difficulty in 0..<4 {
            city.start(scenario:scenario,difficulty:difficulty,researched:ready)
            try place(true)
            let wait=[58,66,72,80][difficulty]
            try check(station().supportWait==wait,"Intervalo por dificultad · "+String(station().supportWait))
            city.command("office",.shipment([convict:2,part:2,worker:0]))
            try check(station().support==32 && station().shipments==[convict:2,part:2],"Leyes cargadas para la prueba")
            var other=city
            city.advance(wait-1)
            try check(station().support==32 && station().supportWait==1,"Minuto anterior a recuperar apoyo")
            city.advance(1)
            try check(station().support==33,"Primer punto recuperado")
            city.advance(400)
            for _ in 0..<(wait+400) {other.advance(1)}
            try check(other.units["office"]!.support==station().support && other.units["office"]!.supportWait==station().supportWait,
                      "Progresión por minuto del telégrafo")
            let remainder=1453-wait-400
            city.advance(remainder)
            for _ in 0..<remainder {other.advance(1)}
            try check(city.shipments.isEmpty && city.transportCount==1 && city.people==people+2 &&
                      city.convicts==2 && city.workers==75 && city.stock["augmentation_parts"]==2 &&
                      other.people==city.people && other.stock==city.stock && other.shipmentEvents==city.shipmentEvents &&
                      other.shipments.isEmpty,"Dos presos y dos prótesis · "+String(difficulty))
        }
        let warning=35*1440+16*60
        city.advance(warning-city.minutes)
        try check(station().support==120 && station().supportWait==0 && !station().shipmentClosed &&
                  city.events.contains(where:{$0.contains("16:00 · Últimos pedidos")}),"Aviso del día 36 y tope logístico")
        city.advance(239)
        city.command("office",.shipment([worker:1]))
        try check(!station().shipmentClosed && station().shipmentCount==2,"Último minuto de pedidos")
        city.advance(1)
        try check(station().shipmentClosed && station().supportWait==0 && station().support==118,"Retirada a las 20:00")
        try reject([worker:1],"Cierre de los envíos")
        city.advance(1440)
        try check(station().support==118 && station().shipments==[worker:1] &&
                  city.people==people+2 && city.stock["augmentation_parts"]==2,"El cierre no adelanta el pedido")
        city.advance(12)
        try check(city.transportCount==2 && city.people==people+3 && station().shipments.isEmpty,
                  "Entrega de la última orden ya en ruta al cerrar")
        city.start(scenario:scenario)
        try place(true)
        try check(station().shipmentCount==0 && station().support==40 && !station().shipmentClosed,"Reinicio de pedidos")
        try check(city.transportCount==0 && city.shipments.isEmpty && city.shipmentEvents.isEmpty && city.convicts==0,"Reinicio logístico")
        print("PASS Telégrafos · dos oficinas, 1452/1453, reintento, cinco cargas, cuatro dificultades y último envío")
        return [key:"Obra de 90 min, cesta de 28/40, dos leyes y cuatro dificultades. Dos oficinas, un transporte por oficina, minuto 1452 sin abono, 1453 con espacio o espera completa. Censo, núcleo, presos, prótesis y contador. Último envío tras el cierre, sin modificadores globales"]
    }

    static func verifyWorkAreas(_ home:String,_ cards:[String:BuildingSource],_ rules:TestCityRules) throws -> [String:String] {
        let areas=TestCityAbilities.workAreas.filter{rules.plans[$0.key] != nil}
        try check(areas.count==2,"Emisores de mejora de trabajo · "+String(areas.count))
        let cook=cards.first{$0.value.template=="FoodProcessing"}!.key
        let watch=cards.first{$0.value.template=="NeighborhoodWatch"}!.key
        var result=[String:String]()
        for key in areas.keys.sorted() {
            let area=areas[key]!
            var city=TestCity()
            city.start(scenario:home,population:["Workers":40,"Specialists":10,"Automaton":1],supplies:["raw_food":200])
            func add(_ id:String,_ template:String,_ x:Double,_ z:Double=0) throws {
                try city.place(id:id,key:template,variant:"",costs:cards[template]!.variant(nil)!.costs,street:true,
                               existing:true,position:[x,z])
            }
            try check(area.radius==28 && area.displayRadius==25,"Radio efectivo y visual · "+area.label)
            try add("first",key,0)
            try add("workers",cook,27)
            try add("engineers",cook,28)
            try add("outside",cook,29)
            try add("machine",cook,15)
            try add("watch",watch,12)
            city.command("workers",.workers(5))
            city.command("engineers",.engineers(5))
            city.command("outside",.workers(5))
            city.command("machine",.automata(1))
            city.command("watch",.workers(5))
            try check(city.units["watch"]!.efficiency==1 && city.units["machine"]!.efficiency==0.6,"Categoría incompatible y autómata")
            try check(city.units["first"]!.workRecipients==1 && city.units["engineers"]!.workSource.isEmpty,"El radio exacto queda fuera")
            try add("same",key,0,1)
            try check(city.units["workers"]!.workBoost==Double(Float(1.2)) && city.units["same"]!.workRecipients==0 &&
                      !city.units["workers"]!.workOverlap,"Una copia por modificador")
            city.advance(60)
            let amounts=["workers","engineers","outside","machine"].map{city.units[$0]!.produced["food_rations"] ?? -1}
            try check(amounts==[48,40,40,24] && city.stock["raw_food"]==124 && city.stock["food_rations"]==152,
                      "Rendimiento de área · "+area.label+" · "+String(describing:amounts))
            city.command("first",.street(false))
            try check(city.units["same"]!.workRecipients==1 && city.units["first"]!.workRecipients==0,"Relevo de fuente dentro de radio")
            city.command("same",.street(false))
            try check(city.units["workers"]!.workBoost==1 && city.units["workers"]!.workSource.isEmpty,"Pérdida de acceso del emisor")
            city.command("first",.street(true))
            try add("other",areas.keys.first{$0 != key}!,0,-1)
            try check(city.units["workers"]!.workOverlap && city.units["workers"]!.workBoost==Double(Float(1.2)),
                      "Límite explícito del banco al cruzar ramas")
            result[key]="Área de trabajo 28 m, visual 25 m. En 60 min, 48 raciones a 27 m, 40 a 28 y 29 m, 24 con autómata. Repetir el emisor mantiene una mejora. Cruce entre ramas pendiente"
        }
        return result
    }

    static func phaseTrials(_ rules:TestCityRules,_ cards:[String:BuildingSource]) throws -> [String:String] {
        var tested=[String:[Int]]()
        for mode in ["BUILDERS","Builders"] {
            let profile=rules.profiles.first{$0.value[1].mode==mode}!
            for level in 0..<4 {
                var seed=TestCity()
                let supplies=["steam_tools":100,"steel_plates":100,"wooden_materials":100]
                seed.start(scenario:profile.key,difficulty:level,supplies:supplies,hour:6,mode:mode)
                for (key,plan) in rules.plans where (plan.phase ?? 0)>0 && plan.template.hasSuffix("_Endless")==((mode=="Builders")) {
                    let cost=cards[key]!.variant(nil)!.costs
                    var test=seed
                    for gate in plan.gates where gate.test=="unlock" || gate.test=="policy" {
                        if let signal=gate.key,!test.known.contains(signal) {test.trigger(signal)}
                    }
                    var error=""
                    do {try test.place(id:"g",key:key,variant:"",costs:cost,street:true)}
                    catch let problem {error=problem.localizedDescription}
                    try check(error.contains("emplazamiento") && test.stock==seed.stock,"Terreno requerido · "+plan.template+" · "+error)
                    try test.place(id:"g",key:key,variant:"",costs:cost,street:true,area:true)
                    let expected=Int((plan.phase! * [0.85,1.0,1.1,1.2][level] * 60).rounded())
                    let initial=test.units["g"]!
                    try check(initial.building && initial.duration==Double(expected),"Duración de fase · "+plan.template)
                    for (resource,n) in initial.costs {
                        try check(test.stock[resource]==supplies[resource]!-n && test.reserved[resource]==n,"Material de fase")
                    }
                    test.advance(10)
                    try check(test.units["g"]!.progress==0,"Fase sin dotación")
                    test.command("g",.workers(plan.workforce))
                    test.command("g",.hold(true))
                    test.advance(10)
                    try check(test.units["g"]!.progress==0,"Fase en pausa")
                    test.command("g",.hold(false))
                    test.advance(700)
                    let partial=test.units["g"]!.progress
                    try check(partial>0 && partial<1,"Avance de fase · "+plan.template)
                    test.advance(720)
                    try check(test.units["g"]!.progress==partial,"Fase fuera de turno")
                    var remaining=expected-700
                    while remaining>720 {
                        test.advance(1440)
                        remaining-=720
                    }
                    test.advance(remaining-1)
                    try check(test.units["g"]!.building,"Fase antes del último minuto")
                    test.advance(1)
                    try check(test.units["g"]!.building==false && test.units["g"]!.progress==1 && test.workers==seed.workers &&
                              test.reserved.values.allSatisfy{$0==0},"Final de fase · "+plan.template)
                    tested[key,default:[]].append(expected)
                }
                try verifyChain(seed,rules,cards)
            }
        }
        try check(tested.count==12 && tested.values.allSatisfy{$0.count==4},"Doce fases y cuatro dificultades")
        print("PASS Generador · 12 fases × 4 niveles y ocho cadenas de ocho piezas, área declarada, asignación, pausa, turnos, destinos y señales de misión")
        return tested.mapValues{times in
            "Área compatible y señales manuales, \(times.map(String.init).joined(separator:"/")) min activos de Easy a Frostbite, asignación, pausa y turno. Cadena de ocho piezas en los cuatro niveles, primera señal manual, requisitos de capítulo, destino y desbloqueos"
        }
    }

    static func verifyChain(_ seed:TestCity,_ rules:TestCityRules,_ cards:[String:BuildingSource]) throws {
        var city=seed
        let autumn=seed.mode=="BUILDERS"
        let pieces=TestCityGenerator.pieces.filter{$0.value.mode==(autumn ? "Builders":"Endless")}
        guard pieces.count==6,let chapters=TestCityGenerator.paths[seed.mode],
              chapters.map({$0.steps.count})==[1,2,2,1],let entry=chapters.first?.initial.first else {
            throw Problem("Falta la cadena de misiones del generador en "+seed.mode)
        }
        try check(chapters.compactMap{$0.building}.count==(autumn ? 3:0),"Objetivos de fábricas")
        try check(chapters.compactMap{$0.resource}.count==(autumn ? 1:0),"Objetivo de perfiles")
        if autumn {city.supply("wooden_materials",-93)}
        city.trigger(entry)
        if autumn {
            try check(chapters[0].resource=="wooden_materials" && chapters[0].amount==8,"Ocho perfiles para el eje")
            city.supply("wooden_materials",93)
        }
        for (number,chapter) in chapters.enumerated() {
            let next=number+1<chapters.count ? chapters[number+1].initial[0]:chapter.success[0]
            try check(city.known.contains(chapter.initial[0]) && !city.known.contains(next),"Entrada de capítulo \(number+1) · "+city.generatorHint)
            for step in chapter.steps.sorted() {
                guard let (key,rule)=pieces.first(where:{$0.value.step==step}),let plan=rules.plans[key] else {throw Problem("Paso sin obra")}
                for gate in plan.gates where gate.test=="policy" {
                    if let id=gate.key,!city.known.contains(id) {city.trigger(id)}
                }
                let cost=cards[key]!.variant(nil)!.costs
                func count(_ guid:String,_ count:Int)->TestCityRules.Requirement {
                    .init(test:"Building",key:guid,children:nil,comparison:0,count:count,active:false,constructed:false)
                }
                for n in 1...rule.count {
                    let id=key+"-"+String(n)
                    let target=n==rule.count && !rule.last.allSatisfy({$0=="0"}) ? rule.last:rule.finished
                    try city.place(id:id,key:key,variant:"",costs:cost,street:true,area:true)
                    try check(city.condition(count(key,1))==nil,"Contar la obra por su plantilla inicial")
                    if n==rule.count {
                        let before=city.stock
                        do {try city.place(id:"extra",key:key,variant:"",costs:cost,street:true,area:true)} catch {}
                        try check(city.units["extra"]==nil && city.stock==before,"Cupo de piezas activas y terminadas · "+key)
                    }
                    city.command(id,.workers(plan.workforce))
                    var activeMinutes=0
                    let duration=Int(city.units[id]!.duration)
                    for _ in 0..<90 where city.units[id]!.building {
                        let local=city.minutes%1440
                        let daytime=(360..<1080).contains(local)
                        let span=daytime ? 1080-local:(local<360 ? 360-local:1800-local)
                        city.command(id,.shift(plan.shifts[daytime ? 0:1]))
                        let window=min(span,duration-activeMinutes)
                        let before=city.units[id]!.progress
                        city.advance(window)
                        let change=city.units[id]!.progress-before
                        activeMinutes+=Int((change*Double(duration)).rounded())
                    }
                    let piece=city.units[id]!
                    try check(activeMinutes==duration && piece.finishedTemplate==target && piece.currentTemplate==target,
                              "Destino de pieza · "+plan.template+" · "+city.status(id))
                    try check(city.condition(count(key,1)) != nil && city.condition(count(target,1))==nil,
                              "Contar el destino en vez de la obra")
                    try check(city.completedSteps.contains(step)==(n==rule.count),"Contador del paso · "+plan.template)
                    city.command(id,.workers(1))
                    try check(city.units[id]?.staff==0 && city.workers==seed.workers,"No reasignar una pieza terminada")
                    if n<rule.count || !chapter.steps.isSubset(of:city.completedSteps) || chapter.building != nil {
                        try check(!city.known.contains(next),"Desbloqueo prematuro · "+key)
                    }
                }
            }
            if let factory=chapter.building {
                let price=cards[factory]!.variant(nil)!.costs
                try city.place(id:factory,key:factory,variant:"",costs:price,street:false,existing:true)
                try check(!city.known.contains(next),"Fábrica sin acceso")
                city.command(factory,.street(true))
            }
            try check(city.known.contains(next),"Final del capítulo · "+city.generatorHint)
        }
        try check(city.generatorCompleted && city.completedSteps.count==6 && city.units.values.filter{$0.finishedTemplate != nil}.count==8,
                  "Cadena completa de ocho piezas")
        try check(city.reserved.values.allSatisfy{$0==0} && city.workers==seed.workers,"Liberación total al terminar")
        try check(seed.completedSteps.isEmpty && !seed.generatorCompleted,"Aislamiento de sesión")
    }

    static func terrain(_ home:String,_ cards:[String:BuildingSource]) throws {
        var city=TestCity()
        city.start(scenario:home)
        let boundary=[[-80.0,-80],[80,-80],[80,80],[-80,80]]
        let markers=[
            Marker(id:"pile",kind:"Madera",pos:[0,0],mask:nil,local:nil),
            Marker(id:"trees",kind:"Árboles",pos:[-16,0],mask:nil,local:nil),
            Marker(id:"out",kind:"Acero",pos:[140,0],mask:nil,local:nil)
        ]
        city.terrain(center:[0,0],zones:[boundary],markers:markers,
                     moves:["pile":Move(before:[0,0],after:[16,0])],objects:[])
        try check(city.heaps["pile"]?.distance==16 && city.heaps["out"]?.manual==false,"Desplazamiento o perímetro")
        city.collect("pile",15)
        city.advance(10)
        try check(city.workers==35 && city.stock["wood"]==30 && city.inTransit["wood"]==1,"Carga tras diez minutos")
        city.collect("pile",0)
        city.advance(10)
        try check(city.stock["wood"]==30,"Todavía en camino")
        city.advance(1)
        try check(city.stock["wood"]==31 && city.heaps["pile"]?.remaining==119,"Entrega y conservación de la pila")
        let mill=cards.first{$0.value.template=="Sawmill"}!.key
        let price=cards[mill]!.variant(nil)!.costs
        for (id,x) in [("near",-10.0),("far",70.0)] {
            try city.place(id:id,key:mill,variant:"",costs:price,street:true,existing:true,position:[x,0])
            city.command(id,.workers(10))
        }
        city.advance(60)
        try check(city.units["near"]?.produced["wood"]==8 && city.units["far"]?.produced.isEmpty==true,"Radio de aserradero")
        try check(city.heaps["trees"]?.remaining==112 && city.heaps["pile"]?.remaining==119,"No confundir bosques y pilas")
        try check(city.stock["wood",default:0]+city.inTransit["wood",default:0]==39,"Conservación durante el trayecto")
        let mine=cards.first{$0.value.template=="CoalMine"}!.key
        try city.place(id:"mine",key:mine,variant:"",costs:cards[mine]!.variant(nil)!.costs,street:true,existing:true)
        city.command("mine",.workers(10))
        city.advance(60)
        try check(city.stock["coal"]==24,"La extracción es una tasa por hora")
        city.start(scenario:home)
        let last=Placed(asset:"",name:"Última unidad",pos:[0,0],amount:1,footprint:[0,0,1,1],
                        role:ObjectRole(kind:.resource,template:"Wood"))
        city.terrain(center:[0,0],zones:[boundary],markers:[],moves:[:],objects:[last])
        let post=cards.first{$0.value.template=="GatheringPost"}!.key
        for (id,x) in [("A",1.0),("B",-1.0)] {
            try city.place(id:id,key:post,variant:"",costs:cards[post]!.variant(nil)!.costs,street:true,existing:true,position:[x,0])
            city.command(id,.workers(10))
        }
        city.advance(60)
        try check(city.stock["wood"]==31 && city.heaps[last.id]?.remaining==0 && city.piles["wood"]==0,
                  "Dos puestos, una sola entrega de madera")
        try check(city.units["A"]?.produced["wood"]==1 && city.units["B"]?.produced.isEmpty==true,"Orden de alta al agotar")
        print("PASS Transporte · 16 m, primera salida +10 min, entrega +21, bosque y pila independientes, mina 24/h")
    }

    // Las órdenes de preparación pertenecen sólo al banco. La ciudad interactiva no ejecuta políticas.
    static func retry(_ seed:TestCity,_ data:TestCityRules,_ profile:TestCityRules.Profile,
                      _ cards:[String:BuildingSource],_ id:String,_ variant:BuildingVariant,
                      _ plan:TestCityRules.Plan) throws -> [String] {
        var city=seed, orders=[String](), active=Set<String>()
        func fund(_ costs:[String:Int]) throws {
            for key in costs.keys.sorted() {
                if costs[key,default:0]>city.capacity[key,default:0],
                   let store=cards.first(where:{$0.value.template=="ResourceDepot"}) {
                    let card=store.value.variant(profile.mode=="BUILDERS" ? "El último otoño":nil) ?? store.value.variant(nil)!
                    let id="store-"+key
                    if city.units[id]==nil {
                        try city.place(id:id,key:store.key,variant:card.scenario,costs:card.costs,street:true,existing:true)
                        city.command(id,.storage(key))
                        orders.append("Depósito inicial de "+key)
                    }
                }
                let deficit=costs[key,default:0]-city.stock[key,default:0]
                if deficit>0 {
                    let before=city.stock[key,default:0]
                    city.supply(key,deficit)
                    if city.stock[key,default:0]==before+deficit {orders.append("+\(deficit) "+key)}
                }
            }
        }
        func satisfy(_ gate:TestCityRules.Requirement) throws {
            guard city.condition(gate) != nil else {return}
            let key=gate.key ?? ""
            if gate.test=="0" || gate.test=="1" {
                for child in gate.children ?? [] {
                    try satisfy(child)
                    if city.condition(gate)==nil {break}
                }
                return
            }
            guard !key.isEmpty,active.insert(key).inserted else {return}
            defer {active.remove(key)}
            switch gate.test {
            case "technology":
                guard let t=profile.tech[key] else {return}
                for child in t.needs {try satisfy(child)}
                if city.units["lab"]==nil {
                    let lab=cards.first{$0.value.template=="EngineersLab"}!
                    let card=lab.value.variant(profile.mode=="BUILDERS" ? "El último otoño":nil) ?? lab.value.variant(nil)!
                    try city.place(id:"lab",key:lab.key,variant:card.scenario,costs:card.costs,street:true,existing:true)
                    city.command("lab",.engineers(5))
                    orders.append("Taller inicial con 5 ingenieros")
                }
                try fund(t.cost)
                city.investigate(key)
                for _ in 0..<72 where city.research==key {city.advance(60)}
                if city.known.contains(key) {orders.append("Investigación "+t.title)}
            case "law":
                guard let law=data.laws[key] else {return}
                for child in law.needs {try satisfy(child)}
                if city.cooldown>0 {city.advance(city.cooldown)}
                city.sign(key)
                if city.known.contains(key) {orders.append("Ley "+law.title)}
            case "unlock","policy":
                city.trigger(key)
                if city.known.contains(key) {orders.append("Señal manual "+city.signalTitle(key))}
            default:break
            }
        }
        for gate in plan.gates {try satisfy(gate)}
        try fund(variant.costs.filter{$0.key != "hours"}.mapValues{Int($0)})
        let before=city.stock
        let outcome:String
        do {
            try city.place(id:"retry",key:id,variant:variant.scenario,costs:variant.costs,street:true)
            outcome="Admitida"
        } catch {
            try check(city.stock==before && city.units["retry"]==nil,"Reintento cobrado "+id)
            return [orders.joined(separator:" | "),"Bloqueada · "+error.localizedDescription]
        }
        city.command("retry",.cancel)
        try check(city.stock==before && city.units["retry"]==nil,"Cancelación de reintento "+id)
        return [orders.joined(separator:" | "),outcome]
    }

    static func matrix(_ data:TestCityRules,_ cards:[String:BuildingSource]) throws {
        func destination(_ key:String)throws -> URL {
            guard let i=CommandLine.arguments.firstIndex(of:key),CommandLine.arguments.indices.contains(i+1),
                  CommandLine.arguments[i+1].hasSuffix(".tsv") else {throw Problem("Falta "+key+" con destino TSV.")}
            return URL(fileURLWithPath:CommandLine.arguments[i+1])
        }
        let output=try destination("--matrix")
        let summary=try destination("--summary")
        var table="GUID\tplantilla\tvariante\tescenario\tdificultad\torigen\tobra\tórdenes de preparación\treintento\talta inicial\tacceso\tpersonal\t60 min\tproducción\testado\tpartida\tapagado manual\n"
        var stats=[String:[String:Int]]()
        let levels=["Easy","Medium","Hard","Frostbite"]
        var n=0
        for profile in data.profiles.keys.sorted() {
            for level in levels.indices {
                var seed=TestCity()
                let p=data.profiles[profile]![level]
                let endless=["Endurance","Builders","Serenity"].contains(profile)
                seed.start(scenario:endless ? "custom":profile,difficulty:level,mode:p.mode)
                try check(seed.active && seed.difficulty==level && seed.mode==p.mode,p.mode)
                let inherited=["BUILDERS":"El último otoño","TECHHAVEN":"Las Arcas"][p.mode]
                for guid in cards.keys.sorted() {
                    let card=cards[guid]!
                    let selected=card.variant(inherited) ?? card.variant(nil)!
                    for v in card.variants {
                        var city=seed
                        let identity=guid+(v.scenario.isEmpty ? "":"@"+v.scenario)
                        let plan=data.plans[identity]!
                        let automatic=v.scenario==selected.scenario
                        var order=""
                        do {
                            try city.place(id:"u",key:guid,variant:v.scenario,costs:v.costs,street:true)
                            try check(city.units["u"]?.building==true,identity)
                            city.command("u",.cancel)
                            try check(city.units.isEmpty && city.stock==seed.stock,"Cancelación "+identity)
                            order="Reserva y cancelación"
                        } catch {
                            try check(city.units.isEmpty && city.stock==seed.stock,"No cobrar al bloquear "+identity)
                            order="Bloqueada · "+error.localizedDescription
                        }
                        var retryResult=["","Sin reintento"]
                        if order.hasPrefix("Bloqueada") && !p.locks.contains(guid) {
                            retryResult=try retry(seed,data,p,cards,guid,v,plan)
                        }
                        try city.place(id:"u",key:guid,variant:v.scenario,costs:v.costs,street:false,existing:true)
                        if plan.street {try check(city.status("u")=="Sin calle",identity)}
                        city.command("u",.street(true))
                        city.command("u",.power(false))
                        let manual=OriginalRecord.index[identity]?.edges.first{$0[0]=="PlaceActivity" && $0[1]=="Can be turned off"}?[2] != "False"
                        try check(manual ? city.status("u")=="Apagado":city.units["u"]!.power && city.notice.contains("impide"),identity)
                        city.command("u",.power(true))
                        var staffing="Sin puesto identificado"
                        if plan.workforce>0 {
                            let before=city.workers+city.engineers
                            city.command("u",.workers(min(city.workers,plan.workforce)))
                            let open=plan.workforce-city.units["u"]!.staff
                            if open>0 {city.command("u",.engineers(min(city.engineers,open)))}
                            let staff=city.units["u"]!.staff
                            try check(before==staff+city.workers+city.engineers,identity)
                            staffing="\(staff)/\(plan.workforce)"
                        }
                        if let resource=plan.storage.keys.sorted().first {city.command("u",.storage(resource))}
                        city.advance(60)
                        let unit=city.units["u"]!
                        try check(city.minutes==seed.minutes+60 && city.stock.values.allSatisfy{$0>=0},identity)
                        let production=unit.produced.keys.sorted().map{"\($0) \(unit.produced[$0]!)"}.joined(separator:", ")
                        let effect = !production.isEmpty || unit.residents>0 || !unit.reservoir.isEmpty
                        if automatic {
                            stats[identity,default:[:]]["tested",default:0]+=1
                            if effect {stats[identity,default:[:]]["effect",default:0]+=1}
                            if !production.isEmpty {stats[identity,default:[:]]["output",default:0]+=1}
                        }
                        let row=[guid,card.template,v.label,p.mode,levels[level],automatic ? "Selección de perfil":"Variante explícita",
                                 order,retryResult[0],retryResult[1],"VALIDATED",plan.street ? "Sin calle → conectada":"Sin requisito de calle",
                                 staffing,city.status("u"),production,effect ? "PARTIAL":"PENDING","PENDING",
                                 manual ? "Apagado admitido":"Rechazado por PlaceActivity"]
                        table+=row.map{$0.replacingOccurrences(of:"\t",with:" ").replacingOccurrences(of:"\n",with:" ")}.joined(separator:"\t")+"\n"
                        n+=1
                    }
                }
            }
        }
        var lines="GUID\tvariante\tefecto\tevidencia\n"
        for id in stats.keys.sorted() {
            let parts=id.components(separatedBy:"@")
            let fields=stats[id]!
            let count=fields["tested",default:0], effects=fields["effect",default:0], production=fields["output",default:0]
            let variant=parts.count>1 ? parts[1]:"Plantilla base"
            let state=effects>0 ? "PARTIAL":"PENDING"
            lines+="\(parts[0])\t\(variant)\t\(state)\tBanco Swift · \(count) perfiles de alta inicial · \(effects) con ocupación, depósito o salida · \(production) con producción a 60 min\n"
        }
        try check(n==data.plans.count*36 && stats.count==data.plans.count,"Matriz incompleta")
        try table.write(to:output,atomically:true,encoding:.utf8)
        try lines.write(to:summary,atomically:true,encoding:.utf8)
        print("PASS Matriz · \(n) cruces · \(stats.count) variantes")
    }

    static func logic(_ home:String,_ base:String,_ costs:[String:Double]) throws {
        var city=TestCity()
        city.start(scenario:home,supplies:["wood":200,"raw_food":100])
        func program(_ type:String,_ value:Int)->String {
            let item:[String:Any]=["api":1,"version":1,"template":type,"component":"CityTest","interval":5,
                                  "defaults":["value":0],"panel":["title":"Tipo "+type,"lines":["{value}"],
                                  "buttons":[["label":"Pedido","event":"make"]]],
                                  "script":"if event=='tick' then e.value=e.value+\(value) elseif event=='make' and api.change('wood', \(value)) then e.value=e.value+100 end"]
            return String(decoding:try! JSONSerialization.data(withJSONObject:item,options:.sortedKeys),as:UTF8.self)
        }
        func values()->[String] {["A1","A2","B1","B2"].map{city.units[$0]!.lines.first ?? "?"}}
        for type in ["A","B"] {
            for n in 1...2 {
                try city.place(id:type+String(n),key:base,variant:"",costs:costs,street:true,logic:program(type,type=="A" ? 1:2),typeID:type)
            }
        }
        city.advance(90)
        try check(values()==["0","0","0","0"],"Inicio de cuatro lógicas · "+city.notice+" · \(values())")
        city.command("A1",.event("make"))
        city.command("B2",.event("make"))
        city.command("A1",.event("make"))
        try check(values()==["200","0","0","100"] && city.stock["wood"]==124,"Destino A/B/A · \(values())")
        city.advance(60)
        try check(values()==["212","12","24","124"],"Tiempo común · \(values())")
        city.command("A2",.reset)
        city.command("B2",.logic(program("B",3)))
        city.advance(5)
        try check(values()==["213","1","26","3"],"Cambio individual · \(values())")
        city.start(scenario:home)
        try check(city.units.isEmpty && city.minutes==480 && city.stock["wood"]==30,"Reinicio de ciudad")
        print("PASS SDK · 2 tipos × 2 unidades, A/B/A, madera común, reloj sin selección, cambio y reinicio independientes")
    }
}
