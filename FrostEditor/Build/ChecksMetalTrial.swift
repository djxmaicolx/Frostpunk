import SwiftUI
import Metal

// Pulsaciones sobre el NSView que presenta la imagen. Se comprueba también el
// identificador del búfer de selección y la reutilización del fotograma.
@main @MainActor struct ChecksMetalTrial {
    static func main() {
        do {try exercise()} catch {print("ERROR",error.localizedDescription);exit(1)}
    }
    static func exercise() throws {
        NSApplication.shared.appearance=NSAppearance(named:.darkAqua)
        setbuf(stdout,nil)
        let s=Studio(try Engine(EditorRuntime.cache))
        let home=s.engine.maps.first{$0.id=="13c36b98"}!
        s.maps=History(MapFile(scene:home.id,sha:home.sha))
        s.section = .map
        let key="59b3ef3d8505aea51a45828da82a1c3d"
        let original=try s.work.contents(s.engine)
        func check(_ ok:Bool,_ what:String) throws {
            guard ok else {throw Problem(what+" · "+s.trialMessage+" · "+s.trial.notice)}
            print("OK",what)
        }
        // Obtener un sector permitido y reiniciar antes de enviar los eventos.
        s.beginTrial()
        s.trialChoice=key
        s.buildChoice()
        guard let candidate=s.activeObject else {throw Problem(s.trialMessage)}
        s.beginTrial()
        let wood=s.trial.stock["wood"]
        let size=NSSize(width:1360,height:940)
        let window=NSWindow(contentRect:NSRect(origin:.zero,size:size),styleMask:.borderless,backing:.buffered,defer:false)
        let host=NSHostingView(rootView:MapScreen(s:s).environment(\.gameArt,GameInterface(folder:EditorRuntime.cache)).background(ink).preferredColorScheme(.dark))
        window.contentView=host
        window.setContentSize(size)
        window.setFrameOrigin(NSPoint(x:-3000,y:-3000))
        window.isReleasedWhenClosed=false
        window.orderBack(nil)
        defer {window.orderOut(nil)}
        func spin(_ t:Double=0.1){RunLoop.main.run(until:Date().addingTimeInterval(t));host.layoutSubtreeIfNeeded()}
        func picture(_ name:String) throws {
            guard let folder=ProcessInfo.processInfo.environment["FROSTEDITOR_METAL_TRIAL_CAPTURES"] else {return}
            let rect=host.bounds
            guard let rep=host.bitmapImageRepForCachingDisplay(in:rect) else {throw Problem("Captura · "+name)}
            host.cacheDisplay(in:rect,to:rep)
            let url=URL(fileURLWithPath:folder).appendingPathComponent(name+".png")
            try rep.representation(using:.png,properties:[:])?.write(to:url)
        }
        func find(_ v:NSView)->MetalInputView? {
            if let input=v as? MetalInputView {return input}
            for child in v.subviews {if let input=find(child) {return input}}
            return nil
        }
        func wait(_ ready:(MetalFrame)->Bool) throws -> MetalInputView {
            for _ in 0..<300 {
                spin()
                if let input=find(host),let frame=input.frameData,ready(frame) {return input}
            }
            throw Problem("No se recibió el fotograma Metal esperado.")
        }
        func event(_ input:MetalInputView,_ type:NSEvent.EventType,_ p:CGPoint) {
            let click=NSEvent.mouseEvent(with:type,location:input.convert(p,to:nil),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
            window.sendEvent(click)
        }
        func click(_ input:MetalInputView,_ p:CGPoint) {
            event(input,.leftMouseDown,p)
            event(input,.leftMouseUp,p)
            spin()
        }
        var input=try wait{_ in true}
        spin(0.5)
        let rect=input.bounds.insetBy(dx:60,dy:80)
        let frame=input.frameData!
        try check(frame.view.hour=="07" && frame.view.trialPrecipitation?.rate==177 && TrialLighting.emitters["3543d47d"]?.rate==40,"08:00 con luz de las 07 y emisor Clear-20")
        try check(s.grid.center==s.landmarks.first{$0.id==s.grid.net.id}?.pos && s.grid.center==Array(frame.ground.profile.camera[5...6]).map(Double.init),"Generador centrado en la malla de calles y en cámara")
        guard let p=frame.screen(candidate.pos,input.bounds.size),rect.contains(p) else {throw Problem("El sector no entra en cámara")}
        let centerID=s.grid.net.id
        guard let center=input.frameData?.selection.anchor(centerID,size:input.bounds.size) else {
            throw Problem("Falta el identificador de la malla del generador")
        }
        click(input,center)
        try check(s.selected==centerID && s.trialSites[centerID]==NativeRoute.byName["Generator"],
                  "Seleccionar la ficha del generador desde su malla")
        spin(0.7)
        s.selected=nil
        spin(0.7)
        s.trialChoice=key
        spin()
        event(input,.leftMouseDown,p)
        event(input,.leftMouseDragged,CGPoint(x:p.x+18,y:p.y+12))
        event(input,.leftMouseUp,p)
        spin(0.5)
        try check(s.trial.units.isEmpty && s.trial.stock["wood"]==wood && s.trialChoice==key,"Ida y vuelta con la cámara sin colocar")
        click(input,p)
        guard let id=s.activeObject?.id else {throw Problem("No se construyó en el punto proyectado · "+s.trialMessage+" · "+String(describing:s.selected))}
        try check(s.trial.units[id]?.building==true && s.trialChoice.isEmpty && s.trial.stock["wood"]==wood.map{$0-20},"Inicio de obra con un clic en Metal")
        input=try wait{$0.selection.ids.contains(id)}
        spin(0.5)
        let placed=input.frameData!
        guard let q=placed.selection.anchor(id,size:input.bounds.size) else {throw Problem("Obra oculta o sin modelo")}
        try check(placed.selection.hit(q,size:input.bounds.size)==id,"Modelo visible con ID propio")
        s.selected=nil
        s.trialChoice=key
        spin(0.7)
        // Al cerrar la ficha crece el área de dibujo. Reproyectar con las dimensiones nuevas.
        guard let mesh=input.frameData?.selection.anchor(id,size:input.bounds.size) else {throw Problem("Falta la malla tras cerrar la ficha")}
        click(input,mesh)
        spin(0.7)
        try check(s.selected==id && s.trial.units.count==1 && s.trialChoice.isEmpty,"Seleccionar por malla sin duplicar la obra")
        let view=input.frameData!
        s.stepTrial(15)
        spin()
        try check(abs((s.trial.units[id]?.progress ?? -1)-1/6.0)<1e-6 && input.frameData?.image===view.image,"15/90 minutos, imagen y cámara conservadas")
        func indicators()->[TrialIndicator] {
            let edit=input.interaction!,size=input.bounds.size
            return edit.indicators(s,edit.markers(s,input.frameData!,size),size)
        }
        s.trial.supply("wood",100)
        s.trialChoice=key
        s.buildChoice()
        guard let second=s.activeObject?.id,second != id else {throw Problem("Segunda obra · "+s.trialMessage)}
        input=try wait{$0.selection.ids.contains(id) && $0.selection.ids.contains(second)}
        spin(0.65)
        let works=indicators().filter{$0.bar != nil}
        try picture("Obras")
        try check(works.count==2 && !works[0].bounds.intersects(works[1].bounds)
            && works.allSatisfy{input.frameData!.selection.hit($0.anchor,size:input.bounds.size)==$0.id},
            "Dos barras independientes ancladas a píxeles visibles de sus modelos")
        for owner in [id,second,id] {
            guard let bar=indicators().first(where:{$0.id==owner})?.bar else {throw Problem("Falta la barra de la obra")}
            click(input,CGPoint(x:bar.midX,y:bar.midY))
            spin(0.5)
            try check(s.selected==owner && s.trial.units.count==2,"Seleccionar por barra · "+(owner==id ? "15/90":"0/90"))
        }
        s.order(second,.cancel)
        input=try wait{!$0.selection.ids.contains(second) && $0.selection.ids.contains(id)}
        try check(indicators().compactMap{$0.bar == nil ? nil:$0.id}==[id]
            && abs((s.trial.units[id]?.progress ?? -1)-1/6.0)<1e-6,"Cancelar una obra conserva el progreso de la otra")
        s.tool = .streets
        s.streetArc=false
        spin(0.7)
        let roadView=input.frameData!
        let grid=s.grid
        for a in stride(from:0.0,to:360.0,by:10.0) where s.grid.plans.isEmpty {
            guard let from=roadView.screen(grid.point(grid.radius(grid.first),a),input.bounds.size),
                  let to=roadView.screen(grid.point(grid.radius(grid.first+3),a),input.bounds.size),
                  rect.contains(from),rect.contains(to) else {continue}
            event(input,.leftMouseDown,from)
            event(input,.leftMouseDragged,to)
            event(input,.leftMouseUp,to)
        }
        try check(s.grid.plans.count==1 && s.design.streets==nil,"Calle conectada solo en la prueba")
        s.tool = .assets
        s.trialChoice=key
        spin()
        let markers=input.interaction!.markers(s,input.frameData!,input.bounds.size)
        guard let pile=markers.first(where:{s.trial.heaps[$0.id]?.manual==true && s.trial.heaps[$0.id]?.source=="pile" && rect.contains($0.point)}) else {
            throw Problem("No hay una pila visible")
        }
        click(input,pile.point)
        try check(s.selected==pile.id && s.trial.units.count==1 && s.trialChoice.isEmpty,"Clic en una pila con construcción activa")
        s.order(id,.cancel)
        _=try wait{!$0.selection.ids.contains(id)}
        try check(s.trial.units.isEmpty && s.trialObjects.isEmpty,"La cancelación retira el modelo Metal")
        let initialView=input.frameData!.view
        s.stepTrial(90)
        let midday=try wait{$0.view.hour=="12"}
        let newView=midday.frameData!.view
        try check(initialView.turn==newView.turn && initialView.x==newView.x && initialView.z==newView.z && initialView.zoom==newView.zoom,"Cambio automático de luz sin mover la cámara")
        s.selected=pile.id
        s.trial.collect(pile.id,15)
        for _ in 0..<240 {
            if s.trial.heaps[pile.id]?.remaining==0 {break}
            s.trial.advance(60)
        }
        spin(0.7)
        try check(s.trial.heaps[pile.id]?.remaining==0 &&
                  indicators().contains{$0.id==pile.id && $0.text.contains("Agotada")},"Última unidad de una pila recogida y señalizada")
        try picture("Pila")
        s.endTrial()
        _=try wait{$0.view.trialPrecipitation==nil}
        let after=try s.work.contents(s.engine)
        try check(original==after && s.grid.plans.isEmpty,"Proyecto y calles originales intactos")
        // Otra sesión de ensayo con la tecnología y los recursos de la mina.
        var file=MapFile(scene:home.id,sha:home.sha)
        var rules=home.preset!
        rules.researched=["232aacb9286f79a363426c814351e423"]
        file.setDesign(MapDesign(rules:rules))
        s.maps=History(file)
        let configured=s.maps.now
        s.beginTrial()
        for item in ["wood","steel","steam_cores"] {s.trial.supply(item,100)}
        let mine="7f5d92438ed6d18e994473ff2014dc3d"
        s.trialChoice=mine
        try check(s.trial.active && s.choiceAreas?.count==3,"Segunda sesión con tres vetas libres")
        input=try wait{$0.view.trialPrecipitation != nil}
        spin(0.6)
        input.zoom?(0.18)
        input=try wait{$0.view.zoom<0.44}
        spin(0.6)
        func pins()->[TrialParcelPin] {
            input.interaction!.parcels(s,input.frameData!,input.bounds.size)
        }
        let stock=s.trial.stock
        try picture("Vetas")
        try check(s.choiceAreas?.count==3 && pins().count==3,"Vetas de carbón proyectadas en Metal · "+String(pins().count)+" · zoom "+String(input.frameData!.view.zoom))
        let start=pins()[0].point
        event(input,.rightMouseDown,start)
        event(input,.rightMouseUp,start)
        spin()
        try check(s.trialBindings.isEmpty && s.trial.stock==stock && s.trialChoice==mine,"Clic derecho sin consumir la veta")
        event(input,.leftMouseDown,start)
        event(input,.leftMouseDragged,CGPoint(x:start.x+20,y:start.y))
        event(input,.leftMouseUp,start)
        spin(0.65)
        try check(s.trialBindings.isEmpty && s.trial.stock==stock && s.trialChoice==mine,"Arrastre de ida y vuelta sobre la veta")
        guard let next=pins().first else {throw Problem("La veta salió de la vista")}
        event(input,.leftMouseDown,next.point)
        s.trialChoice=key
        event(input,.leftMouseUp,next.point)
        spin()
        try check(s.trial.units.isEmpty && s.trial.stock==stock,"Cambio de elección entre pulsar y soltar")
        s.trialChoice=mine
        spin(0.5)
        guard let pin=pins().first else {throw Problem("Falta la veta libre")}
        click(input,pin.point)
        guard let placedMine=s.activeObject else {throw Problem("Mina · "+s.trialMessage)}
        try check(placedMine.pos==pin.slot.pos && s.trialBindings[placedMine.id]==pin.slot.id,"La mina ocupa exactamente la veta pulsada")
        s.trialChoice=mine
        try check(s.choiceAreas?.count==2 && !pins().contains{$0.slot.id==pin.slot.id},"No hay pin en una parcela ocupada")
        s.order(placedMine.id,.cancel)
        s.trialChoice=mine
        try check(s.choiceAreas?.count==3 && pins().contains{$0.slot.id==pin.slot.id},"La cancelación devuelve el pin y la parcela")
        s.endTrial()
        try check(configured==s.maps.now && s.trialBindings.isEmpty && pins().isEmpty,"Mapa, pines y reservas al cerrar la prueba")

        // En El último otoño las referencias de cota del muelle y el eje no son el terreno.
        let autumn=s.engine.maps.first{$0.id=="0d8ed6c5"}!
        let plans=try TestCityRules.load().plans
        let dock=plans.first{$0.value.template=="DockProper_LVL1"}!
        let station=plans.first{$0.value.template=="ReloadingPostUniversal"}!
        let shaft=plans.first{$0.value.template=="Gen01_ConstructionSite"}!
        var season=autumn.preset!
        season.researched=[dock.value,station.value].flatMap{$0.gates.filter{$0.test=="technology"}.compactMap{$0.key}}
        season.hour=6
        season.minute=0
        var port=MapFile(scene:autumn.id,sha:autumn.sha)
        port.setDesign(MapDesign(rules:season))
        s.maps=History(port)
        s.trialDifficulty=1
        s.beginTrial()
        for item in ["wood","steel","steam_cores","wooden_materials"] {s.trial.supply(item,100)}
        for gate in station.value.gates+shaft.value.gates where gate.test=="unlock" || gate.test=="policy" {
            if let key=gate.key,!s.trial.known.contains(key) {s.trial.trigger(key)}
        }
        try check(s.trial.active && s.city.id==autumn.id,"Prueba de muelle y generador en El último otoño")
        input=try wait{$0.ground.profile.id==autumn.id}
        spin(0.7)
        guard let gpu=MTLCreateSystemDefaultDevice() else {throw Problem("Falta Metal")}
        let assets=try MetalAssets(gpu,EditorRuntime.cache)
        func verify(_ o:Placed,_ slot:TrialArea,_ parts:[AssetPart],_ name:String) throws {
            guard !parts.isEmpty,let y=TrialArea.height(slot.id,autumn.id),let raw=slot.height,
                  abs(Double(y)-raw)<0.0001 else {throw Problem("Modelo o cota · "+name)}
            let ground=input.frameData!.ground
            let design=MetalDesign(objects:[o],composition:[o.id:parts],referenceY:[o.id:y])
            let result=try assets.instances(design,ground)
            let a=o.rotation*Double.pi/180
            let valid=zip(result,parts).allSatisfy{ item,part in
                let m=part.matrix
                for column in 0..<4 {
                    let off=column*3,x=m[off]*o.scale,z=m[off+2]*o.scale
                    let u=x*cos(a)-z*sin(a)+(column==3 ? slot.pos[0]:0)
                    let v=m[off+1]*o.scale+(column==3 ? raw+o.elevation:0)
                    let w=x*sin(a)+z*cos(a)+(column==3 ? slot.pos[1]:0)
                    let p=item.model[column]
                    if abs(Double(p.x)-u)>0.001 || abs(Double(p.y)-v)>0.001 || abs(Double(p.z)-w)>0.001 {return false}
                }
                return item.id==o.id
            }
            try check(result.count==parts.count && valid,name+" · matrices "+String(parts.count)+" · Y "+String(y)+" · suelo "+String(ground.height(o.pos)))
            let frame=input.frameData!,size=input.bounds.size
            let hit=frame.selection.anchor(o.id,size:size).flatMap{frame.selection.hit($0,size:size)}
            try check(abs(frame.view.height-y)<0.001 && hit==o.id,
                      name+" · cámara a "+String(frame.view.height)+" y píxel visible de la pieza")
        }
        func build(_ key:String,_ name:String) throws -> (Placed,TrialArea) {
            s.selected=nil
            s.trialChoice=key
            spin(0.6)
            input=try wait{$0.ground.profile.id==autumn.id}
            let view=input.frameData!.view
            input.zoom?(1.55/(view.baseScale*view.zoom))
            input=try wait{abs($0.view.baseScale*$0.view.zoom-1.55)<0.05}
            spin(0.5)
            try picture(name+"-parcelas")
            let box=input.bounds.insetBy(dx:18,dy:66)
            guard let pin=pins().first(where:{box.contains($0.point)}),let y=pin.slot.height,
                  let point=input.frameData!.camera.screen(pin.slot.pos,height:Float(y),size:input.bounds.size) else {
                throw Problem(name+" · Pines "+String(pins().count)+" · Libres "+String(s.choiceAreas?.count ?? -1))
            }
            try check(hypot(point.x-pin.point.x,point.y-pin.point.y)<0.01,name+" · pin en la cota original")
            click(input,point)
            guard let o=s.activeObject,s.trialBindings[o.id]==pin.slot.id,o.pos==pin.slot.pos,
                  s.trial.units[o.id]?.key==key,!pin.slot.snapRotation || o.rotation==pin.slot.rotation,
                  let source=s.engine.buildings[key] else {throw Problem(name+" · "+s.trialMessage+" · "+s.trial.notice)}
            input=try wait{$0.selection.ids.contains(o.id) && $0.view.baseScale*$0.view.zoom>5}
            spin(0.6)
            try picture(name)
            try verify(o,pin.slot,source.models,name)
            return (o,pin.slot)
        }
        let (wharf,coast)=try build(dock.key,"Muelle")
        s.trialChoice=station.key
        try check(pins().isEmpty,"El muelle en obras no ofrece recarga")
        s.stepTrial(90)
        let (crane,bay)=try build(station.key,"Recarga")
        try check(bay.source==coast.source && s.trial.units[wharf.id]?.building==false,"La recarga pertenece al muelle terminado")
        s.order(crane.id,.cancel)
        let (worksSite,hole)=try build(shaft.key,"Eje")
        s.order(worksSite.id,.workers(shaft.value.workforce))
        let before=input.frameData!.image
        for _ in 0..<72 where s.trial.units[worksSite.id]?.building==true {s.stepTrial(60)}
        guard let finished=s.trial.units[worksSite.id]?.finishedTemplate,
              let parts=TrialArea.finished[finished] else {throw Problem("Falta modelo del eje acabado · "+s.trial.status(worksSite.id))}
        input=try wait{$0.image !== before && $0.selection.ids.contains(worksSite.id)}
        spin(0.8)
        try picture("Eje-terminado")
        try verify(worksSite,hole,parts,"Eje terminado")
        try check(s.trialBindings[worksSite.id]==hole.id && s.trial.units[worksSite.id]?.progress==1 &&
                  !indicators().contains{$0.id==worksSite.id && $0.bar != nil},
                  "El eje terminado conserva la parcela y pierde la barra")
        let rainID="4b63c33ac152feb2ef4b029ff744f2f1"
        let dryID="b2e557e267aae5a1c848f7046ebfa831"
        let snowID="3c1e3f1af601be85604849b73ee7da20"
        let clear=TrialLighting.precipitation(dryID,10)
        let snow=TrialLighting.precipitation(snowID,0)
        try check(clear == .dry && TrialLighting.precipitation("",10) == .dry &&
                  snow?.rate==177 && snow?.rainDepth==nil,"Seco y nieve en El último otoño")
        guard let rain=TrialLighting.precipitation(rainID,10),rain.rainDepth==5 else {
            throw Problem("Falta la cadena meteorológica de lluvia de cámara")
        }
        try check(rain.life==1.5 && rain.variation==0.5 && rain.rate==400 && rain.velocity==SIMD3(0,-10,0),
                  "EFF_RainClose_01 · 400/s, 1,5 ± 0,5 s, velocidad vertical −10")
        for _ in 0..<72 where s.trial.weatherID != rainID {s.stepTrial(60)}
        try check(s.trial.weatherID==rainID,"La previsión cambia a lluvia durante la sesión")
        input=try wait{$0.view.trialPrecipitation==rain}
        spin(0.4)
        try picture("Lluvia")
        let renderer=try TerrainRenderer(folder:EditorRuntime.cache.appendingPathComponent("Terrain"))
        var weatherView=TerrainViewpoint()
        func render(_ p:TrialPrecipitation?,_ t:Float=0)throws->Data {
            weatherView.trialPrecipitation=p
            weatherView.effectTime=t
            return try renderer.render(weatherView,width:1024,height:648)
        }
        let dryFrame=try render(clear)
        let rainFrame=try render(rain)
        let flakes=try render(snow)
        let changes=zip(dryFrame,rainFrame).reduce(0){$0+($1.0==$1.1 ? 0:1)}
        try check(changes>500 && flakes != rainFrame && flakes != dryFrame,"Metal · "+String(changes)+" canales alterados por lluvia con idéntica cámara y luz")
        let later=try render(rain,0.12)
        let repeatFrame=try render(rain)
        try check(later != rainFrame && repeatFrame==rainFrame,"Tiempo de partículas y repetición determinista")
        weatherView.layers.remove(.effects)
        let hiddenDry=try render(clear)
        let hiddenRain=try render(rain)
        try check(hiddenDry==hiddenRain,"Sin partículas la lluvia no modifica la imagen")
        s.endTrial()
        try check(s.maps.now==port && s.trialBindings.isEmpty,"El último otoño intacto al salir")
    }
}
