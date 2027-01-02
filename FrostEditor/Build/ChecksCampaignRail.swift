import Foundation

enum ChecksCampaignRail {
    typealias Row = [String:Any]
    static func run(_ base:[String:Data]) throws {
        let invalid = Problem("No se pudo verificar el calendario y la economía ferroviaria de Site113.")
        guard let source = base[SiteKit.recipe], let original = try JSONSerialization.jsonObject(with:source) as? Row else { throw invalid }
        var doc = original, files = base, rules = CampaignRailEdits()
        try rules.apply(to:&doc,files:&files)
        guard files == base, NSDictionary(dictionary:doc).isEqual(to:original) else { throw invalid }
        func reject(_ action:() throws -> Void) throws {
            do { try action() } catch { return }
            throw invalid
        }
        for (path,value) in [(\CampaignRailEdits.arrival,45),(\.review,50),(\.graceDays,0),(\.scoutSpeed,Int.max),
                             (\.engineers,6),(\.seats,4),(\.cores,0),(\.terminal.first,-1),(\.store.hours,169)] {
            var bad = rules
            bad[keyPath:path] = value
            try reject { try bad.apply(to:&doc,files:&files) }
        }
        var early = rules
        early.arrival = 48
        early.review = 50
        for lang in ["93d6426a","781880b4"] {
            guard var texts=(original["localization"] as? [String:[String:String]])?[lang] else {throw invalid}
            try early.updateText(&texts,english:lang=="781880b4")
            guard let text=texts["Site113/WinterTechnology/Waiting/Description"],
                  text.contains("48"),text.contains("50"),!text.contains("55") else {throw invalid}
        }
        rules.arrival = 55
        rules.review = 58
        rules.points = 3
        rules.graceDays = 7
        rules.buildHours = 56
        rules.wood = 198
        rules.steel = 153
        rules.cores = 7
        rules.engineers = 3
        rules.seats = 2
        rules.scoutWood = 15
        rules.outpostWood = 21
        rules.outpostSteel = 51
        rules.scoutSpeed = 75
        rules.outpostSpeed = 150
        rules.convoySpeed = 300
        rules.station = .init(first:8,second:33,hours:7)
        rules.store = .init(first:123,second:1,hours:64)
        rules.terminal = .init(first:7,second:111,hours:12)
        let reopened = try JSONDecoder().decode(CampaignRailEdits.self,from:JSONEncoder().encode(rules))
        guard rules == reopened else { throw invalid }
        var damaged = base
        damaged["Campaigns/Assets/site113scouts_162.bin"] = Data([0])
        try reject { try reopened.apply(to:&doc,files:&damaged) }
        guard NSDictionary(dictionary:doc).isEqual(to:original),
              damaged["Campaigns/Assets/site113railwaystation.bin"] == base["Campaigns/Assets/site113railwaystation.bin"] else { throw invalid }

        var world = WorldEdits()
        world.shipments = ["Site113_TradeDispatchStation":81,"Site113_FreightTerminal":84]
        guard var trees = doc["trees"] as? [Row] else { throw invalid }
        try world.applyLandRules(to:&trees,document:&doc)
        doc["trees"] = trees
        try reopened.apply(to:&doc,files:&files)
        guard let labels = doc["localization"] as? [String:[String:String]],
              let es = labels["93d6426a"], let en = labels["781880b4"],
              labels.allSatisfy({ $0.key == "93d6426a" || $0.value["Site113/ChapterOne/EndStory"] == en["Site113/ChapterOne/EndStory"] }),
              !en["Site113/RailwayArrival/FrenchArrival", default:""].contains("five of the six cooperation points"),
              es["Site113/StationGuide/Story"]?.contains("198 de madera, 153 de acero y 7 núcleos") == true,
              en["Site113/ChapterOne/EndStory"]?.contains("7 days") == true,
              en["Site113/WinterTechnology/Waiting/Description"]?.contains("day 55") == true,
              en["Site113/WinterTechnology/Waiting/Description"]?.contains("day 58") == true,
              let caption = es["Site113/Trade/Station/Description"],
              ["122 de madera","81 de madera","8 de carbón y 33 raciones","cada 7 horas"].allSatisfy(caption.contains),
              let data = files["Config/common_178fb6fb.frostconfig.json"],
              let config = try JSONSerialization.jsonObject(with:data) as? Row,
              let profiles = config["targets"] as? [String:Row], profiles.count == 2,
              profiles.values.allSatisfy({ $0["afterSha256"] as? String == "2848979f15d88a0769d95c35d4cbd871185c5b37646162612e2bc39bfa80e2be" }) else { throw invalid }
        func word(_ asset:String,_ offset:Int) -> UInt32? {
            guard let raw = files["Campaigns/Assets/"+asset+".bin"], raw.count >= offset + 4 else { return nil }
            return raw.withUnsafeBytes { $0.loadUnaligned(fromByteOffset:offset,as:UInt32.self) }
        }
        for suffix in ["","_162"] {
            guard word("site113scouts"+suffix,108) == 15, word("site113scouts"+suffix,472) == Float(4500).bitPattern,
                  word("site113outpostteam"+suffix,128) == 51,
                  word("site113outpostteam"+suffix,500) == Float(18000).bitPattern else { throw invalid }
        }
        guard word("site113railwaystation",1165) == Float(56).bitPattern,
              word("site113railwaystation",3007) == 3, word("site113railwaystation",2507) == 2,
              word("site113railwaystation",1639) == 7, word("site113losttransport",108) == 7,
              word("site113tradeconvoy",90) == Float(37500).bitPattern,
              let events = doc["trees"] as? [Row] else { throw invalid }
        func event(_ name:String) -> Row? {
            events.compactMap { $0["set"] as? Row }.first { $0["name"] as? String == "Site113_"+name }
        }
        guard let timer = (event("ChapterOneFinished")?["effects"] as? [Row])?.first,
              (timer["delay"] as? Row)?["value"] as? Int == 168,
              let checks = event("RailwayReview")?["conditions"] as? [Row],
              checks.last?["time"] as? Int == (58 | (12 << 16)),
              let dispatch = (event("TradeDispatchStation")?["effects"] as? [Row])?.first,
              let refund = (dispatch["cases"] as? [Row])?.last?["effects"] as? [Row],
              refund.compactMap({ ($0["addition"] as? Row)?["value"] as? Int }) == [8,33] else { throw invalid }
        print("Estación de Site113 · fechas, obra, ambos perfiles de equipos, diario, convoy, precios, reembolso y cierre a 168 h")
    }
}
