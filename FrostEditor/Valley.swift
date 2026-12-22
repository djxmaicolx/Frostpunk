import Foundation

// Boceto 1 de Un Nuevo Mundo. El eje longitudinal avanza del noroeste al sureste.
enum Valley {
  static let base = "fb7bd11e"
  static let title = "El Valle Perdido"
  static let warning = "Novena ficha experimental · 0.5 · Comprueba el selector sin iniciar una ciudad. Conserva los ocho mapas."
  static func width(_ u: Double) -> Double {
    111 + 17*cos(u/35) - 12*sin(u/23) - 0.00155*u*u
  }
  static func bend(_ u: Double) -> Double { 15*sin(u/45) + 6*sin(u/20) }
  static func point(_ u: Double, _ v: Double, _ center: [Double]) -> [Double] {
    let w = v + bend(u)
    return [center[0]+(w+u)/sqrt(2),center[1]+(w-u)/sqrt(2)]
  }

  static func relief(flat: Bool, center: [Double]) -> BrushStroke {
    var samples = Data(repeating:128,count:65536)
    if !flat {
      for j in 0..<256 {
        for i in 0..<256 {
          let x = Double(i)*500/255-250, z = 250-Double(j)*500/255
          let u = (x-z)/sqrt(2), v = (x+z)/sqrt(2)-bend(u)
          let w = max(28,width(u))+3*sin(u/6)+2*cos(u/4)
          let wall = max(abs(v)-w,abs(u)-213)
          let edge = min(1,max(0,wall/42))
          let ridge = 0.61 + 0.18*sin(u/15+v/10) + 0.11*cos(u/8-v/21)
          let rock = 0.075*sin(x/4)*cos(z/5)+0.04*sin(x/2+z/3)
          let r = hypot(u-109,v-103)
          let crater = 0.31*exp(-pow((r-24)/6,2))-0.46*exp(-pow(r/17,2))
          let level = edge*edge*(3-2*edge)*(ridge+rock) + crater
          samples[j*256+i] = UInt8(clamping:Int((128+127*level).rounded()))
        }
      }
    }
    let field = HeightField(samples:samples,span:500,keepCenter:false,absolute:true)
    return BrushStroke(tool:.raise,radius:1,strength:10,material:0,path:[center],field:field)
  }

  static func layout(_ engine: Engine, _ city: City) throws -> MapFile {
    var map = MapFile(scene:city.id,sha:city.sha)
    let center = Polar(engine.construction,city,map,"Endurance").center
    var design = MapDesign()
    // Dos orillas, con cierre en los collados. El centro y la red de arranque siguen juntos.
    var ring = [[Double]]()
    for sign in [1.0,-1.0] {
      for j in 0...26 {
        let u = sign*Double(j*15-195)
        ring.append(point(u,sign*(width(u)-11),center))
      }
    }
    let ship = Placed(id:"28907536-8A1B-461A-88AF-6F86B9C9A917",asset:Landship.id,name:"Acorazado varado",
                      pos:point(-75,0,center),rotation:-45,scale:0.72,footprint:Landship.bounds)
    design.objects=[ship]
    design.zones=[ring,ship.corners]
    let camps:[(Double,Double,Double)]=[(-125,-23,18),(-53,65,21),(76,-52,19),(5,84,20)]
    var counts=[String:Int]()
    for marker in city.points where marker.local != true {
      let group=marker.kind=="Árboles" ? marker.kind : marker.kind+String(marker.mask ?? 0)
      let n=counts[group,default:0]
      counts[group]=n+1
      let u,v: Double
      switch marker.kind {
      case "Árboles":
        let (a,b,r)=camps[n%4]
        let t=Double(n/4)*2.39996323
        let radius=r*sqrt((Double(n/4)+0.5)/326)
        u=a+radius*cos(t); v=b+radius*sin(t)
      case "Veta de carbón": u = -161; v = n%2==0 ? 21 : -20
      case "Mineral de hierro": u=157; v = n%2==0 ? -19 : 21
      case "Madera subterránea": u = n%2==0 ? -127 : 97; v = n%2==0 ? 30 : -43
      case "Acero":
        // La pila de Constructores comparte los bits bajos 3 a 5 y conserva bits altos activos.
        let steel:[(Double,Double)] = [(-52,-45),(-30,-75),(-7,-80),(-54,-70),(-76,-50)]
        guard steel.indices.contains(n) else { throw Problem("Distribución de acero desconocida.") }
        let site = (marker.mask ?? 0) & 63 == 56 ? (125.0,-24.0) : steel[n]
        u=site.0; v=site.1-bend(u)
      case "Carbón","Madera":
        let angle = marker.kind=="Carbón" ? Double(n)*0.25 : 4.12+Double(n)*0.275
        u=57*cos(angle); v=57*sin(angle)-bend(u)
      case "Restos": u=78+Double(n%4)*16; v=24+Double(n/4)*14
      default: continue
      }
      let target=point(u,v,center)
      guard Placement.inside(target,ring), !Placement.inside(target,ship.corners) else {
        throw Problem("Fuera de la zona útil · "+marker.kind+" "+String(n)+" "+String(describing:target))
      }
      try map.move(marker,to:target)
    }
    let key="f3afc41c"
    guard let footprint=engine.footprints[key] else { throw Problem("Falta la huella del puesto.") }
    design.objects.append(Placed(id:"ADD24DE4-9348-4AF3-88BA-E7678C06E987",asset:key,
      name:"Puesto de recolección",pos:point(37,2,center),footprint:footprint))
    map.setDesign(design)
    map = try map.fittingBuildings(engine.construction,city,"Endurance")
    var connected=map.layout
    connected.streets=try Polar(engine.construction,city,map,"Endurance").frontage()
    map.setDesign(connected)
    try Polar(engine.construction,city,map,"Endurance").validateStreets()
    return map
  }
}
