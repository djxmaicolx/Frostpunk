import Foundation

// Build both copies in the campaign tree and gate the existing event directory by scenario ID.
struct CampaignEpisode: Codable, Equatable, Identifiable {
    typealias Row=[String:Any]
    var id=UUID()
    static func shelter() -> [Self] {
        let request=Self()
        var success=Self(),refused=Self()
        success.prerequisite=request.id;success.day=3
        success.title="El refugio está listo"
        success.message="Las familias han reforzado el techo. Ofrecen parte de su comida a quienes trajeron la madera."
        success.accept="Recibir 5 alimentos crudos";success.decline="Que los guarden"
        success.delta=5;success.resource="Alimentos crudos"
        refused.prerequisite=request.id;refused.requiredAnswer=2;refused.day=3
        refused.title="Una noche al raso"
        refused.message="El viento ha arrancado el techo. Las familias vuelven a pedir materiales."
        refused.accept="Entregar 15 de madera";refused.decline="Mantener nuestra decisión"
        refused.delta = -15
        return [request,success,refused]
    }
    var prerequisite:UUID?
    var requiredAnswer=1
    var date:Int { day*1440 + hour*60 + minute }
    func validateEffects() throws {
        for answer in 1...2 {
            let change=outcome(answer)
            guard (-9999...9999).contains(change.amount), Self.amounts[change.resource] != nil else {
                throw Problem(authorText("Revisa el recurso y la cantidad de la respuesta \(answer) de «\(shortTitle)». Usa un valor entre −9999 y 9999.",
                                         "Check the resource and amount for answer \(answer) in “\(shortTitle)”. Use a value between −9999 and 9999."))
            }
        }
    }
    static func validate(_ items:[Self]) throws {
        guard items.count<=maximumCount,Set(items.map(\.id)).count==items.count else {throw Problem("Admite hasta 100 eventos distintos.")}
        for item in items {
            try item.validateEffects()
            try item.checkSchedule(in:items)
        }
    }
    static func path(_ items:[Self],answers:[UUID:Int]) throws -> [Self] {
        try validate(items)
        var reached=Set<UUID>()
        return items.sorted{$0.date<$1.date}.filter { item in
            if let p=item.prerequisite,(!reached.contains(p) || answers[p] != item.requiredAnswer) {return false}
            reached.insert(item.id)
            return true
        }
    }
    var day=2,hour=8,minute=0
    var title="Una petición de ayuda"
    var message="Un grupo de vecinos pide madera para reforzar el refugio. ¿Qué hacemos?"
    var accept="Entregar 10 de madera", decline="Guardar las reservas"
    var resource="Madera", delta = -10
    var alternateResource:String?
    var alternateDelta:Int?
    func outcome(_ answer:Int)->(resource:String,amount:Int) {
        answer==1 ? (resource,delta) : (alternateResource ?? "Madera",alternateDelta ?? 0)
    }
    func followUp(_ answer:Int)->Self {
        var next=Self()
        next.day=day+1
        next.hour=hour
        next.minute=minute
        next.title="Consecuencias de «"+String((answer==1 ? accept : decline).prefix(48))+"»"
        next.message="El campamento espera noticias. ¿Cómo respondemos?"
        next.prerequisite=id
        next.requiredAnswer=answer
        next.accept="Recibir la entrega"
        next.decline="Rechazar la entrega"
        next.delta=10
        return next
    }
    static let amounts=["Carbón":"0bcf0b94b94337859c44bcdf67f9bee1","Madera":"6605a1a77594c3b80a43e62770eb2342","Acero":"d3f79d03a4ed94918c4bfae90690ba67","Alimentos crudos":"75b678b189c733980146920c17985216"]
    private static let dilemma="ae5cb5dd8ece8a9dba4f1ce32bfb22e1"
    private static let seeds:([String:String],Row)? = {
        guard let text=try? String(contentsOf:EditorRuntime.cache.appendingPathComponent("Trees/Base.js"),encoding:.utf8),
              text.hasPrefix("const DATA="),text.hasSuffix(";"),
              let data=try? JSONSerialization.jsonObject(with:Data(text.dropFirst(11).dropLast().utf8)) as? Row,
              let catalog=data["catalog"] as? [String:[Row]],let dirs=data["dirs"] as? [String:[Any]],
              let campaigns=data["campaigns"] as? [Row],let events=catalog["event"],
              let decision=catalog["dilemma"]?.first(where:{$0["id"] as? String==dilemma}),
              let answer=(decision["choices"] as? [Row])?.first else {return nil}
        var sources=[String:String]()
        for campaign in campaigns {
            guard let key=campaign["id"] as? String,let active=campaign["directories"] as? [String] else {continue}
            for event in events {
                if let uid=event["id"] as? String,let dir=dirs[uid],dir.count>=3,
                   let group=dir[2] as? String,active.contains(group) { sources[key]=uid;break }
            }
        }
        return (sources,answer)
    }()
    func nodes(_ guid:String,_ base:InitialRules) throws -> [Row] {
        try validateEffects()
        try checkDate()
        try checkContent(base)
        guard let seeds=Self.seeds,let source=seeds.0[base.scenario] else {throw Problem("Falta el directorio de eventos de la campaña base.")}
        func uid(_ part:String) -> String {String(digest(Data((guid+id.uuidString+part).utf8)).prefix(32))}
        func flag(_ key:UUID) -> String {"FE_"+String(digest(Data((guid+key.uuidString).utf8)).prefix(24))}
        let did=uid("decision"), eid=uid("event")
        let choices:[Row]=[accept,decline].enumerated().map { index,text in
            let change=outcome(index+1)
            let effect:Row=["kind":"FrostpunkChangeResourcesEffect","resource":Self.amounts[change.resource]!,"change_type":0,
                            "addition":["kind":"ConstantIntegerExpression","value":change.amount] as Row,
                            "multiplier":["kind":"ConstantFloatExpression","value":1.0] as Row]
            var row=seeds.1
            row["id"]=uid("answer"+String(index));row["name"]="Answer_"+String(index)
            row["default"]=index==1;row["text"]=["$text":text]
            let record:Row=["kind":"FrostpunkSetVariableEffect","is_global":true,"variable":flag(id),
                            "operator":0,"value":["kind":"ConstantIntegerExpression","value":index+1] as Row]
            row["effects"]=change.amount != 0 ? [effect,record] : [record]
            return row
        }
        let decision:Row=["name":"Story_"+did.prefix(12),"display":["$text":title],"description":["$text":message],
                          "subtitle":["$text":""],"choices":choices,"foreground":seeds.1["foreground"] ?? NSNull()]
        let time:Row=["day":day,"time":["hour":hour,"minute":minute]]
        let trigger:Row=["kind":"FrostpunkTimeEventTrigger","id":uid("trigger"),"moment":time]
        let condition:Row=["kind":"FrostpunkCurrentScenarioCheckExpression","scenario":guid,"negate":false]
        var conditions=[condition]
        if let prior=prerequisite {
            let lhs:Row=["kind":"FrostpunkVariableValueIntegerExpression","is_global":true,"variable":flag(prior)]
            let rhs:Row=["kind":"ConstantIntegerExpression","value":requiredAnswer]
            conditions.append(["kind":"IntegerComparisonExpression","comparison":0,"left":lhs,"right":rhs])
        }
        let event:Row=["name":"Event_"+eid.prefix(12),"comments":NSNull(),"enabled":true,"probability":1.0,
                       "conditions":conditions,"triggers":[trigger],"effects":[["kind":"FrostpunkCreateDilemmaEffect","dilemma":did]]]
        return [["id":did,"type":"dilemma","copy":Self.dilemma,"set":decision],
                ["id":eid,"type":"event","copy":source,"set":event]]
    }
}
