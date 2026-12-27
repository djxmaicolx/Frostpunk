import SwiftUI

struct TrialExpeditions:View {
    @ObservedObject var s:Studio
    let u:TestCity.Unit
    let route:String
    private var native:NativeRoute? {NativeRoute.all[route]}
    private let roles=["Workers","Specialists","Automaton","Children"]
    private let names=["Workers":"Obreros","Specialists":"Ingenieros","Automaton":"Autómatas","Children":"Niños"]
    @State private var draft=[String:[String:Int]]()
    private var manifest:[String:Int] {draft[u.id] ?? [:]}
    private func crew(_ counts:[String:Int])->String {
        roles.compactMap{key in counts[key].map{String($0)+" "+(names[key] ?? key).lowercased()}}.joined(separator:" · ")
    }
    private func order(_ action:TestCity.ExpeditionOrder) {s.order(u.id,.expedition(action))}
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:6) {
                if let host=TestCity.ExpeditionHost.index[u.identity],native?.handles("BUTTON_ADD_SLOT","OnSendExpeditionButtonClicked")==true {
                    if let evac=host.evacuation,let rules=s.trial.evacuationRules {
                        passengers(evac,rules)
                    } else {
                        if host.types.contains(where:{$0.counts}) {
                            let slots=s.trial.expeditionCapacity(u,host)
                            Text(tr("Equipos · \(slots.used) / \(slots.limit)")).bold()
                        } else {Text(tr("Formación de equipos")).bold()}
                        ForEach(host.types.filter{$0.blocked==nil}) { type in
                            formation(type)
                        }
                        if host.types.contains(where:{$0.blocked != nil}) {
                            Text(tr("Los envíos de guion quedan pendientes.")).foregroundStyle(dim)
                        }
                    }
                    ForEach(u.expeditions) { team in
                        Divider()
                        HStack {
                            VStack(alignment:.leading) {
                                Text(tr(team.title)).bold()
                                Text(tr(crew(team.crew)))
                            }
                            Spacer()
                            if host.evacuation != nil || native?.handles("BUTTON_DISBAND","OnDisbandExpeditionButtonClicked")==true {
                                Button(tr(host.evacuation==nil ? "Disolver":"Liberar")) {order(.disband(team.id))}
                                    .trialTarget("Liberar equipo "+team.key)
                            }
                        }
                    }
                    Text(tr("Reserva en ciudad · el viaje y la entrega siguen pendientes.")).foregroundStyle(dim)
                } else {Text(tr("Datos de formación sin verificar.")).foregroundStyle(amber)}
            }.padding(9).frame(width:313,alignment:.leading)
        }.controlSize(.mini).buttonStyle(.bordered).font(.caption).frame(width:318,height:282)
    }
    @ViewBuilder private func formation(_ type:TestCity.ExpeditionType)->some View {
        let block=s.trial.expeditionBlock(u,.form(type.id))
        HStack {
            Text(tr(type.title)).foregroundStyle(ice).bold()
            if let maximum=type.maximum {Text(tr("Máx. \(maximum) por ciudad"))}
            Spacer()
            Button(tr("Formar")) {order(.form(type.id))}
                .trialTarget("Formar equipo "+type.id).disabled(block != nil)
        }
        Text(tr(crew(type.crew)))
        Text(tr(type.cost.keys.sorted().map{key in
            (resources[key] ?? key)+" · "+String(type.cost[key,default:0])
        }.joined(separator:"   ")))
        if let block {Text(tr(block)).foregroundStyle(amber)}
    }
    @ViewBuilder private func passengers(_ type:TestCity.ExpeditionType,_ rules:TestCity.EvacuationRules)->some View {
        let total=manifest.values.reduce(0,+)
        let blocked=s.trial.expeditionBlock(u,.manifest(manifest))
        Text(tr(type.title)).bold().foregroundStyle(ice)
        if u.expeditions.isEmpty {
            ForEach(roles.filter{rules.policies[$0] != nil},id:\.self) { role in
                let count=manifest[role,default:0]
                let available=role=="Workers" ? s.trial.workers:(role=="Specialists" ? s.trial.engineers:s.trial.childCount)
                let upper=max(0,min(available,rules.limit-total+count))
                HStack {
                    Text(tr(names[role] ?? role))
                    Spacer()
                    if let policy=rules.policies[role],!s.trial.known.contains(policy),count==0 {
                        Label(tr("Requiere señal · "+String(policy.prefix(8))),systemImage:"lock.fill").help(tr(s.trial.signalTitle(policy)))
                    } else {
                        adjust(role,"0",0)
                        adjust(role,"−\(rules.step)",max(0,count-rules.step))
                        adjust(role,"−",max(0,count-1))
                        Text(String(count)).monospacedDigit().frame(width:20)
                        adjust(role,"+",min(upper,count+1))
                        adjust(role,"+\(rules.step)",min(upper,count+rules.step))
                        adjust(role,"Máx.",upper)
                    }
                }
            }
            HStack {
                Text(tr("Pasajeros · \(total) / \(rules.limit)"))
                Spacer()
                Button(tr("Reservar plazas")) {
                    order(.manifest(manifest))
                    if s.trial.units[u.id]?.expeditions.isEmpty==false {draft[u.id]=nil}
                }.trialTarget("Reservar plazas").disabled(blocked != nil)
            }
            if total>0,let blocked {Text(tr(blocked)).foregroundStyle(amber)}
        }
        Text(tr("Solo pasajeros. Carga y capacidad de destino pendientes.")).foregroundStyle(dim)
    }
    private func adjust(_ key:String,_ text:String,_ count:Int)->some View {
        Button(tr(text)) {draft[u.id,default:[:]][key]=count}
            .trialTarget("Pasajes "+key+" "+text).disabled(count==manifest[key,default:0])
    }
}

struct TrialDiplomacy:View {
    @ObservedObject var s:Studio
    let u:TestCity.Unit
    private typealias Talks=TestCity.Diplomacy
    private var state:Talks {s.trial.diplomacy}
    private var available:Bool {u.power && (!u.needsStreet || u.street)}
    private func order(_ action:Talks.Order) {s.order(u.id,.diplomacy(action))}
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:7) {
                if !Talks.compatible(u,s.trial.mode) || Talks.sites(s.trial.mode).isEmpty {
                    Text(tr("Administración sin contactos para este escenario.")).foregroundStyle(amber)
                } else if !available {
                    Text(tr(u.power ? "Falta una calle conectada.":"Administración apagada.")).foregroundStyle(amber)
                } else if NativeRoute.all["SETTLEMENT_CONTROL_BUILDING"]?.handles("COMMUNICATE_BUTTON","OnCommunicateButtonClicked")==true {
                    if let turn=state.active[u.id] {
                        conversation(turn)
                    } else {
                        Text(tr("Contactos de prueba")).bold().foregroundStyle(ice)
                        ForEach(Talks.sites(s.trial.mode)) { site in
                            contact(site)
                        }
                        Text(tr("Cargar un contacto simula su alta. Activa su señal de comunicación en Ciudad.")).foregroundStyle(dim)
                    }
                    ForEach(state.requests.indices,id:\.self) { i in
                        let request=state.requests[i]
                        let name=Talks.sites(s.trial.mode).first{$0.id==request.contact}?.title ?? request.contact
                        Text(tr(name+" · "+String(request.amount)+" "+(resources[request.resource] ?? request.resource)+" · entrega pendiente"))
                            .foregroundStyle(ice)
                    }
                } else {Text(tr("Control de comunicación sin verificar.")).foregroundStyle(amber)}
            }.padding(9).frame(width:313,alignment:.leading)
        }.font(.caption).buttonStyle(.bordered).controlSize(.mini).frame(width:318,height:282)
    }
    @ViewBuilder private func contact(_ site:Talks.Contact)->some View {
        let known=state.enrolled.contains(site.id)
        let open=s.trial.known.contains(site.policy)
        HStack {
            VStack(alignment:.leading) {
                Text(tr(site.title)).bold()
                if known,let value=state.attitude[site.id] {Text(tr("Actitud · "+number(value)))}
                if known && !open {
                    Text(tr("Señal · "+String(site.policy.prefix(8)))).foregroundStyle(dim).help(tr(s.trial.signalTitle(site.policy)))
                }
            }
            Spacer()
            if known {
                Button(tr("Comunicar")) {order(.communicate(site.id))}.trialTarget("Comunicar "+site.id).disabled(!open)
            } else {
                Button(tr("Cargar")) {order(.contact(site.id))}.trialTarget("Cargar contacto "+site.id)
            }
        }
    }
    @ViewBuilder private func conversation(_ turn:Talks.Conversation)->some View {
        let site=Talks.sites(s.trial.mode).first{$0.id==turn.contact}
        let open=site.map{s.trial.known.contains($0.policy)}==true
        HStack {
            Text(tr(site?.title ?? "Asentamiento")).bold().foregroundStyle(ice)
            Spacer()
            if let value=state.attitude[turn.contact] {Text(tr("Actitud · "+number(value)))}
            Button(tr("Cerrar")) {order(.close)}.trialTarget("Cerrar consulta")
        }
        if !open {Text(tr("Comunicación cerrada")).foregroundStyle(amber)}
        if let message=Talks.text(turn.node,"description") {
            Text(tr(message.replacingOccurrences(of:"{CITY_NAME}",with:"ciudad de prueba"))).fixedSize(horizontal:false,vertical:true)
        }
        ForEach(state.options(turn,minute:s.trial.minutes)) { item in
            if let reason=item.blocked {
                Text(tr(item.title+" · "+reason)).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            } else {
                Button {order(.answer(turn.contact,turn.node,item.id))} label:{
                    Text(tr(item.title)).fixedSize(horizontal:false,vertical:true)
                }.trialTarget("Respuesta "+item.id).disabled(!open)
            }
        }
    }
}
