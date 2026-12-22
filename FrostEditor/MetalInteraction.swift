import SwiftUI

struct MetalFrame {
  let image: CGImage
  var camera: MetalProjection { selection.camera }
  let ground: MetalGround
  let selection: MetalSelection
  let view: TerrainViewpoint
  let layers: [String: BuildersLayer]
  let variants: [String], active: String, inactive: Set<String>
  func screen(_ p: [Double], _ size: CGSize, _ height: Float = 0) -> CGPoint? {
    camera.screen(p, height: ground.height(p) + height, size: size)
  }
  func construction(_ p: CGPoint, _ size: CGSize) -> [Double]? {
    guard CGRect(origin: .zero, size: size).contains(p) else { return nil }
    // La calle circular está en la boca de la excavación. Evitar el salto al fondo.
    if ground.profile.id == "0d8ed6c5", let flat = camera.plane(p, height: 0, size: size),
      hypot(flat[0], flat[1]) < 26
    {
      return flat
    }
    return world(p, size)
  }
  func world(_ p: CGPoint, _ size: CGSize) -> [Double]? {
    guard CGRect(origin: .zero, size: size).contains(p) else { return nil }
    return ground.intersection(camera, p, size: size)
  }
}

struct MetalMarker {
  let id, name: String, pos: [Double], point: CGPoint
  let color: Color, symbol: Bool
  enum Handle: String, CaseIterable {
    case rotate = "↻"
    case scale = "↔"
    case rise = "↑"
    var offset: CGPoint {
      switch self {
      case .rotate: return CGPoint(x: 41, y: 0)
      case .scale: return CGPoint(x: 0, y: 41)
      case .rise: return CGPoint(x: 0, y: -41)
      }
    }
    var color: Color { self == .rotate ? amber : self == .scale ? ice : .mint }
    func center(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x + offset.x, y: p.y + offset.y) }
  }
}

// Las coordenadas de las barras y su zona pulsable pertenecen al mismo fotograma.
struct TrialIndicator {
  let id:String
  let anchor:CGPoint
  let bar:CGRect?
  let label:CGRect?
  let text:String
  var bounds:CGRect { (bar ?? .null).union(label ?? .null) }
}
struct TrialParcelPin {
  let slot:TrialArea
  let point:CGPoint
}

@MainActor final class MetalInteraction: ObservableObject {
  enum Action {
    case pan, look, street, brush
    case trial(TrialMapTap)
    case parcel(TrialArea, String)
    case anchor(String)
    case vertex(Int)
    case edge(Int)
    case zone
    case marker(Marker)
    case object(Placed, MetalMarker.Handle?)
  }
  struct Drag {
    let action: Action, start: CGPoint, view: TerrainViewpoint, size: CGSize
    var from: [Double]?, target: [Double]?, draft: Placed?, trail = [[Double]]()
    var invalid = false
    var panned = false
    var trial = false
  }
  struct Inspection: Identifiable {
    let id: String, title: String, detail: String, point: CGPoint
  }
  @Published var drag: Drag?
  @Published var inspection: Inspection?
  @Published var pins = false
  func cancel() {
    drag = nil
    inspection = nil
  }
  var draft: Placed? { drag?.draft }
  var markerMove: (String, [Double])? {
    if let d = drag, case .marker(let p) = d.action, let to = d.target { return (p.id, to) }
    return nil
  }
  func accepts(_ s: Studio, _ id: String, _ kind: String) -> Bool {
    !s.extra.hidden.contains(id)
      && (s.trial.active || s.filter == "Todos" || s.filter == kind
        || (s.filter == "Cambios" && s.maps.now.moves[id] != nil) || s.selected == id)
  }
  func markers(_ s: Studio, _ frame: MetalFrame, _ size: CGSize) -> [MetalMarker] {
    var result = [MetalMarker]()
    for p in s.activePoints
    where (pins || s.filter != "Todos" || s.selected == p.id || s.trial.heaps[p.id]?.source == "pile") && accepts(s, p.id, p.kind) {
      guard !frame.inactive.contains(p.id), frame.view.layers.contains(frame.layers[p.id] ?? .site)
      else { continue }
      let pos = markerMove?.0 == p.id ? markerMove!.1 : s.maps.now.moves[p.id]?.after ?? p.pos
      if let q = frame.selection.anchor(p.id, size: size) ?? frame.screen(pos, size, 1) {
        result.append(
          .init(
            id: p.id, name: p.kind, pos: pos, point: q, color: palette[p.kind] ?? .white,
            symbol: (!s.trial.active || s.selected == p.id) && (frame.layers[p.id] == nil || (s.filter == p.kind && p.kind != "Árboles"))))
      }
    }
    for original in s.allObjects where original.enabled && !s.extra.hidden.contains(original.id) {
      let o = draft?.id == original.id ? draft! : original
      let asset = s.engine.assets[o.asset]
      let symbol = asset?.parts.isEmpty == true
      guard symbol || frame.view.layers.contains(asset?.kind == "forest" ? .forest : .site),
        symbol || s.selected == o.id || s.trial.units[o.id] != nil || s.trial.heaps[o.id] != nil || (pins && s.filter == "Todos")
      else { continue }
      let q:CGPoint
      if s.trial.active && !symbol && s.trial.units[o.id] != nil {
        // El pivote puede estar tras otro edificio, bajo una ladera o aún fuera del fotograma.
        guard let visible=frame.selection.anchor(o.id,size:size) else { continue }
        q=visible
      } else {
        guard let projected=frame.screen(o.pos,size,Float(o.elevation)+1) else { continue }
        q=projected
      }
      result.append(
        .init(id: o.id, name: o.name, pos: o.pos, point: q, color: .mint, symbol: symbol))
    }
    return result
  }
  func parcels(_ s:Studio,_ frame:MetalFrame,_ size:CGSize) -> [TrialParcelPin] {
    guard s.trial.active,s.tool != .streets,let slots=s.choiceAreas else {return []}
    let panel=CGRect(origin:.zero,size:size).insetBy(dx:10,dy:10)
    return slots.sorted{$0.id<$1.id}.compactMap { slot in
      // En muelles y en el pozo la referencia de la pieza está por encima del fondo.
      let y=slot.height.map(Float.init) ?? (frame.ground.height(slot.pos)+1)
      guard let q=frame.camera.screen(slot.pos,height:y,size:size),panel.contains(q) else {return nil}
      return TrialParcelPin(slot:slot,point:q)
    }
  }
  func indicators(_ s:Studio,_ markers:[MetalMarker],_ size:CGSize) -> [TrialIndicator] {
    guard s.trial.active,size.width>100,size.height>45 else {return []}
    let panel=CGRect(origin:.zero,size:size).insetBy(dx:4,dy:4)
    let visible=markers.filter{panel.contains($0.point)}
    var occupied=visible.map{CGRect(x:$0.point.x-7,y:$0.point.y-7,width:14,height:14)}
    var result=[TrialIndicator]()
    for m in visible.sorted(by:{ ($0.id != s.selected ? 1:0,$0.id) < ($1.id != s.selected ? 1:0,$1.id) }) {
      let active=m.id==s.selected
      let unit=s.trial.units[m.id]
      let works=unit?.building==true || unit?.dismantling==true
      guard works || active else {continue}
      var text=""
      if let u=unit,active {
        let status=s.trial.status(m.id)
        text=works && !status.contains("%") ? status+" · "+String(Int(u.progress*100))+" %":status
      } else if let h=s.trial.heaps[m.id],active {
        let left=h.source=="pile" && h.remaining==0 ? "Agotada":String(h.remaining)
        text=(resources[h.key] ?? h.key)+" · "+left+" · "+String(h.workers)+" obr."
      }
      guard works || !text.isEmpty else {continue}
      let font=NSFont.systemFont(ofSize:11,weight:.semibold)
      let labelWidth=text.isEmpty ? 0:min(panel.width,ceil((text as NSString).size(withAttributes:[.font:font]).width)+18)
      let barWidth:CGFloat=works ? (active ? 88:44):0
      let width=max(labelWidth,barWidth)
      let height:CGFloat=text.isEmpty ? 6:(works ? 32:22)
      let x=min(panel.maxX-width/2,max(panel.minX+width/2,m.point.x))
      var box:CGRect?
      for shift:CGFloat in [0,12,24,36,48] {
        for top in [m.point.y+13+shift,m.point.y-13-shift-height] {
          let candidate=CGRect(x:x-width/2,y:top,width:width,height:height)
          if panel.contains(candidate) && !occupied.contains(where:{$0.intersects(candidate)}) {
            box=candidate
            break
          }
        }
        if box != nil {break}
      }
      // Priorizar la ficha activa. Ante saturación conservar el punto de las demás obras.
      if box==nil && active {
        let y=m.point.y<panel.midY ? m.point.y+13:m.point.y-13-height
        box=CGRect(x:x-width/2,y:min(panel.maxY-height,max(panel.minY,y)),width:width,height:height)
      }
      guard let box else {continue}
      occupied.append(box.insetBy(dx:-3,dy:-3))
      let bar=works ? CGRect(x:x-barWidth/2,y:box.minY,width:barWidth,height:6):nil
      let label=text.isEmpty ? nil:CGRect(x:x-labelWidth/2,y:box.maxY-22,width:labelWidth,height:22)
      result.append(.init(id:m.id,anchor:m.point,bar:bar,label:label,text:text))
    }
    return result
  }
  private func trialTarget(_ s:Studio,_ id:String)->Bool {
    !s.extra.hidden.contains(id) && (s.trialSites[id] != nil || s.trial.heaps[id] != nil ||
      s.trialObjects.contains(where:{$0.id==id}) || s.activePoints.contains(where:{$0.id==id}))
  }
  func handles(_ s: Studio, _ markers: [MetalMarker]) -> [(MetalMarker.Handle, CGPoint)] {
    guard !s.trial.active, let o = s.allObjects.first(where: { $0.id == s.selected }), o.polar == nil,
      !s.extra.locked.contains(o.id), let p = markers.first(where: { $0.id == o.id })?.point
    else { return [] }
    return MetalMarker.Handle.allCases.map { ($0, $0.center(p)) }
  }
  func begin(
    _ s: Studio, _ f: MetalFrame, _ size: CGSize, _ p: CGPoint, _ flags: NSEvent.ModifierFlags,
    right: Bool
  ) {
    cancel()
    func distance(_ q: CGPoint) -> CGFloat { hypot(q.x - p.x, q.y - p.y) }
    func start(_ action: Action, _ from: [Double]? = nil) {
      drag = Drag(action: action, start: p, view: f.view, size: size, from: from, trial: s.trial.active)
    }
    if !right && flags.contains(.option) {
      start(.look)
      return
    }
    if !right && flags.contains(.shift) {
      start(.pan)
      return
    }
    if s.trial.active {
      if !right && s.tool == .streets {
        if let road = f.construction(p, size) { start(.street, road) }
        return
      }
      if let pin=parcels(s,f,size).min(by:{distance($0.point)<distance($1.point)}),
        distance(pin.point)<=11 {
        if !right {start(.parcel(pin.slot,s.trialChoice))}
        return
      }
      let list=markers(s,f,size)
      let indicator=indicators(s,list,size).first{$0.bar?.contains(p)==true || $0.label?.contains(p)==true}
      let hit = f.selection.hit(p, size: size).flatMap { id -> String? in
        !f.inactive.contains(id) && trialTarget(s,id) ? id:nil
      }
      let nearest=list.filter { distance($0.point)<10 && trialTarget(s,$0.id) }
        .min { distance($0.point)<distance($1.point) }
      let tap=TrialMapTap(hit:indicator?.id ?? hit ?? nearest?.id,choice:s.trialChoice)
      if right {
        if tap.hit != nil { tap.perform(s, at: nil) }
      } else {
        start(.trial(tap), f.construction(p, size))
      }
      return
    }
    let world = f.world(p, size)
    if !right {
      if s.painting {
        if let world {
          start(.brush, world)
          drag?.trail = [world]
        }
        return
      }
      switch s.tool {
      case .streets:
        if let road = f.construction(p, size) { start(.street, road) }
        return
      case .start:
        if let id = s.anchor
          ?? s.landmarks.first(where: { f.screen($0.pos, size).map(distance) ?? 100 < 15 })?.id
        {
          s.anchor = id
          start(.anchor(id), world)
        } else {
          start(.pan)
        }
        return
      case .zones:
        guard s.zones.indices.contains(s.zone) else { return }
        let ring = s.zones[s.zone]
        let points = ring.map { f.screen($0, size) }
        for i in ring.indices {
          if let q = points[i], distance(q) < 8 {
            s.vertex = i
            start(.vertex(i), world)
            return
          }
        }
        for i in ring.indices {
          guard let a = points[i], let b = points[(i + 1) % ring.count] else { continue }
          let x = b.x - a.x
          let y = b.y - a.y
          let t = min(1, max(0, ((p.x - a.x) * x + (p.y - a.y) * y) / max(0.001, x * x + y * y)))
          if distance(CGPoint(x: a.x + t * x, y: a.y + t * y)) < 6 {
            start(.edge(i), world)
            return
          }
        }
        if s.zone > 0, let world, Placement.inside(world, ring) {
          start(.zone, world)
        } else {
          start(.pan)
        }
        return
      default: break
      }
    }
    let list = markers(s, f, size)
    let handle = handles(s, list).first { distance($0.1) < 12 }?.0
    let nearest = list.filter { distance($0.point) < 10 }.min {
      distance($0.point) < distance($1.point)
    }
    let id = handle != nil ? s.selected : nearest?.id ?? f.selection.hit(p, size: size)
    guard let id, !s.extra.hidden.contains(id) else {
      if !right {
        s.selected = nil
        start(.pan)
      }
      return
    }
    let locked = s.extra.locked.contains(id)
    var title = ""
    var detail = ""
    if let o = s.allObjects.first(where: { $0.id == id && $0.enabled }),
      s.filter == "Todos" || id == s.selected || nearest?.symbol == true
    {
      s.selected = id
      title = o.name
      detail = o.roleTitle(s.engine)
      if !locked && !right { start(.object(o, handle), o.pos) }
    } else if let m = s.city.points.first(where: { $0.id == id }), accepts(s, id, m.kind) {
      s.selected = id
      title = m.kind
      detail = m.local == true ? "Traslado local · Sin soporte en 0.5" : m.kind == "Decoración" ? "Malla decorativa" : "Recurso original"
      if !locked && !right { start(.marker(m), s.maps.now.moves[id]?.after ?? m.pos) }
    } else if let a = s.landmarks.first(where: { $0.id == id }) {
      title = a.name
      detail = "Posición de inicio"
      if !right {
        s.selected = id
        start(.pan)
      }
    } else {
      if !right {
        s.selected = nil
        start(.pan)
        return
      }
      title = f.layers[id]?.title ?? "Escena original"
      detail = "Geometría de referencia · Solo lectura"
    }
    if right {
      inspection = Inspection(
        id: id, title: title, detail: detail + (locked ? " · Bloqueado" : ""), point: p)
    }
  }

  func change(
    _ s: Studio, _ frame: MetalFrame, _ point: CGPoint, _ size: CGSize,
    _ view: inout TerrainViewpoint
  ) {
    guard var d = drag, d.size == size, d.trial == s.trial.active else {
      drag = nil
      return
    }
    let dx = point.x - d.start.x
    let dy = point.y - d.start.y
    let inside = CGRect(origin: .zero, size: size).contains(point)
    let moved = hypot(dx, dy) > 3
    var next = d.view
    switch d.action {
    case .pan, .trial, .parcel:
      if moved || d.panned {
        if !d.panned { d.panned = true; drag = d }
        next.pan(dx, dy)
        view = next
      }
      return
    case .look:
      if moved {
        next.look(dx, dy)
        view = next
      }
      return
    case .brush:
      if let p = frame.world(point, size), let last = d.trail.last,
        hypot(p[0] - last[0], p[1] - last[1]) >= max(0.1, s.brush.radius / 5)
      {
        d.trail.append(p)
      }
    case .marker, .object:
      d.target = nil
      d.draft = nil
      d.invalid = false
      guard inside, moved, let origin = d.from else {
        drag = d
        return
      }
      let ratio = 1 / MetalViewport.scale(in: size)
      if case .object(var o, let handle?) = d.action {
        switch handle {
        case .rotate:
          o.rotation = (o.rotation + dx * ratio * 0.5).truncatingRemainder(dividingBy: 360)
        case .scale: o.scale = min(20, max(0.05, o.scale * exp(dx * ratio * 0.008)))
        case .rise:
          o.elevation = min(
            1000, max(-1000, o.elevation - dy * ratio / (Double(d.view.baseScale * d.view.zoom))))
        }
        d.draft = o
      } else {
        var height = frame.ground.height(origin)
        if case .object(let o, _) = d.action { height += Float(o.elevation) }
        guard let a = frame.camera.plane(d.start, height: height, size: size),
          let b = frame.camera.plane(point, height: height, size: size)
        else {
          drag = d
          return
        }
        let pos = [origin[0] + b[0] - a[0], origin[1] + b[1] - a[1]]
        guard validPosition(pos) else {
          drag = d
          return
        }
        d.target = pos
        if case .object(var o, _) = d.action {
          o.pos = pos
          if o.lot(s.engine.construction.lots) != nil {
            if let fitted = try? s.grid.snap(o, turn: o.polar?.turn ?? 0) {
              o = fitted
            } else {
              o.polar = nil
              d.invalid = true
            }
          }
          if s.extra.mask(at: o.pos) == false { d.invalid = true }
          d.draft = o
        }
      }
    case .street: d.target = frame.construction(point, size)
    default: d.target = frame.world(point, size)
    }
    drag = d
  }

  func finish(
    _ s: Studio, _ frame: MetalFrame, _ p: CGPoint, _ size: CGSize, _ view: inout TerrainViewpoint
  ) {
    change(s, frame, p, size, &view)
    guard let d = drag else { return }
    drag = nil
    let moved = hypot(p.x - d.start.x, p.y - d.start.y) > 3
    if s.trial.active {
      switch d.action {
      case .parcel(let initial,let choice):
        guard !moved,!d.panned,choice==s.trialChoice,
          let pin=parcels(s,frame,size).first(where:{$0.slot.id==initial.id && $0.slot.pos==initial.pos}),
          hypot(pin.point.x-p.x,pin.point.y-p.y)<=11 else {return}
        s.buildChoice(pin.slot.pos)
      case .trial(let tap):
        if let id=tap.hit,!trialTarget(s,id) {return}
        if !moved && !d.panned { tap.perform(s, at: d.from) }
      case .street:
        if let a = d.from, let b = d.target { s.drawStreet(a, b) }
      default: break
      }
      return
    }
    if case .brush = d.action {
      s.commitStroke(d.trail)
      return
    }
    if case .object(let original, _) = d.action {
      if let o = d.draft, !d.invalid, s.allObjects.contains(original),
        !s.extra.hidden.contains(o.id)
      {
        s.replaceObject(o)
      }
      if !moved && !s.outliner { s.tool = .assets }
      return
    }
    guard let target = d.target else { return }
    switch d.action {
    case .marker(let m):
      if d.from == (s.maps.now.moves[m.id]?.after ?? m.pos), !s.extra.hidden.contains(m.id) {
        s.move(m, to: target)
      }
    case .street: if let a = d.from { s.drawStreet(a, target) }
    case .anchor(let id):
      if moved || s.tool == .start { s.updateDesign { $0.anchors[id] = target } }
    case .vertex(let i):
      if moved {
        s.vertex = i
        s.moveVertex(target)
      }
    case .edge(let i):
      var r = s.zones[s.zone]
      r.insert(target, at: i + 1)
      s.setZone(r, at: s.zone)
      s.vertex = i + 1
    case .zone:
      if moved, let a = d.from {
        s.setZone(
          s.zones[s.zone].map { [$0[0] + target[0] - a[0], $0[1] + target[1] - a[1]] }, at: s.zone)
      }
    default: break
    }
  }
}

final class MetalInputView: NSView {
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  var begin: ((CGPoint, NSEvent.ModifierFlags, Bool) -> Void)?
  var change: ((CGPoint) -> Void)?
  var finish: ((CGPoint) -> Void)?
  var cancel: (() -> Void)?
  var zoom: ((Float) -> Void)?
  var drop: ((String, CGPoint) -> Bool)?
  var frameData: MetalFrame?
  weak var interaction: MetalInteraction?
  weak var keyboard: MapKeyboard?
  override func mouseDown(with event: NSEvent) {
    window?.makeFirstResponder(self)
    begin?(
      convert(event.locationInWindow, from: nil), event.modifierFlags,
      event.modifierFlags.contains(.control))
  }
  private var rightOrigin: CGPoint?
  private var looking = false
  override func rightMouseDown(with event: NSEvent) {
    window?.makeFirstResponder(self)
    rightOrigin = convert(event.locationInWindow, from: nil)
    looking = false
  }
  override func rightMouseDragged(with event: NSEvent) {
    guard let start = rightOrigin else { return }
    let p = convert(event.locationInWindow, from: nil)
    if !looking {
      guard hypot(p.x-start.x, p.y-start.y) > 3 else { return }
      looking = true
      begin?(start, .option, false)
    }
    change?(p)
  }
  override func rightMouseUp(with event: NSEvent) {
    guard let start = rightOrigin else { return }
    rightOrigin = nil
    if looking { finish?(convert(event.locationInWindow, from: nil)) }
    else { begin?(start, event.modifierFlags, true) }
    looking = false
  }
  override func mouseDragged(with event: NSEvent) {
    change?(convert(event.locationInWindow, from: nil))
  }
  override func mouseUp(with event: NSEvent) { finish?(convert(event.locationInWindow, from: nil)) }
  override func magnify(with event: NSEvent) { zoom?(Float(1 + event.magnification)) }
  func resetGesture() {
    rightOrigin = nil
    looking = false
    cancel?()
  }
  override func cancelOperation(_ sender: Any?) { resetGesture() }
  override func resignFirstResponder() -> Bool {
    resetGesture()
    return true
  }
  @objc func windowLostFocus() { resetGesture() }
  override func viewDidMoveToWindow() {
    NotificationCenter.default.removeObserver(
      self, name: NSWindow.didResignKeyNotification, object: nil)
    if let window {
      NotificationCenter.default.addObserver(
        self, selector: #selector(windowLostFocus), name: NSWindow.didResignKeyNotification,
        object: window)
    }
  }
  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    sender.draggingPasteboard.string(forType: .string)?.hasPrefix("frostasset:") == true
      ? .copy : []
  }
  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    guard let token = sender.draggingPasteboard.string(forType: .string),
      token.hasPrefix("frostasset:")
    else { return false }
    return drop?(String(token.dropFirst(11)), convert(sender.draggingLocation, from: nil)) ?? false
  }
}

struct MetalInput: NSViewRepresentable {
  @ObservedObject var s: Studio
  let frame: MetalFrame
  let edit: MetalInteraction
  let speed: Double
  @Binding var view: TerrainViewpoint
  func makeCoordinator() -> MapKeyboard { MapKeyboard() }
  func makeNSView(context: Context) -> MetalInputView {
    let v = MetalInputView()
    v.registerForDraggedTypes([.string])
    context.coordinator.attach(v)
    return v
  }
  func updateNSView(_ v: MetalInputView, context: Context) {
    let keys = context.coordinator
    keys.speed = speed / 3
    keys.fly = { x, y, z in if edit.drag == nil { view.pan(x, y, z) } }
    keys.orbit = { angle in if edit.drag == nil { view.turn += Float(angle) } }
    keys.look = { x, y in if edit.drag == nil { view.look(x, y) } }
    keys.wheel = { scale in if edit.drag == nil { view.magnify(scale) } }
    v.zoom = keys.wheel
    v.frameData = frame
    v.interaction = edit
    v.keyboard = keys
    v.begin = { [weak v] p, flags, right in
      guard let v else { return }
      edit.begin(s, frame, v.bounds.size, p, flags, right: right)
    }
    v.change = { [weak v] p in
      guard let v else { return }
      edit.change(s, frame, p, v.bounds.size, &view)
    }
    v.finish = { [weak v] p in
      guard let v else { return }
      edit.finish(s, frame, p, v.bounds.size, &view)
    }
    v.cancel = { edit.drag = nil }
    keys.cancel = {
      if s.trial.active && edit.drag == nil && !s.trialChoice.isEmpty {
        s.trialChoice = ""
        return true
      }
      guard edit.drag != nil else { return false }
      edit.cancel()
      return true
    }
    v.drop = { [weak v] key, p in
      guard !s.trial.active, let v, let target = frame.world(p, v.bounds.size) else { return false }
      edit.cancel()
      let added = s.addAsset(key, at: target)
      if added { s.painting = false }
      return added
    }
  }
  static func dismantleNSView(_ v: MetalInputView, coordinator: MapKeyboard) {
    coordinator.detach()
  }
}
