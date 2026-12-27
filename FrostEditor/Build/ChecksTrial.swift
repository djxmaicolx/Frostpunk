import SwiftUI
import WebKit

struct TrialFrames:PreferenceKey {
    static var defaultValue=[String:CGRect]()
    static func reduce(value:inout [String:CGRect],nextValue:()->[String:CGRect]) {
        value.merge(nextValue()){a,_ in a}
    }
}
@main @MainActor struct ChecksTrial {
    static func main() {
        do {try exercise()}
        catch {print("ERROR",error.localizedDescription);exit(1)}
    }
    static func exercise() throws {
        setbuf(stdout,nil)
        let threeD = !CommandLine.arguments.contains("--plano")
        NSApplication.shared.appearance=NSAppearance(named:.darkAqua)
        let out=URL(fileURLWithPath:CommandLine.arguments[1])
        let s=Studio(try Engine(EditorRuntime.cache))
        if CommandLine.arguments.contains("--estados") {try switches(s.engine,out);return}
        if !CommandLine.arguments.contains("--solo-original") {try areas(s.engine)}
        if CommandLine.arguments.contains("--parcelas") {return}
        let home=s.engine.maps.first{$0.id=="13c36b98"}!
        s.maps=History(MapFile(scene:home.id,sha:home.sha))
        s.section = .map
        let key="59b3ef3d8505aea51a45828da82a1c3d"
        let name=s.items[key]!.name
        let previous=try s.work.contents(s.engine)
        let size=NSSize(width:1290,height:890)
        let window=NSWindow(contentRect:NSRect(origin:.zero,size:size),styleMask:.borderless,backing:.buffered,defer:false)
        var frames=[String:CGRect]()
        let host=NSHostingView(rootView:MapScreen(s:s,preferred:threeD ? .three:.plan).environment(\.gameArt,GameInterface(folder:EditorRuntime.cache)).background(ink).preferredColorScheme(.dark).onPreferenceChange(TrialFrames.self){frames=$0})
        window.contentView=host
        window.setContentSize(size)
        window.setFrameOrigin(NSPoint(x:-3000,y:-3000))
        window.isReleasedWhenClosed=false
        window.orderBack(nil)
        func spin(_ t:Double=0.15){RunLoop.main.run(until:Date().addingTimeInterval(t));host.layoutSubtreeIfNeeded()}
        func check(_ ok:Bool,_ what:String) throws {
            print(ok ? "OK":"ERROR",what,s.trial.clock,s.trialMessage,s.trial.notice)
            fflush(stdout)
            if !ok {throw Problem(what)}
        }
        func picture(_ label:String) throws {
            spin()
            guard let img=host.bitmapImageRepForCachingDisplay(in:host.bounds) else {throw Problem("Captura")}
            host.cacheDisplay(in:host.bounds,to:img)
            try img.representation(using:.png,properties:[:])!.write(to:out.appendingPathComponent(label+".png"))
        }
        func press(_ label:String,_ occurrence:Int=0) throws {
            spin()
            let target=["Máx.":"Máx. Obreros","Apagar":"Encendido","Encender":"Encendido","Pausa":"Reloj"][label] ?? label
            guard let rect=frames[target] else {
                print("Acciones",frames);fflush(stdout)
                try picture("Bloqueo")
                throw Problem("Falta acción "+label)
            }
            click(NSPoint(x:rect.midX,y:size.height-rect.midY))
        }
        func click(_ point:CGPoint) {
            for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
                let event=NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
                window.sendEvent(event);spin(0.06)
            }
        }
        func surface(_ node:NSView)->WKWebView? {
            if let input=node as? WKWebView {return input}
            for child in node.subviews {if let found=surface(child){return found}}
            return nil
        }
        func terrain(_ test:String) throws {
            let deadline=Date().addingTimeInterval(32)
            repeat {
                spin(0.1)
                guard let input=surface(host) else{continue}
                var result:Bool?
                input.evaluateJavaScript("typeof state==='object'&&state.trial!==undefined&&gpu.ready()&&("+test+")"){value,_ in result=value as? Bool ?? false}
                while result==nil && Date()<deadline {spin(0.04)}
                if result==true{return}
            } while Date()<deadline
            try picture("Bloqueo-terreno")
            throw Problem("Falta la imagen 3D de la prueba")
        }
        func tap(_ pos:[Double],when condition:String) throws {
            try terrain("""
            (()=>{if(!(\(condition)))return false;
              draw();const q=screen([\(pos[0]),\(pos[1])]),r=layer.getBoundingClientRect();
              if(!q||absent(...q))return false;
              const e={clientX:r.left+(q[0]+(zoomWidth-1512)/2)*r.width/zoomWidth,clientY:r.top+q[1]*r.width/zoomWidth,button:0};
              start(e);finish(e);return true})()
            """)
        }
        spin(0.6)
        if CommandLine.arguments.contains("--muelles") {
            _=try docks(s,press,picture)
            window.close()
            return
        }
        if CommandLine.arguments.contains("--custodia") {
            try custody(s,press,picture)
            window.close()
            return
        }
        if CommandLine.arguments.contains("--comunidad") {
            try community(s,press,picture)
            window.close()
            return
        }
        if CommandLine.arguments.contains("--envios") {
            try telegraph(s,press,picture)
            window.close()
            return
        }
        if CommandLine.arguments.contains("--expediciones") {
            try expeditions(s,press,picture)
            window.close()
            return
        }
        try press("Iniciar prueba")
        if threeD {
            try terrain("map.id==='13c36b98'&&!gpu.error()")
        }
        try check(s.trial.active && s.trial.paused,"Inicio en pausa")
        let start=s.trial.minutes
        let workers=s.trial.workers
        let wood=s.trial.stock["wood"]!
        let food=s.trial.stock["raw_food"]!
        let rations=s.trial.stock["food_rations"]!
        print("Inicial",wood,food,rations,workers)
        s.trialChoice=key
        try press("Construir en hueco libre")
        if threeD {
            guard let first=s.activeObject else {throw Problem("Sin sector de referencia")}
            try press("Cancelar obra")
            try check(s.trial.stock["wood"]==wood && s.allObjects.isEmpty,"Cancelación completa antes de colocar en 3D")
            s.trialChoice=key
            try tap(first.pos,when:"state.trial.length>0&&state.added.length===0")
            spin()
            try check(s.activeObject != nil && s.allObjects.count==1,"Clic sobre el terreno 3D · sector de obra")
        }
        guard let id=s.activeObject?.id else {throw Problem(s.trialMessage)}
        func current()->TestCity.Unit {s.trial.units[id]!}
        try check(current().building && s.trial.reserved["wood"]==20 && s.trial.stock["wood"]==wood-20 && current().street,"Obra de "+name+" · madera −20 con calle")
        try press("+15 min")
        try check(abs(current().progress-1/6.0)<1e-6,"15/90 minutos")
        try picture("Obra")
        if threeD {
            s.selected=nil
            let object=s.allObjects.first{$0.id==id}!
            try tap(object.pos,when:"state.added.length===1&&state.selected===''")
            spin()
            try check(s.selected==id && current().progress==1/6.0,"3D · selección de la malla en obras sin repetir órdenes")
        }
        try press("Pausar")
        try press("+15 min")
        try check(current().paused && abs(current().progress-1/6.0)<1e-6,"Pausa de obra")
        try press("Reanudar",0)
        if s.trial.paused {try press("Reloj")}
        spin(0.8)
        try press("Pausa")
        let paused=s.trial.minutes
        let progress=current().progress
        spin(0.7)
        try check(s.trial.minutes==paused && paused>start+30 && current().progress==progress,"Reloj global y pausa")
        if current().paused {try press("Reanudar",0)}
        if !s.trial.paused {try press("Pausa")}
        s.stepTrial(Int(((1-current().progress)*90).rounded()))
        try check(!current().building && current().limit==5 && s.trial.reserved["wood",default:0]==0,"Fin de obra")
        try picture("Personal")
        try press("Máx.")
        try check(current().workers==5 && s.trial.workers==workers-5,"Asignación 5")
        try check(current().hasBoiler && current().hasEmergency && !current().boiler,"Acciones declaradas del Comedor")
        try press("+1 h")
        print("Resultado",s.trial.stock,current().produced,s.trial.status(id))
        try check(s.trial.stock["raw_food"]==food-20 && s.trial.stock["food_rations"]==rations+40,"10 ciclos · 20 crudos → 40 raciones")
        try picture("Produccion")
        try press("Página 1")
        try check(s.player(key,nil,nil,s.activeObject!)?.tab=="FOOD_ECONOMY","Balance alimentario de la ciudad")
        try press("Página 2")
        try check(s.player(key,nil,nil,s.activeObject!)?.tab=="WORKER_DETAILS","Ficha del personal")
        try press("Página 0")
        try press("Apagar")
        try press("+15 min")
        try check(s.trial.stock["food_rations"]==rations+40 && !current().power,"Apagado")
        try press("Encender")
        for _ in 0..<5 {try press("Retirar Obreros")}
        s.stepTrial(15)
        try check(current().staff==0 && s.trial.workers==workers && s.trial.stock["food_rations"]==rations+40,"Sin personal")
        try press("Máx.")
        s.trial.supply("raw_food",-s.trial.stock["raw_food"]!)
        s.stepTrial(15)
        try check(s.trial.stock["food_rations"]==rations+40,"Sin insumos")
        s.trial.supply("raw_food",20)
        s.selected=nil
        for _ in 0..<4 {try press("+15 min")}
        try check(s.trial.stock["food_rations"]==rations+80 && s.trial.stock["raw_food"]==0,"Reposición · 4 × 15 min sin ficha")
        s.selected=id
        try press("Desmontar en la simulación")
        try check(current().dismantling && current().staff==0,"Desmontaje y devolución de personal")
        try press("+15 min")
        try press("+15 min")
        try check(s.trial.units[id]==nil && s.trial.stock["wood"]==wood-5,"Desmontaje completo · 15 madera")
        s.trial.supply("coal",12)
        try press("Generador")
        try press("Vapor 1")
        try press("+1 h")
        try check(s.trial.heatAvailable && s.trial.stock["coal"]==6,"Consumo del generador en su ficha · 6 carbón/h")
        try press("Vapor 0")
        try check(!s.trial.heatAvailable,"Generador apagado")
        try press("Salir de la prueba")
        let result=try s.work.contents(s.engine)
        try check(previous==result && !s.trial.active && s.allObjects.isEmpty,"Proyecto intacto")
        try chain(s,press)
        let docksEvidence=try docks(s,press,picture)
        try community(s,press,picture)
        let beacon=try expeditions(s,press,picture)
        try custody(s,press,picture)
        let (office,quantities)=try telegraph(s,press,picture)
        let row="GUID\tvariante\tefecto\tevidencia\n"+key+"\tPlantilla base\tVALIDATED\tChecksTrial · \(threeD ? "3D":"Plano") · 90 min, calle, 5 trabajadores, 20 → 40, pausa y reposición\n"
        let rules=try TestCityRules.load()
        let farm=rules.plans.first{$0.value.template=="FoodPlantation" && !$0.key.contains("@")}!.key
        let generator=NativeRoute.byName["Generator"]!
        let facts=row+farm+"\tPlantilla base\tVALIDATED\tCadena desde Mapa · 3 crudos, 2 consumidos, 4 raciones\n"+generator+"\tPlantilla base\tPARTIAL\tNivel 1 · 6 de carbón/h y apagado en ficha\n"
        let morgue=rules.plans.first{$0.value.template=="Morgue"}!.key
        let evidence=facts+office+"\tPlantilla base\tPARTIAL\tOficina · cinco filas, apoyo 40 → 34, minuto 1453, un obrero y un ingeniero con ficha cerrada\n"
            + morgue+"\tPlantilla base\tPARTIAL\tMorgue · obra, dos traslados y retirada del primero por cinco de madera\n"
            + beacon+"\tPlantilla base\tPARTIAL\tBaliza · obra, cinco obreros y 80 → 40 → 80 de madera, una hora y disolución en ciudad\n"
            + TestCity.Custody.colony+"\tPlantilla base\tPARTIAL\tMapa · CONVICTS, puesto cubierto, activar y retirar la restricción sanitaria\n"
            + TestCity.Custody.tower+"\tPlantilla base\tPARTIAL\tMapa · PANOPTICON_DETAILS, conmutación por identidad y rechazo de segunda obra\n"
        try (evidence+docksEvidence).write(to:out.appendingPathComponent("Efectos.tsv"),atomically:true,encoding:.utf8)
        var controls=["panel\tbotón\tmétodo\tevidencia\tnodo\truta"]+quantities
        for (panel,name,method,result) in [
            ("BUILDING_WORK_SITE","BUTTON_CANCEL","OnCancelButtonClicked","Cancelación y restitución de madera"),
            ("BUILDING_WORK_SITE","BUTTON_HOLD","OnHoldButtonToggled","Pausa, avance de 15 minutos y reanudación"),
            ("CANTEEN","BUTTON_TURN_OFF","OnTurnOffButtonToggled","Apagado sin producción y reactivación"),
            ("CANTEEN","DECONSTRUCT_BUTTON","OnDeconstructButtonClicked","Desmontaje y devolución de 15 de madera"),
            ("RESOURCE_PROCESSING","BLUEPRINT_ENTRY","OnBlueprintButtonClicked","Muelles I, II y III · selección de madera sin cambiar aún la producción de carbón"),
            ("RESOURCE_PROCESSING","CANCEL","OnCancelButtonClicked","Muelles I, II y III · retirar la elección y conservar la receta y la cola"),
            ("RESOURCE_PROCESSING","CONFIRM","OnConfirmButtonClicked","Muelles I, II y III · iniciar seis horas de cambio y producir una pila de madera"),
            ("EXPEDITION_BUILDING","BUTTON_ADD_SLOT","OnSendExpeditionButtonClicked","Formación local de cinco obreros y cargo de 40 de madera"),
            ("EXPEDITION_BUILDING","BUTTON_DISBAND","OnDisbandExpeditionButtonClicked","Disolución en ciudad y devolución de cinco obreros y 40 de madera"),
            ("MORGUE","ZERO_BUTTON","OnChangeRemovedBodiesButtonClicked","Cantidad a cero sin cobro"),
            ("MORGUE","MAX_BUTTON","OnChangeRemovedBodiesButtonClicked","Máximo de dos cuerpos"),
            ("MORGUE","MINUS_BUTTON","OnChangeRemovedBodiesButtonClicked","De dos cuerpos a uno"),
            ("MORGUE","PLUS_BUTTON","OnChangeRemovedBodiesButtonClicked","De cero cuerpos a uno"),
            ("MORGUE","REMOVE_BODIES_BUTTON","OnRemoveBodiesButtonClicked","Retirada del primero por cinco de madera"),
            ("TELEGRAPH_STATION","BUTTON_ADD_SLOT","OnOrderTransportClicked","Seis puntos, un obrero y un ingeniero al minuto 1453")
        ] {
            if !threeD && name=="BUTTON_CANCEL" {continue}
            guard NativeRoute.all[panel]?.handles(name,method)==true else {throw Problem("Sin receptor · "+name)}
            controls.append([panel,name,method,result,"",""].joined(separator:"\t"))
        }
        try controls.joined(separator:"\n").write(to:out.appendingPathComponent("Ordenes.tsv"),atomically:true,encoding:.utf8)
        if !CommandLine.arguments.contains("--solo-original") {try types(s,out,key,press,picture)}
        window.close()
    }
}
