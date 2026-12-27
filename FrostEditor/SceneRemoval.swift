import SwiftUI

// Remove only the selected entity. Preserve shared models and external files.
extension Studio {
    // Disambiguate duplicate names with stable IDs and retain the names and order of all other rows.
    func assetLabel(_ asset:LocalAsset)->String {
        let repeated=extra.assets.contains{$0.id != asset.id && $0.name==asset.name}
        return repeated ? asset.name+" · "+String(asset.id.prefix(6)) : asset.name
    }
    func typeLabel(_ type:BuildingType)->String {
        let repeated=extra.definitions.contains{$0.id != type.id && $0.title==type.title}
        if type.title.isEmpty {return authorText("Sin nombre","Untitled")+" · "+type.id.prefix(6)}
        return repeated ? type.title+" · "+String(type.id.prefix(6)) : type.title
    }
    private var removalUnavailable:String? {
        if trial.active { return authorText("Termina la simulación para editar el proyecto.","End the simulation to edit the project.") }
        if busy { return authorText("Espera a que termine la operación.","Wait for the current operation to finish.") }
        return nil
    }
    private func targetReason(_ id:String) -> String? {
        guard let raw=extra.behaviors,raw.contains(id),
              let doc=try? JSONSerialization.jsonObject(with:Data(raw.utf8)) as? [String:Any],
              doc["template"] as? String == id || (doc["templates"] as? [String])?.contains(id) == true
        else { return nil }
        return authorText("Cambia primero el destino en Lógica del mod → Componente.","Change the target in Mod logic → Component first.")
    }
    func placedRemovalIssue(_ id:String) -> String? {
        if let issue=removalUnavailable {return issue}
        if extra.locked.contains(id) { return authorText("Desbloquea el objeto en Jerarquía.","Unlock the object in Hierarchy.") }
        guard let object=design.objects.first(where:{$0.id==id}) ?? extra.instances.first(where:{$0.id==id})
        else { return authorText("Elige un objeto colocado.","Choose a placed object.") }
        if extra.behaviors != nil, let root=BuildingProfile.roots[city.id],let key=object.buildingID {
            return targetReason(BehaviorWeb.Bridge.template(root,id,key))
        }
        return nil
    }
    func canErasePlaced(_ id:String) -> Bool { placedRemovalIssue(id) == nil }

    @discardableResult func erasePlaced(_ id:String) -> Bool {
        guard canErasePlaced(id) else { return false }
        let fromCard = section == .editor && cardObject?.id == id
        if let index=extra.instances.firstIndex(where:{$0.id==id}) {
            extra.instances.remove(at:index)
        } else {
            updateDesign { $0.objects.removeAll{$0.id==id} }
            guard !design.objects.contains(where:{$0.id==id}) else {return false}
        }
        // Do not create an extra undo step for these attributes.
        extra.hidden.removeAll{$0==id}
        extra.aligned.removeAll{$0==id}
        if selected == id {selected=nil}
        if fromCard { removedInstance=true }
        return true
    }

    func typeRemovalIssue(_ id:String) -> String? {
        if let issue=removalUnavailable {return issue}
        let count=(design.objects+extra.instances).filter{$0.previewType==id}.count
        if count>0 {
            return authorText("Retira primero sus ejemplares del mapa (\(count)).","Remove its map instances first (\(count)).")
        }
        return targetReason(id)
    }
    @discardableResult func eraseType(_ id:String) -> Bool {
        guard extra.definitions.contains(where:{$0.id==id}),typeRemovalIssue(id)==nil else {return false}
        var next=extra
        next.types=next.definitions.count==1 ? nil : next.definitions.filter{$0.id != id}
        next.typeBlocks?[id]=nil
        if next.typeBlocks?.isEmpty==true { next.typeBlocks=nil }
        next.typeLogic?[id]=nil
        if next.typeLogic?.isEmpty==true { next.typeLogic=nil }
        if blockScope.building==id { blockScope=BlockScope() }
        extra=next
        if typeSelection==id {
            typeSelection=nil
            if picked.isEmpty { picked=tentID }
            removedType=id
        } else if section == .editor && typeSelection==nil {removedType=id}
        return true
    }

    // Keep the original model reference so removing a block can restore it even while hidden.
    func draftUsesAsset(_ id:String, owners:Set<String>?=nil) -> Bool {
        for (key,draft) in extra.typeBlocks ?? [:] where owners?.contains(key) != false {
            if draft.workspace.contains(id),
               let graph=try? JSONDecoder().decode(FBWorkspace.self,from:Data(draft.workspace.utf8)),
               graph.nodes.values.contains(where:{$0.type=="ff_type_asset" && $0.fields["ASSET"]==id}) { return true }
            for patch in draft.properties ?? [] where patch.key=="asset" {
                if let before=patch.before,(try? JSONDecoder().decode(String.self,from:before))==id {return true}
            }
        }
        return false
    }
    func assetRemovalIssue(_ id:String) -> String? {
        if let issue=removalUnavailable {return issue}
        if let type=extra.definitions.first(where:{$0.asset==id}) {
            return authorText("Cambia el modelo de ","Change the model of ")+type.blockName+"."
        }
        let count=extra.instances.filter{$0.asset==id}.count
        if count>0 { return authorText("Retira primero sus ejemplares del mapa (\(count)).","Remove its map instances first (\(count)).") }
        if let mesh=extra.assets.first(where:{$0.maps.contains(id)}) {
            return authorText("Desvincula la textura de ","Unlink the texture from ")+mesh.name+"."
        }
        if extra.textures.values.contains(id) {return authorText("Cambia la textura del terreno.","Change the terrain texture.")}
        if extra.menu?.contains(id)==true {return authorText("Retira la imagen del menú.","Remove the image from the menu.")}
        if draftUsesAsset(id) {return authorText("Desvincula el modelo en Bloques.","Unlink the model in Blocks.")}
        return nil
    }
    @discardableResult func eraseAsset(_ id:String) -> Bool {
        guard let index=extra.assets.firstIndex(where:{$0.id==id}),assetRemovalIssue(id)==nil else {return false}
        extra.assets.remove(at:index)
        binaries[id]=nil
        if assetSelection==id { assetSelection="" }
        return true
    }
}

struct RemoveFromProject:View {
    let title:String
    let name:String
    let issue:String?
    var compact=false
    var shortTitle:String?=nil
    var detail:String?=nil
    let remove:()->Void
    private var contents:some View {
        let symbol:String = issue == nil ? "trash" : "lock.fill"
        let color:Color = issue == nil ? amber : dim
        let inset:CGFloat = compact ? 5 : 9
        let opacity:Double = issue == nil ? 0.1 : 0
        return HStack(spacing:6) {
            Image(systemName:symbol)
            if !compact { Text(shortTitle ?? title) }
        }.font(.callout.bold()).foregroundStyle(color)
         .padding(.horizontal,inset).frame(minWidth:26,minHeight:26)
         .background(amber.opacity(opacity),in:RoundedRectangle(cornerRadius:4))
         .contentShape(Rectangle())
    }
    var body:some View {
        let hint:String = issue ?? detail ?? authorText("Solo del proyecto. ⌘Z para deshacer.","Project only. Press ⌘Z to undo.")
        let label:String = title+" · "+name
        return Button(role:.destructive,action:remove) { contents }
            .disabled(issue != nil).buttonStyle(.plain)
            .accessibilityLabel(label).accessibilityHint(hint).help(label+"\n"+hint)
    }
}


struct EraseTypeButton:View {
    @ObservedObject var s:Studio
    let type:BuildingType
    var compact=false
    var body:some View {
        RemoveFromProject(title:authorText("Eliminar edificio","Delete building"),name:s.typeLabel(type),
                          issue:s.typeRemovalIssue(type.id),compact:compact,shortTitle:tr("Eliminar"),
                          detail:authorText("Incluye sus bloques y reglas. ⌘Z para deshacer.","Includes its blocks and rules. Press ⌘Z to undo.")) {
            s.eraseType(type.id)
        }
    }
}

struct EraseAssetButton:View {
    @ObservedObject var s:Studio
    let asset:LocalAsset
    var compact=false
    var body:some View {
        let title=asset.png ? authorText("Eliminar imagen","Delete image") : authorText("Eliminar modelo","Delete model")
        RemoveFromProject(title:title,name:s.assetLabel(asset),issue:s.assetRemovalIssue(asset.id),compact:compact) {
            s.eraseAsset(asset.id)
        }
    }
}
