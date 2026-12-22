#if CHECKS
import Foundation
@main struct Checks {
    static func main()throws {
        let dir = URL(fileURLWithPath:CommandLine.arguments[1])
        let engine = try Engine(dir)
        func reject(_ action:()throws->Void) {
            do { try action(); fatalError("Se aceptó un dato inválido") } catch { }
        }
        let data=engine.construction
        precondition(data.grids.count==14 && data.lots.count==13)
        precondition(data.grids.values.reduce(0){$0+$1.nets.count}==22)
        precondition(arcOverlap(350,20,5,20) && !arcOverlap(350,20,10,20))
        let autumn=engine.maps.first{$0.id=="0d8ed6c5"}!
        var polarFile=MapFile(scene:autumn.id,sha:autumn.sha)
        let grid=Polar(data,autumn,polarFile,"campaign")
        precondition(grid.net.base==20 && grid.net.reserve==50 && grid.net.step==5 && grid.first==6)
        var house=Placed(asset:"740303b2",name:"Carpa",pos:[25,-19],footprint:[-5,-5,5,5])
        precondition(grid.warnings(house).contains(grid.reserved))
        house.pos=[44,0]
        reject { _=try grid.snap(house,turn:0) }
        let collector=Placed(asset:"f3afc41c",name:"Recolección",pos:[25,0],footprint:[-5,-5,5,5])
        let near=try grid.snap(collector,turn:0)
        precondition(near.polar?.ring==0 && grid.warnings(near).isEmpty)
        house.pos=[55,0]
        let first=try grid.snap(house,turn:0)
        precondition(grid.poseMatches(first) && grid.conflict(first)==nil && first.polar!.ring==6)
        precondition(grid.warnings(first).contains("Sin contacto con una calle conectada"))
        var old=MapFile(scene:autumn.id,sha:autumn.sha)
        let pair=[[25.0,-19.0],[38.0,-22.0]].map { Placed(asset:"740303b2",name:"Carpa",pos:$0,footprint:[-5,-5,5,5]) }
        old.setDesign(MapDesign(objects:pair))
        let fixed=try old.fittingBuildings(data,autumn,"campaign")
        let same=try fixed.fittingBuildings(data,autumn,"campaign")
        precondition(same==fixed && old.layout.objects==pair)
        precondition(fixed.layout.objects.allSatisfy{$0.polar?.ring==6})
        let workshop=data.lots["8c59d3f0"]!
        precondition(workshop.size(0)==(3,3) && workshop.size(1)==(5,2))
        var d1=MapDesign()
        d1.objects=[first];polarFile.setDesign(d1)
        let loadedPolar=try engine.loadMap(encode(polarFile))
        precondition(loadedPolar==polarFile)
        let next=Polar(data,autumn,loadedPolar,"campaign")
        house.id=UUID().uuidString
        reject { _=try next.snap(house,turn:0) }
        let adjacent=try next.snap(house,turn:0,search:true)
        precondition(!first.polar!.intersects(adjacent.polar!) && next.conflict(adjacent)==nil)
        let steel=grid.piles.first{box in Placement.inside([32,-22],box)}!
        d1.zones=autumn.rings+[grid.shape(first.polar!)]
        polarFile.setDesign(d1)
        precondition(Polar(data,autumn,polarFile,"campaign").conflict(first) != nil)
        precondition(steel.count==4)
        for c in engine.maps {
            let empty=MapFile(scene:c.id,sha:c.sha)
            for mode in ["Endurance","Builders"] {
                let mesh=Polar(data,c,empty,mode)
                precondition(mesh.last>mesh.first && !mesh.bands(nil).isEmpty)
                precondition(mesh.intervals(2,2,"").allSatisfy{$0.count>0 && $0.span>0})
            }
        }
        print("Polar · 22 redes, reserva, sectores, giro, colisiones y persistencia OK")
        let across=grid.trace(grid.point(50,350),grid.point(50,10),arc:true)!
        precondition(abs(across.span-20)<0.001 && across.inner==6 && across.outer==6)
        let spoke=grid.trace(grid.point(20,340),grid.point(50,340),arc:false)!
        precondition(spoke.inner==0 && spoke.outer==6 && spoke.span==0)
        var streetFile=MapFile(scene:autumn.id,sha:autumn.sha)
        func layout(_ plans:[StreetPlan])throws->Polar {
            streetFile.setDesign(MapDesign(streets:plans))
            let restored=try engine.loadMap(encode(streetFile))
            precondition(restored==streetFile)
            let g=Polar(data,autumn,restored,"campaign")
            try g.validateStreets()
            return g
        }
        let block=StreetPlan(inner:6,outer:6,start:330,span:20)
        let junction=try layout([spoke,block])
        precondition(junction.roads.allSatisfy(\.connected))
        reject {_=try layout([block])}
        reject {_=try layout([spoke,spoke])}
        reject {_=try layout([StreetPlan(inner:0,outer:6,start:0,span:0)])}
        reject {_=try layout([StreetPlan(inner:0,outer:129,start:0,span:0)])}
        reject {_=try layout([StreetPlan(inner:1,outer:1,start:360,span:1)])}
        if let source=ProcessInfo.processInfo.environment["FROSTEDITOR_STREET_SOURCE"],
           let output=ProcessInfo.processInfo.environment["FROSTEDITOR_STREET_OUTPUT"] {
            var f=try engine.loadMap(readSmall(URL(fileURLWithPath:source)))
            var history=History(f)
            var d=f.layout
            let before=Polar(data,autumn,f,"campaign")
            precondition(before.contacts==0)
            d.streets=try before.frontage()
            f.setDesign(d)
            history.push(f);history.undo();precondition(!history.dirty);history.redo()
            let restored=try engine.loadMap(encode(history.now))
            let linked=Polar(data,autumn,restored,"campaign")
            try linked.validateStreets()
            precondition(restored==f && linked.contacts==3 && linked.plans.count==2)
            precondition(linked.objects.filter{$0.polar != nil}.allSatisfy{linked.warnings($0).isEmpty})
            try checkScene(restored)
            try encode(restored).write(to:URL(fileURLWithPath:output),options:.withoutOverwriting)
        }
        print("Calles · trazado, cruce, desconexión, solape, ocupación y límites OK")
        let tent = "6373a47b5aae7aad2d40767fbe2a88e2"
        let key = tent+".construction.wood"
        let hours = tent+".construction.hours"
        let wood = Mod(changes:[key:Delta(before:10,after:5)])
        let time = Mod(dependencies:[Dependency(id:"wood",version:">=1.0.0")],changes:[hours:Delta(before:1.5,after:0.75)])
        var p = Project(profile:engine.catalog.profile,mods:["wood":wood,"hours":time])
        let loaded = try engine.load(encode(p))
        precondition(loaded==p)
        let archive = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".zip")
        defer { try? FileManager.default.removeItem(at:archive) }
        try engine.package(p,to:archive)
        p.mods["hours"]?.changes[key] = wood.changes[key]
        reject { _ = try engine.load(encode(p)) }
        p = loaded
        p.mods["wood"]?.dependencies = [Dependency(id:"hours",version:">=1.0.0")]
        reject { _ = try engine.load(encode(p)) }
        reject { _ = try engine.load(Data("{}".utf8)) }
        var all = Mod()
        for (id,item) in engine.catalog.objects where item.visible {
            for field in item.fields {
                let v = try field.parse(field.base == 3 ? "4" : "3")
                all.changes[field.key(id)] = Delta(before:field.base,after:v)
            }
        }
        p.mods = ["all":all]
        let round = try engine.load(encode(p))
        precondition(round==p)
        print("Propiedades",all.changes.count,"Objetos",engine.catalog.objects.values.filter{$0.visible}.count)
        let square=[[-9.0,-9],[9,-9],[9,9],[-9,9]]
        precondition(Placement.simple(square))
        precondition(!Placement.simple([square[0],square[2],square[1],square[3]]))
        let box=Placed(asset:"test",name:"prueba",pos:[0,0],footprint:[-1,-1,1,1])
        var other=box;other.id=UUID().uuidString;other.pos=[2.1,0];other.rotation=45
        precondition(Placement.warnings(box,[square],[box]).isEmpty)
        precondition(Placement.warnings(box,[square],[other]).count==1)
        precondition(Placement.warnings(box,[square,box.corners],[box]).count==1)
        precondition(Placement.warnings(other,[box.corners],[]).count==1)
        precondition(engine.maps.compactMap(\.preset).count==6)
        precondition(engine.maps.flatMap{$0.info.zones}.count==31)
        precondition(engine.technologies.count==176)
        if !engine.assets.isEmpty {
            precondition(engine.assets.count==1912+engine.buildings.values.filter{$0.member=="faefc19a"}.count && engine.footprints.count==1903)
            precondition(Set(engine.assets.values.map(\.group)).count==9)
        }
        precondition(engine.maps.flatMap(\.points).count == 4978)
        precondition(engine.maps.flatMap(\.points).allSatisfy{$0.local != true})
        let home = engine.maps.first{$0.id=="13c36b98"}!
        let totals=Dictionary(grouping:home.points,by:\.kind).mapValues(\.count)
        precondition(totals==["Acero":3,"Madera":4,"Carbón":5,"Mineral de hierro":1,
            "Veta de carbón":2,"Madera subterránea":2,"Árboles":114,"Decoración":6])
        for city in engine.maps {
            for ring in city.rings {precondition(Placement.valid(ring,original:ring))}
            precondition(Placement.pointWarning([0,0],[square])==nil)
            precondition(Placement.pointWarning([0,0],[square,square]) != nil)
            var f=MapFile(scene:city.id,sha:city.sha)
            var d=MapDesign()
            d.zones=city.rings+[square]
            d.anchors[city.anchors[0].id]=[1,2]
            var rules=city.preset ?? InitialRules(scenario:"custom",mode:"Builders")
            rules.buildings[tent]=3
            d.rules=rules
            for a in engine.assets.values {
                d.objects.append(Placed(asset:a.id,name:a.name,pos:[1,3],footprint:engine.footprints[a.id] ?? [-1,-1,1,1]))
                if d.objects.count == 500 {
                    f.setDesign(d)
                    let chunk = try engine.loadMap(encode(f))
                    precondition(f == chunk)
                    d.objects.removeAll()
                }
            }
            f.setDesign(d)
            let read=try engine.loadMap(encode(f))
            precondition(f==read)
            try f.move(city.points[0],to:[4,7])
            let compatible=try engine.loadMap(encode(f.compatible))
            precondition(compatible.design==nil && compatible.moves==f.moves)
            let combined=try engine.loadMap(encode(f))
            precondition(combined==f)
            if city.id=="0d8ed6c5" {
                let proof=try checkScene(combined)
                precondition(proof.geometry?.anchors==1 && proof.geometry?.zones==false && proof.setup?.scenarioChanged==false && proof.setup?.techChanged==false)
            }
            d.rules?.minute=60;f.setDesign(d)
            reject { _=try engine.loadMap(encode(f)) }
            d.rules=rules;d.zones=[[[0,0]]];f.setDesign(d)
            reject { _=try engine.loadMap(encode(f)) }
            d.zones=nil;d.objects=[box,box];f.setDesign(d)
            reject { _=try engine.loadMap(encode(f)) }
        }
        print("Reglas, anclas, zonas y colisiones. Catálogo",engine.assets.count)
        for city in engine.maps {
            var f = MapFile(scene:city.id,sha:city.sha)
            for x in city.points { try f.move(x,to:[x.pos[0]+1,x.pos[1]]) }
            let data = try encode(f)
            let result = try engine.loadMap(data)
            precondition(result==f)
            if city.id=="13c36b98" || CommandLine.arguments.contains("--all") { try checkScene(f) }
            var h = History(f)
            try f.move(city.points[0],to:city.points[0].pos)
            h.push(f); h.undo(); precondition(!h.dirty);h.redo(); precondition(h.dirty)
            f.moves["invalid"] = Move(before:[1,2],after:[3,4])
            reject { _ = try engine.loadMap(encode(f)) }
            print("Mapa",city.name("Endurance"),result.moves.count)
        }
    }
}
#endif
