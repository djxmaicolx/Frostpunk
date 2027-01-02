import SwiftUI

struct UniversalLab:Codable,Equatable,Identifiable {
    static let codes:Set<String>=["T09","T28","T30","T31","T33","T37","T43","T48","T51","T52","T55","T57"]
    static func supports(_ code:String)->Bool {codes.contains(code)}
    var id=UUID()
    let code:String
    var title:String
    var target=""
    var values=[10,20,5]
    var names=["",""]
    var toggle=false
    var entries:[String] {names[0].split(separator:",").map{$0.trimmingCharacters(in:.whitespaces)}.filter{!$0.isEmpty}}
    static func validate(_ items:[Self]) throws {
        guard items.count<=256,Set(items.map(\.id)).count==items.count else {throw Problem("Plantillas · 256")}
        for t in items {
            guard supports(t.code),!t.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
                  t.title.count<=96,t.target.count<=255,t.values.count==3,t.names.count==2,
                  t.names.allSatisfy({$0.count<=1024}),t.values.allSatisfy({(0...100000).contains($0)}),
                  t.values[0]>0,t.values[1]>0 else {
                throw Problem(authorText("Comprueba el título y las cantidades del ensayo.","Check trial title and quantities."))
            }
        }
    }
    var labels:[String] {
        switch code {
        case "T09":return [authorText("Carga por envío","Load per shipment"),tr("Objetivo"),authorText("Envíos recibidos","Arrivals")]
        case "T28":return [tr("Radio"),authorText("Distancia a la fuente","Source distance"),tr("Rendimiento")]
        case "T30":return [authorText("Coste anterior","Previous cost"),authorText("Coste nuevo","New cost"),tr("Reservas")]
        case "T31":return [authorText("Fase de apertura","Opening phase"),tr("Fase actual"),tr("Ocupantes")]
        case "T33":return [authorText("Fase mínima","Minimum phase"),tr("Fase actual")]
        case "T37":return [authorText("Minutos por ciclo","Minutes per cycle"),tr("Minutos"),tr("Producción por ciclo")]
        case "T43","T55":return [tr("Umbral"),tr("Valor actual")]
        case "T51":return [tr("Capacidad"),tr("Reservas"),authorText("Entrega","Incoming")]
        case "T52":return [tr("Columnas"),tr("Filas"),authorText("Página desde 0","Page from 0")]
        case "T57":return [authorText("Fotogramas por segundo","Frames per second"),authorText("Fotogramas por pieza","Frames per part"),authorText("Fotograma actual","Current frame")]
        default:return []
        }
    }
    var preview:String {
        let a=values[0],b=values[1],c=values[2]
        guard a>0,b>0 else {return "—"}
        let allow=authorText("Disponible","Available"), deny=authorText("Bloqueado","Locked")
        switch code {
        case "T09":return "\(min(b,a*c)) / \(b) · "+authorText("Última carga","Last load")+" \(1+(b-1)%a) · "+authorText("Pendiente","Remaining")+" \(max(0,b-a*c))"
        case "T28":return (b<=a ? allow:deny)+" · \(b<=a ? c:0)"
        case "T30":return (c>=max(0,b-a) ? allow:deny)+" · "+tr("Coste")+" \(max(0,b-a))"
        case "T31":return b>=a && c==0 ? allow:deny
        case "T33":return b>=a && !toggle ? allow:deny
        case "T37":return "\(b/a) × \(c) = \((b/a)*c) · \(b%a) min"
        case "T43","T55":return names[b>=a ? 1:0]
        case "T48":return names[toggle ? 1:0]+" · "+deny+" · "+names[toggle ? 0:1]
        case "T51":return "\(min(a,b+c)) / \(a) · "+authorText("Exceso","Overflow")+" \(max(0,b+c-a))"
        case "T52":return "\(c+1) / \(max(1,(entries.count+a*b-1)/(a*b))) · "+entries.dropFirst(a*b*c).prefix(a*b).joined(separator:" · ")
        case "T57":return (entries.isEmpty ? "—":entries[min(entries.count-1,c/b)])+" · "+number(Double(min(entries.count*b,c))/Double(a))+" s"
        default:return "—"
        }
    }
}

struct UniversalLabForm:View {
    @ObservedObject var s:Studio
    let code:String
    @State private var draft:UniversalLab
    @State private var error=""
    @State private var confirm=false
    init(s:Studio,code:String) {
        self.s=s;self.code=code
        var item=UniversalLab(code:code,title:UniversalCatalog.all.first{$0.id==code}?.title ?? code)
        item.target=s.activeObject?.id ?? s.typeSelection ?? s.city.id
        if code=="T52" || code=="T57" {item.names[0]="A, B, C, D, E";item.values=code=="T52" ? [2,2,0]:[24,12,0]}
        if code=="T31" {item.values=[2,1,0]}
        if item.target==s.city.id && code=="T30" {item.target=tentID}
        if item.target==s.city.id && code=="T33" {item.target="86c6b20dcd79b083a048d4461ff99971"}
        if code=="T48" {
            let pair=TemplateArt.catalog["law"]?.filter{$0["exclusion"] as? String=="Soup" && $0["category"] as? String=="aa9e39dee99e599452414bfb60af2960"}.compactMap{$0["id"] as? String} ?? []
            item.names=pair.prefix(2).compactMap{id in ProjectTreeBlocks.shared.options["law"]?.first{$0.0==id}?.1}
            if item.names.count<2 {item.names=["",""]}
        }
        if code=="T55" {item.names=["gallery:letter","gallery:engineer"]}
        if code=="T43" {item.names=["86688d49","2e1c4cca"]}
        if code=="T52" {
            let ids=Array(Set(s.allObjects.map(\.asset)+["86688d49","2e1c4cca","40460de8","357a8f3a","ee03f7c7","e6d09878"])).sorted()
            item.names[0]=ids.filter{s.engine.assets[$0]?.parts.isEmpty==false}.prefix(8).joined(separator:", ")
        }
        if code=="T57",let model=s.engine.assets["40460de8"] {
            item.names[0]=model.parts.indices.map{"40460de8#"+String($0)}.joined(separator:", ")
            item.values[2]=item.values[1]*(model.parts.count/2)
        }
        _draft=State(initialValue:item)
    }
    private var saved:[UniversalLab] {s.extra.templateTrials ?? []}
    private var editing:Bool {saved.contains{$0.id==draft.id}}
    private var targets:[(String,String)] {
        var list=[(s.city.id,s.city.name(s.mode))]
        list += s.allObjects.map{($0.id,$0.name)}
        list += s.extra.definitions.map{($0.id,s.typeLabel($0))}
        if ["T28","T30","T31","T33","T37","T51"].contains(code) {
            list += s.engine.buildings.keys.sorted().compactMap{key in
                guard let item=s.items[key],item.visible,let src=s.engine.buildings[key],
                      NativeRoute.all[src.panel]?.registration != nil else {return nil}
                if code=="T37" && s.recipeIDs(key).isEmpty {return nil}
                if code=="T33" && NativeRoute.all[src.panel]?.handles("DECONSTRUCT_BUTTON","OnDeconstructButtonClicked") != true {return nil}
                return (key,tr(item.name))
            }
        }
        return list
    }
    private func store(_ remove:Bool) {
        var list=saved.filter{$0.id != draft.id}
        do {
            if !remove {
                guard targets.contains(where:{$0.0==draft.target}) else {
                    throw Problem(authorText("Selecciona un destino presente en la escena.","Select a target in the scene."))
                }
                if ["T43","T48","T55"].contains(code) {
                    let pair=draft.names.map{$0.trimmingCharacters(in:.whitespacesAndNewlines)}
                    guard !pair.contains(""),pair[0] != pair[1] else {
                        throw Problem(authorText("Elige dos estados distintos.","Choose two different states."))
                    }
                    if code=="T55",!Set(pair).isSubset(of:Set(s.extra.assets.filter(\.png).map(\.id)+artChoices)) {
                        throw Problem(authorText("Elige imágenes del proyecto.","Select project images."))
                    }
                }
                if ["T52","T57"].contains(code),draft.entries.isEmpty {
                    throw Problem(authorText("Añade al menos un elemento.","Add at least one entry."))
                }
                list.append(draft)
            }
            try UniversalLab.validate(list)
            s.extra.templateTrials=list.isEmpty ? nil:list
            s.finishTemplate()
        } catch {self.error=error.localizedDescription}
    }
    private var validValues:Bool {
        draft.values.allSatisfy{(0...100000).contains($0)} && draft.values[0]>0 && draft.values[1]>0
    }

    private func control(_ i:Int)->some View {
        let title=draft.labels[i]
        return HStack(spacing:4) {
            Text(title).fixedSize(horizontal:false,vertical:true)
            Spacer(minLength:0)
            TextField(title,value:$draft.values[i],format:.number.grouping(.never))
                .textFieldStyle(.plain).monospacedDigit().foregroundStyle(treeGold)
                .multilineTextAlignment(.trailing).frame(width:59).padding(5).background(ice.opacity(0.13))
            Stepper(title,value:$draft.values[i],in:(i==2 ? 0:1)...100000).labelsHidden()
        }
    }

    private var object:Placed? {s.allObjects.first{$0.id==draft.target}}
    private var type:BuildingType? {s.extra.definitions.first{$0.id==draft.target}}
    private var buildingKey:String? {
        if s.engine.buildings[draft.target] != nil {return draft.target}
        if let object {return s.selectorID(object)}
        if let type {return type.base}
        guard draft.target==s.city.id else {return nil}
        switch code {
        case "T28":return "b3ddd6b2ab8342a76949f39f8efb0c07"
        case "T37":return s.recipeOwner("925cc17cc4c067ae0248aaef7ff14ed5")
        case "T51":return "5fed86e519e68f92f140c0bd1de72a7c"
        default:return nil
        }
    }
    private var withBuilding:Bool {buildingKey != nil && ["T28","T30","T31","T33","T37","T51"].contains(code)}
    private var referenceCard:PlayerCard? {
        guard let key=buildingKey,var card=s.templateCard(key,type?.scenario,type,object) else {return nil}
        let recipe="925cc17cc4c067ae0248aaef7ff14ed5"
        if code=="T37",key==s.recipeOwner(recipe) {
            var base=UniversalBuilding.Draft()
            base.choose(s,"T25",recipe)
            card.authorMode=code
            card.session=s.panelSession("cycle:"+key)
            card.authorPage=AnyView(TemplateOperation(s:s,session:card.session,code:code,draft:.constant(base),limit:card.limit))
            card.recipeDetails=AnyView(VStack {
                Text(tr("Ensayo local")).foregroundStyle(treeGold)
                control(0)
                control(2)
            }.padding(14).background(GamePlate(color:ice,fill:ink)))
        }
        return card
    }
    @ViewBuilder private var building:some View {
        if let card=referenceCard {
            VStack {
                if draft.target==s.city.id {Text(tr("Edificio de referencia")).captionStyle()}
                card.frame(width:348).id(draft.target)
            }
        } else if let id=object?.asset,let asset=s.engine.assets[id] {
            TemplateModel(asset:asset,folder:s.engine.folder).id(id).frame(width:340)
        } else {Text(tr("Sin ficha para este destino")).foregroundStyle(amber)}
    }
    private var artChoices:[String] {
        UniversalStory.images.keys.sorted().map{"gallery:"+$0}
    }
    private func picture(_ key:String)->NSImage? {
        if artChoices.contains(key) {return TemplateArt.picture(UniversalStory.images[String(key.dropFirst(8))])}
        if let data=s.binaries[key] {return NSImage(data:data)}
        return nil
    }
    private var assemblies:[MapAsset] {
        s.engine.assets.values.filter{$0.parts.count>1}.sorted{$0.name<$1.name}
    }
    private func modelKey(_ value:String)->String {
        String(value.split(separator:"#").first ?? "")
    }
    private func caption(_ value:String)->String {
        let tokens=value.split(separator:"#")
        guard let model=s.engine.assets[modelKey(value)] else {return value}
        if tokens.count==2,let index=Int(tokens[1]),model.parts.indices.contains(index) {
            return String(index+1)+" · "+model.parts[index].key
        }
        return model.name
    }
    private var visuals:[String] {
        Array(Set(s.allObjects.map(\.asset)+s.extra.definitions.map(\.asset)+["86688d49","2e1c4cca"])).sorted().filter{s.engine.assets[$0] != nil}
    }
    @ViewBuilder private func thumbnail(_ key:String,_ height:CGFloat)->some View {
        if let asset=s.engine.assets[modelKey(key)] {
            ProfileImage(image:TemplateArt.load("Thumbnails/"+asset.id+".png")).scaledToFit().frame(height:height)
        } else if let image=picture(key) {
            ProfileImage(image:image).scaledToFit().frame(height:height)
        }
    }
    private var siteMap:some View {
        let pos=object?.pos ?? [0,0]
        let reach=code=="T28" ? min(Double(max(1,draft.values[0])),160):3
        return GeometryReader { geo in
            let projection=Projection(s.city,s.maps.now,geo.size,1,.zero)
            let p=projection.screen(pos)
            MapCanvas(s:s,zoom:.constant(1),pan:.constant(.zero),bounds:false,references:true).allowsHitTesting(false)
            Circle().fill(ice.opacity(0.13)).overlay(Circle().stroke(treeGold,lineWidth:2))
                .frame(width:reach*2*projection.scale,height:reach*2*projection.scale).position(p)
            if code=="T28" {
                GameIcon(name:"wood",size:28).foregroundStyle(treeGold)
                    .position(x:p.x+CGFloat(min(max(0,draft.values[1]),160))*projection.scale,y:p.y)
            }
            if code=="T28" {Color.clear.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onChanged {d in
                    let distance=hypot(d.location.x-p.x,d.location.y-p.y)/max(0.001,projection.scale)
                    draft.values[1]=max(1,min(100000,Int(distance.rounded())))
            })}
        }.frame(height:216).clipped()
    }
    private var convoy:some View {
        let count=min(9,max(1,1+(draft.values[1]-1)/draft.values[0]))
        return VStack(spacing:18) {
            HStack(spacing:3) {
                ForEach(0..<count,id:\.self) { i in
                    if i>0 {Rectangle().fill(ice).frame(height:1)}
                    Button {draft.values[2]=i+1} label:{
                        ZStack {
                            ProfileImage(image:TemplateArt.tile("5078f8cb",1,7,8,8))
                            ProfileImage(image:TemplateArt.tile("864978e4",0,0,4,4)).padding(8)
                        }.frame(width:48,height:48).opacity(i<draft.values[2] ? 1:0.38)
                    }.buttonStyle(.plain)
                }
            }
            Text(tr("Envíos recibidos")+" · "+String(draft.values[2])).font(.custom("Rockwell-Bold",size:16))
        }.padding(35).frame(maxWidth:.infinity,minHeight:207)
            .background(ProfileImage(image:TemplateArt.relief(s.city.id)).brightness(-0.3)).clipped()
    }

    @ViewBuilder private var diagram:some View {
        let values=draft.values
        let a=values[0], b=values[1], c=values[2]
        switch code {
        case "T52":
            let page=Array(draft.entries.dropFirst(a*b*c).prefix(min(24,a*b)))
            LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:min(a,6))) {
                ForEach(page.indices,id:\.self) { i in
                    VStack {
                        thumbnail(page[i],80)
                        Text(s.engine.assets[page[i]]?.name ?? page[i]).lineLimit(2)
                    }.contextMenu {
                        ForEach(visuals,id:\.self){key in
                            Button(caption(key)){
                                var entries=draft.entries
                                entries[a*b*c+i]=key
                                draft.names[0]=entries.joined(separator:", ")
                            }
                        }
                    }.padding(6).frame(maxWidth:.infinity,minHeight:50)
                        .background(GamePlate(color:ice,fill:ink))
                }
            }
            HStack {
                Button(tr("Anterior")){draft.values[2]-=1}.disabled(c==0)
                Text(String(c+1))
                Button(tr("Siguiente")){draft.values[2]+=1}.disabled((c+1)*a*b>=draft.entries.count)
            }
            if a>6 || a*b>24 {Text(authorText("Muestra parcial · hasta 6 columnas y 24 elementos","Partial sample · up to 6 columns and 24 items")).font(.caption)}
        case "T57":
            if !draft.entries.isEmpty {
                let frame=draft.entries[min(draft.entries.count-1,c/b)]
                if let asset=s.engine.assets[modelKey(frame)] {
                    let part=frame.contains("#") ? Int(frame.split(separator:"#").last ?? ""):nil
                    TemplateModel(asset:asset,folder:s.engine.folder,part:part).id(asset.id)
                } else {Text(frame).font(.title)}
            }
            ScrollView(.horizontal) {
                HStack {
                    ForEach(draft.entries.indices,id:\.self){ i in
                        Button {draft.values[2]=min(100000,i*b)} label:{
                            VStack {
                                thumbnail(draft.entries[i],48)
                                Text(caption(draft.entries[i])).lineLimit(1)
                            }.padding(9)
                                .background(min(draft.entries.count-1,c/b)==i ? treeGold.opacity(0.28):ice.opacity(0.1))
                        }.buttonStyle(.plain)
                    }
                }
            }
            Slider(value:Binding(get:{Double(c)},set:{draft.values[2]=Int($0)}),
                   in:0...Double(max(1,min(100000,max(c,draft.entries.count*b)))),step:1)
        case "T28":siteMap
        case "T09","T37","T51":
            if code=="T09" {convoy}
            let current=code=="T09" ? min(a*c,b):code=="T51" ? min(a,b+c):b%a
            let target=code=="T09" ? b:a
            HStack {
                ProfileImage(image:TemplateArt.tile(code=="T37" ? "8f231c35":"f3db7952",1,3,code=="T37" ? 16:11,code=="T37" ? 16:22)).frame(width:34,height:34)
                GeometryReader {bar in
                    ProgressView(value:Double(min(current,target)),total:Double(target)).tint(treeGold)
                        .frame(maxHeight:.infinity).contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onChanged {d in
                            let n=Int((Double(target)*max(0,min(1,d.location.x/max(1,bar.size.width)))).rounded())
                            if code=="T09" {draft.values[2]=(n+a-1)/a}
                            else if code=="T37" {draft.values[1]=max(1,min(100000,(b/a)*a+min(a-1,n)))}
                            else {draft.values[2]=max(0,n-b)}
                        })
                }.frame(height:27)
                Text(String(current)+" / "+String(target)).monospacedDigit()
            }
        case "T30","T31","T33":
            if code=="T31" {siteMap}
            VStack {
                control(0)
                Image(systemName:"arrow.right").foregroundStyle(ice)
                control(1)
            }
        default:EmptyView()
        }
    }
    @ViewBuilder private var states:some View {
        if ["T43","T48","T55"].contains(code) {
            HStack(alignment:.top) {
            ForEach(0..<2,id:\.self){ i in
                let selected=(code=="T48" ? draft.toggle : draft.values[1]>=draft.values[0]) == (i==1)
                VStack {
                let prompt=code=="T48" ? tr("Ley"):(i==0 ? tr("Antes"):tr("Después"))
                if code=="T55" {
                    Picker(prompt,selection:$draft.names[i]){
                        Text("—").tag("")
                        ForEach(artChoices,id:\.self) {key in
                            Text(UniversalStory.imageNames[String(key.dropFirst(8))] ?? key).tag(key)
                        }
                        ForEach(s.extra.assets.filter(\.png)){a in Text(s.assetLabel(a)).tag(a.id)}
                    }
                    thumbnail(draft.names[i],180).contextMenu {
                        ForEach(artChoices,id:\.self){key in
                            Button(UniversalStory.imageNames[String(key.dropFirst(8))] ?? key){draft.names[i]=key}
                        }
                    }
                } else if code=="T48" {
                    let id=(ProjectTreeBlocks.shared.options["law"] ?? []).first{$0.1==draft.names[i]}?.0 ?? ""
                    Button {draft.toggle=i==1} label:{
                        TemplateNode(key:id,law:true,size:153).opacity(selected ? 1:0.6)
                    }.buttonStyle(.plain).accessibilityLabel(prompt)
                    Picker(prompt+" \(i+1)",selection:$draft.names[i]){
                        Text("—").tag("")
                        ForEach(ProjectTreeBlocks.shared.options["law"] ?? [],id:\.0){law in Text(law.1).tag(law.1)}
                    }
                } else {
                    Menu(prompt) {
                        ForEach(visuals,id:\.self){key in
                            Button(s.engine.assets[key]?.name ?? key){draft.names[i]=key}
                        }
                    }
                    thumbnail(draft.names[i],145).contextMenu {
                        ForEach(visuals,id:\.self){key in Button(caption(key)){draft.names[i]=key}}
                    }
                    if let asset=s.engine.assets[draft.names[i]] {Text(asset.name).font(.headline)}
                    else {SceneText(value:$draft.names[i],label:prompt,size:15)}
                }
                if code=="T48" {
                    Text(selected ? tr("Rama elegida"):tr("Bloqueada")).foregroundStyle(selected ? treeGold:ice)
                } else {Text(selected ? authorText("Estado activo","Active state"):prompt).font(.caption)}
                }.frame(maxWidth:.infinity).padding(9)
                    .overlay(Rectangle().stroke(selected ? treeGold:ice.opacity(0.26)))
            }
            }
        }
        if ["T52","T57"].contains(code) {
            if code=="T57" {
                Menu(tr("Usar las piezas de un modelo")) {
                    ForEach(assemblies,id:\.id){asset in
                        Button(asset.name+" · "+String(asset.parts.count)) {
                            draft.names[0]=asset.parts.indices.map{asset.id+"#"+String($0)}.joined(separator:", ")
                            draft.values[2]=0
                        }
                    }
                }
            }
            Menu(tr("Añadir modelo")) {
                ForEach(visuals,id:\.self){key in
                    Button(s.engine.assets[key]?.name ?? key){draft.names[0]+=(draft.names[0].isEmpty ? "":", ")+key}
                }
            }
            DisclosureGroup(tr("Editar lista")) {
                CanvasLine(authorText("Elementos separados por comas","Comma-separated items"),$draft.names[0])
            }
        }
        if code=="T33" {Toggle(authorText("Servicio activo impide desmontar","Active service prevents dismantling"),isOn:$draft.toggle)}

    }
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            Text(authorText("Ensayo local · Se guarda en el .frostmod. No modifica la partida ni se exporta.","Local rehearsal · Saved in the .frostmod. Does not change the game or export.")).foregroundStyle(amber)
            let previous=saved.filter{$0.code==code}
            if !previous.isEmpty {
                Menu(authorText("Recuperar ensayo","Load trial")) {
                    ForEach(previous){item in Button(item.title+" · "+item.id.uuidString.prefix(5)){draft=item}}
                }
            }
            HStack(alignment:.top,spacing:15) {
            if withBuilding {building}
            VStack(alignment:.leading,spacing:10) {
            SceneText(value:$draft.title,label:tr("Nombre"),size:20,bold:true).sceneRect("trialName")
            Picker(tr("Destino"),selection:$draft.target){
                if !targets.contains(where:{$0.0==draft.target}) {Text(authorText("Destino ausente","Missing target")).tag(draft.target)}
                ForEach(targets,id:\.0){t in Text(t.1+" · "+t.0.prefix(6)).tag(t.0)}
            }
            states
            if validValues {diagram}
            ForEach(draft.labels.indices,id:\.self){i in
                if i>=2 || !validValues || !["T30","T31","T33"].contains(code) {control(i)}
            }
            if validValues {
                if ["T48","T43"].contains(code),draft.names.contains("") {
                    Text(authorText("Elige dos estados distintos.","Choose two different states.")).foregroundStyle(ice)
                } else if code != "T55" {
                    Text(code=="T43" ? caption(draft.preview):draft.preview).font(.headline).foregroundStyle(treeGold).fixedSize(horizontal:false,vertical:true)
                }
            } else {Text(authorText("Revisa las cantidades.","Check the quantities.")).foregroundStyle(amber)}
            }.padding(16).frame(maxWidth:.infinity).background {
                if code=="T48" {ProfileImage(image:TemplateArt.texture("54cbcab8")).brightness(-0.18)}
                else if ["T43","T55"].contains(code) {GameSurface(texture:s.city.id,strength:0.35)}
                else {ink.opacity(0.7)}
            }
            }
            if !error.isEmpty {Text(error).foregroundStyle(amber)}
            HStack {
                Button(editing ? tr("Actualizar"):tr("Guardar")){store(false)}.buttonStyle(GameButton(primary:true))
                if editing {
                    Button(tr("Duplicar")){draft.id=UUID()}
                    Button(tr("Eliminar")){confirm=true}
                        .confirmationDialog(tr("Eliminar")+" · "+draft.title,isPresented:$confirm){Button(tr("Eliminar"),role:.destructive){store(true)}}
                }
            }
        }
    }
}
