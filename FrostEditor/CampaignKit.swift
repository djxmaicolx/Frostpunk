import AppKit
import Darwin

// A project or scene cannot supply executable code.
enum SiteKit {
    static let id = "el_ultimo_otono_whatif", title = "El último otoño_WhatIf"
    static let recipe = "Campaigns/site113.frostcampaign.json"
    static let pin = "0627c4af6c0a67487aa546c43fbf5fc098e9d410d3a21e5c06f0e425672e4edd"
    static let v27 = "ceb079a697bab0e83eda9d5d1f4902f74409d06c2941424f0c3a8999645e2310"
    static let v28 = "e4cf9d0c0855d682f8b4a3036db8fb07444c37fe6511c58f56b4e7fa1742d96b"
    static func hosted(_ revision:String?) -> Bool { revision == v28 || revision == v27 }
    static func refreshFallbacks(_ tables:inout [String:[String:String]], from original:[String:String]) {
        guard let english=tables["781880b4"] else { return }
        let changed=english.filter { original[$0.key] != $0.value }
        for language in tables.keys where language != "93d6426a" && language != "781880b4" {
            for (key,value) in changed where tables[language]?[key] == original[key] {
                tables[language]?[key]=value
            }
        }
    }
    static func label(_ revision:String) -> String {
        switch revision {
        case v28: return "v28"
        case v27: return "v27"
        default: return String(revision.prefix(8))
        }
    }
    static let windowsLibrary = "Native/mod.dll"
    static let whatIf = Dependency(id:"WhatIf",version:">=1.0.0")
    static let materials = "4661fdd30406308d1640d420a0a10ea9"
    static let key = "FrostEditor.Site113.SignedReference"
    static func buildingOptions(_ permissions:[String]) -> [String] {
        var seen=Set<String>()
        return permissions.filter { seen.insert($0).inserted }
    }
    static var currentFolder: URL {
        gameFolder.appendingPathComponent("FrostFramework/Mods/WhatIf/Campaign/"+title)
    }
    private static var candidates: [URL] {
        let path="Mods/Campañas/"+title
        return [UserDefaults.standard.url(forKey:key),currentFolder,
                Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(path),
                EditorRuntime.cache.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(path),
                gameFolder.appendingPathComponent("FrostFramework/Mods/"+title)].compactMap{$0}
    }
    static var folder: URL {
        candidates.first(where:{FileManager.default.fileExists(atPath:$0.appendingPathComponent("mod.json").path)}) ?? currentFolder
    }
    static func read(_ base:URL? = nil, expected:String? = nil) throws -> [String:Data] {
        func checked(_ root:URL,_ name:String,_ hash:String? = nil) throws -> Data {
            let url=root.appendingPathComponent(name)
            guard root.isFileURL, url.resolvingSymlinksInPath().path == url.path,
                  let info=try? url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey]),
                  info.isRegularFile == true, let size=info.fileSize, size <= 12*1024*1024,
                  let bytes=try? Data(contentsOf:url), bytes.count == size,
                  hash == nil || digest(bytes)==hash else {
                throw Problem("Localiza la carpeta original de Site113 0.3.4. Falta o ha cambiado " + name)
            }
            return bytes
        }
        let sources = base.map{[$0]} ?? candidates
        for source in sources {
            let root=source.standardizedFileURL.resolvingSymlinksInPath()
            guard let manifest=try? checked(root,"mod.json") else {continue}
            let hash=digest(manifest)
            guard (hash == pin || hosted(hash)), expected == nil || hash == expected else {continue}
            guard let spec=try JSONSerialization.jsonObject(with:manifest) as? [String:Any],
                  let hashes=spec["content"] as? [String:String], hashes.count==(hosted(hash) ? 199:142) else {
                throw Problem("Manifiesto de Site113 incompleto.")
            }
            var result=["mod.json":manifest]
            for (file,hash) in hashes { result[file]=try checked(root,file,hash) }
            if hosted(hash) {
                guard let windows=spec["windows"] as? [String:String], let dll=windows["sha256"] else {
                    throw Problem("Falta la huella de Windows de Site113.")
                }
                result[windowsLibrary]=try checked(root,windowsLibrary,dll)
            }
            return result
        }
        let revision = expected.map(label) ?? "v28 (e4cf9d0c), v27 (ceb079a6) o 0627c4af"
        throw Problem("Localiza la carpeta original de Site113 0.3.4 · " + revision + ".")
    }
    static func destination(_ parent:URL) throws -> URL {
        let root=parent.standardizedFileURL.resolvingSymlinksInPath()
        let fm=FileManager.default
        let target=root.appendingPathComponent(id,isDirectory:true)
        let blocked=(candidates+[gameFolder]).map{$0.standardizedFileURL.resolvingSymlinksInPath().path}
        guard root.isFileURL, !blocked.contains(where:{ $0 != "/" && (root.path+"/").hasPrefix($0+"/") }),
              !root.pathComponents.contains(where:{$0.hasSuffix(".frostmod") || $0.hasSuffix(".app")}),
              !fm.fileExists(atPath:root.appendingPathComponent("mod.json").path),
              !fm.fileExists(atPath:target.path) else {
            throw Problem("Elige una carpeta nueva fuera del juego, el proyecto y la beta. No se sustituye ningún mod.")
        }
        return target
    }
    static func publish(_ output:[String:Data],to dest:URL) throws {
        let fm=FileManager.default, root=dest.deletingLastPathComponent()
        guard try destination(root).path==dest.path else { throw Problem("Destino de campaña no válido.") }
        let temp=root.appendingPathComponent(".frosteditor-"+UUID().uuidString)
        try fm.createDirectory(at:temp,withIntermediateDirectories:false)
        defer { try? fm.removeItem(at:temp) }
        let prefix="Mods/"+id+"/"
        for (path,bytes) in output {
            let file=temp.appendingPathComponent(String(path.dropFirst(prefix.count)))
            guard path.hasPrefix(prefix),file.standardizedFileURL.path.hasPrefix(temp.path+"/") else { throw Problem("Archivo fuera de campaña.") }
            try fm.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
            try bytes.write(to:file,options:.withoutOverwriting)
            guard try Data(contentsOf:file)==bytes else { throw Problem("Copia incompleta · "+path) }
        }
        guard renamex_np(temp.path,dest.path,UInt32(RENAME_EXCL))==0 else { throw Problem("No se pudo crear una carpeta exclusiva para Site113.") }
    }
}

struct CampaignDraft:Codable,Equatable {
    typealias Row=[String:Any]
    let site:Bool, scene:String, owner:String
    var summary:String
    var referencePin:String?
    var sitePin:String {referencePin ?? SiteKit.pin}
    var coverPNG:Data?
    var expansionCard:[String:String]?
    var winterLayout:WinterLayout?
    var railway:CampaignRailEdits?
    var group="Campañas"
    var materials=true
    var upkeep=0
    var world=WorldEdits()
    var stories=StoryEdits()
    var chapters=[CampaignEpisode]()
    var universalStories:[UniversalStoryItem]?
    var excludedBuildings=Set<String>()
    var tabs:[String:String]?
    static let phases=["constructionTabs","winterTabs","excludedTabs"]
    static let workshop:[(String,String,Int)]=[
        ("Builders_Generator","Generador",0),("Builders_Health_Food_Exploration","Salud, comida y exploración",0),
        ("Builders_Resources","Recursos de la obra",0),("Builders_Heat","Calefacción de la obra",0),
        ("Heating","Calefacción",1),
        ("Exploration_Industry","Exploración e industria",1),("Resources","Recursos de invierno",1),
        ("Food_Health_Shelter","Comida, salud y vivienda",1),("Builders_Heat_Health_Shelter","Calor, salud y vivienda de la obra",2)]
    var workshop:[(String,String,Int)] {
        guard SiteKit.hosted(sitePin) else {return Self.workshop}
        return Array(Self.workshop.prefix(4)) + [
            ("Builders_Heat_Health_Shelter","Calor, salud y vivienda de la obra",2),
            ("Heating","Calefacción",2),("Exploration_Industry","Exploración e industria",2),
            ("Resources","Recursos de invierno",1),("Food_Health_Shelter","Comida, salud y vivienda",1),
            ("Builders_Site113Economy","Economía de invierno",1),
            ("Builders_Site113Heating","Calefacción de invierno",1),
            ("Builders_Site113Industry","Industria de invierno",1)]
    }
    func phaseLists(_ changes:[String:String]) throws -> [String:[String]] {
        let phases=Self.phases
        guard changes.keys.allSatisfy({key in workshop.contains(where:{$0.0==key})}),changes.values.allSatisfy(phases.contains) else {
            throw Problem("Pestaña del Taller desconocida.")
        }
        var result=Dictionary(uniqueKeysWithValues:phases.map{($0,[String]())})
        for row in workshop {result[changes[row.0] ?? phases[row.2],default:[]].append(row.0)}
        guard result[phases[0]]?.isEmpty==false,result[phases[1]]?.isEmpty==false else {
            throw Problem("El Taller necesita al menos una pestaña de obra y otra de invierno.")
        }
        return result
    }
    var progression:CampaignProgression?
    var laws=Set<String>()
    var weather="", population="", resources=""
    static let bases=[
        "13c36b98":("a8d3c3f91c5277a0a34a3b1f8cd4a016","d1bc59d02a037d8d1d412c683c9ddc2a","abffde98fc17e8921d495b49e5928974"),
        "06a7bdeb":("dcff55fe3b14b7bd924d4ff4ace63190","f46aec21bfd55288bc44d803b9360b58","b201e25bcda427b48c410d87ab2fd711"),
        "814a3248":("62c80da37627fc959742eb032280499a","e40204835eb9f68b96483582574498e9","1b7535220b8344a69d46dcfb9abee461"),
        "f3b88360":("24b1241a42435cae4645bacef5421027","f872e20d320b7495e6419a9744e7278f","29975bc7cfa42ca6a64e397825b88b54"),
        "0d8ed6c5":("74d038d9e378b28f8446fee15c178686","9b60b976247489a968406535acd6e6fc","08d08ee268c19399524596ed66637124"),
        "5c086a66":("022e24eeea9b029feb4c4de3082e2150","5dd33d315e225895a8481f8ef0441ebd","5d09c7087c31ebb58e4b2bad10cd9647")]
    static func create(_ engine:Engine,site:Bool,scene:String,owner:String,title:String,expected:String?=nil) throws -> ModWorkspace {
        let source=site ? "0d8ed6c5" : scene
        guard let city=engine.maps.first(where:{$0.id==source}),city.preset != nil else {throw Problem("Falta la ciudad de partida.")}
        let id=site ? SiteKit.id : owner
        var mod=Mod(), extras=Extras(name:site ? SiteKit.title : title)
        var draft=Self(site:site,scene:source,owner:id,summary:"Una expedición se enfrenta al invierno.")
        if site {
            let files=try SiteKit.read(expected:expected)
            guard let raw=files[SiteKit.recipe],let doc=try JSONSerialization.jsonObject(with:raw) as? Row,
                  let scenario=doc["scenario"] as? Row,let description=scenario["description"] as? String else {throw Problem("Falta la historia de Site113.")}
            guard let manifest=files["mod.json"] else {throw Problem("Falta el manifiesto.")}
            draft.referencePin=digest(manifest)
            if SiteKit.hosted(draft.sitePin) {mod.dependencies=[SiteKit.whatIf]}
            draft.summary=description; draft.group="What If"; mod.version="0.3.4"
        } else {
            draft.summary=authorText("Una expedición se enfrenta al invierno.","An expedition faces the winter.")
            draft.group=authorText("Campañas","Campaigns")
            _=try CampaignBase.make(scene:source,owner:id,title:title,summary:draft.summary,group:draft.group)
        }
        extras.campaign=draft
        let w=ModWorkspace(project:Project(profile:engine.catalog.profile,mods:[id:mod]),active:id,
            map:MapFile(scene:source,sha:city.sha),mode:"Endurance",extras:extras,binaries:[:])
        try w.validate(engine)
        return w
    }
    func checkScope(_ work:ModWorkspace,_ engine:Engine) throws {
        let extra=work.extras
        guard work.active==owner,work.project.mods.count==1,scene==work.map.scene,Self.bases[scene] != nil,
              !site || (owner==SiteKit.id && scene=="0d8ed6c5" && work.project.mods[owner]?.version=="0.3.4") else {
            throw Problem("Conserva el identificador, la versión de Site113 y el mapa elegidos en Guía. Exporta otros mods por separado.")
        }
        let current=site && SiteKit.hosted(sitePin)
        guard site ? (sitePin == SiteKit.pin || current) : referencePin == nil,
              current || (coverPNG == nil && expansionCard == nil && winterLayout == nil && railway == nil) else {
            throw Problem("La portada, la estación y el Taller de invierno requieren la referencia v28 o v27 de Site113.")
        }
        if current && work.project.mods[owner]?.dependencies.contains(SiteKit.whatIf) != true {
            throw Problem("La campaña necesita la dependencia WhatIf@1.0.0.")
        }
        try railway?.validate()
        try CampaignEpisode.validate(chapters)
        try UniversalStory.validate(universalStories ?? [], chapters:chapters)
        var design=work.map.layout
        design.rules=nil
        guard design==MapDesign(),work.map.moves.isEmpty,extra.customGround==nil,extra.independent != true,
              extra.brushes.isEmpty,extra.instances.isEmpty,extra.land==nil else {
            throw Problem("La escena clonada admite los ajustes de Guía. Guarda las ediciones directas del mapa o Tierrahelada en un proyecto independiente y restáuralas aquí antes de exportar.")
        }
        guard site || (world.derivedOnly && stories==StoryEdits() && materials && upkeep==0 && excludedBuildings.isEmpty && tabs==nil) else {throw Problem("Los controles de Site113 requieren su base.")}
        guard [weather,resources,population].allSatisfy({ $0.isEmpty || Self.bases[$0] != nil }),
              (0...100).contains(upkeep),laws.isSubset(of:Set(ProjectTreeBlocks.shared.names["law"]?.keys.map{$0} ?? [])) else {throw Problem("Revisa los perfiles y las leyes de inicio.")}
    }
    func bundle(_ work:ModWorkspace,_ engine:Engine,_ additions:[String:Data]) throws -> [String:Data] {
        var files=additions
        var title=work.extras.name
        var doc:Row, original:Row=[:]
        let reference=site ? try SiteKit.read(expected:sitePin) : [:]
        let key=site ? SiteKit.recipe : "Campaigns/"+owner+".frostcampaign.json"
        if site {
            guard let bytes=reference[key],let base=try JSONSerialization.jsonObject(with:bytes) as? Row else {throw Problem("Falta la receta de Site113.")}
            original=base; doc=base
            guard files.keys.allSatisfy({reference[$0] == nil && !$0.lowercased().hasPrefix("native/")}) else {
                throw Problem("El proyecto intenta sustituir un archivo reservado de Site113.")
            }
            for (file,data) in reference where file != "mod.json" && file != SiteKit.windowsLibrary {files[file]=data}
            try world.apply(to:&doc)
            try railway?.apply(to:&doc, files:&files)
            try stories.apply(to:&doc)
        } else {
            doc=try CampaignBase.make(scene:scene,owner:owner,title:work.extras.name,summary:summary,group:group)
        }
        guard var scenario=doc["scenario"] as? Row,let guid=scenario["id"] as? String,
              var buildings=scenario["buildings"] as? Row,var tech=doc["technology"] as? Row,
              var book=scenario["laws"] as? Row,
              var base=engine.maps.first(where:{$0.id==scene})?.preset else {throw Problem("Configuración de campaña incompleta.")}
        var fields=(scenario["fields"] as? Row) ?? [:]
        if site {
            if SiteKit.hosted(sitePin) {
                title=title.trimmingCharacters(in:.whitespacesAndNewlines)
                guard !title.isEmpty,title.unicodeScalars.count<=96,title.rangeOfCharacter(from:.controlCharacters)==nil else {
                    throw Problem("Escribe un nombre de campaña de 1 a 96 caracteres en una línea.")
                }
                if title != SiteKit.title {
                    scenario["displayName"]=title
                    scenario.removeValue(forKey:"titleFrames")
                }
            }
            guard !summary.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,summary.unicodeScalars.count<=2048,!summary.contains("\0"),
                  var economy=doc["economy"] as? Row,var profiles=economy["steamProfiles"] as? [Row], !profiles.isEmpty,
                  let unlocks=scenario["startingUnlocks"] as? [String],
                  let allowed=buildings["unlockGuids"] as? [String],excludedBuildings.isSubset(of:Set(allowed)) else {throw Problem("Revisa el resumen y las reglas de Site113.")}
            if let tabs,!tabs.isEmpty {
                guard var phases=tech["phaseTabs"] as? Row else {throw Problem("Falta la transición de invierno.")}
                for (key,list) in try phaseLists(tabs) {phases[key]=list}
                tech["phaseTabs"]=phases
            }
            scenario["description"]=summary
            if !materials {scenario["startingUnlocks"]=unlocks.filter{$0 != SiteKit.materials}}
            if upkeep != 0 {profiles[0]["upkeep"]=Double(upkeep); economy["steamProfiles"]=profiles; doc["economy"]=economy}
            buildings["unlockGuids"]=allowed.filter{!excludedBuildings.contains($0)}
        }
        if let rules=work.map.layout.rules {
            if rules.hour != base.hour || rules.minute != base.minute {
                fields["time"]=["hour":rules.hour,"minute":rules.minute]
                base.hour=rules.hour; base.minute=rules.minute
            }
            if rules.researched != base.researched {
                guard rules.researched.allSatisfy({engine.technologies[$0] != nil}) else {throw Problem("Tecnología de inicio desconocida.")}
                tech["starting"]=rules.researched; base.researched=rules.researched
            }
            guard base==rules else {throw Problem("Usa los perfiles de población, clima y provisiones de Guía. Los cambios individuales de Mapa → Inicio actuarían sobre la campaña original.")}
        }
        if let profile=Self.bases[weather] { fields["weather"]=[profile.0] }
        if let profile=Self.bases[population] { fields["populations"]=[profile.1] }
        if let profile=Self.bases[resources] { fields["resources"]=[profile.2] }
        if !fields.isEmpty { scenario["fields"]=fields }
        if !laws.isEmpty { book["starting"]=laws.sorted() }
        if site && progression != nil {throw Problem(authorText("Los ajustes del Taller son de una campaña propia.","Workshop settings require a standalone campaign."))}
        if !site && (progression != nil || !laws.isEmpty) {
            guard let tree=ProjectTreeBlocks.shared.campaignTrees[base.scenario] else {
                throw Problem(authorText("Regenera el catálogo para recuperar las leyes y tecnologías de esta base.","Rebuild the catalog to load this base's laws and technologies."))
            }
            try tree.apply(progression ?? CampaignProgression(),laws:laws,researched:Set(base.researched),tech:&tech,book:&book)
        }
        scenario["buildings"]=buildings; scenario["laws"]=book
        doc["scenario"]=scenario; doc["technology"]=tech
        if !site { try world.applyVisits(scene:scene,guid:guid,base:base,to:&doc) }
        if !chapters.isEmpty {
            try CampaignEpisode.validate(chapters)
            var nodes=doc["trees"] as? [Row] ?? []
            for item in chapters {nodes += try item.nodes(guid,base)}
            doc["trees"]=nodes
        }
        if let stories=universalStories,!stories.isEmpty {
            var nodes=doc["trees"] as? [Row] ?? []
            nodes += try UniversalStory.nodes(stories,chapters:chapters,guid:guid,base:base)
            doc["trees"]=nodes
        }
        try winterLayout?.apply(to:&doc)
        if !site || !NSDictionary(dictionary:doc).isEqual(to:original) {
            files[key]=try JSONSerialization.data(withJSONObject:doc,options:[.sortedKeys,.withoutEscapingSlashes])
        }
        var package=try engine.bundleFiles(work.project,primary:owner,title:title,author:work.extras.author,additions:files)
        if site {
            let path=owner+"/mod.json"
            guard let raw=package[path],var spec=try JSONSerialization.jsonObject(with:raw) as? Row,let manifest=reference["mod.json"],
                  let pinned=try JSONSerialization.jsonObject(with:manifest) as? Row else {throw Problem("Falta el manifiesto.")}
            spec=pinned.merging(spec){_,edited in edited}
            if let dll=reference[SiteKit.windowsLibrary] {package[owner+"/"+SiteKit.windowsLibrary]=dll}
            package[path]=NSDictionary(dictionary:spec).isEqual(to:pinned) ? manifest : try JSONSerialization.data(withJSONObject:spec,options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes])
        }
        return Dictionary(uniqueKeysWithValues:package.map{("Mods/"+$0.key,$0.value)})
    }
}
extension Studio {
    var campaignExport:String {
        extra.campaign?.site == true && extra.campaign?.sitePin == SiteKit.pin ? "Exportar carpeta…" : "Exportar ZIP…"
    }
    func beginCampaign(_ site:Bool,scene:String="",owner:String="",title:String="",expected:String?=nil) {
        do {
            let project=try CampaignDraft.create(engine,site:site,scene:scene,owner:owner,title:title,expected:expected)
            if presentWorkspace(project) { report=site ? "Site113 0.3.4 · Cambios en un proyecto aparte" : "Campaña derivada · "+owner }
        } catch { report=error.localizedDescription }
    }
}
