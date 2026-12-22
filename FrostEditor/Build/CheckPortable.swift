import Foundation

@main struct CheckPortable {
    static func main() throws {
        let engine = try Engine(URL(fileURLWithPath: CommandLine.arguments[1]))
        let folder = URL(fileURLWithPath: CommandLine.arguments[2])
        let (project, _) = try ModWorkspace.open(folder, engine)
        try project.validate(engine, strict: true)
        precondition(project.active == "banco_norte" && project.extras.definitions.count == 1)
        precondition(project.map.moves.count == 1 && project.extras.behaviors != nil)
        print("Proyecto de Windows abierto y validado por ModWorkspace ·", project.active)
    }
}