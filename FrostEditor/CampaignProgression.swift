import Foundation

struct CampaignProgression:Codable,Equatable {
    var omitted=Set<String>()
    var blocked:Set<String>?
    var explicitStart=false
    var unchanged:Bool {omitted.isEmpty && blocked == nil && !explicitStart}
}

struct CampaignTree {
    typealias Row=[String:Any]
    let roster:[String]
    let signed,locked:Set<String>
    let requirements:[String:Set<String>]
    let exclusions:[String:String]

    static func read(_ data:Row,_ rows:[String:[Row]]) -> [String:CampaignTree] {
        let tech=rows["tech"] ?? [], laws=rows["law"] ?? []
        let ids=Set(tech.compactMap{$0["id"] as? String})
        let known=Set(laws.compactMap{$0["id"] as? String})
        var links=[String:Set<String>](),groups=[String:String]()
        for row in tech {
            guard let key=row["id"] as? String else {continue}
            let needs=row["needs"] as? [Row] ?? []
            links[key]=Set(needs.filter{$0["kind"] as? String == "FrostpunkTechnologyRequirement"}.compactMap{$0["id"] as? String})
        }
        for row in laws {
            if let key=row["id"] as? String,let group=row["exclusion"] as? String,!group.isEmpty {
                groups[key]=group
            }
        }
        var result=[String:CampaignTree]()
        for row in data["campaigns"] as? [Row] ?? [] {
            guard let key=row["id"] as? String, let available=row["available"] as? [String],
                  let initial=row["starting"] as? [String], let closed=row["locked"] as? [String],
                  Set(available).isSubset(of:ids),Set(initial).isSubset(of:known.union(ids)),Set(closed).isSubset(of:known) else {continue}
            var seen=Set<String>()
            result[key]=CampaignTree(roster:available.filter{seen.insert($0).inserted},
                signed:known.intersection(initial),locked:Set(closed),requirements:links,exclusions:groups)
        }
        return result
    }

    func affected(_ key:String,restoring:Bool) -> Set<String> {
        var result:Set<String>=[key]
        var pending=[key]
        let available=Set(roster)
        while let current=pending.popLast() {
            let adjacent=restoring ? (requirements[current] ?? []).intersection(available)
                : Set(roster.filter{requirements[$0]?.contains(current)==true})
            for item in adjacent where result.insert(item).inserted {pending.append(item)}
        }
        return result
    }

    func apply(_ edit:CampaignProgression,laws:Set<String>,researched:Set<String>,
               tech:inout Row,book:inout Row) throws {
        let labels=ProjectTreeBlocks.shared.names["law"] ?? [:]
        let start=edit.explicitStart || !laws.isEmpty ? laws : signed
        let banned=edit.blocked ?? locked
        guard banned.isSubset(of:Set(labels.keys)),start.isSubset(of:Set(labels.keys)) else {
            throw Problem(authorText("Hay leyes desconocidas en la campaña.","This campaign contains unknown laws."))
        }
        if let key=start.intersection(banned).sorted().first {
            throw Problem(authorText("Una ley inicial está bloqueada. Revisa ","A starting law is locked. Review ")+tr(labels[key] ?? key))
        }
        var groups=[String:String]()
        for key in start.sorted() {
            guard let group=exclusions[key] else {continue}
            if let other=groups[group] {
                throw Problem(authorText("Elige solo una de estas leyes iniciales. ","Choose just one starting law. ")+tr(labels[other] ?? other)+" / "+tr(labels[key] ?? key))
            }
            groups[group]=key
        }
        if edit.explicitStart {book["starting"]=laws.sorted()}
        if let blocked=edit.blocked {book["locked"]=blocked.sorted()}
        guard !edit.omitted.isEmpty else {return}
        let kept=roster.filter{!edit.omitted.contains($0)}
        guard !kept.isEmpty,edit.omitted.isSubset(of:Set(roster)) else {
            throw Problem(authorText("Conserva al menos una investigación y revisa la base del Taller.","Keep at least one technology and check the Workshop base."))
        }
        let needed=kept.reduce(into:researched){$0.formUnion(requirements[$1] ?? [])}
        if let key=needed.intersection(edit.omitted).sorted().first {
            throw Problem(authorText("Falta una tecnología inicial o necesaria. Recupera ","A starting or required technology is missing. Restore ")+tr(ProjectTreeBlocks.shared.names["tech"]?[key] ?? key))
        }
        tech["extraTechs"]=kept
    }
}
