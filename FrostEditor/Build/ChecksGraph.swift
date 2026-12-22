import Foundation
import CryptoKit

// Entrada aislada para el mismo modelo de consulta que usa SwiftUI.
enum EditorRuntime {
    static let cache=URL(fileURLWithPath:CommandLine.arguments[1])
}

@main struct ChecksGraph {
    static func main() throws {
        let index=OriginalRecord.index
        let url=EditorRuntime.cache.appendingPathComponent("OriginalIndex.json")
        let hash=SHA256.hash(data:try Data(contentsOf:url,options:.mappedIfSafe))
            .map{String(format:"%02x",$0)}.joined()
        var lines=[hash,"id\trelaciones\tenlaces\ttareas"]
        var tasks=0,variants=0,links=0
        precondition(index.count==30484 && index.keys.count==OriginalRecord.keys.count)
        for key in OriginalRecord.keys {
            let item=index[key]!
            var trail=GraphTrail(key)
            let flow=OriginalFlow(item,trail.current)
            precondition(flow.visible.sorted()==Array(item.edges.indices))
            precondition(Set(flow.branches)==Set(item.edges.map{$0[0]}))
            if item.name=="Carpa" && item.edges.contains(["Evento observado · b7","Apagar","Desalojo"]) {
                precondition(flow.visible.contains{item.edges[$0][0]=="Condición"})
                let filtered=OriginalFlow(item,GraphLocation(key:key,search:"desalojo"))
                precondition(filtered.visible.contains{item.edges[$0][1]=="Apagar"})
                precondition(filtered.visible.allSatisfy{item.edges[$0].joined().localizedStandardContains("desalojo")})
            }
            precondition(item.matches(key,id:key))
            var references=0,structure=0
            if !item.base.isEmpty {
                precondition(OriginalRecord.identity(item.base,item.variant)==key)
                precondition(OriginalRecord.alternatives[item.base]?.contains(key)==true)
                precondition(item.edges.contains{$0[0]=="Sustitución"})
                precondition(item.edges != index[item.base]!.edges)
                trail.follow(item.base)
                precondition(trail.current.key==item.base)
                trail.back()
                precondition(trail.current.key==key)
                variants+=1
            }
            for (i,edge) in item.edges.enumerated() {
                precondition(edge.count==3 && !OriginalRecord.evidence(edge).detail.isEmpty)
                trail.current=GraphLocation(key:key,category:edge[0],selected:i,search:"consulta")
                let original=trail.current
                for target in OriginalRecord.targets(edge,from:key) {
                    precondition(index[target] != nil && target != key)
                    trail.follow(target)
                    precondition(trail.current==GraphLocation(key:target))
                    trail.back()
                    precondition(trail.current==original)
                    references+=1
                }
                if edge[0]=="Árbol de tareas" {
                    structure+=1
                    let neighbors=item.taskNeighbors(i)
                    precondition(flow.parents[i]==neighbors.first(where:{$0<i}))
                    let children=Int(edge[2].split(separator:" ").last!)!
                    precondition(neighbors.filter{$0>i}.count==children)
                    let depth=edge[1].split(separator:" ")[0].split(separator:".").count
                    precondition(neighbors.filter{$0<i}.count==(depth>1 ? 1:0))
                    for target in neighbors {
                        trail.follow(key,edge:target)
                        precondition(trail.current.selected==target && trail.current.key==key)
                        trail.back()
                        precondition(trail.current==original)
                    }
                }
            }
            tasks+=structure
            links+=references
            lines.append([key,String(item.edges.count),String(references),String(structure)].joined(separator:"\t"))
        }
        precondition(tasks==5184 && variants==13)
        try lines.joined(separator:"\n").write(to:URL(fileURLWithPath:CommandLine.arguments[2]),atomically:true,encoding:.utf8)
        print(index.count,"identidades",links,"enlaces navegables",tasks,"tareas",variants,"sustituciones")
    }
}
