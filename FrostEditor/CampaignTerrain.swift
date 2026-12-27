import AppKit
import UniformTypeIdentifiers

struct BlenderTerrain: Decodable {
    let schema:String, heights:Data, title:String
    let sites:[String:[[Double]]], rings:[[[Double]]]
    static func read(_ source:URL,_ engine:Engine) throws -> ModWorkspace {
        let fm=FileManager.default, dir=EditorRuntime.temporary.standardizedFileURL.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false)
        defer {try? fm.removeItem(at:dir)}
        _=try editorTool(engine.folder,["import-terrain",source.standardizedFileURL.resolvingSymlinksInPath().path,dir.path])
        let data=try readSmall(dir.appendingPathComponent("terrain.json"))
        let terrain=try JSONDecoder().decode(Self.self,from:data)
        return try terrain.workspace(source.deletingPathExtension().lastPathComponent,engine)
    }
    func workspace(_ filename:String,_ engine:Engine) throws -> ModWorkspace {
        guard schema=="BlenderMap/1",heights.count==256*256 else {throw Problem("Muestreo de relieve incompleto.")}
        let name=String((title.isEmpty ? filename : title).prefix(64))
        let base=try ModWorkspace.newTerrain(name,nil,nil,engine)
        guard let city=engine.maps.first(where:{$0.id==base.map.scene}) else {throw Problem("Falta Llanura.")}
        var extra=base.extras,map=base.map
        let center=Polar(engine.construction,city,map,base.mode).center
        func world(_ p:[Double]) throws -> [Double] {
            guard validPosition(p),p.allSatisfy({abs($0)<=250}) else {throw Problem("Límite fuera de la malla.")}
            return [center[0]+p[0],center[1]+p[1]]
        }
        if !rings.isEmpty {
            var design=map.layout
            design.zones=try rings.map{try $0.map(world)}
            map.setDesign(design)
        }
        let markers=Dictionary(grouping:city.activePoints("Var2"),by:\.kind)
        var roots=extra.customGround?.roots ?? []
        for (kind,points) in sites {
            guard let matches=markers[kind],matches.count>=points.count else {throw Problem("Grupo de recursos incompatible con el mapa · "+kind)}
            for (marker,pos) in zip(matches,points) {
                try map.move(marker,to:world(pos))
                roots.append(marker.id)
            }
        }
        extra.customGround=CustomGround(roots:roots,imported:false)
        let field=HeightField(samples:heights,span:500,keepCenter:false,absolute:true)
        extra.brushes=[BrushStroke(tool:.raise,radius:1,strength:10,material:0,path:[center],field:field)]
        let result=ModWorkspace(project:base.project,active:base.active,map:map,mode:base.mode,extras:extra,binaries:[:])
        try result.validate(engine)
        return result
    }
}
extension Studio {
    func chooseTerrain() {
        let panel=NSOpenPanel()
        panel.allowedContentTypes=[UTType(filenameExtension:"blend") ?? .data,UTType(filenameExtension:"frostscene") ?? .data,.zip]
        panel.message="Elige un relieve .blend o una ciudad de FrostEditor."
        guard panel.runModal() == .OK,let url=panel.url else {return}
        if url.pathExtension.lowercased() != "blend" {openCustom(url);return}
        let engine=self.engine
        busy=true;report="Muestreando el relieve de Blender…"
        DispatchQueue.global(qos:.userInitiated).async {
            let result=Result {try BlenderTerrain.read(url,engine)}
            DispatchQueue.main.async {
                self.busy=false
                do { if self.presentWorkspace(try result.get()) { self.brush.tool = .raise;self.painting=true } }
                catch {self.report=error.localizedDescription}
            }
        }
    }
}
