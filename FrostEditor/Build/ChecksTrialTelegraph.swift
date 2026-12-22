import SwiftUI

@MainActor extension ChecksTrial {
    @discardableResult static func telegraph(_ s:Studio,_ press:(String,Int)throws->Void,
                                             _ picture:(String)throws->Void) throws ->(String,[String]) {
        let previous=s.maps
        defer {s.endTrial();s.maps=previous}
        let key="52376a5eead13785b84d727cda2cf4d2"
        let map=s.engine.maps.first{$0.id=="0d8ed6c5"}!
        s.maps=History(MapFile(scene:map.id,sha:map.sha))
        let tariffs=TestCity.Telegraph(key:key,difficulty:1)!.options
        let initial=try s.work.contents(s.engine)
        try press("Iniciar prueba",0)
        func check(_ ok:Bool,_ what:String) throws {
            if !ok {
                try picture("Bloqueo-envios")
                throw Problem(what+" · "+s.trialMessage+" · "+s.trial.notice)
            }
        }
        let rules=try TestCityRules.load()
        func enact(_ key:String)throws {
            if s.trial.known.contains(key) {return}
            guard let law=rules.laws[key] else {throw Problem("Falta la ley "+key)}
            for requirement in law.needs {
                if requirement.test=="unlock",let signal=requirement.key,!s.trial.known.contains(signal) {
                    s.trial.trigger(signal)
                }
                if requirement.test=="law",let parent=requirement.key {try enact(parent)}
                if requirement.test=="1",let option=requirement.children?.first,option.test=="law",let parent=option.key {
                    try enact(parent)
                }
            }
            s.stepTrial(s.trial.cooldown)
            s.trial.sign(key)
            try check(s.trial.known.contains(key),"Ley · "+law.title)
        }
        for law in tariffs.compactMap(\.law) {try enact(law)}
        s.trial.trigger("89c51267749b3ea4634cb07fb04258f9")
        s.trialChoice=key
        try press("Construir en hueco libre",0)
        guard let object=s.activeObject else {throw Problem("Oficina · "+s.trialMessage+" · "+s.trial.notice)}
        let id=object.id
        func current()->TestCity.Unit {s.trial.units[id]!}
        if current().needsStreet && !current().street {try press("Conectar a la red",0)}
        try check(current().building && current().street,"Obra de la oficina con calle")
        try press("+1 h",0)
        try press("+15 min",0)
        try press("+15 min",0)
        guard current().telegraph,!current().building,current().support==40,
              let worker=current().shipmentOptions.first(where:{$0.cost==2}),
              let engineer=current().shipmentOptions.first(where:{$0.cost==4}),
              let panel=s.player(key,nil,nil,object),panel.tab=="TAB_RESOURCES_TRANSPORT" else {
            throw Problem("Oficina · "+s.trial.status(id)+" · apoyo "+String(current().support))
        }
        let people=s.trial.people
        let laws=current().shipmentOptions.compactMap(\.law)
        try check(laws.count==2 && laws.allSatisfy{TestCityRules.lawTitles[$0] != nil && s.trial.laws[$0]==TestCityRules.lawTitles[$0]},"Nombres locales de las leyes")
        let session=panel.session
        var controls=[String]()
        for (row,item) in current().shipmentOptions.enumerated() {
            let limit=40/item.cost
            for (action,target) in [("Máx.",limit),("−",limit-1),("−10",max(0,limit-11)),
                                    ("+",max(0,limit-11)+1),("+10",limit),("0",0)] {
                guard let b=TrialTelegraph.control(action,row) else {throw Problem("Falta la fila \(row) · "+action)}
                try press("Pedido "+item.key+" "+action,0)
                try check(session.shipmentBasket==(target>0 ? [item.key:target]:[:]) && current().support==40 &&
                          current().shipmentCount==0 && s.trial.people==people,"Cesta · "+item.title+" · "+action)
                let path=b.path.map(String.init).joined(separator:".")
                controls.append(["TELEGRAPH_STATION",b.name,"OnChangeShipmentQuantityClicked",
                                 item.key+" · "+action+" · cesta \(target), saldo 40 sin confirmar",b.node,path].joined(separator:"\t"))
            }
        }
        try check(controls.count==30,"Seis controles por categoría")
        try press("Pedido "+worker.key+" +",0)
        s.selected=nil
        RunLoop.main.run(until:Date().addingTimeInterval(0.18))
        s.selected=id
        try press("Pedido "+engineer.key+" +",0)
        let basket=[worker.key:1,engineer.key:1]
        try check(session.shipmentBasket==basket && current().shipmentCount==0,"Cesta al reabrir")
        try press("Solicitar envío",0)
        try check(current().support==34 && current().shipmentCount==1 && session.shipmentBasket.isEmpty
                  && current().shipments==basket && s.trial.people==people,"Un pedido y seis puntos, sin acreditar llegada")
        try picture("Oficina")
        s.selected=nil
        let wait=current().supportWait
        try check(wait>0 && wait<=66,"Cadencia de apoyo")
        s.stepTrial(wait-1)
        try check(current().support==34,"Crédito prematuro")
        try press("+1 min",0)
        try check(current().support==35 && current().shipmentCount==1 && s.trial.people==people,"Un punto de apoyo al vencimiento")
        let workers=s.trial.workers,specialists=s.trial.engineers
        s.stepTrial(1452-wait)
        try check(s.trial.transportCount==0 && s.trial.people==people && current().shipments==basket,"Minuto anterior al desembarco")
        try press("+1 min",0)
        s.selected=id
        try check(s.trial.people==people+2 && s.trial.workers==workers+1 && s.trial.engineers==specialists+1 &&
                  s.trial.transportCount==1 && current().station?.delivered==1 && current().shipments.isEmpty,"Desembarco con ficha cerrada")
        try picture("Llegada")
        try press("+1 min",0)
        try check(s.trial.transportCount==1 && s.trial.people==people+2,"Sin doble descarga al volver")
        try press("Salir de la prueba",0)
        let after=try s.work.contents(s.engine)
        try check(after==initial,"La prueba alteró el proyecto")
        print("OK Oficina · 30 botones, 40 → 34 → 35, 1452/1453, dos altas y un solo abono, proyecto intacto")
        return (key,controls)
    }
}
