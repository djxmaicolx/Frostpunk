import Foundation
import Metal
import simd

enum BuildersLayer: String, Codable, CaseIterable {
  case vegetation, cliffs, forest, site, detail, sea, shadows, birds, mist, effects
  var title: String {
    switch self {
    case .vegetation: return "Materiales superiores"
    case .cliffs: return "Acantilados y montañas"
    case .forest: return "Bosque"
    case .site: return "Obra, calle y recursos"
    case .detail: return "Detalles del suelo"
    case .sea: return "Bahía"
    case .shadows: return "Sombras"
    case .birds: return "Gaviotas"
    case .mist: return "Bancos de niebla"
    case .effects: return "Llamas, humo y destellos de la obra"
    }
  }
}

struct BuildersChanges: Equatable {
  var moves = [String: Move]()
  var hidden = Set<String>()
  var variant = ""
  var customRoots: Set<String>?
  func shift(_ id: String) -> SIMD4<Float> {
    guard let m = moves[id], m.before.count == 2, m.after.count == 2 else { return .zero }
    return SIMD4(Float(m.after[0] - m.before[0]), 0, Float(m.after[1] - m.before[1]), 0)
  }
}

struct BuildersProfile: Decodable {
  struct Texture: Decodable {
    let width, height, levels: Int
    let format: String
  }
  struct Part: Decodable {
    let color, normal: String?
    let offset, count: Int
  }
  struct Mesh: Decodable {
    let name: String?
    let translucent, projection: Bool?
    let vertices: Int
    let parts: [Part]
  }
  struct Instance: Decodable {
    let mesh, root: String
    let layer: Int
    let group: BuildersLayer
    let matrix: [Float]
  }
  struct Water: Decodable {
    let matrix: [Float], surface: [SIMD4<Float>]
    let amplitude, time, patch, speed, gravity, dependency, choppy, noiseScale: Float
    let flow, wind, tiling, foamScale, repeatXY: SIMD2<Float>
    let drift, bounds, displace, baseUV, noiseFlow: SIMD4<Float>
    let main, foamPBR, foam, mask, normal, cube: String
  }
  struct Light: Decodable {
    let p, rgb: SIMD3<Float>
    let radius, power: Float
    let root: String
  }
  struct Lighting: Decodable {
    struct Solar: Decodable {
      let orbit, rgb: SIMD3<Float>
      let lux: Float
    }
    var sun: Solar
    let moon: Solar?
    let sky, ground, heightFog, glow: SIMD3<Float>
    let skyLux, groundLux, ev, contrast, saturation, glowGain, fogStart, fogMax: Float
    let fog: SIMD3<Float>
    let shadow, density, fogGain, occlusion: Float
  }
  let sprites: [BuildersSprite]
  let sha: String
  let textures: [String: Texture]
  let meshes: [String: Mesh]
  let instances: [Instance]
  let water: Water?
  let snow: String?
  let variants: [String]?
  let masks: [String: UInt32]?
  let presets: [String: Lighting]?
  let lights: [Light]
  let lighting: Lighting
}

// La geometría estática y las cadenas de mipmaps se comparten entre todas las cámaras.
#if !FROST_EDITOR_APP
final class BuildersScene {
  typealias V = SIMD4<Float>
  typealias M = simd_float4x4
  private struct Batch {
    let layer: BuildersLayer
    let vertices, transforms: MTLBuffer
    let parts: [BuildersProfile.Part]
    let count, first: Int
    let added, indexed: Bool
  }
  private var batches = [Batch]()
  private var originals = [(BuildersLayer, MTLBuffer, [BuildersProfile.Part], [(String, M)])]()
  private var edits: BuildersChanges?
  private var design = MetalDesign()
  private var baseCount = 0
  private let profile: BuildersProfile
  private let spritePipeline: MTLRenderPipelineState
  let snowfall: MTLRenderPipelineState
  private(set) var roots = [String]()
  let assets: MetalAssets
  let layerIndex: [String: BuildersLayer]
  private var translucent = Set<ObjectIdentifier>()
  private let textures: [String: MTLTexture]
  var snow: MTLTexture? { profile.snow.flatMap { textures[$0] } }
  private let white: MTLTexture
  private let solid, decal, caster, ground: MTLRenderPipelineState
  let water: LiquidWater?
  let variantNames: [String]
  let activeVariant: String
  let excluded: Set<String>
  private(set) var lights = [V]()
  private(set) var atmosphere: [V]
  private(set) var lighting: LiquidLight
  private let shaders: LiquidShaders
  private var hour = "07"
  private(set) var sunOffset: Float = 0
  func illuminate(_ time: String, _ queue: MTLCommandQueue) throws {
    guard time != hour else { return }
    let presets = try profile.presets ?? assets.atlas().autumn?.lighting?.presets
    guard var preset = presets?[time] else {
      throw Problem("Perfil de luz desconocido")
    }
    if ["00", "04"].contains(time), let moon = preset.moon { preset.sun = moon }
    lighting = try LiquidLight(shaders, queue, preset)
    atmosphere = Self.parameters(preset, profile.lights.count)
    let delta = preset.sun.orbit - profile.lighting.sun.orbit
    sunOffset = delta.x + delta.y
    hour = time
  }
  static func parameters(_ a: BuildersProfile.Lighting, _ count: Int) -> [V] {
    [
      V(a.fog / 255, a.density), V(a.shadow, a.fogGain, a.occlusion, Float(count)),
      V(a.heightFog, a.fogStart), V(a.contrast, a.saturation, a.glowGain, 1024 / exp2(a.ev)),
      V(a.glow / 255, a.fogMax), V(a.sun.orbit, 0),
    ]
  }
  let shadow: MTLTexture
  private var lastShadow: (V, Set<BuildersLayer>)?
  private(set) var effects: BuildersEffects!
  private(set) var instanceCount = 0

  init(
    _ gpu: MTLDevice, _ folder: URL, shaders: LiquidShaders, queue: MTLCommandQueue,
    changes: BuildersChanges, terrain: TerrainProfile
  ) throws {
    let bad = Problem("Los datos de la escena Metal están dañados.")
    let data = try Data(contentsOf: folder.appendingPathComponent("scene.json"))
    let scene = try JSONDecoder().decode(BuildersProfile.self, from: data)
    self.shaders = shaders
    profile = scene
    let autumn = terrain.id == "0d8ed6c5"
    let base = folder.deletingLastPathComponent()
    let terrainRoot = autumn ? base : base.deletingLastPathComponent()
    let store = autumn ? folder : terrainRoot.appendingPathComponent("Shared")
    assets = try MetalAssets(gpu, terrainRoot.deletingLastPathComponent())
    guard scene.sha == terrain.sha, !scene.instances.isEmpty, !scene.meshes.isEmpty,
      !scene.textures.isEmpty, (scene.water != nil) == autumn
    else { throw bad }
    if autumn {
      guard scene.sha == "2bf86f7c18967e022cc358f5bd8862e8963e04c1a37634b7b6b47246faacaccf",
        scene.instances.count == 1146, scene.meshes.count == 66, scene.textures.count == 95,
        scene.lights.count == 51, scene.sprites.count == 83
      else { throw bad }
    } else {
      guard scene.presets?.count == 5, scene.masks != nil, scene.variants != nil else { throw bad }
    }
    let names = scene.variants ?? ["Var1"]
    let builders = changes.variant.hasPrefix("Builders")
    variantNames = names.filter { $0.hasPrefix("Builders") == builders }
    guard
      let active = names.firstIndex(of: changes.variant) ?? names.firstIndex(of: "resources")
        ?? names.firstIndex(of: variantNames.first ?? ""), active < 32
    else { throw bad }
    activeVariant = names[active]
    var inactive = Set(
      (scene.masks ?? [:]).compactMap { $0.value & (1 << active) == 0 ? $0.key : nil })
    if let roots = changes.customRoots {
      inactive.formUnion(scene.instances.map(\.root).filter { !roots.contains($0) })
      inactive.formUnion(scene.sprites.map(\.root).filter { !roots.contains($0) })
      inactive.formUnion(scene.lights.map(\.root).filter { !roots.contains($0) })
    }
    excluded = inactive
    let visible = scene.instances.filter { !inactive.contains($0.root) }
    guard changes.customRoots != nil || !visible.isEmpty else { throw bad }
    layerIndex = Dictionary(
      visible.map { ($0.root, $0.group) },
      uniquingKeysWith: { a, b in a == .detail ? b : a })
    func read(_ key: String, _ ext: String) throws -> Data {
      guard key.count == 8, key.allSatisfy({ $0.isHexDigit }) else { throw bad }
      return try Data(contentsOf: store.appendingPathComponent(key + ext), options: .mappedIfSafe)
    }
    var maps = [String: MTLTexture]()
    for (key, t) in scene.textures {
      try Task.checkCancellation()
      maps[key] = try MetalAssets.nativeTexture(gpu, t, read(key, ".bc"), bad)
    }
    textures = maps
    let single = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
    single.storageMode = .shared
    white = try requireMetal(gpu.makeTexture(descriptor: single))
    var gray: UInt32 = 0xff78_716a
    white.replace(
      region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &gray, bytesPerRow: 4)
    let byMesh = Dictionary(grouping: visible, by: { $0.mesh })
    for key in byMesh.keys.sorted() {
      try Task.checkCancellation()
      guard let mesh = scene.meshes[key], let instances = byMesh[key], !instances.isEmpty,
        (3...65535).contains(mesh.vertices), !mesh.parts.isEmpty
      else { throw bad }
      let bytes = try read(key, ".mesh")
      var offset = mesh.vertices * 24
      for part in mesh.parts {
        guard part.offset == offset, part.count > 0, part.count % 3 == 0,
          part.count <= (bytes.count - offset) / 2,
          part.color.map({ maps[$0] != nil }) ?? true, part.normal.map({ maps[$0] != nil }) ?? true
        else { throw bad }
        offset += part.count * 2
      }
      guard offset == bytes.count else { throw bad }
      let buffer = try bytes.withUnsafeBytes {
        try requireMetal(gpu.makeBuffer(bytes: $0.baseAddress!, length: $0.count))
      }
      if mesh.translucent == true { translucent.insert(ObjectIdentifier(buffer)) }
      let byLayer = Dictionary(grouping: instances, by: \.group)
      for layer in BuildersLayer.allCases {
        guard let members = byLayer[layer] else { continue }
        let models = try members.map { i -> (String, M) in
          guard i.matrix.count == 16 else { throw bad }
          let m = i.matrix.withUnsafeBytes { $0.loadUnaligned(as: M.self) }
          guard abs(m.determinant) > 1e-10 else { throw bad }
          return (i.root, m)
        }
        originals.append((layer, buffer, mesh.parts, models))
      }
    }
    water = try scene.water.map { try LiquidWater(shaders, folder, $0, scene.lighting, maps) }
    let a = scene.lighting
    lighting = try LiquidLight(shaders, queue, a)
    atmosphere = Self.parameters(a, scene.lights.count)
    let library = try gpu.makeLibrary(source: Self.source + BuildersEffects.shader, options: nil)
    func pipeline(_ vertex: String, _ fragment: String, depth: Bool = true, outputs: Int = 4) throws
      -> MTLRenderPipelineState
    {
      let d = MTLRenderPipelineDescriptor()
      d.vertexFunction = try requireMetal(library.makeFunction(name: vertex))
      if !fragment.isEmpty {
        d.fragmentFunction = try requireMetal(library.makeFunction(name: fragment))
      }
      if depth { d.depthAttachmentPixelFormat = .depth32Float }
      for i in 0..<outputs { d.colorAttachments[i].pixelFormat = .rgba8Unorm }
      if outputs == 4 { d.colorAttachments[4].pixelFormat = .r32Uint }
      if !depth {
        let c = d.colorAttachments[0]!
        c.isBlendingEnabled = true
        c.sourceRGBBlendFactor = .sourceAlpha
        c.destinationRGBBlendFactor = .oneMinusSourceAlpha
        c.sourceAlphaBlendFactor = .zero
        c.destinationAlphaBlendFactor = .one
      }
      return try gpu.makeRenderPipelineState(descriptor: d)
    }
    snowfall = try pipeline("flakeVertex", "flakeColor", depth: false, outputs: 1)
    spritePipeline = try pipeline("emitSprite", "spriteColor", depth: false, outputs: 1)
    solid = try pipeline("meshVertex", "surface")
    decal = try pipeline("meshVertex", "projectDetail", depth: false, outputs: 1)
    caster = try pipeline("meshVertex", "silhouette", outputs: 0)
    ground = try shaders.pipeline("terrainshadowmap", .float4, depth: true, outputs: 0)
    let target = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .depth32Float, width: 4096, height: 8192, mipmapped: false)
    target.storageMode = .private
    target.usage = [.renderTarget, .shaderRead]
    shadow = try requireMetal(gpu.makeTexture(descriptor: target))
    try update(changes, .init(), nil)
  }

  // Los traslados no recargan las texturas, los programas ni la geometría original.
  func update(_ changes: BuildersChanges, _ next: MetalDesign, _ ground: MetalGround?) throws {
    guard edits != changes || design != next else { return }
    let gpu = white.device
    var groups = Array(batches.prefix(baseCount))
    var ids = Array(roots.prefix(instanceCount))
    func append(
      _ layer: BuildersLayer, _ vertices: MTLBuffer, _ parts: [BuildersProfile.Part],
      _ list: [(String, M)], added: Bool = false, indexed: Bool = true
    ) throws {
      guard !list.isEmpty else { return }
      var matrices = [M]()
      let start = ids.count + 1
      for (id, var matrix) in list {
        if !added { matrix.columns.3 += changes.shift(id) }
        matrices += [matrix, matrix.inverse]
        ids.append(id)
      }
      let transforms = try requireMetal(
        gpu.makeBuffer(bytes: matrices, length: matrices.count * 64))
      groups.append(
        Batch(
          layer: layer, vertices: vertices, transforms: transforms, parts: parts,
          count: list.count, first: start, added: added, indexed: indexed))
    }
    if edits != changes {
      groups = []
      ids = []
      for (layer, buffer, parts, models) in originals {
        try append(layer, buffer, parts, models.filter { !changes.hidden.contains($0.0) })
      }
    }
    let base = groups.count
    let total = ids.count
    if let ground {
      for item in try assets.instances(next, ground) {
        try append(
          item.layer, item.mesh.vertices, item.mesh.parts, [(item.id, item.model)], added: true,
          indexed: item.mesh.indexed)
      }
    }
    if edits != changes {
      effects = try BuildersEffects(
        gpu, profile.sprites.filter { !excluded.contains($0.root) }, textures, changes,
        spritePipeline)
      lights = profile.lights.filter {
        !changes.hidden.contains($0.root) && !excluded.contains($0.root)
      }.flatMap { l in
        [V(l.p, l.radius) + changes.shift(l.root), V(l.rgb / 255, l.power)]
      }
    }
    edits = changes
    design = next
    baseCount = base
    instanceCount = total
    batches = groups
    roots = ids
    lastShadow = nil
  }

  private func draw(
    _ encoder: MTLRenderCommandEncoder, _ vp: M, _ layers: Set<BuildersLayer>,
    details: Bool = false, time: Float = 0
  ) {
    var matrix = vp
    encoder.setVertexBytes(&matrix, length: 64, index: 0)
    for b in batches where layers.contains(b.layer) && (b.layer == .detail) == details {
      var motion = V(time, b.layer == .birds ? 1 : 0, Float(b.first), 0)
      encoder.setVertexBytes(&motion, length: 16, index: 3)
      encoder.setVertexBuffer(b.vertices, offset: 0, index: 1)
      encoder.setVertexBuffer(b.transforms, offset: 0, index: 2)
      for part in b.parts {
        var flags = SIMD2<UInt32>(
          b.layer == .forest ? 1 : 0, part.normal == nil ? 0 : b.added && !MetalAssets.isNative(part) ? 2 : 1)
        if details && translucent.contains(ObjectIdentifier(b.vertices)) { flags.x = 2 }
        encoder.setFragmentBytes(&flags, length: 8, index: 0)
        encoder.setFragmentTexture(
          part.color.flatMap { b.added ? assets.texture($0) : textures[$0] } ?? white, index: 0)
        encoder.setFragmentTexture(
          part.normal.flatMap { b.added ? assets.texture($0) : textures[$0] } ?? white, index: 1)
        if !b.indexed {
          encoder.drawPrimitives(type: .triangle, vertexStart: part.offset, vertexCount: part.count)
          continue
        }
        encoder.drawIndexedPrimitives(
          type: .triangle, indexCount: part.count, indexType: .uint16, indexBuffer: b.vertices,
          indexBufferOffset: part.offset, instanceCount: b.count)
      }
    }
  }

  func invalidate() {
    lastShadow = nil
    water?.invalidate()
  }

  func shadowMap(
    _ cb: MTLCommandBuffer, _ renderer: TerrainRenderer, _ model: M, _ direction: V,
    _ layers: Set<BuildersLayer>
  ) throws -> [M] {
    let d = simd_normalize(SIMD3(direction.x, direction.y, direction.z))
    let side = simd_normalize(simd_cross(SIMD3<Float>(0, 1, 0), d))
    let cam = renderer.profile?.camera
    let center = SIMD3<Float>(cam?[5] ?? 0, 0, cam?[6] ?? 0)
    let cascades = [Float(108), 850].map { radius in
      let up = simd_cross(d, side)
      return M(rows: [
        V(side / radius, -simd_dot(side, center) / radius),
        V(up / radius, -simd_dot(up, center) / radius),
        V(-d / 2600, 0.5 + simd_dot(d, center) / 2600), V(0, 0, 0, 1),
      ])
    }
    let casters = layers.intersection([.shadows, .site, .cliffs, .forest])
    let key = V(d, 0)
    if let old = lastShadow, old.0 == key && old.1 == casters { return cascades }
    let pass = MTLRenderPassDescriptor()
    pass.depthAttachment.texture = shadow
    pass.depthAttachment.loadAction = .clear
    pass.depthAttachment.storeAction = .store
    let e = try requireMetal(cb.makeRenderCommandEncoder(descriptor: pass))
    e.setDepthStencilState(renderer.depth)
    if layers.contains(.shadows) {
      for (j, vp) in cascades.enumerated() {
        e.setViewport(
          MTLViewport(
            originX: 0, originY: Double(j * 4096), width: 4096, height: 4096, znear: 0, zfar: 1))
        e.setDepthBias(1.5, slopeScale: 1.5, clamp: 0.0007)
        e.setRenderPipelineState(ground)
        var frame = [V](repeating: .zero, count: 36)
        var obj = [V](repeating: .zero, count: 12)
        for i in 0...3 {
          frame[i] = vp[i]
          obj[i] = model[i]
        }
        obj[10] = V(64, 1, 64, 1 / 4096)
        obj[11] = V(
          renderer.profile?.displacement ?? 6, Float(renderer.edge), 1 / Float(renderer.edge), 1)
        e.vertexBlock(frame, 0)
        e.vertexBlock(obj, 1)
        e.vertexBlock([V(-32, -32, 0, 0)], 30)
        e.setVertexTexture(renderer.textures[4], index: 0)
        e.setVertexSamplerState(renderer.samplers[4], index: 0)
        e.drawIndexedPrimitives(
          type: .triangle, indexCount: renderer.indices.length / 4, indexType: .uint32,
          indexBuffer: renderer.indices, indexBufferOffset: 0)
        e.setRenderPipelineState(caster)
        draw(e, vp, casters)
      }
    }
    e.endEncoding()
    lastShadow = (key, casters)
    return cascades
  }

  func encode(_ e: MTLRenderCommandEncoder, _ vp: M, _ layers: Set<BuildersLayer>, _ time: Float) {
    e.setRenderPipelineState(solid)
    draw(e, vp, layers, time: time)
  }

  func details(
    _ cb: MTLCommandBuffer, _ pass: MTLRenderPassDescriptor, _ vp: M, _ layers: Set<BuildersLayer>
  ) throws {
    guard layers.contains(.detail) else { return }
    let p = MTLRenderPassDescriptor()
    p.colorAttachments[0].texture = pass.colorAttachments[0].texture
    p.colorAttachments[0].loadAction = .load
    p.colorAttachments[0].storeAction = .store
    let e = try requireMetal(cb.makeRenderCommandEncoder(descriptor: p))
    e.setRenderPipelineState(decal)
    e.setCullMode(.back)
    var inv = vp.inverse
    e.setFragmentBytes(&inv, length: 64, index: 1)
    e.setFragmentTexture(pass.depthAttachment.texture, index: 2)
    draw(e, vp, layers, details: true)
    e.endEncoding()
  }
}

extension BuildersScene {
  static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct Vertex { packed_float3 p; packed_short4 normal; half2 uv; };
    struct Transform { float4x4 model, inverse; };
    struct Pixel {
      float4 p [[position]];
      float2 uv;
      uint root [[flat]];
      float3 world, normal;
      float4 invX [[flat]],invY [[flat]],invZ [[flat]];
    };
    struct Targets {
      uint root [[color(4)]];
      float4 color [[color(0)]], normal [[color(1)]], extra [[color(2)]], material [[color(3)]];
    };
    constexpr sampler tile(filter::linear,mip_filter::linear,address::repeat,max_anisotropy(4));
    constexpr sampler clampUV(filter::linear,mip_filter::linear,address::clamp_to_edge);
    vertex Pixel meshVertex(uint id [[vertex_id]], uint instance [[instance_id]],
        constant float4x4 &vp [[buffer(0)]], device const Vertex *vertices [[buffer(1)]],
        device const Transform *models [[buffer(2)]], constant float4 &motion [[buffer(3)]]) {
      Vertex v=vertices[id];
      Transform m=models[instance];
      float3 local=float3(v.p);
      if(motion.y>0.) {
        // Vuelo aproximado en torno a cada posición local. Las alas se doblan desde la raíz.
        float phase=float(instance)*2.39996;
        float t=motion.x*(.25+.045*sin(phase))+phase;
        float joint=max(0.f,abs(local.x)-.27f);
        float flap=.42*sin(5.2*motion.x+phase)*(.55+.45*sin(t));
        local.x-=sign(local.x)*joint*(1.-cos(flap));
        local.y+=sin(flap)*joint+.8*sin(2*t);
        float2 r=float2(cos(t),sin(t));
        local.xz=float2(dot(local.xz,r*float2(1,-1)),dot(local.xz,r.yx))+r*12.;
      }
      float4 w=m.model*float4(local,1);
      float4x4 it=transpose(m.inverse);
      float3 n=(it*float4(float3(short4(v.normal).xyz)/32768.f,0)).xyz;
      return {vp*w,float2(v.uv),uint(motion.z)+instance,w.xyz,n,it[0],it[1],it[2]};
    }
    fragment void silhouette(Pixel in [[stage_in]],texture2d<float> albedo [[texture(0)]],
        constant uint2 &flags [[buffer(0)]]) {
      if(flags.x && albedo.sample(tile,in.uv).a<.39)discard_fragment();
    }
    fragment Targets surface(Pixel in [[stage_in]],texture2d<float> albedo [[texture(0)]],
        texture2d<float> detail [[texture(1)]],constant uint2 &flags [[buffer(0)]]) {
      float4 a=albedo.sample(tile,in.uv);
      float3 dx=dfdx(in.world), dy=dfdy(in.world);
      float2 u=dfdx(in.uv), v=dfdy(in.uv);
      float3 face=normalize(cross(dx,dy));
      float3 n=dot(in.normal,in.normal)>1.e-9 ? normalize(in.normal):face;
      if(dot(n,face)<0)n=-n;
      float4 packed=detail.sample(tile,in.uv);
      if(flags.x && a.a<.39) discard_fragment();
      if(flags.y==1){
        float3 t=dx*v.y-dy*u.y, b=dy*u.x-dx*v.x;
        float2 xy=packed.ag*2.-1.;
        if(dot(t,t)>1.e-14 && dot(b,b)>1.e-14 && length(xy)<1.02)
          n=normalize(n+sign(u.x*v.y-u.y*v.x)*.68*(normalize(t)*xy.x-normalize(b)*xy.y));
      }
      if(flags.y==2){
        // Derivadas en espacio de mundo. +Y del mapa OpenGL se opone a la V del PNG.
        float det=u.x*v.y-u.y*v.x;
        float3 t=sign(det)*(dx*v.y-dy*u.y), b=sign(det)*(dy*u.x-dx*v.x);
        t-=n*dot(n,t);
        if(dot(t,t)>1.e-20 && dot(b,b)>1.e-20){
          t=normalize(t);
          float orientation=dot(cross(in.normal,t),b);
          t*=copysign(1.f,orientation);
          float3 axis=cross(n,t);
          float2 xy=packed.ag*2.-1.;
          n=normalize(n*sqrt(saturate(1.-dot(xy,xy)))+t*xy.x-copysign(1.f,dot(axis,b))*axis*xy.y);
        }
      }
      float2 props=flags.y ? packed.br : float2(.1,.75);
      return {in.root,float4(a.rgb,1),float4(n*.5+.5,1),float4(flags.x? .6:.3,0,0,1),float4(props,0,1)};
    }
    fragment float4 projectDetail(Pixel in [[stage_in]],texture2d<float> color [[texture(0)]],
        depth2d<float,access::read> depth [[texture(2)]],constant float4x4 &inv [[buffer(1)]],
        constant uint2 &flags [[buffer(0)]]) {
      if(flags.x==2) {
        if(depth.read(uint2(in.p.xy))<in.p.z) discard_fragment();
        float4 tex=color.sample(tile,in.uv);
        return float4(.73,.82,.91,tex.a*.22);
      }
      float2 screen=in.p.xy/float2(depth.get_width(),depth.get_height());
      float4 w=inv*float4(screen*float2(2,-2)+float2(-1,1),depth.read(uint2(in.p.xy)),1);
      w/=w.w;
      float3 local=float3(dot(in.invX,w),dot(in.invY,w),dot(in.invZ,w));
      float4 c=color.sample(clampUV,local.yz*.5+.5);
      float edge=max(max(abs(local.x),abs(local.y)),abs(local.z));
      c.a*=.78*(1-smoothstep(.72,1.,edge));
      return c;
    }
    """
}
#endif
