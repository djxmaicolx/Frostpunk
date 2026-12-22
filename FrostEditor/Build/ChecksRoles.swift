// Modelo original de prueba. Un único sector de Casa en la calle central de Un nuevo hogar.
import AppKit
import simd

@main struct ChecksRoles {
  static func cabin() throws -> (Data, Data) {
    typealias V = SIMD3<Float>
    var floats = [Float]()
    func triangle(_ a: V, _ b: V, _ c: V, _ color: Int) {
      let n = simd_normalize(simd_cross(b-a,c-a))
      for (i,p) in [a,b,c].enumerated() {
        let u = (Float(color)+(i == 1 ? 0.8 : 0.2))/8
        floats += [p.x,p.y,p.z,n.x,n.y,n.z,u,i == 2 ? 0.8 : 0.2]
      }
    }
    func box(_ center: V, _ size: V, _ color: Int, _ angle: Float = 0) {
      func point(_ i: Int) -> V {
        let p = V(i&1 == 0 ? -0.5 : 0.5,i&2 == 0 ? -0.5 : 0.5,i&4 == 0 ? -0.5 : 0.5)*size
        return center + V(p.x,p.y*cos(angle)-p.z*sin(angle),p.z*cos(angle)+p.y*sin(angle))
      }
      for face in [[0,2,3,1],[4,5,7,6],[0,4,6,2],[1,3,7,5],[2,6,7,3],[0,1,5,4]] {
        let v = face.map(point)
        triangle(v[0],v[1],v[2],color)
        triangle(v[0],v[2],v[3],color)
      }
    }
    box(V(0,0.2,0),V(7.7,1.3,6.6),0)
    box(V(0,2.4,0),V(7.4,3.8,6.2),1)
    for i in 1...8 { box(V(0,0.6+Float(i)*0.43,0),V(7.43,0.055,6.23),2) }
    for sign: Float in [-1,1] {
      let x = sign*3.7
      let a = V(x,4.24,-3.1), b = V(x,6.42,0), c = V(x,4.24,3.1)
      if sign>0 { triangle(a,b,c,1) } else { triangle(c,b,a,1) }
      box(V(0,5.25,sign*1.78),V(8.5,0.35,4.55),3,sign*0.61)
      for z: Float in [-2,2] {
        box(V(x,2.48,z),V(0.17,1.7,1.55),2)
        box(V(x*1.01,2.48,z),V(0.16,1.38,1.23),4)
        box(V(x*1.02,2.48,z),V(0.15,1.43,0.09),2)
        box(V(x*1.02,2.48,z),V(0.15,0.09,1.3),2)
        box(V(sign*2.7,2.4,z*1.56),V(1.35,1.42,0.15),4)
      }
      for z: Float in [-3.1,3.1] { box(V(x,2.41,z),V(0.25,3.9,0.25),2) }
    }
    box(V(-3.78,1.88,0),V(0.25,2.95,1.54),2)
    box(V(-4.11,0.25,0),V(1.1,0.47,2),0)
    box(V(1.85,5.95,1.37),V(0.98,3.05,0.95),5)
    box(V(1.85,7.44,1.37),V(1.22,0.27,1.2),0)
    let colors = [0x514b48,0x965736,0x402c24,0x334553,0xffbc53,0x713b29,0x564f43,0xf2eee6]
    let image=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:128,pixelsHigh:128,bitsPerSample:8,
      samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    for y in 0..<128 {
      for x in 0..<128 {
        let rgb=colors[x/16]
        let pixel=image.bitmapData!+y*image.bytesPerRow+x*4
        for j in 0..<3 {pixel[j]=UInt8((rgb>>(16-j*8))&255)}
        pixel[3]=255
      }
    }
    return (floats.withUnsafeBytes {Data($0)},image.representation(using:.png,properties:[:])!)
  }

  static func main() throws {
    let output=URL(fileURLWithPath:CommandLine.arguments[1])
    let engine=try Engine(EditorRuntime.cache)
    let city=engine.maps.first { $0.id=="13c36b98" }!
    let scene=MapFile(scene:city.id,sha:city.sha)
    let grid=Polar(engine.construction,city,scene,"Endurance")
    let id="casa_del_anillo"
    let project=Project(profile:engine.catalog.profile,mods:[id:Mod()])
    let (mesh,image)=try cabin()
    let paint=LocalAsset(name:"Madera y pizarra",png:true)
    let asset=LocalAsset(name:"Casa del anillo",png:false,albedo:paint.id,snow:SnowSettings())
    var extra=Extras(name:"Casa del anillo")
    extra.assets=[asset,paint]
    let house=Placed(asset:asset.id,name:asset.name,pos:grid.point(19,0),footprint:AssetCodec.bounds(mesh),
                     role:ObjectRole(kind:.housing,template:ObjectRole.house))
    let fitted=try grid.snap(house,turn:0,search:true)
    precondition(grid.warnings(fitted).isEmpty && fitted.polar?.ring == 0)
    extra.instances=[fitted]
    let work=ModWorkspace(project:project,active:id,map:scene,mode:"Endurance",extras:extra,
                          binaries:[asset.id:mesh,paint.id:image])
    let path=output.appendingPathComponent("Casa del anillo.frostmod")
    _=try work.save(path,engine,previous:nil)
    let copy=try ModWorkspace.open(path,engine).0
    let files=try copy.cookFiles(engine)
    let prefix="Mods/"+id+"/"
    let manifest=try JSONSerialization.jsonObject(with:files[prefix+"mod.json"]!) as! [String:Any]
    precondition(manifest["framework"] as? String==">=0.5")
    let map=try JSONDecoder().decode(MapFile.self,from:files[prefix+"Maps/"+id+".frostdesign.json"]!)
    let instance=map.layout.objects[0]
    precondition(instance.role==fitted.role && instance.polar==fitted.polar && instance.asset.hasPrefix("ff_static_"))
    print(city.name("Endurance"),fitted.pos,fitted.polar!)
    print(try runCook(engine.folder,files,.zip,output.appendingPathComponent("Casa del anillo.zip")))
  }
}
