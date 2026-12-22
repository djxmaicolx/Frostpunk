import AppKit

// Paquete aislado para El último otoño. Sin instalación ni apertura del juego.
@main @MainActor struct ChecksBuilders {
    static func main() throws {
        let out=URL(fileURLWithPath:CommandLine.arguments[1])
        let engine=try Engine(EditorRuntime.cache)
        let s=Studio(engine)
        try s.configure("Nuevo proyecto","prueba_otono","1.0.0","")
        s.chooseCity(engine.maps.first{$0.id=="0d8ed6c5"}!)
        let scenario="El último otoño"
        for key in engine.buildings.keys.sorted() {
            let item=engine.buildings[key]!
            let tent=item.template=="[Builders] Tent"
            guard tent || item.variants.contains(where:{$0.scenario==scenario}) else { continue }
            s.selectItem(key)
            s.createType(scenario:tent ? nil : scenario)
            let i=s.extra.definitions.count-1
            var t=s.extra.definitions[i]
            t.title=(tent ? "Carpa" : s.items[key]!.name)+" del puerto"
            t.description="Ensayo de "+t.title+" en El último otoño."
            for field in t.costs.keys { t.costs[field]=field=="hours" ? 0.25 : 1 }
            s.extra.types?[i]=t
        }
        precondition(s.extra.definitions.count==11 && s.city.id=="0d8ed6c5")
        var rules=s.rules
        rules.supplies["Wood"]=240
        rules.supplies["Steel"]=180
        rules.supplies["Steam Cores"]=10
        for id in ["480c4a5e54f8ef9bad47c25b433e74c8","3e73cf1d93f8679730461d7bdb1ab519",
                   "ef037155d862869b364d3dafbce59fb5","9dec3140e17034857b44c4b1d345552a","8d3f515475fa939de34c09824a1139cd"]
            where rules.available.contains(id) && !rules.researched.contains(id) { rules.researched.append(id) }
        s.updateDesign{$0.rules=rules}
        let url=out.appendingPathComponent("prueba_otono.frostmod")
        _=try s.work.save(url,engine,previous:nil)
        let opened=Studio(engine)
        try opened.loadWorkspace(url)
        precondition(opened.extra.definitions==s.extra.definitions)
        let files=try opened.work.cookFiles(engine)
        print(try runCook(engine.folder,files,.check,nil))
        print(try runCook(engine.folder,files,.zip,out.appendingPathComponent("prueba_otono.zip")))
    }
}
