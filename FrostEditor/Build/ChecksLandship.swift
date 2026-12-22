import Foundation
import CoreGraphics
import ImageIO

@main struct ChecksLandship {
  static func main() throws {
    let folder = EditorRuntime.cache
    let out = URL(fileURLWithPath:CommandLine.arguments[1])
    let engine = try Engine(folder)
    let gpu = try TerrainRenderer(folder:folder.appendingPathComponent("Terrain"))
    guard let ground=gpu.ground, let scene=gpu.scene else { throw Problem("Falta Metal") }
    let object = Placed(id:"C174043F-378C-4D0A-8CAC-4E70747B0D81",asset:Landship.id,
      name:Landship.asset.name,pos:[21,23],rotation:-34,scale:0.34,footprint:Landship.bounds)
    let view = TerrainViewpoint(turn:145,zoom:4.45,x:21,z:23,height:3.0,hour:"12",pitch:0.39)
    let before = try gpu.render(view)
    let design = MetalDesign(objects:[object])
    let parts = try scene.assets.instances(design,ground)
    precondition(parts.count==2 && parts.flatMap{$0.mesh.parts}.reduce(0){$0+$1.count} == 63379*3)
    try scene.update(.init(),design,ground)
    print("Terreno",ground.height(object.pos))
    for (name,camera) in [("Acorazado",view),("Perfil",TerrainViewpoint(turn:79,zoom:4.4,x:21,z:23,height:3.0,hour:"12",pitch:0.46)),("Obra",TerrainViewpoint(turn:-40,zoom:1.32,x:0,z:16,height:2,hour:"12",pitch:0.76))] {
      let pixels = try gpu.render(camera)
      precondition(pixels != before)
      let size = CGSize(width:1512,height:982)
      var hits = 0
      for x in stride(from:0,to:1512,by:6) {
        for y in stride(from:0,to:982,by:6) {
          if gpu.selection!.hit(CGPoint(x:x,y:y),size:size)==object.id { hits+=1 }
        }
      }
      print(name,hits)
      precondition(hits>100)
      let image = CGImage(width:1512,height:982,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:6048,
        space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.noneSkipLast.rawValue),
        provider:CGDataProvider(data:pixels as CFData)!,decode:nil,shouldInterpolate:false,intent:.defaultIntent)!
      let dest = CGImageDestinationCreateWithURL(out.appendingPathComponent(name+".png") as CFURL,"public.png" as CFString,1,nil)!
      CGImageDestinationAddImage(dest,image,nil)
      precondition(CGImageDestinationFinalize(dest))
    }
    let city = engine.maps.first{$0.id=="0d8ed6c5"}!
    var file = MapFile(scene:city.id,sha:city.sha)
    file.setDesign(MapDesign(objects:[object]))
    var project = Project(profile:engine.catalog.profile)
    project.mods["acorazado"] = project.mods.removeValue(forKey:"mi_mod")
    let w = ModWorkspace(project:project,active:"acorazado",map:file,mode:"Builders",
      extras:Extras(name:"Acorazado de Invernia",author:""),binaries:[:])
    let target=out.appendingPathComponent("Acorazado.frostmod")
    if !FileManager.default.fileExists(atPath:target.path) { _ = try w.save(target,engine,previous:nil) }
    let saved = try ModWorkspace.open(target,engine).0
    precondition(saved.map==file && saved.binaries.isEmpty)
    try saved.validate(engine,strict:true)
    print("Proyecto válido", target.path)
  }
}
