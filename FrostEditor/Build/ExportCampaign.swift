import Foundation

// Open, validate and export through the same path as the desktop editor.
@main struct ExportCampaign {
    static func main() throws {
        let args = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath:$0) }
        let engine = try Engine(args[0])
        let id = args[3].lastPathComponent
        let url = args[1].appendingPathComponent(id+".frostmod")
        if args.count == 6 {
            var project = Project(profile:engine.catalog.profile)
            project.mods = [id:Mod(version:args[5].lastPathComponent)]
            var extra = Extras(name:args[4].lastPathComponent)
            extra.trees = try String(contentsOf:args[2],encoding:.utf8)
            let city = engine.maps.first { $0.id=="0d8ed6c5" }!
            let work = ModWorkspace(project:project,active:id,map:MapFile(scene:city.id,sha:city.sha),
                                    mode:"Builders",extras:extra,binaries:[:])
            _ = try work.save(url,engine,previous:nil)
        }
        let (work,_) = try ModWorkspace.open(url,engine)
        try work.validate(engine,strict:true)
        let files = try work.cookFiles(engine)
        print(work.extras.name,work.map.scene,work.extras.treeCount)
        print(try runCook(engine.folder,files,.check,nil))
        print(try runCook(engine.folder,files,.zip,args[1].appendingPathComponent(id+".zip")))
    }
}
