import Foundation

// Inventario para el compilador de Liquid. Las posiciones son relativas al generador.
struct CityPlan: Encodable {
  struct Mesh: Codable {
    let asset: String
    let pos: [Double]
    let rotation, scale, elevation: Double
  }
  let id, title, description, info: String
  let rings: [[[Double]]]
  let streets: [StreetPlan]
  let wide: Bool
  var sites = [String:[[Double]]]()
  var meshes = [Mesh]()
  var resources = [String:[Mesh]]()
  var animated = false
  var shipTransform: [Double]?

  static let kinds = ["Carbón":"Coal","Madera":"Wood","Acero":"Steel","Núcleos de vapor":"Core",
    "Árboles":"Trees","Veta de carbón":"CoalMine","Mineral de hierro":"IronMine","Madera subterránea":"Drill"]
  static let invernia = [
    "5e7070ad3c64463645839ea109f7089b23abf69c50a940935d49e076446b1978",
    "a438e82b3d2e202eed78d90fb9c2430c061ab8b17c3ba183f3fe57c473f9c548"
  ]

  init(_ work: ModWorkspace, _ engine: Engine) throws {
    try work.validate(engine, strict: true)
    let extra = work.extras, design = work.map.layout
    guard extra.definitions.isEmpty else { throw Problem("Exporta los tipos nuevos separados de FrostCity.") }
    if let raw = extra.behaviors {
      try BuildingProfile.checkTargets(raw,scene:"",objects:[],catalog:engine.catalog,types:[])
      try BuildingProfile.validate(raw,scene:"",objects:[])
    }
    guard let ground = extra.customGround, let city = engine.maps.first(where: { $0.id == Valley.base }),
      let center = engine.construction.grids[city.id]?.nets["normal"]?.center,
      work.mode == "Endurance", design.rules == nil || design.rules == InitialRules(scenario:"custom",mode:"Endurance")
    else { throw Problem("FrostCity requiere Infinito → Resistencia y las reglas iniciales de ese modo.") }
    guard work.project.mods.count == 1, work.project.mods[work.active]?.changes.isEmpty == true,
      work.project.mods[work.active]?.dependencies.isEmpty == true, !extra.includesMenu, extra.trees == nil
    else { throw Problem("Exporta la ciudad por separado de otros mods, menús, leyes y cambios de jugabilidad.") }
    guard work.active.range(of:"^[a-z][a-z0-9_]{0,45}$",options:.regularExpression) != nil,
          !["con","nul","aux","prn"].contains(work.active),
          work.active.range(of:"^(com|lpt)[1-9]$",options:.regularExpression) == nil
    else { throw Problem("Usa un identificador de hasta 46 caracteres válido en macOS y Windows.") }
    id = work.active
    title = extra.name.isEmpty ? work.active : extra.name
    let pass = work.active == "paso_del_acorazado"
    description = ground.summary?.isEmpty == false ? ground.summary! :
      (pass ? "Dos cordilleras encauzan el viento. Al norte, un acorazado se ha detenido en la nieve. Sus orugas marcan la ruta hasta el generador." : "Ciudad independiente de Infinito.")
    info = ground.info?.isEmpty == false ? ground.info! :
      (pass ? "Bosques al pie de las laderas. Carbón al oeste y hierro al este." :
        "Resistencia · " + (extra.author.isEmpty ? "FrostEditor" : extra.author))
    func relative(_ p: [Double]) throws -> [Double] {
      let q = [p[0]-center[0],p[1]-center[1]]
      guard q.allSatisfy({ abs($0) <= 384 }) else { throw Problem("Hay un punto fuera del terreno de 768 m.") }
      return q
    }
    guard let zones = design.zones, !zones.isEmpty,
      zones.allSatisfy({ $0.count <= 512 && Placement.simple($0) }),
      Placement.pointWarning(center,zones) == nil
    else { throw Problem("Revisa los contornos. El generador debe quedar dentro, sin cruces y con hasta 512 vértices por zona.") }
    rings = try zones.map { try $0.map(relative) }
    wide = rings[0].contains { abs($0[0]) > 107 }
    streets = design.streets ?? []
    sites = ["Generator":[[0,0]],"Spawn":[[0,-118]]]
    for (key,p) in design.anchors {
      let q = try relative(p)
      switch city.anchors.first(where: { $0.id == key })?.name {
      case "Llegada": sites["Spawn"] = [q]
      case "Almacén" where hypot(q[0]+17.118408,q[1]-8.243791)<0.002: break
      case "Generador" where hypot(q[0],q[1])<0.002: break
      default: throw Problem("El generador y el almacén deben conservar su posición junto al anillo inicial.")
      }
    }
    let ids = Set(ground.roots)
    for marker in city.activePoints("Var2") where ids.contains(marker.id) {
      guard let kind = Self.kinds[marker.kind] else { throw Problem("Recurso incompatible · " + marker.kind) }
      sites[kind,default:[]].append(try relative(work.map.moves[marker.id]?.after ?? marker.pos))
    }
    for o in (design.objects + extra.instances) where o.enabled {
      let item = Mesh(asset:o.asset,pos:try relative(o.pos),rotation:o.rotation,scale:o.scale,elevation:o.elevation)
      guard o.role == nil, o.amount == 1, o.polar == nil else {
        throw Problem(o.name + " · FrostCity requiere función Original, una unidad y posición libre.")
      }
      if o.asset == Landship.id || work.binaries[o.asset] != nil {
        guard shipTransform == nil else { throw Problem("Solo se admite un acorazado por ciudad.") }
        if o.asset != Landship.id {
          guard id == "paso_del_acorazado", let data = work.binaries[o.asset], Self.invernia.contains(digest(data)) else {
            throw Problem(o.name + " · FrostCity/3 de desarrollo admite la malla animada de Paso del Acorazado. Desactiva las demás mallas externas para exportar.")
          }
          animated = true
        }
        shipTransform = [o.scale,o.rotation,o.elevation]
        sites["Ship"] = [item.pos]
      } else if let asset = engine.assets[o.asset], !asset.parts.isEmpty {
        let kind = ["coal":"Coal","wood":"Wood","steel":"Steel","core":"Core","forest":"Trees"][asset.kind]
          ?? ["8d9556be":"CoalMine","2d5aca7d":"CoalMine","38424212":"IronMine","3cf545c3":"IronMine","c275b7db":"Drill"][asset.id]
        if let kind { resources[kind,default:[]].append(item) }
        else { meshes.append(item) }
      } else { throw Problem(o.name + " · Elige un objeto de biblioteca con geometría.") }
    }
  }

  func compile(_ folder: URL, _ work: ModWorkspace) throws -> [String:Data] {
    let fm = FileManager.default
    let dir = EditorRuntime.temporary.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at:dir,withIntermediateDirectories:false)
    defer { try? fm.removeItem(at:dir) }
    let url = folder.appendingPathComponent("Terrain/"+Valley.base+"/terrain.json")
    var profile = try JSONDecoder().decode(TerrainProfile.self,from:Data(contentsOf:url))
    guard profile.id == work.map.scene, profile.sha == work.map.sha, profile.camera.count == 8 else {
      throw Problem("Perfil de terreno incompatible.")
    }
    profile.useCustomGround()
    for (key,n) in CustomGround.sizes {
      var data = work.binaries[key] ?? Data(count:n)
      if key == "blend", work.binaries[key] == nil {
        data.withUnsafeMutableBytes { raw in
          let blocks = raw.bindMemory(to:UInt64.self)
          for i in stride(from:0,to:blocks.count,by:2) { blocks[i] = 255; blocks[i+1] = 0xf800 }
        }
      }
      if key != "blend" {
        for b in work.extras.brushes where !b.mask && (b.tool == .paint) == (key == "layers") {
          try TerrainRenderer.paint(&data,key == "height" ? 4096 : 2048,profile,b)
        }
        if key == "layers" && !data.allSatisfy({$0 < 9}) {
          throw Problem("El terreno de invierno admite los materiales del 1 al 9.")
        }
      }
      try data.write(to:dir.appendingPathComponent(key+".bin"))
    }
    try JSONEncoder().encode(self).write(to:dir.appendingPathComponent("layout.json"))
    _ = try editorTool(folder,["export-city",dir.path])
    let scene = try Data(contentsOf:dir.appendingPathComponent("city.frostscene"))
    let path = "Maps/"+id+".frostscene"
    let prefix = "Mods/"+id+"/"
    var spec: [String:Any] = ["id":id,"name":title,"author":work.extras.author,
      "version":work.project.mods[id]!.version,"gameVersion":work.project.gameVersion,
      "type":"bundle","framework":">=0.5","dependencies":[],
      "content":[path:digest(scene)]]
    if animated {
      spec["cityProfile"]="Frost162/1.0.0+MacCity/dev1"
      spec["framework"]=">=0.6"
    }
    var files = [prefix+path:scene,prefix+"mod.json":try JSONSerialization.data(withJSONObject:spec,options:[.sortedKeys,.prettyPrinted,.withoutEscapingSlashes])]
    if let raw = work.extras.behaviors {
      // FrostCity conserva sus dos archivos. El componente depende de esa versión de ciudad.
      let key = id+"_logic", code = Data(raw.utf8)
      let logic:[String:Any] = ["id":key,"name":String(title.prefix(86))+" · Lua","author":work.extras.author,
        "type":"bundle","gameVersion":work.project.gameVersion,"framework":">=0.6",
        "version":work.project.mods[id]!.version,
        "dependencies":[["id":id,"version":">="+work.project.mods[id]!.version]],
        "content":["Behaviors/main.json":digest(code)]]
      files["Mods/"+key+"/Behaviors/main.json"] = code
      files["Mods/"+key+"/mod.json"] = try JSONSerialization.data(withJSONObject:logic,options:[.sortedKeys,.prettyPrinted,.withoutEscapingSlashes])
    }
    return files
  }
}
