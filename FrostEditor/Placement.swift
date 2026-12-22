import Foundation

// Geometría XZ del proyecto. Los bloqueos se evalúan individualmente, incluso si se solapan.
enum Placement {
  typealias Point = [Double]
  typealias Ring = [Point]
  static func side(_ a: Point, _ b: Point, _ c: Point) -> Double {
    (b[0] - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (b[1] - a[1])
  }
  static func crosses(_ a: Point, _ b: Point, _ c: Point, _ d: Point) -> Bool {
    for k in 0...1 where max(a[k], b[k]) < min(c[k], d[k]) || max(c[k], d[k]) < min(a[k], b[k]) {
      return false
    }
    return side(a, b, c) * side(a, b, d) <= 0 && side(c, d, a) * side(c, d, b) <= 0
  }
  static func simple(_ r: Ring) -> Bool {
    guard r.count >= 3 else { return false }
    var area = 0.0
    for i in r.indices {
      let next = (i + 1) % r.count
      if r[i] == r[next] { return false }
      area += side(r[0], r[i], r[next])
      for j in (i + 1)..<r.count where j != next && (j + 1) % r.count != i {
        if crosses(r[i], r[next], r[j], r[(j + 1) % r.count]) { return false }
      }
    }
    return abs(area) > 0.00001
  }
  // Riscos contiene dos banderas distintas con las mismas coordenadas. Se conservan
  // sus identificadores y solo se unen para la prueba geométrica de simplicidad.
  static func valid(_ r: Ring, original: Ring?) -> Bool {
    if let source = original, source.count == r.count {
      let distinct = r.indices.filter { i in
        i == 0 || source[i] != source[i - 1] || r[i] != r[i - 1]
      }
      return simple(distinct.map { r[$0] })
    }
    return simple(r)
  }
  static func pointWarning(_ p: Point, _ zones: [Ring]) -> String? {
    for i in zones.indices.dropFirst() where inside(p, zones[i]) { return "Punto en bloqueo \(i)" }
    return inside(p, zones[0]) ? nil : "Punto exterior al perímetro"
  }
  static func inside(_ p: Point, _ r: Ring) -> Bool {
    var odd = false
    for i in r.indices {
      let a = r[i]
      let b = r[(i + 1) % r.count]
      if (a[1] > p[1]) != (b[1] > p[1])
        && p[0] < a[0] + (p[1] - a[1]) * (b[0] - a[0]) / (b[1] - a[1])
      {
        odd.toggle()
      }
    }
    return odd
  }
  static func edges(_ a: Ring, _ b: Ring) -> Bool {
    for i in a.indices {
      for j in b.indices where crosses(a[i], a[(i + 1) % a.count], b[j], b[(j + 1) % b.count]) {
        return true
      }
    }
    return false
  }
  static func overlap(_ a: Ring, _ b: Ring) -> Bool {
    inside(a[0], b) || inside(b[0], a) || edges(a, b)
  }
  static func warnings(_ o: Placed, _ zones: [Ring], _ objects: [Placed]) -> [String] {
    guard o.enabled && o.solid else { return [] }
    var result = [String]()
    let box = o.corners
    for i in zones.indices.dropFirst() where overlap(box, zones[i]) {
      result.append("Bloqueo \(i)")
    }
    if !inside(box[0], zones[0]) || edges(box, zones[0]) {
      result.append("Fuera del perímetro o en su borde")
    }
    for other in objects
    where other.id != o.id && other.enabled && other.solid && overlap(box, other.corners) {
      result.append("Solape con " + other.name)
    }
    return result
  }
}
