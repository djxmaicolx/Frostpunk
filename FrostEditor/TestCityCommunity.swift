import Foundation

extension TestCity {
    mutating func releaseBridge(_ id:String,_ link:Community.BridgeLink,city:City,layout:inout MapDesign)->Bool {
        guard let u=units[id],community.releaseBridge(u,link,city:city,layout:&layout),
              let zones=layout.zones else {return false}
        retrace(zones)
        return true
    }

    // Los sucesos se introducen a mano en Mapa mientras la población siga agregada.
    // Una visita, una baja y un envío de reliquias tienen identidades distintas.
    struct Community {
        enum Order {
            case loss, bury(Int), removeBodies(Int)
            case visit(Int,String), walk(Int,Cell), leave(Int)
            case retrieve(String,String)
        }
        typealias Cell=Terrain.Cell

        struct Burial {
            let template:String
            let showTable,showDisposed:Bool
            let ceremony:String?
            let resource:String?
            let alternative:String?
            let costs:[String:Int]

            init?(_ row:OriginalRecord) {
                func field(_ key:String)->String? {row.edges.first{$0[0]=="BurialPlace" && $0[1]==key}?[2]}
                guard let target=field("Burial template"),OriginalRecord.index[target] != nil,
                      let table=field("Show buried citizens table"),let disposed=field("Show disposed citizens count"),
                      field("Capacity")==nil else {return nil}
                template=target
                showTable=table=="True"
                showDisposed=disposed=="True"
                ceremony=field("Burial ceremony sociotech")
                if let law=ceremony,OriginalRecord.index[law]?.kind != "society · laws" {return nil}
                if let body=field("Body Resource") {
                    guard OriginalRecord.index[body]?.name=="Bodies",let text=field("Remove single body costs") else {return nil}
                    let entries=text.components(separatedBy:" / ")
                    guard entries.count==2 else {return nil}
                    var prices=[String:Int](),law:String?
                    for (i,entry) in entries.enumerated() {
                        let fields=entry.components(separatedBy:" · ")
                        guard fields.count==4-i,i != 0 || fields[0]=="Requirements Operator 2",
                              fields[fields.count-3].hasPrefix("Requirements Sociotech "),
                              fields[fields.count-2].hasPrefix("Cost Resource "),fields.last?.hasPrefix("Amount ")==true,
                              let rule=fields[fields.count-3].split(separator:" ").last.map(String.init),
                              OriginalRecord.index[rule]?.kind=="society · laws",law==nil || law==rule,
                              let id=fields[fields.count-2].split(separator:" ").last.map(String.init),
                              let key=OriginalRecord.index[id]?.name.lowercased(),key==["wood","steel"][i],
                              let cost=fields.last?.split(separator:" ").last.flatMap({Int($0)}),
                              cost>0,cost<100000 else {return nil}
                        law=rule
                        prices[key]=cost
                    }
                    resource="bodies"
                    alternative=law
                    costs=prices
                } else {
                    resource=nil
                    alternative=nil
                    costs=[:]
                }
            }

            func price(_ known:Set<String>)->(String,Int)? {
                guard let law=alternative else {return nil}
                let key=known.contains(law) ? "steel":"wood"
                return costs[key].map{(key,$0)}
            }
        }

        struct Body {
            let id,minute:Int
            var ceremony:String?
            var stored=false
        }
        struct Artifact {
            let found:Int
            var count:Int
        }
        struct Visits {
            let activity:String
            let duration:Int
        }

        struct BridgeLink:Decodable {
            let slot,bounds,zone:String
        }

        // AreaUnblock es un SwitchEffect. Reducir solo la rama de la parcela ligada al
        // edificio activo. Los efectos de cámara y relato quedan fuera de la prueba.
        private struct Crossing {
            let building,bounds,flag:String
        }
        private static let crossings:[String:Crossing] = {
            let events=OriginalRecord.index.values.filter{$0.name=="AreaUnblock" && $0.kind=="gameevents · directories"}
            guard events.count==1,let event=events.first,event.edges.contains(["Estado","enabled","True"]),
                  event.edges.contains(["Datos","probability","1.0"]),
                  let trigger=event.edges.first(where:{$0[1]=="triggers" && $0[2].hasPrefix("kind BuildingActivationEventTrigger · ")})?[2],
                  trigger.hasSuffix(" · change 0"),
                  let building=trigger.components(separatedBy:" · ").first(where:{$0.hasPrefix("template ")})?.split(separator:" ").last,
                  let effect=event.edges.first(where:{$0[1]=="effects" && $0[2].hasPrefix("kind SwitchEffect · cases name ")})?[2]
                  else {return [:]}
            var result=[String:Crossing]()
            for branch in effect.components(separatedBy:" / name ") {
                guard let entity=branch.components(separatedBy:" · ").first(where:{$0.hasPrefix("entity BridgeSlot_")}) else {continue}
                let slot=String(entity.dropFirst("entity ".count))
                let suffix=slot.dropFirst("BridgeSlot_".count)
                let bounds="PLACEMENT_BLOCK_BOUNDS_CustomMesh_"+suffix
                let flag="Bridge_"+suffix
                let condition=" · conditions kind SelectedContextCheckExpression · check 1 · selector kind EntitiesByNameSelector · entity "+slot +
                    " · conditions kind PlacementAreaHasBoundEntitiesExpression · conditions kind BuildingIsActiveExpression · negate False" +
                    " / kind IntegerComparisonExpression · left kind VariableValueIntegerExpression · is_global True · variable "+flag +
                    " · comparison 0 · right kind ConstantIntegerExpression · value 0"
                let destroy=" · effects kind SelectEffect · selector kind EntitiesByNameSelector · entity "+bounds+" · effects kind DestroyEntityEffect / "
                let update=" / kind SetVariableEffect · is_global True · variable "+flag+" · operator 0 · value kind ConstantIntegerExpression · value 1 / "
                guard branch.contains(condition+destroy),branch.contains(update),result[slot]==nil else {return [:]}
                result[slot]=Crossing(building:String(building),bounds:bounds,flag:flag)
            }
            return result
        }()
        private(set) var bridgeFlags=[String:String]()

        fileprivate mutating func releaseBridge(_ u:Unit,_ link:BridgeLink,city:City,layout:inout MapDesign)->Bool {
            guard !u.building,!u.dismantling,u.power,!u.needsStreet || u.street,
                  let branch=Self.crossings[link.slot],branch.building==u.identity,branch.bounds==link.bounds,
                  bridgeFlags[branch.flag]==nil,!bridgeFlags.values.contains(u.id),
                  let i=city.info.zones.firstIndex(where:{$0.id==link.zone}),i>0,city.rings.indices.contains(i)
                  else {return false}
            // Una edición del usuario puede haber reemplazado o reordenado los polígonos.
            // Retirar solo el bloqueo original, nunca el perímetro ni un contorno ajeno.
            var zones=layout.zones ?? city.rings
            let matches=zones.indices.dropFirst().filter{zones[$0]==city.rings[i]}
            guard matches.count==1,let target=matches.first else {return false}
            zones.remove(at:target)
            layout.zones=zones
            bridgeFlags[branch.flag]=u.id
            return true
        }

        struct Walk {
            let inner,outer:Int
            let square:Bool
            let cells:Set<Cell>

            init?(row:OriginalRecord,grid:Double) {
                func number(_ name:String)->Double? {
                    row.edges.first{$0[0]=="WalkingSquare" && $0[1]==name}.flatMap{Double($0[2])}
                }
                guard let a=number("Min radius"),let b=number("Max radius"),let mode=number("Mode"),
                      mode==0 || mode==1,grid>0,a>=0,b<=100,b-grid>a else {return nil}
                inner=Int(a)
                outer=Int(b-grid)
                square=mode==1
                // Proyección de los anillos de FrostpunkGrid. Las plazas usan círculo,
                // la del consejo usa cuadrado. Se resta el disco interior salvo con radio cero.
                func filled(_ radius:Int)->Set<Cell> {
                    var cells=Set<Cell>()
                    var x=radius,error=1-radius
                    for y in 0...radius {
                        if y>x {break}
                        for i in -x...x {
                            cells.insert(Cell(x:i,z:y))
                            cells.insert(Cell(x:y,z:i))
                            cells.insert(Cell(x:i,z:-y))
                            cells.insert(Cell(x:-y,z:i))
                        }
                        if mode==0 {
                            if error>=0 {x-=1;error-=2*x}
                            error+=2*y+3
                        }
                    }
                    return cells
                }
                cells=filled(outer).subtracting(inner>0 ? filled(inner):[])
            }

            func available(at u:Unit,grid:Double,units:[String:Unit])->Set<Cell> {
                guard u.position.count==2,grid>0 else {return []}
                // Bloquear el centro declarado. Falta trasladar a esta malla las huellas giradas completas.
                var result=cells
                for other in units.values where other.position.count==2 && Community.blockers.contains(other.identity) {
                    let x=(other.position[0]/grid+0.5).rounded(.down)-(u.position[0]/grid+0.5).rounded(.down)
                    let z=(other.position[1]/grid+0.5).rounded(.down)-(u.position[1]/grid+0.5).rounded(.down)
                    if let dx=Int(exactly:x),let dz=Int(exactly:z) {result.remove(Cell(x:dx,z:dz))}
                }
                return result
            }
        }

        static let blockers=Set(OriginalRecord.index.compactMap{key,row in
            row.kind=="Plantilla 1281" && row.edges.contains(["Building","Blocking cells","True"]) ? key:nil
        })
        static let burials=OriginalRecord.index.filter{$0.value.kind=="Plantilla 1281"}.compactMapValues(Burial.init)
        static let visits:[String:Visits]=OriginalRecord.index.compactMapValues{row in
            guard row.kind=="Plantilla 1281",
                  let activity=row.edges.first(where:{$0[0]=="VisitorStatistics" && $0[1]=="Activity type"})?[2],
                  OriginalRecord.index[activity]?.kind=="behavioursystem · Activity types",
                  let text=row.edges.first(where:{$0[0]=="VisitorStatistics" && $0[1]=="Expire time interval"})?[2],
                  text.hasPrefix("Time "),text.hasSuffix(" · Unit 1"),
                  let days=text.split(separator:" ").dropFirst().first.flatMap({Double($0)}),
                  let minutes=Int(exactly:days*1440),minutes>0,days<365 else {return nil}
            return Visits(activity:activity,duration:minutes)
        }
        static let artifacts=OriginalRecord.index.filter{$0.value.kind=="worldmap · Artifacts"}.mapValues(\.name)
        static let archives=Set(OriginalRecord.index.compactMap{key,row in
            row.kind=="Plantilla 1281" && row.edges.contains(["Panel de selección","ARTIFACT_DEPOT","UI-ARTIFACT_DEPOT"]) ? key:nil
        })

        private(set) var waiting=[Body]()
        private(set) var buried=[String:[Body]]()
        private(set) var collection=[String:Artifact]()
        private(set) var walkers=[Int:(id:String,cell:Cell)]()
        private var visitors=[String:[Int:Int]]()
        private var deliveries=Set<String>()
        private var serial=0

        func recent(_ id:String,_ minute:Int)->[Int:Int] {
            visitors[id,default:[:]].filter{$0.value>minute}
        }

        mutating func remove(_ id:String) {
            visitors[id]=nil
            walkers=walkers.filter{$0.value.id != id}
            // La prueba conserva los restos hasta que se indique el nuevo destino.
            if let displaced=buried.removeValue(forKey:id) {waiting.append(contentsOf:displaced)}
        }

        mutating func apply(_ order:Order,to u:Unit,minutes:Int,known:Set<String>,workers:Int,
                            roster:inout [String:Int],people:inout Int,stock:inout [String:Int],
                            gridSize:Double,units:[String:Unit]) throws ->String {
            let leaving:Bool
            if case .leave=order {leaving=true} else {leaving=false}
            guard leaving || (!u.building && !u.dismantling && u.power && (!u.needsStreet || u.street)) else {
                throw Problem("Se necesita un edificio terminado, conectado y en servicio.")
            }
            let id=u.id
            switch order {
            case .loss:
                guard Self.burials[u.identity] != nil else {throw Problem("El edificio carece de registro funerario.")}
                guard workers>0,people>0,roster["Workers",default:0]>0 else {throw Problem("Falta un obrero disponible.")}
                roster["Workers",default:0]-=1
                walkers[people]=nil
                for venue in visitors.keys {visitors[venue]?[people]=nil}
                people-=1
                serial+=1
                waiting.append(Body(id:serial,minute:minutes))
                return "Baja de prueba · obrero № \(serial) pendiente de traslado"
            case .bury(let number):
                guard let rule=Self.burials[u.identity],let i=waiting.firstIndex(where:{$0.id==number}) else {
                    throw Problem("Baja inexistente o ya trasladada.")
                }
                guard buried[id,default:[]].count<Int32.max else {throw Problem("Sin plazas disponibles.")}
                var entry=waiting.remove(at:i)
                entry.ceremony=rule.ceremony.flatMap{known.contains($0) ? $0:nil}
                if let key=rule.resource,!entry.stored {stock[key,default:0]+=1;entry.stored=true}
                if entry.stored,rule.resource==nil {stock["bodies",default:0]=max(0,stock["bodies",default:0]-1);entry.stored=false}
                buried[id,default:[]].append(entry)
                return "Traslado de prueba · № \(number)"+(entry.ceremony==nil ? "":" · ley de ceremonia vigente")
            case .removeBodies(let count):
                guard let burial=Self.burials[u.identity],let key=burial.resource,let (resource,price)=burial.price(known),
                      count>0,count<=buried[id,default:[]].count,stock[key,default:0]>=count else {
                    throw Problem("Elige una cantidad disponible en esta morgue.")
                }
                let cost=price*count
                guard stock[resource,default:0]>=cost else {throw Problem("Material insuficiente para retirar los cuerpos.")}
                buried[id]?.removeFirst(count)
                stock[key,default:0]-=count
                stock[resource,default:0]-=cost
                return "Retirada de \(count) · −\(cost) de "+(resource=="wood" ? "madera":"acero")
            case .visit(let citizen,let activity):
                guard let rule=Self.visits[u.identity],citizen>0,citizen<=people,rule.activity==activity else {
                    throw Problem("Habitante o actividad de visita incompatible.")
                }
                visitors[id]=recent(id,minutes)
                visitors[id,default:[:]][citizen]=minutes+rule.duration
                return "Visita de prueba · habitante № \(citizen)"
            case .walk(let citizen,let cell):
                guard citizen>0,citizen<=people,let row=OriginalRecord.index[u.identity],let rule=Walk(row:row,grid:gridSize),
                      rule.available(at:u,grid:gridSize,units:units).contains(cell) else {
                    throw Problem("Celda de paseo bloqueada o fuera del recorrido.")
                }
                if let previous=walkers[citizen] {
                    guard previous.id==id,abs(previous.cell.x-cell.x)+abs(previous.cell.z-cell.z)==1 else {
                        throw Problem("Elige una celda contigua o termina el paseo anterior.")
                    }
                }
                walkers[citizen]=(id,cell)
                return "Paseo de prueba · \(cell.x), \(cell.z)"
            case .leave(let citizen):
                guard walkers[citizen]?.id==id else {throw Problem("El habitante no está aquí.")}
                walkers[citizen]=nil
                return "Paseo terminado"
            case .retrieve(let key,let delivery):
                guard Self.archives.contains(u.identity),let name=Self.artifacts[key],!delivery.isEmpty else {
                    throw Problem("El archivo requiere una reliquia y un envío identificados.")
                }
                guard deliveries.insert(delivery).inserted else {throw Problem("Este envío ya fue recibido.")}
                collection[key,default:Artifact(found:minutes,count:0)].count+=1
                return "Reliquia recibida · "+name
            }
        }
    }
}

extension TestCity.Community {
    // InitAreaEffects y UpdateAffectingAreaEffects usan XZ, rango al cuadrado y
    // comparación estricta. El radio de dibujo no determina quién queda dentro.
    static func inRange(_ a:[Double],_ b:[Double],_ radius:Double)->Bool {
        guard a.count==2,b.count==2,radius.isFinite else {return false}
        let x=Float(a[0])-Float(b[0]),z=Float(a[1])-Float(b[1])
        let limit=radius<0 ? Float.greatestFiniteMagnitude:Float(radius)*Float(radius)
        return x*x+z*z<limit
    }

    struct Aura {
        let modifier,category:String
        let range,display:Double
        let hope,discontent:Float
        let strike:Int
        let agitator:Bool
        var home:Bool {hope != 0 || discontent != 0}
        func matches(_ source:TestCity.Unit,_ target:TestCity.Unit)->Bool {
            !target.building && !target.dismantling && source.id != target.id && target.finishedTemplate==nil
            && (!home || target.residents>0) && target.plan.categories?.contains(category)==true
            && TestCity.Community.inRange(source.position,target.position,range)
        }
        init?(_ text:String) {
            func field(_ name:String)->String? {
                text.components(separatedBy:" · ").first{$0.hasPrefix(name+" ")}.map{String($0.dropFirst(name.count+1))}
            }
            guard !text.contains("Requirements "),!text.contains("Excluded building categories "),
                  let key=field("Modifier"),let row=OriginalRecord.index[key],
                  let category=field("Required building categories"),category.count==32,
                  let radius=field("Range").flatMap(Double.init),let visual=field("Displayed range").flatMap(Double.init),
                  row.edges.contains(["Datos","kind","PlaceModifier"]),row.edges.contains(["Datos","stacks","1"]),
                  !row.edges.contains(where:{$0[1]=="conditions"}) else {return nil}
            func bonus(_ key:String)->Float {
                guard let value=row.edges.first(where:{$0[1]==key})?[2],
                      value.hasPrefix("role 0 · bonus "),value.hasSuffix("difficulty True"),
                      let amount=Float(value.split(separator:" ")[4]),amount.isFinite else {return 0}
                return amount
            }
            modifier=key
            self.category=category
            range=radius
            display=visual
            hope=bonus("hope")
            discontent=bonus("discontent")
            strike=row.edges.first(where:{$0[1]=="strike"}).flatMap{Int($0[2])} ?? 0
            agitator=row.edges.contains(["Datos","statuses","Agitator"])
            guard home || strike != 0 || agitator else {return nil}
        }
    }

    // Evitar aplicar una política del simulador o una bonificación por visitar el lugar.
    // Los modificadores del hogar se resuelven por residentes. Las plazas sin personal
    // conservan el estado local de huelga/agitador, sin atribuirles un discurso ejecutado.
    static let auras:[String:[Aura]]=OriginalRecord.index.compactMapValues{row in
        guard row.kind=="Plantilla 1281",!row.edges.contains(where:{$0[0]=="Employment"}),
              let text=row.edges.first(where:{$0[0]=="PassiveEffects" && $0[1]=="Area effects"})?[2],
              !text.contains("Requirements ") else {return nil}
        let sources=text.components(separatedBy:" / ").compactMap(Aura.init)
        return sources.isEmpty ? nil:sources
    }
    static let settings:[String:[String]]={
        var result=[String:[String]]()
        for row in OriginalRecord.index.values where row.kind=="difficulty · settings" && ["Hope","Discontent"].contains(row.name) {
            result[row.name]=row.edges.filter{$0[1]=="levels"}.map{$0[2]}
        }
        return result
    }()

    static func adjusted(_ value:Float,_ setting:String,_ difficulty:Int)->Float {
        let levels=["Easy","Medium","Hard","Frostbite"]
        guard value != 0,levels.indices.contains(difficulty),
              let row=settings[setting]?.first(where:{$0.hasPrefix("name "+levels[difficulty]+" · ")}) else {return 0}
        if row.hasSuffix("default True") {return value}
        let field=setting.lowercased()+"_bonus_"+(value>0 ? "positive":"negative")+" "
        guard let factor=row.components(separatedBy:field).dropFirst().first?.split(separator:" ").first.flatMap({Float($0)}),
              factor.isFinite,factor>=0 else {return 0}
        return value*factor
    }

    struct Impact {
        var hope=Float(0),discontent=Float(0),strike=0,agitator=false
        var sources=Set<String>()
    }
}

extension TestCity {
    func socialSources(_ u:Unit)->[Community.Aura] {
        // Las fuentes atendidas por personal requieren evaluar su turno y sus restricciones.
        guard u.limit==0,!u.building,!u.dismantling,u.power,!u.needsStreet || u.street else {return []}
        return Community.auras[u.identity] ?? []
    }

    func socialTargets(_ source:Unit,_ aura:Community.Aura)->[Unit] {
        units.values.filter{aura.matches(source,$0)}
    }

    func socialImpact(_ id:String)->Community.Impact {
        var impact=Community.Impact()
        guard let target=units[id] else {return impact}
        for key in units.keys.sorted() {
            guard let source=units[key] else {continue}
            for aura in socialSources(source) where !impact.sources.contains(aura.modifier) &&
                aura.matches(source,target) {
                impact.sources.insert(aura.modifier)
                impact.hope+=Community.adjusted(aura.hope,"Hope",difficulty)
                impact.discontent+=Community.adjusted(aura.discontent,"Discontent",difficulty)
                impact.strike+=aura.strike
                impact.agitator=impact.agitator || aura.agitator
            }
        }
        return impact
    }
}
