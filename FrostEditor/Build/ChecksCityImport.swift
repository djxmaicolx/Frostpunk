import SwiftUI

@main @MainActor struct ChecksCityImport {
  static func main() {
    do { try check() } catch {
      print(error.localizedDescription)
      exit(1)
    }
  }
  static func check() throws {
    setbuf(stdout, nil)
    let app = NSApplication.shared
    app.appearance = NSAppearance(named: .darkAqua)
    let out = URL(fileURLWithPath: CommandLine.arguments[1])
    let dir = URL(fileURLWithPath: CommandLine.arguments[2])
    let engine = try Engine(EditorRuntime.cache)
    let studio = Studio(engine)
    guard let reference = ProcessInfo.processInfo.environment["FROST_IMPORT_FIXTURES"] else {
      throw Problem("Set FROST_IMPORT_FIXTURES to the local import test directory.")
    }
    let recovery = URL(fileURLWithPath: reference)
    let zip = CommandLine.arguments.count > 3 ? URL(fileURLWithPath: CommandLine.arguments[3])
      : recovery.appendingPathComponent("Liquid/paso_del_acorazado.zip")
    let current = try ModWorkspace.open(dir.appendingPathComponent("Acorazado.frostmod"), engine).0
    precondition(current.extras.instances.count == 1)
    let original = try ModWorkspace.open(recovery.appendingPathComponent("Invernia 06.frostmod"), engine)
      .0
    precondition(original.extras.instances.count == 9)
    let png = out.appendingPathComponent("Alturas.png")
    let gray = CGImage(width:2,height:2,bitsPerComponent:8,bitsPerPixel:8,bytesPerRow:2,
      space:CGColorSpaceCreateDeviceGray(),bitmapInfo:[],provider:CGDataProvider(data:Data([0,255,255,0]) as CFData)!,
      decode:nil,shouldInterpolate:false,intent:.defaultIntent)!
    let dst = CGImageDestinationCreateWithURL(png as CFURL,"public.png" as CFString,1,nil)!
    CGImageDestinationAddImage(dst,gray,nil)
    precondition(CGImageDestinationFinalize(dst))
    for source: HeightSource? in [nil, .ridge, .plateau, .basin, .png] {
      let w = try ModWorkspace.newTerrain("Prueba de edición", source, png, engine)
      let file = out.appendingPathComponent((source?.rawValue ?? "Plano") + ".frostmod")
      _ = try w.save(file, engine, previous: nil)
      let copy = try ModWorkspace.open(file, engine).0
      precondition(copy.extras == w.extras && copy.map == w.map)
      print(file.lastPathComponent, copy.active)
    }
    let raw = try CityImport.read(zip, engine)
    let rawFile = out.appendingPathComponent("Importado.frostmod")
    _ = try raw.save(rawFile, engine, previous: nil)
    let again = try ModWorkspace.open(rawFile, engine).0
    precondition(again.binaries == raw.binaries && again.map == raw.map)
    precondition(raw.extras.instances.count == 1 && raw.map.moves.count == 367)
    precondition(raw.extras.assets.filter { !$0.png }.count == 1)
    precondition(raw.binaries[raw.extras.instances[0].asset]?.count == 209831 * 96)
    print("ZIP", raw.extras.instances.count, raw.map.moves.count)
    // El proyecto PBR de 0.30.0 tiene seis mallas comunes y tres poses excluyentes.
    // Unir las siete visibles solo cuando comparten transformación y material.
    func assembled(_ angle: String) throws -> ModWorkspace {
      let parts = original.extras.instances.filter {
        !$0.name.contains("Caldera") || $0.name.hasSuffix(" " + angle + "°")
      }
      precondition(parts.count == 7)
      var ship = parts[0]
      var extra = original.extras
      var mesh = extra.assets.first { $0.id == ship.asset }!
      var files = original.binaries
      var bytes = Data()
      for part in parts {
        guard part.pos == ship.pos, part.rotation == ship.rotation, part.scale == ship.scale,
              part.elevation == ship.elevation, let data = files[part.asset],
              extra.assets.first(where: { $0.id == part.asset })?.maps == mesh.maps
        else { throw Problem("Las piezas no comparten origen o material.") }
        bytes.append(data)
      }
      precondition(bytes.count == 209831 * 96)
      for a in extra.assets where !a.png { files.removeValue(forKey: a.id) }
      ship.name = "Acorazado de Invernia"
      ship.footprint = AssetCodec.bounds(bytes)
      mesh.name = ship.name
      extra.instances = [ship]
      extra.assets = extra.assets.filter(\.png) + [mesh]
      files[mesh.id] = bytes
      let result = ModWorkspace(project: original.project, active: original.active, map: original.map,
        mode: original.mode, extras: extra, binaries: files)
      try result.validate(engine, strict: true)
      return result
    }
    let w = try assembled("90")
    precondition(current.binaries == w.binaries && current.map == w.map && current.extras == w.extras)
    let target = out.appendingPathComponent("Acorazado.frostmod")
    _ = try w.save(target, engine, previous: nil)
    try studio.loadWorkspace(target)
    precondition(studio.section == .map && !studio.dirty && studio.extra == w.extras)
    precondition(studio.activePoints.count == 367 && studio.allObjects.count == 1 && studio.extra.assets.filter { !$0.png }.count == 1)
    precondition(
      studio.allObjects.allSatisfy {
        $0.pos == w.extras.customGround?.focus && $0.rotation == -90 && $0.scale == 1
      })
    precondition(studio.binaries == w.binaries && studio.maps.now == w.map)
    try studio.work.validate(engine, strict: true)
    let art = GameInterface(folder: EditorRuntime.cache)
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1350, height: 840), styleMask: .borderless,
      backing: .buffered, defer: false)
    window.setFrameOrigin(NSPoint(x: -3000, y: -3000))
    window.isReleasedWhenClosed = false
    let host = NSHostingView(rootView: Workspace(s: studio, art: art))
    window.contentView = host
    window.orderBack(nil)
    func snapshot(_ name: String) throws {
      RunLoop.main.run(until: Date().addingTimeInterval(10))
      host.layoutSubtreeIfNeeded()
      let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
      host.cacheDisplay(in: host.bounds, to: bitmap)
      try bitmap.representation(using: .png, properties: [:])!.write(
        to: out.appendingPathComponent(name + ".png"))
    }
    studio.tool = .assets
    try snapshot("Mapa")
    window.contentView = nil
    window.close()
    let path = engine.folder.appendingPathComponent("Terrain/" + w.map.scene)
    let edits = MapScreen(s: studio).metalChanges
    let gpu = try TerrainRenderer(folder: path, overrides: studio.terrainTextures, changes: edits)
    guard let ground = gpu.ground, let scene = gpu.scene else { throw Problem("Falta Metal.") }
    precondition(ground.bytes == w.binaries["height"] && ground.profile.model[0] == 12)
    var design = MetalDesign(
      objects: studio.allObjects.filter(\.enabled), local: w.extras.assets, files: w.binaries)
    try scene.update(edits, design, ground)
    print(
      "Altura", ground.height(studio.grid.center), "Raíces", Set(scene.roots).count, "Centro",
      studio.grid.center)
    let pos = w.extras.customGround!.focus!
    var camera = TerrainViewpoint(
      turn: 42, zoom: 1.28, x: Float(pos[0]) - ground.profile.camera[5],
      z: Float(pos[1]) - ground.profile.camera[6], height: 5, hour: "12", pitch: 0.52)
    camera.calibrate(ground.profile)
    var views = Set<String>()
    for angle in ["90", "45", "0", "ZIP"] {
      let pose = try angle == "ZIP" ? raw : assembled(angle)
      design = MetalDesign(objects: pose.extras.instances, local: pose.extras.assets, files: pose.binaries)
      try scene.update(edits, design, ground)
      let pixels = try gpu.render(camera)
      precondition(design.objects.count == 1 && views.insert(digest(pixels)).inserted)
      let size = CGSize(width: 1512, height: 982)
      var hits = 0
      for x in stride(from: 0, to: 1512, by: 6) {
        for y in stride(from: 0, to: 982, by: 6) {
          if gpu.selection!.hit(CGPoint(x:x,y:y),size:size) == design.objects[0].id { hits += 1 }
        }
      }
      print("Selección", angle, hits)
      precondition(hits > 100)
      let image = CGImage(
        width: 1512, height: 982, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 6048,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
        provider: CGDataProvider(data: pixels as CFData)!, decode: nil, shouldInterpolate: false,
        intent: .defaultIntent)!
      let dest = CGImageDestinationCreateWithURL(
        out.appendingPathComponent(angle + ".png") as CFURL, "public.png" as CFString, 1, nil)!
      CGImageDestinationAddImage(dest, image, nil)
      precondition(CGImageDestinationFinalize(dest))
    }
    try studio.loadWorkspace(out.appendingPathComponent("Plano.frostmod"))
    precondition(studio.activePoints.isEmpty && studio.allObjects.isEmpty)
    let blank = MapScreen(s: studio).metalChanges
    let flat = try TerrainRenderer(folder: path, changes: blank)
    precondition(flat.ground!.bytes.allSatisfy { $0 == 0 } && flat.scene!.roots.isEmpty)
    _ = try flat.render(.init())
    studio.appendStroke(
      BrushStroke(tool: .raise, radius: 12, strength: 4, material: 0, path: [studio.grid.center]))
    let changed = out.appendingPathComponent("Editado.frostmod")
    _ = try studio.work.save(changed, engine, previous: nil)
    let saved = try ModWorkspace.open(changed, engine).0
    let raised = try TerrainRenderer(
      folder: path, strokes: saved.extras.brushes, changes: blank, loadScene: false)
    precondition(raised.ground!.height(studio.grid.center) > 3)
    print("OK · Creación, importación, guardado, reapertura y Metal")
  }
}
