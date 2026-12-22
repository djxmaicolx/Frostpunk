import SwiftUI
import WebKit

// El documento sólo recibe datos de escena. Studio conserva el historial y la validación.
struct City3D:NSViewRepresentable {
    @ObservedObject var s:Studio
    let bounds:Bool
    let references:Bool
    @Binding var enabled:Bool

    @MainActor class Coordinator:NSObject,WKNavigationDelegate,WKScriptMessageHandler {
        let studio:Studio
        let enabled:Binding<Bool>
        let keyboard=MapKeyboard()
        var ready=false
        var state:[String:Any]=[:]
        var revision=0
        var lastSent=0
        init(_ studio:Studio,_ enabled:Binding<Bool>){self.studio=studio;self.enabled=enabled}
        func present(_ view:WKWebView){
            guard ready,lastSent != revision else{return}
            let sent=revision
            lastSent=revision
            view.callAsyncJavaScript("return receive(state)",arguments:["state":state],in:nil,in:.page){ [weak self] result in
                if case .failure(let error)=result,self?.lastSent==sent,self?.ready==true {
                    NSLog("Vista 3D %@",(error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String ?? error.localizedDescription)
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
        func userContentController(_ controller:WKUserContentController,didReceive message:WKScriptMessage){
            guard ready,message.frameInfo.isMainFrame,studio.mapTab,
                  let body=message.body as? [String:Any],body["scene"] as? String==studio.city.id,
                  body["revision"] as? Int==revision else{return}
            if studio.tool == .streets,let from=body["street"] as? [Double],let to=body["target"] as? [Double] {
                studio.drawStreet(from,to);return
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
            guard let marker=studio.city.points.first(where:{$0.id==id}) else{return}
            if let target=body["target"] as? [Double],let from=body["from"] as? [Double],
               from == (studio.maps.now.moves[id]?.after ?? marker.pos) {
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
        let view=WKWebView(frame:.zero,configuration:config)
        let dir=s.engine.folder.appendingPathComponent("Campaigns")
        let keys=context.coordinator.keyboard
        keys.direction={ [weak view,weak bridge=context.coordinator] x,y,turn in
            guard bridge?.ready==true else{return}
            view?.callAsyncJavaScript("navigate(x,y,turn)",arguments:["x":x,"y":y,"turn":turn],in:nil,in:.page,completionHandler:nil)
        }
        // El visor secundario fija el objetivo sobre Y=0. Compensar XZ al variar la
        // distancia para elevar el observador en vertical sin cambiar la inclinación.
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
        guard s.mapTab,s.city.titles["campaign"] != nil else{return}
        let bridge=context.coordinator
        var models=[String:Any]()
        var meshes=[String:String](),textures=[String:String](),albedos=[String:String]()
        let additions:[[String:Any]]=s.allObjects.compactMap{o in
            guard o.enabled,!s.extra.hidden.contains(o.id),o.asset != Landship.id else{return nil}
            let a=s.engine.assets[o.asset]
            var parts:[[Any]]=a?.parts.map{[$0.key,$0.matrix]} ?? []
            if a?.external == true, models[o.asset] == nil {
                let folder=s.engine.folder.appendingPathComponent(a?.directory ?? "Models")
                do {
                    let bytes=try Data(contentsOf:folder.appendingPathComponent(o.asset+".json"))
                    let model=try MetalAtlas.Mesh.readModel(bytes)
                    // El visor elimina las texturas añadidas al actualizar. Evitar claves del atlas base.
                    let groups:[[Any]]=model.parts.map { part in
                        let texture:Any = part.texture.map { "model/"+$0 } as Any? ?? NSNull()
                        return [part.first,part.count,texture]
                    }
                    models[o.asset]=["v":model.v.base64EncodedString(),"f":model.f.base64EncodedString(),
                        "normals":model.normals.base64EncodedString(),"uv":model.uv.base64EncodedString(),
                        "o":[model.o.x,model.o.y,model.o.z],"u":model.u,"parts":groups] as [String:Any]
                    for key in model.parts.compactMap(\.texture) where textures["model/"+key] == nil {
                        textures["model/"+key]=try Data(contentsOf:folder.appendingPathComponent(key+".image")).base64EncodedString()
                    }
                } catch { NSLog("Modelo 3D %@ · %@",o.asset,error.localizedDescription); return nil }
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
        let active=Set(s.activePoints.map(\.id))
        var payload:[String:Any]=[
            "added":additions,"models":models,"meshes":meshes,"png":textures,"albedos":albedos,
            "sculpt":s.extra.brushes.filter{$0.tool == .raise || $0.tool == .lower}.map{
                ["r":$0.radius,"delta":$0.strength*($0.tool == .lower ? -1:1),"points":$0.path] as [String:Any]
            },"hidden":s.extra.hidden + s.city.points.filter{!active.contains($0.id)}.map(\.id),"locked":s.extra.locked,
            "snow":s.extra.climate.snow,"smoke":s.extra.climate.smoke,"zones":s.design.zones ?? [],
            "scene":s.city.id,"sha":s.city.sha,"filter":s.filter,"selected":s.selected ?? "",
            "bounds":bounds,"references":references,
            "points":s.activePoints.filter{!s.extra.hidden.contains($0.id)}.map{["id":$0.id,"kind":$0.kind,"pos":$0.pos] as [String:Any]},
            "landmarks":s.landmarks.map{["name":$0.name,"pos":$0.pos] as [String:Any]},
            "moves":moves]
        let draw=s.tool == .streets
        let g=s.grid
        payload["streets"]=g.plans.map{g.streetPath($0.road)}
        if draw && s.city.preset != nil {
            payload["drawing"]=["arc":s.streetArc,"base":g.net.base,"step":g.net.step,"center":g.center] as [String:Any]
        }
        if s.showGrid || draw {
            let first=g.minimum(s.activeObject)
            let overlay:[String:Any]=[
                "center":g.center,"step":g.net.step,"reserve":g.radius(first),
                "steps":max(0,g.last-first+1),"bands":g.bands(s.activeObject),
                "zones":g.zones,"hole":g.arc(g.radius(first),0,360),
                "taken":g.occupied.map(g.shape)+g.piles,
                "newLots":g.objects.compactMap{$0.polar}.map(g.shape),
                "roads":g.roads.prefix(g.net.roads.count).filter{$0.connected}.map(g.streetPath)]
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
        coordinator.keyboard.detach()
        coordinator.ready=false
        view.navigationDelegate=nil
        view.configuration.userContentController.removeScriptMessageHandler(forName:"marker")
        view.stopLoading()
    }
}
