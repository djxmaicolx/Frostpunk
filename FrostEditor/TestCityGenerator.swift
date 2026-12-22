import Foundation

// Proyección de los objetivos y desbloqueos del generador. La aparición de la primera señal
// es manual. Los eventos Generator Construction Progress desactivados no son una vía de avance.
struct TestCityGenerator {
    struct Chapter {
        let id,directory:String
        let steps:Set<String>
        let initial,success:[String]
        let next:String?
        let building,resource:String?
        let amount:Int
    }

    static let pieces:[String:GeneratorStep] = {
        struct Entry:Decodable {let generator:GeneratorStep?}
        struct Types:Decodable {let types:[String:Entry]}
        let url=EditorRuntime.cache.appendingPathComponent("BuildingTypes.json")
        guard let data=try? Data(contentsOf:url,options:.mappedIfSafe),
              let table=try? JSONDecoder().decode(Types.self,from:data) else {return [:]}
        var result=[String:GeneratorStep]()
        for (key,value) in table.types {
            guard let g=value.generator,g.count>0,let row=OriginalRecord.index[key],
                  row.edges.contains(["GeneratorConstruction","Construction step",g.step]),
                  row.edges.contains(["GeneratorConstruction","Al completar",g.finished]),
                  OriginalRecord.index[g.finished] != nil else {continue}
            if !g.last.allSatisfy({$0=="0"}) {
                guard row.edges.contains(["GeneratorConstruction","Última pieza del paso",g.last]),
                      OriginalRecord.index[g.last] != nil else {continue}
            }
            result[key]=g
        }
        return result
    }()

    static let paths:[String:[Chapter]] = {
        let index=OriginalRecord.index
        var entries=[String:Chapter]()
        func token(_ text:String,_ field:String)->String? {
            text.components(separatedBy:field+" ").dropFirst().first?.split(separator:" ").first.map(String.init)
        }
        for (id,row) in index where row.kind=="quests · directories" {
            let objectives=row.edges.filter{$0[1]=="objectives"}.map{$0[2]}
            let steps=objectives.filter{$0.hasPrefix("kind GeneratorConstructionStepFinishedQuestObjective")}
                .compactMap{token($0,"step")}
            guard !steps.isEmpty,
                  let parent=row.edges.first(where:{$0[0]=="Declarado en quests"})?[2],
                  let directory=index[parent]?.name else {continue}
            let buildings=objectives.filter{$0.hasPrefix("kind ActivateBuildingOfTypeQuestObjective") &&
                $0.contains("count 1 · existing True · keep False · asleep True")}.compactMap{token($0,"buildings")}
            let goods=objectives.filter{$0.hasPrefix("kind GatherResourceQuestObjective") &&
                $0.contains("existing True · decrease False")}
            guard buildings.count<=1,goods.count<=1,objectives.count==steps.count+buildings.count+goods.count else {continue}
            var resource:String?, amount=0
            if let item=goods.first {
                guard let ref=token(item,"resource"),let name=index[ref]?.name,
                      let value=token(item,"value").flatMap(Int.init),value>0 else {continue}
                resource=name.lowercased().replacingOccurrences(of:" ",with:"_")
                amount=value
            }
            func unlocks(_ field:String)->[String] {
                row.edges.filter{$0[1]==field && $0[2].hasPrefix("kind AddUnlockEffect · unlock ")}
                    .compactMap{token($0[2],"unlock")}
            }
            let initial=unlocks("initial")
            guard !initial.isEmpty else {continue}
            let next=row.edges.filter{$0[1]=="success" && $0[2].hasPrefix("kind TimedEffect") &&
                $0[2].contains("unit 0 · spread value 0.0 · unit 0 · effects kind StartQuestEffect · quest ")}
                .compactMap{token($0[2],"quest")}.first
            entries[id]=Chapter(id:id,directory:directory,steps:Set(steps),initial:initial,
                                success:unlocks("success"),next:next,building:buildings.first,
                                resource:resource,amount:amount)
        }
        var result=[String:[Chapter]]()
        for (mode,folder) in [("BUILDERS","Scenario Builders"),("Builders","CustomScenarios")] {
            let group=entries.filter{$0.value.directory==folder}
            let heads=Set(group.keys).subtracting(group.values.compactMap{$0.next})
            guard heads.count==1,let first=heads.first else {continue}
            var path=[Chapter](),cursor:String?=first
            while let id=cursor,let chapter=group[id],!path.contains(where:{$0.id==id}) {
                path.append(chapter)
                cursor=chapter.next
            }
            if path.count==4,cursor==nil,path.last?.success.isEmpty==false {result[mode]=path}
        }
        return result
    }()

    var chapter=0
    var workplace=false,resource=false
    var completed=Set<String>()
    var chapters:[Chapter]=[]
    var done:Bool {!chapters.isEmpty && chapter==chapters.count}
    var current:Chapter? {chapters.indices.contains(chapter) ? chapters[chapter]:nil}
}
