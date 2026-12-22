import Foundation
import Metal
import simd

private typealias V = SIMD4<Float>
private typealias M = simd_float4x4

// WaterSimulator de 1.6.1. El campo inicial usa una secuencia local, sin tocar srand de la app.
final class LiquidWater {
  private let w: BuildersProfile.Water
  private let model: M
  private let simulation, fft, finish, copyDepth: MTLComputePipelineState
  private let height, gradient, water: MTLRenderPipelineState
  private let h0, omega, work, temp, tiles, indices: MTLBuffer
  private let displacement, slopes, fresnel, reflection: MTLTexture
  private let surface: [(Int, MTLTexture)]
  private let sky: V
  private let linear, tile: MTLSamplerState
  private var lastTime: Float?

  init(
    _ shaders: LiquidShaders, _ folder: URL, _ profile: BuildersProfile.Water,
    _ light: BuildersProfile.Lighting, _ maps: [String: MTLTexture]
  ) throws {
    let gpu = shaders.gpu
    let w = profile
    guard w.matrix.count == 16, w.surface.count == 12, w.cube == "e955c986", w.patch > 0,
      w.gravity > 0, w.speed > 0,
      w.bounds.z > w.bounds.x, w.bounds.w > w.bounds.y
    else { throw Problem("Perfil de agua inválido.") }
    self.w = w
    model = w.matrix.withUnsafeBytes { $0.loadUnaligned(as: M.self) }
    sky = V(light.sky / 255, light.skyLux)
    func kernel(_ family: String) throws -> MTLComputePipelineState {
      try gpu.makeComputePipelineState(function: shaders.function(family, "cs"))
    }
    simulation = try kernel("watersimulatorupdatespectrum")
    fft = try kernel("watersimulationinversefft")
    finish = try kernel("watersimulationinversefft2")
    height = try shaders.pipeline("watersimulationupdatedisplacement")
    gradient = try shaders.pipeline("watersimulationgenerategradientfolding")
    water = try shaders.pipeline("water", .float2, depth: true, outputs: 4)
    let lib = try gpu.makeLibrary(
      source: """
        #include <metal_stdlib>
        using namespace metal;
        kernel void copyDepth(depth2d<float,access::read> src, texture2d<float,access::write> dst,
          uint2 p [[thread_position_in_grid]]) {dst.write(float4(src.read(p)),p);}
        """, options: nil)
    copyDepth = try gpu.makeComputePipelineState(
      function: requireMetal(lib.makeFunction(name: "copyDepth")))
    linear = try shaders.sampler()
    tile = try shaders.sampler(repeatUV: true)
    displacement = try liquidTexture(gpu, 512, 512)
    slopes = try liquidTexture(gpu, 512, 512)
    work = try requireMetal(gpu.makeBuffer(length: 512 * 512 * 3 * 8, options: .storageModePrivate))
    temp = try requireMetal(gpu.makeBuffer(length: 512 * 512 * 3 * 8, options: .storageModePrivate))
    (h0, omega) = try Self.field(gpu, w)
    surface = try [(4, w.main), (5, w.normal), (8, w.mask), (11, w.foam), (12, w.foamPBR)].map {
      ($0.0, try requireMetal(maps[$0.1]))
    }
    reflection = try Self.cube(gpu, folder)
    fresnel = try Self.lookup(gpu)
    var grid = [UInt16]()
    for row in 0..<63 {
      for col in 0..<63 {
        let i = UInt16(64 * row + col)
        grid += [i, i + 64, i + 1, i + 1, i + 64, i + 65]
      }
    }
    indices = try requireMetal(gpu.makeBuffer(bytes: grid, length: grid.count * 2))
    var origins = [V]()
    for y in -8..<8 { for x in -8..<8 { origins.append(V(Float(x * 8), Float(y * 8), 0, 0)) } }
    tiles = try requireMetal(gpu.makeBuffer(bytes: origins, length: origins.count * 16))
  }

  private static func field(_ gpu: MTLDevice, _ w: BuildersProfile.Water) throws -> (
    MTLBuffer, MTLBuffer
  ) {
    var seed: UInt64 = 123_459_876
    func uniform() -> Float {
      seed = (16807 * seed) % 2_147_483_647
      return Float(seed) * 4.656613e-10
    }
    func gaussian() -> Float {
      let x = max(1e-6, uniform())
      return sqrt(-2 * log(x)) * cos(uniform() * 2 * .pi)
    }
    let length = w.speed * w.speed / w.gravity
    var field = [SIMD2<Float>](repeating: .zero, count: 516 * 513)
    var omega = [Float](repeating: 0, count: field.count)
    for y in 0...512 {
      for x in 0...512 {
        let k = SIMD2(Float(x - 256), Float(y - 256)) * (2 * Float.pi / w.patch)
        let k2 = simd_length_squared(k)
        let dot = simd_dot(k, w.wind)
        let i = y * 516 + x
        omega[i] = sqrt(w.gravity * sqrt(k2))
        var amplitude: Float = 0
        if x != 256 && y != 256 {
          let l2 = length * length * k2
          let p =
            w.amplitude * 1e-7 * dot * dot * (dot < 0 ? w.dependency : 1) * exp(-1 / l2 - l2 * 1e-6)
            / (k2 * k2 * k2)
          if p > 1e-6 { amplitude = sqrt(p * 0.5) }
        }
        field[i] = SIMD2(gaussian(), gaussian()) * amplitude
      }
    }
    return try (
      requireMetal(gpu.makeBuffer(bytes: field, length: field.count * 8)),
      requireMetal(gpu.makeBuffer(bytes: omega, length: omega.count * 4))
    )
  }

  private static func lookup(_ gpu: MTLDevice) throws -> MTLTexture {
    let d = MTLTextureDescriptor()
    d.textureType = .type1D
    d.width = 256
    d.pixelFormat = .rg32Float
    d.storageMode = .shared
    d.usage = .shaderRead
    let lut = try requireMetal(gpu.makeTexture(descriptor: d))
    var table = [SIMD2<Float>]()
    for i in 0..<256 {
      let c = Float(i) / 256
      let g = sqrt(c * c + 0.76890016)
      let a = (g - c) / (g + c)
      let b = (c * (g + c) - 1) / (c * (g - c) + 1)
      table.append(SIMD2(0.5 * a * a * (1 + b * b), pow(1 / (1 + c), 16)))
    }
    lut.replace(region: MTLRegionMake1D(0, 256), mipmapLevel: 0, withBytes: table, bytesPerRow: 0)
    return lut
  }

  private static func cube(_ gpu: MTLDevice, _ folder: URL) throws -> MTLTexture {
    let bytes = try Data(contentsOf: folder.appendingPathComponent("coast.bc"))
    guard bytes.count == 2_097_312 else { throw Problem("Cubo de reflejos incompleto.") }
    let d = MTLTextureDescriptor.textureCubeDescriptor(
      pixelFormat: .bc3_rgba, size: 512, mipmapped: true)
    d.storageMode = .shared
    d.usage = .shaderRead
    let t = try requireMetal(gpu.makeTexture(descriptor: d))
    bytes.withUnsafeBytes { b in
      var pos = 0
      for face in 0..<6 {
        for mip in (0..<10).reversed() {
          let n = 512 >> mip
          let row = max(1, n / 4) * 16
          let size = row * max(1, n / 4)
          t.replace(
            region: MTLRegionMake2D(0, 0, n, n), mipmapLevel: mip, slice: face,
            withBytes: b.baseAddress! + pos, bytesPerRow: row, bytesPerImage: size)
          pos += size
        }
      }
    }
    return t
  }

  func invalidate() { lastTime = nil }

  private func simulate(_ cb: MTLCommandBuffer, _ t: Float) throws {
    let params = [V(512, 516, 262144, 524288), V(t, w.choppy, 512 / w.patch, 0)]
    let c = try requireMetal(cb.makeComputeCommandEncoder())
    c.setComputePipelineState(simulation)
    c.setBuffer(h0, offset: 0, index: 0)
    c.setBuffer(omega, offset: 0, index: 1)
    c.setBuffer(work, offset: 0, index: 16)
    c.setBytes(params, length: 32, index: 2)
    c.dispatchThreads(
      MTLSize(width: 512, height: 512, depth: 1),
      threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
    // Seis pasos de base 8. Se transforman altura y ambos desplazamientos horizontales.
    for (i, stride) in [32768, 4096, 512, 64, 8, 1].enumerated() {
      let size: Float = i < 3 ? 512 : 1
      let constants = [
        V(98304, size * 64, Float(stride), size), V(-Float.pi / (4 * Float(stride)), 0, 0, 0),
      ]
      c.memoryBarrier(scope: .buffers)
      c.setComputePipelineState(stride == 1 ? finish : fft)
      c.setBuffer(i % 2 == 0 ? work : temp, offset: 0, index: 0)
      c.setBuffer(i % 2 == 0 ? temp : work, offset: 0, index: 16)
      c.setBytes(constants, length: 32, index: 2)
      c.dispatchThreads(
        MTLSize(width: 98304, height: 1, depth: 1),
        threadsPerThreadgroup: MTLSize(width: 128, height: 1, depth: 1))
    }
    c.endEncoding()
    for (pipe, target) in [(height, displacement), (gradient, slopes)] {
      let e = try liquidPass(cb, pipe, target)
      e.vertexBlock([V(-1, 1, 0, 1), V(3, 1, 0, 1), V(-1, -3, 0, 1)], 30)
      e.pixelBlock(params, 2)
      if target === displacement {
        e.setFragmentBuffer(work, offset: 0, index: 0)
      } else {
        e.setFragmentTexture(displacement, index: 0)
        e.setFragmentSamplerState(tile, index: 0)
      }
      e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
      e.endEncoding()
    }
  }

  func encode(
    _ cb: MTLCommandBuffer, _ pass: MTLRenderPassDescriptor, _ frame: LiquidFrame,
    _ depth: MTLDepthStencilState, _ seconds: Float
  ) throws {
    let t = seconds * w.time
    if lastTime != t {
      try simulate(cb, t)
      lastTime = t
    }
    let gpu = work.device
    let width = frame.width
    let h = frame.height
    let opaque = try liquidTexture(gpu, width, h, .rgba8Unorm)
    let z = try liquidTexture(gpu, width, h, .r32Float)
    let blit = try requireMetal(cb.makeBlitCommandEncoder())
    blit.copy(from: pass.colorAttachments[0].texture!, to: opaque)
    blit.endEncoding()
    let c = try requireMetal(cb.makeComputeCommandEncoder())
    c.setComputePipelineState(copyDepth)
    c.setTexture(pass.depthAttachment.texture, index: 0)
    c.setTexture(z, index: 1)
    c.dispatchThreads(
      MTLSize(width: width, height: h, depth: 1),
      threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
    c.endEncoding()
    for i in 0...3 { pass.colorAttachments[i].loadAction = .load }
    pass.depthAttachment.loadAction = .load
    let e = try requireMetal(cb.makeRenderCommandEncoder(descriptor: pass))
    e.setRenderPipelineState(water)
    e.setDepthStencilState(depth)
    var global = [V](repeating: .zero, count: 36)
    var obj = [V](repeating: .zero, count: 18)
    var material = [V](repeating: .zero, count: 17)
    let inv = model.inverse.transpose
    for i in 0...3 {
      global[i] = frame.vp[i]
      obj[i] = model[i]
      obj[4 + i] = inv[i]
      material[i] = inv[i]
    }
    global[29] = V(1, 0, 1, 0)
    global[30] = frame.vp.transpose[3]
    obj[8] = frame.inverseView[3]
    obj[10] = V(8, 16, 128, 0)
    obj[11] = V(64, 1 / 64, w.repeatXY.x, w.repeatXY.y)
    obj[12] = w.displace
    obj[13] = w.baseUV
    obj[14] = V(w.tiling.x, w.tiling.y, w.flow.x * t, w.flow.y * t)
    obj[15] = V(w.foamScale.x, w.foamScale.y, w.drift.x * t, w.drift.y * t)
    obj[16] = V(w.noiseScale, w.noiseScale, w.noiseFlow.x * t, w.noiseFlow.y * t)
    let b = w.bounds
    obj[17] = V(b.x, b.y, 1 / (b.z - b.x), 1 / (b.w - b.y))
    material[4] = w.surface[0]
    material[5] = sky
    for i in 1...11 { material[5 + i] = w.surface[i] }
    // Ganancia calibrada del detalle y absorción con los colores de la plantilla.
    material[12].w *= 0.61
    for i in [10, 11] { material[i] *= V(repeating: material[i].w) }
    e.vertexBlock(global, 0)
    e.vertexBlock(obj, 1)
    e.setVertexBuffer(tiles, offset: 0, index: 30)
    e.setVertexTexture(displacement, index: 0)
    e.setVertexSamplerState(tile, index: 0)
    e.pixelBlock(frame.pixel, 0)
    e.pixelBlock(material, 1)
    for (slot, texture) in surface + [
      (0, slopes), (1, fresnel), (2, reflection), (3, opaque), (10, z),
    ] {
      e.setFragmentTexture(texture, index: slot)
      e.setFragmentSamplerState([0, 4, 5, 11, 12].contains(slot) ? tile : linear, index: slot)
    }
    e.drawIndexedPrimitives(
      type: .triangle, indexCount: indices.length / 2, indexType: .uint16, indexBuffer: indices,
      indexBufferOffset: 0, instanceCount: 256)
    e.endEncoding()
  }
}
