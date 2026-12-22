import Foundation

extension TestCity {
    struct ShipmentRoute:Decodable {
        let station,carrier,origin,destination,sent,arrived,counter:String
        let start,end:[Float]
        let rate,factor,hour:Float
        // 381A9DB7 · LinearMovementSystem. Posiciones globales XYZ y acción Stop.
        // En Mapa se observa el primer minuto entero en que la fracción alcanza 1.
        var duration:Double? {
            guard start.count==3,end.count==3,rate>0,factor>0,hour>0,origin != destination else {return nil}
            let x=start[0]-end[0],y=start[1]-end[1],z=start[2]-end[2]
            let speed=rate*(1/(hour*24))*factor
            let seconds=((x*x+z*z)+y*y).squareRoot()/speed
            let minutes=Double(seconds)*60/Double(hour)
            return minutes.isFinite && minutes>0 && minutes<1_000_000 ? minutes:nil
        }
    }

    struct Shipment:Identifiable,Equatable {
        let id:Int
        let office:String
        let departure,arrival:Int
        let passengers,cargo:[String:Int]
        var waitingFor:String?
    }

    struct ShipmentOption:Identifiable,Equatable {
        let key,title:String
        let passenger,resource:String?
        let cost:Int
        let law:String?
        var id:String {key}
    }

    struct Telegraph {
        let options:[ShipmentOption]
        let limit,gain,warning,cutoff:Int
        let period:Double
        var support:Int
        var credit=0.0
        var orders=0
        var transport:Int?
        var delivered=0
        var pending=[String:Int]()
        var closed=false
        var wait:Int {closed || support>=limit ? 0:max(1,Int(ceil(period-credit)))}

        init?(key:String,difficulty:Int) {
            let index=OriginalRecord.index
            guard let template=index[key] else {return nil}
            func property(_ field:String)->String? {
                template.edges.first{$0[0]=="ShipmentRequest" && $0[1]==field}?[2]
            }
            func token(_ text:String,_ field:String)->String? {
                text.components(separatedBy:field+" ").dropFirst().first?.split(separator:" ").first.map(String.init)
            }
            guard let requests=property("Shipment requests"),
                  let start=property("Initial logistic support limit").flatMap(Int.init),
                  let maximum=property("Max logistic support limit").flatMap(Int.init),
                  let increase=property("Over time limit increase").flatMap(Int.init),
                  let interval=property("Limit increase interval"),interval.hasSuffix("Unit 2"),
                  let base=token(interval,"Time").flatMap(Float.init),
                  start>=0,maximum>=start,maximum<1000000,increase>0,increase<=maximum else {return nil}
            var items=[ShipmentOption]()
            let names=["Workers":"Obreros","Specialists":"Ingenieros","[Builders] Convicts":"Presos",
                       "Steam Cores":"Núcleos de vapor","Augmentation parts":"Prótesis"]
            for entry in requests.components(separatedBy:" / ") {
                guard let id=token(entry,"Worker of class") ?? token(entry,"Resource"),
                      let kind=index[id],let title=names[kind.name],
                      let value=token(entry,"Cost").flatMap(Double.init),let cost=Int(exactly:value),
                      cost>0,cost<=maximum else {return nil}
                let law=token(entry,"Show requirements Sociotech")
                if entry.contains("Show requirements") && law.flatMap({index[$0]?.kind}) != "society · laws" {return nil}
                let passenger=token(entry,"Worker of class") != nil
                let resource=passenger ? nil:kind.name.lowercased().replacingOccurrences(of:" ",with:"_")
                items.append(ShipmentOption(key:id,title:title,passenger:passenger ? kind.name:nil,
                                            resource:resource,cost:cost,law:law))
            }
            let levels=["Easy","Medium","Hard","Frostbite"]
            guard levels.indices.contains(difficulty),
                  let settings=index.values.first(where:{$0.kind=="difficulty · settings" && $0.name=="Telegraph Station"}),
                  let level=settings.edges.first(where:{$0[1]=="levels" && $0[2].hasPrefix("name "+levels[difficulty]+" · ")})?[2] else {return nil}
            var hours=base,points=increase
            if level.contains("modifications") {
                guard level.contains("ShipmentRequestDifficultyModification"),level.contains("templates "+key),
                      let adjustment=token(level,"interval add").flatMap(Float.init),
                      let multiplier=token(level,"unit 2 · multiplier").flatMap(Float.init),
                      let count=token(level,"increase add").flatMap(Int.init),
                      let factor=token(level.components(separatedBy:"increase add").last ?? "","multiplier").flatMap(Float.init),
                      let n=Int(exactly:Float(increase+count)*factor) else {return nil}
                hours=(hours+adjustment)*multiplier
                points=n
            }
            guard hours.isFinite,hours>0,hours<1000,points>0,points<=maximum else {return nil}
            // Últimos pedidos. La advertencia y la retirada son eventos distintos en el reloj.
            guard let event=index.values.first(where:{$0.kind=="gameevents · directories" &&
                $0.name=="S: [Cut-off] Telegraph Station" && $0.edges.contains(["Estado","enabled","True"])}),
                let at=event.edges.first(where:{$0[1]=="triggers" && $0[2].hasPrefix("kind TimeEventTrigger")})?[2],
                let day=token(at,"moment day").flatMap(Int.init),let hour=token(at,"time hour").flatMap(Int.init),
                let minute=token(at,"minute").flatMap(Int.init),
                let later=event.edges.first(where:{$0[1]=="effects" && $0[2].hasPrefix("kind TimedEffect") &&
                    $0[2].contains("building "+key) && $0[2].contains("unit 2 · spread value 0.0")})?[2],
                let delay=token(later,"delay value").flatMap(Double.init),
                let minutes=Int(exactly:delay*60),minutes>0,
                let effect=token(later,"modifier"),let disable=index[effect],
                disable.edges.contains(["Datos","disable","True"]),
                disable.edges.contains(["Datos","duration","value -1.0 · unit 2"]) else {return nil}
            warning=(day-1)*1440+hour*60+minute
            cutoff=warning+minutes
            options=items
            support=start
            limit=maximum
            gain=points
            period=Double(hours*60)
        }

        mutating func tick(_ minute:Int,operating:Bool)->String? {
            guard !closed else {return nil}
            if minute>=cutoff {
                closed=true
                return "Oficina de telégrafos cerrada · fin de los pedidos"
            }
            if operating && support<limit {
                credit+=1
                if credit>=period {
                    support=min(limit,support+gain)
                    credit=support==limit ? 0:credit-period
                }
            }
            return minute==warning ? "Últimos pedidos · quedan "+String(cutoff-warning)+" min":nil
        }

        func price(_ basket:[String:Int],known:Set<String>,laws:[String:String]) throws -> Int {
            guard !closed else {throw Problem("Ha terminado el plazo de los pedidos.")}
            guard transport==nil else {throw Problem("Espera la descarga del envío anterior.")}
            guard basket.keys.allSatisfy({key in options.contains{$0.key==key}}) else {throw Problem("Tipo de envío desconocido.")}
            var total=0
            for item in options {
                let quantity=basket[item.key,default:0]
                if quantity==0 {continue}
                guard quantity>0,quantity<=limit/item.cost else {throw Problem("Cantidad fuera del límite · "+item.title)}
                if let law=item.law,!known.contains(law) {throw Problem("Requiere ley · "+(laws[law] ?? law))}
                total+=quantity*item.cost
            }
            guard total>0 else {throw Problem("Añade al menos una unidad al pedido.")}
            guard total<=support else {throw Problem("Apoyo logístico insuficiente · "+String(support)+" / "+String(total))}
            return total
        }
    }

    func shipmentBlock(_ id:String,_ basket:[String:Int])->String? {
        do {_=try shipmentPrice(id,basket);return nil}
        catch {return error.localizedDescription}
    }
    func shipmentPrice(_ id:String,_ basket:[String:Int]) throws -> Int {
        guard active,let u=units[id],u.telegraph else {throw Problem("Selecciona una oficina de telégrafos.")}
        guard mode=="BUILDERS",let station=u.station else {throw Problem("Pedido no disponible en este perfil.")}
        guard !u.building && !u.dismantling else {throw Problem("Obra en curso.")}
        guard u.power else {throw Problem("Oficina apagada.")}
        guard !u.needsStreet || u.street else {throw Problem("Sin calle.")}
        return try station.price(basket,known:known,laws:laws)
    }
}
