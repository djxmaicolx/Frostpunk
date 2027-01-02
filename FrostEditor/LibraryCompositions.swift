import Foundation
import JavaScriptCore

struct LibraryScene:Decodable {
    struct Plane:Decodable {
        let id,name:String
        let box,orientation:[Double]
        let frames:[[Int]]
        var opacity:Double?=nil
        var multiply:Bool?=nil
        func title(_ en:Bool)->String {
            switch name {
            case "ship": return en ? "Ship":"Barco"
            case "ice": return en ? "Ice":"Hielo"
            case "BACKGROUND": return en ? "Background":"Fondo"
            default:return name
            }
        }
    }
    let id,path,title,category:String
    let layers:[Plane]
    let order:[Int]
    let missing:[String]
    let effects:Int
    var composite:Bool {layers.count>1}
    var ship:Bool {id=="e92ba1bf" || id=="d550c02e"}
    func planeName(_ i:Int,_ en:Bool)->String {
        if ship {
            switch i {
            case 0:return en ? "Background":"Fondo"
            case 1:return en ? "Dock and crane":"Muelle y grúa"
            case 4,5:return (en ? "Vignette":"Viñeta")+" · "+layers[i].name
            default:break
            }
        }
        return layers[i].title(en)
    }
    func label(_ en:Bool)->String {
        if !en {return title}
        switch id {
        case "e92ba1bf":return "Ship departure · Generator finished"
        case "d550c02e":return "Ship departure · Generator unfinished"
        case "54bb3b7f":return "The Last Autumn · The convicts’ fate"
        case "27762478":return "Dead city"
        case "82c8e86f":return "The captain’s death"
        case "6d67d42c":return "City in the storm"
        case "dca74960":return "Winterhome · Generator explosion"
        case "c944cc5e":return "Winterhome · Fall of the city"
        case "c8661815":return "Winterhome · Survivors"
        case "5d49c31d":return "On the Edge · Dead city"
        case "bab923c7":return "On the Edge · Failure"
        case "db05c86d":return "On the Edge · Victory"
        default:
            let names=["Zona de caza de alces":"Elk hunting grounds","Estación de tren":"Train station",
                "Cabaña del trampero":"Trapper’s cabin","Accidente de tren":"Train crash",
                "Cabaña de cazadores":"Hunters’ hut","Hangar de cazadores":"Hunters’ hangar"]
            let parts=title.components(separatedBy:" · ")
            return parts.map {names[$0] ?? $0.replacingOccurrences(of:"Sin exploradores",with:"No scouts")}.joined(separator:" · ")
        }
    }
}

struct LibraryCompositions {
    private struct Manifest:Decodable {
        struct Source:Decodable {let path:String,naturalWidth,naturalHeight:Int}
        let scenes:[LibraryScene],textures:[String:Source],embedded:[String:[String]],skipped:[String]
    }
    struct Texture {
        let row:ResourceIndex.Item, width,height:Int
    }
    var scenes=[String:LibraryScene]()
    var textures=[String:Texture]()
    var links=[String:[String]]()
    var missing=[String:[String]]()
    var tags=[String:[String]]()
    var endings=Set<String>()
    var unavailable=false
    var skipped=Set<String>()

    init(){}
    init(root:URL,fingerprint:String,items:[ResourceIndex.Item]) throws {
        let folder=EditorRuntime.code.appendingPathComponent("Build")
        let task=Process(),pipe=Pipe()
        task.executableURL=URL(fileURLWithPath:"/usr/bin/python3")
        task.arguments=["-IB",folder.appendingPathComponent("layers.py").path,root.path,fingerprint]
        task.environment=EditorRuntime.environment
        task.standardOutput=pipe
        task.standardInput=FileHandle.nullDevice
        try task.run()
        let raw=pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        let failure=Problem("No se pudieron leer las composiciones de esta biblioteca.")
        guard task.terminationStatus==0,raw.count<16*1024*1024,
              let context=JSContext(),let json=String(data:raw,encoding:.utf8) else {throw failure}
        let framing=try String(contentsOf:folder.appendingPathComponent("framing.js"),encoding:.utf8)
        context.evaluateScript(framing)
        let layout=context.evaluateScript("""
        (raw=>{
            const doc=JSON.parse(raw);
            for(const scene of doc.scenes){
                describeScene(scene,{r:scene,title:scene.title});
                scene.order=scene.layers.length ? drawOrder(scene) : [];
                scene.layers.forEach((plane,i)=>{
                    const count=plane.grid?plane.grid[0]*plane.grid[1]:1;
                    if(count>256)throw Error('Atlas');
                    plane.box=frame(scene,i);
                    plane.orientation=transform(scene,i);
                    plane.frames=Array.from({length:count},(_,n)=>pixels(plane,doc.textures[plane.id],n));
                });
            }
            return JSON.stringify(doc);
        })
        """)
        guard let output=layout?.call(withArguments:[json])?.toString(),context.exception==nil else {throw failure}
        let doc=try JSONDecoder().decode(Manifest.self,from:Data(output.utf8))
        skipped=Set(doc.skipped)
        let rows=Dictionary(uniqueKeysWithValues:items.map{($0.path,$0)})
        for (id,source) in doc.textures {
            guard let item=rows[source.path],item.id==id,item.pack=="textures-s3" else {throw failure}
            textures[id]=Texture(row:item,width:source.naturalWidth,height:source.naturalHeight)
        }
        var uses=[String:[String]]()
        for scene in doc.scenes {
            guard !scene.layers.isEmpty else {missing[scene.path]=scene.missing;continue}
            guard let row=rows[scene.path],row.id==scene.id,scenes[scene.id]==nil,
                  scene.order.sorted()==Array(scene.layers.indices),
                  scene.layers.allSatisfy({l in
                      textures[l.id] != nil && l.box.count==4 && l.box[2]>0 && l.box[3]>0
                        && l.orientation.count==3 && abs(l.orientation[0])==1 && abs(l.orientation[1])==1
                        && (0...1).contains(l.opacity ?? 1)
                        && !l.frames.isEmpty && l.frames.allSatisfy{$0.count==4}
                  }) else {throw failure}
            scenes[scene.id]=scene
            links[scene.path]=[scene.id]
            var terms=Set(row.tags)
            for key in Set(scene.layers.map(\.id)) {
                uses[key,default:[]].append(scene.id)
                guard let source=textures[key]?.row else {continue}
                if source.ending {endings.insert(scene.path)}
                terms.formUnion(source.tags)
            }
            if scene.ship {
                endings.insert(scene.path)
                terms.insert("Finales")
            }
            if row.name.contains("builders") || ["ee29e397","2bf976a6"].contains(scene.id) {terms.insert("El último otoño")}
            tags[scene.path]=terms.sorted()
        }
        for (path,ids) in doc.embedded where links[path]==nil {
            links[path]=ids.filter{scenes[$0] != nil}
        }
        for (key,ids) in uses {
            uses[key]=ids.sorted{(scenes[$0]?.layers.count ?? 0) > (scenes[$1]?.layers.count ?? 0)}
        }
        for item in items {
            guard let source=textures[item.id]?.row else {continue}
            if item.path==source.path || (item.type=="Imágenes" && item.origin=="FrostEditor" && item.info==source.name) {
                links[item.path]=uses[item.id]
            }
        }
    }
    func own(_ item:ResourceIndex.Item)->LibraryScene? {
        guard let scene=scenes[item.id],scene.path==item.path else {return nil}
        return scene
    }
    func terms(_ item:ResourceIndex.Item)->[String] {
        guard let ids=links[item.path] else {return []}
        var fields=["capas layers"]
        for id in ids {
            guard let scene=scenes[id] else {continue}
            fields += [scene.id,scene.title,scene.label(true)]
            if item.path==scene.path {
                fields += ["composición imagen composition image",scene.category]
                for layer in scene.layers {
                    fields += [layer.name,layer.id,textures[layer.id]?.row.name ?? ""]
                }
            }
        }
        return fields
    }
}
