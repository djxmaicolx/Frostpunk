import Foundation

extension TestCity {
    // Contratos de El último otoño. Las plazas y los modificadores se habilitan
    // por separado para que una relación incompleta no active las otras.
    enum Custody {
        static let colony="2cc818eae1a821a16d415ce53defff69"
        static let post="348d134595c36dacd9497417302ed35b"
        static let tower="c5cb776e47a2ada8554e753ec906066b"
        static let law="95176420b9af5f97504ac57516efd644"
        static let health="a1b9e164e979889f744f2f4263e3430f"
        static let servitude="21cc223d2c02ba9287434af7af223bca"
        static let work="ed4a1bafa60fc1b7154b86eae6e50cc9"
        static let label="01619e1e2b9194a04e4eebd0a6345bf4"
        static let power="70e63944bf38aea4df462655511c94d4"
        static let watch="597a3e51ed8b8282784882edd7e83dbe"
        static let rationing="645a618f0d5220b875470f392c497787"
        static let care="b70b1c602eb687893d4b39aadb97f46e"
        static func values(_ key:String,_ group:String,_ field:String)->[String] {
            OriginalRecord.index[key]?.edges.compactMap{$0[0]==group && $0[1]==field ? $0[2]:nil} ?? []
        }
        static let places:Int = {
            guard values("f7f363aa3dcb72adf449a50c763fef3c","Datos","label")==[label],
                  let poi=values(colony,"PlaceForAgent","POIs").first,
                  poi.contains("Activity 328807b399fe61a3d84045b39652ed4c"),
                  poi.contains("Min citizens 1 · Max citizens 25 · Conditions Required Labels "+label+" · Requires clear weather True · Requires heat zone False · Requires active place True")
            else {return 0}
            return 25
        }()
        static let coverage:Bool = {
            let modifier="49cd818b8a647f8f024e0094cfddb35f"
            guard values(colony,"PlaceActivity","Activate requirements").first?.hasSuffix("Modifier "+modifier)==true,
                  values(post,"PlaceForAgent","POIs").first?.contains("Min citizens 1 · Max citizens 5 · Conditions Required Labels 70e9fb00d7836081ec4fc8bb6b09a4a2")==true,
                  let effects=values(post,"PassiveEffects","Area effects").first else {return false}
            return effects.components(separatedBy:" / GUID ").contains {
                $0.contains("Requirements Sociotech "+law+" · Modifier "+modifier+" · Range 43.0 ·") &&
                $0.contains("Displayed range 40.0")
            }
        }()
        struct Toggle {
            let title,law,modifier:String
        }
        static let toggles:[String:Toggle] = {
            var result=[String:Toggle]()
            for (key,ability,lawID,modifier,title) in [
                (colony,"f8200c9d0b53bd9eb44bdc023e67179f",health,rationing,"Atención sanitaria racionada"),
                (tower,watch,servitude,power,"Panopticón")
            ] {
                let states=values(ability,"Datos","states")
                guard values(key,"Abilities","Abilities")==[ability],
                      values(key,"PlaceActivity","Can be turned off")==["False"],
                      values(ability,"Datos","kind")==["ToggleModifierAbility"],
                      values(ability,"Inicio","initial")==["0"],states.count==2,
                      states[0].contains("/Off/"),!states[0].contains("modifier "),
                      states[1].hasPrefix("modifier "+modifier+" ·"),states[1].contains("/On/"),
                      values(modifier,"Datos","kind")==["GlobalModifier"],
                      values(modifier,"Datos","stacks")==["1"],
                      values(modifier,"Datos","duration").first?.hasPrefix("value -1.0 ·")==true,
                      key != colony || values(ability,"Visibilidad","show")==["kind SociotechRequirement · law "+health]
                else {continue}
                result[key]=Toggle(title:title,law:lawID,modifier:modifier)
            }
            return result
        }()
        static let medical:Set<String> = {
            guard values(rationing,"Datos","categories")==["category af557ce6eac3f5ac16457c04a585eb7d · modifier "+care] else {return []}
            return Set(OriginalRecord.index.compactMap{key,row in
                key.hasSuffix("@El último otoño") && row.edges.contains{$0[0]=="PlaceForAgent" && $0[2].contains(care)} ? key:nil
            })
        }()
        static let safety:Bool = {
            let change="45b3e8b99f585f917e4c7d8a01f87a31",local="afbe78d49d5da7a44f4a90a7bdfc7c03"
            guard values(change,"Datos","safety")==["add -3 · multiplier 1.0"] else {return false}
            for (event,ability,add) in [
                ("b42331057874d098ca4650a114118d7e",true,true),("b0524dfc1e34a3a5194f0a55e0e92e2d",true,false),
                ("53702925e90cb3a9f845d1b3fc22e43e",false,true),("2c3d01ce090b058b4f4986389e0b717a",false,false)
            ] {
                let conditions=values(event,"Condición","conditions").joined(separator:" / ")
                let op=add ? "ApplyModifierEffect":"RemoveModifierEffect"
                guard let trigger=values(event,"Evento","triggers").first,
                      let effect=values(event,"Acción","effects").first,
                      trigger.contains(ability ? "ability "+watch:"role 1 · change -1"),
                      conditions.contains("modifier "+power+" · negate "+(ability && !add ? "True":"False")),
                      effect.contains(ability ? "delay value 0.10000000149011612 · unit 0":"delay value 0.05000000074505806 · unit 0"),
                      !ability || effect.contains("category "+work+" · active 0 · constructed 1"),
                      !add || (ability ? effect:conditions).contains("label "+label+" · negate False"),
                      effect.contains(op+" · modifier "+change),effect.contains(op+" · modifier "+local)
                else {return false}
            }
            return true
        }()
        // Cupo base en la sustitución de Cocina. Las plazas ampliadas y las
        // fases con condiciones de existencia alternativas siguen sin asignar.
        static let kitchen="59b3ef3d8505aea51a45828da82a1c3d@El último otoño"
        static let kitchenPlaces=values(kitchen,"Sustitución","PlaceForAgent").first?.contains("minimum 1 · maximum 5 · conditions  · clear True · heat False · active False")==true
        static func accepts(_ u:Unit)->Bool {
            u.identity==kitchen && kitchenPlaces && u.limit==5 && u.plan.categories?.contains(work)==true
        }
    }

    var freeConvicts:Int {convicts-units.values.reduce(0){$0+$1.crew}}
    func canUseCustody(_ u:Unit)->Bool {
        guard mode=="BUILDERS",let rule=Custody.toggles[u.identity],known.contains(rule.law),
              !u.building,!u.dismantling,u.power,(!u.needsStreet || u.street) else {return false}
        return u.identity==Custody.tower || u.guarded
    }
}
