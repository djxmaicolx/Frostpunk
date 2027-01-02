import CryptoKit
import Foundation

func digest(_ data: Data) -> String {
  SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

struct HeightField: Codable, Equatable {
  let samples: Data
  let span: Double
  let keepCenter: Bool
  var absolute: Bool?
}

struct BrushStroke: Codable, Equatable {
  enum Tool: String, Codable, CaseIterable {
    case raise = "Elevar"
    case lower = "Hundir"
    case paint = "Material"
    case allow = "Construible"
    case block = "Excluir"
    case erase = "Borrar máscara"
  }
  var tool: Tool
  var radius: Double
  var strength: Double
  var material: Int
  var path: [[Double]]
  var field: HeightField?
  var mask: Bool { tool == .allow || tool == .block || tool == .erase }
  func distance(_ p: [Double]) -> Double {
    var best = Double.infinity
    var a = path[0]
    for b in path {
      let x = b[0] - a[0]
      let z = b[1] - a[1]
      let t = min(1, max(0, ((p[0] - a[0]) * x + (p[1] - a[1]) * z) / max(1e-10, x * x + z * z)))
      best = min(best, hypot(p[0] - a[0] - x * t, p[1] - a[1] - z * t))
      a = b
    }
    return best
  }
}
struct Climate: Codable, Equatable {
  var sun = 276.0, fog = 0.0, snow = 0.0, smoke = 0.0
}
struct TableRow: Codable, Identifiable, Equatable {
  enum Kind: String, Codable, CaseIterable {
    case script = "Lua"
    case law = "Ley"
    case tech = "Tecnología"
    case difficulty = "Dificultad"
    case building = "Edificio"
    case event = "Evento"
    case choice = "Dilema"
    case mission = "Misión"
    case expedition = "Expedición"
    case weather = "Clima"
    case text = "Localización"
  }
  var id = UUID().uuidString
  var kind: Kind
  var key = "", field = "", value = 0.0, hour = 0
  var next = "", alternative = "", text = [String: String]()
}
struct SnowSettings: Codable, Equatable {
  var depth = 6
  var slope = 44
}
struct LocalAsset: Codable, Equatable, Identifiable {
  var id = UUID().uuidString
  var name: String
  var png: Bool
  var illustration: String?
  var albedo = "", pbr = ""
  var normal: String?
  var packedPBR: Bool?
  var invertY: Bool?
  var snow: SnowSettings?
  var hasMaterial: Bool { !pbr.isEmpty || !(normal ?? "").isEmpty }
  var maps: [String] { [albedo,pbr,normal ?? ""].filter { !$0.isEmpty } }
}
struct LandDesign: Decodable {
  static let limit=2_097_152  // Caben las 136 variantes completas en un diseño.
  struct Site: Decodable {
    let id: String, source: String, x: Double, z: Double, y: Double
    let resources: Double, bonus: Double, people: Double, start: Bool, road: Bool
    let reveals: [String]
  }
  let schema: String, maps: [String:[Site]]
  static func validate(_ raw: String) throws {
    guard raw.utf8.count <= limit, let p = try? JSONDecoder().decode(Self.self, from: Data(raw.utf8)),
          p.schema == "Frostland/1", p.maps.count <= 136,
          p.maps.allSatisfy({ key,rows in
            key.range(of: "^[0-9a-f]{8}:[0-9a-f]{64}:[0-9]+$", options:.regularExpression) != nil &&
            Set(rows.map(\.id)).count == rows.count && Set(rows.map(\.source)).count == rows.count &&
            rows.allSatisfy { r in
              r.id.range(of:"^[0-9a-f]{32}$",options:.regularExpression) != nil &&
              !r.source.isEmpty && r.source.count <= 180 && r.reveals.count <= 512 &&
              [r.x,r.y,r.z].allSatisfy { abs($0) <= 100000 } &&
              [r.resources,r.bonus,r.people].allSatisfy { (0...100).contains($0) }
            }
          }) else { throw Problem("Diseño de Tierrahelada incompatible.") }
  }
}

struct MenuDesign: Decodable {
  struct Pages: Decodable {
    struct Section: Decodable { let name, text: String }
    struct News: Decodable { let name, heading, description: String, sections: [Section] }
    struct Expansion: Decodable { let name, description, features, action, art: String }
    struct Option: Decodable { let name, value: String }
    struct Group: Decodable { let name: String, options: [Option] }
    let news: [News], dlc: [Expansion], settings: [Group]
    var valid: Bool { !news.isEmpty && !dlc.isEmpty && !settings.isEmpty }
  }
  let pages: Pages?
  let labels: [String:String]?
  struct Entry: Decodable { let id: String, text: String, visible: Bool, target: String? }
  let schema: String, items: [Entry], x: Int, y: Int, scale: Int, gap: Int
  static func validate(_ raw: String) throws {
    let ids = Set(["NEWGAME","CONTINUE","SCENARIO","ENDLESS","CUSTOM_SCENARIO","LOADGAME",
                   "SETTINGS","CREDITS","DLC","EXIT"].map { $0 + "_BUTTON" })
    guard raw.utf8.count <= 1_048_576, let p = try? JSONDecoder().decode(Self.self, from: Data(raw.utf8)),
          p.schema == "FrostMenu/1", p.labels?.values.allSatisfy({ $0.utf8.count <= 32768 }) != false, p.pages?.valid != false, (220...1060).contains(p.x), (140...580).contains(p.y),
          (45...125).contains(p.scale), (0...20).contains(p.gap), p.items.count >= 10,
          Set(p.items.map(\.id)).count == p.items.count, ids.isSubset(of: p.items.map(\.id)),
          p.items.contains(where: { $0.visible }),
          p.items.allSatisfy({ item in
            item.text.unicodeScalars.count <= 56 && !item.text.unicodeScalars.contains(where: { $0.value < 32 }) &&
            (ids.contains(item.id) || (item.id.range(of: "^FE_[A-F0-9]{12}$", options: .regularExpression) != nil &&
              !item.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
          }) else { throw Problem("Diseño de menú incompatible.") }
  }
}

struct CustomGround: Codable, Equatable {
  static let notice = "FrostCity · Infinito → Resistencia. Guarda el .frostmod para editarlo. Un ZIP para macOS con Frost162 y Windows 1.6.2. Usa FrostFramework y una partida nueva."
  static let sizes = ["height":33554432, "layers":16777216, "blend":4194304]
  let roots: [String]
  let imported: Bool
  var summary: String?
  var info: String?
  var focus: [Double]?
  var initial: [String:[Double]]?
  var keys: Set<String> { imported ? Set(Self.sizes.keys) : [] }
}

struct BuildingType: Codable, Equatable, Identifiable {
  static let hub = "d3aee53d931e86bd204dab5ab7d320d1"
  static let models = [ObjectRole.house:"86688d49",hub:"2e1c4cca"]
  var id = UUID().uuidString.lowercased().replacingOccurrences(of:"-",with:"")
  var base: String
  // Los campos opcionales ausentes conservan el formato de los proyectos b5.
  var scenario, categoryOverride, accessOverride, requirementOverride: String?
  var menuEnabled: Bool?
  init() {
    base = ""
    title = ""
    description = ""
    costs = [:]
  }
  var title, description: String
  var costs: [String:Double]
  var asset = ""
  init(_ base:String, _ item:Item) {
    self.base = base
    title = base == Self.hub ? "Generador portátil" : "Casa adicional"
    description = base == Self.hub ? "Distribuye calor por la red de vapor. Se instala sobre una calle." : "Aloja a diez residentes. Necesita acceso a una calle."
    if Self.models[base] == nil {
      title = item.name + " adicional"
      description = ""
    }
    costs = Dictionary(uniqueKeysWithValues:item.fields.filter{$0.group=="construction"}.map{ ($0.resource,$0.base) })
  }
}
struct Extras: Codable, Equatable {
  var templateTrials: [UniversalLab]?
  var mapOrigin: MapOrigin?
  var systems: [String:Double]?
  var types: [BuildingType]?
  var definitions:[BuildingType] { types ?? [] }
  var typeAssets:Set<String> { Set(definitions.map(\.asset).filter{!$0.isEmpty}) }
  var customGround: CustomGround?
  var customTitle: String? {
    guard customGround != nil || independent == true else { return nil }
    return name.isEmpty ? "Mapa personalizado" : name
  }
  var name = "", author = ""
  var rows = [TableRow]()
  var menu: String?
  var exportMenu: Bool?
  var includesMenu: Bool { exportMenu == true && menu != nil }
  var behaviors: String?
  var campaign: CampaignDraft?
  var blocks: BlockDraft?
  var typeBlocks: [String:BlockDraft]?
  var pendingBlocks: Int {
    (blocks?.pending == true ? 1 : 0) + (typeBlocks?.values.filter(\.pending).count ?? 0)
  }
  var blockPrograms: [String:String]?
  var requiresDevelopmentProfile: Bool {
    typeLogic?.isEmpty == false || definitions.contains { $0.costs["hours"] == 0 }
  }
  var typeLogic: [String:String]?
  var trees: String?
  var land: String?
  var treeCount: Int {
    guard let trees, let plan = try? JSONSerialization.jsonObject(with: Data(trees.utf8)) as? [String:Any],
      plan["schema"] as? String == "FrostTrees/1", let changes = plan["changes"] as? [[String:Any]]
    else { return 0 }
    return changes.count
  }
  var brushes = [BrushStroke]()
  var exportTerrain: Bool?
  var independent: Bool?
  var includesTerrain: Bool { exportTerrain == true && (mapOrigin?.terrain == true || brushes.contains { !$0.mask }) }
  var climate = Climate()
  var textures = [String: String]()
  var assets = [LocalAsset]()
  var instances = [Placed]()
  var hidden = [String](), locked = [String](), aligned = [String]()
  func mask(at p: [Double]) -> Bool? {
    guard let stroke = brushes.last(where: { $0.mask && $0.distance(p) <= $0.radius }),
      stroke.tool != .erase
    else { return nil }
    return stroke.tool == .allow
  }
  var previews: [String] {
    var list = [String]()
    for trial in templateTrials ?? [] { list.append(trial.code+" · "+trial.title) }
    if menu != nil && !includesMenu { list.append("menú y subpantallas") }
    if includesMenu && menu?.contains("\"pages\"") == true { list.append("ajustes, portadas y fichas adicionales") }
    if land != nil { list.append("Tierrahelada") }
    if customGround == nil && !includesTerrain && (mapOrigin?.terrain == true || brushes.contains(where: { !$0.mask })) { list.append("terreno") }
    if brushes.contains(where: { $0.mask }) { list.append("máscaras de colocación") }
    if !textures.isEmpty { list.append("PNG de materiales") }
    if climate != Climate() || !aligned.isEmpty { list.append("ambiente y orientación") }
    if !rows.isEmpty { list.append("tablas, textos y scripts") }
    let active = Set(instances.filter(\.enabled).map(\.asset)).union(typeAssets)
    let used = active.union(assets.filter { active.contains($0.id) }.flatMap(\.maps))
    if assets.contains(where: { !used.contains($0.id) }) { list.append("activos sin exportar") }
    return list
  }
  func validate(_ city: City, _ binaries: [String: Data], strict: Bool) throws {
    try UniversalLab.validate(templateTrials ?? [])
    try SystemRecipe.validate(systems)
    if let origin = mapOrigin {
      guard customGround == nil, !origin.id.isEmpty, origin.name.count <= 96,
            origin.terrain == (binaries[MapOrigin.key] != nil),
            origin.layers.allSatisfy({ (0...4096).contains($0) }),
            origin.endless == nil || (origin.terrain && city.id == Valley.base)
      else { throw Problem("Metadatos incompatibles de FrostMapEditor.") }
      if let raw=binaries[MapOrigin.key] {
        guard raw.count <= TerrainPatch.limit, raw.count > 78, raw.starts(with:Data(("FTER01"+city.id+city.sha).utf8))
        else { throw Problem("El relieve importado no corresponde al mapa.") }
      }
    }
    for (id,raw) in typeLogic ?? [:] {
      guard id.count==32, raw.utf8.count<=1_048_576,
            try JSONSerialization.jsonObject(with:Data(raw.utf8)) is [String:Any]
      else { throw Problem("Lógica de edificio ilegible · "+id) }
    }
    if let behaviors {
      guard behaviors.utf8.count <= 1_048_576,
            try JSONSerialization.jsonObject(with: Data(behaviors.utf8)) is [String:Any]
      else { throw Problem("Los comportamientos requieren un objeto JSON de hasta 1 MiB.") }
    }
    if let menu { try MenuDesign.validate(menu) }
    if let land { try LandDesign.validate(land) }
    if let trees {
      guard trees.utf8.count <= 1_048_576, treeCount > 0 else {
        throw Problem("El proyecto de árboles es incompatible o demasiado grande.")
      }
    }
    guard name.count <= 96, author.count <= 128,
      (0...360).contains(climate.sun),
      [climate.fog, climate.smoke, climate.snow].allSatisfy({ (0...1).contains($0) })
    else { throw Problem("El proyecto supera los límites de edición.") }
    for b in brushes {
      if let field = b.field {
        guard field.samples.count == 65536, (50...500).contains(field.span),
              b.path.count == 1, b.tool == .raise
        else { throw Problem("Mapa de alturas inválido.") }
      }
      guard (0.25...40).contains(b.radius),
        (0.01...10).contains(b.strength),
        (0...15).contains(b.material), !b.path.isEmpty, b.path.allSatisfy(validPosition)
      else { throw Problem("Pincel o terreno incompatible.") }
    }
    if let g = customGround {
      let valid = Set(city.activePoints("Var2").map(\.id) + city.landmarks.map(\.id))
      guard city.id == "fb7bd11e", g.focus.map(validPosition) != false,
        g.initial?.allSatisfy({ valid.contains($0.key) && validPosition($0.value) }) != false,
        Set(g.roots).isSubset(of:valid), Set(g.roots).count == g.roots.count,
        g.keys.allSatisfy({ binaries[$0]?.count == CustomGround.sizes[$0] })
      else { throw Problem("Faltan datos del terreno personalizado o su perfil es incompatible.") }
      if let bytes = binaries["height"] {
        let safe = bytes.withUnsafeBytes { buf in
          buf.bindMemory(to:UInt16.self).allSatisfy { ($0 & 0x7fff) <= 0x3c00 }
        }
        guard safe else { throw Problem("El relieve contiene alturas inválidas.") }
      }
    }
    let ids = rows.map(\.id) + assets.map(\.id) + instances.map(\.id)
    guard Set(ids).count == ids.count, ids.allSatisfy({ UUID(uuidString: $0) != nil }),
      Set(assets.map(\.id)).union(customGround?.keys ?? []).union(mapOrigin?.terrain == true ? [MapOrigin.key] : []) == Set(binaries.keys),
      binaries.values.reduce(0, { $0 + $1.count }) <= 134_217_728
    else { throw Problem("Identificador duplicado o archivos de activos incompatibles.") }
    for (slot, id) in textures {
      guard let i = Int(slot), (0..<32).contains(i), String(i) == slot,
        assets.contains(where: { $0.png && $0.id == id })
      else { throw Problem("Falta una textura del terreno.") }
    }
    var layers=Set<String>()
    for a in assets {
      if let key=a.illustration {
        guard a.png,key.range(of:"^[0-9a-f]{8}:[0-9]{1,4}:[0-9a-f]{8}$",options:.regularExpression) != nil,
              layers.insert(key).inserted else {throw Problem("Referencia de capa incompatible.")}
      }
      if !a.png, binaries[a.id]!.count > 9_600_000 {
        guard customGround != nil, a.snow == nil else {
          throw Problem("Las mallas de más de 100 000 triángulos requieren un mapa personalizado sin nieve generada.")
        }
      }
      try AssetCodec.validate(a, binaries[a.id]!)
      if let snow = a.snow {
        guard !a.png, (1...15).contains(snow.depth), (15...65).contains(snow.slope) else {
          throw Problem("Ajustes de nieve incompatibles · " + a.name)
        }
      }
      for key in a.maps {
        guard !a.png, assets.contains(where: { $0.png && $0.id == key }) else {
          throw Problem("Falta una textura de " + a.name)
        }
      }
    }
    for o in instances {
      guard assets.contains(where: { $0.id == o.asset && !$0.png }), validPosition(o.pos),
        o.polar == nil || o.role != nil,
        o.footprint.count == 4, o.footprint.allSatisfy({ abs($0) <= 10000 }),
        abs(o.rotation) <= 360, (0.05...20).contains(o.scale), abs(o.elevation) <= 1000
      else { throw Problem("Instancia importada incompatible.") }
    }
    if strict {
      var keys = Set<String>()
      for r in rows {
        guard !r.key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          keys.insert(r.key).inserted,
          r.hour >= 0, r.kind != .script || (!r.field.isEmpty && r.field.utf8.count <= 4096),
          [r.next, r.alternative].allSatisfy({ $0.isEmpty || rows.map(\.id).contains($0) }),
          r.kind != .text || r.text.values.contains(where: { !$0.isEmpty })
        else { throw Problem("Revisa la clave, las traducciones o los enlaces de «\(r.key)».") }
      }
    }
  }
}

struct WorkspaceManifest: Codable, Equatable {
  var schema = "FrostMod/1"
  let id, name, author, version, scene, mode: String
  let dependencies: [Dependency]
  let order: [String]
  let files: [String: String]
  var focusedBuilding: String?
}
struct ModWorkspace {
  let project: Project, active: String, map: MapFile, mode: String, extras: Extras,
    binaries: [String: Data]
  var focusedBuilding: String?
  var order: [String] {
    var result = [String]()
    func visit(_ id: String) {
      guard let m = project.mods[id], !result.contains(id) else { return }
      for d in m.dependencies { visit(d.id) }
      result.append(id)
    }
    for id in project.mods.keys.sorted() { visit(id) }
    return result
  }
  func validate(_ engine: Engine, strict: Bool = false) throws {
    guard try engine.load(encode(project)) == project, project.mods[active] != nil,
      let city = engine.maps.first(where: { $0.id == map.scene && $0.sha == map.sha }),
      ["Endurance", "Builders", "Serenity"].contains(mode)
    else { throw Problem("Perfil, mod o mapa incompatible.") }
    if map.hasContent {
      _ = try engine.loadMap(encode(map))
    } else if map.schema != "FrostMap/1" {
      throw Problem("Formato de mapa incorrecto.")
    }
    if strict || extras.customGround != nil || extras.mapOrigin?.blank == true {try map.checkSites()}
    if let c=extras.campaign {
      guard c.owner==active, c.scene==city.id, CampaignBase.scenes.contains(c.scene),
            c.site==(active==SiteKit.id),!c.site || c.scene=="0d8ed6c5",
            project.mods.count==1,extras.customGround==nil,extras.independent != true,
            (0...100).contains(c.upkeep),c.chapters.count<=100,
            Set(c.chapters.map(\.id)).count==c.chapters.count else {throw Problem("Identidad o estructura de campaña incompatible.")}
      for e in c.chapters {
        guard (1...999).contains(e.day),(0...23).contains(e.hour),(0...59).contains(e.minute),
              (1...2).contains(e.requiredAnswer) else {throw Problem("Revisa las fechas de los eventos.")}
        try e.validateEffects()
      }
      if c.world != WorldEdits() { try c.world.validate() }
    }
    try extras.validate(city, binaries, strict: strict)
    let types = extras.definitions
    guard Set(types.map(\.id)).count == types.count,
          extras.typeAssets.isSubset(of:extras.assets.filter{!$0.png}.map(\.id)) else {
      throw Problem("Revisa los modelos e identificadores de los tipos adicionales.")
    }
    for type in types {
      guard type.id.range(of:"^[0-9a-f]{32}$",options:.regularExpression) != nil,
            type.id != String(repeating:"0",count:32), engine.catalog.objects[type.id] == nil
      else { throw Problem("Identidad de edificio incompatible.") }
      if type.base.isEmpty {
        guard !strict, type.costs.isEmpty, type.scenario == nil else {
          throw Problem("Elige la función nativa del edificio antes de exportar.")
        }
        continue
      }
      guard let native = engine.buildings[type.base]?.variant(type.scenario),
            let item = engine.catalog.objects[type.base],
            Set(type.costs.keys) == Set(native.costs.keys),
            type.categoryOverride.map({ value in engine.catalog.objects.values.contains { $0.category == value && value != "Recetas" } }) ?? true
      else { throw Problem("Definición de edificio incompatible.") }
      for (key,value) in type.costs {
        if key == "hours" && value == 0 && native.costs[key] == 0 { continue }
        guard key != "hours" || native.costs[key] != 0 else {
          throw Problem("La duración de esta fase depende del generador.")
        }
        let field=Field(group:"construction",resource:key,type:key=="hours" ? "float32":"int32",base:native.costs[key]!)
        _ = try field.parse(String(value))
      }
      if strict {
        if native.costs["hours"] == 0 {
          guard let source=engine.buildings[type.base],
                source.components.contains("GeneratorConstruction"),
                source.panel=="GENERATOR_CONSTRUCTION", type.scenario==nil,
                type.costs["hours"]==0 else {
            throw Problem("\(item.name) · \(native.label). Fase sin contrato de construcción del generador.")
          }
        }
        if let access=type.accessOverride, access != native.access,
           !(access=="Sin calle" && native.access=="Conexión a calle") {
          throw Problem("\(item.name) · \(native.label). Este acceso requiere otra geometría. Restablece el acceso heredado.")
        }
        if let key=type.requirementOverride, engine.technologies[key] == nil {
          throw Problem("Investigación desconocida en "+type.title)
        }
        for (text,limit) in [(type.title,64),(type.description,160)] {
          guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
                text.unicodeScalars.count <= limit,
                text.rangeOfCharacter(from:CharacterSet.controlCharacters.union(CharacterSet(charactersIn:"@<>[]"))) == nil
          else { throw Problem("Revisa nombre (64) y descripción (160) de \(item.name). Evita saltos y @<>[].") }
        }

      }
    }
    let nodes = map.layout.objects + extras.instances
    for o in extras.instances { try o.validateRole(engine) }
    guard Set(nodes.map(\.id)).count == nodes.count else {
      throw Problem("Identificadores de escena duplicados.")
    }
    if strict {
      let layout = Polar(extras.construction(engine,city), city, map, mode, imported:extras.instances)
      try layout.validateStreets()
      for o in layout.objects where o.enabled {
        if let issue = layout.conflict(o), o.polar != nil { throw Problem(o.name + " · " + issue) }
        if extras.mask(at: o.pos) == false { throw Problem(o.name + " está en una zona excluida.") }
      }
    }
  }
  static func campaignMetadata(_ data:Data) throws -> Data {
    typealias Row=[String:Any]
    guard var row=try JSONSerialization.jsonObject(with:data) as? Row,
          var campaign=row["campaign"] as? Row else {return data}
    func order(_ object:inout Row,_ fields:[String]) {
      for field in fields {
        if let values=object[field] as? [String] {object[field]=values.sorted()}
      }
    }
    order(&campaign,["laws","excludedBuildings"])
    for (field,keys) in [("world",["independentPosts"]),("stories",["freeChoices"]),("progression",["omitted","blocked"])] {
      if var object=campaign[field] as? Row {
        order(&object,keys)
        campaign[field]=object
      }
    }
    row["campaign"]=campaign
    return try JSONSerialization.data(withJSONObject:row,options:[.sortedKeys,.prettyPrinted,.withoutEscapingSlashes])
  }
  func contents(_ engine: Engine) throws -> [String: Data] {
    try validate(engine)
    var metadata=extras
    let cover=metadata.campaign?.coverPNG
    if let cover {
      try CampaignCover.validate(cover)
      metadata.campaign?.coverPNG=nil
    }
    var files = [
      "Overrides/Project.json": try encode(project), "Overrides/Editor.json": try Self.campaignMetadata(encode(metadata)),
    ]
    files["Overrides/Expansion.png"]=cover
    files["Overrides/Scene.frostterrain"] = binaries[MapOrigin.key]
    for key in extras.customGround?.keys ?? [] { files["Overrides/"+key+".bin"] = binaries[key] }
    if map.hasContent { files["Overrides/Scene" + map.suffix] = try encode(map) }
    for a in extras.assets {
      files["Overrides/Assets/" + a.id + (a.png ? ".png" : ".mesh")] = binaries[a.id]
    }
    guard files["Overrides/Editor.json"]!.count <= 8_388_608 else {
      throw Problem("Datos del editor de más de 8 MB.")
    }
    let mod = project.mods[active]!
    let header = WorkspaceManifest(
      id: active, name: extras.name.isEmpty ? active : extras.name, author: extras.author,
      version: mod.version, scene: map.scene, mode: mode, dependencies: mod.dependencies,
      order: order, files: files.mapValues(digest), focusedBuilding: focusedBuilding)
    files["Manifest.json"] = try encode(header)
    return files
  }
  // Solo se recorren directorios reales. Ninguna ruta del manifiesto se usa para abrir archivos.
  static func inventory(_ root: URL) throws -> [String: Data] {
    let fm = FileManager.default
    var files = [String: Data]()
    var total = 0
    func visit(_ dir: URL, _ prefix: String) throws {
      guard try fm.attributesOfItem(atPath: dir.path)[.type] as? FileAttributeType == .typeDirectory
      else { throw Problem("Directorio de proyecto inseguro.") }
      for url in try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
        let key = prefix + url.lastPathComponent
        if ["Overrides", "Overrides/Assets"].contains(key) {
          try visit(url, key + "/")
          continue
        }
        let attrs = try fm.attributesOfItem(atPath: url.path)
        guard attrs[.type] as? FileAttributeType == .typeRegular, let n = attrs[.size] as? Int,
          n <= (key == "Overrides/Scene.frostterrain" ? TerrainPatch.limit : key == "Overrides/height.bin" ? 33554432 :
              key.hasSuffix(".mesh") ? AssetCodec.cityMeshLimit : 16_777_216), total + n <= 150_000_000
        else { throw Problem("Entrada no admitida en el proyecto · " + key) }
        total += n
        if url.lastPathComponent == ".DS_Store" { continue }
        files[key] = try Data(contentsOf: url)
      }
    }
    try visit(root, "")
    return files
  }
  static func open(_ url: URL, _ engine: Engine) throws -> (ModWorkspace, String) {
    let files = try inventory(url)
    let bad = Problem("Manifiesto incompatible, archivo ausente o modificado fuera del editor.")
    func read<T: Codable>(_ path: String) throws -> T {
      guard let data = files[path], let text = String(data: data, encoding: .utf8) else {
        throw bad
      }
      _ = try engine.call("parseFrostJSON", [text, 8_388_608])
      let result = try JSONDecoder().decode(T.self, from: data)
      func dictionary(_ bytes:Data) throws -> NSDictionary? {
        let checked = path=="Overrides/Editor.json" ? try Self.campaignMetadata(bytes) : bytes
        return try JSONSerialization.jsonObject(with:checked) as? NSDictionary
      }
      guard try dictionary(data)==dictionary(encode(result)) else {throw bad}
      return result
    }
    let h: WorkspaceManifest = try read("Manifest.json")
    guard h.schema == "FrostMod/1", files.count == h.files.count + 1,
      h.files.allSatisfy({ files[$0.key].map(digest) == $0.value }),
      let city = engine.maps.first(where: { $0.id == h.scene }),
      let raw = files["Overrides/Project.json"]
    else { throw bad }
    let p = try engine.load(raw)
    var x: Extras = try read("Overrides/Editor.json")
    guard x.campaign?.coverPNG == nil else {throw bad}
    if let cover=files["Overrides/Expansion.png"] {
      guard x.campaign?.site==true, SiteKit.hosted(x.campaign?.sitePin) else {throw bad}
      try CampaignCover.validate(cover)
      x.campaign?.coverPNG=cover
    }
    var scene = MapFile(scene: city.id, sha: city.sha)
    var assets = [String: Data]()
    for suffix in [".frostdesign.json", ".frostmap.json"] {
      if let data = files["Overrides/Scene" + suffix] { scene = try engine.loadMap(data) }
    }
    assets[MapOrigin.key] = files["Overrides/Scene.frostterrain"]
    for key in x.customGround?.keys ?? [] { assets[key] = files["Overrides/"+key+".bin"] }
    for a in x.assets {
      assets[a.id] = files["Overrides/Assets/" + a.id + (a.png ? ".png" : ".mesh")]
    }
    let result = ModWorkspace(
      project: p, active: h.id, map: scene, mode: h.mode, extras: x, binaries: assets, focusedBuilding: h.focusedBuilding)
    try result.validate(engine)
    guard scene.scene == h.scene, h.name == (x.name.isEmpty ? h.id : x.name), h.author == x.author,
      h.version == p.mods[h.id]?.version, h.dependencies == p.mods[h.id]?.dependencies,
      h.order == result.order, Set(try result.contents(engine).keys) == Set(files.keys)
    else { throw bad }
    return (result, digest(files["Manifest.json"]!))
  }
  func save(_ url: URL, _ engine: Engine, previous: String?) throws -> String {
    let fm = FileManager.default
    guard url.pathExtension == "frostmod" else {
      throw Problem("Selecciona una carpeta .frostmod.")
    }
    let files = try contents(engine)
    let stage = url.deletingLastPathComponent().appendingPathComponent("." + UUID().uuidString)
    try fm.createDirectory(at: stage, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: stage) }
    for (key, bytes) in files {
      let target = stage.appendingPathComponent(key)
      try fm.createDirectory(
        at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
      try bytes.write(to: target, options: .withoutOverwriting)
    }
    let (copy, stamp) = try Self.open(stage, engine)
    guard copy.extras == extras, copy.map == map, copy.project == project else {
      throw Problem("Falló la relectura del proyecto.")
    }
    if let previous {
      guard try Self.open(url, engine).1 == previous,
        renamex_np(stage.path, url.path, UInt32(RENAME_SWAP)) == 0
      else {
        throw Problem(
          "El proyecto cambió en disco o no admite sustitución atómica. Guarda una copia.")
      }
    } else {
      try fm.moveItem(at: stage, to: url)
    }
    return stamp
  }
}

extension Extras {
  func checkEpisodeRemoval(_ id: UUID) throws {
    guard let campaign else {return}
    if let next=campaign.chapters.first(where:{$0.prerequisite==id}) {
      throw Problem("Quita primero el requisito de este evento en «"+next.title+"».")
    }
    if let story=campaign.universalStories?.first(where:{$0.episode.prerequisite==id}) {
      throw Problem("Abre la plantilla "+story.code+" y cambia la decisión previa de «"+story.episode.title+"».")
    }
    if blocks?.properties?.contains(where:{$0.id=="campaign/"+campaign.owner && $0.key.hasPrefix(id.uuidString+"/")}) == true {
      throw Problem("Abre Bloques y retira o desvincula los cambios aplicados a este evento antes de eliminarlo.")
    }
  }

  // La ocupación de los otros sorteos de Infinito no debe bloquear calles ni edificios.
  func construction(_ engine: Engine, _ city: City) -> Construction {
    let source = engine.construction
    guard let customGround, let grid = source.grids[city.id], let net = grid.nets["normal"] else { return source }
    let ids = Set(customGround.roots)
    let street = StreetGrid(id:net.id,center:net.center,base:net.base,step:net.step,reserve:net.reserve,
      roads:[Street(inner:0,outer:0,start:180,span:360,connected:true),
             Street(inner:0,outer:1,start:180,span:0,connected:true),
             Street(inner:1,outer:2,start:180,span:0,connected:true),
             Street(inner:2,outer:2,start:135,span:45,connected:true)],
      occupied:net.occupied.filter { ids.contains($0.id) })
    let data = GridData(nets:["normal":street],piles:grid.piles.filter { ids.contains($0.key) })
    return Construction(grids:[city.id:data],lots:source.lots)
  }
}

// El índice lee cabeceras y, si falta la escena, ajustes del editor. Al abrir se valida el proyecto completo con ModWorkspace.open.
struct ProjectLibrary {
  struct Entry: Identifiable {
    let url: URL, name: String, hasMap: Bool
    var id: String { url.path }
  }
  let folder: URL
  init(resources: URL) {
    folder = resources.deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("Proyectos", isDirectory: true)
  }
  static func destination(in parent: URL, id: String) -> URL {
    var candidate = parent.appendingPathComponent(id + ".frostmod")
    var n = 1
    while FileManager.default.fileExists(atPath:candidate.path) {
      n += 1
      candidate = parent.appendingPathComponent(id + " (\(n)).frostmod")
    }
    return candidate
  }
  func scan() throws -> [Entry] {
    let fm = FileManager.default
    if !fm.fileExists(atPath: folder.path) {
      try fm.createDirectory(at: folder, withIntermediateDirectories: false)
    }
    guard try fm.attributesOfItem(atPath: folder.path)[.type] as? FileAttributeType == .typeDirectory
    else { throw Problem("Proyectos debe ser una carpeta real.") }
    let urls = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
    var entries = [Entry]()
    for url in urls where url.pathExtension == "frostmod" {
      let header = url.appendingPathComponent("Manifest.json")
      guard (try? fm.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == .typeDirectory,
            (try? fm.attributesOfItem(atPath: header.path)[.type] as? FileAttributeType) == .typeRegular,
            let h = try? JSONDecoder().decode(WorkspaceManifest.self, from: readSmall(header)),
            h.schema == "FrostMod/1", h.files["Overrides/Project.json"] != nil,
            h.files["Overrides/Editor.json"] != nil else { continue }
      let overrides = url.appendingPathComponent("Overrides")
      let editor = overrides.appendingPathComponent("Editor.json")
      let project = overrides.appendingPathComponent("Project.json")
      guard (try? fm.attributesOfItem(atPath:overrides.path)[.type] as? FileAttributeType) == .typeDirectory,
            (try? fm.attributesOfItem(atPath:editor.path)[.type] as? FileAttributeType) == .typeRegular,
            (try? fm.attributesOfItem(atPath:project.path)[.type] as? FileAttributeType) == .typeRegular else { continue }
      var hasMap = h.files["Overrides/Scene.frostdesign.json"] != nil || h.files["Overrides/Scene.frostmap.json"] != nil
      if !hasMap, let size = try? editor.resourceValues(forKeys:[.fileSizeKey]).fileSize, size <= 8388608,
         let extra = try? JSONDecoder().decode(Extras.self,from:Data(contentsOf:editor)) {
        hasMap = extra.customTitle != nil || !extra.instances.isEmpty || !extra.brushes.isEmpty || extra.climate != Climate()
      }
      entries.append(Entry(url:url, name:h.name, hasMap:hasMap))
    }
    return entries.sorted { $0.name == $1.name ? $0.id < $1.id : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }
}
