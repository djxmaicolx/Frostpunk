import SwiftUI

struct SceneTree: View {
  @ObservedObject var s: Studio
  @State var query = ""
  struct Node: Identifiable { let id, name, group: String }
  var nodes: [Node] {
    let objects = s.allObjects.map {
      Node(id: $0.id, name: $0.name, group: $0.roleTitle(s.engine))
    }
    let markers = s.activePoints.map {
      Node(id: $0.id, name: $0.kind + ($0.local == true ? " · Local · " : " · ") + $0.id.prefix(6), group: "Base · " + $0.kind)
    }
    return (objects + markers).filter {
      query.isEmpty || ($0.name + $0.group + $0.id).localizedStandardContains(query)
    }
  }
  var body: some View {
    let layers = Dictionary(grouping: nodes, by: \.group)
    VStack(alignment: .leading, spacing: 10) {
      Search(text: $query, prompt: "Nombre, capa o ID")
      Text("Visibilidad y bloqueo del editor").captionStyle()
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 10) {
          ForEach(layers.keys.sorted(), id: \.self) { key in
            let group = layers[key] ?? []
            DisclosureGroup(key + " · \(group.count)") {
              ForEach(group) { item in
                HStack {
                  Button(item.name) { s.selected = item.id }.lineLimit(1)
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
                  }
                }.buttonStyle(.plain).padding(.vertical, 4)
              }
            }
          }
        }
      }
      if let o = s.allObjects.first(where: { $0.id == s.selected }) {
        Text(o.name).bold()
        if o.polar == nil {
          Toggle(
            "Alinear con el terreno",
            isOn: Binding(
              get: { s.extra.aligned.contains(o.id) }, set: { _ in s.toggle(\.aligned, o.id) }))
        }
        Button("Propiedades") {
            s.tool = .assets
            s.outliner = false
          }
        if s.engine.assets[o.asset] == nil {
          Button("Eliminar instancia") {
            s.extra.instances.removeAll { $0.id == o.id }
            s.selected = nil
          }.disabled(s.extra.locked.contains(o.id))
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
      label,
      selection: Binding(
        get: { s.extra.textures[slot] ?? "" },
        set: { s.extra.textures[slot] = $0.isEmpty ? nil : $0 })
    ) {
      Text("Original").tag("")
      ForEach(s.extra.assets.filter { $0.png }) { png in Text(png.name).tag(png.id) }
    }
  }
  func slider(_ label: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View
  {
    VStack(alignment: .leading, spacing: 2) {
      HStack {
        Text(label)
        Spacer()
        Text(value.wrappedValue.formatted(.number.precision(.fractionLength(2)))).monospacedDigit()
      }
      Slider(value: value, in: range)
    }
  }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 11) {
        if s.extra.customGround != nil {
          Button { s.painting=false; s.tool = .maps } label: { Label("Volver a mapas",systemImage:"chevron.left") }
            .buttonStyle(GameButton())
        }
        CustomTerrainPanel(s:s)
        Divider()
        Text("Pincel del mapa").font(.title3.bold())
        Picker("Operación", selection: $s.brush.tool) {
          ForEach(BrushStroke.Tool.allCases, id: \.self) { t in
            Text(t.rawValue).tag(t)
          }
        }.labelsHidden()
        slider("Radio", $s.brush.radius, 0.25...40)
        if s.brush.tool == .paint {
          Picker("Capa PBR", selection: $s.brush.material) {
            ForEach(0..<16, id: \.self) { i in Text("Material \(i+1)").tag(i) }
          }
          if s.city.id != "0d8ed6c5" {
            Text("Solo los materiales 1 a 9 se pueden exportar en invierno. Los demás son locales.")
              .font(.caption).foregroundStyle(dim)
          }
          layer("Albedo", 0)
          layer("PBR", 1)
          Text("Los PNG de material solo se ven en Metal.").font(.caption).foregroundStyle(dim)
        } else if !s.brush.mask {
          slider("Altura", $s.brush.strength, 0.01...10)
        }
        Button("Retirar último trazo") { s.undo() }.disabled(s.extra.brushes.isEmpty)
        Text(
          "La máscara local comprueba el centro. Los límites y bloqueos originales siguen vigentes."
        ).font(.caption).foregroundStyle(dim)
        Divider()
        Group {
          Text("Vista Metal").bold()
          slider("Azimut del sol", $s.extra.climate.sun, 0...360)
          slider("Niebla", $s.extra.climate.fog, 0...1)
          Button("Restablecer luz de las 07:00") {
            s.extra.climate.sun = Climate().sun
            s.extra.climate.fog = Climate().fog
          }
        }
        Group {
          Text("Nieve y humo").bold()
          slider("Nieve", $s.extra.climate.snow, 0...1)
          slider("Humo", $s.extra.climate.smoke, 0...1)
        }
        Text("Guarda con ⌘S en .frostmod. El ambiente y las máscaras son locales.")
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
    guard extra.brushes.count < 4096,
      extra.brushes.reduce(stroke.path.count, { $0 + $1.path.count }) <= 50000
    else {
      inform(Problem("Límite de trazos alcanzado."))
      return
    }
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
      guard s.extra.brushes.filter({ $0.field != nil }).count < 32 else {
        throw Problem("Máximo de 32 mapas de alturas.")
      }
      let field = HeightField(samples: try source.samples(url), span: span, keepCenter: keepCenter)
      s.appendStroke(BrushStroke(tool:.raise, radius:1, strength:strength, material:0,
                                 path:[s.grid.center],field:field))
    } catch { inform(error) }
  }

  var body: some View {
    VStack(alignment:.leading,spacing:9) {
      Label("Mapa personalizado",systemImage:"mountain.2").font(.headline)
      Button("Crear base plana") {
        s.appendStroke(Valley.relief(flat:true,center:s.grid.center))
      }.help("Reinicia todas las alturas. Deshaz el trazo con ⌘Z.")
      if s.extra.customGround != nil {
        Text("Guarda el terreno, los objetos y los trazos con ⌘S en un proyecto .frostmod.").font(.caption).foregroundStyle(dim)
      } else {
      if s.city.id == Valley.base {
        Toggle("Novena ficha de Infinito",isOn:Binding(
          get:{s.extra.independent == true},set:{
            s.extra.independent = $0 ? true : nil
            if $0 { s.extra.exportTerrain = true }
          }))
        if s.extra.independent == true {
          Text(Valley.warning).font(.caption).foregroundStyle(amber)
        }
      }
      Toggle("Incluir terreno en el ZIP", isOn:Binding(
        get:{s.extra.exportTerrain == true},set:{s.extra.exportTerrain = $0 ? true : nil}))
      .disabled(s.extra.independent == true)
      if s.extra.exportTerrain == true && s.extra.independent != true {
        Text(s.city.terrainScope).font(.caption).foregroundStyle(amber)
        Text("0.5 · El ZIP y la prueba incluyen el relieve y los materiales originales. Los objetos y las colisiones mantienen su altura.")
          .font(.caption).foregroundStyle(dim)
      }
      }
      DisclosureGroup("Crear relieve",isExpanded:$expanded) {
        VStack(alignment:.leading,spacing:8) {
          Picker("Fuente",selection:$source) {
            ForEach(HeightSource.allCases,id:\.self) { Text($0.rawValue).tag($0) }
          }.labelsHidden()
          if source == .png {
            Text("PNG cuadrado gris sin alfa. Negro hunde, gris 128 conserva y blanco eleva. Se adapta a 256 × 256 con el norte del plano arriba.")
          }
          Text("Lado · \(Int(span))").monospacedDigit()
          Slider(value:$span,in:50...500,step:5)
          Text("Altura · " + number(strength)).monospacedDigit()
          Slider(value:$strength,in:0.25...10,step:0.25)
          Toggle("Proteger el centro",isOn:$keepCenter)
          Text("Se suma al terreno alrededor del centro de la malla. Comprueba el resultado en Metal y usa ⌘Z para deshacer.")
            .foregroundStyle(dim)
          Button(source == .png ? "Elegir PNG y aplicar…" : "Aplicar relieve") { add() }
            .buttonStyle(.borderedProminent)
        }.padding(.top,6).font(.caption)
      }
      Text("\(s.extra.brushes.filter { !$0.mask }.count) trazos de terreno · \(s.extra.brushes.filter { $0.mask }.count) de máscara")
        .font(.caption).foregroundStyle(dim)
    }.fixedSize(horizontal:false,vertical:true)
  }
}
