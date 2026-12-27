// Use the same filter and placement logic as the Objects panel.
import SwiftUI
import WebKit

@main @MainActor struct ChecksMapObjects {
    static func main() throws {
        setbuf(stdout,nil)
        let engine=try Engine(EditorRuntime.cache)
        let s=Studio(engine)
        s.section = .map
        let list=AssetList(s:s)
        s.assetGroup="Todas"
        s.compatibleOnly=false
        precondition(list.entries.count==1913)
        s.compatibleOnly=true
        var totals=[Int:Int]()
        for city in engine.maps {
            s.maps=History(MapFile(scene:city.id,sha:city.sha))
            for variant in city.variants! {
                s.mode=variant.hasPrefix("Builders") ? "Builders":"Endurance"
                s.sceneVariants[s.variantKey]=variant
                let visible=list.entries
                let expected=variant.hasPrefix("Builders") ? 30 :
                    (["06a7bdeb/default":1874,"814a3248/default":1881][city.id+"/"+variant] ?? 1883)
                guard visible.count==expected else {throw Problem("\(city.id) \(variant) · \(visible.count)")}
                precondition(visible.allSatisfy{$0.restriction==nil})
                precondition(ObjectRole.houseMeshes.isSubset(of:Set(visible.map(\.id))))
                totals[expected,default:0]+=1
            }
        }
        precondition(totals==[30:24,1874:1,1881:1,1883:35])
        print("OBJECTS_VARIANTS_OK",totals)
        let home=engine.maps.first{$0.id=="13c36b98"}!
        s.maps=History(MapFile(scene:home.id,sha:home.sha))
        s.mode="Endurance"
        s.assetGroup="Construcciones"
        for term in ["Casa","House","casa 86688"] {
            s.objectQuery=term
            guard list.entries.first?.id=="86688d49" else {throw Problem(term+" · "+String(describing:list.entries.first?.name))}
        }
        precondition(s.addAsset("86688d49",at:list.insertion,auto:true))
        let house=s.activeObject!
        precondition(house.polar != nil && house.role?.kind == .housing && s.selectorID(house)==ObjectRole.house)
        precondition(s.player(ObjectRole.house,nil,nil,house) != nil)
        s.undo();precondition(s.design.objects.isEmpty)
        s.undo(true);precondition(s.design.objects==[house])
        precondition(s.addAsset("0e0d9e5f",at:[-50,25]))
        let wood=s.activeObject!
        precondition(wood.role?.kind == .decoration && wood.polar==nil)
        let root=EditorRuntime.temporary.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false)
        let file=root.appendingPathComponent("casa.frostmod")
        _=try s.work.save(file,engine,previous:nil)
        let (opened,_)=try ModWorkspace.open(file,engine)
        precondition(opened.map.layout.objects==[house,wood] && opened.excluded(engine).isEmpty)
        let files=try opened.cookFiles(engine)
        let cooked=try engine.loadMap(files.first{$0.key.hasSuffix(".frostdesign.json")}!.value)
        precondition(cooked.layout.objects==[house,wood])
        print(try runCook(engine.folder,files,.zip,root.appendingPathComponent("casa.zip")))
        print("OBJECTS_HOUSE_OK",house.asset,wood.asset,root.path)
        var legacy=wood
        legacy.role=nil
        s.updateDesign{$0.objects=[house,legacy]}
        let previous=try s.work.cookFiles(engine)
        let compatible=try engine.loadMap(previous.first{$0.key.hasSuffix(".frostdesign.json")}!.value)
        precondition(compatible.layout.objects==[house] && s.work.excluded(engine).count==1)
        let endless=engine.maps.first{$0.preset==nil}!
        s.maps=History(MapFile(scene:endless.id,sha:endless.sha))
        s.mode="Builders"
        s.updateDesign{$0.objects=[wood]}
        do { _=try s.work.cookFiles(engine);fatalError("Objeto oculto en Constructores") }
        catch {precondition(error.localizedDescription.localizedCaseInsensitiveContains("builder") || error.localizedDescription.contains("Constructores"))}
        let arks=engine.maps.first{$0.id=="06a7bdeb"}!
        s.maps=History(MapFile(scene:arks.id,sha:arks.sha))
        s.mode="Endurance"
        let hidden=engine.assets.values.first{$0.mapHidden?.contains(arks.id+"/default")==true}!
        precondition(s.addAsset(hidden.id,at:[48,50]))
        do {try s.work.writeMap(root.appendingPathComponent("oculto.frostproject"),"default",engine)
            fatalError("Se guardó un objeto invisible")
        } catch {precondition(error.localizedDescription.contains("varian"))}
        try s.work.checkObjectLayers(engine,arks,variant:"resources")
        s.maps=History(MapFile(scene:home.id,sha:home.sha))
        precondition(s.addAsset("a48fad87",at:[-30,30]))
        let stock=s.activeObject!,store=home.landmarks.first{$0.name=="Almacén"}!
        s.moveStockpile(stock,toAnchor:store.id)
        precondition(s.design.anchors[store.id]==stock.pos && !s.design.objects[0].enabled)
        s.undo()
        precondition(s.design.anchors[store.id]==nil && s.design.objects==[stock])
        print("OBJECTS_LEGACY_OK")
        let custom=Studio(engine)
        let terrain=try ModWorkspace.newTerrain("Barrio",nil,nil,engine)
        precondition(custom.presentWorkspace(terrain))
        custom.section = .map
        precondition(custom.addAsset(house.asset,at:[48,50]))
        var free=custom.activeObject!
        precondition(free.polar==nil && free.role==nil)
        free.pos=[50,60]
        custom.replaceObject(free)
        precondition(custom.activeObject==free)
        _=try CityPlan(custom.work,engine)
        print("OBJECTS_FROSTCITY_OK")
        s.maps=History(opened.map)
        s.mode="Endurance"
        s.selected=house.id
        if CommandLine.arguments.contains("--web") {try focus(s)}
    }

    static func focus(_ s:Studio) throws {
        _=NSApplication.shared
        let window=NSWindow(contentRect:NSRect(x:-3000,y:-3000,width:1160,height:690),
                             styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false
        let host=NSHostingView(rootView:City3D(s:s,bounds:false,references:false,enabled:.constant(false)))
        window.contentView=host
        window.orderBack(nil)
        defer {window.close()}
        func find(_ v:NSView)->WKWebView? {
            if let web=v as? WKWebView {return web}
            return v.subviews.lazy.compactMap(find).first
        }
        for _ in 0..<240 {
            RunLoop.main.run(until:Date().addingTimeInterval(0.1))
            guard let page=find(host) else {continue}
            var result:String?
            page.evaluateJavaScript("""
            (()=>{
              if(typeof state!=='object'||!state||!gpu.ready())return '';
              if(!scene.nodes.some(n=>n[4]===state.selected)||gpu.error())return 'mesh';
              $('focus').click();draw();
              if(cam[1]<=13||!cam.every(Number.isFinite)||gpu.error())return 'focus';
              return canvas.toDataURL('image/jpeg',.92).split(',')[1];
            })()
            """){value,error in result=value as? String ?? error?.localizedDescription ?? ""}
            for _ in 0..<120 where result==nil {RunLoop.main.run(until:Date().addingTimeInterval(0.05))}
            guard let result,!result.isEmpty else {continue}
            guard let image=Data(base64Encoded:result),image.count>12000 else {throw Problem("Encuadre · "+result.prefix(100))}
            try image.write(to:EditorRuntime.temporary.appendingPathComponent("Casa.jpg"))
            print("OBJECTS_FOCUS_OK",image.count)
            return
        }
        throw Problem("Vista de Casa no preparada.")
    }
}
