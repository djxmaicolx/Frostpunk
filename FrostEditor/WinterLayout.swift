import Foundation

struct WinterLayout:Codable,Equatable {
    typealias Row=[String:Any]
    static let tabs=["78db631b668154f09a0bd31924c8f435","5f5d821ca7905eb4870f14746fa1f16c","9d296db4f2465a05acafe8cb1b111684"]
    static let titles=["Economía","Calefacción","Industria"]
    static let tiers=["ae4ab761365f5bbefd4822639a66ddf5","ef520220d07ff699554142aa88c6647c",
                      "674ec59d62a6189d824c924030314da9","96557513559e5c9fc44d4409e3849779","6e2924ed908f5d8dac4365de9c73710d"]
    struct Edit:Codable,Equatable {
        var tab:String, column:Int, level:Int, hours:Int, wood:Int, steel:Int
        var extra:String?
    }
    var changes=[String:Edit]()
    struct Entry:Identifiable {
        let id:String,copy:String,name:String,caption:String,parents:[String],baseline:Edit
        var fixed:Bool { name=="Site113_RailwayPlan" || name=="Site113_WaitingForPlan" }
    }
    static func entries(_ doc:Row) throws -> [Entry] {
        let error=Problem("Faltan datos de la investigación de invierno. Comprueba la referencia v28 o v27 y la biblioteca.")
        guard let rows=doc["trees"] as? [Row] else {throw error}
        let language=EditorLanguage.shared.english ? "781880b4":"93d6426a"
        let localized=(doc["localization"] as? [String:[String:String]])?[language] ?? [:]
        return try rows.compactMap {row -> Entry? in
            guard row["type"] as? String=="tech",let fields=row["set"] as? Row,
                  let tab=fields["tab"] as? String,tabs.contains(tab) else {return nil}
            guard let id=row["id"] as? String,let copy=row["copy"] as? String,let name=fields["name"] as? String,
                  let cell=fields["cell"] as? [Int],cell.count==2,let needs=fields["needs"] as? [Row] else {throw error}
            let merged=TemplateArt.row("tech",copy).merging(fields){_,value in value}
            guard let hours=merged["hours"] as? NSNumber,let costs=merged["cost"] as? [[Any]] else {throw error}
            var price=[String:Int]()
            for cost in costs {
                guard cost.count==2, let key=cost[0] as? String, ["Wood","Steel"].contains(key), let n=cost[1] as? Int else {throw error}
                price[key]=n
            }
            let key=(fields["texts"] as? [String])?.first ?? ""
            let caption=localized[String(key.dropFirst())] ?? ""
            let start=Edit(tab:tab,column:cell[0],level:cell[1]/2,hours:hours.intValue,wood:price["Wood"] ?? 0,steel:price["Steel"] ?? 0)
            return Entry(id:id,copy:copy,name:name,caption:caption,parents:needs.compactMap{$0["id"] as? String},baseline:start)
        }
    }
    func value(_ entry:Entry)->Edit { changes[entry.id] ?? entry.baseline }
    func closestSlot(to edit:Edit,for entry:Entry,in list:[Entry])->Edit? {
        guard (1...19).contains(edit.column) else {return nil}
        var next=self, trial=edit
        let columns=(1...19).sorted {abs($0-edit.column)<abs($1-edit.column)}
        for column in columns where column != edit.column {
            trial.column=column
            next.changes[entry.id]=trial
            if (try? next.check(list)) != nil {return trial}
        }
        return nil
    }
    func check(_ list:[Entry]) throws {
        let known=Set(list.map(\.id))
        guard known.count==list.count,Set(changes.keys).isSubset(of:known) else {throw Problem("Investigación de invierno desconocida o duplicada.")}
        let index=Dictionary(uniqueKeysWithValues:list.map{($0.id,$0)})
        for entry in list {
            let item=value(entry)
            guard Self.tabs.contains(item.tab),(1...19).contains(item.column),(0...5).contains(item.level),
                  entry.fixed ? item==entry.baseline : ((1...240).contains(item.hours) && (0...9999).contains(item.wood) && (0...9999).contains(item.steel))
            else {throw Problem("Revisa el nivel, la columna, el tiempo y los recursos. Los dos estados del plano están vinculados.")}
            if let extra=item.extra {
                guard let parent=index[extra], !parent.fixed,!entry.parents.contains(extra),
                      value(parent).level<item.level,value(parent).tab==item.tab else {
                    throw Problem("El requisito adicional debe estar en una fila anterior de la misma pestaña.")
                }
            }
            for p in entry.parents {
                guard let parent=index[p] else {continue}
                let upstream=value(parent)
                guard upstream.level<item.level ||
                    (upstream.level==item.level && parent.baseline.level==entry.baseline.level)
                else {throw Problem("Coloca la mejora debajo de la tecnología que necesita.")}
            }
            for other in list where other.id<entry.id && !(entry.fixed && other.fixed) {
                let b=value(other)
                if item.tab==b.tab && item.level==b.level && abs(item.column-b.column)<2 {
                    throw Problem("Ya hay una investigación en ese espacio. Deja dos posiciones de separación entre centros.")
                }
            }
        }
    }
    func apply(to doc:inout Row) throws {
        let list=try Self.entries(doc)
        try check(list)
        guard var trees=doc["trees"] as? [Row] else {throw Problem("Falta el árbol de invierno.")}
        for i in trees.indices {
            guard let id=trees[i]["id"] as? String,let change=changes[id],
                  let entry=list.first(where:{$0.id==id}),var fields=trees[i]["set"] as? Row else {continue}
            let original=entry.baseline
            if original.tab != change.tab {fields["tab"]=change.tab}
            if original.level != change.level || original.column != change.column {
                fields["cell"]=[change.column,change.level*2]
            }
            if original.hours != change.hours {fields["hours"]=Double(change.hours)}
            if original.wood != change.wood || original.steel != change.steel {
                var cost=[[Any]]()
                if change.wood>0 {cost.append(["Wood",change.wood])}
                if change.steel>0 {cost.append(["Steel",change.steel])}
                fields["cost"]=cost
            }
            if var needs=fields["needs"] as? [Row] {
                func requirement(_ key:String)->Row {["kind":"FrostpunkTechnologyRequirement","id":key]}
                if original.level != change.level {
                    needs.removeAll{Self.tiers.contains($0["id"] as? String ?? "")}
                    if change.level>0 {needs.append(requirement(Self.tiers[change.level-1]))}
                }
                if let extra=change.extra {needs.append(requirement(extra))}
                fields["needs"]=needs
            }
            trees[i]["set"]=fields
        }
        doc["trees"]=trees
    }
}
