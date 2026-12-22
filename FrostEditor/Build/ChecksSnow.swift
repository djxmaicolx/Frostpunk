import Foundation
import CoreGraphics
import ImageIO

// Abre la referencia PBR, genera la variante de Un nuevo hogar y compara con la misma cámara.
@main struct ChecksSnow {
  static func main() throws {
    let source = URL(fileURLWithPath:CommandLine.arguments[1])
    let out = URL(fileURLWithPath:CommandLine.arguments[2])
    let engine = try Engine(EditorRuntime.cache)
    let old = try ModWorkspace.open(source,engine).0
    var extra = old.extras, project = old.project
    let files = old.binaries
    precondition(extra.assets[0].snow == nil && extra.assets[0].hasMaterial)
    extra.assets[0].snow = SnowSettings()
    extra.name = "Bóreas 01 · Nieve"
    project.mods[old.active]?.version = "1.2.0"
    let city = engine.maps.first { $0.id == "13c36b98" }!
    let map = MapFile(scene:city.id,sha:city.sha)
    let work = ModWorkspace(project:project,active:old.active,map:map,mode:"Endurance",
                            extras:extra,binaries:files)
    let target = out.appendingPathComponent("Boreas Nieve.frostmod")
    if !FileManager.default.fileExists(atPath:target.path) { _ = try work.save(target,engine,previous:nil) }
    let saved = try ModWorkspace.open(target,engine).0
    try saved.validate(engine,strict:true)
    precondition(saved.extras == extra && saved.binaries == files && saved.map == map)
    let item = extra.instances[0]
    let gpu = try TerrainRenderer(folder:EditorRuntime.cache.appendingPathComponent("Terrain/"+city.id))
    guard let ground=gpu.ground, let scene=gpu.scene else { throw Problem("Falta Metal") }
    let cam = gpu.profile!.camera
    let height = ground.height(21,23)+13
    let camera = TerrainViewpoint(turn:186-cam[0],zoom:4.7,x:21-cam[5],z:23-cam[6],height:height,hour:"12",pitch:0.54)
    func render(_ assets:[LocalAsset], _ name:String, _ view:TerrainViewpoint) throws -> Data {
      let design = MetalDesign(objects:[item],local:assets,files:files)
      try scene.update(.init(),design,ground)
      let pixels = try gpu.render(view)
      if assets[0].hasMaterial {
        let map = scene.assets.texture("material/" + item.asset)!
        precondition(map.mipmapLevelCount == 13 && map.pixelFormat == .bc3_rgba)
      }
      let image=CGImage(width:1512,height:982,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:6048,
        space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.noneSkipLast.rawValue),
        provider:CGDataProvider(data:pixels as CFData)!,decode:nil,shouldInterpolate:false,intent:.defaultIntent)!
      let dest=CGImageDestinationCreateWithURL(out.appendingPathComponent(name+".png") as CFURL,"public.png" as CFString,1,nil)!
      CGImageDestinationAddImage(dest,image,nil)
      precondition(CGImageDestinationFinalize(dest))
      return pixels
    }
    let base = try render(old.extras.assets,"Sin nieve",camera)
    let full = try render(extra.assets,"Boreas Nieve",camera)
    let repeated = try gpu.render(camera)
    precondition(full == repeated)
    let changed = zip(base,full).reduce(0) { $0 + ($1.0 == $1.1 ? 0 : 1) }
    precondition(changed > 10000)
    print("Componentes distintos",changed)
    precondition(scene.assets.texture("snow/albedo")?.mipmapLevelCount == 5)
    var other = camera
    other.turn = 350-cam[0]
    other.pitch = 0.32
    other.hour = "07"
    _ = try render(extra.assets,"Amanecer",other)
    let control = try render(old.extras.assets,"Control",camera)
    precondition(base == control)
    try FileManager.default.removeItem(at:out.appendingPathComponent("Control.png"))
    print("Bóreas · Nieve, PBR, desactivación y Metal OK")
  }
}
