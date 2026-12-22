import SwiftUI

// Dos tipos de autor con la misma función productiva. Guardado y cocción usan el editor normal.
@MainActor extension ChecksTrial {
    static func types(_ s:Studio,_ out:URL,_ key:String,_ press:(String,Int)throws->Void,
                      _ picture:(String)throws->Void) throws {
        func check(_ ok:Bool,_ what:String) throws {
            print(ok ? "OK":"ERROR",what,s.trial.notice)
            fflush(stdout)
            if !ok {throw Problem(what+" · "+s.trialMessage)}
        }
        try s.configure("Nuevo proyecto","cocinas_del_hielo","1.0.0","")
        let path=out.appendingPathComponent("cocinas_del_hielo.frostmod")
        let source=URL(fileURLWithPath:ProcessInfo.processInfo.environment["FROSTEDITOR_TEST_OBJ"]!)
        let png=URL(fileURLWithPath:ProcessInfo.processInfo.environment["FROSTEDITOR_TEST_PNG"]!)
        let long=out.appendingPathComponent("CalderaDoble.obj")
        // Segundo modelo del creador con dos calderas y una base común de materiales.
        let original=try String(contentsOf:source,encoding:.utf8)
        let rows=original.split(separator:"\n").map(String.init)
        let vertices=rows.filter{$0.hasPrefix("v ")}
        let faces=rows.filter{$0.hasPrefix("f ")}
        var next=[String]()
        for x in [-1.6,1.6] {
            for line in vertices {
                let v=line.split(separator:" ").dropFirst().compactMap{Double($0)}
                next.append("v \(v[0]+x) \(v[1]) \(v[2])")
            }
        }
        for offset in [0,vertices.count] {
            for f in faces {
                next.append("f "+f.split(separator:" ").dropFirst().map{String(Int($0.split(separator:"/")[0])!+offset)}.joined(separator:" "))
            }
        }
        try next.joined(separator:"\n").write(to:long,atomically:true,encoding:.utf8)
        var programs=[String:String]()
        for i in 0...1 {
            s.selectItem(ObjectRole.house)
            s.createBuilding()
            guard let draft=s.currentType else {throw Problem("Falta el borrador")}
            try check(draft.base.isEmpty && draft.title.isEmpty,"Borrador desde Casa")
            s.changeBase(key)
            let id=draft.id
            let title=i==0 ? "Cocina de cobre":"Comedor doble"
            let button=i==0 ? "Aportar tabla":"Aportar par"
            s.extra.types?[i].title=title
            s.extra.types?[i].description="Convierte alimentos crudos en raciones."
            for file in [i==0 ? source:long,png] {
                s.importFile(file,forType:id,albedoOf:file==png ? s.currentType?.asset:nil)
                let deadline=Date().addingTimeInterval(60)
                while s.busy && Date()<deadline {RunLoop.main.run(until:Date().addingTimeInterval(0.06))}
                try check(!s.busy && s.report.hasPrefix("Importado"),s.report)
            }
            let program:[String:Any]=["api":1,"version":1,"template":id,"component":"Cocina","interval":5,
                "defaults":["value":0],"sheet":i==0 ? "Cobre":"Doble","panel":["title":title,"lines":["Pedidos {value}"],
                "buttons":[["label":button,"event":"make"]]] as [String:Any],
                "script":"if event=='tick' then e.value=e.value+\(i+1) elseif event=='make' and api.change('wood', \(i+1)) then e.value=e.value+100 end"]
            programs[id]=String(decoding:try JSONSerialization.data(withJSONObject:program,options:.sortedKeys),as:UTF8.self)
        }
        s.extra.typeLogic=programs
        let types=s.extra.definitions
        try check(types[0].asset != types[1].asset && types[0].id != types[1].id,"Modelos e identidades distintos")
        s.workURL=path
        s.stamp=nil
        s.saveWorkspace()
        try check(!s.dirty && s.stamp != nil,"Guardado inicial desde el editor")
        try s.loadWorkspace(path)
        try check(s.extra.definitions==types && programs==s.extra.typeLogic,"Reapertura de dos tipos")
        s.extra.types?[0].description="Cocina comunitaria con una caldera de cobre."
        try check(s.extra.definitions[1]==types[1] && s.extra.typeLogic==programs,"Cambio aislado")
        s.saveWorkspace()
        try check(s.report.hasPrefix("Proyecto guardado"),s.report)
        try s.loadWorkspace(path)
        try check(s.extra.definitions[0].description != types[0].description && s.extra.definitions[1]==types[1],"Edición persistida")
        let files=try s.work.cookFiles(s.engine)
        print(try runCook(s.engine.folder,files,.check,nil))
        print(try runCook(s.engine.folder,files,.zip,out.appendingPathComponent("cocinas_del_hielo.zip")))
        s.section = .map
        s.beginTrial()
        s.trial.supply("wood",100)
        var objects=[Placed]()
        for t in types {
            for _ in 0..<2 {
                try s.placeBuilding(key,model:t.asset,type:t)
                guard let o=s.activeObject else {throw Problem("No se colocó "+t.title)}
                objects.append(o)
            }
        }
        try check(Set(objects.map(\.id)).count==4 && s.trial.stock["wood"]==50,"Cuatro obras independientes · 80 madera")
        s.stepTrial(90)
        func lines()->[String] {objects.map{s.trial.units[$0.id]?.lines.first ?? "?"}}
        try check(lines()==Array(repeating:"Pedidos 0",count:4),"Lógicas tras obras · "+lines().description)
        for i in [0,3,0] {
            let object=objects[i]
            s.showInstance(object)
            let panel=s.player(key,nil,types[i/2],object)!
            try press("Página "+String(panel.tabKeys.count),0)
            try picture("Propio"+String(i))
            try press(i==0 ? "Aportar tabla":"Aportar par",0)
        }
        try check(lines()==["Pedidos 200","Pedidos 0","Pedidos 0","Pedidos 100"] && s.trial.stock["wood"]==54,"A/B/A · "+lines().description)
        s.selected=nil
        for o in objects {s.order(o.id,.workers(5))}
        try check(objects.allSatisfy{s.trial.units[$0.id]?.street==true},"Cuatro calles conectadas")
        s.stepTrial(60)
        try check(lines()==["Pedidos 212","Pedidos 12","Pedidos 24","Pedidos 124"],"Reloj compartido · "+lines().description)
        try check(s.trial.stock["food_rations"]==160 && s.trial.stock["raw_food"]==20,"Cuatro comedores · 80 → 160")
        s.order(objects[1].id,.reset)
        try check(lines()==["Pedidos 212","Pedidos 0","Pedidos 24","Pedidos 124"],"Reinicio individual")
        s.extra.typeLogic?[types[0].id]=programs[types[0].id]!.replacingOccurrences(of:"value+1 ",with:"value+3 ")
        s.stepTrial(5)
        try check(lines()==["Pedidos 3","Pedidos 3","Pedidos 26","Pedidos 126"],"Cambiar solo A · "+lines().description)
        s.beginTrial()
        try check(s.trial.units.isEmpty && s.trial.stock["wood"]==30 && s.extra.definitions.count==2,"Reinicio sin perder los tipos")
        s.endTrial()
    }
}
