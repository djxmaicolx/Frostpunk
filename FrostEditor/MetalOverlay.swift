import SwiftUI

struct MetalOverlay: View {
  @ObservedObject var s: Studio
  @ObservedObject var edit: MetalInteraction
  let frame: MetalFrame
  let limits, references, network: Bool
  var body: some View {
    Canvas { context, size in
      draw(&context, size)
    }.allowsHitTesting(false)
  }
  func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
    let grid = s.grid
    let street = s.tool == .streets && !s.painting
    let mesh = s.drawGrid || street
    func pos(_ p: [Double]) -> CGPoint? {
      frame.camera.screen(
        p, height: grid.autumn ? max(-1, frame.ground.height(p)) : frame.ground.height(p),
        size: size)
    }
    func path(_ points: [[Double]], close: Bool = false) -> Path {
      var result = Path()
      var started = false
      var full = true
      for p in points {
        guard let q = pos(p) else {
          started = false
          full = false
          continue
        }
        if started { result.addLine(to: q) } else { result.move(to: q) }
        started = true
      }
      if close && full { result.closeSubpath() }
      return result
    }
    func area(_ points: [[Double]], _ color: Color, _ alpha: Double = 0.2) {
      let shape = path(points, close: true)
      ctx.fill(shape, with: .color(color.opacity(alpha)))
      ctx.stroke(shape, with: .color(color.opacity(0.9)), lineWidth: 1.2)
    }
    func dot(_ p: CGPoint, _ radius: Double, _ color: Color, _ edge: Color = ink) {
      let circle = Path(
        ellipseIn: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
      ctx.fill(circle, with: .color(color))
      ctx.stroke(circle, with: .color(edge), lineWidth: 1.5)
    }
    func road(_ line: Street, _ color: Color, _ width: Double) {
      let shape = path(grid.streetPath(line))
      ctx.stroke(shape, with: .color(ink.opacity(0.7)), lineWidth: width + 1.6)
      ctx.stroke(shape, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
    }
    if mesh {
      let chosen = edit.draft ?? s.activeObject
      let first = grid.minimum(chosen)
      if grid.last > first {
        var clipped = ctx
        clipped.clip(to: path(grid.zones[0], close: true))
        for zone in grid.zones.dropFirst() {
          clipped.clip(to: path(zone, close: true), options: .inverse)
        }
        var circles = Path()
        var columns = Path()
        for i in (street ? 0 : first)...grid.last {
          circles.addPath(path(grid.arc(grid.radius(i), 0, 360)))
        }
        let spacing =
          Double(frame.view.zoom) * MetalViewport.scale(in: size) * Double(frame.view.baseScale)
          * grid.net.step * 0.68
        let skip = max(1, Int(ceil(4 / max(0.01, spacing))))
        for band in grid.bands(chosen) {
          for i in stride(from: 0, through: Int(band[4]), by: skip) {
            let a = band[2] + band[3] * Double(i) / band[4]
            if let p = pos(grid.point(band[0], a)), let q = pos(grid.point(band[1], a)) {
              columns.move(to: p)
              columns.addLine(to: q)
            }
          }
        }
        clipped.stroke(circles, with: .color(ice.opacity(0.47)), lineWidth: 0.85)
        clipped.stroke(columns, with: .color(ice.opacity(0.35)), lineWidth: 0.7)
      }
      area(grid.arc(grid.radius(first), 0, 360), .red, 0.12)
      for box in grid.occupied.map(grid.shape) + grid.piles { area(box, .orange) }
    }
    if network || mesh || s.trial.active {
      for line in grid.roads.prefix(grid.net.roads.count) {
        road(line, line.connected ? amber : .gray, network ? 3.2 : 1.9)
      }
    }
    for line in grid.plans { road(line.road, .cyan, 2.7) }
    if let d = edit.drag, case .street = d.action, let a = d.from, let b = d.target,
      let plan = grid.trace(a, b, arc: s.streetArc)
    {
      road(plan.road, plan.valid ? .white : .red, 3)
    }
    if limits || s.tool == .zones {
      for (i, var ring) in grid.zones.enumerated() {
        if i == s.zone && s.tool == .zones {
          if let d = edit.drag, let b = d.target {
            if case .vertex(let j) = d.action, ring.indices.contains(j) { ring[j] = b }
            if case .zone = d.action, let a = d.from {
              ring = ring.map { [$0[0] + b[0] - a[0], $0[1] + b[1] - a[1]] }
            }
          }
          for (j, p) in ring.enumerated() {
            if let q = pos(p) { dot(q, j == s.vertex ? 5 : 3, j == s.vertex ? amber : .white) }
          }
        }
        area(ring, i == 0 ? ice : .orange, i == 0 ? 0.025 : 0.19)
      }
    }
    for base in s.allObjects where base.enabled && !s.extra.hidden.contains(base.id) {
      let o = edit.draft?.id == base.id ? edit.draft! : base
      let active = o.id == s.selected
      let unit = s.trial.units[o.id]
      let works = unit?.building == true || unit?.dismantling == true
      if active,let u=unit,!works {
        let r=u.workDisplayRadius>0 ? u.workDisplayRadius:u.heater>0 ? u.radius:0
        if r>0 {
          let points=grid.arc(r,0,360).map {p in [p[0]+o.pos[0]-grid.center[0],p[1]+o.pos[1]-grid.center[1]]}
          area(points, u.power ? (u.workDisplayRadius>0 ? .mint:amber):.gray, 0.09)
        }
      }
      if active || works || ((mesh || limits) && o.solid) {
        let color: Color = active || works ? (edit.drag?.invalid == true ? .red : amber) : .mint
        area(o.polar.map(grid.shape) ?? o.corners, color)
      }
    }
    if s.painting || s.extra.brushes.contains(where: { $0.mask }) {
      var strokes = s.extra.brushes.filter(\.mask)
      if let d = edit.drag, case .brush = d.action {
        var brush = s.brush
        brush.path = d.trail
        strokes.append(brush)
      }
      ctx.drawLayer { layer in
        for stroke in strokes where !stroke.path.isEmpty {
          let color: Color = stroke.tool == .block ? .red : stroke.tool == .allow ? .green : .white
          layer.blendMode = stroke.tool == .erase ? .destinationOut : .normal
          let r =
            stroke.radius * Double(frame.view.baseScale) * Double(frame.view.zoom)
            * MetalViewport.scale(in: size)
          if stroke.path.count == 1 {
            layer.fill(
              path(
                grid.arc(stroke.radius, 0, 360).map {
                  [
                    $0[0] - grid.center[0] + stroke.path[0][0],
                    $0[1] - grid.center[1] + stroke.path[0][1],
                  ]
                }, close: true), with: .color(color.opacity(0.45)))
          } else {
            layer.stroke(
              path(stroke.path), with: .color(color.opacity(0.45)),
              style: StrokeStyle(lineWidth: 2 * r, lineCap: .round, lineJoin: .round))
          }
        }
      }
    }
    if references {
      for a in s.landmarks {
        var point = a.pos
        if let d = edit.drag, case .anchor(let id) = d.action, id == a.id, let target = d.target {
          point = target
        }
        if let q = pos(point) {
          dot(q, 5, amber)
          ctx.draw(
            Text(a.name).font(.caption.bold()).foregroundColor(.white),
            at: CGPoint(x: q.x, y: q.y + 16))
        }
      }
    }
    let list = edit.markers(s, frame, size)
    for m in list {
      let active = s.selected == m.id
      if active || s.maps.now.moves[m.id] != nil {
        dot(m.point, active ? 9 : 6, ink, active ? .white : amber)
      }
      if s.trial.active,let heap=s.trial.heaps[m.id],heap.source=="pile",heap.remaining==0 {
        dot(m.point,active ? 6:4,ink,.gray)
        var empty=Path()
        empty.move(to:CGPoint(x:m.point.x-3,y:m.point.y+3))
        empty.addLine(to:CGPoint(x:m.point.x+3,y:m.point.y-3))
        ctx.stroke(empty,with:.color(.white),lineWidth:1.5)
      } else {
        dot(m.point, active ? 6 : 4, m.color)
      }
      if m.symbol {
        ctx.draw(
          Text(m.name).font(.caption.bold()).foregroundColor(.white),
          at: CGPoint(x: m.point.x, y: m.point.y - 18))
      }
    }
    if s.trial.active {
      // La geometría solo cambia cuando se añade o retira un modelo.
      // Las barras y la reserva se vuelven a consultar en cada actualización.
      for marker in edit.indicators(s,list,size) {
        let bounds=marker.bounds
        let target=CGPoint(x:bounds.midX,y:bounds.minY>marker.anchor.y ? bounds.minY:bounds.maxY)
        if hypot(target.x-marker.anchor.x,target.y-marker.anchor.y)>18 {
          var line=Path()
          line.move(to:marker.anchor)
          line.addLine(to:target)
          ctx.stroke(line,with:.color(ink.opacity(0.82)),lineWidth:2.5)
          ctx.stroke(line,with:.color(ice.opacity(0.8)),lineWidth:1)
        }
        if let rect=marker.bar,let u=s.trial.units[marker.id] {
          ctx.fill(Path(rect.insetBy(dx:-1,dy:-1)),with:.color(ink))
          ctx.fill(Path(rect),with:.color(.white.opacity(0.25)))
          let fraction=CGRect(x:rect.minX,y:rect.minY,width:rect.width*min(1,max(0,u.progress)),height:rect.height)
          ctx.fill(Path(fraction),with:.color(u.paused ? .gray:u.dismantling ? .orange:amber))
        }
        if let box=marker.label {
          ctx.fill(Path(roundedRect:box,cornerRadius:5),with:.color(ink.opacity(0.92)))
          let text=Text(marker.text).font(.system(size:11,weight:.semibold)).foregroundColor(.white)
          ctx.draw(text,in:box.insetBy(dx:6,dy:3))
        }
      }
      for pin in edit.parcels(s,frame,size) {
        dot(pin.point,10,ink,amber)
        ctx.draw(Text("+").font(.body.bold()).foregroundColor(amber),at:pin.point)
      }
    }
    for (handle, q) in edit.handles(s, list) {
      if let center = list.first(where: { $0.id == s.selected })?.point {
        var line = Path()
        line.move(to: center)
        line.addLine(to: q)
        ctx.stroke(line, with: .color(handle.color), lineWidth: 1.4)
      }
      dot(q, 11, ink, handle.color)
      ctx.draw(Text(handle.rawValue).bold().foregroundColor(handle.color), at: q)
    }
  }
}

struct MetalWeather: View {
  let frame: MetalFrame, climate: Climate
  let motion: Bool
  var body: some View {
    TimelineView(.animation(minimumInterval: 0.05, paused: !motion)) { timeline in
      Canvas { ctx, size in
        let time =
          motion
          ? timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600) : 0
        if climate.smoke > 0,
          let q = frame.camera.screen(
            [Double(frame.ground.profile.camera[5]), Double(frame.ground.profile.camera[6])],
            height: 10, size: size)
        {
          for i in 0..<30 {
            let t = (time * 0.19 + Double(i) / 30).truncatingRemainder(dividingBy: 1)
            let r = 4 + 22 * t
            ctx.fill(
              Path(
                ellipseIn: CGRect(
                  x: q.x + t * t * 92 - r, y: q.y - t * 128 - r, width: r * 2, height: r * 2)),
              with: .color(.gray.opacity(climate.smoke * (1 - t) * 0.27)))
          }
        }
      }
    }.allowsHitTesting(false)
  }
}
