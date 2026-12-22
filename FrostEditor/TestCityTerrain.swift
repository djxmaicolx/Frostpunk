import Foundation

extension TestCity {
    struct Heap {
        let id,key:String
        let position:[Double]
        var distance:Int
        let source:String
        var remaining:Int
        var workers=0
        var credit=0.0
        var manual:Bool {source=="pile" && distance>=0 && remaining>0}
    }

    // FrostSimulator/world.py. Proyección XZ de cuatro vecinos a 8 m. Las entregas en esta
    // malla son una estimación, no la navegación tridimensional de los habitantes del juego.
    struct Terrain {
        struct Cell:Hashable { let x,z:Int }
        let center:[Double]
        var reachable=[Cell:Int]()
        init(center:[Double],zones:[[[Double]]]) {
            self.center=center
            guard !zones.isEmpty,Placement.pointWarning(center,zones)==nil else {return}
            let start=Cell(x:0,z:0)
            var seen:Set<Cell>=[start], queue=[start],cursor=0
            reachable[start]=0
            while cursor<queue.count && queue.count<65536 {
                let c=queue[cursor]
                cursor+=1
                for (dx,dz) in [(0,1),(1,0),(0,-1),(-1,0)] {
                    let neighbor=Cell(x:c.x+dx,z:c.z+dz)
                    if !seen.insert(neighbor).inserted {continue}
                    let point=[center[0]+Double(neighbor.x)*8,center[1]+Double(neighbor.z)*8]
                    if Placement.pointWarning(point,zones) != nil {continue}
                    reachable[neighbor]=(reachable[c] ?? 0)+8
                    queue.append(neighbor)
                }
            }
        }
        func distance(_ point:[Double])->Int {
            guard point.count==2 else {return -1}
            let x=point[0]-center[0],z=point[1]-center[1]
            let a=Int((x/8).rounded()),b=Int((z/8).rounded())
            var nearest=Double.infinity,result = -1
            for i in a-3...a+3 {
                for j in b-3...b+3 {
                    guard let d=reachable[Cell(x:i,z:j)] else {continue}
                    let tail=hypot(x-Double(i)*8,z-Double(j)*8)
                    if tail<nearest && tail<=24 {
                        nearest=tail
                        result=d+Int(tail.rounded())
                    }
                }
            }
            return result
        }
    }
}
