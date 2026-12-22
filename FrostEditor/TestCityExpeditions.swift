import Foundation

extension TestCity {
    struct EvacuationRules:Decodable {
        let limit,step:Int
        let policies:[String:String]
    }
    enum ExpeditionOrder {
        case form(String),manifest([String:Int]),disband(UUID)
    }
    struct Expedition:Identifiable,Equatable {
        let id=UUID()
        let key,title:String
        let cost,crew:[String:Int]
        let counts:Bool
        var workers:Int {crew["Workers",default:0]}
        var engineers:Int {crew["Specialists",default:0]}
        var automata:Int {crew["Automaton",default:0]}
        var children:Int {crew["Children",default:0]}
    }
    struct ExpeditionChange {
        let teams:[Expedition]
        let cost:[String:Int]
        let factor:Int
        let message:String
    }

    struct ExpeditionType:Identifiable {
        let id,title:String
        let counts:Bool
        let maximum:Int?
        let cost,crew:[String:Int]
        let requirement:String?
        let destination:String?
        let blocked:String?
        let evacuation:Bool
        var policy:String? {
            guard let text=requirement,text.hasPrefix("Policy ") else {return nil}
            return String(text.dropFirst("Policy ".count))
        }
        init?(_ key:String) {
            let index=OriginalRecord.index
            guard let model=index[key] else {return nil}
            func field(_ name:String)->String? {
                model.edges.first{$0[0]=="Expedition" && $0[1]==name}?[2]
            }
            // OutpostTransport también figura en las listas de los almacenes.
            guard let flag=field("Counts to global expeditions limit"),["True","False"].contains(flag),
                  let rally=field("Expedition rally POI") else {return nil}
            id=key
            counts=flag=="True"
            maximum=field("Limit of expeditions of the same type").flatMap(Int.init)
            if let maximum,maximum<=0 {return nil}
            destination=field("Automatic destination sending upon creation")
            requirement=field("Forming requirements")
            let titles=["Scouts":"Exploradores","Scouts_ScenarioTechHeaven":"Exploradores",
                        "ScoutsAutomaton_ScenarioTechHeaven":"Explorador autómata","Foragers-Builders":"Recolectores",
                        "Constructing":"Equipo de puesto remoto","Constructing_ScenarioTechHeaven":"Equipo de puesto remoto",
                        "Settlers":"Colonos","EvacuationExpedition":"Pasajeros del acorazado"]
            title=titles[model.name] ?? model.name
            evacuation=model.name=="EvacuationExpedition" &&
                destination.flatMap{index[$0]}?.edges.contains(where:{$0[0]=="Componente" && $0[1]=="ExpeditionUnloadPoint"})==true &&
                field("Send agents instantly")=="True" && field("Display assigned agents as cargo")=="True"
            var price=[String:Int]()
            if let text=field("Forming cost") {
                for part in text.components(separatedBy:" / ") {
                    let fields=part.split(separator:" ")
                    guard fields.count==5,fields[0]=="Resource",fields[2]=="·",fields[3]=="Amount",
                          let source=index[String(fields[1])],let n=Int(fields[4]),n>0,n<=16777215 else {return nil}
                    let name=source.name.lowercased().replacingOccurrences(of:" ",with:"_")
                    guard resources[name] != nil else {return nil}
                    price[name,default:0]+=n
                }
            }
            cost=price
            // GetAgentCountRequiredToSend consulta el máximo por grupo en el POI vigente.
            // Se reservan personas libres de la clase pedida sin reasignar otros puestos.
            let labels=["SocialClass_Worker":"Workers","SocialClass_Specialist":"Specialists","SocialClass_Automaton":"Automaton"]
            var members=[String:Int]()
            for group in rally.components(separatedBy:"Max citizens ").dropFirst() {
                let fields=group.split(separator:" ")
                guard fields.count>5,fields[1]=="·",fields[2]=="Conditions",fields[3]=="Required",fields[4]=="Labels",
                      let count=Int(fields[0]),(1...1000).contains(count),
                      let label=index[String(fields[5])],let role=labels[label.name] else {return nil}
                members[role,default:0]+=count
            }
            crew=members
            if evacuation {blocked=nil}
            else if field("Show on expedition building panel") != "True" {return nil}
            else if field("Should block player interaction") != "False" || destination != nil {
                blocked="Envío de guion pendiente de validar."
            } else if members.isEmpty || price.isEmpty {blocked="Faltan datos de formación."}
            else {blocked=nil}
        }
    }

    struct ExpeditionHost {
        let limit:Int
        let shared:Int?
        let types:[ExpeditionType]
        let extra:[String:Int]
        let contact:Bool
        var evacuation:ExpeditionType? {types.first(where:\.evacuation)}
        // Mantener la sustitución completa. En Las Arcas cambian las clases del equipo.
        init?(_ identity:String) {
            let index=OriginalRecord.index
            guard let model=index[identity] else {return nil}
            let replacement=model.edges.first{$0[0]=="Sustitución" && $0[1]=="ExpeditionSending"}?[2]
            func field(_ name:String,_ compact:String)->String? {
                if let replacement {
                    let prefix=compact+" "
                    return replacement.components(separatedBy:" · ").first{$0.hasPrefix(prefix)}.map{String($0.dropFirst(prefix.count))}
                }
                return model.edges.first{$0[0]=="ExpeditionSending" && $0[1]==name}?[2]
            }
            guard let text=field("Expedition types","types"),let n=field("Base expedition limit","limit").flatMap(Int.init),n>0,
                  let link=field("Provides contact with sent expeditions","contact") else {return nil}
            limit=n
            shared=field("Shared expedition list id","shared").flatMap(Int.init)
            contact=link=="True"
            types=text.components(separatedBy:" / ").compactMap{entry in
                let token=entry.replacingOccurrences(of:"Expedition template ",with:"")
                return ExpeditionType(token)
            }
            guard !types.isEmpty else {return nil}
            let key=String(identity.prefix(32))
            var increases=[String:Int]()
            for edge in model.edges where edge[0]=="Referencia · technologies" {
                guard let tech=index[edge[2]] else {continue}
                for pair in tech.edges where pair[0]=="Datos" && pair[1]=="places" {
                    let fields=pair[2].components(separatedBy:" / ")
                    guard fields.count==2,fields[0]==key,let modifier=index[fields[1]],
                          modifier.edges.contains(["Datos","duration","value -1.0 · unit 2"]),
                          modifier.edges.contains(["Datos","expedition_limit","add 1 · multiplier 1.0"]) else {continue}
                    increases[edge[2]]=1
                }
            }
            extra=increases
        }
        static let index:[String:ExpeditionHost] = {
            var result=[String:ExpeditionHost]()
            for (key,row) in OriginalRecord.index where row.edges.contains(where:{$0[0]=="ExpeditionSending" && $0[1]=="Envío"}) {
                result[key]=ExpeditionHost(key)
            }
            return result
        }()
        static let policies=Set(index.values.flatMap{$0.types.compactMap{$0.blocked==nil ? $0.policy:nil}})
    }

    func expeditionCapacity(_ u:Unit,_ host:ExpeditionHost)->(used:Int,limit:Int) {
        var used=0,limit=0
        for other in units.values {
            guard let entry=ExpeditionHost.index[other.identity],
                  other.id==u.id || (host.shared != nil && host.shared==entry.shared && !other.building && !other.dismantling) else {continue}
            used+=other.expeditions.filter(\.counts).count
            limit+=entry.limit
            for (key,amount) in entry.extra where techs[key] != nil && known.contains(key) {limit+=amount}
        }
        return (used,limit)
    }
    func expeditionBlock(_ u:Unit,_ order:ExpeditionOrder)->String? {
        do {_=try expeditionChange(u,order);return nil}
        catch {return error.localizedDescription}
    }

    func expeditionChange(_ u:Unit,_ order:ExpeditionOrder)throws -> ExpeditionChange {
        guard active,u.plan.components.contains("ExpeditionSending"),let host=ExpeditionHost.index[u.identity] else {
            throw Problem("Este edificio no admite expediciones.")
        }
        guard !u.building && !u.dismantling else {throw Problem("Obra en curso.")}
        // Toda la formación permanece en ciudad. Deshacer el manifiesto libera su reserva local.
        if case .disband(let id)=order {
            guard let team=u.expeditions.first(where:{$0.id==id}) else {throw Problem("El equipo no pertenece a esta unidad.")}
            return ExpeditionChange(teams:u.expeditions.filter{$0.id != id},cost:team.cost,factor:1,
                                    message:"Reserva liberada · "+team.title)
        }
        guard u.power else {throw Problem("Edificio apagado.")}
        guard !u.needsStreet || u.street else {throw Problem("Falta una calle conectada.")}
        let type:ExpeditionType
        let crew:[String:Int]
        switch order {
        case .form(let key):
            guard let option=host.types.first(where:{$0.id==key}),!option.evacuation else {throw Problem("Equipo incompatible con esta variante.")}
            if let reason=option.blocked {throw Problem(reason)}
            type=option
            crew=option.crew
        case .manifest(let passengers):
            guard mode=="WINTERHOME",let option=host.evacuation,let rules=evacuationRules,
                  rules.limit>0,rules.limit<=100000,option.cost.isEmpty else {throw Problem("Falta el perfil de evacuación de Invernia.")}
            var total=0
            for role in passengers.keys.sorted() {
                guard let count=passengers[role],(0...rules.limit).contains(count),
                      let policy=rules.policies[role] else {throw Problem("Pasajeros o cantidad fuera de límite.")}
                guard count==0 || known.contains(policy) else {throw Problem("Requiere · "+signalTitle(policy))}
                total+=count
            }
            guard total>0,total<=rules.limit else {throw Problem("Elige entre 1 y \(rules.limit) pasajeros.")}
            type=option
            crew=passengers.filter{$0.value>0}
        case .disband:throw Problem("Equipo desconocido.")
        }
        if let requirement=type.requirement {
            let words=requirement.split(separator:" ")
            guard words.count==2,["Technology","Policy"].contains(words[0]) else {throw Problem("Requisito de formación pendiente.")}
            let key=String(words[1])
            guard known.contains(key) else {throw Problem("Requiere · "+(techs[key] ?? signalTitle(key)))}
        }
        if type.counts {
            let slots=expeditionCapacity(u,host)
            guard slots.used<slots.limit else {throw Problem("Límite de expediciones · \(slots.limit)")}
        }
        if let n=type.maximum {
            // La comparación por plantilla abarca todos los anfitriones aunque
            // Counts to global expeditions limit sea falso (colonos y evacuación).
            let count=units.values.reduce(0){$0+$1.expeditions.filter{$0.key==type.id}.count}
            guard count<n else {throw Problem("Límite de \(type.title) · \(n)")}
        }
        for key in type.cost.keys.sorted() where stock[key,default:0]<type.cost[key]! {
            throw Problem("Falta "+(resources[key] ?? key)+" · \(stock[key,default:0]) / \(type.cost[key]!)")
        }
        let team=Expedition(key:type.id,title:type.title,cost:type.cost,crew:crew,counts:type.counts)
        guard team.workers<=workers else {throw Problem("Faltan obreros libres · \(workers) / \(team.workers)")}
        guard team.engineers<=engineers else {throw Problem("Faltan ingenieros libres · \(engineers) / \(team.engineers)")}
        guard team.automata<=automata else {throw Problem("Faltan autómatas libres · \(automata) / \(team.automata)")}
        if team.children>0 {
            let reserved=units.values.reduce(0){$0+$1.expeditions.reduce(0){$0+$1.children}}
            guard team.children<=childCount-reserved else {throw Problem("Faltan niños para esta reserva.")}
        }
        return ExpeditionChange(teams:u.expeditions+[team],cost:team.cost,factor:-1,message:"En ciudad · "+team.title)
    }
}

// Las señales de prueba registran el contacto y el estado de su política por separado.
// El sorteo de Tierrahelada y el alta de un asentamiento en partida siguen pendientes.
extension TestCity {
    struct Diplomacy {
        enum Order {
            case contact(String),communicate(String),answer(String,String,String),close
        }
        struct Request:Equatable {
            let contact,choice,origin,transport,resource:String
            let amount,minute:Int
        }
        struct Conversation:Equatable {
            let contact,node:String
        }
        struct Contact:Identifiable {
            let id,policy,hub,title:String
            let endless:Bool
            let attitude:Double?
        }
        struct Option:Identifiable {
            let id,title:String
            var next:String?
            var minimum:Double?
            var change:Double?
            var request:Request?
            var blocked:String?
        }

        private(set) var enrolled=Set<String>()
        private(set) var attitude=[String:Double]()
        private(set) var active=[String:Conversation]()
        private(set) var requests=[Request]()

        private static let labels:[String:String] = {
            struct Base:Decodable {let labels:[String:String]}
            let url=EditorRuntime.cache.appendingPathComponent("Trees/Base.js")
            let prefix=Data("const DATA=".utf8)
            guard let data=try? Data(contentsOf:url,options:.mappedIfSafe),data.starts(with:prefix),data.last==59,
                  let tree=try? JSONDecoder().decode(Base.self,from:data.dropFirst(prefix.count).dropLast()) else {return [:]}
            return tree.labels
        }()
        static func text(_ key:String,_ field:String)->String? {
            guard let reference=OriginalRecord.index[key]?.edges.first(where:{$0[0]=="Datos" && $0[1]==field})?[2] else {return nil}
            return labels[reference]?.trimmingCharacters(in:.whitespacesAndNewlines)
        }
        static let centers:Set<String> = {
            let world=OriginalRecord.index.values.first{$0.kind=="worldmap · Config"}
            return Set((world?.edges ?? []).filter{$0[1]=="Administration centers"}.map{String($0[2].prefix(32))})
        }()
        private static let statistic=OriginalRecord.index.first{$0.value.kind=="worldmap · Settlement statistics" && $0.value.name=="Attitude"}?.key ?? ""
        private static let contacts:[Contact] = {
            let index=OriginalRecord.index
            var result=[Contact]()
            for (id,model) in index where model.kind=="Plantilla 5" {
                func field(_ key:String)->String? {model.edges.first{$0[0]=="SettlementSlot" && $0[1]==key}?[2]}
                guard let group=field("Improvement sets").flatMap({index[$0]}),group.name.hasPrefix("Reconquest ") || group.name.hasPrefix("Endless "),
                      let hub=field("Communicate dilemma"),index[hub]?.kind=="dilemmas · directories",
                      let gate=field("Communication requirements"),gate.hasPrefix("Policy "),gate.count==39 else {continue}
                let policy=String(gate.dropFirst(7))
                guard index[policy]?.kind=="society · issues" else {continue}
                let prefix="Statistic "+statistic+" · Value "
                let values=(field("Initial statistics") ?? "").components(separatedBy:" / ").filter{$0.hasPrefix(prefix)}
                let initial=values.count==1 ? Double(values[0].dropFirst(prefix.count)):nil
                result.append(Contact(id:id,policy:policy,hub:hub,title:text(hub,"display") ?? model.name,
                                      endless:group.name.hasPrefix("Endless "),attitude:initial))
            }
            return result.sorted{$0.id<$1.id}
        }()
        static func sites(_ mode:String)->[Contact] {
            let endless=["Endurance","Builders","Serenity"].contains(mode)
            guard endless || mode=="RECONQUEST" else {return []}
            return contacts.filter{$0.endless==endless}
        }
        static func policies(mode:String)->Set<String> {Set(sites(mode).map(\.policy))}
        static func compatible(_ u:Unit,_ mode:String)->Bool {
            guard centers.contains(u.key) else {return false}
            // Los dos perfiles se distinguen por el desbloqueo original del edificio.
            let prefix=mode=="RECONQUEST" ? "[Reconquest] ":"[Endless] "
            return u.plan.gates.contains{node in
                node.test=="unlock" && node.key.flatMap{OriginalRecord.index[$0]?.name.hasPrefix(prefix)}==true
            }
        }
        // Operadores 4 y 5 en las tablas de FloatComparisonExpression e IntegerComparisonExpression.
        // Solo se acepta el recuento > 0 del propio asentamiento con actitud >= el umbral.
        private static func threshold(_ expression:String,_ contact:String)->Double? {
            let ref="kind PredefinedBooleanExpressionExpression · reference "
            guard expression.hasPrefix(ref),let rule=OriginalRecord.index[String(expression.dropFirst(ref.count))] else {return nil}
            let conditions=rule.edges.filter{$0[0]=="Condición" && $0[1]=="conditions"}
            let start="kind IntegerComparisonExpression · left kind CountExpression · selector kind SettlementsSelector · conditions kind EntityTemplateCheckExpression · template "+contact+" · negate False / kind FloatComparisonExpression · left kind SettlementStatisticExpression · statistic "+statistic+" · comparison 4 · right kind ConstantFloatExpression · value "
            let end=" · comparison 5 · right kind ConstantIntegerExpression · value 0"
            guard conditions.count==1,let text=conditions.first?[2],text.hasPrefix(start),text.hasSuffix(end) else {return nil}
            return Double(text.dropFirst(start.count).dropLast(end.count))
        }

        private static func modification(_ effect:String,_ contact:String)->Double? {
            let ref="kind PredefinedEffect · reference "
            guard effect.hasPrefix(ref),let rule=OriginalRecord.index[String(effect.dropFirst(ref.count))] else {return nil}
            let actions=rule.edges.filter{$0[0]=="Acción" && $0[1]=="effects"}
            let start="kind SelectEffect · selector kind SettlementsSelector · conditions kind EntityTemplateCheckExpression · template "+contact+" · negate False · effects kind ModifySettlementStatisticEffect · statistic "+statistic+" · addition "
            let end=" · multiplier 1.0"
            guard actions.count==1,let text=actions.first?[2],text.hasPrefix(start),text.hasSuffix(end) else {return nil}
            return Double(text.dropFirst(start.count).dropLast(end.count))
        }

        private static func transport(_ effect:String,_ site:Contact,_ choice:String,_ minute:Int)->Request? {
            let fields=effect.components(separatedBy:" · ")
            guard fields.count==8,fields[0]=="kind SelectEffect",fields[3]=="effects kind SendTransportEffect",
                  fields[4].hasPrefix("template "),fields[5].hasPrefix("resources resource "),
                  fields[6].hasPrefix("amount "),fields[7]=="target kind CitySelector" else {return nil}
            let source:String
            if fields[1]=="selector kind ExpeditionSitesSelector",fields[2]=="site_type "+site.id {source=site.id}
            else if !site.endless,fields[1]=="selector kind EntitiesByNameSelector",fields[2].hasPrefix("entity DefaultRandomizationPoint_") {
                source=String(fields[2].dropFirst(7))
            } else {return nil}
            let carrier=String(fields[4].dropFirst(9)),good=String(fields[5].dropFirst("resources resource ".count))
            guard OriginalRecord.index[carrier]?.edges.contains(where:{$0[0]=="Componente" && $0[1]=="OutpostTransport"})==true,
                  let label=OriginalRecord.index[good]?.name,let n=Int(fields[6].dropFirst(7)),n>0 else {return nil}
            let resource=label.lowercased().replacingOccurrences(of:" ",with:"_")
            guard resources[resource] != nil else {return nil}
            return Request(contact:site.id,choice:choice,origin:source,transport:carrier,resource:resource,amount:n,minute:minute)
        }
        func options(_ turn:Conversation,minute:Int)->[Option] {
            guard let site=Self.contacts.first(where:{$0.id==turn.contact}),let node=OriginalRecord.index[turn.node] else {return []}
            var result=[Option]()
            for edge in node.edges where edge[0]=="Choices" {
                let key=edge[2]
                guard let choice=OriginalRecord.index[key],choice.edges.contains(["Datos","hidden","False"]) else {continue}
                var option=Option(id:key,title:Self.text(key,"text") ?? edge[1])
                let checks=choice.edges.filter{$0[0]=="Visibilidad" || $0[0]=="Condición"}
                for test in checks {
                    guard let n=Self.threshold(test[2],site.id),let value=attitude[site.id] else {
                        option.blocked="Condición o actitud sin resolver.";break
                    }
                    option.minimum=max(option.minimum ?? n,n)
                    if value<n {option.blocked="Requiere actitud "+number(n)}
                }
                let actions=choice.edges.filter{$0[0]=="Acción"}
                for action in actions {
                    let text=action[2],prefix="kind CreateDilemmaEffect · dilemma "
                    if text.hasPrefix(prefix),option.next==nil {
                        let next=String(text.dropFirst(prefix.count))
                        guard let record=OriginalRecord.index[next],record.kind=="dilemmas · directories",
                              !record.edges.contains(where:{$0[1]=="initial"}) else {
                            option.blocked="Efecto inicial pendiente.";break
                        }
                        option.next=next
                    } else if let amount=Self.modification(text,site.id),option.change==nil {option.change=amount}
                    else if let trip=Self.transport(text,site,key,minute),option.request==nil {option.request=trip}
                    else {option.blocked="Efecto pendiente de validar.";break}
                }
                if (option.request != nil || option.change != nil) &&
                    (option.next==nil || option.change==nil || option.request==nil || option.minimum==nil) {
                    option.blocked="Solicitud sin contrato completo."
                }
                result.append(option)
            }
            return result
        }
        mutating func apply(_ order:Order,to u:Unit,mode:String,known:Set<String>,minute:Int)throws ->String {
            guard Self.compatible(u,mode) else {throw Problem("Administración de otro escenario.")}
            guard !u.building && !u.dismantling,u.power,!u.needsStreet || u.street else {throw Problem("Administración inactiva.")}
            if case .close=order {
                active[u.id]=nil
                return "Consulta cerrada"
            }
            let key:String
            switch order {
            case .contact(let id),.communicate(let id),.answer(let id,_,_):key=id
            case .close:throw Problem("Sin conversación")
            }
            guard let site=Self.sites(mode).first(where:{$0.id==key}) else {throw Problem("Contacto de otro escenario.")}
            if case .contact=order {
                guard enrolled.insert(key).inserted else {throw Problem("Contacto ya registrado.")}
                attitude[key]=site.attitude
                return "Contacto de prueba · "+site.title
            }
            guard enrolled.contains(key) else {throw Problem("Carga primero el contacto de prueba.")}
            guard known.contains(site.policy) else {throw Problem("Comunicación cerrada · "+site.title)}
            if case .communicate=order {
                guard active[u.id]==nil else {throw Problem("Hay una consulta activa.")}
                active[u.id]=Conversation(contact:key,node:site.hub)
                return "Comunicación · "+site.title
            }
            guard case .answer(_,let node,let choice)=order,let turn=active[u.id],turn.node==node,turn.contact==key,
                  let option=options(turn,minute:minute).first(where:{$0.id==choice}) else {throw Problem("Respuesta de otra conversación.")}
            if let reason=option.blocked {throw Problem(reason)}
            if let trip=option.request,let amount=option.change,let base=attitude[key] {
                guard (base+amount).isFinite,base+amount>=0 else {throw Problem("Límite de actitud sin verificar.")}
                attitude[key]=base+amount
                requests.append(trip)
            }
            active[u.id]=option.next.map{Conversation(contact:key,node:$0)}
            return site.title+" · "+option.title
        }
    }
}
