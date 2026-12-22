// Banco de la ventana de mapas. Los movimientos se realizan en memoria.
import SwiftUI
import WebKit

@main @MainActor struct Checks3D {
    static func main() throws {
        setbuf(stdout,nil)
        let app=NSApplication.shared
        let dir=URL(fileURLWithPath:CommandLine.arguments[1])
        let studio=Studio(try Engine(dir))
        if let source=ProcessInfo.processInfo.environment["FROSTEDITOR_CHECK_DESIGN"] {
            let cityFile=try studio.engine.loadMap(readSmall(URL(fileURLWithPath:source)))
            let project=Project(profile:studio.engine.catalog.profile,mods:["colonia_otono":Mod()])
            let bundle=ModWorkspace(project:project,active:"colonia_otono",map:cityFile,mode:"Builders",
                extras:Extras(name:"Colonia de otoño · Calles"),binaries:[:])
            let fm=FileManager.default
            let tmp=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try fm.createDirectory(at:tmp,withIntermediateDirectories:false)
            defer{try? fm.removeItem(at:tmp)}
            let destination=tmp.appendingPathComponent("colonia_otono.frostmod")
            _=try bundle.save(destination,studio.engine,previous:nil)
            let (loaded,_)=try ModWorkspace.open(destination,studio.engine)
            let files=try loaded.cookFiles(studio.engine)
            let prepared=try studio.engine.loadMap(files.first(where: { $0.key.hasSuffix(".frostdesign.json") })!.value)
            precondition(loaded.map==cityFile && loaded.excluded(studio.engine).count==1 && prepared.layout.objects.count==5)
            let zip=tmp.appendingPathComponent("demo.zip")
            print(try runCook(dir,files,.zip,zip))
            print("OK · Diseño, marcador local, validación y ZIP")
        }
        studio.section = .map
        let window=NSWindow(contentRect:NSRect(x:0,y:0,width:1160,height:690),styleMask:.borderless,backing:.buffered,defer:false)
        window.contentView=NSHostingView(rootView:MapScreen(s:studio,preferred:.three).preferredColorScheme(.dark))
        window.setFrameOrigin(NSPoint(x:-3000,y:-3000))
        window.orderBack(nil)
        let maps=studio.engine.maps.filter{$0.titles["campaign"] != nil}
        precondition(maps.count==6)
        func web(_ v:NSView)->WKWebView?{
            if let w=v as? WKWebView{return w}
            for child in v.subviews {if let found=web(child){return found}}
            return nil
        }
        func after(_ time:Double,_ f:@escaping ()->Void){DispatchQueue.main.asyncAfter(deadline:.now()+time){f()}}
        func run(_ code:String,_ callback:@escaping ()->Void) {
            guard let page=web(window.contentView!) else{print("No hay vista 3D");exit(1)}
            page.evaluateJavaScript(code){ result,error in
                if let error=error{print(error);exit(1)}
                print(result ?? "sin salida")
                callback()
            }
        }
        func event(_ key:String,_ down:Bool=true,_ flags:NSEvent.ModifierFlags=[])->NSEvent{
            NSEvent.keyEvent(with:down ? .keyDown:.keyUp, location:.zero,modifierFlags:flags,
                timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,
                characters:key,charactersIgnoringModifiers:key,isARepeat:false,keyCode:0)!
        }
        let testKeys=MapKeyboard()
        testKeys.view=window.contentView
        precondition(!testKeys.consume(event("s",true,.command)))
        precondition(!testKeys.consume(event("x")))
        precondition(!testKeys.consume(event("q")))
        var turn=0.0
        testKeys.direction={_,_,value in turn=value}
        precondition(!testKeys.consume(event("q",true,.command)))
        precondition(testKeys.consume(event("q")) && turn==1)
        precondition(testKeys.consume(event("e")) && turn==0)
        precondition(testKeys.consume(event("q",false)) && turn == -1)
        testKeys.reset()
        precondition(turn==0)
        precondition(testKeys.consume(event("w")) && testKeys.consume(event("d")))
        precondition(abs(hypot(testKeys.vector.0,testKeys.vector.1)-1)<0.00001)
        precondition(testKeys.consume(event("w",false)) && testKeys.vector.0==1)
        testKeys.reset()
        precondition(testKeys.vector.0==0 && testKeys.vector.1==0)
        precondition(!testKeys.consume(event(" ")))
        testKeys.fly={_,_,_ in}
        precondition(testKeys.consume(event(" ")) && testKeys.vertical == 1 && testKeys.consume(event(" ",false)))
        precondition(testKeys.consume(event("c")) && testKeys.vertical == -1 && testKeys.consume(event("c",false)))
        precondition(!testKeys.consume(event("c",true,.command)))
        func proof(_ name:String) {
            guard let base=ProcessInfo.processInfo.environment["FROSTEDITOR_CHECK_DIR"],
                  let view=window.contentView,
                  let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds) else{return}
            view.cacheDisplay(in:view.bounds,to:bitmap)
            try? bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:base+"/"+name+".png"))
        }
        func workshop(){
            studio.section = .workshop
            studio.extra.rows=[TableRow(kind:.law,key:"turnos")]
            window.contentView=NSHostingView(rootView:VStack(spacing:0){NavBar(s:studio);Workshop(s:studio)}.background(ink).tint(ice).preferredColorScheme(.dark))
            func tab(_ i:Int){
                studio.workshopTab=i
                after(0.5){
                    proof("Workshop"+String(i))
                    if i<3 {tab(i+1)} else {print("OK · Cuatro paneles de proyecto");exit(0)}
                }
            }
            tab(0)
        }
        func mesh(_ next:@escaping ()->Void){
            let asset=LocalAsset(name:"Triángulo",png:false)
            let vertices:[Float]=[-2,0,-1,0,1,0,0,0, 0,0,2,0,1,0,0,1, 2,0,-1,0,1,0,1,0]
            studio.binaries[asset.id]=vertices.withUnsafeBytes{Data($0)}
            studio.extra.assets=[asset]
            studio.commitStroke([[10,10],[13,13]])
            studio.extra.brushes[0].tool = .raise
            precondition(studio.placeImport(asset.id,[12,12]))
            let id=studio.selected!
            studio.extra.aligned=[id];studio.extra.climate.snow=0.25
            after(1){
                run("""
                  draw();
                  (()=>{
                    const item=state.added.find(o=>o.id===state.selected);
                    if(!item?.align||!scene.nodes.some(n=>n[4]===item.id)||gpu.error())throw Error('Malla importada');
                    const grip=hits.find(h=>h.gizmo==='turn');
                    if(!grip)throw Error('Giro');
                    const box=layer.getBoundingClientRect();
                    const e={clientX:box.left+(grip.a+(zoomWidth-1512)/2)*box.width/zoomWidth,clientY:box.top+grip.b*box.width/zoomWidth};
                    start(e);finish({...e,clientX:e.clientX+30});
                    return 'OK · Malla importada, normal y giro';
                  })()
                  """){
                    after(0.6){
                        precondition(studio.extra.instances[0].rotation>0)
                        studio.extra=Extras();studio.binaries=[:]
                        studio.outliner=false;studio.selected=nil
                        next()
                    }
                }
            }
        }
        func design(){
            let city=maps.first{$0.id=="0d8ed6c5"}!
            studio.chooseCity(city)
            studio.tool = .assets
            after(2.4){
                run("""
                (()=>{
                    draw();
                    if(map.id!=='0d8ed6c5'||state.grid.reserve!==50||!state.grid.bands.length||!polarLayer)throw Error('Malla polar');
                    const q=project([55,altitude(55,0),0]);
                    if(!q)throw Error('Punto de prueba');
                    const r=layer.getBoundingClientRect();
                    const d=new DataTransfer();
                    d.setData('text/plain','frostasset:740303b2');
                    layer.dispatchEvent(new DragEvent('drop',{dataTransfer:d,clientX:r.left+(q[0]+(zoomWidth-1512)/2)*r.width/zoomWidth,clientY:r.top+q[1]*r.width/zoomWidth}));
                    return 'Inserción';
                })()
                """){
                    after(1){
                        guard var o=studio.activeObject,o.asset=="740303b2" else{print("No llegó el objeto");exit(1)}
                        precondition(o.polar != nil);o.elevation=3
                        studio.replaceObject(o)
                        studio.updateDesign{$0.rules=city.preset;$0.rules?.hour=12}
                        after(1){
                            run("""
                            draw();
                            if(state.added.length!==1||!scene.nodes.some(n=>n[4]===state.added[0].id)||gpu.error()||
                               state.added[0].height!==3||state.grid.newLots.length!==1)throw Error('Vista del diseño');
                            'OK · Malla polar, altura y dibujo'
                            """){
                                if let base=ProcessInfo.processInfo.environment["FROSTEDITOR_CHECK_DIR"] {
                                    web(window.contentView!)?.takeSnapshot(with:nil) { image,_ in
                                        guard let data=image?.tiffRepresentation else{return}
                                        try? NSBitmapImageRep(data:data)?.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:base+"/Campaña.png"))
                                    }
                                }
                                mesh { studio.tool = .zones
                                after(0.7){
                                    proof("Plano");studio.vertex=0
                                    var p=studio.zones[0][0];p[0]+=0.01
                                    studio.moveVertex(p)
                                    precondition(studio.zones[0][0]==p)
                                    studio.tool = .start
                                    after(0.6){
                                        let result=try? studio.engine.loadMap(encode(studio.maps.now))
                                        precondition(result==studio.maps.now && result?.design?.rules?.hour==12)
                                        let count=studio.scenePast.count
                                        precondition(count>0)
                                        for step in 1...count {
                                            studio.undo()
                                            precondition(studio.scenePast.count==count-step && studio.sceneFuture.count==step)
                                        }
                                        precondition(!studio.maps.dirty && studio.design.objects.isEmpty)
                                        studio.undo(true);precondition(studio.design.objects.count==1);studio.undo()
                                        studio.chooseCity(studio.engine.maps.first{$0.titles["campaign"]==nil}!)
                                        after(0.5){precondition(web(window.contentView!)==nil);print("OK · 6 campañas, diseño, zonas, inicio y regreso al plano");workshop()}
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        func inspect(_ i:Int){
            if i==maps.count{design();return}
            studio.chooseCity(maps[i])
            after(2.1){
                guard let page=web(window.contentView!),let bridge=page.navigationDelegate as? City3D.Coordinator else{exit(1)}
                precondition(bridge.keyboard.consume(event("w")))
                precondition(bridge.keyboard.consume(event("d")))
                precondition(bridge.keyboard.consume(event("q")))
                run("""
                draw();
                if(map.id!=='\(maps[i].id)'||gpu.error()||!gpu.ready()||state.points.some(p=>!objects.has(p.id)))throw Error('Datos o GPU');
                (()=>{
                    if(axis[0]<.7||axis[1]>-.7||axis[2]!==1)throw Error('Enlace de teclado');
                    cancelAnimationFrame(walking);
                    const start=cam.slice();
                    walk(lastStep+60);
                    const dx=cam[5]-start[5],dz=cam[6]-start[6],a=cam[0]*PI/180;
                    if(!(dx*cos(a)+dz*sin(a)>0&&dx*sin(a)-dz*cos(a)<0))throw Error('Dirección WASD');
                    navigate(0,0);
                    if(walking||$('speed').value!=='3'||Math.abs((cam[0]-start[0]+360)%360-5.4)>.001)throw Error('Giro Q');
                    const base=cam.slice();
                    navigate(0,0,-1);cancelAnimationFrame(walking);walk(lastStep+60);navigate(0,0);
                    if(Math.abs(sin((cam[0]-start[0])*PI/180))>.00001||cam[5]!==base[5]||cam[6]!==base[6])throw Error('Pivote E');
                    for(const scale of [1,2,3,5]){
                      $('speed').value=String(scale);cam=start.slice();
                      navigate(1,0);cancelAnimationFrame(walking);walk(lastStep+60);navigate(0,0);
                      if(Math.abs(hypot(cam[5]-start[5],cam[6]-start[6])-hypot(dx,dz)*scale/3)>.001)throw Error('Velocidad');
                    }
                    $('speed').value='3';
                    $('network').click();
                    for(const h of Object.keys(map.lighting.presets)){
                        $('hour').value=h;draw();
                        if(gpu.error())throw Error('Perfil '+h);
                    }
                    $('hour').value=map.lighting.initial;
                    if(!$('heat').hidden){
                        const old=hot;
                        $('heat').click();draw();
                        if(old===hot||gpu.error())throw Error('Generador');
                        $('heat').click();
                    }
                    $('network').click();
                    if(animated)$('motion').click();
                    const t=elapsed;draw();
                    if(elapsed!==t||animated||network)throw Error('Pausa');
                    $('motion').click();
                    $('second').click();$('compare').click();draw();
                    if(map.detail){
                      navigate(0,-1);
                      if(walking)throw Error('Comparar debe bloquear la cámara');
                    }else if(mix||$('photo').hasAttribute('src'))throw Error('Referencia ausente');
                })();

                map.title+' · '+state.points.length+' puntos · '+canvas.width+' × '+canvas.height
                """){
                    precondition(bridge.keyboard.consume(event("w",false)))
                    precondition(bridge.keyboard.consume(event("d",false)))
                    precondition(bridge.keyboard.consume(event("q",false)))
                    after(0.4){
                        run("""
                        if(map.detail){
                          if(!mix||$('photo').naturalWidth!==1512)throw Error('Referencia');
                          $('compare').click();
                        }else if(mix)throw Error('Comparación sin imagen');
                        $('general').click();if(!pins)$('pins').click();draw();
                        (()=>{
                          const r=layer.getBoundingClientRect(),k=r.width/zoomWidth,offset=(zoomWidth-1512)/2;
                          const event=(x,y)=>({clientX:r.left+(x+offset)*k,clientY:r.top+y*k});
                          const marker=hits.find(v=>v.b>130&&v.b<800);
                          const test=event(marker.a,marker.b);
                          start(test);move({...test,clientX:test.clientX+20});draw();
                          if(!drag?.target||gpu.error())throw Error('Previsualización');
                          window.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape'}));
                          if(drag)throw Error('Cancelar edición');
                          // Probar el pase de mallas sin que intervengan los marcadores.
                          hits=[];
                          for(const h of state.points){
                            const [x,z]=local(position(h));
                            const q=project([x,altitude(x,z)+.4,z]);
                            if(!q||absent(...q)||q[1]<100||q[1]>830)continue;
                            const e=event(...q);
                            start(e);
                            if(drag.hit){
                              const kind=drag.hit.p.kind;
                              finish({...e,clientX:e.clientX+18});return 'Malla · '+kind;
                            }
                            cancel();
                          }
                          throw Error('Ninguna malla seleccionable');
                        })()
                        """){
                            after(0.6){
                                guard studio.maps.now.moves.count==1,studio.selected != nil else{print("Arrastre fallido");exit(1)}
                                do{
                                    let loaded=try studio.engine.loadMap(encode(studio.maps.now))
                                    precondition(loaded==studio.maps.now)
                                }catch{print(error);exit(1)}
                                studio.filter="Cambios"
                                after(0.35){
                                    run("draw(); if(state.filter!=='Cambios'||hits.length!==1||gpu.error())throw Error('Filtro'); state.selected"){
                                        studio.undo()
                                        precondition(!studio.maps.dirty)
                                        after(0.4){
                                            run("draw(); if(Object.keys(state.moves).length)throw Error('Deshacer'); 'OK'"){
                                                studio.undo(true);precondition(studio.maps.now.moves.count==1)
                                                studio.undo();inspect(i+1)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        if ProcessInfo.processInfo.environment["FROSTEDITOR_CHECK_METAL"]=="1" {
            studio.chooseCity(maps.first{$0.id=="0d8ed6c5"}!)
            studio.showGrid=false
            let screen=MapScreen(s:studio)
            precondition(screen.lab)
            window.contentView=NSHostingView(rootView:VStack(spacing:0){NavBar(s:studio);screen}.background(ink).tint(ice).preferredColorScheme(.dark))
            window.setContentSize(NSSize(width:1160,height:755))
            after(4){
                proof("Metal")
                guard let view=window.contentView,let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds) else{exit(1)}
                view.cacheDisplay(in:view.bounds,to:bitmap)
                var levels=Set<Int>()
                for x in 50..<85 {
                    for y in 25..<75 {
                        if let rgb=bitmap.colorAt(x:bitmap.pixelsWide*x/100,y:bitmap.pixelsHigh*y/100)?.usingColorSpace(.deviceRGB) {
                            levels.insert(Int(rgb.greenComponent*255))
                        }
                    }
                }
                print("Metal · niveles de verde en el centro de la ventana",levels.count)
                precondition(levels.count>40)
                Task { @MainActor in
                    do {
                        if ProcessInfo.processInfo.environment["FROSTEDITOR_CHECK_EDIT_ONLY"] != "1" {
                            try await switchCities(window,studio,proof)
                        }
                        try await editing(window,studio,proof)
                        exit(0)
                    } catch {print(error);exit(1)}
                }

            }
        } else if let source=ProcessInfo.processInfo.environment["FROSTEDITOR_CHECK_POLAR"],
           let base=ProcessInfo.processInfo.environment["FROSTEDITOR_CHECK_DIR"] {
            let file=try studio.engine.loadMap(readSmall(URL(fileURLWithPath:source)))
            let target=maps.first{$0.id==file.scene}!
            studio.chooseCity(target)
            studio.maps=History(file)
            studio.showGrid=true
            studio.tool = .streets
            func dragStreet(_ a:Int,_ b:Int,_ r:Int,_ t:Int,_ next:@escaping ()->Void) {
                run("""
                    (()=>{
                      const box=layer.getBoundingClientRect();
                      function eventAt(radius,angle){
                        const theta=angle*PI/180,x=radius*cos(theta),z=radius*sin(theta);
                        const q=project([x,altitude(x,z),z]);
                        return {clientX:box.left+(q[0]+(zoomWidth-1512)/2)*box.width/zoomWidth,clientY:box.top+q[1]*box.width/zoomWidth};
                      }
                      start(eventAt(\(r),\(a)));
                      if(!drag.street)throw Error('Herramienta Calles');
                      move(eventAt(\(t),\(b)));draw();finish(eventAt(\(t),\(b)));
                      return 'Trazo 3D';
                    })()
                    """){after(0.55,next)}
            }
            func tryDrawing() {
                if file.design?.streets != nil {exit(0)}
                dragStreet(340,340,20,50){
                    precondition(studio.grid.plans.count==1)
                    studio.streetArc=true
                    after(0.5){
                        dragStreet(324,356,50,50){
                            precondition(studio.grid.plans.count==2 && studio.grid.contacts==3)
                            studio.undo();precondition(studio.grid.plans.count==1)
                            studio.undo(true);precondition(studio.grid.contacts==3)
                            print("OK · radial, arco, tres contactos, deshacer y rehacer en 3D")
                            exit(0)
                        }
                    }
                }
            }
            after(3.0){
                run("""
                    if(state.grid.reserve!==50 || state.grid.newLots.length!==3)throw Error('Sectores');
                    free();cam[0]=0;cam[1]=7.1;cam[2]=0.86;cam[5]=12;cam[6]=0;cam[7]=canvas.height/2;
                    draw();if(gpu.error())throw Error('Dibujo');'Colonia · tres sectores'
                    """) {
                    after(0.5) {
                        proof("Panel");web(window.contentView!)?.takeSnapshot(with:nil) { image,error in
                            guard let data=image?.tiffRepresentation,
                                let png=NSBitmapImageRep(data:data)?.representation(using:.png,properties:[:])
                            else{print(error as Any);exit(1)}
                            do {try png.write(to:URL(fileURLWithPath:base+"/Colonia.png"));tryDrawing()}
                            catch {print(error);exit(1)}
                        }
                    }
                }
            }
        } else {after(1.5){inspect(0)}}
        after(140){exit(2)}
        app.run()
    }
    static func switchCities(_ window:NSWindow,_ studio:Studio,_ proof:(String)->Void) async throws {
        func input(_ v:NSView)->MetalInputView? {
            if let input=v as? MetalInputView {return input}
            for child in v.subviews {if let result=input(child){return result}}
            return nil
        }
        let autumn=studio.city
        for city in studio.engine.maps.filter({$0.id != autumn.id}) + [autumn] {
            precondition(city.mapViews.first == .metal && city.mapViews.contains(.plan))
            precondition(city.mapViews.contains(.three) == (city.preset != nil))
            studio.chooseCity(city)
            for mode in city.preset == nil ? ["Endurance","Builders"] : ["Endurance"] {
                studio.mode=mode
                var ready=false
                for _ in 0..<120 {
                    try await Task.sleep(for:.milliseconds(100))
                    guard let view=input(window.contentView!),let frame=view.frameData,
                      frame.ground.profile.sha==city.sha,frame.active.hasPrefix("Builders") == (mode=="Builders")
                      else {continue}
                    precondition(frame.view.baseAngle==frame.ground.profile.camera[0])
                    let ids=Set(city.points.map(\.id))
                    precondition(!ids.isDisjoint(with:frame.selection.ids))
                    precondition(frame.inactive.isDisjoint(with:frame.selection.ids))
                    if city.id=="d6a6e392" || city.id=="814a3248" { proof("Ventana "+city.name(mode)+" "+mode) }
                    if city.id != autumn.id {
                        let size=view.bounds.size
                        if city.id == "13c36b98",let edit = view.interaction {
                            if frame.view.zoom > 0.45 { view.zoom?(0.38); continue }
                            studio.filter = "Acero"
                            try await Task.sleep(for:.milliseconds(300))
                            proof("Nuevo hogar · Selección de acero")
                            let piles = edit.markers(studio,frame,size)
                            precondition(piles.count == 3)
                            for m in piles {
                                let end = CGPoint(x:m.point.x+10,y:m.point.y+5)
                                view.begin?(m.point,[],false)
                                precondition(studio.selected==m.id)
                                view.change?(end)
                                view.finish?(end)
                                precondition(studio.maps.now.moves[m.id] != nil)
                                studio.undo()
                            }
                            studio.selected=nil
                            studio.filter="Todos"
                            print("OK · Tres pilas de acero, movimiento y deshacer")
                        }
                        var hit:(String,CGPoint)?
                        scan: for y in stride(from:70,to:Int(size.height)-50,by:3) {
                            for x in stride(from:25,to:Int(size.width)-25,by:3) {
                                let point=CGPoint(x:x,y:y)
                                if let id=frame.selection.hit(point,size:size),ids.contains(id) {
                                    hit=(id,point)
                                    break scan
                                }
                            }
                        }
                        if hit == nil && frame.view.zoom > 0.4 {
                            view.zoom?(0.38)
                            continue
                        }
                        guard let (id,point)=hit else {throw Problem("Sin malla de recurso visible en "+city.name(mode))}
                        let end=CGPoint(x:point.x+14,y:point.y+9)
                        view.begin?(point,[],false)
                        view.change?(end)
                        view.finish?(end)
                        guard studio.selected==id,studio.maps.now.moves[id] != nil else {
                            throw Problem("Fallo al mover en "+city.name(mode))
                        }
                        let restored=try studio.engine.loadMap(encode(studio.maps.now))
                        precondition(restored==studio.maps.now)
                        studio.undo()
                        studio.selected=nil
                        precondition(!studio.maps.dirty && studio.maps.now.moves.isEmpty)
                        print("OK · Arrastre, lectura y deshacer",city.name(mode),mode)
                    }
                    print("Ventana",city.name(mode),mode,frame.active,frame.selection.ids.count)
                    ready=true
                    break
                }
                if !ready {throw Problem("Sin fotograma de "+city.name(mode)+" "+mode)}
            }
        }
        try await Task.sleep(for:.milliseconds(700))
    }
    static func editing(_ window:NSWindow,_ studio:Studio,_ proof:(String)->Void) async throws {
        func find(_ v:NSView)->MetalInputView? {
            if let input=v as? MetalInputView {return input}
            for child in v.subviews {if let result=find(child){return result}}
            return nil
        }
        func pause(_ ms:Int=250)async throws {try await Task.sleep(for:.milliseconds(ms))}
        guard let v=find(window.contentView!),let edit=v.interaction,v.frameData != nil,
          let keys=v.keyboard else {throw Problem("Falta la superficie Metal")}
        var size:CGSize {v.bounds.size}
        var frame:MetalFrame {v.frameData!}
        func checkPanel() {
            let bounds=v.convert(v.bounds,to:window.contentView)
            let panel=window.contentView!.bounds
            print("Panel Metal",bounds,"textura",frame.image.width,frame.image.height)
            precondition(abs(bounds.minX-269)<1 && abs(bounds.maxX-panel.maxX)<1)
            // Barra principal 71, cabecera 62, divisor y filtros 41. Pie 36 + 1 + 62.
            precondition(abs(bounds.minY-174)<2 && abs(bounds.maxY-(panel.maxY-99))<2)
            precondition(abs(size.width/size.height-Double(frame.image.width)/Double(frame.image.height))<0.002)
            precondition(frame.image.width==frame.selection.texture.width && frame.image.height==frame.selection.texture.height)
        }
        checkPanel()
        window.setContentSize(NSSize(width:1512,height:810))
        try await pause(900)
        checkPanel()
        proof("Metal panorámico")
        func at(_ world:[Double])->CGPoint {frame.screen(world,size)!}
        func click(_ type:NSEvent.EventType,_ p:CGPoint) {
            let location=v.convert(p,to:nil)
            let event=NSEvent.mouseEvent(with:type,location:location,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
            switch type {
            case .leftMouseDown:v.mouseDown(with:event)
            case .leftMouseDragged:v.mouseDragged(with:event)
            case .leftMouseUp:v.mouseUp(with:event)
            case .rightMouseDragged:v.rightMouseDragged(with:event)
            case .rightMouseUp:v.rightMouseUp(with:event)
            default:v.rightMouseDown(with:event)
            }
        }
        func drag(_ a:CGPoint,_ b:CGPoint) {
            click(.leftMouseDown,a);click(.leftMouseDragged,b);click(.leftMouseUp,b)
        }
        let markers=studio.city.points
        precondition(markers.count==88 && markers.allSatisfy{frame.layers[$0.id] != nil})
        var hits=[String:CGPoint]()
        let ids=Set(markers.map(\.id))
        for i in stride(from:15,to:Int(size.width)-15,by:4) {
            for j in stride(from:64,to:Int(size.height)-40,by:4) {
                let p=CGPoint(x:i,y:j)
                if let id=frame.selection.hit(p,size:size),ids.contains(id) {hits[id]=p}
            }
        }
        for kind in ["Acero","Carbón","Madera","Núcleos de vapor","Árboles"] {
            guard let m=markers.first(where:{$0.kind==kind && hits[$0.id] != nil}),let p=hits[m.id] else {throw Problem("Sin malla visible · "+kind)}
            studio.filter="Todos";studio.selected=nil
            let root=window.contentView!
            let hit=root.hitTest(v.convert(p,to:root.superview))
            print("Clic",kind,p,String(describing:hit))
            precondition(hit===v)
            click(.leftMouseDown,p);click(.leftMouseUp,p)
            precondition(studio.selected==m.id && studio.maps.now.moves.isEmpty)
        }
        let edge=MetalViewport.reference.width * MetalViewport.scale(in:size) / 2
        guard let lateral=markers.first(where:{ marker in
            guard let p=hits[marker.id] else{return false}
            return abs(p.x-size.width/2)>edge
        }),let point=hits[lateral.id] else {throw Problem("Sin recursos en la ampliación lateral")}
        drag(point,CGPoint(x:point.x+(point.x<size.width/2 ? 12 : -12),y:point.y))
        precondition(studio.maps.now.moves[lateral.id] != nil)
        studio.undo()
        print("OK · Arrastre lateral",lateral.kind,point)
        let steel=markers.first{$0.kind=="Acero" && hits[$0.id] != nil}!
        let a=hits[steel.id]!,b=CGPoint(x:a.x+19,y:a.y+12)
        studio.selected=nil
        click(.rightMouseDown,a);click(.rightMouseUp,a)
        precondition(edit.inspection?.id==steel.id && studio.maps.now.moves.isEmpty)
        try await pause()
        edit.cancel()
        try await pause()
        click(.leftMouseDown,a);click(.leftMouseDragged,b)
        precondition(edit.markerMove != nil && studio.maps.now.moves.isEmpty)
        v.cancelOperation(nil);click(.leftMouseUp,b)
        precondition(studio.maps.now.moves.isEmpty)
        studio.extra.locked=[steel.id]
        drag(a,b)
        precondition(studio.maps.now.moves.isEmpty)
        studio.extra.locked=[]
        drag(a,b)
        precondition(studio.maps.now.moves[steel.id] != nil && studio.scenePast.count==1)
        try await pause()
        studio.undo();precondition(studio.maps.now.moves.isEmpty)
        studio.undo(true);precondition(studio.maps.now.moves[steel.id] != nil)
        studio.undo()
        print("OK · Selección por píxel, clic derecho, bloqueo, cancelación, traslado y deshacer")
        studio.tool = .assets;studio.filter="Todos";studio.selected=nil;studio.showGrid=true
        try await pause()
        guard v.drop?("740303b2",at([55,0]))==true,let o=studio.activeObject,o.polar != nil else{throw Problem("Fallo al colocar la carpa")}
        try await pause(1600)
        precondition(v.frameData!.selection.ids.contains(o.id))
        proof("Construcción")
        studio.selected=nil
        guard v.drop?("538efb23",at([-35,26]))==true,let wood=studio.activeObject else{throw Problem("Fallo al colocar madera")}
        try await pause(600)
        let markers2=edit.markers(studio,v.frameData!,size)
        let handles=edit.handles(studio,markers2)
        precondition(handles.count==3)
        for (h,p) in handles {
            drag(p,CGPoint(x:p.x+24,y:p.y-16))
            guard let current=studio.activeObject,current.id==wood.id else{throw Problem("Selección perdida")}
            switch h {
            case .rotate:precondition(current.rotation != 0)
            case .rise:precondition(current.elevation>0)
            case .scale:precondition(current.scale>1)
            }
            try await pause()
        }
        proof("Propiedades")
        let current=studio.activeObject!
        let center=edit.markers(studio,v.frameData!,size).first{$0.id==wood.id}!.point
        drag(center,CGPoint(x:center.x-25,y:center.y))
        precondition(studio.activeObject?.pos != current.pos)
        studio.tool = .streets
        try await pause()
        func road(_ r:Double,_ angle:Double)->CGPoint {
            let pos=studio.grid.point(r,angle)
            return r<26 ? frame.camera.screen(pos,height:0,size:size)!:at(pos)
        }
        drag(road(20,340),road(50,340))
        precondition(studio.grid.plans.count==1)
        print("Radial",studio.grid.plans,size)
        try await pause()
        studio.streetArc=true
        print("Arco",road(50,324),road(50,5))
        drag(road(50,324),road(50,5))
        print("Red",studio.grid.plans)
        precondition(studio.grid.plans.count==2 && studio.grid.contacts==1)
        try await pause()
        proof("Calles")
        let saved=try studio.engine.loadMap(encode(studio.maps.now))
        precondition(saved==studio.maps.now)
        let project=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".frostmod")
        defer{try? FileManager.default.removeItem(at:project)}
        _=try studio.work.save(project,studio.engine,previous:nil)
        let (loaded,_)=try ModWorkspace.open(project,studio.engine)
        precondition(loaded.map==saved)
        print("OK · Edificio ajustado, giro, altura, escala, traslado libre, radial, arco y recarga")
        studio.tool = .maps
        try await pause()
        studio.painting=true
        try await pause()
        drag(at([42,10]),at([45,10]))
        precondition(studio.extra.brushes.count==1 && studio.extra.mask(at:[42,10])==false)
        studio.undo();precondition(studio.extra.brushes.isEmpty)
        studio.painting=false
        studio.tool = .start
        try await pause()
        let arrival=studio.landmarks.first{$0.name=="Llegada"}!
        studio.anchor=arrival.id
        drag(at([45,10]),at([45,10]))
        precondition(studio.design.anchors[arrival.id] != nil)
        studio.undo()
        studio.tool = .zones
        try await pause()
        precondition(find(window.contentView!)===v)
        studio.tool = .maps
        try await pause()
        keys.orbit?(5.4)
        try await pause(500)
        let turned=v.frameData!.view
        precondition(abs(turned.turn-5.4)<0.001 && turned.height==0 && turned.x==0 && turned.z==0)
        keys.orbit?(-5.4);keys.fly?(0,0,10)
        try await pause(500)
        precondition(abs(v.frameData!.view.turn)<0.001 && v.frameData!.view.height>0)
        let prior = v.frameData!.view
        click(.rightMouseDown,a);click(.rightMouseDragged,b);click(.rightMouseUp,b)
        try await pause(500)
        let rotated = v.frameData!.view
        precondition(rotated.tilt != prior.tilt && rotated.turn != prior.turn)
        precondition(edit.inspection == nil && edit.drag == nil && studio.maps.now == saved)
        print("OK · Arrastre derecho sin inspección ni cambios de mapa")
        print("OK · Máscaras, inicio, zonas, giro y altura independientes")
        window.contentView=NSHostingView(rootView:MapScreen(s:studio,preferred:.three).preferredColorScheme(.dark))
        try await pause(2500)
        func web(_ v:NSView)->WKWebView? {
            if let page=v as? WKWebView{return page}
            for child in v.subviews {if let result=web(child){return result}}
            return nil
        }
        guard let page=web(window.contentView!) else{throw Problem("Sin vista secundaria")}
        let result=try await page.evaluateJavaScript("state.added.length===2 && state.streets.length===2 && state.grid.newLots.length===1 && !gpu.error()")
        precondition(result as? Bool==true && studio.maps.now==saved)
        guard let bridge = page.navigationDelegate as? City3D.Coordinator else {throw Problem("Falta el control de cámara 3D")}
        func eye() async throws -> [Double] {
            let code = "(()=>{const [a,s,e,,f,x,z]=cam,d=f/s,l=d*sqrt(1-e*e);return [x+l*sin(a*PI/180),d*e,z-l*cos(a*PI/180)]})()"
            return try await page.evaluateJavaScript(code) as! [Double]
        }
        let start = try await eye()
        bridge.keyboard.fly?(0,0,10)
        let raised = try await eye()
        precondition(raised[1]>start[1] && hypot(raised[0]-start[0],raised[2]-start[2])<0.00001)
        bridge.keyboard.fly?(0,0,-10)
        let lowered = try await eye()
        precondition(abs(lowered[1]-start[1])<0.00001)
        print("OK · Ascenso y descenso vertical en 3D")
        print("OK · Metal y WebKit muestran el mismo diseño")
        studio.tool = .assets
        studio.selected = nil
        studio.objectQuery = "Casa"
        try await pause(500)
        proof("Buscar Casa")
        precondition(AssetList(s:studio).entries.contains { $0.id == "86688d49" })
        precondition(studio.addAsset("86688d49",at:[80,20],auto:true))
        try await pause(1200)
        let house = try await page.evaluateJavaScript("scene.meshes.has('86688d49') && !gpu.error()")
        precondition(house as? Bool == true)
        proof("Casa")
        var role = studio.activeObject!
        role.role = ObjectRole(kind:.resource,template:"Steel")
        role.polar = nil
        role.amount = 32
        // Al liberar el sector la huella rectangular de Casa corta el arco recién trazado.
        var blocked = studio.maps.now
        blocked.design!.objects[blocked.layout.objects.count-1] = role
        let conflict = Polar(studio.engine.construction,studio.city,blocked,studio.mode)
        precondition((try? conflict.validateStreets()) == nil)
        role.solid = false
        studio.replaceObject(role)
        precondition(studio.activeObject == role && role.isResource(studio.engine))
        try await pause()
        proof("Función")
        studio.undo()
        precondition(studio.activeObject?.buildingID == ObjectRole.house)
        precondition(studio.addAsset("dec82048",at:[80,20],auto:true))
        try await pause(1200)
        let variant = try await page.evaluateJavaScript("scene.meshes.has('dec82048') && !gpu.error()")
        precondition(variant as? Bool == true)
        print("OK · Casa y variante 03 en WebKit, función por instancia y deshacer")
    }
}
