import Foundation

extension CampaignEpisode {
    static let maximumCount = 100

    var momentLabel:String {
        let clock=String(format:"%02d:%02d",hour,minute)
        return authorText("Día \(day)","Day \(day)") + " · " + clock
    }

    var shortTitle:String {
        let text=title.trimmingCharacters(in:.whitespacesAndNewlines)
        if text.isEmpty {return authorText("Sin título","Untitled")}
        return String(text.prefix(56)) + (text.count>56 ? "…" : "")
    }

    var agendaLabel:String { momentLabel+" · "+shortTitle }

    static func branchIDs(_ items:[Self], root:UUID) -> Set<UUID> {
        let children=Dictionary(grouping:items,by:\.prerequisite)
        var pending=[root], seen=Set<UUID>()
        while let id=pending.popLast() {
            if seen.insert(id).inserted {
                pending.append(contentsOf:(children[id] ?? []).map(\.id))
            }
        }
        return seen
    }

    static func slots(reserved:Int) -> Int { max(0, maximumCount-max(reserved,0)) }

    static func duplicates(_ items:[Self], root:UUID, includeChildren:Bool, reserved:Int) throws -> [Self] {
        try validate(items)
        guard let source=items.first(where:{$0.id==root}) else {
            throw Problem(authorText("Elige el evento que quieres duplicar.","Select the event to duplicate."))
        }
        let ids=includeChildren ? branchIDs(items,root:root) : [root]
        guard items.count+ids.count<=slots(reserved:reserved) else {
            throw Problem(authorText("La copia supera el límite de 100 eventos, incluidas las plantillas.",
                                     "This copy exceeds the limit of 100 events, including templates."))
        }
        let originals=items.filter { ids.contains($0.id) }.sorted { $0.date<$1.date }
        let last=items.map(\.day).max() ?? source.day
        let shift=last+1-source.day
        guard let end=originals.last, end.day+shift<=999 else {
            throw Problem(authorText("La copia terminaría después del día 999. Adelanta las últimas fechas.",
                                     "The copy would end after day 999. Move the last events earlier."))
        }
        let replacements=Dictionary(uniqueKeysWithValues:originals.map { ($0.id, UUID()) })
        let copies=originals.map { event -> Self in
            var copy=event
            copy.id=replacements[event.id]!
            copy.day+=shift
            if let parent=event.prerequisite,let replacement=replacements[parent] {
                copy.prerequisite=replacement
            }
            return copy
        }
        try validate(items+copies)
        return copies
    }

    struct ReviewIssue:Identifiable {
        let id:UUID
        let reason:String
    }

    static func review(_ items:[Self], start:InitialRules) -> [ReviewIssue] {
        items.compactMap { event in
            do {
                try event.checkSchedule(in:items)
                try event.checkContent(start)
                try event.validateEffects()
                return nil
            } catch {
                return ReviewIssue(id:event.id,reason:error.localizedDescription)
            }
        }
    }

    func checkDate() throws {
        guard (1...999).contains(day),(0...23).contains(hour),(0...59).contains(minute),
              (1...2).contains(requiredAnswer) else {
            throw Problem(authorText("Revisa la fecha y la respuesta necesaria de «\(shortTitle)».",
                                     "Check the date and required answer for “\(shortTitle)”."))
        }
    }

    func checkSchedule(in items:[Self]) throws {
        try checkDate()
        guard let prior=prerequisite else {return}
        guard let parent=items.first(where:{$0.id==prior}) else {
            throw Problem(authorText("Falta la decisión anterior de «\(shortTitle)». Elige otra o marca «Siempre».",
                                     "The previous decision for “\(shortTitle)” is missing. Choose another or select Always."))
        }
        try parent.checkDate()
        guard parent.date < date else {
            throw Problem(authorText("Programa «\(shortTitle)» después de «\(parent.shortTitle)» (\(parent.momentLabel)).",
                                     "Schedule “\(shortTitle)” after “\(parent.shortTitle)” (\(parent.momentLabel))."))
        }
    }

    func checkContent(_ base:InitialRules) throws {
        guard day>1 || hour*60+minute > base.hour*60+base.minute else {
            let time=String(format:"%02d:%02d",base.hour,base.minute)
            throw Problem(authorText("Programa «\(shortTitle)» después del inicio de la campaña, el día 1 a las \(time).",
                                     "Schedule “\(shortTitle)” after the start of the campaign on day 1 at \(time)."))
        }
        let fields=[(title,authorText("Título","Title")),(message,authorText("Situación","Situation")),
                    (accept,authorText("Respuesta 1","Answer 1")),(decline,authorText("Respuesta 2","Answer 2"))]
        for (text,label) in fields where text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || text.contains("\0") || text.count>2048 {
            throw Problem(authorText("Revisa «\(label)» de «\(shortTitle)». Escribe entre 1 y 2048 caracteres.",
                                     "Check “\(label)” in “\(shortTitle)”. Enter 1 to 2048 characters."))
        }
    }

    static func choosing(_ answer:Int, at event:Self, items:[Self], previous:[UUID:Int]) -> [UUID:Int] {
        guard previous[event.id] != answer else {return previous}
        let affected=branchIDs(items,root:event.id)
        var updated=previous.filter { !affected.contains($0.key) }
        updated[event.id]=answer
        return updated
    }

    static func balance(_ path:[Self], answers:[UUID:Int]) -> [String:Int] {
        path.reduce(into:[:]) { result,event in
            guard let answer=answers[event.id] else {return}
            let change=event.outcome(answer)
            if change.amount != 0 {result[change.resource,default:0]+=change.amount}
        }
    }
}

extension CampaignEpisode {
    var sortKey:(Int,Int,Int) { (day,hour,minute) }

    func continuations(_ items:[Self], answer:Int) -> [Self] {
        items.filter { $0.prerequisite==id && $0.requiredAnswer==answer }.sorted { $0.sortKey<$1.sortKey }
    }

    func rewardLabel(_ answer:Int) -> String {
        let effect=outcome(answer)
        if effect.amount==0 {return authorText("Sin cambios","No change")}
        return (effect.amount>0 ? "+" : "")+String(effect.amount)+" "+tr(effect.resource)
    }

    struct Removal {
        let item:CampaignEpisode
        let index:Int

        func restored(in items:[CampaignEpisode], reserved:Int) throws -> [CampaignEpisode] {
            guard items.count<CampaignEpisode.slots(reserved:reserved), !items.contains(where:{$0.id==item.id}) else {
                throw Problem(authorText("No hay espacio para recuperar el evento o ya existe.","The event already exists or there is no space to restore it."))
            }
            if let parent=item.prerequisite,!items.contains(where:{$0.id==parent}) {
                throw Problem(authorText("Falta la decisión anterior. No se puede recuperar esta continuación.",
                                         "The parent decision is missing. This follow-up cannot be restored."))
            }
            var restored=items
            restored.insert(item,at:min(index,items.count))
            return restored
        }
    }
}
