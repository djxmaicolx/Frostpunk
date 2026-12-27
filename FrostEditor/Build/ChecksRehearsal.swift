import Foundation

enum ChecksRehearsal {
    static func run(_ s:Studio) throws {
        let catalog = try FBCatalog(folder:EditorRuntime.code.appendingPathComponent("BlocksSDK/Catalog"))
        var graph = try catalog.project([:],owner:s.active)
        let start = graph.roots[0]
        func put(_ type:String,_ parent:String,_ slot:String = "NEXT",_ fields:[String:String] = [:]) throws -> String {
            var node = try catalog.make("ff_" + type)
            node.fields.merge(fields) { _,new in new }
            try graph.insert(node, at:FBSlot(parent:parent,key:slot),catalog:catalog)
            return node.id
        }
        let tick = try put("on_tick",start)
        _ = try put("count",tick,"BODY")
        let press = try put("on_button",tick)
        let change = try put("change",press,"BODY",["RESOURCE":"wood","VALUE":"-3"])
        _ = try put("reset",change)
        let temperature = try put("on_change",press)
        _ = try put("notify",temperature,"BODY",["VALUE":"Cambio térmico"])
        for template in [nil, "1234567890abcdef1234567890abcdef"] {
            let code = try graph.compile(catalog,building:template).lab
            var test = try BlockTrial().run(code,.start).run(code,.advance)
            guard test.minutes == 60, test.lines == ["Contador · 1"], let action = test.actions.first else {
                throw Problem("Falta el avance o el botón de la simulación.")
            }
            test.temperature -= 5
            test = try test.run(code,.update)
            guard test.log.first?.contains("Cambio térmico") == true else { throw Problem("No se observó el cambio de temperatura.") }
            test = try test.run(code,.press(action)).run(code,.advance)
            guard test.materials["wood"] == 47, test.minutes == 120, test.lines == ["Contador · 1"] else {
                throw Problem("La simulación repitió un gasto o perdió el contador.")
            }
            if template != nil {
                let absent = try test.run(code,.remove)
                guard absent.removed, absent.lines.isEmpty else { throw Problem("No se retiró la instancia de prueba.") }
            }
            let sample = try test.run(code,.sample)
            let initial = try sample.run(code,.start)
            guard sample.temperature == -30, initial.minutes == 0, initial.materials["wood"] == 50 else {
                throw Problem("No se restauraron los datos de ensayo.")
            }
        }
        print("BLOCK_REHEARSAL_OK")
    }
}
