import AppKit
import SwiftUI

private let names = [
    "wood":"Madera", "steel":"Acero", "coal":"Carbón", "hours":"Horas", "raw_food":"Alimentos crudos",
    "steam_cores":"Núcleos", "food_rations":"Raciones", "Tent":"Carpa", "ResourceDepot":"Depósito",
    "recipe/Canteen_FoodRations_standard":"Cocina · raciones", "Sawmill":"Aserradero", "GatheringPost":"Puesto",
    "AirScrubber":"Filtro", "recipe/Augmentation_parts":"Prótesis"
]
private func displayName(_ key:String)->String { names[key] ?? key }
private let colors = ["Inicio":0xb56a14,"Construcción":0x346cc0,"Economía":0x087d71,
    "Eventos":0xb6476c,"Operadores":0x438132,"Control":0xb85d24,"Interfaz":0x7253b3,
    "Campaña":0x8a5836,"Mapa":0x186c96,"Acciones":0x975034,"Mi edificio":0x346cc0,"Historias":0x805190,
    "Investigaciones":0x246e65,"Leyes":0x924368,"Funciones":0xa14c98,"Variables":0x94630a]
private func tint(_ hex:Int)->NSColor {
    NSColor(srgbRed:CGFloat(hex>>16)/255,green:CGFloat((hex>>8)&255)/255,blue:CGFloat(hex&255)/255,alpha:1)
}
private let face = NSFont.systemFont(ofSize:12,weight:.semibold)
private func width(_ text:String)->CGFloat { ceil((text as NSString).size(withAttributes:[.font:face]).width) }
private func label(_ text:String,_ rect:CGRect,_ color:NSColor = .white,_ center:Bool = false) {
    let style = NSMutableParagraphStyle()
    style.alignment = center ? .center : .left
    style.lineBreakMode = .byTruncatingTail
    let frame = CGRect(x:rect.minX,y:rect.midY-7.5,width:rect.width,height:16)
    (text as NSString).draw(in:frame,withAttributes:[.font:face,.foregroundColor:color,.paragraphStyle:style])
}

private struct Part {
    var text:String
    var frame:CGRect
    var input:FBInput? = nil
}
private struct Piece {
    let node:FBNode
    var frame:CGRect
    var color:NSColor
    var parts = [Part]()
    var bottom:CGFloat? = nil

    func outline()->NSBezierPath {
        if node.isExpression {
            return NSBezierPath(roundedRect:frame,xRadius:15,yRadius:15)
        }
        let p = NSBezierPath()
        let x = frame.minX, y = frame.minY, right = frame.maxX, end = frame.maxY
        func line(_ a:CGFloat,_ b:CGFloat) { p.line(to:CGPoint(x:a,y:b)) }
        func corner(_ a:CGFloat,_ b:CGFloat,_ c:CGFloat,_ d:CGFloat) {
            let pt = CGPoint(x:a,y:b)
            p.curve(to:CGPoint(x:c,y:d),controlPoint1:pt,controlPoint2:pt)
        }
        p.move(to:CGPoint(x:x,y:y+6))
        if node.isHat {
            p.curve(to:CGPoint(x:x+78,y:y),controlPoint1:CGPoint(x:x+14,y:y-14),controlPoint2:CGPoint(x:x+60,y:y-14))
        } else {
            corner(x,y,x+6,y)
            line(x+15,y); line(x+20,y+5); line(x+34,y+5); line(x+39,y)
        }
        line(right-6,y);corner(right,y,right,y+6)
        line(right,end-6);corner(right,end,right-6,end)
        var base = end
        if let closing = bottom {
            line(x+57,end);line(x+52,end+5);line(x+38,end+5);line(x+33,end)
            line(x+23,end);corner(x+18,end,x+18,end+5)
            line(x+18,closing-20);corner(x+18,closing-15,x+23,closing-15)
            line(x+100,closing-15);corner(x+106,closing-15,x+106,closing-9)
            line(x+106,closing-6);corner(x+106,closing,x+100,closing)
            base = closing
        }
        if node.type != "ff_define" {
            line(x+39,base);line(x+34,base+5);line(x+20,base+5);line(x+15,base)
        }
        line(x+6,base);corner(x,base,x,base-6);p.close()
        return p
    }

    func draw(selected:Bool) {
        let path = outline()
        color.setFill();path.fill()
        (selected ? tint(0xffcc79) : NSColor.black.withAlphaComponent(0.36)).setStroke()
        path.lineWidth = selected ? 2 : 1
        path.stroke()
        for part in parts {
            guard let input = part.input else { label(part.text,part.frame);continue }
            let menu = ["Building","Resource","Choice"].contains(input.type)
            let radius:CGFloat = menu ? 5 : 11
            let pill = NSBezierPath(roundedRect:part.frame,xRadius:radius,yRadius:radius)
            (menu ? NSColor.black.withAlphaComponent(0.2) : tint(0xf4f6fa)).setFill()
            pill.fill()
            var rect = part.frame.insetBy(dx:6,dy:0)
            if menu {
                label("▾", CGRect(x:rect.maxX-9,y:rect.minY,width:10,height:rect.height))
                rect.size.width -= 11
            }
            label(part.text,rect,menu ? .white : tint(0x243849),true)
        }
    }
}

private struct Connection {
    var slot:FBSlot
    var area:CGRect
}

private struct BlockLayout {
    var pieces = [Piece]()
    var targets = [Connection]()
    let catalog:FBCatalog
    let graph:FBWorkspace
    let session:BlockSession

    // Traverse iteratively to keep long stacks and nested expressions off the call stack.
    mutating func header(_ node:FBNode,x:CGFloat,y:CGFloat,palette:Bool,inactive:Bool) {
        enum Work { case begin(FBNode), end(Int), word(String,Int), field(FBInput,Int) }
        var tasks:[Work] = [.begin(node)]
        var pen = x
        while let task = tasks.popLast() {
            switch task {
            case .begin(let n):
                let i = pieces.count
                let t = catalog.templates[n.type]
                let h:CGFloat = n.isExpression ? 30 : 42
                let frame = CGRect(x:pen,y:y+(42-h)/2,width:0,height:h)
                var color = tint(colors[t?.category ?? ""] ?? 0xa43f4b)
                if inactive || !n.enabled { color = color.blended(withFraction:0.6,of:tint(0x435462)) ?? color }
                pieces.append(Piece(node:n,frame:frame,color:color))
                pen += 11
                tasks.append(.end(i))
                let message = t.map{tr($0.messageEs)} ?? ("Recuperar " + String((n.fields["LABEL"] ?? n.type).prefix(42)))
                for word in message.split(separator:" ").reversed() {
                    if word.first == "%", let index = Int(word.dropFirst()), let t, index > 0, index <= t.inputs.count {
                        tasks.append(.field(t.inputs[index-1],i))
                    } else { tasks.append(.word(String(word),i)) }
                }
            case .word(let text,let i):
                let w = width(text)
                pieces[i].parts.append(Part(text:text,frame:CGRect(x:pen,y:y,width:w,height:42)))
                pen += w+4
            case .field(let input,let i):
                if input.type == "Statements" { continue }
                let n = pieces[i].node
                if let id = n.links[input.name],let nested = graph.nodes[id] {
                    tasks.append(.begin(nested))
                    continue
                }
                let raw = n.fields[input.name] ?? input.initial
                let menu = ["Building","Resource","Choice"].contains(input.type)
                let text = menu ? tr(session.label(n,input)) : raw
                let w = min(palette ? 103 : 148,max(34,width(String(text.prefix(80))) + (menu ? 27 : 17)))
                let rect = CGRect(x:pen,y:y+10,width:w,height:23)
                pieces[i].parts.append(Part(text:text,frame:rect,input:input))
                if input.type == "Number" && !palette {
                    targets.append(Connection(slot:FBSlot(parent:n.id,key:input.name),area:rect))
                }
                pen += w+5
            case .end(let i):
                pen += 6
                pieces[i].frame.size.width = pen - pieces[i].frame.minX
                pen += 4
            }
        }
    }

    mutating func stack(_ root:FBNode,ghost:Bool = false) {
        enum Step { case row(String,CGFloat), close(Int) }
        var tasks:[Step] = [.row(root.id,root.x)]
        var y = root.y
        func seam(_ parent:String,_ key:String,_ x:CGFloat,_ y:CGFloat)->Connection {
            Connection(slot:FBSlot(parent:parent,key:key),area:CGRect(x:x,y:y-3,width:99,height:6))
        }
        while let step = tasks.popLast() {
            switch step {
            case .row(let id,let x):
                guard let node = graph.nodes[id] else { continue }
                let i = pieces.count
                header(node,x:x,y:y,palette:false,inactive:!root.isHat && !ghost)
                y += 42
                if let next = node.links["NEXT"] { tasks.append(.row(next,x)) }
                if catalog.templates[node.type]?.inputs.contains(where:{$0.type=="Statements"}) == true {
                    targets.append(seam(id,"BODY",x+18,y))
                    tasks.append(.close(i))
                    if let first = node.links["BODY"] { tasks.append(.row(first,x+18)) }
                    else { y += 37 }
                } else if !node.isExpression {
                    targets.append(seam(id,"NEXT",x,y))
                }
            case .close(let i):
                y += 15
                pieces[i].bottom = y
                if pieces[i].node.type != "ff_define" {
                    targets.append(seam(pieces[i].node.id,"NEXT",pieces[i].frame.minX,y))
                }
            }
        }
    }
}

private struct PaletteItem {
    let piece:Piece
    let box:CGRect
}
private struct Pickup {
    var node:FBNode
    var new:Bool
    var offset:CGPoint
    var start:CGPoint
    var point:CGPoint
    var moving = false
    var snap:Connection?
}

final class BlockCanvas:NSView,NSTextFieldDelegate {
    private let session:BlockSession
    private var catalog:FBCatalog { session.catalog }
    private var graph:FBWorkspace { session.graph }
    private var zoom:CGFloat { session.zoom }
    private var origin = CGPoint.zero
    private var scroll:CGFloat = 0, paletteHeight:CGFloat = 0
    private let rail:CGFloat = 285
    private var workspace: CGRect {
        CGRect(x:rail,y:0,width:max(0,bounds.width-rail),height:bounds.height)
    }
    private var content = CGRect.null
    private var palette = [PaletteItem]()
    private var pieces = [Piece]()
    private var targets = [Connection]()
    private var pickup:Pickup?
    private var panning:CGPoint?
    private var editing:(String,String,NSTextField)?
    private var query = "", advanced = false
    private var revision = -1
    private var area:BlockArea?
    private var focus:String?
    private var chooser:NSPopover?
    override var isFlipped:Bool { true }
    override var acceptsFirstResponder:Bool { true }

    init(_ session:BlockSession) {
        self.session = session
        super.init(frame:.zero)
        // macOS 14 leaves NSView unclipped by default. Clip text fields added as subviews too.
        clipsToBounds = true
        setAccessibilityLabel("Lienzo de programación por bloques")
    }
    required init?(coder:NSCoder) { nil }

    func refresh() {
        if advanced != session.advanced || query != session.search || area != session.area || focus != session.focus {
            area = session.area
            focus = session.focus
            scroll = 0
            query = session.search
            advanced = session.advanced
        }
        if revision != session.revision {
            revision = session.revision
            var layout = BlockLayout(catalog:catalog,graph:graph,session:session)
            for root in graph.roots.compactMap({graph.nodes[$0]}) { layout.stack(root) }
            pieces = layout.pieces
            content = pieces.reduce(CGRect.null) { area,piece in
                var box = piece.frame
                if let bottom = piece.bottom { box.size.height = bottom - box.minY }
                return area.union(box)
            }
            targets = layout.targets
        }
        needsDisplay = true
    }

    func resetView() {
        origin = .zero
        session.zoom = 1
        needsDisplay = true
    }

    private func local(_ event:NSEvent)->CGPoint { convert(event.locationInWindow,from:nil) }
    private func world(_ pt:CGPoint)->CGPoint { CGPoint(x:(pt.x-rail-origin.x)/zoom,y:(pt.y-origin.y)/zoom) }
    private func screen(_ pt:CGPoint)->CGPoint { CGPoint(x:pt.x*zoom+rail+origin.x,y:pt.y*zoom+origin.y) }

    private func matches(_ node:FBNode)->Bool {
        let template = catalog.templates[node.type]
        let words = [template?.category ?? "",template.map{tr($0.messageEs)} ?? "",session.description(node),node.type] + node.fields.values.flatMap { [$0,displayName($0)] }
        return query.isEmpty || words.joined(separator:" ").localizedStandardContains(query)
    }

    func findNext() {
        let list = pieces.filter { matches($0.node) }
        guard !list.isEmpty else { return }
        let index = list.firstIndex(where: { $0.node.id == session.selected }) ?? -1
        let hit = list[(index+1)%list.count]
        session.selected = hit.node.id
        origin = CGPoint(x:28-hit.frame.minX*zoom, y:42-hit.frame.minY*zoom)
        needsDisplay = true
        window?.makeFirstResponder(self)
    }

    private func drawPalette() {
        tint(0x182732).setFill()
        let rect = CGRect(x:0,y:0,width:rail,height:bounds.height)
        rect.fill()
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect:rect).addClip()
        var y = 12-scroll
        palette.removeAll(keepingCapacity:true)
        var section = ""
        for t in session.paletteTemplates where advanced || session.area == .code || (t.tier=="basic" && t.verificationStatus != "experimental") {
            guard let node = session.paletteNode(t),matches(node) else { continue }
            if section != t.category {
                section = t.category
                label(tr(section).uppercased(),CGRect(x:15,y:y,width:rail-30,height:23),tint(0xa6c1d5))
                y += node.isHat ? 35 : 28
            }
            var layout = BlockLayout(catalog:catalog,graph:graph,session:session)
            layout.header(node,x:0,y:0,palette:true,inactive:false)
            guard let piece = layout.pieces.first else { continue }
            let scale = min(1,(rail-27)/piece.frame.width)
            let box = CGRect(x:13,y:y,width:piece.frame.width*scale,height:42*scale)
            palette.append(PaletteItem(piece:piece,box:box))
            NSGraphicsContext.saveGraphicsState()
            var tx = AffineTransform()
            tx.translate(x:box.minX,y:box.minY)
            tx.scale(scale)
            (tx as NSAffineTransform).concat()
            piece.draw(selected:false)
            NSGraphicsContext.restoreGraphicsState()
            y += box.height+13
        }
        if palette.isEmpty {
            let message = !query.isEmpty ? "Sin resultados en esta categoría" :
                area == .map ? "Esta escena no admite estos ajustes." : "Prueba con otro filtro o destino."
            label(tr(message),rect.insetBy(dx:15,dy:10),tint(0xa6c1d5))
        }
        paletteHeight = y+scroll
        if paletteHeight > bounds.height {
            let ratio = bounds.height/paletteHeight
            tint(0x577183).setFill()
            NSBezierPath(roundedRect:CGRect(x:rail-6,y:scroll*ratio,width:4,height:bounds.height*ratio),xRadius:2,yRadius:2).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    override func draw(_ dirtyRect:NSRect) {
        guard !bounds.isEmpty else { return }
        // Clip in local coordinates before panning or zooming so blocks stay inside the workspace.
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSBezierPath(rect:bounds).addClip()
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect:workspace).addClip()
        tint(0x0d1822).setFill()
        bounds.fill()
        let step = max(11,22*zoom)
        tint(0x2a4353).setFill()
        for x in stride(from:rail+origin.x.truncatingRemainder(dividingBy:step),to:bounds.width,by:step) {
            for y in stride(from:origin.y.truncatingRemainder(dividingBy:step),to:bounds.height,by:step) {
                CGRect(x:x,y:y,width:1.55,height:1.55).fill()
            }
        }
        var tx = AffineTransform()
        tx.translate(x:rail+origin.x,y:origin.y); tx.scale(zoom)
        (tx as NSAffineTransform).concat()
        let drag = pickup.flatMap { $0.moving ? $0 : nil }
        let moving = drag.map { graph.descendants($0.node.id) } ?? []
        for piece in pieces where !moving.contains(piece.node.id) {
            piece.draw(selected:piece.node.id == session.selected)
        }
        if let snap = drag?.snap {
            tint(0xffcb72).setFill()
            NSBezierPath(roundedRect:snap.area.insetBy(dx:-2,dy:-2),xRadius:4,yRadius:4).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        drawPalette()
        if let drag {
            // Palette drags can cross the gap. Keep program blocks out of the list.
            if !drag.new { NSBezierPath(rect:workspace).addClip() }
            var ghost = drag.node
            ghost.x = drag.point.x - drag.offset.x
            ghost.y = drag.point.y - drag.offset.y
            var copy = graph
            copy.nodes[ghost.id] = ghost
            var layout = BlockLayout(catalog:catalog,graph:copy,session:session)
            layout.stack(ghost,ghost:true)
            NSGraphicsContext.saveGraphicsState()
            var transform = AffineTransform()
            transform.scale(zoom)
            (transform as NSAffineTransform).concat()
            for piece in layout.pieces { piece.draw(selected:piece.node.id == ghost.id) }
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    private func pick(_ pt: CGPoint) -> Piece? {
        pieces.last { $0.frame.contains(pt) || $0.outline().contains(pt) }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let point = local(event), pt = world(point)
        guard bounds.contains(point) else { return }
        if point.x < rail {
            guard let item = palette.first(where: { $0.box.insetBy(dx:-1,dy:-4).contains(point) }) else { return }
            var node = item.piece.node
            if node.type == "ff_start" {
                let taken = Set(graph.nodes.values.compactMap { $0.fields["OWNER"] })
                var name = session.studio.active, i = 2
                while taken.contains(name) { name = "mod_\(i)"; i += 1 }
                node.fields["OWNER"] = name
            }
            pickup = Pickup(node:node,new:true,offset:CGPoint(x:24,y:19),start:point,point:point)
        } else if let piece = pick(pt) {
            session.selected = piece.node.id
            if let part = piece.parts.first(where: { $0.input != nil && $0.frame.contains(pt) }),
               let input = part.input {
                edit(piece.node, input:input, rect:part.frame)
                return
            }
            pickup = Pickup(node:piece.node,new:false,offset:CGPoint(x:pt.x-piece.frame.minX,y:pt.y-piece.frame.minY),start:point,point:point)
        } else {
            session.selected = nil
            panning = point
        }
        needsDisplay = true
    }

    private func nearest(_ drag: Pickup, _ point: CGPoint) -> Connection? {
        let moving = graph.descendants(drag.node.id)
        let pos = world(point)
        var nearest: Connection?, distance = CGFloat.infinity
        for target in targets where !moving.contains(target.slot.parent) && graph.accepts(drag.node,at:target.slot,catalog:catalog) {
            let rect = target.area
            let d: CGFloat
            if drag.node.isExpression {
                d = hypot(pos.x-rect.midX,pos.y-rect.midY)
                if !rect.insetBy(dx:-20,dy:-15).contains(pos) { continue }
            } else {
                let dx = pos.x-drag.offset.x-rect.minX, dy = pos.y-drag.offset.y-rect.midY
                if abs(dx)>100 || abs(dy)>28 { continue }
                d = hypot(dx*0.3,dy)
            }
            if d < distance { distance = d; nearest = target }
        }
        return nearest
    }

    override func mouseDragged(with event: NSEvent) {
        let point = local(event)
        if let prior = panning {
            origin.x += point.x-prior.x
            origin.y += point.y-prior.y
            constrainPan()
            panning = point
        } else if var drag = pickup {
            guard drag.moving || hypot(point.x-drag.start.x,point.y-drag.start.y)>3 else { return }
            drag.moving = true
            drag.point = CGPoint(x:point.x/zoom,y:point.y/zoom)
            drag.snap = workspace.contains(point) ? nearest(drag,point) : nil
            pickup = drag
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let point = local(event)
        defer { panning = nil; pickup = nil; needsDisplay = true }
        guard let drag = pickup else { return }
        if !drag.moving {
            if drag.new { add(drag.node) }
            return
        }
        guard workspace.contains(point) else { return }
        let pt = world(point), slot = nearest(drag,point)?.slot
        var node = drag.node
        node.x = pt.x-drag.offset.x
        node.y = pt.y-drag.offset.y
        session.edit { doc in
            if drag.new { try doc.insert(node,at:slot,catalog:catalog) }
            else {
                try doc.move(node.id,to:slot,catalog:catalog)
                doc.nodes[node.id]?.x = node.x
                doc.nodes[node.id]?.y = node.y
            }
        }
        select(node.id)
    }

    func add(_ node: FBNode) {
        var next = node
        let slot = suggested(for:node)
        if slot == nil {
            next.x = world(CGPoint(x:rail+30,y:0)).x
            let last: CGFloat = pieces.map { $0.bottom ?? $0.frame.maxY }.max() ?? -12
            next.y = Double(last + 50)
        }
        session.edit { try $0.insert(next,at:slot,catalog:catalog) }
        select(next.id, reveal:true)
    }

    private func suggested(for node: FBNode) -> FBSlot? {
        guard !node.isHat else { return nil }
        if node.isExpression {
            if let id = session.selected, let selected = graph.nodes[id],
               let field = catalog.templates[selected.type]?.inputs.first(where: { $0.type == "Number" && selected.links[$0.name] == nil }) {
                return FBSlot(parent:id,key:field.name)
            }
            return nil
        }
        if let id = session.selected, let selected = graph.nodes[id], !selected.isExpression {
            let action = catalog.templates[node.type]?.target == "BehaviorLab" && !node.isEvent
            if selected.type == "ff_define" ||
                (action && catalog.templates[selected.type]?.inputs.contains(where:{$0.type=="Statements"}) == true) {
                return FBSlot(parent:id,key:"BODY")
            }
            // Clicking another event must leave the previous event's nested slots and keep its stack connected.
            var parent = id
            if !action {
                var cursor = id
                while let slot = graph.parent(of:cursor) {
                    if slot.key == "BODY" && graph.nodes[slot.parent]?.type != "ff_define" { parent = slot.parent }
                    cursor = slot.parent
                }
            }
            return FBSlot(parent:parent,key:"NEXT")
        }
        guard var last = graph.roots.first(where:{graph.nodes[$0]?.type == "ff_start"}) else { return nil }
        while let child = graph.nodes[last]?.links["NEXT"] { last = child }
        return FBSlot(parent:last,key:"NEXT")
    }

    func select(_ id: String, reveal: Bool = false) {
        guard graph.nodes[id] != nil else { return }
        session.selected = id
        refresh()
        if reveal, let frame = pieces.first(where: { $0.node.id == id })?.frame {
            let start = screen(frame.origin)
            if start.x < rail || start.x > bounds.maxX-80 { origin.x = 28-frame.minX*zoom }
            if start.y < 0 || start.y > bounds.maxY-55 { origin.y = bounds.midY-frame.midY*zoom }
        }
    }

    // Scroll within the program bounds. Panning allows more freedom while keeping some content in reach.
    private func constrainPan() {
        guard !content.isNull, !workspace.isEmpty else { return }
        let x = min(68,workspace.width/2,content.width*zoom)
        let y = min(32,workspace.height/2,content.height*zoom)
        origin.x = max(x-content.maxX*zoom,min(origin.x,workspace.width-x-content.minX*zoom))
        origin.y = max(y-content.maxY*zoom,min(origin.y,workspace.height-y-content.minY*zoom))
    }

    override func scrollWheel(with event: NSEvent) {
        let amount: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 14
        scroll(by:CGPoint(x:event.scrollingDeltaX*amount,y:event.scrollingDeltaY*amount),at:local(event))
    }

    func scroll(by delta:CGPoint,at point:CGPoint) {
        guard bounds.contains(point) else { return }
        if point.x < rail {
            scroll = min(max(0,paletteHeight-bounds.height),max(0,scroll-delta.y))
        } else if !content.isNull && !workspace.isEmpty {
            func shifted(_ old:CGFloat,_ change:CGFloat,_ start:CGFloat,_ end:CGFloat,_ length:CGFloat) -> CGFloat {
                // Include the current position to prevent jumps after a search, pan or zoom.
                let lower = min(old,0,length-end*zoom-32)
                let upper = max(old,0,24-start*zoom)
                return min(upper,max(lower,old+change))
            }
            origin.x = shifted(origin.x,delta.x,content.minX,content.maxX,workspace.width)
            origin.y = shifted(origin.y,delta.y,content.minY,content.maxY,workspace.height)
            constrainPan()
        }
        needsDisplay = true
    }

    override func magnify(with event: NSEvent) {
        let point = local(event), pt = world(point)
        guard workspace.contains(point) else { return }
        session.zoom = max(0.35,min(3,zoom*(1+event.magnification)))
        origin = CGPoint(x:point.x-rail-pt.x*zoom,y:point.y-pt.y*zoom)
        constrainPan()
        needsDisplay = true
    }

    private func edit(_ node: FBNode, input: FBInput, rect: CGRect) {
        let anchor = screen(rect.origin)
        let field = input.name
        let value = node.fields[field] ?? ""
        if input.type == "Owner" && session.building != nil { return }
        if ["Building","Resource","Choice"].contains(input.type) {
            let options = session.options(node.type,field,fields:node.fields)
            guard !options.isEmpty else { session.failure(FBError("Faltan opciones en este proyecto.")); return }
            if options.count > 16 {
                let popover = NSPopover()
                popover.behavior = .transient
                let list = BlockChoiceList(choices:options,current:value) { [weak self,weak popover] key in
                    popover?.performClose(nil)
                    self?.session.change(node.id,field,key)
                }
                popover.contentViewController = NSHostingController(rootView:list)
                chooser = popover
                popover.show(relativeTo:CGRect(origin:anchor,size:CGSize(width:rect.width*zoom,height:rect.height*zoom)),of:self,preferredEdge:.maxY)
                return
            }
            let menu = NSMenu()
            for (key,title) in options {
                let item = menu.addItem(withTitle:title,action:#selector(choose(_:)),keyEquivalent:"")
                item.target = self
                item.representedObject = [node.id,field,key]
                item.state = key == value ? .on : .off
            }
            menu.popUp(positioning:nil,at:CGPoint(x:anchor.x,y:anchor.y+rect.height*zoom),in:self)
        } else {
            let inputBox = NSTextField(string:value)
            let w = min(320,max(input.type=="Number" ? 85 : 165,rect.width*zoom))
            inputBox.frame = CGRect(x:max(rail,min(bounds.maxX-w,anchor.x)),y:min(bounds.maxY-24,max(0,anchor.y)),width:w,height:25)
            inputBox.delegate = self
            inputBox.setAccessibilityLabel(field)
            inputBox.lineBreakMode = .byTruncatingTail
            inputBox.usesSingleLineMode = true
            editing = (node.id,field,inputBox)
            addSubview(inputBox)
            window?.makeFirstResponder(inputBox)
            inputBox.selectText(nil)
        }
    }

    @objc private func choose(_ item: NSMenuItem) {
        guard let args = item.representedObject as? [String] else { return }
        session.change(args[0],args[1],args[2])
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard let (id,field,box) = editing else { return }
        editing = nil
        box.removeFromSuperview()
        if obj.userInfo?["NSTextMovement"] as? Int == NSTextMovement.cancel.rawValue { return }
        var value = box.stringValue
        if let node = graph.nodes[id], catalog.templates[node.type]?.inputs.first(where:{$0.name == field})?.type == "Number" {
            value = value.trimmingCharacters(in:.whitespaces).replacingOccurrences(of:",",with:".")
        }
        session.change(id,field,value)
    }

    override func rightMouseDown(with event: NSEvent) {
        let p = local(event)
        guard workspace.contains(p) else { return }
        window?.makeFirstResponder(self)
        let menu = NSMenu()
        func action(_ text: String,_ selector: Selector) {
            menu.addItem(withTitle:text,action:selector,keyEquivalent:"").target = self
        }
        if let hit = pick(world(p)) {
            session.selected = hit.node.id
            action("Duplicar pila",#selector(duplicateSelection))
            action("Copiar pila",#selector(copy(_:)))
            action("Cortar pila",#selector(cut(_:)))
            action(hit.node.enabled ? "Desactivar bloque" : "Activar bloque",#selector(toggleBlock))
            action("Eliminar bloque",#selector(deleteSelection))
        }
        action("Pegar pila",#selector(paste(_:)))
        NSMenu.popUpContextMenu(menu,with:event,for:self)
    }

    @objc private func toggleBlock() {
        guard let id = session.selected else { return }
        session.edit { $0.nodes[id]?.enabled.toggle() }
    }

    @objc func deleteSelection() {
        guard let id = session.selected else { return }
        let parent = graph.parent(of:id)?.parent
        session.edit { try $0.remove(id) }
        session.selected = parent
    }
    @objc func duplicateSelection() {
        guard let id = session.selected else { return }
        insertFragment(graph.fragment(id))
    }

    private let pasteType = NSPasteboard.PasteboardType("local.frosteditor.block-stack")
    @objc func copy(_ sender: Any?) {
        guard let id = session.selected, let value = try? graph.fragment(id).serialized() else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value,forType:pasteType)
    }
    @objc func cut(_ sender: Any?) {
        guard let id = session.selected else { return }
        copy(sender)
        session.edit { doc in
            try doc.move(id,to:nil,catalog:catalog)
            for key in doc.descendants(id) { doc.nodes[key] = nil }
            doc.roots.removeAll { $0 == id }
        }
    }
    @objc func paste(_ sender: Any?) {
        guard let text = NSPasteboard.general.string(forType:pasteType) else { return }
        do { insertFragment(try FBWorkspace.load(text,catalog:catalog)) }
        catch { session.failure(error) }
    }
    private func insertFragment(_ fragment: FBWorkspace) {
        var id = ""
        let y = (pieces.map { $0.bottom ?? $0.frame.maxY }.max() ?? 0)+48
        session.edit { doc in
            id = try doc.paste(fragment,at:nil,catalog:catalog)
            doc.nodes[id]?.x = 30
            doc.nodes[id]?.y = y
        }
        select(id,reveal:true)
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 51,117: deleteSelection()
        case 53: pickup = nil; session.selected = nil; needsDisplay = true
        default: super.keyDown(with:event)
        }
    }
}
