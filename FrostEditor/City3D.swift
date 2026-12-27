import SwiftUI
import WebKit

// El documento sólo recibe datos de escena. Studio conserva el historial y la validación.
struct City3D:NSViewRepresentable {
    @ObservedObject var s:Studio
    let bounds:Bool
    let references:Bool
    @Binding var enabled:Bool

    @MainActor class Coordinator:NSObject,WKNavigationDelegate,WKScriptMessageHandler,WKScriptMessageHandlerWithReply {
        let studio:Studio
        let enabled:Binding<Bool>
        let keyboard=MapKeyboard()
        var ready=false
        var state:[String:Any]=[:]
        var revision=0
        var lastSent=0
        var requested:CitySurface?
        var preparing:Task<Void,Never>?
        var base:[String:Any]?
        var land:[String:Any]?
        var generation=0
        func prepare(_ input:CitySurface, in view:WKWebView) {
            guard requested != input else {return}
            requested=input
            generation+=1
            let token=generation
            preparing?.cancel()
            let root=studio.engine.folder
            let loadScene=base==nil
            preparing=Task { [weak self,weak view] in
                do {
                    let job=Task.detached(priority:.userInitiated) {
                        (try input.surface(), try loadScene ? input.scene(root) : nil)
                    }
                    let (surface,scene)=try await withTaskCancellationHandler(operation:{try await job.value},onCancel:{job.cancel()})
                    guard let self,let view,self.generation==token,!Task.isCancelled else{return}
                    self.base=scene ?? self.base
                    self.land=surface
                    self.preparing=nil
                    self.present(view)
                } catch {
                    guard !Task.isCancelled,let self,self.generation==token else{return}
                    self.studio.report="Vista 3D · "+error.localizedDescription
                    self.enabled.wrappedValue=false
                }
            }
        }
        init(_ studio:Studio,_ enabled:Binding<Bool>){self.studio=studio;self.enabled=enabled}
        func present(_ view:WKWebView){
            guard ready,preparing==nil,lastSent != revision else{return}
            var message=state
            if lastSent==0 {message["base"]=base}
            if let land {message["land"]=land; self.land=nil}
            let sent=revision
            lastSent=revision
            view.callAsyncJavaScript("return receive(state)",arguments:["state":message],in:nil,in:.page){ [weak self] result in
                if case .failure(let error)=result,self?.lastSent==sent,self?.ready==true {
                    NSLog("Vista 3D %@",(error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String ?? error.localizedDescription)
                    self?.studio.report="No se pudo dibujar la escena en 3D. Vista de plano activada."
                    self?.fallback()
                }
            }
        }
        func fallback(){
            guard ready else{return}
            ready=false
            enabled.wrappedValue=false
        }
        func webView(_ view:WKWebView,didFinish navigation:WKNavigation!){
            ready=true
            present(view)
        }
        func webView(_ view:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error){enabled.wrappedValue=false}
        func webViewWebContentProcessDidTerminate(_ view:WKWebView){fallback()}
        func userContentController(_ controller:WKUserContentController,didReceive message:WKScriptMessage,
                                   replyHandler: @escaping @MainActor (Any?,String?)->Void) {
            guard ready,message.frameInfo.isMainFrame,studio.mapTab,state["drawing"] != nil,
                  let body=message.body as? [String:Any],body["scene"] as? String==studio.city.id,
                  body["revision"] as? Int==revision,
                  let from=body["street"] as? [Double],let to=body["target"] as? [Double]
            else {replyHandler(nil,nil);return}
            let g=studio.grid
            let preview=g.streetPreview(from,to,arc:studio.streetArc)
            let path=preview.plan.map{g.streetPath($0.road)} ?? []
            replyHandler(["path":path,"issue":tr(preview.issue)] as [String:Any],nil)
        }
        func userContentController(_ controller:WKUserContentController,didReceive message:WKScriptMessage){
            guard ready,message.frameInfo.isMainFrame,studio.mapTab,
                  let body=message.body as? [String:Any],body["scene"] as? String==studio.city.id,
                  body["revision"] as? Int==revision else{return}
            if let active=body["streetTool"] as? Bool {
                studio.setStreetTool(active);return
            }
            if studio.trial.active, let choice=body["trial"] as? String {
                let target=body["target"] as? [Double]
                guard let target,validPosition(target) else {return}
                TrialMapTap(hit:body["id"] as? String,choice:choice).perform(studio,at:target)
                return
            }
            if state["drawing"] != nil,let from=body["street"] as? [Double],let to=body["target"] as? [Double] {
                studio.drawStreet(from,to);return
            }
            guard !studio.trial.active else {return}
            if studio.painting,let points=body["stroke"] as? [[Double]],points.count<=2048 {
                studio.commitStroke(points);return
            }
            if let target=body["target"] as? [Double],validPosition(target) {
                if studio.tool == .start,let id=studio.anchor,studio.city.anchors.contains(where:{$0.id==id}) {
                    studio.updateDesign{$0.anchors[id]=target}; return
                }
                if studio.tool == .zones,let index=body["vertex"] as? Int,studio.zones.indices.contains(studio.zone),
                   studio.zones[studio.zone].indices.contains(index) {
                    studio.vertex=index;studio.moveVertex(target);return
                }
            }
            if let asset=body["asset"] as? String,let target=body["target"] as? [Double] {
                _=studio.addAsset(asset,at:target);return
            }
            guard let id=body["id"] as? String else{return}
            guard !studio.extra.locked.contains(id),!studio.extra.hidden.contains(id) else{return}
            if var o=studio.allObjects.first(where:{$0.id==id && $0.enabled}) {
                if let transform=body["transform"] as? [Double],transform.count==3,o.polar==nil {
                    o.rotation=transform[0];o.scale=transform[1];o.elevation=transform[2];studio.replaceObject(o)
                } else if let target=body["target"] as? [Double],let from=body["from"] as? [Double],
                   from==o.pos,validPosition(target) {o.pos=target;studio.replaceObject(o)}
                studio.selected=id;studio.tool = .assets;studio.outliner=false;return
            }
            guard let marker=studio.marker(id),!studio.hiddenMarker(marker),!studio.lockedMarker(marker) else{return}
            if let target=body["target"] as? [Double],let from=body["from"] as? [Double],
               from == studio.maps.now.position(marker) {
                studio.move(marker,to:target)
            }
            studio.selected=id
        }
    }
    func makeCoordinator()->Coordinator{Coordinator(s,$enabled)}
    func makeNSView(context:Context)->WKWebView{
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(context.coordinator,name:"marker")
        config.userContentController.addScriptMessageHandler(context.coordinator,contentWorld:.page,name:"streetPreview")
        EditorLanguage.localizePanel(config)
        let view=WKWebView(frame:.zero,configuration:config)
        let dir=s.engine.folder.appendingPathComponent("Campaigns")
        let keys=context.coordinator.keyboard
        keys.direction={ [weak view,weak bridge=context.coordinator] x,y,turn in
            guard bridge?.ready==true else{return}
            view?.callAsyncJavaScript("navigate(x,y,turn)",arguments:["x":x,"y":y,"turn":turn],in:nil,in:.page,completionHandler:nil)
        }
        // The viewer targets Y=0. Offset XZ to move vertically without changing the camera pitch.
        keys.fly={ [weak view,weak bridge=context.coordinator] _,_,rise in
            guard rise != 0,bridge?.ready == true else {return}
            view?.callAsyncJavaScript("""
              if(!cam || mix || drag || cam[2]<=0) return;
              stopZoom(); free();
              const [angle,scale,pitch,,focal]=cam, d=focal/scale;
              const next=min(1200,max(2,d+rise*0.1*Number($('speed').value)/pitch));
              const shift=(next-d)*sqrt(1-pitch*pitch);
              cam[5]-=shift*sin(angle*PI/180); cam[6]+=shift*cos(angle*PI/180);
              cam[1]=focal/next;
              redraw();
              """,arguments:["rise":rise],in:nil,in:.page,completionHandler:nil)
        }
        keys.attach(view)
        view.navigationDelegate=context.coordinator
        view.underPageBackgroundColor=NSColor(calibratedWhite:0.08,alpha:1)
        view.loadFileURL(dir.appendingPathComponent("City3D.html"),allowingReadAccessTo:dir)
        return view
    }
    func updateNSView(_ view:WKWebView,context:Context){
        guard s.mapTab else{return}
        let bridge=context.coordinator
        let dir=s.engine.folder.appendingPathComponent(s.city.id=="0d8ed6c5" ? "Terrain":"Terrain/"+s.city.id)
        let input=CitySurface(dir:dir,strokes:s.extra.brushes.filter{!$0.mask},patch:s.binaries[MapOrigin.key],
            custom:s.extra.customGround,height:s.binaries["height"],layers:s.binaries["layers"],variant:s.sceneVariant,
            blankLayers:s.extra.mapOrigin?.blank == true ? s.extra.mapOrigin?.layers : nil,sha:s.city.sha,campaign:s.city.preset != nil)
        bridge.prepare(input,in:view)
        var models=[String:Any]()
        var meshes=[String:String](),textures=[String:String](),albedos=[String:String]()
        let additions:[[String:Any]]=s.allObjects.compactMap{o in
            guard o.enabled,!s.extra.hidden.contains(o.id) else{return nil}
            let a=o.asset==Landship.id ? Landship.asset : s.engine.assets[o.asset]
            var pieces=a?.parts ?? []
            if s.trial.active,let unit=s.trial.units[o.id],let source=s.engine.buildings[unit.key],
               source.models.first?.key==o.asset,s.binaries[o.asset]==nil {
                pieces=unit.finishedTemplate.flatMap{TrialArea.finished[$0]} ?? source.models
            }
            var parts:[[Any]]=pieces.map{[$0.key,$0.matrix]}
            for piece in pieces where a?.external == true || o.asset==Landship.id || s.trial.active {
                let folder=s.engine.folder.appendingPathComponent(a?.directory ?? "Models")
                do {try CitySurface.loadModel(piece.key,folder,&models,&textures)}
                catch {NSLog("Modelo 3D %@ · %@",o.asset,error.localizedDescription)}
            }
            if a==nil,let data=s.binaries[o.asset] {
                if meshes[o.asset]==nil {meshes[o.asset]=data.base64EncodedString()}
                if let key=s.extra.assets.first(where:{$0.id==o.asset})?.albedo,let png=s.binaries[key] {
                    if textures[key]==nil {textures[key]=png.base64EncodedString()}
                    albedos[o.asset]=key
                }
                parts=[[o.asset,[1,0,0,0,1,0,0,0,1,0,0,0]]]
            }
            return ["id":o.id,"name":o.name,"kind":a?.kind ?? "city","parts":parts,"pos":o.pos,"turn":o.rotation,"scale":o.scale,"height":o.elevation,"free":o.polar==nil,"align":s.extra.aligned.contains(o.id)]
        }
        var moves=s.maps.now.moves.mapValues{["before":$0.before,"after":$0.after]}
        for ref in s.city.landmarks {
            if let pos=s.design.anchors[ref.id] {moves[ref.id]=["before":ref.pos,"after":pos]}
        }
        let markers=s.mapMarkers
        let active=Set(markers.map(\.owner))
        let visible=markers.filter{!s.hiddenMarker($0)}
        let pairs=markers.filter(\.shared).map { ["id":$0.id,"source":$0.owner,"pos":$0.pos] as [String:Any] }
        let hidden=Set(s.extra.hidden + s.city.points.filter{!active.contains($0.id)}.map(\.id) +
            markers.filter{s.hiddenMarker($0)}.map(\.id))
        let locked=s.extra.locked + visible.filter{$0.site != nil && s.lockedMarker($0)}.map(\.id)
        let points:[[String:Any]]=visible.map { point in
            var data:[String:Any]=["id":point.id,"kind":point.kind,"pos":point.pos]
            if let site=point.site {
                data["source"]=site.source
                data["number"]=site.number
                data["shared"]=point.shared
                data["height"]=site.height
                let position=s.maps.now.position(point)
                if position != point.pos { moves[point.id]=["before":point.pos,"after":position] }
            }
            return data
        }
        var payload:[String:Any]=[
            "added":additions,"models":models,"meshes":meshes,"png":textures,"albedos":albedos,
            "generation":bridge.generation,"sun":s.extra.climate.sun,"fog":s.extra.climate.fog,
            "rings":s.city.rings,"title":s.city.name(s.mode),"variant":s.sceneVariant,
            "masks":s.extra.brushes.filter{$0.mask}.map{["tool":$0.tool.rawValue,"path":$0.path,"radius":$0.radius] as [String:Any]},
            "hidden":hidden.sorted(),"locked":locked,"pairs":pairs,
            "snow":s.extra.climate.snow,"smoke":s.extra.climate.smoke,"zones":s.design.zones ?? [],
            "scene":s.city.id,"sha":s.city.sha,"filter":s.filter,"selected":s.selected ?? "",
            "bounds":bounds,"references":references,
            "points":points,
            "landmarks":s.landmarks.map{["name":$0.name,"pos":$0.pos] as [String:Any]},
            "moves":moves]
        if s.trial.active {
            payload["trial"]=s.trialChoice
            payload["trialHour"]=TrialLighting.hour(s.trial.minutes)
            payload["parcels"]=(s.choiceAreas ?? []).map(\.pos)
            payload["trialHeat"]=s.trial.generator>0
            if let weather=TrialLighting.precipitation(s.trial.weatherID,s.trial.temperature) {
                payload["rain"]=weather.rainDepth != nil
                payload["snow"]=min(1,weather.life*weather.rate/1200)
            }
        } else if s.painting {
            payload["brush"]=["radius":s.brush.radius,"tool":s.brush.tool.rawValue] as [String:Any]
        } else if s.tool == .zones {
            payload["editZone"]=s.zone
        } else if s.tool == .start {payload["anchor"]=s.anchor ?? ""}
        let draw=s.tool == .streets && !s.painting && !s.outliner
        let g=s.grid
        let netVisible=s.extra.mapOrigin?.blank != true && !s.extra.hidden.contains(g.net.id)
        payload["streetTool"]=draw
        if netVisible {
            payload["roadNet"]=["center":g.center,"base":g.net.base,"step":g.net.step,
                "changed":!g.plans.isEmpty || g.center != g.net.center || s.extra.customGround != nil,
                "lines":g.roads.map { [Double($0.inner),Double($0.outer),$0.start,$0.span] }] as [String:Any]
        }
        payload["streets"]=g.plans.map{g.streetPath($0.road)}
        if draw && s.streetBlock(g)==nil {
            payload["drawing"]=["arc":s.streetArc,"base":g.net.base,"step":g.net.step,"center":g.center] as [String:Any]
        }
        if s.drawGrid || draw {
            let first=g.minimum(s.activeObject)
            let firstRing=draw ? 0:first
            let overlay:[String:Any]=[
                "center":g.center,"step":g.net.step,"reserve":g.radius(first),
                "firstRadius":g.radius(firstRing),"steps":max(0,g.last-firstRing+1),"bands":g.bands(s.activeObject),
                "zones":g.zones,"hole":g.arc(g.radius(first),0,360),
                "taken":g.occupied.map(g.shape)+g.piles,
                "newLots":g.objects.compactMap{$0.polar}.map(g.shape),
                "roads":netVisible ? g.roads.prefix(g.net.roads.count).filter{$0.connected}.map(g.streetPath):[]]
            payload["grid"]=overlay
        }
        var previous=bridge.state
        previous.removeValue(forKey:"revision")
        guard !NSDictionary(dictionary:previous).isEqual(to:payload) else{return}
        bridge.revision+=1
        bridge.state=payload
        bridge.state["revision"]=bridge.revision
        bridge.present(view)
    }
    static func dismantleNSView(_ view:WKWebView,coordinator:Coordinator){
        coordinator.preparing?.cancel()
        coordinator.keyboard.detach()
        coordinator.ready=false
        view.navigationDelegate=nil
        view.configuration.userContentController.removeScriptMessageHandler(forName:"marker")
        view.configuration.userContentController.removeScriptMessageHandler(forName:"streetPreview",contentWorld:.page)
        view.stopLoading()
    }
}
