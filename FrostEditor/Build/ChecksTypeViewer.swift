import SwiftUI
import SceneKit

// Recorrer la ficha real del proyecto de ChecksTypeMaterial en una ventana aislada.
@main @MainActor struct ChecksTypeViewer {
    static func main() throws {
        NSApplication.shared.appearance=NSAppearance(named:.darkAqua)
        let out=URL(fileURLWithPath:CommandLine.arguments[1])
        let s=Studio(try Engine(EditorRuntime.cache))
        try s.loadWorkspace(out.appendingPathComponent("cocinas_del_hielo.frostmod"))
        let type=s.extra.definitions[0]
        s.openType(type)
        let window=NSWindow(contentRect:NSRect(x:0,y:0,width:900,height:1050),styleMask:.borderless,backing:.buffered,defer:false)
        window.setFrameOrigin(NSPoint(x:-3000,y:-3000))
        window.isReleasedWhenClosed=false
        let host=NSHostingView(rootView:ScrollView {BuildingCard(s:s).padding(12)}
            .environment(\.gameArt,GameInterface(folder:s.engine.folder)).background(ink).preferredColorScheme(.dark))
        window.contentView=host
        window.orderBack(nil)
        func spin(_ t:Double=0.25) {RunLoop.main.run(until:Date().addingTimeInterval(t));host.layoutSubtreeIfNeeded()}
        func viewport(_ view:NSView)->ModelViewport? {
            if let v=view as? ModelViewport, !v.isHiddenOrHasHiddenAncestor && v.bounds.width>0 {return v}
            return view.subviews.compactMap{viewport($0)}.first
        }
        func capture(_ v:ModelViewport,_ name:String) throws {
            let image=v.snapshot()
            let data=NSBitmapImageRep(data:image.tiffRepresentation!)!.representation(using:.png,properties:[:])!
            try data.write(to:out.appendingPathComponent(name+".png"))
        }
        spin(0.8)
        guard let v=viewport(host),let eye=v.pointOfView,let lens=eye.camera,
              let mat=v.scene?.rootNode.childNodes.first?.geometry?.firstMaterial,
              mat.normal.contents is MTLTexture,mat.roughness.contents is MTLTexture,mat.metalness.contents is MTLTexture
        else {throw Problem("Falta la malla o uno de los canales de material.")}
        try capture(v,"Inicio")
        let position=eye.simdPosition,field=lens.fieldOfView
        let event=CGEvent(scrollWheelEvent2Source:nil,units:.line,wheelCount:1,wheel1:2,wheel2:0,wheel3:0)!
        v.scrollWheel(with:NSEvent(cgEvent:event)!)
        v.defaultCameraController.rotateBy(x:36,y:12)
        spin()
        guard lens.fieldOfView<field,simd_distance(eye.simdPosition,position)>0.01 else {throw Problem("Faltan zoom o rotación.")}
        try capture(v,"Giro")
        let box=v.convert(v.bounds,to:nil)
        for action in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
            let event=NSEvent.mouseEvent(with:action,location:NSPoint(x:box.maxX-45,y:box.minY-23),
                modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,
                context:nil,eventNumber:1,clickCount:1,pressure:1)!
            window.sendEvent(event);spin(0.1)
        }
        spin()
        guard let again=viewport(host),again !== v,let camera=again.pointOfView,
              camera.camera?.fieldOfView==field,simd_distance(camera.simdPosition,position)<0.001
        else {throw Problem("Reencuadrar no recuperó la cámara original.")}
        try capture(again,"Reencuadre")
        let start=try Data(contentsOf:out.appendingPathComponent("Inicio.png"))
        let moved=try Data(contentsOf:out.appendingPathComponent("Giro.png"))
        let returned=try Data(contentsOf:out.appendingPathComponent("Reencuadre.png"))
        guard start != moved && start==returned else {throw Problem("Las vistas del modelo no corresponden al cambio de cámara.")}
        print("OK · material PBR, zoom de rueda, rotación y pulsación Reencuadrar",field,lens.fieldOfView)
    }
}
