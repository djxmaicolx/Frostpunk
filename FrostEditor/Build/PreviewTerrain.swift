import Foundation
import CoreGraphics
import ImageIO

@main struct PreviewTerrain {
  static func main() throws {
    let dir = URL(fileURLWithPath:CommandLine.arguments[1])
    let engine = try Engine(EditorRuntime.cache)
    let name = "paso_boreal"
    let city = engine.maps.first { $0.id=="fb7bd11e" }!
    let map = MapFile(scene:city.id,sha:city.sha)
    let grid = Polar(engine.construction,city,map,"Endurance")
    let field = HeightField(samples:try HeightSource.ridge.samples(),span:200,keepCenter:true)
    var x = Extras(name:"Paso boreal")
    x.brushes = [BrushStroke(tool:.raise,radius:1,strength:4,material:0,path:[grid.center],field:field)]
    x.exportTerrain = true
    let project = Project(profile:engine.catalog.profile,mods:[name:Mod()])
    let work = ModWorkspace(project:project,active:name,map:map,mode:"Endurance",extras:x,binaries:[:])
    let url = dir.appendingPathComponent(name+".frostmod")
    _ = try work.save(url,engine,previous:nil)
    let w = try ModWorkspace.open(url,engine).0
    print(try runCook(engine.folder,w.cookFiles(engine),.zip,dir.appendingPathComponent("Paso boreal.zip")))
    precondition(w.extras.includesTerrain && w.map.scene == "fb7bd11e")
    let folder = engine.folder.appendingPathComponent("Terrain/"+w.map.scene)
    func render(_ strokes:[BrushStroke], _ label:String) throws -> Data {
      let gpu = try TerrainRenderer(folder:folder,strokes:strokes)
      let view = TerrainViewpoint(turn:15,zoom:0.87,hour:"07",pitch:0.68)
      let pixels = try gpu.render(view)
      let image = CGImage(width:1512,height:982,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:6048,
        space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.noneSkipLast.rawValue),
        provider:CGDataProvider(data:pixels as CFData)!,decode:nil,shouldInterpolate:false,intent:.defaultIntent)!
      let dest = CGImageDestinationCreateWithURL(dir.appendingPathComponent(label+".png") as CFURL,"public.png" as CFString,1,nil)!
      CGImageDestinationAddImage(dest,image,nil)
      precondition(CGImageDestinationFinalize(dest))
      return pixels
    }
    let base = try render([],"Llanura")
    let next = try render(w.extras.brushes,"Paso boreal")
    let diff = zip(base,next).reduce(0) { $0 + ($1.0 == $1.1 ? 0 : 1) }
    precondition(diff>10000)
    print("Metal · Paso boreal · componentes distintos",diff)
  }
}
