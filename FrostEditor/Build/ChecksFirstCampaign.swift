import SwiftUI

@main @MainActor struct ChecksFirstCampaign {
    typealias Row=[String:Any]
    static func main() {
        do {try run()} catch {print("FALLO",error.localizedDescription);exit(1)}
    }
    static func run() throws {
        NSApplication.shared.appearance=NSAppearance(named:.darkAqua)
        let engine=try Engine(EditorRuntime.cache)
        let dir=URL(fileURLWithPath:CommandLine.arguments[1]).standardizedFileURL.resolvingSymlinksInPath()
        guard try FileManager.default.contentsOfDirectory(atPath:dir.path).isEmpty else {throw Problem("El banco debe estar vacío.")}
        let previous=EditorRuntime.app
        defer {EditorRuntime.app=previous}
        EditorRuntime.app=dir.appendingPathComponent("Frostpunk.app")
        guard (try? SiteKit.read())==nil else {throw Problem("Hay una referencia externa seleccionada. Usa un perfil de prueba vacío.")}
        let studio=Studio(engine)
        studio.section = .guide
        let host=NSHostingView(rootView:Workspace(s:studio,art:GameInterface(folder:EditorRuntime.cache)))
        let window=NSWindow(contentRect:NSRect(x:-3500,y:-2500,width:1030,height:625),styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false
        window.contentView=host
        window.orderBack(nil)
        defer {window.orderOut(nil)}
        RunLoop.main.run(until:Date().addingTimeInterval(0.6))
        host.layoutSubtreeIfNeeded()
        guard Int(host.bounds.width)==1030,Int(host.bounds.height)==625,
              let bitmap=host.bitmapImageRepForCachingDisplay(in:host.bounds) else {throw Problem("Inicio de la guía")}
        host.cacheDisplay(in:host.bounds,to:bitmap)
        try bitmap.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent("Inicio.png"))
        studio.beginCampaign(false,scene:"13c36b98",owner:"faro",title:"Lighthouse")
        guard studio.extra.campaign?.site==false,let tree=ProjectTreeBlocks.shared.campaignTrees[studio.rules.scenario] else {throw Problem(studio.report)}
        let keys=tree.roster.filter{tree.affected($0,restoring:false).count==1}
        let locked=Set((ProjectTreeBlocks.shared.options["law"] ?? []).prefix(8).map{$0.0})
        studio.extra.campaign?.progression=CampaignProgression(omitted:Set(keys.prefix(6)),blocked:locked)
        studio.extra.campaign?.chapters=CampaignEpisode.shelter()
        let url=dir.appendingPathComponent("Lighthouse.frostmod")
        _=try studio.work.save(url,engine,previous:nil)
        let target=url.appendingPathComponent("Overrides/Editor.json")
        let manifest=url.appendingPathComponent("Manifest.json")
        let original=try Data(contentsOf:target)
        func simulate(_ update:(inout Row)->Void) throws {
            var raw=try JSONSerialization.jsonObject(with:original) as! Row
            var campaign=raw["campaign"] as! Row
            var options=campaign["progression"] as! Row
            update(&options)
            campaign["progression"]=options
            raw["campaign"]=campaign
            let bytes=try JSONSerialization.data(withJSONObject:raw)
            try bytes.write(to:target)
            var spec=try JSONSerialization.jsonObject(with:Data(contentsOf:manifest)) as! Row
            var files=spec["files"] as! [String:String]
            files["Overrides/Editor.json"]=digest(bytes)
            spec["files"]=files
            try JSONSerialization.data(withJSONObject:spec).write(to:manifest)
        }
        try simulate{$0["blocked"]=Array(locked.sorted().reversed())}
        let work=try ModWorkspace.open(url,engine).0
        guard try work.contents(engine)["Overrides/Editor.json"]==original,
              try work.cookFiles(engine).count==2 else {throw Problem("Orden de la colección")}
        for mutation in ["duplicate","unknown"] {
            try simulate{
                if mutation=="duplicate" {$0["blocked"]=locked.sorted()+[locked.first!]}
                else {$0["unknown"]=[] as [String]}
            }
            guard (try? ModWorkspace.open(url,engine))==nil else {throw Problem("Proyecto alterado aceptado")}
        }
        print("FIRST_CAMPAIGN_OK",EditorLanguage.shared.english ? "EN" : "ES","1030×625 · 6 tecnologías · 8 leyes · orden, duplicados y campo desconocido")
    }
}
