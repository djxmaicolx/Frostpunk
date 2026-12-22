import SwiftUI

@MainActor extension ChecksTrial {
    @discardableResult static func expeditions(_ s:Studio,_ press:(String,Int)throws->Void,
                                                 _ picture:(String)throws->Void) throws ->String {
        let previous=s.maps
        defer {s.endTrial();s.maps=previous}
        let data=try TestCityRules.load()
        guard let key=s.engine.buildings.first(where:{$0.value.template=="Beacon"})?.key,
              let technology=data.plans[key]?.gates.first(where:{$0.test=="technology"})?.key,
              let scouts=TestCity.ExpeditionHost.index[key]?.types.first,
              scouts.crew==["Workers":5],scouts.cost==["wood":40] else {throw Problem("Perfil de Baliza")}
        var file=s.maps.now,design=file.layout
        var setup=s.rules
        setup.supplies=["Wood":100,"Steel":50]
        setup.researched=[technology]
        design.rules=setup
        file.setDesign(design)
        s.maps=History(file)
        let initial=try s.work.contents(s.engine)
        func verify(_ ok:Bool,_ caseName:String)throws {
            if !ok {
                try picture("Bloqueo-Baliza")
                throw Problem("Baliza · "+caseName+" · "+s.trialMessage+" · "+s.trial.notice)
            }
        }
        try press("Iniciar prueba",0)
        let workers=s.trial.workers
        let people=s.trial.people
        s.trialChoice=key
        try press("Construir en hueco libre",0)
        guard let object=s.activeObject else {throw Problem("Selección de Baliza · "+s.trialMessage)}
        let id=object.id
        func unit()->TestCity.Unit {s.trial.units[id]!}
        if unit().needsStreet && !unit().street {try press("Conectar a la red",0)}
        try verify(unit().building && s.trial.stock["wood"]==80 && s.trial.stock["steel"]==15,"Obra a 20 y 35")
        try press("+1 h",0)
        try press("+15 min",0)
        try press("+15 min",0)
        try verify(!unit().building && s.trial.workers==workers && s.player(key,nil,nil,object)?.tab=="EXPEDITION_BUILDING_PANEL","Fin de obra y ruta")
        try press("Formar equipo "+scouts.id,0)
        let teams=unit().expeditions
        try verify(teams.count==1 && teams.first?.key==scouts.id && s.trial.stock["wood"]==40 &&
                   s.trial.workers==workers-5 && s.trial.people==people,"Equipo en la ciudad")
        try picture("Baliza")
        s.selected=nil
        try press("+1 h",0)
        s.selected=id
        try verify(unit().expeditions==teams && s.trial.stock["wood"]==40,"Identidad y precio al volver")
        try press("Liberar equipo "+scouts.id,0)
        try verify(unit().expeditions.isEmpty && s.trial.workers==workers && s.trial.stock["wood"]==80,"Disolución en la ciudad")
        try press("Salir de la prueba",0)
        let after=try s.work.contents(s.engine)
        try verify(initial==after,"Diseño tras el ensayo")
        print("OK Baliza · obra, 80 → 40 → 80 de madera, cinco obreros, una hora con la ficha cerrada y disolución en ciudad")
        return key
    }
}
