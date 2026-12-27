import SwiftUI

// Exercise the native tab and the Studio to .frostmod to ZIP workflow in isolation.
@main @MainActor struct ChecksBlocks {
    static func main() throws {
        let app = NSApplication.shared
        let studio = Studio(try Engine(EditorRuntime.cache))
        let out = URL(fileURLWithPath:CommandLine.arguments[1])
        let ui = ProcessInfo.processInfo.environment["FROSTEDITOR_BLOCK_CAPTURES"].map { URL(fileURLWithPath:$0) } ?? out
        try ChecksBlockUI.run(studio,ui)
        try ChecksUnifiedCatalog.run(studio)
        try ChecksProjectMap.run(studio)
        try ChecksRehearsal.run(studio)
        try ChecksFullMod.run(studio,out)
        let field = studio.items[tentID]!.fields.first{$0.group=="construction" && $0.resource=="wood"}!
        try studio.edit(tentID,field,7)
        studio.section = .blocks
        let window = NSWindow(contentRect:NSRect(x:-2600,y:0,width:1160,height:670),styleMask:.borderless,backing:.buffered,defer:false)
        window.contentView = NSHostingView(rootView:BlocksPane(studio:studio))
        window.orderBack(nil)
        let targets = ["Tent","Depot","Kitchen","WinterBalance"]
        var stage = 0
        var ticks = 0
        func step() {
            ticks += 1
            guard ticks < 150 else { print("Timeout",stage,studio.blockView?.message ?? "No hay pestaña");exit(1) }
            defer { DispatchQueue.main.asyncAfter(deadline:.now()+0.12) { step() } }
            guard let s = studio.blockView, let canvas = s.canvas else { return }
            do {
                guard !s.failed else { throw Problem(s.message) }
                guard s.ready, let plan = s.plan else { return }
                if stage == 0 {
                    guard s.graph.nodes.values.contains(where:{$0.fields["VALUE"]=="7"}),studio.extra.blocks == nil else {
                        throw Problem("Conversión de proyecto fallida")
                    }
                    canvas.add(try s.catalog.make("ff_capacity"))
                    guard s.graph.nodes.count == 3 else { throw Problem("No se insertó la acción") }
                    studio.undo()
                    guard s.graph.nodes.count == 2,studio.extra.blocks == nil else { throw Problem("Deshacer") }
                    studio.undo(true)
                    guard s.graph.nodes.count == 3 else { throw Problem("Rehacer") }
                    print("Proyecto → AppKit → historial OK")
                } else if stage <= targets.count {
                    let name = targets[stage-1]
                    let expected = try JSONSerialization.jsonObject(with: Data(contentsOf: out.appendingPathComponent(name+".json"))) as! [String:Any]
                    let test = try JSONSerialization.jsonObject(with:Data(plan.utf8)) as! [String:Any]
                    let actual = (test["mods"] as! [String:NSDictionary])["mi_mod"]
                    guard actual == (expected["mods"] as! [String:NSDictionary]).values.first else {throw Problem("Ejemplo incorrecto · "+name)}
                    print(name,"OK")
                }
                if stage < targets.count {
                    try s.example(targets[stage])
                    stage += 1
                    return
                }
                if stage == targets.count {
                    // Loading an example must preserve fields owned by other programs.
                    let depot = try s.catalog.example("Depot",owner:studio.active).compile(s.catalog)
                    let independent = BlockDraft(workspace:"",base:try studio.blockFingerprint(),fields:[:],pending:true,programs:[])
                    let other = Studio(studio.engine)
                    try other.edit(tentID,field,7)
                    try other.applyBlocks(plan:depot.json,programs:[:],draft:independent)
                    guard other.total == 2 else {throw Problem("El ejemplo retiró campos de otro origen")}
                }
                try s.apply()
                guard studio.total == 11,let draft = studio.extra.blocks,!draft.pending else { throw Problem("Aplicación incompleta") }
                let root = s.graph.roots[0]
                s.change(root,"OWNER","otro_mod")
                studio.undo()
                guard studio.extra.blocks == draft else { throw Problem("Deshacer dejó un borrador pendiente") }
                let url = out.appendingPathComponent(UUID().uuidString+".frostmod")
                _ = try studio.work.save(url,studio.engine,previous:nil)
                let (opened,_) = try ModWorkspace.open(url,studio.engine)
                guard opened.extras.blocks == draft,opened.project == studio.project,
                      try FBWorkspace.load(draft.workspace,catalog:s.catalog) == s.graph,
                      let data = try opened.cookFiles(studio.engine)["Mods/mi_mod/Gameplay/Gameplay.json"],
                      try studio.engine.load(data) == studio.project else { throw Problem("Relectura de mod incorrecta") }
                let zip = out.appendingPathComponent("Bloques-"+UUID().uuidString+".zip")
                print(try runCook(studio.engine.folder,opened.cookFiles(studio.engine),.zip,zip))
                try s.clear()
                guard studio.total == 0 else { throw Problem("No se retiraron los cambios") }
                try studio.edit(tentID,field,9)
                var rejected = false
                do { try studio.applyBlocks(plan:nil,programs:[:],draft:draft) }
                catch { rejected = error.localizedDescription.contains("El proyecto cambió") }
                guard rejected,studio.total == 1 else { throw Problem("Sobrescritura de proyecto modificado") }
                print("NATIVE_BLOCKS_OK · 11 cambios ·",url.lastPathComponent)
                exit(0)
            } catch { print(error); exit(1) }
        }
        DispatchQueue.main.async { step() }
        app.run()
    }
}
