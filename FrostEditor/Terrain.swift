import CoreGraphics
import CryptoKit
// Vista experimental local de los mapas de ciudad. El paquete no contiene las bibliotecas de Steam.
import Foundation
import ImageIO
import Metal
import simd

struct TerrainProfile: Decodable {
  let id, sha, initial: String
  let upper, detailBGRA: Bool
  let detailSize: Int
  var model, tiling, camera, sun, sky, advanced: [Float]
  var displacement, texel, normal, lux, skyLux: Float
  mutating func useCustomGround() {
    model = [12,0,0,0, 0,20,0,0, 0,0,12,0, camera[5],0,camera[6],1]
    displacement = 5
  }
}
struct TrialPrecipitation: Equatable {
  let rate, life: Float
  let velocity: SIMD3<Float>
  var variation: Float = 0
  var rainDepth: Float?
  static let dry = Self(rate: 0, life: 1, velocity: .zero)
}

struct TerrainViewpoint: Equatable {
  var turn: Float = 0, zoom: Float = 1, x: Float = 0, z: Float = 0
  var height: Float = 0
  var hour = "07"
  var channel = 0
  var climate = Climate()
  var trialPrecipitation: TrialPrecipitation?
  var layers = Set(BuildersLayer.allCases)
  var pitch: Float?
  var seconds: Float = 0, effectTime: Float = 0
  static let gulls = Self(turn: -46.77214, zoom: 2.5, x: 152, z: 42, height: 6, pitch: 0.32)
  static let overview = Self(turn: -46.77214, zoom: 0.056, x: 270, z: -110, pitch: 1)
  static let shore = Self(turn: 6, zoom: 0.75, x: 65, z: 24)
  static let coast = Self(turn: 45, zoom: 0.51, x: 130, z: 0)
  static let forest = Self(turn: 115, zoom: 0.61, x: -49, z: 43)
  static let valley = Self(zoom: 0.42, x: 14, z: 0)
  var baseAngle: Float = 46.77214, baseScale: Float = 7.91486, basePitch: Float = 0.8
  var opticalCenter: Float?
  mutating func calibrate(_ profile: TerrainProfile) {
    baseAngle = profile.camera[0]
    baseScale = profile.camera[1]
    basePitch = profile.camera[2]
  }
  var yaw: Float { (turn + baseAngle) * .pi / 180 }
  var tilt: Float { pitch ?? basePitch }
  var eyeOffset: SIMD3<Float> {
    let flat = sqrt(max(0, 1 - tilt * tilt))
    return SIMD3(sin(yaw) * flat, tilt, -cos(yaw) * flat) * (914 / baseScale / zoom)
  }
  mutating func pan(_ dx: Double, _ dy: Double, _ rise: Double = 0) {
    let speed: Float = 0.3 / zoom
    let across = Float(dx) * speed
    let along = Float(dy) * speed / max(0.45, abs(tilt))
    x -= across * cos(yaw) + along * sin(yaw)
    z += along * cos(yaw) - across * sin(yaw)
    height += Float(rise) * speed
  }
  mutating func look(_ dx: Double, _ dy: Double) {
    let before = eyeOffset
    turn -= Float(dx) * 0.22
    let degrees = asin(tilt) * 180 / Float.pi + Float(dy) * 0.22
    pitch = sin(min(90, max(-89, degrees)) * Float.pi / 180)
    let delta = before - eyeOffset
    x += delta.x
    height += delta.y
    z += delta.z
  }
  mutating func magnify(_ scale: Float) {
    zoom = max(0.04, min(32, zoom * scale))
  }
}
func requireMetal<T>(_ value: T?) throws -> T {
  guard let value else { throw Problem("Metal no pudo reservar los recursos de terreno.") }
  return value
}
// Los mapas de deshielo del juego se proyectan con las dos bases XZ de cada SnowQuad.
// El relieve del proyecto se conserva por separado para poder mover y deshacer sin acumular surcos.
#if !FROST_EDITOR_APP
struct SnowField {
  struct Profile: Decodable {
    struct Stamp: Decodable {
      let id, key: String
      let tile: Int
      let matrix: [CGFloat]
    }
    struct Weather: Decodable {
      let life, rate: Float
      let opacity: SIMD4<Float>
      let size, velocity: SIMD3<Float>
    }
    let stamps: [Stamp]
    let weather: Weather
  }
  struct Mask: Decodable { let side: Int; let v: Data }
  let profile: Profile
  let patches: [(String, CGAffineTransform, CGImage)]
  let source: MTLTexture
  init(_ folder: URL, _ ground: MetalGround, _ scene: BuildersScene, _ device: MTLDevice) throws {
    let decoder = JSONDecoder()
    profile = try decoder.decode(Profile.self, from: Data(contentsOf:folder.appendingPathComponent("snow.json")))
    let masks = try decoder.decode([String:Mask].self, from: Data(contentsOf:
      folder.deletingLastPathComponent().appendingPathComponent("Shared/masks.json")))
    var images = [String:CGImage]()
    var list = [(String,CGAffineTransform,CGImage)]()
    for stamp in profile.stamps where !scene.excluded.contains(stamp.id) {
      let v = stamp.matrix
      guard v.count == 6, let mask = masks[stamp.key], [64,512].contains(mask.side),
        mask.v.count == mask.side * mask.side, (0..<(mask.side/64)*(mask.side/64)).contains(stamp.tile)
      else { throw Problem("Máscara de nieve inválida.") }
      let key = stamp.key + String(stamp.tile)
      if images[key] == nil {
        let data = try requireMetal(CGDataProvider(data: mask.v as CFData))
        let image = try requireMetal(CGImage(width:mask.side,height:mask.side,bitsPerComponent:8,
          bitsPerPixel:8,bytesPerRow:mask.side,space:CGColorSpaceCreateDeviceGray(),
          bitmapInfo:[],provider:data,decode:nil,shouldInterpolate:true,intent:.defaultIntent))
        images[key] = try requireMetal(image.cropping(to:CGRect(x:stamp.tile%8*64,y:stamp.tile/8*64,width:64,height:64)))
      }
      list.append((stamp.id,CGAffineTransform(a:-v[0],b:-v[1],c:-v[2],d:-v[3],tx:v[4],ty:v[5]),images[key]!))
    }
    patches = list
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.r16Float,width:4096,height:4096,mipmapped:false)
    d.storageMode = .shared
    d.usage = .shaderRead
    source = try requireMetal(device.makeTexture(descriptor:d))
    ground.bytes.withUnsafeBytes {
      source.replace(region:MTLRegionMake2D(0,0,4096,4096),mipmapLevel:0,withBytes:$0.baseAddress!,bytesPerRow:8192)
    }
  }

  func mask(_ model:[Float], _ changes:BuildersChanges) throws -> MTLTexture {
    let n=2048
    let ctx=try requireMetal(CGContext(data:nil,width:n,height:n,bitsPerComponent:8,bytesPerRow:n,
      space:CGColorSpaceCreateDeviceGray(),bitmapInfo:0))
    ctx.translateBy(x:1024,y:1024)
    ctx.scaleBy(x:32 / CGFloat(model[0]),y: -32 / CGFloat(model[10]))
    ctx.translateBy(x: -CGFloat(model[12]),y: -CGFloat(model[14]))
    ctx.setBlendMode(.lighten)
    for (id,m,image) in patches where !changes.hidden.contains(id) {
      let delta=changes.shift(id)
      ctx.saveGState()
      ctx.translateBy(x:CGFloat(delta.x),y:CGFloat(delta.z))
      ctx.concatenate(m)
      ctx.draw(image,in:CGRect(x:-0.5,y:-0.5,width:1,height:1))
      ctx.restoreGState()
    }
    let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.r8Unorm,width:n,height:n,mipmapped:false)
    d.storageMode = .shared
    d.usage = .shaderRead
    let result=try requireMetal(source.device.makeTexture(descriptor:d))
    result.replace(region:MTLRegionMake2D(0,0,n,n),mipmapLevel:0,withBytes:ctx.data!,bytesPerRow:n)
    return result
  }
}

#endif
final class TerrainRenderer {
#if !FROST_EDITOR_APP
  static var steam: URL { EditorRuntime.app.appendingPathComponent("Contents/Resources/MetalCompiled") }
  let device: MTLDevice, queue: MTLCommandQueue, pipeline: MTLRenderPipelineState
  let upperPipeline: MTLRenderPipelineState?
  private var snowField: SnowField?
  private var snowEdits: BuildersChanges?
  let resolve, snowCover, locatePins, thaw: MTLComputePipelineState
  let depth: MTLDepthStencilState
  let indices: MTLBuffer
  let edge: Int
  let scene: BuildersScene?
  private(set) var ground: MetalGround?
  private(set) var selection: MetalSelection?
  let profile: TerrainProfile?
  let textures: [MTLTexture], samplers: [MTLSamplerState]
  typealias V = SIMD4<Float>
#endif
  // La máscara se rasteriza en el rectángulo afectado de la textura original.
  static func paint(
    _ bytes: inout Data, _ side: Int, _ profile: TerrainProfile, _ stroke: BrushStroke
  ) throws {
    if let field = stroke.field {
      return try stamp(&bytes,side,profile,stroke,field)
    }
    let factor = CGFloat(side) / (64 * CGFloat(profile.model[0]))
    let r = CGFloat(stroke.radius) * factor
    let path = CGMutablePath()
    let points = stroke.path.map {
      CGPoint(
        x: ($0[0] - Double(profile.model[12])) * factor + Double(side) / 2,
        y: ($0[1] - Double(profile.model[14])) * factor + Double(side) / 2)
    }
    guard let p = points.first else { return }
    path.addLines(between: points)
    let rect = path.boundingBoxOfPath.insetBy(dx: -r - 1, dy: -r - 1).integral.intersection(
      CGRect(x: 0, y: 0, width: side, height: side))
    if rect.isEmpty { return }
    let w = Int(rect.width)
    let h = Int(rect.height)
    let x = Int(rect.minX)
    let y = Int(rect.minY)
    guard
      let context = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0), let pixels = context.data
    else { throw Problem("No se pudo crear el pincel.") }
    // Core Graphics coloca y=0 abajo. La fila 0 de Metal corresponde al Z mínimo.
    context.translateBy(x: 0, y: CGFloat(h))
    context.scaleBy(x: 1, y: -1)
    context.translateBy(x: -rect.minX, y: -rect.minY)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.setLineWidth(r * 2)
    context.setStrokeColor(gray: 1, alpha: 1)
    context.setFillColor(gray: 1, alpha: 1)
    context.addPath(path)
    context.strokePath()
    context.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
    let mask = pixels.assumingMemoryBound(to: UInt8.self)
    let delta =
      Float(stroke.strength) * (stroke.tool == .lower ? -1 : 1)
      / (profile.model[5] * profile.displacement)
    try bytes.withUnsafeMutableBytes { raw in
      let data = raw.baseAddress!
      for j in 0..<h {
        if j % 64 == 0 { try Task.checkCancellation() }
        for i in 0..<w {
          let weight = mask[j * w + i]
          if weight == 0 { continue }
          let k = (y + j) * side + x + i
          if stroke.tool == .paint {
            if weight >= 128 {
              data.storeBytes(
                of: UInt32(stroke.material) * 0x0101_0101, toByteOffset: 4 * k, as: UInt32.self)
            }
          } else {
            let old = Float(data.loadUnaligned(fromByteOffset: 2 * k, as: Float16.self))
            data.storeBytes(
              of: Float16(min(1, max(-1, old + delta * Float(weight) / 255))), toByteOffset: 2 * k,
              as: Float16.self)
          }
        }
      }
      withExtendedLifetime(context) {}
    }
  }
#if !FROST_EDITOR_APP
  // Rebajar la nieve de calles y parcelas originales antes de aplicar los trazos del proyecto.
  // La simulación térmica del juego no está activa en el editor.
  static func clearSnow(_ bytes: inout Data, _ profile: TerrainProfile, _ net: StreetGrid) throws {
    let edge = 4096
    let scale = 64 / Double(profile.model[0])
    let context = try requireMetal(
      CGContext(
        data: nil, width: edge, height: edge, bitsPerComponent: 8,
        bytesPerRow: edge, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
    let pixels = try requireMetal(context.data).assumingMemoryBound(to: UInt8.self)
    context.translateBy(x: 2048, y: 2048)
    context.scaleBy(x: scale, y: -scale)
    context.translateBy(
      x: net.center[0] - Double(profile.model[12]), y: net.center[1] - Double(profile.model[14]))
    context.setLineCap(.round)
    let streets = CGMutablePath()
    let lots = CGMutablePath()
    func trace(_ path: CGMutablePath, _ inner: Int, _ outer: Int, _ start: Double, _ span: Double) {
      let a = start * Double.pi / 180
      let r = net.base + Double(inner) * net.step
      path.move(to: CGPoint(x: r * cos(a), y: r * sin(a)))
      if span > 0 {
        path.addArc(
          center: .zero, radius: r, startAngle: a, endAngle: a + span * .pi / 180, clockwise: false)
      } else {
        let end = net.base + Double(outer) * net.step
        path.addLine(to: CGPoint(x: end * cos(a), y: end * sin(a)))
      }
    }
    for line in net.roads { trace(streets, line.inner, line.outer, line.start, line.span) }
    for lot in net.occupied {
      for ring in lot.ring...lot.ring + lot.depth { trace(lots, ring, ring, lot.start, lot.span) }
    }
    for step in (0...4).reversed() {
      context.setStrokeColor(gray: 1 - CGFloat(step) * 0.20, alpha: 1)
      for (path, width) in [(streets, 2.45), (lots, net.step)] {
        context.setLineWidth(width + Double(step) * 0.85)
        context.addPath(path)
        context.strokePath()
      }
    }
    let factor = profile.displacement * profile.model[5]
    try bytes.withUnsafeMutableBytes { raw in
      let values = raw.bindMemory(to: Float16.self)
      for row in 0..<edge {
        if row % 128 == 0 { try Task.checkCancellation() }
        for i in row * edge..<(row + 1) * edge where pixels[i] != 0 {
          let y = Float(values[i]) * factor + profile.model[13]
          if y > 0 && y < 4 {
            values[i] = Float16(Float(values[i]) - y * Float(pixels[i]) / (255 * factor))
          }
        }
      }
      withExtendedLifetime(context) {}
    }
  }

  init(
    folder: URL?, level: Float = 0, root: URL = steam, strokes: [BrushStroke] = [],
    overrides: [String: Data] = [:], changes: BuildersChanges = .init(), loadScene: Bool = true
  ) throws {
    guard let gpu = MTLCreateSystemDefaultDevice() else {
      throw Problem("No se encontró una GPU Metal.")
    }
    device = gpu
    queue = try requireMetal(gpu.makeCommandQueue())
    func shader(_ file: String, _ hash: String, _ entry: String) throws -> MTLFunction {
      let bytes = try Data(contentsOf: root.appendingPathComponent("terrain/" + file + ".metallib"))
      guard SHA256.hash(data: bytes).map({ String(format: "%02x", $0) }).joined() == hash else {
        throw Problem("La biblioteca de Terrain no coincide con la versión 1.6.1.")
      }
      return try bytes.withUnsafeBytes {
        try requireMetal(gpu.makeLibrary(data: DispatchData(bytes: $0)).makeFunction(name: entry))
      }
    }
    let d = MTLRenderPipelineDescriptor()
    d.vertexFunction = try shader(
      "00013d04100000000000000000000000.vs_5_0",
      "d11c9a16f9f21ad3f78107c1621ac82d4e78b40058cd2f6633ef1b56ea57cd5a", "vertex_entry")
    d.fragmentFunction = try shader(
      "00013d26100000000000000000000000.ps_5_0",
      "db71df1981146010ef070f31866a5aff336396ef51ead891dbb82222834ac152", "pixel")
    let layout = MTLVertexDescriptor()
    layout.attributes[0].format = .float4
    layout.attributes[0].bufferIndex = 30
    layout.layouts[30].stride = 16
    layout.layouts[30].stepFunction = .perInstance
    d.vertexDescriptor = layout
    for i in 0..<4 { d.colorAttachments[i].pixelFormat = .rgba8Unorm }
    d.colorAttachments[4].pixelFormat = .r32Uint
    d.colorAttachments[4].writeMask = []
    d.depthAttachmentPixelFormat = .depth32Float
    pipeline = try gpu.makeRenderPipelineState(descriptor: d)
    if folder != nil {
      d.vertexFunction = try shader(
        "f0032e85900000000000000000000000.vs_5_0",
        "49c1b314fd0e46623fe1ca2d8d72f06b725f797f1a438fcd400e9a0a37bea102", "vertex_entry")
      d.fragmentFunction = try shader(
        "f003ae87900000000000000000000000.ps_5_0",
        "316684e9c061ab5940fdf4cea26c2d20664cfbfd513f46921c48e5b10b6abfca", "pixel")
      upperPipeline = try gpu.makeRenderPipelineState(descriptor: d)
    } else {
      upperPipeline = nil
    }
    let ds = MTLDepthStencilDescriptor()
    ds.isDepthWriteEnabled = true
    ds.depthCompareFunction = .less
    depth = try requireMetal(gpu.makeDepthStencilState(descriptor: ds))
    let lib = try gpu.makeLibrary(source: Self.lighting, options: nil)
    thaw = try gpu.makeComputePipelineState(function: requireMetal(lib.makeFunction(name:"thaw")))
    locatePins = try gpu.makeComputePipelineState(
      function: requireMetal(lib.makeFunction(name: "locatePins")))
    snowCover = try gpu.makeComputePipelineState(
      function: requireMetal(lib.makeFunction(name: "cover")))
    resolve = try gpu.makeComputePipelineState(
      function: requireMetal(lib.makeFunction(name: "shade")))
    // El índice de vértice define fila y columna. POSITION.xy es el origen de la tesela.
    let n = folder == nil ? 16 : 1024
    edge = n
    var ix = [UInt32]()
    ix.reserveCapacity((n - 1) * (n - 1) * 6)
    for y in 0..<(n - 1) {
      for x in 0..<(n - 1) {
        let a = UInt32(y * n + x)
        let b = a + UInt32(n)
        ix.append(a)
        ix.append(b)
        ix.append(a + 1)
        ix.append(a + 1)
        ix.append(b)
        ix.append(b + 1)
      }
    }
    indices = try requireMetal(gpu.makeBuffer(bytes: ix, length: ix.count * 4))
    let names = [
      "albedo", "pbr", "layers", "blend", "height", "detail", "upper", "weights", "softness",
    ]
    var inputs = [MTLTexture]()
    var states = [MTLSamplerState]()
    if let folder {
      var p = try JSONDecoder().decode(
        TerrainProfile.self, from: Data(contentsOf: folder.appendingPathComponent("terrain.json")))
      guard p.model.count == 16, p.tiling.count == 64, p.camera.count == 8, p.sky.count == 3,
        p.sun.count == 3, [2048, 4096].contains(p.detailSize), p.camera[1] > 0,
        p.id == "0d8ed6c5"
          ? folder.lastPathComponent == "Terrain" : p.id == folder.lastPathComponent,
        p.advanced.count == 8, gpu.supportsBCTextureCompression
      else { throw Problem("Perfil de terreno o GPU incompatible.") }
      if changes.customRoots != nil {
        guard p.id == "fb7bd11e" else { throw Problem("Perfil de terreno incompatible.") }
        p.useCustomGround()
      }
      profile = p
    } else {
      profile = nil
    }
    for i in 0..<(folder == nil ? 5 : names.count) {
      // Los terrenos nevados carecen de estrato vegetal. Compartir los índices ya pintados.
      if let profile, !profile.upper, i == 6 || i == 7 {
        inputs.append(inputs[i - 4])
        states.append(states[i - 4])
        continue
      }
      let indexed = i == 2 || i == 6
      let size =
        folder == nil
        ? 4 : [512, 512, 2048, 2048, 4096, profile?.detailSize ?? 4096, 2048, 2048, 64][i]
      let compressed =
        folder != nil && (i < 2 || i == 3 || (i == 5 && profile?.detailBGRA == false) || i == 7)
      let format: MTLPixelFormat =
        compressed
        ? .bc3_rgba : i == 4 ? .r16Float : (indexed || i == 5 || i == 8) ? .bgra8Unorm : .rgba8Unorm
      let desc = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat: format, width: size, height: size, mipmapped: false)
      desc.storageMode = .shared
      desc.usage = i == 4 ? [.shaderRead,.shaderWrite] : .shaderRead
      if i < 2 {
        desc.textureType = .type2DArray
        desc.arrayLength = 16
      }
      let tex = try requireMetal(gpu.makeTexture(descriptor: desc))
      let row = compressed ? size * 4 : size * (i == 4 ? 2 : 4)
      let stride = compressed ? size * size : size * row
      var bytes: Data
      if changes.customRoots != nil && (i == 2 || i == 3 || i == 4 || i == 5 || i == 8) {
        if let source = overrides[names[i]] {
          bytes = source
        } else if i == 5 {
          bytes = Data(count:stride)
          bytes.withUnsafeMutableBytes { raw in
            raw.bindMemory(to:UInt32.self).initialize(repeating:0x80ac8000)
          }
        } else {
          bytes = Data(count:stride)
        }
      } else if i == 8, let folder,
        !FileManager.default.fileExists(atPath: folder.appendingPathComponent("softness.bin").path)
      {
        bytes = Data(repeating: 0, count: stride)
      } else if let folder {
        bytes = try Data(
          contentsOf: folder.appendingPathComponent(names[i] + ".bin"),
          options: (i == 4 && profile?.upper == false) || (!strokes.isEmpty && (indexed || i == 4))
            ? [] : .mappedIfSafe)
      } else {
        let height = Float16(level).bitPattern.littleEndian
        let pixel: [[UInt8]] = [
          [84, 148, 65, 255], [128, 128, 64, 128], [0, 0, 0, 0], [0, 0, 0, 0],
          withUnsafeBytes(of: height) { Array($0) },
        ]
        bytes = Data(Array(repeating: pixel[i], count: size * size * desc.arrayLength).joined())
      }
      guard bytes.count == stride * desc.arrayLength, !indexed || bytes.allSatisfy({ $0 < 16 })
      else {
        throw Problem("Textura de terreno dañada.")
      }
      if let p = profile, indexed || i == 4 {
        if i == 4, changes.customRoots == nil, !p.upper, let folder {
          let url = folder.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Construction.json")
          let data = try JSONDecoder().decode(Construction.self, from: Data(contentsOf: url))
          let key = changes.variant.hasPrefix("Builders") ? "builders" : "normal"
          let net = try requireMetal(data.grids[p.id]?.nets[key])
          try Self.clearSnow(&bytes, p, net)
        }
        for b in strokes where !b.mask && (b.tool == .paint) == indexed {
          try Task.checkCancellation()
          try Self.paint(&bytes, size, p, b)
        }
      }
      if i == 4, let profile { ground = MetalGround(profile: profile, bytes: bytes) }
      bytes.withUnsafeBytes { data in
        for j in 0..<desc.arrayLength {
          tex.replace(
            region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0, slice: j,
            withBytes: data.baseAddress! + j * stride, bytesPerRow: row, bytesPerImage: stride)
        }
      }
      let sampler = MTLSamplerDescriptor()
      if i < 2 || i == 5 {
        sampler.sAddressMode = .repeat
        sampler.tAddressMode = .repeat
      }
      if !indexed {
        sampler.minFilter = .linear
        sampler.magFilter = .linear
      }
      if i < 2, folder != nil, (0..<16).contains(where: { overrides[String(16 * i + $0)] != nil }) {
        // Descomprimir las capas BC3 una sola vez. Las sustituciones viven en una matriz GPU privada del editor.
        let target = MTLTextureDescriptor.texture2DDescriptor(
          pixelFormat: .rgba8Unorm, width: 512, height: 512, mipmapped: false)
        target.textureType = .type2DArray
        target.arrayLength = 16
        target.storageMode = .shared
        target.usage = [.shaderRead, .shaderWrite]
        let output = try requireMetal(gpu.makeTexture(descriptor: target))
        let copy = try gpu.makeComputePipelineState(
          function: requireMetal(lib.makeFunction(name: "expandArray")))
        let command = try requireMetal(queue.makeCommandBuffer())
        let pass = try requireMetal(command.makeComputeCommandEncoder())
        pass.setComputePipelineState(copy)
        pass.setTexture(tex, index: 0)
        pass.setTexture(output, index: 1)
        pass.dispatchThreads(
          MTLSize(width: 512, height: 512, depth: 16),
          threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
        pass.endEncoding()
        command.commit()
        command.waitUntilCompleted()
        guard command.status == .completed else {
          throw Problem("Error al expandir las capas del terreno.")
        }
        for j in 0..<16 {
          guard let png = overrides[String(i * 16 + j)] else { continue }
          let source = try requireMetal(CGImageSourceCreateWithData(png as CFData, nil))
          let image = try requireMetal(CGImageSourceCreateImageAtIndex(source, 0, nil))
          let ctx = try requireMetal(
            CGContext(
              data: nil, width: 512, height: 512, bitsPerComponent: 8, bytesPerRow: 2048,
              space: CGColorSpaceCreateDeviceRGB(),
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
          ctx.draw(image, in: CGRect(x: 0, y: 0, width: 512, height: 512))
          let buf = try requireMetal(ctx.data).assumingMemoryBound(to: UInt8.self)
          for k in Swift.stride(from: 0, to: 1_048_576, by: 4)
          where buf[k + 3] > 0 && buf[k + 3] < 255 {
            for c in 0..<3 { buf[k + c] = UInt8(clamping: Int(buf[k + c]) * 255 / Int(buf[k + 3])) }
          }
          output.replace(
            region: MTLRegionMake2D(0, 0, 512, 512), mipmapLevel: 0, slice: j, withBytes: buf,
            bytesPerRow: 2048, bytesPerImage: 1_048_576)
          withExtendedLifetime(ctx) {}
        }
        inputs.append(output)
      } else {
        inputs.append(tex)
      }
      states.append(try requireMetal(gpu.makeSamplerState(descriptor: sampler)))
    }
    textures = inputs
    samplers = states
    let commandQueue = queue
    if loadScene, let folder, let profile {
      scene = try BuildersScene(
        gpu, folder.appendingPathComponent("Scene"), shaders: LiquidShaders(gpu: gpu, root: root),
        queue: commandQueue, changes: changes, terrain: profile)
    } else {
      scene = nil
    }
    if changes.customRoots == nil, let folder, let ground, let scene, scene.snow != nil {
      snowField = try SnowField(folder,ground,scene,gpu)
      try updateSnow(changes)
    }
  }

  func updateSnow(_ changes: BuildersChanges) throws {
    guard let field=snowField, let profile, !field.patches.isEmpty, snowEdits != changes else { return }
    let mask=try field.mask(profile.model,changes)
    let cb=try requireMetal(queue.makeCommandBuffer())
    let e=try requireMetal(cb.makeComputeCommandEncoder())
    e.setComputePipelineState(thaw)
    e.setTexture(field.source,index:0)
    e.setTexture(mask,index:1)
    e.setTexture(textures[4],index:2)
    var factor=SIMD2(profile.displacement*profile.model[5],profile.model[13])
    e.setBytes(&factor,length:8,index:0)
    e.dispatchThreads(MTLSize(width:4096,height:4096,depth:1),threadsPerThreadgroup:MTLSize(width:16,height:16,depth:1))
    e.endEncoding()
    cb.commit()
    cb.waitUntilCompleted()
    guard cb.status == .completed else {throw cb.error ?? Problem("Error de deshielo.")}
    var data=Data(count:4096*8192)
    data.withUnsafeMutableBytes {
      textures[4].getBytes($0.baseAddress!,bytesPerRow:8192,from:MTLRegionMake2D(0,0,4096,4096),mipmapLevel:0)
    }
    ground=MetalGround(profile:profile,bytes:data)
    scene?.invalidate()
    snowEdits=changes
  }

  // Composición propia sobre las cuatro salidas del fragmento original.
  static let lighting = """
    #include <metal_stdlib>
    using namespace metal;
    // Elegir el centro de una franja visible de cada malla. El pivote de una veta puede
    // quedar a decenas de metros de la roca. El índice ocupa 22 bits hasta 2560 × 1440.
    kernel void locatePins(texture2d<uint,access::read> ids [[texture(0)]],
        device atomic_uint *pins [[buffer(0)]], uint row [[thread_position_in_grid]]) {
      uint width=ids.get_width(), first=0, last=0;
      for(uint x=0;x<=width;++x) {
        uint id=x<width ? ids.read(uint2(x,row)).r : 0;
        if(last!=id) {
          if(last) {
            uint pixel=row*width+(first+x)/2;
            uint score=(min(x-first,1023u)<<22)|pixel;
            atomic_fetch_max_explicit(pins+last-1,score,memory_order_relaxed);
          }
          first=x;
          last=id;
        }
      }
    }
    kernel void thaw(texture2d<float,access::read> src, texture2d<float> mask,
        texture2d<float,access::write> dst, constant float2 &factor [[buffer(0)]],
        uint2 p [[thread_position_in_grid]]) {
      constexpr sampler linearUV(filter::linear,address::clamp_to_edge);
      float a=src.read(p).r;
      float y=a*factor.x+factor.y;
      float melt=smoothstep(.01,.60,mask.sample(linearUV,(float2(p)+.5)/4096.,level(0)).r);
      a-=clamp(y-.045,0.,2.5)*melt*(1.-smoothstep(3.,4.,y))/factor.x;
      dst.write(float4(a),p);
    }
    kernel void expandArray(texture2d_array<float,access::read> src, texture2d_array<float,access::write> dst,
        uint3 p [[thread_position_in_grid]]) {
        dst.write(src.read(p.xy,p.z),p.xy,p.z);
    }
    // La nieve sigue las ondulaciones del mapa de alturas, sin heredar la rugosidad de la roca.
    kernel void cover(texture2d<float,access::read_write> base [[texture(0)]],
        texture2d<float,access::read_write> normal [[texture(1)]],depth2d<float,access::read> depth [[texture(2)]],
        texture2d<uint,access::read> ids [[texture(3)]],texture2d<float> snow [[texture(4)]],
        texture2d<float> height [[texture(5)]],texture2d<float,access::read_write> material [[texture(6)]],
        constant float4x4 &inverse [[buffer(0)]],constant float4 &center [[buffer(1)]],
        constant float4 &mapping [[buffer(2)]],uint2 p [[thread_position_in_grid]]) {
      float4 a=base.read(p);
      if(a.w==0) return;
      float2 uv=(float2(p)+.5)/float2(base.get_width(),base.get_height());
      float4 w=inverse*float4(uv*float2(2,-2)+float2(-1,1),depth.read(p),1);
      float3 world=w.xyz/w.w;
      constexpr sampler repeatUV(filter::linear,mip_filter::linear,address::repeat);
      constexpr sampler linearUV(filter::linear,address::clamp_to_edge);
      float lod=clamp(log2(.035/max(abs(w.w),.0001)),0.,6.);
      float2 st=world.xz*.045;
      float grain=snow.sample(repeatUV,st,level(lod)).r-.5;
      float drift=snow.sample(repeatUV,st.yx*float2(.21,.76)+.37,level(lod)).r-.5;
      float4 b=normal.read(p);
      float3 n=normalize(b.xyz*2.-1.);
      bool ground=ids.read(p).r==0;
      float deposit;
      if(ground) {
        float2 t=(world.xz-mapping.xy)/mapping.z+.5;
        float2 step=float2(.34/mapping.z,0.);
        float dx=height.sample(linearUV,t-step,level(0)).r-height.sample(linearUV,t+step,level(0)).r;
        float dz=height.sample(linearUV,t-step.yx,level(0)).r-height.sample(linearUV,t+step.yx,level(0)).r;
        float3 ridge=normalize(float3(dx*mapping.w,.68,dz*mapping.w));
        float pack=smoothstep(.04,.65,world.y-center.w+grain*.14);
        deposit=smoothstep(.36,.86,ridge.y)*pack;
        deposit*=smoothstep(11.,14.,distance(world.xz,center.xy)+drift*2.);
        float3 wave=normalize(float3(ridge.x*2.35+grain*.065,ridge.y,ridge.z*2.35+drift*.07));
        n=normalize(mix(n,wave,.98*deposit));
        normal.write(float4(.5*n+.5,1.-deposit),p);
        float4 m=material.read(p);
        m.xy=mix(m.xy,float2(.025,.80+grain*.07),deposit);
        material.write(m,p);
        a.rgb*=mix(.72,1.,pack);
      } else {
        deposit=.48*smoothstep(.51,.98,n.y+grain*.22+drift*.11);
      }
      float3 frost=clamp(float3(.82,.88,.92)+grain*.115+drift*.12+center.z*.035,0.,1.);
      base.write(float4(mix(a.rgb,frost,deposit),a.a),p);
    }
    kernel void shade(texture2d<float,access::read> color, texture2d<float,access::read> normal,
        texture2d<float,access::read> material, texture2d<float,access::write> result,
        depth2d<float,access::read> depth [[texture(4)]], texture2d<float> hdr [[texture(5)]],
        texture2d<uint,access::read> ids [[texture(6)]],constant float4 *light [[buffer(0)]], constant float4x4 &inverse [[buffer(1)]],
        constant float4 *points [[buffer(3)]], uint2 p [[thread_position_in_grid]]) {
        if(p.x>=result.get_width() || p.y>=result.get_height()) return;
        float4 a=color.read(p), b=normal.read(p), m=material.read(p);
        float3 n=normalize(b.rgb*2-1);
        float3 l=normalize(light[3].xyz);
        float diffuse=saturate(dot(n,l));
        float gloss=pow(saturate(dot(n,normalize(l+light[2].xyz))),mix(40.f,5.f,m.y));
        float3 rgb=a.rgb*(light[1].rgb+light[0].rgb*(diffuse+.10))+
                   light[0].rgb*gloss*(.025+.15*m.x);
        int mode=int(light[0].w);
        if(light[2].w>0 && mode==0 && a.w>0) {
          float2 uv=(float2(p)+.5)/float2(result.get_width(),result.get_height());
          float4 world=inverse*float4(uv*float2(2,-2)+float2(-1,1),depth.read(p),1);
          world/=world.w;
          float3 radiance=max(float3(0),hdr.read(p).rgb)*light[8].w;
          rgb=sqrt(radiance/(1.+radiance));
          float range=distance(light[6].xyz,world.xyz);
          // Oclusión de contacto en pantalla a dos escalas.
          float occlusion=0.;
          for(int j=0;j<12;++j){
            float r=(j<6?2.5:8.5);
            float2 sampleUV=uv+r*float2(cos(j*2.4),sin(j*2.4))/float2(result.get_width(),result.get_height());
            uint2 index=uint2(saturate(sampleUV)*float2(result.get_width()-1,result.get_height()-1)+.5);
            float4 other=inverse*float4(sampleUV*float2(2,-2)+float2(-1,1),depth.read(index),1);
            float3 delta=other.xyz/other.w-world.xyz;
            occlusion+=saturate(dot(n,delta)/(length(delta)+.01)-.10)/(1.+dot(delta,delta)*.18);
          }
          rgb*=1.-min(.46,occlusion*light[5].z*.55);
          float3 ray=normalize(world.xyz-light[6].xyz);
          float halo=0.;
          for(int i=0;i<int(light[5].w);++i){
            float4 pos=points[i*2], tint=points[i*2+1];
            float3 v=pos.xyz-world.xyz;
            float r2=dot(v,v);
            if(tint.y<.8 && r2<3600.){
              float along=dot(v,ray);
              float3 lateral=v-along*ray;
              float radius=dot(lateral,lateral);
              float glow=1.6/(1.+radius*55.)+.32/(1.+radius*2.7);
              if(light[10].w>0.) glow=glow*(.42+.86*light[11].x)+light[11].x*.17/(1.+radius*.16);
              // La intensidad del atlas y el brillo visible del emisor tienen escalas distintas.
              glow*=tint.w>100 ? .14 : tint.w>1 ? .88 : .84;
              halo+=glow*smoothstep(-1.5,0.,-along);
            }
          }
          if(light[10].w>0.) halo=halo/(1.+halo*1.95);
          rgb+=mix(float3(1.,.42,.16),float3(1.,.54,.34),light[11].x)*halo;
          float travel=max(0.,range-light[7].w);
          float haze=min(light[9].w,1.-exp(-light[4].w*travel))*light[5].y;
          float basin=1.-smoothstep(light[7].x*.55,0.,world.y);
          float groundFog=saturate((light[7].y-world.y)/(light[7].y-light[7].x));
          float3 glow=0.;
          constexpr sampler blur(filter::linear,address::clamp_to_edge);
          for(int j=0;j<12;++j){
            float2 offset=float2(cos(j*2.4),sin(j*2.4))*sqrt(float(j)+1)*.003;
            float3 tap=hdr.sample(blur,uv+offset,level(0)).rgb*light[8].w;
            glow+=min(float3(1.),max(tap-.04,0.));
          }
          rgb+=glow*light[9].rgb*(light[8].z/12.);
          float warmth=smoothstep(.05,.24,rgb.r-rgb.g);
          rgb*=mix(float3(.91,1.03,1.31),float3(1.16,.94,.83),warmth);
          float luma=dot(rgb,float3(.2126,.7152,.0722));
          rgb=mix(float3(luma),rgb,mix(light[8].y,1.,warmth));
          rgb=pow(max(rgb,float3(0)),float3(1.+.25*(light[8].x-1.)));
          float2 centered=(uv-.5)*float2(1.15,1.);
          float edge=smoothstep(.33,.79,length(centered));
          float3 air=light[4].rgb*float3(.17,.31,.50);
          if(light[10].w>0.) {
            float night=light[11].x;
            float overcast=light[11].y;
            float snow=light[12].y>0. && ids.read(p).r==0 ? 1.-b.a : 0.;
            float sunlit=smoothstep(.38,.75,luma);
            float3 sky=mix(float3(.97,1.08,1.13),float3(1.23,1.13,.97),sunlit);
            float3 day=rgb*sky+float3(.026,.043,.063)*(1.-sunlit);
            day+=float3(.10,.09,.08)*smoothstep(.10,.56,luma)*(1.-sunlit);
            // La luz difusa del cielo también modela las dunas que quedan en sombra.
            float tilt=clamp(dot(n,l)-l.y,-.50,.50);
            float3 shade=mix(float3(.26,.37,.515),float3(.415,.51,.58),overcast);
            float3 white=float3(.80,.845,.87);
            float3 powder=mix(shade,white,sunlit)+tilt*mix(.31,.53,sunlit);
            powder+=clamp(luma-mix(.35,.91,sunlit),-.25,.25)*.21;
            powder+=clamp(a.r-.83,-.18,.18)*.46;
            day=mix(day*float3(.94,.93,.91),powder,.90*snow*(1.-warmth));
            day+=light[12].x*float3(.045,.018,.002)*(1.-sunlit);
            float3 moonlight=rgb*mix(float3(.87,.86,.94),float3(1.46,1.20,1.14),warmth);
            rgb=mix(day,moonlight,night);
            float3 mist=light[4].rgb*mix(float3(.72,.74,.75),float3(.18,.28,.40),night);
            float veil=haze+.11*groundFog+.12*basin*light[7].z;
            float2 wind=world.xz*.054+light[11].z*float2(.21,.045);
            float billows=.5+.24*sin(wind.x+sin(1.8*wind.y))+.23*cos(wind.y-.66*wind.x);
            veil+=light[11].w*(.05+overcast*.26)*billows*(.6+.4*groundFog);
            veil+=light[12].x*(1.-sunlit)*.23*(.6+billows);
            veil+=overcast*(.16+.08*smoothstep(70.,170.,range));
            rgb=mix(rgb,mist,min(.61,veil)*(1.-warmth*.72));
            rgb*=1.-.72*edge;
            // Pérdida de luz en la periferia del objetivo de las cámaras de campaña.
            rgb*=1.-.16*smoothstep(.5,.71,length(centered));
            if(light[11].w>0.) {
              float dust=smoothstep(.22,.58,edge)*billows*smoothstep(22.,130.,range);
              rgb=mix(rgb,mist,dust*(.09+.13*overcast));
            }
          } else {
            rgb=mix(rgb,air,min(.64,haze*1.94+.31*groundFog));
            rgb=mix(rgb,light[4].rgb*float3(.34,.43,.48),basin*light[7].z);
            float breeze=sin(world.x*.055+light[11].z*.14+sin(world.z*.11));
            float low=light[11].w*(.03+.02*breeze)*smoothstep(42.,130.,range);
            rgb=mix(rgb,float3(.27,.35,.40),low);
            rgb*=float3(.95,.965,.98)*(1.-.56*edge);
          }
        }
        rgb=mix(rgb,float3(.72,.80,.85),light[3].w*(1.-.7*float(p.y)/result.get_height()));
        if(mode==1)rgb=a.rgb;
        if(mode==2)rgb=b.rgb;
        if(mode==3)rgb=m.rgb;
        if(a.w==0)rgb=float3(.054,.09,.13);
        result.write(float4(rgb,1),p);
    }
    """
  func render(_ view: TerrainViewpoint, width w: Int = 1512, height h: Int = 982) throws -> Data {
    let layers = scene == nil ? Set<BuildersLayer>() : view.layers
    let pass = MTLRenderPassDescriptor()
    func target(_ format: MTLPixelFormat, _ usage: MTLTextureUsage) throws -> MTLTexture {
      let d = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat: format, width: w, height: h, mipmapped: false)
      d.usage = usage
      d.storageMode =
        format == .r32Uint || usage == [.renderTarget, .shaderWrite] ? .shared : .private
      return try requireMetal(device.makeTexture(descriptor: d))
    }
    for i in 0..<4 {
      let a = pass.colorAttachments[i]!
      a.texture = try target(
        .rgba8Unorm,
        i != 2 ? [.renderTarget, .shaderRead, .shaderWrite] : [.renderTarget, .shaderRead])
      a.clearColor = MTLClearColorMake(0, 0, 0, 0)
      a.loadAction = .clear
      a.storeAction = .store
    }
    let picks = try target(.r32Uint, [.renderTarget, .shaderRead])
    pass.colorAttachments[4].texture = picks
    pass.colorAttachments[4].loadAction = .clear
    pass.colorAttachments[4].storeAction = .store
    pass.colorAttachments[4].clearColor = MTLClearColorMake(0, 0, 0, 0)
    pass.depthAttachment.texture = try target(.depth32Float, [.renderTarget, .shaderRead])
    pass.depthAttachment.storeAction = .store
    pass.depthAttachment.loadAction = .clear
    pass.depthAttachment.clearDepth = 1
    let result = try target(.rgba8Unorm, [.renderTarget, .shaderWrite])
    let cb = try requireMetal(queue.makeCommandBuffer())
    // Un error antes del commit también descarta las pasadas pendientes de reutilización.
    defer { if cb.status != .completed { scene?.invalidate() } }
    let p = profile
    let projection = MetalProjection(view, p, size: CGSize(width: w, height: h))
    let vp = projection.vp
    let right = projection.right
    let up = projection.up
    let forward = projection.forward
    let eye = -forward
    let identity = matrix_identity_float4x4
    let model =
      p.map { q in q.model.withUnsafeBytes { $0.loadUnaligned(as: simd_float4x4.self) } }
      ?? identity
    try scene?.illuminate(view.hour, queue)
    let winter = scene?.snow != nil
    let night: Float = !winter ? 0 : view.hour == "00" ? 1 : view.hour == "04" ? 0.62 : 0
    let overcast: Float = p?.id == "5c086a66" ? 1 : 0
    let azimuth = (Float(view.climate.sun) + (winter ? 2 + 11 * overcast : 0) + (scene?.sunOffset ?? 0)) * Float.pi / 180
    let orbit = scene?.atmosphere[5] ?? V(35, 220, 50, 0)
    let elevation = max(winter ? 0.13 : 0, abs(sin(orbit.x * .pi / 180) * sin(orbit.z * .pi / 180)))
    let horizontal = sqrt(max(0, 1 - elevation * elevation))
    let direction = V(
      horizontal * cos(azimuth), elevation, -horizontal * sin(azimuth), Float(view.climate.fog))
    let illuminated = view.channel == 0 && !layers.isEmpty
    let shadows = illuminated ? try scene?.shadowMap(cb, self, model, direction, layers) ?? [] : []
    let cameraWorld = projection.cameraWorld
    let liquidFrame = LiquidFrame(
      vp: vp, inverseView: simd_float4x4(columns: (right, up, forward, cameraWorld)), width: w,
      height: h)
    let e = try requireMetal(cb.makeRenderCommandEncoder(descriptor: pass))
    let upper = layers.contains(.vegetation)
    e.setRenderPipelineState(upper ? upperPipeline ?? pipeline : pipeline)
    e.setDepthStencilState(depth)
    let inv = model.inverse.transpose
    var global = [V](repeating: .zero, count: 36)
    var obj = [V](repeating: .zero, count: 12)
    var frame = [V](repeating: .zero, count: 50)
    var material = [V](repeating: .zero, count: 28)
    for i in 0..<4 {
      global[i] = vp[i]
      obj[i] = model[i]
      obj[i + 4] = inv[i]
      frame[i] = identity[i]
    }
    let height = p?.displacement ?? 32
    obj[10] = V(64, 1, 64, 1 / 4096)
    obj[11] = V(height, Float(edge), 1 / Float(edge), 1)
    material[0] = V(height, 1 / (p?.texel ?? 2048), p?.normal ?? 0.09, 0)
    for i in 0..<64 { material[1 + i / 4][i % 4] = p?.tiling[i] ?? 1 }
    material[17] = V(0.14, 0.86, 0.59, 0)
    material[22] = V(1, 1, 0, 0)
    if let a = p?.advanced, upper {
      material[18] = V(0, 0.055, a[3], a[4])
      material[19] = V(a[0], a[1], a[2], 0)
      material[20] = V(1, -1, a[7], 0)
      material[21] = V(0, 0, 0, 1)
      material[23] = V(1, -2, 1, 1)
      material[24] = V(0, 0, 1, 0)
      material[25] = V(1, 0, 0, 0)
      material[26] = V(a[5], a[6], 0, 0)
      material[27] = V(100, 100, 1, 0)
      // No hay profundidad previa de Liquid. Desactivar su mezcla suave de intersecciones.
      frame[12] = V(0.2, 1, 0, 0)
    }
    func bind(_ v: [V], _ slot: Int, _ vertex: Bool) {
      v.withUnsafeBytes {
        if vertex {
          e.setVertexBytes($0.baseAddress!, length: $0.count, index: slot)
        } else {
          e.setFragmentBytes($0.baseAddress!, length: $0.count, index: slot)
        }
      }
    }
    bind(global, 0, true)
    bind(obj, 1, true)
    bind([V(-32, -32, 0, 0)], 30, true)
    bind(frame, 0, false)
    bind((0..<4).map { inv[$0] }, 1, false)
    bind(material, 2, false)
    e.setVertexTexture(textures[4], index: 0)
    e.setVertexSamplerState(samplers[4], index: 0)
    for i in 0..<5 {
      e.setFragmentTexture(textures[i], index: i)
      e.setFragmentSamplerState(samplers[i], index: i)
    }
    if upper {
      for (slot, i) in [(5, 5), (8, 6), (9, 7), (10, 4), (11, 8)] {
        e.setFragmentTexture(textures[i], index: slot)
        e.setFragmentSamplerState(samplers[i], index: slot)
      }
    }
    e.drawIndexedPrimitives(
      type: .triangle, indexCount: indices.length / 4, indexType: .uint32, indexBuffer: indices,
      indexBufferOffset: 0)
    scene?.encode(e, vp, layers, view.effectTime)
    e.endEncoding()
    // El agua reutiliza el pase de color. Su limpieza no debe borrar el mapa de selección.
    pass.colorAttachments[4].texture = nil
    try scene?.details(cb, pass, vp, layers)
    if let scene, layers.contains(.sea) {
      try scene.water?.encode(cb, pass, liquidFrame, depth, view.seconds)
    }
    if illuminated, upper, let snow = scene?.snow, let p {
      let cover = try requireMetal(cb.makeComputeCommandEncoder())
      cover.setComputePipelineState(snowCover)
      cover.setTexture(pass.colorAttachments[0].texture, index: 0)
      cover.setTexture(pass.colorAttachments[1].texture, index: 1)
      cover.setTexture(pass.depthAttachment.texture, index: 2)
      cover.setTexture(picks, index: 3)
      cover.setTexture(snow, index: 4)
      var inverse = vp.inverse
      cover.setTexture(textures[4], index: 5)
      cover.setTexture(pass.colorAttachments[3].texture, index: 6)
      var mapping = V(p.model[12],p.model[14],p.model[0]*64,p.model[5]*p.displacement)
      cover.setBytes(&mapping,length:16,index:2)
      var center = V(p.camera[5], p.camera[6], Float(view.climate.snow), p.model[13])
      cover.setBytes(&inverse, length: 64, index: 0)
      cover.setBytes(&center, length: 16, index: 1)
      cover.dispatchThreads(
        MTLSize(width: w, height: h, depth: 1),
        threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
      cover.endEncoding()
    }
    var local = layers.contains(.site) ? scene?.lights ?? [] : []
    if scene?.snow != nil && view.hour == "00" {
      for i in stride(from: 1, to: local.count, by: 2) where local[i].x > local[i].z {
        local[i].w *= 4
      }
    }
    var hdr = pass.colorAttachments[0].texture!
    if let scene, illuminated {
      hdr = try scene.lighting.encode(
        cb, pass, liquidFrame, shadows, scene.shadow, direction,
        layers.contains(.shadows) ? scene.atmosphere[1].x : 0, local)
    }
    let output = illuminated ? try liquidTexture(device, w, h, .rgba8Unorm) : result
    let compute = try requireMetal(cb.makeComputeCommandEncoder())
    compute.setComputePipelineState(resolve)
    for (slot, i) in [0, 1, 3].enumerated() {
      compute.setTexture(pass.colorAttachments[i].texture, index: slot)
    }
    compute.setTexture(output, index: 3)
    func rgb(_ a: [Float]?, _ gain: Float) -> V {
      let v = a ?? [255, 255, 255]
      return V(v[0], v[1], v[2], 0) * (gain / 255)
    }
    var sun = rgb(p?.sun, sqrt((p?.lux ?? 25000) / 17000))
    sun.w = Float(view.channel)
    let ambient = rgb(p?.sky, sqrt((p?.skyLux ?? 2800) / 17000)) + V(repeating: 0.34)
    var invVP = vp.inverse
    compute.setBytes(&invVP, length: 64, index: 1)
    compute.setTexture(pass.depthAttachment.texture, index: 4)
    compute.setTexture(hdr, index: 5)
    compute.setTexture(picks, index: 6)
    try (local.isEmpty ? [V.zero] : local).withUnsafeBytes {
      if $0.count > 4096 {
        let buffer = try requireMetal(device.makeBuffer(bytes: $0.baseAddress!, length: $0.count))
        compute.setBuffer(buffer, offset: 0, index: 3)
      } else {
        compute.setBytes($0.baseAddress!, length: $0.count, index: 3)
      }
    }
    var observer = eye
    observer.w = layers.isEmpty ? 0 : layers.contains(.shadows) ? 2 : 1
    var atmosphere = scene?.atmosphere ?? [.zero, .zero]
    // Al alejar la cámara de edición, conservar la visibilidad de la escena completa.
    atmosphere[0].w *= min(1, max(0, view.zoom * 2))
    if scene?.snow != nil {
      atmosphere[3].w *= view.hour == "00" ? 3.9 : 1.17
      atmosphere[0].w *= min(0.62, 1.8 * view.zoom / view.baseScale * 2)
      if view.hour == "00" { atmosphere[0].w *= 0.25 }
      atmosphere[3].y *= 0.70
    }
    atmosphere[1].w = Float(local.count / 2)
    atmosphere.insert(cameraWorld, at: 2)
    if scene?.snow != nil { atmosphere[6].w = 1 }
    atmosphere.append(V(night,overcast,view.effectTime,layers.contains(.mist) ? 1 : 0))
    atmosphere.append(V(p?.id == "06a7bdeb" ? 1 : 0,upper ? 1 : 0,0,0))
    ([sun, ambient, observer, direction] + atmosphere).withUnsafeBytes {
      compute.setBytes($0.baseAddress!, length: $0.count, index: 0)
    }
    compute.dispatchThreads(
      MTLSize(width: w, height: h, depth: 1),
      threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
    compute.endEncoding()
    if illuminated, let scene {
      try scene.effects.draw(
        cb, output, pass.depthAttachment.texture!, vp, right, up, layers, view.effectTime,
        scene.snowfall, snowField?.profile.weather,
        V((p?.camera[5] ?? 0)+view.x,view.height,(p?.camera[6] ?? 0)+view.z,0), projection, view)
      try scene.lighting.antialias(cb, output, result)
    }
    let ids = scene?.roots ?? []
    var pins: MTLBuffer?
    if !ids.isEmpty && w*h <= (1 << 22) {
      let buffer = try requireMetal(device.makeBuffer(length: ids.count * 4, options: .storageModeShared))
      memset(buffer.contents(), 0, buffer.length)
      let locate = try requireMetal(cb.makeComputeCommandEncoder())
      locate.setComputePipelineState(locatePins)
      locate.setBuffer(buffer, offset: 0, index: 0)
      locate.setTexture(picks, index: 0)
      locate.dispatchThreads(MTLSize(width:h,height:1,depth:1),
        threadsPerThreadgroup: MTLSize(width:32,height:1,depth:1))
      locate.endEncoding()
      pins = buffer
    }
    cb.commit()
    cb.waitUntilCompleted()
    guard cb.status == .completed else {
      throw cb.error ?? Problem("Error de renderizado de Terrain.")
    }
    var scores = [String:UInt32]()
    if let pins {
      let values = pins.contents().assumingMemoryBound(to: UInt32.self)
      for (i,id) in ids.enumerated() where values[i] != 0 {
        scores[id] = max(scores[id] ?? 0, values[i])
      }
    }
    selection = MetalSelection(camera: projection, ids: ids, texture: picks, scores: scores)
    var bytes = Data(count: w * h * 4)
    bytes.withUnsafeMutableBytes {
      result.getBytes(
        $0.baseAddress!, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
    }
    return bytes
  }
#endif
}
