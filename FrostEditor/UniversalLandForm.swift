import SwiftUI

enum UniversalLand {
    typealias Row = [String:Any]

    static func supports(_ code:String) -> Bool {
        ["T01","T02","T03","T04","T05","T06","T07","T08"].contains(code)
    }

    static func candidate(_ work:ModWorkspace, _ draft:CampaignDraft) -> ModWorkspace {
        var extra = work.extras
        extra.campaign = draft
        return ModWorkspace(project:work.project,active:work.active,map:work.map,mode:work.mode,
                            extras:extra,binaries:work.binaries,focusedBuilding:work.focusedBuilding)
    }

    static func commit(_ draft:CampaignDraft, _ s:Studio) throws {
        guard !s.busy, !s.trial.active, s.active == draft.owner else {
            throw Problem(authorText("Selecciona la campaña y detén la prueba.","Select the campaign and stop the trial."))
        }
        let work = candidate(s.work,draft)
        try work.validate(s.engine)
        _ = try work.cookFiles(s.engine)
        s.extra.campaign = draft
    }

    static func check(_ s:Studio) throws {
        let invalid = Problem("T01–T08 · No se ha podido reproducir la edición de Tierrahelada.")
        func export(_ work:ModWorkspace, _ draft:CampaignDraft) throws -> Row {
            let bytes = try JSONEncoder().encode(draft)
            let restored = try JSONDecoder().decode(CampaignDraft.self,from:bytes)
            guard draft == restored else { throw invalid }
            let candidate = candidate(work,restored)
            try candidate.validate(s.engine)
            let files = try candidate.cookFiles(s.engine)
            let recipe = draft.site ? SiteKit.recipe : "Campaigns/"+draft.owner+".frostcampaign.json"
            guard let raw = files["Mods/"+draft.owner+"/"+recipe],
                  let result = try JSONSerialization.jsonObject(with:raw) as? Row else { throw invalid }
            return result
        }
        for scene in CampaignBase.scenes {
            let work = try CampaignDraft.create(s.engine,site:false,scene:scene,owner:"ensayo_rutas",title:"Rutas")
            guard var draft = work.extras.campaign, let sites = LandVisit.sites[scene], sites.count > 1 else { throw invalid }
            let meeting = LandVisit.Meeting(title:"Una señal",message:"Quedan provisiones.",accept:"Cargar",decline:"Salir",delta:5)
            draft.world.save(LandVisit(encounter:meeting,reveals:[sites[1]]),at:sites[0])
            let doc = try export(work,draft)
            guard let trees = doc["trees"] as? [Row], trees.count == 2,
                  let row = trees.last?["set"] as? Row, let trigger = (row["triggers"] as? [Row])?.first,
                  trigger["template"] as? String == sites[0], trigger["change"] as? Int == 1,
                  let branch = ((row["effects"] as? [Row])?.first?["cases"] as? [Row])?.first,
                  let actions = branch["effects"] as? [Row], actions.count == 3,
                  (actions[1]["selector"] as? Row)?["site_type"] as? String == sites[1],
                  actions[2]["dilemma"] as? String == trees[0]["id"] as? String else { throw invalid }
            draft.world.save(LandVisit(reveals:[sites[0]]),at:sites[1])
            guard (try? export(work,draft)) == nil else { throw invalid }
        }
        guard FileManager.default.fileExists(atPath:SiteKit.folder.path) else { return }
        let work = try CampaignDraft.create(s.engine,site:true,scene:"",owner:"",title:"")
        guard var draft = work.extras.campaign else { throw invalid }
        draft.world.start(at:1)
        draft.world.independentPosts = Set(WorldEdits.outposts)
        draft.world.teamInterval = 2
        draft.world.shipments = [:]
        for cargo in LandCargo.lines {
            draft.world.shipments?[cargo.key(false)] = 36
            draft.world.shipments?[cargo.key(true)] = 42
        }
        draft.stories.texts["93d6426a/Site113/Spring/Name"] = "Prueba de manantial"
        let doc = try export(work,draft)
        guard let strings = doc["localization"] as? [String:[String:String]],
              strings["93d6426a"]?["Site113/Spring/Name"] == "Prueba de manantial",
              strings["781880b4"]?["Site113/Trade/Station/Title"]?.contains("42") == true,
              let rows = (doc["trees"] as? [Row])?.compactMap({$0["set"] as? Row}),
              let info = rows.first(where:{$0["name"] as? String == "Site113_FreightTerminal"}),
              (info["description"] as? Row)?["$text"].map({ String(describing:$0).contains("63") }) == true
        else { throw invalid }
        draft.world.shipments?["Site113_FreightStore"] = 33
        guard (try? export(work,draft)) == nil else { throw invalid }
    }
}

struct UniversalLandForm: View {
    @State private var startingScene="13c36b98"
    @ObservedObject var s:Studio
    let code:String
    @State private var source:Data?
    @State private var problem = ""
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            if let draft = s.extra.campaign, draft.site {
                if let source {
                    Text(authorText("Ruta francesa · Site113 0.3.4","French route · Site113 0.3.4")).font(.headline)
                    if code == "T02" {
                        Text(authorText("Cada cambio válido se aplica al proyecto en ambos sorteos.",
                                        "Each valid change updates both variants in the project."))
                        CampaignWorld(s:s,source:source)
                    } else {
                        LandReferenceForm(s:s,code:code,source:source).id(code)
                    }
                } else if !problem.isEmpty {
                    Text(problem).foregroundStyle(amber)
                    guide
                } else { ProgressView() }
            } else if code == "T01" || code == "T02" {
                if s.extra.campaign==nil {
                    Picker(authorText("Base de la nueva campaña","New campaign base"),selection:$startingScene) {
                        ForEach(CampaignBase.scenes,id:\.self) {id in
                            Text(s.engine.maps.first{$0.id==id}?.name("Endurance") ?? id).tag(id)
                        }
                    }
                }
                let scene=s.extra.campaign?.scene ?? startingScene
                LandArrivalForm(s:s,code:code,scene:scene).id(code+scene)
            } else {
                Text(authorText("Esta edición requiere la campaña de referencia Site113 0.3.4 y sus eventos originales.",
                                 "This edit requires the Site113 0.3.4 reference campaign and its original events."))
                guide
                if let source {
                    Text(tr("Referencia · Site113")).captionStyle()
                    LandReferenceForm(s:s,code:code,source:source).id(code).disabled(true)
                } else if !problem.isEmpty {Text(problem).foregroundStyle(amber)}
            }
        }
        .disabled(s.busy || s.trial.active)
        .onAppear {
            guard s.extra.campaign?.site == true || !["T01","T02"].contains(code) else { return }
            do {
                let expected=s.extra.campaign?.site==true ? s.extra.campaign?.sitePin : nil
                guard let bytes = try SiteKit.read(expected:expected)[SiteKit.recipe] else { throw Problem(tr("Falta la receta de Site113.")) }
                source = bytes
            } catch { problem = error.localizedDescription }
        }
    }

    private var guide: some View {
        Button(authorText("Elegir campaña en Guía","Choose campaign in Guide")) {
            s.finishTemplate()
            s.section = .guide
            s.guideStep = 0
        }.buttonStyle(GameButton(primary:true))
    }
}

private struct LandArrivalForm: View {
    @ObservedObject var s:Studio
    let code:String, scene:String
    @State private var campaignName = ""
    @State private var key = ""
    @State private var target = ""
    @State private var meeting = LandVisit.Meeting()
    @State private var routes = [String]()
    @State private var result = ""
    @State private var failure = false
    private var sites:[String] { LandVisit.sites[scene] ?? [] }
    private var available:[String] { sites.filter { $0 != key && !routes.contains($0) } }
    private var installed:LandVisit? { s.extra.campaign?.world.journeys?[key] }
    private var canRemove:Bool { code == "T01" ? installed?.encounter != nil : installed?.reveals.isEmpty == false }

    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            if sites.isEmpty {
                Text(authorText("Faltan las tablas de destinos de esta base.","This base is missing its destination tables."))
            } else {
                HStack {
                    GameIcon(name:"location.north.circle",size:24)
                    Picker(authorText("Origen","Origin"),selection:Binding(get:{ key.isEmpty ? sites.first ?? "" : key },set:select)) {
                        ForEach(sites,id:\.self) { site in
                            Text((s.extra.campaign?.world.journeys?[site] == nil ? "" : "• ") + label(site)).tag(site)
                        }
                    }
                    Text(String(sites.count)+" "+authorText("lugares","sites")).foregroundStyle(ice).font(.caption)
                }
                if code == "T01" { encounter } else { destinations }

                HStack {
                    if s.extra.campaign==nil {
                        CanvasLine(authorText("Nombre de la nueva campaña","New campaign name"),$campaignName)
                    }
                    Button(s.extra.campaign==nil ? authorText("Crear campaña y aplicar","Create campaign and apply"):authorText("Aplicar al proyecto","Apply to project")) { save(false) }
                        .sceneRect("apply").buttonStyle(GameButton(primary:true)).disabled(key.isEmpty || (code == "T02" && routes.isEmpty))
                    if code=="T01",meeting.title.isEmpty && meeting.message.isEmpty && meeting.accept.isEmpty && meeting.decline.isEmpty {
                        Button(authorText("Rellenar con ejemplo","Fill with example")) {
                            meeting=LandVisit.Meeting(title:authorText("Huellas en la nieve","Tracks in the snow"),
                                message:authorText("Bajo la lona de un trineo encontramos leña seca. Las huellas continúan hacia el norte.","We found dry firewood under a sled cover. The tracks lead north."),
                                accept:authorText("Recoger la leña","Collect the firewood"),decline:authorText("Seguir las huellas","Follow the tracks"),delta:12,illustration:meeting.illustration)
                        }
                    }
                    if canRemove {
                        Button(code == "T01" ? authorText("Quitar encuentro","Remove encounter")
                                             : authorText("Quitar enlaces","Remove links")) { save(true) }.buttonStyle(GameButton())
                    }
                }
                if !result.isEmpty { Text(result).foregroundStyle(failure ? amber : ice) }
                Text(authorText("Aplica antes de cambiar de origen. El sorteo decide qué lugares aparecen. Se conservan Explorar y las rutas de la base.",
                                "Apply before switching origins. Sites depend on the draw. Explore and existing routes are preserved."))
                    .font(.caption).foregroundStyle(ice)
            }
        }.onAppear {
            if let first = sites.first {
                select(sites.contains(s.landSelection) ? s.landSelection:first)
            }
        }
    }

    private func label(_ id:String)->String {
        if let title=NativeRoute.entities[id]?.template,!title.isEmpty,!title.hasPrefix("@") {
            return tr(title)+" · "+id.prefix(6)
        }
        return LandVisit.name(id)
    }

    private var encounter:some View {
        VStack(spacing:8) {
            DilemmaStage(title:$meeting.title,story:$meeting.message,
                subtitle:Binding(get:{meeting.subtitle ?? ""},set:{meeting.subtitle=$0}),
                answers:[$meeting.accept,$meeting.decline],
                illustration:TemplateArt.picture(UniversalStory.images[meeting.illustration ?? ""]),city:scene)
                .contextMenu {
                    ForEach(UniversalStory.images.keys.sorted(),id:\.self){k in
                        Button(UniversalStory.imageNames[k] ?? k){meeting.illustration=k}
                    }
                    Button(tr("Ninguna")){meeting.illustration=nil}
                }
            HStack {
                Picker(tr("Ilustración"),selection:$meeting.illustration) {
                    Text(tr("Ninguna")).tag(Optional<String>.none)
                    ForEach(UniversalStory.images.keys.sorted(),id:\.self){k in
                        Text(UniversalStory.imageNames[k] ?? k).tag(Optional(k))
                    }
                }.frame(maxWidth:224)
                CanvasStock(resource:$meeting.resource,amount:$meeting.delta,rewardOnly:true)
            }
        }.onChange(of:meeting){_,_ in result=""}
    }

    private var destinations:some View {
        HStack(alignment:.top) {
            if let card=s.templateCard(key) {card.frame(width:348).id(key)}
            VStack(alignment:.leading,spacing:10) {
            Text(label(key)).font(.custom("Rockwell-Bold",size:17))
            if let relief=TemplateArt.relief(scene) {
                ProfileImage(image:relief).scaledToFill().frame(height:135).clipped()
            }
            if let destination=s.templateCard(target) {
                Text(tr("Destino")).captionStyle()
                Menu(destination.title) {
                    ForEach(available,id:\.self){id in Button(label(id)){target=id}}
                }.menuStyle(.borderlessButton).font(.custom("Rockwell-Bold",size:17))
                Text(tr(destination.description)).font(.custom("Rockwell",size:14)).fixedSize(horizontal:false,vertical:true)
            }
            ForEach(routes,id: \.self) { route in
                HStack {
                    Image(systemName:"arrow.turn.down.right").padding(.leading,18)
                    ProfileImage(image:TemplateArt.tile("5078f8cb",1,7,8,8)).frame(width:35,height:35)
                    Text(label(route))
                    Spacer()
                    Button(authorText("Quitar","Remove")) {
                        routes.removeAll { $0 == route }
                        target = route
                        result = ""
                    }.buttonStyle(GameButton()).sceneRect("remove."+route)
                }
            }
            GameRule()
            if !available.isEmpty {
                HStack {
                    Picker(authorText("Destino","Target"),selection:$target) {
                        ForEach(available,id:\.self) { Text(label($0)).tag($0) }
                    }
                    Button(authorText("Añadir","Add")) {
                        guard available.contains(target) else { return }
                        routes.append(target)
                        target = available.first ?? ""
                        result = ""
                    }.buttonStyle(GameButton())
                }
            }
            Text(authorText("Al llegar se revelarán todos los destinos enlazados presentes en el sorteo.",
                            "Arrival reveals every linked site present in the draw.")).foregroundStyle(ice)
            }.frame(maxWidth:.infinity).padding()
        }
    }

    private func select(_ site:String) {
        key = site
        let saved = s.extra.campaign?.world.journeys?[site]
        meeting = saved?.encounter ?? LandVisit.Meeting(illustration:"scout")
        routes = saved?.reveals ?? []
        target = available.first ?? ""
        result = ""
    }

    private func save(_ clear:Bool) {
        if s.extra.campaign==nil {
            do {
                let fresh=try CampaignDraft.create(s.engine,site:false,scene:scene,owner:Studio.folderID(campaignName),title:campaignName)
                guard var draft=fresh.extras.campaign else {return}
                draft.world.save(LandVisit(encounter:code=="T01" ? meeting:nil,reveals:routes),at:key)
                let updated=UniversalLand.candidate(fresh,draft)
                try updated.validate(s.engine)
                _=try updated.cookFiles(s.engine)
                guard s.presentWorkspace(updated) else {return}
                failure=false
                result=authorText("Campaña creada. Guarda el proyecto.","Campaign created. Save the project.")
            } catch { failure=true;result=error.localizedDescription }
            return
        }
        guard var draft = s.extra.campaign, !draft.site else {return}
        var visit = installed ?? LandVisit()
        if code == "T01" { visit.encounter = clear ? nil : meeting }
        else { visit.reveals = clear ? [] : routes }
        draft.world.save(visit,at:key)
        do {
            try UniversalLand.commit(draft,s)
            select(key)
            failure = false
            result = authorText("Proyecto actualizado y exportación comprobada en memoria.","Project updated and export checked in memory.")
        } catch { failure = true; result = error.localizedDescription }
    }
}
