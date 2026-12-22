import Foundation

@main struct ExportLandship {
  static func main() throws {
    let dir = URL(fileURLWithPath:CommandLine.arguments[1])
    let engine = try Engine(EditorRuntime.cache)
    let w = try ModWorkspace.open(dir.appendingPathComponent("Acorazado.frostmod"),engine).0
    let content = try w.cookFiles(engine)
    guard content.count == 2, let data=content["Mods/acorazado/Maps/acorazado.frostdesign.json"],
          try engine.loadMap(data) == w.map, w.map.layout.objects.count == 1,
          w.map.layout.objects.first?.asset == Landship.id, w.binaries.isEmpty else {
      throw Problem("Se perdió la referencia al acorazado")
    }
    print(try runCook(engine.folder,content,.zip,dir.appendingPathComponent("Acorazado.zip")))
  }
}
