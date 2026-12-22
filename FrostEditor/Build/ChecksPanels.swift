import SwiftUI
import CryptoKit

@main @MainActor struct ChecksPanels {
    static func main() throws {
        NSApplication.shared.appearance=NSAppearance(named:.darkAqua)
        let s=Studio(try Engine(EditorRuntime.cache))
        let out=URL(fileURLWithPath:CommandLine.arguments[1])
        let size=NSSize(width:348,height:560)
        let window=NSWindow(contentRect:NSRect(origin:.zero,size:size),styleMask:.borderless,backing:.buffered,defer:false)
        window.setFrameOrigin(NSPoint(x:-3000,y:-3000))
        window.isReleasedWhenClosed=false
        window.orderBack(nil)
        let memory=ProcessInfo.processInfo.environment["FROSTEDITOR_PANEL_IN_MEMORY"]=="1"
        var lines=["id\tvariante\truta\tpestaña\tbotones sin enlace\tpng\tsha256"]
        func capture(_ view:PlayerCard,_ name:String) throws ->String {
            let host=NSHostingView(rootView:view.selector.background(ink).preferredColorScheme(.dark))
            window.contentView=host
            window.setContentSize(size)
            RunLoop.main.run(until:Date().addingTimeInterval(0.055))
            host.layoutSubtreeIfNeeded()
            guard host.bounds.size==size,let img=host.bitmapImageRepForCachingDisplay(in:host.bounds) else {throw Problem("Límites "+name)}
            host.cacheDisplay(in:host.bounds,to:img)
            let data=img.representation(using:.png,properties:[:])!
            precondition(!data.isEmpty)
            if !memory {try data.write(to:out.appendingPathComponent(name+".png"))}
            return SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()
        }
        let originals=s.engine.buildings.merging(NativeRoute.entities){a,_ in a}
        precondition(NativeRoute.all.count==67)
        let linked=Set(OriginalRecord.index.compactMap{$0.value.panelName==nil ? nil:$0.key})
        var checked=Set<String>()
        let before=try s.work.contents(s.engine)
        // Se permite retomar capturas de la misma ejecución solo si la fila,
        // su huella y la correspondencia uno a uno coinciden.
        var existing=[String:[String]]()
        var reused=0
        let prior=memory ? nil : ProcessInfo.processInfo.environment["FROSTEDITOR_PANEL_RESUME"].map{URL(fileURLWithPath:$0)}
        if let prior {
            let raw=try String(contentsOf:prior.appendingPathComponent("Vistas.tsv"),encoding:.utf8)
            let rows=raw.components(separatedBy:"\n").dropFirst().map{$0.components(separatedBy:"\t")}.filter{$0.count==7}
            for (_,group) in Dictionary(grouping:rows,by:{$0[5].lowercased()}) where group.count==1 {
                let row=group[0]
                existing[row.prefix(4).joined(separator:"\t")]=row
            }
        }
        var count=0
        for key in originals.keys.sorted(by:{originals[$0]!.template < originals[$1]!.template}) {
            let src=originals[key]!
            for (j,v) in src.variants.enumerated() {
                count+=1
                let panel=s.player(key,v.scenario,nil,nil)!
                let original=OriginalRecord.identity(key,v.scenario)
                precondition(checked.insert(original).inserted && panel.identity==original)
                precondition(OriginalRecord.index[original]?.panelName==panel.routeName)
                let inspection=s.player(key,v.scenario,nil,nil,inspection:true)!
                precondition(inspection.session !== panel.session && inspection.tabKeys==panel.tabKeys)
                let previous=s.picked
                inspection.move(1)
                precondition(s.picked==previous)
                for route in inspection.declaredSwitches {
                    precondition(NativeRoute.all[String(route.dropFirst(3))] != nil)
                }
                for i in panel.labels.indices {
                    panel.session.page=i
                    precondition(!panel.widgets.isEmpty)
                    if !panel.staffControls.isEmpty {
                        precondition(panel.has("EXT_EMPLOYMENT_MANAGEMENT") && panel.limit != nil)
                        precondition(panel.staffControls.allSatisfy{panel.has($0)})
                    }
                    let file=src.entry.replacingOccurrences(of:"/",with:"_")+"-"+key+"-"+String(j)+"-"+String(i)
                    let identity=[key,v.label,src.panel,panel.tab].joined(separator:"\t")
                    let digest:String
                    if let prior,let row=existing[identity],row[4]==panel.unbound.joined(separator:","),
                       row[5]==URL(fileURLWithPath:row[5]).lastPathComponent,row[5].hasSuffix(".png"),key != ObjectRole.house {
                        let data=try Data(contentsOf:prior.appendingPathComponent(row[5]))
                        digest=SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()
                        precondition(digest==row[6])
                        try data.write(to:out.appendingPathComponent(file+".png"),options:.withoutOverwriting)
                        reused+=1
                    } else { digest=try autoreleasepool{try capture(panel,file)} }
                    lines.append([key,v.label,src.panel,panel.tab,panel.unbound.joined(separator:","),memory ? "memoria":file+".png",digest].joined(separator:"\t"))
                    if key==ObjectRole.house {
                        panel.session.toggle()
                        let off=try capture(panel,"Apagado")
                        precondition(off != digest && panel.population==0)
                        panel.session.toggle()
                    }
                }
            }
        }
        precondition(count==originals.values.reduce(0){$0+$1.variants.count})
        precondition(linked==checked && s.engine.catalog.objects.keys.allSatisfy{OriginalRecord.index[$0] != nil})
        var geometry=["activo\tpiezas\tidentidad\tpropietarios"]
        var markers=0,shared=0
        for asset in s.engine.assets.values.sorted(by:{$0.id<$1.id}) {
            let object=Placed(asset:asset.id,name:asset.name,pos:[0,0],footprint:[-1,-1,1,1])
            let parts=asset.originalParts
            let members=Set(parts.compactMap{OriginalRecord.index[$0]?.member})
            precondition(members==Set(asset.parts.map(\.key)),asset.id)
            let request=s.originalRequest(for:object)
            if parts.isEmpty {
                precondition(request==nil && asset.source.isEmpty);markers+=1;continue
            }
            guard let request,request.parts==parts,OriginalRecord.index[request.id] != nil else {throw Problem("Sin original · "+asset.id)}
            let owners=Set(parts.flatMap{OriginalRecord.index[$0]!.owners})
            if owners.count>1 {shared+=1}
            if let id=s.selectorID(object) {
                precondition(request.id==s.player(id,nil,nil,object)?.identity)
            } else {precondition(request.id==parts.first)}
            geometry.append([asset.id,parts.joined(separator:","),request.id,owners.sorted().joined(separator:",")].joined(separator:"\t"))
        }
        precondition(geometry.count-1+markers==s.engine.assets.count && markers==9 && shared>0)
        let after=try s.work.contents(s.engine)
        precondition(before==after)
        try geometry.joined(separator:"\n").write(to:out.appendingPathComponent("Geometria.tsv"),atomically:true,encoding:.utf8)
        print("OK ·",geometry.count-1,"modelos ·",shared,"con varios propietarios ·",markers,"marcadores de diseño ·",checked.count,"identidades con ficha")
        var mappings=["activo\tGUID\tentrada\tpapel\tpaso"]
        for asset in s.engine.assets.values.sorted(by:{$0.id<$1.id}) {
            guard let id=NativeRoute.byName[asset.source] else {continue}
            let map=Studio(s.engine)
            var status="Colocación rechazada"
            if map.addAsset(asset.id,at:[24,24],auto:true),let a=map.activeObject,let dest=map.selectorID(a) {
                let first=map.player(dest,nil,nil,a)!
                if dest==id {
                    first.session.toggle()
                    if map.addAsset(asset.id,at:[-24,-24],auto:true),let b=map.activeObject {
                        let second=map.player(dest,nil,nil,b)!
                        precondition(second.session.power && first.unit != second.unit)
                        second.move(-1)
                        precondition(map.activeObject==a && !map.player(dest,nil,nil,a)!.session.power)
                        status="Sesiones A/B/A"
                    } else { status="Segunda colocación rechazada" }
                } else {status="Prevalece función "+dest}
            }
            mappings.append([asset.id,id,asset.source,asset.group,status].joined(separator:"\t"))
        }
        try mappings.joined(separator:"\n").write(to:out.appendingPathComponent("Mapa.tsv"),atomically:true,encoding:.utf8)
        try lines.joined(separator:"\n").write(to:out.appendingPathComponent("Vistas.tsv"),atomically:true,encoding:.utf8)
        print("Reutilizadas con comprobación de huella",reused)
        print("OK ·",count,"variantes ·",lines.count-1,"vistas ·",NativeRoute.all.count,"recetas")
    }
}
