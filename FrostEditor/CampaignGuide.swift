import SwiftUI

struct CampaignGuide:View {
    @ObservedObject var s:Studio
    @Environment(\.gameArt) private var art
    @State private var scene="13c36b98"
    @State private var owner="mi_campana"
    @State private var title="El último refugio"
    @State private var source:Data?
    @State private var available=[String]()
    @State private var failure=""
    @State private var lawSearch=""
    @State private var buildings=false
    @State private var tech=false
    @State private var demo=[1,5,6]
    @State private var selected:UUID?
    private let names=["Empezar","Escenario","HUD y recursos","Tierrahelada","Eventos y dilemas","Leyes y tecnología","Terreno y Blender","Validar y exportar"]
    private let symbols=["flag","building.2","rectangle.topthird.inset.filled","map","text.bubble","lightbulb","mountain.2","shippingbox"]
    private var draft:CampaignDraft? {s.extra.campaign}
    private var site:Bool {draft?.site==true}
    private var step:Int {s.guideStep}
    private func city(_ id:String)->String {s.engine.maps.first(where:{$0.id==id})?.name("Endurance") ?? id}
    private func input<T>(_ path:WritableKeyPath<CampaignDraft,T>,_ initial:T)->Binding<T> {
        Binding(get:{s.extra.campaign?[keyPath:path] ?? initial},set:{s.extra.campaign?[keyPath:path]=$0})
    }
    private func time(_ path:WritableKeyPath<InitialRules,Int>)->Binding<Int> {
        Binding(get:{s.rules[keyPath:path]},set:{value in
            var rules=s.rules; rules[keyPath:path]=value
            s.updateDesign{$0.rules=rules==s.city.preset ? nil : rules}
        })
    }
    private func membership(_ path:WritableKeyPath<CampaignDraft,Set<String>>,_ key:String,invert:Bool=false)->Binding<Bool> {
        Binding(get:{(draft?[keyPath:path].contains(key) ?? false) != invert},set:{flag in
            if flag != invert {s.extra.campaign?[keyPath:path].insert(key)}
            else {s.extra.campaign?[keyPath:path].remove(key)}
        })
    }
    private func refresh(_ alternate:URL?=nil) {
        do {
            let files=try SiteKit.read(alternate ?? SiteKit.folder)
            if let alternate { UserDefaults.standard.set(alternate,forKey:SiteKit.key) }
            source=files[SiteKit.recipe];failure=""
            if let source,let doc=try JSONSerialization.jsonObject(with:source) as? [String:Any],
               let config=doc["scenario"] as? [String:Any],let list=config["buildings"] as? [String:Any] {
                available=list["unlockGuids"] as? [String] ?? []
            }
        } catch { failure=error.localizedDescription;source=nil }
    }
    private var locate:some View {
        Button(tr("Localizar beta…")) {
            let panel=NSOpenPanel()
            panel.canChooseDirectories=true;panel.canChooseFiles=false
            panel.message="Elige la carpeta de la beta 0.3.4 que contiene mod.json, Campaigns y Native."
            if panel.runModal() == .OK,let url=panel.url {refresh(url)}
        }
    }
    private func note(_ text:String,_ color:Color=ice)->some View {
        Text(tr(text)).font(.system(size:14)).foregroundStyle(color).fixedSize(horizontal:false,vertical:true).lineSpacing(3)
    }
    private func heading(_ text:String)->some View {Text(tr(text)).font(.custom("Georgia-Bold",size:18))}
    private func callout<Content:View>(@ViewBuilder content:()->Content)->some View {
        VStack(alignment:.leading,spacing:11,content:content).frame(maxWidth:.infinity,alignment:.leading).padding(17).card()
    }
    private var navigation:some View {
        VStack(alignment:.leading,spacing:12) {
            Text(tr("GUÍA DE CAMPAÑAS")).captionStyle().padding(.horizontal,12)
            ScrollView {
                VStack(spacing:4) {
                    ForEach(names.indices,id:\.self) { i in
                        Button {s.guideStep=i} label:{
                            HStack(spacing:10) {
                                Text(tr(String(format:"%02d",i+1))).monospacedDigit().font(.caption).opacity(0.7)
                                Image(systemName:symbols[i]).frame(width:19)
                                Text(tr(names[i])).fontWeight(step==i ? .bold : .medium)
                                Spacer(minLength:0)
                            }.foregroundStyle(step==i ? amber : ice).padding(11)
                                .background(step==i ? amber.opacity(0.12) : .clear)
                                .overlay(alignment:.leading){if step==i {Rectangle().fill(amber).frame(width:2)}}
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
            Divider()
            VStack(alignment:.leading,spacing:8) {
                Text(tr(draft==nil ? "PROYECTO ACTUAL" : site ? "VARIANTE DE SITE113" : "CAMPAÑA PROPIA")).captionStyle()
                Text(s.extra.name.isEmpty ? s.active:s.extra.name).font(.headline).lineLimit(2)
                if draft != nil { Button(tr("Guardar proyecto")){s.saveWorkspace()}.keyboardShortcut("s") }
                Button(tr("Abrir .frostmod…")){s.openWorkspace()}.keyboardShortcut("o")
            }.padding(.horizontal,10)
        }.padding(.horizontal,12).padding(.vertical,20).frame(width:226).background(GameSurface(texture:"ice",strength:0.65))
    }
    private var banner:some View {
        ZStack(alignment:.leading) {
            if let picture=art.landscape(step==0 ? "0d8ed6c5" : draft?.scene ?? "0d8ed6c5") {
                GeometryReader { g in
                    Image(decorative:picture,scale:1).resizable().scaledToFill().frame(width:g.size.width*0.72,height:g.size.height)
                        .clipped().frame(maxWidth:.infinity,alignment:.trailing)
                }
            }
            LinearGradient(colors:[ink,ink.opacity(0.86),.clear],startPoint:.leading,endPoint:.trailing)
            VStack(alignment:.leading,spacing:9) {
                Text(tr(step==0 ? "WHAT IF    /    EL ÚLTIMO OTOÑO" : "CAPÍTULO \(step+1) DE 8    /    "+(site ? "SITE113" : "FROSTEDITOR"))).captionStyle()
                Text(tr(step==0 ? "Crea tu propia campaña" : names[step])).font(.custom("Georgia",size:30))
            }.padding(.horizontal,30).shadow(radius:4)
        }.frame(height:step==0 ? 121 : 89).clipped().overlay(alignment:.bottom){GameRule().offset(y:5)}
    }
    var body:some View {
        HStack(spacing:0) {
            navigation
            Divider()
            VStack(spacing:0) {
                ScrollView {
                    banner
                    VStack(alignment:.leading,spacing:17) {
                        if !failure.isEmpty && (step==0 || site) {HStack{note(failure,amber);Spacer();locate}}
                        if step==0 {start}
                        else if step==6 {terrain}
                        else if draft==nil {
                            note("Elige la beta o una base de campaña para editar este capítulo. Si ya guardaste tu trabajo, abre su archivo .frostmod.")
                            Button(tr("Elegir campaña")){s.guideStep=0}.buttonStyle(GameButton(primary:true))
                        } else {
                            switch step {
                            case 1: scenario
                            case 2: hud
                            case 3: route
                            case 4: stories
                            case 5: progression
                            default: finish
                            }
                        }
                    }.frame(maxWidth:980,alignment:.leading).padding(.horizontal,30).padding(.vertical,22)
                        .frame(maxWidth:.infinity,alignment:.center)
                }.id(step).clipped()
                Divider()
                HStack(spacing:14) {
                    if s.busy {ProgressView().controlSize(.small)}
                    Text(tr(s.report.isEmpty ? "Guarda el proyecto para seguir en otra sesión." : s.report))
                        .lineLimit(2).foregroundStyle(ice).textSelection(.enabled).help(tr(s.report))
                    Spacer(minLength:0)
                    if step>0 {Button(tr("Anterior")){s.guideStep-=1}.buttonStyle(GameButton())}
                    if step<7 && draft != nil { Button(tr("Siguiente  ›")){s.guideStep+=1}.buttonStyle(GameButton(primary:true)) }
                }.padding(.horizontal,22).frame(height:56).background(ink)
            }.background(ink.opacity(0.87))
        }.onAppear{refresh()}.sheet(isPresented:$tech){InitialList(s:s,tech:true)}
    }
    private var start:some View {
        VStack(alignment:.leading,spacing:15) {
            note("En el Emplazamiento 113, terminar el generador cambia el destino del campamento. Sigue la ruta del Crève-neige y decide qué ocurre al llegar el invierno.")
            HStack(alignment:.top,spacing:15) {
                callout {
                    Text(tr("CASO PRÁCTICO    /    0.3.4")).captionStyle()
                    heading("El último otoño · What If")
                    note("Reconstruye la beta local. Cambia la ruta francesa, los dilemas y los permisos del HUD en una variante separada.")
                    Label(tr(source==nil ? "Falta la beta local" : "14 archivos verificados"),systemImage:source==nil ? "folder.badge.questionmark":"checkmark.seal").foregroundStyle(ice)
                    Button(tr("Crear variante de Site113")){s.beginCampaign(true)}.buttonStyle(GameButton(primary:true)).disabled(source==nil)
                }
                callout {
                    Text(tr("NUEVO PROYECTO")).captionStyle()
                    heading("Campaña personalizada")
                    Picker(tr("Base"),selection:$scene) { ForEach(CampaignBase.scenes,id:\.self){Text(tr(city($0))).tag($0)} }
                    HStack {Text(tr("Título"));TextField(tr("Título"),text:$title)}
                    HStack {Text(tr("ID"));TextField(tr("mi_campana"),text:$owner)}
                    Button(tr("Crear campaña")){s.beginCampaign(false,scene:scene,owner:owner,title:title)}.buttonStyle(GameButton())
                }
            }
            if draft != nil {Button(tr("Continuar con "+s.active)){s.guideStep=1}.buttonStyle(GameButton())}
            DisclosureGroup(tr("Cómo se hizo la beta y qué necesitas")) {
                VStack(alignment:.leading,spacing:9) {
                    note("La beta original se creó con scripts de composición y un controlador nativo. FrostEditor parte de su receta y verifica sus recursos originales en cada exportación. Guarda el .frostmod y conserva la carpeta de la beta.")
                    note("Una campaña propia usa el selector general de FrostFramework. Hereda los requisitos del escenario y su DLC. No incorpora el controlador, la transición del día 45 ni el HUD específico de Site113.")
                    locate
                }.padding(.top,8)
            }
        }
    }
    private func preset(_ label:String,_ path:WritableKeyPath<CampaignDraft,String>)->some View {
        Picker(tr(label),selection:input(path,"")) {
            Text(tr("Heredar de la base")).tag("")
            ForEach(CampaignBase.scenes,id:\.self){id in Text(tr(city(id))).tag(id)}
        }
    }
    private var scenario:some View {
        VStack(alignment:.leading,spacing:16) {
            note("Partimos de El último otoño y clonamos ciudad, Tierrahelada y configuraciones con identificadores propios. Así conservamos la campaña original. Tu base es "+city(draft?.scene ?? "")+".")
            callout {
                if site {heading("What If   /   Site113");note("El selector animado y la transición de la obra al invierno dependen de la identidad de la beta. Para usar otro título y grupo, crea una campaña personalizada.")}
                else {
                    Text(tr("FICHA DEL SELECTOR")).captionStyle()
                    LabeledContent("Título"){TextField(tr("Título"),text:$s.extra.name)}
                    LabeledContent("Grupo"){TextField(tr("Grupo de campañas"),text:input(\.group,""))}
                }
                TextField(tr("Descripción de la campaña"),text:input(\.summary,""),axis:.vertical).lineLimit(2...5)
                LabeledContent("Autor"){TextField(tr("Opcional"),text:$s.extra.author)}
            }
            callout {
                heading("Inicio de la partida")
                HStack(spacing:18) {
                    Stepper(tr("Hora  \(s.rules.hour)"),value:time(\.hour),in:0...23).fixedSize()
                    Stepper(tr("Minuto  \(s.rules.minute)"),value:time(\.minute),in:0...59).fixedSize()
                    Spacer()
                    Button(tr("Ver ciudad base")){s.section = .map}
                }
                Button(tr("Programar la campaña en Bloques")){s.openProjectBlocks(.stories)}
                preset("Población",\.population);preset("Provisiones",\.resources);preset("Clima",\.weather)
                note("Cada perfil sustituye la configuración completa de ese aspecto. Al mezclar escenarios, comprueba los oficios, el clima y la compatibilidad de las misiones en partida.",dim)
            }
        }
    }
    private var hud:some View {
        VStack(alignment:.leading,spacing:16) {
            note("La obra usa perfiles estructurales, aleaciones de acero e intercambiadores. Site113 mantiene el permiso de constructor y su controlador comprueba si el juego muestra los tres materiales en las posiciones 07, 08 y 09 del HUD.")
            if site {
                callout {
                    Toggle(tr("Conceder el permiso inicial de materiales de construcción"),isOn:input(\.materials,true))
                    if draft?.materials==true {
                        HStack(spacing:12) {
                            ForEach(0..<3,id:\.self){i in
                                VStack(spacing:8) {
                                    Text(tr(["Perfiles","Aleaciones","Intercambiadores"][i])).font(.headline)
                                    Stepper(tr("\(demo[i])"),value:$demo[i],in:0...999).monospacedDigit().fixedSize()
                                }.padding(12).frame(maxWidth:.infinity).background(ink)
                            }
                        }
                    }
                    note("El ensayo del día 1 utilizó FrostTrainer para añadir 1, 5 y 6 unidades. Aquí solo se exporta el permiso. El juego calcula las cantidades.",dim)
                    Divider()
                    Stepper(tr("Mantenimiento del generador apagado   ·   \(draft?.upkeep ?? 0)"),value:input(\.upkeep,0),in:0...100).fixedSize()
                    note("OffSite113 parte del perfil de obra con coste cero. Tras el regreso, comprueba el aviso del generador apagado y el consumo de carbón.")
                }
            } else { note("Esta base conserva su HUD. El controlador de las tres posiciones es exclusivo de Site113.",amber) }
            heading("Añadir un control propio")
            note("En Bloques abre Guía, añade «Botón con contador», cambia el texto y la variable. Usa Simular y pulsa Aplicar al mod. Este control pertenece a la lógica del mod y puede actuar fuera de la campaña.")
            Button(tr("Programar en Bloques")){s.openProjectBlocks(.events)}.buttonStyle(GameButton())
        }
    }
    @ViewBuilder private var route:some View {
        if site,let source {
            note("En la beta, los raíles llevan al cruce y la estación abre el camino al almacén y la terminal. Prueba a cambiar qué visita descubre la terminal. Revisa las dos variantes y comprueba que aún puedes llegar al tren.")
            CampaignWorld(s:s,source:source)
        } else if !site {
            note("Tu campaña crea una copia de Tierrahelada de "+city(draft?.scene ?? "")+" y hereda sus puntos y sorteos. Las siete visitas francesas pertenecen al ejemplo de Site113.")
            callout {
                heading("Diseña el ritmo de la expedición")
                note("Usa eventos fechados para contar la historia desde la ciudad. Para editar los descubrimientos de la ruta francesa, guarda el proyecto y crea una variante de Site113 en Empezar.")
                Button(tr("Crear un evento")){s.guideStep=4}
            }
        }
    }
    @ViewBuilder private var stories:some View {
        if site,let source {
            note("En Día 45 resuelve la decisión con cinco fases y repite con las seis. Abre «Editar este desenlace» para cambiar el texto de regreso. En Informes puedes revisar los requisitos y las recompensas de las entregas.")
            CampaignStories(s:s,source:source)
            Divider()
        }
        heading("Eventos exclusivos de esta campaña")
        note("Programa un dilema para un día y una hora. La primera respuesta puede cambiar las reservas. La segunda conserva los recursos.")
        if draft?.chapters.isEmpty==true {
            callout {
                Text(tr("EJERCICIO    /    EL REFUGIO")).captionStyle()
                note("El día 2, las familias piden madera. Si aceptas, al día siguiente ofrecen comida. Si te niegas, el techo se hunde. Añade el ejemplo y ensaya las dos respuestas antes de cambiar los textos o las fechas.")
                Button(tr("Añadir ejemplo con dos ramas")){
                    let chain=CampaignEpisode.shelter()
                    s.extra.campaign?.chapters=chain;selected=chain.first?.id
                }.buttonStyle(GameButton())
            }
        }
        if let items=draft?.chapters,!items.isEmpty {
            let current=items.first(where:{$0.id==selected}) ?? items[0]
            Picker(tr("Evento"),selection:Binding(get:{current.id},set:{selected=$0})) {
                ForEach(items){e in Text(tr("Día \(e.day) · "+e.title)).tag(e.id)}
            }
            EpisodeForm(items:items,item:Binding(get:{s.extra.campaign?.chapters.first(where:{$0.id==current.id}) ?? current},set:{value in
                if let i=s.extra.campaign?.chapters.firstIndex(where:{$0.id==current.id}) {s.extra.campaign?.chapters[i]=value}
            })).id(current.id)
            Button(tr("Programar este evento en Bloques")){s.openProjectBlocks(.stories,focus:current.id.uuidString)}.buttonStyle(GameButton())
            Button(tr("Eliminar este evento"),role:.destructive) {
                if items.contains(where:{$0.prerequisite==current.id}) {
                    inform(Problem("Quita primero el requisito de este evento en sus continuaciones."));return
                }
                if dialog("¿Eliminar el evento?",current.title,"Eliminar") {s.extra.campaign?.chapters.removeAll{$0.id==current.id}}
            }
        }
        Button(tr("Añadir evento y dilema")) {
            var item=CampaignEpisode()
            if let last=draft?.chapters.last {
                item.day=last.day>=999 ? 999 : last.day+1
                item.title="Consecuencias de la decisión"
                item.message="El campamento espera noticias. ¿Cómo respondemos?"
                item.prerequisite=last.day>=999 ? nil : last.id
                item.accept="Recibir la entrega"; item.decline="Rechazar la entrega";item.delta=10
            }
            s.extra.campaign?.chapters.append(item);selected=item.id
        }.buttonStyle(GameButton(primary:true)).disabled((draft?.chapters.count ?? 0)>=100)
        if let items=draft?.chapters,!items.isEmpty {EpisodePlayback(items:items)}
    }
    @ViewBuilder private var progression:some View {
        note("Para pasar de la obra al invierno, Site113 reúne las tecnologías de construcción y de la ciudad. El permiso de transición cambia las pestañas visibles del Taller. Las campañas propias heredan el árbol de su base.")
        callout {
            heading("Investigaciones iniciales")
            HStack {
                Text(tr("\(s.rules.researched.count) al comenzar")).foregroundStyle(ice)
                Button(tr("Elegir tecnologías…")){tech=true}
            }
            heading("Leyes iniciales")
            note("Si marcas alguna, la lista sustituye las leyes iniciales de la base. Deja la selección vacía para heredarlas.",dim)
            TextField(tr("Buscar entre las leyes"),text:$lawSearch)
            let choices=ProjectTreeBlocks.shared.options["law"] ?? []
            let list=choices.filter{lawSearch.isEmpty || $0.1.localizedStandardContains(lawSearch)}
            ScrollView {
                LazyVGrid(columns:[GridItem(.adaptive(minimum:254),alignment:.leading)],alignment:.leading,spacing:9){
                    ForEach(list,id:\.0){pair in Toggle(tr(pair.1),isOn:membership(\.laws,pair.0))}
                }.padding(6)
            }.frame(height:126)
            Text(tr("\(draft?.laws.count ?? 0) seleccionadas")).foregroundStyle(dim)
        }
        if site {
            WorkshopPhases(s:s)
            DisclosureGroup(tr("Permisos de edificios de Site113 · \(available.count)"),isExpanded:$buildings) {
                note("Desmarca un edificio para conservar la restricción de la base. Las investigaciones y los demás requisitos siguen aplicándose.")
                LazyVGrid(columns:[GridItem(.adaptive(minimum:247),alignment:.leading)],alignment:.leading,spacing:10) {
                    ForEach(available,id:\.self){key in
                        Toggle(tr(s.items[key]?.name ?? String(key.prefix(8))),isOn:membership(\.excludedBuildings,key,invert:true))
                    }
                }.padding(10)
            }
        }
        note("Los costes y recetas de Edificios y los cambios de árboles en Bloques pueden afectar a otras partidas mientras esté activo el mod.",amber)
        HStack {
            Button(tr("Edificios y recetas")){s.section = .editor}
            Button(tr("Programar investigaciones")){s.openProjectBlocks(.research)}
            Button(tr("Programar leyes")){s.openProjectBlocks(.laws)}
        }.buttonStyle(GameButton())
    }
    private var terrain:some View {
        VStack(alignment:.leading,spacing:16) {
            note("La ciudad de Site113 clona el mapa de El último otoño, sustituye el generador y conserva su lista de recursos. Tierrahelada es un mapa de expedición aparte.")
            callout {
                heading("Dibujar una ciudad independiente")
                note("Guarda la campaña antes de abrir otro proyecto. Crea un terreno plano o importa un PNG en escala de grises. En Mapa pinta el relieve, delimita las zonas y coloca los recursos.")
                Button(tr("Crear terreno…")){s.createTerrain()}.buttonStyle(GameButton())
            }
            callout {
                heading("Traer un relieve desde Blender")
                note("1. Nombra Terrain a la malla. Cubre de −250 a 250 m en X e Y y orienta las caras hacia arriba. Usa una única superficie.")
                note("2. Mantén Z entre −20 y 19,84 m. Deja planos los 22 m centrales a altura cero y guarda el .blend.")
                note("3. Importa el archivo. FrostEditor toma 256 × 256 muestras. Edita el terreno y guarda el proyecto como .frostmod. Los objetos decorativos se añaden aparte.")
                Button(tr("Importar .blend o ciudad…")){s.chooseTerrain()}.buttonStyle(GameButton(primary:true))
            }
            note("La ciudad se exporta para Infinito. El lector de campañas aún no admite usar este relieve como ciudad de una historia.",amber)
        }
    }
    @ViewBuilder private var finish:some View {
        heading("Comprobar el proyecto")
        note("Guarda el .frostmod para seguir editando. Aplica los borradores de Bloques y valida la composición con los lectores de FrostFramework. Esta prueba local no abre Frostpunk.")
        if let draft {
            callout {
                LabeledContent("Campaña",value:draft.owner)
                LabeledContent("Escenario base",value:city(draft.scene))
                LabeledContent("Dilemas nuevos",value:String(draft.chapters.count))
                LabeledContent("Borradores sin aplicar",value:String(s.extra.pendingBlocks))
                if site {
                    note("La carpeta contiene el controlador de la beta para macOS y comparte su ID. Guárdala fuera del juego. Solo puede estar activa una copia de Site113.",amber)
                } else {note("El ZIP contiene la campaña y sus cambios adicionales. Usa FrostFramework 0.6 en macOS y comprueba la ficha del grupo «"+draft.group+"».")}
                HStack {
                    Button(tr("Guardar proyecto")){s.saveWorkspace()}
                    Button(tr("Validar")){s.cook(.check)}
                    Button(tr(s.campaignExport)){s.cook(.zip)}.buttonStyle(GameButton(primary:true))
                }.buttonStyle(GameButton())
                Text(tr(s.report)).fixedSize(horizontal:false,vertical:true).textSelection(.enabled).foregroundStyle(ice)
            }
            heading("Prueba en juego pendiente")
            note(site ? "En una partida desechable revisa selector y HUD. Completa las seis etapas antes del día 45 a las 14:58, elige «Volver al campamento» y comprueba el invierno, las pestañas del Taller y el aviso del generador apagado. Guarda aparte y recarga." : "En una partida nueva comprueba ciudad, hora, expediciones y eventos. Ensaya ambas respuestas con dos partidas y verifica los recursos tras recargar. Las condiciones heredadas que mencionen el escenario original pueden necesitar adaptación.")
        }
    }
}

private struct EpisodeForm:View {
    let items:[CampaignEpisode]
    @Binding var item:CampaignEpisode
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:18) {
                Stepper(tr("Día  \(item.day)"),value:$item.day,in:1...999)
                Stepper(tr("Hora  \(item.hour)"),value:$item.hour,in:0...23)
                Stepper(tr("Minuto  \(item.minute)"),value:$item.minute,in:0...59)
            }.fixedSize()
            Picker(tr("Requiere una decisión previa"),selection:$item.prerequisite) {
                Text(tr("Siempre")).tag(UUID?.none)
                ForEach(items.filter{$0.id != item.id}) {other in Text(tr("Día \(other.day) · "+other.title)).tag(Optional(other.id))}
            }
            if let parent=items.first(where:{$0.id==item.prerequisite}) {
                Picker(tr("Respuesta necesaria"),selection:$item.requiredAnswer) {
                    Text(tr(parent.accept)).tag(1); Text(tr(parent.decline)).tag(2)
                }
                if parent.date>=item.date {Text(tr("Programa la continuación después de la decisión anterior.")).foregroundStyle(amber)}
            }
            TextField(tr("Título"),text:$item.title)
            TextField(tr("Situación"),text:$item.message,axis:.vertical).lineLimit(2...8)
            LabeledContent("Respuesta 1"){TextField(tr("Aceptar"),text:$item.accept)}
            HStack {
                Picker(tr("Efecto"),selection:$item.resource) {
                    ForEach(CampaignEpisode.amounts.keys.sorted(),id:\.self){Text(tr($0))}
                }
                TextField(tr("Cantidad"),value:$item.delta,format:.number).frame(width:85)
                Stepper("",value:$item.delta,in:-9999...9999).labelsHidden()
            }
            Text(tr("Usa un número negativo para gastar o cero para mantener las reservas. El texto se edita por separado.")).foregroundStyle(dim)
            LabeledContent("Respuesta 2"){TextField(tr("Rechazar"),text:$item.decline)}
        }.padding(16).card()
    }
}

private struct EpisodePlayback:View {
    let items:[CampaignEpisode]
    @State private var answers=[UUID:Int]()
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text(tr("Ensayar decisiones")).font(.custom("Georgia-Bold",size:18))
                Spacer()
                Button(tr("Reiniciar")){answers.removeAll()}
            }
            Text(tr("Elige una respuesta para ver qué eventos se abren. La simulación local muestra los cambios de reservas sin comprobar capacidad ni saldo.")).foregroundStyle(ice)
            if let path=try? CampaignEpisode.path(items,answers:answers) {
                ForEach(path) {e in
                    Divider()
                    Text(tr(String(format:"Día %d · %02d:%02d",e.day,e.hour,e.minute))).captionStyle()
                    Text(tr(e.title)).bold()
                    Text(tr(e.message)).fixedSize(horizontal:false,vertical:true)
                    ForEach([1,2],id:\.self){value in
                        Button {
                            answers[e.id]=value
                            for other in items where other.date>e.date {answers.removeValue(forKey:other.id)}
                        } label:{
                            Label(tr(value==1 ? e.accept:e.decline),systemImage:answers[e.id]==value ? "checkmark.circle.fill":"circle")
                                .foregroundStyle(answers[e.id]==value ? amber:ice)
                        }.buttonStyle(.plain)
                    }
                    if answers[e.id]==1 && e.delta != 0 {
                        Text(tr(e.resource+"  "+String(format:"%+d",e.delta))).foregroundStyle(amber)
                    }
                }
            } else {Text(tr("Revisa las fechas. Cada continuación debe suceder después de la respuesta que la activa.")).foregroundStyle(amber)}
        }.padding(16).card().onChange(of:items){_,_ in answers.removeAll()}
    }
}

private struct WorkshopPhases:View {
    @ObservedObject var s:Studio
    var body:some View {
        DisclosureGroup(tr("Pestañas del Taller durante la obra y el invierno")) {
            VStack(alignment:.leading,spacing:9) {
                Text(tr("El permiso de regreso decide qué pestañas se ven. Asigna cada pestaña a una sola fase o escóndela en ambas. Mantén al menos una en cada fase.")).foregroundStyle(ice).fixedSize(horizontal:false,vertical:true)
                ForEach(CampaignDraft.workshop,id:\.0){row in
                    let original=CampaignDraft.phases[row.2]
                    HStack {
                        Text(tr(row.1))
                        Spacer()
                        Picker(tr(row.1),selection:Binding(get:{s.extra.campaign?.tabs?[row.0] ?? original},set:{value in
                            var changes=s.extra.campaign?.tabs ?? [:]
                            changes[row.0]=value==original ? nil : value
                            s.extra.campaign?.tabs=changes.isEmpty ? nil : changes
                        })) {
                            Text(tr("Obra")).tag("constructionTabs")
                            Text(tr("Invierno")).tag("winterTabs")
                            Text(tr("Oculta")).tag("excludedTabs")
                        }.labelsHidden().pickerStyle(.segmented).frame(width:258)
                    }
                }
                if let tabs=s.extra.campaign?.tabs {
                    if (try? CampaignDraft.phaseLists(tabs))==nil { Text(tr("Falta una pestaña en una de las fases.")).foregroundStyle(amber) }
                    Button(tr("Restaurar las pestañas de la beta")){s.extra.campaign?.tabs=nil}
                }
            }.padding(14).card()
        }
    }
}
