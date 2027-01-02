import SwiftUI

enum UniversalTools {
    static let codes:Set<String>=["T21","T22","T39","T40","T41","T42","T44","T45","T46","T47","T49","T50","T53","T54","T56"]
    static func blocks(_ s:Studio,_ area:BlockArea,_ steps:[(String,[String:String],Bool)]) throws {
        let before=s.blockScope, old=s.extra.blocks
        s.blockScope=BlockScope(area:area)
        let session=BlockSession(s)
        do {
            guard !session.failed,let catalog=session.catalog else {throw Problem(session.message)}
            session.edit { doc in
                guard var parent=doc.roots.first(where:{doc.nodes[$0]?.fields["OWNER"]==s.active && doc.nodes[$0]?.type=="ff_start"}) else {
                    throw Problem(authorText("Falta el inicio del mod en Bloques.","Missing mod start in Blocks."))
                }
                while let next=doc.nodes[parent]?.links["NEXT"] {parent=next}
                for (type,fields,inside) in steps {
                    var node=try catalog.make(type)
                    node.fields.merge(fields){_,value in value}
                    try doc.insert(node,at:FBSlot(parent:parent,key:inside ? "BODY":"NEXT"),catalog:catalog)
                    parent=node.id
                }
            }
            guard !session.failed,session.output != nil else {throw Problem(session.message)}
            if session.ready && old?.pending != true {try session.apply()}
            s.templateCanvas=UUID()
            s.section = .blocks
        } catch {
            if old != s.extra.blocks {s.extra.blocks=old}
            s.blockScope=before
            throw error
        }
    }

    static func area(_ s:Studio,center:[Double],radius:Double)->[Placed] {
        guard center.count==2 else {return []}
        return s.allObjects.filter { obj in
            guard obj.pos.count==2,let asset=s.engine.assets[obj.asset],asset.group=="Decoración",
                  obj.role==nil,obj.buildingID==nil,!s.extra.locked.contains(obj.id) else {return false}
            return hypot(obj.pos[0]-center[0],obj.pos[1]-center[1])<=radius
        }
    }

    static func menu(_ raw:String?,x:Int,y:Int,scale:Int,gap:Int,edits:[String:String]=[:])throws->String {
        var doc:[String:Any]
        if let raw {
            try MenuDesign.validate(raw)
            guard let json=try JSONSerialization.jsonObject(with:Data(raw.utf8)) as? [String:Any] else {throw Problem("FrostMenu/1")}
            doc=json
        } else {
            let ids=["NEWGAME","CONTINUE","SCENARIO","ENDLESS","CUSTOM_SCENARIO","LOADGAME","SETTINGS","DLC","CREDITS","EXIT"]
            let items:[[String:Any]]=TemplateMenu.Profile.current?.plan.items.map {["id":$0.id,"text":$0.text,"visible":$0.visible]} ??
                ids.map {["id":$0+"_BUTTON","text":"","visible":$0 != "CONTINUE"]}
            doc=["schema":"FrostMenu/1","items":items]
        }
        if var items=doc["items"] as? [[String:Any]] {
            for i in items.indices {
                if let id=items[i]["id"] as? String,let value=edits[id] {items[i]["text"]=value}
            }
            doc["items"]=items
        }
        doc["x"]=x;doc["y"]=y;doc["gap"]=gap;doc["scale"]=scale
        let result=String(decoding:try JSONSerialization.data(withJSONObject:doc,options:.sortedKeys),as:UTF8.self)
        try MenuDesign.validate(result)
        return result
    }
}

struct UniversalToolsForm:View {
    @ObservedObject var s:Studio
    let code:String
    @State private var line=[[Double]]()
    @State private var key=""
    @State private var query=""
    @State private var title=""
    @State private var summaries=[String:String]()
    @State private var labels=[String:String]()
    @State private var error=""
    @State private var resource="coal"
    @State private var message=""
    @State private var kind="ff_map_stock"
    @State private var on=true
    @State private var flag=false
    @State private var amount=10
    @State private var minutes=60
    @State private var gap=5
    @State private var x=0.0
    @State private var z=0.0
    @State private var radius=5.0
    @State private var operation=BrushStroke.Tool.raise
    @State private var shape=HeightSource.ridge
    @State private var tabs=[String:String]()
    private var site:Bool {s.extra.campaign?.site==true}
    private var members:[Placed] {UniversalTools.area(s,center:[x,z],radius:radius)}
    private var choices:[(String,String)] {
        switch code {
        case "T21":
            let field=["ff_map_stock":"RESOURCE","ff_map_building":"BUILDING","ff_map_population":"GROUP","ff_map_time":"UNIT"][kind] ?? ""
            return ProjectMapBlocks.choices(kind,field,studio:s)
        case "T49":return ProjectMapBlocks.choices("ff_map_technology","TECH",studio:s)
        case "T46","T47":return ProjectTreeBlocks.shared.options[code=="T46" ? "law":"tech"] ?? []
        case "T39":
            let list=AssetList(s:s), variant=s.city.id+"/"+s.sceneVariant
            return s.engine.assets.values.filter { asset in
                asset.restriction==nil && asset.mapRole?.kind != .generator &&
                    s.engine.frostMapsAssets.contains(asset.id) && !list.hidden(asset,list.builders,variant)
            }.map{($0.id,$0.name)}.sorted{$0.1<$1.1}
        case "T56":return s.extra.definitions.map{($0.id,s.typeLabel($0))}
        case "T45":return s.engine.maps.filter{CampaignDraft.bases[$0.id] != nil}.map{($0.id,$0.name("Endurance"))}
        default:return []
        }
    }
    private var chooser:some View {
        let list=choices.filter{query.isEmpty || $0.1.localizedStandardContains(query) || $0.0.localizedStandardContains(query)}
        return VStack(alignment:.leading,spacing:6) {
            if choices.count>12 {TextField(authorText("Filtrar por nombre o ID","Filter by name or ID"),text:$query)}
            Picker(tr("Destino"),selection:$key) {
                Text(authorText("Elige un destino","Choose a target")).tag("")
                ForEach(Array(list.prefix(200)),id:\.0){ row in
                    Text(tr(row.1)+" · "+row.0.prefix(7)).tag(row.0)
                }
            }
            if list.count>200 {Text(authorText("Se muestran los primeros 200. Filtra la lista.","Showing the first 200. Narrow your search.")).font(.caption)}
        }.onChange(of:query){_,_ in key=""}
    }
    private var point:some View {
        HStack {
            Text("X");TextField("X",value:$x,format:.number)
            Text(code=="T53" ? "Y":"Z");TextField(code=="T53" ? "Y":"Z",value:$z,format:.number)
        }
    }
    private func numberField(_ name:String,_ value:Binding<Int>)->some View {
        HStack {Text(name);TextField(name,value:value,format:.number.grouping(.never)).frame(width:105).sceneRect("interval")}
    }
    @ViewBuilder private var settings:some View {
        switch code {
        case "T21":
            Picker(tr("Propiedad"),selection:$kind){
                ForEach(["ff_map_stock","ff_map_population","ff_map_building","ff_map_time","ff_map_temperature"],id:\.self){k in
                    Text(tr(["ff_map_stock":"Recursos","ff_map_population":"Población","ff_map_building":"Edificios","ff_map_time":"Hora","ff_map_temperature":"Temperatura"][k]!)).tag(k)
                }
            }.onChange(of:kind){_,_ in query="";key=choices.first?.0 ?? "";if kind=="ff_map_temperature" {amount=s.rules.temperature}}
            if kind != "ff_map_temperature" {chooser}

        case "T22":
            Toggle(authorText("Avisar por debajo del umbral","Warn below threshold"),isOn:$on)
            Picker(tr("Recurso"),selection:$resource){
                ForEach(["coal","wood","steel","raw_food","food_rations"],id:\.self){k in Text(tr(resources[k] ?? k)).tag(k)}
            }

            if on {
                SceneText(value:$message,label:tr("Mensaje"),size:17,bold:true)
                    .padding(22).background(ProfileImage(image:TemplateArt.texture("08af5187"),tint:ink))
            }
        case "T46","T47","T49":
            chooser
            if !key.isEmpty {
                HStack(spacing:0) {
                    if code=="T46" {
                        LawBranch(selected:$key,allowed:Set(choices.map(\.0)))
                            .frame(maxWidth:.infinity)
                    }
                    TemplateTree(key:key,code:code,amount:$amount,enabled:$on,flag:$flag)
                }
                Button(code=="T46" ? tr("Abrir en Libro de leyes"):tr("Abrir en el árbol de investigación")) {
                    s.section=code=="T46" ? .laws:.research
                    s.treeRequest=key
                    s.finishTemplate()
                }
            }
        default:EmptyView()
        }
    }

    @ViewBuilder private var mapFields:some View {
        switch code {
        case "T39":
            chooser
            point
            Toggle(authorText("Buscar un hueco compatible cerca","Find a compatible nearby lot"),isOn:$on)
            Text(authorText("Ajusta el giro del objeto seleccionado después de colocarlo.","Adjust rotation on the selected object after placement."))
        case "T40":
            Toggle(tr("Tramo en arco"),isOn:$flag)
            Text(authorText("Dibuja aquí y aplica el tramo o abre el mapa para trazarlo allí.","Draw here and apply the segment, or open the map to draw there."))
        case "T41":
            Picker(tr("Operación"),selection:$operation){
                ForEach([BrushStroke.Tool.raise,.lower,.paint],id:\.self){op in Text(tr(op.rawValue)).tag(op)}
            }
            Slider(value:$radius,in:0.25...40){Text(tr("Radio")+" · "+number(radius))}
            if operation == .paint {Stepper(tr("Material")+" · \(amount)",value:$amount,in:1...9)}
            Text(tr(s.extra.independent == true ? Valley.warning : s.city.terrainScope))
        case "T42":
            point
            Slider(value:$radius,in:0.25...100){Text(tr("Radio")+" · "+number(radius))}
            Toggle(authorText("Ocultar en la vista local","Hide in local view"),isOn:$on)
            Text(authorText("Solo decoración desbloqueada. No elimina recursos ni modifica el ZIP.","Unlocked decorations only. Leaves resources and ZIP untouched."))
            Text("\(members.count) · "+members.prefix(8).map(\.name).joined(separator:", "))
        case "T44":
            CanvasLine(tr("Nombre"),$title,.heading).sceneRect("terrain")
            TemplateTerrain(selected:$shape)
            Text(authorText("Abre un proyecto de ciudad independiente. La escena exterior se asigna al exportar en un perfil compatible de Infinito.","Open an independent city project. Assign the exterior scene on export with a compatible Endless profile."))
        default:EmptyView()
        }
    }
    @ViewBuilder private var other:some View {
        switch code {
        case "T45":
            ScenarioPanel(key:$key,title:$title,summaries:$summaries,choices:choices)
            Text(Studio.folderID(title)).foregroundStyle(ice)
            chooser
            Text(authorText("Se abre un proyecto nuevo. Guarda el actual antes de cambiar.","Opens a new project. Save the current project first."))
        case "T50","T54":
            if !site {
                Text(authorText("Requiere la base de obra e invierno de la beta 0.3.4. No se aplica a otras campañas.","Requires the construction and winter base from beta 0.3.4. Other campaigns are unsupported.")).foregroundStyle(amber)
                Button(authorText("Abrir guía de campañas","Open campaign guide")){s.guideStep=0;s.section = .guide;s.finishTemplate()}
            }
            if code=="T54" {
                HStack {
                    ForEach(["wooden_materials","steel_plates","steam_tools"],id:\.self) {material in
                        VStack {
                            TemplateResource(resource:material,size:42).opacity(on ? 1:0.35)
                            Image(systemName:on ? "lock.open.fill":"lock.fill").sceneRect("material."+material+"."+String(on)).foregroundStyle(on ? treeGold:ice)
                            Text(tr(resources[material] ?? material)).multilineTextAlignment(.center)
                        }.padding(18).frame(maxWidth:.infinity).contentShape(Rectangle()).onTapGesture {if site {on.toggle()}}.background(ProfileImage(image:TemplateArt.tile("f34452e3",0,4,1,8),tint:ink))
                    }
                }
                Toggle(authorText("Desbloquear los tres materiales de obra al inicio","Unlock all three construction materials at start"),isOn:$on).disabled(!site)
            } else {
                ForEach(s.extra.campaign?.workshop ?? CampaignDraft.workshop,id:\.0){ row in
                    HStack {
                    let tab=TemplateArt.catalog["tab"]?.first{$0["name"] as? String==row.0}?["id"] as? String ?? ""
                    let techs=TemplateArt.catalog["tech"]?.filter{$0["tab"] as? String==tab} ?? []
                    HStack(spacing:1) {
                        ForEach(techs.prefix(4).compactMap{$0["id"] as? String},id:\.self){id in
                            TemplateNode(key:id,size:36).help(ProjectTreeBlocks.shared.names["tech"]?[id] ?? id)
                        }
                    }.frame(width:150).sceneRect("phase."+row.0+"."+(tabs[row.0] ?? CampaignDraft.phases[row.2])).contentShape(Rectangle()).onTapGesture {
                        guard site else {return}
                        let phases=CampaignDraft.phases
                        let i=phases.firstIndex(of:tabs[row.0] ?? phases[row.2]) ?? 0
                        tabs[row.0]=phases[(i+1)%phases.count]
                    }
                    Picker(tr(row.1),selection:Binding(get:{tabs[row.0] ?? CampaignDraft.phases[row.2]},set:{tabs[row.0]=$0})) {
                        ForEach(0..<3,id:\.self){i in Text(tr(["Obra","Invierno","Oculta"][i])).tag(CampaignDraft.phases[i])}
                    }.pickerStyle(.segmented).disabled(!site)
                    }
                }
            }
        case "T53":
            TemplateMenu(raw:s.extra.menu,edits:$labels,x:$x,z:$z,scale:amount,gap:gap)
            point
            Stepper(tr("Escala")+" · \(amount)%",value:$amount,in:45...125)
            Stepper(tr("Separación")+" · \(gap)",value:$gap,in:0...20)
            Text(authorText("Configura las acciones y la exportación en Menú.","Configure actions and export in Menu."))
        case "T56":
            if choices.isEmpty {
                Text(authorText("Crea primero un edificio propio con T23.","Create a custom building with T23 first.")).foregroundStyle(treeGold)
            } else {chooser}
            Text(authorText("Importa una malla para un edificio propio. Completa el material en su ficha.","Import a mesh for a custom building. Finish the material on its card."))
        default:EmptyView()
        }
    }
    private func apply() throws {
        if ["T21","T39","T45","T46","T47","T49","T56"].contains(code),!(code=="T21" && kind=="ff_map_temperature"),!choices.contains(where:{$0.0==key}) {
            throw Problem(authorText("Elige un destino válido.","Choose a valid target."))
        }
        switch code {
        case "T21":
            var fields=["VALUE":String(amount)]
            if let field=["ff_map_stock":"RESOURCE","ff_map_population":"GROUP","ff_map_building":"BUILDING","ff_map_time":"UNIT"][kind] {fields[field]=key}
            try UniversalTools.blocks(s,.map,[(kind,fields,false)])
        case "T22":
            var steps=[("ff_on_tick",["VALUE":String(minutes)],false)]
            if on {
                steps.append(("ff_if_stock",["VALUE":String(amount),"RESOURCE":resource],true))
                steps.append(("ff_notify",["VALUE":message],true))
            } else {steps.append(("ff_change",["VALUE":String(amount),"RESOURCE":resource],true))}
            try UniversalTools.blocks(s,.events,steps)
        case "T39":
            guard s.addAsset(key,at:[x,z],auto:on) else {throw Problem(authorText("No cabe en esta posición.","Does not fit at this position."))}
            s.outliner=false;s.painting=false;s.section = .map
        case "T40":
            if line.count==2 {
                guard line.allSatisfy(validPosition) else {throw Problem(tr("Posición fuera del mapa"))}
                if let issue=s.streetBlock(s.grid) {throw Problem(tr(issue))}
                let preview=s.grid.streetPreview(line[0],line[1],arc:flag)
                guard preview.plan != nil,preview.issue.isEmpty else {throw Problem(tr(preview.issue))}
            }
            s.setStreetTool(true);s.streetArc=flag
            if line.count==2 {s.drawStreet(line[0],line[1])}
            s.section = .map
        case "T41":
            guard line.allSatisfy(validPosition) else {throw Problem(tr("Posición fuera del mapa"))}
            s.brush.tool=operation;s.brush.radius=radius;s.brush.material=amount-1
            if !line.isEmpty {s.commitStroke(line)}
            s.outliner=false;s.painting=true;s.section = .map
        case "T42":
            guard !members.isEmpty else {throw Problem(authorText("No hay decoración en el radio.","No decorations within radius."))}
            let ids=Set(members.map(\.id)),old=Set(s.extra.hidden)
            s.extra.hidden=(on ? old.union(ids):old.subtracting(ids)).sorted()
            s.outliner=true;s.section = .map
        case "T44":
            let work=try ModWorkspace.newTerrain(title,shape,nil,s.engine)
            guard s.presentWorkspace(work) else {return}
            s.section = .map
        case "T45":
            var work=try CampaignDraft.create(s.engine,site:false,scene:key,owner:Studio.folderID(title),title:title)
            if let text=summaries[key] ?? ScenarioPanel.inherited(key),var campaign=work.extras.campaign {
                guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,text.count<=2048,!text.contains("\0") else {throw Problem(tr("Revisa la descripción."))}
                campaign.summary=text
                work=UniversalLand.candidate(work,campaign)
                try work.validate(s.engine)
            }
            guard s.presentWorkspace(work) else {return}
            s.guideStep=1;s.section = .guide
        case "T46":
            try UniversalTools.blocks(s,.laws,[("ff_tree_law",["LAW":key,"STATE":on ? "on":"off"],false),("ff_tree_sign",["LAW":key,"STATE":flag ? "on":"off"],false)])
        case "T47":
            try UniversalTools.blocks(s,.research,[("ff_tree_hours",["TECH":key,"VALUE":String(amount)],false)])
        case "T49":
            var steps=[(String,[String:String],Bool)]()
            if s.extra.campaign==nil {steps.append(("ff_map_technology",["TECH":key,"STATE":"available"],false))}
            steps.append(("ff_map_technology",["TECH":key,"STATE":flag ? "researched":"unresearched"],false))
            try UniversalTools.blocks(s,.map,steps)
        case "T50":_=try s.extra.campaign?.phaseLists(tabs);s.extra.campaign?.tabs=tabs
        case "T53":
            guard (220...1060).contains(x),(140...580).contains(z) else {throw Problem("X 220–1060 · Y 140–580")}
            let raw=try UniversalTools.menu(s.extra.menu,x:Int(x),y:Int(z),scale:amount,gap:gap,edits:labels)
            s.menuHistory.push(raw);s.extra.menu=raw;s.section = .menu
        case "T54":s.extra.campaign?.materials=on
        case "T56":
            guard let type=s.extra.definitions.first(where:{$0.id==key}) else {return}
            s.openType(type);s.finishTemplate()
            DispatchQueue.main.async {s.importAsset(forType:type.id)}
            return
        default:throw Problem(code)
        }
        s.finishTemplate()
    }
    private var heading:String {
        switch code {
        case "T22":return authorText("Cada ","Every ")+String(minutes)+" min"
        case "T54":return on ? authorText("Materiales disponibles","Materials unlocked"):authorText("Materiales bloqueados","Materials locked")
        case "T50":return tr("Taller")
        default:
            if let row=choices.first(where:{$0.0==key}) {return tr(row.1)}
            if code=="T46" {return tr("Libro de leyes")}
            if code=="T47" || code=="T49" {return tr("Taller")}
            if code=="T56" {return tr("Edificios")}
            return tr(s.city.name(s.mode))
        }
    }
    @ViewBuilder private var card:some View {
        if code=="T21" {
            settings
            if kind=="ff_map_building",let card=s.templateCard(key) {
                HStack {card.frame(width:348).id(key);numberField(tr("Cantidad"),$amount)}
            } else if kind=="ff_map_temperature" {
                WeatherStage(city:s.city.id,temperature:$amount)
            } else {
                VStack(spacing:25) {
                    Text(tr(s.city.name(s.mode)).uppercased()).tracking(2).font(.custom("Rockwell-Bold",size:22))
                    if kind=="ff_map_stock" {
                        TemplateStock(resource:key.lowercased(),label:heading,value:$amount)
                        HStack(spacing:22) {
                            ForEach(choices,id:\.0) { item in
                                Button {key=item.0} label:{
                                    TemplateResource(resource:item.0.lowercased(),size:29)
                                        .foregroundStyle(key==item.0 ? treeGold:ice)
                                }.buttonStyle(.plain).help(item.1)
                            }
                        }
                    } else {
                        numberField(heading,$amount).font(.custom("Rockwell-Bold",size:23)).textFieldStyle(.plain)
                    }
                }.frame(maxWidth:.infinity,minHeight:262).background(GameSurface(texture:s.city.id,strength:0.78).brightness(-0.25))
            }
        } else if code=="T22" {
            VStack {
                numberField(authorText("Intervalo en minutos","Interval in minutes"),$minutes).textFieldStyle(.plain).font(.custom("Rockwell-Bold",size:20))
                TemplateStock(resource:resource,label:on ? tr("Umbral"):tr("Cantidad"),value:$amount)
                settings
            }.padding(34).frame(maxWidth:.infinity).background(GameSurface(texture:s.city.id,strength:0.55))
        } else if code=="T56" {
            other
            if let type=s.extra.definitions.first(where:{$0.id==key}) {
                Group {
                    if let local=s.extra.assets.first(where:{$0.id==type.asset}),let bytes=s.binaries[type.asset] {
                        MeshInspector(bytes:bytes,asset:local,files:s.binaries,box:false).id(local.previewKey)
                    } else if let model=s.engine.assets[type.asset] {
                        TemplateModel(asset:model,folder:s.engine.folder).id(model.id)
                    } else if type.asset.isEmpty,let source=s.engine.buildings[type.base] {
                        let model=MapAsset(id:source.member,name:type.title,group:s.items[type.base]?.category ?? "",
                            icon:"building.2",kind:"city",parts:source.models,source:source.template,
                            external:source.member=="faefc19a" || source.models.allSatisfy{s.engine.assets[$0.key]?.external==true})
                        TemplateModel(asset:model,folder:s.engine.folder).id(type.id)
                    } else {Text(tr("Modelo ausente"))}
                }.frame(height:280).contentShape(Rectangle())
                    .onTapGesture {do {try apply()} catch {self.error=error.localizedDescription}}
                    .contextMenu {
                        Button(tr("Importar malla")) {s.importAsset(forType:type.id)}
                        if let local=s.extra.assets.first(where:{$0.id==type.asset && !$0.png}) {
                            Button(tr("Albedo")) {s.importAsset(forType:type.id,albedoOf:local.id)}
                            Button(tr("Propiedades")) {s.importAsset(forType:type.id,albedoOf:local.id,channel:local.packedPBR==true ? .packed:.properties)}
                            if local.packedPBR != true {
                                Button(tr("Normal")) {s.importAsset(forType:type.id,albedoOf:local.id,channel:.normal)}
                            }
                        }
                    }
            } else if choices.isEmpty {
                UniversalBuildingForm(s:s,code:"T23")

            }
        } else {
            settings
            other
        }
    }
    private var action:String {
        if code=="T41",!line.isEmpty {return authorText("Aplicar pincelada","Apply stroke")}
        if code=="T40",line.count==2 {return authorText("Aplicar tramo","Apply segment")}
        return ["T40","T41"].contains(code) ? authorText("Dibujar en el mapa","Draw on map"):tr("Aplicar")
    }
    var body:some View {
        VStack(alignment:.leading,spacing:13){
            if ["T39","T40","T41","T42"].contains(code) {
                TemplateMap(s:s,code:code,radius:radius,arc:flag,asset:key,x:$x,z:$z,line:$line)
                HStack(alignment:.top) {
                    if code=="T39",let asset=s.engine.assets[key] {
                        AssetTile(asset:asset,folder:s.engine.folder,local:false).frame(width:165).id(key)
                    }
                    VStack(alignment:.leading){mapFields}
                }
            } else if code=="T44" {mapFields}
            else if code=="T53" {other}
            else {card}
            if ["T21","T22","T46","T47","T49"].contains(code) {
                Text(authorText("Destino · Bloques del mod. Si queda un borrador, revisa y pulsa Aplicar al mod.","Target · Project blocks. If a draft remains, review it and click Apply to mod.")).foregroundStyle(ice)
            }
            if !error.isEmpty {Text(error).foregroundStyle(amber)}
            if (!["T50","T54"].contains(code) || site) && !(code=="T56" && choices.isEmpty) {
                Button(action){
                    do {try apply()} catch {self.error=error.localizedDescription}
                }.buttonStyle(GameButton(primary:true))
            }
        }.onChange(of:key){_,key in
            if code=="T46" {
                let law=TemplateArt.row("law",key)
                on=law["enabled"] as? Bool ?? true
                flag=law["signable"] as? Bool ?? false
            }
            if code=="T47",let hours=TemplateArt.row("tech",key)["hours"] as? Double {amount=Int(hours)}
            if code=="T21",kind=="ff_map_stock" {amount=Int(s.rules.supplies[key] ?? 0)}
        }.onAppear {
            if code=="T39" || code=="T42" {
                let p=s.activeObject?.pos ?? AssetList(s:s).insertion
                if p.count==2 {x=p[0];z=p[1]}
            }
            if ["T21","T39","T46","T47","T49"].contains(code) {key=choices.first?.0 ?? ""}
            if code=="T39",choices.contains(where:{$0.0=="86688d49"}) {key="86688d49"}
            if code=="T56" {key=s.typeSelection ?? choices.first?.0 ?? ""}
            if code=="T45" {key=CampaignDraft.bases[s.city.id] != nil ? s.city.id:"13c36b98"}
            if ["T46","T47"].contains(code),choices.contains(where:{$0.0==s.treeSelection}) {key=s.treeSelection}
            if code=="T46",s.treeSelection.isEmpty {
                let soup="a8f0a068cfd0afa65342787d4f0c4074"
                if choices.contains(where:{$0.0==soup}) {key=soup}
            }
            if code=="T47" {amount=Int(TemplateArt.row("tech",key)["hours"] as? Double ?? 10)}
            if code=="T41" {amount=1}
            if code=="T53" {
                let menu=s.extra.menu.flatMap{try? JSONDecoder().decode(MenuDesign.self,from:Data($0.utf8))}
                let initial=menu ?? TemplateMenu.Profile.current?.plan
                x=Double(initial?.x ?? 460);z=Double(initial?.y ?? 260);amount=initial?.scale ?? 100;gap=initial?.gap ?? 5
            }
            if code=="T54" {on=s.extra.campaign?.materials ?? true}
            if code=="T50" {tabs=s.extra.campaign?.tabs ?? [:]}
        }
    }
}
