import SwiftUI
import WebKit

struct FrostlandDestination {
    let id:String, city:String, es:String, en:String
    var name:String {authorText(es,en)}
    static let all=[
        Self(id:"all",city:"",es:"Tierra helada completa",en:"All of Frostland"),
        Self(id:"new-london",city:"13c36b98",es:"Un nuevo hogar",en:"A New Home"),
        Self(id:"the-arks",city:"06a7bdeb",es:"Las arcas",en:"The Arks"),
        Self(id:"the-refugees",city:"814a3248",es:"Los refugiados",en:"The Refugees"),
        Self(id:"winterhome",city:"f3b88360",es:"La caída de Invernia",en:"The Fall of Winterhome"),
        Self(id:"site-113",city:"0d8ed6c5",es:"El último otoño",en:"The Last Autumn"),
        Self(id:"outpost-11",city:"5c086a66",es:"Al límite",en:"On the Edge"),
        Self(id:"old-dreadnought",city:"",es:"Viejo Acorazado",en:"Old Dreadnought")
    ]
}

extension FrostlandDestination {
    static var scenarios:[Self] { all.filter{!$0.city.isEmpty} + [
        Self(id:"pits",city:"ad2e7259",es:"Fosas",en:"The Rifts"),
        Self(id:"rock",city:"17f844ff",es:"Roca colgante",en:"Hanging Rock"),
        Self(id:"snow",city:"28f0e4a8",es:"Montañas de nieve",en:"Snowdrifts"),
        Self(id:"grove",city:"582e287e",es:"Arboleda helada",en:"Frozen Grove"),
        Self(id:"crags",city:"d6a6e392",es:"Riscos",en:"Crags"),
        Self(id:"canyon",city:"e4fef29c",es:"Cañón",en:"Canyon"),
        Self(id:"flats",city:"fb7bd11e",es:"Llanura",en:"Flats"),
        Self(id:"crater",city:"54321472",es:"Cráter",en:"Crater")
    ] }
    static func city(_ id:String)->Self? {scenarios.first{$0.city == id}}
}

extension Studio {
    var explorationCity:String {landRoute.city.isEmpty ? city.id:landRoute.city}
    func openAtlas(city:String="") {
        if !city.isEmpty {openExploration(city);return}
        atlasPlace="all";landSelection="";landAtlasVisible=true;section = .land
    }
    func openModel(_ id:String) {
        guard FrostlandDestination.all.contains(where:{$0.id==id}) else {return}
        atlasPlace=id;landSelection="";landAtlasVisible=true;section = .land
    }
    func openExploration(_ city:String) {
        guard FrostlandDestination.city(city) != nil else {return}
        if landRoute.city != city {
            landRoute=(city,landBookmarks[city]?.variant ?? "",landBookmarks[city]?.site ?? "")
        }
        landSelection="";landAtlasVisible=false;section = .land
    }
    func openLandRoutes() {
        let target=FrostlandDestination.all.first{$0.id==atlasPlace}?.city ?? ""
        openExploration(target.isEmpty ? explorationCity:target)
    }
}

struct FrostlandPicker: View {
    @ObservedObject var s:Studio
    var body:some View {
        let target=s.landAtlasVisible ? FrostlandDestination.all.first{$0.id==s.atlasPlace}:FrostlandDestination.city(s.explorationCity)
        Menu {
            Button(FrostlandDestination.all[0].name){s.openAtlas()}
            Divider()
            Section(authorText("Campañas · Exploración","Campaigns · Exploration")){
                ForEach(FrostlandDestination.scenarios.prefix(6),id:\.city){entry in
                    Button(entry.name){s.openExploration(entry.city)}
                }
            }
            Menu(authorText("Infinito · Exploración","Endless · Exploration")){
                ForEach(FrostlandDestination.scenarios.dropFirst(6),id:\.city){entry in
                    Button(entry.name){s.openExploration(entry.city)}
                }
            }
            Divider()
            Button(authorText("Viejo Acorazado · Modelo 3D","Old Dreadnought · 3D model")){s.openModel("old-dreadnought")}
        } label: {
            HStack(spacing:7) {
                Text(target?.name ?? FrostlandDestination.all[0].name).lineLimit(1).minimumScaleFactor(0.82)
                Image(systemName:"chevron.down").font(.caption)
            }
        }.menuIndicator(.hidden).frame(width:200)
        .accessibilityLabel(authorText("Escenario de exploración","Exploration scenario"))
    }
}

struct FrostlandAtlas:View {
    @ObservedObject var s:Studio
    @State private var attempt=0
    @State private var focus=0
    @State private var phase=AtlasPhase.loading
    var body:some View {
        VStack(spacing:0){
            HStack(spacing:12){
                Label(s.atlasPlace=="all" ? authorText("Atlas","Atlas"):authorText("Modelo 3D","3D model"),systemImage:"globe.europe.africa.fill")
                    .font(.custom(treeFont,size:17)).foregroundStyle(ice)
                FrostlandPicker(s:s)
                Button {s.openAtlas();focus+=1} label:{
                    Image(systemName:"arrow.up.left.and.arrow.down.right")
                }.help(authorText("Ver Tierra helada completa","Show all of Frostland"))
                Spacer()
                if s.atlasPlace=="all" {
                    Text(authorText("Ubicaciones de FP1 aproximadas","Approximate FP1 locations")).foregroundStyle(dim)
                    Button {s.openLandRoutes()} label:{
                        Label(authorText("Explorar · ","Explore · ")+(FrostlandDestination.city(s.explorationCity)?.name ?? ""),systemImage:"point.topleft.down.to.point.bottomright.curvepath")
                    }.buttonStyle(GameButton(primary:true))
                } else if s.atlasPlace != "old-dreadnought" {
                    Button(authorText("Mapa de exploración","Exploration map")){s.openLandRoutes()}.buttonStyle(GameButton(primary:true))
                } else {
                    Button(authorText("Tierra helada completa","All of Frostland")){s.openAtlas()}.buttonStyle(GameButton(primary:true))
                }
            }.padding(.horizontal,15).frame(height:44).background(GameSurface())
            Divider()
            ZStack {
                AtlasWeb(s:s,phase:$phase,focus:focus).id(attempt)
                if phase == .loading {
                    ProgressView(authorText("Cargando Tierra helada…","Loading Frostland…"))
                        .padding().background(panel).allowsHitTesting(false)
                } else if phase == .failed {
                    VStack(spacing:12){
                        Text(authorText("No se pudo cargar el atlas 3D. El plano de rutas sigue disponible.","The 3D atlas could not load. The route map is still available."))
                        Button(authorText("Reintentar","Retry")){phase = .loading;attempt+=1}
                            .buttonStyle(GameButton(primary:true))
                    }.padding(24).background(panel)
                }
            }
        }.background(ink)
    }
}

private enum AtlasPhase {case loading,ready,failed}

private struct AtlasWeb:NSViewRepresentable {
    @ObservedObject var s:Studio
    @Binding var phase:AtlasPhase
    let focus:Int

    final class Bridge:NSObject,WKNavigationDelegate,WKScriptMessageHandler {
        let studio:Studio
        let phase:Binding<AtlasPhase>
        var active=true
        var ready=false
        var focus:Int
        var shown=""
        init(_ studio:Studio,_ phase:Binding<AtlasPhase>,_ focus:Int) {
            self.studio=studio;self.phase=phase;self.focus=focus
        }
        func fail() {
            guard active else {return}
            ready=false
            phase.wrappedValue = .failed
        }
        func userContentController(_ handler:WKUserContentController,didReceive message:WKScriptMessage) {
            guard active,studio.section == .land,studio.landAtlasVisible,
                  message.frameInfo.isMainFrame,let page=message.webView,
                  let id=message.body as? String,id.utf8.count<=80 else {return}
            switch id {
            case "error":fail()
            case "ready":
                ready=true
                phase.wrappedValue = .ready
                sync(page,focus)
            default:
                guard ready else {return}
                if id.hasPrefix("explore:") {
                    let model=String(id.dropFirst(8))
                    if let target=FrostlandDestination.all.first(where:{$0.id==model && !$0.city.isEmpty}) {
                        studio.openExploration(target.city)
                    }
                    return
                }
                guard FrostlandDestination.all.contains(where:{$0.id==id}) else {return}
                shown=id
                if studio.atlasPlace != id {studio.atlasPlace=id}
            }
        }
        func sync(_ page:WKWebView,_ request:Int) {
            let refocus=focus != request
            focus=request
            let id=studio.atlasPlace
            guard active,ready,shown != id || refocus,
                  FrostlandDestination.all.contains(where:{$0.id==id}) else {return}
            shown=id
            page.callAsyncJavaScript("window.frostland.select(destination,false)",arguments:["destination":id],in:nil,in:.page) { [weak self] result in
                if case .failure = result {self?.fail()}
            }
        }
        func webView(_ page:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void) {
            decisionHandler(action.request.url == FrostlandAssets.index ? .allow:.cancel)
        }
        func webView(_ page:WKWebView,didFail navigation:WKNavigation!,withError error:Error){fail()}
        func webView(_ page:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error){fail()}
        func webViewWebContentProcessDidTerminate(_ page:WKWebView){fail()}
    }

    func makeCoordinator()->Bridge {Bridge(s,$phase,focus)}
    func makeNSView(context:Context)->WKWebView {
        let config=WKWebViewConfiguration(), bridge=context.coordinator
        config.websiteDataStore = .nonPersistent()
        FrostlandAssets.install(in:config,directory:EditorRuntime.code.appendingPathComponent("Frostland"),cache:s.engine.folder)
        #if FROST_ATLAS_CHECK
        ChecksAtlas.driveFrames(config)
        #endif
        config.userContentController.add(bridge,name:"atlasPlace")
        let locale=EditorLanguage.shared.english ? "en":"es"
        config.userContentController.addUserScript(WKUserScript(source:"window.frostlandLanguage='\(locale)'",injectionTime:.atDocumentStart,forMainFrameOnly:true))
        let page=WKWebView(frame:.zero,configuration:config)
        page.navigationDelegate=bridge
        page.load(URLRequest(url:FrostlandAssets.index))
        DispatchQueue.main.asyncAfter(deadline:.now()+30) { [weak bridge] in
            if let bridge,!bridge.ready {bridge.fail()}
        }
        return page
    }
    func updateNSView(_ view:WKWebView,context:Context){context.coordinator.sync(view,focus)}
    static func dismantleNSView(_ view:WKWebView,coordinator:Bridge){
        coordinator.active=false
        view.navigationDelegate=nil
        view.configuration.userContentController.removeScriptMessageHandler(forName:"atlasPlace")
        view.stopLoading()
    }
}
