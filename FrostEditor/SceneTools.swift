import SwiftUI

struct SceneTree: View {
  @ObservedObject var s: Studio
  @State var query = ""
  struct Node: Identifiable { let id, name, group: String; var placed=false }
  var nodes: [Node] {
    let objects = s.allObjects.map {
      Node(id: $0.id, name: $0.name, group: $0.roleTitle(s.engine), placed:true)
    }
    let parents = s.activePoints.filter { (s.city.sites?[$0.id]?.count ?? 0)>0 && s.extra.customGround==nil }
    let markers = (s.mapMarkers + parents).map { point in
      let root = point.site==nil && s.city.sites?[point.id] != nil && s.extra.customGround==nil
      let title = tr(point.kind) + point.siteLabel + (point.local == true ? " · Local · " : " · ")
      return Node(id:point.id,name:title + point.id.prefix(6),
                  group:root ? authorText("Yacimientos completos","Whole deposits") : "Base · " + tr(point.kind))
    }
    return (objects + markers).filter {
      query.isEmpty || ($0.name + $0.group + $0.id).localizedStandardContains(query)
    }
  }
  var body: some View {
    let layers = Dictionary(grouping: nodes, by: \.group)
    VStack(alignment: .leading, spacing: 10) {
      Search(text: $query, prompt: "Nombre, capa o ID")
      Text(tr("Visibilidad y bloqueo del editor")).captionStyle()
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 10) {
          ForEach(layers.keys.sorted(), id: \.self) { key in
            let group = layers[key] ?? []
            DisclosureGroup(tr(key + " · \(group.count)")) {
              ForEach(group) { item in
                HStack {
                  Button(tr(item.name)) { s.selected = item.id }.lineLimit(1)
                    .foregroundStyle(s.selected == item.id ? ice : Color.white)
                  Spacer()
                  Button {
                    s.toggle(\.hidden, item.id)
                  } label: {
                    Image(systemName: s.extra.hidden.contains(item.id) ? "eye.slash" : "eye")
                  }
                  Button {
                    s.toggle(\.locked, item.id)
                  } label: {
                    Image(systemName: s.extra.locked.contains(item.id) ? "lock.fill" : "lock.open")
                  }.help(authorText("Bloquear o desbloquear","Lock or unlock"))
                  if item.placed && !s.extra.locked.contains(item.id) {
                    ErasePlacedButton(s:s,id:item.id,name:item.name,compact:true)
                  }
                }.buttonStyle(.plain).padding(.vertical, 4)
              }
            }
          }
        }
      }
      if let o = s.allObjects.first(where: { $0.id == s.selected }) {
        Text(tr(o.name)).bold()
        if o.polar == nil {
          Toggle(
            tr("Alinear con el terreno"),
            isOn: Binding(
              get: { s.extra.aligned.contains(o.id) }, set: { _ in s.toggle(\.aligned, o.id) }))
        }
        HStack {
          Button(tr("Propiedades")) {
            s.tool = .assets
            s.outliner = false
          }
          ErasePlacedButton(s:s,id:o.id,name:o.name)
        }
      }
    }.padding(12)
  }
}

struct BrushPanel: View {
  @ObservedObject var s: Studio
  func layer(_ label: String, _ channel: Int) -> some View {
    let slot = String(s.brush.material + 16 * channel)
    return Picker(
      tr(label),
      selection: Binding(
        get: { s.extra.textures[slot] ?? "" },
        set: { s.extra.textures[slot] = $0.isEmpty ? nil : $0 })
    ) {
      Text(tr("Original")).tag("")
      ForEach(s.extra.assets.filter { $0.png }) { png in Text(tr(png.name)).tag(png.id) }
    }
  }
  func slider(_ label: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View
  {
    VStack(alignment: .leading, spacing: 2) {
      HStack {
        Text(tr(label))
        Spacer()
        Text(tr(value.wrappedValue.formatted(.number.precision(.fractionLength(2))))).monospacedDigit()
      }
      Slider(value: value, in: range)
    }
  }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 11) {
        if s.extra.customGround != nil {
          Button { s.painting=false; s.tool = .maps } label: { Label(tr("Volver a mapas"),systemImage:"chevron.left") }
            .buttonStyle(GameButton())
        }
        CustomTerrainPanel(s:s)
        Divider()
        Text(tr("Pincel del mapa")).font(.title3.bold())
        Picker(tr("Operación"), selection: $s.brush.tool) {
          ForEach(BrushStroke.Tool.allCases, id: \.self) { t in
            Text(tr(t.rawValue)).tag(t)
          }
        }.labelsHidden()
        slider("Radio", $s.brush.radius, 0.25...40)
        if s.brush.tool == .paint {
          Picker(tr("Capa PBR"), selection: $s.brush.material) {
            ForEach(0..<16, id: \.self) { i in Text(tr("Material \(i+1)")).tag(i) }
          }
          if s.city.id != "0d8ed6c5" {
            Text(tr("Solo los materiales 1 a 9 se pueden exportar en invierno. Los demás son locales."))
              .font(.caption).foregroundStyle(dim)
          }
          layer("Albedo", 0)
          layer("PBR", 1)
          Text(tr("La vista 3D identifica las capas por color. Los PNG se conservan en el proyecto.")).font(.caption).foregroundStyle(dim)
        } else if !s.brush.mask {
          slider("Altura", $s.brush.strength, 0.01...10)
        }
        Button(tr("Retirar último trazo")) { s.undo() }.disabled(s.extra.brushes.isEmpty)
        Text(
          tr("La máscara local comprueba el centro. Los límites y bloqueos originales siguen vigentes."
        )).font(.caption).foregroundStyle(dim)
        Divider()
        Group {
          Text(tr("Vista 3D")).bold()
          slider("Azimut del sol", $s.extra.climate.sun, 0...360)
          slider("Niebla", $s.extra.climate.fog, 0...1)
          Button(tr("Restablecer luz de las 07:00")) {
            s.extra.climate.sun = Climate().sun
            s.extra.climate.fog = Climate().fog
          }
        }
        Group {
          Text(tr("Nieve y humo")).bold()
          slider("Nieve", $s.extra.climate.snow, 0...1)
          slider("Humo", $s.extra.climate.smoke, 0...1)
        }
        Text(tr("Guarda con ⌘S en .frostmod. El ambiente y las máscaras son locales."))
          .foregroundStyle(amber).font(.caption)
      }.padding(14)
    }
  }
}
extension Studio {
  func commitStroke(_ path: [[Double]]) {
    guard !path.isEmpty, path.allSatisfy(validPosition) else { return }
    var stroke = brush
    stroke.path = path
    appendStroke(stroke)
  }
  func appendStroke(_ stroke: BrushStroke) {
    redoBrush = []
    extra.brushes.append(stroke)
  }
  func allowed(_ o: Placed) -> Bool {
    if extra.locked.contains(o.id) { return false }
    if extra.mask(at: o.pos) == false {
      inform(Problem("El centro está en una zona excluida por el pincel."))
      return false
    }
    return true
  }
}

extension City {
  var terrainScope: String {
    let pair: String?
    switch id {
    case "13c36b98","54321472": pair = "Nuevo hogar y Cráter"
    case "814a3248","28f0e4a8": pair = "Refugiados y Montañas de nieve (Montículos nevados)"
    case "06a7bdeb","582e287e": pair = "Las arcas y Arboleda helada"
    case "f3b88360","17f844ff": pair = "La caída de Invernia y Roca colgante (Gran roca)"
    default: pair = nil
    }
    if let pair { return "Terreno compartido por " + pair + ". Afecta a todas sus variantes mientras el mod esté activo." }
    return name("Endurance") + " · terreno inicial de todas las variantes."
  }
}

struct CustomTerrainPanel: View {
  @ObservedObject var s: Studio
  @State private var source = HeightSource.ridge
  @State private var span = 150.0
  @State private var strength = 3.0
  @State private var keepCenter = true
  @State private var expanded = false

  func add() {
    var url: URL?
    if source == .png {
      let panel = NSOpenPanel()
      panel.allowedContentTypes = [.png]
      panel.title = "Importar un mapa de alturas"
      guard panel.runModal() == .OK, let file = panel.url else { return }
      url = file
    }
    do {
      let field = HeightField(samples: try source.samples(url), span: span, keepCenter: keepCenter)
      s.appendStroke(BrushStroke(tool:.raise, radius:1, strength:strength, material:0,
                                 path:[s.grid.center],field:field))
    } catch { inform(error) }
  }

  var body: some View {
    VStack(alignment:.leading,spacing:9) {
      Label(tr("Mapa personalizado"),systemImage:"mountain.2").font(.headline)
      Button(tr("Crear base plana")) {
        s.appendStroke(Valley.relief(flat:true,center:s.grid.center))
      }.help(tr("Reinicia todas las alturas. Deshaz el trazo con ⌘Z."))
      if s.extra.customGround != nil {
        Text(tr("Guarda el terreno, los objetos y los trazos con ⌘S en un proyecto .frostmod.")).font(.caption).foregroundStyle(dim)
      } else {
      if s.city.id == Valley.base {
        Toggle(tr("Novena ficha de Infinito"),isOn:Binding(
          get:{s.extra.independent == true},set:{
            s.extra.independent = $0 ? true : nil
            if $0 { s.extra.exportTerrain = true }
          }))
        if s.extra.independent == true {
          Text(tr(Valley.warning)).font(.caption).foregroundStyle(amber)
        }
      }
      Toggle(tr("Incluir terreno en el ZIP"), isOn:Binding(
        get:{s.extra.exportTerrain == true},set:{s.extra.exportTerrain = $0 ? true : nil}))
      .disabled(s.extra.independent == true)
      if s.extra.exportTerrain == true && s.extra.independent != true {
        Text(tr(s.city.terrainScope)).font(.caption).foregroundStyle(amber)
        Text(tr("0.5 · El ZIP y la prueba incluyen el relieve y los materiales originales. Los objetos y las colisiones mantienen su altura."))
          .font(.caption).foregroundStyle(dim)
      }
      }
      DisclosureGroup(tr("Crear relieve"),isExpanded:$expanded) {
        VStack(alignment:.leading,spacing:8) {
          Picker(tr("Fuente"),selection:$source) {
            ForEach(HeightSource.allCases,id:\.self) { Text(tr($0.rawValue)).tag($0) }
          }.labelsHidden()
          if source == .png {
            Text(tr("PNG cuadrado gris sin alfa. Negro hunde, gris 128 conserva y blanco eleva. Se adapta a 256 × 256 con el norte del plano arriba."))
          }
          Text(tr("Lado · \(Int(span))")).monospacedDigit()
          Slider(value:$span,in:50...500,step:5)
          Text(tr("Altura · " + number(strength))).monospacedDigit()
          Slider(value:$strength,in:0.25...10,step:0.25)
          Toggle(tr("Proteger el centro"),isOn:$keepCenter)
          Text(tr("Se suma al terreno alrededor del centro de la malla. Comprueba el resultado en 3D y usa ⌘Z para deshacer."))
            .foregroundStyle(dim)
          Button(tr(source == .png ? "Elegir PNG y aplicar…" : "Aplicar relieve")) { add() }
            .buttonStyle(.borderedProminent)
        }.padding(.top,6).font(.caption)
      }
      Text(tr("\(s.extra.brushes.filter { !$0.mask }.count) trazos de terreno · \(s.extra.brushes.filter { $0.mask }.count) de máscara"))
        .font(.caption).foregroundStyle(dim)
    }.fixedSize(horizontal:false,vertical:true)
  }
}
