import Foundation

// Process one UTF-8 message without SwiftUI, game paths, Python, a shell, a server or persistent state.
@main
struct FrostBlocksTool {
    struct Request: Decodable {
        let api: Int
        let workspace: String?
        let example: String?
        let owner: String?
        let building: String?
        let edits: [Edit]?
        let compile: Bool?
    }
    struct Edit: Decodable {
        let op: String
        let id: String
        let type: String?
        let parent: String?
        let slot: String?
        let field: String?
        let value: String?
        let x: Double?
        let y: Double?
    }
    static func handle(_ input: Data, catalog: FBCatalog) throws -> [String:Any] {
        let request = try JSONDecoder().decode(Request.self,from:input)
        guard request.api == 1 else { throw FBError("Versión de API no compatible.") }
        var doc: FBWorkspace
        if let source = request.workspace {
            doc = try FBWorkspace.load(source,catalog:catalog)
        } else if let example = request.example {
            doc = try catalog.example(example,owner:request.owner ?? "mi_mod")
        } else {
            doc = FBWorkspace()
        }
        for edit in request.edits ?? [] {
            guard (edit.parent == nil) == (edit.slot == nil) else { throw FBError("Conexión incompleta.") }
            let slot = edit.parent.map { FBSlot(parent:$0,key:edit.slot!) }
            switch edit.op {
            case "insert":
                var node = try catalog.make(edit.type ?? "")
                node.id = edit.id
                try doc.insert(node,at:slot,catalog:catalog)
            case "move":
                try doc.move(edit.id,to:slot,catalog:catalog)
            case "remove":
                try doc.remove(edit.id)
            case "change":
                guard let field = edit.field, let value = edit.value else { throw FBError("Falta un campo o valor.") }
                try doc.change(edit.id,field:field,value:value,catalog:catalog)
            default: throw FBError("Operación de edición desconocida.")
            }
            if let x = edit.x { doc.nodes[edit.id]?.x = x }
            if let y = edit.y { doc.nodes[edit.id]?.y = y }
        }
        var reply: [String:Any] = ["api":1, "workspace":try doc.serialized()]
        if request.compile == true {
            let result = try doc.compile(catalog, building: request.building)
            let commands = try JSONSerialization.jsonObject(with: JSONEncoder().encode(result.commands))
            reply["outputs"] = ["json":result.json,"lua":result.lua,"lab":result.lab,
                                "panels":result.panels,"commands":commands] as [String:Any]
        }
        return reply
    }

    static func main() {
        let response: [String:Any]
        do {
            guard CommandLine.arguments.count == 2 else { throw FBError("Indica la carpeta del catálogo.") }
            let catalog = try FBCatalog(folder: URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true))
            response = try handle(FileHandle.standardInput.readDataToEndOfFile(),catalog:catalog)
        } catch {
            response = ["api":1, "error":error.localizedDescription]
        }
        if let bytes = try? JSONSerialization.data(withJSONObject:response,options:[.sortedKeys,.withoutEscapingSlashes]) {
            FileHandle.standardOutput.write(bytes)
        }
    }
}
