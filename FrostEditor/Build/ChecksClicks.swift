import SwiftUI

struct TrialFrames:PreferenceKey {
    static var defaultValue=[String:CGRect]()
    static func reduce(value:inout [String:CGRect],nextValue:()->[String:CGRect]) {
        value.merge(nextValue()){a,_ in a}
    }
}

struct ClickableSelector:View {
    @ObservedObject var session:PanelSession
    let panel:PlayerCard
    var body:some View {panel.selector}
}

@main @MainActor struct ChecksClicks {
    static func main() throws {
        NSApplication.shared.appearance=NSAppearance(named:.darkAqua)
        let s=Studio(try Engine(EditorRuntime.cache))
        let size=NSSize(width:348,height:560)
        let window=NSWindow(contentRect:NSRect(origin:.zero,size:size),styleMask:.borderless,backing:.buffered,defer:false)
        window.setFrameOrigin(NSPoint(x:-3000,y:-3000))
        window.isReleasedWhenClosed=false
        window.orderBack(nil)
        func spin(_ t:Double=0.07) {RunLoop.main.run(until:Date().addingTimeInterval(t))}
        var frames=[String:CGRect]()
        var generation=0
        func mount(_ view:PlayerCard,_ delay:Double=0.13) {
            generation+=1
            frames.removeAll()
            let current=generation
            let host=NSHostingView(rootView:ClickableSelector(session:view.session,panel:view).background(ink).preferredColorScheme(.dark)
                .onPreferenceChange(TrialFrames.self){if current==generation {frames=$0}})
            window.contentView=host
            window.setContentSize(size)
            spin(delay)
            host.layoutSubtreeIfNeeded()
        }
        func click(_ x:CGFloat,_ y:CGFloat,_ delay:Double=0.07) {
            for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
                let event=NSEvent.mouseEvent(with:type,location:NSPoint(x:x,y:560-y),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
                window.sendEvent(event)
                spin(delay)
            }
        }
        func press(_ label:String)->Bool {
            guard let box=frames[label],!box.isEmpty,CGRect(origin:.zero,size:size).contains(CGPoint(x:box.midX,y:box.midY)) else {return false}
            click(box.midX,box.midY,0.022)
            window.contentView?.layoutSubtreeIfNeeded()
            return true
        }
        func verify(_ ok:Bool,_ what:String) throws {
            if !ok {throw Problem("No responde · "+what)}
            print("OK",what);fflush(stdout)
        }
        let house=ObjectRole.house
        let key=s.engine.buildings.first{$0.value.template=="MedicalPost"}!.key
        let before=try s.work.contents(s.engine)
        let out=URL(fileURLWithPath:CommandLine.arguments[1])
        func capture(_ name:String) throws {
            guard let host=window.contentView,let image=host.bitmapImageRepForCachingDisplay(in:host.bounds) else {throw Problem("Captura de ficha")}
            host.cacheDisplay(in:host.bounds,to:image)
            try image.representation(using:.png,properties:[:])!.write(to:out.appendingPathComponent(name+".png"))
        }
        let tent=s.player(s.engine.buildings.first{$0.value.template=="Tent"}!.key,nil,nil,nil)!
        mount(tent)
        try verify(tent.capacity==10 && tent.population==10 && tent.staffControls.isEmpty,"Carpa · residentes sin personal")
        try capture("Carpa")
        let mercy=s.player(s.engine.buildings.first{$0.value.template=="HospitalOfMercy"}!.key,nil,nil,nil)!
        mount(mercy)
        try verify(mercy.staffLabel=="Personal" && mercy.staffControls.count==4 && mercy.limit==10 && !mercy.has("BUTTON_RIGOR"),"Casa de curación · dotación sin selector de turnos")
        try capture("CasaCuracion")
        click(197,320)
        try verify(mercy.session.staff==1,"Casa de curación · +1")
        click(276,235)
        try verify(mercy.tab=="PATIENTS_DETAILS" && mercy.capacity==mercy.plan?.patients && mercy.staffControls.isEmpty,"Pacientes sin controles de empleo")
        let original=s.player(house,nil,nil,nil)!
        mount(original)
        click(313,36)
        try verify(!original.session.power && original.population==0,"Casa · apagar")
        click(313,36)
        try verify(original.session.power && original.population==10,"Casa · encender")
        click(209,526)
        try verify(original.session.marked.count==10,"Casa · marcar todos")
        click(140,525)
        try verify(!original.session.detail.isEmpty,"Casa · selección")
        precondition(RecipeButton.definitions.count>=3)
        click(329,138)
        try verify(original.routeName=="BUILDING_WORK_SITE" && original.tab=="CONSTRUCTION","Casa · desmontaje")
        click(154,391)
        try verify(original.session.workOnHold,"Obra · pausa")
        click(154,391)
        try verify(!original.session.workOnHold,"Obra · reanudar")
        click(195,390)
        try verify(original.routeName=="RESIDENTIAL_BUILDING" && original.session.page==0,"Obra · cancelar")
        let medical=s.player(key,nil,nil,nil)!
        mount(medical)
        click(197,320)
        try verify(medical.session.staff==1 && medical.staffLabel=="Ingenieros" && medical.limit==5,"Puesto médico · +1")
        click(174,235)
        try verify(medical.tab=="WORKER_DETAILS" && medical.population==1,"Puesto médico · personal")
        click(276,235)
        try verify(medical.tab=="PATIENTS_DETAILS","Puesto médico · pacientes")
        let gen=NativeRoute.entities.first{$0.value.entry=="Generator"}!.key
        let source=s.player(gen,nil,nil,nil)!
        mount(source)
        click(198,324)
        try verify(source.session.heat==2,"Generador · alcance 3")
        let dockID=s.engine.buildings.first{ $0.value.panel=="RESOURCE_PROCESSING" && $0.value.entry.contains("Dock") && s.player($0.key,nil,nil,nil)!.options.count>1 }!.key
        let dock=s.player(dockID,nil,nil,nil)!
        try verify(dock.productionFlag("Confirm blueprint change") && !dock.orderControls,"Muelles · confirmación sin cantidades")
        let choices=dock.options
        dock.session.production.choose(choices[0],confirm:true,individual:false)
        dock.session.production.choose(choices[1],confirm:true,individual:false)
        try verify(dock.session.production.pending==choices[1] && dock.session.production.current==choices[0],"Muelles · cambio pendiente")
        dock.session.production.decide(false)
        try verify(dock.session.production.current==choices[0] && dock.session.production.pending.isEmpty,"Muelles · conservar receta")
        dock.session.production.choose(choices[1],confirm:true,individual:false)
        dock.session.production.decide(true)
        try verify(dock.session.production.current==choices[1] && dock.session.production.count(choices[0])==0,"Muelles · confirmar cambio")
        var queue=ProductionSelection()
        queue.increase("A");queue.increase("A");queue.decrease("A")
        try verify(queue.count("A")==1,"Cola · cantidades")
        queue.repeatOrder("A");queue.increase("A")
        try verify(queue.count("A")==1,"Cola · salir de producción continua")
        queue.increase("B");queue.repeatOrder("B")
        try verify(queue.count("A")==0 && queue.count("B")==Int(Int32.max),"Cola · sustituir pedido")
        queue.decrease("B")
        try verify(queue.amount==0,"Cola · retirar pedido continuo")
        let after=try s.work.contents(s.engine)
        try verify(before==after,"Proyecto sin cambios")
        try s.placeBuilding(house,model:BuildingType.models[house]!)
        let a=s.activeObject!
        try s.placeBuilding(house,model:BuildingType.models[house]!)
        let b=s.activeObject!
        mount(s.player(house,nil,nil,b)!)
        click(313,36)
        click(9,77)
        try verify(s.selected==a.id && s.panelSession(a.id).power,"Mapa · anterior")
        mount(s.player(house,nil,nil,a)!)
        click(338,77)
        try verify(s.selected==b.id && !s.panelSession(b.id).power,"Mapa · siguiente y retorno al apagado")
        let test=Studio(s.engine)
        let project=try test.work.contents(test.engine)
        let close="Cerrar ficha",reopen="Volver a abrir ficha"
        var isolated=Set<String>()
        let world=NativeRoute.entities.keys.filter {NativeRoute.all[NativeRoute.entities[$0]!.panel]?.world==true}.sorted()
        var rows=["GUID\tvariante\truta\tacción\tresultado"]
        var failed=0
        for (key,src) in test.engine.buildings.merging(NativeRoute.entities,uniquingKeysWith:{a,_ in a}).sorted(by:{$0.key<$1.key}) {
            for v in src.variants {
                autoreleasepool {
                    let panel=test.player(key,v.scenario,nil,nil)!
                    if test.engine.buildings[key] != nil {
                        precondition(panel.plan?.template==src.template && panel.identity==OriginalRecord.identity(key,v.scenario))
                        precondition(OriginalRecord.index[panel.identity]?.edges.isEmpty==false)
                    }
                    mount(panel,0.028)
                    func action(_ label:String,_ ok:Bool) {
                        if !ok {
                            failed+=1
                            print("REVISAR",key,v.label,src.panel,label,frames)
                            fflush(stdout)
                        }
                        rows.append([key,v.label,src.panel,label,ok ? "OK":"REVISAR"].joined(separator:"\t"))
                    }
                    let registered=panel.route?.registration?.world==true && panel.route?.buttons.contains{ b in
                        b.name=="CLOSE_BUTTON" && b.receivers.contains{
                            $0.method=="OnCloseButtonClicked" && $0.calls.contains("FrostpunkUIPanelControllerBase::Close")
                        }
                    }==true
                    if registered {
                        var ok = !panel.session.closed && frames[reopen]==nil && press(close)
                        ok = ok && panel.session.closed && frames[close]==nil && frames[reopen] != nil
                        // Una ida y vuelta por ruta. La segunda ficha tiene su propia sesión.
                        if ok && isolated.insert(src.panel).inserted {
                            let other=world.first{$0 != key && NativeRoute.entities[$0]!.panel==src.panel} ?? world.first{$0 != key}!
                            let peer=test.player(other,NativeRoute.entities[other]!.variants[0].scenario,nil,nil)!
                            mount(peer,0.04)
                            ok = peer.session !== panel.session && !peer.session.closed && frames[close] != nil && frames[reopen]==nil
                            let back=test.player(key,v.scenario,nil,nil)!
                            mount(back,0.04)
                            ok = ok && back.session === panel.session && back.session.closed && frames[close]==nil && frames[reopen] != nil
                        }
                        action(close,ok)
                        let restored=press(reopen) && !panel.session.closed && frames[close] != nil && frames[reopen]==nil
                        action(reopen,restored && panel.routeName==src.panel && panel.session.page==0)
                    } else {
                        precondition(frames[close]==nil && frames[reopen]==nil && !panel.session.closed,"Cierre sin receptor")
                    }
                    if src.panel=="CITIZEN" {
                        let name="Vista "+String(key.prefix(6))
                        let ready=press("Editar nombre") && panel.session.editingName && panel.session.draftName==panel.title
                        action("Editar nombre",ready)
                        panel.session.draftName="Deshacer"
                        action("Cancelar nombre",press("Cancelar nombre") && !panel.session.editingName && panel.session.previewName.isEmpty)
                        let again=press("Editar nombre") && panel.session.editingName
                        panel.session.draftName=name
                        spin(0.03)
                        action("Confirmar nombre",again && press("Confirmar nombre") && panel.session.previewName==name && !panel.session.editingName)
                        let peer=NativeRoute.entities.first{$0.key != key && $0.value.panel=="CITIZEN"}!.key
                        let other=test.player(peer,nil,nil,nil)!
                        let back=test.player(key,v.scenario,nil,nil)!
                        let isolated=other.session.previewName.isEmpty && back.session.previewName==name
                        action("Restaurar nombre",isolated && press("Restaurar nombre") && panel.session.previewName.isEmpty)
                    }
                    if panel.header.contains(where:{$0.name=="BUTTON_TURN_OFF"}) {
                        let id=OriginalRecord.identity(key,v.scenario)
                        let properties=OriginalRecord.index[id]!.edges
                        let flag=properties.first{$0[0]=="PlaceActivity" && $0[1]=="Can be turned off"}?[2]
                        let expected=flag.map{$0=="True"} ?? properties.contains{$0[0]=="Componente" && $0[1]=="Building"}
                        precondition(panel.session.power)
                        click(313,36,0.014)
                        if expected {
                            action("Apagar",!panel.session.power)
                            click(313,36,0.014)
                            action("Encender",panel.session.power)
                        } else {
                            action("Sin interruptor",panel.session.power && !panel.canSwitchOff)
                        }
                    }
                    if panel.labels.count>1 {
                        for i in Array(panel.labels.indices.dropFirst())+[0] {
                            let x=174-155+310*(CGFloat(i)+0.5)/CGFloat(panel.labels.count)
                            click(x,234,0.02)
                            action(panel.tabKeys[i],panel.session.page==i)
                        }
                    }
                    if panel.has("REVEAL_BUTTON") && src.panel=="EXPEDITION_SITE" {
                        let expectedY:CGFloat=panel.supports("BUILD_OUTPOST_BUTTON","OnBuildOutpostButtonClicked") && src.components.contains("OutpostSlot") ? 457:499
                        let aligned=frames["Explorar en el banco"].map{abs($0.midX-174)<2 && abs($0.midY-expectedY)<4} ?? false
                        let pressed=press("Explorar en el banco")
                        let next=src.components.contains("SettlementSlot") ? "FULL_SETTLEMENT_SUBPANEL_NEW":"EXPEDITION_SITE"
                        action("Explorar en el banco",aligned && pressed && panel.session.visited && panel.routeName==next)
                        panel.session.explore(false)
                        precondition(panel.routeName==src.panel)
                    }
                }
            }
        }
        let unchanged=try test.work.contents(test.engine)
        try verify(project==unchanged,"Matriz sin cambios de proyecto")
        print("Cierre y retorno A/B/A",isolated.sorted())
        try rows.joined(separator:"\n").write(to:out.appendingPathComponent("Pulsaciones.tsv"),atomically:true,encoding:.utf8)
        print(rows.count-1,"pulsaciones · pendientes",failed)
        try verify(failed==0,"Matriz de pulsaciones")
    }
}
