import SwiftUI
import WebKit

// Project gestures onto six story maps and both road networks of each of the eight Endless maps.
@main @MainActor struct ChecksStreets {
    static func main() async {
        setbuf(stdout,nil)
        do {
            NSApplication.shared.appearance=NSAppearance(named:.darkAqua)
            let engine=try Engine(EditorRuntime.cache)
            guard degrees(-1e-14)==0 else {throw Problem("Ángulo al este")}
            let window=NSWindow(contentRect:NSRect(x:0,y:0,width:1030,height:625),
                                styleMask:.borderless,backing:.buffered,defer:false)
            window.setFrameOrigin(NSPoint(x:-3000,y:-3000))
            window.orderBack(nil)
            var count=0
            for city in engine.maps {
                for mode in city.preset == nil ? ["Endurance","Builders"]:["Endurance"] {
                    try await exercise(engine,city,mode,window)
                    count+=1
                }
            }
            guard count==22 else {throw Problem("Faltan redes.")}
            print("STREETS_OK",count)
        } catch {print("STREETS_FAIL",error.localizedDescription,error);exit(1)}
    }

    static func web(_ v:NSView)->WKWebView? {
        if let page=v as? WKWebView {return page}
        for child in v.subviews {if let page=web(child){return page}}
        return nil
    }
    static func wait(_ window:NSWindow,_ condition:String) async throws -> WKWebView {
        for _ in 0..<120 {
            try await Task.sleep(nanoseconds:150_000_000)
            guard let page=web(window.contentView!) else {continue}
            if (try? await page.evaluateJavaScript("typeof state==='object'&&gpu.ready()&&("+condition+")")) as? Bool == true {return page}
        }
        if let page=web(window.contentView!) {
            let details=try? await page.evaluateJavaScript("JSON.stringify({drag,streetStart,ready:gpu.ready(),revision:state.revision,grid:!!state.grid,tools:state.drawing,count:state.streets.length,paths:scene.paths.length,note:$('note').textContent})")
            print("STREET_STATE",details ?? "")
        }
        throw Problem("Falta en 3D · "+condition)
    }

    static func sample(_ s:Studio) throws -> (Double,Int) {
        let grid=s.grid
        for ring in [4,3,2,1,6] {
            for i in stride(from:0,to:360,by:10) {
                let a=Double(i)
                let spoke=grid.streetPreview(grid.point(grid.radius(0),a),grid.point(grid.radius(ring),a),arc:false)
                guard let line=spoke.plan,spoke.issue.isEmpty else {continue}
                var file=s.maps.now
                file.setDesign(MapDesign(streets:[line]))
                let next=Polar(s.engine.construction,s.city,file,s.mode)
                let arc=next.streetPreview(grid.point(grid.radius(ring),a-8),grid.point(grid.radius(ring),a+8),arc:true)
                if arc.issue.isEmpty {return (a,ring)}
            }
        }
        throw Problem("Sin pareja radial y arco en "+s.city.id)
    }

    static func exercise(_ engine:Engine,_ city:City,_ mode:String,_ window:NSWindow) async throws {
        let s=Studio(engine)
        s.chooseCity(city);s.mode=mode;s.showGrid=false;s.section = .map
        let key=city.id+"-"+mode
        print("STREETS_BEGIN",key)
        let (heading,ring)=try sample(s)
        window.contentView=NSHostingView(rootView:MapScreen(s:s).preferredColorScheme(.dark))
        let page=try await wait(window,"state.scene==='\(city.id)'")
        func js(_ body:String) async throws {
            _=try await page.evaluateJavaScript("(()=>{"+body+";return true})()")
        }
        func capture(_ name:String) async throws {
            guard city.id=="13c36b98" else {return}
            try await js("draw()")
            let image=try await page.takeSnapshot(configuration:nil)
            guard let raw=image.tiffRepresentation,
                  let png=NSBitmapImageRep(data:raw)?.representation(using:.png,properties:[:])
            else {throw Problem("Captura de calles")}
            try png.write(to:EditorRuntime.temporary.appendingPathComponent(name+".png"))
        }
        try await js("""
        draw();
        if(gpu.error()||!scene.paths.length||!scene.nodes.some(n=>n[1]==='road'))throw Error('Calles originales');
        window.originalPaths=scene.paths.length;
        const nav=document.querySelector('nav').getBoundingClientRect(),button=$('streets').getBoundingClientRect();
        if(nav.bottom>button.top&&nav.right>button.left||button.right>innerWidth)throw Error('Botón oculto');
        $('streets').click()
        """)
        _=try await wait(window,"!!state.drawing&&!!state.grid")
        try await js("""
        if($('streets').getAttribute('aria-pressed')!=='true')throw Error('Botón inactivo');
        free();cam[0]=0;cam[1]=7.1;cam[2]=.99999;cam[7]=canvas.height/2;
        [cam[5],cam[6]]=local(state.drawing.center);draw();
        window.eventAt=(i,a)=>{
          const box=layer.getBoundingClientRect(),t=a*PI/180,d=state.drawing;
          const [u,v]=local(d.center),x=u+(d.base+i*d.step)*cos(t),z=v+(d.base+i*d.step)*sin(t);
          const q=project([x,altitude(x,z),z]);
          return {clientX:box.left+(q[0]+(zoomWidth-1512)/2)*box.width/zoomWidth,clientY:box.top+q[1]*box.width/zoomWidth};
        };
        const a=eventAt(0,\(heading)),b=eventAt(\(ring),\(heading));
        start(a);finish(a);layer.onlostpointercapture();
        if(!streetStart)throw Error('Falta el primer punto');
        window.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape'}));
        if(streetStart)throw Error('Cancelar calle');
        start(a);move(b)
        """)
        _=try await wait(window,"!!drag?.preview")
        try await js("if(drag.preview.issue||drag.preview.path.length!==2)throw Error('Radial · '+drag.preview.issue)")
        try await js("finish(eventAt(\(ring),\(heading)))")
        _=try await wait(window,"state.streets.length===1&&scene.paths.length>originalPaths")
        guard s.grid.plans.count==1 else {throw Problem("Falta la radial")}
        let g=s.grid
        s.drawStreet(g.point(g.radius(0),heading),g.point(g.radius(ring),heading))
        guard s.grid.plans.count==1,!s.streetWarning.isEmpty else {throw Problem("Duplicado")}
        s.streetArc=true
        _=try await wait(window,"!!state.drawing?.arc")
        try await js("""
        const a=eventAt(\(ring),\(heading-8));
        start(a);finish(a);layer.onlostpointercapture();move(eventAt(\(ring),\(heading+8)))
        """)
        _=try await wait(window,"!!streetStart?.preview")
        try await js("if(streetStart.preview.issue||streetStart.preview.path.length<2)throw Error('Arco · '+streetStart.preview.issue)")
        try await js("const b=eventAt(\(ring),\(heading+8));start(b);finish(b)")
        _=try await wait(window,"state.streets.length===2")
        try await capture("street-drawing")
        let done=s.maps.now
        guard s.grid.plans.count==2,s.grid.plans[1].span>0 else {throw Problem("Falta el arco")}
        try s.grid.validateStreets()
        try await js("$('streets').click()")
        _=try await wait(window,"!state.grid&&!state.drawing&&state.streets.length===2")
        try await capture("street-result")
        try await js("""
        draw();
        if(gpu.error()||scene.paths.length<=originalPaths||!scene.nodes.some(n=>n[1]==='road'&&n[3].includes('tee')))
          throw Error('Malla o unión de calles ausente');
        $('network').click();draw();if(!network||gpu.error())throw Error('Resaltar calles')
        """)
        s.undo();s.undo()
        _=try await wait(window,"state.streets.length===0&&scene.paths.length===originalPaths")
        s.undo(true);s.undo(true)
        _=try await wait(window,"state.streets.length===2&&scene.paths.length>originalPaths")
        guard done==s.maps.now else {throw Problem("Historial")}
        let root=EditorRuntime.temporary
        let topology=try await page.evaluateJavaScript("[scene.paths.length,streetGraph(state.roadNet).nodes.length]")
        guard let counts=topology as? [Int],counts.count==2 else {throw Problem("Falta la topología de calles")}
        try encode(counts).write(to:root.appendingPathComponent(key+".topology.json"))
        let path=root.appendingPathComponent(key+".frostmod")
        _=try s.work.save(path,engine,previous:nil)
        let (copy,_)=try ModWorkspace.open(path,engine)
        let files=try copy.cookFiles(engine)
        guard let data=files.first(where:{$0.key.hasSuffix(".frostdesign.json")})?.value,
              copy.map==done,try engine.loadMap(data)==done else {throw Problem("Proyecto o diseño de calles")}
        _=try runCook(engine.folder,files,.zip,root.appendingPathComponent(key+".zip"))
        print("STREET_ZIP_OK",key,heading,ring)
        window.contentView=nil
    }
}
