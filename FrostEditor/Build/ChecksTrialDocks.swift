import SwiftUI

@MainActor extension ChecksTrial {
    static func docks(_ s:Studio,_ press:(String,Int)throws->Void,_ picture:(String)throws->Void)throws ->String {
        let previous=s.maps
        defer {s.endTrial();s.maps=previous}
        let rules=try TestCityRules.load()
        let map=s.engine.maps.first{$0.id=="0d8ed6c5"}!
        var evidence=""
        for level in 1...3 {
            let dock=rules.plans.first{$0.value.template=="DockProper_LVL"+String(level)}!
            var file=MapFile(scene:map.id,sha:map.sha)
            var setup=map.preset!
            setup.researched=dock.value.gates.filter{$0.test=="technology"}.compactMap{$0.key}
            setup.hour=6
            setup.minute=0
            file.setDesign(MapDesign(rules:setup))
            s.maps=History(file)
            let previousContents=try s.work.contents(s.engine)
            func check(_ ok:Bool,_ what:String)throws {
                if !ok {
                    try picture("Bloqueo-muelle")
                    throw Problem("Muelle "+String(level)+" · "+what+" · "+s.trialMessage+" · "+s.trial.notice)
                }
            }
            try press("Iniciar prueba",0)
            for resource in ["wood","steel","steam_cores"] {
                s.trial.supply(resource,(s.trial.capacity[resource] ?? 0)-(s.trial.stock[resource] ?? 0))
            }
            s.trialChoice=dock.key
            try press("Construir en hueco libre",0)
            guard let object=s.activeObject,s.trialBindings[object.id] != nil else {throw Problem("Sin anclaje · "+s.trialMessage)}
            let id=object.id
            func unit()->TestCity.Unit {s.trial.units[id]!}
            s.stepTrial(90)
            try check(!unit().building && unit().confirmsRecipe && unit().recipes.count==3 &&
                      s.player(dock.key,nil,nil,object)?.tab=="RESOURCE_PROCESSING","Producción y pestaña")
            let coal=unit().recipes[0],wood=unit().recipes[1]
            try press("Máx. Obreros",0)
            try check(unit().staff==10 && unit().recipe==coal,"Diez obreros y carbón")
            let count=unit().amount
            try press("Receta "+wood,0)
            try check(unit().recipe==coal && unit().pendingRecipe==wood,"Elección pendiente")
            try press("Aviso de cambio",0)
            try check(unit().recipe==coal && unit().pendingRecipe==wood && unit().recipeWait==0,"Fondo sin efecto")
            try press("Cancelar receta",0)
            try check(unit().recipe==coal && unit().pendingRecipe.isEmpty && unit().amount==count,"Cancelar sin cambio")
            try press("Receta "+wood,0)
            s.selected=nil
            s.stepTrial(1)
            s.showInstance(object)
            try check(unit().pendingRecipe==wood && unit().cycle>0,"Selección pendiente por instancia")
            try press("Confirmar receta",0)
            try check(unit().recipe==wood && unit().pendingRecipe.isEmpty && unit().recipeWait==360 && unit().cycle==0,
                      "Confirmación con demora")
            if level==1 {try picture("Cambio-muelle")}
            s.selected=nil
            s.stepTrial(359)
            try check(unit().recipeWait==1 && unit().produced.isEmpty,"Minuto 359")
            s.stepTrial(60)
            try check(unit().recipeWait==0 && unit().produced.isEmpty,"Minuto 419")
            s.stepTrial(1)
            let n=[16,42,69][level-1]
            try check(unit().produced==["pile_wood":n] && s.trial.heaps[id+"-wood"]?.remaining==n,
                      "Pila de madera tras 360 + 60 min · "+s.trial.status(id))
            try press("Salir de la prueba",0)
            let after=try s.work.contents(s.engine)
            try check(after==previousContents,"Proyecto intacto")
            evidence+=dock.key+"\tPlantilla base\tPARTIAL\tMapa · Muelle \(level), elegir madera, fondo sin efecto, cancelar, confirmar y producir \(n) de madera en pila a los 360 + 60 min\n"
            print("OK Muelle",level,"· cancelar y confirmar · 359/419/420 · madera en pila",n)
        }
        return evidence
    }
}
