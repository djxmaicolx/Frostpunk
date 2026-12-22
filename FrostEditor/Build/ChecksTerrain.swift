import CoreGraphics
import Foundation
import ImageIO

@main struct ChecksTerrain {
  static func capture(_ name: String, _ pixels: Data) throws {
    guard let path = ProcessInfo.processInfo.environment["FROSTEDITOR_CHECK_DIR"] else { return }
    let dir = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let url = dir.appendingPathComponent(name + ".png")
    let provider = CGDataProvider(data: pixels as CFData)!
    let image = CGImage(
      width: 1512, height: 982, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 6048,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    let destination = CGImageDestinationCreateWithURL(
      url as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    precondition(CGImageDestinationFinalize(destination))
  }
  static func main() throws {
    setbuf(stdout, nil)
    var images = [Data]()
    for height: Float in [0, 0.5] {
      let gpu = try TerrainRenderer(folder: nil, level: height)
      let pixels = try gpu.render(TerrainViewpoint(channel: 1), width: 384, height: 256)
      let hits = stride(from: 0, to: pixels.count, by: 4).filter {
        pixels[$0] == 84 && pixels[$0 + 1] == 148 && pixels[$0 + 2] == 65
      }
      print(gpu.device.name, height, hits.count, hits.first ?? -1)
      precondition(hits.count > 1000 && hits.count < 384 * 256 && hits.first != 0)
      images.append(pixels)
    }
    let changed = zip(images[0], images[1]).filter { $0 != $1 }.count
    print("Bytes distintos", changed)
    precondition(changed > 2000)
    if CommandLine.arguments.count == 3 {
      try checkCities(URL(fileURLWithPath: CommandLine.arguments[1]))
      let gpu = try TerrainRenderer(folder: URL(fileURLWithPath: CommandLine.arguments[1]))
      let dir = URL(fileURLWithPath: CommandLine.arguments[2])
      let stroke = BrushStroke(
        tool: .raise, radius: 14, strength: 4, material: 0, path: [[0, 0], [12, 0]])
      var paint = stroke
      paint.tool = .paint
      paint.material = 6
      let folder = URL(fileURLWithPath: CommandLine.arguments[1])
      let h = try TerrainRenderer(folder: folder, strokes: [stroke], loadScene: false)
      let colored = try TerrainRenderer(folder: folder, strokes: [stroke, paint], loadScene: false)
      let a = try gpu.render(TerrainViewpoint(layers: []))
      let b = try h.render(TerrainViewpoint())
      let c = try colored.render(TerrainViewpoint())
      print(
        "Relieve", zip(a, b).filter { $0 != $1 }.count, "material",
        zip(b, c).filter { $0 != $1 }.count)
      precondition(a != b && b != c)
      let thumb = folder.deletingLastPathComponent().appendingPathComponent(
        "Thumbnails/740303b2.png")
      let png = try Data(contentsOf: thumb)
      let custom = try TerrainRenderer(
        folder: folder, strokes: [stroke, paint], overrides: ["6": png, "22": png], loadScene: false
      )
      let customPass = try custom.render(TerrainViewpoint())
      let pbr1 = try colored.render(TerrainViewpoint(channel: 3))
      let pbr2 = try custom.render(TerrainViewpoint(channel: 3))
      precondition(customPass != c && pbr1 != pbr2)
      print("OK · Matrices de albedo y PBR con PNG")
      var prior: Data?
      for i in 0...3 {
        let bytes = try gpu.render(TerrainViewpoint(channel: i))
        let levels = Set(stride(from: 0, to: bytes.count, by: 4).map { bytes[$0] }).count
        print(i, levels)
        precondition(levels > 64 && prior != bytes)
        try capture(["Inicio", "Color", "Normales", "PBR"][i], bytes)
        prior = bytes
        try bytes.write(to: dir.appendingPathComponent("pass\(i).rgba"))
      }
      precondition(gpu.scene?.instanceCount == 1146)
      let views: [(String, TerrainViewpoint)] = [
        ("Mapa completo", .overview), ("Bahía", .coast), ("Costa", .shore), ("Valle", .valley),
        ("Bosque", .forest), ("Gaviotas", .gulls),
      ]
      for (name, view) in views {
        let bytes = try gpu.render(view)
        if view == .overview {
          // Ventana del valle en la vista cenital. Una niebla saturada aplana esta región.
          var green = Set<UInt8>()
          for y in 365..<550 {
            for x in 530..<750 { green.insert(bytes[(y * 1512 + x) * 4 + 1]) }
          }
          print("Mapa completo · niveles de verde en el valle", green.count)
          precondition(green.count > 40)
        }
        try capture(name, bytes)
      }
      for layer in BuildersLayer.allCases {
        var view = layer == .sea ? TerrainViewpoint.coast : TerrainViewpoint.valley
        if layer == .birds { view = .gulls }
        if layer == .effects { view = .init() }
        view.channel = [.effects, .mist, .shadows].contains(layer) ? 0 : 1
        let full = try gpu.render(view, width: 756, height: 491)
        view.layers.remove(layer)
        let reduced = try gpu.render(view, width: 756, height: 491)
        let diff = zip(full, reduced).filter { $0 != $1 }.count
        print(layer.rawValue, diff)
        precondition(diff > 100)
      }
      for layer in [BuildersLayer.birds, .mist, .effects] {
        var test = layer == .birds ? TerrainViewpoint.gulls : TerrainViewpoint.valley
        if layer == .effects { test = TerrainViewpoint(zoom: 5, x: -93, z: -67.6, height: 1) }
        test.layers.subtract([.birds, .mist, .effects])
        test.layers.insert(layer)
        let before = try gpu.render(test, width: 756, height: 491)
        test.effectTime = 3.147
        let after = try gpu.render(test, width: 756, height: 491)
        let delta = zip(before, after).filter { $0 != $1 }.count
        print("Animación", layer, delta)
        if layer == .effects { try capture("Brasero", gpu.render(test)) }
        precondition(delta > 0)
      }
      var flight = TerrainViewpoint(turn: -46.77214)
      flight.pan(-5000, 3000, 500)
      precondition(flight.x > 1120 && flight.z > 680 && flight.height > 100)
      flight.pan(10000, -6000, -1000)
      precondition(flight.x < -550 && flight.z < -940 && flight.height < 0)
      flight = .gulls
      let start = flight.eyeOffset + SIMD3(flight.x, flight.height, flight.z)
      flight.look(95, -60)
      let end = flight.eyeOffset + SIMD3(flight.x, flight.height, flight.z)
      precondition(abs(start.x - end.x) + abs(start.y - end.y) + abs(start.z - end.z) < 0.001)
      try capture("Vuelo", gpu.render(flight))
      flight.magnify(4)
      precondition(flight.zoom > 6)
      print("OK · Cámara sin topes de posición y giro desde el observador")
      var wave = TerrainViewpoint.coast
      let still = try gpu.render(wave, width: 756, height: 491)
      wave.seconds = 5
      let ripple = try gpu.render(wave, width: 756, height: 491)
      let moving = zip(still, ripple).filter { $0 != $1 }.count
      precondition(moving > 10000)
      print("Bahía a los cinco segundos", moving)
      try capture("Oleaje", gpu.render(wave))
      wave.seconds = 0
      let again = try gpu.render(wave, width: 756, height: 491)
      precondition(still == again)
      wave.seconds = 5
      wave.layers.remove(.sea)
      let dry = try gpu.render(wave, width: 756, height: 491)
      wave.seconds = 0
      let same = try gpu.render(wave, width: 756, height: 491)
      precondition(dry == same)
      print("OK · El oleaje solo cambia el agua")
      var daylight = TerrainViewpoint()
      let morning = try gpu.render(daylight, width: 756, height: 491)
      daylight.climate.sun += 35
      let rotated = try gpu.render(daylight, width: 756, height: 491)
      let sunDelta = zip(morning, rotated).filter { $0 != $1 }.count
      precondition(sunDelta > 10000)
      daylight.climate.sun -= 35
      let restored = try gpu.render(daylight, width: 756, height: 491)
      precondition(restored == morning)
      daylight.climate.fog = 0.25
      let mist = try gpu.render(daylight, width: 756, height: 491)
      precondition(mist != morning)
      print("Sol, caché de sombras y niebla", sunDelta)
      let wood = "55f28dbcfa4f3581954018f55e925eb2"
      let edits = BuildersChanges(
        moves: [wood: Move(before: [0, 0], after: [10, 5])],
        hidden: ["453aae0346c41c8ca94231b2f20b1197"])
      let moved = try TerrainRenderer(folder: folder, changes: edits)
      precondition(moved.scene?.instanceCount == 1145)
      let visible = try gpu.render(TerrainViewpoint(channel: 1))
      let edited = try moved.render(TerrainViewpoint(channel: 1))
      let delta = zip(visible, edited).filter { $0 != $1 }.count
      precondition(delta > 100 && delta < visible.count / 4)
      print("Madera · traslado y ocultación", delta)
      let upper = TerrainViewpoint(channel: 1, layers: [.vegetation])
      let soil = try gpu.render(upper)
      let painted = try TerrainRenderer(folder: folder, strokes: [paint], overrides: ["6": png])
      let test = try painted.render(upper)
      precondition(soil != test)
      print("OK · Pintura en la variante superior")
      try checkEditing(gpu, png)
      let turned = try gpu.render(TerrainViewpoint(turn: 30, zoom: 1.5, channel: 3))
      precondition(turned != prior)
    }
  }

  static func checkResources(_ city: City, _ gpu: TerrainRenderer) {
    let s = gpu.scene!, pick = gpu.selection!
    let size = CGSize(width: pick.texture.width, height: pick.texture.height)
    let active = city.activePoints(s.activeVariant)
    precondition(Set(active.map(\.id)) == Set(city.points.map(\.id)).subtracting(s.excluded))
    var visible = 0
    for p in active {
      precondition(s.layerIndex[p.id] != nil || p.kind == "Madera subterránea")
      if s.layerIndex[p.id] == .detail { precondition(p.kind == "Decoración") }
      if let q = pick.anchor(p.id, size:size) {
        precondition(pick.hit(q,size:size) == p.id)
        visible += 1
      }
    }
    print("Recursos",city.id,s.activeVariant,active.count,"marcadores sobre malla",visible)
  }

  static func checkCities(_ root: URL) throws {
    let resources = root.deletingLastPathComponent()
    let maps = try JSONDecoder().decode([City].self,
      from: Data(contentsOf: resources.appendingPathComponent("Maps.json")))
    precondition(maps.count == 14)
    var count = 0
    for city in maps where city.id != "0d8ed6c5" {
      let folder = root.appendingPathComponent(city.id)
      let variants = try autoreleasepool { () throws -> [String] in
        let gpu = try TerrainRenderer(folder: folder)
        let scene = gpu.scene!, p = gpu.profile!, ground = gpu.ground!
        precondition(p.sha == city.sha && !p.upper && scene.water == nil && scene.snow != nil)
        var v = TerrainViewpoint(hour: p.initial)
        v.calibrate(p)
        let bytes = try gpu.render(v)
        let levels = Set(stride(from: 1, to: bytes.count, by: 16).map { bytes[$0] })
        print("Metal", city.name("Endurance"), scene.activeVariant, scene.instanceCount, levels.count)
        precondition(levels.count > 40 && scene.instanceCount > 100)
        try capture(city.name("Endurance"), bytes)
        checkResources(city,gpu)
        var weather = v
        let still = try gpu.render(weather,width:756,height:491)
        weather.climate.snow = 1
        let flakes = try gpu.render(weather,width:756,height:491)
        weather.effectTime = 1.31
        let gust = try gpu.render(weather,width:756,height:491)
        precondition(flakes != still && gust != flakes)
        weather.layers.remove(.effects)
        let off = try gpu.render(weather,width:756,height:491)
        precondition(gust != off)
        if city.id == "13c36b98" {
          for (i,pile) in city.points.filter({$0.kind=="Acero"}).enumerated() {
            var close = v
            close.zoom = 2
            close.x = Float(pile.pos[0])-p.camera[5]
            close.z = Float(pile.pos[1])-p.camera[6]
            let image = try gpu.render(close)
            try capture("Acero "+String(i+1),image)
            print("Acero",pile.pos,gpu.selection!.anchor(pile.id,size:MetalViewport.reference) as Any)
            precondition(gpu.selection!.anchor(pile.id,size:MetalViewport.reference) != nil)
            checkResources(city,gpu)
          }
          let pile=city.points.first{$0.kind=="Acero"}!
          let change=BuildersChanges(moves:[pile.id:Move(before:pile.pos,after:[40,30])])
          try gpu.updateSnow(change)
          precondition(gpu.ground!.bytes != ground.bytes)
          try gpu.updateSnow(.init())
          precondition(gpu.ground!.bytes == ground.bytes)
          var snowing=v
          snowing.climate.snow=1
          snowing.effectTime=1.31
          try capture("Nevada",gpu.render(snowing))
          _ = try gpu.render(v)
        }
        let loc = [Double(p.camera[5])+18,Double(p.camera[6])+24]
        let size = CGSize(width: 1512,height: 982)
        let cam = gpu.selection!.camera
        let q = cam.screen(loc,height:ground.height(loc),size:size)!
        let hit = ground.intersection(cam,q,size:size)!
        precondition(hypot(hit[0]-loc[0], hit[1]-loc[1])<0.015)
        let marker = city.points.first { scene.layerIndex[$0.id] != nil }!
        let shift = Move(before:marker.pos,after:loc)
        try scene.update(.init(moves:[marker.id:shift]),.init(),ground)
        precondition(scene.roots.contains(marker.id))
        try scene.update(.init(hidden:[marker.id]),.init(),ground)
        precondition(!scene.roots.contains(marker.id))
        var previous = Data()
        for hour in ["00","04","07","12","18"] {
          v.hour = hour
          let preview = try gpu.render(v,width:648,height:276)
          precondition(preview != previous)
          previous = preview
        }
        let object = Placed(asset:"740303b2",name:"Carpa",pos:loc,footprint:[-2,-2,2,2])
        try scene.update(.init(),MetalDesign(objects:[object]),ground)
        v.pitch=1
        v.x=18
        v.z=24
        v.zoom=2
        let panel=CGSize(width:900,height:410)
        for channel in 1...3 {
          v.channel=channel
          let output=try gpu.render(v,width:900,height:410)
          precondition(previous != output)
          previous=output
        }
        let pick=gpu.selection!
        let center=pick.camera.screen(loc,height:ground.height(loc),size:panel)!
        let selected = (-12...12).contains { j in
          pick.hit(CGPoint(x:center.x+CGFloat(j),y:center.y),size:panel)==object.id
        }
        precondition(selected)
        let raise=BrushStroke(tool:.raise,radius:3,strength:1,material:0,path:[loc,[loc[0]+8,loc[1]+13]])
        let paint=BrushStroke(tool:.paint,radius:4,strength:1,material:15,path:[loc])
        let edited=try TerrainRenderer(folder:folder,strokes:[raise,paint],loadScene:false)
        precondition(abs(edited.ground!.height(loc)-ground.height(loc)-1)<0.02)
        let unpainted=[loc[0],loc[1]+13]
        precondition(abs(edited.ground!.height(unpainted)-ground.height(unpainted))<0.02)
        let profile=try JSONDecoder().decode(BuildersProfile.self,
          from:Data(contentsOf:folder.appendingPathComponent("Scene/scene.json")))
        return profile.variants!.filter { $0 != scene.activeVariant }
      }
      count += 1
      for name in variants {
        try autoreleasepool {
          let gpu = try TerrainRenderer(folder: folder, changes: BuildersChanges(variant:name))
          let scene=gpu.scene!
          precondition(scene.activeVariant==name && scene.instanceCount>100)
          let b=try gpu.render(.init(),width:512,height:320)
          checkResources(city,gpu)
          precondition(Set(stride(from:1,to:b.count,by:16).map{b[$0]}).count>30)
          count += 1
        }
      }
    }
    print("OK · 13 mapas de invierno y",count,"variantes en GPU")
  }

  static func checkEditing(_ gpu: TerrainRenderer, _ png: Data) throws {
    let scene = gpu.scene!
    let ground = gpu.ground!
    let size = CGSize(width: 1512, height: 982)
    let start = TerrainViewpoint()
    let base = MetalProjection(start, gpu.profile)
    for panel in [CGSize(width: 1243, height: 545), CGSize(width: 800, height: 800),
                  CGSize(width: 2400, height: 500)] {
      let output = MetalViewport(fitting: panel)
      let bytes = try gpu.render(start, width: output.width, height: output.height)
      let camera = gpu.selection!.camera
      precondition(bytes.count == output.width * output.height * 4)
      precondition(abs(Double(output.width) / Double(output.height) - panel.width / panel.height) < 0.005)
      for p in [[0.0, 0.0], [55.0, 10.0], [-32.0, 15.0]] {
        let q = base.screen(p, height: 0, size: size)!
        let r = camera.screen(p, height: 0, size: panel)!
        let scale = MetalViewport.scale(in: panel)
        precondition(abs(r.x - panel.width / 2 - (q.x - size.width / 2) * scale) < 0.5)
        precondition(abs(r.y - panel.height / 2 - (q.y - size.height / 2) * scale) < 0.5)
      }
      for side in [0.05, 0.95] {
        let sample = CGPoint(x: panel.width * side, y: panel.height / 2)
        let pos = camera.plane(sample, height: 0, size: panel)!
        let point = camera.screen(pos, height: 0, size: panel)!
        precondition(hypot(point.x - sample.x, point.y - sample.y) < 0.01)
        let x = Int(Double(output.width) * side)
        let levels = Set((0..<output.height).map { bytes[($0 * output.width + x) * 4 + 1] })
        print("Borde", side, panel, "niveles de verde", levels.count)
        precondition(levels.count > 10)
      }
    }
    for view in [
      TerrainViewpoint(), .valley, .overview, TerrainViewpoint(turn: 162, zoom: 2, pitch: 1),
    ] {
      let camera = MetalProjection(view, gpu.profile)
      let p = [55.0, 10.0]
      let q = camera.screen(p, height: ground.height(p), size: size)!
      print("Proyección", view.zoom, q, ground.intersection(camera, q, size: size) as Any)
      let hit = ground.intersection(camera, q, size: size)!
      precondition(hypot(hit[0] - p[0], hit[1] - p[1]) < 0.005)
    }
    for id in ["2244bb4a", "84df9eef", "dec82048"] {
      let file = scene.assets.root.appendingPathComponent("Models/" + id + ".json")
      let mesh = try MetalAtlas.Mesh.readModel(Data(contentsOf: file))
      precondition(mesh.uv.withUnsafeBytes { $0.bindMemory(to: Float16.self).allSatisfy { $0.isFinite } })
    }
    let models = scene.assets.catalog.values.filter { !$0.parts.isEmpty }.map {
      Placed(asset: $0.id, name: $0.name, pos: [70, 0], footprint: [-1, -1, 1, 1])
    }
    let all = try scene.assets.instances(MetalDesign(objects: models), ground)
    print("Catálogo", models.count, "modelos", all.count, "piezas")
    precondition(all.count == scene.assets.catalog.values.reduce(0) { $0 + $1.parts.count })
    let folder = scene.assets.root
    let cards = try JSONDecoder().decode([String:BuildingSource].self, from:Data(contentsOf:folder.appendingPathComponent("BuildingCards.json")))
    var sources = cards.mapValues(\.models)
    let finished=folder.appendingPathComponent("TrialFinished.json")
    if FileManager.default.fileExists(atPath:finished.path) {
      let replacements = try JSONDecoder().decode([String:[AssetPart]].self,from:Data(contentsOf:finished))
      precondition(replacements.count==13)
      sources.merge(replacements){_,b in b}
    }
    var composed = MetalDesign()
    for (key,parts) in sources {
      var draft = Placed(asset:parts[0].key,name:key,pos:[7,23],footprint:[-1,-1,1,1])
      draft.rotation = 32
      composed.objects.append(draft)
      composed.composition[draft.id] = parts
      composed.referenceY[draft.id] = -3.25
    }
    let built = try scene.assets.instances(composed,ground)
    let grouped = Dictionary(grouping:built,by:{$0.id})
    precondition(grouped.count==sources.count)
    for o in composed.objects {
      let parts = sources[o.name]!
      precondition(grouped[o.id]!.count==parts.count)
      for (part,instance) in zip(parts,grouped[o.id]!) {
        let p=o.world(part.matrix[9],part.matrix[11])
        let world=instance.model.columns.3
        precondition(abs(Double(world.x)-p[0])<0.0001 && abs(Double(world.z)-p[1])<0.0001)
        precondition(abs(Double(world.y)+3.25-part.matrix[10])<0.0001)
      }
    }
    print("OK · Metal por plantilla",grouped.count,"destinos",built.count,"piezas con posición, altura y giro")
    let atlas = try scene.assets.atlas()
    precondition(atlas.maps.count == 6)
    for map in atlas.maps {
      precondition(map.views?.count == 3)
      for (i, encoded) in [map.photo, map.frame, map.detail].enumerated() {
        precondition(map.views?[i].cam.count == 8)
        if encoded != nil || ProcessInfo.processInfo.environment["FROSTEDITOR_EXPECT_REFS"] == "1" {
          precondition(map.image(i)?.isEmpty == false)
        }
      }
    }
    let view = TerrainViewpoint(turn: -46.77214, zoom: 3, x: 55, z: 22, pitch: 1)
    let camera = MetalProjection(view, gpu.profile)
    let p = [55.0, 22.0]
    let q = camera.screen(p, height: ground.height(p), size: size)!
    let before = try gpu.render(view)
    let o = Placed(asset: "740303b2", name: "Carpa", pos: p, footprint: [-2, -2, 2, 2])
    try scene.update(.init(), MetalDesign(objects: [o]), ground)
    let after = try gpu.render(view)
    precondition(before != after)
    try capture("Carpa", after)
    var hits = 0
    for i in stride(from: 600, to: 900, by: 4) {
      for j in stride(from: 350, to: 650, by: 4) {
        if gpu.selection!.hit(CGPoint(x: i, y: j), size: size) == o.id { hits += 1 }
      }
    }
    print("Muestras visibles de carpa", hits)
    precondition(hits > 100)
    let house = Placed(asset:"86688d49",name:"Casa",pos:p,footprint:o.footprint)
    try scene.update(.init(),MetalDesign(objects:[house]),ground)
    let houseImage = try gpu.render(view)
    precondition(houseImage != before && houseImage != after)
    var selected = 0
    for i in stride(from:600,to:900,by:4) {
      for j in stride(from:350,to:650,by:4) {
        if gpu.selection!.hit(CGPoint(x:i,y:j),size:size) == house.id { selected += 1 }
      }
    }
    precondition(selected > 100)
    print("Muestras visibles de Casa", selected)
    let tex = LocalAsset(name: "Albedo", png: true)
    let mesh = LocalAsset(name: "Prueba", png: false, albedo: tex.id, pbr: tex.id)
    let data: [Float] = [-5, 1, -5, 0, 1, 0, 0, 0, 0, 1, 5, 0, 1, 0, 0, 1, 5, 1, -5, 0, 1, 0, 1, 0]
    let imported = Placed(asset: mesh.id, name: mesh.name, pos: p, footprint: o.footprint)
    let design = MetalDesign(
      objects: [imported], aligned: [imported.id], local: [mesh, tex],
      files: [mesh.id: data.withUnsafeBytes { Data($0) }, tex.id: png])
    try scene.update(.init(), design, ground)
    let custom = try gpu.render(view)
    precondition(custom != before && gpu.selection!.hit(q, size: size) == imported.id)
    try scene.update(.init(), .init(), ground)
    for hour in ["00", "04", "12", "18", "07"] {
      var light = view
      light.hour = hour
      let image = try gpu.render(light)
      precondition((image == before) == (hour == "07"))
    }
    print("OK · Proyección, selección por malla, importación, cinco perfiles y restauración")
  }
}
