import SwiftUI

@MainActor extension ChecksTrial {
    struct ConditionalCard:View {
        let panel:PlayerCard
        @ObservedObject var session:PanelSession
        var body:some View {
            VStack {panel.selector;panel.previewSwitches}
        }
    }

    static func switches(_ engine:Engine,_ out:URL) throws {
        let studio=Studio(engine)
        let before=try studio.work.contents(engine)
        let rect=NSRect(x:0,y:0,width:400,height:630)
        let window=NSWindow(contentRect:rect,styleMask:.borderless,backing:.buffered,defer:false)
        window.setFrameOrigin(NSPoint(x:-3000,y:-3000))
        window.isReleasedWhenClosed=false
        window.orderBack(nil)
        defer {window.close()}
        var frames=[String:CGRect](),generation=0
        func spin(){RunLoop.main.run(until:Date().addingTimeInterval(0.03));window.contentView?.layoutSubtreeIfNeeded()}
        func mount<V:View>(_ view:V) {
            frames=[:];generation+=1
            let current=generation
            window.contentView=NSHostingView(rootView:view.frame(width:rect.width,height:rect.height).preferredColorScheme(.dark)
                .onPreferenceChange(TrialFrames.self){if generation==current {frames=$0}})
            window.setContentSize(rect.size)
            spin()
        }
        var context=""
        func expect(_ ok:Bool,_ what:String) throws {
            if !ok {throw Problem(context+" · "+what)}
        }
        func press(_ label:String) throws {
            guard let box=frames[label],!box.isEmpty else {throw Problem(context+" · sin control "+label)}
            let point=NSPoint(x:box.midX,y:rect.height-box.midY)
            try expect(rect.contains(point),"Control fuera de la ficha")
            for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
                let event=NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                    windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
                window.sendEvent(event)
            }
            spin()
        }
        var counts=[String:Int](),rows=["id\tpanel\tresultado"]
        let group=OriginalRecord.keys.filter(CitizenSelection.admits)
        try expect(group.count==8 && !CitizenSelection.ready([group[0]]),"Selección múltiple")
        for key in OriginalRecord.keys {
            let item=OriginalRecord.index[key]!
            for edge in item.edges where edge[0]=="Selección condicional" {
                let target=String(edge[2].dropFirst(3))
                context=key+" · "+target
                guard let card=studio.player(item.base.isEmpty ? key:item.base,item.variant,nil,nil) else {
                    throw Problem(context+" · falta ficha")
                }
                let base=card.routeName
                try expect(card.declaredSwitches.contains(edge[2]) && base != target,"Condición sin resolver")
                if target=="MULTIPLE_CITIZENS" {
                    let pair:Set<String>=[key,group.first{$0 != key}!]
                    try expect(CitizenSelection.ready(pair),"La pareja no está disponible")
                    var selected=""
                    mount(CitizenSelection(ids:pair){selected=$0})
                    try press("Elegir "+key)
                    try expect(selected==key,"Destino de selección")
                } else {
                    mount(ConditionalCard(panel:card,session:card.session))
                    switch target {
                    case "BUILDING_WORK_SITE":
                        try press("Cambiar obra")
                        try expect(card.routeName==target && card.tab=="CONSTRUCTION","No entró en obra")
                        try press("Cambiar obra")
                    case "SETTLEMENT_TRANSPORT","FULL_SETTLEMENT_SUBPANEL_NEW":
                        if target=="SETTLEMENT_TRANSPORT" {try press("Transporte de asentamiento")}
                        else {card.session.explore(true);spin()}
                        try expect(card.routeName==target && card.route?.closeNode != nil,"No entró en transporte o asentamiento")
                        try press("Cerrar ficha")
                        try expect(card.session.closed,"No cerró la ficha condicional")
                        try press("Volver a abrir ficha")
                        try expect(!card.session.closed && card.routeName==target,"No reabrió la misma ficha")
                        if target=="SETTLEMENT_TRANSPORT" {try press("Transporte de asentamiento")}
                        else {card.session.explore(false)}
                    default:throw Problem(context+" · caso nuevo")
                    }
                    try expect(card.routeName==base && !card.session.closed,"Restauración de ruta")
                }
                counts[target,default:0]+=1
                rows.append([key,target,"VALIDATED"].joined(separator:"\t"))
            }
        }
        let after=try studio.work.contents(engine)
        try expect(after==before && counts==["BUILDING_WORK_SITE":199,"SETTLEMENT_TRANSPORT":17,
            "FULL_SETTLEMENT_SUBPANEL_NEW":7,"MULTIPLE_CITIZENS":8],"Cobertura o proyecto")
        try rows.joined(separator:"\n").write(to:out.appendingPathComponent("Condiciones.tsv"),atomically:true,encoding:.utf8)
        print("OK · Cambios de ficha y retorno",counts)
    }
}
