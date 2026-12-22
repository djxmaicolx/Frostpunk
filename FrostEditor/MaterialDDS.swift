import Foundation
import simd

extension MaterialMap {
  // BC3. Elegir extremos sobre los colores del bloque para respetar también
  // gradientes opuestos entre metal y rugosidad. X tiene sus propios 3 bits.
  private func blocks(_ output: inout Data) {
    typealias RGB = SIMD3<Int32>
    func rgb565(_ v: RGB) -> UInt16 {
      let r = (v.x*31+127)/255, g = (v.y*63+127)/255, b = (v.z*31+127)/255
      return UInt16(r*2048+g*32+b)
    }
    func unpack(_ x: UInt16) -> RGB {
      let r = Int32(x>>11), g = Int32(x>>5 & 63), b = Int32(x & 31)
      return RGB(r*8+r/4,g*4+g/16,b*8+b/4)
    }
    func error(_ a: RGB, _ b: RGB) -> Int32 {
      let d = a &- b
      return d.x*d.x + d.y*d.y + d.z*d.z
    }
    var colors = Array(repeating:RGB.zero,count:16)
    var alpha = Array(repeating:0,count:16)
    var palette = Array(repeating:RGB.zero,count:4)
    var ramp = Array(repeating:0,count:8)
    for y in stride(from:0,to:height,by:4) {
      for x in stride(from:0,to:width,by:4) {
        var low = 255, high = 0
        for i in 0..<16 {
          let p = pixels[min(y+i/4,height-1)*width+min(x+i%4,width-1)]
          colors[i] = RGB(Int32(p.x),Int32(p.y),Int32(p.z))
          alpha[i] = Int(p.w)
          low = min(low,alpha[i])
          high = max(high,alpha[i])
        }
        var a = colors[0], b = a
        for _ in 0..<2 {
          var best: Int32 = -1
          for color in colors {
            let d = error(a,color)
            if d > best { best = d; b = color }
          }
          swap(&a,&b)
        }
        let c0 = max(rgb565(a),rgb565(b)), c1 = min(rgb565(a),rgb565(b))
        palette[0] = unpack(c0)
        palette[1] = unpack(c1)
        palette[2] = (palette[0] &* 2 &+ palette[1])/3
        palette[3] = (palette[1] &* 2 &+ palette[0])/3
        ramp[0] = high
        ramp[1] = low
        for i in 2..<8 { ramp[i] = ((8-i)*high+(i-1)*low)/7 }
        var normals = UInt64(high | low<<8)
        var values = UInt64(c0) | UInt64(c1)<<16
        for i in 0..<16 {
          var ci = 0, ai = 0
          for j in 1..<4 where error(colors[i],palette[j]) < error(colors[i],palette[ci]) { ci = j }
          for j in 1..<8 where abs(alpha[i]-ramp[j]) < abs(alpha[i]-ramp[ai]) { ai = j }
          normals |= UInt64(ai) << (16+i*3)
          values |= UInt64(ci) << (32+i*2)
        }
        withUnsafeBytes(of:normals.littleEndian) { output.append(contentsOf:$0) }
        withUnsafeBytes(of:values.littleEndian) { output.append(contentsOf:$0) }
      }
    }
  }

  func dds() -> Data {
    var header = [UInt32](repeating:0,count:32)
    let levels = Int.bitWidth - max(width,height).leadingZeroBitCount
    header[0] = 0x20534444
    header[1] = 124
    header[2] = 0xa1007
    header[3] = UInt32(height)
    header[4] = UInt32(width)
    header[5] = UInt32(width*height)
    header[7] = UInt32(levels)
    header[19] = 32
    header[20] = 4
    header[21] = 0x35545844
    header[27] = 0x401008
    var data = header.map(\.littleEndian).withUnsafeBytes { Data($0) }
    data.reserveCapacity(256+width*height*4/3)
    var map = self
    for i in 0..<levels {
      map.blocks(&data)
      if i+1 < levels { map = map.smaller() }
    }
    return data
  }
}
