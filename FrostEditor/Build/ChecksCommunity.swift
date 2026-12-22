import Foundation

extension TestCityChecks {
    static func communityTrials(_ cards:[String:BuildingSource],_ rules:TestCityRules)throws ->[String:String] {
        typealias Community=TestCity.Community
        typealias Cell=Community.Cell
        var evidence=[String:String]()
        func record(_ key:String,_ text:String) {
            evidence[key]=[evidence[key],text].compactMap{$0}.joined(separator:" · ")
        }
        let home=rules.profiles.first{$0.value.first?.mode=="DEFAULT"}!.key
        let autumn=rules.profiles.first{$0.value.first?.mode=="BUILDERS"}!.key
        func key(_ name:String)->String {cards.first{$0.value.template==name}!.key}
        func seed(_ scenario:String,_ known:[String]=[],_ level:Int=1)->TestCity {
            var city=TestCity()
            city.start(scenario:scenario,difficulty:level,supplies:["wood":5,"steel":5],researched:known)
            return city
        }
        func place(_ city:inout TestCity,_ guid:String,_ id:String,_ x:Double=0,_ street:Bool=true)throws {
            try city.place(id:id,key:guid,variant:"",costs:cards[guid]!.variant(nil)!.costs,street:street,existing:true,position:[x,0])
        }
        let tent=key("Tent")
        let cemetery=cards.keys.filter{cards[$0]?.components.contains("BurialPlace")==true}.sorted()
        try check(cemetery.count==4,"Variantes de sepultura")
        for guid in cemetery {
            guard let rule=Community.burials[guid] else {throw Problem("Perfil funerario · "+guid)}
            let name=cards[guid]!.template
            let builders=cards[guid]!.locked.contains("Un nuevo hogar")
            let profile=builders ? autumn:home
            let mode=builders ? "El último otoño":"Un nuevo hogar"
            let laws=[rule.ceremony,rule.alternative].compactMap{$0}
            try check(rules.profiles[profile]![1].locks.contains(guid)==false,"Variante ajena al perfil")
            if let law=rule.ceremony {
                try check(OriginalRecord.index[law]?.name.hasPrefix("Builders")==builders,"Identidad de la ley de ceremonia")
            }
            try check(rule.showTable==(name != "SnowPit") && !rule.showDisposed &&
                      (rule.ceremony != nil)==(name=="Cemetery"),"Tabla y ley · "+guid)
            for enabled in [false,true] {
                var city=seed(profile,enabled ? laws:[])
                try place(&city,guid,"a",0,false)
                try place(&city,tent,"b",15)
                let population=city.people,workers=city.workers
                city.command("a",.community(.loss))
                try check(city.people==population && city.community.waiting.isEmpty,"No hay acceso · "+guid)
                city.command("a",.street(true))
                city.command("a",.community(.loss))
                city.command("b",.community(.bury(1)))
                try check(city.community.waiting.count==1 && city.people==population-1 && city.workers==workers-1,
                          "Una sola baja y rechazo fuera de destino · "+guid)
                city.command("a",.community(.bury(1)))
                city.command("a",.community(.bury(1)))
                let records=city.community.buried["a"] ?? []
                try check(records.count==1 && records[0].id==1 && records[0].ceremony==(enabled ? rule.ceremony:nil) &&
                          city.community.waiting.isEmpty && city.people==population-1,"Traslado, duplicado y ceremonia · "+guid)
                if name=="Morgue" {
                    try check(city.stock["bodies"]==1,"Depósito en la morgue")
                    city.command("a",.community(.loss))
                    city.command("a",.community(.bury(2)))
                    let before=city.stock
                    for n in [0,-1,2,3] {city.command("a",.community(.removeBodies(n)))}
                    try check(before==city.stock && before["bodies"]==2,"Rechazo por cantidad y fondos")
                    city.command("a",.community(.removeBodies(1)))
                    try check(city.stock["bodies"]==1 && city.community.buried["a"]?.map(\.id)==[2] &&
                              city.stock["wood"]==(enabled ? 5:0) && city.stock["steel"]==(enabled ? 0:5),
                              "Orden y tarifa de retirada · "+city.notice)
                } else {
                    city.command("a",.community(.removeBodies(1)))
                    try check(city.stock["bodies"]==0 && city.community.buried["a"]?.count==1,"Sin retirada de morgue · "+guid)
                }
                city.start(scenario:profile)
                try check(city.community.buried.isEmpty && city.community.waiting.isEmpty,"Reinicio · "+guid)
            }
            let detail=rule.ceremony.map{"ley de ceremonia \($0) antes y después"} ??
                (name=="Morgue" ? "retirada FIFO a 5 de madera o acero, rechazo sin fondos":"tabla y contador de retirados ocultos")
            record(guid,mode+" · baja manual −1, traslado único, "+detail)
        }

        let visitorIDs=cards.keys.filter{cards[$0]?.components.contains("VisitorStatistics")==true}.sorted()
        try check(visitorIDs.count==3,"Variantes con visitas")
        for guid in visitorIDs {
            guard let visits=Community.visits[guid] else {throw Problem("Actividad sin duración · "+guid)}
            let days=cards[guid]!.template=="PublicHouse" ? 5:4
            var city=seed(home)
            try place(&city,guid,"a")
            try place(&city,guid,"b",24)
            func recent(_ id:String="a")->[Int:Int] {city.community.recent(id,city.minutes)}
            func visit(_ citizen:Int) {city.command("a",.community(.visit(citizen,visits.activity)))}
            city.command("a",.community(.visit(1,"otra")))
            visit(0)
            visit(city.people+1)
            try check(recent().isEmpty,"Actividad o visitante incompatible · "+guid)
            visit(1)
            visit(2)
            let first=city.minutes+days*1440
            city.advance(9)
            visit(1)
            try check(recent()==[1:first+9,2:first] && recent("b").isEmpty,"Renovar visita una vez · "+guid)
            city.advance(first-city.minutes-1)
            try check(recent().count==2,"Visita vigente un minuto antes")
            city.advance(1)
            try check(recent()==[1:first+9],"Vencimiento de visita · "+guid)
            city.advance(9)
            try check(recent().isEmpty,"Caducidad tras renovar · "+guid)
            record(guid,"Un nuevo hogar · dos visitas manuales, renovación a 9 min y caducidad individual a \(days) días")
        }

        let paths=cards.keys.filter{cards[$0]?.components.contains("WalkingSquare")==true}.sorted()
        try check(paths.count==14 && rules.gridSize==1,"Variantes y celda de paseo")
        for guid in paths {
            guard let row=OriginalRecord.index[guid],let rule=Community.Walk(row:row,grid:rules.gridSize) else {
                throw Problem("Falta anillo de paseo · "+guid)
            }
            let title=cards[guid]!.template
            let council=title=="C_CouncilSquare"
            let profile=council ? autumn:"Endurance"
            try check(rule.square==council && rule.inner==(council ? 2:title.hasPrefix("CitySquare") ? 0:1) &&
                      rule.outer==(council || title.hasPrefix("CitySquare") ? 11:2),"Geometría de paseo · "+guid)
            let border=Cell(x:rule.outer,z:0),next=Cell(x:rule.outer,z:1)
            let corner=Cell(x:rule.outer,z:rule.outer)
            try check(rule.cells.contains(corner)==council && rule.cells.contains(Cell(x:0,z:0))==(rule.inner==0),"Esquinas y centro")
            var city=seed(profile)
            try place(&city,guid,"a")
            try place(&city,guid,"b",50)
            try place(&city,tent,"bloqueo",-Double(rule.outer))
            func walk(_ cell:Cell) {city.command("a",.community(.walk(1,cell)))}
            walk(Cell(x:rule.outer+1,z:0))
            walk(Cell(x:-rule.outer,z:0))
            try check(city.community.walkers.isEmpty,"Borde exterior y centro obstruido · "+guid)
            walk(border)
            try check(city.community.walkers[1]?.cell==border,"Entrada al paseo · "+guid)
            walk(Cell(x:0,z:rule.outer))
            city.command("b",.community(.leave(1)))
            try check(city.community.walkers[1]?.cell==border,"Salto y salida de otra instancia · "+guid)
            walk(next)
            try check(city.community.walkers[1]?.cell==next,"Paso adyacente · "+guid)
            city.command("a",.community(.leave(1)))
            try check(city.community.walkers.isEmpty,"Salida del paseo · "+guid)
            record(guid,(council ? "El último otoño":"Infinito Resistencia")+" · paseo manual, " +
                   (rule.square ? "cuadrado":"círculo")+" \(rule.inner)–\(rule.outer), entrada, paso, bloqueo central, salida")
        }

        let archive=key("Monument")
        var museum=seed("Endurance")
        try place(&museum,archive,"archivo")
        try place(&museum,tent,"vecino",30)
        let items=Community.artifacts.keys.sorted()
        try check(items.count==17,"Catálogo de reliquias")
        museum.command("vecino",.community(.retrieve(items[0],"0")))
        museum.command("archivo",.community(.retrieve(archive,"0")))
        try check(museum.community.collection.isEmpty,"Identidad de reliquia y destino")
        let first=museum.minutes
        for (i,key) in items.enumerated() {
            museum.command("archivo",.community(.retrieve(key,String(i))))
            museum.command("archivo",.community(.retrieve(key,String(i))))
        }
        try check(museum.community.collection.count==17 && museum.community.collection.values.allSatisfy{$0.count==1},
                  "Rechazo del mismo envío")
        museum.advance(15)
        museum.command("archivo",.community(.retrieve(items[0],"otra")))
        try check(museum.community.collection[items[0]]?.count==2 && museum.community.collection[items[0]]?.found==first,
                  "Dos copias y fecha original")
        record(archive,"Infinito Resistencia · 17 reliquias, entregas manuales únicas y otra copia con fecha inicial")
        try areaTrials(cards,rules,record)
        try bridgeTrials(cards,rules,record)
        print("PASS Comunidad · \(evidence.count) variantes · \(cemetery.count) recintos, \(visitorIDs.count) actividades, \(paths.count) paseos, archivo, pasivos y puente")
        return evidence
    }

    private static func bridgeTrials(_ cards:[String:BuildingSource],_ rules:TestCityRules,_ record:(String,String)->Void)throws {
        typealias Link=TestCity.Community.BridgeLink
        struct Site:Decodable {
            let id:String
            let mask:UInt32
            let pos:[Double]
            let tags:[String]
            let bridge:Link?
        }
        func read<T:Decodable>(_ name:String)throws ->T {
            let url=EditorRuntime.cache.appendingPathComponent(name+".json")
            return try JSONDecoder().decode(T.self,from:Data(contentsOf:url))
        }
        let maps:[City]=try read("Maps"),grids:Construction=try read("Construction")
        let areas:[String:[Site]]=try read("TrialAreas")
        let matches=areas.mapValues{$0.filter{$0.bridge != nil}}.filter{!$0.value.isEmpty}
        guard matches.count==1,let (mapID,sites)=matches.first,let map=maps.first(where:{$0.id==mapID}),
              let bridge=cards.first(where:{$0.value.template=="Bridge"})?.key,
              let tag=OriginalRecord.index[bridge]?.edges.first(where:{$0[1]=="Required placement tags"})?[2],
              let signal=rules.plans[bridge]?.gates.first(where:{$0.test=="unlock"})?.key,
              let costs=cards[bridge]?.variant(nil)?.costs,let tent=cards.first(where:{$0.value.template=="Tent"})?.value.models.first
        else {throw Problem("Falta el perfil del puente")}
        try check(map.variants?.count==8 && sites.count==16 && Set(sites.map{$0.bridge!.zone}).count==16 &&
                  sites.allSatisfy{$0.mask & 255 == 255 && $0.tags==[tag]},"Parcelas del puente por variante")
        let file=MapFile(scene:map.id,sha:map.sha)
        let initial=Polar(grids,map,file,"Endurance")
        var base=TestCity()
        base.start(scenario:"Endurance",supplies:["wood":200,"steel":150])
        do {try base.place(id:"a",key:bridge,variant:"",costs:costs,street:false,area:true)} catch {}
        try check(base.units.isEmpty && base.stock["wood"]==200,"Señal previa al puente")
        base.trigger(signal)
        do {try base.place(id:"a",key:bridge,variant:"",costs:costs,street:false)} catch {}
        try check(base.known.contains(signal) && base.units.isEmpty && base.stock["steel"]==150,"Sin parcela no hay puente")
        base.terrain(center:initial.center,zones:initial.zones,markers:map.activePoints("Var1"),moves:[:],objects:[])
        for site in sites {
            let link=site.bridge!,id=site.id
            guard let idx=map.info.zones.firstIndex(where:{$0.id==link.zone}),idx>0 else {throw Problem("Bloqueo de "+link.slot)}
            var city=base,design=file.layout
            try city.place(id:id,key:bridge,variant:"",costs:costs,street:false,position:site.pos,area:true)
            func release(_ candidate:Link)->Bool {
                city.releaseBridge(id,candidate,city:map,layout:&design)
            }
            city.advance(299)
            try check(!release(link) && design.zones==nil && city.stock["wood"]==0 && city.stock["steel"]==0,"Obra · "+link.slot)
            city.advance(1)
            let wrong=Link(slot:link.slot,bounds:link.bounds+"?",zone:link.zone)
            try check(!release(wrong) && city.community.bridgeFlags.isEmpty,"Destino ajeno · "+link.slot)
            design.zones=map.rings
            design.zones![idx][0][0]+=1
            try check(!release(link) && city.community.bridgeFlags.isEmpty,"Conservar un bloqueo editado · "+link.slot)
            design.zones=nil
            let flag=link.slot.replacingOccurrences(of:"BridgeSlot_",with:"Bridge_")
            try check(release(link) && !release(link) && city.community.bridgeFlags==[flag:id],"Activación única · "+link.slot)
            if link.slot=="BridgeSlot_W1" {
                let newly=city.heaps.values.filter{$0.manual && base.heaps[$0.id]?.manual==false}
                guard newly.count==5,let pile=newly.first(where:{$0.key=="coal" && $0.distance==181}) else {
                    throw Problem("Fosas Var1 · accesos desde el puente oeste")
                }
                var closed=base
                closed.collect(pile.id,15)
                try check(closed.heaps[pile.id]?.workers==0 && closed.heaps[pile.id]?.distance == -1 &&
                          closed.heaps[pile.id]?.remaining==pile.remaining,"Pila aislada antes de la apertura")
                city.collect(pile.id,15)
                try check(city.heaps[pile.id]?.workers==15,"Asignación en la otra orilla · "+city.notice)
                for _ in 0..<60 where city.inTransit["coal",default:0]==0 {city.advance(1)}
                city.collect(pile.id,0)
                try check(city.inTransit["coal"]==1 && city.heaps[pile.id]?.remaining==pile.remaining-1,"Salida única del carbón")
                city.advance(120)
                try check(city.inTransit["coal"]==1 && city.stock["coal"]==0,"Aún en viaje a los 120 min")
                city.advance(1)
                try check(city.inTransit["coal"]==0 && city.stock["coal"]==1,"Entrega a los 121 min")
            }
            var expected=map.rings
            let ring=expected.remove(at:idx)
            try check(design.zones==expected && file.layout.zones==nil,"Solo desaparece el bloqueo de "+link.slot)
            city.command(id,.dismantle)
            try check(city.units[id]?.dismantling==false && city.notice.contains("Desmontaje"),"Puente permanente · "+link.slot)
            var copy=file
            copy.setDesign(design)
            let opened=Polar(grids,map,copy,"Endurance")
            let center=(0...1).map{i in ring.reduce(0.0){$0+$1[i]}/Double(ring.count)}
            let probes=[center]+ring.map{[($0[0]+center[0])/2,($0[1]+center[1])/2]}
            let accepted=probes.contains { point in
                let object=Placed(asset:tent.key,name:"Tienda",pos:point,footprint:[-1,-1,1,1])
                guard let result=try? opened.snap(object,turn:0) else {return false}
                return initial.conflict(result)=="Bloqueo de construcción" && opened.conflict(result)==nil
            }
            try check(accepted,"Falta sector antes bloqueado y ahora utilizable · "+link.slot)
        }
        record(bridge,"Fosas · señal manual, parcela, 200 madera y 150 acero, 299/300 min, 16 bloqueos con ajuste de tienda y rechazo de desmontaje, W1 Var1 con carbón a 181 m estimados y entrega a 121 min")
    }

    private static func areaTrials(_ cards:[String:BuildingSource],_ rules:TestCityRules,_ record:(String,String)->Void)throws {
        let home=rules.profiles.first{$0.value.first?.mode=="DEFAULT"}!.key
        let autumn=rules.profiles.first{$0.value.first?.mode=="BUILDERS"}!.key
        let variants=cards.keys.filter{["Temple","HouseOfPrayer","FightClube","C_CouncilSquare","C_ExecutionPlatform","C_Agitator"].contains(cards[$0]!.template)}
        try check(variants.count==7,"Pasivos de culto, trabajo y club")
        for guid in variants.sorted() {
            let name=cards[guid]!.template
            let local=OriginalRecord.index[guid]!.name
            let workers=name.hasPrefix("C_")
            let builders=workers || local=="Capilla"
            let recipient=cards.first{$0.value.template==(workers ? "PipeFoundry":"Tent")}!.key
            let limit:Double=["Temple":35.0,"FightClube":28.0,"C_CouncilSquare":43.0,"C_Agitator":38.0,
                       "C_ExecutionPlatform":43.0][name] ?? (builders ? 35:38)
            for (i,multiplier) in [Float(1.15),1,0.85,0.85].enumerated() {
                var city=TestCity()
                city.start(scenario:builders ? autumn:home,difficulty:i)
                for (id,key,x) in [("a",guid,0.0),("b",guid,0.0),("in",recipient,limit-1),("edge",recipient,limit),
                                   ("out",recipient,limit+100),("other",cards.first{$0.value.template==(workers ? "Tent":"PipeFoundry")}!.key,5.0)] {
                    try city.place(id:id,key:key,variant:"",costs:cards[key]!.variant(nil)!.costs,street:true,existing:true,position:[x,0])
                }
                let near=city.socialImpact("in"),edge=city.socialImpact("edge"),far=city.socialImpact("out")
                try check(city.socialImpact("other").sources.isEmpty,"Categoría incompatible · "+guid)
                let global=name=="Temple" || name=="C_ExecutionPlatform"
                try check(edge.sources==far.sources && far.sources.count==(global ? 1:0),"Límite estricto y global · "+guid)
                switch name {
                case "Temple","HouseOfPrayer":
                    let bonus:Float=local=="Capilla" ? 0.0001:0.1
                    try check(near.hope==bonus*multiplier*(global ? 2:1) && far.hope==(global ? bonus*multiplier:0),
                              "Esperanza por residente · "+local+" · \(near.hope) nivel \(i)")
                case "FightClube":
                    try check(near.discontent == -0.1*multiplier && far.discontent==0,"Descontento por hogar · \(near.discontent)")
                case "C_CouncilSquare","C_ExecutionPlatform":
                    try check(near.strike==(global ? -6 : -1) && far.strike==(global ? -6:0),"Huelga · "+guid)
                case "C_Agitator":try check(near.agitator && !far.agitator,"Estado de trabajo · "+guid)
                default:throw Problem("Fuente inesperada")
                }
                city.command("a",.street(false))
                try check(city.socialImpact("in").sources==near.sources,"Segunda fuente independiente")
                city.command("b",.street(false))
                try check(city.socialImpact("in").sources.isEmpty,"Retirada de ambas fuentes · "+guid)
            }
            let result=["Temple":"esperanza global y local","FightClube":"descontento por hogar",
                        "C_CouncilSquare":"huelga −1","C_ExecutionPlatform":"huelga global de categoría −6",
                        "C_Agitator":"estado de agitador"][name] ?? "esperanza por hogar"
            record(guid,(builders ? "El último otoño":"Un nuevo hogar")+" · "+result+", 4 dificultades, categoría, borde y solapamiento sin duplicar")
        }
    }
}
