import Foundation

extension TestCityChecks {
    static func custodyTrials(_ cards:[String:BuildingSource],_ rules:TestCityRules)throws ->[String:String] {
        typealias C=TestCity.Custody
        let autumn=rules.profiles.first{$0.value.first?.mode=="BUILDERS"}!.key
        var city=TestCity()
        func place(_ id:String,_ identity:String,_ x:Double=0)throws {
            let parts=identity.components(separatedBy:"@")
            try city.place(id:id,key:parts[0],variant:parts.count==1 ? "":parts[1],costs:[:],
                           street:true,existing:true,position:[x,0])
        }
        try check(C.coverage && C.places==25 && C.medical.count==2,"Reglas de custodia y asistencia")
        try check(C.toggles[C.colony]?.modifier==C.rationing && C.toggles[C.tower]?.modifier==C.power &&
                  C.safety && C.kitchenPlaces,"Habilidades y cuatro eventos de seguridad")
        city.start(scenario:autumn,researched:[C.law])
        try place("guard",C.post)
        try place("a",C.colony,42)
        try place("tower",C.tower)
        city.command("guard",.engineers(1))
        city.command("a",.custody(true))
        city.command("tower",.custody(true))
        try check(city.units["a"]!.guarded && !city.units.values.contains{$0.custodyOn},"Leyes ausentes")
        let office=rules.shipment.station
        try place("office",office)
        let option=city.units["office"]!.shipmentOptions[2]
        city.start(scenario:autumn,researched:[C.law,C.health,C.servitude]+[option.law].compactMap{$0})
        try place("office",office)
        city.command("office",.shipment([option.key:26]))
        city.advance(1452)
        try check(city.convicts==0 && city.shipments.count==1,"Sin ingreso anticipado de presos")
        city.advance(1)
        let workers=city.workers
        try check(city.convicts==26 && city.freeConvicts==26 && city.transportCount==1,"Llegada de 26 presos")
        try place("guard",C.post)
        try place("a",C.colony,42)
        try place("b",C.colony,43)
        try place("c",C.colony,15)
        try place("tower",C.tower)
        try place("work",C.kitchen,20)
        try place("other",C.kitchen,30)
        for id in C.medical {try place(id,id)}
        city.command("guard",.workers(1))
        city.command("work",.convictCrew(1))
        try check(city.workers==workers && city.freeConvicts==26 && city.beds==0,"Sin ingeniero no hay cobertura")
        city.command("guard",.engineers(1))
        try check(city.units["a"]!.residents==25 && city.units["b"]!.residents==0 &&
                  city.units["c"]!.residents==1 && city.beds==50,"Cobertura a 42 y 43 m y reparto de 26")
        city.command("guard",.power(false))
        try check(city.beds==0 && city.units["a"]!.residents==0,"Pérdida de cobertura")
        city.command("guard",.power(true))
        for id in ["a","tower"] {
            city.command(id,.power(false))
            try check(city.units[id]!.power,"Sin apagado manual")
        }
        city.command("a",.custody(true))
        try check(Set(city.units.values.filter{$0.medicalRestriction}.map(\.id))==C.medical,"Dos receptores médicos")
        city.command("c",.custody(true))
        city.command("a",.custody(false))
        try check(city.units.values.filter{$0.medicalRestriction}.count==2,"La segunda instancia conserva el efecto")
        city.command("c",.custody(false))
        try check(!city.units.values.contains{$0.medicalRestriction},"Retirada sanitaria")
        city.command("work",.convictCrew(6))
        try check(city.freeConvicts==26,"Rechazo sobre el cupo")
        city.command("work",.convictCrew(5))
        city.command("work",.workers(1))
        city.command("other",.convictCrew(1))
        city.command("other",.workers(1))
        city.command("tower",.custody(true))
        func safety(_ id:String)->Int {city.units[id]!.safetyChange}
        try check(city.workers==workers-1 && city.freeConvicts==20 && safety("work")==0,"Reservas independientes")
        city.advance(1)
        try check(safety("work")==(-3) && safety("other")==0,"Presos frente a dotación mixta")
        city.command("other",.workers(0))
        city.advance(1)
        try check(safety("other")==(-3) && safety("work")==(-3),"Cambio de plantilla y límite de una aplicación")
        city.command("other",.workers(1))
        city.advance(1)
        try check(safety("other")==0 && safety("work")==(-3),"Retirada local al mezclar")
        city.command("tower",.custody(false))
        city.advance(1)
        try check(safety("work")==0 && city.units["work"]!.crew==5,"Retirada global")
        city.command("work",.convictCrew(0))
        city.command("other",.convictCrew(0))
        try check(city.freeConvicts==26,"Liberar las dos dotaciones")
        var evidence=[C.colony:"26 presos recibidos por telégrafo, 25 + 1 alojados en dos colonias, ley y conmutación sanitaria en dos instancias",
            C.post:"Ingeniero, alcance 42 m dentro y 43 m fuera, pérdida y recuperación de plazas al apagar y encender",
            C.tower:"Ley y conmutación, seguridad −3 en dotación solo de presos, 0 mixta, retirada local y global al siguiente minuto",
            C.kitchen:"Cupo base de cinco, dos cocinas, reservas independientes y cambio de seguridad del Panopticón con dotación manual"]
        for id in C.medical {evidence[id]="Alta y retirada de b70b1c60 desde dos colonias, sin atribuir resultado clínico"}
        print("PASS Custodia · \(evidence.count) variantes · 26 presos, dos colonias, dos centros médicos y dos dotaciones")
        return evidence
    }
}
