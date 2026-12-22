import SwiftUI

@MainActor extension ChecksTrial {
    static func community(_ s:Studio,_ press:(String,Int)throws->Void,_ picture:(String)throws->Void)throws {
        let previous=s.maps
        defer {s.endTrial();s.maps=previous}
        let data=try TestCityRules.load()
        guard let map=s.engine.maps.first(where:{$0.id=="0d8ed6c5"}),
              let key=s.engine.buildings.first(where:{$0.value.template=="Morgue"})?.key,
              let law=data.plans[key]?.gates.first(where:{$0.test=="law"})?.key else {
            throw Problem("Falta el perfil de la morgue")
        }
        s.maps=History(MapFile(scene:map.id,sha:map.sha))
        var file=s.maps.now,design=file.layout,setup=s.rules
        setup.supplies=["Wood":30]
        design.rules=setup
        file.setDesign(design)
        s.maps=History(file)
        let before=try s.work.contents(s.engine)
        func check(_ ok:Bool,_ what:String)throws {
            if !ok {
                try picture("Bloqueo-comunidad")
                throw Problem(what+" · "+s.trialMessage+" · "+s.trial.notice)
            }
        }
        try press("Iniciar prueba",0)
        s.trial.sign(law)
        try check(s.trial.known.contains(law),"Ley de la morgue")
        let pop=s.trial.people,workers=s.trial.workers
        s.trialChoice=key
        try press("Construir en hueco libre",0)
        guard let object=s.activeObject,let unit=s.trial.units[object.id] else {throw Problem("Morgue · "+s.trialMessage)}
        if unit.needsStreet && !unit.street {try press("Conectar a la red",0)}
        try press("+1 h",0)
        try press("+15 min",0)
        try press("+15 min",0)
        let id=object.id
        try check(s.trial.units[id]?.building==false && s.trial.stock["wood"]==20 && s.trial.workers==workers,"Fin de obra de la morgue")
        try press("Página 1",0)
        try check(s.player(key,nil,nil,object)?.tab=="MORGUE_PANEL","Tabla de la morgue")
        for _ in 1...2 {
            try press("Baja de prueba",0)
            try press("Trasladar baja",0)
        }
        try check(s.trial.people==pop-2 && s.trial.workers==workers-2 && s.trial.stock["bodies"]==2 &&
                  s.trial.community.buried[id]?.map(\.id)==[1,2],"Dos traslados sin duplicados")
        try press("Página 0",0)
        try check(s.player(key,nil,nil,object)?.tab=="REMOVE_BODIES_PANEL","Retirada de la morgue")
        for (step,amount) in [("máximo",2),("menos",1),("0",0),("más",1)] {
            try press("Retirada "+step,0)
            try check(TrialCommunity.removalSelection==amount,"Cantidad de retirada · "+step)
        }
        try check(s.trial.stock["wood"]==20 && s.trial.stock["bodies"]==2,"Sin cobro al elegir")
        try picture("Morgue")
        try press("Retirar cuerpos",0)
        try check(s.trial.stock["wood"]==15 && s.trial.stock["bodies"]==1 &&
                  s.trial.community.buried[id]?.map(\.id)==[2] && s.trial.people==pop-2,"Retirar un cuerpo a cinco de madera")
        try press("Salir de la prueba",0)
        let after=try s.work.contents(s.engine)
        try check(before==after && s.trial.community.buried.isEmpty,"Conservación del proyecto")
        print("OK Morgue · obra 90 min, dos bajas manuales, registro y retirada de la primera, madera 30 → 20 → 15")
    }
}
