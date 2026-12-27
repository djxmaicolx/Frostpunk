import Metal
import simd

struct BuildersSprite: Decodable {
  struct Particle: Decodable {
    let fog: Bool
    let basis: [Float]
    let extent, velocity, variation: SIMD3<Float>
    let life, rate, rotation: Float
    let frames: SIMD2<Float>
    let times, sizes: SIMD4<Float>
    let colors: [SIMD4<Float>]
  }
  let root, texture: String
  let p: SIMD3<Float>
  let size: SIMD2<Float>
  let tint: SIMD4<Float>
  let gain: Float
  let particle: Particle?
  let opacityOnly: Bool?
}

// Un lote por textura. Edad y posición se calculan en la GPU sin regenerar las partículas.
#if !FROST_EDITOR_APP
struct BuildersEffects {
  typealias V = SIMD4<Float>
  private struct Batch {
    let fog: Bool
    let texture: MTLTexture
    let buffer: MTLBuffer
    let count: Int
  }
  private let batches: [Batch]
  private let pipeline: MTLRenderPipelineState
  init(
    _ gpu: MTLDevice, _ sources: [BuildersSprite], _ maps: [String: MTLTexture],
    _ changes: BuildersChanges, _ pipeline: MTLRenderPipelineState
  ) throws {
    self.pipeline = pipeline
    var groups = [Batch]()
    let visible = sources.filter { !changes.hidden.contains($0.root) }
    let textures = Dictionary(grouping: visible) {
      $0.texture + ($0.particle?.fog == true ? "F" : "E")
    }
    let invalid = Problem("Emisor de la escena inválido.")
    for key in textures.keys.sorted() {
      guard let list = textures[key], let first = list.first, let map = maps[first.texture] else {
        throw invalid
      }
      let fog = list.first?.particle?.fog == true
      var values = [V]()
      for s in list {
        let q = s.particle
        guard fog == (q?.fog == true) else { throw invalid }
        if let q {
          guard q.basis.count == 12, q.colors.count == 4, q.life > 0,
            (0.01...512).contains(q.life * q.rate), q.frames.x >= 1, q.frames.y >= 1,
            q.times.x == 0, q.times.w == 1, q.times.y > 0, q.times.z < 1, q.times.z > q.times.y
          else { throw invalid }
        }
        let count = max(1, Int(((q?.life ?? 1) * (q?.rate ?? 1)).rounded()))
        let position = V(s.p, 0) + changes.shift(s.root)
        for i in 0..<count {
          var p = position
          p.w = Float(i) / Float(count)
          var v = SIMD3<Float>.zero
          let seed = Float(values.count / 11 + 1)
          if let q {
            func sample(_ a: Float) -> Float {
              let n = sin(seed * a) * 43758.5453
              return n - floor(n) - 0.5
            }
            let d = SIMD3(sample(3.12), sample(14.3), sample(41.8)) * q.extent
            let speed = q.velocity + SIMD3(sample(9.1), sample(1.7), sample(23.3)) * 2 * q.variation
            for j in 0..<3 {
              let axis = SIMD3(q.basis[4 * j], q.basis[4 * j + 1], q.basis[4 * j + 2])
              p += V(axis * d[j], 0)
              v += axis * speed[j]
            }
          }
          values.append(p)
          values.append(V(v, q?.life ?? 1))
          values.append(V(s.size.x, s.size.y, q?.rotation ?? 0, seed))
          values.append(
            V(
              q?.frames.x ?? 1, q?.frames.y ?? 1, s.gain,
              (fog ? 1 : 0) + (s.opacityOnly == true ? 2 : 0)))
          values.append(s.tint)
          values.append(q?.times ?? V(0, 0.3, 0.7, 1))
          values.append(q?.sizes ?? V(repeating: 1))
          values += q?.colors ?? Array(repeating: V(repeating: 1), count: 4)
        }
      }
      let buffer = try requireMetal(gpu.makeBuffer(bytes: values, length: values.count * 16))
      groups.append(Batch(fog: fog, texture: map, buffer: buffer, count: values.count / 11))
    }
    batches = groups
  }

  func draw(
    _ cb: MTLCommandBuffer, _ output: MTLTexture, _ depth: MTLTexture,
    _ vp: simd_float4x4, _ right: V, _ up: V, _ layers: Set<BuildersLayer>, _ seconds: Float,
    _ snowfall: MTLRenderPipelineState, _ weather: SnowField.Profile.Weather?,
    _ focus: V, _ projection: MetalProjection, _ view: TerrainViewpoint
  ) throws {
    guard layers.contains(.mist) || layers.contains(.effects) else {
      return
    }
    let p = MTLRenderPassDescriptor()
    p.colorAttachments[0].texture = output
    p.colorAttachments[0].loadAction = .load
    p.colorAttachments[0].storeAction = .store
    let e = try requireMetal(cb.makeRenderCommandEncoder(descriptor: p))
    e.setRenderPipelineState(pipeline)
    let smoke: Float = weather == nil ? 1 : (view.hour == "00" ? 0.6 : 0.105)
    e.vertexBlock([vp[0], vp[1], vp[2], vp[3], right, up, V(seconds, smoke, 0, 0)], 0)
    e.setFragmentTexture(depth, index: 1)
    for b in batches
    where b.fog ? layers.contains(.mist) : layers.contains(.site) && layers.contains(.effects) {
      e.setVertexBuffer(b.buffer, offset: 0, index: 1)
      e.setFragmentTexture(b.texture, index: 0)
      e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: b.count)
    }
    if layers.contains(.effects),let rain=view.trialPrecipitation,let distance=rain.rainDepth {
      // Emisor de cámara: partículas por segundo × tiempo de vida medio.
      let box=V(projection.focal.x,projection.focal.y,distance,1)
      let wind=V(rain.velocity,rain.variation)
      e.setRenderPipelineState(snowfall)
      e.vertexBlock([vp[0],vp[1],vp[2],vp[3],right,up,V(seconds,rain.life,0.38,0),
                     projection.cameraWorld,box,wind],0)
      e.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:4,instanceCount:Int((rain.rate*rain.life).rounded()))
    } else if layers.contains(.effects), weather != nil || view.trialPrecipitation != nil || view.climate.snow > 0 {
      // En la prueba el reloj elige el emisor. En diseño manda el control de nieve.
      let life = view.trialPrecipitation?.life ?? weather?.life ?? 3
      let rate = view.trialPrecipitation?.rate ?? weather?.rate ?? 177
      let extra:Float = view.trialPrecipitation == nil ? Float(view.climate.snow):0
      let base: Float = (view.trialPrecipitation == nil && weather == nil) ? 0 : 1
      let count = Int(rate * life * (base + extra*7))
      let box = weather?.size ?? SIMD3<Float>(311,30,311)
      let opacity = (weather?.opacity.z ?? 0.5) * (view.hour == "00" ? 0.45 : 0.8)
      let wind = view.trialPrecipitation?.velocity ?? weather?.velocity ?? SIMD3<Float>(12,2,2)
      e.setRenderPipelineState(snowfall)
      e.vertexBlock([vp[0],vp[1],vp[2],vp[3],right,up,V(seconds,life,opacity,extra),
                     focus,V(box,0),V(wind,0)],0)
      if count>0 {e.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:4,instanceCount:count)}
    }
    e.endEncoding()
  }

  static let shader = """
    struct SnowView { float4x4 vp; float4 right, up, clock, center, box, wind; };
    struct Flake { float4 p [[position]]; float2 uv; float opacity; };
    vertex Flake flakeVertex(uint id [[vertex_id]], uint instance [[instance_id]],
        constant SnowView &v [[buffer(0)]]) {
      float seed=float(instance)+1.;
      float3 rnd=fract(sin(seed*float3(13.13,71.25,8.17))*43758.54);
      if(v.box.w>0.) {
        float life=v.clock.y+v.wind.w*(2.*fract(seed*.618033989)-1.);
        float age=fract(v.clock.x/life+rnd.z);
        float3 front=cross(v.right.xyz,v.up.xyz);
        float distance=v.box.z*(.7+.6*rnd.y);
        float2 offset=(float2(rnd.x,fract(seed*.41421356))*2.-1.)*distance/v.box.xy;
        float3 pos=front*distance+v.right.xyz*offset.x+v.up.xyz*offset.y;
        pos+=v.wind.xyz*((age-.5)*life);
        // Estela durante una exposición breve. El ancho se orienta hacia el observador.
        float3 side=cross(pos,v.wind.xyz);
        side=dot(side,side)>.00001 ? normalize(side):v.right.xyz;
        float2 uv=float2(id&1,id>>1)*2.-1.;
        float3 streak=side*(.006*uv.x)+v.wind.xyz*(.009*uv.y);
        float fade=smoothstep(.22,.72,dot(pos,front)/v.box.z)*smoothstep(0.,.15,min(age,1.-age));
        float3 p=v.center.xyz+pos+streak;
        return {v.vp*float4(p,1),uv,v.clock.z*fade};
      }
      float t=v.clock.x, age=fract(t/v.clock.y+rnd.z);
      float3 span=v.box.xyz;
      float3 speed=float3(v.wind.x*.39,-abs(v.wind.y)*(1.+rnd.y),v.wind.z);
      float3 world=rnd*span+speed*(t*(.65+rnd.x*.4));
      world.x+=.45*sin(seed+t*1.6);
      float3 center=v.center.xyz+float3(0,span.y*.5,0);
      float3 relative=fract((world-center)/span+.5)-.5;
      world=center+relative*span;
      float size=(.095+.16*rnd.x)*(1.+v.clock.w*.45);
      float2 uv=float2(id&1,id>>1)*2.-1.;
      world+=size*(v.right.xyz*uv.x+v.up.xyz*uv.y);
      float fade=1.-smoothstep(.38,.5,max(abs(relative.x),max(abs(relative.y),abs(relative.z))));
      return {v.vp*float4(world,1),uv,v.clock.z*fade*smoothstep(0.,.16,min(age,1.-age))};
    }
    fragment float4 flakeColor(Flake f [[stage_in]],depth2d<float,access::read> z [[texture(1)]]) {
      if(f.p.z>z.read(uint2(f.p.xy))) discard_fragment();
      return float4(.88,.94,1.,f.opacity*(1.-smoothstep(.03,1.,dot(f.uv,f.uv))));
    }
    struct Sprite { float4 p, velocity, size, atlas, tint, times, sizes, colors[4]; };
    struct View { float4x4 vp; float4 right, up, clock; };
    struct Billboard { float4 p [[position]]; float2 uv; float4 tint; float soft; };
    vertex Billboard emitSprite(uint id [[vertex_id]], uint instance [[instance_id]],
        constant View &view [[buffer(0)]],device const Sprite *sprites [[buffer(1)]]) {
      Sprite s=sprites[instance];
      float life=s.velocity.w, age=fract(s.p.w+view.clock.x/life);
      int i=int(age>s.times.y)+int(age>s.times.z);
      float blend=(age-s.times[i])/(s.times[i+1]-s.times[i]);
      float size=mix(s.sizes[i],s.sizes[i+1],blend);
      float4 tint=s.tint*mix(s.colors[i],s.colors[i+1],blend);
      tint.rgb*=sqrt(s.atlas.z);
      if(s.atlas.w==2.) tint.a*=view.clock.y;
      float2 uv=float2(id&1,id>>1);
      float2 xy=(uv-.5)*float2(1,-1)*s.size.xy*size;
      float angle=(s.size.z*0.017453293f)*age*life+(fmod(s.atlas.w,2.f)>0?s.size.w*2.4:0.);
      float2 r=float2(cos(angle),sin(angle));
      xy=float2(dot(xy,r*float2(1,-1)),dot(xy,r.yx));
      float3 pos=s.p.xyz+s.velocity.xyz*age*life+view.right.xyz*xy.x+view.up.xyz*xy.y;
      float frame=floor(age*s.atlas.x*s.atlas.y);
      uv=(float2(fmod(frame,s.atlas.x),floor(frame/s.atlas.x))+mix(.005f,.995f,uv))/s.atlas.xy;
      return {view.vp*float4(pos,1),uv,tint,s.atlas.w};
    }
    fragment float4 spriteColor(Billboard b [[stage_in]],texture2d<float> image [[texture(0)]],
          depth2d<float,access::read> z [[texture(1)]]) {
      float4 tex=image.sample(clampUV,b.uv);
      if(b.soft>=2.) tex.rgb=float3(.51,.57,.65);
      float delta=z.read(uint2(b.p.xy))-b.p.z;
      if(delta<0.) discard_fragment();
      float falloff=saturate(delta*2./(b.p.w*b.p.w*(fmod(b.soft,2.f)>0?2.5:.12)));
      return float4(tex.rgb*b.tint.rgb,tex.a*b.tint.a*falloff);
    }
    """
}
#endif
