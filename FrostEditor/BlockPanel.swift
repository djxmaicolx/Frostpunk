import SwiftUI
import AppKit

struct BlocksPane: View {
    @StateObject private var session: BlockSession
    init(studio: Studio) {
        _session = StateObject(wrappedValue: BlockSession(studio))
    }

    var body: some View {
        VStack(spacing: 0) {
            if session.catalog == nil {
                Text(tr(session.message)).padding()
            } else {
                BlockToolbar(s: session)
                Divider()
                HStack(spacing: 0) {
                    BlockSurface(s: session).clipped()
                    if session.preview {
                        Divider()
                        VStack(spacing:0) {
                            Picker(tr("Inspector"),selection:$session.inspector) {
                                Text(tr("Guía")).tag(0)
                                Text(tr("Simular")).tag(1)
                                Text(tr("Código")).tag(2)
                            }.pickerStyle(.segmented).labelsHidden().padding(.horizontal,14).padding(.top,12)
                            if session.inspector == 2 { BlockPreview(s:session) }
                            else if session.inspector == 1 {
                                if let output = session.output, !output.lab.isEmpty {
                                    BlockRehearsal(lab:output.lab).id(output.lab)
                                } else {
                                    VStack(spacing:14) {
                                        Image(systemName:"play.circle").font(.largeTitle).foregroundStyle(amber)
                                        Text(tr("Prueba los eventos del lienzo")).font(.headline)
                                        Text(tr("Añade un evento y encaja una acción dentro. Puedes empezar con un aviso de escasez.")).foregroundStyle(ice)
                                        Button(tr("Añadir aviso de escasez")) { session.start(.low) }
                                    }.multilineTextAlignment(.center).padding(16).frame(maxHeight:.infinity)
                                }
                            } else { BlockGuide(s:session) }
                        }.frame(width:268)
                    }
                }
                Divider()
                BlockReport(studio:session.studio)
                HStack(spacing: 10) {
                    Image(systemName: session.failed ? "exclamationmark.triangle.fill" : "info.circle")
                    Text(tr(session.message)).lineLimit(2).help(tr(session.message))
                    Spacer()
                    if session.orphanCount > 0 {
                        Text(tr("Pilas sueltas · \(session.orphanCount)")).help(tr("Sin un inicio no se ejecutan."))
                    }
                    if session.studio.extra.pendingBlocks > (session.stored?.pending == true ? 1 : 0) {
                        Text(tr("Otros destinos sin aplicar")).foregroundStyle(amber)
                    }
                    if session.stored?.pending == true { Text(tr("Borrador sin aplicar")).foregroundStyle(.orange) }
                }
                .font(.system(size: 12,weight: .medium)).foregroundStyle(session.failed ? Color.orange : ice)
                .padding(.horizontal,16).frame(height:38)
            }
        }
        .background(Color(red:0.065,green:0.113,blue:0.15))
        .onAppear { session.studio.blockView = session }
        .onDisappear {
            if session.studio.blockView === session { session.studio.blockView = nil }
        }
    }
}

private struct BlockReport: View {
    @ObservedObject var studio:Studio
    var body: some View {
        if !studio.report.isEmpty && !studio.report.contains("Pendiente de validar") {
            HStack {
                Text(tr(studio.report)).lineLimit(2).textSelection(.enabled).help(tr(studio.report))
                Spacer()
                Button(tr("Ver informe")) { _ = dialog("Proyecto",studio.report) }
                Button { studio.report = "" } label: { Image(systemName:"xmark") }
            }.font(.callout).padding(.horizontal,14).padding(.vertical,6).background(soft)
        }
    }
}

private struct BlockToolbar: View {
    @ObservedObject var s: BlockSession
    func attempt(_ body: () throws -> Void) {
        do { try body() } catch { s.failure(error) }
    }
    func icon(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 17) }
            .help(tr(label)).accessibilityLabel(tr(label))
    }

    var target: some View {
        Menu {
            Button(tr("Mod completo · " + s.studio.active + (s.studio.extra.blocks?.pending == true ? " · Borrador" : ""))) { s.studio.openProjectBlocks() }
            if !s.studio.extra.definitions.isEmpty {
                Divider()
                ForEach(s.studio.extra.definitions) { type in
                    Button(type.blockName + (s.studio.extra.typeBlocks?[type.id]?.pending == true ? " · "+tr("Borrador") : "")) {
                        s.studio.openTypeBlocks(type)
                    }
                }
            }
            Divider()
            Button(tr("Crear edificio…")) { s.studio.createBuilding() }
            Button(tr("Importar modelo…")) { s.studio.section = .workshop; s.studio.workshopTab = 2; s.studio.importAsset() }
        } label: {
            Label(s.item?.blockName ?? tr("Mod completo")+" · " + s.studio.active, systemImage:s.item == nil ? "shippingbox":"building.2")
                .lineLimit(1).truncationMode(.middle)
        }.frame(width:215).help(tr("Elige qué quieres programar"))
    }

    var documents: some View {
        Menu(tr("Lienzo")) {
            Button(tr("Nuevo")) {
                if s.discard() { attempt { s.replace(try s.catalog.project([:], owner: s.studio.active)) } }
            }
            if s.building == nil {
                Button(tr("Desde proyecto")) {
                    if dialog("¿Reconstruir el lienzo?", "Se convertirán los cambios de edificios y recetas. Guarda una copia si necesitas conservar otros bloques.", "Reconstruir") {
                        attempt { try s.loadProject(rebuild:true) }
                    }
                }
                Menu(tr("Ejemplos de catálogo")) {
                    ForEach(["Tent","Depot","Kitchen","WinterBalance"],id:\.self) { name in
                        Button(tr(["Tent":"Carpa","Depot":"Depósito","Kitchen":"Cocina","WinterBalance":"Balance de invierno"][name]!)) {
                            if s.discard() { attempt { try s.example(name) } }
                        }
                    }
                }
            }
            Divider()
            Button(tr("Abrir bloques…")) { attempt { try s.open() } }
            Button(tr("Guardar copia de los bloques…")) { attempt { try s.save(copy:true) } }
            Toggle(tr("Mostrar bloques avanzados"),isOn:$s.advanced)
            Divider()
            Button(tr("Descartar borrador…")) {
                if dialog("¿Descartar este borrador?", "Se conservarán los cambios aplicados y se recuperará el último lienzo aplicado disponible.", "Descartar") {
                    attempt { try s.revertDraft() }
                }
            }.disabled(s.stored?.pending != true)
            Button(tr("Desvincular lo aplicado…")) { s.confirmDetach() }.disabled(s.stored == nil)
            Button(tr("Retirar cambios del lienzo…")) {
                if dialog("¿Retirar los cambios?", "Se retirarán los campos y programas vinculados a este destino y se reconstruirá el lienzo.", "Retirar") {
                    attempt { try s.clear() }
                }
            }.disabled(s.stored == nil)
        }.fixedSize()
    }

    var tools: some View {
        HStack(spacing:8) {
            Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
            TextField(tr("Buscar bloques…"),text:$s.search).textFieldStyle(.plain)
                .frame(width:155).onSubmit { s.canvas?.findNext() }
            if !s.search.isEmpty {
                icon("xmark.circle","Limpiar búsqueda") { s.search = "" }.buttonStyle(.plain)
            }
            Spacer()
            if let title = s.focusTitle {
                Button { s.focus = nil } label: { Label(tr(title),systemImage:"xmark.circle.fill").lineLimit(1) }
                    .buttonStyle(.plain).foregroundStyle(amber).help(tr("Quitar el filtro de " + title))
            }
            Spacer()
            icon("arrow.uturn.backward","Deshacer") { s.undo(false) }.disabled(!s.canUndo)
            icon("arrow.uturn.forward","Rehacer") { s.undo(true) }.disabled(!s.canRedo)
            Divider().frame(height:16)
            icon("plus.square.on.square","Duplicar pila") { s.canvas?.duplicateSelection() }.disabled(s.selected == nil)
            icon("trash","Eliminar bloque") { s.canvas?.deleteSelection() }.disabled(s.selected == nil)
            Divider().frame(height:16)
            icon("minus.magnifyingglass","Alejar") { s.zoom = max(0.35,s.zoom/1.15) }
            Button(tr("\(Int((s.zoom*100).rounded())) %")) { s.canvas?.resetView() }
                .help(tr("Volver al inicio")).monospacedDigit()
            icon("plus.magnifyingglass","Acercar") { s.zoom = min(3,s.zoom*1.15) }
            Divider().frame(height:16)
            icon(s.preview ? "sidebar.right" : "rectangle.righthalf.inset.filled","Guía y código") { s.preview.toggle() }
        }.controlSize(.small)
    }

    var body: some View {
        VStack(spacing:10) {
            HStack(spacing:9) {
                target
                if let item = s.item {
                    Button(tr("Ver ficha")) { s.studio.openType(item) }
                } else if let id = s.focus, s.scope.area == .catalog {
                    Button(tr("Ver ficha")) { s.studio.selectItem(id) }
                } else {
                    Button(tr("Ver proyecto")) { s.studio.section = .workshop; s.studio.workshopTab = 0 }
                }
                documents
                Spacer()
                Button(tr("Guardar proyecto")) { s.studio.saveWorkspace() }.keyboardShortcut("s")
                Button(tr("Aplicar al mod")) { attempt { try s.apply() } }
                    .buttonStyle(.borderedProminent).tint(.orange).disabled(!s.ready)
                Menu(tr("Validar y exportar")) {
                    Button(tr("Validar mod")) { s.studio.cook(.check) }
                    Button(tr(s.studio.campaignExport)) { s.studio.cook(.zip) }
                    Button(tr("Ver informe del proyecto")) { s.studio.section = .workshop; s.studio.workshopTab = 0 }
                }.fixedSize()
            }.controlSize(.regular)
            HStack(spacing:4) {
                ForEach(s.areas,id:\.self) { area in
                    Button {
                        s.area = area
                        s.search = ""
                        if s.scope.area != area { s.focus = nil }
                    } label: {
                        Label(tr(area == .catalog && s.building != nil ? "Mi edificio":area.rawValue),systemImage:area.symbol)
                            .font(.system(size:12,weight:.medium)).lineLimit(1)
                            .padding(.horizontal,10).padding(.vertical,7)
                            .foregroundStyle(s.area == area ? Color.black:ice)
                            .background(s.area == area ? amber:soft,in:RoundedRectangle(cornerRadius:6))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                Spacer(minLength:0)
                RuleButton(s:s)
            }
            tools
        }.padding(.horizontal,15).padding(.vertical,11)
    }
}

private struct BlockPreview: View {
    @ObservedObject var s: BlockSession
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("Vista previa")).font(.system(size:16,weight:.semibold,design:.serif))
            Picker(tr("Formato"), selection:$s.tab) {
                Text(tr("JSON")).tag(0)
                Text(tr("Lua")).tag(1)
                Text(tr("Lab")).tag(2)
                Text(tr("HUD")).tag(3)
                Text(tr("Mod")).tag(4)
            }.labelsHidden().pickerStyle(.segmented).controlSize(.small)
            if s.source.isEmpty {
                VStack(spacing:14) {
                    Image(systemName: "square.stack.3d.up").font(.system(size:28)).foregroundStyle(ice)
                    Text(tr(s.output == nil ? "Elige un bloque o arrástralo al lienzo." : "Sin salida para este formato."))
                        .font(.callout).multilineTextAlignment(.center)
                    if s.output == nil {
                        Text(tr("Pulsa sobre una cantidad para cambiarla. Arrastra el fondo para desplazarte."))
                            .foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                }.padding(18).frame(maxWidth:.infinity,maxHeight:.infinity)
                    .background(Color.black.opacity(0.17),in: RoundedRectangle(cornerRadius:8))
            } else {
                ScrollView {
                    Text(s.source).font(.system(size:11,design:.monospaced)).textSelection(.enabled)
                        .foregroundStyle(ice).frame(maxWidth:.infinity,alignment:.leading).padding(10)
                }.background(Color.black.opacity(0.26),in:RoundedRectangle(cornerRadius:8))
            }
            if let id = s.selected, let node = s.graph.nodes[id] {
                if let template = s.catalog.templates[node.type] {
                    Text(tr(template.category+" · "+template.target)).font(.caption.bold())
                    Text(tr(template.verificationStatus == "experimental" ? "Experimental" :
                         template.verificationStatus == "play_verified" ? "Verificado en partida" : "Verificado en banco"))
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(tr(node.fields["LABEL"] ?? "Bloque desconocido")).lineLimit(3).textSelection(.enabled)
                }
            }
            Button(tr(["Exportar Gameplay.json…","Guardar Lua…","Guardar BehaviorLab…","Guardar HUD…","Guardar ajustes…"][s.tab])) {
                do { try s.save(copy:false) } catch { s.failure(error) }
            }.disabled(s.source.isEmpty || (s.tab == 0 && s.plan == nil))
        }.padding(14).frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}

private struct BlockSurface: NSViewRepresentable {
    @ObservedObject var s: BlockSession
    func makeNSView(context: Context) -> BlockCanvas {
        let view = BlockCanvas(s)
        s.canvas = view
        return view
    }
    func updateNSView(_ view: BlockCanvas, context: Context) {
        view.refresh()
    }
}
