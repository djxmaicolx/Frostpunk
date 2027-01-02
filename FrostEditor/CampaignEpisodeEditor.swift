import SwiftUI

struct CampaignEpisodeEditor:View {
    @ObservedObject var s:Studio
    @Binding var selected:UUID?
    @State private var removed:CampaignEpisode.Removal?
    @State private var rehearsal=false
    private var items:[CampaignEpisode] {s.extra.campaign?.chapters ?? []}
    private var reserved:Int {s.extra.campaign?.universalStories?.count ?? 0}
    private var free:Int {max(0,CampaignEpisode.slots(reserved:reserved)-items.count)}

    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Button(tr("Añadir evento y dilema")) {
                    var item=CampaignEpisode()
                    if let day=items.map(\.day).max() {item.day=min(day,998)+1}
                    add([item])
                }.buttonStyle(GameButton(primary:true)).disabled(free==0)
                Spacer()
                Text(authorText("\(free) de 100 libres · \(reserved) plantillas","\(free) of 100 free · \(reserved) templates"))
                    .foregroundStyle(free==0 ? amber : dim)
            }
            if let removed {
                Button(authorText("Deshacer eliminación · ","Undo deletion · ")+removed.item.shortTitle) {
                    do {
                        s.extra.campaign?.chapters=try removed.restored(in:items,reserved:reserved)
                        edit(removed.item.id)
                        self.removed=nil
                    } catch {inform(error)}
                }
            }
            if let current=items.first(where:{$0.id==selected}) ?? items.first {
                let agenda=items.sorted { $0.sortKey<$1.sortKey }
                let problems=CampaignEpisode.review(agenda,start:s.rules)
                Picker(tr("Evento"),selection:Binding(get:{current.id},set:{edit($0)})) {
                    ForEach(agenda) {Text($0.agendaLabel).tag($0.id)}
                }
                if let issue=problems.first(where:{$0.id==current.id}) ?? problems.first {
                    HStack {
                        Text(issue.reason).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)
                        Spacer()
                        Button(authorText("Revisar (\(problems.count))","Review (\(problems.count))")) {edit(issue.id)}
                    }
                }
                Picker("",selection:$rehearsal) {
                    Text(authorText("Editar evento","Edit event")).tag(false)
                    Text(tr("Ensayar decisiones")).tag(true)
                }.labelsHidden().pickerStyle(.segmented)
                if rehearsal {
                    if problems.isEmpty {EpisodePlayback(items:agenda,edit:edit)}
                    else {Text(authorText("Corrige los avisos antes de ensayar.","Resolve the warnings before rehearsing.")).foregroundStyle(ice)}
                } else {
                    form(current,agenda:agenda)
                }
            }
        }
    }

    @ViewBuilder private func form(_ current:CampaignEpisode, agenda:[CampaignEpisode]) -> some View {
        if let parent=agenda.first(where:{$0.id==current.prerequisite}) {
            Button {edit(parent.id)} label:{Label(parent.agendaLabel,systemImage:"arrow.up.left")}
        }
        EpisodeForm(items:agenda,item:Binding(get:{items.first(where:{$0.id==current.id}) ?? current},set:{value in
            if let i=items.firstIndex(where:{$0.id==current.id}) {s.extra.campaign?.chapters[i]=value}
        })).id(current.id)
        ForEach([1,2],id:\.self) {answer in
            HStack {
                Button(authorText("Continuar respuesta \(answer)","Continue answer \(answer)")) {
                    add([current.followUp(answer)])
                }.buttonStyle(GameButton()).disabled(current.day>=999 || free==0)
                Text(current.rewardLabel(answer)).foregroundStyle(ice)
            }
            ForEach(current.continuations(agenda,answer:answer)) {child in
                Button {edit(child.id)} label:{Label(child.agendaLabel,systemImage:"arrow.turn.down.right")}
                    .padding(.leading,16)
            }
        }
        if current.day>=999 {
            Text(authorText("Las continuaciones necesitan un día libre hasta el 999.","Follow-ups need a free day on or before day 999.")).foregroundStyle(amber)
        }
        HStack {
            let count=CampaignEpisode.branchIDs(agenda,root:current.id).count
            Menu(authorText("Duplicar","Duplicate")) {
                Button(authorText("Solo este evento","This event only")) {duplicate(current,children:false)}
                if count>1 {
                    Button(authorText("Rama completa (\(count))","Entire branch (\(count))")) {duplicate(current,children:true)}
                }
            }.fixedSize().disabled(free==0)
            Spacer()
            Button(tr("Eliminar este evento"),role:.destructive) {remove(current)}
        }
        Text(authorText("Las copias empiezan tras el último día de eventos. Conservan los efectos y las fechas relativas. Los bloques siguen vinculados al original.",
                        "Copies start after the last event day. Effects and relative dates are preserved. Blocks stay linked to the original."))
            .foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
        Button(tr("Programar este evento en Bloques")) {s.openProjectBlocks(.stories,focus:current.id.uuidString)}.buttonStyle(GameButton())
    }

    private func edit(_ id:UUID) {selected=id;rehearsal=false}

    private func add(_ newItems:[CampaignEpisode]) {
        guard let first=newItems.first,free>=newItems.count else {return}
        s.extra.campaign?.chapters.append(contentsOf:newItems)
        edit(first.id)
    }

    private func duplicate(_ current:CampaignEpisode, children:Bool) {
        do {add(try CampaignEpisode.duplicates(items,root:current.id,includeChildren:children,reserved:reserved))}
        catch {inform(error)}
    }

    private func remove(_ current:CampaignEpisode) {
        do {try s.extra.checkEpisodeRemoval(current.id)}
        catch {inform(error);return}
        guard dialog(authorText("¿Eliminar el evento?","Delete event?"),current.agendaLabel,authorText("Eliminar","Delete")),
              let index=items.firstIndex(where:{$0.id==current.id}) else {return}
        removed=CampaignEpisode.Removal(item:items[index],index:index)
        s.extra.campaign?.chapters.remove(at:index)
        selected=items.dropFirst(index).first?.id ?? items.last?.id
    }
}

private struct EpisodePlayback:View {
    let items:[CampaignEpisode]
    let edit:(UUID)->Void
    @State private var answers=[UUID:Int]()
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            if let path=try? CampaignEpisode.path(items,answers:answers) {
                let done=path.filter {answers[$0.id] != nil}.count
                let totals=CampaignEpisode.balance(path,answers:answers)
                HStack {
                    Text(authorText("Decisiones tomadas · \(done) de \(path.count)","Decisions made · \(done) of \(path.count)")).bold()
                    Spacer()
                    Button(tr("Reiniciar")) {answers.removeAll()}.disabled(answers.isEmpty)
                }
                Text(tr("Elige una respuesta para ver qué eventos se abren. La simulación local muestra los cambios de reservas sin comprobar capacidad ni saldo.")).foregroundStyle(ice)
                if !totals.isEmpty {
                    Text(authorText("Balance de las decisiones","Net change from decisions")).bold()
                    Text(totals.keys.sorted().map{tr($0)+" "+String(format:"%+d",totals[$0] ?? 0)}.joined(separator:"   ·   ")).foregroundStyle(ice)
                }
                ForEach(path) {event in
                    Divider()
                    HStack {
                        Text(event.momentLabel).captionStyle()
                        Spacer()
                        Button(authorText("Editar","Edit")) {edit(event.id)}
                    }
                    Text(event.title).bold()
                    Text(event.message).fixedSize(horizontal:false,vertical:true)
                    ForEach([1,2],id:\.self) {value in
                        answer(value,event:event)
                    }
                }
            } else {
                Text(authorText("Revisa las fechas, los identificadores y las cantidades.","Check dates, identifiers and amounts.")).foregroundStyle(amber)
            }
        }.padding(16).card().onChange(of:items){_,_ in answers.removeAll()}
    }

    private func answer(_ value:Int,event:CampaignEpisode) -> some View {
        let active=answers[event.id]==value
        return Button {
            answers=CampaignEpisode.choosing(value,at:event,items:items,previous:answers)
        } label:{
            VStack(alignment:.leading,spacing:4) {
                Label(value==1 ? event.accept : event.decline,systemImage:active ? "checkmark.circle.fill":"circle")
                    .foregroundStyle(active ? amber:ice).fixedSize(horizontal:false,vertical:true)
                Text(event.rewardLabel(value)).foregroundStyle(active ? amber:ice).padding(.leading,20)
                ForEach(event.continuations(items,answer:value)) {child in
                    Text("↳ "+child.agendaLabel).foregroundStyle(dim).padding(.leading,20)
                }
            }
        }.buttonStyle(.plain)
    }
}
