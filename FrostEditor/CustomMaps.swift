import AppKit
import SwiftUI
import UniformTypeIdentifiers

// La malla polar usa las coordenadas del perfil de Infinito. El desplazamiento es
// común al relieve, las zonas y las entidades y conserva las distancias en metros.
struct CityImport: Decodable {
  let id, title, description, info, author, version: String
  let meshes: [CityPlan.Mesh]
  let streets: [StreetPlan]
  let sites: [String: [[Double]]]
  let anchors: [String: [Double]]
  let rings: [[[Double]]]
  let ship: [Double]?
  let triangles: Int

  static func read(_ url: URL, _ engine: Engine) throws -> ModWorkspace
  {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    _ = try editorTool(engine.folder, ["import-city", url.path, dir.path])
    let plan = try JSONDecoder().decode(
      Self.self, from: readSmall(dir.appendingPathComponent("map.json")))
    return try plan.workspace(dir, engine)
  }

  func workspace(_ dir: URL, _ engine: Engine) throws -> ModWorkspace {
    guard let city = engine.maps.first(where: { $0.id == Valley.base }) else {
      throw Problem("Falta el perfil de Infinito.")
    }
    var map = MapFile(scene: city.id, sha: city.sha)
    let center = Polar(engine.construction, city, map, "Endurance").center
    func world(_ p: [Double]) throws -> [Double] {
      guard validPosition(p), p.allSatisfy({ abs($0) <= 384 }) else {
        throw Problem("Coordenadas fuera del terreno.")
      }
      return [p[0] + center[0], p[1] + center[1]]
    }
    var design = MapDesign()
    design.zones = try rings.map { try $0.map(world) }
    design.streets = streets.isEmpty ? nil : streets
    for m in meshes {
      guard let a = engine.assets[m.asset], let bounds = engine.footprints[m.asset] else {
        throw Problem("Falta la malla " + m.asset)
      }
      design.objects.append(Placed(asset:a.id,name:a.name,pos:try world(m.pos),rotation:m.rotation,
        scale:m.scale,elevation:m.elevation,solid:false,footprint:bounds))
    }
    var roots = [String]()
    let points = Dictionary(grouping: city.activePoints("Var2"), by: \.kind)
    for kind in sites.keys.sorted() {
      let positions = sites[kind]!
      guard let markers = points[kind], markers.count >= positions.count else {
        throw Problem("El perfil de edición no tiene suficientes puntos de «" + kind + "».")
      }
      for (marker, pos) in zip(markers, positions) {
        try map.move(marker, to: world(pos))
        roots.append(marker.id)
      }
    }
    for (name, p) in anchors {
      if let a = city.landmarks.first(where: { $0.name == name }) {
        roots.append(a.id)
        if name != "Generador" { design.anchors[a.id] = try world(p) }
      }
    }
    var extra = Extras(name: title, author: author)
    let behavior = dir.appendingPathComponent("behavior.json")
    if FileManager.default.fileExists(atPath:behavior.path) {
      guard let raw=String(data:try readSmall(behavior),encoding:.utf8)
      else { throw Problem("El comportamiento de la ciudad requiere JSON en UTF-8.") }
      try BuildingProfile.checkTargets(raw,scene:"",objects:[],catalog:engine.catalog,types:[])
      try BuildingProfile.validate(raw,scene:"",objects:[])
      extra.behaviors=raw
    }
    var files = [String: Data]()
    for key in CustomGround.sizes.keys {
      files[key] = try Data(contentsOf: dir.appendingPathComponent(key + ".bin"))
    }
    var ground = CustomGround(roots: roots, imported: true, summary:description, info:info, initial: map.moves.mapValues(\.after))
    guard triangles == 0 || ship?.count == 5 else { throw Problem("Falta el anclaje del acorazado.") }
    if let ship, ship.count == 5 {
      let pos = try world(Array(ship.prefix(2)))
      ground.focus = pos
      if triangles > 0 {
        let atlas = LocalAsset(name: "Acorazado · Color", png: true)
        let mesh = LocalAsset(name: "Acorazado de Invernia", png: false, albedo: atlas.id)
        let data = try Data(contentsOf: dir.appendingPathComponent("acorazado.mesh"))
        try AssetCodec.validate(mesh, data)
        guard triangles == data.count / 96 else { throw Problem("Malla incompleta del acorazado.") }
        extra.assets = [atlas, mesh]
        files[atlas.id] = try Data(contentsOf: dir.appendingPathComponent("atlas.png"))
        files[mesh.id] = data
        extra.instances = [
          Placed(asset: mesh.id, name: mesh.name, pos: pos, rotation: ship[2], scale:ship[4], elevation:ship[3],
                 solid: false, footprint: AssetCodec.bounds(data))
        ]
      } else {
        design.objects.append(
          Placed(
            asset: Landship.id, name: "Acorazado", pos: pos, rotation: ship[2], scale:ship[4], elevation:ship[3],
            solid: false, footprint: Landship.bounds))
      }
    }
    extra.customGround = ground
    map.setDesign(design)
    let project = Project(profile: engine.catalog.profile, mods: [id: Mod(version:version)])
    let w = ModWorkspace(
      project: project, active: id, map: map, mode: "Endurance", extras: extra, binaries: files)
    try w.validate(engine)
    return w
  }
}

extension ModWorkspace {
  static func newTerrain(_ title: String, _ source: HeightSource?, _ url: URL?, _ engine: Engine)
    throws -> Self
  {
    let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
    let slug = name.folding(
      options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es")
    )
    .lowercased().replacingOccurrences(of: "[^a-z0-9]+", with: "_", options: .regularExpression)
    .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
    guard !name.isEmpty, name.count <= 64,
      let city = engine.maps.first(where: { $0.id == Valley.base })
    else {
      throw Problem("Escribe un nombre de hasta 64 caracteres.")
    }
    let id =
      "mapa_" + String((slug.isEmpty ? UUID().uuidString.prefix(8).lowercased() : slug).prefix(41))
    var map = MapFile(scene: city.id, sha: city.sha)
    let center = Polar(engine.construction, city, map, "Endurance").center
    var design = MapDesign()
    design.zones = [
      (0..<64).map { i -> [Double] in
        let angle = Double(i) * Double.pi / 32
        return [center[0] + 215 * cos(angle), center[1] + 215 * sin(angle)]
      }
    ]
    map.setDesign(design)
    var extra = Extras(name: name)
    let anchors = Dictionary(grouping:city.landmarks,by: \.name).compactMapValues(\.first)
    if let store = anchors["Almacén"], let spawn = anchors["Llegada"], let generator = anchors["Generador"] {
      design.anchors[store.id] = [center[0]-17.118408, center[1]+8.243791]
      design.anchors[spawn.id] = [center[0], center[1]-118]
      extra.customGround = CustomGround(roots:[store.id,spawn.id,generator.id],imported:false)
      map.setDesign(design)
    } else { throw Problem("Faltan las posiciones iniciales de la ciudad.") }
    if let source {
      let field = HeightField(
        samples: try source.samples(url), span: 500, keepCenter: true, absolute: true)
      extra.brushes = [
        BrushStroke(
          tool: .raise, radius: 1, strength: 10, material: 0, path: [center], field: field)
      ]
    }
    let w = ModWorkspace(
      project: Project(profile: engine.catalog.profile, mods: [id: Mod()]), active: id,
      map: map, mode: "Endurance", extras: extra, binaries: [:])
    try w.validate(engine)
    return w
  }
}

extension Studio {
  func createTerrain() {
    let panel = NSAlert()
    panel.messageText = "Crear terreno"
    panel.informativeText =
      "Crea un proyecto independiente con una malla polar vacía. Podrás dibujar el relieve, colocar objetos y guardar el mapa como .frostmod."
    let title = NSTextField(string: "Mi terreno")
    let shape = NSPopUpButton()
    shape.addItems(withTitles: ["Plano"] + HeightSource.allCases.map(\.rawValue))
    let form = NSStackView(views: [title, shape])
    form.orientation = .vertical
    form.alignment = .leading
    form.frame = NSRect(x: 0, y: 0, width: 300, height: 60)
    title.widthAnchor.constraint(equalToConstant: 300).isActive = true
    shape.widthAnchor.constraint(equalTo: title.widthAnchor).isActive = true
    panel.accessoryView = form
    panel.window.initialFirstResponder = title
    panel.addButton(withTitle: "Crear")
    panel.addButton(withTitle: "Cancelar").keyEquivalent = "\u{1b}"
    guard panel.runModal() == .alertFirstButtonReturn else { return }
    let source = HeightSource(rawValue: shape.titleOfSelectedItem ?? "")
    var file: URL?
    if source == .png {
      let png = NSOpenPanel()
      png.allowedContentTypes = [.png]
      png.message = "Selecciona un PNG cuadrado en escala de grises, sin alfa."
      guard png.runModal() == .OK else { return }
      file = png.url
    }
    do {
      let w = try ModWorkspace.newTerrain(title.stringValue, source, file, engine)
      if presentWorkspace(w) {
        brush.tool = .raise
        painting = true
      }
    } catch { inform(error) }
  }
  func openCustom(_ url: URL) {
    guard !busy else { return }
    busy = true
    let engine = self.engine
    DispatchQueue.global(qos: .userInitiated).async {
      let result = Result { try CityImport.read(url, engine) }
      DispatchQueue.main.async {
        self.busy = false
        do { _ = self.presentWorkspace(try result.get()) } catch { inform(error) }
      }
    }
  }
}

extension Studio {
  func originalPoint(_ marker: Marker) -> [Double] {
    extra.customGround?.initial?[marker.id] ?? marker.pos
  }
  var terrainTextures: [String: Data] {
    var result = extra.textures.compactMapValues { binaries[$0] }
    for key in extra.customGround?.keys ?? [] { result[key] = binaries[key] }
    return result
  }
}

extension CustomGround {
  var start: TerrainViewpoint {
    imported
      ? TerrainViewpoint(turn: -180, zoom: 0.32, z: 62, hour: "12", pitch: 0.84)
      : TerrainViewpoint(turn: -180, zoom: 0.35, hour: "12", pitch: 0.84)
  }
}
