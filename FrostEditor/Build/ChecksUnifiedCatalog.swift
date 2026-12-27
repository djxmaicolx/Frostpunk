import SwiftUI

enum ChecksUnifiedCatalog {
    // Use a separate document with the real cache to preserve the block test history.
    @MainActor static func run(_ s:Studio) throws {
        let studio=Studio(s.engine)
        let catalog=CatalogPane(s:studio)
        let soup="238787e45f7b239f3c406cebb73f45b4"
        let canteen="59b3ef3d8505aea51a45828da82a1c3d"
        let vault="2cd0ffdb927a23a14644f7640cb559ec"
        let buildings=Set(studio.engine.buildings.keys)
        let recipes=Set(studio.items.filter{$0.value.visible && $0.value.category=="Recetas"}.keys)
        let attached=Set(buildings.flatMap{studio.recipeIDs($0)})
        let independent=recipes.subtracting(attached)
        let rows=catalog.filtered
        guard recipes.count==33,attached.count==27,independent.count==6,
              rows.count==Set(rows).count, Set(rows)==buildings.union(independent),
              buildings.allSatisfy({let ids=studio.recipeIDs($0);return ids.count==Set(ids).count}) else {
            throw Problem("Hay recetas duplicadas o inaccesibles en el catálogo unificado.")
        }
        for id in recipes {
            studio.selectItem(id)
            if attached.contains(id) {
                guard studio.recipeIDs(studio.picked).contains(id),studio.focusedRecipe==id else {
                    throw Problem("Falta la receta en la ficha original · "+id)
                }
            } else if studio.picked != id || studio.focusedRecipe != nil {
                throw Problem("La receta sin edificio perdió su ficha · "+id)
            }
        }
        studio.query="sopa"
        guard catalog.filtered==[canteen],studio.matchingRecipe(canteen)==soup,
              studio.recipeIDs(canteen).count==5 else {throw Problem("Búsqueda de Sopa en Comedor")}
        studio.query="alimentos crudos"
        guard catalog.filtered.contains(canteen) else {throw Problem("Búsqueda por recurso de receta")}
        studio.query="almacén militar"
        guard catalog.filtered.contains(vault) else {throw Problem("Búsqueda de receta sin edificio")}

        studio.selectItem(soup)
        studio.programSelection()
        guard studio.section == .blocks,studio.blockScope==BlockScope(area:.catalog,focus:soup),
              studio.picked==canteen else {throw Problem("El atajo perdió el destino de producción")}
        studio.selectItem(canteen)
        studio.programSelection()
        guard studio.blockScope==BlockScope(area:.catalog,focus:canteen) else {throw Problem("El atajo perdió el edificio")}

        studio.selectItem(soup)
        guard let output=studio.items[soup]?.fields.first(where:{$0.group=="production"}),
              let cost=studio.items[canteen]?.fields.first(where:{$0.resource=="wood"}) else {
            throw Problem("Faltan campos de Comedor o Sopa.")
        }
        try studio.edit(canteen,cost,21)
        try studio.edit(soup,output,6)
        let files=try studio.work.cookFiles(studio.engine)
        guard studio.total==2,studio.mod.changes[output.key(soup)]?.after==6,
              studio.mod.changes[cost.key(canteen)]?.after==21,
              let data=files["Mods/"+studio.active+"/Gameplay/Gameplay.json"],
              try studio.engine.load(data)==studio.project else {throw Problem("Se mezclaron los destinos al exportar.")}
        studio.undo()
        guard !studio.hasCatalogChange(soup),studio.hasCatalogChange(canteen) else {throw Problem("Deshacer Sopa")}
        studio.undo(true)
        guard studio.hasCatalogChange(soup),studio.hasCatalogChange(canteen) else {throw Problem("Rehacer Sopa")}
        try studio.edit(soup,output,output.base)
        guard studio.total==1,studio.hasCatalogChange(canteen) else {throw Problem("Restaurar Sopa alteró Comedor.")}
        studio.createType()
        guard let type=studio.currentType,studio.focusedRecipe==nil else {throw Problem("Derivar de Comedor")}
        studio.programSelection()
        guard studio.blockScope==BlockScope(building:type.id),studio.total==1 else {
            throw Problem("El tipo propio heredó el destino de los cambios globales.")
        }
        print("UNIFIED_CATALOG_OK · \(buildings.count) edificios · \(attached.count) recetas vinculadas · \(independent.count) independientes")
    }
}
