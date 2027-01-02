import AppKit
import UniformTypeIdentifiers
import SwiftUI

var gameFolder: URL { EditorRuntime.app.deletingLastPathComponent() }

func editorTool(_ folder: URL, _ args: [String]) throws -> String {
  let proc = Process()
  let pipe = Pipe()
  proc.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
  var env = EditorRuntime.environment
  if env["FROST_BLENDER"] == nil, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier:"org.blenderfoundation.blender") {
    env["FROST_BLENDER"] = app.appendingPathComponent("Contents/MacOS/Blender").path
  }
  proc.environment = env
  proc.arguments = ["-I", "-B", EditorRuntime.code.appendingPathComponent("editor_tool.py").path] + args
  proc.standardOutput = pipe
  proc.standardError = pipe
  proc.standardInput = FileHandle.nullDevice
  try proc.run()
  let handle = pipe.fileHandleForReading
  var buffer = Data()
  while let chunk = try handle.read(upToCount: 8192), !chunk.isEmpty {
    buffer.append(chunk)
    if buffer.count > 2_097_152 { buffer.removeFirst(buffer.count - 2_097_152) }
  }
  proc.waitUntilExit()
  let text = String(decoding: buffer, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
  guard proc.terminationStatus == 0 else {
    throw Problem(text.isEmpty ? "La herramienta no respondió." : text)
  }
  return text
}

enum CookAction: String { case check, zip, scene, play, restore }
extension ModWorkspace {
  var packagedInstances: [Placed] {
    extras.instances.filter { $0.enabled && $0.previewType == nil }
  }
  func localDecoration(_ item: Placed, _ engine: Engine) -> Bool {
    item.role == nil && !engine.exportableAssets.contains(item.asset)
  }
  func excluded(_ engine: Engine) -> [String] {
    let objects=map.layout.objects + extras.instances
    let disabled=objects.filter { !$0.enabled }.count
    var omitted = extras.previews
    if extras.campaign != nil && extras.land != nil, let index=omitted.firstIndex(of:"Tierrahelada") {
      omitted[index] = authorText("Edición directa de Tierrahelada","Direct Frostland edits")
    }
    if disabled > 0 { omitted.append(authorText("Objetos desactivados","Disabled objects")+" × \(disabled)") }
    if extras.customGround != nil { return omitted }
    let trials=objects.filter{$0.enabled && $0.previewType != nil}
    let local = map.layout.objects.filter { $0.enabled && $0.previewType == nil && localDecoration($0,engine) }
    let groups = Dictionary(grouping: local, by: \.asset)
    return omitted + trials.map{$0.name+" · "+authorText("simulación","simulation")} + groups.keys.sorted().map { key in
      let count = groups[key]!.count
      let title = engine.assets[key]?.name ?? key
      return count == 1 ? title : "\(title) × \(count)"
    }
  }
  func staticTextures(_ folder: URL) throws -> [String: Data] {
    let ids = Set(packagedInstances.map(\.asset)).union(extras.typeAssets)
    var result = [String: Data]()
    for id in ids.sorted() {
      guard let asset = extras.assets.first(where: { $0.id == id && !$0.png }),
            let png = binaries[asset.albedo] else {
        throw Problem("Cada modelo activo necesita un PNG de albedo.")
      }
      result[id] = try encodeAlbedo(folder, png)
      if let map = try MaterialMap.make(asset,binaries) {
        result["material/" + id] = map.dds()
      }
    }
    return result
  }

  private func encodeAlbedo(_ folder: URL, _ png: Data) throws -> Data {
    let fm = FileManager.default
    let dir = EditorRuntime.temporary.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: dir) }
    try png.write(to: dir.appendingPathComponent("albedo.png"), options: .withoutOverwriting)
    _ = try editorTool(folder, ["albedo", dir.path])
    return try Data(contentsOf: dir.appendingPathComponent("albedo.dds"))
  }

  // A ZIP can cover multiple layers. Each FrostMapEditor revision specifies one variant.
  func checkObjectLayers(_ engine:Engine,_ city:City,variant:String?=nil) throws {
    let builders=city.preset == nil && (map.layout.rules?.mode ?? mode) == "Builders"
    for o in map.layout.objects + extras.instances where o.enabled && o.previewType == nil {
      let asset=engine.assets[o.asset]
      if o.role != nil, let reason=asset?.restriction {
        throw Problem(o.name+" · "+tr(reason))
      }
      if o.role==nil && asset != nil && !engine.exportableAssets.contains(o.asset) {continue}
      if let warning=o.layerWarning(asset,builders,variant.map{city.id+"/"+$0}) {
        throw Problem(o.name+" · "+warning)
      }
    }
  }

  func cookFiles(_ engine: Engine, textures: [String: Data]? = nil, terrain: Data? = nil) throws -> [String: Data] {
    try extras.campaign?.checkScope(self,engine)
    if extras.mapOrigin?.blank == true {
      throw Problem("El lienzo vacío requiere FrostMapEditor. Usa Mapa → FrostMapEditor → Guardar revisión para conservar las capas originales ocultas.")
    }
    if extras.systems != nil && extras.customGround != nil {
      throw Problem("Exporta los sistemas por separado de la ciudad independiente FrostCity.")
    }
    let placed=map.layout.objects+extras.instances
    if placed.contains(where:{$0.previewType != nil || $0.previewScenario != nil}) {
      var scene=map, data=extras
      func exported(_ list:[Placed])->[Placed] {
        list.compactMap { record in
          guard record.previewType==nil else { return nil }
          var copy=record
          copy.previewScenario=nil
          return copy
        }
      }
      data.instances=exported(data.instances)
      if var design=scene.design {
        design.objects=exported(design.objects)
        if design==MapDesign() { scene=scene.compatible } else { scene.setDesign(design) }
      }
      let filtered=ModWorkspace(project:project,active:active,map:scene,mode:mode,extras:data,binaries:binaries)
      return try filtered.cookFiles(engine,textures:textures,terrain:terrain)
    }
    if let programs=extras.blockPrograms {
      guard extras.customGround == nil else { throw Problem("Separa la lógica de otros mods de la ciudad independiente.") }
      for (id,raw) in programs {
        guard project.mods[id] != nil, id != active else { throw Problem("Revisa el mod del programa de bloques · "+id) }
        try BuildingProfile.checkTargets(raw,scene:map.scene,objects:[],catalog:engine.catalog,types:[])
        try BuildingProfile.validate(raw,scene:map.scene,objects:[])
      }
    }
    if let raw = extras.behaviors {
      try BuildingProfile.checkTargets(raw,scene:map.scene,objects:extras.customGround == nil ? map.layout.objects + extras.instances : [],catalog:engine.catalog, types:extras.definitions)
    }
    if extras.typeLogic?.isEmpty == false && extras.customGround != nil {
      throw Problem("La escena independiente no registra tipos con lógica propia.")
    }
    if extras.customGround != nil { return try CityPlan(self,engine).compile(engine.folder,self) }
    if let raw = extras.behaviors {
      if !extras.definitions.isEmpty,
         let doc=try JSONSerialization.jsonObject(with:Data(raw.utf8)) as? [String:Any], doc["building"] != nil {
        throw Problem("El alta basada en Taller no se puede combinar con tipos nuevos. Desmarca Edificio propio en Lógica del mod o sepáralos en proyectos distintos.")
      }
      try BuildingProfile.validate(raw,scene:map.scene,
                                   objects:map.layout.objects + extras.instances)
    }
    try validate(engine, strict: true)
    guard let city = engine.maps.first(where: { $0.id == map.scene }) else { throw Problem("Mapa desconocido.") }
    try city.checkFramework(map)
    if city.preset == nil, let r = map.layout.rules,
       modes[r.mode] == nil || r != InitialRules(scenario:"custom",mode:r.mode) {
      throw Problem("En Infinito solo se exporta el modo de la red. Guarda el proyecto y restaura las demás reglas de Inicio en una copia antes de exportar.")
    }
    try checkObjectLayers(engine,city)
    let roles = (map.layout.objects + extras.instances).filter { $0.enabled && $0.role != nil }
    guard roles.filter({ $0.role?.kind == .generator }).count <= 1 else {
      throw Problem("Elige un único modelo para el generador central.")
    }
    for o in roles {
      switch o.role!.kind {
      case .housing, .building:
        guard o.lot(engine.construction.lots) != nil else {
          throw Problem(o.name + " · La plantilla solo está disponible en el diseño. Elige una con sector compatible.")
        }
        guard o.polar != nil else {
          throw Problem(o.name + " · En Propiedades pulsa Ajustar aquí o Buscar hueco cercano y comprueba la calle.")
        }
      case .resource:
        guard ObjectRole.gatherable.contains(o.role!.template) else {
          throw Problem(o.name + " · Elige una pila de madera, carbón, acero o núcleos de vapor.")
        }
      case .generator:
        let grid = Polar(engine.construction, city, map, mode)
        guard grid.distance(o.pos) < 0.002, abs(o.elevation) < 0.002 else {
          throw Problem(o.name + " · Sitúa el modelo en el centro del generador a altura cero.")
        }
      default: break
      }
    }
    var files = try SystemRecipe.files(extras.systems,active,engine.folder)
    if let logic=extras.typeLogic, !logic.isEmpty {
      var docs=[String:Any]()
      if let raw=extras.behaviors { docs["main"]=try JSONSerialization.jsonObject(with:Data(raw.utf8)) }
      for (key,raw) in logic {
        guard extras.definitions.contains(where:{$0.id==key}),
              let doc=try JSONSerialization.jsonObject(with:Data(raw.utf8)) as? [String:Any],
              doc["template"] as? String == key, (doc["templates"] as? [String] ?? []).isEmpty,
              doc["building"] == nil else { throw Problem("Destino huérfano o cambiado · "+key) }
        docs[key]=doc
      }
      files["Behaviors/main.json"]=try JSONSerialization.data(withJSONObject:["schema":"FrostBehaviors/2","documents":docs],options:[.sortedKeys])
    } else if let raw = extras.behaviors { files["Behaviors/main.json"] = Data(raw.utf8) }
    if let card = extras.mapOrigin?.endless {
      guard extras.includesTerrain && extras.independent != true else {throw Problem("Conserva el relieve de la ficha de Infinito importada.")}
      files["Maps/" + active + ".frostendless.json"] = try encode(card)
    }
    if extras.independent == true {
      guard map.scene == Valley.base, extras.includesTerrain,
            extras.brushes.contains(where: { $0.field?.absolute == true }),
            !extras.includesMenu, extras.trees == nil, !extras.instances.contains(where: { $0.enabled }),
            project.mods[active]?.changes.isEmpty == true
      else { throw Problem("La novena ficha requiere una base plana o el valle sobre Llanura. Exporta menús, tablas, mallas importadas y jugabilidad por separado.") }
      let title = extras.name.isEmpty ? active : extras.name
      let recipe = ["schema":"FrostEndless/1","name":title,
        "description":title == Valley.title ? "El acorazado quedó varado entre dos cordilleras. Los bosques rodean el paso y las vetas se reparten entre sus dos extremos." : "Mapa experimental de Infinito.",
        "info":title == Valley.title ? "Carbón al noroeste. Hierro al sureste." : "Escena independiente de FrostEditor."]
      files["Maps/" + active + ".frostendless.json"] = try encode(recipe)
    }
    if extras.includesMenu, let raw = extras.menu {
      guard var plan = try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String:Any] else { throw Problem("Diseño de menú incompatible.") }
      if var pages = plan["pages"] as? [String:Any] {
        pages.removeValue(forKey: "settings")
        plan["pages"] = pages
      }
      files["Menu/" + active + ".frostmenu.json"] = try JSONSerialization.data(withJSONObject: plan, options: [.sortedKeys, .withoutEscapingSlashes])
    }
    if extras.includesTerrain {
      files["Maps/" + active + ".frostterrain"] = try terrain ?? terrainDelta(engine.folder)
    }
    if let trees = extras.trees {
      let data = Data(trees.utf8)
      let tree = try JSONSerialization.jsonObject(with: data) as? [String: Any]
      let changes = tree?["changes"] as? [[String: Any]] ?? []
      let sections = Set(changes.map { change -> String in
        switch change["type"] as? String {
        case "law", "category": return "Laws"
        case "tech", "tab": return "Technologies"
        case "event", "dilemma": return "Events"
        default: return "Campaigns"
        }
      })
      let section = sections.count == 1 ? sections.first! : "Campaigns"
      files[section + "/" + active + ".frosttree.json"] = data
    }
    var scene = map.withStreetMode(city,mode)
    if var d = scene.design {
      d.objects.removeAll { !$0.enabled || localDecoration($0,engine) }
      if let o = d.objects.first(where: { $0.role == nil && $0.amount != 1 }) {
        throw Problem("\(o.name) · FrostMaps requiere una cantidad de 1 por objeto. Ajusta la cantidad o desactívalo en el mapa.")
      }
      if d == MapDesign() { scene = scene.compatible } else { scene.setDesign(d) }
    }
    if scene.hasContent && extras.campaign == nil {
      let bytes = try encode(scene)
      _ = try engine.loadMap(bytes)
      files["Maps/" + active + scene.suffix] = bytes
    }
    let imported = packagedInstances
    if !extras.definitions.isEmpty {
      guard imported.isEmpty, extras.independent != true else {
        throw Problem("Exporta los tipos nuevos sin instancias importadas activas ni mapas independientes. Elige la malla desde la ficha del tipo.")
      }
      var types = extras.definitions
      for i in types.indices where !types[i].asset.isEmpty {
        types[i].asset = "ff_static_" + types[i].asset.lowercased().replacingOccurrences(of:"-",with:"")
      }
      files["Buildings/Types.json"] = try encode(types)
    }
    if !imported.isEmpty || !extras.typeAssets.isEmpty {
      var layout = scene.layout
      let atlases = try textures ?? staticTextures(engine.folder)
      for asset in Set(imported.map(\.asset)).union(extras.typeAssets) {
        let suffix = "_" + asset.lowercased().replacingOccurrences(of: "-", with: "")
        guard let mesh = binaries[asset], let dds = atlases[asset] else {
          throw Problem("Revisa la malla, el albedo y la cantidad de una unidad por instancia de " + asset)
        }
        files["Assets/Static" + suffix + ".mesh"] = mesh
        files["Assets/Albedo" + suffix + ".dds"] = dds
        if let material = atlases["material/" + asset] {
          files["Assets/Material" + suffix + ".dds"] = material
        }
        if let options = extras.assets.first(where: { $0.id == asset })?.snow {
          files["Assets/Snow" + suffix + ".json"] = try encode(options)
        }
      }
      if !imported.isEmpty {
      for o in imported {
        guard o.role != nil || o.amount == 1 else { throw Problem("Ajusta la cantidad de " + o.name) }
        let suffix = "_" + o.asset.lowercased().replacingOccurrences(of:"-",with:"")
        layout.objects.append(Placed(id:o.id, asset:"ff_static" + suffix, name:o.name, pos:o.pos,
                                     rotation:o.rotation, scale:o.scale, elevation:o.elevation,
                                     solid:o.solid, amount:o.amount, footprint:o.footprint, polar:o.polar, role:o.role))
      }
      scene.setDesign(layout)
      scene = scene.withStreetMode(city, mode)
      files["Maps/" + active + ".frostmap.json"] = nil
      files["Maps/" + active + scene.suffix] = try encode(scene)
      }
    }
    if let draft=extras.campaign {
      var package = try draft.bundle(self,engine,files)
      if let png=draft.coverPNG {
        try CampaignCover.validate(png)
        package["Expansion/cover.png"]=png
      }
      if let card=draft.expansionCard, !card.isEmpty { package["Expansion/card.json"]=try encode(card) }
      return package
    }
    if files.isEmpty, project.mods[active]?.changes.isEmpty == true, !excluded(engine).isEmpty {
      throw Problem("Solo hay cambios locales en \(active) · " + excluded(engine).joined(separator: ", ")
        + ". Guarda el proyecto y añade un cambio compatible para probarlo o exportarlo.")
    }
    let bundles = try engine.bundleFiles(project, primary: active, title: extras.name,
                                         author: extras.author, additions: files, programs: extras.blockPrograms ?? [:])
    return Dictionary(uniqueKeysWithValues: bundles.map { ("Mods/" + $0.key, $0.value) })
  }
}
func runCook(
  _ folder: URL, _ files: [String: Data], _ action: CookAction, _ dest: URL?, scripts: [String] = []
) throws -> String {
  if action == .restore { return try editorTool(folder, ["restore"]) }
  let fm = FileManager.default
  let base = EditorRuntime.temporary.appendingPathComponent(UUID().uuidString)
  let stage = base.appendingPathComponent("Output")
  try fm.createDirectory(at: base, withIntermediateDirectories: false)
  defer { try? fm.removeItem(at: base) }
  for (rel, data) in files {
    let path = stage.appendingPathComponent(rel)
    try fm.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: path, options: .withoutOverwriting)
  }
  if !scripts.isEmpty {
    let path = base.appendingPathComponent("scripts.json")
    try encode(scripts).write(to: path)
    _ = try editorTool(folder, ["syntax", path.path])
  }
  let report = try editorTool(folder, [action == .scene ? "check" : action.rawValue, stage.path])
  if let dest, action == .scene {
    guard let data = files.first(where: { $0.key.hasSuffix(".frostscene") })?.value else {
      throw Problem("Falta la escena de ciudad.")
    }
    try data.write(to:dest,options:.atomic)
  } else if let dest, action == .zip {
    try Data(contentsOf: base.appendingPathComponent("export.zip")).write(
      to: dest, options: .atomic)
  }
  return report
}
extension Studio {
  private func failedCook(_ message:String) {
    validationStamp=nil
    validationFailed=true
    validationSummary=message
    report=message
  }
  func cook(_ action: CookAction) {
    guard !busy else { return }
    if action != .restore && extra.customGround != nil && extra.systems != nil {
      failedCook("Exporta los sistemas por separado de la ciudad independiente FrostCity.")
      return
    }
    if extra.campaign != nil && (action == .play || action == .scene) {
      report="Valida y exporta la campaña en Guía. La instalación de campañas se hace aparte para proteger las partidas."
      section = .guide; guideStep = 7; return
    }
    if action != .restore,extra.pendingBlocks > 0,
       !dialog("Quedan borradores de bloques sin aplicar","Solo se incluirán los cambios ya aplicados. En Bloques revisa los destinos pendientes (\(extra.pendingBlocks)) y pulsa Aplicar al mod.","Continuar con lo aplicado") {return}
    if action == .play, let notice=developmentNotice { report=notice; return }
    let token = revision
    let snapshot = work
    let folder = engine.folder
    if action != .restore && snapshot.extras.customGround != nil {
      do { try finishCook(action,snapshot,nil) }
      catch { failedCook(error.localizedDescription) }
    } else if action != .restore && (snapshot.extras.includesTerrain || !snapshot.extras.typeAssets.isEmpty || !snapshot.packagedInstances.isEmpty) {
      busy = true
      report = snapshot.extras.includesTerrain ? "Calculando los cambios del terreno…" : "Generando mapas PBR, albedos y niveles de detalle…"
      DispatchQueue.global(qos: .userInitiated).async {
        let resources = Result { () -> ([String: Data],Data?) in
          let patch = snapshot.extras.includesTerrain
            ? try snapshot.terrainDelta(folder) : nil
          return (try snapshot.staticTextures(folder),patch)
        }
        DispatchQueue.main.async {
          self.busy = false
          guard token == self.revision else { return }
          do {
            let (atlas,patch) = try resources.get()
            try self.finishCook(action, snapshot, atlas, patch)
          }
          catch { self.failedCook(error.localizedDescription) }
        }
      }
    } else {
      do { try finishCook(action, snapshot, nil) }
      catch { failedCook(error.localizedDescription) }
    }
  }

  private func finishCook(_ action: CookAction, _ snapshot: ModWorkspace, _ textures: [String: Data]?, _ patch: Data? = nil) throws {
      let folder = engine.folder
      if action != .restore && snapshot.extras.customGround != nil {
        try snapshot.extras.campaign?.checkScope(snapshot,engine)
      }
      let cityPlan = action != .restore && snapshot.extras.customGround != nil ? try CityPlan(snapshot,engine) : nil
      let files = action == .restore || cityPlan != nil ? [:] : try snapshot.cookFiles(engine, textures: textures, terrain: patch)
      let local = action == .restore ? [] : snapshot.excluded(engine)
      let omitted = local.isEmpty ? "" : "\n"+authorText("Solo en el proyecto","Project only")+" · " + local.map{tr($0)}.joined(separator: ", ")
      let target = engine.maps.first { $0.id == snapshot.map.scene }
      let warning = (cityPlan != nil ? "" : snapshot.extras.independent == true ? Valley.warning : snapshot.extras.includesTerrain ? "\n" + (target?.terrainScope ?? "") : "")
        + (action == .restore || snapshot.extras.definitions.isEmpty ? "" : "\nTipos experimentales · Frost162 en Mac · \(snapshot.extras.requiresDevelopmentProfile ? "perfil dev1, solo para validar y exportar. No instalar en el juego." : "FrostFramework 0.6 en Mac. Para Windows consulta el resultado de la exportación.")")
        + (action == .restore ? "" : BuildingProfile.capabilityWarning(snapshot.extras.behaviors))
      if action == .play {
        guard
          dialog(
            "¿Preparar una prueba en Frostpunk?",
            cityPlan != nil ? "Con el juego cerrado, se preparará la ciudad en Mods. Abre Infinito → Resistencia → " + cityPlan!.title + ". Cierra el juego y pulsa Retirar prueba." + warning + omitted :
            snapshot.extras.independent == true ? Valley.warning + " Al terminar, cierra el juego y pulsa Retirar prueba." + omitted :
            files.keys.contains(where: { $0.hasSuffix(".frostmenu.json") }) && files.keys.allSatisfy({ $0.hasSuffix(".frostmenu.json") || $0.hasSuffix("/mod.json") }) ?
              "Se abrirá Frostpunk con el menú temporal. Revisa las pantallas sin iniciar una partida. Cierra el juego y pulsa Retirar prueba." + omitted :
            "Con el juego y FrostShell cerrados, se instalará una carpeta temporal por mod en Mods y se abrirá Frostpunk. Se apartará temporalmente un diseño suelto de la misma escena. Si pertenece a otro mod, desactiva ese mod primero. Al terminar debes pulsar Retirar prueba. Usa una partida nueva de "
              + (target?.name(snapshot.mode) ?? "") + "." + warning + omitted, "Preparar y abrir")
        else { return }
      }
      var output: URL?
      let delivery = ReleaseTarget(snapshot.extras)
      let native = action == .zip && delivery == .siteFolder
      if native {
        let picker = NSOpenPanel()
        picker.canChooseFiles=false; picker.canChooseDirectories=true
        picker.canCreateDirectories=true; picker.prompt=authorText("Crear copia","Create copy")
        picker.message=authorText("Elige la carpeta donde crear una copia de Site113. Conserva el ID de la beta. No instales ambas a la vez.",
                                  "Choose a folder for the Site113 copy. It keeps the beta ID. Install only one version at a time.") + omitted
        guard picker.runModal() == .OK, let url=picker.url else { return }
        output = try SiteKit.destination(url)
      } else if action == .zip || action == .scene {
        var details = warning + omitted
        if action == .scene && snapshot.extras.behaviors != nil {
          details += "\n"+authorText("La escena suelta omite la lógica. Exporta el ZIP para incluirla.",
                                    "A standalone scene omits logic. Export the ZIP to include it.")
        }
        if usesLocalMotion { details += "\n"+authorText("MacCity/dev1 · Solo para pruebas en el editor. No lo instales en el juego.",
                                                     "MacCity/dev1 · For editor tests only. Do not install in the game.") }
        let title=action == .scene ? authorText("Revisar la escena","Review scene") : tr("Revisar el contenido del ZIP")
        if !details.isEmpty && !dialog(title, details, "Continuar") {
          return
        }
        let save = NSSavePanel()
        save.allowedContentTypes = action == .scene ? [UTType(filenameExtension:"frostscene") ?? .data] : [.zip]
        if let message=delivery.guidance {save.message=message}
        save.nameFieldStringValue = snapshot.active + "-" + (snapshot.project.mods[snapshot.active]?.version ?? "1.0.0") + (action == .scene ? ".frostscene" : ".zip")
        guard save.runModal() == .OK, let url = save.url else { return }
        try ReleaseReview.checkDestination(url,development:developmentNotice != nil)
        output = url
      }
      let dest = output
      let token = revision
      busy = true
      report = cityPlan == nil ? "Comprobando FrostFramework…" : "Compilando la ciudad, el relieve y la ficha de Infinito…"
      DispatchQueue.global(qos: .userInitiated).async {
        let result = Result {
          let output = try cityPlan?.compile(folder,snapshot) ?? files
          let summary = try runCook(
            folder, output, native ? .check : action, native ? nil : dest,
            scripts: cityPlan == nil ? snapshot.extras.rows.filter { $0.kind == .script }.map(\.field) : [])
          if native, let dest {
            try SiteKit.publish(output,to:dest)
            return summary + "\nCopia verificada · " + dest.path
          }
          return summary
        }
        DispatchQueue.main.async {
          self.busy = false
          guard action == .play || action == .restore || token == self.revision else { return }
          do {
            let summary = try result.get()
            if token == self.revision {
              self.report = summary + warning + omitted
              if action == .check || action == .zip {
                self.validationSummary = self.report
                self.validationStamp = token
                self.validationFailed = false
              }
            }
            if let dest { NSWorkspace.shared.activateFileViewerSelecting([dest]) }
            if action == .play {
              let url = EditorRuntime.app
              NSWorkspace.shared.openApplication(
                at: url, configuration: NSWorkspace.OpenConfiguration()
              ) { _, error in
                if let error {
                  DispatchQueue.main.async {
                    self.report = error.localizedDescription + " · Pulsa Retirar prueba."
                  }
                }
              }
            }
          } catch { self.failedCook(error.localizedDescription) }
        }
      }
  }
}
struct PlayPane: View {
  @ObservedObject var s: Studio
  @State private var command = "print(type(gLiquidEngine))"
  @State private var output = ""
  @State private var history = ""
  @State private var log = ""
  @State private var monitor = false
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(tr("Probar en Frostpunk")).font(.title.bold())
      if s.extra.includesTerrain {
        Label(tr(s.extra.independent == true ? Valley.warning : s.city.terrainScope),systemImage:"mountain.2").foregroundStyle(amber)
      }
      if let notice=s.developmentNotice {
        Text(tr(notice)).foregroundStyle(amber)
      } else {
        Text(
          tr(s.extra.customGround != nil ? CustomGround.notice : s.extra.independent == true ? "Selecciona Infinito y recorre las fichas. Para retirar la prueba, cierra Frostpunk y FrostShell." : "Cierra Frostpunk y FrostShell antes de preparar o retirar la prueba. Inicia una partida nueva de \(s.city.name(s.rules.mode)). Para usar la consola, deja el juego abierto."
        )).foregroundStyle(dim)
      }
      let local = s.work.excluded(s.engine)
      if !local.isEmpty {
        Text(tr("Solo en el proyecto · " + local.joined(separator: ", "))).foregroundStyle(amber).lineLimit(2)
      }
      HStack {
        Button(tr("Preparar y abrir…")) { s.cook(.play) }.buttonStyle(.borderedProminent)
          .disabled(s.developmentNotice != nil)
        Button(tr("Retirar prueba")) { s.cook(.restore) }
        let runtime = gameFolder.appendingPathComponent("FrostFramework/Runtime")
        if FileManager.default.fileExists(atPath: runtime.appendingPathComponent("FrostEditor-Roles.json").path) {
          Label(tr("Se retirará solo la prueba de funciones"), systemImage: "house").foregroundStyle(ice)
        } else if FileManager.default.fileExists(atPath: runtime.appendingPathComponent("FrostEditor-Test.json").path) {
          Label(tr("Prueba pendiente de retirada"), systemImage: "exclamationmark.triangle")
            .foregroundStyle(amber)
        }
      }.disabled(s.busy)
      Divider()
      HStack {
        Text(tr("FrostBridge")).font(.title3.bold())
        Button(tr("Estado")) { call(["status"]) }
        Button(tr("Registro")) { call(["logs"]) }
        Toggle(tr("Seguir ConsoleOutput"), isOn: $monitor)
      }.disabled(s.busy)
      ScrollView {
        VStack(alignment: .leading, spacing: 10) {
          if !output.isEmpty { Text(verbatim: output) }
          if !history.isEmpty {
            DisclosureGroup(tr("Respuestas anteriores")) { Text(verbatim: history).foregroundStyle(dim) }
          }
          if monitor {
            Divider()
            Text(tr("ConsoleOutput · Puede corresponder a una sesión anterior")).foregroundStyle(amber)
            Text(verbatim: log)
          }
        }.font(.system(.caption, design: .monospaced)).textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading).padding(10)
      }.frame(maxWidth: .infinity, maxHeight: .infinity).card()
      HStack {
        Menu(tr("Ejemplos")) {
          ForEach(s.extra.rows.filter { $0.kind == .script }) { row in
            Button(tr(row.key)) { command = row.field }
          }
          Button(tr("Consultar motor")) { command = "print(type(gLiquidEngine))" }
          Button(tr("Consultar cámara y clima")) {
            command = "print(type(BaseCamera), type(SetWeather))"
          }
          Button(tr("Panel de depuración")) { command = "ShowDebugButtonsPanel()" }
          Button(tr("Fijar 200 de madera")) { command = "SetResource(\"Wood\", 200)" }
          Button(tr("Fijar 500 de carbón")) { command = "SetResource(\"Coal\", 500)" }
        }.fixedSize()
        TextField(tr("Lua local"), text: $command)
        Button(tr("Ejecutar…")) {
          if dialog(
            "¿Enviar Lua a la sesión actual?",
            "Solo en una ciudad de prueba activa. Los cambios pueden persistir. SetResource fija la cantidad y puede aumentar la capacidad.\n\n"
              + command, "Enviar una vez")
          {
            call(["lua", command])
          }
        }.disabled(s.busy || command.isEmpty || command.utf8.count > 4096)
      }
    }.task(id: monitor) {
      if !monitor {
        log = ""
        return
      }
      while !Task.isCancelled {
        let text = await Task.detached(priority: .utility) { Self.tail() }.value
        if Task.isCancelled { return }
        log = text
        do { try await Task.sleep(for: .seconds(2)) } catch { return }
      }
    }
  }
  nonisolated static func tail() -> String {
    let path = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
      "Library/Application Support/11bitstudios/Frostpunk/ConsoleOutput.html")
    do {
      let handle = try FileHandle(forReadingFrom: path)
      defer { try? handle.close() }
      let end = try handle.seekToEnd()
      try handle.seek(toOffset: end > 32768 ? end - 32768 : 0)
      let bytes = try handle.read(upToCount: 32768) ?? Data()
      return String(decoding: bytes, as: UTF8.self).replacingOccurrences(of: "<br>", with: "\n")
        .replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression).split(
          separator: "\n"
        ).suffix(35).joined(separator: "\n")
    } catch { return error.localizedDescription }
  }
  func call(_ args: [String]) {
    guard !s.busy else { return }
    let label = args[0] == "lua" ? "Lua" : args[0] == "logs" ? "Registro" : "Estado"
    s.report = ""
    let stamp = Date.now.formatted(date: .omitted, time: .standard)
    if !output.isEmpty { history = String((output + "\n\n" + history).prefix(32000)) }
    output = "\(stamp) · \(label) · Esperando respuesta…"
    s.busy = true
    let folder = s.engine.folder
    DispatchQueue.global(qos: .userInitiated).async {
      let text: String
      do { text = try editorTool(folder, args) } catch { text = error.localizedDescription }
      DispatchQueue.main.async {
        output = "\(stamp) · \(label)\n" + String(text.suffix(32000))
        s.busy = false
      }
    }
  }
}


extension Placed {
  func layerWarning(_ model:MapAsset?,_ builders:Bool,_ variant:String?) -> String? {
    if builders, polar == nil, role?.kind != .generator {
      return tr("La capa de objetos libres está oculta en Constructores. Desactiva el objeto o cambia de modo.")
    }
    if role == nil, let variant, model?.mapHidden?.contains(variant)==true {
      return tr("Este objeto está oculto en la variante actual. Elige la variante con recursos o desactívalo.")
    }
    return nil
  }
}
