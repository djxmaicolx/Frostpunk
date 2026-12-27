import AppKit

// Draw beyond the NSView bounds to catch overflow even when AppKit clips the window capture.
@MainActor enum ChecksCanvasClipping {
    private static let margin = 180

    private static func render(_ canvas:BlockCanvas) throws -> Data {
        let w = Int(ceil(canvas.bounds.width)), h = Int(ceil(canvas.bounds.height))
        let width = w+2*margin, height = h+2*margin, stride = width*4
        guard let image = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:width,pixelsHigh:height,
            bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,
            bytesPerRow:stride,bitsPerPixel:32), let pixels = image.bitmapData,
            let context = NSGraphicsContext(bitmapImageRep:image) else { throw Problem("Superficie de recorte") }
        memset(pixels,0,stride*height)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.cgContext.translateBy(x:CGFloat(margin),y:CGFloat(margin+h))
        context.cgContext.scaleBy(x:1,y:-1)
        canvas.draw(canvas.bounds)
        NSGraphicsContext.restoreGraphicsState()
        let empty = [UInt8](repeating:0,count:stride)
        var painted = false
        for y in 0..<height {
            let row = pixels.advanced(by:stride*y)
            let edge = (y < margin || y >= margin+h) ? stride : 4*margin
            guard memcmp(row,empty,edge)==0, memcmp(row.advanced(by:stride-edge),empty,edge)==0 else {
                throw Problem("Píxeles de los bloques fuera del lienzo en la fila " + String(y))
            }
            if memcmp(row,empty,stride) != 0 { painted = true }
        }
        guard painted else { throw Problem("Lienzo de prueba vacío.") }
        return Data(bytes:pixels,count:stride*height)
    }

    static func run(_ session:BlockSession) throws {
        guard let canvas=session.canvas,let window=canvas.window,canvas.clipsToBounds,
              session.graph.nodes.count==1 else { throw Problem("Lienzo no preparado para el recorte.") }
        func event(_ type:NSEvent.EventType,_ p:CGPoint) throws -> NSEvent {
            guard let e = NSEvent.mouseEvent(with:type,location:canvas.convert(p,to:nil),modifierFlags:[],
                timestamp:0,windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,
                pressure:1) else { throw Problem("Evento local de arrastre.") }
            return e
        }
        let doc = session.graph, draft = session.stored
        let box = canvas.bounds, middle = CGPoint(x:box.midX,y:box.midY)
        let before = try render(canvas)
        for delta in [CGPoint(x:0,y:-166),CGPoint(x:0,y:5000),CGPoint(x:-5000,y:-5000)] {
            canvas.scroll(by:delta,at:middle)
            guard try render(canvas) == before else { throw Problem("La rueda desplazó el inicio de un lienzo vacío.") }
        }
        for scale:CGFloat in [1,2.25] {
            session.zoom = scale
            let grab = CGPoint(x:285+52*scale,y:56*scale)
            let resting = try render(canvas)
            for outside in [CGPoint(x:grab.x,y:-85),CGPoint(x:grab.x,y:box.maxY+5),
                            CGPoint(x:box.maxX+3,y:100),CGPoint(x:120,y:80)] {
                canvas.mouseDown(with:try event(.leftMouseDown,grab))
                canvas.mouseDragged(with:try event(.leftMouseDragged,outside))
                guard try render(canvas) != resting else { throw Problem("No se inició el arrastre de prueba.") }
                canvas.mouseUp(with:try event(.leftMouseUp,outside))
                guard session.graph==doc,session.stored==draft,try render(canvas)==resting else {
                    throw Problem("Soltar fuera del lienzo modificó el proyecto.")
                }
            }
        }
        canvas.resetView()
        let fromPalette = CGPoint(x:65,y:57)
        let above = CGPoint(x:400,y:-100)
        canvas.mouseDown(with:try event(.leftMouseDown,fromPalette))
        canvas.mouseDragged(with:try event(.leftMouseDragged,above))
        _ = try render(canvas)
        canvas.mouseUp(with:try event(.leftMouseUp,above))
        guard session.graph==doc, session.stored==draft else { throw Problem("Se añadió una pieza fuera del lienzo.") }
        print("BLOCK_CLIP_OK · cuatro bordes, rueda, arrastre de paleta y programa, zoom 100 % y 225 %")
    }

    static func scrollStack(_ session:BlockSession) throws {
        guard let canvas=session.canvas else { throw Problem("Pila sin lienzo") }
        session.zoom=2
        let before=try render(canvas)
        canvas.scroll(by:CGPoint(x:-100,y:-166),at:CGPoint(x:canvas.bounds.midX,y:140))
        guard try render(canvas) != before else { throw Problem("No se pudo recorrer una pila larga.") }
        print("BLOCK_SCROLL_OK · pila parcialmente visible con zoom 200 %")
    }
}
