// Test original sites with an isolated reader and no game process.
import SwiftUI
import WebKit

@main @MainActor struct ChecksResourceSites {
    static func main() throws {
        setbuf(stdout,nil)
        let engine=try Engine(EditorRuntime.cache)
        let s=Studio(engine)
        s.section = .map
        let home=engine.maps.first{$0.id=="13c36b98"}!
        var variants=0,allSites=0,pairs=0,raw=0
        for city in engine.maps {
            let original=MapFile(scene:city.id,sha:city.sha)
            s.maps=History(original)
            let groups=city.sites!
            let sites=groups.values.flatMap{$0}
            let index=TrialArea.index[city.id]!
            allSites+=sites.count
            pairs+=groups.values.filter{$0.count==2}.count
            raw+=city.points.count
            for (i,key) in city.variants!.enumerated() {
                s.sceneVariants[s.variantKey]=key
                let expected=index.filter{groups[$0.source] != nil && $0.mask & (1<<i) != 0}
                let displayed=s.mapMarkers
                let current=displayed.filter{$0.site != nil}
                precondition(Set(displayed.map(\.id)).count==displayed.count)
                precondition(Set(displayed.map(\.owner))==Set(s.activePoints.map(\.id)))
                precondition(current.count==expected.count)
                for p in current {
                    let a=expected.first{$0.id==p.id}!
                    precondition(p.pos==a.pos && p.owner==a.source && p.site?.height==a.height)
                }
                if city.preset==nil || city.id==home.id {
                    precondition(Dictionary(grouping:current,by:\.kind).mapValues(\.count)==[
                        "Veta de carbón":3,"Mineral de hierro":2,"Madera subterránea":2])
                }
                variants+=1
            }
            for p in sites {
                let destination=[p.pos[0]+2,p.pos[1]-1]
                var file=original
                try file.moveSite(p,to:destination,in:city,together:false)
                let restored=try engine.loadMap(encode(file))
                precondition(file==restored && file.relocationCount==1)
                precondition(sites.filter{restored.position($0) != $0.pos}.map(\.id)==[p.id])
                precondition(hypot(file.position(p)[0]-destination[0],file.position(p)[1]-destination[1])<0.0001)
                if p.shared {
                    precondition(file.moves.isEmpty)
                    do {try city.checkFramework(file);fatalError("Se exportó una parcela suelta")} catch {}
                    try file.moveSite(p,to:destination,in:city,together:true)
                    precondition(file.design==nil && file.moves.count==1 && file.moves[p.owner] != nil)
                    precondition(sites.filter{file.position($0) != $0.pos}.count==2)
                }
                try city.checkFramework(file)
                try file.moveSite(p,to:p.pos,in:city,together:true)
                precondition(file==original)
            }
            print("SITES",city.id,city.points.count,"raíces",sites.count,"parcelas")
        }
        precondition(engine.maps.count==14 && variants==61 && raw==4978 && allSites==192 && pairs==36)
        print("SITES_OK",variants,allSites,pairs)
        s.maps=History(MapFile(scene:home.id,sha:home.sha))
        s.resetTools()
        let coal=s.mapMarkers.filter{$0.kind=="Veta de carbón" && $0.shared}
        let p=coal[0],other=coal[1]
        let destination=[p.pos[0]-11,p.pos[1]+4]
        s.move(p,to:destination)
        precondition(s.maps.now.position(other)==other.pos)
        let tags=Set(TrialArea.index[home.id]!.first{$0.id==p.id}!.tags)
        let offered=s.freeAreas(tags)
        precondition(offered.count==3 && offered.first{$0.id==p.id}?.pos==destination)
        precondition(offered.first{$0.id==other.id}?.pos==other.pos)
        let file=EditorRuntime.temporary.appendingPathComponent(UUID().uuidString+".frostmod")
        _=try s.work.save(file,engine,previous:nil)
        let (opened,_)=try ModWorkspace.open(file,engine)
        precondition(opened.map==s.maps.now)
        do { _=try opened.cookFiles(engine);fatalError("ZIP con parcela suelta") } catch {
            precondition(error.localizedDescription.contains("FrostMaps"))
        }
        s.undo();precondition(!s.maps.dirty)
        s.undo(true);precondition(s.maps.now==opened.map)
        s.move(p,to:destination,together:true)
        let check=try checkScene(s.maps.now)
        precondition(check.moves==1 && check.restored)
        s.undo();s.undo();precondition(!s.maps.dirty)
        print("SITES_WORKSPACE_OK")
        if CommandLine.arguments.contains("--web") {try web(s,coal)}
        if CommandLine.arguments.contains("--all") {try allVariants(engine)}
    }

    static func web(_ s:Studio,_ coal:[Marker]) throws {
        _=NSApplication.shared
        let window=NSWindow(contentRect:NSRect(x:-3000,y:-3000,width:1180,height:710),
                            styleMask:.borderless,backing:.buffered,defer:false)
        let host=NSHostingView(rootView:City3D(s:s,bounds:false,references:false,enabled:.constant(true)))
        window.isReleasedWhenClosed=false
        window.contentView=host
        window.orderBack(nil)
        defer {window.close()}
        func find(_ v:NSView)->WKWebView? {
            if let web=v as? WKWebView {return web}
            return v.subviews.lazy.compactMap(find).first
        }
        func spin(_ seconds:Double=0.1) {RunLoop.main.run(until:Date().addingTimeInterval(seconds))}
        func evaluate(_ js:String)throws->Bool {
            guard let page=find(host) else {return false}
            var value:Bool?,failure:Error?
            page.evaluateJavaScript(js){result,error in value=result as? Bool ?? false;failure=error}
            for _ in 0..<90 where value==nil {spin()}
            if let failure {throw failure}
            return value==true
        }
        var ready=false
        for _ in 0..<200 where !ready {
            spin()
            ready=try evaluate("typeof state==='object' && state.scene==='13c36b98' && gpu.ready()")
        }
        guard ready else {throw Problem("Vista 3D no preparada · "+s.report)}
        guard try evaluate("""
        (()=>{
          overview();draw();
          const deposits=hits.filter(h=>h.p.source);
          if(deposits.length!==7||gpu.error())return false;
          window.originalParts=scene.nodes.filter(n=>n[4]==='\(coal[1].id)').map(n=>n[2]);
          if(!originalParts.length||!deposits.filter(h=>h.p.shared).every(h=>scene.nodes.some(n=>n[4]===h.p.id)))return false;
          const box=layer.getBoundingClientRect(),h=deposits.find(h=>h.p.id==='\(coal[0].id)');
          const click={clientX:box.left+(h.a+(zoomWidth-1512)/2)*box.width/zoomWidth,clientY:box.top+h.b*box.width/zoomWidth};
          start(click);
          if(drag?.hit?.p.id!==h.p.id)return false;
          finish({...click,clientX:click.clientX-14});return true;
        })()
        """) else {throw Problem("No se pudieron seleccionar las siete parcelas.")}
        spin(1)
        guard s.maps.now.design?.sitePositions?[coal[0].id] != nil,s.maps.now.position(coal[1])==coal[1].pos,
              try evaluate("""
              (()=>{draw();return Object.keys(state.moves).length===1 && !!state.moves['\(coal[0].id)'] &&
                JSON.stringify(originalParts)===JSON.stringify(scene.nodes.filter(n=>n[4]==='\(coal[1].id)').map(n=>n[2]))&&!gpu.error()})()
              """) else {throw Problem("La veta contigua no conservó la misma geometría.")}
        print("SITES_WEB_OK 7")
    }

    static func allVariants(_ engine:Engine)throws {
        _=NSApplication.shared
        let s=Studio(engine)
        s.section = .map
        let window=NSWindow(contentRect:NSRect(x:-3000,y:-3000,width:1180,height:710),
                            styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false
        window.orderBack(nil)
        defer {window.close()}
        func find(_ v:NSView)->WKWebView? {
            if let web=v as? WKWebView {return web}
            return v.subviews.lazy.compactMap(find).first
        }
        func spin(){RunLoop.main.run(until:Date().addingTimeInterval(0.06))}
        var frames=0
        for city in engine.maps {
            s.maps=History(MapFile(scene:city.id,sha:city.sha))
            for name in city.variants! {
                s.sceneVariants[s.variantKey]=name
                let host=NSHostingView(rootView:City3D(s:s,bounds:false,references:false,enabled:.constant(true)))
                window.contentView=host
                var result=""
                for _ in 0..<180 {
                    spin()
                    guard let page=find(host) else {continue}
                    var completed=false
                    page.evaluateJavaScript("""
                    (()=>{
                      if(typeof state!=='object'||!gpu.ready())return '';
                      if(state.scene!=='\(city.id)'||state.variant!=='\(name)')return 'Variante';
                      overview();draw();
                      if(gpu.error()||state.points.length!==\(s.mapMarkers.count))return 'Inventario o GPU';
                      const drawn=new Set(scene.nodes.map(n=>n[4]));
                      for(const p of state.points){
                        if(!objects.has(p.id))return 'Sin objeto '+p.id;
                        if(p.kind==='Madera subterránea')continue;
                        if(!drawn.has(p.shared?p.id:(p.source||p.id)))return 'Sin malla '+p.id+' '+p.kind;
                      }
                      return 'OK';
                    })()
                    """){ value,error in result=(value as? String) ?? error?.localizedDescription ?? "";completed=true }
                    for _ in 0..<80 where !completed {spin()}
                    if !result.isEmpty {break}
                }
                guard result=="OK" else {throw Problem(city.id+" · "+name+" · "+result+" "+s.report)}
                print("SITES_VIEW",city.id,name,s.mapMarkers.count,result)
                frames+=1
                window.contentView=nil
            }
        }
        precondition(frames==61)
        print("SITES_VIEWS_OK",frames)
    }
}
