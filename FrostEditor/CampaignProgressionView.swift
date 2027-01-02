import SwiftUI

struct CampaignProgressionView:View {
    @ObservedObject var s:Studio
    let tree:CampaignTree
    @State private var page=0
    @State private var filter=""
    @State private var changesOnly=false
    @State private var pending:String?
    @Binding var initialList:Bool

    private var edit:CampaignProgression {s.extra.campaign?.progression ?? CampaignProgression()}
    private var explicit:Bool {edit.explicitStart || s.extra.campaign?.laws.isEmpty == false}
    private var signed:Set<String> {explicit ? (s.extra.campaign?.laws ?? []) : tree.signed}
    private var locked:Set<String> {edit.blocked ?? tree.locked}
    private var techNames:[String:String] {ProjectTreeBlocks.shared.names["tech"] ?? [:]}
    private var lawNames:[String:String] {ProjectTreeBlocks.shared.names["law"] ?? [:]}
    private var starting:Set<String> {Set(s.rules.researched)}
    private func update(_ change:(inout CampaignProgression)->Void) {
        var next=edit
        change(&next)
        s.extra.campaign?.progression=next.unchanged ? nil : next
    }
    private func changeLaw(_ id:String,_ start:Bool)->Binding<Bool> {
        Binding(get:{(start ? signed : locked).contains(id)},set:{on in
            var list=start ? signed : locked
            if on {list.insert(id)} else {list.remove(id)}
            if start {
                update{$0.explicitStart=true}
                s.extra.campaign?.laws=list
            } else {update{$0.blocked=list==tree.locked ? nil : list}}
        })
    }
    private func restore(_ key:String) {
        let needed=tree.affected(key,restoring:true)
        update{$0.omitted.subtract(needed)}
    }
    private func hide(_ keys:Set<String>) {update{$0.omitted.formUnion(keys)}}
    private func techRow(_ key:String)->some View {
        let hidden=edit.omitted.contains(key)
        let branch=tree.affected(key,restoring:false).subtracting(edit.omitted)
        let required = !branch.isDisjoint(with:starting)
        let last = branch.count+edit.omitted.count >= tree.roster.count
        return HStack {
            Toggle(tr(techNames[key] ?? key),isOn:Binding(get:{!edit.omitted.contains(key)},set:{show in
                if show {restore(key)}
                else if branch.count>1 {pending=key}
                else {hide(branch)}
            })).disabled(!hidden && (required || last))
            Spacer()
            if !hidden && required {
                Text(starting.contains(key) ? authorText("Al inicio","Starting") : authorText("Necesaria al inicio","Required at start")).foregroundStyle(ice)
            } else if hidden {
                Text(authorText("Oculta","Hidden")).foregroundStyle(dim)
            } else if branch.count>1 {
                Text(authorText("\(branch.count-1) dependientes","\(branch.count-1) dependent")).foregroundStyle(dim)
            }
        }
    }
    private func lawRow(_ key:String)->some View {
        HStack {
            Text(tr(lawNames[key] ?? key))
            Spacer()
            Toggle(authorText("Firmada","Signed"),isOn:changeLaw(key,true)).disabled(locked.contains(key) && !signed.contains(key))
            Toggle(authorText("Bloqueada","Locked"),isOn:changeLaw(key,false)).disabled(signed.contains(key) && !locked.contains(key))
        }
    }
    private var list:[String] {
        let tech=page==0
        let names=tech ? techNames : lawNames
        let changed=tech ? edit.omitted : signed.symmetricDifference(tree.signed).union(locked.symmetricDifference(tree.locked))
        let ids=tech ? tree.roster : (ProjectTreeBlocks.shared.options["law"] ?? []).map{$0.0}
        return ids.filter{key in
            if changesOnly && !changed.contains(key) {return false}
            let name=names[key] ?? key
            if !tech && name.hasPrefix("[NOT USED]") && !locked.contains(key) && !signed.contains(key) && !changed.contains(key) {return false}
            return filter.isEmpty || tr(name).localizedStandardContains(filter) || name.localizedStandardContains(filter)
        }.sorted{tr(names[$0] ?? $0).localizedStandardCompare(tr(names[$1] ?? $1)) == .orderedAscending}
    }
    private var issue:String? {
        var tech=[String:Any](),book=[String:Any]()
        do {try tree.apply(edit,laws:s.extra.campaign?.laws ?? [],researched:starting,tech:&tech,book:&book);return nil}
        catch {return error.localizedDescription}
    }
    @ViewBuilder private var overview:some View {
        if page==0 {
            let count=tree.roster.count-edit.omitted.count
            HStack {
                Text(authorText("\(count) de \(tree.roster.count) disponibles · \(starting.count) al inicio",
                                "\(count) of \(tree.roster.count) available · \(starting.count) at start")).foregroundStyle(ice)
                Spacer()
                Button(tr("Elegir tecnologías…")){initialList=true}
            }
            Text(authorText("Marca lo que se podrá investigar en el Taller. Para ocultar una tecnología inicial, quítala primero de la selección de inicio.",
                            "Check what can be researched in the Workshop. To hide a starting technology, remove it from the starting selection first.")).foregroundStyle(dim)
        } else {
            Text(authorText("\(signed.count) firmadas · \(locked.count) bloqueadas","\(signed.count) signed · \(locked.count) locked")).foregroundStyle(ice)
            Text(authorText("Una ley bloqueada no se puede firmar. Las demás conservan los requisitos de su libro. Puedes empezar sin leyes firmadas.",
                            "A locked law cannot be signed. Other laws keep their book requirements. You can start with no signed laws.")).foregroundStyle(dim)
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Picker("",selection:$page) {
                Text(authorText("Taller","Workshop")).tag(0)
                Text(authorText("Libro de leyes","Book of Laws")).tag(1)
            }.labelsHidden().pickerStyle(.segmented).onChange(of:page){_,_ in filter="";changesOnly=false}
            overview
            if let issue {Text(issue).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)}
            HStack {
                TextField(authorText("Buscar por nombre","Search by name"),text:$filter)
                Toggle(authorText("Solo cambios","Changes only"),isOn:$changesOnly)
            }
            let rows=list
            ScrollView {
                LazyVStack(alignment:.leading,spacing:9) {
                    if rows.isEmpty {Text(authorText("Sin coincidencias","No matches")).foregroundStyle(dim)}
                    ForEach(rows,id:\.self){key in
                        if page==0 {techRow(key)} else {lawRow(key)}
                        Divider()
                    }
                }.padding(6)
            }.frame(height:205).id(page)
            if page==0 {
                Button(authorText("Recuperar ramas ocultas","Restore hidden branches")){update{$0.omitted=[]}}.disabled(edit.omitted.isEmpty)
            } else {
                Button(authorText("Restaurar las leyes de la base","Restore original laws")){
                    s.extra.campaign?.laws=[]
                    update{$0.blocked=nil;$0.explicitStart=false}
                }.disabled(!explicit && edit.blocked==nil)
            }
        }.alert(authorText("¿Ocultar la rama completa?","Hide the entire branch?"),isPresented:Binding(get:{pending != nil},set:{if !$0 {pending=nil}}),presenting:pending) {key in
            Button(authorText("Ocultar rama","Hide branch")){hide(tree.affected(key,restoring:false))}
            Button(tr("Cancelar"),role:.cancel){}
        } message:{key in
            let keys=tree.affected(key,restoring:false).subtracting(edit.omitted)
            let example=keys.map{tr(techNames[$0] ?? $0)}.sorted().prefix(6).joined(separator:", ")
            Text(authorText("Se ocultarán \(keys.count) tecnologías. ","This hides \(keys.count) technologies. ")+example+(keys.count>6 ? "…" : ""))
        }
    }
}
