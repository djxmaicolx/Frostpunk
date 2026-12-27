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
        precondition(testKeys.consume(event("q")) && turn == -1)
        precondition(testKeys.consume(event("e")) && turn==0)
        precondition(testKeys.consume(event("q",false)) && turn == 1)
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
        func loaded(_ id:String,_ callback:@escaping ()->Void) {
            func retry(_ left:Int) {
                guard left>0 else{print("La vista 3D no terminó de cargar",id);exit(1)}
                after(0.25){
                    guard let page=web(window.contentView!) else{retry(left-1);return}
                    page.evaluateJavaScript("typeof state==='object'&&state.scene==='\(id)'&&gpu.ready()"){value,_ in
                        if value as? Bool==true {callback()} else {retry(left-1)}
                    }
                }
            }
            retry(90)
        }
        func design(){
            let city=maps.first{$0.id=="0d8ed6c5"}!
            studio.chooseCity(city)
            studio.tool = .assets
            loaded(city.id){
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
                                    proof("Zonas");studio.vertex=0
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
                                        after(0.5){precondition(web(window.contentView!) != nil);print("OK · 6 campañas, diseño, zonas, inicio e Infinito en 3D");workshop()}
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
            loaded(maps[i].id){
                guard let page=web(window.contentView!),let bridge=page.navigationDelegate as? City3D.Coordinator else{exit(1)}
                precondition(bridge.keyboard.consume(event("w")))
                precondition(bridge.keyboard.consume(event("d")))
                precondition(bridge.keyboard.consume(event("q")))
                run("""
                draw();
                if(map.id!=='\(maps[i].id)'||gpu.error()||!gpu.ready()||state.points.some(p=>!objects.has(p.id)))throw Error('Datos o GPU');
                (()=>{
                    if(axis[0]<.7||axis[1]>-.7||axis[2]!==-1)throw Error('Enlace de teclado');
                    cancelAnimationFrame(walking);
                    const start=cam.slice();
                    walk(lastStep+60);
                    const dx=cam[5]-start[5],dz=cam[6]-start[6],a=cam[0]*PI/180;
                    if(!(dx*cos(a)+dz*sin(a)>0&&dx*sin(a)-dz*cos(a)<0))throw Error('Dirección WASD');
                    navigate(0,0);
                    if(walking||$('speed').value!=='3'||Math.abs((start[0]-cam[0]+360)%360-5.4)>.001)throw Error('Giro Q');
                    const base=cam.slice();
                    navigate(0,0,1);cancelAnimationFrame(walking);walk(lastStep+60);navigate(0,0);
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
        if let source=ProcessInfo.processInfo.environment["FROSTEDITOR_CHECK_POLAR"],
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
}
