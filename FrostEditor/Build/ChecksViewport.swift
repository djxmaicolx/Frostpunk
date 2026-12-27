import SwiftUI
import WebKit

@main @MainActor struct ChecksViewport {
    static func main() async {
        setbuf(stdout,nil)
        do {try await run()} catch { print("FAIL",error.localizedDescription,error);exit(1) }
    }
    static func run() async throws {
        NSApplication.shared.appearance=NSAppearance(named:.darkAqua)
        let dir=EditorRuntime.temporary
        let engine=try Engine(EditorRuntime.cache)
        let s=Studio(engine)
        if let location=ProcessInfo.processInfo.environment["FROSTEDITOR_CHECK_INDEX"] {
            let path=URL(fileURLWithPath:location)
            let folder=URL(fileURLWithPath:ProcessInfo.processInfo.environment["FROSTEDITOR_CHECK_SOURCE"]!)
            let items=try ResourceIndex(folder:folder)
            precondition(items.root.appendingPathComponent("Recursos/index.js").path == path.standardizedFileURL.path)
            precondition(ProjectLibrary(resources:folder).folder.path == items.root.appendingPathComponent("Proyectos").path)
            let models=items.rows.filter{$0.model && $0.origin=="Steam"}
            let house=items.rows[items.matches("86688d49 Casa","Modelos").first!]
            precondition(items.thumbnail(house) != nil && models.count==1902)
            precondition(models.allSatisfy{engine.assets[$0.id] != nil})
            print("CATALOG_OK",items.rows.count,models.count,house.title)
            if CommandLine.arguments.contains("--catalog"){return}
        }
        let window=NSWindow(contentRect:NSRect(x:0,y:0,width:1250,height:790),styleMask:.borderless,backing:.buffered,defer:false)
        s.section = .systems
        window.contentView=NSHostingView(rootView:Workspace(s:s,art:GameInterface(folder:EditorRuntime.cache)))
        window.setFrameOrigin(NSPoint(x:-3000,y:-3000))
        window.orderBack(nil)
        func pause(_ ms:Int) async throws {try await Task.sleep(nanoseconds:UInt64(ms)*1000000)}
        func web(_ v:NSView)->WKWebView?{
            if let w=v as? WKWebView{return w}
            for child in v.subviews {if let found=web(child){return found}}
            return nil
        }
        try await pause(900)
        if let view=window.contentView,let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds) {
            view.cacheDisplay(in:view.bounds,to:bitmap)
            try bitmap.representation(using:.png,properties:[:])?.write(to:dir.appendingPathComponent("systems.png"))
        }
        func check(_ name:String,_ condition:String="true") async throws {
            for _ in 0..<90 {
                try await pause(300)
                guard let page=web(window.contentView!) else{continue}
                let code="typeof state==='object'&&state.scene==='\(s.city.id)'&&gpu.ready()&&(\(condition))"
                guard (try? await page.evaluateJavaScript(code)) as? Bool == true else{continue}
                let info=try await page.evaluateJavaScript("(()=>{draw();if(gpu.error())throw Error('GPU');return [map.id,scene.nodes.length,state.points.length,state.added.length,map.land.side,cam.join(',')].join(' ')})()")
                print("OK",name,info ?? "")
                let url=try await page.evaluateJavaScript("(()=>{draw();return canvas.toDataURL('image/jpeg',.68).split(',')[1]})()") as! String
                try Data(base64Encoded:url)!.write(to:dir.appendingPathComponent(name+".jpg"))
                return
            }
            if let page=web(window.contentView!){print(try await page.evaluateJavaScript("[typeof state,typeof map,typeof gpu].join(',')") ?? "")}
            throw Problem("Vista no disponible \(name) · \(s.report)")
        }
        s.section = .map
        for c in engine.maps {
            s.chooseCity(c)
            try await check(c.id)
        }
        let id="13c36b98"
        try s.importMap(dir.appendingPathComponent(id+".frostproject"))
        try await check("project","map.land.changed && state.added.length>0")
        s.painting=true
        s.brush=BrushStroke(tool:.raise,radius:8,strength:1,material:0,path:[])
        try await check("brush","!!state.brush")
        guard let page=web(window.contentView!) else{throw Problem("Sin página")}
        _=try await page.evaluateJavaScript("""
        (()=>{const r=layer.getBoundingClientRect(),e={clientX:r.left+r.width*.55,clientY:r.top+r.height*.46,button:0};
        start(e);e.clientX+=18;move(e);finish(e);return true})()
        """)
        try await check("stroke","state.generation>1")
        guard s.extra.brushes.last?.path.count==2 else{throw Problem("Trazo 3D perdido")}
        s.painting=false
        s.beginTrial()
        try await check("trial","state.trial!==undefined")
        s.endTrial()
        print("VIEWPORT_OK")
    }
}
