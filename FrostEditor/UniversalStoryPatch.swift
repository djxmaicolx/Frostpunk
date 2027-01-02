import SwiftUI

struct UniversalStoryPatch {
    var kind="event"
    var id=""
    var field="enabled"
    var state=true
    var chance=100
    var text=""

    var fields:[String] {
        kind=="event" ? ["enabled","probability"]:["modal","display","description"]
    }
    static var labels:[String:String] {
        ["enabled":authorText("Evento activo","Event enabled"),"probability":authorText("Probabilidad","Chance"),
         "modal":authorText("Pausar el juego","Pause the game"),"display":authorText("Título","Title"),
         "description":authorText("Relato","Story")]
    }
    func result(_ extras:Extras,owner:String,restore:Bool=false) throws -> String? {
        let actions=["enabled":"ff_tree_event","probability":"ff_tree_chance","modal":"ff_tree_pause",
                     "display":"ff_tree_title","description":"ff_tree_body"]
        guard ["event","dilemma"].contains(kind),fields.contains(field),let action=actions[field],
              ProjectTreeBlocks.shared.names[kind]?[id] != nil else {
            throw Problem(authorText("Elige una entrada del catálogo.","Choose a catalogue entry."))
        }
        guard extras.blocks?.properties?.contains(where:{$0.id==id && $0.key==field}) != true else {
            throw Problem(authorText("Este campo está vinculado a Bloques. Edítalo en el lienzo.","This field is linked to Blocks. Edit it on the canvas."))
        }
        let fields=[kind.uppercased():id,"STATE":state ? "on":"off","VALUE":field=="probability" ? String(chance):text]
        let command=FBCommand(owner:owner,type:action,fields:fields)
        var trees=extras.trees
        if restore {
            guard let value=try BlockProperty.bytes(current(extras)) else {
                throw Problem(authorText("El proyecto aún no modifica este campo.","This field has no project override."))
            }
            let patch=BlockProperty(id:id,key:field,before:nil,after:value)
            _=try ProjectTreeBlocks.apply([],previous:[patch],trees:&trees)
        } else {
            _=try ProjectTreeBlocks.apply([command],previous:[],trees:&trees)
        }
        return trees
    }
    func current(_ extras:Extras)->Any? {
        typealias Row=UniversalStory.Row
        guard let raw=extras.trees,
              let doc=try? JSONSerialization.jsonObject(with:Data(raw.utf8)) as? Row,
              let rows=doc["changes"] as? [Row],let row=rows.first(where:{$0["id"] as? String==id}),
              let changes=row["set"] as? Row else {return nil}
        return changes[field]
    }
}

struct UniversalStoryPatchForm:View {
    @ObservedObject var s:Studio
    @State private var edit=UniversalStoryPatch(kind:"dilemma",field:"display")
    @State private var search=""
    @State private var status=""
    private var entries:[(String,String)] {
        let rows=ProjectTreeBlocks.shared.options[edit.kind] ?? []
        return rows.filter {search.isEmpty || $0.1.localizedStandardContains(search) || $0.0.localizedStandardContains(search)}
    }
    private var original:Any? {UniversalStory.profile.originals[edit.id]?.value(edit.field)}
    private func refresh() {
        let value=edit.current(s.extra) ?? original
        edit.state=value as? Bool ?? true
        if let n=value as? Double,(0...1).contains(n) {edit.chance=Int((100*n).rounded())}
        else {edit.chance=100}
        edit.text=(value as? [String:String])?["$text"] ?? (value as? String) ?? ""
        status=""
    }
    private func apply(_ restore:Bool) {
        do {
            let raw=try edit.result(s.extra,owner:s.active,restore:restore)
            s.treeHistory.push(raw)
            s.extra.trees=raw
            refresh()
            status=restore ? authorText("Campo restaurado.","Field restored."):authorText("Cambio aplicado al mod.","Change applied to the mod.")
            s.report=status
        } catch {status=error.localizedDescription}
    }
    private func summary(_ value:Any)->String {
        if let text=(value as? [String:String])?["$text"] {return text}
        if edit.field=="probability",let n=value as? Double {return String(format:"%.2f %%",100*n)}
        if let b=value as? Bool {return b ? authorText("Sí","Yes"):authorText("No","No")}
        return String(describing:value)
    }
    private func linked(_ value:Any)->[String] {
        if let row=value as? TemplateArt.Row {
            if let key=row["dilemma"] as? String {return [key]}
            return row.keys.sorted().flatMap{linked(row[$0] as Any)}
        }
        if let list=value as? [Any] {return list.flatMap{linked($0)}}
        return []
    }
    private func panel(_ row:TemplateArt.Row)->some View {
        let options=row["choices"] as? [TemplateArt.Row] ?? []
        let kind=row["dilemma_type"] as? Int
        func text(_ key:String)->Binding<String> {
            if edit.field==key {return $edit.text}
            var copy=edit
            copy.field=key
            return .constant(StoryIndex.string(copy.current(s.extra) ?? row[key]))
        }
        return DilemmaStage(title:text("display"),story:text("description"),
            answers:options.map{.constant(StoryIndex.string($0["text"]))},
            illustration:TemplateArt.layer(row["foreground"]),city:s.city.id,full:kind==0,expedition:kind==3,
            backdrop:kind==0 ? TemplateArt.layer(row["background"]):nil,
            lockTitle:edit.field != "display",lockStory:edit.field != "description",editableAnswers:[])
    }
    @ViewBuilder private var preview:some View {
        if edit.kind=="dilemma",let row=StoryIndex.originals.0[edit.id] {
            panel(row)
        } else {
            let event=TemplateArt.row("event",edit.id)
            let keys=linked(event)
            if let key=keys.first,let row=StoryIndex.originals.0[key] {
                panel(row)
            }
            HStack(alignment:.top,spacing:10) {
                ForEach(["triggers","conditions","effects"],id:\.self){section in
                    VStack {
                        Text(tr(["triggers":"Activación","conditions":"Condiciones","effects":"Efectos"][section] ?? section)).captionStyle()
                        let rows=event[section] as? [TemplateArt.Row] ?? []
                        ForEach(rows.indices,id:\.self){i in
                            Text((rows[i]["kind"] as? String ?? "").replacingOccurrences(of:"Frostpunk",with:""))
                                .font(.caption).multilineTextAlignment(.center)
                        }
                    }.frame(maxWidth:.infinity).padding(10).background(GamePlate(color:ice,fill:ink))
                }
            }
        }
    }

    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            Text(authorText("Cambia una propiedad del original en todas las campañas que lo usan mientras el mod esté activo. Se conservan los efectos de sus opciones.","This changes an original field in every campaign that uses it while the mod is active. The original choice effects are preserved.")).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)
            Picker("",selection:Binding(get:{edit.kind},set:{value in
                edit=UniversalStoryPatch(kind:value,field:value=="event" ? "enabled":"display")
                search="";status="";edit.id=entries.first?.0 ?? "";refresh()
            })) {
                Text(authorText("Evento","Event")).tag("event")
                Text(authorText("Dilema","Dilemma")).tag("dilemma")
            }.labelsHidden().pickerStyle(.segmented)
            TextField(authorText("Buscar por título o identificador","Search by title or identifier"),text:$search)
            let options=entries
            Text("\(options.count) "+authorText("resultados","results")).foregroundStyle(ice)
            ScrollView {
                LazyVStack(alignment:.leading,spacing:3) {
                    ForEach(options,id:\.0) {id,label in
                        Button {
                            edit.id=id;refresh()
                        } label:{
                            Text(label).lineLimit(2).frame(maxWidth:.infinity,alignment:.leading).padding(5)
                                .foregroundStyle(edit.id==id ? amber:ice)
                                .background(edit.id==id ? ice.opacity(0.13):Color.clear)
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }.frame(height:120).background(Color.black.opacity(0.24))
            if let name=ProjectTreeBlocks.shared.names[edit.kind]?[edit.id] {
                VStack(alignment:.leading,spacing:8) {
                Text(name).font(.custom("Rockwell-Bold",size:18))
                Text(edit.id).font(.system(.caption,design:.monospaced)).textSelection(.enabled).foregroundStyle(ice)
                Picker(authorText("Propiedad","Property"),selection:Binding(get:{edit.field},set:{edit.field=$0;refresh()})) {
                    ForEach(edit.fields,id:\.self) {key in Text(UniversalStoryPatch.labels[key] ?? key).tag(key)}
                }
                if let original {
                    Text(authorText("Original · ","Original · ")+summary(original)).foregroundStyle(ice).lineLimit(4)
                }
                if let current=edit.current(s.extra) {
                    Text(authorText("En el proyecto · ","In project · ")+summary(current)).foregroundStyle(ice).lineLimit(4)
                }
                switch edit.field {
                case "enabled","modal": Toggle(UniversalStoryPatch.labels[edit.field] ?? "",isOn:$edit.state)
                case "probability": Stepper("\(edit.chance) %",value:$edit.chance,in:0...100)
                default: EmptyView()
                }
                preview
                }
                HStack {
                    Button(authorText("Aplicar al mod","Apply to mod")) {apply(false)}.buttonStyle(.borderedProminent)
                    Button(tr("Abrir en Historias")) {
                        s.section = .events
                        s.treeRequest=edit.id
                        s.finishTemplate()
                    }
                    if edit.current(s.extra) != nil {Button(authorText("Restaurar original","Restore original")) {apply(true)}}
                }
            }
            if !status.isEmpty {Text(status).foregroundStyle(amber)}
        }.onAppear {if edit.id.isEmpty {edit.id=entries.first?.0 ?? "";refresh()}}
    }
}
