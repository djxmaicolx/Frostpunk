import Foundation

struct Lot: Decodable {
    let width, depth: Int
    let bearing: Double
    let minimum: Int?
    func size(_ turn: Int) -> (columns:Int, depth:Int) {
        let w = turn % 2 == 0 ? width : depth
        return (Int(ceil(Double(w)/0.68)), turn % 2 == 0 ? depth : width)
    }
}
struct Sector: Codable, Equatable {
    let ring, depth, turn: Int
    let start, span: Double
    var middle: Double { start + span/2 }
    var end: Int { ring + depth }
    func intersects(_ other: Sector) -> Bool {
        ring < other.end && other.ring < end && arcOverlap(start,span,other.start,other.span)
    }
}
func degrees(_ a:Double) -> Double {
    // A point due east can reproject to a small negative angle. Normalize 360 to 0 for FrostMaps.
    let value=a-360*floor(a/360)
    return value==360 ? 0:value
}
func arcOverlap(_ a:Double,_ w:Double,_ b:Double,_ h:Double) -> Bool {
    abs(degrees(a+w/2-b-h/2+180)-180) < (w+h)/2 - 0.0001
}
struct Street: Decodable {
    let inner,outer:Int
    let start,span:Double
    var connected:Bool
    func touches(_ s:Sector) -> Bool {
        guard connected else {return false}
        if span>0 {
            return (inner==s.ring || inner==s.end) && arcOverlap(start,span,s.start,s.span)
        }
        return inner<s.end && outer>s.ring && abs(abs(degrees(start-s.middle+180)-180)-s.span/2)<0.001
    }
}
struct OriginalLot:Decodable {
    let id:String
    let ring,depth:Int
    let start,span:Double
}
struct StreetGrid: Decodable {
    let id:String
    let center:[Double]
    let base,step,reserve:Double
    let roads:[Street]
    let occupied:[OriginalLot]
}
struct GridData: Decodable {
    let nets:[String:StreetGrid]
    let piles:[String:[[Double]]]
}
struct Construction: Decodable {
    let grids:[String:GridData]
    let lots:[String:Lot]
}
struct Polar {
    let net:StreetGrid
    let plans:[StreetPlan]
    let roads:[Street]
    let center:[Double]
    let lots:[String:Lot]
    let zones:[[[Double]]]
    let objects:[Placed]
    let occupied:[Sector]
    let piles:[[[Double]]]
    let autumn:Bool

    init(_ data:Construction, _ city:City, _ file:MapFile, _ mode:String, imported:[Placed] = []) {
        let grid=data.grids[city.id]!
        let design=file.layout
        let key=(design.rules?.mode ?? mode)=="Builders" ? "builders":"normal"
        let network=grid.nets[key] ?? grid.nets["normal"]!
        let origin=design.anchors[network.id] ?? network.center
        plans=design.streets ?? []
        roads=Street.network(network.roads,plans)
        net=network; center=origin; lots=data.lots
        zones=design.zones ?? city.rings
        autumn=city.id=="0d8ed6c5"
        objects=(design.objects+imported.filter { $0.role != nil }).filter(\.enabled)
        piles=grid.piles.map { id,box in
            guard let m=file.moves[id] else{return box}
            return box.map{[$0[0]+m.after[0]-m.before[0],$0[1]+m.after[1]-m.before[1]]}
        }
        occupied=network.occupied.map { a in
            if let p=design.anchors[a.id] ?? (origin==network.center ? nil : city.landmarks.first{$0.id==a.id}?.pos) {
                let x=p[0]-origin[0],z=p[1]-origin[1]
                let r=max(1,hypot(x,z))
                let ring=max(0,Int(((r-network.base)/network.step-Double(a.depth)/2).rounded()))
                let w=min(359,a.span*(network.base+network.step*(Double(a.ring)+Double(a.depth)/2))/r)
                return Sector(ring:ring,depth:a.depth,turn:0,start:atan2(z,x)*180 / .pi-w/2,span:w)
            }
            return Sector(ring:a.ring,depth:a.depth,turn:0,start:a.start,span:a.span)
        }
    }
    var first:Int { Int(ceil((net.reserve-net.base)/net.step)) }
    func minimum(_ o:Placed?)->Int {
        if let o,let override=o.lot(lots)?.minimum {return override}
        return first
    }
    func label(_ o:Placed?)->String {
        if autumn && minimum(o)==0 {return "Puesto de recolección · acceso desde el anillo 0"}
        return reserved
    }
    var last:Int { min(128,Int(ceil(((zones[0].map(distance).max() ?? 0)-net.base)/net.step))) }
    func radius(_ i:Int)->Double { net.base+net.step*Double(i) }
    func distance(_ p:[Double])->Double { hypot(p[0]-center[0],p[1]-center[1]) }
    func angle(_ p:[Double])->Double { degrees(atan2(p[1]-center[1],p[0]-center[0])*180 / .pi) }
    func point(_ r:Double,_ a:Double)->[Double] {
        let t=a * .pi / 180
        return [center[0]+r*cos(t),center[1]+r*sin(t)]
    }
    func arc(_ r:Double,_ start:Double,_ span:Double)->[[Double]] {
        let n=max(1,Int(ceil(span/3)))
        return (0...n).map { point(r,start+span*Double($0)/Double(n)) }
    }
    func shape(_ s:Sector)->[[Double]] {
        arc(radius(s.ring),s.start,s.span)+arc(radius(s.end),s.start,s.span).reversed()
    }
    func obstacles(_ skip:String)->[Sector] {
        occupied+objects.compactMap { o in
            guard o.id != skip, let lot=o.lot(lots) else{return nil}
            if let s=o.polar{return s}
            let r=max(1,distance(o.pos))
            let h=max(1,Int((Double(lot.depth)*o.scale).rounded()))
            let w=min(359,Double(lot.width)*net.step*o.scale/r*180 / .pi)
            return Sector(ring:max(0,Int(((r-net.base)/net.step-Double(h)/2).rounded())),depth:h,turn:0,start:angle(o.pos)-w/2,span:w)
        }
    }
    // Arcos libres entre carreteras radiales y edificios. Una carretera circular
    // solo impide atravesarla. Los recursos se comprueban después del ajuste.
    func intervals(_ ring:Int,_ depth:Int,_ skip:String)->[(start:Double,span:Double,count:Int)] {
        let r=radius(ring)+net.step*Double(depth)/2
        var blocks=[(Double,Double)]()
        for o in obstacles(skip) where o.ring<ring+depth && o.end>ring {
            blocks.append((degrees(o.start),o.span))
        }
        for road in roads where road.inner<ring+depth && road.outer>ring {
            blocks.append((degrees(road.start),road.span))
        }
        let cuts=Set(blocks.flatMap{[$0.0,degrees($0.0+$0.1)]}).sorted()
        let edges=cuts.isEmpty ? [0,360] : cuts+[cuts[0]+360]
        var result=[(Double,Double,Int)]()
        for (a,b) in zip(edges,edges.dropFirst()) where b-a>0.0001 {
            if blocks.contains(where:{$0.1>0 && degrees((a+b)/2-$0.0)<$0.1}) {continue}
            let count=Int(floor((b-a) * .pi/180*r/(net.step*0.68)))
            if count>0 {result.append((a,b-a,count))}
        }
        return result
    }
    func snap(_ o:Placed, turn:Int, search:Bool=false, preferRoad:Bool=false) throws -> Placed {
        guard let lot=o.lot(lots), validPosition(o.pos), (0...3).contains(turn) else {throw Problem("Posición no válida.")}
        let (cols,h)=lot.size(turn)
        let r=distance(o.pos), a=angle(o.pos)
        let index=max(minimum(o),Int(((r-net.base)/net.step-Double(h)/2).rounded()))
        if !search && r<radius(minimum(o)) {throw Problem(minimum(o)==0 ? "Zona central del generador" : reserved)}
        let limit=last
        guard index+h<=limit else {throw Problem("Fuera de la malla de construcción.")}
        var fallback:Placed?
        // Si hay varios huecos, dar prioridad a la dirección elegida por el usuario.
        for i in index...(search ? limit-h:index) {
            let mid=radius(i)+net.step*Double(h)/2
            var candidates=[Sector]()
            for band in intervals(i,h,o.id) where band.count>=cols {
                let step=band.span/Double(band.count)
                let shift=degrees(a-band.start)
                let full=band.span>=359.999 && !roads.contains{$0.span==0 && $0.inner<i+h && $0.outer>i}
                let near=Int((shift/step-Double(cols)/2).rounded())
                let slots=search ? Array(0...(band.count-cols)) : [full ? near:max(0,min(near,band.count-cols))]
                for j in slots {
                    candidates.append(Sector(ring:i,depth:h,turn:turn,start:degrees(band.start+Double(j)*step),span:step*Double(cols)))
                }
            }
            candidates.sort {abs(degrees($0.middle-a+180)-180)<abs(degrees($1.middle-a+180)-180)}
            for s in candidates {
                if !search && abs(degrees(s.middle-a+180)-180)>s.span/2+0.001 {continue}
                var result=o
                result.polar=s; result.scale=1; result.solid=true
                result.pos=point(mid,s.middle)
                result.rotation=degrees(s.middle-lot.bearing+Double(turn)*90+180)-180
                if let issue=conflict(result) {
                    if search {continue}
                    throw Problem(issue)
                }
                if preferRoad && !roads.contains(where:{$0.touches(s)}) {
                    if fallback==nil {fallback=result}
                    continue
                }
                return result
            }
            if fallback != nil && i > (roads.map(\.outer).max() ?? 0) {break}
        }
        if let fallback {return fallback}
        throw Problem("No queda un sector libre aquí. Prueba en otro anillo.")
    }
    var reserved:String { autumn ? "Obra del generador · anillos 0–5 reservados (radio 50)" : "Zona central del generador" }
    func conflict(_ o:Placed)->String? {
        guard let s=o.polar else{return nil}
        if s.ring<minimum(o) {return label(o)}
        if !poseMatches(o) {return "Posición incompatible con la malla actual"}
        if obstacles(o.id).contains(where:s.intersects) {return "Sector ocupado por otro edificio"}
        for road in roads where road.inner<s.end && road.outer>s.ring {
            if arcOverlap(s.start,s.span,road.start,road.span) {return "Una calle atraviesa la huella"}
        }
        let box=shape(s)
        if !Placement.inside(box[0],zones[0]) || Placement.edges(box,zones[0]) {return "La huella sale del perímetro"}
        if zones.dropFirst().contains(where:{Placement.overlap(box,$0)}) {return "Bloqueo de construcción"}
        if piles.contains(where:{Placement.overlap(box,$0)}) {return "Pila de recursos en la huella"}
        for other in objects where other.id != o.id && other.solid && other.polar==nil && Placement.overlap(box,other.corners) {
            return "Solape con "+other.name
        }
        return nil
    }
    func warnings(_ o:Placed)->[String] {
        guard o.enabled else{return []}
        if let s=o.polar {
            var issues=[String]()
            if let reason=conflict(o) {issues.append(reason)}
            if !roads.contains(where:{$0.touches(s)}) {issues.append("Sin contacto con una calle conectada")}
            return issues
        }
        var issues=Placement.warnings(o,zones,objects)
        if let spec=o.lot(lots) {
            if piles.contains(where:{Placement.overlap(o.corners,$0)}) {issues.insert("Pila de recursos en la huella",at:0)}
            if distance(o.pos)-Double(spec.depth)*net.step*o.scale/2<radius(minimum(o)) {issues.insert(label(o),at:0)}
            issues.append("Sin ajuste polar")
        }
        return issues
    }
}

extension Polar {
    // Mismas divisiones para Plano y el lienzo superpuesto sobre WebGL.
    func bands(_ selected:Placed?) -> [[Double]] {
        let skip=selected?.id ?? ""
        let chosen=selected?.polar
        var rows=[[Double]]()
        var i=minimum(selected)
        let end=last
        while i<end {
            let depth=chosen?.ring==i ? (chosen?.depth ?? 1):1
            for b in intervals(i,depth,skip) {
                rows.append([radius(i),radius(i+depth),b.start,b.span,Double(b.count)])
            }
            i+=depth
        }
        return rows
    }
    func streetPath(_ road:Street)->[[Double]] {
        if road.span>0 {return arc(radius(road.inner),road.start,road.span)}
        return [point(radius(road.inner),road.start),point(radius(road.outer),road.start)]
    }
    func poseMatches(_ o:Placed)->Bool {
        guard let s=o.polar,let lot=o.lot(lots) else{return true}
        let mid=radius(s.ring)+Double(s.depth)*net.step/2
        let p=point(mid,s.middle)
        let pitch=mid*s.span * .pi / 180 / Double(lot.size(s.turn).columns)
        let yaw=degrees(s.middle-lot.bearing+Double(s.turn)*90+180)-180
        return hypot(o.pos[0]-p[0],o.pos[1]-p[1])<0.002 && abs(o.rotation-yaw)<0.002 &&
            pitch>=0.68*net.step-0.0001 && pitch<=0.68*net.step*(1+1/Double(lot.size(s.turn).columns))+0.0001
    }
}

extension MapFile {
    // Solo se confirma la operación cuando todos los edificios libres caben.
    func fittingBuildings(_ data:Construction,_ city:City,_ mode:String) throws -> MapFile {
        var next=self
        var d=layout
        let pending=d.objects.indices.filter {
            let o=d.objects[$0]
            return o.enabled && o.polar==nil && o.lot(data.lots) != nil
        }
        for i in pending {d.objects[i].enabled=false}
        for i in pending {
            next.setDesign(d)
            let grid=Polar(data,city,next,mode)
            var o=d.objects[i]
            o.enabled=true
            d.objects[i]=try grid.snap(o,turn:0,search:true)
        }
        if !pending.isEmpty {next.setDesign(d)}
        return next
    }
}

// Solo se guarda la geometría. La conexión se deriva de la red en cada revisión.
struct StreetPlan:Codable,Equatable {
    let inner,outer:Int
    let start,span:Double
    var valid:Bool {
        (0...128).contains(inner) && (0...128).contains(outer) && (0..<360).contains(start) &&
        ((span==0 && inner<outer) || (inner>0 && inner==outer && (1...180).contains(span)))
    }
    var road:Street {Street(inner:inner,outer:outer,start:start,span:span,connected:false)}
}

extension Street {
    func containsAngle(_ angle:Double)->Bool {
        abs(degrees(angle-start-span/2+180)-180)<=span/2+0.0001
    }
    func meets(_ b:Street)->Bool {
        guard inner<=b.outer && outer>=b.inner else{return false}
        return containsAngle(b.start) || b.containsAngle(start)
    }
    func overlaps(_ b:Street)->Bool {
        if span>0 && b.span>0 {return inner==b.inner && arcOverlap(start,span,b.start,b.span)}
        return span==0 && b.span==0 && inner<b.outer && outer>b.inner && containsAngle(b.start)
    }
    static func network(_ original:[Street],_ plans:[StreetPlan])->[Street] {
        if plans.isEmpty {return original}
        var roads=original+plans.map(\.road)
        var pending=roads.indices.filter{!roads[$0].connected}
        var queue=roads.filter(\.connected)
        while let from=queue.popLast(), !pending.isEmpty {
            pending=pending.filter { i in
                guard from.meets(roads[i]) else{return true}
                roads[i].connected=true
                queue.append(roads[i])
                return false
            }
        }
        return roads
    }
}

extension Polar {
    var contacts:Int {
        objects.compactMap(\.polar).filter{lot in roads.contains{$0.touches(lot)}}.count
    }
    func validateStreets(appending candidate:StreetPlan?=nil) throws {
        if plans.isEmpty && candidate==nil {return}
        let roads=candidate.map { Street.network(net.roads,plans+[$0]) } ?? self.roads
        let solids=piles+objects.filter{$0.solid && $0.polar==nil}.map(\.corners)
        let areas=occupied+objects.compactMap(\.polar)
        for i in net.roads.count..<roads.count {
            let road=roads[i]
            let label="Calle \(i-net.roads.count+1) · "
            if roads[..<i].contains(where:road.overlaps) {throw Problem(label+"Ya hay una calle en ese tramo.")}
            if !road.connected {throw Problem(label+"Falta un enlace con la red central.")}
            if areas.contains(where:{road.inner<$0.end && road.outer>$0.ring && arcOverlap($0.start,$0.span,road.start,road.span)}) {
                throw Problem(label+"El trazado atraviesa un edificio.")
            }
            let path=streetPath(road)
            func crosses(_ box:[[Double]])->Bool {
                zip(path,path.dropFirst()).contains{a,b in
                    box.indices.contains{j in Placement.crosses(a,b,box[j],box[(j+1)%box.count])}
                }
            }
            if !Placement.inside(path[0],zones[0]) || crosses(zones[0]) ||
                (Array(zones.dropFirst())+solids).contains(where:{Placement.inside(path[0],$0) || crosses($0)}) {
                throw Problem(label+"El trazado sale del perímetro o cruza un bloqueo, una pila o un objeto sólido.")
            }
        }
    }

    // Ajustar primero a un extremo existente o al borde de la parcela próxima.
    func trace(_ from:[Double],_ to:[Double],arc:Bool)->StreetPlan? {
        guard validPosition(from),validPosition(to),hypot(from[0]-to[0],from[1]-to[1])>0.5 else{return nil}
        func ring(_ p:[Double])->Int {max(0,Int(((distance(p)-net.base)/net.step).rounded()))}
        func snapAngle(_ p:[Double],_ r:Int)->Double {
            let a=angle(p)
            var match=a,limit=1.6/radius(r)*180 / .pi
            func test(_ b:Double) {
                let d=abs(degrees(a-b+180)-180)
                if d<limit {match=degrees(b);limit=d}
            }
            for road in roads where road.inner<=r && r<=road.outer {
                test(road.start);test(road.start+road.span)
            }
            for s in occupied+objects.compactMap(\.polar) where s.ring<=r && r<=s.end {
                test(s.start);test(s.start+s.span)
            }
            return match
        }
        let r=ring(from),t=ring(to)
        guard max(r,t)<=128 else{return nil}
        let a=snapAngle(from,r),b=snapAngle(to,arc ? r:t)
        if arc {
            let delta=degrees(b-a+180)-180
            return StreetPlan(inner:r,outer:r,start:delta<0 ? b:a,span:abs(delta))
        }
        // Include the selected inner endpoint when extending a radial and limit snapping to 1.6 m.
        let inner=min(r,t),outer=max(r,t),origin=r>t ? b:a
        var heading=r>t ? a:b
        if inner>0 && abs(degrees(origin-heading+180)-180) * .pi / 180 * radius(outer)<1.6,
           roads.contains(where:{$0.outer==inner && $0.containsAngle(origin) && !$0.containsAngle(heading)}) {
            heading=origin
        }
        return StreetPlan(inner:inner,outer:outer,start:heading,span:0)
    }

    // Preview and final click use identical snapping and network data.
    func streetPreview(_ from:[Double],_ to:[Double],arc:Bool)->(plan:StreetPlan?,issue:String) {
        guard let stroke=trace(from,to,arc:arc),stroke.valid else {
            return (nil,arc ? "Dibuja al menos 1° sobre un anillo exterior." : "Arrastra entre dos anillos distintos.")
        }
        do {
            try validateStreets(appending:stroke)
            return (stroke,"")
        } catch {return (stroke,error.localizedDescription)}
    }

    // Una vía central y un arco por fila contigua. Si hay obstáculos, no
    // alterar el diseño ni elegir un desvío sin intervención del usuario.
    func frontage() throws -> [StreetPlan] {
        var pending=objects.compactMap(\.polar).filter{lot in !roads.contains{$0.touches(lot)}}
        guard !pending.isEmpty else {throw Problem("No quedan edificios ajustados sin calle.")}
        var result=plans
        while let lot=pending.popLast() {
            var a=lot.start,b=lot.span
            while let i=pending.firstIndex(where:{s in
                s.ring==lot.ring && b+s.span<=180 &&
                (abs(degrees(s.start-a-b+180)-180)<0.0001 || abs(degrees(s.start+s.span-a+180)-180)<0.0001)
            }) {
                let s=pending.remove(at:i)
                if abs(degrees(s.start+s.span-a+180)-180)<0.0001 {a=s.start}
                b+=s.span
            }
            let ring=lot.ring
            let middle=degrees(a+b/2)
            result.append(StreetPlan(inner:0,outer:ring,start:middle,span:0))
            result.append(StreetPlan(inner:ring,outer:ring,start:a,span:b))
        }
        return result
    }
}
