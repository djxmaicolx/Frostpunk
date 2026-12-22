import SwiftUI

// Transiciones de la cola de la instancia. Las comprobaciones de economía y desbloqueos
// se resuelven fuera de la cola antes de enviarle una operación admitida.
struct ProductionSelection {
    static let unlimited=Int(Int32.max)
    private(set) var current=""
    private(set) var pending=""
    private(set) var queued=""
    private(set) var amount=0

    mutating func choose(_ id:String,confirm:Bool,individual:Bool) {
        guard !id.isEmpty && pending.isEmpty else {return}
        if current != id && !current.isEmpty && confirm {
            pending=id
            return
        }
        // OnBlueprintButtonClicked · 0x10087208c
        if current != id {clear()}
        current=id
        if individual {increase(id)} else {repeatOrder(id)}
    }
    mutating func decide(_ accept:Bool) {
        guard !pending.isEmpty else {return}
        // OnConfirmButtonClicked · 0x10087020a. OnCancelButtonClicked · 0x1008701e6.
        if accept {current=pending;repeatOrder(pending)}
        pending=""
    }
    private mutating func clear() {
        amount=0
        queued=""
    }
    mutating func increase(_ id:String) {
        guard !id.isEmpty && pending.isEmpty else {return}
        if queued != id || amount==Self.unlimited {clear()}
        queued=id
        if current.isEmpty {current=id}
        amount+=1
    }
    mutating func decrease(_ id:String) {
        guard !id.isEmpty && pending.isEmpty else {return}
        if amount==0 {current="";return}
        if queued != id || amount==Self.unlimited || amount==1 {clear()}
        else {amount-=1}
    }
    mutating func repeatOrder(_ id:String) {
        guard !id.isEmpty else {return}
        if current.isEmpty {current=id}
        queued=id
        amount=Self.unlimited
    }
    func count(_ id:String)->Int {queued==id ? amount:0}
}

extension PlayerCard {
    func productionFlag(_ field:String)->Bool {
        let id=OriginalRecord.identity(key,variant.scenario)
        return OriginalRecord.index[id]?.edges.contains(["Production",field,"True"])==true
    }
    func productionAction(_ name:String,_ method:String)->Bool {
        has(name) && route?.buttons.contains{ b in
            b.name==name && b.receivers.contains{$0.owner=="FrostpunkUIProductionControl" && $0.method==method}
        }==true
    }
    var orderControls:Bool {
        productionFlag("Production queue")
        && productionAction("INCREASE_BUTTON","OnIncreaseProductionQueueClicked")
        && productionAction("DECREASE_BUTTON","OnDecreaseProductionQueueClicked")
    }
    func productName(_ item:String)->String {
        if let guid=OriginalRecord.links(item).first,let name=OriginalRecord.index[guid]?.name {return name}
        return item.components(separatedBy:" · ").first ?? item
    }
    @ViewBuilder var production:some View {
        let state=session.production
        if state.pending.isEmpty {
            ForEach(options,id:\.self) { item in
                let selected=state.current==item
                let count=state.count(item)
                HStack(spacing:4) {
                    SelectorArt.command(productName(item),orderControls ? 143:230) {
                        let row=OriginalRecord.links(item).first.flatMap{OriginalRecord.index[$0]}
                        session.production.choose(item,confirm:productionFlag("Confirm blueprint change"),
                            individual:row?.edges.contains(["Datos","processing","True"])==true)
                    }.overlay((selected ? ice.opacity(0.18):Color.clear).allowsHitTesting(false))
                    if orderControls {
                        SelectorArt.command("−",30,active:count>0 || selected){session.production.decrease(item)}
                        SelectorArt.caption(count==ProductionSelection.unlimited ? "∞":String(count)).frame(width:30)
                        SelectorArt.command("+",30){session.production.increase(item)}
                        if productionAction("INFINITY_BUTTON","OnInfinityProductionQueueClicked") {
                            recipeButton("OnInfinityProductionQueueClicked","Producción continua") {
                                session.production.repeatOrder(item)
                            }.frame(width:64,height:64,alignment:.topLeading)
                        }
                    }
                }
            }
        } else {
            SelectorArt.caption(productName(state.current)+" → "+productName(state.pending))
            ZStack(alignment:.topLeading) {
                recipeButton("OnCancelButtonClicked","Cancelar cambio") {session.production.decide(false)}
                recipeButton("OnConfirmButtonClicked","Confirmar cambio") {session.production.decide(true)}
            }.frame(width:331,height:84,alignment:.topLeading)
        }
        if let id=OriginalRecord.links(state.current).first,let rec=OriginalRecord.index[id] {
            ForEach(rec.edges.indices.filter{["Consumo","Producción","Condición"].contains(rec.edges[$0][0])},id:\.self) { i in
                SelectorArt.caption(rec.edges[i][0]+" · "+rec.edges[i][2])
            }
        }
    }
}
