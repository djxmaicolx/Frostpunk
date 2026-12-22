import Foundation
import ImageIO

enum AssetCodec {
  // Una malla de ciudad puede agrupar varios búferes de índices de 16 bits.
  static let cityMeshLimit = 250_000 * 96
  static func validate(_ asset: LocalAsset, _ data: Data) throws {
    let failure = Problem("Archivo de activo no válido · " + asset.name)
    guard (!asset.png || data.count <= 16_777_216), !asset.name.isEmpty, asset.name.count <= 255 else {
      throw failure
    }
    if asset.png {
      guard data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]),
        let image = CGImageSourceCreateWithData(data as CFData, nil),
        let meta = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [String: Any],
        let w = meta[kCGImagePropertyPixelWidth as String] as? Int,
        let h = meta[kCGImagePropertyPixelHeight as String] as? Int,
        (1...4096).contains(w), (1...4096).contains(h),
        CGImageSourceCreateImageAtIndex(image, 0, nil) != nil,
        CGImageSourceGetStatus(image) == .statusComplete
      else { throw failure }
    } else {
      // Triángulos independientes con posición, normal y UV en little endian.
      guard data.count > 0, data.count % 96 == 0, data.count <= cityMeshLimit else { throw failure }
      try data.withUnsafeBytes { buf in
        for v in buf.bindMemory(to: Float.self) where !v.isFinite || abs(v) > 10000 {
          throw failure
        }
      }
    }
  }
  static func bounds(_ data: Data) -> [Double] {
    data.withUnsafeBytes { buf in
      let a = buf.bindMemory(to: Float.self)
      var lo = SIMD2<Float>(repeating: .infinity)
      var hi = -lo
      for i in stride(from: 0, to: a.count, by: 8) {
        let p = SIMD2(a[i], a[i + 2])
        lo = SIMD2(min(lo.x, p.x), min(lo.y, p.y))
        hi = SIMD2(max(hi.x, p.x), max(hi.y, p.y))
      }
      return [Double(lo.x), Double(lo.y), Double(hi.x), Double(hi.y)]
    }
  }
}

// Las dos vistas usan el mismo generador que AUTO. La malla derivada no se guarda en el proyecto.
struct SnowCover {
  let mesh: Data
  let color, normal: UInt16

  static func make(_ input: Data, _ options: SnowSettings) throws -> SnowCover {
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: dir) }
    try input.write(to: dir.appendingPathComponent("input.mesh"))
    try encode(options).write(to: dir.appendingPathComponent("snow.json"))
    let task = Process(), pipe = Pipe()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
    task.arguments = ["-I","-B",EditorRuntime.code.appendingPathComponent("frostsnow.py").path,dir.path]
    task.environment = EditorRuntime.environment
    task.standardInput = FileHandle.nullDevice
    task.standardOutput = pipe
    task.standardError = pipe
    try task.run()
    let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    task.waitUntilExit()
    let values = output.split(whereSeparator: { $0.isWhitespace }).compactMap { UInt16($0) }
    guard task.terminationStatus == 0, values.count == 2, values.allSatisfy({ $0 > 0 }) else {
      if output.contains("SNOW_EMPTY") {
        throw Problem("Sin superficie expuesta para la nieve. Aumenta la pendiente o revisa las normales.")
      }
      throw Problem("No se pudo generar la cubierta · " + String(output.prefix(200)))
    }
    let bytes = try Data(contentsOf: dir.appendingPathComponent("snow.mesh"))
    guard !bytes.isEmpty, bytes.count <= 9600000, bytes.count % 96 == 0 else {
      throw Problem("Malla de nieve incompatible.")
    }
    return SnowCover(mesh:bytes, color:values[0], normal:values[1])
  }

  func blocks(_ rgb: UInt16, _ alpha: UInt8) -> Data {
    var data = Data()
    for _ in 0..<23 {
      data.append(contentsOf: [alpha,alpha-1,0,0,0,0,0,0])
      for value in [rgb,rgb-1] {
        data.append(UInt8(truncatingIfNeeded:value))
        data.append(UInt8(value >> 8))
      }
      data.append(contentsOf:[0,0,0,0])
    }
    return data
  }
}
