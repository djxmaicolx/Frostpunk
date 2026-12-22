import SwiftUI

@MainActor extension ChecksTrial {
    static func areas(_ engine:Engine) throws {
        let s=Studio(engine)
        let data=try TestCityRules.load()
        let plans=data.plans.filter{$0.value.area}
        func check(_ pass:Bool,_ what:String) throws {
            if !pass {throw Problem(what+" · "+s.trialMessage+" · "+s.trial.notice)}
        }
        let phases=plans.filter{($0.value.phase ?? 0)>0}
        try check(phases.count==12 && plans.keys.allSatisfy{!TrialArea.required($0).isEmpty},"Contratos de parcela")
        let autumn=engine.maps.first{$0.id=="0d8ed6c5"}!
        let endless=engine.maps.first{$0.preset==nil && $0.variants!.contains("Builders1")}!
        let home=engine.maps.first{$0.id=="13c36b98"}!
        func start(_ map:City,_ tech:[String],_ level:Int=1) throws {
            s.endTrial()
            var file=MapFile(scene:map.id,sha:map.sha)
            var rules=map.preset ?? InitialRules(scenario:"custom",mode:"Builders")
            rules.supplies=["steam_tools":100,"steel_plates":100,"wooden_materials":100,
                            "wood":200,"steel":200,"steam_cores":10]
            rules.researched=tech
            rules.hour=6
            rules.minute=0
            file.setDesign(MapDesign(rules:rules))
            s.maps=History(file)
            s.trialDifficulty=level
            s.beginTrial()
            try check(s.trial.active && s.trialBindings.isEmpty,"Comienzo en "+map.id)
        }
        func allow(_ plan:TestCityRules.Plan) {
            for gate in plan.gates where gate.test=="unlock" || gate.test=="policy" {
                if let signal=gate.key,!s.trial.known.contains(signal) {s.trial.trigger(signal)}
            }
        }
        func slots(_ key:String)->[TrialArea] {s.freeAreas(TrialArea.required(key))}
        @discardableResult func build(_ key:String,_ area:TrialArea) throws ->String {
            s.trialChoice=key
            s.buildChoice(area.pos)
            guard let o=s.activeObject,s.trialBindings[o.id]==area.id,o.pos==area.pos,o.polar==nil,
                  !area.snapRotation || o.rotation==area.rotation else {
                throw Problem("Enlace "+plans[key]!.template+" · "+area.id+" · "+s.trialMessage)
            }
            return o.id
        }
        // Comprobar el filtrado usado por ambos visores para cada combinación,
        // antes de aplicar las restricciones de la campaña o las tecnologías.
        var seen=Set<String>(), combinations=0
        for map in engine.maps {
            s.maps=History(MapFile(scene:map.id,sha:map.sha))
            for (ix,name) in (map.variants ?? []).enumerated() {
                s.sceneVariants[s.variantKey]=name
                for (id,plan) in plans {
                    let tags=TrialArea.required(id)
                    let matches=slots(id)
                    let exact=TrialArea.index[map.id]!.filter{area in
                        tags.allSatisfy(area.tags.contains) && (area.mask >> ix) & 1 == 1
                    }
                    try check(matches.map(\.id)==exact.map(\.id),"Filtro de parcelas · "+plan.template+" · "+name)
                    if !matches.isEmpty {seen.insert(id)}
                    combinations+=1
                }
            }
        }
        let deferred=plans.filter{$0.value.template.hasPrefix("ReloadingPostUniversal")}.keys
        try check(plans.count==39 && combinations==39*61 && Set(plans.keys).subtracting(seen)==Set(deferred) &&
                  deferred.count==3,"Cobertura de parcelas por variante")
        print("OK · 39 contratos × 61 variantes · solo tres destinos requieren muelle previo")
        s.sceneVariants.removeAll()
        var count=0
        for (map,endlessMode) in [(autumn,false),(endless,true)] {
            for level in 0..<4 {
                try start(map,[],level)
                for (key,plan) in phases.sorted(by:{$0.key<$1.key}) where plan.template.hasSuffix("_Endless")==endlessMode {
                    allow(plan)
                    let available=slots(key)
                    try check(available.count==TestCityGenerator.pieces[key]?.count,"Cantidad de piezas · "+plan.template)
                    let previous=s.trial.stock
                    let ids=try available.map{try build(key,$0)}
                    try check(slots(key).isEmpty && Set(ids).count==available.count,"Sin duplicar el anclaje")
                    s.trialChoice=key
                    let before=s.trial.stock
                    s.buildChoice()
                    try check(s.trial.stock==before && !s.trialMessage.isEmpty,"Rechazo de plaza ocupada")
                    for id in ids {s.order(id,.cancel)}
                    try check(slots(key).count==available.count && s.trial.stock==previous,"Liberación de plaza y coste")
                    count+=1
                }
            }
        }
        try check(count==48,"Fases de generador")
        print("OK · 12 fases × 4 dificultades · posiciones, rotaciones, reserva, coexistencia y cancelación")
        let mine=plans.first{$0.value.template=="CoalMine"}!
        try start(home,[])
        let coal=slots(mine.key)
        try check(coal.count==3,"Tres depósitos de carbón")
        s.trialChoice=mine.key
        s.buildChoice(coal[0].pos)
        try check(s.trialBindings.isEmpty && !s.trialMessage.isEmpty,"Sin investigación no puede consumir la plaza")
        try start(home,mine.value.gates.compactMap{$0.key})
        let unit=try build(mine.key,coal[0])
        try check(slots(mine.key).count==2 && !s.trial.units[unit]!.street,"Sin enlazar por mera cercanía")
        s.order(unit,.cancel)
        try check(slots(mine.key).count==3,"Recuperar depósito")
        print("OK · Vetas de Nuevo hogar · tecnología, conexión y liberación")
        let recharge=plans.filter{$0.value.template.hasPrefix("ReloadingPostUniversal")}.sorted{$0.key<$1.key}
        for level in 1...3 {
            let dock=plans.first{$0.value.template=="DockProper_LVL"+String(level)}!
            let tech=([dock.value]+recharge.map{$0.value}).flatMap{$0.gates.filter{$0.test=="technology"}.compactMap{$0.key}}
            try start(autumn,tech)
            let root=slots(dock.key)[0]
            let id=try build(dock.key,root)
            let type=recharge[level-1]
            allow(type.value)
            try check(slots(type.key).isEmpty,"Muelle en obras sin recarga")
            s.stepTrial(90)
            let available=slots(type.key)
            try check(available.count==level && available.allSatisfy{$0.source==root.source},"Ranuras de muelle nivel "+String(level))
            let station=try build(type.key,available[0])
            s.order(id,.dismantle)
            try check(s.trial.units[id]?.dismantling==false && !s.trialMessage.isEmpty,"Recarga vinculada")
            s.order(station,.cancel)
            try check(slots(type.key).count==level,"Estación retirada")
            s.order(id,.dismantle)
            try check(s.trial.units[id]?.dismantling==true && slots(type.key).isEmpty,"Desmontaje de muelle")
            s.order(id,.cancel)
            try check(slots(type.key).count==level,"Reponer muelle")
        }
        s.endTrial()
        print("OK · Tres niveles de muelle y tres estaciones de recarga · altas y retiradas")
    }
}
