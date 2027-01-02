import SwiftUI

struct GameWidget:Decodable {
    let kind,name,text,art:String
    let box:[CGFloat]
    let tile:[Int]
    let hidden:Bool
}
struct NativeRoute:Decodable {
    struct Registration:Decodable {
        let slot:Int
        let owner,site:String
        let world:Bool
    }
    struct Receiver:Decodable {
        let owner,method,address,site,receiver:String
        let calls:[String]
    }
    struct Pointer:Decodable {
        struct Tip:Decodable {let key,text:String}
        struct Event:Decodable {let owner,method:String;let event:Int}
        let tips:[Tip]
        let receivers:[Event]
        func help(_ key:String)->String? {
            for (event,suffix) in [(7,"Begin"),(8,"End")] {
                guard receivers.contains(where:{$0.owner=="FrostpunkTooltipController" && $0.event==event &&
                    $0.method=="OnElementWithTooltipMouseOver"+suffix}) else {return nil}
            }
            guard let text=tips.first(where:{$0.key==key})?.text,!text.isEmpty else {return nil}
            return text.hasPrefix("|old|") ? String(text.dropFirst(5)):text
        }
    }
    struct Control:Decodable {
        let name,node:String
        let path:[Int]
        let receivers:[Receiver]
        let pointer:Pointer?
    }
    let root:String
    let world:Bool
    let registration:Registration?
    let buttons:[Control]
    let pages:[String]
    let widgets:[String:[GameWidget]]
    func handles(_ name:String,_ method:String)->Bool {
        registration != nil && buttons.contains{ $0.name==name && $0.receivers.contains{$0.method==method} }
    }
    func help(_ name:String,_ key:String)->String? {
        let matches=buttons.filter{$0.name==name}
        guard registration != nil,matches.count==1 else {return nil}
        return matches[0].pointer?.help(key)
    }
    static let scenarios:[String:String]=OriginalRecord.read("PanelArt/Scenarios")
    let controller:Bool
    let controls:[String:[String]]
    static let entities:[String:BuildingSource]=OriginalRecord.read("PanelArt/Entities")
    static let byName:[String:String]=Dictionary(grouping:entities.keys,by:{entities[$0]!.entry}).compactMapValues{$0.count==1 ? $0.first:nil}
    static let all:[String:NativeRoute]=OriginalRecord.read("NativeRoutes")
}

// Una sesión del banco pertenece a una instancia o a una ficha sin colocar.
// La selección nunca comparte el contador, los turnos ni las pulsaciones.
final class PanelSession:ObservableObject {
    @Published var closed=false
    @Published var shipmentBasket=[String:Int]()
    @Published var recipeOpen=false
    @Published var engineers=0
    @Published var previewName=""
    @Published var editingName=false
    @Published var draftName=""
    func finishName(_ save:Bool) {
        let next=draftName.trimmingCharacters(in:.whitespacesAndNewlines)
        if save && next.isEmpty {return}
        if save {previewName=next}
        editingName=false
        draftName=""
    }
    @Published var page=0
    @Published var staff=0
    @Published var marked=Set<Int>()
    @Published var detail=""
    @Published var dismantling=false
    @Published var workOnHold=false
    @Published var settlementTransport=false
    func transport(_ enabled:Bool) {
        settlementTransport=enabled
        closed=false
        selectPage(0)
    }
    func work(_ enabled:Bool) {
        dismantling=enabled
        workOnHold=false
        selectPage(0)
    }
    func explore(_ value:Bool) {
        visited=value
        closed=false
        selectPage(0)
    }
    func selectPage(_ index:Int) {
        page=index
        detail=""
        marked.removeAll()
        sorted=false
        reverse=false
    }
    @Published var production=ProductionSelection()
    @Published var visited=false
    @Published var overlay=false
    @Published var heat=0
    @Published var reverse=false
    @Published var sortColumn=0
    @Published var sorted=false
    @Published var power=true
    @Published var fullDay=true
    @Published var street=true
    @Published var lines=[String]()
    @Published var failure=""
    @Published var busy=false
    var history=[[String:Any]]()
    var program=""
    func assign(_ value:Int,limit:Int) { staff=max(0,min(limit,value)) }
    func toggle() { power.toggle(); marked=[] }
    func simulate(_ raw:String,id:String,scene:String,minutes:Int=0,event:String?=nil) {
        guard !busy,let doc=try? JSONSerialization.jsonObject(with:Data(raw.utf8)) as? [String:Any],
              let target=doc["template"] as? String else { return }
        if program != raw { history=[]; program=raw; lines=[] }
        guard history.count<100 else { failure="Reinicia la simulación tras 100 muestras.";return }
        var frames=history
        var f:[String:Any]=["city":scene,"entities":[["id":id,"template":target]],"temperature":-20,
            "minutes":(frames.last?["minutes"] as? Int ?? 0)+minutes,"paused":minutes==0,
            "coal":100,"steel":50,"wood":50,"rawFood":50,"foodRations":50,"steamCores":1,"canSpend":false]
        if let event { f["action"]=["mod":"preview","id":id,"event":event] }
        frames.append(f)
        guard let input=try? JSONSerialization.data(withJSONObject:["behavior":doc,"frames":frames]) else {return}
        let cache=EditorRuntime.cache
        busy=true
        failure=""
        let sent=frames
        DispatchQueue.global(qos:.userInitiated).async {
            do {
                let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try input.write(to:file,options:.withoutOverwriting)
                defer {try? FileManager.default.removeItem(at:file)}
                let text=try editorTool(cache,["simulate-behavior",file.path])
                guard let out=try JSONSerialization.jsonObject(with:Data(text.utf8)) as? [String:Any],
                      let frames=out["results"] as? [[String:Any]],
                      let panels=frames.last?["panels"] as? [[String:Any]],
                      let hit=panels.first(where:{$0["id"] as? String==id}),
                      let result=hit["lines"] as? [String] else {throw Problem("Sin salida de panel para esta unidad.")}
                DispatchQueue.main.async {self.lines=result;self.history=sent;self.busy=false}
            } catch {
                DispatchQueue.main.async {self.failure=error.localizedDescription;self.busy=false}
            }
        }
    }
}

extension Studio {
    func selectorID(_ o:Placed)->String? {
        if let key=o.buildingID {return key}
        guard o.role==nil,let asset=engine.assets[o.asset],!asset.source.isEmpty,
              let key=NativeRoute.byName[asset.source] else{return nil}
        // En la biblioteca externa el nombre es de malla, no de instancia.
        if asset.external==true && !asset.originalParts.contains(where:{OriginalRecord.index[$0]?.owners.contains(key)==true}) {return nil}
        return key
    }
    func panelSession(_ id:String)->PanelSession {
        if let session=panelSessions[id] {return session}
        let session=PanelSession()
        panelSessions[id]=session
        return session
    }
    func panelVariant(_ key:String,_ scenario:String?,object:Placed?)->BuildingVariant? {
        guard let source=engine.buildings[key] ?? NativeRoute.entities[key] else {return nil}
        if let object,object.previewType==nil,scenario==nil,let inherited=NativeRoute.scenarios[rules.scenario],
           let variant=source.variant(inherited) {return variant}
        return source.variant(scenario)
    }
    func player(_ key:String,_ scenario:String?,_ type:BuildingType?,_ object:Placed?,site:String?=nil,inspection:Bool=false)->PlayerCard? {
        guard let source=engine.buildings[key] ?? NativeRoute.entities[key],
              let v=panelVariant(key,scenario,object:object),
              OriginalRecord.index[OriginalRecord.identity(key,v.scenario)]?.panelName==source.panel,
              NativeRoute.all[source.panel] != nil else {return nil}
        let id=site ?? object?.id ?? type?.id ?? key
        let identity=OriginalRecord.identity(id,v.scenario)
        let raw=type.flatMap{extra.typeLogic?[$0.id]}
        let session=panelSession(inspection ? "inventory:"+identity:identity)
        return PlayerCard(owner:site != nil || (object != nil && trial.units[id] != nil) ? self:nil,move:{[weak self] step in
            guard let self,!inspection else{return}
            if let site {
                let peers=self.trialSites.keys.filter{self.trialSites[$0]==key}.sorted()
                if let i=peers.firstIndex(of:site) {self.selected=peers[(i+step+peers.count)%peers.count]}
            } else if let object {
                let peers=self.allObjects.filter{self.selectorID($0)==key && $0.previewType==object.previewType}
                if let i=peers.firstIndex(where:{$0.id==object.id}) {
                    self.selected=peers[(i+step+peers.count)%peers.count].id
                }
            } else if let type {
                let peers=self.extra.definitions.filter{!$0.base.isEmpty}
                if let i=peers.firstIndex(where:{$0.id==type.id}) { self.openType(peers[(i+step+peers.count)%peers.count]) }
            } else {
                let keys=self.engine.buildings.keys.sorted()
                if let i=keys.firstIndex(of:key) { self.originalScenario="";self.selectItem(keys[(i+step+keys.count)%keys.count]) }
            }
        },key:key,session:session,source:source,variant:v,folder:engine.folder,
                          title:type?.title ?? object?.name ?? items[key]?.name ?? (site==nil ? source.template:source.panel=="GENERATOR" ? "Generador":trial.heaps[id].flatMap{resources[$0.key]} ?? source.template),
                          description:type?.description ?? v.description,unit:id,scene:city.id,raw:raw,quantity:object?.amount,
                          movesByType:object != nil || trialSites[id]==key,inspection:inspection)
    }
}

struct PlayerCard:View {
    let owner:Studio?
    var live:TestCity.Unit? {owner?.trial.units[unit]}
    var hasWork:Bool {
        if let live {return live.building || live.dismantling}
        return session.dismantling
    }
    var running:Bool {live?.power ?? session.power}
    func turnPower() {
        if let owner {owner.order(unit,.power(!running))}
        else {session.toggle()}
    }
    func deconstruct() {
        if let owner {owner.order(unit,.dismantle);session.selectPage(0)}
        else {session.work(true)}
    }
    let move:(Int)->Void
    let key:String
    @ObservedObject var session:PanelSession
    let source:BuildingSource
    let variant:BuildingVariant
    let folder:URL
    var title,description:String
    let unit,scene:String
    let raw:String?
    let quantity:Int?
    let movesByType:Bool
    let inspection:Bool
    var authorTitle:Binding<String>?=nil
    var templateOnly=false
    var authorMode=""
    var authorPage:AnyView?
    var recipeDetails:AnyView?
    var authorTab:Binding<String>?
    var authorDescription:Binding<String>?
    var buildingSite:Bool {authorMode=="T24"}
    var steamProfile:Bool {authorMode=="T38"}
    var inactivePreview:Bool {steamProfile || (["T25","T37"].contains(authorMode) && limit != nil && session.staff==0)}
    func navigationHelp(_ sign:Int)->String {
        if movesByType,let tip=route?.help(sign>0 ? "NEXT_ENTITY_BUTTON":"PREVIOUS_ENTITY_BUTTON",
                                         sign>0 ? "UI/Buttons/NextBuilding":"UI/Buttons/PreviousBuilding") {return tip}
        return sign>0 ? "Siguiente":"Anterior"
    }
    // Ayudas de la instancia seleccionada. El horario procede de la simulación local.
    struct Notice {
        let label,help:String
    }
    var shiftNotice:Notice? {
        guard let owner,let u=live,!hasWork,u.limit>0,u.automata==0,
              header.contains(where:{$0.name=="SINGLE_BUTTON_RIGOR"}) else {return nil}
        let remaining=u.emergencyUntil-owner.trial.minutes
        let mode=remaining>0 ? "Ability":"Single"
        guard remaining>0 || u.shifts.count<=1,
              let help=route?.help("SINGLE_BUTTON_RIGOR","UI/SelectionPanel/Controls/WorkRigorInfo/"+mode+"RigorTooltip") else {return nil}
        if remaining>0 {
            let label="Emergencia · "+String(remaining)+" min"
            // El texto inicial anuncia 24 h. Después hay que indicar el tiempo restante.
            return Notice(label:label,help:remaining==1440 ? help:"Turno de emergencia · "+String(remaining)+" min restantes")
        }
        func hour(_ value:Int)->String {String(format:"%02d:%02d",value/60,value%60)}
        let (start,end)=u.shiftHours
        return Notice(label:start==end ? "24 h":hour(start)+"–"+hour(end),help:help)
    }
    var upkeepNotices:(Notice,Notice)? {
        guard let owner,let u=live,!hasWork,has("left_resource_tooltip"),has("right_resource_tooltip"),
              let rates=u.plan.upkeep,rates.count==1,let (resource,rate)=rates.first,rate>0,
              let left=route?.help("left_resource_tooltip","UI/SelectionPanel/Controls/SoulKitchen/LeftResourceTooltip"),
              let right=route?.help("right_resource_tooltip","UI/SelectionPanel/Controls/SoulKitchen/RightResourceTooltip") else {return nil}
        let peers=owner.trial.units.values.filter{$0.identity==u.identity && $0.typeID==u.typeID &&
            !$0.building && !$0.dismantling && $0.finishedTemplate==nil}
        let total=peers.reduce(0.0){$0+($1.plan.upkeep?[resource] ?? 0)}
        func notice(_ name:String,_ hourly:Double,_ tip:String)->Notice {
            let value=(hourly*24).formatted(.number.precision(.significantDigits(1...5)))
            let item=resource=="food_rations" ? "Raciones":resources[resource] ?? resource
            return Notice(label:name+" · 24 h\n"+item+" · "+value,help:tip+"\nCoste para 24 h de servicio continuo.")
        }
        return (notice("Este edificio",rate,left),notice(String(peers.count)+" del tipo",total,right))
    }
    var doc:[String:Any]? { raw.flatMap{try? JSONSerialization.jsonObject(with:Data($0.utf8)) as? [String:Any]} }
    var declaredSwitches:Set<String> {
        let id=OriginalRecord.identity(key,variant.scenario)
        let edges=OriginalRecord.index[id]?.edges ?? []
        return Set(edges.filter{$0[0]=="Selección condicional"}.map{$0[2]})
    }
    @ViewBuilder var previewSwitches:some View {
        if owner==nil && !session.closed {
            if !hasWork && plan?.street==true && routeName==source.panel {
                Toggle(tr("Simular conexión a calle"),isOn:$session.street).controlSize(.small)
            }
            if declaredSwitches.contains("UI-SETTLEMENT_TRANSPORT") {
                Toggle(tr("Vista de transporte de asentamiento"),isOn:Binding(
                    get:{session.settlementTransport},set:session.transport)).trialTarget("Transporte de asentamiento")
            }
            if declaredSwitches.contains("UI-BUILDING_WORK_SITE") {
                Button(tr(hasWork ? "Volver a la ficha terminada":"Previsualizar ficha de obra")) {
                    session.work(!hasWork)
                }.trialTarget("Cambiar obra")
            }
            if session.visited && routeName=="FULL_SETTLEMENT_SUBPANEL_NEW" {
                Button(tr("Restablecer exploración del banco")) {session.explore(false)}.controlSize(.small)
            }
        }
    }
    var routeName:String {
        if hasWork && declaredSwitches.contains("UI-BUILDING_WORK_SITE") {return "BUILDING_WORK_SITE"}
        if session.visited && declaredSwitches.contains("UI-FULL_SETTLEMENT_SUBPANEL_NEW") {return "FULL_SETTLEMENT_SUBPANEL_NEW"}
        if session.settlementTransport && declaredSwitches.contains("UI-SETTLEMENT_TRANSPORT") {return "SETTLEMENT_TRANSPORT"}
        return source.panel
    }
    var route:NativeRoute? { NativeRoute.all[routeName] }
    var canSwitchOff:Bool {
        if owner?.trialSites[unit] != nil || live?.finishedTemplate != nil {return false}
        guard route?.handles("BUTTON_TURN_OFF","OnTurnOffButtonToggled")==true else {return false}
        let entry=OriginalRecord.index[OriginalRecord.identity(key,variant.scenario)]
        if let configured=entry?.edges.first(where:{$0[0]=="PlaceActivity" && $0[1]=="Can be turned off"}) {
            return configured[2]=="True"
        }
        // El componente creado por defecto habilita el interruptor, cuando existe.
        return source.components.contains("Building")
    }
    var tabKeys:[String] {
        route?.pages ?? []
    }
    var labels:[String] {
        let fallback=tabKeys.map{ key in
            route?.widgets[key]?.first(where:{$0.name=="TAB_TITLE_DUMMY" && !$0.text.isEmpty})?.text ?? key
        }
        let base=routeName==source.panel && source.tabs==tabKeys && source.captions.count==tabKeys.count ? source.captions:fallback
        if routeName != source.panel {return base}
        if buildingSite {return ["General","Trabajadores"]}
        if steamProfile {return Array(base.prefix(2))}
        if let authorTab {return base+[authorTab.wrappedValue]}
        if templateOnly {return base}
        return base+((doc?["sheet"] as? String).map{[$0]} ?? [])
    }
    var tab:String {
        if !templateOnly,routeName==source.panel,session.page==tabKeys.count,doc?["sheet"] != nil {return "FF"}
        return tabKeys.indices.contains(session.page) ? tabKeys[session.page] : ""
    }
    var rules:[[String]] {
        BuildingCard.activityRules[key]?[variant.scenario] ?? []
    }
    static let plans:[String:TestCityRules.Plan] = {
        do {return try TestCityRules.load().plans}
        catch {NSLog("FrostEditor · Reglas de la ficha · %@",error.localizedDescription);return [:]}
    }()
    var identity:String {OriginalRecord.identity(key,variant.scenario)}
    var plan:TestCityRules.Plan? {live?.plan ?? Self.plans[identity]}
    var staffLabel:String {plan?.requiresEngineers(identity)==true ? "Ingenieros":"Personal"}
    var limit:Int? {
        guard let count=plan?.workforce,count>0 else {return nil}
        return count
    }
    var state:String {
        if inactivePreview {return "No operativo"}
        if buildingSite {return session.workOnHold ? "Obra en pausa":"En construcción"}
        if let owner {
            if let heap=owner.trial.heaps[unit] {return "Reserva · "+String(heap.remaining)}
            if owner.trialSites[unit] != nil {
                return owner.trial.generator==0 ? "Apagado":owner.trial.heatAvailable ? "Nivel "+String(owner.trial.generator):"Sin carbón"
            }
            return owner.trial.status(unit)
        }
        if session.dismantling {return session.workOnHold ? "Obra en pausa":"En desmontaje"}
        if !session.power {return "Apagado"}
        if !session.street && plan?.street==true {return "Sin calle"}
        if limit != nil && session.staff==0 && source.components.contains("Workplace") {return "Sin personal"}
        if source.template=="SteamHub" {return "Central inactiva"}
        if source.panel=="GENERATOR" {return "Alcance "+String(session.heat+1)}
        if source.components.contains("ResourceSource") { return quantity.map{"Cantidad · "+String($0)} ?? "Recurso" }
        if source.group=="Selección" {return "Vista previa"}
        return "En funcionamiento"
    }
    var body:some View {
        if templateOnly {
            selector.frame(width:348,height:560,alignment:.center).clipped()
        } else { inspectionPanel }
    }
    private var inspectionPanel:some View {
        VStack(spacing:5) {
            selector.frame(width:348,height:560,alignment:.center).clipped()
            if let live,let owner {
                if owner.trialLots[key] != nil {
                    Text(tr("Huella estimada a partir del modelo")).font(.caption).foregroundStyle(dim)
                }
                if !live.logic.isEmpty && doc?["sheet"] == nil {
                    if let raw {custom(raw)}
                }
            }
            Text(tr("Simulación local · "+String(unit.prefix(8))+" · "+variant.label))
                .foregroundStyle(dim).font(.caption)
            previewSwitches
            if let owner,let live,!hasWork,live.finishedTemplate==nil,live.shifts.count>1,
               !(route?.handles("BUTTON_RIGOR","OnWorkRigorButtonSelectionChanged") ?? false) {
                Picker(tr("Simular turno"),selection:Binding(get:{live.shift},set:{owner.order(unit,.shift($0))})) {
                    ForEach(live.shifts,id:\.self) {Text(tr($0)).tag($0)}
                }.controlSize(.small)
            }
            if !session.detail.isEmpty { Text(tr(session.detail)).font(.caption).foregroundStyle(ice) }
            DisclosureGroup(tr("Receta y controles por verificar")) {
                VStack(alignment:.leading,spacing:4) {
                    Text(tr(routeName+" · "+tab))
                    if source.components.contains("Building") && plan==nil {Text(tr("Sin perfil de simulación para esta variante")).foregroundStyle(amber)}
                    if let info=route?.registration {
                        Text(tr(info.owner+" · "+info.site))
                    }
                    Text(tr(variant.access))
                    ForEach(variant.requirements.indices,id:\.self){ Text(tr(variant.requirements[$0])) }
                    ForEach(variant.facts.indices,id:\.self){ Text(tr(variant.facts[$0])) }
                    ForEach(variant.actions.indices,id:\.self){ Text(tr(variant.actions[$0]+" · habilidad declarada, activación no verificada")) }
                    ForEach(unbound,id:\.self){ Text($0+" · enlace pendiente").foregroundStyle(amber) }
                    Text(tr("Simulación parcial. Disposición y transiciones pendientes de contraste."))
                }.font(.caption).textSelection(.enabled)
            }
        }.frame(width:348).fixedSize(horizontal:false,vertical:true)
    }
    func custom(_ raw:String)->some View {
        let panel=doc?["panel"] as? [String:Any]
        return VStack(alignment:.leading,spacing:8) {
            Text(tr(panel?["title"] as? String ?? "")).bold()
            let lines=live?.lines ?? session.lines
            ForEach(lines.indices,id:\.self){Text(tr(lines[$0]))}
            ForEach(panel?["buttons"] as? [[String:String]] ?? [],id:\.self){ b in
                Button(tr(b["label"] ?? "")){
                    if let owner,let event=b["event"] {owner.order(unit,.event(event))}
                    else {session.simulate(raw,id:unit,scene:scene,event:b["event"])}
                }.trialTarget(b["label"] ?? "")
            }
            if let owner {
                Button(tr("Reiniciar lógica de esta unidad")){owner.order(unit,.reset)}
            } else { HStack {
                Button(tr("+5 min")){session.simulate(raw,id:unit,scene:scene,minutes:5)}
                Button(tr("Reiniciar banco")){session.history=[];session.simulate(raw,id:unit,scene:scene)}
            }.controlSize(.small) }
            if session.busy { ProgressView().controlSize(.small) }
            if !session.failure.isEmpty {Text(tr(session.failure)).foregroundStyle(amber)}
        }.buttonStyle(.bordered).controlSize(.small).disabled(session.busy).onAppear { guard owner==nil else {return};if session.history.isEmpty || session.program != raw { session.simulate(raw,id:unit,scene:scene) } }
    }
}

extension Studio {
    func templateCard(_ key:String,_ scenario:String?=nil,_ type:BuildingType?=nil,_ object:Placed?=nil)->PlayerCard? {
        guard var card=player(key,scenario,type,object,inspection:true),
              let route=NativeRoute.all[card.source.panel],route.registration != nil else {return nil}
        card.templateOnly=true
        card.session=panelSession("template:"+card.identity)
        return card
    }
}
