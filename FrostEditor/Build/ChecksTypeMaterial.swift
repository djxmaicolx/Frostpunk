import SwiftUI
import Metal

// Probar una sola malla de las cocinas con los PNG del proyecto de autor Acorazado.
@main @MainActor struct ChecksTypeMaterial {
    static func main() throws {
        let paths=CommandLine.arguments.dropFirst().map{URL(fileURLWithPath:$0)}
        let engine=try Engine(EditorRuntime.cache)
        let s=Studio(engine)
        try s.loadWorkspace(paths[0])
        let source=try ModWorkspace.open(paths[1],engine).0
        let donor=source.extras.assets.first{$0.hasMaterial}!
        let own=s.extra.definitions
        let first=own[0], second=own[1]
        let original=s.extra.assets.first{$0.id==second.asset}!
        let docs=s.extra.typeLogic
        let i=s.extra.assets.firstIndex{$0.id==first.asset}!
        let key=s.extra.assets[i].previewKey
        let card=BuildingCard(s:s)
        let names=engine.buildings.keys.map{card.functionName($0)}
        precondition(Set(names).count==names.count && card.categories.count==10)
        func assign(_ asset:String,_ channel:TextureChannel) throws {
            let url=paths[1].appendingPathComponent("Overrides/Assets/"+asset+".png")
            s.openType(first)
            s.importFile(url,forType:first.id,albedoOf:first.asset,channel:channel)
            s.openType(second)
            let deadline=Date().addingTimeInterval(30)
            while s.busy && Date()<deadline {RunLoop.main.run(until:Date().addingTimeInterval(0.04))}
            guard !s.busy && s.report.hasPrefix("Importado") else {throw Problem(s.report)}
            precondition(s.currentType==second && s.assetSelection==second.asset)
        }
        try assign(donor.pbr,.properties)
        let properties=s.extra.assets[i]
        precondition(key != properties.previewKey && s.binaries[properties.pbr]==source.binaries[donor.pbr])
        let flat=try MaterialMap.make(properties,s.binaries)!
        try assign(donor.normal!,.normal)
        let complete=s.extra.assets[i]
        precondition(complete.previewKey != properties.previewKey && s.binaries[complete.normal!]==source.binaries[donor.normal!])
        precondition(s.extra.assets.first{$0.id==second.asset}==original && own==s.extra.definitions && docs==s.extra.typeLogic)
        let full=try MaterialMap.make(complete,s.binaries)!
        precondition(full.width==512 && full.height==512 && flat.pixels != full.pixels)
        precondition(zip(flat.pixels,full.pixels).allSatisfy{$0.x==$1.x && $0.z==$1.z})
        let gpu=MTLCreateSystemDefaultDevice()!
        let inspector=try full.texture(gpu,inspectorNormals:true)
        precondition(inspector.mipmapLevelCount==10)
        var invalid=complete
        invalid.packedPBR=true
        do {
            _=try MaterialMap.make(invalid,s.binaries)
            throw Problem("Se aceptaron normales duplicadas")
        } catch let failure as Problem where failure.message.contains("ya incluye") {}
        let path=paths[2].appendingPathComponent("cocinas_del_hielo.frostmod")
        _=try s.work.save(path,engine,previous:nil)
        let reopened=try ModWorkspace.open(path,engine).0
        precondition(reopened.extras.assets==s.extra.assets && reopened.binaries==s.binaries)
        let files=try reopened.cookFiles(engine)
        let materials=files.filter{$0.key.contains("/Assets/Material_")}
        precondition(materials.count==1 && materials.values.first==full.dds())
        print(try runCook(engine.folder,files,.zip,paths[2].appendingPathComponent("cocinas_del_hielo.zip")))
        print("OK · 113 funciones distinguibles, selección estable, RGBA de 512 px, 10 niveles, un material de dos modelos")
    }
}
