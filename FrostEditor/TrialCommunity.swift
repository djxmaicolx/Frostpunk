import SwiftUI

// Las señales de prueba completan entradas de sistemas aún sin IA. Las acciones de
// retirada de la morgue requieren, además, los cinco receptores de su receta.
struct TrialCommunity:View {
    typealias Community=TestCity.Community
    @ObservedObject var s:Studio
    let u:TestCity.Unit
    let tab:String
    @State private var citizen=1
    @State private var count=0
    #if TRIAL_CHECKS
    static var removalSelection:Int?
    #endif
    @State private var selected=""
    private var city:TestCity {s.trial}
    private var state:Community {city.community}
    private var ready:Bool {u.power && (!u.needsStreet || u.street)}
    private var participant:Int {min(citizen,max(1,city.people))}
    private func order(_ action:Community.Order) {s.order(u.id,.community(action))}
    private static let route=NativeRoute.all["MORGUE"]
    private static let removal=["ZERO_BUTTON","MINUS_BUTTON","PLUS_BUTTON","MAX_BUTTON"].allSatisfy {
        route?.handles($0,"OnChangeRemovedBodiesButtonClicked")==true
    } && route?.handles("REMOVE_BODIES_BUTTON","OnRemoveBodiesButtonClicked")==true

    var body:some View {
        Group {
            if let rule=Community.burials[u.identity] {
                burial(rule)
            }
            if tab.contains("VISITORS_DETAILS"),let rule=Community.visits[u.identity] {
                visits(rule)
            }
            if Community.archives.contains(u.identity) {
                artifacts
            }
            if ["GENERIC_BUILDING_PANEL","COUNCI_SQUARE","STEAM_HUB","BRAZIER","GENERIC_BUILDING_UPKEEP_PANEL","SOUL_KITCHEN_GENERAL"].contains(tab),
               u.plan.components.contains("WalkingSquare"),let row=OriginalRecord.index[u.identity],
               let rule=Community.Walk(row:row,grid:city.cellSize) {
                walk(rule)
            }
            if !tab.contains("DETAIL") {social}
        }.font(.caption).controlSize(.mini)
            .onChange(of:u.id){_,_ in count=0;citizen=1;selected=""}
            #if TRIAL_CHECKS
            .onChange(of:count){_,n in Self.removalSelection=n}
            #endif
    }

    private var participantControl:some View {
        Stepper(tr("Habitante de prueba № \(participant)"),value:$citizen,in:1...max(1,city.people)).disabled(city.people==0)
    }

    @ViewBuilder private func burial(_ rule:Community.Burial)->some View {
        let entries=state.buried[u.id,default:[]]
        if tab=="REMOVE_BODIES_PANEL",let (resource,price)=rule.price(city.known) {
            let maximum=min(entries.count,city.stock[resource,default:0]/price,city.stock["bodies",default:0])
            let n=min(count,maximum)
            Text(tr("Retirada · \(entries.count) en la morgue")).bold()
            if Self.removal {
                HStack {
                    Button("0"){count=0}.trialTarget("Retirada 0").disabled(n==0)
                    Button("−"){count=n-1}.trialTarget("Retirada menos").disabled(n==0)
                    Text(tr("\(n) / \(maximum)")).monospacedDigit()
                    Button("+"){count=n+1}.trialTarget("Retirada más").disabled(n==maximum)
                    Button(tr("Máx.")){count=maximum}.trialTarget("Retirada máximo").disabled(n==maximum)
                }
                Text(tr("\(price) por cuerpo · \(n*price) de "+(resource=="wood" ? "madera":"acero")))
                Button(tr("Retirar cuerpos")){
                    order(.removeBodies(n))
                    if s.trial.community.buried[u.id]?.count==entries.count-n {count=0}
                }.trialTarget("Retirar cuerpos").disabled(n==0 || !ready)
                if maximum==0 {
                    Text(tr(entries.isEmpty ? "Registra una baja y un traslado en la pestaña de la morgue.":"Faltan materiales.")).foregroundStyle(amber)
                }
            } else {Text(tr("Falta verificar el control de retirada.")).foregroundStyle(amber)}
        } else {
            Text(tr("Cuerpos en el recinto · \(entries.count)")).bold()
            Text(tr("Bajas por trasladar · \(state.waiting.count)"))
            Button(tr("Simular baja de un obrero libre")){order(.loss)}.trialTarget("Baja de prueba")
                .disabled(city.workers==0 || !ready)
            if let next=state.waiting.first {
                Button(tr("Trasladar № \(next.id) aquí")){order(.bury(next.id))}.trialTarget("Trasladar baja").disabled(!ready)
            }
            if let law=rule.ceremony {
                Text(tr((city.laws[law] ?? city.signalTitle(law))+(city.known.contains(law) ? " · vigente":" · pendiente")))
            }
            if rule.showTable {
                ForEach(entries,id:\.id) {entry in
                    Text(tr("№ \(entry.id) · día \(entry.minute/1440+1)"+(entry.ceremony==nil ? "":" · con ley de ceremonia")))
                }
            }
        }
    }

    @ViewBuilder private func visits(_ rule:Community.Visits)->some View {
        let current=state.recent(u.id,city.minutes)
        Text(tr("Visitantes · \(current.count)")).bold()
        participantControl
        Button(tr("Simular visita")){order(.visit(participant,rule.activity))}.trialTarget("Visita de prueba")
            .disabled(city.people==0 || !ready)
        Text(tr("Una nueva visita renueva el registro durante \(rule.duration/1440) días.")).foregroundStyle(dim)
        ForEach(current.keys.sorted(),id:\.self) {key in
            Text(tr("№ \(key) · vence en \(current[key,default:0]-city.minutes) min"))
        }
    }

    @ViewBuilder private var artifacts:some View {
        let list=Community.artifacts.keys.sorted{Community.artifacts[$0]!<Community.artifacts[$1]!}
        let key=selected.isEmpty ? list.first ?? "":selected
        Text(tr("Colección de la ciudad · \(state.collection.count) de \(list.count)")).bold()
        Picker(tr("Reliquia"),selection:Binding(get:{key},set:{selected=$0})) {
            ForEach(list,id:\.self){k in Text(tr(Community.artifacts[k] ?? k)).tag(k)}
        }
        Button(tr("Simular nuevo envío")){order(.retrieve(key,UUID().uuidString))}.trialTarget("Entrega de reliquia")
            .disabled(key.isEmpty || !ready)
        ForEach(list.filter{state.collection[$0] != nil},id:\.self) {k in
            if let item=state.collection[k] {
                Text(tr("\(Community.artifacts[k] ?? k) × \(item.count) · hallazgo día \(item.found/1440+1)"))
            }
        }
    }

    @ViewBuilder private func walk(_ walk:Community.Walk)->some View {
        let cells=walk.available(at:u,grid:city.cellSize,units:city.units)
        let visitor=state.walkers[participant]
        let active=visitor?.id==u.id
        let occupied=state.walkers.values.filter{$0.id==u.id}.map(\.cell)
        Text(tr("Paseo manual · \(occupied.count) en la zona")).bold()
        participantControl
        Text(tr("\(cells.count) celdas estimadas · se excluyen centros bloqueados")).foregroundStyle(dim)
        if let visitor,visitor.id != u.id {
            Text(tr("Termina el paseo en el otro edificio.")).foregroundStyle(amber)
        } else {
            let edge=CGFloat(2*walk.outer+1)
            let step=min(CGFloat(20),196/edge)
            Canvas {context,_ in
                for cell in cells {
                    let x=CGFloat(cell.x+walk.outer)*step,z=CGFloat(cell.z+walk.outer)*step
                    let box=CGRect(x:x,y:z,width:step-1,height:step-1)
                    let tint=visitor?.cell==cell ? amber:ice.opacity(occupied.contains(cell) ? 1:0.35)
                    context.fill(Path(box),with:.color(tint))
                }
            }.frame(width:step*edge,height:step*edge).contentShape(Rectangle())
                .onTapGesture {point in
                    let cell=Community.Cell(x:Int(point.x/step)-walk.outer,z:Int(point.y/step)-walk.outer)
                    order(.walk(participant,cell))
                }.allowsHitTesting(ready && city.people>0)
            Text(tr(active ? "Pulsa una celda contigua para caminar.":"Pulsa una celda para iniciar el paseo.")).foregroundStyle(dim)
            if active {Button(tr("Salir del paseo")){order(.leave(participant))}}
        }
    }

    @ViewBuilder private var social:some View {
        let sources=city.socialSources(u)
        if !sources.isEmpty {
            ForEach(sources,id:\.modifier) {aura in
                let targets=city.socialTargets(u,aura)
                let scope=aura.range<0 ? "Ciudad":(aura.display>0 ? "Visible \(Int(aura.display)) · radio \(Int(aura.range))":"Radio \(Int(aura.range))")
                let n=aura.home ? targets.reduce(0){$0+$1.residents}:targets.count
                Text(tr(scope+" · \(n) "+(aura.home ? "residentes":"puestos"))).foregroundStyle(ice)
            }
        }
        let impact=city.socialImpact(u.id)
        if impact.hope != 0 || impact.discontent != 0 {
            Text(tr("Bonificación estimada por residente")).bold()
            if impact.hope != 0 {Text(tr(String(format:"Esperanza %+.4f",impact.hope)))}
            if impact.discontent != 0 {Text(tr(String(format:"Descontento %+.4f",impact.discontent)))}
        }
        if impact.strike != 0 {Text(tr("Modificador de huelga · \(impact.strike)"))}
        if impact.agitator {Text(tr("Bajo influencia de un agitador"))}
    }
}
