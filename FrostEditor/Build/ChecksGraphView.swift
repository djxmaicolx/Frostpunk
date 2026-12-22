import SwiftUI

struct TrialFrames:PreferenceKey {
    static var defaultValue=[String:CGRect]()
    static func reduce(value:inout [String:CGRect],nextValue:()->[String:CGRect]) {
        value.merge(nextValue()){a,_ in a}
    }
}

@main @MainActor struct ChecksGraphView {
    static func main() throws {
        NSApplication.shared.appearance=NSAppearance(named:.darkAqua)
        let s=Studio(try Engine(EditorRuntime.cache))
        let before=try s.work.contents(s.engine)
        struct TreeInventory:Decodable {
            struct Item:Decodable {let id:String}
            let catalog:[String:[Item]]
        }
        let input=try Data(contentsOf:EditorRuntime.cache.appendingPathComponent("Trees/Base.js"))
        let prefix=Data("const DATA=".utf8)
        precondition(input.starts(with:prefix) && input.last==59)
        let catalog=try JSONDecoder().decode(TreeInventory.self,from:input.dropFirst(prefix.count).dropLast()).catalog
        let treeIDs=catalog.values.flatMap{$0.map(\.id)}
        precondition(!treeIDs.isEmpty && treeIDs.allSatisfy{OriginalRecord.index[$0] != nil})
        let draws=OriginalRecord.index.filter{$0.value.kind=="Tierrahelada · Sorteo"}
        struct Region:Decodable {
            struct Variant:Decodable {let bit:Int}
            struct Point:Decodable {let id:String;let mask:Int}
            let id,layout:String
            let variants:[Variant]
            let points:[Point]
        }
        let worlds=try Data(contentsOf:EditorRuntime.cache.appendingPathComponent("Trees/Worlds.js"))
        let start=Data("const WORLDS=".utf8)
        precondition(worlds.starts(with:start) && worlds.last==59)
        let regions=try JSONDecoder().decode([Region].self,from:worlds.dropFirst(start.count).dropLast())
        var visited=Set<String>()
        for region in regions {
            for variant in region.variants {
                for point in region.points where (point.mask & variant.bit) != 0 {
                    let key=region.id+":"+String(variant.bit)+":"+point.id
                    precondition(draws[key]?.member==region.layout && draws[key]?.edges.isEmpty==false && visited.insert(key).inserted,key)
                }
            }
        }
        precondition(!visited.isEmpty && visited==Set(draws.keys))
        print("OK ·",treeIDs.count,"entradas en",catalog.count,"grupos y",draws.count,"sorteos de Tierrahelada")
        let size=NSSize(width:750,height:460)
        let window=NSWindow(contentRect:NSRect(origin:.zero,size:size),styleMask:.borderless,backing:.buffered,defer:false)
        window.setFrameOrigin(NSPoint(x:-3000,y:-3000))
        window.isReleasedWhenClosed=false
        window.orderBack(nil)
        let variant=OriginalRecord.keys.first { key in
            let row=OriginalRecord.index[key]!
            return !row.base.isEmpty && row.name=="Stockpiles" && row.variant=="El último otoño"
        }!
        let base=OriginalRecord.index[variant]!.base
        var position=GraphLocation(key:"")
        var frames=[String:CGRect]()
        func graph(_ key:String)->some View {
            OriginalGraph(root:key,engine:s.engine){position=$0}
                .padding().frame(width:size.width,height:size.height).background(ink).preferredColorScheme(.dark)
                .onPreferenceChange(TrialFrames.self){frames=$0}
        }
        let host=NSHostingView(rootView:graph(base))
        window.contentView=host
        window.setContentSize(size)
        func spin(){ RunLoop.main.run(until:Date().addingTimeInterval(0.18));host.layoutSubtreeIfNeeded() }
        func click(_ name:String) throws {
            guard let content=window.contentView,let rect=frames[name],!rect.isEmpty,content.bounds.contains(rect) else {throw Problem("Control no visible: "+name)}
            let x=rect.midX,y=rect.midY
            for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
                let event=NSEvent.mouseEvent(with:type,location:NSPoint(x:x,y:content.bounds.height-y),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
                window.sendEvent(event);spin()
            }
        }
        spin()
        precondition(position.key==base)
        precondition(!position.technical)
        try click("Cambiar vista")
        precondition(position.technical)
        let lighting=OriginalRecord.index[base]!.edges.firstIndex{$0[0]=="Conjunto" && $0[1]=="LightingNight"}!
        try click("Rama Conjunto")
        try click("Relación "+String(lighting))
        guard let chosen=position.selected,OriginalRecord.index[base]!.edges[chosen][1]=="LightingNight" else {throw Problem("Nodo de conjunto")}
        let previous=position
        try click("Variante "+variant)
        guard position.key==variant && position.selected==nil else {throw Problem("Destino de sustitución")}
        if CommandLine.arguments.count>1 {
            guard let img=host.bitmapImageRepForCachingDisplay(in:host.bounds) else {throw Problem("Límites")}
            host.cacheDisplay(in:host.bounds,to:img)
            try img.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[1]))
        }
        try click("Volver")
        guard position==previous else {throw Problem("No se restauró la selección anterior")}
        let foundry=s.engine.buildings.first{$0.value.template=="SteelMine"}!.key
        let steel=OriginalRecord.index[foundry]!.edges.first{$0[0]=="ResourceExtraction" && $0[1]=="Receta"}![2]
        let guide=OriginalGuide(foundry,OriginalRecord.index[foundry]!,engine:s.engine)
        precondition(guide.nodes[.result]?.first?.text=="Acero · 4/h base" && guide.nodes[.result]?.first?.target==steel)
        precondition(guide.nodes[.work]?.first?.text.contains("10")==true)
        let research=guide.nodes[.needs]!.first{$0.text.contains("Investigación")}!.target!
        precondition(s.engine.technologies[research]=="Fundición")
        let recipe=s.engine.catalog.objects.first{$0.value.name=="Perfiles estructurales" && $0.value.category=="Recetas"}!.key
        let process=OriginalGuide(recipe,OriginalRecord.index[recipe]!,engine:s.engine)
        precondition(process.nodes[.needs]?.contains{$0.text.contains("25 Madera")}==true)
        precondition(process.nodes[.result]?.contains{$0.text.contains("1 Perfiles estructurales")}==true)
        precondition(s.behaviorChoices("fundicion",category:"Recursos").contains(foundry))
        host.rootView=graph(foundry)
        spin()
        try click("Destino "+research)
        precondition(position.key==research)
        try click("Volver")
        try click("Guía Qué produce")
        let output=position
        try click("Destino "+steel)
        precondition(position.key==steel && !position.technical)
        try click("Volver")
        precondition(position==output)
        if CommandLine.arguments.count>3 {
            let out=URL(fileURLWithPath:CommandLine.arguments[3])
            let img=host.bitmapImageRepForCachingDisplay(in:host.bounds)!
            host.cacheDisplay(in:host.bounds,to:img)
            try img.representation(using:.png,properties:[:])!.write(to:out.appendingPathComponent("Fundicion.png"))
        }
        let all=s.behaviorChoices("",category:"")
        precondition(all.count==125 && Set(all).count==all.count)
        let draft=Studio(s.engine)
        draft.createBuilding()
        let recipient=BehaviorRecipient.type(draft.currentType!.id)
        draft.extra.types?[0].title="Mi fundición"
        draft.extra.types?[0].description="Mi descripción"
        let snapshot=draft.extra
        precondition(!draft.applyBehavior(steel,to:recipient) && !draft.applyBehavior(foundry,to:.type("otro")))
        precondition(draft.extra==snapshot)
        for id in all {
            precondition(draft.applyBehavior(id,to:recipient))
            let t=draft.currentType!
            precondition(t.title=="Mi fundición" && t.description=="Mi descripción")
            precondition(OriginalRecord.identity(t.base,t.scenario ?? "")==id)
            precondition(t.costs==s.engine.buildings[t.base]?.variant(t.scenario)?.costs)
            precondition(!draft.applyBehavior(id,to:recipient))
        }
        print("OK · Fundición → acero, volver, rechazos y",all.count,"funciones con variante")
        if CommandLine.arguments.count>2 {
            let tent=s.engine.buildings.first{$0.value.template=="Tent"}!.key
            let preview=NSHostingView(rootView:OriginalGraph(root:tent,engine:s.engine).padding().frame(width:840,height:460).background(ink).preferredColorScheme(.dark))
            window.contentView=preview
            window.setContentSize(NSSize(width:840,height:460));spin();preview.layoutSubtreeIfNeeded()
            let img=preview.bitmapImageRepForCachingDisplay(in:preview.bounds)!
            preview.cacheDisplay(in:preview.bounds,to:img)
            try img.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[2]))
        }
        if CommandLine.arguments.count>3 {
            let out=URL(fileURLWithPath:CommandLine.arguments[3])
            if CommandLine.arguments.count>4 {
                let project=Studio(s.engine)
                let (source,_)=try ModWorkspace.open(URL(fileURLWithPath:CommandLine.arguments[4]),s.engine)
                let mesh=source.extras.assets.first{!$0.png}!
                project.extra.assets=source.extras.assets
                project.binaries=source.binaries
                let original=project.extra
                let browser=NSHostingView(rootView:OriginalBrowser(s:project,recipient:.model(mesh.id),selected:foundry)
                    .environment(\.gameArt,GameInterface(folder:s.engine.folder)).preferredColorScheme(.dark)
                    .onPreferenceChange(TrialFrames.self){frames=$0})
                window.contentView=browser
                window.setContentSize(NSSize(width:980,height:590));spin();browser.layoutSubtreeIfNeeded()
                let img=browser.bitmapImageRepForCachingDisplay(in:browser.bounds)!
                browser.cacheDisplay(in:browser.bounds,to:img)
                try img.representation(using:.png,properties:[:])!.write(to:out.appendingPathComponent("Selector.png"))
                precondition(project.extra==original)
                try click("Aplicar comportamiento")
                guard let t=project.currentType,t.asset==mesh.id,t.base==foundry else {throw Problem("Aplicar al modelo")}
                project.extra.types?[0].title="Fundición de prueba"
                project.extra.types?[0].description="Modelo propio"
                let own=BehaviorRecipient.type(t.id)
                let mine=s.engine.buildings.first{$0.value.template=="CoalMine"}!.key
                precondition(project.applyBehavior(mine,to:own) && project.currentType?.asset==mesh.id)
                project.undo()
                precondition(project.currentType?.base==foundry)
                let url=out.appendingPathComponent("ensayo.frostmod")
                _=try project.work.save(url,s.engine,previous:nil)
                let opened=Studio(s.engine)
                try opened.loadWorkspace(url)
                precondition(opened.currentType==project.currentType && opened.binaries[mesh.id]==source.binaries[mesh.id])
                let files=try opened.work.cookFiles(s.engine)
                let types=try JSONDecoder().decode([BuildingType].self,from:files["Mods/mi_mod/Buildings/Types.json"]!)
                precondition(types.count==1 && types[0].base==foundry && types[0].asset.hasPrefix("ff_static_"))
                print(try runCook(s.engine.folder,files,.zip,out.appendingPathComponent("ensayo.zip")))
                print("OK · aplicar a modelo, cambiar, deshacer, guardar, reabrir y exportar")
            }
            var missing=[String:Int]()
            for key in OriginalRecord.keys {
                let row=OriginalRecord.index[key]!
                let graph=OriginalGuide(key,row,engine:s.engine)
                precondition(graph.branches.isEmpty==row.edges.isEmpty,key)
                if graph.branches.isEmpty {missing[row.kind,default:0]+=1}
                for node in graph.nodes.values.joined() {
                    if let edge=node.edge {precondition(row.edges.indices.contains(edge))}
                    if let target=node.target {precondition(target != key && OriginalRecord.index[target] != nil)}
                }
            }
            print("Sin ramas simples:",missing.values.reduce(0,+),missing.sorted{$0.value>$1.value}.prefix(15))
            precondition(missing.values.reduce(0,+)==4)
            let shared=s.engine.assets.values.first {asset in
                asset.originalParts.count>1 && asset.originalParts.contains{(OriginalRecord.index[$0]?.owners.count ?? 0)>1}
            }!
            let pieces=shared.originalParts
            let mesh=pieces.first{OriginalRecord.index[$0]!.owners.count>1}!
            let citizen=NativeRoute.entities.first{$0.value.panel=="CITIZEN"}!.key
            let point=OriginalRecord.keys.first{OriginalRecord.index[$0]?.kind=="Tierrahelada · Sorteo"}!
            for (name,id) in [("Compartido",mesh),("Ciudadano",citizen),("Sorteo",point),("Panel","UI-GENERATOR"),("SinSeleccion","")] {
                let browser=NSHostingView(rootView:OriginalBrowser(s:s,parts:id==mesh ? pieces:[],selected:id)
                    .environment(\.gameArt,GameInterface(folder:s.engine.folder)).preferredColorScheme(.dark))
                window.contentView=browser
                window.setContentSize(NSSize(width:980,height:590))
                RunLoop.main.run(until:Date().addingTimeInterval(0.45));browser.layoutSubtreeIfNeeded()
                guard browser.bounds.size==NSSize(width:980,height:590),let img=browser.bitmapImageRepForCachingDisplay(in:browser.bounds) else {throw Problem("Límites · "+name)}
                browser.cacheDisplay(in:browser.bounds,to:img)
                try img.representation(using:.png,properties:[:])!.write(to:out.appendingPathComponent(name+".png"))
            }
            for (key,source) in s.engine.buildings {
                s.selectItem(key)
                for v in source.variants {
                    s.originalScenario=v.scenario
                    let expected=OriginalRecord.identity(key,v.scenario)
                    precondition(s.currentOriginal?.id==expected)
                    let object=Placed(asset:source.models[0].key,name:source.entry,pos:[0,0],footprint:[-1,-1,1,1],previewScenario:v.scenario,role:ObjectRole(kind:.building,template:key))
                    precondition(s.originalRequest(for:object)?.id==expected)
                }
            }
            for (key,item) in s.engine.catalog.objects where item.category=="Recetas" {
                s.selectItem(key);precondition(s.currentOriginal?.id==key)
            }
            print("OK · Inventario de mallas, ciudadanos, sorteos, paneles, variantes y recetas")
            for name in ["Tent","HospitalOfMercy"] {
                s.selectItem(s.engine.buildings.first{$0.value.template==name}!.key)
                let card=NSHostingView(rootView:ScrollView {BuildingCard(s:s).padding(12)}
                    .environment(\.gameArt,GameInterface(folder:s.engine.folder)).background(ink).preferredColorScheme(.dark))
                window.contentView=card
                window.setContentSize(NSSize(width:880,height:820))
                RunLoop.main.run(until:Date().addingTimeInterval(0.6));card.layoutSubtreeIfNeeded()
                guard let img=card.bitmapImageRepForCachingDisplay(in:card.bounds) else {throw Problem("Captura del catálogo")}
                card.cacheDisplay(in:card.bounds,to:img)
                try img.representation(using:.png,properties:[:])!.write(to:out.appendingPathComponent(name+".png"))
            }
        }
        let after=try s.work.contents(s.engine)
        precondition(before==after)
        print("OK · nodo, sustitución y vuelta a la posición inicial",base,variant)
    }
}
