import SwiftUI

// Consulta sin referencia al Studio ni acceso a sus comandos de edición.
struct OriginalGraph:View {
    let root:String
    let engine:Engine?
    @State private var trail:GraphTrail
    let onNavigate:(GraphLocation)->Void
    init(root:String,engine:Engine?=nil,onNavigate:@escaping (GraphLocation)->Void={_ in}) {
        self.onNavigate=onNavigate
        self.engine=engine
        self.root=root
        _trail=State(initialValue:GraphTrail(root))
    }
    var key:String {trail.current.key}

    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                Text(tr("COMPORTAMIENTO ORIGINAL")).captionStyle()
                Spacer()
                if !trail.history.isEmpty {
                    Button(tr("Inicio")){trail=GraphTrail(root)}
                    Button(tr("‹ Volver")){trail.back()}.trialTarget("Volver")
                }
                Button(tr(trail.current.technical ? "Grafo simple":"Detalles técnicos")) {
                    trail.current.technical.toggle()
                }.trialTarget("Cambiar vista")
            }
            if let row=OriginalRecord.index[key] {
                header(row)
                if row.edges.isEmpty {
                    Text(tr(row.member.isEmpty
                         ? "El catálogo declara esta identidad sin miembro físico disponible."
                         : "Sin relaciones decodificadas en este perfil. Falta determinar si existe lógica propia.")).foregroundStyle(amber)
                } else if !trail.current.technical {
                    simple(row)
                } else {
                    Search(text:Binding(get:{trail.current.search},set:{query in
                        trail.current.search=query;trail.current.category="";trail.current.selected=nil
                    }),prompt:"Buscar evento, condición, estado, acción o GUID")
                    graph(row)
                }
            } else {Text(tr("Falta el índice de la plantilla "+key)).foregroundStyle(amber)}
        }.padding(12).card()
            .onChange(of:root) {_,id in trail=GraphTrail(id)}
            .onChange(of:trail.current,initial:true) {_,location in onNavigate(location)}
    }

    func header(_ row:OriginalRecord)->some View {
        VStack(alignment:.leading,spacing:4) {
            if trail.current.technical {
                Text(tr(row.name+"  ·  "+row.kind)).font(.headline)
                Text(tr(key+(row.member.isEmpty ? "" : "  ·  "+row.member)))
                    .font(.caption.monospaced()).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
            } else if row.edges.isEmpty {Text(tr(row.name)).bold()}
            if row.kind=="Plantilla 1" && trail.current.technical {
                let owners=row.owners
                if owners.isEmpty {
                    Text(tr("Malla sin entidad vinculada en el índice. No se le asigna un panel de otra plantilla.")).font(.caption).foregroundStyle(dim)
                } else {
                    Menu(tr("Ver comportamiento de la entidad · \(owners.count)")) {
                        ForEach(owners,id:\.self) { id in
                            if let owner=OriginalRecord.index[id] {
                                Button(tr(owner.name+" · "+String(id.prefix(8))+(owner.panelName==nil ? "":" · ficha"))) {trail.follow(id)}
                            }
                        }
                    }.fixedSize()
                }
            }
            if let variants=OriginalRecord.alternatives[row.base.isEmpty ? key:row.base] {
                HStack {
                    ForEach(variants,id:\.self) { id in
                        let label=OriginalRecord.index[id]?.variant ?? ""
                        Button(tr(label.isEmpty ? "Plantilla base":label)) {trail.follow(id)}.disabled(id==key).trialTarget("Variante "+id)
                    }
                }
            } else if !row.variant.isEmpty {
                Text(tr(row.variant)).foregroundStyle(ice)
            }
        }
    }

    @ViewBuilder func simple(_ row:OriginalRecord)->some View {
        let guide=OriginalGuide(key,row,engine:engine)
        let title=OriginalGuide.name(key,row,engine)
        if let first=guide.branches.first {
            let active=guide.branches.first{$0.rawValue==trail.current.branch} ?? first
            let entries=guide.nodes[active] ?? []
            Text(tr(row.kind=="Plantilla 1" ? "Esta malla aporta el aspecto. Sigue la entidad que la usa para ver su función.":
                 "Elige una rama para seguir sus conexiones. Las ramas no indican orden de ejecución."))
                .font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            HStack(spacing:0) {
                Text(tr(title)).font(.headline).multilineTextAlignment(.center).lineLimit(4)
                    .padding(9).frame(maxWidth:145).background(ice.opacity(0.15),in:RoundedRectangle(cornerRadius:8)).help(tr(row.name))
                Rectangle().fill(ice).frame(width:13,height:1)
                VStack(spacing:0) {
                    ForEach(guide.branches,id:\.self) { branch in
                        let list=guide.nodes[branch] ?? []
                        let chosen=branch==active
                        HStack(spacing:0) {
                            Rectangle().fill(dim).frame(width:1)
                            Rectangle().fill(dim).frame(width:10,height:1)
                            Button {trail.current.branch=branch.rawValue} label:{
                                VStack(alignment:.leading,spacing:2) {
                                    HStack {
                                        Text(tr(branch.rawValue)).bold()
                                        Spacer(minLength:1)
                                        if list.count>1 {Text(tr("\(list.count)"))}
                                    }.foregroundStyle(chosen ? ice:.white)
                                    Text(tr(list.first?.text ?? "")).foregroundStyle(dim).lineLimit(1)
                                }.font(.callout).padding(6).background(chosen ? ice.opacity(0.2):soft,in:RoundedRectangle(cornerRadius:5)).contentShape(Rectangle())
                            }.padding(.vertical,2).trialTarget("Guía "+branch.rawValue)
                            Image(systemName:"arrow.right").foregroundStyle(ice).opacity(chosen ? 1:0).padding(.horizontal,4)
                        }.fixedSize(horizontal:false,vertical:true)
                    }
                }.frame(maxWidth:230)
                VStack(alignment:.leading,spacing:4) {
                    Text(tr(active.rawValue)).bold().foregroundStyle(active == .clues ? amber:ice)
                    ScrollView {
                        LazyVStack(alignment:.leading,spacing:5) {
                            ForEach(entries.indices,id:\.self) { i in
                                let node=entries[i]
                                HStack(spacing:5) {
                                    if let target=node.target {
                                        Button {trail.follow(target)} label:{
                                            HStack {Text(tr(node.text));Spacer(minLength:0);Image(systemName:"chevron.right")}
                                                .foregroundStyle(ice).contentShape(Rectangle())
                                        }.trialTarget("Destino "+target)
                                    } else {Text(tr(node.text));Spacer(minLength:0)}
                                    if let edge=node.edge {
                                        Button {trail.follow(key,edge:edge)} label:{Image(systemName:"info.circle")}
                                            .foregroundStyle(dim).help(tr("Ver la relación original y su evidencia"))
                                    }
                                }.multilineTextAlignment(.leading).padding(7).background(soft,in:RoundedRectangle(cornerRadius:6))
                            }
                        }.padding(.trailing,5)
                    }.id([key,active.rawValue])
                }.frame(maxWidth:.infinity,alignment:.leading).padding(9).background(ink,in:RoundedRectangle(cornerRadius:8))
            }.buttonStyle(.plain).frame(height:max(160,CGFloat(guide.branches.count)*48))
        } else {
            Text(tr(title)).bold()
            Text(tr("Solo hay datos técnicos. No se ha identificado una función que se pueda replicar.")).foregroundStyle(dim)
        }
    }

    func graph(_ row:OriginalRecord)->some View {
        let flow=OriginalFlow(row,trail.current)
        let category=trail.current.category
        return VStack(alignment:.leading,spacing:6) {
            HStack {
                Text(tr("Flujo de relaciones · \(flow.visible.count) de \(row.edges.count)")).bold()
                Spacer()
                Text(tr("Ramas independientes · pulsa un nodo para explorar")).font(.caption).foregroundStyle(dim)
            }
            if flow.visible.isEmpty {Text(tr("Sin coincidencias")).foregroundStyle(dim)}
            else {
                HStack(alignment:.top,spacing:6) {
                    VStack(spacing:3) {
                        branch("",label:row.name,count:nil)
                        ScrollViewReader { reader in
                            ScrollView {
                                LazyVStack(alignment:.leading,spacing:0) {
                                    ForEach(flow.branches,id:\.self) { name in
                                        HStack(spacing:0) {
                                            Rectangle().fill(dim).frame(width:1)
                                            Rectangle().fill(dim).frame(width:10,height:1)
                                            branch(name,label:name,count:flow.groups[name]?.count).padding(.vertical,2)
                                        }.padding(.leading,6).id(name)
                                    }
                                }.padding(.trailing,5)
                            }.onChange(of:category,initial:true){_,name in if !name.isEmpty {reader.scrollTo(name)}}
                        }
                    }.frame(width:178)
                    Image(systemName:"arrow.right").foregroundStyle(ice).padding(.top,9)
                    ScrollViewReader { reader in
                        ScrollView {
                            LazyVStack(alignment:.leading,spacing:6) {
                                ForEach(flow.visible,id:\.self) { i in
                                    VStack(alignment:.leading,spacing:6) {
                                        connection(row,i,parent:flow.parents[i])
                                        if trail.current.selected==i {detail(row,i).padding(6)}
                                    }.id(i)
                                }
                            }.padding(5)
                        }.background(ink,in:RoundedRectangle(cornerRadius:6))
                        .onChange(of:trail.current.selected,initial:true){_,i in
                            if let i {reader.scrollTo(i,anchor:.top)}
                        }
                    }.id([key,category,trail.current.search])
                }.buttonStyle(.plain).frame(height:240)
            }
        }
    }

    func branch(_ name:String,label:String,count:Int?)->some View {
        let active=trail.current.category==name
        return Button {trail.current.category=name;trail.current.selected=nil} label:{
            HStack(spacing:3) {
                Text(tr(label)).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength:0)
                if let count {Text(String(count)).monospacedDigit()}
                else {Image(systemName:"point.3.connected.trianglepath.dotted")}
            }.font(.callout).padding(6).foregroundStyle(active ? ice:.white)
                .background(active ? ice.opacity(0.18):soft,in:RoundedRectangle(cornerRadius:5))
                .contentShape(Rectangle())
        }.trialTarget("Rama "+name).help(tr(name.isEmpty ? "Mostrar todas las relaciones":name))
    }

    func connection(_ row:OriginalRecord,_ i:Int,parent:Int?)->some View {
        let edge=row.edges[i],evidence=OriginalRecord.evidence(edge)
        let active=trail.current.selected==i
        let origin=parent.map{row.edges[$0][1]} ?? (edge[1].isEmpty ? row.name:edge[1])
        let target=parent==nil ? edge[2]:edge[1]
        let color=evidence.uncertain ? amber:ice
        return Button {trail.current.selected=active ? nil:i} label:{
            VStack(alignment:.leading,spacing:4) {
                HStack {
                    Text(tr(edge[0])).bold()
                    Spacer(minLength:4)
                    Text(tr(evidence.label))
                    Image(systemName:active ? "chevron.up":"chevron.down")
                }.font(.caption).foregroundStyle(color).lineLimit(1)
                HStack(spacing:5) {
                    Text(tr(origin)).frame(maxWidth:.infinity).padding(5).background(soft,in:RoundedRectangle(cornerRadius:4))
                    Image(systemName:evidence.uncertain ? "questionmark.diamond":"arrow.right").foregroundStyle(color)
                    Text(tr(target.isEmpty ? "Sin valor":target)).frame(maxWidth:.infinity).padding(5)
                        .background(color.opacity(0.1),in:RoundedRectangle(cornerRadius:4))
                }.font(.callout).lineLimit(2).multilineTextAlignment(.center)
            }.padding(6).background(active ? ice.opacity(0.16):soft,in:RoundedRectangle(cornerRadius:6))
                .contentShape(Rectangle())
        }.trialTarget("Relación "+String(i))
    }

    func detail(_ row:OriginalRecord,_ i:Int)->some View {
        let edge=row.edges[i]
        let evidence=OriginalRecord.evidence(edge)
        return VStack(alignment:.leading,spacing:7) {
            Text(tr(edge[1])).font(.callout.bold()).textSelection(.enabled)
            Text(tr(edge[2])).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
            Text(tr(evidence.detail)).foregroundStyle(dim).font(.caption)
            ForEach(row.taskNeighbors(i),id:\.self) { j in
                Button(tr((i>j ? "↑ ":"→ ")+row.edges[j][1])) {trail.follow(key,edge:j)}
                    .foregroundStyle(ice)
            }
            ForEach(OriginalRecord.targets(edge,from:key),id:\.self) { id in
                Divider()
                Button { trail.follow(id) } label:{
                    VStack(alignment:.leading,spacing:3) {
                        Text(tr("→ "+(OriginalRecord.index[id]?.name ?? id))).foregroundStyle(ice)
                        Text(id).font(.caption.monospaced()).foregroundStyle(dim)
                    }.multilineTextAlignment(.leading)
                }
            }
        }
    }
}

struct OriginalRequest:Identifiable {
    let id:String
    var parts:[String]=[]
    var recipient:BehaviorRecipient?
}

extension MapAsset {
    var originalParts:[String] {
        var seen=Set<String>()
        return parts.compactMap { part in
            guard seen.insert(part.key).inserted else {return nil}
            return OriginalRecord.meshes[part.key]
        }
    }
}

extension Studio {
    // Resolver exactamente la misma variante que la ficha. La geometría y el
    // comportamiento de una instancia con función propia son destinos distintos.
    func originalRequest(for object:Placed)->OriginalRequest? {
        let parts=engine.assets[object.asset]?.originalParts ?? []
        if let key=selectorID(object) {
            let type=extra.definitions.first{$0.id==object.previewType}
            let scenario=type == nil ? object.previewScenario:type?.scenario
            if (object.previewType==nil || type?.base==key),
               let variant=panelVariant(key,scenario,object:object) {
                return OriginalRequest(id:OriginalRecord.identity(key,variant.scenario),parts:parts)
            }
        }
        return parts.first.map{OriginalRequest(id:$0,parts:parts)}
    }
    var currentOriginal:OriginalRequest? {
        switch section {
        case .editor:
            if items[picked]?.category == "Recetas" {return OriginalRequest(id:picked)}
            guard let source=engine.buildings[picked] else {return nil}
            let scenario=currentType==nil ? originalScenario:currentType?.scenario
            guard let variant=source.variant(scenario) else {return nil}
            return OriginalRequest(id:OriginalRecord.identity(picked,variant.scenario))
        case .map:
            if trial.active,let selected,let key=trialSites[selected] {return OriginalRequest(id:key)}
            if let activeObject {return originalRequest(for:activeObject)}
            return nil
        case .land:return landSelection.isEmpty ? nil:OriginalRequest(id:landSelection)
        case .menu,.events,.laws,.research:return treeSelection.isEmpty ? nil:OriginalRequest(id:treeSelection)
        default:return nil
        }
    }
}

struct OriginalBrowser:View {
    let s:Studio
    var parts:[String]=[]
    var recipient:BehaviorRecipient?
    @Environment(\.dismiss) var dismiss
    @State var query=""
    @State var kind=""
    @State var selected:String
    @State private var agents=Set<String>()
    var body:some View {
        let choosing=recipient != nil
        let ids=choosing ? s.behaviorChoices(query,category:kind) :
            (query.isEmpty && kind.isEmpty ? OriginalRecord.keys:OriginalRecord.keys.filter { id in
                guard let item=OriginalRecord.index[id],kind.isEmpty || item.kind==kind else {return false}
                return query.isEmpty || item.matches(query,id:id)
            })
        let active=ids.contains(selected) ? selected:((query.isEmpty && kind.isEmpty) ? nil:ids.first)
        VStack {
            HStack {
                Text(tr((choosing ? "Elegir comportamiento":"Inventario original")+" · \(ids.count)")).font(.headline)
                Picker(tr(choosing ? "Categoría":"Clase"),selection:$kind) {
                    Text(tr("Todas")).tag("")
                    ForEach(choosing ? BuildingCard(s:s).categories:OriginalRecord.kinds,id:\.self){Text(tr($0)).tag($0)}
                }.frame(width:290)
                Spacer()
                if !agents.isEmpty {
                    Button(tr("Limpiar selección · "+String(agents.count))){agents=[]}
                }
                Button(tr(choosing ? "Cancelar":"Cerrar")){dismiss()}.keyboardShortcut(.cancelAction)
            }
            HStack(alignment:.top) {
                VStack {
                    if !parts.isEmpty {
                        Menu(tr("Piezas del modelo · \(parts.count)")) {
                            ForEach(parts,id:\.self) {id in
                                if let part=OriginalRecord.index[id] {
                                    Button(tr(part.name+" · "+part.member)) {agents=[];kind="";query="";selected=id}
                                }
                            }
                        }
                    }
                    Search(text:$query,prompt:choosing ? "Edificio o escenario":"Nombre, GUID, miembro o escenario")
                    ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack {
                            ForEach(ids,id:\.self) { id in
                                let row=OriginalRecord.index[id]!
                                VStack(alignment:.leading,spacing:2) {
                                    Entry(title:row.name+(row.variant.isEmpty ? "" : " · "+row.variant),icon:"point.3.connected.trianglepath.dotted",active:active==id){agents=[];selected=id}
                                    if CitizenSelection.admits(id) {
                                        Toggle(tr("Selección múltiple"),isOn:Binding(
                                            get:{agents.contains(id)},set:{active in
                                                if active {agents.insert(id);selected=id} else {agents.remove(id)}
                                            })).toggleStyle(.checkbox).font(.caption)
                                    }
                                    if choosing {
                                        Text(tr(s.items[row.base.isEmpty ? id:row.base]?.category ?? "")).font(.caption).foregroundStyle(dim)
                                    } else {
                                        Text(tr(row.kind)).font(.caption).foregroundStyle(dim).help(id)
                                    }
                                }.id(id)
                            }
                        }
                    }.onChange(of:active,initial:true){_,id in if let id {reader.scrollTo(id,anchor:.center)}}
                    }
                }.frame(width:264)
                if CitizenSelection.ready(agents) {
                    CitizenSelection(ids:agents) {id in
                        agents=[];query="";kind="";selected=id
                    }.frame(maxWidth:.infinity)
                } else if let key=active {
                    OriginalDetail(s:s,root:key,recipient:recipient).id(key)
                } else {
                    ContentUnavailableView(tr(ids.isEmpty ? "Sin coincidencias":"Selecciona un original"),systemImage:"point.3.connected.trianglepath.dotted",
                        description:Text(tr(ids.isEmpty ? "Cambia el filtro o la búsqueda.":choosing ? "Elige un edificio para ver cómo funciona. Solo se aplicará cuando lo confirmes.":"No hay una plantilla vinculada a la selección actual. Busca por clase, nombre, miembro o GUID.")))
                }
            }
        }.padding().frame(width:980,height:590).background(ink)
            .onChange(of:query){_,_ in agents=[]}.onChange(of:kind){_,_ in agents=[]}
    }
}

struct OriginalDetail:View {
    let s:Studio
    let root:String
    let recipient:BehaviorRecipient?
    @Environment(\.dismiss) var dismiss
    @State private var destination:String?
    var body:some View {
        let key=destination ?? root
        let base=OriginalRecord.index[key]?.base ?? ""
        let lookup=base.isEmpty ? key:base
        let sc=OriginalRecord.index[key]?.variant
        VStack(alignment:.leading,spacing:8) {
        if let recipient {
            if let source=s.engine.buildings[lookup],let variant=source.variant(sc),OriginalRecord.identity(lookup,variant.scenario)==key {
                HStack {
                    VStack(alignment:.leading,spacing:3) {
                        Text(tr(recipient.title(s)+" ← "+(s.items[lookup]?.name ?? source.entry)+" · "+variant.label)).bold()
                        Text(tr(recipient.notice(s))).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
                    }
                    Spacer()
                    Button(tr("Aplicar comportamiento")) {
                        if s.applyBehavior(key,to:recipient) {dismiss()}
                    }.disabled(!s.canApplyBehavior(key,to:recipient)).trialTarget("Aplicar comportamiento")
                }
            } else {
                Text(tr("Esta conexión es de consulta. Vuelve al edificio para aplicar su comportamiento.")).foregroundStyle(amber)
            }
        }
        ScrollView {
            OriginalGraph(root:root,engine:s.engine) { location in
                if destination != location.key {destination=location.key}
            }
            if let view=s.player(lookup,sc,nil,nil,inspection:true) {
                view.id(key).frame(maxWidth:.infinity)
            } else if key.hasPrefix("UI-"),let route=NativeRoute.all[String(key.dropFirst(3))] {
                RecipeBrowser(route:route,name:String(key.dropFirst(3))).id(key)
            }
        }
        }
    }
}
