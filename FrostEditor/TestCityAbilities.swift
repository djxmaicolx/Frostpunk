import Foundation

// Proyección restringida a las dos familias con contratos comprobados. Se siguen las referencias
// de Abilities de la variante seleccionada. Los textos traducidos de las fichas no deciden el efecto.
struct TestCityAbilities {
    struct WorkArea {
        let label,modifier,category:String
        let radius,displayRadius,citizen,automaton:Double
    }

    // Los dos elementos de Work siguen eAgentType (PopulationConfig). El filtro de categoría
    // y el alcance de efecto se leen por separado del alcance visual del panel.
    static let workAreas:[String:WorkArea] = {
        let records=OriginalRecord.index
        var result=[String:WorkArea]()
        for (key,row) in records where row.kind=="Plantilla 1281" {
            for edge in row.edges where edge.count==3 && edge[0]=="PassiveEffects" && edge[1]=="Area effects" {
                let fields=edge[2].components(separatedBy:" · ")
                func field(_ name:String)->String? {
                    fields.first{$0.hasPrefix(name+" ")}.map{String($0.dropFirst(name.count+1))}
                }
                guard let modifier=field("Modifier"),let effect=records[modifier],
                      effect.edges.contains(["Datos","kind","PlaceModifier"]),
                      effect.edges.contains(["Datos","statuses","Agitator"]),
                      effect.edges.contains(["Datos","stacks","1"]),
                      !effect.edges.contains(where:{$0[1]=="conditions"}),
                      let category=field("Required building categories"),category.count==32,
                      let radius=field("Range").flatMap(Double.init),radius>0,
                      let display=field("Displayed range").flatMap(Double.init) else {continue}
                let work=effect.edges.filter{$0[0]=="Datos" && $0[1]=="work"}.compactMap{Double($0[2])}
                guard work.count==2,work[0]>1,work[1]==1 else {continue}
                result[key]=WorkArea(label:row.name,modifier:modifier,category:category,radius:radius,
                                     displayRadius:display,citizen:work[0],automaton:work[1])
            }
        }
        return result
    }()
    struct Boiler {
        let technologies,excluded,efficient:Set<String>
        let heat,coal,saving:Int
    }
    struct Emergency {
        let law,policy:String
        let excluded:Set<String>
        let minutes,cooldown,rations:Int
    }
    let boilers:[Boiler]
    let emergency:[Emergency]

    static let index:[String:TestCityAbilities] = {
        let records=OriginalRecord.index
        func lines(_ row:OriginalRecord,_ field:String)->[String] {
            row.edges.compactMap{$0.count==3 && $0[1]==field ? $0[2]:nil}
        }
        func values(_ line:String,_ token:String)->[String] {
            line.components(separatedBy:token+" ").dropFirst().compactMap{$0.split(separator:" ").first.map(String.init)}
        }
        func number(_ line:String,_ token:String)->Int? {
            guard let raw=values(line,token).first,let x=Double(raw),let n=Int(exactly:x),abs(x)<10000 else {return nil}
            return n
        }
        var heat=[String:Boiler](),shifts=[String:Emergency]()
        for (id,row) in records where row.kind=="abilities · entries" {
            let show=lines(row,"show")
            switch lines(row,"category").first {
            case "BOILER_ABILITIES":
                guard let active=lines(row,"states").first(where:{$0.hasPrefix("modifier ")}),
                      let ref=values(active,"modifier").first,let effect=records[ref],
                      let steps=lines(effect,"active_temperature").first.flatMap(Int.init),
                      let upkeep=lines(effect,"upkeep").first,let resource=values(upkeep,"resource").first,
                      records[resource]?.name=="Coal",let cost=number(upkeep,"add"),cost>0,steps>0 else {continue}
                let enabled=show.filter{!$0.contains("operator 2")}.flatMap{values($0,"technology")}
                let excludes=show.filter{$0.contains("operator 2")}.flatMap{values($0,"technology")}
                guard !enabled.isEmpty else {continue}
                heat[id]=Boiler(technologies:Set(enabled),excluded:Set(excludes),efficient:Set(values(active,"technology")),
                                heat:steps,coal:cost,saving:number(active,"add") ?? 0)
            case "EMERGENCY_SHIFT_ABILITIES":
                let positive=show.filter{!$0.contains("operator 2")}
                let excludes=show.filter{$0.contains("operator 2")}.flatMap{values($0,"policy")+values($0,"unlock")}
                guard let law=positive.flatMap({values($0,"law")}).first,
                      let policy=positive.flatMap({values($0,"policy")}).first,
                      lines(row,"global_cooldown").first=="False",
                      let cooldown=lines(row,"cooldown").first,cooldown.hasSuffix("unit 2"),
                      let hours=number(cooldown,"value"),
                      let end=lines(row,"effects").first(where:{$0.hasPrefix("kind TimedEffect") && $0.contains("restore True")}),
                      end.contains("unit 2"),let time=number(end,"delay value"),time>0,hours>=time else {continue}
                var price=0
                if let cost=lines(row,"cost").first {
                    guard let key=values(cost,"resource").first,records[key]?.name=="Food Rations",
                          let count=number(cost,"amount"),count>0 else {continue}
                    price=count
                }
                shifts[id]=Emergency(law:law,policy:policy,excluded:Set(excludes),minutes:time*60,cooldown:hours*60,rations:price)
            default:continue
            }
        }
        var map=[String:TestCityAbilities]()
        for (key,row) in records where row.kind=="Plantilla 1281" {
            let refs=row.edges.filter{$0.count==3 && ($0[0]=="Abilities" || $0[0]=="Sustitución") && $0[1]=="Abilities"}
                .flatMap{$0[2].split(whereSeparator:{!$0.isHexDigit}).filter{$0.count==32}.map(String.init)}
            let levels=refs.compactMap{heat[$0]},commands=refs.compactMap{shifts[$0]}
            if !levels.isEmpty || !commands.isEmpty {map[key]=Self(boilers:levels,emergency:commands)}
        }
        return map
    }()
}
