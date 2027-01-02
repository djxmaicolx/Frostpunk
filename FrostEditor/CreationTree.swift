import SwiftUI

enum CreationTask:String,CaseIterable {
    case buildings, production, people, laws, research, events, maps, land, campaign, systems, menu, rules
    struct Info {
        let title,icon,art,description,action:String
        init(_ title:String,_ icon:String,_ art:String,_ description:String,_ action:String) {
            self.title=title;self.icon=icon;self.art=art;self.description=description;self.action=action
        }
    }
    var info:Info {
        let t=authorText
        switch self {
        case .buildings:return Info(tr("Edificios"),"Miniaturas","5f67c000",
            t("Abre la Casa para cambiar su coste o crear otra vivienda con nombre, modelo y entrada de construcción propios.","Open the House to edit its cost or add a home with its own name, model and construction entry."),t("Ver Casa y otros edificios","Explore buildings"))
        case .production:return Info(t("Producción","Production"),"Configuración","9e8254b4",
            t("Elige una receta del juego y ajusta cuánto consume y produce. Puedes añadir un aviso de escasez al mod.","Choose a game recipe and adjust its inputs and outputs. Add a low stock warning to your mod."),t("Configurar receta","Set up recipe"))
        case .people:return Info(t("Población","Population"),"Animaciones","0aee2cfa",
            t("Modifica reglas de trabajo, refugios y autómatas. Comprueba el efecto de cada ajuste experimental en una ciudad nueva.","Adjust work, shelter and automaton rules. Check each experimental setting in a new city."),t("Ver reglas de población","View population rules"))
        case .laws:return Info(tr("Leyes"),"Textos","090ecd5b",
            t("Elige un libro. Duplica una ley, edita sus efectos y conecta el camino para poder firmarla.","Choose a book. Duplicate a law, edit its effects and connect the path to sign it."),t("Abrir libro de leyes","Open book of laws"))
        case .research:return Info(tr("Investigaciones"),"Interfaz","527a5ffd",
            t("Crea una rama, cambia los costes o duplica una tecnología y personaliza sus modificadores.","Create a branch, change costs or duplicate a technology and customize its modifiers."),t("Abrir investigaciones","Open research"))
        case .events:return Info(tr("Eventos"),"Imágenes","272c9697",
            t("Elige un evento y vincula un dilema. Define las respuestas del jugador y sus consecuencias.","Choose an event and attach a dilemma. Write player choices and their consequences."),t("Editar eventos y dilemas","Edit events and dilemmas"))
        case .maps:return Info(tr("Mapas"),"Mapas","34853e3d",
            t("Elige un mapa para mover recursos y trazar calles. Comprueba por separado el relieve, las máscaras y los objetos locales.","Choose a map to move resources and draw roads. Check terrain, masks and local objects separately."),t("Abrir mapas","Open maps"))
        case .land:return Info(tr("Tierrahelada"),"Secuencias","403ff5e0",
            t("Elige un escenario para ver sus puntos y rutas. Coloca nuevos lugares en el mapa o consulta el atlas completo.","Choose a scenario to see its scouting locations and routes. Place new sites on the map or view all of Frostland."),t("Editar exploración","Edit exploration"))
        case .campaign:return Info(t("Campañas","Campaigns"),"Plantillas","985b4d1a",
            t("Parte de un escenario existente. La guía reúne el inicio, las expediciones, las decisiones y la exportación.","Start from a scenario. The guide covers the opening, expeditions, decisions and export."),t("Abrir guía de campañas","Open campaign guide"))
        case .systems:return Info(t("Clima y sistemas","Weather & systems"),"Efectos","ca549a36",
            t("Prueba un cambio de clima o dificultad. Revisa el momento, el escenario y el efecto antes de aplicarlo.","Try a weather or difficulty change. Review its timing, scenario and effect before applying."),t("Explorar sistemas","Explore systems"))
        case .menu:return Info(t("Menú e interfaz","Menu & interface"),"Datos del editor","20572d4b",
            t("Personaliza botones, títulos y pantallas. Activa la inclusión en el ZIP cuando quieras publicar los cambios compatibles.","Customize buttons, titles and screens. Enable ZIP inclusion to publish supported changes."),t("Editar menú","Edit menu"))
        case .rules:return Info(t("Reglas propias","Custom rules"),"Materiales","251f9d26",
            t("Combina un evento de ciudad, condiciones y acciones. Ensaya la regla en Bloques y aplícala al mod.","Combine a city event, conditions and actions. Rehearse your rule in Blocks and apply it to the mod."),t("Crear regla","Create rule"))
        }
    }
    static let statuses:[String:String] = {
        guard let data=try? Data(contentsOf:EditorRuntime.code.appendingPathComponent("Authoring.plist")),
              let rows=try? PropertyListDecoder().decode([String:String].self,from:data) else {return [:]}
        return rows
    }()
    var evidence:String {
        let t=authorText
        if self == .land {return t("Diseño local · fuera del ZIP","Local design · excluded from ZIP")}
        switch Self.statuses[rawValue] {
        case "VERIFIED_IN_GAME":return t("Ejemplo probado en Mac","Example tested on Mac")
        case "VERIFIED_OFFLINE":return t("Validado fuera del juego","Validated offline")
        case "PARTIAL":return t("Compatibilidad parcial","Partial support")
        case "BLOCKED_OR_REJECTED":return t("Operación bloqueada","Operation blocked")
        default:return t("Sin evidencia disponible","Evidence unavailable")
        }
    }
}

extension Studio {
    func launch(_ task:CreationTask) {
        guard CreationTask.statuses[task.rawValue] != "BLOCKED_OR_REJECTED" else {return}
        creationChoice=task
        switch task {
        case .buildings:selected=nil;selectItem(ObjectRole.house)
        case .production,.rules:ruleRequest=(task == .production);openProjectBlocks(task == .production ? .catalog:.events)
        case .systems,.people:systemGroup=(task == .people ? 3:0);systemID="";section = .systems
        case .laws:section = .laws
        case .research:section = .research
        case .events:section = .events
        case .maps:tool = .maps;painting=false;outliner=false;section = .map
        case .land:openExploration(explorationCity)
        case .campaign:section = .guide
        case .menu:section = .menu
        }
    }
}

struct CreationTree:View {
    @ObservedObject var s:Studio
    @State private var atlas=TreeAtlas()
    @State private var hot:CreationTask?
    @FocusState private var searching:Bool
    private var root:URL { s.library.folder.deletingLastPathComponent() }
    private var selection:CreationTask {s.creationChoice}
    private var query:String {s.creationSearch.trimmingCharacters(in:.whitespacesAndNewlines)}
    private var heading:some View {
        HStack(spacing:16) {
            VStack(alignment:.leading,spacing:4) {
                Text(authorText("¿Qué quieres crear?","What will you create?")).font(.custom("Baskerville",size:32))
                Button(authorText("Guía del primer mod","First mod guide")) { s.firstGuide() }.buttonStyle(.plain).foregroundStyle(ice)
            }
            Spacer()
            Button(authorText("Plantillas","Templates")+" · \(UniversalCatalog.all.count)") {s.templateSheet=true}
                .buttonStyle(GameButton(primary:true))
            HStack {
                GameIcon(name:"magnifyingglass",size:16)
                TextField(authorText("Buscar en Crear…","Search Create…"),text:$s.creationSearch).textFieldStyle(.plain).focused($searching)
                if !query.isEmpty {
                    Button {s.creationSearch=""} label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain).accessibilityLabel(tr("Limpiar"))
                }
            }.padding(9).frame(width:245).background(treeBlack).border(treeSilver.opacity(0.35))
            Button(tr("Nuevo proyecto…")){s.newProjectSheet=true}.keyboardShortcut("n")
            Button(tr("Abrir")){s.open()}.keyboardShortcut("o")
        }.buttonStyle(GameButton())
    }
    var body:some View {
        GeometryReader { geo in
            let side=min(400,max(310,geo.size.width*0.305))
            VStack(spacing:14) {
                heading
                HStack(spacing:24) {
                    if query.isEmpty { board }
                    else {searchResults}
                    inspector.frame(width:side)
                }
                HStack(spacing:16) {
                    if s.workURL == nil {
                        Text(authorText("Puedes empezar aquí y guardar tu proyecto más tarde.","Start here and save your project later.")).foregroundStyle(ice)
                    } else {Text(s.projectLabel).font(.headline).lineLimit(1)}
                    Spacer()
                    if let back=s.lastTool {
                        Button(authorText("Volver a ","Back to ")+back.toolLabel) {s.section=back}
                    }
                    Button(tr("Guardar proyecto")){s.saveWorkspace()}.keyboardShortcut("s")
                }.buttonStyle(.borderless)
            }.padding(.horizontal,max(24,geo.size.width*0.035)).padding(.vertical,17)
                .frame(maxWidth:1560,maxHeight:1000).frame(maxWidth:.infinity,maxHeight:.infinity)
        }.background {
            LibraryImage(root:root,path:"Recursos/Galeria/5/527a5ffd.webp",size:1600,fill:true)
                .overlay(treeBlack.opacity(0.78)).allowsHitTesting(false)
        }.task(id:root) {
            if let cached=TreeAtlas.cached,cached.root==root {atlas=cached.art;return}
            let url=root
            let art=await Task.detached(priority:.userInitiated){TreeAtlas.load(url)}.value
            if Task.isCancelled {return}
            atlas=art
            if art.icons.count==16 {TreeAtlas.cached=(url,art)}
        }
    }
    private var board:some View {
        GeometryReader { geo in
            let h=(geo.size.height-30)/4, w=geo.size.width/3
            let d=min(94,w*0.46,h*0.60)
            VStack(spacing:10) {
                ForEach(0..<4,id:\.self) { i in
                    HStack(spacing:0){
                        ForEach(0..<3,id:\.self) { j in
                            let task=CreationTask.allCases[i*3+j]
                            Button {
                                if selection==task {s.launch(task)} else {s.creationChoice=task}
                            } label: {
                                TreeMedallion(title:task.info.title,atlas:atlas,icon:atlas.icons[task.info.icon],active:selection==task,hot:hot==task,d:d,width:w,label:h<105 ? 24:29)
                            }.buttonStyle(.plain).onHover{hot=$0 ? task:nil}
                                .accessibilityAddTraits(selection==task ? .isSelected:[])
                                .accessibilityIdentifier("create."+task.rawValue)
                        }
                    }.frame(height:h)
                        .background {
                            treeBlack.opacity(0.64).overlay {
                                if let paper=atlas.paper {Image(decorative:paper,scale:1).resizable().scaledToFill().opacity(0.31).blendMode(.screen)}
                            }.clipped()
                        }.clipShape(RoundedRectangle(cornerRadius:7))
                        .overlay(RoundedRectangle(cornerRadius:7).strokeBorder(treeSilver.opacity(0.3)))
                        .overlay {
                            // Only connect tasks of the same family horizontally.
                            Canvas { context,_ in
                                let y=(h-(h<105 ? 24:29)+3)/2
                                for col in 1...2 {
                                    let x=w*CGFloat(col), radius=(w-d*1.72)/2
                                    guard radius>7 else {continue}
                                    var path=Path()
                                    path.move(to:CGPoint(x:x-radius,y:y))
                                    path.addLine(to:CGPoint(x:x+radius,y:y))
                                    context.stroke(path,with:.color(treeSilver.opacity(0.55)),lineWidth:1)
                                    var diamond=Path()
                                    diamond.move(to:CGPoint(x:x-4,y:y));diamond.addLine(to:CGPoint(x:x,y:y-4))
                                    diamond.addLine(to:CGPoint(x:x+4,y:y));diamond.addLine(to:CGPoint(x:x,y:y+4));diamond.closeSubpath()
                                    context.fill(diamond,with:.color(treeSilver))
                                }
                            }.allowsHitTesting(false)
                        }
                }
            }
        }
    }
    private var searchResults:some View {
        let matches=CreationTask.allCases.filter { [$0.info.title,$0.info.action,$0.info.description].joined(separator:" ").localizedStandardContains(query) }
        let items=s.items.filter { id,item in
            item.visible && [item.name,tr(item.name),id].contains{$0.localizedStandardContains(query)}
        }.sorted{$0.value.name.localizedStandardCompare($1.value.name) == .orderedAscending}
        let originals=AuthoringOriginal.matches(query)
        let custom=s.extra.definitions.filter{$0.title.localizedStandardContains(query)}
        return ScrollView {
            LazyVStack(alignment:.leading,spacing:5) {
                if matches.isEmpty && items.isEmpty && originals.isEmpty && custom.isEmpty {
                    ContentUnavailableView(tr("Sin resultados"),systemImage:"magnifyingglass",description:Text(authorText("Prueba con Casa, ley o clima.","Try House, law or weather.")))
                }
                ForEach(matches,id:\.self){task in
                    Entry(title:task.info.title,icon:"pencil",active:selection==task){s.creationChoice=task;s.creationSearch=""}
                }
                ForEach(custom) { type in
                    Entry(title:type.blockName,icon:"house",active:false,marked:true,verbatim:true){s.openType(type)}
                }
                ForEach(items,id:\.key){id,item in
                    Entry(title:item.name+" · "+item.category,icon:categoryIcons[item.category] ?? "cube",active:false){
                        s.selected=nil;s.selectItem(id)
                    }
                }
                ForEach(originals) { item in
                    Entry(title:item.text+" · "+item.section.toolLabel,icon:item.section.icon,active:false,verbatim:true) {
                        s.openOriginal(item)
                    }
                }
            }.padding(14)
        }.id(query).frame(maxWidth:.infinity,maxHeight:.infinity).background(treeBlack.opacity(0.9)).border(treeSilver.opacity(0.3))
    }
    private var inspector:some View {
        let info=selection.info
        return VStack(spacing:0) {
            GeometryReader { geo in
                VStack(spacing:0) {
                    LibraryImage(root:root,path:"Recursos/Galeria/\(info.art.prefix(1))/\(info.art).webp",size:800,fill:true)
                        .frame(height:geo.size.height*0.35)
                        .overlay(LinearGradient(colors:[.clear,treeBlack],startPoint:.center,endPoint:.bottom))
                    ScrollView {
                        VStack(alignment:.leading,spacing:10) {
                            Text(selection.evidence.uppercased()).captionStyle().fixedSize(horizontal:false,vertical:true)
                            Text(info.title).font(.custom("Baskerville",size:30))
                            Text(info.description).lineSpacing(3).foregroundStyle(treeSilver).fixedSize(horizontal:false,vertical:true)
                            if CreationTask.statuses[selection.rawValue] != "BLOCKED_OR_REJECTED" {
                                alternatives.padding(.top,3)
                            }
                        }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,18).padding(.vertical,8)
                    }.id(selection)
                }
            }
            Button { s.launch(selection) } label:{
                HStack {Text(info.action);Spacer();Image(systemName:"chevron.right")}
            }.buttonStyle(GameButton(primary:true)).disabled(CreationTask.statuses[selection.rawValue]=="BLOCKED_OR_REJECTED").padding(16)
        }.background(treeBlack).padding(5).border(treeSilver.opacity(0.65))
            .overlay(alignment:.top) { GameRule().frame(width:170).offset(y:-4) }
    }
    @ViewBuilder private var alternatives:some View {
        let t=authorText
        VStack(alignment:.leading,spacing:9) {
            switch selection {
            case .buildings:
                Button(t("Crear otra Casa sin cambiar la original","Add a House and keep the original")) {
                    do {try s.useBuildingFromLibrary(ObjectRole.house,action:.derive)} catch {inform(error)}
                }
                Button(t("Elegir modelo en la biblioteca","Choose a library model")) {s.libraryStart="Modelos";s.section = .library}
                Button(t("Empezar sin plantilla","Start without a template")){s.createBuilding()}
            case .production:Button(t("Buscar edificio o receta","Find a building or recipe")){s.section = .editor}
            case .people,.systems:Button(t("Editar condiciones iniciales","Edit starting conditions")){s.tool = .start;s.painting=false;s.outliner=false;s.section = .map}
            case .laws,.events,.research:
                Button(t("Programar con bloques","Program with blocks")){s.openProjectBlocks(selection == .laws ? .laws : selection == .events ? .stories:.research)}
            case .maps:Button(t("Importar recursos propios","Import custom assets")) {s.workshopTab=2;s.section = .workshop}
            case .menu:Button(t("Ver recursos de interfaz","Browse interface assets")){s.libraryStart="Interfaz";s.section = .library}
            case .rules:
                Button(t("Abrir lienzo de bloques","Open block canvas")){s.openProjectBlocks()}
                Button(t("Lógica avanzada de ciudad","Advanced city logic")){s.section = .editor;s.beginLogic(global:true)}
            case .land:Button(t("Abrir campañas","Open campaigns")){s.section = .guide}
            case .campaign:Button(t("Editar eventos globales","Edit global events")){s.section = .events}
            }
        }.buttonStyle(AuthoringLink())
    }
}

struct AuthoringLink:ButtonStyle {
    func makeBody(configuration:Configuration) -> some View {
        HStack(spacing:7) {
            Image(systemName:"chevron.right").font(.caption.bold()).foregroundStyle(treeGold)
            configuration.label.multilineTextAlignment(.leading)
        }.foregroundStyle(configuration.isPressed ? treeGold : Color(red:0.65,green:0.89,blue:0.99)).contentShape(Rectangle())
    }
}

// Retain the source ID and class even when a technology or event has the same title.
struct AuthoringOriginal: Identifiable {
    let kind,key,es,en:String
    var id:String {kind+"/"+key}
    var text:String {authorText(es,en)}
    var section:SectionID {kind=="law" ? .laws : kind=="tech" ? .research : .events}
    static let all:[Self]=["law","tech","event","dilemma"].flatMap { kind -> [Self] in
        let localized = kind == "law" ? GameLabels.tables.law : GameLabels.tables.event
        return (ProjectTreeBlocks.shared.options[kind] ?? []).map { pair in
            let name=pair.1
            let title=name.components(separatedBy:" · ").map { part in
                (kind == "tech" ? nil : localized[part]) ?? GameLabels.english[part] ?? part
            }.joined(separator:" · ")
            return Self(kind:kind,key:pair.0,es:name,en:title)
        }
    }
    static func matches(_ text:String) -> [Self] {
        all.filter { $0.es.localizedStandardContains(text) || $0.en.localizedStandardContains(text) || $0.key.localizedStandardContains(text) }
    }
}
extension Studio {
    func openOriginal(_ item:AuthoringOriginal) {
        section=item.section
        treeRequest=item.key
    }
}
