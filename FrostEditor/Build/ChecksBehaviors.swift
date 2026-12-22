// Genera proyectos editables desde JSON y verifica el ciclo de autoría real.
import AppKit
import simd

@main struct ChecksBehaviors {
    typealias V = SIMD3<Float>
    static func vessel() throws -> (Data, Data) {
        var floats = [Float]()
        func triangle(_ a:V,_ b:V,_ c:V,_ color:Int) {
            let n = simd_normalize(simd_cross(b-a,c-a))
            for (i,p) in [a,b,c].enumerated() {
                floats += [p.x,p.y,p.z,n.x,n.y,n.z,(Float(color)+(i==1 ? 0.8:0.2))/8,i==2 ? 0.8:0.2]
            }
        }
        func tube(_ start:V,_ stop:V,_ r:Float,_ color:Int,_ sides:Int = 24,_ taper:Float = 1) {
            let axis = simd_normalize(stop-start)
            let u = simd_normalize(simd_cross(axis,abs(axis.x)>0.9 ? V(0,0,1):V(1,0,0)))
            let v = simd_cross(axis,u)
            func point(_ i:Int)->V {
                let t = Float(i)*2*Float.pi/Float(sides)
                return (u*cos(t)+v*sin(t))*r
            }
            for i in 0..<sides {
                let a = point(i), b = point(i+1)
                triangle(start+a,start+b,stop+a*taper,color)
                triangle(stop+a*taper,start+b,stop+b*taper,color)
                triangle(start,start+b,start+a,color)
                triangle(stop,stop+a*taper,stop+b*taper,color)
            }
        }
        tube(V(0,-0.55,0),V(0,0.65,0),3.7,0,12)
        tube(V(0,0.65,0),V(0,0.84,0),3.65,3,12)
        tube(V(0,0.84,0),V(0,6.8,0),2.29,1)
        tube(V(0,6.8,0),V(0,7.8,0),2.29,1,24,0.67)
        tube(V(0,7.8,0),V(0,8.15,0),1.53,3,24,0.54)
        for y:Float in [1.1,2.1,4.2,6.7,7.7] {
            tube(V(0,y-0.1,0),V(0,y+0.1,0),y>7 ? 1.81:2.4,2)
            for i in 0..<16 {
                let a = Float(i)*Float.pi/8
                let h = V(sin(a),0,cos(a))
                let p = h*(y>7 ? 1.8:2.39)+V(0,y,0)
                tube(p,p+h*0.10,0.076,3,6)
            }
        }
        for d:Float in [-1,1] {
            tube(V(d*2.9,0.8,0),V(d*2.9,8.6,0),0.34,3)
            tube(V(d*2.9,8.6,0),V(0,8.6,0),0.34,3)
            for y:Float in [1,3.8,6.25,8.55] {
                tube(V(d*2.9,y-0.13,0),V(d*2.9,y+0.13,0),0.46,0)
            }
            tube(V(0,4.9,d*2.1),V(0,4.9,d*2.7),1.05,3)
            tube(V(0,4.9,d*2.7),V(0,4.9,d*2.73),0.88,4)
            tube(V(0,4.9,d*2.76),V(0.45,5.45,d*2.76),0.078,6,8)
            tube(V(0,1.2,d*2.5),V(0,2.5,d*2.5),0.70,0,8)
            for i:Float in [-0.38,0,0.38] {
                tube(V(i,1.4,d*3.1),V(i,2.3,d*3.1),0.12,5,8)
            }
        }
        tube(V(0,8,0),V(0,9.5,0),0.57,0)
        tube(V(0,9.4,0),V(0,9.6,0),0.93,6,12)
        let colors = [0x303641,0x985633,0x495258,0xd1a661,0xf6e6c6,0xff9637,0xb52c1a,0x859796]
        let image = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:128,pixelsHigh:128,bitsPerSample:8,
            samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        for y in 0..<128 {
            for x in 0..<128 {
                let pixel = image.bitmapData!+y*image.bytesPerRow+x*4
                for j in 0..<3 { pixel[j] = UInt8((colors[x/16]>>(16-j*8))&255) }
                pixel[3] = 255
            }
        }
        return (floats.withUnsafeBytes {Data($0)},image.representation(using:.png,properties:[:])!)
    }
    static func main() throws {
        let a = CommandLine.arguments
        let engine = try Engine(URL(fileURLWithPath:a[1]))
        let out = URL(fileURLWithPath:a[2])
        let id = a[3], title = a[4]
        let fm = FileManager.default
        let path = out.appendingPathComponent(id+".frostmod")
        let zip = out.appendingPathComponent(id+".zip")
        guard !fm.fileExists(atPath:path.path), !fm.fileExists(atPath:zip.path) else { throw Problem("Destino ocupado") }
        var behavior = try JSONSerialization.jsonObject(with:readSmall(URL(fileURLWithPath:a[5]))) as! [String:Any]
        let city = engine.maps.first { $0.id == "13c36b98" }!
        var scene = MapFile(scene:city.id,sha:city.sha)
        var mode = "Endurance"
        var extra = Extras()
        var binaries = [String:Data]()
        var mod = Mod()
        if a.count>6, a[6] == "--vessel" {
            let (mesh,image) = try vessel()
            let paint = LocalAsset(id:"6A149EF2-BB2C-4D8A-991B-B0BD60C21DA9", name:"Cobre y latón",png:true)
            let asset = LocalAsset(id:"D36CD317-4DD1-4ABD-AA2C-C54CD8730DE8",name:title,png:false,albedo:paint.id,snow:SnowSettings())
            extra.assets = [asset,paint]
            binaries = [asset.id:mesh,paint.id:image]
            let base = "ef89bf3e0a1a40bfa149355bdc4e83b5"
            var templates = [String]()
            for (i,key) in ["A189E255-CFA2-4FD7-8D5D-C7D96C856FA1","607253B0-00FB-4ACA-8B94-029DC0133D24"].enumerated() {
                let grid = Polar(engine.construction,city,scene,mode,imported:extra.instances)
                let o = Placed(id:key,asset:asset.id,name:title+" "+String(i+1),pos:grid.point(18,Double(i)*140),footprint:AssetCodec.bounds(mesh),role:ObjectRole(kind:.building,template:base))
                let fitted = try grid.snap(o,turn:0,search:true)
                guard grid.warnings(fitted).isEmpty else { throw Problem(grid.warnings(fitted).joined()) }
                extra.instances.append(fitted)
                templates.append(BehaviorWeb.Bridge.template("573288e006aed9ba644e97598e40f0b8",key,base))
                print(fitted.name,fitted.pos,templates.last!)
            }
            behavior["template"] = templates[0]
            behavior["templates"] = Array(templates.dropFirst())
        } else if a.count>6 {
            let w = try ModWorkspace.open(URL(fileURLWithPath:a[6]),engine).0
            guard w.project.mods.count==1 else {throw Problem("Usa una base con un mod")}
            scene = w.map
            mode = w.mode
            extra = w.extras
            binaries = w.binaries
            mod = w.project.mods[w.active]!
        }
        let project = Project(profile:engine.catalog.profile,mods:[id:mod])
        _ = try engine.load(encode(project))
        extra.name = title
        let raw = try JSONSerialization.data(withJSONObject:behavior,options:[.sortedKeys,.withoutEscapingSlashes])
        extra.behaviors = String(decoding:raw,as:UTF8.self)
        let w = ModWorkspace(project:project,active:id,map:scene,mode:mode,extras:extra,binaries:binaries)
        _ = try w.save(path,engine,previous:nil)
        let copy = try ModWorkspace.open(path,engine).0
        precondition(copy.extras == extra)
        let files = try copy.cookFiles(engine)
        let prefix = "Mods/"+id+"/"
        let manifest = try JSONSerialization.jsonObject(with:files[prefix+"mod.json"]!) as! [String:Any]
        precondition(manifest["framework"] as? String == ">=0.6")
        if behavior["building"] != nil {
            precondition(manifest["buildingProfile"] as? String == BuildingProfile.profile(behavior))
        } else {
            precondition(manifest["buildingProfile"] == nil)
        }
        precondition(files[prefix+"Behaviors/main.json"] == raw)
        // Para bancos en otra copia del framework. No produce un ZIP ni
        // acepta el resultado como válido hasta ejecutar editor_tool.py.
        if a.last == "--stage" {
            let stage = out.appendingPathComponent("Output")
            try fm.createDirectory(at:stage,withIntermediateDirectories:false)
            for (relative,data) in files {
                let target = stage.appendingPathComponent(relative)
                try fm.createDirectory(at:target.deletingLastPathComponent(),withIntermediateDirectories:true)
                try data.write(to:target,options:.withoutOverwriting)
            }
            print("Pendiente de validación y exportación en copia",stage.path)
            return
        }
        print(try runCook(engine.folder,files,.zip,zip))
    }
}
