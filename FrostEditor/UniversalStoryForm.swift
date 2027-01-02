import SwiftUI

struct UniversalStoryForm:View {
    @ObservedObject var s:Studio
    let code:String
    @State private var item:UniversalStoryItem
    @State private var scene="13c36b98"
    @State private var title=""
    @State private var owner=""
    @State private var status=""
    @State private var schedule=false
    @State private var climate=""
    @State private var removing=false

    init(s:Studio,code:String) {
        self.s=s;self.code=code
        _item=State(initialValue:UniversalStoryItem(code))
        _climate=State(initialValue:s.extra.campaign?.weather ?? "")
    }
    @State private var inherited=false
    @State private var siteSource:Data?
    private var draft:CampaignDraft? {s.extra.campaign}
    private var all:[UniversalStoryItem] {draft?.universalStories ?? []}
    private var matching:[UniversalStoryItem] {all.filter{$0.code==code}}
    private var editing:Bool {matching.contains{$0.id==item.id}}
    private func city(_ id:String)->String {s.engine.maps.first(where:{$0.id==id})?.name("Endurance") ?? id}
    private func note(_ text:String)->some View {
        Text(text).font(.callout).foregroundStyle(ice).fixedSize(horizontal:false,vertical:true)
    }
    private func number(_ label:String,_ n:Binding<Int>,_ range:ClosedRange<Int>,_ width:CGFloat=62)->some View {
        HStack(spacing:5) {
            Text(label)
            TextField(label,value:n,format:.number.grouping(.never)).frame(width:width).multilineTextAlignment(.trailing).padding(4).background(ice.opacity(0.12))
            Stepper(label,value:n,in:range).labelsHidden()
        }
    }
    private func resource(_ label:String,_ selection:Binding<String>)->some View {
        Picker(label,selection:selection) {
            ForEach(UniversalStory.stockNames.keys.sorted(),id:\.self) {key in
                Text(UniversalStory.stockNames[key] ?? key).tag(key)
            }
        }
    }
    private func name(_ entry:UniversalStoryItem)->String {
        let e=entry.episode
        if entry.code=="T14" {return e.title+" · "+(UniversalStory.buildings[entry.building] ?? "")}
        let when=String(format:"%d · %02d:%02d",e.day,e.hour,e.minute)
        if entry.code=="T18" {return when+" · "+(entry.activate ? authorText("Empieza a nevar","Snow starts"):authorText("Deja de nevar","Snow stops"))}
        return when+" · "+e.title
    }
    private var choices:[CampaignEpisode] {
        let list=(draft?.chapters ?? [])+all.filter(\.decision).map(\.episode)
        return list.filter{$0.id != item.id}.sorted{($0.day,$0.hour,$0.minute)<($1.day,$1.hour,$1.minute)}
    }
    private var setup:some View {
        VStack(alignment:.leading,spacing:12) {
            note(authorText("Esta historia necesita una campaña para que solo se active en su escenario. Crea un proyecto aparte o abre una campaña guardada.","This story needs a campaign to limit it to its scenario. Create a separate project or open a saved campaign."))
            Picker(authorText("Ciudad de partida","Base city"),selection:$scene) {
                ForEach(CampaignBase.scenes,id:\.self) {key in Text(city(key)).tag(key)}
            }
            CanvasLine(authorText("Nombre de la campaña","Campaign name"),$title,.heading)
            TextField(Studio.folderID(title).isEmpty ? "mi_campana":Studio.folderID(title),text:$owner)
            HStack {
                Button(authorText("Crear campaña","Create campaign")) {
                    do {
                        let id=owner.isEmpty ? Studio.folderID(title) : owner
                        let w=try CampaignDraft.create(s.engine,site:false,scene:scene,owner:id,title:title)
                        if s.presentWorkspace(w) {status="";climate=""}
                    } catch {status=error.localizedDescription}
                }
                Button(authorText("Abrir proyecto…","Open project…")) {s.openWorkspace();climate=draft?.weather ?? ""}
            }
        }
    }
    private var selection:some View {
        HStack {
            Picker(authorText("En esta campaña","In this campaign"),selection:Binding(
                get:{editing ? item.id.uuidString:""},
                set:{id in
                    item=matching.first(where:{$0.id.uuidString==id}) ?? UniversalStoryItem(code)
                    removing=false;status=""
                })) {
                Text(authorText("Añadir uno nuevo","Add new")).tag("")
                ForEach(matching) {row in Text(name(row)).lineLimit(1).tag(row.id.uuidString)}
            }
            if editing {
                Button(removing ? authorText("Confirmar retirada","Confirm removal"):authorText("Retirar","Remove")) {
                    if removing {apply(remove:true)} else {removing=true}
                }
                if removing {Button(tr("Cancelar")) {removing=false}}
            }
        }
    }
    @ViewBuilder private var trigger:some View {

        if code=="T14" {
            Picker(authorText("Edificio","Building"),selection:$item.building) {
                ForEach(UniversalStory.buildings.keys.sorted(),id:\.self) {id in
                    Text(UniversalStory.buildings[id] ?? id).tag(id)
                }
            }
            Picker(authorText("Cambio","Change"),selection:$item.activate) {
                Text(authorText("Se activa","Activated")).tag(true)
                Text(authorText("Se desactiva","Deactivated")).tag(false)
            }.pickerStyle(.segmented)
            if let card=s.templateCard(item.building) {
                DisclosureGroup(tr("Ficha del edificio")) {card.frame(width:348).id(item.building)}
            }
            note(authorText("El aviso usa la instancia que cambió de estado. Elige un edificio disponible en la ciudad. No selecciona agentes ni pilas y no mueve la cámara.","The notice uses the building that changed state. Choose a type available in this city. It does not target workers or piles or move the camera."))
        } else {
            HStack(spacing:12) {
                Image(systemName:"clock").font(.title3).foregroundStyle(ice)
                number(authorText("Día","Day"),$item.episode.day,1...999)
                number(authorText("Hora","Hour"),$item.episode.hour,0...23,42)
                number(authorText("Minuto","Minute"),$item.episode.minute,0...59,42)
            }
            if !choices.isEmpty || item.episode.prerequisite != nil {
                Picker(authorText("Decisión previa","Earlier decision"),selection:$item.episode.prerequisite) {
                    Text(authorText("Sin requisito","No requirement")).tag(Optional<UUID>.none)
                    ForEach(choices) {e in Text("\(e.day) · "+e.title).tag(Optional(e.id))}
                }
                if let p=item.episode.prerequisite,let prior=choices.first(where:{$0.id==p}) {
                    Picker(authorText("Respuesta necesaria","Required answer"),selection:$item.episode.requiredAnswer) {
                        Text(prior.accept).tag(1)
                        Text(prior.decline).tag(2)
                    }
                    note(authorText("La decisión anterior debe haberse tomado antes de la fecha indicada.","The earlier decision must already have been made at this time."))
                }
            }
        }
    }
    @ViewBuilder private var conditions:some View {
        switch code {
        case "T15":
            HStack(spacing:15) {
                number(authorText("Apariciones","Occurrences"),$item.occurrences,1...30)
                number(authorText("Intervalo en horas","Hours apart"),$item.hours,1...720)
            }
            if (1...30).contains(item.occurrences),(1...720).contains(item.hours),(1...999).contains(item.episode.day),(0...23).contains(item.episode.hour),(0...59).contains(item.episode.minute) {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(0..<item.occurrences,id:\.self){i in
                            let at=item.episode.date+i*item.hours*60
                            Text(String(format:"%d · %02d:%02d",at/1440,at/60%24,at%60)).padding(8)
                                .background(SelectorArt.bar(104,34))
                        }
                    }
                }
            }
            note(authorText("Hasta 30 avisos a horas fijas. El intervalo se cuenta desde la primera fecha, aunque se cierre el diálogo más tarde.","Up to 30 notices on fixed dates. Spacing starts at the first date, even if a notice is closed later."))
        case "T16":
            HStack {
                resource(authorText("Reserva","Stock"),$item.episode.resource)
                number(authorText("Mínimo","Minimum"),$item.minimum,1...9999)
            }
            HStack {
                resource(authorText("Segunda reserva","Second stock"),$item.second)
                number(authorText("0 para omitir","0 to skip"),$item.secondMinimum,0...9999)
            }
            number(authorText("Plazo en horas","Hours until deadline"),$item.hours,1...720)
            note(authorText("Se comprueban las reservas al vencer el plazo, sin gastarlas. El objetivo y su resultado se muestran en avisos. No hay barra de progreso ni entrada en Misiones.","Stocks are checked at the deadline without spending them. Notices show the goal and outcome. There is no progress bar or quest log entry."))
        case "T17":
            HStack {
                GameIcon(name:item.unlock.hasPrefix("3fcc") ? "gearshape.2":"book",size:42)
                    .frame(width:50,height:50)
            Picker(authorText("Permiso","Permission"),selection:$item.unlock) {
                ForEach(UniversalStory.permissions.keys.sorted(),id:\.self) {key in
                    Text(UniversalStory.permissions[key] ?? key).tag(key)
                }
            }
            }
            number(authorText("Horas desde el aviso","Hours after the notice"),$item.hours,1...720)
            note(authorText("Solo la primera respuesta habilita el botón a la hora indicada, si aún está bloqueado. La campaña conserva sus edificios, leyes y tecnologías.","Only the first response enables the button at the scheduled time if still locked. Buildings, laws and technologies are preserved."))
        case "T18":
            Picker(authorText("Nevada","Snowfall"),selection:$item.activate) {
                Text(authorText("Empezar","Start")).tag(true)
                Text(authorText("Detener","Stop")).tag(false)
            }.pickerStyle(.segmented)
            note(authorText("Añade otro cambio para fijar el final. Solo cambia la precipitación visible, sin modificar los grados ni el hielo.","Add another change to set the end. Only visible snowfall changes. Temperature and ice remain unchanged."))
        case "T19":
            VStack(spacing:0) {
                ForEach([true,false],id:\.self) { discontent in
                    let selected=item.discontent==discontent
                    ZStack {
                        ProfileImage(image:TemplateArt.tile("073dbe7a",0,1,1,4))
                        GeometryReader {geo in
                            Rectangle().fill(discontent ? Color.red:ice).opacity(0.7)
                                .frame(width:geo.size.width*CGFloat(selected ? min(100,max(0,item.threshold)):0)/100)
                        }.padding(.vertical,8)
                        ProfileImage(image:TemplateArt.tile("073dbe7a",0,0,1,4))
                        Text(tr(discontent ? "Descontento":"Esperanza").uppercased())
                            .tracking(1).font(.custom("Rockwell",size:13)).shadow(radius:2)
                    }.frame(width:375,height:34).opacity(selected ? 1:0.64)
                        .contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onChanged {d in
                            item.discontent=discontent
                            item.threshold=max(0,min(100,Int((d.location.x/3.75).rounded())))
                        })
                }
                number(item.discontent ? tr("Descontento")+" ≥ %":tr("Esperanza")+" ≤ %",$item.threshold,0...100)
            }
            note(authorText("Se comprueba una vez a la hora elegida entre residentes presentes y vivos. No cambia el indicador ni calcula motivación.","Checked once at the specified time for living residents who are present. It does not alter the indicator or calculate motivation."))
        default: EmptyView()
        }
    }
    @State private var phase=0
    private var message:some View {
        VStack(alignment:.leading,spacing:9) {
            if code=="T16" {
                Picker("",selection:$phase) {
                    Text(tr("Objetivo")).tag(0)
                    Text(tr("Objetivo cumplido")).tag(1)
                    Text(tr("Reservas insuficientes")).tag(2)
                }.pickerStyle(.segmented).labelsHidden()
            }
            DilemmaStage(title:$item.episode.title,
                story:phase==1 ? $item.success:phase==2 ? $item.failure:$item.episode.message,
                subtitle:Binding(get:{item.subtitle ?? ""},set:{item.subtitle=$0}),
                answers:item.decision ? [$item.episode.accept,$item.episode.decline]:[$item.episode.accept],
                illustration:TemplateArt.picture(UniversalStory.images[item.illustration]),
                city:draft?.scene ?? scene,full:code=="T13",appendix:code=="T16" && phase==0 ? item.agenda:"")
                .overlay(alignment:code=="T13" ? .trailing:.leading) {
                    Menu {
                        ForEach(UniversalStory.images.keys.sorted(),id:\.self) {key in
                            Button(UniversalStory.imageNames[key] ?? key){item.illustration=key}
                        }
                    } label:{Color.clear.frame(width:165,height:230).contentShape(Rectangle())}
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel(tr("Ilustración")).help(tr("Cambiar ilustración"))
                }
            HStack {
                Picker(tr("Ilustración"),selection:$item.illustration) {
                    ForEach(UniversalStory.images.keys.sorted(),id:\.self) {key in
                        Text(UniversalStory.imageNames[key] ?? key).tag(key)
                    }
                }.frame(maxWidth:246)
                if item.changesStock {CanvasStock(resource:$item.episode.resource,amount:$item.episode.delta)}
            }
            if item.changesStock && item.episode.delta<0 {note(tr("Requiere reservas suficientes."))}
            if code=="T16" || code=="T17" {conditions}
        }
    }

    private var weather:some View {
        VStack(alignment:.leading,spacing:12) {
            Picker(authorText("Calendario de temperaturas","Temperature schedule"),selection:$climate) {
                Text(authorText("Heredar del escenario","Inherit from scenario")).tag("")
                ForEach(CampaignBase.scenes,id:\.self) {id in Text(city(id)).tag(id)}
            }
            note(authorText("Se toma el perfil completo. Las temperaturas por día las define el escenario de origen.","The entire profile is used. The source scenario determines temperatures for each day."))
            Button(authorText("Aplicar perfil de clima","Apply weather profile")) {
                guard climate.isEmpty || CampaignDraft.bases[climate] != nil else {return}
                s.extra.campaign?.weather=climate
                status=authorText("Perfil aplicado al proyecto.","Profile applied to the project.")
            }
        }
    }
    private func apply(remove:Bool=false) {
        guard var d=draft else {return}
        do {
            var next=all
            if let index=next.firstIndex(where:{$0.id==item.id}) {
                if remove {next.remove(at:index)} else {next[index]=item}
            } else if !remove {next.append(item)}
            _=try UniversalStory.nodes(next,chapters:d.chapters,guid:s.rules.scenario,base:s.rules)
            d.universalStories=next.isEmpty ? nil:next
            s.extra.campaign=d
            removing=false
            if remove {item=UniversalStoryItem(code)}
            status=remove ? authorText("Retirado del proyecto.","Removed from the project."):authorText("Cambio aplicado. Guarda el proyecto y exporta la campaña desde la Guía.","Change applied. Save the project and export the campaign from the guide.")
            s.report=status
        } catch {status=error.localizedDescription}
    }
    @ViewBuilder private var campaign:some View {
        if code=="T18" {
            Picker("",selection:$schedule) {
                Text(authorText("Perfil de clima","Weather profile")).tag(false)
                Text(authorText("Programar nevada","Schedule snowfall")).tag(true)
            }.labelsHidden().pickerStyle(.segmented)
        }
        if code=="T18" && !schedule {
            VStack {
                WeatherStage(city:climate.isEmpty ? (draft?.scene ?? scene):climate)
                    .sceneRect("weather."+climate).contentShape(Rectangle()).onTapGesture {
                        let list=[""]+CampaignBase.scenes
                        climate=list[((list.firstIndex(of:climate) ?? 0)+1)%list.count]
                    }
                    .contextMenu {
                        Button(tr("Heredar del escenario")){climate=""}
                        ForEach(CampaignBase.scenes,id:\.self){id in Button(city(id)){climate=id}}
                    }
                weather
            }
        }
        else {
            selection
            if code=="T18" {
                VStack {
                    WeatherStage(city:draft?.scene ?? scene,snow:item.activate).contentShape(Rectangle()).onTapGesture {item.activate.toggle()}
                    trigger
                    conditions
                }
            } else {
                trigger
                if code != "T16" && code != "T17" {conditions}
                message
                if code=="T13" {
                    note(authorText("Pantalla completa. Ambas respuestas continúan la partida.","Full screen. Both choices continue the game."))
                }
            }
            Button(editing ? authorText("Actualizar en la campaña","Update in campaign"):authorText("Añadir a la campaña","Add to campaign")) {
                apply()
            }.buttonStyle(GameButton(primary:true))
        }
        if !status.isEmpty {Text(status).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)}
        Button(authorText("Ir a validar y exportar","Go to validation and export")) {
            s.finishTemplate();s.section = .guide;s.guideStep=7
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            if code=="T11" {UniversalStoryPatchForm(s:s)}
            else if draft==nil {
                if code != "T18" {message} else {WeatherStage(city:scene)}
                CanvasScene(image:scene) {setup}
                if !status.isEmpty {Text(status).foregroundStyle(amber)}
            } else if code=="T12" && draft?.site==true {
                Picker("",selection:$inherited){
                    Text(tr("Nuevo aviso")).tag(false)
                    Text(tr("Avisos de Site113")).tag(true)
                }.pickerStyle(.segmented).labelsHidden()
                if inherited {
                    if let siteSource {CampaignStories(s:s,source:siteSource,compactOnly:true)}
                    else {Text(status).onAppear {
                        do {siteSource=try SiteKit.read(expected:s.extra.campaign?.site==true ? s.extra.campaign?.sitePin : nil)[SiteKit.recipe]} catch {status=error.localizedDescription}
                    }}
                } else {campaign}
            } else {campaign}
        }.frame(maxWidth:.infinity,alignment:.leading).textFieldStyle(.plain)
    }
}
