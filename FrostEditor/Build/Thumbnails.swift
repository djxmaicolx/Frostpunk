// Proyección isométrica con profundidad por píxel de la geometría cuantizada de F7.
import AppKit
import simd

struct Mesh: Decodable {
  struct Material:Decodable {
    let first,count:Int
    let texture:String?
    init(from decoder:Decoder)throws {
      var c=try decoder.unkeyedContainer()
      first=try c.decode(Int.self)
      count=try c.decode(Int.self)
      texture=try c.decodeIfPresent(String.self)
    }
  }
  let v, f, uv: Data
  let parts:[Material]
  let o: [Float]
  let u: Float
}
struct Atlas: Decodable { let meshes: [String: Mesh], textures:[String:Data] }

// Keep silhouettes and section colors intact while limiting memory use during batch generation.
final class Swatch {
  static let cache=NSCache<NSString,Swatch>()
  let width,height:Int
  var rgba:[UInt8]
  init?(_ data:Data) {
    guard let source=CGImageSourceCreateWithData(data as CFData,nil),
          let image=CGImageSourceCreateImageAtIndex(source,0,nil) else {return nil}
    width=min(512,image.width)
    height=min(512,image.height)
    rgba=Array(repeating:0,count:width*height*4)
    let w=width,h=height
    let drawn=rgba.withUnsafeMutableBytes { pixels -> Bool in
      guard let ctx=CGContext(data:pixels.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                              space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
      else {return false}
      ctx.interpolationQuality = .high
      ctx.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
      return true
    }
    if !drawn {return nil}
  }
  static func read(_ key:String)->Swatch? {
    if let hit=cache.object(forKey:key as NSString) {return hit}
    guard let raw=atlas.textures[key] ?? (try? Data(contentsOf:root.appendingPathComponent("Models/"+key+".image"))),
          let result=Swatch(raw) else {return nil}
    cache.setObject(result,forKey:key as NSString,cost:result.rgba.count)
    return result
  }
  func sample(_ uv:SIMD2<Float>)->SIMD4<UInt8> {
    let x=min(width-1,Int((uv.x-floor(uv.x))*Float(width)))
    let y=min(height-1,Int((uv.y-floor(uv.y))*Float(height)))
    let i=(x+y*width)*4
    return SIMD4(rgba[i],rgba[i+1],rgba[i+2],rgba[i+3])
  }
}
struct Part: Decodable {
  let key: String, m: [Float]
  init(from decoder: Decoder) throws {
    var c = try decoder.unkeyedContainer()
    key = try c.decode(String.self)
    m = try c.decode([Float].self)
  }
}
struct Entry: Decodable {
  let id, group: String
  let parts: [Part]
}
typealias V = SIMD3<Float>
let root = URL(fileURLWithPath: CommandLine.arguments[1])
let dir = root.appendingPathComponent("Thumbnails")
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
let json = try Data(contentsOf: root.appendingPathComponent("Campaigns/atlas.js"))
let atlas = try JSONDecoder().decode(Atlas.self, from: json.dropFirst(12).dropLast())
let items = try JSONDecoder().decode(
  [Entry].self, from: Data(contentsOf: root.appendingPathComponent("Assets.json")))
Swatch.cache.totalCostLimit=96*1024*1024
let side = 224
var footprints = [String: [Float]]()
var buildingBounds = [String: [Float]]()
func render(_ a: Entry, boundsOnly: Bool = false) throws {
  var vertices = [V]()
  var triangles = [Int]()
  var uv=[SIMD2<Float>]()
  var materials=[(end:Int,image:Swatch?)]()
  var low = V(repeating: 1e6)
  var high = -low
  for part in a.parts {
    let mesh: Mesh
    if let existing = atlas.meshes[part.key] { mesh = existing }
    else {
      let model = root.appendingPathComponent("Models/" + part.key + ".json")
      let data = try Data(contentsOf: FileManager.default.fileExists(atPath:model.path) ? model :
        root.appendingPathComponent("Supplement/" + part.key + ".json"))
      mesh = try JSONDecoder().decode(Mesh.self, from: data)
    }
    let m = part.m
    let start = vertices.count
    if !boundsOnly {
      for piece in mesh.parts {
        let image=piece.texture.flatMap(Swatch.read)
        materials.append((triangles.count+piece.first+piece.count,image))
      }
      mesh.uv.withUnsafeBytes { data in
        let pairs=data.bindMemory(to:SIMD2<Float16>.self)
        for t in pairs {uv.append(t.x.isFinite && t.y.isFinite ? SIMD2<Float>(t):.zero)}
      }
    }
    mesh.f.withUnsafeBytes { buf in
      triangles += buf.bindMemory(to: UInt16.self).map { start + Int($0) }
    }
    let mat = simd_float3x3(
      columns: (V(m[0], m[1], m[2]), V(m[3], m[4], m[5]), V(m[6], m[7], m[8])))
    mesh.v.withUnsafeBytes { buf in
      let p = buf.bindMemory(to: Int16.self)
      for i in stride(from: 0, to: p.count, by: 3) {
        let v =
          V(Float(p[i]), Float(p[i + 1]), Float(p[i + 2])) * mesh.u
          + V(mesh.o[0], mesh.o[1], mesh.o[2])
        let w = mat * v + V(m[9], m[10], m[11])
        low = simd_min(low, w)
        high = simd_max(high, w)
        vertices.append(
          V((w.x - w.z) * 0.707, (w.x + w.z) * 0.35 - w.y * 0.866, (w.x + w.z) * 0.612 + w.y * 0.5))
      }
    }
  }
  // Una lámina vertical también necesita una huella con área para poder guardarla.
  let bounds = [low.x, low.z, max(high.x,low.x+0.01), max(high.z,low.z+0.01)]
  if boundsOnly {buildingBounds[a.id] = bounds; return}
  footprints[a.id] = bounds
  let lo = vertices.reduce(V(repeating: 1e6), simd_min)
  let hi = vertices.reduce(V(repeating: -1e6), simd_max)
  let scale = Float(side - 14) / max(0.01, hi.x - lo.x, hi.y - lo.y)
  vertices = vertices.map { ($0 - (hi + lo) * 0.5) * scale + V(repeating: Float(side) / 2) }
  let color: [String: V] = [
    "Naturaleza": V(121, 208, 175), "Recursos": V(235, 185, 112), "Decoración": V(214, 157, 137),
  ]
  let tint = color[a.group] ?? V(163, 210, 239)
  var z = [Float](repeating: -1e9, count: side * side)
  let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 4 * side,
    bitsPerPixel: 32)!
  let pixel = bitmap.bitmapData!
  pixel.initialize(repeating: 0, count: side * side * 4)
  var material=0
  for f in stride(from: 0, to: triangles.count, by: 3) {
    while material<materials.count && materials[material].end<=f { material+=1 }
    let image=material<materials.count ? materials[material].image : nil
    let u = vertices[triangles[f]]
    let v = vertices[triangles[f + 1]]
    let w = vertices[triangles[f + 2]]
    let b = v - u
    let c = w - u
    let normal = simd_cross(b, c)
    if abs(normal.z) < 0.001 { continue }
    let tone = 0.28 + 0.78 * abs(simd_dot(simd_normalize(normal), V(-0.4, -0.75, 0.52)))
    for y in Int(min(u.y, v.y, w.y))...Int(max(u.y, v.y, w.y)) {
      for x in Int(min(u.x, v.x, w.x))...Int(max(u.x, v.x, w.x)) {
        let dx = Float(x) - u.x
        let dy = Float(y) - u.y
        let l = (dx * c.y - dy * c.x) / normal.z
        let r = (b.x * dy - b.y * dx) / normal.z
        let depth = u.z + l * b.z + r * c.z
        let k = y * side + x
        if l < 0 || r < 0 || l + r > 1 || depth <= z[k] { continue }
        var color=tint*tone
        if let image {
          let st=uv[triangles[f]]*(1-l-r) + uv[triangles[f+1]]*l + uv[triangles[f+2]]*r
          let texel=image.sample(st)
          if texel.w<92 {continue}
          let albedo=V(Float(texel.x),Float(texel.y),Float(texel.z))
          color=albedo*(0.48+tone*0.72)+V(12,16,19)
        }
        z[k] = depth
        for j in 0..<3 { pixel[4 * k + j] = UInt8(min(255,color[j])) }
        pixel[4 * k + 3] = 255
      }
    }
  }
  try bitmap.representation(using: .png, properties: [:])!.write(
    to: dir.appendingPathComponent(a.id + ".png"))
}
for a in items where !a.parts.isEmpty { try autoreleasepool { try render(a) } }
let encoder=JSONEncoder()
encoder.outputFormatting = [.sortedKeys]
try encoder.encode(footprints).write(to: root.appendingPathComponent("Footprints.json"))
print(footprints.count, "miniaturas")

// La misma malla puede pertenecer a edificios con matrices y subconjuntos distintos.
struct Card: Decodable {let models:[Part]}
let cards = try JSONDecoder().decode([String: Card].self,
  from: Data(contentsOf: root.appendingPathComponent("BuildingCards.json")))
for (key, card) in cards {
  try autoreleasepool {
    try render(Entry(id:key,group:"Construcciones",parts:card.models),boundsOnly:true)
  }
}
try encoder.encode(buildingBounds).write(to:root.appendingPathComponent("BuildingBounds.json"))
print(buildingBounds.count,"huellas de edificio por plantilla")
