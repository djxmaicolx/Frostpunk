import SwiftUI
import WebKit

@main @MainActor struct ChecksStudio {
    static func main() {
        setbuf(stdout,nil)
        do {try run()} catch { print("FAIL",error.localizedDescription,error);exit(1) }
    }
    static func run() throws {
        NSApplication.shared.appearance=NSAppearance(named:.darkAqua)
        let dir = EditorRuntime.temporary
        let engine=try Engine(EditorRuntime.cache)
        let s=Studio(engine)
        guard SystemRecipe.catalog.count == 149 else {throw Problem("Catálogo incompleto")}
        s.section = .systems
        for row in SystemRecipe.catalog {try s.applySystem(row,value:row.example)}
        precondition(s.extra.systems?.count==149)
        s.undo(); precondition(s.extra.systems?.count==148)
        s.undo(true); precondition(s.extra.systems?.count==149)
        let path=dir.appendingPathComponent(UUID().uuidString+".frostmod")
        _=try s.work.save(path,engine,previous:nil)
        let (again,_)=try ModWorkspace.open(path,engine)
        precondition(again.extras.systems == s.extra.systems)
        let bundle=try again.cookFiles(engine)
        precondition(bundle.keys.filter{$0.hasSuffix(".frostconfig.json")}.count==70)
        print("SYSTEMS_WORKSPACE_OK",bundle.count)
        for c in engine.maps {
            print("READ",c.id)
            let work=try MapOrigin.read(dir.appendingPathComponent(c.id+".frostproject"),engine)
            precondition(work.map.layout.objects.first?.amount == 7)
            let url=dir.appendingPathComponent(UUID().uuidString+".frostproject")
            try work.writeMap(url,work.extras.mapOrigin?.variant ?? "",engine)
            let copy=try MapOrigin.read(url,engine)
            precondition(work.map==copy.map && work.extras.mapOrigin==copy.extras.mapOrigin && work.binaries==copy.binaries)
            if c.id=="13c36b98" {
                let folder=dir.appendingPathComponent(UUID().uuidString+".frostmod")
                _=try work.save(folder,engine,previous:nil)
                let (reopened,_)=try ModWorkspace.open(folder,engine)
                precondition(reopened.map==work.map && reopened.binaries==work.binaries)
                var changed=work.extras
                changed.brushes.append(BrushStroke(tool:.raise,radius:5,strength:1,material:0,path:[[72,60]]))
                let modified=ModWorkspace(project:work.project,active:work.active,map:work.map,mode:work.mode,extras:changed,binaries:work.binaries)
                let target=dir.appendingPathComponent(UUID().uuidString+".frostproject")
                try modified.writeMap(target,work.extras.mapOrigin?.variant ?? "",engine)
                let raised=try MapOrigin.read(target,engine)
                precondition(raised.binaries != work.binaries && raised.map==work.map)
                print("TERRAIN_ROUNDTRIP_OK")
                if CommandLine.arguments.contains("--zip") {
                    changed.systems=again.extras.systems
                    let full=ModWorkspace(project:work.project,active:work.active,map:work.map,mode:work.mode,extras:changed,binaries:work.binaries)
                    let files=try full.cookFiles(engine)
                    precondition(files.keys.contains{$0.hasSuffix(".frostterrain")} && files.keys.contains{$0.hasSuffix(".frostdesign.json")})
                    print(try runCook(engine.folder,files,.zip,dir.appendingPathComponent(UUID().uuidString+".zip")))
                }
            }
        }
        print("MAP_EXCHANGE_OK",engine.maps.count)
        if CommandLine.arguments.contains("--zip") {
            print(try runCook(engine.folder,bundle,.zip,dir.appendingPathComponent(UUID().uuidString+".zip")))
        }
    }
}
