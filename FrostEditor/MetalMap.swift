import CoreGraphics
import Foundation
import Metal
import simd

// Conserva el encuadre de referencia y amplía el campo visible por el eje que tenga espacio.
struct MetalViewport: Equatable {
  static let reference = CGSize(width: 1512, height: 982)
  static func scale(in size: CGSize) -> CGFloat {
    min(size.width / reference.width, size.height / reference.height)
  }

  let width, height: Int
  init(fitting size: CGSize) {
    let panel = CGSize(width: max(1, size.width), height: max(1, size.height))
    // Mantener la resolución original en el centro y acotar el coste de las texturas en pantallas grandes.
    let density = min(1 / Self.scale(in: panel), 2560 / panel.width, 1440 / panel.height)
    width = max(1, Int((panel.width * density).rounded()))
    height = max(1, Int((panel.height * density).rounded()))
  }
}

// La imagen, la selección y la retícula usan la misma transformación, incluso en vista cenital.
struct MetalProjection {
  typealias V = SIMD4<Float>
  let vp: simd_float4x4, right, up, forward, cameraWorld: V
  let focal: SIMD2<Float>, middle: Float
  init(_ view: TerrainViewpoint, _ profile: TerrainProfile?, size: CGSize = MetalViewport.reference) {
    let camera = profile?.camera ?? [0, 8, 0.8, 491, 914, 0, 0, 491]
    let angle = (camera[0] + view.turn) * Float.pi / 180
    let c = cos(angle)
    let s = sin(angle)
    let pitch = view.pitch ?? camera[2]
    let flat = sqrt(1 - pitch * pitch)
    let eye = V(s * flat, pitch, -c * flat, 0)
    let center = V(camera[5] + view.x, view.height, camera[6] + view.z, 0)
    let distance = camera[4] / camera[1] / view.zoom
    forward = -eye
    right = V(c, 0, s, 0)
    up = V(-s * pitch, flat, c * pitch, 0)
    cameraWorld = center + eye * distance + V(0, 0, 0, 1)
    let rowW = forward + V(0, 0, 0, distance - simd_dot(forward, center))
    let scale = MetalViewport.scale(in: size)
    let halfWidth = Float(size.width / (2 * scale))
    let halfHeight = Float(size.height / (2 * scale))
    focal = SIMD2(camera[4] / halfWidth, camera[4] / halfHeight)
    middle = (camera[3] - (view.opticalCenter ?? camera[7])) / halfHeight
    let rowX = (right - V(0, 0, 0, simd_dot(right, center))) * focal.x
    let rowY = (up - V(0, 0, 0, simd_dot(up, center))) * focal.y + rowW * middle
    vp = simd_float4x4(rows: [rowX, rowY, rowW * 1.000125 - V(0, 0, 0, 0.5), rowW])
  }

  func screen(_ p: [Double], height: Float, size: CGSize) -> CGPoint? {
    let q = vp * V(Float(p[0]), height, Float(p[1]), 1)
    guard q.w > 0.5, q.z <= q.w else { return nil }
    return CGPoint(
      x: Double(1 + q.x / q.w) * size.width / 2, y: Double(1 - q.y / q.w) * size.height / 2)
  }
  func ray(_ point: CGPoint, size: CGSize) -> V {
    let dx = (Float(2 * point.x / size.width) - 1) / focal.x
    let dy = (1 - Float(2 * point.y / size.height) - middle) / focal.y
    return forward + right * dx + up * dy
  }
  func plane(_ point: CGPoint, height: Float, size: CGSize) -> [Double]? {
    let d = ray(point, size: size)
    guard abs(d.y) > 0.00001 else { return nil }
    let t = (height - cameraWorld.y) / d.y
    guard t > 0.5 && t < 4000 else { return nil }
    let p = cameraWorld + d * t
    let pos = [Double(p.x), Double(p.z)]
    return validPosition(pos) ? pos : nil
  }
}

struct MetalGround {
  let profile: TerrainProfile
  let bytes: Data
  func height(_ x: Float, _ z: Float) -> Float {
    let model = profile.model
    let u = min(4094.999, max(0, (x - model[12]) * 64 / model[0] + 2047.5))
    let v = min(4094.999, max(0, (z - model[14]) * 64 / model[10] + 2047.5))
    let i = Int(u)
    let j = Int(v)
    let a = u - Float(i)
    let b = v - Float(j)
    return bytes.withUnsafeBytes { raw in
      let buffer = raw.bindMemory(to: Float16.self)
      let k = j * 4096 + i
      let low = Float(buffer[k]) * (1 - a) + Float(buffer[k + 1]) * a
      let high = Float(buffer[k + 4096]) * (1 - a) + Float(buffer[k + 4097]) * a
      return model[13] + (low * (1 - b) + high * b) * profile.displacement * model[5]
    }
  }
  func height(_ p: [Double]) -> Float { height(Float(p[0]), Float(p[1])) }

  // Recorrer sólo el tramo del rayo que atraviesa el volumen del mapa.
  func intersection(_ camera: MetalProjection, _ point: CGPoint, size: CGSize) -> [Double]? {
    let d = camera.ray(point, size: size)
    let eye = camera.cameraWorld
    let m = profile.model
    var near: Float = 0.5
    var far: Float = 4000
    for i in 0...2 {
      let span = m[i * 5] * (i == 1 ? profile.displacement : 32)
      let center = m[12 + i]
      if abs(d[i]) < 0.000001 {
        if abs(eye[i] - center) > span { return nil }
        continue
      }
      let a = (center - span - eye[i]) / d[i]
      let b = (center + span - eye[i]) / d[i]
      near = max(near, min(a, b))
      far = min(far, max(a, b))
    }
    guard near < far else { return nil }
    func above(_ t: Float) -> Bool {
      let p = eye + d * t
      return p.y > height(p.x, p.z)
    }
    let initial = above(near)
    let step: Float = 0.45 / simd_length(d)
    while near < far {
      var end = min(near + step, far)
      if above(end) != initial {
        for _ in 0..<12 {
          let mid = (near + end) / 2
          if above(mid) == initial { near = mid } else { end = mid }
        }
        let p = eye + d * end
        return [Double(p.x), Double(p.z)]
      }
      near = end
    }
    return nil
  }
}

// El índice cero corresponde al fondo. Cada fotograma conserva sus propios identificadores.
struct MetalSelection {
  let camera: MetalProjection
  let ids: [String]
  let texture: MTLTexture
  let scores: [String:UInt32]
  func anchor(_ id: String, size: CGSize) -> CGPoint? {
    guard let score = scores[id] else { return nil }
    let i = Int(score & 0x3fffff)
    return CGPoint(x: (CGFloat(i % texture.width) + 0.5) * size.width / CGFloat(texture.width),
                   y: (CGFloat(i / texture.width) + 0.5) * size.height / CGFloat(texture.height))
  }
  func hit(_ point: CGPoint, size: CGSize) -> String? {
    guard CGRect(origin: .zero, size: size).contains(point) else { return nil }
    let x = Int(point.x * Double(texture.width) / size.width)
    let y = Int(point.y * Double(texture.height) / size.height)
    var id: UInt32 = 0
    texture.getBytes(&id, bytesPerRow: 4, from: MTLRegionMake2D(x, y, 1, 1), mipmapLevel: 0)
    return id > 0 && id <= ids.count ? ids[Int(id) - 1] : nil
  }
}
