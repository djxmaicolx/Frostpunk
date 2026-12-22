import SwiftUI

@MainActor extension ChecksTrial {
    static func custody(_ s:Studio,_ press:(String,Int)throws->Void,_ picture:(String)throws->Void)throws {
        typealias C=TestCity.Custody
        let previous=s.maps
        defer {s.endTrial();s.maps=previous}
        let data=try TestCityRules.load()
        let map=s.engine.maps.first{$0.id=="0d8ed6c5"}!
        s.maps=History(MapFile(scene:map.id,sha:map.sha))
        let before=try s.work.contents(s.engine)
        func check(_ ok:Bool,_ what:String)throws {
            if !ok {
                try picture("Bloqueo-custodia")
                throw Problem(what+" · "+s.trialMessage+" · "+s.trial.notice)
            }
        }
        try press("Iniciar prueba",0)
        var applying=Set<String>()
        func enact(_ key:String)throws {
            guard !s.trial.known.contains(key) else {return}
            guard applying.insert(key).inserted,let law=data.laws[key] else {throw Problem("Cadena de leyes · "+key)}
            for requirement in law.needs {
                if requirement.test=="unlock",let signal=requirement.key,!s.trial.known.contains(signal) {s.trial.trigger(signal)}
                if requirement.test=="law",let parent=requirement.key {try enact(parent)}
                if requirement.test=="1",let option=requirement.children?.first,option.test=="law",let parent=option.key {
                    try enact(parent)
                }
            }
            s.stepTrial(s.trial.cooldown)
            s.trial.sign(key)
            try check(s.trial.known.contains(key),"Ley · "+law.title)
        }
        try enact(C.health)
        try enact(C.servitude)
        if s.trial.minutes%1440 != 480 {s.stepTrial((1920-s.trial.minutes%1440)%1440)}
        func fund() {
            for resource in ["wood","steel"] {
                s.trial.supply(resource,(s.trial.capacity[resource] ?? 0)-(s.trial.stock[resource] ?? 0))
            }
        }
        func build(_ key:String,_ tab:String?=nil)throws ->String {
            fund()
            s.selected=nil
            s.trialChoice=key
            try press("Construir en hueco libre",0)
            guard let object=s.activeObject,let unit=s.trial.units[object.id],unit.key==key else {
                throw Problem("Falta obra · "+key+" · "+s.trialMessage+" · "+s.trial.notice)
            }
            if unit.needsStreet && !unit.street {try press("Conectar a la red",0)}
            s.stepTrial(Int(ceil(unit.duration)))
            try check(s.trial.units[object.id]?.building==false,"Fin de obra · "+key)
            if let tab {
                try check(s.player(key,nil,nil,object)?.tab==tab,"Pestaña · "+tab)
                try picture(tab)
            }
            return object.id
        }
        let post=try build(C.post)
        s.order(post,.engineers(1))
        let colony=try build(C.colony,"CONVICTS")
        try check(s.trial.units[colony]!.guarded,"Puesto activo y colonia dentro del radio")
        try press(C.toggles[C.colony]!.title,0)
        try check(s.trial.units[colony]!.custodyOn,"Activación sanitaria")
        let tower=try build(C.tower,"PANOPTICON_DETAILS")
        try press(C.toggles[C.tower]!.title,0)
        try check(s.trial.units[tower]!.custodyOn && s.trial.units[colony]!.custodyOn,"Dos efectos independientes")
        try press(C.toggles[C.tower]!.title,0)
        try check(!s.trial.units[tower]!.custodyOn && s.trial.units[colony]!.custodyOn,"Retirada en Panopticón")
        fund()
        let stock=s.trial.stock
        s.selected=nil
        s.trialChoice=C.tower
        try press("Construir en hueco libre",0)
        try check(s.trial.units.values.filter{$0.key==C.tower}.count==1 && s.trial.stock==stock &&
                  !s.trialMessage.isEmpty,"No construir un segundo Panopticón")
        s.trialChoice=""
        s.showInstance(s.trialLayout.objects.first{$0.id==colony}!)
        try press(C.toggles[C.colony]!.title,0)
        try check(!s.trial.units[colony]!.custodyOn,"Retirada sanitaria en la primera instancia")
        try press("Salir de la prueba",0)
        let after=try s.work.contents(s.engine)
        try check(before==after && s.trial.units.isEmpty,"Conservar el proyecto")
        print("OK Custodia · puesto, colonia, Panopticón, dos leyes, dos conmutaciones independientes y límite")
    }
}
