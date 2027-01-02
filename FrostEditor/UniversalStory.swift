import Foundation

struct UniversalStoryItem:Codable,Equatable,Identifiable {
    var code:String
    var episode=CampaignEpisode()
    var id:UUID { episode.id }
    var illustration="letter"
    var subtitle:String?
    var building="ef89bf3e0a1a40bfa149355bdc4e83b5"
    var activate=true
    var occurrences=3, hours=24
    var minimum=50, second="Acero", secondMinimum=0
    var success="", failure=""
    var unlock="3fccb9262edb51b42b480bf7084f52fa"
    var discontent=false, threshold=25
    let english:Bool

    var decision:Bool { ["T10","T13","T17","T19"].contains(code) }
    var changesStock:Bool { decision && code != "T17" }

    init(_ code:String) {
        self.code=code
        english=authorText("es","en")=="en"
        episode.delta=0
        episode.title=authorText("El informe de la guardia","The guard's report")
        episode.message=authorText("La guardia ha terminado la ronda. Los vecinos esperan noticias.","The guard has finished the rounds. The people are waiting for news.")
        episode.accept=decision ? authorText("Aceptar","Accept") : authorText("Entendido","Understood")
        episode.decline=authorText("Rechazar","Decline")
        if code=="T16" {
            episode.title=authorText("Suministros de emergencia","Emergency supplies")
            episode.message=authorText("Hay que asegurar las reservas antes del próximo turno.","We must secure the supplies before the next shift.")
            success=authorText("Hemos reunido las reservas.","We have gathered the supplies.")
            failure=authorText("Nos faltan suministros.","Our supplies have fallen short.")
        }
        if code=="T17" {
            episode.title=authorText("Un nuevo rumbo","A new direction")
            episode.message=authorText("¿Damos paso a la siguiente fase?","Should we begin the next stage?")
            hours=1
        }
    }

    var agenda:String {
        guard (1...999).contains(episode.day),(0...23).contains(episode.hour),
              (0...59).contains(episode.minute),(1...720).contains(hours) else {
            return authorText("Revisa la fecha y el plazo.","Check the date and deadline.")
        }
        let when=episode.date+hours*60
        let deadline=String(format:"%d · %02d:%02d",when/1440,when/60%24,when%60)
        func name(_ id:String)->String {
            if !english {return id}
            return ["Madera":"Wood","Acero":"Steel","Carbón":"Coal","Alimentos crudos":"Raw food"][id] ?? id
        }
        var objectives=["\(minimum) · "+name(episode.resource)]
        if secondMinimum>0 {objectives.append("\(secondMinimum) · "+name(second))}
        return (english ? "Reserves on day ":"Reservas el día ")+deadline+"\n"+objectives.joined(separator:"   /   ")
    }
}

enum UniversalStory {
    typealias Row=[String:Any]
    static let eventCodes=["T10","T12","T13","T14","T15","T16","T17","T18","T19"]
    static func supports(_ code:String)->Bool { code=="T11" || eventCodes.contains(code) }

    static let images=[
        "scout":#"UI\Dillemas\small_cta\scout_wh.dds"#,
        "map":#"UI\Dillemas\dlc3\small_cta\scout_map.dds"#,
        "lookout":#"UI\Dillemas\dlc3\small_cta\scout_dlc3_binoculars.dds"#,
        "letter":#"UI\Dillemas\builders_small_cta\letter.dds"#,
        "worker":#"UI\Dillemas\small_cta\one_person_worker_light.dds"#,
        "engineer":#"UI\Dillemas\small_cta\one_person_engineer.dds"#,
        "cold":#"UI\Dillemas\small_cta\generator_cold.dds"#]
    static var imageNames:[String:String] {
        ["scout":tr("Explorador"),"map":tr("Mapa"),"lookout":authorText("Vigía","Lookout"),"letter":authorText("Carta","Letter"),"worker":authorText("Obrero","Worker"),
         "engineer":authorText("Ingeniero","Engineer"),"cold":authorText("Generador frío","Cold generator")]
    }
    static var stockNames:[String:String] {
        ["Madera":authorText("Madera","Wood"),"Carbón":authorText("Carbón","Coal"),
         "Acero":authorText("Acero","Steel"),"Alimentos crudos":authorText("Alimentos crudos","Raw food")]
    }
    static var permissions:[String:String] {
        ["3fccb9262edb51b42b480bf7084f52fa":authorText("Botón de tecnologías","Technology button"),
         "0175a1b425655ba9834471bc47f0098e":authorText("Botón del Libro de leyes","Book of Laws button")]
    }
    struct Original {
        let enabled:Bool?,probability:Double?,modal:Bool?,title:String?,body:String?
        func value(_ field:String)->Any? {
            switch field {
            case "enabled":return enabled
            case "probability":return probability
            case "modal":return modal
            case "display":return title
            case "description":return body
            default:return nil
            }
        }
    }
    static var buildings:[String:String] {profile.buildings}
    static let profile:(buildings:[String:String],originals:[String:Original]) = {
        guard let raw=try? String(contentsOf:EditorRuntime.cache.appendingPathComponent("Trees/Base.js"),encoding:.utf8),
              raw.hasPrefix("const DATA="),raw.hasSuffix(";"),
              let data=try? JSONSerialization.jsonObject(with:Data(raw.dropFirst(11).dropLast().utf8)) as? Row,
              let entities=data["entities"] as? [String:String],let catalog=data["catalog"] as? [String:[Row]],
              let events=catalog["event"] else { return ([:],[:]) }
        let labels=data["labels"] as? [String:String] ?? [:]
        var originals=[String:Original]()
        for row in events+(catalog["dilemma"] ?? []) {
            guard let id=row["id"] as? String else {continue}
            func text(_ field:String)->String? {
                guard let key=row[field] as? String else {return nil}
                return labels[key] ?? key
            }
            originals[id]=Original(enabled:row["enabled"] as? Bool,probability:row["probability"] as? Double,
                modal:row["modal"] as? Bool,title:text("display"),body:text("description"))
        }
        var result=[String:String]()
        for event in events {
            for trigger in event["triggers"] as? [Row] ?? [] where trigger["kind"] as? String=="FrostpunkBuildingActivationEventTrigger" {
                if let id=trigger["template"] as? String,let name=entities[id] { result[id]=name }
            }
        }
        return (result,originals)
    }()

    static func validate(_ items:[UniversalStoryItem],chapters:[CampaignEpisode]) throws {
        guard !items.isEmpty else {return}
        try CampaignEpisode.validate(chapters+items.map(\.episode))
        let decisions=Set(chapters.map(\.id)+items.filter(\.decision).map(\.id))
        var snowfall=Set<Int>()
        for item in items {
            let e=item.episode
            guard eventCodes.contains(item.code),images[item.illustration] != nil,
                  e.prerequisite.map(decisions.contains) ?? true,
                  (item.changesStock || e.delta==0),(-9999...9999).contains(e.delta),
                  CampaignEpisode.amounts[e.resource] != nil,
                  (1...720).contains(item.hours),(1...30).contains(item.occurrences) else {
                throw Problem(authorText("Revisa la condición, el tipo de aviso y las cantidades.","Check the condition, notification type and amounts."))
            }
            if item.code=="T14" {
                guard e.prerequisite==nil,buildings[item.building] != nil else {
                    throw Problem(authorText("Selecciona un edificio con un disparador del perfil.","Select a building with a trigger in this profile."))
                }
            }
            if item.code=="T16" {
                guard (1...9999).contains(item.minimum),(0...9999).contains(item.secondMinimum),
                      item.secondMinimum==0 || (item.second != e.resource && CampaignEpisode.amounts[item.second] != nil),
                      [item.success,item.failure].allSatisfy({!$0.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && !$0.contains("\0") && $0.utf8.count<=2048})
                else {throw Problem(authorText("Define recursos distintos y un texto para cada resultado.","Use different resources and provide both result messages."))}
            }
            if item.code=="T17",permissions[item.unlock]==nil {throw Problem(authorText("Elige un permiso válido.","Select a valid permission."))}
            if item.code=="T18",!snowfall.insert(e.date).inserted {throw Problem(authorText("Ya hay un cambio de nevada en ese instante.","Another snowfall change already uses this time."))}
            if item.code=="T19",!(0...100).contains(item.threshold) {throw Problem(authorText("El umbral debe estar entre 0 y 100 %.","The threshold must be between 0 and 100%."))}
            let intervals=item.code=="T15" ? item.occurrences-1 : (["T16","T17"].contains(item.code) ? 1:0)
            guard e.date+intervals*item.hours*60 < 1000*1440 else {throw Problem(authorText("La secuencia termina después del día 999.","The sequence ends after day 999."))}
        }
    }

    private static func enough(_ key:String,_ n:Int) throws -> Row {
        guard let resource=CampaignEpisode.amounts[key] else {throw Problem(authorText("Recurso desconocido.","Unknown resource."))}
        return ["kind":"IntegerComparisonExpression","comparison":4,
                "left":["kind":"FrostpunkResourceAmountExpression","resource":resource],
                "right":["kind":"ConstantIntegerExpression","value":n] as Row]
    }

    static func nodes(_ items:[UniversalStoryItem],chapters:[CampaignEpisode],guid:String,base:InitialRules) throws -> [Row] {
        try validate(items,chapters:chapters)
        return try items.flatMap { try nodes($0,guid,base) }
    }

    private static func nodes(_ item:UniversalStoryItem,_ guid:String,_ base:InitialRules) throws -> [Row] {
        var e=item.episode
        if item.code=="T14" { e.day=2;e.hour=0;e.minute=0 }
        if item.code=="T16" {e.message+="\n\n"+item.agenda}
        let pair=try e.nodes(guid,base)
        guard pair.count==2,var panel=pair[0]["set"] as? Row,var event=pair[1]["set"] as? Row,
              var choices=panel["choices"] as? [Row],choices.count==2,
              let conditions=event["conditions"] as? [Row],let scenario=conditions.first,
              let texture=images[item.illustration] else {throw Problem(authorText("Falta el evento base.","The source event is missing."))}
        func uid(_ tag:String)->String {String(digest(Data((guid+item.id.uuidString+tag).utf8)).prefix(32))}
        func trigger(_ index:Int)->Row {
            let time=e.date+index*item.hours*60
            let moment:Row=["day":time/1440,"time":["hour":time/60%24,"minute":time%60]]
            return ["kind":"FrostpunkTimeEventTrigger","id":uid("time\(index)"),"moment":moment]
        }
        func node(_ template:Row,_ fields:Row,_ alternate:String?=nil)->Row {
            var n=template
            n["set"]=fields
            if let alternate {n["id"]=alternate}
            return n
        }
        if item.code=="T18" {
            event["effects"]=[["kind":"FrostpunkSetSnowfallEffect","enable":item.activate] as Row]
            return [node(pair[1],event)]
        }
        let compact="9415db42e6b72e8b134ac23aa9cabc99"
        let full="68c324709a4bf6b84b4df1857d5f1a6e"
        let building="b9a4c9708ef9bc8e704ff88ba82e663c"
        var donor=pair[0]
        donor["copy"]=item.code=="T13" ? full : item.code=="T14" ? building : compact
        for key in ["ignored","initial","flags","variables","categories","conditional","parameters"] {panel[key]=[Row]()}
        panel["modal"]=item.code != "T14"
        panel["ignorable"]=false
        panel["sfx"]=String(repeating:"0",count:32)
        panel["type_text"]=NSNull()
        panel["max_occurrences"]=item.code=="T15" ? item.occurrences:1
        if let subtitle=item.subtitle {
            guard subtitle.count<=512 else {throw Problem("Subtítulo demasiado largo")}
            panel["subtitle"]=["$text":subtitle]
        }
        panel["foreground"]=["texture":texture,"index":["x":0,"y":0],"count":["x":1,"y":1]] as Row
        if !item.decision {
            choices=[choices[0]]
            choices[0]["default"]=true
            choices[0]["effects"]=[Row]()
        } else if e.delta<0 {
            choices[0]["conditions"]=[try enough(e.resource,-e.delta)]
            choices[0]["disabled"]=["$text":item.english ? "Insufficient stock":"Reservas insuficientes"]
        }
        panel["choices"]=choices
        var extra=[Row]()
        switch item.code {
        case "T14":
            event["triggers"]=[["kind":"FrostpunkBuildingActivationEventTrigger","id":uid("activation"),
                                "template":item.building,"change":item.activate ? 0:1] as Row]
        case "T15":
            event["triggers"]=(0..<item.occurrences).map(trigger)
        case "T16":
            var requirements=[try enough(e.resource,item.minimum)]
            if item.secondMinimum>0 { requirements.append(try enough(item.second,item.secondMinimum)) }
            var cases=[Row]()
            for (index,text) in [item.success,item.failure].enumerated() {
                let key=uid("outcome\(index)")
                var result=panel
                result["name"]="Story_"+key.prefix(12)
                result["description"]=["$text":text]
                var close=choices[0]; close["id"]=uid("close\(index)")
                result["choices"]=[close]
                extra.append(node(donor,result,key))
                cases.append(["name":index==0 ? "Success":"Otherwise","conditions":index==0 ? requirements:[],
                              "effects":[["kind":"FrostpunkCreateDilemmaEffect","dilemma":key]]])
            }
            var deadline=event
            deadline["name"]="Event_"+uid("deadline").prefix(12)
            deadline["triggers"]=[trigger(1)]
            let started:Row=["kind":"IntegerComparisonExpression","comparison":5,
                             "left":["kind":"FrostpunkEventExecutionCountExpression","event":uid("event")],
                             "right":["kind":"ConstantIntegerExpression","value":0] as Row]
            deadline["conditions"]=[scenario,started]
            deadline["effects"]=[["kind":"FrostpunkSwitchEffect","cases":cases] as Row]
            extra.append(node(pair[1],deadline,uid("deadline")))
        case "T17":
            var transfer=event
            transfer["name"]="Event_"+uid("phase").prefix(12)
            transfer["triggers"]=[trigger(1)]
            let variable="FE_"+String(digest(Data((guid+e.id.uuidString).utf8)).prefix(24))
            let accepted:Row=["kind":"IntegerComparisonExpression","comparison":0,
                              "left":["kind":"FrostpunkVariableValueIntegerExpression","is_global":true,"variable":variable] as Row,
                              "right":["kind":"ConstantIntegerExpression","value":1] as Row]
            let pending:Row=["kind":"FrostpunkUnlockCheckExpression","unlock":item.unlock,"negate":true]
            transfer["conditions"]=[scenario,accepted,pending]
            transfer["effects"]=[["kind":"FrostpunkAddUnlockEffect","unlock":item.unlock]]
            extra.append(node(pair[1],transfer,uid("phase")))
        case "T19":
            let selector:Row=["kind":"FrostpunkAllAgentsSelector","agent":0,"dead":2,"absent":2]
            let average:Row=["kind":item.discontent ? "FrostpunkAverageCitizenDiscontentExpression":"FrostpunkAverageCitizenHopeExpression",
                             "selector":selector,"conditions":[Row](),"null_value":0.0]
            let test:Row=["kind":"FloatComparisonExpression","comparison":item.discontent ? 4:3,"left":average,
                          "right":["kind":"ConstantFloatExpression","value":Double(item.threshold)/100.0] as Row]
            event["conditions"]=conditions+[test]
        default: break
        }
        return [node(donor,panel),node(pair[1],event)]+extra
    }
}
