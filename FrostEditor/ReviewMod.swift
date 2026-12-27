import SwiftUI

struct ReviewMod:View {
    @ObservedObject var s:Studio
    private var valid:Bool {s.validationStamp == s.revision}
    private var title:String {
        if s.busy { return authorText("Comprobando…","Checking…") }
        if s.validationFailed { return authorText("Revisa el informe","Review the report") }
        if valid { return authorText("Paquete validado","Package validated") }
        return authorText("Pendiente de validar","Awaiting validation")
    }
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:16) {
                VStack(alignment:.leading,spacing:4) {
                    Text(authorText("PROBAR Y EXPORTAR","TEST AND EXPORT")).captionStyle()
                    Text(s.projectLabel).font(.custom("Baskerville",size:30)).lineLimit(1)
                }
                Spacer()
                Text(s.dirty ? tr("Cambios sin guardar") : s.workURL?.lastPathComponent ?? tr("Proyecto nuevo"))
                    .foregroundStyle(s.dirty ? treeGold : treeSilver).lineLimit(1).truncationMode(.middle)
                Button(tr("Guardar proyecto")){s.saveWorkspace()}.buttonStyle(GameButton()).keyboardShortcut("s")
            }.padding(.horizontal,28).frame(height:81).background(GameSurface(texture:"ice"))
            Divider()
            HStack(spacing:0) {
                ScrollView {
                    VStack(alignment:.leading,spacing:15) {
                        pending
                        changes
                        local
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(25)
                }
                Divider()
                VStack(alignment:.leading,spacing:12) {
                    ScrollView {
                        VStack(alignment:.leading,spacing:14) {
                            Label(title,systemImage:s.busy ? "clock" : valid ? "checkmark.seal" : "doc.text.magnifyingglass")
                                .font(.custom("Georgia",size:21)).foregroundStyle(valid ? treeSilver:treeGold)
                            Text(tr(s.profileLabel)).font(.headline)
                            if let warning=s.developmentNotice {
                                Text(tr(warning)).foregroundStyle(treeGold)
                            } else if let campaign=s.extra.campaign {
                                Text(campaign.site ? authorText("Exporta una carpeta separada con el ID de la beta. No instales ambas juntas.","Export a separate folder with the beta ID. Do not install both at once.") : authorText("La campaña se instala aparte. Prueba las decisiones en una partida nueva.","Install this campaign separately. Test its choices in a new game.")).foregroundStyle(treeGold)
                            }
                            if s.busy { ProgressView().controlSize(.small) }
                            if !s.validationSummary.isEmpty && !s.busy {
                                Text(tr(s.validationSummary)).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                            }
                            if !s.report.isEmpty && s.report != s.validationSummary && s.report != "Pendiente de validar" {
                                Text(tr(s.report)).foregroundStyle(ice).textSelection(.enabled)
                            }
                            Divider()
                            Text(authorText("La validación comprueba los archivos. La simulación local no confirma el comportamiento en partida.","Validation checks files. Local simulation cannot confirm gameplay.")).foregroundStyle(treeSilver)
                            Button(s.trial.active ? authorText("Volver a la simulación","Resume simulation") : authorText("Simular ciudad","Simulate city")) {
                                if !s.trial.active {s.beginTrial()}
                                if s.trial.active {s.section = .map}
                            }.buttonStyle(GameButton())
                            if s.developmentNotice == nil && s.extra.campaign == nil {
                                Button(authorText("Pruebas en Frostpunk y consola…","Game tests and console…")) {s.workshopTab=3;s.section = .workshop}
                            }
                            if s.extra.customGround != nil { Button(tr("Escena suelta…")){s.cook(.scene)} }
                        }.frame(maxWidth:.infinity,alignment:.leading).lineSpacing(3)
                    }
                    Divider()
                    Text(authorText("Se exportan los cambios aplicados. Conserva el .frostmod para seguir editando.","Export includes applied changes. Keep your .frostmod to continue editing.")).font(.callout).foregroundStyle(treeSilver)
                    HStack {
                        Button(tr("Validar mod")) {s.cook(.check)}.buttonStyle(GameButton(primary:!valid))
                        Button(s.developmentNotice == nil ? tr(s.campaignExport) : tr("Exportar ZIP de prueba…")) {s.cook(.zip)}.buttonStyle(GameButton(primary:valid))
                    }
                }.padding(24).frame(width:415).background(treeBlack)
            }
        }.disabled(s.busy)
    }
    private func heading(_ es:String,_ en:String)->some View {
        Text(authorText(es,en)).font(.custom("Georgia",size:21))
    }
    private func line(_ label:String,_ detail:String, _ action:@escaping ()->Void)->some View {
        Button(action:action) {
            HStack {
                Text(label).fontWeight(.medium).lineLimit(2)
                Spacer()
                Text(detail).foregroundStyle(treeSilver).lineLimit(2).multilineTextAlignment(.trailing)
                Image(systemName:"chevron.right").foregroundStyle(ice)
            }.padding(12).background(treeBlue.opacity(0.65)).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    @ViewBuilder private var pending:some View {
        if s.extra.pendingBlocks > 0 {
            heading("Borradores sin aplicar","Unapplied drafts")
            Text(authorText("Estos cambios quedan fuera de la entrega. Abre cada lienzo y pulsa Aplicar al mod.","These changes are excluded. Open each canvas and click Apply to mod.")).foregroundStyle(treeGold)
            if s.extra.blocks?.pending == true {
                line(s.active,tr("Bloques")){s.openProjectBlocks()}
            }
            ForEach(s.extra.definitions.filter{s.extra.typeBlocks?[$0.id]?.pending == true}) { type in
                line(type.blockName,tr("Bloques")){s.openTypeBlocks(type)}
            }
        }
    }
    @ViewBuilder private var changes:some View {
        HStack {
            heading("Cambios del proyecto","Project changes")
            Spacer()
            if !s.scenePast.isEmpty || !s.sceneFuture.isEmpty {
                Button {s.undo()} label:{Label(tr("Deshacer"),systemImage:"arrow.uturn.backward")}
                    .disabled(s.scenePast.isEmpty || s.trial.active)
                    .help(authorText("Deshacer edición de objetos, modelos y edificios","Undo object, model and building edits"))
                Button {s.undo(true)} label:{Image(systemName:"arrow.uturn.forward")}
                    .accessibilityLabel(tr("Rehacer")).help(tr("Rehacer"))
                    .disabled(s.sceneFuture.isEmpty || s.trial.active)
            }
        }
        Text(s.changeSummary).foregroundStyle(treeSilver)
        if s.changeSummary.hasPrefix("0 ") && s.extra.pendingBlocks == 0 {
            Text(authorText("Elige una tarea en Crear y aplica al menos un cambio antes de exportar.","Choose a task in Create and apply at least one change before exporting.")).foregroundStyle(ice)
        }
        ForEach(s.work.order,id:\.self) { owner in
            if let mod=s.project.mods[owner] {
                Text(owner+"  ·  "+mod.version).captionStyle()
                ForEach(mod.changes.keys.sorted(),id:\.self) { key in
                    let id=String(key.prefix(32))
                    if let item=s.items[id],let field=item.fields.first(where:{$0.key(id)==key}),let value=mod.changes[key] {
                        line(tr(item.name)+" · "+tr(field.title),number(value.before)+" → "+number(value.after)) {
                            s.active=owner;s.selected=nil;s.selectItem(id)
                        }
                    }
                }
            }
        }
        ForEach(s.extra.definitions){type in
            HStack {
                line(s.typeLabel(type),type.base.isEmpty ? authorText("Falta elegir función","Choose a behavior") : authorText("Edificio nuevo","New building")){s.openType(type)}
                EraseTypeButton(s:s,type:type)
            }
            if let original=s.engine.buildings[type.base]?.variant(type.scenario) {
                ForEach(type.costs.keys.sorted(),id:\.self) { key in
                    if let before=original.costs[key],let now=type.costs[key],before != now {
                        line(tr(resources[key] ?? key),number(before)+" → "+number(now)){s.openType(type)}
                    }
                }
            }
        }
        sceneItems
        ForEach(SystemRecipe.catalog.filter{s.extra.systems?[$0.id] != nil}) { row in
            if let v=s.extra.systems?[row.id] {
                line(tr(row.name),row.display(row.before)+" → "+row.display(v)){s.launch(.systems);s.systemID=row.id}
            }
        }
        if s.extra.campaign != nil {line(tr("Campaña personalizada"),tr("Guía")){s.section = .guide}}
        if s.maps.now.hasContent || s.extra.customGround != nil || !s.extra.instances.isEmpty || !s.extra.brushes.isEmpty {
            line(tr("Mapa"),tr(s.city.name(s.mode))){s.section = .map}
        }
        if s.extra.treeCount>0 {
            HStack {
                Text(tr("Árboles y eventos")+" · \(s.extra.treeCount)")
                Spacer()
                ForEach([SectionID.laws,.research,.events],id:\.self){section in
                    Button(section.toolLabel){s.section=section}
                }
            }
        }
        if s.extra.includesMenu {line(tr("Menú"),tr("Editar")){s.section = .menu}}
        if s.extra.blocks != nil || s.extra.behaviors != nil {
            line(tr("Bloques"),s.active){s.openProjectBlocks()}
        }
        Button(authorText("Seguir creando","Continue creating")) {s.section = .create}.buttonStyle(GameButton())
    }
    @ViewBuilder private var sceneItems:some View {
        let objects=s.design.objects+s.extra.instances
        if !objects.isEmpty {
            DisclosureGroup(authorText("Objetos en el mapa","Map objects")+" · \(objects.count)") {
                LazyVStack(spacing:6) {
                    ForEach(objects) { item in
                        HStack {
                            line(item.name,"X "+number(item.pos[0])+" · Z "+number(item.pos[1])){s.showInstance(item)}
                            ErasePlacedButton(s:s,id:item.id,name:item.name)
                        }
                    }
                }
            }
        }
        if !s.extra.assets.isEmpty {
            DisclosureGroup(authorText("Modelos e imágenes del proyecto","Project models and images")+" · \(s.extra.assets.count)") {
                LazyVStack(spacing:6) {
                    ForEach(s.extra.assets) { asset in
                        HStack {
                            line(asset.name, String(asset.id.prefix(6))) {
                                s.assetSelection=asset.id;s.workshopTab=2;s.section = .workshop
                            }
                            EraseAssetButton(s:s,asset:asset,compact:true)
                        }
                    }
                }
            }
        }
    }
    @ViewBuilder private var local:some View {
        let items=s.work.excluded(s.engine)
        if !items.isEmpty {
            Divider()
            heading("Solo en el proyecto","Project only")
            Text(items.map{tr($0)}.joined(separator:" · ")).foregroundStyle(treeGold).textSelection(.enabled)
        }
    }
}
