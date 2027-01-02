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
            TextField(tr(prompt),text:$text).textFieldStyle(.plain)
            if !text.isEmpty {Button {text=""} label:{ Image(systemName:"xmark.circle.fill") }.buttonStyle(.plain)}
        }.padding(9).background(ink,in:RoundedRectangle(cornerRadius:3))
    }
}
struct Entry:View {
    let title:String,icon:String,active:Bool
    var marked = false
    var verbatim = false
    var action:()->Void
    var body:some View {
        Button(action:action){
            HStack(spacing:10){
                GameIcon(name:icon).frame(width:19).foregroundStyle(active ? amber : ice)
                Text(verbatim ? title : tr(title)).fontWeight(active ? .semibold:.regular).lineLimit(2).fixedSize(horizontal:false,vertical:true)
                Spacer(minLength:0)
                if marked {Circle().fill(amber).frame(width:6,height:6)}
            }.padding(.horizontal,14).padding(.vertical,10).foregroundStyle(active ? amber : Color.white).background { if active { GamePlate(color:amber,fill:amber.opacity(0.13)) } }.contentShape(Rectangle())
        }.buttonStyle(.plain)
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
                Text(tr(s.profileLabel))
            }.foregroundStyle(dim).lineLimit(1)
            if !s.report.isEmpty {
                HStack {
                    Text(tr(s.report)).lineLimit(3).textSelection(.enabled).foregroundStyle(ice).help(tr(s.report))
                    if s.report.contains("\n") { Button(tr("Ver informe")) { _ = dialog("Validación y exportación",s.report) } }
                }
            }
        }.font(.caption).padding(.horizontal,18).padding(.bottom,6)
    }
}
struct Actions:View {
    @ObservedObject var s:Studio
    var body:some View {
        HStack(spacing:11){
            Button { s.open() } label:{Label(tr("Abrir"),systemImage:"folder")}.keyboardShortcut("o")
            Button { s.save() } label:{Label(tr("Guardar"),systemImage:"square.and.arrow.down")}.keyboardShortcut("s").disabled(s.mapTab && !s.maps.now.hasContent && s.extra == Extras() && s.workURL==nil)
            Divider().frame(height:18)
            Button {s.undo()} label:{Image(systemName:"arrow.uturn.backward")}.help(tr("Deshacer")).disabled(s.editingScene ? (s.mapTab && s.painting ? s.extra.brushes.isEmpty:s.scenePast.isEmpty):s.projects.past.isEmpty)
            Button {s.undo(true)} label:{Image(systemName:"arrow.uturn.forward")}.help(tr("Rehacer")).disabled(s.editingScene ? (s.mapTab && s.painting ? s.redoBrush.isEmpty:s.sceneFuture.isEmpty):s.projects.future.isEmpty)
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
        if action == "Nuevo proyecto" { NewModForm(s:s) }
        else { modForm }
    }
    private var modForm:some View {
        VStack(alignment:.leading,spacing:16){
            Text(tr(action)).font(.title2.bold())
            Text(tr("Nombre de la carpeta")).bold()
            TextField(tr("mi_mod"),text:$name)
            Text(tr("Letras minúsculas sin acentos, números y guion bajo. Empieza con una letra.")).foregroundStyle(dim)
            Text(tr("Versión")).bold()
            TextField("1.0.0",text:$version)
            DisclosureGroup(tr("Dependencias opcionales")){
                TextField(tr("madera@1.0.0, acero@2.0.0"),text:$deps)
                Text(tr("Indica la versión mínima de cada mod necesario.")).foregroundStyle(dim)
            }
            if !error.isEmpty {Text(tr(error)).foregroundStyle(amber)}
            HStack {Spacer(); Button(tr("Cancelar")){dismiss()}.keyboardShortcut(.cancelAction)
                Button(tr("Aceptar")){
                    do {
                        try s.configure(action,name,version,deps)
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }.keyboardShortcut(.defaultAction)
            }
        }.textFieldStyle(.roundedBorder).padding(25).frame(width:420)
        .onAppear { if action=="Editar mod"{name=s.active; version=s.mod.version; deps=s.mod.dependencies.map{$0.id+"@"+$0.version.dropFirst(2)}.joined(separator:", ")} }
    }
}
// Preserve game order and link by GUID. Variants can repeat recipes and names.
private enum CatalogRecipes {
    static let byBuilding:[String:[String]] = {
        var result=[String:[String]]()
        for key in PlayerCard.plans.keys.sorted() {
            let building=String(key.prefix(32))
            for recipe in PlayerCard.plans[key]?.recipes ?? [] where result[building]?.contains(recipe) != true {
                result[building,default:[]].append(recipe)
            }
        }
        return result
    }()
    static let owners:[String:[String]] = {
        var result=[String:[String]]()
        for building in byBuilding.keys.sorted() {
            for recipe in byBuilding[building] ?? [] {result[recipe,default:[]].append(building)}
        }
        return result
    }()
}

extension Studio {
    func recipeIDs(_ building:String) -> [String] {
        (CatalogRecipes.byBuilding[building] ?? []).filter { items[$0]?.visible == true && items[$0]?.category == "Recetas" }
    }
    func recipeOwner(_ id:String) -> String? {
        guard items[id]?.category == "Recetas",let owners=CatalogRecipes.owners[id] else {return nil}
        if owners.contains(picked),engine.buildings[picked] != nil {return picked}
        return owners.first {engine.buildings[$0] != nil}
    }
    func matchesCatalog(_ id:String) -> Bool {
        guard let item=items[id] else {return false}
        return query.isEmpty || item.name.localizedStandardContains(query) || tr(item.name).localizedStandardContains(query)
            || item.fields.contains {$0.title.localizedStandardContains(query) || tr($0.title).localizedStandardContains(query)}
    }
    func hasCatalogChange(_ id:String) -> Bool {
        items[id]?.fields.contains {mod.changes[$0.key(id)] != nil} == true
    }
    func matchingRecipe(_ building:String) -> String? {
        guard !query.isEmpty else {return nil}
        let ids=recipeIDs(building)
        if let recipe=ids.first(where:{items[$0]?.name.localizedStandardContains(query) == true}) {return recipe}
        return ids.first(where:matchesCatalog)
    }
}

struct CatalogPane:View {
    @ObservedObject var s:Studio
    var types:[BuildingType] {
        s.extra.definitions.filter { type in
            (type.base.isEmpty || s.category=="Todas las categorías" || s.items[type.base]?.category == s.category)
                && (s.query.isEmpty || type.title.localizedStandardContains(s.query) || type.id == s.typeSelection)
        }
    }
    var filtered:[String] {
        s.items.filter{ id,o in o.visible && (o.category != "Recetas" || s.recipeOwner(id)==nil) &&
            (s.category=="Todas las categorías" || s.category==o.category) &&
            (s.matchesCatalog(id) || s.matchingRecipe(id) != nil) }
        .sorted{$0.value.name.localizedStandardCompare($1.value.name) == .orderedAscending}.map{$0.key}
    }
    private func pick(_ id:String) {
        s.removedType=nil
        s.selected=nil
        s.typeSelection=nil
        s.picked=id
        s.focusedRecipe=s.matchingRecipe(id)
    }
    private func row(_ id:String) -> some View {
        let item=s.items[id]!
        let changed=s.hasCatalogChange(id) || s.recipeIDs(id).contains(where:s.hasCatalogChange)
        let detail=s.matchesCatalog(id) ? nil : s.matchingRecipe(id).flatMap{s.items[$0]?.name}
        return Entry(title:item.name+(detail.map{" · "+$0} ?? ""),icon:categoryIcons[item.category] ?? "building.2",
                     active:s.picked==id && s.currentType==nil,marked:changed) {pick(id)}.id(id)
    }
    var body:some View {
        let ids = filtered
        let buildings=ids.filter {s.items[$0]?.category != "Recetas"}
        let other=ids.filter {s.items[$0]?.category == "Recetas"}
        VStack(alignment:.leading,spacing:13){
            HStack {
                Text(tr("Catálogo")).font(.custom("Georgia",size:23))
                Spacer()
                Button(tr("Inventario")){s.originalSheet=s.currentOriginal ?? OriginalRequest(id:"")}
            }
            Button {
                s.createBuilding()
            } label: { Label(tr("Crear edificio"),systemImage:"plus").frame(maxWidth:.infinity) }
            .buttonStyle(GameButton(primary:true)).disabled(s.busy)
            Search(text:$s.query,prompt:"Edificio, receta o recurso")
            Picker(tr("Categoría"),selection:$s.category){
                Text(tr("Todas las categorías")).tag("Todas las categorías")
                ForEach(Set(s.items.values.filter{$0.visible && $0.category != "Recetas"}.map{$0.category}).sorted(),id:\.self){Text(tr($0)).tag($0)}
            }.labelsHidden().frame(maxWidth:.infinity)
            Divider()
            ScrollViewReader{ reader in
                ScrollView {
                    VStack(alignment:.leading,spacing:2) {
                        if !types.isEmpty {
                            Text(tr("MIS EDIFICIOS")).captionStyle().padding(.vertical,7)
                            ForEach(types) { type in
                                HStack(spacing:4) {
                                    Entry(title:s.typeLabel(type),icon:"building.2",active:s.typeSelection==type.id,verbatim:true) { s.openType(type) }
                                    EraseTypeButton(s:s,type:type,compact:true)
                                }.id(type.id)
                            }
                        }
                        if ids.isEmpty && types.isEmpty {Text(tr("Sin resultados")).foregroundStyle(dim).padding()}
                        if !buildings.isEmpty {
                            Text(tr("ORIGINALES")).captionStyle().padding(.vertical,7)
                            ForEach(buildings,id:\.self) {id in row(id)}
                        }
                        if !other.isEmpty {
                            Text(tr("OTRAS RECETAS")).captionStyle().padding(.vertical,7)
                                .help(tr("Sin un edificio asociado en el catálogo visible"))
                            ForEach(other,id:\.self) {id in row(id)}
                        }
                    }
                }.onChange(of:ids + types.map(\.id),initial:true){_,values in
                    if let type=s.currentType, values.contains(type.id) {
                        reader.scrollTo(type.id)
                    } else if !ids.contains(s.picked) || s.currentType != nil {
                        if let first=buildings.first ?? other.first {
                            let erased=s.removedType
                            pick(first)
                            s.removedType=erased
                        }
                        else if let type=types.first { s.selected=nil; s.picked=type.base; s.typeSelection=type.id }
                        else { s.typeSelection=nil; s.selected=nil }
                    }
                    DispatchQueue.main.async {reader.scrollTo(s.currentType?.id ?? s.picked,anchor:.center)}
                }.onChange(of:s.query){_,query in
                    if !query.isEmpty,s.currentType==nil {s.focusedRecipe=s.matchingRecipe(s.picked)}
                }.onChange(of:s.currentType?.id ?? s.picked){_,id in reader.scrollTo(id)}
            }
        }.padding(.horizontal,16).padding(.top,21).frame(width:276).background(GameSurface())
    }
}
struct PropertyLine:View {
    @ObservedObject var s:Studio
    let target:String
    let field:Field
    @FocusState private var numberFocused:Bool
    @State var editing=false
    @State var input=""
    @State var message=""
    var body:some View {
        let key = field.key(target)
        let change = s.mod.changes[key]
        let current = number(change?.after ?? field.base)
        HStack(spacing:12){
            GameIcon(name:field.resource,size:19,fallback:materialIcons[field.resource] ?? "cube").foregroundStyle(ice).frame(width:22)
            Text(tr(field.title)).font(.system(size:14,weight:.medium))
            Spacer()
            Text(tr(number(field.base))).foregroundStyle(dim).frame(width:93)
            Image(systemName:"arrow.right").foregroundStyle(dim).font(.caption)
            Button { input=current;message="";editing=true } label:{
                HStack { Text(tr(current)).foregroundStyle(change==nil ? .white:amber);Spacer();Image(systemName:"pencil").foregroundStyle(dim) }
                .padding(.horizontal,10).frame(width:117,height:32).background(ink,in:RoundedRectangle(cornerRadius:7)).contentShape(Rectangle())
            }.buttonStyle(.plain).help(tr("Editar "+field.title))
            .popover(isPresented:$editing){
                VStack(alignment:.leading,spacing:13) {
                    Text(tr(field.title)).font(.headline)
                    Text(tr("Original   "+number(field.base))).foregroundStyle(dim)
                    TextField(tr("Valor"),text:$input).textFieldStyle(.roundedBorder).focused($numberFocused).onAppear {numberFocused=true}.onSubmit{apply()}
                    if !message.isEmpty {Text(tr(message)).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)}
                    HStack { Button(tr("Cancelar")){editing=false};Spacer();Button(tr("Aplicar")){apply()}.buttonStyle(.borderedProminent) }
                }.padding(18).frame(width:270)
            }
            Button { do{try s.edit(target,field,field.base)}catch{inform(error)} } label:{Image(systemName:"arrow.counterclockwise")}.buttonStyle(.plain).disabled(change==nil).opacity(change==nil ? 0.18:1).help(tr("Restaurar original")).frame(width:20)
        }.monospacedDigit().padding(.horizontal,17).frame(height:57)
    }
    func apply(){
        do {try s.edit(target,field,field.parse(input));editing=false}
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
                        Button(tr("Nuevo proyecto…")){action="Nuevo proyecto"}.keyboardShortcut("n")
                        Button(tr("Guardar como…")){s.save(copy:true)}.keyboardShortcut("s",modifiers:[.command,.shift])
                        Divider()
                        ForEach(s.project.mods.keys.sorted(),id:\.self){id in Button(tr((s.active==id ? "✓  ":"")+id)){s.active=id;s.resolveActive()} }
                        Divider()
                        if s.extra.behaviors != nil {
                            Button(tr("Lógica del mod…")) { s.beginLogic(global:true) }
                        }
                        Button(tr("Editar mod…")){action="Editar mod"}
                        Button(tr("Añadir mod…")){action="Añadir mod"}
                        Button(tr("Retirar mod…")){s.removeMod()}.disabled(s.project.mods.count==1)
                    } label:{Label(tr(s.active+(s.dirty ? "  •":"")),systemImage:"shippingbox").lineLimit(1)}
                    .fixedSize(horizontal:false,vertical:true).frame(maxWidth:200).help(tr("Proyecto y mods"))
                    Spacer()
                    Actions(s:s).fixedSize()
                    Button {s.cook(.zip)} label:{Label(tr(s.campaignExport),systemImage:"square.and.arrow.up")}.buttonStyle(GameButton(primary:true)).disabled(s.busy)
                }.padding(.horizontal,24).frame(height:60)
                ProjectStatus(s:s)
                Divider()
                ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment:.leading,spacing:22){
                        if CatalogPane(s:s).filtered.isEmpty && s.currentType == nil {
                            ContentUnavailableView(tr("Sin resultados"),systemImage:"magnifyingglass",description:Text(tr("Cambia la búsqueda o la categoría.")))
                        } else if s.currentType?.base == "" {
                            BuildingCard(s:s).id(s.typeSelection)
                        } else if s.items[s.picked] != nil { inspector }
                        Divider()
                        HStack{
                            Text(tr("Cambios de catálogo de este mod")).font(.title3.bold())
                            Text(String(s.mod.changes.count)).foregroundStyle(amber)
                            Spacer()
                            Button(tr("Editar mod…")){ action="Editar mod" }.buttonStyle(.link)
                        }
                        if s.mod.changes.isEmpty {
                            Label(tr("Pulsa el lápiz de un valor para cambiarlo. Aquí podrás revisar los cambios antes de exportar."),systemImage:"pencil.circle").foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
                        } else {
                            ForEach(s.mod.changes.keys.sorted(),id:\.self){key in
                                let id=String(key.prefix(32))
                                if let o=s.items[id],let f=o.fields.first(where:{$0.key(id)==key}),let v=s.mod.changes[key] {
                                    Button {
                                        s.selected=nil
                                        s.selectItem(id)
                                        let target=s.focusedRecipe == nil ? key : "production"
                                        DispatchQueue.main.async {reader.scrollTo(target,anchor:.center)}
                                    } label:{
                                        HStack {
                                            Text(tr((s.recipeOwner(id).flatMap{s.items[$0]?.name}.map{$0+" · "} ?? "")+o.name)).bold()
                                            Text(tr((groups[f.group] ?? "")+" · "+f.title)).foregroundStyle(dim)
                                            Spacer()
                                            Text(tr(number(v.before)+" → "+number(v.after))).foregroundStyle(amber)
                                            Image(systemName:"chevron.right").foregroundStyle(dim)
                                        }.contentShape(Rectangle())
                                    }.buttonStyle(.plain)
                                }
                            }
                        }
                    }.frame(maxWidth:880,alignment:.leading).padding(32).frame(maxWidth:.infinity)
                }
                .id(s.currentType?.id ?? s.picked)
                }
                Divider()
                HStack {
                    Button {action="Nuevo proyecto"} label:{Label(tr("Nuevo proyecto"),systemImage:"plus")}.buttonStyle(.borderless)
                    Spacer()
                    Text(tr(s.dirty ? "Cambios sin guardar":s.workURL?.lastPathComponent ?? s.projectURL?.lastPathComponent ?? "Proyecto nuevo")).lineLimit(1)
                    Spacer();Text(tr("v"+s.mod.version))
                }.font(.callout).foregroundStyle(dim).padding(.horizontal,24).frame(height:39)
            }
        }.sheet(isPresented:Binding(get:{!action.isEmpty},set:{if !$0 {action=""}})){SettingsForm(s:s,action:action)}
    }
    @ViewBuilder var inspector:some View {
        let o=s.items[s.picked]!
        let original=s.currentType == nil && s.cardObject == nil
        let recipes=s.recipeIDs(s.picked)
        HStack(spacing:16){
            GameIcon(name:categoryIcons[o.category] ?? "building.2",size:29).foregroundStyle(ice).frame(width:56,height:56).background(ice.opacity(0.12),in:Circle())
            VStack(alignment:.leading,spacing:4){
                Text(tr(o.category.uppercased()+" · "+s.active+" · "+o.name)).captionStyle()
                Text(s.currentType?.title ?? s.cardObject?.name ?? tr(o.name)).font(.custom("Georgia",size:27))
            }
            if original && !o.fields.isEmpty {
                Spacer()
                Button {s.openCatalogBlocks(s.picked)} label:{
                    Label(tr("Programar con bloques"),systemImage:"puzzlepiece.extension")
                }.buttonStyle(GameButton(primary:true)).fixedSize()
            }
        }
        if original && !recipes.isEmpty {
            CatalogProduction(s:s,ids:recipes).id("production")
        }
        if s.engine.buildings[s.picked] != nil { BuildingCard(s:s).id(s.currentType?.id ?? s.picked) }
        if o.category == "Recetas" {
            Text(tr("Esta receta no tiene un edificio asociado en el catálogo visible.")).foregroundStyle(dim)
            OriginalGraph(root:s.picked,engine:s.engine).id(s.picked)
        }
        if original && s.engine.buildings[s.picked] == nil {CatalogFields(s:s,target:s.picked,item:o)}
    }
}

private struct CatalogProduction:View {
    @ObservedObject var s:Studio
    let ids:[String]
    var body:some View {
        let selected=s.focusedRecipe.flatMap {ids.contains($0) ? $0 : nil}
        let count=ids.filter(s.hasCatalogChange).count
        DisclosureGroup(isExpanded:Binding(get:{selected != nil},set:{s.focusedRecipe = $0 ? ids.first : nil})) {
            if let id=selected,let item=s.items[id] {
                VStack(alignment:.leading,spacing:12) {
                    HStack {
                        Picker(tr("Receta"),selection:Binding(get:{id},set:{s.focusedRecipe=$0})) {
                            ForEach(ids,id:\.self) {key in
                                Text(tr((s.items[key]?.name ?? key)+(s.hasCatalogChange(key) ? " •" : ""))).tag(key)
                            }
                        }
                        Button {s.originalSheet=OriginalRequest(id:id)} label:{
                            Image(systemName:"point.3.connected.trianglepath.dotted")
                        }.help(tr("Ver las relaciones de la receta original"))
                        Button {s.openCatalogBlocks(id)} label:{
                            Label(tr("Programar receta"),systemImage:"puzzlepiece.extension")
                        }
                    }
                    Text(tr("Los cambios se aplican a todos los edificios que usan esta receta.")).font(.callout).foregroundStyle(dim)
                    CatalogFields(s:s,target:id,item:item)
                }.padding(.top,10)
            }
        } label:{
            HStack {
                Label(tr("Producción"),systemImage:"arrow.triangle.2.circlepath").font(.headline)
                Text(tr(ids.count == 1 ? "1 receta" : "\(ids.count) recetas")).foregroundStyle(dim)
                Spacer()
                if count>0 {Text(tr(count==1 ? "1 modificada" : "\(count) modificadas")).foregroundStyle(amber)}
            }.contentShape(Rectangle())
        }.disclosureGroupStyle(.automatic).padding(14).card()
    }
}

struct CatalogFields:View {
    @ObservedObject var s:Studio
    let target:String
    let item:Item
    var body:some View {
        ForEach(["construction","consumption","production","capacity","gathering","upkeep"],id:\.self){group in
            let fields = item.fields.filter{$0.group==group}.sorted{$0.resource=="hours" && $1.resource != "hours" ? false : ($1.resource=="hours" && $0.resource != "hours") }
            if !fields.isEmpty {
                VStack(spacing:0){
                    HStack(spacing:12){
                        Text(tr(groups[group]! + (["upkeep","gathering"].contains(group) ? " por hora" : ["consumption","production"].contains(group) ? " por ciclo":""))).font(.headline)
                        Spacer()
                        Text(tr("ORIGINAL")).captionStyle().frame(width:93)
                        Color.clear.frame(width:12,height:1)
                        Text(tr("EN EL MOD")).captionStyle().frame(width:117)
                        Color.clear.frame(width:20,height:1)
                    }.padding(.horizontal,17).frame(height:44).background(soft)
                    ForEach(fields.indices,id:\.self){i in
                        Divider()
                        PropertyLine(s:s,target:target,field:fields[i]).id(fields[i].key(target))
                    }
                }.clipShape(RoundedRectangle(cornerRadius:3)).card()
            }
        }
    }
}

struct Workspace:View {
    @ObservedObject var s:Studio
    let art:GameInterface
    var body:some View {
        VStack(spacing:0){
            NavBar(s:s).disabled(s.busy).zIndex(1)
            Divider()
            switch s.section {
            case .create:CreationTree(s:s).disabled(s.busy)
            case .review:ReviewMod(s:s)
            case .blocks:BlocksPane(studio:s).id(s.blockRoute).id(s.templateCanvas).disabled(s.busy)
            case .systems:SystemsPane(s:s).disabled(s.busy)
            case .workshop:Workshop(s:s).disabled(s.busy)
            case .guide:CampaignGuide(s:s).disabled(s.busy)
            case .editor:
                if s.editingLogic { BehaviorPane(s:s).disabled(s.busy) }
                else { Editor(s:s).disabled(s.busy) }
            case .map:MapScreen(s:s).disabled(s.busy).overlay { if s.busy { ProgressView(tr("Abriendo mapa…")).padding().background(panel) } }
            case .library:Library(s:s).disabled(s.busy)
            case .menu,.laws,.research,.events,.land:TreePane(s:s).disabled(s.busy)
            }
        }.frame(minWidth:1030,minHeight:625).background(GameSurface(texture:"ice",strength:0.34)).environment(\.gameArt,art).preferredColorScheme(.dark).tint(ice)
            .sheet(isPresented:$s.newProjectSheet) { NewModForm(s:s).preferredColorScheme(.dark) }
            .sheet(isPresented:$s.templateSheet) {
                UniversalPicker(s:s).environment(\.gameArt,art).preferredColorScheme(.dark).tint(ice)
            }
            .sheet(item:$s.originalSheet) { request in
                OriginalBrowser(s:s,parts:request.parts,recipient:request.recipient,selected:request.id).environment(\.gameArt,art).preferredColorScheme(.dark)
            }
    }
}
