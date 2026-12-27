import Foundation

// Prepare each variant once. Sample terrain edits from the same 4096² height map as FTER01, including
// Blender imports.
struct CitySurface: Equatable {
    let dir:URL
    let strokes:[BrushStroke]
    let patch:Data?
    let custom:CustomGround?
    let height:Data?
    let layers:Data?
    let variant:String
    let blankLayers:[Int]?
    let sha:String
    let campaign:Bool

    func surface() throws -> [String:Any] {
        var p = try JSONDecoder().decode(TerrainProfile.self,from:Data(contentsOf:dir.appendingPathComponent("terrain.json")))
        guard p.sha==sha, p.model.count==16, p.camera.count==8 else {throw Problem("Perfil de terreno incompatible.")}
        if custom != nil {p.useCustomGround()}
        let restored = try TerrainPatch.restore(patch,dir,p)
        var raw:Data
        if let height {raw=height}
        else if custom != nil {raw=Data(count:33554432)}
        else {raw=try restored["height"] ?? Data(contentsOf:dir.appendingPathComponent("height.bin"))}
        guard raw.count==33554432 else {throw Problem("El campo de alturas está incompleto.")}
        for stroke in strokes where stroke.tool != .paint { try TerrainRenderer.paint(&raw,4096,p,stroke) }
        let n=512
        var grid=[Int16](repeating:0,count:n*n)
        let factor=p.displacement*p.model[5]
        try raw.withUnsafeBytes { bytes in
            let values = bytes.bindMemory(to:Float16.self)
            for j in 0..<n {
                try Task.checkCancellation()
                for i in 0..<n {
                    let h = Float(values[(j*8+4)*4096+i*8+4])*factor+p.model[13]
                    guard h.isFinite else {throw Problem("Altura no válida.")}
                    grid[j*n+i]=Int16(clamping:Int((h*256).rounded()))
                }
            }
        }
        let width=p.model[0]*64, depth=p.model[10]*64
        var result:[String:Any] = ["side":n,"v":grid.withUnsafeBytes{Data($0).base64EncodedString()},
            "x":p.model[12]-width/2,"z":p.model[14]-depth/2,"width":width,"depth":depth,
            "changed":!strokes.isEmpty || patch != nil || custom != nil]
        let paint=strokes.filter{$0.tool == .paint}
        if layers != nil || restored["layers"] != nil || restored["upper"] != nil || !paint.isEmpty {
            let base=try Data(contentsOf:dir.appendingPathComponent("layers.bin"))
            var image=layers ?? restored["layers"] ?? base
            guard image.count==16777216, base.count==image.count else {throw Problem("Capas incompletas.")}
            for stroke in paint {try TerrainRenderer.paint(&image,2048,p,stroke)}
            var indices=[UInt8](repeating:0,count:n*n)
            for j in 0..<n {
                for i in 0..<n {
                    let pos=((j*4+2)*2048+i*4+2)*4
                    if layers != nil || image[pos..<pos+4] != base[pos..<pos+4] {indices[j*n+i]=min(15,image[pos])+1}
                }
            }
            result["paint"]=Data(indices).base64EncodedString()
        }
        return result
    }

    func scene(_ root:URL) throws -> [String:Any] {
        let url=dir.appendingPathComponent("Scene/scene.json")
        let data=try Data(contentsOf:url)
        let profile=try JSONDecoder().decode(BuildersProfile.self,from:data)
        let p=try JSONDecoder().decode(TerrainProfile.self,from:Data(contentsOf:dir.appendingPathComponent("terrain.json")))
        guard profile.sha==sha, p.sha==sha, p.camera.count==8 else {throw Problem("Identidad de escena incompatible.")}
        let idx=profile.variants?.firstIndex(of:variant) ?? 0
        let roots=custom.map{Set($0.roots)}
        let allowed=Set(blankLayers ?? [])
        let active=profile.instances.filter { i in
            guard (profile.masks?[i.root] ?? UInt32.max) & (1 << idx) != 0 else {return false}
            if let roots {return roots.contains(i.root)}
            return blankLayers == nil || allowed.contains(i.layer)
        }
        // Decal projection boxes mark volumes and have no solid geometry.
        let visible=active.filter { entry in
            guard let mesh=profile.meshes[entry.mesh],mesh.projection != true,mesh.translucent != true else {return false}
            // Snow layers and tree projectors are auxiliary surfaces.
            return mesh.name != "TreeDecal" && mesh.name?.hasPrefix("SCM_") != true
        }
        let keys=Set(visible.map(\.mesh))
        var models=[String:Any](), images=[String:String]()
        for key in keys.sorted() {
            try Task.checkCancellation()
            try Self.loadModel(key,root.appendingPathComponent("Models"),&models,&images)
        }
        let entries:[[Any]]=visible.map { [$0.root,$0.mesh,$0.matrix,$0.group.rawValue] }
        let lights:[[String:Any]]=profile.lights.filter{lamp in visible.contains{$0.root==lamp.root}}.map { lamp in
            ["p":[lamp.p.x,lamp.p.y,lamp.p.z],"rgb":[lamp.rgb.x,lamp.rgb.y,lamp.rgb.z],"radius":lamp.radius,"power":lamp.power]
        }
        let source=try JSONSerialization.jsonObject(with:data) as? [String:Any]
        return ["camera":p.camera, "nodes":entries,"models":models,"images":images,"lights":lights,
                "presets":source?["presets"] ?? [:],"initial":p.initial,"blank":blankLayers != nil || custom != nil,
                "campaign":campaign,"excluded":Array(Set(profile.instances.map(\.root)).subtracting(active.map(\.root)))]
    }

    static func loadModel(_ key:String,_ folder:URL,_ models:inout [String:Any],_ textures:inout [String:String]) throws {
        guard key.count==8,key.allSatisfy({$0.isHexDigit}),models[key]==nil else {return}
        let url=folder.appendingPathComponent(key+".json")
        guard FileManager.default.fileExists(atPath:url.path) else {return} // The mesh is already in the atlas.
        let model=try MetalAtlas.Mesh.readModel(Data(contentsOf:url))
        let groups:[[Any]]=model.parts.map { part in
            let normal=part.texture.flatMap{model.relief?[$0]}
            return [part.first,part.count,part.texture.map{"model/"+$0} as Any? ?? NSNull(),
                    normal.map{"model/"+$0} as Any? ?? NSNull()]
        }
        models[key]=["v":model.v.base64EncodedString(),"f":model.f.base64EncodedString(),
                     "normals":model.normals.base64EncodedString(),"uv":model.uv.base64EncodedString(),
                     "o":[model.o.x,model.o.y,model.o.z],"u":model.u,"parts":groups,"name":key] as [String:Any]
        let colors=Set(model.parts.compactMap(\.texture))
        let maps=colors.union(colors.compactMap{model.relief?[$0]})
        for id in maps where textures["model/"+id] == nil {
            guard !id.contains("/"),!id.contains("..") else {throw Problem("Textura de modelo incompatible.")}
            textures["model/"+id]=try Data(contentsOf:folder.appendingPathComponent(id+".image")).base64EncodedString()
        }
    }
}
