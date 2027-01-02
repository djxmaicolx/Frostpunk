import SwiftUI
import WebKit

@main @MainActor struct ChecksAtlas {
    static func driveFrames(_ config:WKWebViewConfiguration) {
        let clock="""
        const animate = window.requestAnimationFrame.bind(window);
        window.requestAnimationFrame = draw => document.hidden ?
          setTimeout(() => draw(performance.now()),33) : animate(draw);
        """
        config.userContentController.addUserScript(WKUserScript(source:clock,injectionTime:.atDocumentStart,forMainFrameOnly:true))
    }
    static func main() async {
        setbuf(stdout,nil)
        do {try await run()}
        catch {print("ATLAS_FAILED",error.localizedDescription,error);exit(1)}
    }
    static func run() async throws {
        NSApplication.shared.appearance=NSAppearance(named:.darkAqua)
        let language=EditorLanguage.shared,initial=language.english
        defer {language.english=initial}
        language.english=false
        let s=Studio(try Engine(EditorRuntime.cache))
        let previous=s.work
        let window=NSWindow(contentRect:NSRect(x:0,y:0,width:1512,height:768),styleMask:.borderless,backing:.buffered,defer:false)
        window.setFrameOrigin(NSPoint(x:-3800,y:-3800))
        window.isReleasedWhenClosed=false
        let host=NSHostingView(rootView:Workspace(s:s,art:GameInterface(folder:EditorRuntime.cache)))
        window.contentView=host
        window.orderBack(nil)
        defer {window.orderOut(nil)}
        for path in ["compose.js","Campaigns/atlas.js","data/scenes/pits.glb","data/scenes/the-arks.glb.gz","../prepare.py","data/../../../prepare.py","data/%2E%2E/prepare.py","data/places.json?path=app"] {
            guard FrostlandAssets.resource(URL(string:"frostland://atlas/"+path)!) == nil else {throw Problem(path)}
        }
        func web(_ v:NSView)->WKWebView? {
            if let page=v as? WKWebView {return page}
            for child in v.subviews {if let page=web(child) {return page}}
            return nil
        }
        func pause(_ ms:Int) async throws {try await Task.sleep(nanoseconds:UInt64(ms)*1_000_000)}
        func check(_ name:String,_ condition:String) async throws -> WKWebView {
            var last=""
            for _ in 0..<180 {
                try await pause(180)
                guard let page=web(host) else {continue}
                if (try? await page.evaluateJavaScript(condition)) as? Bool == true {
                    print("ATLAS_OK",name,Int(page.bounds.width),Int(page.bounds.height))
                    return page
                }
                last=(try? await page.evaluateJavaScript("JSON.stringify(window.frostland?.status() ?? document.body.innerText.slice(0,200))")) as? String ?? ""
            }
            throw Problem(name+" · "+last+" · "+s.report)
        }
        func capture(_ page:WKWebView,_ name:String) async throws {
            try await pause(400)
            let config=WKSnapshotConfiguration()
            config.snapshotWidth=NSNumber(value:page.bounds.width/2)
            let image=try await page.takeSnapshot(configuration:config)
            guard let tiff=image.tiffRepresentation,let bitmap=NSBitmapImageRep(data:tiff),
                  let data=bitmap.representation(using:.png,properties:[:]) else {throw Problem(name)}
            try data.write(to:EditorRuntime.temporary.appendingPathComponent(name+".png"))
        }
        func scene(_ id:String) async throws -> WKWebView {
            let model=id == "all" ? "a.scope==='atlas' && !a.tilt && a.places===86 && a.routes===17":"a.loaded && a.scope==='model' && a.routes===0 && a.places===1"
            return try await check(id,"""
                (()=>{const a=window.frostland?.status();return !!a && a.ready && a.three && a.mode==='3d'
                  && a.id==='\(id)' && !a.failed && \(model)})()
                """)
        }
        s.launch(.land)
        guard s.section == .land,!s.landAtlasVisible else {throw Problem("Destino de Crear")}
        func explore(_ city:String) async throws -> WKWebView {
            try await check("Puntos "+city,"typeof region!=='undefined' && region?.city==='\(city)' && terrain.samples?.length===262144 && !!terrain.gl && Object.keys(names).length===4287 && sites().length===document.querySelectorAll('.site').length")
        }
        let counts=[42,31,36,26,31,45]
        var total=0
        for (i,destination) in FrostlandDestination.scenarios.enumerated(){
            s.openExploration(destination.city)
            let local=try await explore(destination.city)
            if i==1 || i==2 {
                try await pause(250)
                let canvas=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(host.bounds.width),pixelsHigh:Int(host.bounds.height),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
                canvas.size=host.bounds.size
                host.cacheDisplay(in:host.bounds,to:canvas)
                try canvas.representation(using:.png,properties:[:])?.write(to:EditorRuntime.temporary.appendingPathComponent("editor-"+destination.id+".png"))
            }
            let raw=try await local.evaluateJavaScript("""
              (()=>{
                let n=0;
                for(const v of region.variants){
                  const selector=$('#variant');selector.value=String(v.bit);selector.dispatchEvent(new Event('change'));
                  const expected=region.points.filter(p=>(p.mask&v.bit)!==0);
                  const pins=[...map.querySelectorAll('.site')];
                  if(variant!==v||pins.length!==expected.length||!expected.length||pins.some((b,i)=>b.dataset.site!==expected[i].id))throw Error('Mezcla de variantes');
                  const rect=view.getBoundingClientRect();
                  for(const b of pins){
                    const r=b.getBoundingClientRect();
                    if(r.left<rect.left||r.right>rect.right||r.top<rect.top||r.bottom>rect.bottom)throw Error('Fuera de vista '+region.city+' '+b.title);
                    if(document.elementFromPoint(r.x+r.width/2,r.y+r.height/2)?.closest('.site')!==b)throw Error('Marcador tapado '+region.city+' '+b.title)
                  }
                  if($('#tools').scrollWidth>$('#tools').clientWidth||document.documentElement.scrollWidth>innerWidth)throw Error('Barra desbordada');
                  const active=new Set(expected.map(p=>p.source));
                  const edges=expected.reduce((n,p)=>n+p.reveals.filter(e=>e!==p.source&&active.has(e)).length,0);
                  if(map.querySelectorAll('path:not(.road):not(.arrow):not(.leader)').length!==edges)throw Error('Conexiones');
                  n+=expected.length;
                }
                variant=region.variants[0];resetView();
                return [n,sites().length,region.variants.length]
              })()
              """)
            guard let stats=raw as? [Int],stats.count==3,i>=6 ? stats[2]==16:stats[1]==counts[i] else {throw Problem("Cantidad de puntos")}
            total+=stats[0]
            print("EXPLORE_OK",destination.city,stats)
            if i<6 || i==10 {try await capture(local,"map-"+destination.id)}
            if i==0 {window.setContentSize(NSSize(width:1030,height:625));try await pause(250)}
            if i==2 {
                _=try await local.evaluateJavaScript("$('#extent').click();if(!landCamera.whole)throw Error('Mapa entero');true")
                try await capture(local,"whole-"+destination.id)
            }
            if i==1 || i==4 {
                _=try await local.evaluateJavaScript("$('#tilt').click();true")
                try await capture(local,"relief-"+destination.id)
            }
        }
        guard total==4287 else {throw Problem("Recuento de ubicaciones")}
        guard s.extra==previous.extras,s.maps.now==previous.map else {throw Problem("Navegación altera el proyecto")}
        s.openAtlas()
        window.setContentSize(NSSize(width:1512,height:768))
        let page=try await scene("all")
        try await capture(page,"Atlas")
        window.setContentSize(NSSize(width:1030,height:625))
        for target in FrostlandDestination.all.dropFirst() {
            s.atlasPlace=target.id
            let active=try await scene(target.id)
            guard page===active else {throw Problem("Se recargó el visor al cambiar de escenario")}
            if target.id=="the-arks" || target.id=="site-113" {try await capture(page,target.id)}
        }
        _=try await page.evaluateJavaScript("window.frostland.select('the-arks');window.frostland.select('site-113');true")
        _=try await scene("site-113")
        guard s.atlasPlace=="site-113" else {throw Problem("Selector desincronizado")}
        _=try await page.evaluateJavaScript("document.querySelector('#explore').click();true")
        let routes=try await check("Plano","typeof region!=='undefined' && region?.city==='0d8ed6c5' && WORLDS.length===14 && sites().length>0")
        _=try await routes.evaluateJavaScript("variant=region.variants[1];site=sites().at(-1).id;renderLand();true")
        try await pause(350)
        let route=s.landRoute
        guard route.city=="0d8ed6c5",!route.site.isEmpty,s.extra==previous.extras,s.maps.now==previous.map else {throw Problem("Edición involuntaria")}
        s.openModel("site-113")
        _=try await scene("site-113")
        s.openLandRoutes()
        _=try await check("Variante","typeof region!=='undefined' && region?.city==='0d8ed6c5' && variant===region.variants[1] && site===sites().at(-1).id")
        let edit=try await explore("0d8ed6c5")
        let created=try await edit.evaluateJavaScript("""
            (()=>{
              const box=view.getBoundingClientRect(),x=box.width*.67,y=box.height*.38;
              const [a,b]=landPoint(x,y),size=sites().length;
              $('#add').click();
              const capture=view.setPointerCapture;
              try {
                view.setPointerCapture=()=>{};
                for(const type of ['pointerdown','pointerup'])view.dispatchEvent(new PointerEvent(type,{bubbles:true,clientX:box.left+x,clientY:box.top+y,pointerId:22}));
              }finally{view.setPointerCapture=capture}
              const p=sites().at(-1);
              if(sites().length!==size+1||Math.abs(p.x-a)>1/landCamera.s||Math.abs(p.z-b)>1/landCamera.s)throw Error('Ubicación');
              changeSite({name:'Refugio de prueba'});
              tools.children[1].click();pickSite(sites()[0]);
              if(sites().at(-1).reveals[0]!==sites()[0].source)throw Error('Conectar');
              return p.id
            })()
            """)
        try await pause(300)
        guard let id=created as? String,let saved=s.extra.land else {throw Problem("Añadir")}
        try LandDesign.validate(saved)
        try await capture(edit,"edited-site")
        _=try await edit.evaluateJavaScript("""
            (()=>{
              const selector=$('#variant');
              selector.value="1";selector.dispatchEvent(new Event('change'));
              if(sites().length!==31||sites().some(p=>p.name==='Refugio de prueba'))throw Error("Mezcla de variantes A y B");
              selector.value="2";selector.dispatchEvent(new Event('change'));
              $('#locate').click();$('#search').value='Refugio de prueba';fillList();
              if($('#results').childElementCount!==1)throw Error("Buscador");
              $('#results button').click();
              return true
            })()
            """)
        try await pause(200)
        let project=EditorRuntime.temporary.appendingPathComponent("Exploracion.frostmod")
        _=try s.work.save(project,s.engine,previous:nil)
        let reopened=try ModWorkspace.open(project,s.engine).0
        guard reopened.extras.land==saved else {throw Problem("Reapertura")}
        s.openExploration("06a7bdeb")
        let arks=try await explore("06a7bdeb")
        guard try await arks.evaluateJavaScript("sites().length===31 && !sites().some(p=>p.id==='\(id)')") as? Bool == true else {throw Problem("Punto filtrado")}
        s.openExploration("0d8ed6c5")
        _=try await check("Punto del proyecto","typeof region!=='undefined' && region?.city==='0d8ed6c5' && variant.bit===2 && site==='\(id)' && sites().at(-1).name==='Refugio de prueba'")
        s.undo()
        _=try await check("Deshacer enlace","sites().at(-1).reveals.length===0")
        s.undo(true)
        _=try await check("Rehacer enlace","sites().at(-1).reveals.length===1")
        for _ in 0..<3 {s.undo();try await pause(120)}
        guard s.extra.land==nil else {throw Problem("Deshacer diseño")}
        print("EXPLORATION_OK 14 mapas · 136 variantes ·",total,"posiciones · añadir, conectar, guardar y reabrir")
        language.english=true
        s.openAtlas()
        _=try await check("English","document.documentElement.lang==='en' && window.frostland?.status().ready===true")
        s.section = .create
        try await pause(400)
        guard web(host)==nil,s.extra==previous.extras,s.maps.now==previous.map else {throw Problem("Cierre del visor")}
        print("FROSTLAND_OK · 6 campañas, Acorazado, atlas completo, ida y vuelta al plano, ES/EN")
    }
}
