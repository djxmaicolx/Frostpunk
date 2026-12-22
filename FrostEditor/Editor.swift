import SwiftUI

let ice = Color(red:0.76,green:0.86,blue:0.89)
let ink = Color(red:0.038,green:0.054,blue:0.066)
let panel = Color(red:0.075,green:0.096,blue:0.108)
let soft = Color.white.opacity(0.055)
let dim = Color(red:0.65,green:0.72,blue:0.79)
let amber = Color(red:1,green:0.74,blue:0.4)
let categoryIcons = ["Gente":"house","Recetas":"shippingbox","Recursos":"cube","Salud":"cross.case","Tecnología":"gearshape.2","Generador":"flame","Comida":"fork.knife","Público":"building.columns","Fe":"sun.max","Orden":"shield","Trabajo":"hammer"]
let materialIcons = ["hours":"clock","wood":"tree","coal":"flame","steel":"square.stack.3d.up","steam_cores":"gearshape","food_rations":"fork.knife","raw_food":"carrot"]
extension View {
    func card() -> some View {background(soft,in:RoundedRectangle(cornerRadius:3)).overlay(RoundedRectangle(cornerRadius:3).stroke(ice.opacity(0.22)))}
    func captionStyle()->some View {font(.system(size:11,weight:.semibold,design:.serif)).foregroundStyle(amber).tracking(1.2)}
}
struct Search:View {
    @Binding var text:String
    var prompt:String
    var body:some View {
        HStack {
            GameIcon(name:"magnifyingglass",size:15).foregroundStyle(dim)
            TextField(prompt,text:$text).textFieldStyle(.plain)
            if !text.isEmpty {Button {text=""} label:{ Image(systemName:"xmark.circle.fill") }.buttonStyle(.plain)}
        }.padding(9).background(ink,in:RoundedRectangle(cornerRadius:3))
    }
}
struct Entry:View {
    let title:String,icon:String,active:Bool
    var marked = false
    var action:()->Void
    var body:some View {
        Button(action:action){
            HStack(spacing:10){
                GameIcon(name:icon).frame(width:19).foregroundStyle(active ? amber : ice)
                Text(title).fontWeight(active ? .semibold:.regular).lineLimit(2).fixedSize(horizontal:false,vertical:true)
                Spacer(minLength:0)
                if marked {Circle().fill(amber).frame(width:6,height:6)}
            }.padding(.horizontal,14).padding(.vertical,10).foregroundStyle(active ? amber : Color.white).background { if active { GamePlate(color:amber,fill:amber.opacity(0.13)) } }.contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
struct NavBar:View {
    @ObservedObject var s:Studio
    @State private var hovered: SectionID?
    func tab(_ item:SectionID) -> some View {
        let active = s.section == item
        let highlighted = hovered == item || active
        return Button {
            if item == .editor && s.activeObject?.buildingID != nil { s.returnToBuilding() }
            else { s.section = item }
        } label: {
            VStack(spacing:6) {
                GameIcon(name:item.icon,size:23)
                Text(item.rawValue.uppercased())
                    .font(.custom("Georgia-Bold",size:11)).tracking(0.15)
                    .lineLimit(1).minimumScaleFactor(0.79)
            }
            .padding(.horizontal,6)
            .frame(minWidth:item == .editor ? 132 : item == .research ? 108 : item == .land ? 94 : item == .library ? 80 : 54,maxWidth:188)
            .frame(height:65)
            .foregroundStyle(active ? amber : highlighted ? Color.white : ice)
            .background {
                if highlighted {
                    LinearGradient(colors:[.clear,(active ? amber:ice).opacity(0.19)],startPoint:.top,endPoint:.bottom)
                }
            }
            .overlay(alignment:.bottom) {
                if active { GameRule().frame(maxWidth:112).offset(y:5) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { hovered = item } else if hovered == item { hovered = nil }
        }
        .accessibilityAddTraits(active ? .isSelected : [])
    }
    var body:some View {
        HStack(spacing:1){
            ForEach(SectionID.allCases,id:\.self){ item in tab(item) }
            Divider().frame(height:30).padding(.horizontal,7)
            Button {s.originalSheet=s.currentOriginal ?? OriginalRequest(id:"")} label:{
                Image(systemName:"point.3.connected.trianglepath.dotted").font(.title2).frame(width:34,height:44)
            }.buttonStyle(.plain).foregroundStyle(ice).keyboardShortcut("i",modifiers:[.command,.shift])
                .accessibilityLabel("Comportamiento original").help("Comportamiento original e inventario · ⇧⌘I")
            Button {
                if !s.trial.active {s.beginTrial()}
                s.section = .map
            } label:{
                HStack(spacing:6) {GameIcon(name:"play.fill",size:14);Text(s.trial.active ? "Ciudad":"Probar")}
            }.buttonStyle(GameButton(primary:true)).fixedSize().help("Ciudad de prueba en Mapa · sesión temporal del editor")
        }.padding(.horizontal,12).frame(maxWidth:.infinity).frame(height:71)
            .background(GameSurface(texture:"ice",strength:0.80))
    }
}
struct ProjectStatus:View {
    @ObservedObject var s:Studio
    var body:some View {
        VStack(alignment:.leading,spacing:4) {
            HStack {
                Text(s.active).bold()
                Text(s.changeSummary)
                Spacer()
                Text(s.profileLabel)
            }.foregroundStyle(dim).lineLimit(1)
            if !s.report.isEmpty {
                HStack {
                    Text(s.report).lineLimit(3).textSelection(.enabled).foregroundStyle(ice).help(s.report)
                    if s.report.contains("\n") { Button("Ver informe") { _ = dialog("Validación y exportación",s.report) } }
                }
            }
        }.font(.caption).padding(.horizontal,18).padding(.bottom,6)
    }
}
struct Actions:View {
    @ObservedObject var s:Studio
    var body:some View {
        HStack(spacing:11){
            Button { s.open() } label:{Label("Abrir",systemImage:"folder")}.keyboardShortcut("o")
            Button { s.save() } label:{Label("Guardar",systemImage:"square.and.arrow.down")}.keyboardShortcut("s").disabled(s.mapTab && !s.maps.now.hasContent && s.extra == Extras() && s.workURL==nil)
            Divider().frame(height:18)
            Button {s.undo()} label:{Image(systemName:"arrow.uturn.backward")}.help("Deshacer").disabled(s.editingScene ? (s.mapTab && s.painting ? s.extra.brushes.isEmpty:s.scenePast.isEmpty):s.projects.past.isEmpty)
            Button {s.undo(true)} label:{Image(systemName:"arrow.uturn.forward")}.help("Rehacer").disabled(s.editingScene ? (s.mapTab && s.painting ? s.redoBrush.isEmpty:s.sceneFuture.isEmpty):s.projects.future.isEmpty)
        }.buttonStyle(.borderless)
    }
}
struct SettingsForm:View {
    @ObservedObject var s:Studio
    var action:String
    @Environment(\.dismiss) var dismiss
    @State var name = ""
    @State var version = "1.0.0"
    @State var deps = ""
    @State var error = ""
    var body:some View {
        VStack(alignment:.leading,spacing:16){
            Text(action).font(.title2.bold())
            Text("Nombre de la carpeta").bold()
            TextField("mi_mod",text:$name)
            Text("Letras minúsculas sin acentos, números y guion bajo. Empieza con una letra.").foregroundStyle(dim)
            Text("Versión").bold()
            TextField("1.0.0",text:$version)
            DisclosureGroup("Dependencias opcionales"){
                TextField("madera@1.0.0, acero@2.0.0",text:$deps)
                Text("Indica la versión mínima de cada mod necesario.").foregroundStyle(dim)
            }
            if !error.isEmpty {Text(error).foregroundStyle(amber)}
            HStack {Spacer(); Button("Cancelar"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("Aceptar"){
                    do {try s.configure(action,name,version,deps);dismiss()}catch{self.error = error.localizedDescription}
                }.keyboardShortcut(.defaultAction)
            }
        }.textFieldStyle(.roundedBorder).padding(25).frame(width:420)
        .onAppear { if action=="Editar mod"{name=s.active; version=s.mod.version; deps=s.mod.dependencies.map{$0.id+"@"+$0.version.dropFirst(2)}.joined(separator:", ")} }
    }
}
struct CatalogPane:View {
    @ObservedObject var s:Studio
    var types:[BuildingType] {
        s.extra.definitions.filter { type in
            !s.recipes && (type.base.isEmpty || s.category=="Todas las categorías" || s.items[type.base]?.category == s.category)
                && (s.query.isEmpty || type.title.localizedStandardContains(s.query) || type.id == s.typeSelection)
        }
    }
    var filtered:[String] {
        s.items.filter{ _,o in o.visible && s.recipes==(o.category=="Recetas") &&
            (s.recipes || s.category=="Todas las categorías" || s.category==o.category) &&
            (s.query.isEmpty || o.name.localizedStandardContains(s.query) || o.fields.contains{$0.title.localizedStandardContains(s.query)}) }
        .sorted{$0.value.name.localizedStandardCompare($1.value.name) == .orderedAscending}.map{$0.key}
    }
    var body:some View {
        let ids = filtered
        VStack(alignment:.leading,spacing:13){
            HStack {
                Text("Catálogo").font(.custom("Georgia",size:23))
                Spacer()
                Button("Inventario"){s.originalSheet=s.currentOriginal ?? OriginalRequest(id:"")}
            }
            Button {
                s.createBuilding()
            } label: { Label("Crear edificio",systemImage:"plus").frame(maxWidth:.infinity) }
            .buttonStyle(GameButton(primary:true)).disabled(s.busy || s.extra.definitions.count>=16)
            Picker("",selection:$s.recipes){Text("Edificios").tag(false); Text("Recetas").tag(true)}.pickerStyle(.segmented).labelsHidden()
            Search(text:$s.query,prompt:"Buscar por nombre o recurso")
            if !s.recipes {
                Picker("",selection:$s.category){
                    Text("Todas las categorías").tag("Todas las categorías")
                    ForEach(Set(s.items.values.filter{$0.visible && $0.category != "Recetas"}.map{$0.category}).sorted(),id:\.self){Text($0).tag($0)}
                }.labelsHidden().frame(maxWidth:.infinity)
            }
            Divider()
            ScrollViewReader{ reader in
                ScrollView {
                    VStack(spacing:2) {
                        if !s.recipes {
                            ForEach(types) { type in
                                Entry(title:(type.title.isEmpty ? "Sin nombre" : type.title)+" · Nuevo",icon:"building.2",active:s.typeSelection==type.id,marked:true) { s.openType(type) }.id(type.id)
                            }
                        }
                        if ids.isEmpty && types.isEmpty {Text("Sin resultados").foregroundStyle(dim).padding()}
                        ForEach(ids,id:\.self){ id in
                            let item = s.items[id]!
                            Entry(title:item.name,icon:categoryIcons[item.category] ?? "building.2",active:s.picked==id && s.currentType==nil,marked:item.fields.contains{s.mod.changes[$0.key(id)] != nil}){s.removedType=nil;s.selected=nil;s.typeSelection=nil;s.picked=id}.id(id)
                        }
                    }
                }.onChange(of:ids + types.map(\.id),initial:true){_,values in
                    if let type=s.currentType, values.contains(type.id) {
                        reader.scrollTo(type.id)
                    } else if !ids.contains(s.picked) || s.currentType != nil {
                        s.typeSelection=nil
                        s.selected=nil
                        if let first=ids.first { s.picked=first }
                        else if let type=types.first { s.picked=type.base; s.typeSelection=type.id }
                    }
                    DispatchQueue.main.async {reader.scrollTo(s.currentType?.id ?? s.picked,anchor:.center)}
                }.onChange(of:s.currentType?.id ?? s.picked){_,id in reader.scrollTo(id)}
            }
        }.padding(.horizontal,16).padding(.top,21).frame(width:276).background(GameSurface())
    }
}
struct PropertyLine:View {
    @ObservedObject var s:Studio
    let field:Field
    @FocusState private var numberFocused:Bool
    @State var editing=false
    @State var input=""
    @State var message=""
    var body:some View {
        let key = field.key(s.picked)
        let change = s.mod.changes[key]
        let current = number(change?.after ?? field.base)
        HStack(spacing:12){
            GameIcon(name:field.resource,size:19,fallback:materialIcons[field.resource] ?? "cube").foregroundStyle(ice).frame(width:22)
            Text(field.title).font(.system(size:14,weight:.medium))
            Spacer()
            Text(number(field.base)).foregroundStyle(dim).frame(width:93)
            Image(systemName:"arrow.right").foregroundStyle(dim).font(.caption)
            Button { input=current;message="";editing=true } label:{
                HStack { Text(current).foregroundStyle(change==nil ? .white:amber);Spacer();Image(systemName:"pencil").foregroundStyle(dim) }
                .padding(.horizontal,10).frame(width:117,height:32).background(ink,in:RoundedRectangle(cornerRadius:7)).contentShape(Rectangle())
            }.buttonStyle(.plain).help("Editar "+field.title)
            .popover(isPresented:$editing){
                VStack(alignment:.leading,spacing:13) {
                    Text(field.title).font(.headline)
                    Text("Original   "+number(field.base)).foregroundStyle(dim)
                    TextField("Valor",text:$input).textFieldStyle(.roundedBorder).focused($numberFocused).onAppear {numberFocused=true}.onSubmit{apply()}
                    if !message.isEmpty {Text(message).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)}
                    HStack { Button("Cancelar"){editing=false};Spacer();Button("Aplicar"){apply()}.buttonStyle(.borderedProminent) }
                }.padding(18).frame(width:270)
            }
            Button { do{try s.edit(s.picked,field,field.base)}catch{inform(error)} } label:{Image(systemName:"arrow.counterclockwise")}.buttonStyle(.plain).disabled(change==nil).opacity(change==nil ? 0.18:1).help("Restaurar original").frame(width:20)
        }.monospacedDigit().padding(.horizontal,17).frame(height:57)
    }
    func apply(){
        do {try s.edit(s.picked,field,field.parse(input));editing=false}
        catch{message=error.localizedDescription}
    }
}
struct Editor:View {
    @ObservedObject var s:Studio
    @State private var action = ""
    var body:some View {
        HStack(spacing:0){
            CatalogPane(s:s)
            VStack(spacing:0){
                HStack(spacing:16){
                    Menu {
                        Button("Nuevo proyecto…"){action="Nuevo proyecto"}.keyboardShortcut("n")
                        Button("Guardar como…"){s.save(copy:true)}.keyboardShortcut("s",modifiers:[.command,.shift])
                        Divider()
                        ForEach(s.project.mods.keys.sorted(),id:\.self){id in Button((s.active==id ? "✓  ":"")+id){s.active=id;s.resolveActive()} }
                        Divider()
                        Button("Editar mod…"){action="Editar mod"}
                        Button("Añadir mod…"){action="Añadir mod"}
                        Button("Retirar mod…"){s.removeMod()}.disabled(s.project.mods.count==1)
                    } label:{Label(s.active+(s.dirty ? "  •":""),systemImage:"shippingbox").lineLimit(1)}
                    .fixedSize(horizontal:false,vertical:true).frame(maxWidth:200).help("Proyecto y mods")
                    Spacer()
                    if s.extra.behaviors != nil {
                        Button("Lógica del mod") { s.beginLogic(global:true) }
                    }
                    Actions(s:s)
                    Button {s.cook(.zip)} label:{Label("Exportar ZIP",systemImage:"square.and.arrow.up")}.buttonStyle(GameButton(primary:true)).disabled(s.busy)
                }.padding(.horizontal,24).frame(height:60)
                ProjectStatus(s:s)
                Divider()
                ScrollView {
                    VStack(alignment:.leading,spacing:22){
                        if CatalogPane(s:s).filtered.isEmpty && s.currentType == nil {
                            ContentUnavailableView("Sin resultados",systemImage:"magnifyingglass",description:Text("Cambia la búsqueda o la categoría."))
                        } else if s.currentType?.base == "" {
                            BuildingCard(s:s).id(s.typeSelection)
                        } else if s.items[s.picked] != nil { inspector }
                        Divider()
                        HStack{
                            Text("Cambios de catálogo de este mod").font(.title3.bold())
                            Text(String(s.mod.changes.count)).foregroundStyle(amber)
                            Spacer()
                            Button("Editar mod…"){ action="Editar mod" }.buttonStyle(.link)
                        }
                        if s.mod.changes.isEmpty {
                            Label("Pulsa el lápiz de un valor para cambiarlo. Aquí podrás revisar los cambios antes de exportar.",systemImage:"pencil.circle").foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
                        } else {
                            ForEach(s.mod.changes.keys.sorted(),id:\.self){key in
                                let id=String(key.prefix(32))
                                if let o=s.items[id],let f=o.fields.first(where:{$0.key(id)==key}),let v=s.mod.changes[key] {
                                    Button {s.selectItem(id)} label:{
                                        HStack {
                                            Text(o.name).bold()
                                            Text((groups[f.group] ?? "")+" · "+f.title).foregroundStyle(dim)
                                            Spacer()
                                            Text(number(v.before)+" → "+number(v.after)).foregroundStyle(amber)
                                            Image(systemName:"chevron.right").foregroundStyle(dim)
                                        }.contentShape(Rectangle())
                                    }.buttonStyle(.plain)
                                }
                            }
                        }
                    }.frame(maxWidth:880,alignment:.leading).padding(32).frame(maxWidth:.infinity)
                }
                .id(s.currentType?.id ?? s.picked)
                Divider()
                HStack {
                    Button {action="Nuevo proyecto"} label:{Label("Nuevo proyecto",systemImage:"plus")}.buttonStyle(.borderless)
                    Spacer()
                    Text(s.dirty ? "Cambios sin guardar":s.workURL?.lastPathComponent ?? s.projectURL?.lastPathComponent ?? "Proyecto nuevo").lineLimit(1)
                    Spacer();Text("v"+s.mod.version)
                }.font(.callout).foregroundStyle(dim).padding(.horizontal,24).frame(height:39)
            }
        }.sheet(isPresented:Binding(get:{!action.isEmpty},set:{if !$0 {action=""}})){SettingsForm(s:s,action:action)}
    }
    @ViewBuilder var inspector:some View {
        let o=s.items[s.picked]!
        HStack(spacing:16){
            GameIcon(name:categoryIcons[o.category] ?? "building.2",size:29).foregroundStyle(ice).frame(width:56,height:56).background(ice.opacity(0.12),in:Circle())
            VStack(alignment:.leading,spacing:4){
                Text(o.category.uppercased()+" · "+s.active+" · "+o.name).captionStyle()
                Text(s.currentType?.title ?? s.cardObject?.name ?? o.name).font(.custom("Georgia",size:27))
            }
        }
        if !s.recipes, s.engine.buildings[s.picked] != nil { BuildingCard(s:s).id(s.currentType?.id ?? s.picked) }
        if s.recipes { OriginalGraph(root:s.picked,engine:s.engine).id(s.picked) }
        if s.currentType == nil && s.cardObject == nil {
        ForEach(["construction","consumption","production","capacity","gathering","upkeep"],id:\.self){group in
            let fields = o.fields.filter{$0.group==group}.sorted{$0.resource=="hours" && $1.resource != "hours" ? false : ($1.resource=="hours" && $0.resource != "hours") }
            if !fields.isEmpty {
                VStack(spacing:0){
                    HStack(spacing:12){
                        Text(groups[group]! + (["upkeep","gathering"].contains(group) ? " por hora" : ["consumption","production"].contains(group) ? " por ciclo":"")).font(.headline)
                        Spacer()
                        Text("ORIGINAL").captionStyle().frame(width:93)
                        Color.clear.frame(width:12,height:1)
                        Text("EN EL MOD").captionStyle().frame(width:117)
                        Color.clear.frame(width:20,height:1)
                    }.padding(.horizontal,17).frame(height:44).background(soft)
                    ForEach(fields.indices,id:\.self){i in
                        Divider()
                        PropertyLine(s:s,field:fields[i]).id(fields[i].key(s.picked))
                    }
                }.clipShape(RoundedRectangle(cornerRadius:3)).card()
            }
        }
        }
    }
}

struct Workspace:View {
    @ObservedObject var s:Studio
    let art:GameInterface
    var body:some View {
        VStack(spacing:0){
            NavBar(s:s).disabled(s.busy)
            Divider()
            switch s.section {
            case .workshop:Workshop(s:s).disabled(s.busy)
            case .editor:
                if s.editingLogic { BehaviorPane(s:s).disabled(s.busy) }
                else { Editor(s:s).disabled(s.busy) }
            case .map:MapScreen(s:s).disabled(s.busy).overlay { if s.busy { ProgressView("Abriendo mapa…").padding().background(panel) } }
            case .library:Library(s:s)
            case .menu,.laws,.research,.events,.land:TreePane(s:s).disabled(s.busy)
            }
        }.frame(minWidth:1030,minHeight:625).background(GameSurface(texture:"ice",strength:0.34)).environment(\.gameArt,art).preferredColorScheme(.dark).tint(ice)
            .sheet(item:$s.originalSheet) { request in
                OriginalBrowser(s:s,parts:request.parts,recipient:request.recipient,selected:request.id).environment(\.gameArt,art).preferredColorScheme(.dark)
            }
    }
}
