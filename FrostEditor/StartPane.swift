import SwiftUI

struct StartPane: View {
  @ObservedObject var s: Studio
  @State private var list: String?
  @State private var x = ""
  @State private var z = ""
  let people = [
    "Workers": "Obreros", "Specialists": "Ingenieros", "Children": "Niños",
    "Automaton": "Autómatas",
  ]
  let stock = initialStock
  func adjust(_ f: (inout InitialRules) -> Void) {
    var r = s.rules
    f(&r)
    s.updateDesign { $0.rules = r }
  }
  func value<T>(_ key: WritableKeyPath<InitialRules, T>) -> Binding<T> {
    Binding(get: { s.rules[keyPath: key] }, set: { v in adjust { $0[keyPath: key] = v } })
  }
  func values(_ names: [String: String], _ path: WritableKeyPath<InitialRules, [String: Int]>)
    -> some View
  {
    ForEach(names.keys.sorted(), id: \.self) { k in
      HStack {
        Text(tr(names[k]!))
        Spacer()
        TextField(
          tr(names[k]!),
          value: Binding(
            get: { s.rules[keyPath: path][k] ?? 0 },
            set: { v in adjust { $0[keyPath: path][k] = v } }), format: .number.grouping(.never)
        ).frame(width: 76)
      }
    }
  }
  var positions: some View {
    VStack(alignment: .leading, spacing: 9) {
      Text(tr("POSICIONES")).captionStyle()
      ForEach(s.city.anchors) { a in
        let pos = s.design.anchors[a.id] ?? a.pos
        Button {
          s.anchor = s.anchor == a.id ? nil : a.id
        } label: {
          HStack {
            Image(systemName: s.anchor == a.id ? "scope" : "mappin")
            Text(
              tr(a.name
                + (s.city.landmarks.filter { $0.name == a.name }.count > 1
                  ? " · " + a.id.prefix(4) : "")))
            Spacer()
            if a.id.hasPrefix("new-") && s.design.anchors[a.id] == nil {
              Text(tr("Definir"))
            } else {
              Text(tr(String(format: "%.1f / %.1f", pos[0], pos[1]))).monospacedDigit()
            }
          }.contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(s.anchor == a.id ? amber : ice)
        if s.anchor == a.id {
          Text(tr("Pulsa en el mapa o escribe X y Z.")).font(.caption).foregroundStyle(dim)
          HStack {
            Text(tr("X"))
            TextField(tr("X"), text: $x)
            Text(tr("Z"))
            TextField(tr("Z"), text: $z)
          }
          .onChange(of: pos, initial: true) { _, v in
            x = number(v[0])
            z = number(v[1])
          }
          HStack {
            Button(tr("Aplicar")) {
              do {
                let p = try [decimal(x), decimal(z)]
                s.updateDesign { $0.anchors[a.id] = p }
              } catch { inform(error) }
            }
            Button(tr("Restaurar")) {
              s.updateDesign { $0.anchors[a.id] = nil }
              s.anchor = nil
            }
          }
        }
      }
    }
  }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        Text(tr("Condiciones iniciales")).font(.title3.bold())
        positions
        Divider()
        Text(tr("REGLAS DE PARTIDA")).captionStyle()
        Text(tr("Escenario base")).foregroundStyle(dim)
        Picker(
          tr("Escenario"),
          selection: Binding(
            get: { s.rules.scenario },
            set: { key in
              if let p = s.engine.maps.compactMap({ $0.preset }).first(where: { $0.scenario == key }
              ) {
                s.updateDesign { $0.rules = p }
              } else {
                adjust { $0.scenario = "custom" }
              }
            })
        ) {
          Text(tr("Personalizado")).tag("custom")
          ForEach(s.engine.maps.filter { $0.preset != nil }) { c in
            Text(tr(c.name(s.mode))).tag(c.preset!.scenario)
          }
        }.labelsHidden().frame(maxWidth: .infinity)
        Text(tr("Elegir otra campaña carga sus reglas y conserva la geografía.")).font(.caption)
          .foregroundStyle(dim)
        Picker(tr("Modo"), selection: value(\.mode)) {
          Text(tr("Escenario")).tag("campaign")
          ForEach(modes.keys.sorted(), id: \.self) { k in Text(tr(modes[k]!)).tag(k) }
        }
        HStack {
          Text(tr("Hora"))
          Spacer()
          TextField(tr("hh"), value: value(\.hour), format: .number).frame(width: 44)
          Text(":")
          TextField(tr("mm"), value: value(\.minute), format: .number).frame(width: 44)
        }
        HStack {
          Text(tr("Temperatura"))
          Spacer()
          TextField(tr("°C"), value: value(\.temperature), format: .number).frame(width: 64)
          Text(tr("°C"))
        }
        Divider()
        Text(tr("POBLACIÓN")).captionStyle()
        values(people, \.population)
        Text(tr("RECURSOS")).captionStyle()
        values(stock, \.supplies)
        Divider()
        Button(tr("Tecnologías · \(s.rules.available.count) disponibles")) { list = "tech" }
        Button(tr("Edificios iniciales · \(s.rules.buildings.values.reduce(0,+))")) {
          list = "building"
        }
        Text(
          tr("Los edificios de esta lista son adicionales a la escena. Elige sus cantidades o coloca mallas desde Objetos."
        )).font(.caption).foregroundStyle(dim)
        Button(tr("Restaurar reglas")) { s.updateDesign { $0.rules = nil } }.disabled(
          s.design.rules == nil)
        if s.city.preset == nil && s.design.rules == nil {
          Text(
            tr("Plantilla de diseño para Infinito. Los valores son editables y no se han leído de una partida."
          )).foregroundStyle(amber).font(.caption)
        }
      }.padding(14)
    }.sheet(isPresented: Binding(get: { list != nil }, set: { if !$0 { list = nil } })) {
      InitialList(s: s, tech: list == "tech")
    }
  }
}
struct InitialList: View {
  @ObservedObject var s: Studio
  let tech: Bool
  @State var query = ""
  @Environment(\.dismiss) var dismiss
  var names: [String: String] {
    tech
      ? s.engine.technologies
      : s.items.filter { $0.value.category != "Recetas" }.mapValues { $0.name }
  }
  func toggle(_ id: String, _ key: WritableKeyPath<InitialRules, [String]>) -> Binding<Bool> {
    Binding(
      get: { s.rules[keyPath: key].contains(id) },
      set: { on in
        var rules = s.rules
        var keys = Set(rules[keyPath: key])
        if on { keys.insert(id) } else { keys.remove(id) }
        rules[keyPath: key] = keys.sorted()
        s.updateDesign { $0.rules = rules }
      })
  }
  var body: some View {
    let campaign = tech ? s.extra.campaign : nil
    let table = names
    let hidden=campaign?.progression?.omitted ?? []
    let ids = table.keys.filter {
      (query.isEmpty || tr(table[$0]!).localizedStandardContains(query) || table[$0]!.localizedStandardContains(query) || $0.contains(query))
    }.sorted {
      table[$0] == table[$1]
        ? $0 < $1 : table[$0]!.localizedStandardCompare(table[$1]!) == .orderedAscending
    }
    VStack(alignment: .leading, spacing: 14) {
      Text(tr(tech ? "Tecnologías" : "Edificios iniciales")).font(.title2.bold())
      Search(text: $query, prompt: "Nombre o identificador")
      if campaign != nil {
        Text(authorText("Marca solo avances ya completados al empezar. Las ramas ocultas se recuperan en el Taller.",
                        "Select only research already completed at the start. Restore hidden branches in the Workshop.")).foregroundStyle(dim)
      } else {
      Text(
        tr(tech
          ? "Disponibilidad e investigación inicial se guardan por separado."
          : "Introduce la cantidad adicional de cada edificio."
      )).foregroundStyle(dim)
      }
      List(ids, id: \.self) { key in
        HStack {
          VStack(alignment: .leading) {
            Text(tr(table[key]!))
            Text(key.prefix(8)).font(.caption.monospaced()).foregroundStyle(dim)
          }
          Spacer()
          if tech {
            if campaign==nil {Toggle(tr("Disponible"), isOn: toggle(key, \.available))}
            if hidden.contains(key) {Text(authorText("Oculta","Hidden")).foregroundStyle(dim)}
            Toggle(tr("Investigada"), isOn: toggle(key, \.researched))
                .disabled(hidden.contains(key) && !s.rules.researched.contains(key))
          } else {
            Stepper(
              tr("\(s.rules.buildings[key] ?? 0)"),
              value: Binding(
                get: { s.rules.buildings[key] ?? 0 },
                set: { v in
                  var rules = s.rules
                  rules.buildings[key] = v > 0 ? v : nil
                  s.updateDesign { $0.rules = rules }
                }), in: 0...999)
          }
        }.padding(.vertical, 4)
      }
      HStack {
        Spacer()
        Button(tr("Listo")) { dismiss() }.keyboardShortcut(.defaultAction)
      }
    }.padding(22).frame(width: 590, height: 500)
  }
}
