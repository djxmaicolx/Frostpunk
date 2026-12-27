import Foundation

// Contrato con Readers/TestCityRules.py. Los valores proceden del perfil de la instalación.
struct TestCityRules: Decodable {
    // Los bancos de ciudad también se ejecutan sin WebKit. Leer únicamente la
    // sección de nombres del catálogo de la instalación, sin evaluar JavaScript.
    private struct Tree:Decodable {
        struct Catalog:Decodable {
            struct Law:Decodable {let id:String;let display:String?}
            let law:[Law]
        }
        let catalog:Catalog
        let labels:[String:String]
    }
    private static let tree:Tree? = {
        let url=EditorRuntime.cache.appendingPathComponent("Trees/Base.js")
        let prefix=Data("const DATA=".utf8)
        guard let data=try? Data(contentsOf:url,options:.mappedIfSafe),data.starts(with:prefix),data.last==59 else {return nil}
        return try? JSONDecoder().decode(Tree.self,from:data.dropFirst(prefix.count).dropLast())
    }()
    static func label(_ key:String)->String? {tree?.labels[key]}
    static let lawTitles:[String:String] = {
        guard let tree else {return [:]}
        var result=[String:String]()
        for row in tree.catalog.law {
            if let key=row.display,let title=tree.labels[key],!title.isEmpty {result[row.id]=title}
        }
        return result
    }()
    struct Requirement: Decodable {
        let test:String
        let key:String?
        let children:[Requirement]?
        let comparison,count:Int?
        let active,constructed:Bool?
    }
    struct Plan: Decodable {
        let template:String
        func requiresEngineers(_ identity:String)->Bool {
            components.contains("TechnologyResearch") || (components.contains("MedicalTreatment") && template != "HospitalOfMercy")
                || template=="PrefabFactory" || identity==TestCity.Custody.post
        }
        let recipes,shifts,components:[String]
        let gates:[Requirement]
        let workforce,minimum,beds,patients,insulation,temperature:Int
        let hunt,duration,heater,radius,delay:Double
        let phase,remove,refund:Double?
        let categories,conversions:[String]?
        let activation:[String:Int]?
        var upkeep:[String:Double]?
        let heaters:[Heat]?
        let dismantle,last,street,area:Bool
        var storage:[String:Int]
        var gather:[String:Double]
    }
    struct Adjustment: Decodable {
        let add,multiplier:Float
        func apply(_ value:Double)->Double {
            Double((Float(value)+add)*multiplier)
        }
    }
    struct Recipe: Decodable {
        struct Output: Decodable {
            let key:String
            var count:Int
            let steps:Int
        }
        let title:String
        let upfront:Bool
        let hours:Double
        let rate:Double?
        let produced:Adjustment?
        var cost:[String:Int]
        let needs:[Requirement]
        var outputs:[Output]
    }
    struct Tech: Decodable {
        let title:String
        let hours:Double
        let cost:[String:Int]
        let needs:[Requirement]
    }
    struct Law: Decodable {
        let title,exclusion:String
        let hours:Double
        let needs:[Requirement]
    }
    struct Heat: Decodable {
        let coal:Int
        let radius:Double?
        let needs:[Requirement]
    }
    struct Profile: Decodable {
        let scenario,mode:String
        let stock,population,capacity:[String:Int]
        var recipes:[String:Recipe]
        let tech:[String:Tech]
        var activity:[String:[String:Double]]
        let gathering:[String:[String:Adjustment]]?
        let phases:[String:Double]?
        let weather:[[Int]]
        let weatherIDs:[String]?
        let risk:[Double]
        let locks,known:[String]
    }
    let profiles:[String:[Profile]]
    let shipment:TestCity.ShipmentRoute
    let evacuation:TestCity.EvacuationRules
    let gridSize:Double
    var plans:[String:Plan]
    let laws:[String:Law]
    let steam:[String:Heat]
    let cancel,dismantle:Double

    // Los cambios de balance se aplican sobre una copia al abrir Mapa. El GUID de la receta es
    // independiente del edificio. Primero cambia el campo base y después interviene la dificultad.
    mutating func apply(_ changes:[String:Delta],to profile:inout Profile) throws {
        for field in changes.keys.sorted() {
            let parts=field.components(separatedBy:".")
            guard parts.count==3,let delta=changes[field] else {continue}
            let key=parts[0],group=parts[1],resource=parts[2],amount=delta.after
            // Los precios y horas de construcción se resuelven al emplazar el tipo y su variante.
            if group=="construction" {continue}
            guard amount.isFinite,amount>=Double(Float.leastNormalMagnitude),amount <= (group=="gathering" || group=="upkeep" ? Double(Float.greatestFiniteMagnitude) : Double(Int32.max)),
                  group=="gathering" || group=="upkeep" || amount.rounded()==amount else {
                throw Problem("Valor de balance inválido · "+field)
            }
            if group=="production" || group=="consumption" {
                guard var recipe=profile.recipes[key] else {continue}
                if group=="consumption",recipe.cost[resource] != nil {
                    recipe.cost[resource]=Int(amount)
                }
                if group=="production",let i=recipe.outputs.firstIndex(where:{$0.key==resource}) {
                    recipe.outputs[i].count=max(0,Int(recipe.produced?.apply(amount) ?? amount))
                }
                profile.recipes[key]=recipe
                continue
            }
            for id in plans.keys.filter({$0==key || $0.hasPrefix(key+"@")}) {
                guard var plan=plans[id] else {continue}
                switch group {
                case "capacity" where plan.storage[resource] != nil:
                    plan.storage[resource]=Int(amount)
                case "upkeep" where plan.upkeep?[resource] != nil:
                    plan.upkeep?[resource]=Double(Float(amount))
                case "gathering" where plan.gather[resource] != nil:
                    let value=Double(Float(amount))
                    plan.gather[resource]=value
                    profile.activity[id]?[resource]=profile.gathering?[id]?[resource]?.apply(value) ?? value
                default:continue
                }
                plans[id]=plan
            }
        }
    }

    static func load() throws -> TestCityRules {
        let url=EditorRuntime.cache.appendingPathComponent("TestCityRules.json")
        let data=try Data(contentsOf:url,options:.mappedIfSafe)
        let result=try JSONDecoder().decode(Self.self,from:data)
        guard !result.plans.isEmpty, result.profiles.count==9, result.gridSize>0,
              result.shipment.duration != nil, result.plans[result.shipment.station] != nil,
              result.profiles.values.allSatisfy({ profiles in
                profiles.count==4 && profiles.allSatisfy { profile in
                    profile.risk.count==6 && !profile.weather.isEmpty && profile.weather.allSatisfy{$0.count==2}
                    && profile.recipes.values.allSatisfy{$0.hours>=0 && $0.outputs.allSatisfy{$0.steps>0 && $0.count>=0}}
                }
              }) else {throw Problem("Perfil de simulación incompleto.")}
        return result
    }
}
