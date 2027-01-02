import AppKit
import SwiftUI

extension Studio {
  var sceneStamp: String { active + "/" + city.id + "/" + mode }
  var allObjects: [Placed] { trial.active ? trialObjects : design.objects + extra.instances }
  func allowSceneChange(valley: Bool = false) -> Bool {
    if extra.campaign != nil { inform(Problem("Crea otra campaña desde Guía para cambiar de base sin mezclar dos escenas.")); return false }
    var next = extra
    next.mapOrigin = nil
    next.customGround = nil
    next.instances = []
    next.hidden = []
    next.locked = []
    next.aligned = []
    next.brushes = []
    next.exportTerrain = nil
    next.independent = nil
    next.textures = [:]
    next.climate = Climate()
    if (maps.dirty || next != extra || (valley && (maps.now.hasContent || !extra.name.isEmpty)))
      && !dialog(
        "¿Cambiar de escena?",
        valley ? "Se reemplazará el mapa y se cambiará el título del proyecto activo. Guarda una copia si quieres conservarlos." : "El proyecto conserva una escena. Se sustituirán el diseño, los trazos y el ambiente actuales. Guarda antes una copia si quieres conservarlos.",
        "Cambiar")
    {
      return false
    }
    if extra.customGround != nil {
      for key in CustomGround.sizes.keys { binaries[key] = nil }
      workURL = nil
      stamp = nil
    }
    mapSession = UUID()
    binaries[MapOrigin.key] = nil
    extra = next
    painting = false
    outliner = false
    verified = nil
    return true
  }
  func allowProjectChange() -> Bool {
    guard
      !dirty
        || dialog(
          "¿Cerrar el proyecto actual?",
          "Se descartarán los cambios sin guardar, incluido el mapa.", "Cerrar")
    else { return false }
    workURL = nil
    stamp = nil
    extra = Extras()
    behaviorHistory = History(nil)
    menuHistory = History(nil)
    landHistory = History(nil)
    landBookmarks.removeAll();landRoute=("","","")
    treeHistory = History(nil)
    savedExtra = extra
    binaries = [:]
    painting = false
    outliner = false
    mapURL = nil
    verified = nil
    let home = engine.maps.first { $0.id == BuildingProfile.city } ?? city
    mode = "Endurance"
    maps = History(MapFile(scene: home.id, sha: home.sha))
    resetTools()
    resetContext()
    return true
  }
  func resetContext() {
    systemHistory = History(nil)
    systemGroup = 0
    systemID = ""
    treeRequest = nil
    ruleRequest = nil
    lastTool = nil
    creationSearch = ""
    creationChoice = .buildings
    guideStep = 0
    savedScene = nil
    mapSession = UUID()
    assetSelection = ""
    typeSelection = nil
    removedType = nil
    sceneVariants = [:]
    objectQuery = ""
    assetGroup = "Todas"
    compatibleOnly = false
    filter = "Todos"
    search = ""
    workshopTab = 0
    query = ""
    category = "Todas las categorías"
    focusedRecipe = nil
    blockScope = BlockScope()
    picked = tentID
    invalidate()
  }
  func saveWorkspace(copy: Bool = false) {
    var url = copy ? nil : workURL
    let previous = url == nil ? nil : stamp
    if url == nil {
      let panel = NSOpenPanel()
      panel.canChooseDirectories = true
      panel.canChooseFiles = false
      panel.canCreateDirectories = true
      panel.directoryURL = library.folder
      panel.prompt = tr("Crear aquí")
      panel.message = authorText("Se creará \(active).frostmod en la carpeta elegida. Si ya existe, se añadirá un número.","Create \(active).frostmod in this folder. If it exists, a number will be added.")
      guard panel.runModal() == .OK, let parent = panel.url else { return }
      url = ProjectLibrary.destination(in:parent, id:active)
    }
    guard let url else { return }
    do {
      stamp = try work.save(url, engine, previous: previous)
      workURL = url
      savedExtra = extra
      savedScene = sceneStamp
      maps.saved = maps.now
      projects.saved = project
      projectURL = nil
      mapURL = nil
      refreshProjects()
      report = "Proyecto guardado · " + url.lastPathComponent + (validationStamp == revision ? "" : " · Pendiente de validar")
    } catch { inform(error) }
  }
  func openWorkspace() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.directoryURL = library.folder
    panel.message = "Elige la carpeta .frostmod"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      guard url.pathExtension == "frostmod" else { throw Problem("Elige la carpeta .frostmod.") }
      try loadWorkspace(url)
    } catch { inform(error) }
  }
  func loadWorkspace(_ url: URL) throws {
    let (w,key) = try ModWorkspace.open(url,engine)
    _ = presentWorkspace(w,url,key)
  }
  @discardableResult
  func presentWorkspace(_ w: ModWorkspace, _ url: URL? = nil, _ key: String? = nil) -> Bool {
      guard
        !dirty
          || dialog(
            "¿Sustituir el proyecto y el mapa?", "Se perderán los cambios sin guardar.", "Abrir")
      else { return false }
      resetContext()
      projects = History(w.project)
      active = w.active
      mode = w.mode
      maps = History(w.map)
      extra = w.extras
      if let variant=extra.mapOrigin?.variant { sceneVariants[variantKey]=variant }
      systemHistory = History(extra.systems)
      behaviorHistory = History(extra.behaviors)
      menuHistory = History(extra.menu)
      landHistory = History(extra.land)
      landBookmarks.removeAll();landRoute=("","","")
      treeHistory = History(extra.trees)
      binaries = w.binaries
      savedExtra = url == nil ? Extras() : extra
      savedScene = sceneStamp
      workURL = url
      stamp = key
      resetTools()
      painting = false
      outliner = false
      filter = "Todos"
      verified = nil
      projectURL = nil
      mapURL = nil
      report = url.map { "Proyecto abierto · " + $0.lastPathComponent } ?? "Guarda el nuevo mapa como .frostmod"
      if let type=extra.definitions.first(where:{$0.id==w.focusedBuilding}) ?? extra.definitions.first,
         section == .editor || w.focusedBuilding != nil { openType(type) }
      if extra.campaign != nil { section = .guide; guideStep = 1 }
      if extra.customTitle != nil {
        section = .map
        showGrid = extra.customGround?.imported != true
      }
      refreshProjects()
      mapSession = UUID()
      return true
  }
  func toggle(_ key: WritableKeyPath<Extras, [String]>, _ id: String) {
    if extra[keyPath: key].contains(id) {
      extra[keyPath: key].removeAll { $0 == id }
    } else {
      extra[keyPath: key].append(id)
    }
  }
  func placeImport(_ id: String, _ p: [Double]) -> Bool {
    guard let a = extra.assets.first(where: { $0.id == id && !$0.png }), let data = binaries[id],
      validPosition(p), extra.mask(at: p) != false
    else { return false }
    let o = Placed(asset: id, name: a.name, pos: p, footprint: AssetCodec.bounds(data))
    extra.instances.append(o)
    selected = o.id
    tool = .assets
    outliner = false
    return true
  }
}

struct Workshop: View {
  @ObservedObject var s: Studio
  @Environment(\.gameArt) private var art
  var body: some View {
    HStack(spacing: 0) {
      sidebar.onAppear { s.refreshProjects() }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in s.refreshProjects() }
      Divider()
      VStack(spacing: 0) {
        HStack(spacing: 9) {
          Label(s.workURL?.lastPathComponent ?? s.active + ".frostmod", systemImage: "folder")
            .font(.headline).lineLimit(1).truncationMode(.middle)
          if s.dirty { Circle().fill(amber).frame(width: 7, height: 7).accessibilityLabel(tr("Sin guardar")) }
          Spacer()
          Menu {
            ForEach(s.shelf) { entry in
              Button(entry.name + " · " + entry.url.lastPathComponent) {
                do { try s.loadWorkspace(entry.url) } catch { inform(error) }
              }
            }
            Divider()
            Button(tr("Mostrar Proyectos en Finder")) { NSWorkspace.shared.open(s.library.folder) }
            Button(tr("Actualizar lista")) { s.refreshProjects() }
          } label: { Image(systemName:"books.vertical") }.fixedSize().help(tr("Mis proyectos"))
          Button(authorText("Nuevo…","New…")) { s.newProjectSheet=true }.keyboardShortcut("n").help(tr("Nuevo proyecto…"))
          Button(tr("Abrir")) { s.open() }.keyboardShortcut("o")
          Button(tr("Guardar")) { s.saveWorkspace() }.keyboardShortcut("s").help(tr("Guardar proyecto"))
          Button(tr("Guardar copia…")) { s.saveWorkspace(copy: true) }.fixedSize()
        }.buttonStyle(GameButton()).padding(.horizontal,22).frame(height:54).background(ink.opacity(0.65))
        Divider()
        VStack(alignment: .leading, spacing: 14) {
          switch s.workshopTab {
          case 1: DataTables(s: s)
          case 2: ImportPane(s: s)
          case 3: PlayPane(s: s)
          default: summary
          }
          if s.busy { ProgressView().controlSize(.small) }
          if !s.report.isEmpty {
            Text(tr(s.report)).foregroundStyle(ice).lineLimit(4).textSelection(.enabled)
              .padding(.horizontal,20).padding(.bottom,12)
          }
        }.padding(s.workshopTab == 0 ? 0 : 22)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      }
    }
  }

  var sidebar: some View {
    VStack(spacing: 0) {
      ZStack {
        ForEach(["rim","dial"],id:\.self) { key in
          if let art = art.images[key] {
            Image(decorative:art,scale:1).renderingMode(.template).resizable()
              .frame(width:116,height:116).foregroundStyle(ice)
          }
        }
        GameIcon(name:"shippingbox",size:36).foregroundStyle(amber)
      }.frame(height:100)
      Text(tr("FROSTEDITOR")).font(.custom("Georgia-Bold",size:21)).tracking(2.1)
      Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.40.0")
        .font(.custom("Georgia",size:12)).tracking(2).foregroundStyle(ice).padding(.top,3)
      GameRule().padding(.vertical,14)
      VStack(alignment:.leading,spacing:4) {
        ForEach(0..<4, id: \.self) { i in
          Entry(
            title: ["Proyecto","Notas y guiones","Activos propios","Prueba y consola"][i],
            icon: ["shippingbox","list.bullet.rectangle","cube","play.circle"][i],
            active: s.workshopTab == i
          ) { s.workshopTab = i }
        }
        GameRule().padding(.vertical,8)
      }
      GeometryReader { geo in
        if let city = art.images["city"], geo.size.height >= 76 {
          Image(decorative:city,scale:1).resizable().scaledToFill()
            .frame(width:geo.size.width,height:min(160,geo.size.height)).clipped()
            .mask(LinearGradient(colors:[.clear,.white,.white,.white,.clear],
                                 startPoint:.leading,endPoint:.trailing))
            .frame(maxHeight:.infinity)
        }
      }.allowsHitTesting(false)
      VStack(spacing:7) {
        Text(tr("FROSTPUNK")).captionStyle()
        Text(s.engine.displayVersion).font(.custom("Georgia",size:16))
        Text(s.extra.customTitle ?? tr(s.city.name(s.mode))).foregroundStyle(ice).lineLimit(1)
        Button(tr("Ir al mapa")) { s.section = .map }.buttonStyle(GameButton()).padding(.top,4)
        if !art.missing.isEmpty {
          Text(tr("Interfaz parcial")).foregroundStyle(amber).help(tr(art.status))
        }
      }.padding(.bottom,9)
    }.padding(14).frame(width:250).background(GameSurface(texture:"ice",strength:0.73))
  }

  func banner(compact:Bool) -> some View {
    ZStack(alignment:.leading) {
      if let image = art.landscape(s.city.id) {
        GeometryReader { geo in
          Image(decorative:image,scale:1).resizable().scaledToFill()
            .frame(width:geo.size.width*0.79,height:geo.size.height)
            .clipped().frame(maxWidth:.infinity,alignment:.trailing)
        }
      }
      LinearGradient(stops:[.init(color:ink,location:0.21),.init(color:ink.opacity(0.72),location:0.4),
                            .init(color:.clear,location:0.73)],startPoint:.leading,endPoint:.trailing)
      LinearGradient(colors:[.clear,ink.opacity(0.6)],startPoint:.center,endPoint:.bottom)
      VStack(alignment:.leading,spacing:10) {
        Text(tr((s.extra.customTitle ?? s.city.name(s.mode)).uppercased())).captionStyle()
        Text(authorText("Mi proyecto","My project")).font(.custom("Georgia",size:31))
        Text(tr("Mod principal   ·   \(s.active)   /   \(s.mod.version)")).foregroundStyle(ice).lineLimit(1)
      }.padding(.horizontal,30).shadow(color:.black,radius:4)
    }.frame(height:compact ? 110 : 150).overlay(alignment:.bottom) { GameRule().offset(y:5) }
  }

  @ViewBuilder var summary: some View {
    GeometryReader { geo in
      projectContents(compact: geo.size.height < 500)
    }
    Button { s.section = .review } label: { Label(authorText("Probar y exportar","Test and export"), systemImage:"shippingbox") }.buttonStyle(GameButton(primary:true)).padding(.horizontal,24).padding(.bottom,12)
  }
  func projectContents(compact:Bool) -> some View {
    ScrollView {
      VStack(alignment:.leading,spacing:0) {
        banner(compact:compact)
        VStack(alignment:.leading,spacing:compact ? 10 : 16) {
          HStack(spacing:18) {
            projectField("Nombre público",prompt:s.active,text:$s.extra.name)
            projectField("Autor",prompt:"Nombre del autor",text:$s.extra.author)
          }
          if let campaign=s.extra.campaign {
            HStack {
              Label(tr(campaign.site ? "Variante local de Site113" : "Campaña personalizada"),systemImage:"book.closed.fill").foregroundStyle(amber)
              Spacer()
              Button(tr("Continuar en Guía")){s.section = .guide}.buttonStyle(GameButton())
            }
          }
          ProjectLaunchpad(s:s)
          Text(tr("ORDEN POR DEPENDENCIAS")).captionStyle()
          ForEach(s.work.order, id: \.self) { id in
            let m = s.project.mods[id]!
            HStack {
              GameIcon(name:"shippingbox").foregroundStyle(ice)
              Text(id + "  " + m.version).bold()
              Text(m.dependencies.map { $0.id + " " + $0.version }.joined(separator: ", "))
                .foregroundStyle(dim)
              Spacer()
              Text(tr("\(m.changes.count) de catálogo")).foregroundStyle(ice)
              Button(tr("Editar")) { s.active = id; s.section = .editor }.buttonStyle(GameButton())
            }.padding(.horizontal,14).padding(.vertical,6).background(GameSurface()).card()
          }
          Text(s.changeSummary).captionStyle()
          HStack(spacing:0) {
            tally(s.extra.treeCount,"Árboles y eventos","book")
            tally(s.total,"Valores","slider.horizontal.3")
            tally(s.maps.now.relocationCount,"Traslados","map")
            tally(s.allObjects.count,"Objetos","house")
            tally(s.extra.assets.count,"Activos","cube")
            tally(s.extra.brushes.count,"Trazos","pencil")
          }
          if s.extra.includesTerrain {
            Label(tr(s.extra.independent == true ? Valley.warning : s.city.terrainScope), systemImage:"mountain.2").foregroundStyle(amber)
          }
          if let c=s.extra.campaign {
            Text(tr(c.site ? "La variante usa el ID de la beta. Expórtala fuera del juego en una carpeta nueva." : "Campaña para macOS y FrostFramework 0.6. Valida el proyecto antes de probarlo en partida.")).foregroundStyle(ice)
          } else if s.extra.customGround != nil {
            Text(tr(s.developmentNotice ?? (s.extra.behaviors == nil ? CustomGround.notice : "FrostCity con comportamiento · Extrae las dos carpetas del ZIP en Mods. La escena suelta no incluye el comportamiento."))).foregroundStyle(ice).fixedSize(horizontal:false,vertical:true)
            projectField("Descripción de la ficha",prompt:"Ciudad independiente de Infinito.",text:Binding(
              get:{s.extra.customGround?.summary ?? ""},set:{s.extra.customGround?.summary = $0}))
            projectField("Información",prompt:"Resistencia · FrostEditor",text:Binding(
              get:{s.extra.customGround?.info ?? ""},set:{s.extra.customGround?.info = $0}))
            Text(tr("Los recursos usan las plantillas de invierno. Las demás mallas de biblioteca son decorativas. Invernia usa la animación y los atlas de 0.2.3.")).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
          } else {
          Text(tr(s.profileLabel))
            .foregroundStyle(ice).font(.callout)
          if let notice=s.developmentNotice {
            Text(tr(notice)).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)
          } else {
          DisclosureGroup(tr("Instalación del ZIP y compatibilidad")) {
            Text(tr("El mapa, las leyes, las investigaciones y los eventos se incluyen en \(s.active). El ZIP contiene una carpeta por mod con su mod.json. Cierra el juego y copia cada carpeta en FrostFramework/Mods. Puedes exportar hasta ocho modelos estáticos con materiales PBR y cubiertas de nieve."))
              .foregroundStyle(dim).fixedSize(horizontal:false,vertical:true).lineSpacing(2).padding(.top,6)
          }.foregroundStyle(ice).padding(.top,4)
          }
          }
          let local = s.work.excluded(s.engine)
          if !local.isEmpty {
            Text(tr("Solo en .frostmod · " + local.joined(separator: ", "))).foregroundStyle(amber)
          }
        }.padding(.horizontal,28).padding(.vertical,compact ? 12 : 21)
      }
    }
  }
  func projectField(_ title:String,prompt:String,text:Binding<String>) -> some View {
    VStack(alignment:.leading,spacing:7) {
      Text(tr(title)).foregroundStyle(ice).font(.custom("Georgia",size:15))
      TextField(tr(title),text:text,prompt:Text(tr(prompt))).textFieldStyle(.plain)
        .padding(.horizontal,10).frame(height:31).background(ink.opacity(0.7))
        .overlay(alignment:.bottom) { Rectangle().fill(ice.opacity(0.38)).frame(height:1) }
    }
  }
  func tally(_ count:Int,_ title:String,_ symbol:String) -> some View {
    VStack(spacing:6) {
      HStack(spacing:8) {
        GameIcon(name:symbol,size:19).foregroundStyle(count > 0 ? amber : ice)
        Text(String(count)).font(.custom("Georgia",size:20))
      }
      Text(tr(title)).font(.callout).foregroundStyle(dim).lineLimit(1).minimumScaleFactor(0.85)
    }.frame(maxWidth:.infinity)
  }
}

struct DataTables: View {
  @ObservedObject var s: Studio
  @State private var selected: String?
  @State private var query = ""
  @State private var language = "es"
  var body: some View {
    VStack(alignment: .leading) {
      Text(tr("Notas y guiones")).font(.title.bold())
      HStack {
        Button(tr("Edificios")) { s.section = .editor }
        Button(tr("Inicio y tecnologías")) {
          s.section = .map
          s.tool = .start
          s.painting = false
          s.outliner = false
        }
        Spacer()
        Menu(tr("Añadir fila")) {
          ForEach(TableRow.Kind.allCases.filter { ![.law,.tech,.event,.choice].contains($0) }, id: \.self) { k in
            Button(tr(k.rawValue)) {
              var r = TableRow(kind: k)
              r.key = "fila_" + r.id.prefix(8)
              s.extra.rows.append(r)
              selected = r.id
              query = ""
            }
          }
        }.fixedSize()
      }
      Text(
        tr("Estas notas se guardan solo en .frostmod. Para cambiar el juego usa las pestañas Leyes, Eventos e Investigaciones."
      )).foregroundStyle(amber)
      HStack(alignment: .top) {
        VStack {
          Search(text: $query, prompt: "Clave o tipo")
          ScrollView {
            LazyVStack {
              ForEach(
                s.extra.rows.filter {
                  query.isEmpty || ($0.key + $0.kind.rawValue).localizedStandardContains(query)
                }
              ) { r in
                Entry(
                  title: r.kind.rawValue + " · " + r.key, icon: "text.alignleft",
                  active: r.id == selected
                ) { selected = r.id }
              }
            }
          }
        }.frame(width: 236)
        Divider()
        if let i = s.extra.rows.firstIndex(where: { $0.id == selected }) {
          RowEditor(row: $s.extra.rows[i], s: s, selection: $selected, language: $language).id(
            selected)
        } else {
          Text(tr("Elige una fila o crea la primera.")).foregroundStyle(dim).padding()
        }
      }
    }
  }
}

private struct RowEditor: View {
  @Binding var row: TableRow
  @ObservedObject var s: Studio
  @Binding var selection: String?
  @Binding var language: String
  func link(_ title: String, _ value: Binding<String>) -> some View {
    HStack {
      Picker(tr(title), selection: value) {
        Text(tr("Fin")).tag("")
        ForEach(s.extra.rows) { r in Text(r.key).tag(r.id) }
      }
      Button(tr("Seguir")) { selection = value.wrappedValue }.disabled(value.wrappedValue.isEmpty)
    }
  }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        Text(tr(row.kind.rawValue)).font(.title2.bold())
        TextField(tr("Clave única"), text: $row.key)
        if row.kind != .text {
          if row.kind == .script {
            TextEditor(text: $row.field).font(.system(.body, design: .monospaced)).frame(height: 95)
            Text(tr("Lua · 4096 bytes. Solo se ejecuta desde la consola con confirmación.")).font(
              .caption
            ).foregroundStyle(dim)
          } else {
            TextField(tr("Campo, condición o requisito"), text: $row.field)
          }
          HStack {
            Text(tr("Valor"))
            TextField(tr("Valor"), value: $row.value, format: .number)
            Text(tr("Hora desde el inicio"))
            TextField(tr("Hora"), value: $row.hour, format: .number)
          }
          link("Siguiente", $row.next)
          link("Alternativa", $row.alternative)
        }
        Picker(tr("Idioma"), selection: $language) {
          ForEach(["es", "en", "fr", "de", "it", "pl", "ru", "pt", "zh", "ja", "ko"], id: \.self) {
            Text($0.uppercased()).tag($0)
          }
        }
        TextEditor(
          text: Binding(get: { row.text[language] ?? "" }, set: { row.text[language] = $0 })
        ).frame(height: 110)
        Button(tr("Eliminar fila"), role: .destructive) {
          let id = row.id
          selection = nil
          for i in s.extra.rows.indices {
            if s.extra.rows[i].next == id { s.extra.rows[i].next = "" }
            if s.extra.rows[i].alternative == id { s.extra.rows[i].alternative = "" }
          }
          s.extra.rows.removeAll { $0.id == id }
        }
      }.textFieldStyle(.roundedBorder).padding(6)
    }
  }
}
