import SwiftUI
import ImageIO

actor LibraryIndexReader {
    static let shared=LibraryIndexReader()
    private struct FileStamp:Equatable {
        let url:URL, number:UInt64, size:UInt64, modified:Date
        init?(_ file:URL) {
            url=file.resolvingSymlinksInPath()
            guard let attrs=try? FileManager.default.attributesOfItem(atPath:url.path),
                  let id=attrs[.systemFileNumber] as? NSNumber, let bytes=attrs[.size] as? NSNumber,
                  let date=attrs[.modificationDate] as? Date else {return nil}
            number=id.uint64Value
            size=bytes.uint64Value
            modified=date
        }
    }
    private var current:(folder:URL,index:FileStamp,receipt:FileStamp,task:Task<ResourceIndex,Error>)?

    func read(_ folder:URL,refresh:Bool=false) async throws -> ResourceIndex {
        guard let index=FileStamp(folder.deletingLastPathComponent().appendingPathComponent("index.js")),
              let receipt=FileStamp(folder.appendingPathComponent("Ready.json")) else {
            current=nil
            return try ResourceIndex(folder:folder)
        }
        if !refresh,let current,current.folder==folder,current.index==index,current.receipt==receipt {
            return try await current.task.value
        }
        let task=Task.detached(priority:.userInitiated){try ResourceIndex(folder:folder)}
        current=(folder,index,receipt,task)
        do {return try await task.value}
        catch {
            if current?.task==task {current=nil}
            throw error
        }
    }
}

// Parse the container as data without executing cached scripts.
struct ResourceIndex {
    struct Item: Decodable {
        let id, title, type, group, name, origin, pack, path:String
        let info, preview, icon, editor, sha:String?
        var ending:Bool { type=="Imágenes" && (group=="Finales" || tags.contains("Finales")) }
        var audio:Bool { ["ogg","wav","mp3","flac","m4a"].contains((path as NSString).pathExtension.lowercased()) }
        var hasPreview:Bool {image != nil || audio}
        let tags:[String]
        let bytes:Int64
        var model:Bool {type == "Modelos" && pack == "templates"}
        // Identify physical models by their two supported representations. Titles and icons are ambiguous.
        var buildingModelID:String? {
            if model {return id}
            guard origin=="FrostEditor" else {return nil}
            switch pack {
            case "Models" where path=="Recursos/Editor/Models/\(id).json":return id
            case "Thumbnails" where path=="Recursos/Editor/Thumbnails/\(id).png":return id
            default:return nil
            }
        }
        var entityMember:String? {
            guard type=="Plantillas",pack=="templates",group=="Entidades de juego",
                  origin=="Steam" || origin=="Frost162" else {return nil}
            return id
        }
        var image:String? {
            if let preview {return preview}
            return ["png","jpg","jpeg","webp"].contains((path as NSString).pathExtension.lowercased()) ? path:nil
        }
    }
    private struct Manifest:Decodable {
        let schema:Int, reader:String, inventory:String, packs:[String:Int], items:[Item]
    }
    private struct Receipt:Decodable {
        struct Source:Decodable {let reader:String}
        let inventory:String, source:Source
    }
    let art:LibraryCompositions
    let root:URL, rows:[Item], types:[String], terms:[String], counts:[String:Int]
    static func fold(_ text:String)->String {
        text.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:Locale(identifier:"es"))
    }
    static func file(_ root:URL,_ path:String)->URL? {
        guard !path.hasPrefix("/"), !path.contains(".."), !path.contains("\\"), !path.contains(":"),
              !path.contains("\0"), path.hasPrefix("Recursos/") else{return nil}
        let url=root.appendingPathComponent(path).resolvingSymlinksInPath()
        guard url.path.hasPrefix(root.path+"/Recursos/"),(try? url.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile)==true else{return nil}
        return url
    }
    init(folder:URL, index:URL?=nil) throws {
        let root=folder.deletingLastPathComponent().deletingLastPathComponent().resolvingSymlinksInPath()
        guard let url=index ?? Self.file(root,"Recursos/index.js") else {
            throw Problem("Falta Recursos/index.js en FrostEditor Cache. Cuando termine la preparación, pulsa Actualizar.")
        }
        let data=try Data(contentsOf:url,options:.mappedIfSafe)
        let prefix=Data("window.CATALOG=".utf8)
        guard data.starts(with:prefix),data.suffix(2)==Data(";\n".utf8),data.count<128*1024*1024 else {throw Problem("Índice de recursos no reconocido.")}
        let doc=try JSONDecoder().decode(Manifest.self,from:data.dropFirst(prefix.count).dropLast(2))
        guard doc.schema==2,
              let receipt=Self.file(root,"Recursos/Editor/Ready.json"),
              receipt.deletingLastPathComponent().path == folder.resolvingSymlinksInPath().path,
              let ready=try? JSONDecoder().decode(Receipt.self,from:Data(contentsOf:receipt)),
              ready.source.reader==doc.reader, ready.inventory==doc.inventory,
              doc.items.allSatisfy({$0.path.hasPrefix("Recursos/")}),
              Set(doc.items.map(\.path)).count==doc.items.count,
              doc.items.filter({$0.origin=="Steam" || $0.origin=="Histórico"}).count == doc.packs.values.reduce(0,+)
        else {throw Problem("El catálogo y su inventario de recursos no coinciden.")}
        self.root=root
        rows=doc.items
        var artwork=LibraryCompositions()
        if index==nil,!doc.items.isEmpty {
            do {artwork=try LibraryCompositions(root:root,fingerprint:digest(data),items:doc.items)}
            catch {artwork.unavailable=true}
        }
        art=artwork
        var totals=[String:Int]()
        for row in rows {
            totals[row.type,default:0]+=1
            if row.ending || artwork.endings.contains(row.path) {totals["@end",default:0]+=1}
            if artwork.own(row)?.composite==true {totals["@layers",default:0]+=1}
        }
        counts=totals
        types=Set(doc.items.map(\.type)).sorted()
        let labels=EditorLanguage.catalog
        terms=doc.items.map { i in
            var fields=[i.id,i.title,i.type,i.group,i.name,i.origin,i.pack,i.info ?? "",i.path,i.editor ?? "",i.sha ?? ""]+i.tags
            fields.append(LibraryText.label(i.title,true))
            fields += artwork.terms(i)
            if let tags=artwork.tags[i.path] {fields += tags + tags.compactMap{labels[$0]}}
            fields += ([i.type,i.group,i.origin]+i.tags).compactMap{labels[$0]}
            return Self.fold(fields.joined(separator:" "))
        }
    }
    func matches(_ text:String,_ type:String)->[Int] {
        let keys=Self.fold(text).split(separator:" ").map(String.init)
        return rows.indices.filter { i in (type.isEmpty || rows[i].type==type) && keys.allSatisfy{terms[i].contains($0)} }
    }
    func thumbnail(_ item:Item)->CGImage? {
        guard let path=item.image else {return nil}
        return Self.artwork(root,path,720)
    }
    static func artwork(_ root:URL,_ path:String,_ size:Int)->CGImage? {
        guard let url=Self.file(root,path),
              let src=CGImageSourceCreateWithURL(url as CFURL,nil) else{return nil}
        return CGImageSourceCreateThumbnailAtIndex(src,0,[
            kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceThumbnailMaxPixelSize:size,
            kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary)
    }
}

struct ResourceAccess:View {
    @ObservedObject var s:Studio
    var models=false
    var body:some View {
        Button {
            s.libraryStart = models ? "Modelos":""
            s.section = .library
        } label: {Label(tr("Catálogo del juego"),systemImage:"square.grid.3x3")}
    }
}

enum LibraryText {
    static func label(_ value:String,_ english:Bool)->String {
        guard english else {return value}
        if let translated=EditorLanguage.catalog[value] {return translated}
        guard !value.contains("/") else {return value}
        if value.contains(" · ") {
            return value.components(separatedBy:" · ").map{label($0,true)}.joined(separator:" · ")
        }
        if let space=value.lastIndex(of:" ") {
            let key=String(value[..<space]),suffix=String(value[value.index(after:space)...])
            if !suffix.isEmpty,suffix.allSatisfy(\.isNumber),let text=EditorLanguage.catalog[key] {
                return text+" "+suffix
            }
            if ["obra","ruinas"].contains(suffix),let text=EditorLanguage.catalog[suffix] {
                return key+" "+text
            }
        }
        return value
    }
    static func count(_ n:Int,_ en:Bool)->String {
        String(n.formatted(.number.locale(Locale(identifier:"en_US")))).replacingOccurrences(of:",",with:en ? ",":".")
    }
}

struct LibraryFilter: Equatable {
    var type="",query="",group="",origin="",pack="",tag=""
    var preview=false
    var order=0
    var active:Bool {preview || ![query,group,origin,pack,tag].allSatisfy(\.isEmpty)}
}
struct LibraryResult {
    var indices=[Int]()
    var facets=[[String:Int]](repeating:[:],count:4)
}
extension ResourceIndex {
    static let featured = Dictionary(uniqueKeysWithValues:
        "5f67c000 34853e3d 110a58ea ca549a36 251f9d26 272c9697 985b4d1a af54bae3 090ecd5b 403ff5e0 1b93dde6 8c4c2c4d 20572d4b 2d261eb7 9e8254b4 0d81ff0c a0097588 527a5ffd 2eeab158 f55b20b6 40460de8 a8cd119d e5668414 c17907e8 3eb06b73 d23f4f20 a48fad87 4556fa4f".split(separator:" ").enumerated().map{(String($0.element),$0.offset-100)})
    func browse(_ filter:LibraryFilter,_ favorites:Set<String>,_ english:Bool) throws -> LibraryResult {
        var result=LibraryResult()
        let q=Self.fold(filter.query)
        let words=q.split(separator:" ").map(String.init)
        var ranks=[Int](repeating:0,count:rows.count)
        var names=[String](repeating:"",count:rows.count)
        for (i,r) in rows.enumerated() {
            if i%256==0 {try Task.checkCancellation()}
            switch filter.type {
            case "@end": if !r.ending && !art.endings.contains(r.path) {continue}
            case "@layers": if art.own(r)?.composite != true {continue}
            case "@fav": if !favorites.contains(r.path) {continue}
            case "":break
            default:if filter.type != r.type {continue}
            }
            if filter.preview && !r.hasPreview && art.links[r.path]?.isEmpty != false {continue}
            if !words.allSatisfy({terms[i].contains($0)}) {continue}
            let tags=art.tags[r.path] ?? r.tags
            var mask=0
            if !filter.group.isEmpty && r.group != filter.group {mask |= 1}
            if !filter.origin.isEmpty && r.origin != filter.origin {mask |= 2}
            if !filter.pack.isEmpty && r.pack != filter.pack {mask |= 4}
            if !filter.tag.isEmpty && !tags.contains(filter.tag) {mask |= 8}
            if mask & 14 == 0 {result.facets[0][r.group,default:0]+=1}
            if mask & 13 == 0 {result.facets[1][r.origin,default:0]+=1}
            if mask & 11 == 0 {result.facets[2][r.pack,default:0]+=1}
            if mask & 7 == 0 {for t in tags {result.facets[3][t,default:0]+=1}}
            guard mask==0 else {continue}
            result.indices.append(i)
            let scene=art.own(r)
            let title=scene?.label(english) ?? LibraryText.label(r.title,english)
            names[i]=title.lowercased()
            let format=scene?.composite==true ? (scene?.ship==true ? -2:-1) : r.image != nil || scene != nil ? 0 : r.audio ? 4 : 8
            let source=r.origin=="Histórico" ? 3 : r.origin=="FrostEditor" ? 2 : 0
            if words.isEmpty && r.origin=="Steam" && r.image != nil && (r.type=="Imágenes" || r.type=="Modelos"),let rank=Self.featured[r.id] {ranks[i]=rank}
            else {
                let relevance=words.isEmpty || r.id==q || names[i]==q ? 0 : names[i].contains(q) ? 1:2
                ranks[i]=format+source+16*relevance
            }
        }
        try Task.checkCancellation()
        result.indices.sort { a,b in
            switch filter.order {
            case 0:if ranks[a] != ranks[b] {return ranks[a]<ranks[b]}
            case 2:return names[a]>names[b]
            case 3:return rows[a].bytes>rows[b].bytes
            case 4:return rows[a].bytes<rows[b].bytes
            case 5:return rows[a].id<rows[b].id
            default:break
            }
            return names[a]<names[b]
        }
        return result
    }
}
