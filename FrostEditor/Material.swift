import Accelerate
import Foundation
import ImageIO
import Metal
import simd

// Componentes de datos lineales. El alfa de _NOR es una coordenada, incluso cuando vale cero.
struct MaterialMap {
  typealias Pixel = SIMD4<UInt8>
  let width, height: Int
  var pixels: [Pixel]

  init(width: Int, height: Int, fill: Pixel = Pixel(191,128,25,128)) {
    self.width = width
    self.height = height
    pixels = Array(repeating: fill, count: width * height)
  }

  init(png: Data, packed: Bool) throws {
    guard let source = CGImageSourceCreateWithData(png as CFData,nil),
      let image = CGImageSourceCreateImageAtIndex(source,0,nil),
      (1...4096).contains(image.width), (1...4096).contains(image.height),
      image.bitsPerComponent == 8, image.bitsPerPixel == 32,
      image.colorSpace?.model == .rgb, image.byteOrderInfo != .order32Little,
      image.alphaInfo == .last || (!packed && image.alphaInfo == .noneSkipLast),
      let raw = image.dataProvider?.data, CFDataGetLength(raw) >= image.bytesPerRow * image.height,
      let start = CFDataGetBytePtr(raw)
    else { throw Problem(packed ? "Usa un PNG _NOR RGBA de 8 bits por canal." : "Usa un PNG de datos RGB o RGBA de 8 bits por canal.") }
    self.init(width:image.width,height:image.height)
    pixels.withUnsafeMutableBytes { dst in
      for y in 0..<height {
        dst.baseAddress!.advanced(by:y*width*4).copyMemory(from:start+y*image.bytesPerRow,byteCount:width*4)
      }
    }
    withExtendedLifetime(raw) {}
  }

  // Los cuatro canales se interpolan por separado, sin perfil de color ni premultiplicación.
  func scaled(_ w: Int, _ h: Int) throws -> MaterialMap {
    if width == w && height == h { return self }
    var out = MaterialMap(width:w,height:h)
    let status = pixels.withUnsafeBytes { src in
      out.pixels.withUnsafeMutableBytes { dst in
        var a = vImage_Buffer(data:UnsafeMutableRawPointer(mutating:src.baseAddress!), height:UInt(height), width:UInt(width), rowBytes:4*width)
        var b = vImage_Buffer(data:dst.baseAddress!, height:UInt(h), width:UInt(w), rowBytes:4*w)
        return vImageScale_ARGB8888(&a,&b,nil,vImage_Flags(kvImageNoFlags))
      }
    }
    guard status == kvImageNoError else { throw Problem("Error al ajustar el mapa de material.") }
    return out
  }

  static func byte(_ value: Float) -> UInt8 {
    UInt8(clamping:Int((value*127.5+127.5).rounded()))
  }
  static func vector(_ pixel: Pixel) -> SIMD3<Float> {
    let x = Float(pixel.w)/127.5-1, y = Float(pixel.y)/127.5-1
    return SIMD3(x,y,sqrt(max(0,1-x*x-y*y)))
  }
  static func make(_ asset: LocalAsset, _ files: [String:Data]) throws -> MaterialMap? {
    guard asset.hasMaterial else { return nil }
    func read(_ key: String, _ packed: Bool) throws -> MaterialMap? {
      if key.isEmpty { return nil }
      guard let png = files[key] else { throw Problem("Falta un mapa de " + asset.name) }
      return try MaterialMap(png:png,packed:packed)
    }
    let packed = asset.packedPBR == true
    let props = try read(asset.pbr,packed)
    let normal = try read(asset.normal ?? "",false)
    guard !packed || normal == nil else { throw Problem("El mapa _NOR ya incluye las normales.") }
    func side(_ a: Int?, _ b: Int?) -> Int {
      var n = 256
      while n < max(a ?? 0,b ?? 0) { n *= 2 }
      return n
    }
    let w = side(props?.width,normal?.width), h = side(props?.height,normal?.height)
    guard w*h <= 4096*2048 else { throw Problem("Reduce un lado del material a 2048 píxeles o menos.") }
    var result = MaterialMap(width:w,height:h)
    if let p = try props?.scaled(w,h) {
      if packed { result = p }
      else {
        for i in p.pixels.indices {
          result.pixels[i].x = p.pixels[i].y
          result.pixels[i].z = p.pixels[i].z
        }
      }
    }
    if let n = try normal?.scaled(w,h) {
      let sign: Float = asset.invertY == true ? -1 : 1
      for i in n.pixels.indices {
        let c = n.pixels[i]
        let v = simd_normalize(SIMD3(Float(c.x)-127.5, Float(c.y)-127.5, max(0,Float(c.z)-127.5)))
        result.pixels[i].w = byte(v.x)
        result.pixels[i].y = byte(sign*v.y)
      }
    }
    return result
  }

  func smaller() -> MaterialMap {
    let w = max(1,width/2), h = max(1,height/2)
    var out = MaterialMap(width:w,height:h)
    for y in 0..<h {
      for x in 0..<w {
        let j = y*2*width+x*2, k = j + (height>1 ? width : 0), step = width>1 ? 1 : 0
        let a = pixels[j], b = pixels[j+step], c = pixels[k], d = pixels[k+step]
        var n = Self.vector(a)+Self.vector(b)+Self.vector(c)+Self.vector(d)
        n = simd_length_squared(n)>1e-10 ? simd_normalize(n) : SIMD3(0,0,1)
        let r = (Int(a.x)+Int(b.x)+Int(c.x)+Int(d.x)+2)/4
        let m = (Int(a.z)+Int(b.z)+Int(c.z)+Int(d.z)+2)/4
        out.pixels[y*w+x] = Pixel(UInt8(r),Self.byte(n.y),UInt8(m),Self.byte(n.x))
      }
    }
    return out
  }

  func texture(_ gpu: MTLDevice, inspectorNormals: Bool = false) throws -> MTLTexture {
    let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba8Unorm,width:width,height:height,mipmapped:true)
    desc.storageMode = .shared
    desc.usage = .shaderRead
    guard let texture = gpu.makeTexture(descriptor:desc) else { throw Problem("Falta memoria para el material.") }
    var map = self
    for level in 0..<desc.mipmapLevelCount {
      let data = inspectorNormals ? map.pixels.map { p -> Pixel in
        Pixel(p.w,p.y,Self.byte(Self.vector(p).z),255)
      } : map.pixels
      data.withUnsafeBytes {
        texture.replace(region:MTLRegionMake2D(0,0,map.width,map.height),mipmapLevel:level,
                        withBytes:$0.baseAddress!,bytesPerRow:4*map.width)
      }
      if level+1 < desc.mipmapLevelCount { map = map.smaller() }
    }
    return texture
  }
}
