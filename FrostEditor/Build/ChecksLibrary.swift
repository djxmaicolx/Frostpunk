import SwiftUI
import WebKit

// Use signed code or an isolated resource directory.
@main @MainActor struct ChecksLibrary {
    static func main() async throws {
        NSApplication.shared.appearance=NSAppearance(named:.darkAqua)
        let dir=EditorRuntime.cache
        let catalog=try ResourceIndex(folder:dir)
        let studio=Studio(try Engine(dir))
        let art=GameInterface(folder:dir)
        precondition(GameLabels.english["Calefactores"]=="Heaters")
        precondition(GameLabels.tables.law["Tratamientos radicales"]=="Radical Treatment")
        print("GAME_LABELS",GameLabels.english.count,GameLabels.tables.law.count,GameLabels.tables.event.count)
        let lang=EditorLanguage.shared
        let old=lang.english
        defer {lang.english=old}
        guard catalog.counts["@end"]==50, catalog.rows.count==40408,
              catalog.rows.filter({$0.model && $0.origin=="Steam" && $0.tags.contains("FrostMaps")}).count==1882 else {throw Problem("Inventario")}
        guard ResourceIndex.artwork(catalog.root,"Recursos/Frostpunk.png",128) != nil,
              catalog.rows.filter({$0.icon != nil}).count==3566,
              let illustrated=catalog.rows.first(where:{$0.id=="f0f69cff" && $0.type=="Plantillas"}),
              let symbol=illustrated.icon, ResourceIndex.artwork(catalog.root,symbol,120) != nil,
              !illustrated.hasPreview else {throw Problem("Ilustraciones de la biblioteca")}
        for english in [false,true] {
            lang.english=english
            let filter=LibraryFilter(type:"Modelos",query:english ? "86688d49 House":"86688d49 Casa")
            let ids=try catalog.browse(filter,[],english).indices
            guard let first=ids.first, catalog.rows[first].id=="86688d49",catalog.thumbnail(catalog.rows[first]) != nil else {throw Problem("Casa")}
            let alternate=try catalog.browse(LibraryFilter(type:"Modelos",query:english ? "86688d49 Casa":"86688d49 House"),[],english)
            precondition(ids==alternate.indices)
            let path=catalog.rows[first].path
            let favs=try catalog.browse(LibraryFilter(type:"@fav"),[path],english)
            precondition(favs.indices==[first])
            let models=try catalog.browse(LibraryFilter(type:"Modelos",group:"Construcciones"),[],english)
            precondition(models.indices.count==707)
            let titles=SectionID.allCases.map{tr($0.rawValue)}
            print("LANG",titles)
            if english {precondition(titles==["Project","Guide","Blocks","Buildings","Systems","Map","Events","Research","Laws","Menu","Frostland","Library","Create","Test and export"])}
        }
        let window=NSWindow(contentRect:NSRect(x:0,y:0,width:1160,height:755),styleMask:.borderless,backing:.buffered,defer:false)
        window.setFrameOrigin(NSPoint(x:-3800,y:-3800))
        window.isReleasedWhenClosed=false
        studio.section = .library
        lang.english=false
        let host=NSHostingView(rootView:Workspace(s:studio,art:art))
        window.contentView=host
        window.orderBack(nil)
        func containsWeb(_ view:NSView)->Bool {view is WKWebView || view.subviews.contains(where:containsWeb)}
        func shot(_ name:String,_ w:Int=1160,_ h:Int=755,_ ms:Int=450) async throws {
            window.setContentSize(NSSize(width:w,height:h))
            try await Task.sleep(nanoseconds:UInt64(ms)*1_000_000)
            host.layoutSubtreeIfNeeded()
            guard Int(host.bounds.width)==w && Int(host.bounds.height)==h else {throw Problem("Dimensiones · "+name+" "+String(describing:host.bounds))}
            if studio.section == .library {precondition(!containsWeb(host))}
            let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:w,pixelsHigh:h,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
            bitmap.size=host.bounds.size
            host.cacheDisplay(in:host.bounds,to:bitmap)
            let file=EditorRuntime.temporary.appendingPathComponent(name+".png")
            try bitmap.representation(using:.png,properties:[:])!.write(to:file)
            print(name,w,h)
        }
        try await shot("Biblioteca",1512,840,2600)
        lang.english=true
        try await shot("Library")
        try await shot("Minimum",1030,625)
        studio.section = .workshop
        try await shot("Project")
        studio.section = .systems
        try await shot("Systems")
        studio.section = .editor
        try await shot("Buildings")
        studio.libraryStart="Modelos"
        studio.section = .library
        try await shot("Gallery",1160,755,2500)
        func browser(_ view:NSView)->WKWebView? {
            if let page=view as? WKWebView {return page}
            for child in view.subviews {if let page=browser(child) {return page}}
            return nil
        }
        let modes:[SectionID:String]=[.events:"event",.research:"tech",.laws:"law",.menu:"menu",.land:"land"]
        for screen:SectionID in [.guide,.blocks,.map,.events,.research,.laws,.menu,.land] {
            studio.section=screen
            if modes[screen] != nil || screen == .map {
                let ready=screen == .map ? "typeof state==='object' && gpu.ready() && document.getElementById('top').textContent==='Top-down'" : "typeof mode==='string' && mode==='\(modes[screen]!)' && document.body.innerText.trim().length>20"
                var loaded=false
                for _ in 0..<120 {
                    try await Task.sleep(nanoseconds:250_000_000)
                    if let page=browser(host),(try? await page.evaluateJavaScript("document.documentElement.lang==='en' && "+ready)) as? Bool == true {
                        if let target=[SectionID.laws:"Radical Treatment",.events:"Survivors reach the city",.research:"Steam Hub"][screen] {
                            guard (try? await page.evaluateJavaScript("document.body.innerText.toLowerCase().includes('\(target.lowercased())')")) as? Bool == true else {continue}
                        }
                        loaded=true
                        print("READY",tr(screen.rawValue),(try? await page.evaluateJavaScript("document.body.innerText.slice(0,120).replaceAll(String.fromCharCode(10),' ')")) ?? "")
                        break
                    }
                }
                if !loaded {throw Problem("Panel sin terminar · "+tr(screen.rawValue)+" · "+studio.report)}
            }
            try await shot(tr(screen.rawValue),1250,800,550)
        }
        print("LIBRARY_NATIVE_OK",catalog.rows.count)
    }
}
