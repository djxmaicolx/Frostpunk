import SwiftUI

struct WinterWorkshop:View {
    @ObservedObject var s:Studio
    let source:Data
    @State private var entries=[WinterLayout.Entry]()
    @State private var tab=WinterLayout.tabs[0]
    @State private var selected=""
    @State private var proposed:WinterLayout.Edit?
    @State private var message=""
    private var layout:WinterLayout {s.extra.campaign?.winterLayout ?? WinterLayout()}
    private var visible:[WinterLayout.Entry] {
        entries.filter{layout.value($0).tab==tab}.sorted {
            let a=layout.value($0),b=layout.value($1)
            return (a.level,a.column,$0.name)<(b.level,b.column,$1.name)
        }
    }
    private func title(_ item:WinterLayout.Entry)->String {
        item.caption.isEmpty ? tr(s.engine.technologies[item.copy] ?? item.name) : item.caption
    }
    private func label(_ entry:WinterLayout.Entry)->String {
        let current=layout.value(entry)
        return "\(current.level)  ·  "+title(entry)+(layout.changes[entry.id] != nil ? "  •":"")
    }
    private func select(_ id:String) {
        selected=id
        proposed=entries.first{$0.id==id}.map(layout.value)
        message=""
    }
    private func save(_ entry:WinterLayout.Entry, _ edit:WinterLayout.Edit) {
        var next=layout
        proposed=edit
        next.changes[entry.id]=edit==entry.baseline ? nil : edit
        do {
            try next.check(entries)
            s.extra.campaign?.winterLayout=next.changes.isEmpty ? nil : next
            tab=edit.tab
            message=""
        } catch {
            message=authorText("Sin aplicar. ","Not applied. ")+tr(error.localizedDescription)
        }
    }
    private func category(_ value:Binding<String>)->some View {
        Picker(tr("Pestaña"),selection:value) {
            ForEach(WinterLayout.tabs.indices,id:\.self){i in
                Text(tr(WinterLayout.titles[i])).tag(WinterLayout.tabs[i])
            }
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:11) {
            Text(authorText("Taller de invierno","Winter workshop")).font(.custom("Georgia-Bold",size:18))
            Text(authorText("Los cambios válidos se aplican al momento. Guarda el proyecto con ⌘S. Cada mejora conserva sus requisitos y su icono original.","Valid changes apply immediately. Save the project with ⌘S. Upgrades keep their requirements and original icon.")).foregroundStyle(ice).fixedSize(horizontal:false,vertical:true)
            category(Binding(get:{tab},set:{v in tab=v;select(visible.first?.id ?? "")})).pickerStyle(.segmented)
            Picker(tr("Investigación"),selection:Binding(get:{selected},set:select)) {
                if visible.isEmpty { Text("—").tag("") }
                ForEach(visible) {entry in Text(label(entry)).tag(entry.id)}
            }
            if let entry=entries.first(where:{$0.id==selected}),let proposed {
                let parents=entries.filter{entry.parents.contains($0.id)}.map(title)
                if !parents.isEmpty {
                    Text(tr("Requiere")+" · "+parents.joined(separator:", ")).foregroundStyle(ice)
                }
                if entry.fixed {
                    Text(authorText("El aviso y la estación se alternan en la misma casilla. Ajusta la entrega en Estación y comercio.","The notice and station alternate in the same slot. Adjust delivery under Station and trade.")).foregroundStyle(dim)
                } else {
                    form(entry,Binding(get:{self.proposed ?? proposed},set:{save(entry,$0)}))
                }
            }
            if !message.isEmpty {Text(message).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)}
            if !layout.changes.isEmpty {
                Button(authorText("Restaurar el árbol de invierno","Restore the winter tree")) {
                    if dialog(tr("Restaurar el árbol de invierno"),tr("Se perderán los cambios del árbol de invierno."),tr("Restaurar")) {
                        s.extra.campaign?.winterLayout=nil
                        select(visible.first?.id ?? "")
                    }
                }
            }
        }.padding(16).card().onAppear {
            do {
                guard let doc=try JSONSerialization.jsonObject(with:source) as? WinterLayout.Row else {throw Problem("Falta la receta de invierno.")}
                entries=try WinterLayout.entries(doc)
                select(visible.first?.id ?? "")
                try layout.check(entries)
            } catch {message=tr(error.localizedDescription)}
        }
    }
    private func form(_ entry:WinterLayout.Entry,_ edit:Binding<WinterLayout.Edit>)->some View {
        let value=edit.wrappedValue
        let base=entry.baseline
        let candidates=entries.filter{!$0.fixed && $0.id != entry.id && !entry.parents.contains($0.id) && layout.value($0).tab==value.tab && layout.value($0).level<value.level}
        return VStack(alignment:.leading,spacing:10) {
            Divider()
            Text(authorText("Original","Original")+" · "+tr("Nivel")+" \(base.level)  ·  "+tr("Columna")+" \(base.column)  ·  \(base.hours) h  ·  \(base.wood) "+tr("Madera")+"  ·  \(base.steel) "+tr("Acero")).font(.callout).foregroundStyle(dim)
            HStack(spacing:18) {
                category(edit.tab)
                Stepper(tr("Nivel")+" \(value.level)",value:edit.level,in:0...5).fixedSize()
                Stepper(tr("Columna")+" \(value.column)",value:edit.column,in:1...19).fixedSize()
            }
            HStack(spacing:18) {
                Stepper("\(value.hours) h",value:edit.hours,in:1...240).fixedSize()
                LabeledContent(tr("Madera")) {TextField("",value:edit.wood,format:.number).frame(width:64)}
                LabeledContent(tr("Acero")) {TextField("",value:edit.steel,format:.number).frame(width:64)}
            }
            Picker(authorText("Requisito adicional","Extra prerequisite"),selection:edit.extra) {
                Text(tr("Ninguno")).tag(String?.none)
                ForEach(candidates){item in Text(label(item)).tag(Optional(item.id))}
                if let extra=value.extra,!candidates.contains(where:{$0.id==extra}) {
                    Text(authorText("Revisar el requisito","Review prerequisite")).tag(Optional(extra))
                }
            }
            HStack {
                if value != layout.value(entry) {
                    if let slot=layout.closestSlot(to:value,for:entry,in:entries) {
                        Button(authorText("Usar columna libre \(slot.column)","Use free column \(slot.column)")){save(entry,slot)}
                    }
                    Button(tr("Cancelar")){select(entry.id)}
                }
                Button(authorText("Restaurar investigación","Restore technology")){save(entry,base)}.disabled(value==base && layout.value(entry)==base)
            }
        }
    }
}
