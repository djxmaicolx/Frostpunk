import SwiftUI

// Coordenadas lógicas de SelectionPanel. Las piezas blancas son máscaras del atlas.
enum SelectorArt {
    static var sprites=[String:CGImage]()
    static let icons:[String:[Int]]=OriginalRecord.read("PanelArt/Icons")
    static func crop(_ name:String,_ tile:[Int])->CGImage? {
        let id=name+String(describing:tile)
        if let hit=sprites[id]{return hit}
        if sprites[name]==nil {
            let url=EditorRuntime.cache.appendingPathComponent("PanelArt/"+name+".png")
            sprites[name]=NSImage(contentsOf:url)?.cgImage(forProposedRect:nil,context:nil,hints:nil)
        }
        guard let raw=sprites[name],tile.count==4,tile[2]>0,tile[3]>0 else{return nil}
        let w=CGFloat(raw.width)/CGFloat(tile[2]),h=CGFloat(raw.height)/CGFloat(tile[3])
        let rect=CGRect(x:CGFloat(tile[0])*w,y:CGFloat(tile[1])*h,width:w,height:h)
        sprites[id]=raw.cropping(to:rect)
        return sprites[id]
    }
    static let plate=Color(red:0.018,green:0.045,blue:0.072).opacity(0.94)
    static let edge=Color(white:0.78).opacity(0.88)
    static func sprite(_ name:String,_ tile:[Int],_ w:CGFloat,_ h:CGFloat,_ tint:Color?=nil)->some View {
        Group {
            if let cg=crop(name,tile) {
                Image(decorative:cg,scale:1).renderingMode(tint==nil ? .original : .template)
                    .resizable().interpolation(.high).foregroundStyle(tint ?? .white)
            }
        }.frame(width:w,height:h).allowsHitTesting(false)
    }
    static func mask(_ tile:[Int],_ w:CGFloat,_ h:CGFloat,_ color:Color=edge)->some View {
        sprite("selectionpanelatlas",tile,w,h,color)
    }
    static func frame(_ x:Int,_ color:Color)->some View {
        VStack(spacing:0) {
            ForEach(0..<3,id:\.self) { j in
                HStack(spacing:0) {
                    ForEach(0..<3,id:\.self) { i in
                        mask([x+i,6+j,12,12],i==1 ? 259:63,j==1 ? 448:56,(i==1 && j==1 && x==6) ? .clear:color)
                    }
                }
            }
        }
    }
    static func bar(_ width:CGFloat,_ height:CGFloat)->some View {
        ZStack {
            ForEach([30,33],id:\.self) { i in
                let color=i==30 ? plate : edge
                HStack(spacing:0) {
                    mask([i,25,96,32],11,height,color)
                    mask([i+1,25,96,32],width-22,height,color)
                    mask([i,25,96,32],11,height,color).scaleEffect(x:-1)
                }
            }
        }
    }
    static func caption(_ text:String,_ size:CGFloat=10)->some View {
        Text(tr(text)).font(.custom("Georgia",size:size).weight(.medium)).foregroundStyle(.white)
            .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
            .shadow(color:.black,radius:1,y:1)
    }
    static func command(_ label:String,_ width:CGFloat=71,active:Bool=true,run:@escaping ()->Void)->some View {
        Button(action:run) {
            ZStack {
                bar(width,28)
                caption(label,9).frame(width:width-8)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(!active).opacity(active ? 1:0.5)
    }
}
private typealias Art=SelectorArt

extension PlayerCard {
    var widgets:[GameWidget] { route?.widgets[tab] ?? [] }
    func has(_ control:String)->Bool { widgets.contains{$0.name==control} }
    var header:[GameWidget] { route?.widgets["header"] ?? [] }
    @ViewBuilder var selector:some View {
        if let route,route.world,let node=route.closeNode {
            if session.closed {
                VStack(spacing:16) {
                    Art.caption(title,16)
                    Button(tr("Volver a abrir ficha")){session.closed=false}.trialTarget("Volver a abrir ficha")
                }.frame(width:348,height:560)
            } else if routeName=="EXPEDITION_SITE" {
                expedition.overlay(alignment:.topTrailing) {
                    RecipeClose(name:routeName,node:node,session:session).padding(10)
                }
            } else {
                RecipeSurface(route:routeName,image:variant.image,session:session)
            }
        } else if route?.world==true { RecipeSurface(route:routeName,image:variant.image) }
        else {citySelector}
    }
    var citySelector:some View {
        ZStack(alignment:.topLeading) {
            Art.frame(3,Color(red:0.055,green:0.116,blue:0.17).opacity(0.96)).frame(width:348)
            if !variant.image.isEmpty,let image=NSImage(contentsOf:(source.group=="Selección" ? EditorRuntime.cache.appendingPathComponent("PanelArt"):folder.appendingPathComponent("Interiors")).appendingPathComponent(variant.image+".png")) {
                Image(nsImage:image).resizable().scaledToFill().frame(width:327,height:152).clipped().blur(radius:buildingSite || inactivePreview ? 4:0)
                    .overlay(LinearGradient(colors:[.black.opacity(0.55),.clear],startPoint:.top,endPoint:.center))
                    .clipShape(RoundedRectangle(cornerRadius:13)).frame(width:348).offset(y:6)
            }
            Art.frame(6,Art.edge).frame(width:348)
            if routeName=="CITIZEN" {
                CitizenHeader(session:session,original:title,route:route).frame(width:326,height:185).offset(x:11,y:14)
            } else if !header.isEmpty { buildingHead }
            else {
                VStack(spacing:18) {
                    Art.caption(title.uppercased(),16)
                    RecipeControls(nodes:route?.widgets["CITIZEN_HEADER"] ?? [])
                }.frame(width:330,height:200).offset(x:9,y:8)
            }
            VStack(spacing:4) {
                if labels.count>1 {
                    HStack(spacing:0) {
                        ForEach(labels.indices,id:\.self) { i in
                            let width=310/CGFloat(labels.count)
                            if let authorTab,i==tabKeys.count,i==session.page {
                                SceneText(value:authorTab,label:tr("Pestaña"),size:10,bold:true,upper:true,limit:1)
                                    .frame(width:width,height:27).background(Art.bar(width,33))
                            } else {
                            Button {session.selectPage(i)} label:{
                                Art.caption(labels[i].uppercased(),9).frame(width:width,height:27)
                                    .background(Art.bar(width,33)).opacity(session.page==i ? 1:0.60)
                                    .overlay(alignment:.bottom){ if i==session.page { Rectangle().fill(ice).frame(height:1) } }
                            }.trialTarget("Página "+String(i)).buttonStyle(.plain)
                            }
                        }
                    }
                }
                if routeName=="CITIZEN" {
                    CitizenDetails(key:key,source:source)
                } else if ["T20","T26","T27","T29","T36"].contains(authorMode),session.page==0 {
                    pageBody
                } else if let authorPage,session.page==(authorTab==nil ? 0:tabKeys.count) {
                    authorPage
                } else if buildingSite {
                    Art.caption("Trabajadores")
                    Art.caption("Sin asignar")
                } else if tab=="FF",let raw { custom(raw).padding(10) }
                else if routeName=="BUILDING_WORK_SITE" && tab=="CONSTRUCTION" {workControls}
                else if let owner,owner.trialSites[unit] != nil {
                    TrialSiteControls(s:owner,id:unit,tab:tab)
                }
                else if let owner,let live,!hasWork,tab=="SETTLEMENT_CONTROL_BUILDING" {
                    TrialDiplomacy(s:owner,u:live)
                }
                else if let owner,let live,!hasWork,live.plan.components.contains("ExpeditionSending"),
                        ["EXPEDITION_BUILDING_PANEL","TRAIN_DEPOT_UNITS","EVACUATION_CENTER_PANEL"].contains(tab) {
                    TrialExpeditions(s:owner,u:live,route:routeName)
                }
                else if let owner,let live,live.telegraph,tab=="TAB_RESOURCES_TRANSPORT",!hasWork {
                    TrialTelegraph(s:owner,session:session,u:live)
                }
                else if let owner,let live {
                    TrialUnitControls(s:owner,u:live,tab:tab,primary:session.page==0,
                        schedule:supports("BUTTON_RIGOR","OnWorkRigorButtonSelectionChanged"),
                        confirmChange:productionFlag("Confirm blueprint change"))
                }
                else if has("TABLE") && (tab.contains("DETAIL") || tab=="CONVICTS" || tab=="PRISONERS") { people }
                else { pageBody }
            }.frame(width:321,height:labels.count>1 ? 317:321,alignment:.top)
                .frame(width:348).offset(y:220)
            if let recipeDetails,session.recipeOpen,session.page==0 {
                recipeDetails.frame(width:316,height:243,alignment:.bottom)
                    .offset(x:16,y:26)
            }
        }.frame(width:348,height:560,alignment:.topLeading).clipped().buttonStyle(.plain)
    }
    var buildingHead:some View {
        ZStack(alignment:.topLeading) {
            Group {
                if let authorTitle {
                    SceneText(value:authorTitle,label:tr("Nombre"),size:authorTitle.wrappedValue.count>32 ? 12:15,bold:true,upper:true,limit:2).sceneRect("buildingName")
                } else {Text(tr(title.uppercased())).font(.custom("Georgia",size:15)).lineLimit(2).minimumScaleFactor(0.65)}
            }
                .foregroundStyle(.white).shadow(color:.black,radius:2,y:1).multilineTextAlignment(.center)
                .frame(width:228,height:38).offset(x:60,y:8)
            if !steamProfile && !buildingSite && header.contains(where:{$0.name=="TEMPERATURE_PANEL" && !$0.hidden}) &&
                (source.components.contains("TemperatureModification") || source.components.contains("Heater") || live != nil) {
                Button {session.detail=live.map{"Nivel térmico estimado · "+String($0.warmth)+" de 5"} ?? variant.facts.first{$0.contains("térmica")} ?? "Temperatura interior pendiente de cálculo"} label:{
                    ZStack {
                        Art.mask([3,7,8,8],49.5,70.4,Art.plate)
                        Art.mask([2,7,8,8],49.5,70.4)
                        Art.sprite("varioushudpanelsatlas",[17,15,24,24],48,48,.black)
                        Art.sprite("varioushudpanelsatlas",[16,15,24,24],48,48,running ? .teal:.gray)
                        Art.sprite("varioushudpanelsatlas",[15,15,24,24],48,48,.white)
                    }.contentShape(Rectangle())
                }.help(tr("Aislamiento y temperatura")).offset(x:4,y:2)
            }
            if !steamProfile && !buildingSite && canSwitchOff && (live==nil || !hasWork) {
                Button {turnPower()} label:{
                    ZStack {
                        Art.mask([1,7,8,8],49.5,70.4,Art.plate)
                        Art.mask([4,7,8,8],49.5,70.4)
                        Art.mask([2,13,16,16],30,51).offset(x:-11)
                        Art.mask([0,13,16,16],22,32,.white).offset(x:-11,y:running ? -6:6)
                        VStack(spacing:10) {
                            Art.caption("ON",6).opacity(running ? 1:0.4)
                            Art.caption("OFF",6).opacity(running ? 0.4:1)
                        }.offset(x:5)
                    }.contentShape(Rectangle())
                }.trialTarget("Encendido").accessibilityLabel(tr(running ? "Apagar":"Encender")).offset(x:295,y:2)
            }
            if !steamProfile && !buildingSite && !inspection && (movesByType || plan != nil) {
              ForEach([-1,1],id:\.self){ sign in
                if route?.handles(sign==1 ? "NEXT_ENTITY_BUTTON":"PREVIOUS_ENTITY_BUTTON",
                                  sign==1 ? "OnNextEntityButtonClicked":"OnPreviousEntityButtonClicked")==true {
                Button {move(sign)} label:{
                    ZStack {
                        Art.sprite("beacon_map",[0,1,11,11],36,29,Art.plate).rotationEffect(.degrees(90))
                        Art.sprite("beacon_map",[0,2,11,11],36,29,Art.edge).rotationEffect(.degrees(90))
                        Art.sprite("beacon_map",[0,1,22,22],20,20,.white).rotationEffect(.degrees(Double(sign)*90))
                    }.contentShape(Rectangle())
                }.accessibilityLabel(tr(sign==1 ? "Siguiente":"Anterior")).help(tr(navigationHelp(sign)))
                    .offset(x:sign==1 ? 321 : -9,y:63)
                }
              }
            }
            if let (left,right)=upkeepNotices {
                HStack(spacing:4) {
                    Art.caption(left.label).frame(width:124,height:39).background(Art.bar(128,43))
                        .contentShape(Rectangle()).help(tr(left.help)).trialTarget("Consumo individual · "+left.help)
                    Art.caption(right.label).frame(width:124,height:39).background(Art.bar(128,43))
                        .contentShape(Rectangle()).help(tr(right.help)).trialTarget("Consumo del tipo · "+right.help)
                }.offset(x:48,y:98)
            }
            if !buildingSite && owner?.trialSites[unit]==nil && !hasWork && route?.handles("DECONSTRUCT_BUTTON","OnDeconstructButtonClicked")==true && rules.contains(where:{$0[1]=="Desmontaje" && $0[2].hasPrefix("Permitido · sí")}) {
                // Las capas de la receta sobresalen de la caja táctil. Mantenerlas
                // dentro de la cabecera, sin tapar el borde ni la banda de estado.
                ZStack(alignment:.topLeading) {
                    recipeButton("OnDeconstructButtonClicked","Desmontar en la simulación") {deconstruct()}
                }.frame(width:337,height:151,alignment:.topLeading).clipped()
            }
            ZStack {
                Art.mask([0,0,1,8],341,67,inactivePreview ? Color.red.opacity(0.82):Art.plate)
                Art.mask([0,2,1,8],341,67)
                Art.mask([0,1,1,8],341,67)
                HStack(spacing:8) {
                    if inactivePreview {Color.clear.frame(width:114,height:36)}
                    if let shift=shiftNotice {
                        Art.caption(shift.label,11).frame(width:114,height:36).contentShape(Rectangle())
                            .help(tr(shift.help)).trialTarget("Horario · "+shift.help)
                    }
                    if let icon=Art.icons[key] { Art.sprite("buldings_dds",icon+[16,8],53,53) }
                    Art.caption(state).frame(width:114)
                }
            }.frame(width:348).offset(y:148)
        }.frame(width:348,height:220,alignment:.topLeading)
    }
}

extension PlayerCard {
    var housing:Bool {tab.contains("RESIDENT")}
    var capacity:Int? {
        if housing {return plan?.beds}
        if tab=="PATIENTS_DETAILS" {return plan?.patients}
        return tab=="WORKER_DETAILS" ? limit:nil
    }
    var population:Int {
        if housing {return running ? capacity ?? 0:0}
        return tab=="WORKER_DETAILS" ? session.staff:0
    }
    func cell(_ i:Int,_ col:Int)->String {
        switch col {
        case 0:return "№ "+String(i+1)
        case 1:return (tab=="WORKER_DETAILS" && plan?.requiresEngineers(identity)==true) || tab=="ENGINEERS_RESIDENT_DETAILS" ? "Ingeniero":"Sin asignar"
        case 2:return housing ? "Vista previa":state
        default:return "—"
        }
    }
    var order:[Int] {
        let all=Array(0..<population)
        guard session.sorted else{return all}
        return all.sorted{ a,b in
            let x=cell(a,session.sortColumn),y=cell(b,session.sortColumn)
            return session.reverse ? x>y:x<y
        }
    }
    var people:some View {
        let widths:[CGFloat]=[104,68,73,50]
        let label=labels.indices.contains(session.page) ? labels[session.page]:""
        let total=capacity.map{" / "+String($0)} ?? ""
        return VStack(spacing:4) {
            Art.caption(label+": "+String(population)+total,9.5)
            HStack(spacing:0) {
                ForEach(0..<4,id:\.self) { col in
                    Button { session.reverse=session.sortColumn==col && session.sorted && !session.reverse;session.sortColumn=col;session.sorted=true } label:{
                        Art.caption(["Nombre","Clase\nsocial","Actividad","Estado"][col],9).frame(width:widths[col],height:26)
                    }
                }
            }.background(Art.bar(300,32))
            ScrollView {
                VStack(spacing:0) {
                    if population==0 {
                        Art.caption(widgets.first{$0.name=="no_people_txt"}?.text ?? "Sin ocupantes").padding(.top,16)
                    }
                    ForEach(order,id:\.self){ i in
                        Button {
                            if !session.marked.insert(i).inserted {session.marked.remove(i)}
                        } label:{
                            HStack(spacing:0) {
                                ForEach(0..<4,id:\.self) { col in
                                    Art.caption(cell(i,col),7.8).frame(width:widths[col],height:19)
                                }
                            }.background(session.marked.contains(i) ? ice.opacity(0.23) : .clear)
                                .contentShape(Rectangle())
                        }.allowsHitTesting(!templateOnly)
                    }
                }.frame(width:295)
            }.frame(width:315)
            HStack(spacing:7) {
              if !templateOnly && supports("BUTTON_SELECT","OnSelectButtonClicked") {
                Art.command("SELEC.",62,active:!session.marked.isEmpty) {
                    session.detail=order.filter{session.marked.contains($0)}.map{cell($0,0)}.joined(separator:" · ")
                }
              }
              if !templateOnly && supports("BUTTON_SELECT_ALL","OnSelectAllButtonClicked") {
                Art.command("MARCAR\nTODOS",65,active:population>0) {
                    session.marked=session.marked.count==population ? []:Set(order)
                }
              }
            }
        }
    }
    var options:[String] {rules.filter{$0[0]=="Production" && $0[1]=="Receta"}.map{$0[2]}}
    func supports(_ name:String,_ method:String)->Bool {
        has(name) && route?.handles(name,method)==true
    }
    var staffControls:Set<String> {
        guard limit != nil,has("EXT_EMPLOYMENT_MANAGEMENT") else {return []}
        return Set(["BUTTON_ZERO","BUTTON_MINUS","BUTTON_PLUS","BUTTON_MAX"].filter { name in
            supports(name,(name=="BUTTON_PLUS" || name=="BUTTON_MAX") ? "OnIncreaseEmployeesButtonClicked":"OnDecreaseEmployeesButtonClicked")
        })
    }
    var unbound:[String] {
        var bound=Set<String>()
        if routeName=="BUILDING_WORK_SITE" && tab=="CONSTRUCTION" {
            bound.formUnion(["BUTTON_HOLD","BUTTON_CANCEL"])
        }
        bound.formUnion(staffControls)
        if session.page==0 && productionAction("BLUEPRINT_ENTRY","OnBlueprintButtonClicked") && !options.isEmpty {
            bound.insert("BLUEPRINT_ENTRY")
            if orderControls {bound.formUnion(["DECREASE_BUTTON","INCREASE_BUTTON","INFINITY_BUTTON"])}
            if productionFlag("Confirm blueprint change") {bound.formUnion(["CANCEL","CONFIRM"])}
        }
        if has("HEAT_LEVEL_BUTTON") && variant.facts.filter({$0.hasPrefix("Radio ")}).count>1 {bound.insert("HEAT_LEVEL_BUTTON")}
        if has("TABLE") && (tab.contains("DETAIL") || tab=="CONVICTS" || tab=="PRISONERS") {
            if supports("BUTTON_SELECT","OnSelectButtonClicked") {bound.insert("BUTTON_SELECT")}
            if supports("BUTTON_SELECT_ALL","OnSelectAllButtonClicked") {bound.insert("BUTTON_SELECT_ALL")}
        }
        return Set(widgets.filter{$0.kind=="Button" && !$0.name.isEmpty}.map(\.name)).subtracting(bound).sorted()
    }
    func strip(_ text:String)->some View {
        Art.caption(text.uppercased(),9).frame(width:300,height:24).background(Art.bar(301,30))
    }
    @ViewBuilder var pageBody:some View {
        ScrollView {
            VStack(spacing:6) {
                if let authorPage,session.page==0,["T20","T26","T27","T29","T36"].contains(authorMode) {
                    authorPage
                }
                let controls=staffControls
                if !controls.isEmpty,let count=limit {
                    strip("Mano de obra")
                    HStack {
                        Art.caption(staffLabel)
                        Spacer()
                        Art.caption("\(session.staff) / \(count)")
                    }.padding(.horizontal,18)
                    HStack(spacing:4) {
                        if controls.contains("BUTTON_ZERO") {Art.command("NINGUNO",68,active:session.staff>0){session.assign(0,limit:count)}}
                        if controls.contains("BUTTON_MINUS") {Art.command("−1",47,active:session.staff>0){session.assign(session.staff-1,limit:count)}}
                        if controls.contains("BUTTON_PLUS") {Art.command("+1",47,active:session.staff<count){session.assign(session.staff+1,limit:count)}}
                        if controls.contains("BUTTON_MAX") {Art.command("MÁX.",68,active:session.staff<count){session.assign(count,limit:count)}}
                    }
                }
                if has("EXT_WORK_RIGOR") && supports("BUTTON_RIGOR","OnWorkRigorButtonSelectionChanged") && source.components.contains("Heater") {
                    strip("Horario")
                    HStack {
                        Art.command("24 h",88,active:!session.fullDay){session.fullDay=true}
                        Art.command("08–18",88,active:session.fullDay){session.fullDay=false}
                    }
                }
                if session.page==0 && productionAction("BLUEPRINT_ENTRY","OnBlueprintButtonClicked") && !options.isEmpty {
                    strip("Recursos")
                    production
                }
                if has("TEMPERATURE_OVERLAY_BUTTON") && route?.handles("TEMPERATURE_OVERLAY_BUTTON","OnTemperatureOverlayButtonClicked")==true {
                    Art.command("Espectro de temperatura",220) {session.overlay.toggle()}
                    if session.overlay {Art.caption(variant.facts.indices.contains(session.heat) ? variant.facts[session.heat] : "Sin datos de radio")}
                }
                if has("HEAT_LEVEL_BUTTON"),route?.handles("HEAT_LEVEL_BUTTON","OnHeatLevelButtonClicked")==true {
                    let levels=variant.facts.filter{$0.hasPrefix("Radio ")}
                    if levels.count>1 {
                        strip("Alcance")
                        HStack(spacing:4) {
                            ForEach(levels.indices,id:\.self) { i in
                                Button {
                                    session.heat=i;session.detail=levels[i]
                                } label:{
                                    VStack(spacing:2) {
                                        Art.sprite("icons",[7,5,16,16],23,23,session.heat==i ? amber:.white)
                                        Art.sprite("economy_panel_atlas",[7,12,8,16],44,21,Art.edge)
                                            .overlay(Art.sprite("economy_panel_atlas",[12,12,16,16],20,20,session.heat==i ? amber:.white))
                                        Art.caption(String(i+1))
                                    }.contentShape(Rectangle())
                                }.help(tr(levels[i]))
                            }
                        }
                        Art.caption(levels[min(session.heat,levels.count-1)])
                    }
                }
                if session.page==0 && routeName != "CITIZEN" && !session.dismantling {
                    if let authorDescription {
                        SceneText(value:authorDescription,label:tr("Descripción"),size:12,limit:8).padding(.horizontal,15)
                    } else if !description.isEmpty {
                        if has("EXT_BUILDING_DETAILS") {strip("Información clave")}
                        Text(tr(description)).font(.custom("Georgia",size:11)).fixedSize(horizontal:false,vertical:true)
                            .multilineTextAlignment(.center).padding(.horizontal,15)
                    }
                    if source.panel=="RESOURCE_NOT_GATHERABLE",let hint=widgets.last(where:{!$0.text.isEmpty}) {
                        Art.caption(hint.text).padding(10)
                    }
                } else {
                    RecipeControls(nodes:widgets)
                }
            }.frame(width:310)
        }
    }
}

struct RecipeControls:View {
    let nodes:[GameWidget]
    var body:some View {
        VStack(spacing:5) {
            ForEach(nodes.indices.filter{ !nodes[$0].hidden && !nodes[$0].text.isEmpty && !nodes[$0].text.contains("{") },id:\.self){ i in
                Art.caption(nodes[i].text,10).padding(5).frame(width:295).background(Art.bar(300,32))
            }
        }
    }
}

struct RecipeBrowser:View {
    let route:NativeRoute
    let name:String
    @State var selected=""
    var body:some View {
        let keys=route.widgets.keys.sorted()
        let key=keys.contains(selected) ? selected:keys.first ?? ""
        VStack {
            Picker(tr("Subreceta"),selection:Binding(get:{key},set:{selected=$0})) {
                ForEach(keys,id:\.self) { Text($0).tag($0) }
            }
            Text(tr("Inspección de receta · sin instancia")).foregroundStyle(amber)
            RecipeSurface(route:name)
            RecipeControls(nodes:route.widgets[key] ?? [])
        }
    }
}

extension PlayerCard {
    var expedition:some View {
        let local=variant.facts
        let fresh=local.first ?? ""
        let intro=local.count>1 ? local[1]:""
        let subtitle=local.count>2 ? local[2]:""
        return ZStack {
            ExpeditionFrame()
            VStack(spacing:14) {
                Art.caption((session.visited || fresh.isEmpty ? title:fresh).uppercased(),16)
                if !subtitle.isEmpty { Art.caption(subtitle) }
                Art.bar(292,24).overlay(Art.caption(session.visited ? "EXPLORADO":"SIN EXPLORAR"))
                ScrollView {
                    Text(tr(session.visited || intro.isEmpty ? description:intro))
                        .font(.custom("Georgia",size:13)).multilineTextAlignment(.center)
                        .frame(maxWidth:.infinity).padding(12)
                }
                if has("REVEAL_BUTTON"),route?.handles("REVEAL_BUTTON","OnRevealSiteButtonClicked")==true {
                    Art.command(templateOnly ? (session.visited ? "Explorado":"Explorar"):(session.visited ? "Volver al estado inicial":"Explorar en el banco"),200) { session.explore(!session.visited) }
                        .trialTarget("Explorar en el banco")
                }
                if !templateOnly && supports("BUILD_OUTPOST_BUTTON","OnBuildOutpostButtonClicked") && source.components.contains("OutpostSlot") {
                    Art.caption("Puesto remoto · construcción no simulada",9).frame(width:200,height:28)
                }
            }.frame(width:292,height:465)
        }.frame(width:348,height:560).buttonStyle(.plain)
    }
}
