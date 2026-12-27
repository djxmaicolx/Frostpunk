import SwiftUI

enum MapTool: String, CaseIterable {
  case maps = "Mapas"
  case assets = "Objetos"
  case streets = "Calles"
  case zones = "Zonas"
  case start = "Inicio"
}
extension Studio {
  var design: MapDesign { maps.now.layout }
  var zones: [[[Double]]] { design.zones ?? city.rings }
  var activeObject: Placed? { allObjects.first { $0.id == selected } }
  var landmarks: [Landmark] {
    city.anchors.compactMap { a in
      if let g = extra.customGround, g.imported && !g.roots.contains(a.id) { return nil }
      if let p = design.anchors[a.id] { return Landmark(id: a.id, name: a.name, pos: p) }
      return a.id.hasPrefix("new-") ? nil : a
    }
  }
  var rules: InitialRules {
    design.rules ?? city.preset ?? InitialRules(scenario: "custom", mode: mode)
  }
  func resetTools() {
    scenePast.removeAll(); sceneFuture.removeAll(); invalidate()
    tool = .maps
    redoBrush=[]
    zone = 0
    vertex = nil
    anchor = nil
    selected = nil
  }
  func updateDesign(_ change: (inout MapDesign) -> Void) {
    var f = maps.now
    var d = f.layout
    change(&d)
    if d == f.layout { return }
    for o in f.layout.objects where extra.locked.contains(o.id) {
      if !d.objects.contains(o) {inform(Problem("Desbloquea primero "+o.name+" en Jerarquía."));return}
    }
    if d.rules == nil && city.preset == nil && (f.design == nil || d.streets != nil || d.objects.contains { $0.polar != nil }) {
      d.rules = InitialRules(scenario: "custom", mode: mode)
    }
    let center=grid.net.id
    if d.anchors[center] != f.layout.anchors[center] && (d.objects+extra.instances).contains(where:{$0.polar != nil}) {
      inform(Problem("Retira los edificios ajustados antes de mover el centro de la malla."))
      return
    }
    f.setDesign(d)
    do {
      try engine.validateDesign(d, city: city)
      try Polar(extra.construction(engine,city),city,f,mode,imported:extra.instances).validateStreets()
      guard try encode(f).count <= 1_048_576 else {
        throw Problem("El diseño supera 1 MB. Reduce el número de objetos.")
      }
      maps.now = f
    } catch { inform(error) }
  }
  func moveStockpile(_ item:Placed,toAnchor id:String) {
    guard !extra.locked.contains(item.id),
          let index=design.objects.firstIndex(of:item),engine.assets[item.asset]?.source=="Stockpiles",
          city.landmarks.contains(where:{$0.name=="Almacén" && $0.id==id}) else {return}
    // Use one undo step and keep the duplicate clear of its source on export.
    updateDesign {
      $0.anchors[id]=item.pos
      $0.objects[index].enabled=false
    }
  }

  func addAsset(_ key: String, at p: [Double], auto:Bool=false) -> Bool {
    guard !trial.active else {return false}
    if extra.assets.contains(where:{$0.id==key}) {return placeImport(key,p)}
    guard let asset = engine.assets[key], validPosition(p) else { return false }
    var o = Placed(
      asset: key, name: asset.name, pos: p,
      solid: !["Ambiente", "Jugabilidad"].contains(asset.group),
      footprint: engine.footprints[key] ?? [-2, -2, 2, 2], role:extra.customGround == nil ? asset.mapRole : nil)
    if let role=o.role {o.solid=[.housing,.building,.resource,.generator].contains(role.kind)}
    if key == Landship.id {
      o.scale = 0.34
      if auto && city.id == "0d8ed6c5" { o.pos = [21,23]; o.rotation = -34 }
    }
    if extra.customGround == nil, o.lot(engine.construction.lots) != nil {
      do {
        if auto {o.pos=grid.point(grid.radius(grid.minimum(o))+5,0)}
        o=try grid.snap(o,turn:0,search:auto,preferRoad:auto)
      } catch {inform(error);return false}
    }
    guard allowed(o) else{return false}
    updateDesign { $0.objects.append(o) }
    guard design.objects.last?.id == o.id else { return false }
    selected = o.id
    tool = .assets
    filter = "Todos"
    return true
  }
  func replaceObject(_ o: Placed) {
    guard let old = allObjects.first(where: { $0.id == o.id }), allowed(o) else { return }
    if extra.customGround == nil && o.enabled && o.lot(engine.construction.lots) != nil && (o.pos != old.pos || o.polar != nil) {
      fitBuilding(o)
    } else { storeObject(o) }
  }
  func storeObject(_ o: Placed, copy: Bool = false) {
    guard !trial.active,allowed(o) else {return}
    do {
      try o.validateRole(engine)
      if engine.assets[o.asset] == nil {
        guard validPosition(o.pos),abs(o.elevation)<=1000,abs(o.rotation)<=360,(0.05...20).contains(o.scale),
          !o.name.isEmpty, o.name.count<=255, o.footprint.count==4,
          o.footprint.allSatisfy({abs($0)<=10000}),o.footprint[0]<o.footprint[2],o.footprint[1]<o.footprint[3]
        else { throw Problem("Revisa el nombre, las coordenadas, la huella y la escala.") }
        var instances = extra.instances
        if copy {
          instances.append(o)
        } else if let i=instances.firstIndex(where:{$0.id==o.id}) { instances[i]=o }
        try Polar(extra.construction(engine,city),city,maps.now,mode,imported:instances).validateStreets()
        extra.instances=instances
      } else if copy { updateDesign { $0.objects.append(o) } }
      else if let i=design.objects.firstIndex(where:{$0.id==o.id}) {updateDesign { $0.objects[i]=o }}
      if copy && allObjects.contains(o) { selected=o.id }
    } catch { inform(error) }
  }
  func setZone(_ ring: [[Double]], at i: Int) {
    guard zones.indices.contains(i), ring.allSatisfy(validPosition),
      Placement.valid(ring, original: city.rings.indices.contains(i) ? city.rings[i] : nil)
    else {
      inform(Problem("El contorno debe tener área y no puede cruzarse ni repetir puntos."))
      return
    }
    var all = zones
    all[i] = ring
    updateDesign { $0.zones = all == city.rings ? nil : all }
  }
  func moveVertex(_ point: [Double]) {
    guard zones.indices.contains(zone), let vertex, zones[zone].indices.contains(vertex) else {
      return
    }
    var ring = zones[zone]
    if city.rings.indices.contains(zone), city.rings[zone].count == ring.count {
      let original = city.rings[zone]
      for i in original.indices
      where original[i] == original[vertex] && ring[i] == ring[vertex] && i != vertex {
        ring[i] = point
      }
    }
    ring[vertex] = point
    setZone(ring, at: zone)
  }
}
struct MapSidebar: View {
  @ObservedObject var s: Studio
  var body: some View {
    if s.trial.active {TrialSidebar(s:s)}
    else {VStack(spacing: 0) {
      Picker(tr("Herramientas"), selection: $s.tool) {
        ForEach(MapTool.allCases, id: \.self) { Text(tr($0.rawValue)).tag($0) }
      }.labelsHidden().pickerStyle(.segmented).controlSize(.small).padding(.vertical,10).padding(.horizontal,4)
      Divider()
      HStack{
        Button {
            if s.tool == .streets {s.setStreetTool(false)}
            s.outliner.toggle();s.painting=false
        } label:{Label(tr("Jerarquía"),systemImage:"list.bullet.indent")}.foregroundStyle(s.outliner ? ice:dim)
        Button {
            if s.tool == .streets {s.setStreetTool(false)}
            s.painting.toggle();s.outliner=false
        } label:{Label(tr("Pincel"),systemImage:"paintbrush")}.foregroundStyle(s.painting ? ice:dim)
      }.buttonStyle(.plain).padding(.vertical,8)
      Divider()
      Button { s.openProjectBlocks(.map) } label: {
        Label(tr("Programar mapa"),systemImage:"puzzlepiece.extension").frame(maxWidth:.infinity)
      }.buttonStyle(GameButton()).padding(.horizontal,10).padding(.bottom,8)
      if s.outliner {SceneTree(s:s)}
      else if s.painting {BrushPanel(s:s)}
      else {switch s.tool {
      case .maps: CityList(s: s)
      case .assets:
        if let o = s.allObjects.first(where:{$0.id==s.selected}) {
          ObjectInspector(s: s, object: o).id(o.id).disabled(s.extra.locked.contains(o.id))
        } else {
          AssetList(s: s)
        }
      case .streets: StreetInspector(s:s)
      case .zones: ZoneInspector(s: s)
      case .start: StartPane(s: s)
      }}
    }.frame(width: s.tool == .assets && s.activeObject.flatMap({s.selectorID($0)}) != nil && !s.outliner && !s.painting ? 384 : 268).background(GameSurface())}
  }
}
struct AssetTile: View {
  let asset: MapAsset, folder: URL
  let local: Bool
  var legacy=false
  var hiddenInVariant=false
  var freeGeometry=false
  var instance:Placed?
  var tag:String {
    if freeGeometry {return asset.parts.isEmpty ? "Solo local" : "Malla estática"}
    if hiddenInVariant {return "Otra variante"}
    if legacy {return "Sin función"}
    if local {return "Solo local"}
    return instance?.role?.kind.rawValue ?? asset.placementLabel
  }
  var body: some View {
    VStack(spacing: 4) {
      if !asset.parts.isEmpty,
        let image = NSImage(
          contentsOf: folder.appendingPathComponent("Thumbnails/" + asset.id + ".png"))
      {
        Image(nsImage: image).resizable().scaledToFit().frame(height: 70)
      } else {
        Image(systemName: asset.icon).font(.system(size: 26)).foregroundStyle(amber).frame(
          height: 70)
      }
      Text(tr(asset.name)).font(.system(size: 11, weight: .medium)).multilineTextAlignment(.center)
        .lineLimit(2).frame(height: 29)
    }.padding(5).frame(maxWidth: .infinity).card().contentShape(Rectangle())
      .overlay(alignment: .topTrailing) {
        Text(tr(tag)).font(.caption2.bold()).foregroundStyle(local ? amber:ice)
          .padding(3).background(ink, in: RoundedRectangle(cornerRadius: 4)).padding(3)

      }
      .accessibilityElement(children:.ignore)
      .accessibilityLabel(tr(asset.name)+" · "+tr(tag))
      .help([asset.source,asset.id,tr(asset.restriction ?? asset.mapWarning ?? asset.placementLabel)].joined(separator:" · "))
  }
}
struct AssetList: View {
  // La cota del origen en Builders es el fondo del pozo.
  var insertion:[Double] {s.city.id=="0d8ed6c5" ? [55,22]:s.grid.center}
  @ObservedObject var s: Studio
  var builders:Bool {s.city.preset == nil && s.rules.mode=="Builders"}
  func sector(_ a:MapAsset)->Bool {
    s.engine.construction.lots[a.id] != nil || a.mapRole?.kind == .housing || a.mapRole?.kind == .building
  }
  func hidden(_ a:MapAsset,_ builders:Bool,_ variant:String)->Bool {
    (builders && !sector(a)) || a.mapHidden?.contains(variant)==true
  }
  var entries: [MapAsset] {
    let builders=self.builders,variant=s.city.id+"/"+s.sceneVariant
    let terms=s.objectQuery.split(whereSeparator:{$0.isWhitespace}).map(String.init)
    let query=terms.joined(separator:" ")
    var exact=Set<String>()
    return s.engine.assets.values.filter { a in
      guard (!s.compatibleOnly || (s.engine.frostMapsAssets.contains(a.id) && !hidden(a,builders,variant))),
            s.assetGroup == "Todas" || a.group == s.assetGroup else {return false}
      if terms.isEmpty {return true}
      // Prefer exact matches in either language since House also matches Bunkhouse.
      let names=[a.name,LibraryText.label(a.name,true),a.id]
      if names.contains(where:{$0.localizedCaseInsensitiveCompare(query) == .orderedSame}) {
        exact.insert(a.id)
        return true
      }
      let fields=names+[a.source,a.group,tr(a.group),tr(a.placementLabel)]
      return terms.allSatisfy{ term in fields.contains{$0.localizedStandardContains(term)} }
    }.sorted { a,b in
      if exact.contains(a.id) != exact.contains(b.id) {return exact.contains(a.id)}
      // List usable buildings before construction stages and decorative parts.
      if s.assetGroup=="Construcciones" {
        let playableA=sector(a),playableB=sector(b)
        if playableA != playableB {return playableA}
      }
      let compare = a.name.localizedStandardCompare(b.name)
      return compare == .orderedSame ? a.id < b.id : compare == .orderedAscending
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      ResourceAccess(s:s,models:true)
      Search(text: $s.objectQuery, prompt: "Nombre, categoría o ID")
      Picker(tr("Categoría"), selection: $s.assetGroup) {
        ForEach(
          [
            "Todas", "Importados", "Naturaleza", "Recursos", "Construcciones", "Infraestructuras", "Decoración",
            "Ambiente", "Jugabilidad", "Personajes", "Auxiliares",
          ], id: \.self
        ) { Text(tr($0)).tag($0) }
      }.labelsHidden().frame(maxWidth: .infinity)
      Toggle(tr("Solo compatibles con FrostMaps"),isOn:$s.compatibleOnly).font(.caption)
      if builders {
        Text(tr("En Constructores solo se ven edificios con sector. Para usar mallas estáticas, elige Resistencia o Apacible."))
          .font(.caption).foregroundStyle(amber)
      } else if s.engine.assets.values.contains(where:{$0.mapHidden?.contains(s.city.id+"/"+s.sceneVariant)==true}) {
        Text(tr("Algunos modelos solo se ven en la variante con recursos.")).font(.caption).foregroundStyle(amber)
      }
      if s.showGrid && s.grid.autumn {
        Label(tr("Anillos 0–5 reservados para el generador. El puesto de recolección admite el anillo 0."),systemImage:"circle.dashed")
          .font(.caption).foregroundStyle(amber)
      }
      Text(tr(s.extra.customGround == nil ? "Arrastra o pulsa para colocar. Las mallas estáticas solo aportan el aspecto." : "FrostCity usa la geometría libre sin sector ni función."))
        .font(.caption).foregroundStyle(dim)
      let results = entries
      if s.assetGroup=="Infraestructuras" || (!s.objectQuery.isEmpty &&
          (results.contains{$0.kind=="road"} || ["calle","street","camino","road"].contains(s.objectQuery.lowercased()))) {
        Button {s.setStreetTool(true)} label: {
          Label(tr("Dibujar calles"),systemImage:"road.lanes").frame(maxWidth:.infinity)
        }.buttonStyle(GameButton()).help(tr("Usa Calles para trazar una vía jugable."))
      }
      if results.contains(where: { $0.id == Landship.id }) && (results.count < 10 || s.assetGroup == "Decoración") {
        Text(tr("Acorazado · Acero · Modelo base de Invernia · 0.5")).font(.caption).foregroundStyle(amber)
      }
      let imported = s.extra.assets.filter {
        !s.compatibleOnly && ["Todas","Importados"].contains(s.assetGroup) && !$0.png && (s.objectQuery.isEmpty || $0.name.localizedStandardContains(s.objectQuery))
      }
      let count = results.count + imported.count
      Text(tr(count == 1 ? "1 elemento" : "\(count) elementos")).captionStyle()
      if count==0 {
        Button(tr("Quitar filtros")) {s.objectQuery="";s.assetGroup="Todas";s.compatibleOnly=false}
      }
      ScrollView {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
          ForEach(imported) { a in
            Button { _=s.placeImport(a.id,insertion) } label:{
              VStack{Image(systemName:"cube.transparent").font(.title);Text(tr(a.name)).lineLimit(3)}.frame(maxWidth:.infinity,minHeight:98).card()
            }.buttonStyle(.plain).draggable("frostasset:"+a.id)
          }
          ForEach(results) { a in
            let local = !s.engine.frostMapsAssets.contains(a.id)
            let other = !local && hidden(a,builders,s.city.id+"/"+s.sceneVariant)
            Button { _ = s.addAsset(a.id, at: insertion, auto:true) } label: {
              AssetTile(asset:a,folder:s.engine.folder,local:local,hiddenInVariant:other,freeGeometry:s.extra.customGround != nil)
            }.buttonStyle(.plain)
              .contextMenu {
                if a.kind=="road" {Button(tr("Dibujar calles")) {s.setStreetTool(true)}}
                let parts=a.originalParts
                if let first=parts.first {
                  Button(tr("Comportamiento original")){s.originalSheet=OriginalRequest(id:first,parts:parts)}
                } else {Text(tr("Marcador de diseño · sin plantilla original"))}
              }
              .draggable("frostasset:" + a.id)
          }
        }
      }
      if !s.allObjects.isEmpty {
        let homes = s.allObjects.filter { $0.enabled && ObjectRole.homes.contains($0.buildingID ?? "") }.count
        if homes > 0 { Label(tr("Viviendas · " + String(homes*10) + " plazas"),systemImage:"house").font(.caption) }
        Menu(tr("En el mapa · \(s.allObjects.count)")) {
          ForEach(s.allObjects) { o in
            Button(tr((o.enabled ? "" : "○ ") + o.name + " · " + String(o.id.prefix(4)))) {
              s.selected = o.id
            }
          }
          Divider()
          Menu {
            ForEach(s.allObjects) { o in
              Button(tr(o.name)+" · "+String(o.id.prefix(4)),role:.destructive) {
                s.erasePlaced(o.id)
              }.disabled(!s.canErasePlaced(o.id))
            }
          } label: { Label(authorText("Eliminar del mapa","Remove from map"),systemImage:"trash") }
        }
      }
    }.padding(13)
  }
}
struct ErasePlacedButton: View {
  @ObservedObject var s:Studio
  let id:String
  let name:String
  var compact=false
  var body:some View {
    let label=s.extra.locked.contains(id) ? authorText("Bloqueado","Locked"):tr("Eliminar")
    RemoveFromProject(title:authorText("Eliminar del mapa","Remove from map"),name:name,
                      issue:s.placedRemovalIssue(id),compact:compact,shortTitle:label,
                      detail:authorText("Se conserva el modelo. ⌘Z para deshacer.","The model is kept. Press ⌘Z to undo.")) {
      s.erasePlaced(id)
    }
  }
}
struct ObjectInspector: View {
  @ObservedObject var s: Studio
  let object: Placed
  @State private var draft: Placed?
  func field(_ label: String, _ path: WritableKeyPath<Placed, Double>) -> some View {
    HStack {
      Text(tr(label))
      Spacer()
      TextField(
        tr(label),
        value: Binding(
          get: { (draft ?? object)[keyPath: path] }, set: { draft?[keyPath: path] = $0 }),
        format: .number.precision(.fractionLength(0...5))
      ).frame(width: 96)
    }
  }
  var body: some View {
    let o = draft ?? object
    let a = s.engine.assets[object.asset]
    ScrollView {
      VStack(alignment: .leading, spacing: 10) {
        Button(tr("‹  Biblioteca de objetos")) { s.selected = nil }.buttonStyle(.plain).foregroundStyle(
          ice)
        if let request=s.originalRequest(for:object) {
          Button(tr("Comportamiento original")){s.originalSheet=request}
        }
        if let key=s.selectorID(object) {
          let type=s.extra.definitions.first{$0.id==object.previewType}
          if object.previewType != nil && type?.base != key {
            Text(tr("El tipo de ensayo se retiró o cambió de función. Vuelve a colocarlo.")).foregroundStyle(amber)
          } else {
            s.player(key,type == nil ? object.previewScenario : type?.scenario,type,object).frame(maxWidth:.infinity)
            Divider()
          }
        }
        if let a {
          let local = object.role == nil && !s.engine.exportableAssets.contains(a.id)
          AssetTile(asset:a,folder:s.engine.folder,local:local && s.extra.customGround == nil,legacy:local && a.mapRole != nil && s.extra.customGround == nil,
                    freeGeometry:s.extra.customGround != nil,instance:object)
          if !local, object.enabled, s.extra.customGround == nil,
             let warning=object.layerWarning(a,s.city.preset==nil && s.rules.mode=="Builders",s.city.id+"/"+s.sceneVariant) {
            Text(warning).font(.caption).foregroundStyle(amber)
          }
          if let warning=a.mapWarning {Text(tr(warning)).foregroundStyle(amber).font(.caption)}
          if a.kind=="road" {
            Text(tr("Usa Calles para trazar una vía jugable.")).font(.caption)
            Button(tr("Dibujar calles")) {s.setStreetTool(true)}
          }
          if a.id == Landship.id {
            Text(tr("Dos piezas originales de Invernia · 63.379 triángulos. El visor usa una iluminación aproximada. FrostFramework 0.5 aplica las texturas de acero y los valores neutros a las dos mallas durante la sesión. También puede afectar a la secuencia de Invernia."))
              .font(.caption).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)
          }
          Text(tr("\(a.group) · \(a.id)")).captionStyle()
          if s.extra.customGround != nil {
            Text(tr("FrostCity usa la geometría libre sin sector ni función.")).font(.caption)
          } else if local,let role=a.mapRole {
            Text(tr("Esta instancia se conserva en el diseño. Asígnale una función para incluirla en el ZIP.")).font(.caption).foregroundStyle(amber)
            Button(tr("Usar función de FrostMaps")) {
              var next=object
              next.role=role
              next.amount=1
              next.solid=[.housing,.building,.resource,.generator].contains(role.kind)
              if next.lot(s.grid.lots) != nil {s.fitBuilding(next,search:next.polar==nil)}
              else {next.polar=nil;s.storeObject(next)}
            }.disabled(o != object || s.extra.locked.contains(object.id))
          } else if local {
            Text(tr(a.restriction ?? "Se guarda en el diseño. FrostMaps no admite este objeto nuevo en la prueba ni en el ZIP."))
              .font(.caption).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)
          }
          if s.extra.customGround == nil, a.source == "Stockpiles", object.role==nil || object.role?.kind == .decoration {
            let stores = s.city.landmarks.filter { $0.name == "Almacén" }
            if stores.count == 1, let store = stores.first {
              Button(tr("Mover almacén original aquí…")) {
                if dialog("¿Mover el almacén original?",
                  "Se sustituirá su posición inicial por X \(number(object.pos[0])) y Z \(number(object.pos[1])). La copia se desactivará para evitar duplicados. Puedes deshacer ambos cambios con ⌘Z.",
                  "Mover almacén") {
                  s.moveStockpile(object,toAnchor:store.id)
                }
              }.disabled(o != object || s.extra.locked.contains(object.id) || (s.design.anchors[store.id] ?? store.pos) == object.pos)
            } else {
              Text(tr("En Inicio puedes elegir qué almacén original mover.")).font(.caption)
            }
          }
        } else {
          Button(tr("Abrir modelo y materiales")) {
            s.assetSelection=object.asset
            s.workshopTab=2
            s.section = .workshop
          }
          Label(tr("Modelo importado · PBR y nieve"),systemImage:"cube.transparent").foregroundStyle(ice)
        }
        if let key=object.previewType {
          Text(tr("Instancia de simulación · se guarda en el proyecto. El ZIP registra el tipo.")).foregroundStyle(ice)
          if let type=s.extra.definitions.first(where:{$0.id==key}) {
            ForEach(type.costs.keys.sorted(),id:\.self) { resource in
              let title=s.items[type.base]?.fields.first{$0.resource==resource && $0.group=="construction"}?.title
              HStack {Text(tr(title ?? resource));Spacer();Text(tr(number(type.costs[resource]!)))}
            }
            Button(tr("Editar tipo")) { s.openType(type) }
            Button(tr("Programar este tipo")) { s.openTypeBlocks(type) }
          }
        } else if a?.restriction == nil && (s.extra.customGround == nil || object.role != nil) {
          RoleEditor(s:s,original:object,object:Binding(get:{draft ?? object},set:{draft=$0}))
        }
        if s.extra.customGround == nil && object.lot(s.engine.construction.lots) != nil {
          PolarInspector(s:s,object:object).disabled(o != object)
        }
        TextField(tr("Nombre"), text: Binding(get: { o.name }, set: { draft?.name = $0 }))
        field("X", \.pos[0])
        field("Z", \.pos[1])
        field("Altura relativa", \.elevation)
        if o.polar == nil {
        field("Giro (°)", \.rotation)
        field("Escala", \.scale)
        }
        if o.isResource(s.engine) {
          HStack {
            Text(tr("Cantidad"))
            TextField(
              tr("Cantidad"), value: Binding(get: { o.amount }, set: { draft?.amount = $0 }),
              format: .number)
          }
        }
        Toggle(tr("Activo"), isOn: Binding(get: { o.enabled }, set: { draft?.enabled = $0 }))
        if o.polar == nil {
        Toggle(tr("Comprobar colisiones"), isOn: Binding(get: { o.solid }, set: { draft?.solid = $0 }))
        if o.solid {
          DisclosureGroup(tr("Huella local")) {
            field("X mín.", \.footprint[0])
            field("X máx.", \.footprint[2])
            field("Z mín.", \.footprint[1])
            field("Z máx.", \.footprint[3])
          }
        }
        }
        Button(tr("Aplicar propiedades")) { s.replaceObject(o) }.buttonStyle(.borderedProminent)
          .disabled(o == object)
        HStack {
          Button(tr("Duplicar")) {
            if s.extra.customGround == nil && object.lot(s.engine.construction.lots) != nil {
              s.fitBuilding(object,search:true,copy:true)
              return
            }
            var copy = object
            copy.id = UUID().uuidString
            copy.pos[0] += 5
            s.storeObject(copy,copy:true)
          }
          ErasePlacedButton(s:s,id:object.id,name:object.name)
        }
        Text(tr(o.polar==nil ? "La huella local es aproximada." : "El sector sigue los anillos. El ajuste y los accesos son aproximados."))
          .font(.caption).foregroundStyle(dim)
      }.padding(14)
    }.onChange(of: object, initial: true) { _, value in draft = value }
  }
}
struct ZoneInspector: View {
  @ObservedObject var s: Studio
  @State var x = ""
  @State var z = ""
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        Text(tr("Zonas construibles")).font(.title3.bold())
        Picker(tr("Zona"), selection: $s.zone) {
          ForEach(s.zones.indices, id: \.self) { i in
            Text(tr(i == 0 ? "Perímetro" : "Bloqueo \(i)")).tag(i)
          }
        }.labelsHidden()
        if s.zones.indices.contains(s.zone) {
          let r = s.zones[s.zone]
          Text(tr("\(r.count) vértices · Arrastra un punto o pulsa una arista para dividirla."))
            .foregroundStyle(dim)
          if s.zone > 0 {
            Text(tr("Arrastra el interior para mover todo el bloqueo.")).foregroundStyle(amber).font(
              .caption)
          }
          if let i = s.vertex, r.indices.contains(i) {
            Text(tr("VÉRTICE \(i+1)")).captionStyle()
            HStack {
              Text(tr("X"))
              TextField(tr("X"), text: $x)
              Text(tr("Z"))
              TextField(tr("Z"), text: $z)
            }
            .onChange(of: r[i], initial: true) { _, v in
              x = number(v[0])
              z = number(v[1])
            }
            HStack {
              Button(tr("Mover")) {
                do { try s.moveVertex([decimal(x), decimal(z)]) } catch { inform(error) }
              }
              Button(tr("Quitar punto")) {
                var next = r
                next.remove(at: i)
                s.setZone(next, at: s.zone)
                s.vertex = nil
              }.disabled(r.count <= 3)
            }
          }
          Button(tr("Añadir bloqueo")) {
            var all = s.zones
            all.append([[-8, -8], [8, -8], [8, 8], [-8, 8]])
            s.updateDesign { $0.zones = all }
            s.zone = s.zones.count - 1
          }
          if s.zone > 0 {
            Button(tr("Eliminar bloqueo"), role: .destructive) {
              var all = s.zones
              all.remove(at: s.zone)
              s.zone = 0
              s.updateDesign { $0.zones = all }
            }
          }
        }
        Button(tr("Restaurar zonas originales")) {
          s.zone = 0
          s.vertex = nil
          s.updateDesign { $0.zones = nil }
        }.disabled(s.design.zones == nil)
        Divider()
        let info = s.city.info
        Text(tr("ESCENA DE ORIGEN")).captionStyle()
        Text(tr("SceneEntity · " + info.root.prefix(8)))
        ForEach(Array((info.zones + [info.mask, info.terrain]).enumerated()), id: \.offset) {
          i, ref in
          VStack(alignment: .leading, spacing: 3) {
            Text(
              tr(i == 0
                ? "PLACEMENT_BOUNDS"
                : i < info.zones.count
                  ? "PLACEMENT_BLOCK_BOUNDS"
                  : i == info.zones.count ? "PLACEMENT_MASK" : "SNOW_TERRAIN"
            )).font(.caption.monospaced())
            Text(tr("Capa \(ref.layer) · \(ref.id.prefix(8))")).foregroundStyle(dim).font(.caption)
          }.help(tr(ref.title + " · " + ref.id))
        }
        Text(
          tr("La máscara se identifica por separado. El diagnóstico geométrico no reproduce todas las reglas de Liquid."
        )).font(.caption).foregroundStyle(dim)
      }.padding(15)
    }.onChange(of: s.zone) { _, _ in s.vertex = nil }
  }
}

extension Studio {
  var grid: Polar { trial.active ? trialGrid : Polar(extra.construction(engine,city),city,maps.now,mode,imported:extra.instances) }
  func fitBuilding(_ o:Placed, turn:Int?=nil, search:Bool=false, copy:Bool=false) {
    do {
      var draft=o
      if copy {draft.id=UUID().uuidString}
      let fitted=try grid.snap(draft,turn:turn ?? o.polar?.turn ?? 0,search:search)
      storeObject(fitted,copy:copy)
    } catch {inform(error)}
  }
}
struct PolarInspector:View {
  @ObservedObject var s:Studio
  let object:Placed
  var body:some View {
    let grid=s.grid
    VStack(alignment:.leading,spacing:7) {
      if let p=object.polar,let lot=object.lot(grid.lots) {
        let size=lot.size(p.turn)
        Text(tr("Anillos \(p.ring)–\(p.end-1)  ·  \(size.columns) × \(size.depth)")).bold().foregroundStyle(ice)
        Text(tr(String(format:"Arco %.1f°  ·  Giro %d°",p.span,p.turn*90))).monospacedDigit()
        Button(tr("Girar 90°")){s.fitBuilding(object,turn:(p.turn+1)%4)}
      } else {
        Text(tr("Posición libre · sin sector")).foregroundStyle(amber)
        Button(tr("Ajustar aquí")){s.fitBuilding(object)}
      }
      Button(tr("Buscar hueco cercano")){s.fitBuilding(object,search:true)}
      ForEach(grid.warnings(object),id:\.self) {issue in
        Label(tr(issue),systemImage:"exclamationmark.triangle").foregroundStyle(amber)
      }
    }.font(.caption).frame(maxWidth:.infinity,alignment:.leading).padding(10).card()
  }
}

extension Studio {
  func streetBlock(_ g:Polar)->String? {
    if extra.mapOrigin?.blank == true {
      return "El lienzo vacío de FrostMapEditor no admite calles. Abre el mapa original para trazar una red."
    }
    if !trial.active && design.anchors[g.net.id] != nil {
      return "Restaura la posición original del generador en Inicio antes de trazar calles."
    }
    return nil
  }

  func setStreetTool(_ active:Bool) {
    painting=false
    outliner=false
    selected=nil
    streetWarning=""
    if trial.active {trialChoice=""}
    tool = active ? .streets : (trial.active ? .assets : .maps)
  }

  func drawStreet(_ from:[Double],_ to:[Double]) {
    guard tool == .streets,!painting,validPosition(from),validPosition(to) else{return}
    let active=grid
    if let issue=streetBlock(active) {
      if trial.active {trialMessage=issue} else {streetWarning=issue}
      return
    }
    let preview=active.streetPreview(from,to,arc:streetArc)
    streetWarning=""
    guard let stroke=preview.plan,preview.issue.isEmpty else {
      if trial.active {trialMessage=preview.issue} else {streetWarning=preview.issue}
      return
    }
    if trial.active {
      do { try trialRoad(stroke);trialMessage="" } catch {trialMessage=error.localizedDescription}
      return
    }
    updateDesign{$0.streets=($0.streets ?? [])+[stroke]}
  }
}

struct StreetInspector:View {
  @ObservedObject var s:Studio
  var body:some View {
    let grid=s.grid
    let total=grid.objects.compactMap(\.polar).count
    ScrollView {
      VStack(alignment:.leading,spacing:14) {
        HStack {
          Text(tr("Calles")).font(.title2.bold())
          Spacer()
          Button(tr("Terminar trazado")) {s.setStreetTool(false)}.controlSize(.small)
        }
        if s.city.preset==nil {
          Text(tr("Red activa · \(s.rules.mode == "Builders" ? "Constructores" : "Resistencia y Apacible"). Elige el modo en Inicio y conserva los demás valores predeterminados.")).foregroundStyle(amber)
        }
        if let issue=s.streetBlock(grid) {
          Text(tr(issue)).foregroundStyle(amber)
        } else {
          Picker(tr("Trazado"),selection:$s.streetArc) {
            Text(tr("Radial")).tag(false)
            Text(tr("Arco")).tag(true)
          }.pickerStyle(.segmented).labelsHidden()
          Text(tr(s.streetArc ? "Arrastra por un anillo desde una calle existente. Se elige el arco más corto." : "Arrastra desde el círculo dorado hasta el borde de un edificio. La punta exterior fija la dirección.")).foregroundStyle(dim)
          Text(tr("En 3D puedes arrastrar o marcar dos puntos. Esc cancela el trazo.")).font(.caption).foregroundStyle(ice)
          Divider()
          Text(tr("\(grid.contacts) de \(total) con calle")).font(.headline)
          Text(tr("Contacto estimado de edificios ajustados")).font(.caption).foregroundStyle(dim)
          Button(tr("Conectar edificios")) {
            do {
              let plans=try grid.frontage()
              s.updateDesign{$0.streets=plans}
            } catch {inform(error)}
          }.disabled(grid.contacts==total).help(tr("Prueba una recta y un arco por fila. Puedes deshacer el conjunto."))
          ForEach(grid.objects.filter{$0.polar != nil}) { o in
            let hit=grid.roads.contains{$0.touches(o.polar!)}
            Label(tr(o.name),systemImage:hit ? "checkmark.circle.fill":"exclamationmark.triangle")
              .foregroundStyle(hit ? ice:amber)
          }
          Divider()
          HStack {
            Text(tr("Trazos · \(grid.plans.count)")).bold()
            Spacer()
            if !grid.plans.isEmpty {
              Button(tr("Vaciar")) {s.updateDesign{$0.streets=nil}}.help(tr("Retirar todas las calles nuevas · ⌘Z para deshacer"))
            }
          }
          ForEach(grid.plans.indices.reversed(),id:\.self) { i in
            let p=grid.plans[i]
            HStack {
              VStack(alignment:.leading,spacing:3) {
                Text(tr("\(i+1) · "+(p.span>0 ? "Arco · anillo \(p.inner)":"Radial · \(p.inner) → \(p.outer)")))
                Text(tr(number(p.start)+"°"+(p.span>0 ? " → "+number(degrees(p.start+p.span))+"°":""))).font(.caption).foregroundStyle(dim)
              }
              Spacer()
              Button {
                s.updateDesign{d in
                  d.streets?.remove(at:i)
                  if d.streets?.isEmpty==true {d.streets=nil}
                }
              }label:{Image(systemName:"trash")}.help(tr("Retirar este trazo"))
            }
          }
        }
      }.frame(maxWidth:.infinity,alignment:.leading).padding(14)
    }.onChange(of:grid.plans){_,_ in s.streetWarning=""}
  }
}
