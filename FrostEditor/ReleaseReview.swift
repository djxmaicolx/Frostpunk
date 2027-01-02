import Foundation

enum ReleaseTarget: Equatable {
    case mods, city, campaign(named: Bool), siteFolder, whatIf

    init(_ extras: Extras) {
        if let draft=extras.campaign {
            if draft.site { self = draft.sitePin == SiteKit.pin ? .siteFolder : .whatIf }
            else { self = .campaign(named: CampaignBase.usesNamedVariations(draft.scene)) }
        } else { self = extras.customGround == nil ? .mods : .city }
    }

    var title: String {
        switch self {
        case .mods: return authorText("Contenido del ZIP","ZIP contents")
        case .city: return "ZIP · FrostCity"
        case .campaign: return authorText("ZIP · Campaña independiente","ZIP · Independent campaign")
        case .siteFolder: return authorText("Carpeta · Site113","Folder · Site113")
        case .whatIf: return "ZIP · What If / Site113"
        }
    }

    var guidance: String? {
        switch self {
        case .siteFolder:
            return authorText("Usa la referencia local 0627c4af. La copia conserva el ID de la beta. Instala solo una versión.",
                              "Use local reference 0627c4af. The copy keeps the beta ID. Install only one version.")
        case .whatIf:
            return authorText("Para exportar necesitas What If 1.3.0 y la referencia de tu proyecto. El ZIP incluye el selector y la campaña. Extrae su contenido en FrostFramework/Mods/.",
                              "Export requires What If 1.3.0 and your project reference. The ZIP includes the selector and the campaign. Extract its contents into FrostFramework/Mods/.")
        case .campaign(let named):
            return named
                ? authorText("Invernia usa variantes de Tierrahelada por nombre. Necesitas un lector que las admita. Prueba el selector general en una partida nueva.",
                             "Winterhome uses named Frostland variations. You need a reader that supports them. Test the general selector in a new game.")
                : authorText("La campaña utiliza el selector general. Puedes probarla sin What If en una partida nueva.",
                             "This campaign uses the general selector. Test it without What If in a new game.")
        case .mods,.city: return nil
        }
    }

    func notices(in framework: URL) -> [String] {
        guard self != .mods && self != .city else { return [] }
        func read(_ path: String) -> Data? {
            let file=framework.appendingPathComponent(path)
            guard (try? file.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile) == true else {return nil}
            return try? readSmall(file)
        }
        var notices=[String]()
        let reader=read("Developer/AppEntry/frostcampaign.py")
        if reader == nil {
            notices.append(authorText("Falta el lector de campañas. Instala una revisión de FrostFramework 0.6 que incluya FrostCampaign.",
                                      "Campaign reader missing. Install a FrostFramework 0.6 revision that includes FrostCampaign."))
        } else if self == .campaign(named:true), reader?.range(of:Data("_world_variations".utf8)) == nil {
            notices.append(authorText("No se detectó soporte para las variantes de Invernia. Actualiza FrostFramework antes de validar.",
                                      "Winterhome variation support was not detected. Update FrostFramework before validating."))
        }
        if self == .whatIf {
            let mods=read("Developer/AppEntry/mods.py")
            if reader != nil && ["_hosted_campaign","SELECTOR_ASSET","check_windows_target"].contains(where:{mods?.range(of:Data($0.utf8)) == nil}) {
                notices.append(authorText("No se detectó el selector de Expansiones con ambos adaptadores. Actualiza FrostFramework 0.6.",
                                          "The Expansions selector with both adapters was not detected. Update FrostFramework 0.6."))
            }
            let provider=read("Mods/WhatIf/mod.json").flatMap{try? JSONSerialization.jsonObject(with:$0) as? [String:Any]}
            if provider?["id"] as? String != SiteKit.whatIf.id || provider?["version"] as? String != "1.3.0" {
                notices.append(authorText("No se encontró What If 1.3.0 en FrostFramework/Mods/WhatIf. La referencia de Site113 por sí sola no incluye el selector.",
                                          "What If 1.3.0 was not found in FrostFramework/Mods/WhatIf. The Site113 reference alone does not include the selector."))
            }
        }
        return notices
    }
}

struct ReleaseReview {
    let target: ReleaseTarget
    var contents=[String]()
    var issues=[String]()
    var affectsOtherGames=false
    let excluded: [String]

    init(_ work: ModWorkspace, _ engine: Engine) {
        let x=work.extras
        target=ReleaseTarget(x)
        excluded=work.excluded(engine)
        let imported=work.packagedInstances
        let mods=work.project.mods
        if let draft=x.campaign {
            contents.append(authorText("Ciudad y Tierrahelada","City and Frostland"))
            let events=draft.chapters.count + (draft.universalStories?.count ?? 0)
            if events>0 { contents.append(authorText("Eventos propios","Custom events")+" × \(events)") }
            if draft.stories.count>0 { contents.append(authorText("Cambios de historia","Story edits")+" × \(draft.stories.count)") }
            if draft.site { contents.append(authorText("Controlador de Site113","Site113 controller")) }
            if target == .whatIf {
                contents.append(authorText("Ficha de Expansiones","Expansions entry"))
                if draft.coverPNG != nil { contents.append(authorText("Portada propia","Custom cover")) }
                if draft.winterLayout != nil { contents.append(authorText("Taller de invierno","Winter workshop")) }
                if draft.railway != nil { contents.append(authorText("Estación y comercio","Station and trade")) }
            }
            affectsOtherGames = x.includesMenu || x.trees != nil || x.systems != nil || !x.definitions.isEmpty ||
                x.behaviors != nil || mods.values.contains { !$0.changes.isEmpty }
            do { try draft.checkScope(work,engine) }
            catch { issues.append(tr(error.localizedDescription)) }
        } else if x.customGround != nil {
            contents.append(authorText("Ciudad de Infinito","Endless city"))
            if mods.count != 1 || mods[work.active]?.dependencies.isEmpty != true || mods[work.active]?.changes.isEmpty != true ||
                x.includesMenu || x.trees != nil || x.systems != nil || !x.definitions.isEmpty || x.blockPrograms?.isEmpty == false {
                issues.append(authorText("Exporta FrostCity en un proyecto separado. Conserva solo la ciudad y, si la necesitas, su lógica.",
                                         "Export FrostCity in a separate project. Keep only the city and its optional logic."))
            }
        } else {
            var design=work.map.layout
            design.objects.removeAll{!$0.enabled || $0.previewType != nil || work.localDecoration($0,engine)}
            if !work.map.moves.isEmpty || design != MapDesign() || !imported.isEmpty { contents.append(tr("Mapa")) }
            if x.includesTerrain { contents.append(authorText("Relieve","Terrain")) }
            if x.mapOrigin?.endless != nil || x.independent == true { contents.append(authorText("Ficha de Infinito","Endless entry")) }
            if x.mapOrigin?.blank == true {
                issues.append(authorText("Para conservar el lienzo vacío usa Mapa → FrostMapEditor → Guardar revisión.",
                                         "To keep the blank canvas, use Map → FrostMapEditor → Save revision."))
            }
            if !x.definitions.isEmpty && (!imported.isEmpty || x.independent == true) {
                issues.append(authorText("Separa los tipos nuevos de las instancias importadas y los mapas independientes. Puedes asignar la malla en la ficha del tipo.",
                                         "Separate new types from imported instances and independent maps. You can assign the mesh on the type card."))
            }
        }
        if x.includesMenu { contents.append(tr("Menú")) }
        if x.trees != nil { contents.append(tr("Árboles y eventos")) }
        if x.systems != nil { contents.append(tr("Sistemas")) }
        if !x.definitions.isEmpty { contents.append(authorText("Tipos nuevos","New types")+" × \(x.definitions.count)") }
        if x.behaviors != nil || x.typeLogic?.isEmpty == false {
            contents.append(target == .city ? work.active+"_logic" : authorText("Lógica aplicada","Applied logic"))
        }
        let primaryEmpty=contents.isEmpty && mods[work.active]?.changes.isEmpty == true
        for (id,mod) in mods.sorted(by:{$0.key<$1.key}) {
            let count=mod.changes.count
            if count > 0 { contents.append(id+" · "+authorText("Catálogo","Catalog")+" × \(count)") }
            if x.blockPrograms?[id] != nil { contents.append(id+" · "+authorText("Lógica aplicada","Applied logic")) }
            else if count == 0 && (id != work.active || (mods.count>1 && primaryEmpty)) {
                issues.append(id+" · "+authorText("Añade cambios o retira este mod vacío del proyecto.","Add changes or remove this empty mod from the project."))
            }
        }
    }

    static func checkDestination(_ url: URL, development: Bool, game: URL = gameFolder) throws {
        let folder=url.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath()
        let root=game.standardizedFileURL.resolvingSymlinksInPath().path
        if folder.pathComponents.contains(where: { ["frostmod","app"].contains(($0 as NSString).pathExtension.lowercased()) }) {
            throw Problem(authorText("Guarda la exportación fuera de los proyectos .frostmod y las aplicaciones.",
                                     "Save your export outside .frostmod projects and apps."))
        }
        if development && root != "/" && (folder.path+"/").hasPrefix(root+"/") {
            throw Problem(authorText("El perfil dev1 es solo para pruebas en el editor. Guarda la exportación fuera del juego.",
                                     "The dev1 profile is for editor tests only. Save your export outside the game."))
        }
    }
}
