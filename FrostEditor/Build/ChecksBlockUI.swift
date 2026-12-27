import SwiftUI

@MainActor enum ChecksBlockUI {
    static func run(_ source:Studio,_ out:URL) throws {
        NSApplication.shared.appearance = NSAppearance(named:.darkAqua)
        let studio = Studio(source.engine)
        let art = GameInterface(folder:EditorRuntime.cache)
        let window = NSWindow(contentRect:NSRect(x:-3500,y:-2500,width:1160,height:755),styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView:Workspace(s:studio,art:art))
        window.contentView = host
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        func snapshot(_ name:String,_ width:Int = 1160,_ height:Int = 755) throws {
            window.setContentSize(NSSize(width:width,height:height))
            RunLoop.main.run(until:Date().addingTimeInterval(0.38))
            host.layoutSubtreeIfNeeded()
            guard Int(host.bounds.width)==width,Int(host.bounds.height)==height,
                  let bitmap=host.bitmapImageRepForCachingDisplay(in:host.bounds) else {
                throw Problem("Tamaño inesperado en \(name) · \(host.bounds)")
            }
            host.cacheDisplay(in:host.bounds,to:bitmap)
            guard let png=bitmap.representation(using:.png,properties:[:]) else { throw Problem("Captura") }
            try png.write(to:out.appendingPathComponent(name+".png"))
        }
        try snapshot("Proyecto",1030,625)
        studio.openProjectBlocks()
        try snapshot("Vacio")
        guard let session = studio.blockView else { throw Problem("No se abrió el lienzo.") }
        try ChecksCanvasClipping.run(session)
        session.start(.winter)
        guard let research = session.graph.nodes.values.first(where: { $0.type == "ff_tree_hours" }),
              session.description(research).contains("Baliza"),
              let story = ProjectTreeBlocks.shared.names["event"]?["69fe018ddb532f8438441a5205c52106"],
              story.contains("Supervivientes"),story.contains("Survivors") else {
            throw Problem("Falta el nombre local en Investigaciones o Historias.")
        }
        session.inspector = 1
        try snapshot("PrimerInvierno")
        try ChecksCanvasClipping.scrollStack(session)
        try snapshot("Recorte",1512,818)
        session.canvas?.resetView()
        session.inspector = 0
        session.undo(false)
        session.start(.colony)
        session.area = .events
        session.start(.low)
        try snapshot("Ciudad")
        guard session.ready, session.graph.nodes.count == 8 else { throw Problem("Ejemplos · "+session.message) }
        try session.apply()
        session.area = .map
        try snapshot("Mapa",1030,625)
        studio.selectItem("238787e45f7b239f3c406cebb73f45b4")
        try snapshot("Sopa")
        studio.programSelection()
        try snapshot("Receta",1030,625)
        guard let focused = studio.blockView, focused !== session,
              let node = focused.paletteNode(focused.catalog.templates["ff_production"]!),
              let target = node.fields["BUILDING"],let resource = node.fields["RESOURCE"],
              focused.catalog.groups["production"]?[target]?[resource]?.key.hasPrefix("238787e45f7b239f3c406cebb73f45b4.") == true,
              focused.paletteNode(focused.catalog.templates["ff_construction"]!) == nil else { throw Problem("Se perdió la selección de Sopa.") }
        studio.selectItem(ObjectRole.house)
        studio.createType()
        try snapshot("Ficha",1030,625)
        studio.programSelection()
        try snapshot("Tipo")
        guard let type = studio.blockView, type !== focused, type.building == studio.currentType?.id,
              let canvas = type.canvas else { throw Problem("No se abrió el lienzo de Casa.") }
        canvas.add(try type.catalog.make("ff_on_button"))
        canvas.add(try type.catalog.make("ff_count"))
        canvas.add(try type.catalog.make("ff_on_tick"))
        canvas.add(try type.catalog.make("ff_change"))
        try snapshot("Contador")
        guard type.ready, type.orphanCount == 0, studio.extra.pendingBlocks == 1 else { throw Problem("Encaje de eventos · " + type.message) }
        type.inspector = 1
        try snapshot("Simular",1030,625)
        studio.openProjectBlocks(.stories)
        try snapshot("Historias",1030,625)
        guard let restored = studio.blockView,restored.graph == session.graph,restored.stored?.pending == false,
              studio.extra.pendingBlocks == 1 else { throw Problem("Se perdió el programa al cambiar de destino.") }
        studio.openTypeBlocks(studio.currentType!)
        try snapshot("Regreso")
        guard let back = studio.blockView,back.graph == type.graph, back.stored?.pending == true else { throw Problem("Borrador de tipo perdido.") }
        try back.apply()
        let applied = back.graph
        back.start(.building)
        guard back.stored?.pending == true else { throw Problem("Falta el borrador de edición.") }
        let reloaded = BlockSession(studio)
        try reloaded.revertDraft()
        guard reloaded.graph == applied, studio.extra.pendingBlocks == 0 else { throw Problem("Recuperar dibujo anterior") }
        let other = studio.items[tentID]!.fields.first { $0.resource == "wood" }!
        try studio.edit(tentID,other,7)
        studio.openProjectBlocks()
        let updated = BlockSession(studio)
        guard !updated.stale,updated.graph == session.graph else { throw Problem("Un cambio ajeno desconectó el mod.") }
        print("BLOCK_UI_OK · navegación, filtrado por receta, encaje de eventos, borradores y dos tamaños")
    }
}
