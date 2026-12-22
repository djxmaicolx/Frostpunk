import Foundation

@main struct ChecksWorkspace {
  static func main() throws {
    let engine = try Engine(URL(fileURLWithPath: CommandLine.arguments[1]))
    let base = FileManager.default.temporaryDirectory.appendingPathComponent(
      UUID().uuidString + ".frostmod")
    defer { try? FileManager.default.removeItem(at: base) }
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:tmp,withIntermediateDirectories:false)
    defer { try? FileManager.default.removeItem(at:tmp) }
    let library = ProjectLibrary(resources:tmp.appendingPathComponent("Datos-test/Resources"))
    let empty = try library.scan()
    precondition(empty.isEmpty)
    var p = Project(profile: engine.catalog.profile)
    p.mods["base"] = Mod()
    p.mods["mi_mod"]!.dependencies = [Dependency(id: "base", version: ">=1.0.0")]
    let c = engine.maps.first { $0.id == "0d8ed6c5" }!
    var f = MapFile(scene: c.id, sha: c.sha)
    try f.move(c.points[0], to: [2, 3])
    var x = Extras(name: "Ciudad", author: "Autor")
    x.brushes = [
      BrushStroke(tool: .block, radius: 2, strength: 1, material: 0, path: [[0, 0], [10, 10]])
    ]
    precondition(x.mask(at: [5, 5]) == false && x.mask(at: [12, 12]) == nil)
    let asset = LocalAsset(name: "modelo", png: false)
    let png = LocalAsset(name: "textura", png: true)
    let mesh = Data(count: 96)
    let image = try Data(
      contentsOf: engine.folder.appendingPathComponent("Thumbnails/740303b2.png"))
    x.assets = [asset, png]
    x.assets[0].albedo = png.id
    x.textures["5"] = png.id
    x.rows = [
      TableRow(kind: .event, key: "entrada", text: ["es": "Llegada", "en": "Arrival"]),
      TableRow(kind: .law, key: "turnos"),
    ]
    x.rows[0].next = x.rows[1].id
    let binaries = [asset.id: mesh, png.id: image]
    try x.validate(c, binaries, strict: true)
    let testProject = ModWorkspace(project:p,active:"mi_mod",map:f,mode:"Builders",extras:x,binaries:binaries)
    let outside = tmp.appendingPathComponent("Fuera.frostmod")
    _ = try testProject.save(outside,engine,previous:nil)
    try FileManager.default.createSymbolicLink(at:library.folder.appendingPathComponent("Enlace.frostmod"),withDestinationURL:outside)
    let before = try library.scan()
    precondition(before.isEmpty)
    let inside = library.folder.appendingPathComponent("Dentro.frostmod")
    try FileManager.default.moveItem(at:outside,to:inside)
    let found = try library.scan()
    precondition(found.count == 1 && found[0].name == "Ciudad" && found[0].hasMap)
    precondition(ProjectLibrary.destination(in:library.folder,id:"Dentro").lastPathComponent == "Dentro (2).frostmod")
    let reopened = try ModWorkspace.open(found[0].url,engine)
    precondition(reopened.0.map == f)
    try FileManager.default.moveItem(at:inside,to:outside)
    let after = try library.scan()
    precondition(after.isEmpty)
    print("OK · Proyectos, alta, apertura, retirada y exclusión de enlaces")
    var custom = Placed(asset:asset.id,name:"Mi casa",pos:[55,0],footprint:[-5,-5,5,5],
                        role:ObjectRole(kind:.housing,template:ObjectRole.house))
    let grid = Polar(engine.construction,c,f,"Builders")
    custom = try grid.snap(custom,turn:0,search:true)
    precondition(custom.polar?.depth == 2 && custom.asset == asset.id)
    var extra = x
    extra.instances = [custom]
    let pile = Placed(asset:"740303b2",name:"Suministros",pos:[110,0],amount:75,
                      footprint:[-1,-1,1,1],role:ObjectRole(kind:.resource,template:"Steel"))
    precondition(pile.lot(engine.construction.lots) == nil)
    var scene = f
    scene.setDesign(MapDesign(objects:[pile]))
    let mixed = ModWorkspace(project:p,active:"mi_mod",map:scene,mode:"Builders",extras:extra,binaries:binaries)
    _ = try mixed.save(inside,engine,previous:nil)
    let copy = try ModWorkspace.open(inside,engine).0
    precondition(copy.map.layout.objects == [pile] && copy.extras.instances == [custom])
    var invalid = pile
    invalid.role = ObjectRole(kind:.resource,template:"invalid")
    precondition((try? invalid.validateRole(engine)) == nil)
    invalid.role = ObjectRole(kind:.building,template:ObjectRole.house)
    precondition((try? invalid.validateRole(engine)) == nil)
    invalid.role = ObjectRole(kind:.generator)
    invalid.amount = 1
    try invalid.validateRole(engine)
    invalid.role = nil
    precondition(invalid.lot(engine.construction.lots) != nil)
    print("OK · Casa importada, ajuste, cambio de función, cantidad, reapertura y rechazo")
    var snowy = x
    snowy.assets[0].snow = SnowSettings()
    try snowy.validate(c,binaries,strict:true)
    snowy.assets[0].snow?.depth = 16
    precondition((try? snowy.validate(c,binaries,strict:true)) == nil)
    snowy = x
    snowy.assets[1].snow = SnowSettings()
    precondition((try? snowy.validate(c,binaries,strict:true)) == nil)
    var broken = x
    broken.rows[0].next = "missing"
    do {
      try broken.validate(c, binaries, strict: true)
      fatalError("Se esperaba un enlace roto")
    } catch {}
    broken = x
    broken.textures["5"] = asset.id
    do {
      try broken.validate(c, binaries, strict: true)
      fatalError("Se esperaba una textura ausente")
    } catch {}
    for city in engine.maps {
      let point=city.points[0]
      var design=MapFile(scene:city.id,sha:city.sha)
      try design.move(point,to:[point.pos[0]+1.5,point.pos[1]-2])
      for resource in city.points where resource.kind == "Acero" || resource.kind == "Madera subterránea" {
        try design.move(resource,to:[resource.pos[0]+1,resource.pos[1]])
      }
      try city.checkFramework(design)
      var extras=x
      extras.brushes.append(BrushStroke(tool:.raise,radius:3,strength:1,material:0,path:[point.pos]))
      extras.brushes.append(BrushStroke(tool:.paint,radius:2,strength:1,material:15,path:[point.pos]))
      extras.textures["31"]=png.id
      extras.climate.fog=0.25
      extras.climate.snow=0.7
      extras.climate.smoke=0.2
      if city.preset == nil {
        let grid=Polar(engine.construction,city,design,"Builders")
        let plan=grid.trace(grid.point(grid.radius(0),100),grid.point(grid.radius(2),100),arc:false)!
        design.setDesign(MapDesign(streets:[plan],rules:InitialRules(scenario:"custom",mode:"Builders")))
      }
      let file=base.deletingLastPathComponent().appendingPathComponent(UUID().uuidString+".frostmod")
      defer { try? FileManager.default.removeItem(at:file) }
      let w=ModWorkspace(project:p,active:"mi_mod",map:design,mode:"Builders",extras:extras,binaries:binaries)
      _=try w.save(file,engine,previous:nil)
      let (saved,_)=try ModWorkspace.open(file,engine)
      precondition(saved.map==design && saved.extras==extras && saved.binaries==binaries)
    }
    print("OK · 14 proyectos con relieve, materiales, clima, traslados y activos")
    let w = ModWorkspace(
      project: p, active: "mi_mod", map: f, mode: "Builders", extras: x, binaries: binaries)
    precondition(w.order == ["base", "mi_mod"])
    let stamp = try w.save(base, engine, previous: nil)
    let result = try ModWorkspace.open(base, engine)
    precondition(result.1 == stamp && result.0.map == f && result.0.extras == x)
    _ = try w.save(base, engine, previous: stamp)
    func reject(_ action: () throws -> Void) {
      do {
        try action()
        fatalError("Aceptado")
      } catch {}
    }
    reject { _ = try w.save(base, engine, previous: "obsoleto") }
    let file = base.appendingPathComponent("Overrides/Editor.json")
    try Data("{}".utf8).write(to: file)
    reject { _ = try ModWorkspace.open(base, engine) }
    reject { _ = try w.save(base, engine, previous: stamp) }
    try FileManager.default.removeItem(at: file)
    try FileManager.default.createSymbolicLink(at: file, withDestinationURL: base)
    reject { _ = try ModWorkspace.open(base, engine) }
    print("OK · Proyecto, capas, orden, máscara, guardado, integridad y enlaces")
    // Muestras constantes de 12 × 8. El alfa 41 detecta premultiplicación accidental.
    let samples = [
      "raw":Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAwAAAAICAYAAADN5B7xAAAAGklEQVR4nGOMrvivyUACYCJFMQiMamAgAgAAEWECCwXk8VsAAAAASUVORK5CYII=")!,
      "rgb":Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAwAAAAICAIAAABChommAAAAFUlEQVR4nGOMrvjPQAgwEVQx7BUBACEOAeJpjKnjAAAAAElFTkSuQmCC")!
    ]
    var local = LocalAsset(name:"BC3",png:false,pbr:"raw",packedPBR:true)
    let packed = try MaterialMap.make(local,samples)!
    precondition(packed.pixels.allSatisfy { $0 == SIMD4(91,120,255,41) })
    let dds = packed.dds()
    precondition(dds.count == 87536 && dds[28] == 9 && dds[128] == 41 && dds[129] == 41)
    local.pbr = "rgb"
    reject { _ = try MaterialMap.make(local,samples) }
    local.packedPBR = false
    let flat = try MaterialMap.make(local,samples)!
    precondition(flat.pixels[0] == SIMD4(120,128,255,128))
    local.pbr = ""
    local.normal = "rgb"
    let gl = try MaterialMap.make(local,samples)!.pixels[0]
    local.invertY = true
    let dx = try MaterialMap.make(local,samples)!.pixels[0]
    precondition(gl.x == 191 && gl.z == 25 && gl.w == dx.w && gl.y < 128 && gl.y + dx.y == 255)
    local.normal = "missing"
    reject { _ = try MaterialMap.make(local,samples) }
    var mip = MaterialMap(width:2,height:1)
    mip.pixels = [SIMD4(10,128,20,255),SIMD4(30,128,60,128)]
    let pixel = mip.smaller().pixels[0]
    precondition(pixel.x == 20 && pixel.z == 40 && (217...219).contains(pixel.w))
    print("OK · _NOR lineal, BC3, PBR, OpenGL, DirectX, renormalización y rechazos")
  }
}
