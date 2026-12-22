import SwiftUI

@MainActor extension ChecksTrial {
    static func chain(_ s:Studio,_ press:(String,Int)throws->Void) throws {
        let previous=s.maps
        defer {s.endTrial();s.maps=previous}
        let data=try TestCityRules.load()
        let farm=s.engine.buildings.first{$0.value.template=="FoodPlantation"}!.key
        let kitchen=s.engine.buildings.first{$0.value.template=="FoodProcessing"}!.key
        guard let demand=data.plans[farm]?.gates.first,
              let tech=demand.key ?? demand.children?.first?.key else {throw Problem("Falta el requisito de Invernadero")}
        var file=s.maps.now,design=file.layout
        var setup=s.rules
        setup.supplies=["wood":200,"steam_cores":1,"raw_food":0]
        setup.researched=[tech]
        design.rules=setup
        file.setDesign(design)
        s.maps=History(file)
        try press("Iniciar prueba",0)
        var ids=[String]()
        for key in [farm,kitchen] {
            s.selected=nil
            s.trialChoice=key
            try press("Construir en hueco libre",0)
            guard let id=s.activeObject?.id else {throw Problem("Cadena · "+s.trialMessage)}
            ids.append(id)
        }
        try press("+1 h",0)
        try press("+15 min",0)
        try press("+15 min",0)
        for id in ids {
            s.selected=id
            try press("Máx.",0)
        }
        s.selected=nil
        try press("+1 h",0)
        guard s.trial.units[ids[0]]?.produced["raw_food"]==3,
              s.trial.stock["food_rations"]==4,s.trial.stock["raw_food"]==1 else {
            throw Problem("Cadena · "+ids.map{s.trial.status($0)}.joined(separator:" · ")+" · "+s.trial.stock.description)
        }
        print("OK Invernadero → Comedor · 3 crudos, 4 raciones y 1 restante con fichas cerradas.")
    }
}
