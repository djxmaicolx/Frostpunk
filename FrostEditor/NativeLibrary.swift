import SwiftUI
import AppKit
import AVFoundation

private let libraryGold=Color(red:1,green:0.80,blue:0.51)
private let librarySteel=Color(red:0.08,green:0.15,blue:0.2)
private let libraryFont="AvenirNextCondensed-DemiBold"

struct LibraryImage:View {
    let root:URL
    let path:String
    var size=450
    var fill=false
    @State private var image:CGImage?
    var body:some View {
        Color.clear.overlay {
            if let image {Image(decorative:image,scale:1).resizable().aspectRatio(contentMode:fill ? .fill:.fit)}
        }.clipped().task(id:path) {
            image=nil
            let picture=await Task.detached(priority:.userInitiated){ResourceIndex.artwork(root,path,size)}.value
            if !Task.isCancelled {image=picture}
        }
    }
}

struct LibraryBookmark {
    let filter:LibraryFilter
    let grid:Bool
    let path:String
    let key:String
    let scenario:String
}

private enum LibraryDestination {
    case building(String,String,LibraryBuildingAction)
    case model(String)
}
struct Library:View {
    @ObservedObject var s:Studio
    @AppStorage("EditorEnglish") private var en=false
    @State private var selection="Modelos"
    @State private var catalog:ResourceIndex?
    @State private var problem=""
    @State private var revision=0
    @State private var tab="tree"
    @State private var filter=LibraryFilter()
    @State private var results=LibraryResult()
    @State private var loading=false
    @State private var page=0
    @State private var jump=""
    @State private var grid=true
    @State private var favorites=Set(UserDefaults.standard.stringArray(forKey:"ResourceFavorites") ?? [])
    @State private var position:Int?
    @State private var returning:LibraryBookmark?
    @State private var resumePath:String?
    @State private var destination:LibraryDestination?
    @FocusState private var searching:Bool
    private let perPage=48
    private var root:URL {s.engine.folder.deletingLastPathComponent().deletingLastPathComponent()}
    private func title(_ text:String)->String { LibraryText.label(text,en) }
    private func num(_ n:Int)->String { LibraryText.count(n,en) }
    private var collection:String {
        switch filter.type {
        case "@fav":return en ? "Favorites":"Favoritos"
        case "@end":return en ? "Endings":"Finales"
        case "@layers":return en ? "Layered images":"Composiciones por capas"
        case "":return en ? "All resources":"Todos los recursos"
        default:return title(filter.type)
        }
    }
    private func browse(_ type:String="",_ group:String="",query:String="",tag:String="") {
        tab=["@end","@layers","@fav"].contains(type) ? type:"all"
        filter=LibraryFilter(type:type,query:query,group:group,tag:tag,order:filter.order)
        position=nil
        page=0
    }
    private func tree() {
        position=nil;tab="tree";filter=LibraryFilter();searching=false
    }
    private var header:some View {
        ZStack {
            VStack(spacing:0){
                Text(en ? "RESOURCE LIBRARY":"BIBLIOTECA DE RECURSOS")
                    .font(.custom("Baskerville",size:31)).tracking(1.7)
                    .lineLimit(1).minimumScaleFactor(0.65).shadow(radius:4)
                LibraryImage(root:root,path:"Recursos/Galeria/9/91aa471c.webp",size:1000).frame(height:8)
            }.frame(maxWidth:510).padding(.horizontal,295)
            HStack(spacing:10){
                Button(action:tree){
                    Label(en ? "Back to tree":"Volver al árbol",systemImage:"arrow.uturn.left")
                        .foregroundStyle(ice).padding(.vertical,8).contentShape(Rectangle())
                }.disabled(tab=="tree").opacity(tab=="tree" ? 0:1)
                Spacer()
                HStack(spacing:9){
                    Image(systemName:"magnifyingglass")
                    TextField(en ? "Search by name or ID…":"Buscar por nombre o ID…",text:Binding(get:{filter.query},set:{v in
                        if tab=="tree" || tab=="guides" {browse(query:v)} else {filter.query=v}
                    })).textFieldStyle(.plain).focused($searching)
                    if !filter.query.isEmpty {Button {filter.query=""} label:{Image(systemName:"xmark.circle.fill")}}
                    else {Button("/") {searching=true}.keyboardShortcut("/",modifiers:[]).padding(.horizontal,5).overlay(RoundedRectangle(cornerRadius:3).stroke(ice.opacity(0.4)))}
                }.foregroundStyle(ice).padding(.horizontal,11).frame(width:245,height:36)
                    .background(Color.black.opacity(0.38)).overlay(RoundedRectangle(cornerRadius:4).stroke(ice.opacity(0.45)))
            }
        }.padding(.horizontal,26).padding(.top,6).frame(height:66)
    }
    private func option(_ key:String,_ text:String,_ symbol:String,_ count:Int?=nil)->some View {
        let active=tab==key
        return Button {
            if key=="templates" {s.templateSheet=true}
            else if key=="tree" {tree()}
            else if key=="guides" {tree();tab=key}
            else {browse(key=="all" ? "":key)}
        } label:{
            HStack(spacing:8){
                Image(systemName:symbol).font(.system(size:13))
                Text(text.uppercased()).font(.custom(libraryFont,size:14)).tracking(0.9).lineLimit(1)
                if let count {Text(num(count)).monospacedDigit().foregroundStyle(libraryGold)}
            }.padding(.horizontal,12).frame(minWidth:95,minHeight:38).fixedSize(horizontal:true,vertical:false)
                .background(LinearGradient(colors:active ? [librarySteel,Color(red:0.12,green:0.34,blue:0.46)] : [librarySteel,ink],startPoint:.top,endPoint:.bottom))
                .overlay(RoundedRectangle(cornerRadius:3).stroke(ice.opacity(active ? 1:0.46)))
                .overlay(alignment:.top){
                    Rectangle().fill(active ? libraryGold:librarySteel).frame(width:8,height:8)
                        .border(ice).rotationEffect(.degrees(45)).offset(y:-4).shadow(color:active ? libraryGold:.clear,radius:5)
                }.contentShape(Rectangle())
        }.accessibilityAddTraits(active ? .isSelected:[])
    }
    private var tabs:some View {
        HStack(alignment:.top,spacing:5) {
            Rectangle().fill(ice.opacity(0.4)).frame(height:1)
            option("tree",en ? "Resource tree":"Árbol de recursos","point.3.connected.trianglepath.dotted")
            option("all",en ? "Catalog":"Catálogo","square.3.layers.3d",catalog?.rows.count)
            option("@layers",en ? "Layers":"Capas","square.stack.3d.up",catalog?.counts["@layers"] ?? 0)
            option("@end",en ? "Endings":"Finales","flag",catalog?.counts["@end"] ?? 0)
            option("@fav",en ? "Favorites":"Favoritos","star",favorites.count)
            option("guides",en ? "Guides":"Guías","book")
            option("templates",en ? "Templates":"Plantillas","square.grid.2x2",UniversalCatalog.all.count)
            Rectangle().fill(ice.opacity(0.4)).frame(height:1)
        }.padding(.top,6).padding(.bottom,5)
    }
    var body:some View {
        ZStack {
            ink
            LibraryImage(root:root,path:"Recursos/Galeria/5/527a5ffd.webp",size:2100,fill:true)
                .allowsHitTesting(false)
            LinearGradient(colors:[ink.opacity(0.95),librarySteel.opacity(0.53),ink.opacity(0.58),ink.opacity(0.94)],startPoint:.top,endPoint:.bottom)
            VStack(spacing:0){
                Group{header;tabs}.buttonStyle(.plain)
                if tab=="guides" { LibraryGuides(s:s) }
                else if let catalog {
                    if tab=="tree" {
                        LibraryTree(root:root,english:en,rows:catalog.rows,selection:$selection){type,group in browse(type,group)}
                    } else { listing(catalog) }
                } else {
                    Spacer()
                    if problem.isEmpty {ProgressView(en ? "Reading the library…":"Leyendo la biblioteca…")}
                    else {
                        Text(problem).padding()
                        Button(en ? "Reload":"Actualizar"){revision+=1}
                    }
                    Spacer()
                }
            }
        }.foregroundStyle(.white).task(id:revision){
            let folder=s.engine.folder
            problem="";catalog=nil
            if !s.libraryStart.isEmpty {
                if s.libraryStart=="@help" {tab="guides"} else {browse(s.libraryStart)}
                s.libraryStart=""
            } else if let saved=s.libraryBookmark {
                browse(saved.filter.type)
                filter=saved.filter
                grid=saved.grid
                returning=saved
                resumePath=saved.path
            }
            s.libraryBookmark=nil
            do {
                let value=try await LibraryIndexReader.shared.read(folder,refresh:revision>0)
                guard !Task.isCancelled else {return}
                favorites.formIntersection(value.rows.map(\.path))
                catalog=value
            } catch { if !Task.isCancelled {problem=tr(error.localizedDescription)} }
        }
        .sheet(isPresented:Binding(get:{position != nil},set:{if !$0 {position=nil}}),onDismiss:followSelection){
            if let index=catalog,let i=position,results.indices.indices.contains(i) {
                let item=index.rows[results.indices[i]]
                LibraryDetail(s:s,root:root,row:item,art:index.art,english:en,number:i,total:results.indices.count,favorite:favorites.contains(item.path),toggle:{
                    if !favorites.insert(item.path).inserted { favorites.remove(item.path) }
                    UserDefaults.standard.set(Array(favorites),forKey:"ResourceFavorites")
                },move:{position=i+$0},close:{position=nil},tag:{browse(tag:$0)},bookmark:returning?.path==item.path ? returning:nil) { target,key,scenario in
                    returning=LibraryBookmark(filter:filter,grid:grid,path:item.path,key:key,scenario:scenario)
                    destination=target
                    position=nil
                }
            }
        }
    }
    // Wait for the card to close before presenting a sheet or switching workspaces.
    private func followSelection() {
        guard let target=destination else {return}
        destination=nil
        do {
            switch target {
            case let .building(key,scenario,action):
                try s.useBuildingFromLibrary(key,action:action,scenario:scenario.isEmpty ? nil : scenario)
            case let .model(id):
                s.objectQuery=id; s.assetGroup="Todas"; s.compatibleOnly=false
                s.outliner=false; s.painting=false
                s.tool = .assets; s.section = .map
            }
            if s.section != .library {s.libraryBookmark=returning}
        } catch {inform(error)}
    }
    private func nav(_ key:String,_ name:String,_ count:Int)->some View {
        Button {browse(key)} label:{
            HStack {
                Text(name).lineLimit(2)
                Spacer()
                Text(num(count)).font(.caption.monospacedDigit()).foregroundStyle(ice)
            }.padding(9).background(filter.type==key ? ice.opacity(0.17):.clear).contentShape(Rectangle())
                .overlay(alignment:.leading){if filter.type==key {Rectangle().fill(ice).frame(width:3)}}
        }.buttonStyle(.plain)
    }
    private func facet(_ i:Int,_ name:String,_ binding:Binding<String>)->some View {
        let map=results.facets[i]
        let options=Set(map.keys).union([binding.wrappedValue]).subtracting([""]).sorted()
        return Menu {
            Button(en ? "All":"Todas"){binding.wrappedValue=""}
            ForEach(options,id:\.self){value in
                Button(title(value)+" ("+num(map[value] ?? 0)+")"){binding.wrappedValue=value}
            }
        } label:{Text(binding.wrappedValue.isEmpty ? name:title(binding.wrappedValue)).lineLimit(1).truncationMode(.tail)}
        .frame(maxWidth:.infinity).foregroundStyle(binding.wrappedValue.isEmpty ? ice:libraryGold)
    }
    private var filters:some View {
        VStack(spacing:10){
            HStack {
                Text(collection).font(.custom("Baskerville",size:29))
                Spacer()
                if filter.type=="Mapas" {
                    Button {s.openAtlas()} label:{
                        Label(en ? "Frostland in 3D":"Tierra helada en 3D",systemImage:"globe.europe.africa.fill")
                    }.buttonStyle(GameButton(primary:true))
                }
                Button(en ? "Back to tree":"Volver al árbol",action:tree)
                Button {revision+=1} label:{Image(systemName:"arrow.clockwise")}.help(en ? "Reload":"Actualizar")
            }
            HStack{
                facet(0,en ? "All sections":"Todas las secciones",$filter.group)
                facet(1,en ? "All sources":"Todas las fuentes",$filter.origin)
                facet(2,en ? "All packages":"Todos los paquetes",$filter.pack)
                facet(3,en ? "All tags":"Todas las etiquetas",$filter.tag)
                Button(en ? "Clear":"Limpiar"){browse(filter.type)}.disabled(!filter.active)
            }
            HStack(spacing:12){
                Text(num(results.indices.count)+(en ? " resources":" recursos")).bold()
                if loading {ProgressView().controlSize(.small)}
                Toggle(en ? "With preview":"Con vista previa",isOn:$filter.preview)
                Spacer()
                Picker("",selection:$filter.order){
                    Text(en ? "Previews first":"Vista previa primero").tag(0)
                    Text(en ? "Name A–Z":"Nombre A–Z").tag(1)
                    Text(en ? "Name Z–A":"Nombre Z–A").tag(2)
                    Text(en ? "Largest first":"Mayor tamaño").tag(3)
                    Text(en ? "Smallest first":"Menor tamaño").tag(4)
                    Text("ID").tag(5)
                }.labelsHidden().frame(width:165)
                Picker("",selection:$grid){
                    Image(systemName:"square.grid.2x2").tag(true)
                    Image(systemName:"list.bullet").tag(false)
                }.pickerStyle(.segmented).labelsHidden().frame(width:69)
            }
        }
    }
    private func card(_ r:ResourceIndex.Item,_ i:Int,_ compositions:LibraryCompositions)->some View {
        let own=compositions.own(r)
        let linked=compositions.links[r.path]?.first.flatMap{compositions.scenes[$0]}
        let name=own?.label(en) ?? title(r.title)
        return Button {position=i} label:{
            let image=r.image ?? r.icon
            let art=ZStack {
                Color.black.opacity(0.22)
                if let linked,own != nil || image==nil {
                    ArtworkThumbnail(scene:linked,art:compositions,root:root)
                } else if let image {
                    LibraryImage(root:root,path:image,size:480).padding(r.image==nil ? 7:0)
                } else {
                    Text((r.path as NSString).pathExtension.uppercased()).font(.caption.monospaced()).foregroundStyle(ice)
                }
            }
            let copy=VStack(alignment:.leading,spacing:5){
                Text(name).lineLimit(own==nil ? 1:2).font(.headline)
                HStack{
                    if let linked {
                        Label(own != nil ? (en ? "Composition":"Composición"):(en ? "Linked":"Vinculada"),systemImage:"square.stack.3d.up")
                            .lineLimit(1).minimumScaleFactor(0.75)
                        Spacer(minLength:4)
                        Text(String(linked.layers.count)+(linked.layers.count==1 ? (en ? " layer":" capa"):(en ? " layers":" capas"))).foregroundStyle(libraryGold)
                    } else {
                        Text(title(r.group)).lineLimit(1)
                        Spacer(minLength:4)
                        Text(ByteCountFormatter.string(fromByteCount:r.bytes,countStyle:.file))
                    }
                }.font(.caption).foregroundStyle(ice)
            }.padding(10)
            Group{
                if grid {VStack(spacing:0){art.frame(height:116);copy}}
                else {HStack{art.frame(width:90,height:53);copy;Text(title(r.origin)).frame(width:115);Image(systemName:"chevron.right").padding(.trailing,14)}}
            }.background(librarySteel).clipShape(RoundedRectangle(cornerRadius:5))
                .overlay(RoundedRectangle(cornerRadius:5).stroke(ice.opacity(0.24))).contentShape(Rectangle())
        }.buttonStyle(.plain).help(name+" · "+r.id)
    }
    private var pagination:some View {
        let pages=(results.indices.count+perPage-1)/perPage
        return HStack{
            Button {page=0} label:{Image(systemName:"backward.end")}.disabled(page==0)
            Button {page-=1} label:{Image(systemName:"chevron.left")}.disabled(page==0)
            TextField(String(page+1),text:$jump).frame(width:54).multilineTextAlignment(.center).onSubmit {
                if let p=Int(jump), p>0,p<=pages {page=p-1}
                jump=""
            }
            Text("/ "+num(pages))
            Button {page+=1} label:{Image(systemName:"chevron.right")}.disabled(page+1>=pages)
            Button {page=pages-1} label:{Image(systemName:"forward.end")}.disabled(page+1>=pages)
        }.padding(.vertical,8).onChange(of:page){_,_ in jump=""}
    }
    private func listing(_ index:ResourceIndex)->some View {
        HStack(spacing:0){
            ScrollView {
                VStack(spacing:1){
                    nav("",en ? "All resources":"Todos los recursos",index.rows.count)
                    Divider().padding(6)
                    ForEach(index.types,id:\.self){kind in nav(kind,title(kind),index.counts[kind] ?? 0)}
                }.padding(10)
            }.frame(width:205).background(ink.opacity(0.72))
            Divider()
            VStack(spacing:14){
                filters
                if index.art.unavailable || !index.art.skipped.isEmpty {
                    Text(en ? "Some layer templates could not be verified. Check the library and reload." : "No se pudieron comprobar algunas plantillas de capas. Revisa la biblioteca y pulsa Actualizar.")
                        .font(.caption).foregroundStyle(libraryGold)
                }
                if results.indices.isEmpty {
                    Spacer()
                    Text(filter.type=="@fav" && favorites.isEmpty ? (en ? "Use the star on a resource to save it here.":"Usa la estrella de una ficha para guardarla aquí.") : (loading ? "":en ? "No results":"Sin coincidencias")).foregroundStyle(ice)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVGrid(columns:[grid ? GridItem(.adaptive(minimum:177),spacing:12):GridItem(.flexible())],spacing:grid ? 13:4){
                            ForEach(Array(results.indices.indices.dropFirst(page*perPage).prefix(perPage)),id:\.self){i in
                                card(index.rows[results.indices[i]],i,index.art)
                            }
                        }.padding(2)
                    }.id(page).disabled(loading)
                    if results.indices.count>perPage {pagination}
                }
            }.padding(.horizontal,21).padding(.top,14).padding(.bottom,6)
        }.background(ink.opacity(0.86)).padding(.top,6)
        .task(id:filter){
            loading=true
            if !filter.query.isEmpty {try? await Task.sleep(nanoseconds:155_000_000)}
            guard !Task.isCancelled else {return}
            await refresh(index)
        }
        .onChange(of:en){_,_ in Task {await refresh(index)}}
        .onChange(of:position){_,pos in
            if pos==nil && filter.type=="@fav" {Task {await refresh(index)}}
            else if let pos {page=pos/perPage}
        }
    }
    private func refresh(_ index:ResourceIndex) async {
        let state=filter,saved=favorites,english=en
        let job=Task.detached(priority:.userInitiated){try index.browse(state,saved,english)}
        let found=await withTaskCancellationHandler(operation:{try? await job.value},onCancel:{job.cancel()})
        if !Task.isCancelled,let found,filter==state,english==en {
            results=found;page=0;loading=false
            if let path=resumePath {
                resumePath=nil
                if let i=found.indices.firstIndex(where:{index.rows[$0].path==path}) {
                    page=i/perPage
                    position=i
                }
            }
        }
    }
}

private struct LibraryDetail:View {
    @ObservedObject var s:Studio
    let root:URL
    let row:ResourceIndex.Item
    let art:LibraryCompositions
    let english:Bool
    let number,total:Int
    let favorite:Bool
    let toggle:()->Void
    let move:(Int)->Void
    let close:()->Void
    let tag:(String)->Void
    let bookmark:LibraryBookmark?
    let open:(LibraryDestination,String,String)->Void
    @State private var note=""
    @State private var showSource=false
    private var en:Bool {english}
    private func title(_ text:String)->String { LibraryText.label(text,en) }
    private func copyFile(_ path:String) {
        guard let source=ResourceIndex.file(root,path) else {return}
        let panel=NSSavePanel()
        panel.nameFieldStringValue=source.lastPathComponent
        if panel.runModal() == .OK,let url=panel.url,url.standardizedFileURL != source.standardizedFileURL {
            do {
                guard !url.resolvingSymlinksInPath().path.hasPrefix(root.path+"/Recursos/") else {
                    throw Problem(en ? "Choose a location outside the library.":"Elige un destino fuera de la biblioteca.")
                }
                try Data(contentsOf:source,options:.mappedIfSafe).write(to:url,options:.atomic)
            } catch {note=error.localizedDescription}
        }
    }
    private func field(_ key:String,_ value:String)->some View {
        HStack(alignment:.top){
            Text(key).frame(width:73,alignment:.leading).foregroundStyle(ice)
            Text(value).font(.system(size:12,design:.monospaced)).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
            Spacer(minLength:0)
        }.padding(.vertical,4)
    }
    private var actions:some View {
        VStack(alignment:.leading,spacing:9){
            HStack{
                Button(en ? "Save copy…":"Guardar copia…"){copyFile(row.path)}
                Button(en ? "Show in Finder":"Mostrar en Finder"){
                    if let file=ResourceIndex.file(root,row.path){NSWorkspace.shared.activateFileViewerSelecting([file])}
                }
            }
            HStack{
                if let path=row.image,path != row.path {
                    Button(en ? "Save image…":"Guardar imagen…"){copyFile(path)}
                }
                if let path=row.editor,path != row.path {
                    Button(en ? "Editor model…":"Modelo del editor…"){copyFile(path)}
                }
            }
            if !note.isEmpty {Text(note).foregroundStyle(libraryGold)}
        }
    }
    var body:some View {
        VStack(spacing:0){
            HStack(spacing:14){
                Text(title(row.type)).font(.headline)
                if art.links[row.path]?.isEmpty==false {
                    Button {showSource.toggle()} label:{
                        Label(showSource ? (en ? "View composition":"Ver composición"):(en ? "Original resource":"Ficha original"),
                              systemImage:showSource ? "square.stack.3d.up":"doc.text")
                    }
                }
                Spacer()
                Button(action:toggle){Image(systemName:favorite ? "star.fill":"star").foregroundStyle(favorite ? libraryGold:ice)}
                    .help(en ? "Toggle favorite":"Añadir o quitar de favoritos")
                Text("\(number+1) / \(total)").monospacedDigit()
                Button {move(-1)} label:{Image(systemName:"chevron.left")}.keyboardShortcut(.leftArrow,modifiers:[]).disabled(number==0)
                Button {move(1)} label:{Image(systemName:"chevron.right")}.keyboardShortcut(.rightArrow,modifiers:[]).disabled(number+1==total)
                Button(action:close){Image(systemName:"xmark")}.keyboardShortcut(.cancelAction)
            }.padding(14)
            Divider()
            ZStack {
                if let ids=art.links[row.path],!ids.isEmpty {
                    ArtworkInspector(s:s,root:root,art:art,row:row,ids:ids,en:en)
                        .id(row.path).opacity(showSource ? 0:1).allowsHitTesting(!showSource).accessibilityHidden(showSource)
                }
                if showSource || art.links[row.path]?.isEmpty != false {original}
            }
        }.frame(width:925,height:547).background(librarySteel).preferredColorScheme(.dark)
            .onChange(of:row.path){_,_ in showSource=false;note=""}
    }
    private var original:some View {
            HStack(spacing:0) {
                ZStack {
                    Color.black.opacity(0.24)
                    VStack(spacing:15){
                        if let path=row.image {
                            LibraryImage(root:root,path:path,size:1450)
                        } else if let icon=row.icon {
                            LibraryImage(root:root,path:icon,size:350).frame(width:154,height:154)
                            Text(en ? "Related icon":"Icono relacionado").foregroundStyle(ice)
                        } else if !row.audio {
                            Text(en ? "No preview available":"Sin vista previa").foregroundStyle(ice)
                        }
                        if row.audio,let url=ResourceIndex.file(root,row.path) {
                            LibrarySound(url:url,en:en).id(row.path)
                        }
                    }
                }
                ScrollView {
                    VStack(alignment:.leading,spacing:9){
                        Text(title(row.group).uppercased()).captionStyle()
                        Text(title(row.title)).font(.custom("Baskerville",size:26)).textSelection(.enabled)
                        let keys=s.libraryBuildingKeys(row)
                        if let model=row.buildingModelID ?? keys.first.flatMap({s.engine.buildings[$0]?.models.first?.key}) {
                            LibraryModelActions(s:s,model:model,keys:keys,en:en,bookmark:bookmark,open:open).id(row.path)
                        }
                        if let missing=art.missing[row.path] {
                            Text(en ? "Missing textures":"Faltan texturas").foregroundStyle(amber)
                            Text(Set(missing).sorted().joined(separator:", ")).textSelection(.enabled)
                        } else if row.type=="Imágenes" && art.links[row.path]==nil {
                            Text(en ? "No linked layers identified.":"Sin capas vinculadas identificadas.").foregroundStyle(ice)
                        }
                        if let info=row.info {Text(title(info)).foregroundStyle(ice).textSelection(.enabled)}
                        Divider()
                        field(en ? "Source":"Origen",title(row.origin))
                        field(en ? "Package":"Paquete",row.pack)
                        field("ID",row.id)
                        field(en ? "Name":"Nombre",row.name)
                        field(en ? "File":"Archivo",row.path)
                        field(en ? "Size":"Tamaño",ByteCountFormatter.string(fromByteCount:row.bytes,countStyle:.file))
                        if let sha=row.sha {field("SHA-256",sha)}
                        LazyVGrid(columns:[GridItem(.adaptive(minimum:102))],alignment:.leading){
                            ForEach(row.tags,id:\.self){t in Button {tag(t)} label:{Text(title(t)).font(.caption).lineLimit(2)}}
                        }
                        if row.path.hasSuffix(".gz"){Text(en ? "Unpack the .gz file to access the original.":"Descomprime el .gz para obtener el original.").foregroundStyle(ice)}
                        actions
                    }.padding(20).frame(maxWidth:.infinity,alignment:.leading)
                }.frame(width:416).id(row.path)
            }
    }
}
private struct LibrarySound:View {
    let url:URL,en:Bool
    @State private var player:AVAudioPlayer?
    @State private var failed=false
    @State private var playing=false
    @State private var time=0.0
    var body:some View {
        VStack {
            if let player {
                HStack{
                    Button {
                        if player.isPlaying {player.pause()} else {player.play()}
                        playing=player.isPlaying
                    } label:{Image(systemName:playing ? "pause.fill":"play.fill")}
                    Slider(value:Binding(get:{time},set:{time=$0;player.currentTime=$0}),in:0...max(0.01,player.duration))
                    Text(String(format:"%.1f / %.1f s",time,player.duration)).monospacedDigit()
                }.onReceive(Timer.publish(every:0.25,on:.main,in:.common).autoconnect()){_ in
                    time=player.currentTime;playing=player.isPlaying
                }
            } else if failed {Text(en ? "Preview unavailable. Check FFmpeg.":"Vista previa no disponible. Revisa FFmpeg.")}
            else {ProgressView()}
        }.padding(22).task{
            do {
                let bytes=try await Task.detached {try Self.decode(url)}.value
                if !Task.isCancelled {player=try AVAudioPlayer(data:bytes)}
            } catch {failed=true}
        }.onDisappear {player?.stop()}
    }
    nonisolated private static func decode(_ url:URL)throws ->Data {
        guard url.pathExtension.lowercased()=="ogg" else {return try Data(contentsOf:url)}
        let options=[EditorRuntime.environment["FROST_FFMPEG"],"/opt/homebrew/bin/ffmpeg","/usr/local/bin/ffmpeg"]
        guard let path=options.compactMap({$0}).first(where:{FileManager.default.isExecutableFile(atPath:$0)}) else {throw Problem("FFmpeg")}
        let process=Process(),pipe=Pipe()
        process.executableURL=URL(fileURLWithPath:path)
        process.arguments=["-v","error","-nostdin","-protocol_whitelist","file,pipe","-f","ogg","-i",url.path,"-vn","-t","600","-ac","2","-ar","44100","-f","caf","-acodec","pcm_s16le","pipe:1"]
        process.standardOutput=pipe;process.standardError=FileHandle.nullDevice
        try process.run()
        let bytes=pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus==0 else {throw Problem("Audio")}
        return bytes
    }
}

private struct LibraryModelActions:View {
    @ObservedObject var s:Studio
    let model:String
    let keys:[String]
    let en:Bool
    let bookmark:LibraryBookmark?
    let open:(LibraryDestination,String,String)->Void
    @State private var choice:String?
    @State private var scenario:String?
    private func title(_ text:String)->String { LibraryText.label(text,en) }

    var body:some View {
        let chosen=choice ?? bookmark?.key ?? ""
        let key=keys.count==1 ? keys[0] : (keys.contains(chosen) ? chosen : "")
        let variant=key==bookmark?.key ? bookmark?.scenario ?? "" : ""
        let selection=scenario ?? variant
        VStack(alignment:.leading,spacing:9) {
            if !keys.isEmpty {
                Text(en ? "BUILDING BEHAVIOR" : "COMPORTAMIENTO DEL EDIFICIO").captionStyle()
                if keys.count==1 {
                    Text(title(BuildingCard(s:s).functionName(key))).font(.headline).foregroundStyle(libraryGold)
                } else {
                    Text(en ? "This model is shared. Choose the building you want to use." : "Este modelo se comparte. Elige el edificio que quieres utilizar.").foregroundStyle(ice)
                    ForEach(keys,id:\.self) {id in
                        Button {
                            choice=id
                            scenario=""
                        } label:{
                            HStack {
                                Image(systemName:key==id ? "checkmark.circle.fill":"circle")
                                Text(title(BuildingCard(s:s).functionName(id))).lineLimit(2)
                                Spacer()
                            }.padding(.horizontal,10).padding(.vertical,6)
                                .foregroundStyle(key==id ? libraryGold:.white)
                                .background(ink.opacity(0.7),in:RoundedRectangle(cornerRadius:4))
                        }.buttonStyle(.plain).accessibilityAddTraits(key==id ? .isSelected:[])
                    }
                }
                if let source=s.engine.buildings[key],let base=source.variant(selection) {
                    if source.variants.count>1 {
                        Picker(en ? "Variant":"Variante",selection:Binding(get:{selection},set:{scenario=$0})) {
                            ForEach(source.variants,id:\.scenario) {Text(title($0.label)).tag($0.scenario)}
                        }
                    }
                    details(key,base)
                }
                Divider()
            }
            if s.trial.active {
                Text(en ? "End the city simulation to use the map." : "Termina la simulación de ciudad para usar el mapa.").foregroundStyle(libraryGold)
            } else if s.engine.assets[model] != nil {
                Button {
                    open(.model(model),key,selection)
                } label:{
                    Label(en ? "Model only · View in 3D Objects":"Solo modelo · Ver en Objetos 3D",systemImage:"cube")
                }
                if let role=s.engine.assets[model]?.mapRole {
                    Text(role.kind == .housing || role.kind == .building
                        ? authorText("Al colocar este modelo se ajusta a un sector del mapa.","Placing this model snaps it to a map sector.")
                        : authorText("Se exporta como malla estática, sin su comportamiento original.","Exports as a static mesh without its original behavior.")).font(.caption).foregroundStyle(ice)
                } else if !s.engine.frostMapsAssets.contains(model) {
                    Text(en ? "The mesh alone is for design only. Building types have their own export rules." : "La malla por sí sola sirve para diseñar. Los edificios tienen sus propias reglas de exportación.").font(.caption).foregroundStyle(ice)
                }
            }
        }.fixedSize(horizontal:false,vertical:true)
    }

    private func details(_ key:String,_ base:BuildingVariant)->some View {
        let costs=base.costs.keys.sorted().compactMap { code -> String? in
            guard let value=base.costs[code],value>0 else {return nil}
            return number(value)+" "+(code=="hours" ? "h":title(resources[code] ?? code))
        }
        let canEdit=s.items[key]?.fields.isEmpty == false
        let canPlace=s.engine.buildings[key]?.models.first.map{s.engine.assets[$0.key] != nil} ?? false
        func go(_ action:LibraryBuildingAction) {
            open(.building(key,base.scenario,action),key,base.scenario)
        }
        return VStack(alignment:.leading,spacing:8) {
            if !base.description.isEmpty {Text(title(base.description)).foregroundStyle(ice)}
            if !costs.isEmpty {Text(costs.joined(separator:" · ")).font(.callout.bold())}
            if base.costs["hours"]==0 {
                Text(en ? "Generator phase · offline only. Do not install this ZIP." : "Fase del generador · solo para validar fuera del juego. No instales este ZIP.").foregroundStyle(libraryGold)
            }
            Button {go(.derive)} label:{
                Label(en ? "Create a separate building" : "Crear edificio independiente",systemImage:"plus")
                    .frame(maxWidth:.infinity)
            }.buttonStyle(GameButton(primary:true))
            Text(en ? "Adds a new type to your mod and keeps the original." : "Añade un tipo nuevo a tu mod y conserva el original.").font(.caption).foregroundStyle(ice)
            HStack {
                Button(canEdit ? (en ? "Edit original":"Editar original") : (en ? "View original":"Ver original")) {go(.edit)}
                Button(en ? "Inspect behavior":"Ver comportamiento") {go(.inspect)}
            }
            if !s.trial.active && canPlace {
                Button(en ? "Place one on the map":"Colocar un ejemplar en el mapa") {go(.place)}
            }
        }
    }
}
