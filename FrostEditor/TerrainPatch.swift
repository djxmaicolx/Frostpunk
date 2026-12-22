import Foundation
import CoreGraphics
import ImageIO

// Se conserva la matriz de entrada con el trazo. El PNG original queda fuera del proyecto.
enum HeightSource: String, CaseIterable {
  case ridge = "Cordillera", basin = "Cuenca", plateau = "Meseta", png = "PNG de alturas"

  func samples(_ url: URL? = nil) throws -> Data {
    let n = 256
    if self == .png {
      guard let url, try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? Int.max <= 16_777_216
      else { throw Problem("El PNG debe ocupar como máximo 16 MiB.") }
      let data = try Data(contentsOf: url)
      try AssetCodec.validate(LocalAsset(name: url.lastPathComponent, png: true), data)
      guard let source = CGImageSourceCreateWithData(data as CFData, nil),
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil), image.width == image.height,
        image.alphaInfo == .none, image.colorSpace?.model == .monochrome,
        [8,16].contains(image.bitsPerComponent), image.bitsPerPixel == image.bitsPerComponent,
        let pixels = image.dataProvider?.data as Data?,
        pixels.count >= image.height*image.bytesPerRow
      else { throw Problem("Elige un PNG cuadrado en escala de grises, sin alfa, de hasta 4096 × 4096.") }
      // Leer las muestras directamente evita convertir el gris neutro según el perfil de color.
      let stride = image.bitsPerComponent/8
      let lowFirst = image.bitmapInfo.contains(.byteOrder16Little)
      var normalized = Data(capacity:n*n)
      for j in 0..<n {
        let v = Double(j)*Double(image.height-1)/255
        let y = Int(v), t = v-Double(y)
        for i in 0..<n {
          let u = Double(i)*Double(image.width-1)/255
          let x = Int(u), w = u-Double(x)
          func read(_ col: Int,_ row: Int) -> Double {
            let at = min(row,image.height-1)*image.bytesPerRow + min(col,image.width-1)*stride
            if stride == 1 { return Double(pixels[at]) }
            let hi = Int(pixels[at+(lowFirst ? 1:0)])
            let lo = Int(pixels[at+(lowFirst ? 0:1)])
            return Double(hi*256+lo)/257
          }
          let a = read(x,y)*(1-w)+read(x+1,y)*w
          let b = read(x,y+1)*(1-w)+read(x+1,y+1)*w
          normalized.append(UInt8((a*(1-t)+b*t).rounded()))
        }
      }
      return normalized
    }
    var samples = Data(capacity: n*n)
    for j in 0..<n {
      for i in 0..<n {
        let x = Double(i)/127.5-1, z = 1-Double(j)/127.5
        let r = hypot(x,z), a = atan2(z,x)
        let v: Double
        switch self {
        case .ridge:
          let axis = 0.62 + 0.09*sin(3*a) + 0.035*cos(7*a)
          v = exp(-pow((r-axis)/0.12,2)) * (0.72+0.18*cos(5*a)+0.1*sin(13*a))
        case .basin: v = -exp(-pow((r-0.52)/0.20,2))
        case .plateau: v = min(1,max(0,(0.78-r)*6)) * min(1,max(0,(r-0.22)*8))
        case .png: throw Problem("Falta el PNG.")
        }
        samples.append(UInt8((128 + 127*v).rounded()))
      }
    }
    return samples
  }
}

extension TerrainRenderer {
  // La parte superior de la imagen corresponde a +Z en Plano. Interpolación bilineal,
  // borde suavizado y reserva central opcional para el generador y las calles de inicio.
  static func stamp(_ bytes: inout Data, _ side: Int, _ p: TerrainProfile,
                    _ b: BrushStroke, _ field: HeightField) throws {
    // Un campo absoluto reinicia la altura de toda la escena, incluido el exterior.
    let absolute = field.absolute == true
    if absolute { bytes = Data(count:bytes.count) }
    let scale = Double(side)/(64*Double(p.model[0]))
    let x = (b.path[0][0]-Double(p.model[12]))*scale+Double(side)/2
    let y = (b.path[0][1]-Double(p.model[14]))*scale+Double(side)/2
    let r = field.span*scale/2
    let amplitude = Float(b.strength)*(absolute ? 2 : 1)/(p.model[5]*p.displacement)
    let reserve = field.keepCenter ? 15*scale : 0
    let left = absolute ? 0 : max(0,Int(floor(x-r))), right = absolute ? side : min(side,Int(ceil(x+r)))
    let top = absolute ? 0 : max(0,Int(floor(y-r))), bottom = absolute ? side : min(side,Int(ceil(y+r)))
    guard left < right, top < bottom else { return }
    try field.samples.withUnsafeBytes { src in
      let image = src.bindMemory(to: UInt8.self)
      try bytes.withUnsafeMutableBytes { raw in
        let heights = raw.bindMemory(to: Float16.self)
        for j in top..<bottom {
          if j % 32 == 0 { try Task.checkCancellation() }
          let dy = Double(j)+0.5-y
          let v = min(255,max(0,127.5*(1-dy/r)))
          let iy = min(254,Int(v)), fy = Float(v-Double(iy))
          for i in left..<right {
            let dx = Double(i)+0.5-x
            let edge = absolute ? 1 : (r-max(abs(dx),abs(dy)))/(r*0.08)
            let core = reserve > 0 ? (sqrt(dx*dx+dy*dy)-reserve)/(scale*6) : 1
            let weight = Float(min(1,edge,core))
            if weight <= 0 { continue }
            let u = min(255,max(0,127.5*(1+dx/r)))
            let ix = min(254,Int(u)), fx = Float(u-Double(ix))
            let k = iy*256+ix
            let a = Float(image[k])*(1-fx)+Float(image[k+1])*fx
            let c = Float(image[k+256])*(1-fx)+Float(image[k+257])*fx
            let delta = (a*(1-fy)+c*fy-128)/128*amplitude*weight
            let index = j*side+i
            heights[index] = Float16(min(1,max(-1,Float(heights[index])+delta)))
          }
        }
      }
    }
  }
}

enum TerrainPatch {
  static let limit = 48*1024*1024
  static func encode(_ folder: URL, _ map: MapFile, _ strokes: [BrushStroke]) throws -> Data {
    let dir = folder.appendingPathComponent(map.scene=="0d8ed6c5" ? "Terrain" : "Terrain/"+map.scene)
    let p = try JSONDecoder().decode(TerrainProfile.self, from: Data(contentsOf: dir.appendingPathComponent("terrain.json")))
    guard p.id == map.scene, p.sha == map.sha, p.model.count == 16, (1...32).contains(p.model[0]),
      (1...64).contains(p.model[5]), (1...32).contains(p.displacement),
      abs(p.model[12]) <= 10000, abs(p.model[14]) <= 10000
    else { throw Problem("La caché de terreno no corresponde a esta escena.") }
    var output = Data(("FTER01"+p.id+p.sha).utf8)
    for (name,tag) in [("height","H"),("layers","L"),("upper","U")] {
      if tag == "U" && !p.upper { continue }
      let height = tag=="H", size = height ? 4096 : 2048
      let selected = strokes.filter { !$0.mask && ($0.tool != .paint) == height }
      if selected.isEmpty { continue }
      let base = try Data(contentsOf: dir.appendingPathComponent(name+".bin"))
      guard base.count == size*size*(height ? 2 : 4) else { throw Problem("Textura de terreno incompleta.") }
      var edited = base
      for b in selected {
        if !height && !p.upper && b.material >= 9 {
          throw Problem("Los mapas de invierno exportan materiales del 1 al 9. Retira los trazos con capas del 10 al 16 o desactiva la exportación de terreno.")
        }
        try TerrainRenderer.paint(&edited,size,p,b)
      }
      if base == edited { continue }
      output.append(contentsOf: (tag+digest(base)+digest(edited)).utf8)
      if height && selected.contains(where: { $0.field?.absolute == true }) {
        // El campo se genera entero y no depende del relieve de partida.
        for value in [UInt32(1),0,UInt32(edited.count/2)] {
          withUnsafeBytes(of:value.littleEndian) { output.append(contentsOf:$0) }
        }
        output.append(edited)
      } else {
        try appendRuns(&output,base,edited,height)
      }
    }
    guard output.count > 78 else { throw Problem("Los trazos no han cambiado el terreno original. Revisa la posición y el material.") }
    return output
  }

  // Índices lineales sobre la textura sin cabecera. En materiales basta un byte por tramo.
  private static func appendRuns(_ output: inout Data, _ base: Data, _ edited: Data, _ height: Bool) throws {
    let countAt = output.count
    output.append(Data(count: 4))
    var runs: UInt32 = 0
    let width = height ? 2 : 4, n = base.count/width
    try base.withUnsafeBytes { a in
      try edited.withUnsafeBytes { b in
        let original = a.bindMemory(to: UInt16.self)
        let current = b.bindMemory(to: UInt16.self)
        func changed(_ i: Int) -> Bool {
          if height { return original[i] != current[i] }
          return original[2*i] != current[2*i] || original[2*i+1] != current[2*i+1]
        }
        var i = 0
        while i < n {
          if !changed(i) { i += 1; continue }
          let start = i
          i += 1
          while i < n && changed(i) && (height || current[2*i] == current[2*start]) { i += 1 }
          runs += 1
          guard runs <= 1_000_000, output.count+8+(height ? 2*(i-start) : 1) <= limit else {
            throw Problem("El relieve supera el límite de tramos o de 48 MiB. Reduce la extensión o el detalle.")
          }
          for value in [start,i-start] {
            withUnsafeBytes(of: UInt32(value).littleEndian) { output.append(contentsOf: $0) }
          }
          output.append(b.baseAddress!.advanced(by:start*width).assumingMemoryBound(to: UInt8.self),
                        count:height ? (i-start)*2 : 1)
        }
      }
    }
    withUnsafeBytes(of: runs.littleEndian) { output.replaceSubrange(countAt..<countAt+4, with: $0) }
  }
}
