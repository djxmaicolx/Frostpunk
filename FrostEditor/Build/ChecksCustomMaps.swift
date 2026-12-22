import Foundation
import CoreGraphics
import ImageIO

@main struct ChecksCustomMaps {
  static func main() throws {
    setbuf(stdout,nil)
    let engine = try Engine(EditorRuntime.cache)
    let out = URL(fileURLWithPath:CommandLine.arguments[1])
    let fm = FileManager.default
    let png = out.appendingPathComponent("gray.png")
    let pixels = Data([255,255,0,0])
    let image = CGImage(width:2,height:2,bitsPerComponent:8,bitsPerPixel:8,bytesPerRow:2,
      space:CGColorSpaceCreateDeviceGray(),bitmapInfo:[],provider:CGDataProvider(data:pixels as CFData)!,
      decode:nil,shouldInterpolate:false,intent:.defaultIntent)!
    let dest = CGImageDestinationCreateWithURL(png as CFURL,"public.png" as CFString,1,nil)!
    CGImageDestinationAddImage(dest,image,nil)
    precondition(CGImageDestinationFinalize(dest))
    let samples = try HeightSource.png.samples(png)
    print("PNG",samples.first!,samples.last!)
    precondition(samples.first==255 && samples.last==0)
    for source in HeightSource.allCases {
      let a = try source.samples(png)
      precondition(a.count==65536 && a.max() != a.min())
    }
    for city in engine.maps {
      print("Probando",city.id)
      let demo = city.id == "fb7bd11e"
      let name = demo ? "paso_boreal" : "terreno"
      let p = Project(profile:engine.catalog.profile,mods:[name:Mod()])
      var map = MapFile(scene:city.id,sha:city.sha)
      let grid = Polar(engine.construction,city,map,"Endurance")
      let center = grid.center
      let field = HeightField(samples:try HeightSource.ridge.samples(),span:180,keepCenter:true)
      var x = Extras(name:demo ? "Paso boreal" : city.name("Endurance"))
      x.brushes = [
        BrushStroke(tool:.raise,radius:1,strength:5,material:0,path:[center],field:field),
        BrushStroke(tool:.raise,radius:5,strength:1.75,material:0,path:[grid.point(36,25),grid.point(40,40)]),
        BrushStroke(tool:.lower,radius:4,strength:1,material:0,path:[grid.point(40,195)]),
        BrushStroke(tool:.paint,radius:4,strength:1,material:6,path:[grid.point(36,25),grid.point(40,40)])]
      func workspace() -> ModWorkspace {
        ModWorkspace(project:p,active:name,map:map,mode:"Endurance",extras:x,binaries:[:])
      }
      precondition((try? workspace().cookFiles(engine)) == nil)
      x.exportTerrain = true
      if city.id=="13c36b98" {
        x.brushes[3].material=10
        precondition((try? workspace().cookFiles(engine)) == nil)
        x.brushes[3].material=6
        let point = city.points.first { $0.local != true }!
        try map.move(point,to:[point.pos[0]+1,point.pos[1]+1])
      }
      let folder = out.appendingPathComponent(city.id)
      try fm.createDirectory(at:folder,withIntermediateDirectories:true)
      let project = folder.appendingPathComponent(name+".frostmod")
      _ = try workspace().save(project,engine,previous:nil)
      let saved = try ModWorkspace.open(project,engine).0
      precondition(saved.extras==x && saved.excluded(engine).isEmpty)
      let files = try saved.cookFiles(engine)
      let patch = files["Mods/"+name+"/Maps/"+name+".frostterrain"]!
      precondition(patch.count>210 && patch.starts(with:Data(("FTER01"+city.id).utf8)))
      for (key,value) in files {
        let path = folder.appendingPathComponent(key)
        try fm.createDirectory(at:path.deletingLastPathComponent(),withIntermediateDirectories:true)
        try value.write(to:path,options:.withoutOverwriting)
      }
      print(city.id,patch.count,city.terrainScope)
      if demo {
        let dir = engine.folder.appendingPathComponent("Terrain/"+city.id)
        let profile = try JSONDecoder().decode(TerrainProfile.self,from:Data(contentsOf:dir.appendingPathComponent("terrain.json")))
        func index(_ dz:Double) -> Int {
          let factor = 64/Double(profile.model[0])
          let col = Int(2048+(center[0]-Double(profile.model[12]))*factor)
          let row = Int(2048+(center[1]+dz-Double(profile.model[14]))*factor)
          return (row*4096+col)*2
        }
        let base = try Data(contentsOf:dir.appendingPathComponent("height.bin"))
        var data = base
        var stamp = x.brushes[0]
        stamp.field = HeightField(samples:samples,span:150,keepCenter:true)
        try TerrainRenderer.paint(&data,4096,profile,stamp)
        func delta(_ z:Double) -> Float {
          let i=index(z)
          func read(_ d:Data)->Float { d.withUnsafeBytes { Float($0.loadUnaligned(fromByteOffset:i,as:Float16.self)) } }
          return read(data)-read(base)
        }
        precondition(delta(0)==0 && delta(40)>0 && delta(-40)<0 && delta(100)==0)
      }
    }
  }
}
