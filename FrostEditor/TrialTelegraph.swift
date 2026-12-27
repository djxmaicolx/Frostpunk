import SwiftUI

// La selección provisional pertenece a la ficha. Solo la confirmación cambia la ciudad.
struct TrialTelegraph:View {
    @ObservedObject var s:Studio
    @ObservedObject var session:PanelSession
    let u:TestCity.Unit
    private var total:Int {
        u.shipmentOptions.reduce(0){$0+$1.cost*session.shipmentBasket[$1.key,default:0]}
    }
    private var blocked:String? {s.trial.shipmentBlock(u.id,session.shipmentBasket)}
    private static let route=NativeRoute.all["TELEGRAPH_STATION"]
    // InitializeAvailableShipmentElements conserva el ordinal incluso en las filas bloqueadas.
    static let quantities=["0":"ZERO_BUTTON","−10":"MINUS_MINUS_BUTTON","−":"MINUS_BUTTON",
                           "+":"PLUS_BUTTON","+10":"PLUS_PLUS_BUTTON","Máx.":"MAX_BUTTON"]
    static func control(_ label:String,_ row:Int)->NativeRoute.Control? {
        guard let name=quantities[label],let controls=route?.buttons.filter({
            $0.name==name && $0.receivers.contains{$0.method=="OnChangeShipmentQuantityClicked"}
            && $0.path.count>=4 && $0.path[$0.path.count-4]==row
        }),controls.count==1 else {return nil}
        return controls.first
    }
    private static let supported=(0..<5).allSatisfy{row in quantities.keys.allSatisfy{control($0,row) != nil}}
        && route?.handles("BUTTON_ADD_SLOT","OnOrderTransportClicked")==true
    private var shipment:TestCity.Shipment? {
        s.trial.shipments.first{$0.office==u.id && $0.id==u.station?.transport}
    }
    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            HStack {
                Text(tr("Apoyo logístico")).bold()
                Spacer()
                Text(tr("\(u.support) / \(u.supportLimit)")).monospacedDigit().foregroundStyle(ice)
            }
            if u.shipmentOptions.isEmpty {Text(tr("Los pedidos requieren el perfil de El último otoño.")).foregroundStyle(amber)}
            else if u.shipmentClosed {Text(tr("Ruta cerrada")).foregroundStyle(amber)}
            else if !u.power || (u.needsStreet && !u.street) {
                Text(tr(!u.power ? "Oficina apagada":"Falta una calle conectada")).foregroundStyle(amber)
            } else if u.supportWait>0 && u.support<u.supportLimit {
                Text(tr("Siguiente punto en \(u.supportWait) min")).foregroundStyle(dim)
            }
            if Self.supported && !u.shipmentOptions.isEmpty {
                ForEach(u.shipmentOptions,id:\.key) {option in
                    line(option)
                }
                HStack {
                    Text(tr("Coste · \(total)")).bold()
                    Spacer()
                    Button(tr("Solicitar envío")) {
                        let before=u.shipmentCount
                        s.order(u.id,.shipment(session.shipmentBasket))
                        if let current=s.trial.units[u.id],current.shipmentCount>before {
                            session.shipmentBasket.removeAll()
                        }
                    }.trialTarget("Solicitar envío").disabled(blocked != nil || total==0)
                }
                if total>0,let blocked {Text(tr(blocked)).foregroundStyle(amber)}
                if let shipment {
                    if let key=shipment.waitingFor {
                        Text(tr("En destino · falta espacio para "+(resources[key] ?? key))).foregroundStyle(amber)
                    } else {
                        Text(tr("Envío \(shipment.id) · llegada en \(shipment.arrival-s.trial.minutes) min"))
                            .monospacedDigit().foregroundStyle(ice)
                    }
                    Text(tr(u.shipmentOptions.compactMap{opt in
                        u.shipments[opt.key].map{opt.title+" × "+String($0)}
                    }.joined(separator:", "))).lineLimit(2)
                } else if let station=u.station,station.delivered>0 {
                    Text(tr("Envíos descargados aquí · \(station.delivered)")).foregroundStyle(ice)
                } else if let duration=s.trial.shipmentRoute?.duration {
                    Text(tr("Viaje a velocidad base · \(Int(ceil(duration))) min")).foregroundStyle(dim)
                }
            } else if !Self.supported {Text(tr("No se pudo verificar el control de solicitudes."))}
        }.font(.caption).controlSize(.mini).buttonStyle(.bordered).padding(10).frame(width:318,alignment:.leading)
    }
    @ViewBuilder private func line(_ option:TestCity.ShipmentOption)->some View {
        let key=option.key
        let quantity=session.shipmentBasket[key,default:0]
        let available=quantity+max(0,u.support-total)/max(1,option.cost)
        let missing=option.law.flatMap{s.trial.known.contains($0) ? nil:s.trial.laws[$0] ?? s.trial.signalTitle($0)}
        HStack(spacing:3) {
            Text(tr((option.resource=="steam_cores" ? "Núcleos":option.title)+" · "+String(option.cost))).lineLimit(1).minimumScaleFactor(0.82)
                .help(tr("Puntos por unidad · "+String(option.cost)))
            Spacer(minLength:0)
            if let missing,quantity==0 {
                Label(tr(missing),systemImage:"lock.fill").lineLimit(1).foregroundStyle(dim).help(tr("Requiere "+missing))
            } else {
                adjust("0",key,quantity,0)
                adjust("−10",key,quantity,max(0,quantity-10))
                adjust("−",key,quantity,max(0,quantity-1))
                Text(String(quantity)).monospacedDigit().frame(width:22)
                adjust("+",key,quantity,min(available,quantity+1))
                adjust("+10",key,quantity,min(available,quantity+10))
                adjust("Máx.",key,quantity,available)
            }
        }.frame(height:18)
    }
    private func adjust(_ label:String,_ key:String,_ current:Int,_ amount:Int)->some View {
        Button(tr(label)) {
            if amount==0 {session.shipmentBasket.removeValue(forKey:key)}
            else {session.shipmentBasket[key]=amount}
        }.trialTarget("Pedido "+key+" "+label)
            .disabled(current==amount || (amount>current && (u.shipmentClosed || !u.power || (u.needsStreet && !u.street))))
    }
}
