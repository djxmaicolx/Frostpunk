import Foundation
import ImageIO
import Metal
import zlib
import CryptoKit
import simd

struct MetalDesign: Equatable {
  var objects = [Placed]()
  var composition = [String:[AssetPart]]()
  var referenceY = [String:Float]()
  var aligned = Set<String>()
  var local = [LocalAsset]()
  var files = [String: Data]()
}

// Lee las mismas piezas, matrices locales y texturas que City3D. No duplica el atlas en disco.
struct MetalAtlas: Decodable {
  struct Piece: Decodable {
    let first, count: Int
    let texture: String?
    init(from decoder: Decoder) throws {
      var list = try decoder.unkeyedContainer()
      first = try list.decode(Int.self)
      count = try list.decode(Int.self)
      texture = try list.decodeIfPresent(String.self)
    }
  }
  struct Mesh: Decodable {
    let v, f, normals: Data
    private(set) var uv: Data
    let o: SIMD3<Float>
    let u: Float
    let parts: [Piece]
    let relief: [String:String]?

    static func readModel(_ bytes: Data) throws -> Self {
      var mesh = try JSONDecoder().decode(Self.self, from: bytes)
      guard mesh.uv.count == (mesh.v.count / 6) * 4 else {
        throw Problem("Coordenadas de textura incompletas")
      }
      // Hay componentes infinitos en tres modelos. Conservamos los datos originales en disco.
      mesh.uv.withUnsafeMutableBytes { raw in
        let coords = raw.bindMemory(to: Float16.self)
        for i in coords.indices where !coords[i].isFinite { coords[i] = 0 }
      }
      return mesh
    }
  }
  struct Map: Decodable {
    struct View: Decodable { let cam: [Float] }
    struct Light: Decodable { let presets: [String: BuildersProfile.Lighting] }
    let id: String
    let views: [View]?
    let lighting: Light?
    let photo, frame, detail: String?
    func image(_ index: Int) -> Data? {
      guard (0...2).contains(index), let url = [photo, frame, detail][index],
        let sep = url.firstIndex(of: ",")
      else {
        return nil
      }
      return Data(base64Encoded: String(url[url.index(after: sep)...]))
    }
  }
  let meshes: [String: Mesh], textures: [String: Data], maps: [Map]
  var autumn: Map? { maps.first { $0.id == "0d8ed6c5" } }
  static func read(_ root: URL) throws -> MetalAtlas {
    let data = try Data(
      contentsOf: root.appendingPathComponent("Campaigns/atlas.js"), options: .mappedIfSafe)
    return try JSONDecoder().decode(Self.self, from: data.dropFirst(12).dropLast())
  }
}

#if !FROST_EDITOR_APP
final class MetalAssets {
  typealias M = simd_float4x4
  typealias V = SIMD4<Float>
  struct Geometry {
    let vertices: MTLBuffer
    let parts: [BuildersProfile.Part]
    let indexed: Bool
  }
  struct Instance {
    let id: String, layer: BuildersLayer, mesh: Geometry
    let model: M
  }
  let gpu: MTLDevice, root: URL
  let catalog: [String: MapAsset]
  private var loaded: MetalAtlas?
  private var geometry = [String: Geometry]()
  private var images = [String: MTLTexture]()
  private var previous = MetalDesign()
  init(_ gpu: MTLDevice, _ root: URL) throws {
    self.gpu = gpu
    self.root = root
    let entries = try JSONDecoder().decode(
      [MapAsset].self, from: Data(contentsOf: root.appendingPathComponent("Assets.json")))
    var models = Dictionary(uniqueKeysWithValues: (entries + [Landship.asset]).map { ($0.id, $0) })
    let cards = root.appendingPathComponent("BuildingCards.json")
    if FileManager.default.fileExists(atPath: cards.path) {
      let sources = try JSONDecoder().decode([String:BuildingSource].self, from: Data(contentsOf: cards))
      for source in sources.values where source.member == "faefc19a" {
        for part in source.models where models[part.key] == nil {
          models[part.key] = MapAsset(id:part.key,name:source.template,group:"Construcciones",
            icon:"building.2",kind:"city",parts:source.models,source:source.template,external:true)
        }
      }
    }
    catalog = models
  }
  func atlas() throws -> MetalAtlas {
    if let loaded { return loaded }
    let value = try MetalAtlas.read(root)
    loaded = value
    return value
  }
  func texture(_ key: String) -> MTLTexture? { images[key] }

  // Formato de BuildersScene.Vertex, 24 bytes por vértice.
  private func mesh(_ key: String, _ design: MetalDesign) throws -> Geometry {
    if let cached = geometry[key] { return cached }
    let bad = Problem("Malla o textura del catálogo no válida · " + key)
    if Landship.asset.parts.contains(where: { $0.key == key }) {
      let result = try nativePart(key, bad)
      geometry[key] = result
      return result
    }
    var parts = [BuildersProfile.Part]()
    let buffer: MTLBuffer
    func vertex(
      _ raw: UnsafeMutableRawPointer, _ i: Int, _ p: SIMD3<Float>, _ n: SIMD3<Float>,
      _ uv: SIMD2<Float16>
    ) {
      let dst = raw + i * 24
      for j in 0...2 {
        dst.storeBytes(of: p[j], toByteOffset: j * 4, as: Float.self)
        dst.storeBytes(
          of: Int16(max(-1, min(1, n[j])) * 32767), toByteOffset: 12 + j * 2, as: Int16.self)
      }
      dst.storeBytes(of: uv, toByteOffset: 20, as: SIMD2<Float16>.self)
    }
    let local = design.local.first { $0.id == key && !$0.png }
    if let local {
      guard let bytes = design.files[key] else { throw bad }
      try AssetCodec.validate(local, bytes)
      let count = bytes.count / 32
      let snow = try local.snow.map { try SnowCover.make(bytes,$0) }
      let combined = snow.map { bytes + $0.mesh } ?? bytes
      let total = combined.count / 32
      buffer = try requireMetal(gpu.makeBuffer(length: total * 24))
      combined.withUnsafeBytes { raw in
        let a = raw.bindMemory(to: Float.self)
        for i in 0..<total {
          let k = i * 8
          vertex(
            buffer.contents(), i, SIMD3(a[k], a[k + 1], a[k + 2]),
            SIMD3(a[k + 3], a[k + 4], a[k + 5]), SIMD2(Float16(a[k + 6]), Float16(a[k + 7])))
        }
      }
      var material: String?
      if let map = try MaterialMap.make(local,design.files) {
        let name = "material/" + key
        let info = BuildersProfile.Texture(width:map.width,height:map.height,
          levels:Int.bitWidth-max(map.width,map.height).leadingZeroBitCount,format:"DXT5")
        images[name] = try Self.nativeTexture(gpu,info,map.dds().dropFirst(128),bad,ddsOrder:true)
        material = name
      }
      parts = [.init(color:local.albedo.isEmpty ? nil : local.albedo,
                     normal:material,offset:0,count:count)]
      if let snow {
        if images["snow/albedo"] == nil || images["snow/material"] == nil {
          let info = BuildersProfile.Texture(width:16,height:16,levels:5,format:"DXT5")
          images["snow/albedo"] = try Self.nativeTexture(gpu,info,snow.blocks(snow.color,255),bad)
          images["snow/material"] = try Self.nativeTexture(gpu,info,snow.blocks(snow.normal,128),bad)
        }
        parts.append(.init(color:"snow/albedo",normal:"snow/material",offset:count,count:total-count))
      }
    } else {
      let item: MetalAtlas.Mesh
      if catalog[key]?.external == true {
        let file = root.appendingPathComponent((catalog[key]?.directory ?? "Models") + "/" + key + ".json")
        item = try MetalAtlas.Mesh.readModel(Data(contentsOf: file))
      } else {
        guard let existing = try atlas().meshes[key] else { throw bad }
        item = existing
      }
      let count = item.v.count / 6
      guard count > 0, item.normals.count == count * 3, item.uv.count == count * 4, !item.f.isEmpty
      else { throw bad }
      buffer = try requireMetal(gpu.makeBuffer(length: count * 24 + item.f.count))
      let positions = item.v.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
      let normals = item.normals.withUnsafeBytes { Array($0.bindMemory(to: Int8.self)) }
      let coords = item.uv.withUnsafeBytes { Array($0.bindMemory(to: SIMD2<Float16>.self)) }
      for i in 0..<count {
        let j = i * 3
        let p = SIMD3<Float>(SIMD3(positions[j], positions[j + 1], positions[j + 2]))
        let n = SIMD3<Float>(SIMD3(normals[j], normals[j + 1], normals[j + 2]))
        vertex(buffer.contents(), i, item.o + p * item.u, n / 127, coords[i])
      }
      item.f.copyBytes(
        to: (buffer.contents() + count * 24).assumingMemoryBound(to: UInt8.self),
        count: item.f.count)
      for part in item.parts {
        guard part.first >= 0, part.count > 0, part.count % 3 == 0,
          part.first + part.count <= item.f.count / 2
        else { throw bad }
        parts.append(
          .init(
            color: part.texture, normal: nil, offset: count * 24 + part.first * 2, count: part.count
          ))
      }
    }
    for name in parts.flatMap({ [$0.color, $0.normal].compactMap { $0 } }) where images[name] == nil
    {
      let data: Data?
      if local != nil { data = design.files[name] }
      else if catalog[key]?.external == true {
        data = try Data(contentsOf: root.appendingPathComponent((catalog[key]?.directory ?? "Models") + "/" + name + ".image"))
      } else { data = try atlas().textures[name] }
      guard let data else { throw bad }
      guard let src = CGImageSourceCreateWithData(data as CFData, nil),
        let image = CGImageSourceCreateImageAtIndex(src, 0, nil),
        let context = CGContext(
          data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
          bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
        let bytes = context.data
      else { throw Problem("No se pudo leer la textura " + name + " de " + key) }
      context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
      let desc = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat: .rgba8Unorm, width: image.width, height: image.height, mipmapped: false)
      desc.usage = .shaderRead
      desc.storageMode = .shared
      let texture = try requireMetal(gpu.makeTexture(descriptor: desc))
      texture.replace(
        region: MTLRegionMake2D(0, 0, image.width, image.height), mipmapLevel: 0, withBytes: bytes,
        bytesPerRow: image.width * 4)
      withExtendedLifetime(context) {}
      images[name] = texture
    }
    let result = Geometry(vertices: buffer, parts: parts, indexed: local == nil)
    geometry[key] = result
    return result
  }

  static func model(_ object: Placed, _ base: [Double], _ ground: MetalGround, _ align: Bool) -> M {
    let x = Float(object.pos[0])
    let z = Float(object.pos[1])
    let y = ground.height(x, z) + Float(object.elevation)
    let angle = Float(object.rotation) * Float.pi / 180
    let c = cos(angle)
    let s = sin(angle)
    let normal = simd_normalize(
      SIMD3<Float>(
        ground.height(x - 0.5, z) - ground.height(x + 0.5, z), 1,
        ground.height(x, z - 0.5) - ground.height(x, z + 0.5)))
    let rotation = simd_quatf(from: SIMD3<Float>(0, 1, 0), to: normal)
    func column(_ i: Int) -> V {
      let a = Float(base[i])
      let b = Float(base[i + 1])
      let d = Float(base[i + 2])
      let p = SIMD3(c * a - s * d, b, s * a + c * d) * Float(object.scale)
      return V(align ? rotation.act(p) : p, 0)
    }
    return M(columns: (column(0), column(3), column(6), column(9) + V(x, y, z, 1)))
  }
  func instances(_ design: MetalDesign, _ ground: MetalGround) throws -> [Instance] {
    if previous.local != design.local || previous.files != design.files {
      for asset in previous.local {
        geometry[asset.id] = nil
        images[asset.id] = nil
        images["material/" + asset.id] = nil
      }
    }
    previous = design
    var result = [Instance]()
    for o in design.objects where o.enabled {
      let asset = catalog[o.asset]
      let parts =
        (design.composition[o.id] ?? asset?.parts)?.map { ($0.key, $0.matrix) } ?? [
          (o.asset, [1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0])
        ]
      var placed = o
      if let y=design.referenceY[o.id] {placed.elevation += Double(y - ground.height(o.pos))}
      for (key, base) in parts {
        try Task.checkCancellation()
        guard base.count == 12 else { throw Problem("Matriz local inválida") }
        let transform = Self.model(placed, base, ground, design.aligned.contains(o.id))
        guard abs(transform.determinant) > 1e-12 else {
          throw Problem("Matriz singular · " + o.name)
        }
        let layer: BuildersLayer = asset?.kind == "forest" ? .forest : .site
        result.append(
          Instance(id: o.id, layer: layer, mesh: try mesh(key, design), model: transform))
      }
    }
    return result
  }
}

extension MetalAssets {
  static func nativeTexture(_ gpu: MTLDevice, _ t: BuildersProfile.Texture, _ bytes: Data,
                            _ bad: Problem, ddsOrder: Bool = false) throws -> MTLTexture {
    guard t.format == "DXT5", (1...4096).contains(t.width), (1...4096).contains(t.height),
      t.levels == 1 || t.levels == Int(log2(Double(max(t.width, t.height)))) + 1
    else { throw bad }
    let d = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .bc3_rgba, width: t.width, height: t.height, mipmapped: t.levels > 1)
    d.storageMode = .shared
    d.usage = .shaderRead
    let tex = try requireMetal(gpu.makeTexture(descriptor: d))
    try bytes.withUnsafeBytes { buf in
      var offset = 0
      for i in 0..<t.levels {
        let level = ddsOrder ? i : t.levels-1-i
        let w = max(1, t.width >> level)
        let h = max(1, t.height >> level)
        let row = ((w + 3) / 4) * 16
        let size = row * ((h + 3) / 4)
        guard offset + size <= buf.count else { throw bad }
        tex.replace(
          region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: level,
          withBytes: buf.baseAddress! + offset, bytesPerRow: row)
        offset += size
      }
      guard offset == buf.count else { throw bad }
    }
    return tex
  }

  static func isNative(_ part: BuildersProfile.Part) -> Bool {
    part.normal == "landship/7d260823" || part.normal == "landship/92f18fb4"
  }

  // Perfil de Steam 1.6.1. Solo se crea el búfer de dibujo en memoria.
  private func nativePart(_ key: String, _ bad: Problem) throws -> Geometry {
    let first = key == "e6e18f50"
    let offset: UInt64 = first ? 222903634 : 223666158
    let size = first ? 734248 : 770236
    let length = first ? 1407784 : 1441574
    let expected = first
      ? "c84f3d1d6dc4676fc6136c4e21e4067256a463ed1a234f7cf81f8b78b7ba03f9"
      : "2920ea00f7876fdf8e9893d02f0d776f740daca25c13a5133b071042cde13cd6"
    let file = try FileHandle(forReadingFrom: EditorRuntime.app.appendingPathComponent("Contents/Resources/templates.dat"))
    defer { try? file.close() }
    try file.seek(toOffset: offset)
    guard let packed = try file.read(upToCount:size), packed.count == size,
          packed.starts(with:[31,139,8,0]) else { throw bad }
    var data = Data(count:length)
    // Los miembros gzip de Liquid pueden terminar sin pie. Comprobar tamaño y SHA íntegros.
    var stream = z_stream()
    guard inflateInit2_(&stream,31,ZLIB_VERSION,Int32(MemoryLayout<z_stream>.size)) == Z_OK else { throw bad }
    defer { inflateEnd(&stream) }
    let status = data.withUnsafeMutableBytes { dst in
      packed.withUnsafeBytes { src in
        stream.next_in = UnsafeMutablePointer(mutating:src.bindMemory(to:UInt8.self).baseAddress!)
        stream.avail_in = UInt32(size)
        stream.next_out = dst.bindMemory(to:UInt8.self).baseAddress!
        stream.avail_out = UInt32(length)
        return inflate(&stream,Z_SYNC_FLUSH)
      }
    }
    guard [Z_OK,Z_STREAM_END].contains(status), stream.total_out == length, SHA256.hash(data:data).map({String(format:"%02x",$0)}).joined() == expected
      else { throw bad }
    let count = first ? 33827 : 34609
    let triangles = first ? 31102 : 32277
    let start = 473 + count * 36 + 20
    let indices = count * 24
    let buffer = try requireMetal(gpu.makeBuffer(length:indices + triangles * 6))
    try data.withUnsafeBytes { (src: UnsafeRawBufferPointer) in
      let raw = src.baseAddress!
      let dst = buffer.contents()
      for i in 0..<count {
        let v = raw + 473 + i * 36
        (dst + i * 24).copyMemory(from: v, byteCount:20)
        (dst + i * 24 + 20).copyMemory(from:v + 32, byteCount:4)
      }
      for i in 0..<(triangles * 3) {
        guard Int(raw.loadUnaligned(fromByteOffset:start+i*2, as:UInt16.self)) < count else { throw bad }
      }
      (dst + indices).copyMemory(from:raw + start, byteCount:triangles * 6)
    }
    // Las cuatro cadenas BC3 ya existen en el almacén compartido de los mapas nevados.
    func bind(_ key: String, _ size: Int) throws -> String {
      let id = "landship/" + key
      if images[id] == nil {
        let bytes = try Data(contentsOf: root.appendingPathComponent("Terrain/Shared/" + key + ".bc"))
        let desc = BuildersProfile.Texture(width: size, height: size, levels: size == 1024 ? 11 : 12, format: "DXT5")
        images[id] = try Self.nativeTexture(gpu, desc, bytes, bad)
      }
      return id
    }
    let hull = first ? 31042 : triangles
    var parts = [BuildersProfile.Part(color: try bind("18555abd", 1024), normal: try bind("7d260823", 1024),
                                      offset: indices, count: hull * 3)]
    if first {
      parts.append(.init(color: try bind("7fe6498a", 2048), normal: try bind("92f18fb4", 2048),
                         offset: indices + hull * 6, count: (triangles - hull) * 3))
    }
    return Geometry(vertices: buffer, parts: parts, indexed: true)
  }
}
#endif
