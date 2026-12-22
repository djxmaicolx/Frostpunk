import Foundation

struct OriginalRecord: Decodable {
    let name, kind, member, variant, base:String
    let edges:[[String]]
    static let index:[String:OriginalRecord] = read("OriginalIndex")
    static func read<T:Decodable>(_ name:String) -> [String:T] {
        do {
            let url=EditorRuntime.cache.appendingPathComponent(name+".json")
            return try JSONDecoder().decode([String:T].self,from:Data(contentsOf:url,options:.mappedIfSafe))
        } catch { NSLog("FrostEditor · %@ · %@",name,error.localizedDescription); return [:] }
    }
    static let keys=index.keys.sorted()
    static let kinds=Set(index.values.map(\.kind)).sorted()
    // Los identificadores de malla son miembros de archivo, no GUID de entidad.
    // No elegir arbitrariamente un registro cuando la clave no es única.
    static let meshes=uniqueKeys(kind:"Plantilla 1",field:\.member)
    static let screens=uniqueKeys(kind:"Plantilla 10",field:\.name)
    private static func uniqueKeys(kind:String,field:KeyPath<OriginalRecord,String>)->[String:String] {
        let rows=index.filter{$0.value.kind==kind && $0.value.base.isEmpty && !$0.value[keyPath:field].isEmpty}
        return Dictionary(grouping:rows,by:{$0.value[keyPath:field]}).compactMapValues{$0.count==1 ? $0[0].key:nil}
    }
    var owners:[String] {
        var seen=Set<String>()
        return edges.compactMap { edge in
            guard edge[0]=="Elemento de",Self.index[edge[2]] != nil,seen.insert(edge[2]).inserted else {return nil}
            return edge[2]
        }
    }
    var panelName:String? {
        let panels=Set(edges.compactMap { edge in
            edge[0]=="Panel de selección" && edge[2]=="UI-"+edge[1] ? edge[1]:nil
        })
        return panels.count==1 ? panels.first:nil
    }
    static func identity(_ guid:String,_ scenario:String)->String {
        scenario.isEmpty ? guid : guid+"@"+scenario
    }
    static func links(_ text:String)->[String] {
        var ids=text.split{!$0.isHexDigit}.map(String.init).filter{$0.count==32 && index[$0] != nil}
        for token in text.components(separatedBy:" · ") where index[token] != nil { ids.append(token) }
        return Array(Set(ids)).sorted()
    }
    static let alternatives:[String:[String]] = {
        var result=[String:[String]]()
        for key in keys {
            if let base=index[key]?.base,!base.isEmpty {
                result[base,default:[base]].append(key)
            }
        }
        return result
    }()

    func matches(_ search:String,id:String) -> Bool {
        name.localizedStandardContains(search) || id.localizedCaseInsensitiveContains(search)
            || member.localizedCaseInsensitiveContains(search) || variant.localizedStandardContains(search)
    }

    // Conservar los destinos compuestos de escenario, sorteo y entradas homónimas.
    // Un GUID contenido en esa identidad no sustituye al miembro completo.
    static func targets(_ edge:[String],from key:String) -> [String] {
        var result=[String]()
        func add(_ id:String) {
            guard id != key,index[id] != nil,!result.contains(id) else {return}
            result.append(id)
        }
        for item in edge.dropFirst() {
            for part in item.components(separatedBy:" · ") {
                if index[part] != nil {add(part);continue}
                for word in part.split(whereSeparator:{!$0.isHexDigit}) where word.count==32 {add(String(word))}
            }
        }
        return result
    }

    // Cada tarea está identificada por la ruta relativa al miembro, incluso al
    // reutilizar el GUID interno en otros árboles.
    func taskNeighbors(_ i:Int) -> [Int] {
        func path(_ edge:[String])->[Substring] {
            edge[1].prefix(while:{$0 != " "}).split(separator:".")
        }
        guard edges.indices.contains(i),edges[i][0]=="Árbol de tareas" else {return []}
        let active=path(edges[i])
        return edges.indices.filter { j in
            guard edges[j][0]=="Árbol de tareas",j != i else {return false}
            let other=path(edges[j])
            return (active.count>1 && active.dropLast().elementsEqual(other))
                || (other.count>1 && other.dropLast().elementsEqual(active))
        }
    }

    static func evidence(_ edge:[String]) -> (label:String,detail:String,uncertain:Bool) {
        let group=edge[0]
        if group.hasPrefix("Evento observado") {
            return ("Observación en partida","Un nuevo hogar con b7. Solo se observó el cambio descrito en esta entrada.",false)
        }
        if group=="Árbol de tareas" {
            return ("Estructura de tareas","La ruta indica el padre y la posición declarada. Falta confirmar qué ramas ejecuta el motor y cuándo.",false)
        }
        if group=="Coincidencia BT" || group.contains("parcial de etiquetas") {
            return ("Indicio","Falta acreditar el campo de origen, la condición y el destino efectivo.",true)
        }
        if group=="Sin receptor demostrado" || group.contains("sin resolver") || group.hasPrefix("Control · ") {
            return ("Pendiente","Falta demostrar el evento, su receptor y el efecto sobre la instancia.",true)
        }
        if group=="Inicialización sin acción" {
            return ("Inicialización","La llamada identificada no acredita una acción de usuario.",true)
        }
        if group=="Transporte · análisis estático" {
            return ("Análisis estático","Steam 381A9DB7. La descarga requiere espacio y el evento de la oficina exige el mismo transporte. Falta contrastar el instante en partida.",false)
        }
        if group.hasPrefix("Llamada directa") || group=="Receptor nativo" || group=="Registro nativo" {
            return ("Análisis estático","Referencia en Steam 381A9DB7. La ejecución del controlador queda por comprobar en partida.",false)
        }
        if group=="Selección condicional" || group=="Panel de selección" {
            return ("Regla de selección","Ruta reconstruida desde el selector y los componentes. Falta contrastar el estado efectivo en partida.",true)
        }
        if group=="Sustitución" || group=="Conjunto de escenario" {
            return ("Declaración del escenario","Consulta también la plantilla base para distinguir las propiedades sustituidas.",false)
        }
        if group.hasPrefix("Enlace · ") || group.hasPrefix("Uso · ") || group.hasPrefix("F4 · ") {
            return ("Referencia Steam","Configuración de 1.6.1 previa al suplemento. El enlace por sí solo no acredita una transición.",false)
        }
        return ("Datos declarados","Orden de ejecución, condiciones efectivas y cambios en partida pendientes de contraste.",false)
    }
}

// Una rama agrupa relaciones del mismo origen. El orden visual no implica
// ejecución. Solo el árbol de tareas declara padres mediante rutas locales.
struct OriginalFlow {
    let groups:[String:[Int]]
    let branches:[String]
    let visible:[Int]
    let parents:[Int:Int]
    init(_ row:OriginalRecord,_ location:GraphLocation) {
        var groups=[String:[Int]](), order=[String](), paths=[String:Int]()
        let query=location.search.trimmingCharacters(in:.whitespacesAndNewlines)
        for (i,edge) in row.edges.enumerated() {
            let group=edge[0]
            if group=="Árbol de tareas" {paths[String(edge[1].prefix(while:{$0 != " "}))]=i}
            guard query.isEmpty || edge.joined(separator:" ").localizedStandardContains(query) else {continue}
            if groups[group]==nil {order.append(group)}
            groups[group,default:[]].append(i)
        }
        var parents=[Int:Int]()
        for (path,i) in paths {
            if let dot=path.lastIndex(of:".") {parents[i]=paths[String(path[..<dot])]}
        }
        self.parents=parents
        self.groups=groups
        let priority=["Sustitución","Árbol de tareas","Evento","Condición","Estado","Acción","Selección condicional","Panel de selección","Receptor nativo"]
        let first=order.filter{$0.hasPrefix("Evento observado")} + priority.filter{groups[$0] != nil}
        branches=first+order.filter{!first.contains($0)}
        visible=groups[location.category] ?? branches.flatMap{groups[$0] ?? []}
    }
}

struct GraphLocation:Equatable {
    var key:String
    var category=""
    var selected:Int?
    var search=""
    var technical=false
    var branch:String?
}

struct GraphTrail {
    var history=[GraphLocation]()
    var current:GraphLocation
    init(_ root:String) {current=GraphLocation(key:root)}
    mutating func follow(_ key:String,edge:Int?=nil) {
        guard let row=OriginalRecord.index[key] else {return}
        var next=GraphLocation(key:key)
        next.technical=current.technical || edge != nil
        if let edge {
            guard row.edges.indices.contains(edge) else {return}
            next.category=row.edges[edge][0]
            next.selected=edge
        }
        guard next != current else {return}
        history.append(current)
        current=next
    }
    mutating func back() {
        if let last=history.popLast() {current=last}
    }
}
