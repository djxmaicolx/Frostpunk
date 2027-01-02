import SwiftUI

@main @MainActor struct ChecksReleaseReview {
    static func main() {
        do {try run()} catch {
            print("FAILED · "+error.localizedDescription)
            exit(1)
        }
    }

    static func run() throws {
        NSApplication.shared.appearance=NSAppearance(named:.darkAqua)
        let engine=try Engine(EditorRuntime.cache)
        let bank=URL(fileURLWithPath:CommandLine.arguments[1]).standardizedFileURL.resolvingSymlinksInPath()
        let fm=FileManager.default
        func check(_ value:Bool,_ what:String) throws {if !value {throw Problem(what)}}
        func rejected(_ action:() throws -> Void) throws {
            do {try action()} catch {return}
            throw Problem("Se aceptó una operación incompatible.")
        }
        try check(try fm.contentsOfDirectory(atPath:bank.path).isEmpty,"Usa un banco vacío.")
        let game=bank.appendingPathComponent("Juego")
        let framework=game.appendingPathComponent("FrostFramework")
        let reader=framework.appendingPathComponent("Developer/AppEntry")
        let provider=framework.appendingPathComponent("Mods/WhatIf")
        try fm.createDirectory(at:reader,withIntermediateDirectories:true)
        try fm.createDirectory(at:provider,withIntermediateDirectories:true)
        try check(ReleaseTarget.whatIf.notices(in:framework).count==2,"Faltan proveedor y lector.")
        try Data().write(to:reader.appendingPathComponent("frostcampaign.py"))
        try check(ReleaseTarget.campaign(named:false).notices(in:framework).isEmpty,"Campaña independiente sin proveedor.")
        try check(ReleaseTarget.campaign(named:true).notices(in:framework).count==1,"Lector anterior a Invernia.")
        try check(ReleaseTarget.whatIf.notices(in:framework).count==2,"Faltan selector y proveedor.")
        try Data("_hosted_campaign SELECTOR_ASSET check_windows_target".utf8).write(to:reader.appendingPathComponent("mods.py"))
        try check(ReleaseTarget.whatIf.notices(in:framework).count==1,"Sin proveedor.")
        try encode(["id":"WhatIf","version":"1.3.0"]).write(to:provider.appendingPathComponent("mod.json"))
        try check(ReleaseTarget.whatIf.notices(in:framework).isEmpty,"Proveedor detectado.")
        var site=Extras()
        site.campaign=CampaignDraft(site:true,scene:"0d8ed6c5",owner:SiteKit.id,summary:"Prueba")
        try check(ReleaseTarget(site) == .siteFolder,"La referencia anterior usa carpeta.")
        site.campaign?.referencePin=SiteKit.v27
        try check(ReleaseTarget(site) == .whatIf,"v27 conserva la exportación ZIP.")
        site.campaign?.referencePin=SiteKit.v28
        try check(ReleaseTarget(site) == .whatIf,"La referencia reciente usa ZIP de Expansiones.")
        try rejected {try ReleaseReview.checkDestination(provider.appendingPathComponent("banco.zip"),development:true,game:game)}
        try ReleaseReview.checkDestination(bank.appendingPathComponent("banco.zip"),development:true,game:game)
        for path in ["P.frostmod/Overrides","P.FROSTMOD","Frostpunk.app/Contents"] {
            try rejected {try ReleaseReview.checkDestination(bank.appendingPathComponent(path+"/fallo.zip"),development:false)}
        }

        let studio=Studio(engine)
        let initial=studio.work
        var trial=Placed(asset:"muestra",name:"Ejemplo",pos:[0,0],footprint:[0,0,1,1])
        trial.previewType="prueba"
        studio.extra.instances=[trial]
        try check(try studio.work.staticTextures(engine.folder).isEmpty,"No pedir texturas de simulación.")
        try check(studio.work.excluded(engine).count==1 && ReleaseReview(studio.work,engine).contents.isEmpty,"No incluir el ensayo.")
        studio.extra.instances[0].enabled=false
        try check(studio.work.excluded(engine).count==1,"No duplicar un objeto desactivado.")
        studio.extra.instances[0].enabled=true
        studio.extra.instances[0].previewType=nil
        var type=BuildingType()
        type.costs["hours"]=0
        studio.extra.types=[type]
        try check(studio.developmentNotice != nil && !ReleaseReview(studio.work,engine).issues.isEmpty,"Conflicto de tipo e instancia.")
        studio.extra=initial.extras

        let reference=try CampaignDraft.create(engine,site:false,scene:"f3b88360",owner:"ensayo_review",title:"Prueba de exportación")
        let campaign=Studio(engine)
        try check(campaign.presentWorkspace(reference),"Abrir Invernia.")
        campaign.extra.templateTrials=[UniversalLab(code:"T09",title:authorText("Ensayo de suministros","Supply trial"))]
        let work=campaign.work
        let review=ReleaseReview(work,engine)
        try check(review.target == .campaign(named:true) && review.excluded.count==1 && review.issues.isEmpty,"Alcance de Invernia.")
        let project=bank.appendingPathComponent("Prueba.frostmod")
        _=try work.save(project,engine,previous:nil)
        let restored=try ModWorkspace.open(project,engine).0
        try check(restored.extras.templateTrials==work.extras.templateTrials,"El ensayo sigue en el proyecto.")
        let files=try restored.cookFiles(engine)
        try check(files==reference.cookFiles(engine),"El ensayo no cambia los archivos de la campaña.")
        if ProcessInfo.processInfo.environment["FROSTEDITOR_RELEASE_ZIP"]=="1" {
            print(try runCook(engine.folder,files,.zip,bank.appendingPathComponent("Campaña.zip")))
        }
        campaign.section = .review
        let host=NSHostingView(rootView:Workspace(s:campaign,art:GameInterface(folder:EditorRuntime.cache)))
        let window=NSWindow(contentRect:NSRect(x:-3500,y:-2500,width:1030,height:625),styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false
        window.contentView=host
        window.orderBack(nil)
        defer {window.orderOut(nil)}
        func show(_ name:String,_ width:Int,_ height:Int) throws {
            window.setContentSize(NSSize(width:width,height:height))
            RunLoop.main.run(until:Date().addingTimeInterval(0.35))
            host.layoutSubtreeIfNeeded()
            try check(Int(host.bounds.width)==width && Int(host.bounds.height)==height,"Dimensiones · "+name)
            guard ProcessInfo.processInfo.environment["FROSTEDITOR_NO_CAPTURES"] != "1" else {return}
            guard let bitmap=host.bitmapImageRepForCachingDisplay(in:host.bounds) else {throw Problem(name)}
            host.cacheDisplay(in:host.bounds,to:bitmap)
            try bitmap.representation(using:.png,properties:[:])?.write(to:bank.appendingPathComponent(name+".png"))
        }
        campaign.extra.blocks=BlockDraft(workspace:"",base:"",fields:[:],pending:true,programs:[])
        try show("Invernia",1030,625)
        campaign.extra.blocks=nil
        campaign.extra.menu="{}"
        campaign.extra.exportMenu=true
        try check(ReleaseReview(campaign.work,engine).affectsOtherGames,"Distinguir cambios globales.")
        campaign.extra.menu=nil
        campaign.extra.exportMenu=nil
        campaign.extra.land="{}"
        try check(!ReleaseReview(campaign.work,engine).issues.isEmpty,"Conflicto al editar Tierrahelada directamente.")
        try rejected {_=try campaign.work.cookFiles(engine)}
        try show("Conflicto",1160,755)
        if ProcessInfo.processInfo.environment["FROSTEDITOR_RELEASE_SITE113"]=="1" {
            let current=try CampaignDraft.create(engine,site:true,scene:"",owner:"",title:"",expected:SiteKit.v28)
            let active=ReleaseReview(current,engine)
            try check(active.issues.isEmpty && !active.affectsOtherGames && active.target == .whatIf,"Alcance de Site113.")
            let installed=gameFolder.appendingPathComponent("FrostFramework")
            try check(active.target.notices(in:installed).isEmpty,"Comprobar el lector y el proveedor reales.")
            let variant=Studio(engine)
            try check(variant.presentWorkspace(current),"Abrir Site113.")
            variant.section = .review
            host.rootView=Workspace(s:variant,art:GameInterface(folder:EditorRuntime.cache))
            try show("Site113",1030,625)
        }
        print("OK · revisión previa, perfiles, exclusiones, conflictos, destinos y campaña con ensayo local")
    }
}
