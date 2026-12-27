import SwiftUI

enum TrialLighting {
  // Preset más próximo con cierre circular entre las 18 h y la medianoche.
  static func hour(_ minutes: Int) -> String {
    switch minutes % 1440 {
    case 120..<330: return "04"
    case 330..<570: return "07"
    case 570..<900: return "12"
    case 900..<1260: return "18"
    default: return "00"
    }
  }
  static let emitters: [String:TrialPrecipitation] = {
    var values = [String:TrialPrecipitation]()
    for row in OriginalRecord.index.values where row.name.hasPrefix("EFF_SnowFallBig_") || row.name=="EFF_RainClose_01" {
      func field(_ name: String) -> String? {
        row.edges.first { $0.count == 3 && $0[0] == "Emisión" && $0[1] == name }?[2]
      }
      guard let life = field("Life time").flatMap(Float.init), (0.01...60).contains(life),
            let rate = field("Spawn rate").flatMap(Float.init), (0...10000).contains(rate),
            let text = field("Initial velocity"),
            let v = try? JSONDecoder().decode([Float].self, from: Data(text.utf8)), v.count >= 3,
            v.prefix(3).allSatisfy({ $0.isFinite })
      else { continue }
      var emitter=TrialPrecipitation(rate: rate, life: life, velocity: SIMD3(v[0],v[1],v[2]))
      if row.name=="EFF_RainClose_01" {
        guard let variation=field("Life time variable").flatMap(Float.init),
              (0..<life).contains(variation), v[1]<0, rate>0, rate*life<5000 else {continue}
        emitter.variation=variation
      }
      values[row.member]=emitter
    }
    return values
  }()
  // Seguir las referencias del perfil de cámara de la ciudad. El nivel 4 es el mapa mundial.
  static let rain:TrialPrecipitation? = {
    let rows=OriginalRecord.index
    func field(_ id:String,_ name:String)->String? {
      rows[id]?.edges.first{$0.count==3 && $0[1]==name}?[2]
    }
    guard let visual=field("4b63c33ac152feb2ef4b029ff744f2f1","visual"),
          let zoom=field(visual,"zoom"),let profile=rows[zoom],
          let line=profile.edges.first(where:{$0.count==3 && $0[1]=="parameters" && $0[2].contains("altitude LEVEL 0 DEFAULT")})?[2]
    else {return nil}
    let fields=line.components(separatedBy:" · ")
    guard let effect=fields.first(where:{$0.hasPrefix("effect template ")})?.split(separator:" ").last,
          rows[String(effect)]?.name=="SFX_CAM_Rain_Close_01",
          let id=field(String(effect),"Particle template"),let particle=rows[id],
          particle.name=="EFF_RainClose_01",var value=emitters[particle.member],
          let position=fields.first(where:{$0.hasPrefix("position ")}) else {return nil}
    let components=position.dropFirst("position ".count).components(separatedBy:" / ").compactMap(Float.init)
    guard components.count==4,(1...100).contains(components[2]) else {return nil}
    value.rainDepth=components[2]
    return value
  }()
  static func precipitation(_ weather: String, _ temperature: Int) -> TrialPrecipitation? {
    let source = OriginalRecord.index[weather]
    let visual = source?.edges.first { $0.count==3 && $0[1]=="visual" }?[2] ?? ""
    let layer = OriginalRecord.index[visual]?.edges.first { $0.count==3 && $0[1]=="layer" }?[2]
    // Las capas sin emisor propio se aproximan con uno local de la misma familia.
    // La temperatura no basta para distinguir lluvia y seco en El último otoño.
    if weather=="4b63c33ac152feb2ef4b029ff744f2f1" {return rain ?? .dry}
    if source?.name=="10_Builders" || source?.name=="00_Builders" {return .dry}
    switch layer {
    case "Clear-20": return emitters["ddbdb7db"]
    case "Clear-30", "Clear-40": return emitters["9d2926b0"]
    case "BlizzardStrong": return emitters["3543d47d"]
    default:
      if source?.name.hasSuffix("_with_snow") == true { return emitters["ddbdb7db"] }
      if temperature >= 0 { return .dry }
      if temperature <= -90 { return emitters["3543d47d"] }
      return emitters[temperature <= -30 ? "9d2926b0" : "ddbdb7db"]
    }
  }
}

#if !FROST_EDITOR_APP
private actor TerrainSession {
  var renderer: TerrainRenderer?
  var variant = ""
  var slots = [String: Data]()
  var applied = [BrushStroke]()
  func reference(_ index: Int) throws -> (Data, [Float]) {
    guard let id = renderer?.profile?.id,
      let map = try renderer?.scene?.assets.atlas().maps.first(where: { $0.id == id }),
      let data = map.image(index), let views = map.views, views.indices.contains(index)
    else { throw Problem("Elige la carpeta de capturas en FrostEditor → Referencias…") }
    return (data, views[index].cam)
  }
  func draw(
    _ folder: URL, _ view: TerrainViewpoint, _ strokes: [BrushStroke], _ textures: [String: Data],
    _ edits: BuildersChanges, _ design: MetalDesign, _ viewport: MetalViewport
  ) throws -> MetalFrame {
    try Task.checkCancellation()
    if renderer == nil || strokes != applied || slots != textures || variant != edits.variant {
      renderer = nil
      renderer = try TerrainRenderer(
        folder: folder, strokes: strokes, overrides: textures, changes: edits)
      variant = edits.variant
      applied = strokes
      slots = textures
    }
    try Task.checkCancellation()
    try renderer?.updateSnow(edits)
    guard let renderer, let scene = renderer.scene, let ground = renderer.ground else {
      throw Problem("Falta la escena Metal.")
    }
    try scene.update(edits, design, ground)
    var calibrated = view
    calibrated.calibrate(ground.profile)
    let pixels = try renderer.render(calibrated, width: viewport.width, height: viewport.height)
    guard let selection = renderer.selection, let data = CGDataProvider(data: pixels as CFData),
      let image = CGImage(
        width: viewport.width, height: viewport.height, bitsPerComponent: 8, bitsPerPixel: 32,
        bytesPerRow: viewport.width * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: data,
        decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    else { throw Problem("No se pudo mostrar la imagen Metal.") }
    return MetalFrame(
      image: image, ground: ground, selection: selection, view: calibrated,
      layers: scene.layerIndex,
      variants: scene.variantNames, active: scene.activeVariant, inactive: scene.excluded)
  }
}
struct TerrainView: View {
  @ObservedObject var s: Studio
  let limits, references: Bool
  let textures: [String: Data]
  let strokes: [BrushStroke]
  let climate: Climate
  let folder: URL
  let changes: BuildersChanges
  struct Frame: Equatable {
    let viewport: MetalViewport
    let design: MetalDesign, waves: Bool, animateFX: Bool, changes: BuildersChanges,
      view: TerrainViewpoint,
      climate: Climate,
      strokes: [BrushStroke], textures: [String: Data]
  }
  @State private var session = TerrainSession()
  @State private var view = TerrainViewpoint()
  @State private var savedHour: String?
  @State private var rendered: MetalFrame?
  @StateObject private var edit = MetalInteraction()
  @State private var original = false
  private var autumn: Bool { s.city.id == "0d8ed6c5" }
  private var referenceLabels: [String] {
    let labels = [
      "13c36b98": ["0:05", "1:20"], "06a7bdeb": ["2:22", "1:14"],
      "814a3248": ["0:04", "0:21"], "f3b88360": ["0:12", "1:22"],
      "0d8ed6c5": ["0:14", "1:48"], "5c086a66": ["0:04", "1:15"],
    ]
    return ["Inicio"] + (labels[s.city.id] ?? []).map { "Vídeo " + $0 }
  }
  @State private var network = false
  @State private var speed = 3.0
  @State private var photo: NSImage?
  @State private var opacity = 0.5
  @State private var referenceIndex = 0
  @State private var error = ""
  @State private var waves = false
  @State private var animateFX = false
  private var design: MetalDesign {
    let objects = s.allObjects.filter { $0.enabled && !changes.hidden.contains($0.id) }.map { o in
      edit.draft?.id == o.id ? edit.draft! : o
    }
    var result = MetalDesign(objects: objects, aligned: Set(s.extra.aligned), local: s.extra.assets, files: s.binaries)
    if s.trial.active {
      for object in objects {
        guard let unit=s.trial.units[object.id],let source=s.engine.buildings[unit.key] else {continue}
        if let slot=s.trialBindings[object.id] {
          result.referenceY[object.id]=TrialArea.height(slot,s.city.id)
        }
        if source.models.first?.key==object.asset && s.binaries[object.asset]==nil {
          result.composition[object.id]=unit.finishedTemplate.flatMap{TrialArea.finished[$0]} ?? source.models
        }
      }
    }
    return result
  }
  private var preview: BuildersChanges {
    var value = original ? BuildersChanges(variant: changes.variant) : changes
    if let (id, pos) = edit.markerMove, let marker = s.city.points.first(where: { $0.id == id }) {
      value.moves[id] = Move(before: marker.pos, after: pos)
    }
    return value
  }
  private func compare(_ index: Int) {
    Task {
      do {
        let (data, cam) = try await session.reference(index)
        guard cam.count == 8, let image = NSImage(data: data) else {
          throw Problem("No se pudo leer la imagen de referencia.")
        }
        guard !s.trial.active, let base = rendered?.ground.profile.camera else { return }
        var target = TerrainViewpoint(
          turn: cam[0] - base[0], zoom: cam[1] / base[1],
          x: cam[5], z: cam[6], pitch: cam[2])
        target.opticalCenter = cam[7]
        camera(target)
        referenceIndex = index
        photo = image
      } catch { self.error = error.localizedDescription }
    }
  }
  private func camera(_ target: TerrainViewpoint) {
    var next = target
    edit.cancel()
    photo = nil
    if let frame = rendered { next.calibrate(frame.ground.profile) }
    next.hour = view.hour
    next.channel = view.channel
    next.layers = view.layers
    view = next
  }

  private func reset() {
    var start = s.extra.customGround?.start ?? TerrainViewpoint()
    if let profile = rendered?.ground.profile {
      start.calibrate(profile)
      if s.extra.customGround == nil { start.hour = profile.initial }
    }
    photo = nil
    original = false
    edit.cancel()
    view = start
  }
  private func frameMap(_ all: Bool) {
    guard let p = rendered?.ground.profile else { return }
    let ring = s.zones[0]
    let x = ring.map { Float($0[0]) }
    let z = ring.map { Float($0[1]) }
    let width = all ? 64 * p.model[0] : x.max()! - x.min()!
    let depth = all ? 64 * p.model[10] : z.max()! - z.min()!
    let scale = min(1360 / max(width, 1), 860 / max(depth, 1))
    let cx = all ? p.model[12] : (x.min()! + x.max()!) / 2
    let cz = all ? p.model[14] : (z.min()! + z.max()!) / 2
    camera(
      TerrainViewpoint(
        turn: -p.camera[0], zoom: scale / p.camera[1],
        x: cx - p.camera[5], z: cz - p.camera[6], pitch: 1))
  }
  private func selectionHeight(_ id:String)->Float? {
    s.trialBindings[id].flatMap { TrialArea.height($0,s.city.id) }
  }
  private func focus(_ point: [Double], y:Float?=nil) {
    guard let ground = rendered?.ground else { return }
    let p = ground.profile.camera
    camera(
      TerrainViewpoint(
        zoom: 14 / p[1], x: Float(point[0]) - p[5], z: Float(point[1]) - p[6],
        height: y ?? ground.height(point), pitch: 0.62))
  }
  private func revealSelection() {
    guard s.trial.active, let id = s.selected, let frame = rendered,
          let pos = s.trial.units[id]?.position ?? s.trial.heaps[id]?.position else { return }
    let size = CGSize(width: frame.image.width, height: frame.image.height)
    let safe = CGRect(origin: .zero, size: size).insetBy(dx: 120, dy: 175)
    let y=selectionHeight(id) ?? frame.ground.height(pos)
    if frame.view.baseScale * frame.view.zoom > 5,
       let q = frame.camera.screen(pos,height:y,size:size), safe.contains(q) { return }
    focus(pos,y:y)
  }
  @ViewBuilder private var cameras: some View {
    if s.trial.active {
      Button(tr("Centro de la ciudad")) { focus(s.grid.center,y:s.grid.autumn ? 0:nil) }
      if let id = s.selected, let pos = s.trial.units[id]?.position ?? s.trial.heaps[id]?.position {
        Button(tr("Acercar a la selección")) { focus(pos,y:selectionHeight(id)) }
      }
      Divider()
    } else if s.extra.customGround == nil {
    Menu(tr("Comparar")) {
      Toggle(tr("Ver original sin ediciones"), isOn: $original)
      if s.city.preset != nil {
        Divider()
        ForEach(referenceLabels.indices, id: \.self) { i in
          Button(tr(referenceLabels[i])) { compare(i) }
        }
      }
    }
    Divider()
    }
    Button(tr("Inicio")) { reset() }
    if let target = s.extra.customGround?.focus {
      Button(tr("Acorazado")) {
        guard let p = rendered?.ground.profile.camera else { return }
        camera(TerrainViewpoint(turn:42,zoom:1.28,x:Float(target[0])-p[5],z:Float(target[1])-p[6],height:5,pitch:0.52))
      }
    }
    if autumn {
      Button(tr("Valle")) { camera(.valley) }
      Button(tr("Bosque")) { camera(.forest) }
      Button(tr("Costa")) { camera(.shore) }
      Button(tr("Gaviotas")) { camera(.gulls) }
      Button(tr("Bahía")) { camera(.coast) }
      Button(tr("Mapa completo")) { camera(.overview) }
    } else {
      Button(tr("Zona jugable")) { frameMap(false) }
      Button(tr("Mapa completo")) { frameMap(true) }
      if let frame = rendered {
        ForEach(Set(s.activePoints.map(\.kind)).sorted(), id: \.self)
        { kind in
          if let item = s.activePoints.first(where: {
            $0.kind == kind && !frame.inactive.contains($0.id) && !changes.hidden.contains($0.id)
          }) {
            Button(tr(kind)) { s.filter = kind; s.selected = item.id; focus(s.maps.now.moves[item.id]?.after ?? item.pos) }
          }
        }
        if !s.trial.active && s.extra.customGround == nil && frame.variants.count > 1 {
          Menu(tr("Variante de la escena")) {
            ForEach(frame.variants, id: \.self) { name in
              Button(tr((frame.active == name ? "✓ " : "") + name)) {
                edit.cancel()
                s.sceneVariants[s.variantKey] = name
              }
            }
          }
        }
      }
    }
  }

  private var controls: some View {
    HStack(spacing: 6) {
      if photo != nil {
        Text(
          tr(referenceLabels.indices.contains(referenceIndex)
            ? referenceLabels[referenceIndex] : "Referencia"))
        Slider(value: $opacity, in: 0...1).frame(width: 135)
        Button(tr("Salir de comparación")) { photo = nil }
      } else {
        Picker(tr("Canal"), selection: $view.channel) {
          Text(tr("Iluminado")).tag(0)
          Text(tr("Color")).tag(1)
          Text(tr("Normales")).tag(2)
          Text(tr("PBR")).tag(3)
        }.labelsHidden().frame(width: 113)
        if s.trial.active {
          Label(tr("Auto"),systemImage:"sun.max").frame(width:78)
            .help(tr("Luz según el reloj · Precipitación aproximada según el clima de la prueba"))
        } else {
          Picker(tr("Luz"), selection: $view.hour) {
            ForEach(["00", "04", "07", "12", "18"], id: \.self) { Text($0 + ":00").tag($0) }
          }.labelsHidden().frame(width: 78).help(tr("Luz de la vista"))
        }
        Menu(tr("Capas")) {
          Toggle(tr(s.trial.active ? "Todos los recursos" : "Puntos editables"), isOn: $edit.pins)
          Toggle(tr("Resaltar calles originales"), isOn: $network)
          Divider()
          ForEach(
            BuildersLayer.allCases.filter { autumn || ($0 != .sea && $0 != .birds) }, id: \.self
          ) { layer in
            Toggle(
              tr(!autumn && layer == .vegetation ? "Nieve y materiales superiores" : layer == .effects ? "Partículas, lluvia, nieve y humo" : layer.title),
              isOn: Binding(
                get: { view.layers.contains(layer) },
                set: { enabled in
                  if enabled { view.layers.insert(layer) } else { view.layers.remove(layer) }
                })).disabled(s.trial.active && layer == .site)
          }
          Divider()
          Toggle(tr(autumn ? "Animar lluvia, nieve y gaviotas" : "Animar partículas"), isOn: $animateFX)
          if autumn { Toggle(tr("Animar oleaje"), isOn: $waves).disabled(!view.layers.contains(.sea)) }
          Divider()
          Button(tr("Escena completa")) { view.layers = Set(BuildersLayer.allCases) }
          if !s.trial.active { Button(tr("Solo Terrain original")) { view.layers = [] } }
        }.fixedSize()
        Button("−") { view.magnify(1 / 1.3) }
        Button("+") { view.magnify(1.3) }
        Button {
          view.turn -= 15
        } label: {
          Image(systemName: "rotate.left")
        }
        Button {
          view.turn += 15
        } label: {
          Image(systemName: "rotate.right")
        }
        Menu(tr("Cámara")) {
          Picker(tr("Velocidad WASD"), selection: $speed) {
            ForEach([1, 2, 3, 5], id: \.self) { n in Text(tr("\(n)×")).tag(Double(n)) }
          }
          cameras
          Divider()
          Toggle(
            tr("Cenital"), isOn: Binding(get: { view.pitch == 1 }, set: { view.pitch = $0 ? 1 : nil }))
        }.fixedSize()
        Button(tr("Inicio")) { reset() }
      }
    }.padding(9).background(panel, in: RoundedRectangle(cornerRadius: 10)).padding(10)
  }
  @ViewBuilder private func inspector(_ info: MetalInteraction.Inspection) -> some View {
    VStack(alignment: .leading, spacing: 9) {
      Text(tr(info.title)).font(.headline)
      Text(tr(info.detail)).foregroundStyle(dim)
      Text(tr(info.id)).font(.caption.monospaced()).textSelection(.enabled)
      if let o = s.allObjects.first(where: { $0.id == info.id }) {
        Text(
          tr("X " + number(o.pos[0]) + "   Z " + number(o.pos[1]) + "   Altura " + number(o.elevation)))
        Text(tr("Giro " + number(o.rotation) + "°   Escala " + number(o.scale)))
        if o.isResource(s.engine) { Text(tr("Cantidad " + String(o.amount))) }
        ForEach(s.grid.warnings(o), id: \.self) { Text(tr($0)).foregroundStyle(amber) }
        Button(tr("Propiedades")) {
          edit.inspection = nil
          s.painting = false
          s.tool = .assets
          s.outliner = false
          s.selected = o.id
        }
      } else if let m = s.city.points.first(where: { $0.id == info.id }) {
        let pos = s.maps.now.moves[m.id]?.after ?? m.pos
        Text(tr("X " + number(pos[0]) + "   Z " + number(pos[1])))
        Button(tr("Editar coordenadas")) {
          edit.inspection = nil
          s.painting = false
          s.tool = .maps
          s.selected = m.id
        }
        if pos != s.originalPoint(m) {
          Button(tr("Restaurar posición")) {
            edit.inspection = nil
            s.move(m, to: s.originalPoint(m))
          }.disabled(s.extra.locked.contains(m.id))
        }
      } else if let a = s.landmarks.first(where: { $0.id == info.id }) {
        Button(tr("Editar posición de inicio")) {
          edit.inspection = nil
          s.painting = false
          s.tool = .start
          s.outliner = false
          s.anchor = a.id
        }
      }
    }.padding(16).frame(width: 300, alignment: .leading)
  }
  private func surface(_ frame: MetalFrame) -> some View {
    Image(decorative: frame.image, scale: 1).resizable()
      .overlay {
        if let photo {
          GeometryReader { geo in
            let scale = MetalViewport.scale(in: geo.size)
            let reference = MetalViewport.reference
            // Los vídeos omiten los 33 píxeles superiores de la captura de referencia.
            Image(nsImage: photo).resizable()
              .frame(
                width: reference.width * scale,
                height: (reference.height - (referenceIndex == 0 ? 0 : 33)) * scale
              )
              .frame(height: reference.height * scale, alignment: .bottom)
              .frame(width: geo.size.width, height: geo.size.height).opacity(opacity)
          }
        } else {
          if !original {
            ZStack {
              if !s.trial.active && climate.smoke > 0 && frame.view.layers.contains(.effects) && frame.view.channel == 0 {
                MetalWeather(frame: frame, climate: climate, motion: animateFX)
              }
              MetalOverlay(
                s: s, edit: edit, frame: frame, limits: limits, references: references,
                network: network)
              MetalInput(s: s, frame: frame, edit: edit, speed: speed, view: $view)
                .popover(
                  item: $edit.inspection,
                  attachmentAnchor: .rect(
                    .rect(
                      CGRect(
                        origin: edit.inspection?.point ?? .zero, size: CGSize(width: 1, height: 1)))
                  )
                ) { info in
                  inspector(info)
                }
            }.clipped()
          }
        }
      }
  }
  private var status: String {
    if s.trial.active {
      if s.tool == .streets { return "Arrastra para trazar una calle · ⇧ y arrastre para mover la cámara" }
      if let slots=s.choiceAreas {
        return slots.isEmpty ? "Sin parcela compatible libre · Esc cancela" : "Pulsa + en una parcela libre · Esc cancela"
      }
      let action = s.trialChoice.isEmpty ? "Clic para seleccionar" : "Clic en terreno libre para construir · Esc cancela"
      return action + " · Arrastra para mover la cámara"
    }
    if original { return "Vista original · Pulsa Volver al diseño para editar" }
    if edit.drag?.invalid == true { return "Posición no válida · Suelta para cancelar" }
    if let o = edit.draft {
      return o.name + " · X " + number(o.pos[0]) + "   Z " + number(o.pos[1]) + " · "
        + number(o.rotation) + "° · ×" + number(o.scale) + " · Altura " + number(o.elevation)
    }
    if let (_, pos) = edit.markerMove {
      return "X " + number(pos[0]) + "   Z " + number(pos[1]) + " · Esc cancela"
    }
    return "WASD mover · Q izquierda · E derecha · Espacio/C subir/bajar · ⇧ rápido · Arrastre derecho para mirar · rueda zoom"
  }
  var body: some View {
    GeometryReader { geo in
      canvas(MetalViewport(fitting: geo.size))
    }
  }
  private var display: TerrainViewpoint {
    var next = rendered == nil ? (s.extra.customGround?.start ?? view) : view
    if s.trial.active {
      next.hour = TrialLighting.hour(s.trial.minutes)
      next.trialPrecipitation = TrialLighting.precipitation(s.trial.weatherID, s.trial.temperature)
      next.layers.insert(.site)
    } else if rendered == nil && s.city.id == "f3b88360" {
      next.hour = "00"
    }
    return next
  }

  private func canvas(_ viewport: MetalViewport) -> some View {
    let request = Frame(
      viewport: viewport, design: original ? MetalDesign() : design, waves: waves && photo == nil,
      animateFX: animateFX && photo == nil,
      changes: preview, view: display, climate: original ? Climate() : climate,
      strokes: original ? [] : strokes, textures: original ? [:] : textures)
    return ZStack {
      ink
      if let rendered, rendered.ground.profile.id == s.city.id {
        surface(rendered)
      } else if error.isEmpty {
        ProgressView(tr("Cargando " + (s.extra.customTitle ?? s.city.name(s.mode)) + "…"))
      }
      VStack {
        controls
        if original { Button(tr("Volver al diseño")) { original = false } }
        Spacer()
        if !error.isEmpty {
          Text(tr(error)).foregroundStyle(amber).padding()
          Spacer()
        }
        Text(tr(status)).font(.caption.monospaced())
          .foregroundStyle(edit.drag?.invalid == true ? amber : .white)
          .padding(8).background(ink.opacity(0.9), in: Capsule()).padding(8).allowsHitTesting(false)
      }
    }.onChange(of: s.tool) { _, _ in
      edit.cancel()
      photo = nil
    }
    .onChange(of: original) { _, _ in
      edit.cancel()
      photo = nil
    }
    .onChange(of: s.painting) { _, _ in
      edit.cancel()
      photo = nil
    }
    .onChange(of: s.maps.now) { _, _ in edit.cancel() }
    .onChange(of: s.trial.active, initial: true) { _, active in
      edit.cancel()
      photo = nil
      original = false
      if active {
        savedHour = rendered == nil ? nil : view.hour
        view.layers.insert(.site)
      } else {
        if let savedHour { view.hour = savedHour }
        savedHour = nil
        view.trialPrecipitation = nil
      }
    }
    .onChange(of: s.selected) { _, _ in revealSelection() }
    .task(id: request) {
      var next = request.view
      next.climate = request.climate
      do {
        let water = request.waves && view.layers.contains(.sea)
        let animate =
          water || (request.animateFX && !view.layers.isDisjoint(with: [.birds, .mist, .effects]))
        repeat {
          try Task.checkCancellation()
          if animate {
            let time = Float(
              ProcessInfo.processInfo.systemUptime.truncatingRemainder(dividingBy: 3600))
            if water { next.seconds = time }
            if request.animateFX { next.effectTime = time }
          }
          let frame = try await session.draw(
            folder, next, request.strokes, request.textures, request.changes, request.design,
            request.viewport)
          // El actor entrega en orden. Mostrar también el último fotograma terminado durante un arrastre continuo.
          guard frame.ground.profile.sha == s.city.sha else {
            throw Problem("El terreno no corresponde a esta ciudad.")
          }
          let first = rendered == nil
          if first {
            next.calibrate(frame.ground.profile)
            var initial = next
            if s.trial.active {
              initial.layers.insert(.site)
              initial.hour = s.extra.customGround?.start.hour ?? frame.ground.profile.initial
              initial.trialPrecipitation = nil
              savedHour = initial.hour
            }
            view = initial
          }
          rendered = frame
          if first { revealSelection() }
          error = ""
          if animate { try await Task.sleep(for: .milliseconds(50)) }
        } while animate
      } catch is CancellationError {} catch let problem {
        if !Task.isCancelled {
          error =
            problem.localizedDescription
            + " Comprueba la instalación local de Steam. Puedes volver a 3D o Plano."
        }
      }
    }
  }
}
#endif
