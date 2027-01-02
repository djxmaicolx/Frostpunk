import SwiftUI
import WebKit

struct ExplorationPane:View {
    @ObservedObject var s:Studio
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:9) {
                FrostlandPicker(s:s)
                Button {s.openAtlas()} label:{
                    Label("Atlas",systemImage:"globe.europe.africa.fill")
                }.help(authorText("Tierra helada completa","All of Frostland"))
                if let model=FrostlandDestination.all.first(where:{$0.city == s.explorationCity && !$0.city.isEmpty}) {
                    Button {s.openModel(model.id)} label:{
                        Label(authorText("Modelo 3D","3D model"),systemImage:"cube")
                    }.help(authorText("Ver la ciudad de este escenario","View this scenario’s city"))
                }
                Spacer(minLength:4)
                if s.dirty {Circle().fill(amber).frame(width:7,height:7)}
                Button {s.undo()} label:{Image(systemName:"arrow.uturn.backward")}
                    .disabled(s.landHistory.past.isEmpty).help(tr("Deshacer"))
                Button {s.undo(true)} label:{Image(systemName:"arrow.uturn.forward")}
                    .disabled(s.landHistory.future.isEmpty).help(tr("Rehacer"))
                Button(authorText("Original","Original")) {
                    s.originalSheet=s.currentOriginal ?? OriginalRequest(id:"")
                }.help(tr("Comportamiento original")).disabled(s.landSelection.isEmpty)
                Button("JSON…"){s.exportDesign()}.disabled(s.extra.land==nil).help(tr("Exportar diseño JSON…"))
                Button(authorText("Guardar","Save")){s.saveWorkspace()}.keyboardShortcut("s").buttonStyle(GameButton(primary:true)).help(tr("Guardar proyecto"))
            }.buttonStyle(GameButton()).padding(.horizontal,12).frame(height:44).background(GameSurface())
            ExplorationWeb(s:s)
            if !s.report.isEmpty {
                Text(tr(s.report)).lineLimit(2).foregroundStyle(ice).textSelection(.enabled)
                    .frame(maxWidth:.infinity,alignment:.leading).padding(6)
            }
        }.background(ink)
    }
}

private struct ExplorationWeb:NSViewRepresentable {
    @ObservedObject var s:Studio
    static var index:URL {EditorRuntime.code.appendingPathComponent("Build/Exploration.html")}
    @MainActor final class Bridge:NSObject,WKNavigationDelegate,WKScriptMessageHandler {
        let studio:Studio
        var live=true, ready=false
        var current="", last:String?
        var terrain:Task<Void,Never>?
        var names:Task<Void,Never>?
        init(_ studio:Studio){self.studio=studio}
        func webView(_ page:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void) {
            decisionHandler(action.request.url?.standardizedFileURL==ExplorationWeb.index.standardizedFileURL ? .allow:.cancel)
        }
        func failed() {
            if live {studio.report=authorText("No se pudo abrir la exploración. Comprueba los datos de Tierra helada.","Could not open exploration. Check the Frostland data.")}
        }
        func webViewWebContentProcessDidTerminate(_ page:WKWebView){failed()}
        func webView(_ page:WKWebView,didFail navigation:WKNavigation!,withError error:Error){failed()}
        func webView(_ page:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error){failed()}
        func webView(_ page:WKWebView,didFinish navigation:WKNavigation!) {
            guard live else {return}
            let folder=studio.engine.folder
            let path=folder.appendingPathComponent("Trees/Worlds.js")
            let prefix="const WORLDS="
            guard let text=try? String(contentsOf:path,encoding:.utf8).trimmingCharacters(in:.whitespacesAndNewlines),
                  text.hasPrefix(prefix),text.hasSuffix(";"),text.utf8.count<4_194_304 else {failed();return}
            let data=String(text.dropFirst(prefix.count).dropLast())
            let transforms=Dictionary(uniqueKeysWithValues:FrostlandDestination.scenarios.compactMap{entry in
                FrostlandRelief.transform(entry.city).map{(entry.city,$0)}
            })
            let labels=Dictionary(uniqueKeysWithValues:FrostlandDestination.scenarios.map{($0.city,$0.name)})
            page.callAsyncJavaScript("configure(worlds,matrices,titles,english)",arguments:[
                "worlds":data,"matrices":transforms,"titles":labels,"english":EditorLanguage.shared.english
            ],in:nil,in:.page){[weak self,weak page] result in
                guard let self,let page,self.live else {return}
                guard case .success = result else {self.failed();return}
                self.ready=true
                self.sync(page)
            }
            let translations=EditorLanguage.shared.english ? GameLabels.english : [:]
            names=Task { [weak self,weak page] in
                let result=await Task.detached(priority:.utility){try? FrostlandNames.read(folder:folder,english:translations)}.value
                guard let self,let page,live,!Task.isCancelled else {return}
                page.callAsyncJavaScript("setNames(payload)",arguments:["payload":result ?? "{}"],in:nil,in:.page,completionHandler:nil)
            }
        }
        func sync(_ page:WKWebView) {
            guard live,ready,studio.section == .land,!studio.landAtlasVisible else {return}
            let city=studio.explorationCity
            let changed=current != city
            guard changed || last != studio.extra.land else {return}
            current=city;last=studio.extra.land
            let route=studio.landRoute
            page.callAsyncJavaScript("loadLand(raw,city,bit,point,changed)",arguments:[
                "raw":last ?? "","city":city,"bit":route.variant,"point":route.site,"changed":changed
            ],in:nil,in:.page){[weak self] result in if case .failure = result {self?.failed()}}
        }
        func userContentController(_ handler:WKUserContentController,didReceive message:WKScriptMessage){
            guard live,message.frameInfo.isMainFrame,let page=message.webView,
                  let args=message.body as? [String:String],let city=args["city"],city==current,
                  studio.section == .land,!studio.landAtlasVisible,studio.explorationCity==city else {return}
            if let grid=args["grid"] {
                let folder=studio.engine.folder
                terrain?.cancel()
                terrain=Task { [weak self,weak page] in
                    let relief=await Task.detached(priority:.userInitiated){try? FrostlandRelief.read(grid,folder:folder)}.value
                    guard let self,let page,live,!Task.isCancelled,current==city else {return}
                    page.callAsyncJavaScript("setRelief(city,raw)",arguments:["city":city,"raw":relief ?? ""],in:nil,in:.page,completionHandler:nil)
                }
                return
            }
            if let raw=args["design"] {
                let value=raw.isEmpty ? nil:raw
                do {if let value {try LandDesign.validate(value)}}
                catch {
                    studio.report=error.localizedDescription
                    current="";sync(page);return
                }
                if studio.extra.land != value {
                    last=value
                    studio.landHistory.push(value)
                    studio.extra.land=value
                    studio.invalidate()
                }
            }
            if let bit=args["bit"],let site=args["site"],let id=args["region"],bit.count<=10,site.count<=32,id.count==8 {
                let key=[id,bit,site].joined(separator:":")
                if studio.landRoute != (city,bit,site) {studio.landRoute=(city,bit,site)}
                studio.landBookmarks[city]=(bit,site)
                let original=OriginalRecord.index[key]==nil ? "":key
                if studio.landSelection != original {studio.landSelection=original}
            }
        }
    }
    func makeCoordinator()->Bridge {Bridge(s)}
    func makeNSView(context:Context)->WKWebView {
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(context.coordinator,name:"exploration")
        let page=WKWebView(frame:.zero,configuration:config)
        page.navigationDelegate=context.coordinator
        page.loadFileURL(Self.index,allowingReadAccessTo:Self.index.deletingLastPathComponent())
        return page
    }
    func updateNSView(_ page:WKWebView,context:Context){context.coordinator.sync(page)}
    static func dismantleNSView(_ page:WKWebView,coordinator:Bridge){
        coordinator.live=false;coordinator.terrain?.cancel();coordinator.names?.cancel()
        page.configuration.userContentController.removeScriptMessageHandler(forName:"exploration")
        page.navigationDelegate=nil
        page.stopLoading()
    }
}
