import Foundation
import JavaScriptCore
import CryptoKit

enum BuildingProfile {
    static func profile(_ doc:[String:Any]) -> String {
        (doc["building"] as? [String:Any])?["sheet"] != nil ? "MacHome/3" : "MacHome/1"
    }
}

// Las herramientas se ejecutan desde el paquete. La caché solo aporta datos de la instalación.
enum EditorRuntime {
    static var app = URL(fileURLWithPath: ProcessInfo.processInfo.environment["FROSTPUNK_APP"] ?? "/")
    static var cache = URL(fileURLWithPath: ProcessInfo.processInfo.environment["FROSTEDITOR_RESOURCES"] ?? "/")
    static let code = Bundle.main.bundleURL.pathExtension=="app" ? Bundle.main.resourceURL! : ProcessInfo.processInfo.environment["FROSTEDITOR_CODE"].map { URL(fileURLWithPath: $0) } ?? Bundle.main.resourceURL!
    static var temporary:URL {
        if let path=ProcessInfo.processInfo.environment["TMPDIR"],path.hasPrefix("/") {
            return URL(fileURLWithPath:path,isDirectory:true).standardizedFileURL
        }
        return FileManager.default.temporaryDirectory
    }
    static var environment: [String:String] {
        var env = ["PATH":"/usr/bin:/bin:/usr/sbin:/sbin","HOME":NSHomeDirectory(),"LANG":"en_US.UTF-8",
                   "TMPDIR":temporary.path,"FROSTPUNK_APP":app.path,"FROSTEDITOR_RESOURCES":cache.path,
                   "FROST_INDEX":cache.appendingPathComponent("Index.sqlite").path]
        for key in ["FROST_FFMPEG","FROST_BLENDER","FROST_LUAJIT"] {
            env[key] = UserDefaults.standard.string(forKey:key) ?? ProcessInfo.processInfo.environment[key]
        }
        return env
    }
}

struct Problem: LocalizedError {
    let message: String
    init(_ text:String) { message = text }
    var errorDescription:String? { message }
}
func encode<T:Encodable>(_ object:T) throws -> Data {
    let e = JSONEncoder()
    e.outputFormatting = [.sortedKeys,.prettyPrinted,.withoutEscapingSlashes]
    return try e.encode(object)
}
func readSmall(_ url:URL) throws -> Data {
    let handle = try FileHandle(forReadingFrom:url)
    defer { try? handle.close() }
    let bytes = try handle.read(upToCount:1048577) ?? Data()
    guard bytes.count <= 1048576 else { throw Problem("Este archivo supera 1 MB.") }
    return bytes
}
let groups = ["construction":"Construcción","consumption":"Consumo","production":"Producción","capacity":"Almacenamiento","gathering":"Recolección","upkeep":"Mantenimiento"]
let resources = ["hours":"Tiempo (horas)","wood":"Madera","coal":"Carbón","steel":"Acero","steam_cores":"Núcleos de vapor","raw_food":"Alimentos crudos","food_rations":"Raciones de comida","augmentation_parts":"Prótesis","steel_plates":"Placas de acero","wooden_materials":"Perfiles estructurales","steam_tools":"Intercambiadores de vapor"]
func number(_ x:Double)->String {
    if x.rounded()==x && abs(x)<=Double(Int32.max) { return String(Int(x)) }
    return String(Float(x)).replacingOccurrences(of:"\\.0$",with:"",options:.regularExpression).replacingOccurrences(of:".",with:",")
}
func decimal(_ s:String)throws -> Double {
    let text = s.trimmingCharacters(in:.whitespaces).replacingOccurrences(of:",",with:".")
    guard text.range(of:"^[+-]?(?:[0-9]+(?:[.][0-9]*)?|[.][0-9]+)(?:[eE][+-]?[0-9]+)?$",options:.regularExpression) != nil, let x = Double(text),x.isFinite else { throw Problem("Introduce un número válido.") }
    return x
}
struct Field:Decodable {
    let group, resource, type:String
    let base:Double
    var title:String { resources[resource] ?? "Cantidad" }
    func key(_ id:String)->String { [id,group,resource].joined(separator:".") }
    func parse(_ s:String)throws -> Double {
        let x = try decimal(s)
        guard x >= Double(Float.leastNormalMagnitude), x <= (type == "int32" ? Double(Int32.max) : Double(Float.greatestFiniteMagnitude)) else { throw Problem("Usa un valor positivo representable por el campo.") }
        guard type != "int32" || x == x.rounded() else { throw Problem("Este campo requiere un número entero.") }
        return type == "int32" ? x : Double(Float(x))
    }
}
struct Item:Decodable {
    let name,category:String
    let visible:Bool
    let fields:[Field]
}
struct BuildingVariant:Decodable {
    let scenario,access,description,image:String
    let costs:[String:Double]
    let requirements,facts,actions,changes:[String]
    var label:String { scenario.isEmpty ? "Plantilla base" : scenario }
}
struct GeneratorStep:Decodable {
    let step,mode,finished,last:String
    let count:Int
    let hours:Double
    var scenario:String { mode=="Builders" ? "El último otoño" : "Infinito" }
}
struct BuildingSource:Decodable {
    let entry,template,member,group:String
    var panel:String
    let selector:Int
    let components,sets,locked:[String]
    var tabs,captions:[String]
    let models:[AssetPart]
    let variants:[BuildingVariant]
    func variant(_ scenario:String?) -> BuildingVariant? {
        variants.first { $0.scenario == (scenario ?? "") }
    }
}
struct Catalog:Decodable { let objects:[String:Item]; let profile:String }
struct Delta:Codable,Equatable { let before,after:Double }
struct Dependency:Codable,Equatable { var id:String; var version:String }
struct Mod:Codable,Equatable {
    var version = "1.0.0"
    var dependencies:[Dependency] = []
    var changes:[String:Delta] = [:]
}
struct Project:Codable,Equatable {
    var profile:String
    var schema = "FrostProject/2"
    var gameVersion = "1.6.1"
    var mods = ["mi_mod":Mod()]
}
struct Marker:Decodable,Identifiable {
    let id,kind:String
    let pos:[Double]
    let mask:UInt32?
    let local:Bool?
    // Use the template path as the site ID even when two sites occupy the same point.
    struct Site:Decodable {
        let source:String
        let number,total:Int
        let height:Double
    }
    var site:Site? = nil
    var owner:String { site?.source ?? id }
    var shared:Bool { (site?.total ?? 0)>1 }
    var siteLabel:String { site.map { shared ? " · \($0.number)/\($0.total)" : "" } ?? "" }
}

struct Landmark:Decodable,Identifiable {let id,name:String;let pos:[Double]}
struct City:Decodable,Identifiable {
    let info:SceneInfo
    let preset:InitialRules?
    let landmarks:[Landmark]
    let id,sha:String
    let titles:[String:String]
    let rings:[[[Double]]]
    let points:[Marker]
    let variants:[String]?
    var sites:[String:[Marker]]?
    // Use the composed TrialAreas positions to avoid drawing deposits at the rock pivot.
    struct Area:Decodable {
        let id,source:String
        let pos:[Double]
        let height:Double
        let mask:UInt32
    }
    mutating func indexSites(_ areas:[Area]) throws {
        let bySource=Dictionary(grouping:areas,by:\.source)
        var index=[String:[Marker]]()
        var ids=Set<String>()
        for root in points where ["Veta de carbón","Mineral de hierro","Madera subterránea"].contains(root.kind) {
            guard let group=bySource[root.id],!group.isEmpty else {throw Problem("Falta una parcela de extracción en "+id)}
            index[root.id]=try group.enumerated().map { n,a in
                guard a.mask==root.mask, a.id.hasPrefix(root.id+"/"),ids.insert(a.id).inserted,
                      validPosition(a.pos),a.height.isFinite else {throw Problem("Parcela de extracción incompatible en "+id)}
                return Marker(id:a.id,kind:root.kind,pos:a.pos,mask:a.mask,local:root.local,
                    site:.init(source:root.id,number:n+1,total:group.count,height:a.height))
            }
        }
        sites=index
    }
    func activePoints(_ variant:String)->[Marker] {
        guard let index=variants?.firstIndex(of:variant) else {return points}
        return points.filter{ ($0.mask ?? UInt32.max) & (1 << index) != 0 }
    }
    func checkFramework(_ map:MapFile)throws {
        try map.checkSites()
        if points.contains(where:{$0.local == true && map.moves[$0.id] != nil}) {
            throw Problem("Este diseño mueve recursos que FrostFramework 0.5 aún no reconoce. Guarda el proyecto local. Para exportar, restaura los traslados marcados como locales.")
        }
    }
    func name(_ mode:String)->String { titles["campaign"] ?? titles[mode] ?? "" }
}
struct Move:Codable,Equatable { let before,after:[Double] }
struct MapFile:Codable,Equatable {
    var schema = "FrostMap/1"
    let scene,sha:String
    var moves:[String:Move] = [:]
    var design:MapDesign?
    var relocationCount:Int { moves.count + (design?.sitePositions?.count ?? 0) }
    func checkSites()throws {
        guard design?.sitePositions==nil else {
            throw Problem("FrostMaps desplaza el yacimiento completo. Restaura las parcelas individuales de Cambios o usa «Mover ambas» para exportar.")
        }
    }
    func attachedPosition(_ site:Marker)->[Double] {
        guard let change=moves[site.owner] else {return site.pos}
        return (0...1).map { site.pos[$0]+(change.after[$0]-change.before[$0]) }
    }
    func position(_ marker:Marker)->[Double] {
        if marker.site==nil {return moves[marker.id]?.after ?? marker.pos}
        return design?.sitePositions?[marker.id] ?? attachedPosition(marker)
    }
    mutating func moveSite(_ marker:Marker,to target:[Double],in city:City,together:Bool) throws {
        guard validPosition(target),let site=marker.site,
              let root=city.points.first(where:{$0.id==site.source}),
              let siblings=city.sites?[root.id],siblings.contains(where:{$0.id==marker.id}) else {
            throw Problem("La parcela o las coordenadas no corresponden al mapa.")
        }
        var d=layout, positions=d.sitePositions ?? [:]
        if together || !marker.shared {
            let destination=(0...1).map { root.pos[$0]+(target[$0]-marker.pos[$0]) }
            try move(root,to:destination)
            for other in siblings { positions[other.id]=nil }
        } else {
            positions[marker.id]=target==attachedPosition(marker) ? nil : target
        }
        if positions.isEmpty {
            if d.sitePositions != nil {
                d.sitePositions=nil
                if d==MapDesign() { design=nil;schema="FrostMap/1" } else { setDesign(d) }
            }
        } else {
            d.sitePositions=positions
            setDesign(d)
        }
    }
    mutating func move(_ marker:Marker,to target:[Double]) throws {
        guard marker.site==nil else {throw Problem("Elige la raíz del yacimiento para mover su geometría.")}
        guard target.count == 2, target.allSatisfy({$0.isFinite && abs($0)<=10000}) else { throw Problem("La posición está fuera de los límites del archivo.") }
        let dest = target.map{Double(Float($0))}
        moves[marker.id] = marker.pos == dest ? nil : Move(before:marker.pos,after:dest)
    }
}
struct History<T:Equatable> {
    var now:T
    var saved:T
    var past:[T] = [], future:[T] = []
    var dirty:Bool { saved != now }
    init(_ first:T){ now = first; saved = first }
    mutating func push(_ next:T) {
        guard next != now else { return }
        if past.count == 100 { past.removeFirst() }
        past.append(now); future.removeAll(); now = next
    }
    mutating func undo(){ if let x = past.popLast(){ future.append(now); now = x } }
    mutating func redo(){ if let x = future.popLast(){ past.append(now); now = x } }
}

final class Engine {
    // La versión visible procede del menú preparado, no de la ABI del proyecto.
    let displayVersion:String
    let catalog:Catalog
    let buildings:[String:BuildingSource]
    let generatorSteps:[String:GeneratorStep]
    let buildingBounds:[String:[Double]]
    let maps:[City]
    let construction:Construction
    // Filter by the role assigned on insertion. Preserve the export rules for older objects without roles.
    let frostMapsAssets:Set<String>
    let exportableAssets:Set<String>
    let assets:[String:MapAsset],footprints:[String:[Double]],technologies:[String:String]
    let js = JSContext()!
    let folder:URL
    init(_ folder:URL)throws {
        self.folder = folder
        let release=folder.appendingPathComponent("MenuRecipe/Version.json")
        if FileManager.default.fileExists(atPath:release.path) {
            displayVersion=try JSONDecoder().decode(String.self,from:readSmall(release))
        } else {displayVersion="v1.6.1"}
        let data = try Data(contentsOf:folder.appendingPathComponent("Catalog.json"))
        catalog = try JSONDecoder().decode(Catalog.self,from:data)
        func read<T:Decodable>(_ name:String)throws->T {
            try JSONDecoder().decode(T.self,from:Data(contentsOf:folder.appendingPathComponent(name+".json")))
        }
        var cities:[City]=try read("Maps")
        let areas:[String:[City.Area]]=try read("TrialAreas")
        for i in cities.indices {try cities[i].indexSites(areas[cities[i].id] ?? [])}
        maps=cities
        let cards:[String:BuildingSource] = try read("BuildingCards")
        let visible=catalog.objects.filter{$0.value.visible && $0.value.category != "Recetas"}
        guard Set(cards.keys)==Set(visible.keys), cards.values.allSatisfy({
            !$0.models.isEmpty && $0.variant(nil) != nil && $0.tabs.count == $0.captions.count
        }) else { throw Problem("Fichas incompletas. Regenera la caché del editor.") }
        // El índice de selección se compila contra los mismos miembros que la caché.
        // Aplicar únicamente la ruta corregida. Los datos editables siempre proceden de la caché.
        let revised:[String:BuildingSource]=try read("PanelArt/RevisedCards")
        var resolved=cards
        for (id,source) in revised {
            guard var original=cards[id], original.member==source.member,
                  original.selector==source.selector, original.components==source.components else {
                throw Problem("El perfil de selección no corresponde al catálogo de edificios.")
            }
            original.panel=source.panel
            original.tabs=source.tabs
            original.captions=source.captions
            resolved[id]=original
        }
        struct Profiles:Decodable {
            struct Entry:Decodable {
                let member,panel:String
                let phase:Bool
                let generator:GeneratorStep?
            }
            let types:[String:Entry]
        }
        let profile:Profiles=try read("BuildingTypes")
        guard Set(profile.types.keys)==Set(resolved.keys), profile.types.allSatisfy({ id,row in
            guard let card=resolved[id], card.member==row.member, card.panel==row.panel,
                  card.components.contains("GeneratorConstruction")==row.phase else { return false }
            guard let g=row.generator else { return !row.phase }
            return row.phase && g.hours>0 && g.count>0 && ["Builders","Endless"].contains(g.mode)
                && card.variants.allSatisfy{$0.costs["hours"]==0}
        }) else { throw Problem("El perfil de tipos no corresponde a las fichas de la caché.") }
        generatorSteps=profile.types.compactMapValues { $0.generator }
        buildings=resolved
        if FileManager.default.fileExists(atPath:folder.appendingPathComponent("BuildingBounds.json").path) {
            buildingBounds=try read("BuildingBounds")
            guard Set(cards.keys)==Set(buildingBounds.keys),buildingBounds.values.allSatisfy({
                $0.count==4 && $0.allSatisfy(\.isFinite) && $0[0]<$0[2] && $0[1]<$0[3]
            }) else {throw Problem("Huellas incompletas en la caché.")}
        } else {buildingBounds=[:]}
        technologies=try read("Technologies")
        construction=try read("Construction")
        if FileManager.default.fileExists(atPath:folder.appendingPathComponent("Assets.json").path) {
            let supported:Set<String> = try read("ExportableAssets")
            exportableAssets=supported.union([Landship.id])
            let entries:[MapAsset]=try read("Assets")
            var library=Dictionary(uniqueKeysWithValues:(entries+[Landship.asset]).map{($0.id,$0)})
            for (id,source) in cards where source.member=="faefc19a" {
                let key=source.models[0].key
                library[key]=MapAsset(id:key,name:visible[id]!.name,group:"Construcciones",icon:"building.2",kind:"city",parts:source.models,source:source.template,external:true)
            }
            let profileCatalog=catalog
            let mapped=library.values.filter{$0.mapRole != nil}
            guard mapped.allSatisfy({ !$0.parts.isEmpty && $0.mapLimit == nil && !supported.contains($0.id)
                && $0.mapRole?.valid(profileCatalog)==true }) else {throw Problem("Perfil de objetos de FrostMaps incompatible.")}
            frostMapsAssets=supported.union([Landship.id]).union(mapped.map(\.id))
            assets=library
            var bounds:[String:[Double]]=try read("Footprints")
            bounds[Landship.id]=Landship.bounds
            footprints=bounds
        } else {
            // El banco de exportación de r4.27 solo genera los datos del plano.
            frostMapsAssets=[];exportableAssets=[];assets=[:];footprints=[:]
        }
        // JavaScriptCore ejecuta solo el validador local. Los proyectos entran como texto.
        js.evaluateScript("class TextEncoder { encode(s){return {length:unescape(encodeURIComponent(s)).length}} }")
        js.evaluateScript(try String(contentsOf:EditorRuntime.code.appendingPathComponent("project.js"),encoding:.utf8))
        js.evaluateScript("""
        function initProfile(text) { globalThis.model = frostProject(JSON.parse(text)) }
        function project(text, exporting) {
          const mods = model.read(text);
          if(exporting) model.write(mods,true);
          return model.write(mods);
        }
        function checkMap(text) {
          const d = parseFrostJSON(text,1048576);
          if (Object.keys(d).sort().join()!==(d.schema==='FrostDesign/1'?'design,moves,scene,schema,sha':'moves,scene,schema,sha') ||
              Object.values(d.moves).some(x=>Object.keys(x).sort().join()!=='after,before')) throw Error('Proyecto de mapa no válido.');
        }
        """)
        _ = try call("initProfile",[String(decoding:data,as:UTF8.self)])
    }
    func call(_ key:String,_ args:[Any])throws->String {
        js.exception = nil
        let result = js.objectForKeyedSubscript(key)?.call(withArguments:args)
        if let ex = js.exception {
            var msg = ex.toString() ?? "Archivo incompatible."
            msg = msg.replacingOccurrences(of:"Error: ",with:"")
            msg = msg.components(separatedBy:" · ").first ?? msg
            if msg.hasPrefix("SyntaxError") || msg.hasPrefix("TypeError") { msg = "El archivo está dañado o tiene un formato incompatible." }
            throw Problem(msg)
        }
        guard let value = result?.toString() else { throw Problem("No se pudo validar el proyecto.") }
        return value
    }
    func load(_ data:Data,export:Bool=false)throws->Project {
        guard data.count <= 262144, let text = String(data:data,encoding:.utf8) else { throw Problem("El proyecto debe ser texto de hasta 256 KB.") }
        let output = try call("project",[text,export])
        let p = try JSONDecoder().decode(Project.self,from:Data(output.utf8))
        for mod in p.mods.values {
            for k in mod.changes.keys where catalog.objects[String(k.prefix(32))]?.visible != true { throw Problem("El proyecto incluye un elemento de prueba o inactivo. No se han importado cambios.") }
        }
        return p
    }
    func loadMap(_ data:Data)throws->MapFile {
        guard data.count<=1048576,let text = String(data:data,encoding:.utf8) else { throw Problem("Mapa ilegible o de más de 1 MB.") }
        _ = try call("checkMap",[text])
        let f = try JSONDecoder().decode(MapFile.self,from:data)
        guard f.schema==(f.design==nil ? "FrostMap/1":"FrostDesign/1"),let city = maps.first(where:{$0.id==f.scene && $0.sha==f.sha}), f.hasContent else { throw Problem("El mapa no corresponde a esta versión del juego o no tiene cambios.") }
        if let d=f.design {
            try validateDesign(d,city:city)
            let original=try JSONSerialization.jsonObject(with:data) as? NSDictionary
            let known=try JSONSerialization.jsonObject(with:encode(f)) as? NSDictionary
            guard original==known else {throw Problem("El archivo contiene campos de otra versión del editor.")}
        }
        let index = Dictionary(uniqueKeysWithValues:city.points.map{($0.id,$0)})
        for (id,m) in f.moves {
            guard m.before == index[id]?.pos, m.after.count==2,m.before != m.after,m.after.allSatisfy({abs($0)<=10000 && $0==Double(Float($0))}) else { throw Problem("Posición incompatible con el mapa original.") }
        }
        return f
    }
    // La escena y los árboles pertenecen al mod principal. Cada ID conserva su contrato.
    func bundleFiles(_ p:Project, primary:String?=nil, title:String="", author:String="",
                     additions:[String:Data]=[:], programs:[String:String]=[:], notes:Bool=false)throws->[String:Data] {
        let validated=try load(encode(p))
        var output=[String:Data]()
        func json(_ data:[String:Any])throws->Data {try JSONSerialization.data(withJSONObject:data,options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes])}
        for id in validated.mods.keys.sorted() {
            let mod=validated.mods[id]!
            var files=id==primary ? additions : [:]
            if let program=programs[id] {
                guard files["Behaviors/main.json"] == nil else {throw Problem("Lógica duplicada en "+id)}
                files["Behaviors/main.json"]=Data(program.utf8)
            }
            if !mod.changes.isEmpty {
                let entry:[String:Any]=["enabled":true,"changes":mod.changes.mapValues{$0.after}]
                let plan=try json(["schema":"FrostGameplay/1","profile":validated.profile,"mods":[id:entry]])
                guard plan.count<=131072 else {throw Problem("Gameplay.json supera 128 KiB.")}
                files["Gameplay/Gameplay.json"]=plan
            }
            guard !files.isEmpty else {
                throw Problem("El mod "+id+" no tiene cambios compatibles. Añade contenido o retíralo del proyecto.")
            }
            let hashes=files.mapValues{SHA256.hash(data:$0).map{String(format:"%02x",$0)}.joined()}
            var spec:[String:Any]=["id":id,"name":id==primary && !title.isEmpty ? title : id,
                "author":id==primary ? author : "","version":mod.version,"type":"bundle",
                "gameVersion":validated.gameVersion,"framework":files["Behaviors/main.json"] == nil && files["Buildings/Types.json"] == nil && !files.keys.contains(where:{$0.hasSuffix(".frostcampaign.json") || $0.hasSuffix(".frostconfig.json")}) ? ">=0.5" : ">=0.6",
                "dependencies":mod.dependencies.map{["id":$0.id,"version":$0.version]},"content":hashes]
            if let data=files["Buildings/Types.json"] {
                struct TypeCosts: Decodable { let costs:[String:Double] }
                let types=try JSONDecoder().decode([TypeCosts].self,from:data)
                let logic=try files["Behaviors/main.json"].flatMap { try JSONSerialization.jsonObject(with:$0) as? [String:Any] }
                if types.contains(where:{$0.costs["hours"] == 0}) || logic?["schema"] as? String == "FrostBehaviors/2" {
                    spec["typesProfile"]="Frost162/1.0.0+MacTypes/dev1"
                }
            }
            if let raw=files["Behaviors/main.json"],
               let behavior=try JSONSerialization.jsonObject(with:raw) as? [String:Any],behavior["building"] != nil {
                spec["buildingProfile"]=BuildingProfile.profile(behavior)
            }
            let manifest=try json(spec)
            guard manifest.count<=ProcessInfo.processInfo.physicalMemory/2048 else {throw Problem("Manifiesto demasiado grande.")}
            files["mod.json"]=manifest
            if notes {
                let note = "FrostFramework 0.5 · macOS y Windows\nCierra el juego y copia la carpeta \(id) en FrostFramework/Mods. Para desactivarla, añade .disabled al nombre de la carpeta.\n"
                files["README.txt"]=Data(note.utf8)
            }
            for (file,data) in files {output[id+"/"+file]=data}
        }
        return output
    }
    func package(_ p:Project,to url:URL)throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:base,withIntermediateDirectories:false)
        defer { try? fm.removeItem(at:base) }
        let entries=try bundleFiles(p,notes:true)
        let files=entries.keys.sorted()
        for file in files {
            let path=base.appendingPathComponent(file)
            try fm.createDirectory(at:path.deletingLastPathComponent(),withIntermediateDirectories:true)
            try entries[file]!.write(to:path)
        }
        let z = Process()
        z.currentDirectoryURL = base
        z.executableURL = URL(fileURLWithPath:"/usr/bin/zip")
        z.arguments = ["-q","-X","export.zip"]+files
        z.environment = ["PATH":"/usr/bin:/bin"]
        try z.run(); z.waitUntilExit()
        guard z.terminationStatus==0 else { throw Problem("No se pudo crear el ZIP.") }
        try Data(contentsOf:base.appendingPathComponent("export.zip")).write(to:url,options:.atomic)
    }
}

// Validación opcional con el lector local de escenas. Solo se escribe el proyecto temporal.
struct SceneTest:Decodable {
    struct Geometry:Decodable {let anchors,positions:Int;let zones:Bool}
    struct Setup:Decodable {let scenarioChanged,techChanged:Bool}
    let scene:String,moves:Int,restored:Bool
    let geometry:Geometry?,setup:Setup?
}
@discardableResult func checkScene(_ map:MapFile)throws->SceneTest {
    try map.checkSites()
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false)
    defer { try? FileManager.default.removeItem(at:dir) }
    let file = dir.appendingPathComponent("map.json")
    try encode(map).write(to:file)
    let proc = Process(), pipe = Pipe()
    proc.currentDirectoryURL = dir
    proc.executableURL = URL(fileURLWithPath:"/usr/bin/python3")
    proc.environment = EditorRuntime.environment
    proc.arguments = ["-I","-B",EditorRuntime.code.appendingPathComponent("Readers/map_export.py").path,"--check",file.path]
    proc.standardOutput = pipe
    proc.standardError = FileHandle.nullDevice
    try proc.run()
    let bytes = pipe.fileHandleForReading.readDataToEndOfFile()
    proc.waitUntilExit()
    guard proc.terminationStatus==0,let r = try? JSONDecoder().decode(SceneTest.self,from:bytes),r.scene==map.scene,r.moves==map.moves.count,r.restored,(map.design==nil)==(r.geometry==nil) else { throw Problem("No se pudo reconstruir la escena. Comprueba la instalación seleccionada y regenera la caché.") }
    return r
}

struct SceneRef:Decodable {let id,title:String;let layer:Int}
struct SceneInfo:Decodable {let root:String;let terrain,mask:SceneRef;let zones:[SceneRef]}
struct AssetPart:Decodable,Equatable {
    let key:String, matrix:[Double]
    init(key:String,matrix:[Double]) {self.key=key;self.matrix=matrix}
    init(from decoder:Decoder)throws {
        var c=try decoder.unkeyedContainer()
        key=try c.decode(String.self)
        matrix=try c.decode([Double].self)
    }
}
struct MapAsset:Decodable,Identifiable {
    let id,name,group,icon,kind:String
    let parts:[AssetPart]
    let source:String
    var external:Bool? = nil
    var mapRole:ObjectRole? = nil
    var mapHidden:[String]? = nil
    var mapLimit:String? = nil
    var mapWarning:String? = nil
    var restriction:String? {
        if let mapLimit {return mapLimit}
        if parts.isEmpty {return "Marcador sin geometría."}
        if directory=="Supplement" {return "FrostMaps no registra esta malla de Frost162."}
        return nil
    }
    var placementLabel:String {
        if let mapRole {
            switch mapRole.kind {
            case .housing, .building, .resource: return mapRole.kind.rawValue
            default: return "Malla estática"
            }
        }
        return "Original"
    }
    var directory:String { id=="e93118a2" || id=="faefc19a" ? "Supplement" : "Models" }
}
let initialStock=["Coal":"Carbón","Wood":"Madera","Steel":"Acero","Steam Cores":"Núcleos de vapor","Raw Food":"Alimentos crudos","Food Rations":"Raciones","Steel Plates":"Placas de acero","Wooden Materials":"Perfiles estructurales","Steam Tools":"Intercambiadores de vapor","Augmentation parts":"Prótesis"]
struct InitialRules:Codable,Equatable {
    var scenario:String
    var mode:String
    var hour=8,minute=0,temperature = -20
    var population=[String:Int](),supplies=[String:Int]()
    var available=[String](),researched=[String]()
    var buildings=[String:Int]()
}
struct Placed:Codable,Equatable,Identifiable {
    var id=UUID().uuidString
    let asset:String
    var name:String
    var pos:[Double]
    var rotation=0.0,scale=1.0,elevation=0.0
    var solid=true,enabled=true
    var amount=1
    var footprint:[Double]
    var polar:Sector?
    var previewType:String?
    var previewScenario:String?
    var role:ObjectRole?
    func world(_ x:Double,_ z:Double)->[Double] {
        let a=rotation*Double.pi/180
        return [pos[0]+scale*(x*cos(a)-z*sin(a)),pos[1]+scale*(x*sin(a)+z*cos(a))]
    }
    var corners:[[Double]] {
        let b=footprint
        return [world(b[0],b[1]),world(b[2],b[1]),world(b[2],b[3]),world(b[0],b[3])]
    }
}
struct MapDesign:Codable,Equatable {
    // Store only the site that diverges from the shared root.
    var sitePositions:[String:[Double]]?
    var streets:[StreetPlan]?
    var objects=[Placed]()
    var zones:[[[Double]]]?
    var anchors=[String:[Double]]()
    var rules:InitialRules?
}
func validPosition(_ p:[Double])->Bool {p.count==2 && p.allSatisfy{$0.isFinite && abs($0)<=10000}}
extension City {
    var anchors:[Landmark] {
        landmarks+["Generador","Almacén","Llegada"].compactMap{key in
            landmarks.contains(where:{$0.name==key}) ? nil:Landmark(id:"new-"+key,name:key,pos:[0,0])
        }
    }
}
extension MapFile {
    var layout:MapDesign {design ?? MapDesign()}
    // Un proyecto antiguo puede guardar el modo junto al mapa, fuera del diseño.
    func withStreetMode(_ city:City,_ mode:String)->MapFile {
        guard city.preset == nil, var d=design, d.rules == nil,
              d.streets != nil || d.objects.contains(where:{$0.polar != nil}) else {return self}
        d.rules=InitialRules(scenario:"custom",mode:mode)
        var file=self
        file.setDesign(d)
        return file
    }
    var hasContent:Bool {design != nil || !moves.isEmpty}
    var suffix:String {design == nil ? ".frostmap.json":".frostdesign.json"}
    var compatible:MapFile {MapFile(scene:scene,sha:sha,moves:moves)}
    mutating func setDesign(_ value:MapDesign){
        design=value
        schema="FrostDesign/1"
    }
}
extension Engine {
    func validateDesign(_ d:MapDesign,city:City)throws {
        if let positions=d.sitePositions {
            let shared=Set((city.sites ?? [:]).values.flatMap{$0}.filter(\.shared).map(\.id))
            guard !positions.isEmpty, Set(positions.keys).isSubset(of:shared),
                  positions.values.allSatisfy(validPosition) else {throw Problem("Posiciones de extracción incompatibles.")}
        }
        let error=Problem("Diseño incompatible. Revisa los objetos, las zonas y las condiciones de inicio.")
        guard Set(d.objects.map(\.id)).count==d.objects.count else {throw error}
        if let streets=d.streets {
            let network = city.preset == nil && d.rules?.mode == "Builders" ? "builders":"normal"
            guard city.preset == nil || (d.rules?.mode ?? "campaign") == "campaign",
                  let net=construction.grids[city.id]?.nets[network], d.anchors[net.id]==nil,
                  !streets.isEmpty, streets.allSatisfy({$0.valid}) else {
                throw Problem("Revisa las calles. Se requiere el centro original y trazos válidos.")
            }
        }
        for o in d.objects {
            try o.validateRole(self)
            guard UUID(uuidString:o.id) != nil,assets[o.asset] != nil,validPosition(o.pos),
                  !o.name.isEmpty,o.name.count<=100,abs(o.rotation)<=360,(0.05...20).contains(o.scale),
                  abs(o.elevation)<=1000,(0...1000000).contains(o.amount),o.footprint.count==4,
                  (o.footprint.allSatisfy({abs($0)<=10000}) || o.footprint == footprints[o.asset]),o.footprint[0]<o.footprint[2],o.footprint[1]<o.footprint[3] else {throw error}
        }
        if let zones=d.zones {
            guard !zones.isEmpty,zones.allSatisfy({$0.count >= 3 && $0.allSatisfy(validPosition)}) else {throw error}
        }
        guard Set(d.anchors.keys).isSubset(of:city.anchors.map(\.id)),d.anchors.values.allSatisfy(validPosition) else {throw error}
        if let r=d.rules {
            guard r.scenario=="custom" || maps.contains(where:{$0.preset?.scenario==r.scenario}),
                  ["campaign","Endurance","Builders","Serenity"].contains(r.mode),
                  (0...23).contains(r.hour),(0...59).contains(r.minute),(-200...60).contains(r.temperature),
                  Set(r.population.keys).isSubset(of:["Workers","Specialists","Children","Automaton"]),
                  Set(r.supplies.keys).isSubset(of:initialStock.keys),
                  r.buildings.keys.allSatisfy({catalog.objects[$0]?.category != nil && catalog.objects[$0]?.category != "Recetas"}),
                  (Array(r.population.values)+Array(r.supplies.values)+Array(r.buildings.values)).allSatisfy({(0...1000000).contains($0)}) else {throw error}
            for ids in [r.available,r.researched] {
                guard Set(ids).count==ids.count,ids.allSatisfy({technologies[$0] != nil}) else {throw error}
            }
        }
    }
}

// Las dos referencias de landship comparten origen, rotación y escala en cfad5aec.
// El proyecto solo conserva la clave y la transformación del conjunto.
enum Landship {
    static let id = "wh_dreadnought"
    static let bounds = [-42.44, -15.40, 43.11, 14.45]
    static let asset = MapAsset(id:id, name:"Acorazado · Acero", group:"Decoración",
        icon:"ferry.fill", kind:"city", parts:["e6e18f50","5dd5174d"].map {
            AssetPart(key:$0, matrix:[8,0,0,0,8,0,0,0,8,0,0,0])
        }, source:"Dreadnought · Invernia · Winterhome · 3D")
}

// La función se asigna a una instancia. El ID de la malla sigue identificando su geometría.
struct ObjectRole: Codable, Equatable {
    enum Kind: String, Codable, CaseIterable {
        case decoration = "Decoración", resource = "Recurso", housing = "Vivienda"
        case building = "Construcción", generator = "Generador", nature = "Naturaleza"
        case infrastructure = "Infraestructura", environment = "Ambiente"
        var icon: String {
            switch self {
            case .decoration: return "cube"
            case .resource: return "shippingbox.fill"
            case .housing: return "house.fill"
            case .building: return "building.2.fill"
            case .generator: return "flame.fill"
            case .nature: return "tree.fill"
            case .infrastructure: return "road.lanes"
            case .environment: return "lightbulb.fill"
            }
        }
    }
    let kind: Kind
    var template: String = ""
    static let gatherable = ["Wood","Coal","Steel","Steam Cores"]
    static let house = "a7377de655c61d9b3745e66c0f2ec651"
    static let homes = [house,"16cf34d7b28d649c874e25c03692b52a","6373a47b5aae7aad2d40767fbe2a88e2"]
    static let houseMeshes: Set<String> = ["86688d49","cdc01873","dbdc9b5f","dec82048"]
    // Plantillas de edificios con dimensiones y restricciones de anillo conocidas.
    static let plots = [
        homes[1]:"d23f4f20", homes[2]:"740303b2",
        "145e292916c2d6826b4c1b7cd624f1ce":"5b1cd890", "ef89bf3e0a1a40bfa149355bdc4e83b5":"8c59d3f0",
        "dba533b5e1b4558e4748ab89aa0070b9":"41215161", "12817dcd6021fe91714474cd291c5259":"81037a91",
        "86c6b20dcd79b083a048d4461ff99971":"c17907e8", "f6a831d9683c3d9b904cd09ded358f8a":"f8e7d530",
        "b3ddd6b2ab8342a76949f39f8efb0c07":"f3afc41c", "6f7cb92029258c8b78442cf5bbcd7b0e":"7853f4fd",
        "99c50bbc0ec952ace541f69166fab316":"e5668414", "59b3ef3d8505aea51a45828da82a1c3d":"423053c3",
        "e6432fcf71e3a7a1794b6d5b5a12f971":"8e69b712"
    ]
    func valid(_ catalog: Catalog) -> Bool {
        switch kind {
        case .resource: return initialStock[template] != nil
        case .housing: return Self.homes.contains(template) && catalog.objects[template] != nil
        case .building:
            guard let item = catalog.objects[template] else { return false }
            return item.category != "Recetas" && !Self.homes.contains(template)
        default: return template.isEmpty
        }
    }
    func title(_ catalog: Catalog) -> String {
        guard !template.isEmpty else { return kind.rawValue }
        return kind.rawValue + " · " + (initialStock[template] ?? catalog.objects[template]?.name ?? template)
    }
}

extension Placed {
    var buildingID: String? {
        if let role { return [.housing,.building].contains(role.kind) ? role.template : nil }
        if ObjectRole.houseMeshes.contains(asset) { return ObjectRole.house }
        return ObjectRole.plots.first { $0.value == asset }?.key
    }
    func lot(_ lots: [String:Lot]) -> Lot? {
        if role == nil, let original = lots[asset] { return original }
        guard let id = buildingID else { return nil }
        if id == ObjectRole.house { return Lot(width:2,depth:2,bearing:0,minimum:nil) }
        guard let key = ObjectRole.plots[id], let lot = lots[key] else { return lots[id] }
        return Lot(width:lot.width,depth:lot.depth,bearing:key == asset ? lot.bearing : 0,minimum:lot.minimum)
    }
    func roleTitle(_ engine: Engine) -> String {
        if let role { return role.title(engine.catalog) }
        if let id = buildingID, let item = engine.catalog.objects[id] {
            return (ObjectRole.homes.contains(id) ? "Vivienda" : "Construcción") + " · " + item.name
        }
        let model = engine.assets[asset]
        if model?.source == "Generator" { return "Generador" }
        return model?.group ?? "Importado"
    }
    func isResource(_ engine: Engine) -> Bool {
        if let role { return role.kind == .resource }
        return engine.assets[asset]?.group == "Recursos"
    }
    func validateRole(_ engine: Engine) throws {
        if let role {
            guard role.valid(engine.catalog), role.kind == .resource ? (1...1000000).contains(amount) : amount == 1
            else { throw Problem("Revisa la función, la plantilla y la cantidad de " + name + ".") }
        }
        if let s = polar {
            guard let lot = lot(engine.construction.lots), (0...3).contains(s.turn), (0...128).contains(s.ring),
                  s.depth == lot.size(s.turn).depth, s.start >= 0, s.start < 360, s.span > 0, s.span <= 360,
                  scale == 1, solid else { throw Problem("Sector incompatible con la función de " + name + ".") }
        }
    }
}
