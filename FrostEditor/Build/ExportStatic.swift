import Foundation

@main struct ExportStatic {
  static func main() throws {
    let engine = try Engine(EditorRuntime.cache)
    let project = URL(fileURLWithPath: CommandLine.arguments[1])
    let output = URL(fileURLWithPath: CommandLine.arguments[2])
    let work = try ModWorkspace.open(project,engine).0
    let files = try work.cookFiles(engine)
    let prefix = "Mods/" + work.active + "/"
    let map = try JSONDecoder().decode(MapFile.self, from: files[prefix+"Maps/"+work.active+".frostdesign.json"]!)
    let original = work.extras.instances.filter(\.enabled)
    let placed = map.layout.objects.filter { $0.asset.hasPrefix("ff_static_") }
    precondition(placed.map(\.id) == original.map(\.id))
    for (instance,object) in zip(original,placed) {
      let suffix = "_" + instance.asset.lowercased().replacingOccurrences(of:"-",with:"")
      precondition(object.asset == "ff_static" + suffix)
      precondition(files[prefix+"Assets/Static"+suffix+".mesh"] == work.binaries[instance.asset])
      precondition(files[prefix+"Assets/Albedo"+suffix+".dds"]?.prefix(4) == Data("DDS ".utf8))
      let asset = work.extras.assets.first { $0.id == instance.asset }!
      let snow = files[prefix+"Assets/Snow"+suffix+".json"]
      let expected = try asset.snow.map { try encode($0) }
      precondition(snow == expected)
      let material = files[prefix+"Assets/Material"+suffix+".dds"]
      precondition((material != nil) == asset.hasMaterial)
      if let material {
        precondition(material[84..<88] == Data("DXT5".utf8))
        precondition(material.count <= 12*1024*1024)
      }
    }
    let spec = try JSONSerialization.jsonObject(with:files[prefix+"mod.json"]!) as! [String:Any]
    precondition(spec["framework"] as? String == ">=0.5")
    precondition(files.keys.filter { $0.hasSuffix(".mesh") }.count == Set(original.map(\.asset)).count)
    for (name,data) in files {
      let path = output.appendingPathComponent(name)
      try FileManager.default.createDirectory(at:path.deletingLastPathComponent(),withIntermediateDirectories:true)
      try data.write(to:path,options:.withoutOverwriting)
      print(name,data.count)
    }
  }
}
