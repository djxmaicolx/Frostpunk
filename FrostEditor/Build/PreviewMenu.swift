import Foundation

@main struct PreviewMenu {
    static func main() throws {
        let dir = URL(fileURLWithPath:CommandLine.arguments[1])
        let engine = try Engine(EditorRuntime.cache)
        let name = "valle_menu"
        let city = engine.maps.first { $0.id=="fb7bd11e" }!
        let map = MapFile(scene:city.id,sha:city.sha)
        let data = try Data(contentsOf:engine.folder.appendingPathComponent("Trees/Profile.js"))
        let profile = try JSONSerialization.jsonObject(with:Data(data.dropFirst(9).dropLast())) as! [String:Any]
        var plan = profile["plan"] as! [String:Any]
        var items = plan["items"] as! [[String:Any]]
        let index = items.firstIndex { $0["id"] as? String == "ENDLESS_BUTTON" }!
        items[index]["visible"]=false
        items.insert(["id":"FE_123456789ABC","text":"Explorar el valle","visible":true,"target":"ENDLESS_BUTTON","previous":true],at:index)
        plan["items"]=items
        var pages = profile["pages"] as! [String:[[String:Any]]]
        pages["news"]![0]["name"]="Boletín del valle"
        pages["news"]![0]["heading"]="Noticias de la expedición"
        pages["news"]![0]["description"]="Los exploradores han encontrado un paso al otro lado de la cordillera."
        pages["dlc"]![1]["name"]="Fosas del norte"
        plan["pages"]=pages
        var labels = ["Generated/ScenariosConfig/Scenarios/DEFAULT/DisplayName":"Nuevo hogar · Expedición"]
        for (mode,number) in [("Endurance","403"),("Builders","011"),("Serenity","704")] {
            labels["Generated/EndlessModeConfig/Endless modes/"+mode+"/Maps/EndlessModeMapDefinition"+number+"/Info"]="Prueba del selector · Llanura conserva su terreno original."
        }
        plan["labels"]=labels
        var extras=Extras(name:"Menús del valle")
        extras.menu=String(decoding:try JSONSerialization.data(withJSONObject:plan,options:[.sortedKeys,.withoutEscapingSlashes]),as:UTF8.self)
        extras.exportMenu=true
        let project=Project(profile:engine.catalog.profile,mods:[name:Mod()])
        let work=ModWorkspace(project:project,active:name,map:map,mode:"Endurance",extras:extras,binaries:[:])
        let url=dir.appendingPathComponent(name+".frostmod")
        _=try work.save(url,engine,previous:nil)
        let w=try ModWorkspace.open(url,engine).0
        precondition(w.extras==extras)
        print(try runCook(engine.folder,w.cookFiles(engine),.zip,dir.appendingPathComponent("Menús del valle.zip")))
    }
}
