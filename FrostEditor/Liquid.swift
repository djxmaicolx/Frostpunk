import CryptoKit
import Foundation
import Metal
import simd

// Variantes locales de macOS 1.6.1. La app solo contiene las huellas y los contratos de entrada.
struct LiquidShaders {
  let gpu: MTLDevice
  let root: URL
  private static let variants: [String: (String, String)] = [
    "postprocess/fxaa/fxaa.vs": (
      "4", "3da4174e2353820612fa21bf4afa3787ada08f1161893dd412688acc2fdd49fa"
    ),
    "postprocess/fxaa/fxaa.ps": (
      "6", "ffd04372cb65d4b5dce4eb1fa383148752cebbc9106054e030b76f98e62dcb24"
    ),
    "light.vs": ("", "49a974f913e3c3a304cae4b8b8914d0a585f07d1299860d63d89b020ba5cd029"),
    "light.ps": ("6", "e37f1d4fe9ae9d4d98dbf1b5526f72e31a9876cfe23bbba7888a18d13ff59d61"),
    "terrainshadowmap.vs": (
      "1", "2dd6597c58d5a74636c55b7ccc0b05a884a91b24906d43e5bb2b30442b0466b1"
    ),
    "terrainshadowmap.ps": (
      "1", "11e6c90e68259dfb32e5bc5c54ed84dbab1669317f34edeefb2c0508238e1acc"
    ),
    "lightfinalcomponents.vs": (
      "", "b76908b9c11e681cc0b9897da53751dbaa7cc352cb12d328798aa8b51301f4b7"
    ),
    "lightfinalcomponents.ps": (
      "81", "e9c1d4f6a35f8362c55d441b7856b57fb0e960e4ae7d5bc70d703bfbf8555755"
    ),
    "lighting/dfglut.vs": ("", "eb32f6f855a32dfa0066f2403378fb9da38e5cde5d6e0cb061f33e989f4782e2"),
    "lighting/dfglut.ps": ("", "0f50d166e05d2236f71038ff0d4bcfe64b9db47d02d7e47d670559c0e4446c00"),
    "water.vs": ("117", "afde118700d4c0a94f76d19f27bda5ea19475a24e52eb92180864e0be9edf5dc"),
    "water.ps": ("117", "79ac681f74a6c66dbb676af61cee3962e82705145641023cb761385464835c30"),
    "watersimulationupdatedisplacement.vs": (
      "", "ee826b32afbe577b6b9a1afa99d73d4506017be94b167c45620e5ce383898838"
    ),
    "watersimulationupdatedisplacement.ps": (
      "", "b6775ca3b427882df743789b523eef7a32d594c18d0f78223928a99fcc8b3106"
    ),
    "watersimulationgenerategradientfolding.vs": (
      "", "ee826b32afbe577b6b9a1afa99d73d4506017be94b167c45620e5ce383898838"
    ),
    "watersimulationgenerategradientfolding.ps": (
      "", "c13b0d552d1fc32ce794ea2218010970c6bffaa20fb944566f42ace3bc7845b0"
    ),
    "watersimulatorupdatespectrum.cs": (
      "", "d0ad4379ad59ed416388500eebbea79424e82497b66b6e070675e883d28962c2"
    ),
    "watersimulationinversefft.cs": (
      "", "eb5d4f21b2db122eb729b9f1dcdcc02ff33629e278117f17fcba898bcf9c6727"
    ),
    "watersimulationinversefft2.cs": (
      "", "8c3b09735798c30a2cfbe07a63ef0f46606587895d73846a307456c96d36bf0a"
    ),
  ]
  func function(_ family: String, _ stage: String) throws -> MTLFunction {
    let key = family + "." + stage
    guard let (prefix, digest) = Self.variants[key] else {
      throw Problem("Variante desconocida de " + key)
    }
    let file =
      prefix.padding(toLength: 32, withPad: "0", startingAt: 0) + "." + stage + "_5_0.metallib"
    let bytes = try Data(
      contentsOf: root.appendingPathComponent(family).appendingPathComponent(file))
    guard SHA256.hash(data: bytes).map({ String(format: "%02x", $0) }).joined() == digest else {
      throw Problem("La biblioteca " + key + " no coincide con Frostpunk 1.6.1.")
    }
    let entry = stage == "vs" ? "vertex_entry" : stage == "ps" ? "pixel" : "compute"
    return try bytes.withUnsafeBytes {
      try requireMetal(gpu.makeLibrary(data: DispatchData(bytes: $0)).makeFunction(name: entry))
    }
  }
  func pipeline(
    _ family: String, _ format: MTLVertexFormat = .float3, depth: Bool = false, outputs: Int = 1,
    uv: Bool = false
  ) throws -> MTLRenderPipelineState {
    let p = MTLRenderPipelineDescriptor()
    p.label = family
    p.vertexFunction = try function(family, "vs")
    p.fragmentFunction = try function(family, "ps")
    let layout = MTLVertexDescriptor()
    layout.attributes[0].bufferIndex = 30
    layout.attributes[0].format = format
    layout.layouts[30].stride = uv ? 32 : 16
    if depth {
      layout.layouts[30].stepFunction = .perInstance
      p.depthAttachmentPixelFormat = .depth32Float
    }
    if uv {
      layout.attributes[1].bufferIndex = 30
      layout.attributes[1].format = .float2
      layout.attributes[1].offset = 16
    }
    p.vertexDescriptor = layout
    for i in 0..<outputs {
      p.colorAttachments[i].pixelFormat =
        (depth || family.hasSuffix("/fxaa"))
        ? .rgba8Unorm : family == "lighting/dfglut" ? .rg16Float : .rgba16Float
    }
    if family == "light" {
      let target = p.colorAttachments[0]!
      target.isBlendingEnabled = true
      target.sourceRGBBlendFactor = .one
      target.destinationRGBBlendFactor = .one
      target.writeMask = [.red, .green, .blue]
    }
    return try gpu.makeRenderPipelineState(descriptor: p)
  }
  func sampler(repeatUV: Bool = false, shadow: Bool = false) throws -> MTLSamplerState {
    let d = MTLSamplerDescriptor()
    d.minFilter = .linear
    d.magFilter = .linear
    if !shadow { d.mipFilter = .linear }
    if repeatUV {
      d.sAddressMode = .repeat
      d.tAddressMode = .repeat
    }
    if shadow { d.compareFunction = .lessEqual }
    return try requireMetal(gpu.makeSamplerState(descriptor: d))
  }
}

private typealias V = SIMD4<Float>
private typealias M = simd_float4x4
extension MTLRenderCommandEncoder {
  func vertexBlock(_ values: [SIMD4<Float>], _ index: Int) {
    values.withUnsafeBytes { setVertexBytes($0.baseAddress!, length: $0.count, index: index) }
  }
  func pixelBlock(_ values: [SIMD4<Float>], _ index: Int) {
    values.withUnsafeBytes { setFragmentBytes($0.baseAddress!, length: $0.count, index: index) }
  }
}

func liquidTexture(_ gpu: MTLDevice, _ w: Int, _ h: Int, _ format: MTLPixelFormat = .rgba16Float)
  throws -> MTLTexture
{
  let d = MTLTextureDescriptor.texture2DDescriptor(
    pixelFormat: format, width: w, height: h, mipmapped: false)
  d.storageMode = .private
  d.usage = [.renderTarget, .shaderRead, .shaderWrite]
  return try requireMetal(gpu.makeTexture(descriptor: d))
}
func liquidPass(_ cb: MTLCommandBuffer, _ pipeline: MTLRenderPipelineState, _ target: MTLTexture)
  throws -> MTLRenderCommandEncoder
{
  let p = MTLRenderPassDescriptor()
  p.colorAttachments[0].texture = target
  p.colorAttachments[0].loadAction = .clear
  p.colorAttachments[0].storeAction = .store
  let e = try requireMetal(cb.makeRenderCommandEncoder(descriptor: p))
  e.setRenderPipelineState(pipeline)
  return e
}

struct LiquidFrame {
  let vp, inverseView: simd_float4x4
  let width, height: Int
  var pixel: [SIMD4<Float>] {
    var a = [V](repeating: .zero, count: 50)
    for i in 0...2 { a[i] = matrix_identity_float4x4[i] }
    for i in 0...3 { a[i + 3] = inverseView[i] }
    // z de Metal = 1.000125 - 0.5 / z de vista.
    let projection = vp * inverseView
    let x = 1 / projection[0].x
    let y = 1 / projection[1].y
    a[7] = V(1, 1, 2 * x, -2 * y) / V(Float(width), Float(height), Float(width), Float(height))
    a[8] = V(0, 0, -x, y * (1 - projection[2].y))
    a[9] = V(0, 0, -2, 2.00025)
    return a
  }
}

final class LiquidLight {
  private let light, point, fxaa: MTLRenderPipelineState
  private let prepare: MTLComputePipelineState
  private let dfg, sky: MTLTexture
  private let linear, comparison: MTLSamplerState
  private let power: SIMD4<Float>
  init(_ shaders: LiquidShaders, _ queue: MTLCommandQueue, _ profile: BuildersProfile.Lighting)
    throws
  {
    let gpu = shaders.gpu
    fxaa = try shaders.pipeline("postprocess/fxaa/fxaa", uv: true)
    point = try shaders.pipeline("light")
    light = try shaders.pipeline("lightfinalcomponents")
    linear = try shaders.sampler()
    comparison = try shaders.sampler(shadow: true)
    let library = try gpu.makeLibrary(source: Self.source, options: nil)
    prepare = try gpu.makeComputePipelineState(
      function: requireMetal(library.makeFunction(name: "prepareLight")))
    dfg = try liquidTexture(gpu, 128, 128, .rg16Float)
    let cb = try requireMetal(queue.makeCommandBuffer())
    let e = try liquidPass(cb, shaders.pipeline("lighting/dfglut", uv: true), dfg)
    e.vertexBlock(
      [V(-1, 1, 0, 1), .zero, V(3, 1, 0, 1), V(2, 0, 0, 0), V(-1, -3, 0, 1), V(0, 2, 0, 0)], 30)
    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    e.endEncoding()
    cb.commit()
    let cube = MTLTextureDescriptor.textureCubeDescriptor(
      pixelFormat: .rgba32Float, size: 1, mipmapped: false)
    cube.storageMode = .shared
    cube.usage = .shaderRead
    sky = try requireMetal(gpu.makeTexture(descriptor: cube))
    func radiance(_ value: SIMD3<Float>, _ lux: Float) -> V {
      let c = value / 255
      return V(c * c, 0) * (lux / 1024)
    }
    power = radiance(profile.sun.rgb, profile.sun.lux)
    let top = radiance(profile.sky, profile.skyLux)
    let bottom = radiance(profile.ground, profile.groundLux)
    for i in 0..<6 {
      var face = i == 2 ? top : i == 3 ? bottom : (top + bottom) * 0.5
      sky.replace(
        region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, slice: i, withBytes: &face,
        bytesPerRow: 16, bytesPerImage: 16)
    }
    cb.waitUntilCompleted()
    guard cb.status == .completed else { throw cb.error ?? Problem("Error de integración DFG.") }
  }

  func encode(
    _ cb: MTLCommandBuffer, _ pass: MTLRenderPassDescriptor, _ frame: LiquidFrame,
    _ shadows: [simd_float4x4], _ atlas: MTLTexture, _ sun: SIMD4<Float>, _ strength: Float,
    _ lights: [SIMD4<Float>]
  ) throws -> MTLTexture {
    let w = frame.width
    let h = frame.height
    let gpu = atlas.device
    let hdr = try liquidTexture(gpu, w, h)
    let albedo = try liquidTexture(gpu, w, h)
    let normal = try liquidTexture(gpu, w, h, .rgba8Unorm)
    let depth = try liquidTexture(gpu, w, h, .r32Float)
    let c = try requireMetal(cb.makeComputeCommandEncoder())
    c.setComputePipelineState(prepare)
    c.setTexture(pass.colorAttachments[0].texture, index: 0)
    c.setTexture(pass.colorAttachments[1].texture, index: 1)
    c.setTexture(pass.depthAttachment.texture, index: 2)
    c.setTexture(albedo, index: 3)
    c.setTexture(normal, index: 4)
    c.setTexture(depth, index: 5)
    let inv = frame.inverseView
    var view = inv.inverse
    c.setBytes(&view, length: 64, index: 0)
    c.dispatchThreads(
      MTLSize(width: w, height: h, depth: 1),
      threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
    c.endEncoding()
    let e = try liquidPass(cb, light, hdr)
    var global = [V](repeating: .zero, count: 36)
    global[27] = inv[3]
    e.vertexBlock(global, 0)
    e.vertexBlock([V(0, 0, 0, 1), V(2, 0, 0, 1), V(0, 2, 0, 1)], 30)
    var pixel = frame.pixel
    pixel[11] = V(1 - strength, 0, 0, Float(shadows.count))
    pixel[15] = power * 1024
    pixel[16] = V(1, 0, 0, 0)
    var draw = [V](repeating: .zero, count: 65)
    let dir = view * V(sun.x, sun.y, sun.z, 0)
    draw[0] = simd_normalize(dir) + V(0, 0, 0, 1)
    draw[1] = V(0, 1.35 / Float(atlas.width), 0, 0)
    for (j, m) in shadows.enumerated() {
      let uv = M(rows: [
        V(0.5, 0, 0, 0.5), V(0, -0.25, 0, 0.25 + Float(j) * 0.5),
        V(0, 0, 1, j == 0 ? -0.000018 : -0.00009), V(0, 0, 0, 1),
      ])
      let matrix = uv * m * inv
      for i in 0...3 { draw[4 + 4 * j + i] = matrix[i] }
    }
    for i in 0...3 { draw[57 + i] = inv[i] }
    e.pixelBlock(pixel, 0)
    e.pixelBlock(draw, 2)
    for (i, t) in [
      (2, albedo), (3, pass.colorAttachments[3].texture!), (4, dfg), (5, sky), (6, normal),
      (10, depth), (11, atlas),
    ] {
      e.setFragmentTexture(t, index: i)
      e.setFragmentSamplerState(i == 11 ? comparison : linear, index: i)
    }
    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    if !lights.isEmpty {
      e.setRenderPipelineState(point)
      e.vertexBlock([V(-1, 1, 0, 1), V(3, 1, 0, 1), V(-1, -3, 0, 1)], 30)
      e.vertexBlock((0...3).map { matrix_identity_float4x4[$0] }, 2)
      // Acotar cada volumen de influencia en pantalla antes de acumular su radiancia.
      for i in stride(from: 0, to: lights.count, by: 2) {
        let p = lights[i]
        let color = lights[i + 1]
        let r = p.w
        let center = V(p.x, p.y, p.z, 1)
        let position = view * center
        guard position.z + r > 0.5, r > 0 else { continue }
        var lo = SIMD2<Float>(0, 0)
        var hi = SIMD2<Float>(1, 1)
        if position.z - r > 0.5 {
          lo = SIMD2(repeating: 1)
          hi = .zero
          for corner in 0..<8 {
            let v =
              frame.vp
              * (center
                + V(corner & 1 == 0 ? -r : r, corner & 2 == 0 ? -r : r, corner & 4 == 0 ? -r : r, 0))
            let uv = SIMD2(v.x, -v.y) * (0.5 / v.w) + SIMD2<Float>(repeating: 0.5)
            lo = simd_min(lo, uv)
            hi = simd_max(hi, uv)
          }
          lo = simd_max(lo, .zero)
          hi = simd_min(hi, SIMD2(repeating: 1))
        }
        guard hi.x > lo.x, hi.y > lo.y else { continue }
        let x = Int(lo.x * Float(w))
        let y = Int(lo.y * Float(h))
        let right = min(w, Int(ceil(hi.x * Float(w))))
        let bottom = min(h, Int(ceil(hi.y * Float(h))))
        guard right > x, bottom > y else { continue }
        e.setScissorRect(MTLScissorRect(x: x, y: y, width: right - x, height: bottom - y))
        var local = [V](repeating: .zero, count: 15)
        local[0] = color * color
        local[1] = position
        local[3].w = 1
        local[8] = V((color.w > 100 ? 145 : 1040) * color.w, 1 / (r * r), 0, 0)
        local[10].z = 0.5
        e.pixelBlock(local, 2)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
      }
    }
    e.endEncoding()
    return hdr
  }

  func antialias(_ cb: MTLCommandBuffer, _ source: MTLTexture, _ target: MTLTexture) throws {
    let e = try liquidPass(cb, fxaa, target)
    e.vertexBlock(
      [V(-1, 1, 0, 1), .zero, V(3, 1, 0, 1), V(2, 0, 0, 0), V(-1, -3, 0, 1), V(0, 2, 0, 0)], 30)
    e.vertexBlock([V(1, 1, 0, 0)], 2)
    var fx = [V](repeating: .zero, count: 7)
    fx[0] = V(1 / Float(target.width), 1 / Float(target.height), 0, 0)
    fx[5] = V(0.85, 0.12, 0.024, 0)
    e.pixelBlock(fx, 2)
    e.setFragmentTexture(source, index: 0)
    e.setFragmentSamplerState(linear, index: 0)
    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    e.endEncoding()
  }

  private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    kernel void prepareLight(texture2d<float,access::read> color,texture2d<float,access::read> n,
        depth2d<float,access::read> z,texture2d<float,access::write> albedo,
        texture2d<float,access::write> normal,texture2d<float,access::write> depth,
        constant float4x4 &view [[buffer(0)]],uint2 p [[thread_position_in_grid]]) {
      float3 a=color.read(p).rgb;
      float3 v=(view*float4(n.read(p).xyz*2-1,0)).xyz;
      normal.write(float4(v*.5+.5,1),p);
      albedo.write(float4(a*a,1),p);
      depth.write(float4(z.read(p)),p);
    }
    """
}
