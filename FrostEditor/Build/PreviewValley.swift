import Foundation
import CoreGraphics
import ImageIO

@main struct PreviewValley {
  static func main() {
    do { try generate() }
    catch { print(error.localizedDescription); exit(1) }
  }
  static func generate() throws {
    let dir = URL(fileURLWithPath:CommandLine.arguments[1])
    let engine = try Engine(EditorRuntime.cache)
    let name = "valle_perdido"
    let city = engine.maps.first { $0.id == Valley.base }!
    let map = try Valley.layout(engine,city)
    let center = Polar(engine.construction,city,map,"Endurance").center
    let boxes = engine.construction.grids[city.id]!.piles
    let zones = map.layout.zones!
    for variant in city.variants! {
      var occupied = [zones[1]]
      for marker in city.activePoints(variant) {
        guard let box=boxes[marker.id], let move=map.moves[marker.id] else { continue }
        let translated = box.map { p in
          [p[0]+move.after[0]-move.before[0],p[1]+move.after[1]-move.before[1]]
        }
        guard translated.allSatisfy({ Placement.inside($0,zones[0]) }),
              !occupied.contains(where: { Placement.overlap(translated,$0) }) else {
          throw Problem(variant+" · revisar "+marker.kind+" "+marker.id)
        }
        occupied.append(translated)
      }
      print(variant,occupied.count-1,"pilas sin solapamiento")
    }
    let flat = Valley.relief(flat:true,center:center)
    let patch = try TerrainPatch.encode(engine.folder,map,[flat])
    precondition(patch.count==219+33554432 && patch.suffix(33554432).allSatisfy { $0==0 })
    var x = Extras(name:Valley.title)
    x.brushes = [Valley.relief(flat:false,center:center)]
    x.exportTerrain = true
    x.independent = true
    let project = Project(profile:engine.catalog.profile,mods:[name:Mod()])
    let work = ModWorkspace(project:project,active:name,map:map,mode:"Endurance",extras:x,binaries:[:])
    let url = dir.appendingPathComponent(name+".frostmod")
    _ = try work.save(url,engine,previous:nil)
    let w = try ModWorkspace.open(url,engine).0
    precondition(w.extras==x && w.map==map)
    print("Plano 4096² ·",map.moves.count,"traslados ·",map.layout.objects.map { $0.name })
    print(try runCook(engine.folder,w.cookFiles(engine),.zip,dir.appendingPathComponent(Valley.title+".zip")))
    if CommandLine.arguments.contains("--metal") {
      let folder = engine.folder.appendingPathComponent("Terrain/"+city.id)
      let changes = BuildersChanges(moves:map.moves,variant:"Var1")
      let gpu = try TerrainRenderer(folder:folder,strokes:x.brushes,changes:changes)
      if let scene=gpu.scene, let ground=gpu.ground {
        try scene.update(changes,MetalDesign(objects:map.layout.objects),ground)
      }
      for (label,turn,zoom,pitch) in [("Relieve",Float(12),Float(0.35),Float(0.84)),("Acorazado",Float(-50),Float(0.81),Float(0.52))] {
        var view = TerrainViewpoint(turn:turn,zoom:zoom,hour:"07",pitch:pitch)
        if let p=gpu.profile { view.calibrate(p) }
        let pixels = try gpu.render(view)
        let image = CGImage(width:1512,height:982,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:6048,
          space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.noneSkipLast.rawValue),
          provider:CGDataProvider(data:pixels as CFData)!,decode:nil,shouldInterpolate:false,intent:.defaultIntent)!
        let dest = CGImageDestinationCreateWithURL(dir.appendingPathComponent(label+".png") as CFURL,"public.png" as CFString,1,nil)!
        CGImageDestinationAddImage(dest,image,nil)
        precondition(CGImageDestinationFinalize(dest))
      }
    }
  }
}
