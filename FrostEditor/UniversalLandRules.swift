import Foundation

struct LandCargo {
    let stop: String, resource: String
    let freight: Int, trade: Int
    static let lines = [
        Self(stop:"Station",resource:"Madera",freight:60,trade:75),
        Self(stop:"Store",resource:"Acero",freight:40,trade:35),
        Self(stop:"Terminal",resource:"Carbón",freight:120,trade:100)
    ]
    func key(_ ship:Bool) -> String { "Site113_" + (ship ? "TradeDispatch" : "Freight") + stop }
    func original(_ ship:Bool) -> Int { ship ? trade : freight }
    static func pactAmount(_ value:Int) -> Int { (value*3+1)/2 }
    func amounts(_ value:Int, ship:Bool, pact:Bool = false) -> [Int] {
        if ship { return pact ? [Self.pactAmount(value),value] : [value] }
        return [value*7/4,value*3/2,value]
    }
    func accepts(_ value:Int, ship:Bool) -> Bool {
        ship ? (1...9999).contains(value) : ((4...240).contains(value) && value.isMultiple(of:4))
    }
    func replacing(_ text:String, ship:Bool, value:Int) -> String {
        guard accepts(value,ship:ship) else {return text}
        let pact = text.hasPrefix("|#if Site113FrenchPact|")
        let before = amounts(original(ship),ship:ship,pact:pact), after = amounts(value,ship:ship,pact:pact)
        return Self.replacingNumbers(text,before,after)
    }
    static func replacingNumbers(_ text:String,_ before:[Int],_ after:[Int]) -> String {
        var result = text
        for match in text.matches(of:#/\b[0-9]+\b/#).reversed() {
            if let number = Int(match.output), let i = before.firstIndex(of:number) {
                result.replaceSubrange(match.range,with:String(after[i]))
            }
        }
        return result
    }
    func apply(_ value:Int, ship:Bool, pact:Bool, row:inout [String:Any]) throws {
        typealias Row = [String:Any]
        let invalid = Problem("No se reconoce la mercancía o la cantidad del envío.")
        guard accepts(value,ship:ship) else { throw invalid }
        let expected = amounts(original(ship),ship:ship,pact:pact), changed = amounts(value,ship:ship,pact:pact)
        let kind = ship ? "FrostpunkSendTransportEffect" : "FrostpunkChangeExpeditionResourcesEffect"
        var index = 0
        func rewrite(_ object:Any) throws -> Any {
            if let array = object as? [Any] { return try array.map(rewrite) }
            guard var object = object as? Row else { return object }
            if object["kind"] as? String == kind {
                guard expected.indices.contains(index), var items = object["resources"] as? [Row], items.count == 1,
                      items[0]["resource"] as? String == CampaignEpisode.amounts[resource],
                      items[0]["amount"] as? Int == expected[index] else { throw invalid }
                items[0]["amount"] = changed[index]
                index += 1
                object["resources"] = items
            } else {
                for key in ["effects","cases","choices"] {
                    if let child = object[key] { object[key] = try rewrite(child) }
                }
            }
            return object
        }
        guard let changedRow = try rewrite(row) as? Row, index == expected.count else { throw invalid }
        row = changedRow
        if !ship, let text = (row["description"] as? Row)?["$text"] as? String {
            row["description"] = ["$text":replacing(text,ship:false,value:value)]
        }
    }
}

extension WorldEdits {
    static let outposts = ["Moose","Caribou","Fish","Forest","Wreck","Mine"]

    func applyLandRules(to trees:inout [[String:Any]], document:inout [String:Any]) throws {
        typealias Row = [String:Any]
        let invalid = Problem("Los puestos, equipos o envíos requieren su versión original de Site113.")
        func edit(_ name:String,_ block:(inout Row) throws -> Void) throws {
            let indices = trees.indices.filter { (trees[$0]["set"] as? Row)?["name"] as? String == name }
            guard indices.count == 1, var row = trees[indices[0]]["set"] as? Row else { throw invalid }
            try block(&row)
            trees[indices[0]]["set"] = row
        }
        for stop in independentPosts ?? [] {
            guard Self.outposts.contains(stop) else { throw invalid }
            try edit("Site113_Locate"+stop) { row in
                guard var checks = row["conditions"] as? [Row], checks.count >= 7,
                      let left = checks[5]["left"] as? Row, left["kind"] as? String == "CountExpression",
                      let selector = left["selector"] as? Row, selector["kind"] as? String == "FrostpunkBuildingsSelector",
                      selector["building"] as? String == "ea1307c842ae5227a106bc066ab84e2a",
                      selector["constructed"] as? Int == 1 else { throw invalid }
                checks.remove(at:5)
                row["conditions"] = checks
            }
        }
        if let factor = teamInterval {
            try edit("Site113_RestoreTeamModifiers") { row in
                guard [1,2,4,8].contains(factor), var triggers = row["triggers"] as? [Row], triggers.count == 3,
                      triggers[2]["kind"] as? String == "FrostpunkPeriodicEventTrigger",
                      var period = triggers[2]["period"] as? Row, period["value"] as? Double == 0.25,
                      period["unit"] as? Int == 2 else { throw invalid }
                period["value"] = Double(factor)*0.25
                triggers[2]["period"] = period
                row["triggers"] = triggers
            }
        }
        guard var pending = shipments else { return }
        guard var strings = document["localization"] as? [String:[String:String]] else { throw invalid }
        let pact = strings["93d6426a"]?["Site113/Economy/PactPlus"] != nil
        var orders = [Int:Int]()
        for line in LandCargo.lines {
            for ship in [false,true] {
                let key = line.key(ship)
                guard let value = pending.removeValue(forKey:key) else { continue }
                try edit(key) { try line.apply(value,ship:ship,pact:pact,row:&$0) }
                if ship {
                    orders[line.trade] = value
                    for lang in strings.keys {
                        for suffix in ["Title","Description"] {
                            let path = "Site113/Trade/"+line.stop+"/"+suffix
                            guard let text = strings[lang]?[path] else { throw invalid }
                            strings[lang]?[path] = line.replacing(text,ship:true,value:value)
                        }
                    }
                }
            }
        }
        guard pending.isEmpty else { throw invalid }
        if pact && !orders.isEmpty {
            let before = LandCargo.lines.map(\.trade)
            let after = before.map { orders[$0] ?? $0 }
            for lang in strings.keys {
                for kind in ["Pact","Independent"] {
                    let path="Site113/Economy/"+kind+"Plus"
                    guard let text = strings[lang]?[path] else { throw invalid }
                    strings[lang]?[path] = LandCargo.replacingNumbers(text,
                        kind=="Pact" ? before.map(LandCargo.pactAmount) : before,
                        kind=="Pact" ? after.map(LandCargo.pactAmount) : after)
                }
            }
        }
        document["localization"] = strings
    }
}
