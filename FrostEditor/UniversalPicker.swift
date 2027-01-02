import SwiftUI

struct UniversalCatalog:Identifiable {
    let id:String, group:Int, spanish:String, english:String, keywords:String
    var title:String {authorText(spanish,english)}
    init(_ id:String,_ group:Int,_ es:String,_ en:String,_ keywords:String) {
        self.id=id; self.group=group; spanish=es; english=en; self.keywords=keywords
    }
    static let priority=["T01","T02","T10","T12","T13","T16","T35","T34","T25","T32"]
    static let all:[Self]=[
        .init("T01",1,"Encuentro de exploración","Exploration encounter","Punto, relato, ilustración, respuestas, condiciones y consecuencias"),
        .init("T02",1,"Ruta de descubrimiento","Discovery route","Origen, destinos, visibilidad inicial y variantes del mapa"),
        .init("T03",1,"Diario y revisita","Journal and return visit","Lugar, tarea pendiente, texto y condición de cierre"),
        .init("T04",1,"Puesto remoto y descubrimiento","Remote outpost and discovery","Destino, condición de descubrimiento, mercancía y puesto"),
        .init("T05",1,"Recogida de lotes en el diario","Journal cargo loads","Punto, material, cantidad por viaje y existencias"),
        .init("T06",1,"Trueque desde una instalación","Trade at a facility","Instalación, orden de envío, precio y mercancías de vuelta"),
        .init("T07",1,"Cambiar un lugar al avanzar","Change a location on progression","Punto actual, sustituto, condición y estado de visita"),
        .init("T08",1,"Equipo de expedición","Expedition team","Edificio de origen, función, plazas y fase de servicio"),
        .init("T09",1,"Convoy y entrega por etapas","Convoy and staged delivery","Muelle, destino, pasajeros o carga, límites, plazo y objetivo"),
        .init("T10",2,"Evento con decisión","Decision event","Día, hora, título, texto, dos respuestas y variación de reservas"),
        .init("T11",2,"Editar un suceso existente","Edit an existing event","Registro original, activación, probabilidad, texto o pausa"),
        .init("T12",2,"Aviso compacto con imagen","Compact notice with image","Disparador, título, carta o retrato y botón de cierre"),
        .init("T13",2,"Decisión de pantalla completa","Full-screen decision","Escena, relato, ilustración, alternativas y continuación o final"),
        .init("T14",2,"Suceso dirigido a una entidad","Entity event","Edificio, agente o pila, condición y acción de localización"),
        .init("T15",2,"Evento diferido o repetible","Delayed or recurring event","Hecho inicial, condición, demora, límite de repeticiones y efecto"),
        .init("T16",2,"Misión con objetivos y plazo","Timed objectives","Objetivos, plazo, progreso, éxito y fallo"),
        .init("T17",2,"Cambio de fase","Phase change","Condición de paso, desbloqueos, edificios y tecnologías que se conservan"),
        .init("T18",2,"Calendario de clima","Weather schedule","Fecha, temperatura, precipitación, duración y transición"),
        .init("T19",2,"Crisis y estado social","Crisis and social conditions","Indicador, umbral, cambio, solicitud y consecuencia"),
        .init("T20",2,"Generador inicial y pozo","Starting generator and pit","Estado inicial, torre visible, acceso al mapa y permiso de activación"),
        .init("T21",2,"Ajustes iniciales de ciudad","Starting city settings","Ciudad, existencias, población, edificios, hora, temperatura e investigaciones"),
        .init("T22",2,"Regla periódica de recursos","Periodic resource rule","Intervalo, material, umbral y acción de aviso o producción"),
        .init("T23",3,"Edificio independiente con función","Independent functional building","Base, nombre, modelo, coste, función, categoría y requisito"),
        .init("T24",3,"Coste y duración de obra","Construction time and cost","Tipo de edificio, recurso, cantidad y horas"),
        .init("T25",3,"Receta de producción","Production recipe","Edificio, receta, insumos y salidas"),
        .init("T26",3,"Capacidad de depósito","Storage capacity","Tipo de depósito, material y capacidad"),
        .init("T27",3,"Rendimiento de recolección","Gathering yield","Instalación, recurso y tasa"),
        .init("T28",3,"Fuentes y alcance de recolección","Sources and gathering range","Puesto, radio y fuentes compatibles"),
        .init("T29",3,"Mantenimiento de un edificio","Building upkeep","Instalación, material y coste de funcionamiento"),
        .init("T30",3,"Cadena de mejoras","Upgrade chain","Tipo de origen, niveles, tecnologías, costes y sustitución"),
        .init("T31",3,"Parcela vinculada","Reserved plot","Punto de anclaje, edificio, giro, acceso y bloqueo inicial"),
        .init("T32",3,"Construcción por fases","Staged construction","Fases, costes, requisitos, porcentajes y apariencia"),
        .init("T33",3,"Acción de edificio y desmontaje","Building action and dismantling","Edificio, acción, condición, fase y texto de bloqueo"),
        .init("T34",3,"Botón y contador por instancia","Per-instance button and counter","Edificio, botón, variable, umbral, reinicio y acción"),
        .init("T35",3,"Panel de edificio","Building panel","Tipo, pestañas, indicadores, acciones y visibilidad"),
        .init("T36",3,"Rendimiento por fuente","Yield by source","Instalación, actividad, cantidad, unidad y factor"),
        .init("T37",3,"Duración de un ciclo de fabricación","Manufacturing cycle time","Receta, duración y unidad"),
        .init("T38",3,"Perfil de vapor del generador","Generator steam profile","Nivel, activación, gasto de mantenimiento y condición"),
        .init("T39",4,"Colocación en la ciudad","City placement","Escena, objeto compatible, posición, orientación y variante"),
        .init("T40",4,"Tramo de calle","Street segment","Radial o arco, extremos, anillo y conexiones"),
        .init("T41",4,"Relieve y superficie","Terrain and surface","Escena, importación o trazo, alturas y material"),
        .init("T42",4,"Despejar una zona","Clear an area","Área, obstáculos, elementos protegidos y momento de retirada"),
        .init("T43",4,"Aspecto por estado","Appearance by state","Objeto o terreno, estados, condición y aspecto de cada estado"),
        .init("T44",4,"Ciudad nueva y mapa exterior","New city and exterior map","Base, contorno, generador, suministros, escenario y variante exterior"),
        .init("T45",5,"Campaña derivada","Derived campaign","Escenario base, identificador, nombre, grupo y descripción"),
        .init("T46",5,"Disponibilidad de una ley","Law availability","Ley, permiso de firma y activación"),
        .init("T47",5,"Duración de investigación","Research time","Tecnología y horas base"),
        .init("T48",5,"Libro de leyes con ramas","Branching book of laws","Categoría, leyes, condiciones, exclusiones y efectos"),
        .init("T49",5,"Tecnología con desbloqueo","Technology with unlock","Tecnología, posición, requisito, coste, duración y efecto"),
        .init("T50",5,"Sección del Taller por fase","Workshop tab by phase","Fase, grupo, pestaña, tecnologías y permiso"),
        .init("T51",5,"Límite inicial de recursos","Initial resource cap","Escenario, material y límite inicial"),
        .init("T52",6,"Catálogo con páginas","Paged catalogue","Catálogo, grupos, columnas y área visible"),
        .init("T53",6,"Menú y selector","Menu and selector","Entrada, posición, texto, imagen y acción permitida"),
        .init("T54",6,"Barra y panel de ciudad","City bar and panel","Recurso o variable, posición, icono, valor y visibilidad"),
        .init("T55",6,"Ilustración por estado","Illustration by state","Ilustraciones, estado, aparición y animación"),
        .init("T56",6,"Modelo estático con material","Static model with material","Malla, material, textura, nieve y destino"),
        .init("T57",6,"Modelo animado por piezas","Animated model parts","Piezas, pistas, cadencia, inicio y pose final")
    ]
    static func area(_ index:Int)->String {
        switch index {
        case 0:return authorText("Primeras 10","First 10")
        case 1:return tr("Tierrahelada")
        case 2:return authorText("Ciudad y eventos","City and events")
        case 3:return tr("Edificios")
        case 4:return tr("Mapa")
        case 5:return authorText("Escenario y progreso","Scenario and progress")
        case 6:return authorText("Interfaz y modelos","Interface and models")
        default:return tr("Todos")
        }
    }
    static func context(_ section:SectionID)->Int {
        switch section {
        case .land:return 1
        case .events,.systems:return 2
        case .editor:return 3
        case .map:return 4
        case .laws,.research,.guide:return 5
        case .menu:return 6
        default:return 0
        }
    }
    static func filtered(_ group:Int,_ text:String)->[Self] {
        let terms=text.split(whereSeparator:\.isWhitespace)
        if terms.isEmpty {
            if group==0 {return priority.compactMap{code in all.first{$0.id==code}}}
            return all.filter{group==7 || $0.group==group}
        }
        return all.filter{ item in
            let search=[item.id,item.spanish,item.english,item.keywords,area(item.group)].joined(separator:" ")
            return terms.allSatisfy{search.localizedStandardContains(String($0))}
        }
    }
}

struct UniversalPicker:View {
    @ObservedObject var s:Studio
    @State private var expanded=false
    private let size:CGSize
    @State private var area:Int
    @State private var search=""
    @State private var selected=""
    init(s:Studio,initial:String="",size:CGSize?=nil){
        let screen=NSScreen.main?.visibleFrame.size ?? CGSize(width:1160,height:800)
        self.size=size ?? CGSize(width:min(1270,max(980,screen.width-70)),height:min(780,max(580,screen.height-110)))
        self.s=s
        let group=UniversalCatalog.all.first{$0.id==initial}?.group
        _area=State(initialValue:UniversalCatalog.priority.contains(initial) ? 0 : (group ?? UniversalCatalog.context(s.section)))
        _selected=State(initialValue:initial)
    }
    private var results:[UniversalCatalog] {UniversalCatalog.filtered(area,search)}
    private var list:some View {
        VStack(spacing:10){
            TextField(authorText("Buscar entre las 57…","Search all 57…"),text:$search)
                .textFieldStyle(.roundedBorder)
            Picker("",selection:$area){
                ForEach([0,7,1,2,3,4,5,6],id:\.self){ i in
                    Text(UniversalCatalog.area(i)+(i==0 ? "" : " · \(UniversalCatalog.filtered(i,"").count)")).tag(i)
                }
            }.labelsHidden().disabled(!search.isEmpty).onChange(of:area){_,_ in selected=""}
            ScrollView {
                LazyVStack(spacing:3) {
                    ForEach(results) { t in
                        let active=selected==t.id || (!results.contains{$0.id==selected} && t.id==results.first?.id)
                        Button {selected=t.id} label:{
                            HStack(alignment:.firstTextBaseline,spacing:9) {
                                Text(t.id).font(.system(.caption,design:.monospaced)).foregroundStyle(treeGold)
                                Text(t.title).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                                Spacer(minLength:0)
                                if UniversalLab.supports(t.id) {Image(systemName:"flask").foregroundStyle(treeGold)}
                            }.padding(9).background(active ? treeGold.opacity(0.13) : Color.clear).overlay(alignment:.leading){if active {Rectangle().fill(treeGold).frame(width:2)}}
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected:[])
                    }
                }
            }.id("\(area)-\(search)")
            if results.contains(where:{UniversalLab.supports($0.id)}) {
                Label(authorText("Ensayo local, fuera del ZIP","Local rehearsal, excluded from ZIP"),systemImage:"flask").font(.caption).foregroundStyle(treeSilver)
            } else {
                Text(authorText("Aplica antes de cambiar de plantilla.","Apply before switching templates.")).font(.caption).foregroundStyle(treeSilver)
            }
        }.padding(12).frame(width:238).background(treeBlack.opacity(0.74))
    }
    @ViewBuilder private func form(_ code:String)->some View {
        if UniversalLand.supports(code) { UniversalLandForm(s:s,code:code) }
        else if UniversalStory.supports(code) { UniversalStoryForm(s:s,code:code) }
        else if UniversalBuilding.supports(code) { UniversalBuildingForm(s:s,code:code) }
        else if UniversalLab.supports(code) { UniversalLabForm(s:s,code:code) }
        else { UniversalToolsForm(s:s,code:code) }
    }
    var body:some View {
        VStack(spacing:0){
            HStack {
                Button {expanded.toggle()} label:{
                    Image(systemName:"sidebar.left")
                }.help(authorText("Mostrar u ocultar catálogo","Toggle catalog"))
                Text(authorText("Plantillas universales","Universal templates")).font(.custom("Baskerville",size:23))
                Spacer()
                Text(s.projectLabel).foregroundStyle(ice).lineLimit(1)
                Button(tr("Cerrar")){s.finishTemplate()}.keyboardShortcut(.cancelAction)
            }.padding(.horizontal,16).padding(.vertical,10)
            Divider()
            HStack(spacing:0){
                if !expanded {list}
                if let item=results.first(where:{$0.id==selected}) ?? results.first {
                    ScrollView {
                        VStack(alignment:.leading,spacing:10){
                            HStack {
                                Text(item.id).captionStyle().foregroundStyle(treeGold)
                                Text(item.title).font(.custom("Baskerville",size:21))
                                Spacer()
                                Text(UniversalCatalog.area(item.group))
                                    .font(.caption).foregroundStyle(ice)
                            }
                            if s.trial.active {
                                Text(authorText("Termina la simulación para editar el proyecto.","End the simulation to edit the project.")).foregroundStyle(amber)
                            } else if ["T39","T40","T41","T42"].contains(item.id),s.extra.campaign != nil {
                                Text(authorText("La campaña conserva su escena original. Abre un proyecto de mapa independiente para editar la ciudad.","The campaign retains its original scene. Open a separate map project to edit the city.")).foregroundStyle(amber)
                                Button(tr("Abrir")){s.finishTemplate();DispatchQueue.main.async{s.openWorkspace()}}
                            } else {
                                form(item.id).disabled(s.busy)
                            }
                        }.frame(maxWidth:.infinity,alignment:.leading).padding(14)
                    }.id(item.id)
                } else {
                    Text(authorText("Sin resultados. Prueba otro término.","No matches. Try another term.")).frame(maxWidth:.infinity)
                }
            }
        }.frame(width:size.width,height:size.height).background(GameSurface(texture:"ice",strength:0.44))
    }
}
