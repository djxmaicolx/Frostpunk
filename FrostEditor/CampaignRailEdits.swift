import Foundation

struct CampaignRailEdits: Codable, Equatable {
    typealias Row = [String:Any]
    struct Order: Codable, Equatable {
        var first:Int, second:Int, hours:Int = 24
    }
    enum Stop: String, CaseIterable {
        case station = "Station", store = "Store", terminal = "Terminal"
        var path:WritableKeyPath<CampaignRailEdits,Order> {
            switch self {
            case .station: return \.station
            case .store: return \.store
            case .terminal: return \.terminal
            }
        }
        var resources:[String] {
            let coal = "0bcf0b94b94337859c44bcdf67f9bee1", food = "febc57fb946bf4907b48b98b421b7e06"
            switch self {
            case .station: return [coal,food]
            case .store: return ["6605a1a77594c3b80a43e62770eb2342",food]
            case .terminal: return [food,"d3f79d03a4ed94918c4bfae90690ba67"]
            }
        }
    }

    var arrival = 50, review = 55, points = 5, graceDays = 5
    var buildHours = 48, wood = 45, steel = 20, cores = 4, engineers = 5
    var seats = 3, scoutWood = 40, outpostWood = 40, outpostSteel = 20
    var scoutSpeed = 200, outpostSpeed = 100, convoySpeed = 100
    var station = Order(first:30,second:20)
    var store = Order(first:50,second:15)
    var terminal = Order(first:25,second:50)

    func validate() throws {
        guard (46...89).contains(arrival), (47...90).contains(review), review > arrival else {
            throw Problem("Programa el plano tras el día 45 y la evaluación después del plano, como máximo el día 90.")
        }
        guard (1...6).contains(points), (1...30).contains(graceDays) else {
            throw Problem("Usa de 1 a 6 puntos y entre 1 y 30 días después de construir la estación.")
        }
        guard (1...120).contains(buildHours), (1...20).contains(cores), (1...5).contains(engineers),
              [wood,steel,scoutWood,outpostWood,outpostSteel].allSatisfy({ (1...500).contains($0) }) else {
            throw Problem("Revisa el tiempo de obra, los ingenieros y los materiales de la estación y de los equipos.")
        }
        guard (1...3).contains(seats), [scoutSpeed,outpostSpeed,convoySpeed].allSatisfy({ (50...300).contains($0) }) else {
            throw Problem("Usa de 1 a 3 equipos iniciales y velocidades entre el 50 % y el 300 %.")
        }
        for stop in Stop.allCases {
            let order = self[keyPath:stop.path]
            guard (1...500).contains(order.first), (1...500).contains(order.second), (1...168).contains(order.hours) else {
                throw Problem("Cada pedido necesita de 1 a 500 unidades por recurso y de 1 a 168 horas de espera.")
            }
        }
    }

    static let invalid = Problem("No se reconoce la estación de tren. Vuelve a localizar la referencia v28 o v27 de Site113.")

    private func rewrite(_ input:Any, _ edit:(inout Row) throws -> Void) rethrows -> Any {
        if let values = input as? [Any] { return try values.map { try rewrite($0,edit) } }
        guard var row = input as? Row else { return input }
        for key in ["effects","cases","conditions","triggers"] {
            if let value = row[key] { row[key] = try rewrite(value,edit) }
        }
        try edit(&row)
        return row
    }

    func apply(to document:inout Row, files:inout [String:Data]) throws {
        try validate()
        let base = Self(), invalid = Self.invalid
        guard self != base else { return }
        guard var trees = document["trees"] as? [Row],
              var labels = document["localization"] as? [String:[String:String]] else { throw invalid }
        func edit(_ name:String,_ block:(inout Row) throws -> Bool) throws {
            let indices = trees.indices.filter { (trees[$0]["set"] as? Row)?["name"] as? String == "Site113_"+name }
            guard indices.count == 1, let i = indices.first, let row = trees[i]["set"] as? Row else { throw invalid }
            var matches = 0
            let updated = try rewrite(row) { if try block(&$0) { matches += 1 } }
            guard matches == 1 else { throw invalid }
            trees[i]["set"] = updated
        }
        for (name,old,new) in [("FrenchArrival",base.arrival,arrival),("RailwayReview",base.review,review)] where old != new {
            try edit(name) { row in
                guard row["kind"] as? String == "FrostpunkTimeEventTrigger" else { return false }
                guard var time = row["moment"] as? Row, time["day"] as? Int == old else { throw invalid }
                time["day"] = new
                row["moment"] = time
                return true
            }
        }
        if review != base.review {
            try edit("RailwayReview") { row in
                guard row["kind"] as? String == "FrostpunkCurrentTimeComparisonExpression",
                      row["time"] as? Int == (base.review | (12 << 16)) else { return false }
                row["time"] = review | (12 << 16)
                return true
            }
        }
        if points != base.points {
            try edit("RailwayReview") { row in
                guard (row["left"] as? Row)?["variable"] as? String == "Site113Cooperation",
                      var rhs = row["right"] as? Row, rhs["value"] as? Int == base.points else { return false }
                rhs["value"] = points
                row["right"] = rhs
                return true
            }
        }
        if cores != base.cores {
            for event in ["FrenchArrival","RecoverLostTransport"] {
                try edit(event) { row in
                    guard (row["left"] as? Row)?["resource"] as? String == "d4d223367a2042b44d465141b7c4472b",
                          var rhs = row["right"] as? Row, rhs["value"] as? Int == base.cores else { return false }
                    rhs["value"] = cores
                    row["right"] = rhs
                    return true
                }
            }
        }
        if graceDays != base.graceDays {
            try edit("ChapterOneFinished") { row in
                guard row["kind"] as? String == "FrostpunkTimedEffect", var delay = row["delay"] as? Row,
                      delay["unit"] as? Int == 2, delay["value"] as? Int == base.graceDays * 24 else { return false }
                delay["value"] = graceDays * 24
                row["delay"] = delay
                return true
            }
        }
        for stop in Stop.allCases {
            let order = self[keyPath:stop.path], old = base[keyPath:stop.path]
            guard order != old else { continue }
            for (i,key) in [\Order.first,\Order.second].enumerated() {
                try edit("TradeDispatch"+stop.rawValue) { row in
                    guard row["kind"] as? String == "FrostpunkChangeResourcesEffect",
                          row["resource"] as? String == stop.resources[i], var add = row["addition"] as? Row,
                          add["value"] as? Int == old[keyPath:key] else { return false }
                    add["value"] = order[keyPath:key]
                    row["addition"] = add
                    return true
                }
            }
        }
        guard let original=labels["781880b4"] else { throw invalid }
        for lang in ["93d6426a","781880b4"] {
            guard var texts = labels[lang] else { throw invalid }
            try updateText(&texts,english:lang == "781880b4")
            labels[lang] = texts
        }
        SiteKit.refreshFallbacks(&labels,from:original)
        var updated = files
        try applyAssets(&updated)
        document["trees"] = trees
        document["localization"] = labels
        files = updated
    }

    func updateText(_ texts:inout [String:String],english en:Bool) throws {
        let base = Self()
        func replace(_ key:String,_ before:String,_ after:String) throws {
            guard let text = texts[key], text.contains(before) else { throw Self.invalid }
            texts[key] = text.replacingOccurrences(of:before,with:after)
        }
        let waiting = "Site113/WinterTechnology/Waiting/Description"
        let notices = ["Site113/RailwayArrival/FrenchArrival","Site113/RailwayArrival/FrenchArrivalCoal"]
        if review != base.review {
            for key in notices + ["Site113/Economy/TradePlus","Site113/Economy/Wait"] {
                try replace(key,"55","\(review)")
            }
        }
        if arrival != base.arrival || review != base.review {
            guard var text=texts[waiting], let first=text.range(of:"50"), let second=text.range(of:"55"),
                  first.upperBound <= second.lowerBound else {throw Self.invalid}
            text.replaceSubrange(second,with:String(review))
            text.replaceSubrange(first,with:String(arrival))
            texts[waiting]=text
        }
        if points != base.points {
            texts["Site113/Economy/Threshold"] = en
                ? "The review requires at least \(points) cooperation points."
                : "La evaluación exige al menos \(points) puntos de cooperación."
            if en {
                let before="We need at least five of the six cooperation points to sign a pact."
                for key in notices where texts[key]?.contains(before) == true {
                    try replace(key,before,"We need at least \(points) cooperation points to sign a pact.")
                }
            } else {
                for key in notices {
                    try replace(key,"Con cinco de seis puntos podremos pactar.","Podremos pactar si alcanzamos \(points) puntos de cooperación.")
                }
            }
        }
        if graceDays != base.graceDays {
            let key = "Site113/ChapterOne/EndStory"
            if en { try replace(key,"Five days have passed",graceDays == 1 ? "One day has passed" : "\(graceDays) days have passed") }
            else { try replace(key,"Han pasado cinco días",graceDays == 1 ? "Ha pasado un día" : "Han pasado \(graceDays) días") }
        }
        if wood != base.wood || steel != base.steel || cores != base.cores {
            let count = cores == 1 ? (en ? "one steam core" : "un núcleo de vapor") : (en ? "\(cores) steam cores" : "\(cores) núcleos de vapor")
            try replace("Site113/StationGuide/Story",en ? "45 wood, 20 steel and 4 steam cores" : "45 de madera, 20 de acero y 4 núcleos de vapor",
                        en ? "\(wood) wood, \(steel) steel and \(count)" : "\(wood) de madera, \(steel) de acero y \(count)")
            if cores != base.cores {
                let single = cores == 1
                let hint = en ? "The scout marks an abandoned Company transport on solid ground. We can recover \(count) there."
                              : "El explorador marca un transporte de la Compañía en tierra firme. Allí podemos recuperar \(count)."
                let scout = "Site113/ChapterOne/Scout"
                guard let original = texts[scout] else { throw Self.invalid }
                for key in notices { try replace(key,original,hint) }
                texts[scout] = hint
                texts["Site113/ChapterOne/Take"] = en ? "Load \(count)" : "Cargar \(count)"
                try replace("Site113/ChapterOne/Story",en ? "There are four steam cores" : "quedan cuatro núcleos de vapor",
                            en ? "There \(single ? "is" : "are") \(count)" : "\(single ? "queda" : "quedan") \(count)")
                if single {
                    try replace("Site113/ChapterOne/Story",en ? "take them" : "llevarlos",en ? "take it" : "llevarlo")
                }
            }
        }
        if scoutSpeed != base.scoutSpeed {
            try replace("Site113/Site113Scouts/Description",en ? "Travel twice as fast as foragers" : "Viajan al doble de velocidad que los recolectores",
                        en ? "Travel at \(scoutSpeed)% of the foragers’ speed" : "Viajan al \(scoutSpeed) % de la velocidad de los recolectores")
        }
        if seats != base.seats {
            for i in [2,3] {
                let path = "Technologies/ScoutsLimit\(i)/"
                let next = seats + i - 1
                let start = en ? "The initial team limit is \(seats). This upgrade raises it from \(next-1) to \(next)." :
                                  "El límite inicial de equipos es \(seats). Esta mejora lo eleva de \(next-1) a \(next)."
                for (field,caption) in [("Description",start),("ShortDescription",en ? "The station can now dispatch up to \(next) teams." : "La estación puede desplegar hasta \(next) equipos.")] {
                    let key = path+field
                    guard let text = texts[key], let range = text.range(of:"|#else|") else { throw Self.invalid }
                    texts[key] = "|#if Site113RailOffice|" + caption + text[range.lowerBound...]
                }
            }
        }
        for stop in Stop.allCases {
            let value = self[keyPath:stop.path], original = base[keyPath:stop.path]
            guard value != original else { continue }
            let key = "Site113/Trade/\(stop.rawValue)/Description"
            func price(_ order:Order) -> String {
                let a = order.first, b = order.second
                let food = (stop == .terminal ? a : b) == 1 ? (en ? "ration" : "ración") : (en ? "rations" : "raciones")
                switch stop {
                case .station: return en ? "\(a) coal and \(b) \(food)" : "\(a) de carbón y \(b) \(food)"
                case .store: return en ? "\(a) wood and \(b) \(food)" : "\(a) de madera y \(b) \(food)"
                case .terminal: return en ? "\(a) \(food) and \(b) steel" : "\(a) \(food) y \(b) de acero"
                }
            }
            try replace(key,price(original),price(value))
            try replace(key,en ? "every 24 hours" : "cada 24 horas",
                        value.hours == 1 ? (en ? "every hour" : "cada hora") : (en ? "every \(value.hours) hours" : "cada \(value.hours) horas"))
        }
    }
}
