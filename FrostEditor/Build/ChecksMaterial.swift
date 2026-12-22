import Foundation
import CoreGraphics
import ImageIO

// Usa el proyecto original sin alterarlo. El segundo directorio contiene los PNG
// generados por Modelos/Boreas/Fuentes/material.py y recibe la variante y las vistas.
@main struct ChecksMaterial {
  static func main() throws {
    let source = URL(fileURLWithPath:CommandLine.arguments[1])
    let out = URL(fileURLWithPath:CommandLine.arguments[2])
    let engine = try Engine(EditorRuntime.cache)
    let old = try ModWorkspace.open(source,engine).0
    var extra = old.extras, files = old.binaries, project = old.project
    let props = LocalAsset(id:"831EB458-0C60-431A-8722-2A67A57F4902",name:"Bóreas · Rugosidad y metal",png:true)
    let normal = LocalAsset(id:"76DB61CD-BB9A-415B-B505-56F7A69E0E57",name:"Bóreas · Normales",png:true)
    files[props.id] = try Data(contentsOf:out.appendingPathComponent("Boreas_PBR.png"))
    files[normal.id] = try Data(contentsOf:out.appendingPathComponent("Boreas_Normal.png"))
    extra.assets += [props,normal]
    extra.assets[0].pbr = props.id
    extra.assets[0].normal = normal.id
    extra.name = "Bóreas 01 · Materiales PBR"
    project.mods[old.active]?.version = "1.1.0"
    let work = ModWorkspace(project:project,active:old.active,map:old.map,mode:old.mode,
                            extras:extra,binaries:files)
    let target = out.appendingPathComponent("Boreas PBR.frostmod")
    if !FileManager.default.fileExists(atPath:target.path) { _ = try work.save(target,engine,previous:nil) }
    let saved = try ModWorkspace.open(target,engine).0
    try saved.validate(engine,strict:true)
    precondition(saved.extras == extra && saved.binaries == files && extra.previews.isEmpty)
    let item = extra.instances[0]
    let gpu = try TerrainRenderer(folder:EditorRuntime.cache.appendingPathComponent("Terrain"))
    guard let ground=gpu.ground, let scene=gpu.scene else { throw Problem("Falta Metal") }
    let camera = TerrainViewpoint(turn:139,zoom:4.77,x:21,z:23,height:13,hour:"12",pitch:0.31)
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
    let base = try render(old.extras.assets,"Albedo",camera)
    var flat = extra.assets
    flat[0].normal = nil
    let first = try render(flat,"Metal y rugosidad",camera)
    let full = try render(extra.assets,"Boreas PBR",camera)
    let repeatFrame = try render(extra.assets,"Repeticion",camera)
    precondition(full == repeatFrame)
    for (a,b) in [(base,first),(first,full)] {
      let count = zip(a,b).reduce(0) { $0 + ($1.0 == $1.1 ? 0 : 1) }
      print("Componentes distintos",count)
      precondition(count>1000)
    }
    _ = try render(extra.assets,"Detalle",TerrainViewpoint(turn:105,zoom:8.5,x:21,z:23,height:12,hour:"12",pitch:0.32))
    print("Bóreas PBR · Proyecto, lectura, mapas y Metal OK")
  }
}
