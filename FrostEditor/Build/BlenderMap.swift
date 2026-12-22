import Foundation

// Perfil local de Infinito. El proyecto de Blender solo da coordenadas relativas al generador.
@main struct BlenderMap: Decodable {
  let schema, id, title, description, info: String
  let heights: Data
  let rings: [[[Double]]]
  let sites: [String:[[Double]]]

  static func main() {
    do {
      guard CommandLine.arguments.count == 3 else { throw Problem("Se requieren la receta y una carpeta de salida.") }
      let src = URL(fileURLWithPath:CommandLine.arguments[1])
      let plan = try JSONDecoder().decode(Self.self, from:readSmall(src))
      try plan.generate(URL(fileURLWithPath:CommandLine.arguments[2]))
    } catch { print(error.localizedDescription); exit(1) }
  }
  func generate(_ folder: URL) throws {
    guard schema=="BlenderMap/1", id.range(of:"^[a-z][a-z0-9_]{0,62}$",options:.regularExpression) != nil,
          heights.count==65536, !rings.isEmpty, rings.count<=128, rings.allSatisfy({ (3...2048).contains($0.count) })
    else { throw Problem("Receta de Blender incompatible.") }
    let engine = try Engine(EditorRuntime.cache)
    guard let city=engine.maps.first(where: { $0.id==Valley.base }),
          let grid=engine.construction.grids[city.id] else { throw Problem("Falta el perfil de Infinito.") }
    var map = MapFile(scene:city.id,sha:city.sha)
    let center = Polar(engine.construction,city,map,"Endurance").center
    func world(_ p:[Double]) throws -> [Double] {
      guard p.count==2, p.allSatisfy({ $0.isFinite && abs($0)<=250 }) else { throw Problem("Punto fuera de la malla.") }
      return [p[0]+center[0],p[1]+center[1]]
    }
    let zones=try rings.map { try $0.map(world) }
    guard zones.allSatisfy(Placement.simple), Placement.pointWarning(center,zones)==nil else { throw Problem("Límites inválidos.") }
    var design=MapDesign()
    design.zones=zones
    map.setDesign(design)
    var counts=[String:Int](), used=[String:Int]()
    for marker in city.points where marker.local != true {
      let mask=(marker.mask ?? 0) & 63
      let kind=marker.kind=="Acero" && mask==56 ? "Acero extra" : marker.kind
      let key=kind+String(mask)
      let n=counts[key,default:0]
      guard let points=sites[kind],points.indices.contains(n) else { throw Problem("Falta "+kind+" "+String(n)) }
      let target=try world(points[n])
      guard Placement.pointWarning(target,zones)==nil else { throw Problem("Punto bloqueado · "+kind+" "+String(n)) }
      try map.move(marker,to:target)
      counts[key]=n+1
      used[kind]=max(used[kind,default:0],n+1)
    }
    guard used==sites.mapValues({ $0.count }) else { throw Problem("Puntos sobrantes en Blender.") }
    for variant in city.variants ?? [] {
      var occupied=Array(zones.dropFirst())
      for marker in city.activePoints(variant) {
        guard let box=grid.piles[marker.id], let move=map.moves[marker.id] else { continue }
        let translated=box.map { [$0[0]+move.after[0]-move.before[0],$0[1]+move.after[1]-move.before[1]] }
        guard Placement.inside(translated[0],zones[0]), !Placement.edges(translated,zones[0]),
              !occupied.contains(where:{ Placement.overlap(translated,$0) }) else {
          throw Problem(variant+" · revisar "+marker.kind+" "+marker.id)
        }
        occupied.append(translated)
      }
      print(variant,occupied.count-zones.count+1,"pilas sin solapamiento")
    }
    let field=HeightField(samples:heights,span:500,keepCenter:false,absolute:true)
    var extras=Extras(name:title)
    extras.brushes=[BrushStroke(tool:.raise,radius:1,strength:10,material:0,path:[center],field:field)]
    extras.exportTerrain=true
    extras.independent=true
    let project=Project(profile:engine.catalog.profile,mods:[id:Mod()])
    let w=ModWorkspace(project:project,active:id,map:map,mode:"Endurance",extras:extras,binaries:[:])
    let url=folder.appendingPathComponent(id+".frostmod")
    let zip=folder.appendingPathComponent(id+".zip")
    guard ![url,zip].contains(where:{ FileManager.default.fileExists(atPath:$0.path) }) else { throw Problem("Usa una carpeta de salida nueva.") }
    _ = try w.save(url,engine,previous:nil)
    let reopened=try ModWorkspace.open(url,engine).0
    guard reopened.map==map, reopened.extras==extras else { throw Problem("Error al reabrir el proyecto.") }
    // El editor 0.29.0 asigna textos genéricos al reexportar. Mantener los propios en el ZIP.
    let prefix="Mods/"+id+"/"
    var additions=[String:Data]()
    for (path,data) in try reopened.cookFiles(engine) where path.hasPrefix(prefix+"Maps/") {
      additions[String(path.dropFirst(prefix.count))]=data
    }
    additions["Maps/"+id+".frostendless.json"]=try encode(["schema":"FrostEndless/1","name":title,"description":description,"info":info])
    let files=try engine.bundleFiles(project,primary:id,title:title,author:"",additions:additions)
    let bundle=Dictionary(uniqueKeysWithValues:files.map { ("Mods/"+$0.key,$0.value) })
    print(map.moves.count,"traslados",zones.map { $0.count },"vértices")
    print(try runCook(engine.folder,bundle,.zip,zip))
  }
}
