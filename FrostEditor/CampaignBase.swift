import Foundation
import CryptoKit

/// The six macOS 1.6.1 city and Frostland pairs reference local resources. FrostCampaign/1 builds the
/// local scenes with Frost162 at session time.
enum CampaignBase {
    private struct Source {
        let scenario: String
        let cityGI, cityOpt, cityList: String
        let world, worldGI, worldOpt, worldList: String
        let variants: Int

        init(_ scenario:String, _ cityGI:String, _ cityOpt:String, _ cityList:String,
             _ world:String, _ worldGI:String, _ worldOpt:String, _ worldList:String, _ variants:Int) {
            self.scenario = scenario
            self.cityGI = cityGI
            self.cityOpt = cityOpt
            self.cityList = cityList
            self.world = world
            self.worldGI = worldGI
            self.worldOpt = worldOpt
            self.worldList = worldList
            self.variants = variants
        }
    }

    private static let sources: [String:Source] = [
        "13c36b98": Source("DEFAULT", "cc3a1d9f","3dfd6630","23e6ec67", "0a51dc79","1b2e87f4","c6d475d0","7b0c6e11",2),
        "06a7bdeb": Source("TechHaven", "79e82af9","376f491f","2c9fbdd3", "cbd9eef2","fe68f916","3dabb6f0","b9396fd0",2),
        "814a3248": Source("REFUGEES", "77f36248","2f8f47c4","42e11c68", "36e0182e","70fcb2c8","ac059936","8aa9614a",2),
        "f3b88360": Source("WINTERHOME", "af6e19bc","d884d56c","cd91dce6", "56ff6540","be65435c","0e8ccd22","5be2f36f",3),
        "0d8ed6c5": Source("BUILDERS", "c6dc776f","bcb68dc1","1f35b360", "45ebc3de","fb35fa1c","32c09e65","acbbe0bf",2),
        "5c086a66": Source("Reconquest", "eabbce07","2d0b3005","0d4d8ac6", "bdd6e656","fd35cd8d","63c50672","d40f2715",1)
    ]

    // The reader pairs variants by index. Only Invernia's third variant is active, but the reader would
    // choose the first.
    static let scenes = ["13c36b98","06a7bdeb","814a3248","0d8ed6c5","5c086a66"]

    static func make(scene:String,owner:String,title:String,summary:String,group:String) throws -> [String:Any] {
        guard let source = sources[scene], scenes.contains(scene) else {
            if scene == "f3b88360" {
                throw Problem("Invernia necesita la tercera variante de Tierrahelada. El lector actual seleccionaría otra.")
            }
            throw Problem("Selecciona una campaña compatible en la guía.")
        }
        guard owner.range(of:#"\A[a-z][a-z0-9_]{0,63}\z"#,options:.regularExpression) != nil,
              owner != "el_ultimo_otono_whatif" else {
            throw Problem("Indica un identificador de mod propio de 1 a 64 caracteres con letras minúsculas, cifras o guion bajo. Debe comenzar por una letra.")
        }
        let name = title.trimmingCharacters(in:.whitespacesAndNewlines)
        let description = summary.trimmingCharacters(in:.whitespacesAndNewlines)
        let label = group.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !name.isEmpty, name.unicodeScalars.count <= 96, !name.contains("\0"),
              !description.isEmpty, description.unicodeScalars.count <= 2048, !description.contains("\0") else {
            throw Problem("Escribe un título de hasta 96 caracteres y una descripción de hasta 2048.")
        }
        guard !label.isEmpty, label.utf8.count <= 63, label.lowercased() != "principales",
              label.unicodeScalars.allSatisfy({ scalar in
                  if scalar.value == 32 { return true }
                  switch scalar.properties.generalCategory {
                  case .control, .format, .privateUse, .unassigned, .surrogate, .lineSeparator, .paragraphSeparator, .spaceSeparator:
                      return false
                  default: return true
                  }
              }) else {
            throw Problem("El grupo requiere un nombre visible distinto de «Principales», de hasta 63 bytes en UTF-8.")
        }

        // Keep the campaign ID across text edits. Generate fresh references when the mod or scene changes.
        func identifier(_ part:String) -> String {
            let key = "FrostEditor/Campaign/1/" + owner + "/" + scene + "/" + part
            return SHA256.hash(data:Data(key.utf8)).prefix(16).map { String(format:"%02x",$0) }.joined()
        }
        let token = "FE_" + identifier("scenario").prefix(20)
        let cityPath = "CityMaps/" + token + "/" + token
        let worldPath = "WorldMaps/WorldMap" + token
        let scenario:[String:Any] = [
            "id":identifier("scenario"),"name":token,"baseScenario":source.scenario,
            "displayName":name,"description":description,"enabled":true,"main":false,
            "laws":["id":identifier("laws"),"name":token],
            "buildings":["id":identifier("buildings"),"name":token]
        ]
        let city:[String:String] = [
            "id":identifier("city"),"name":token,"baseScene":scene,"sceneName":cityPath,
            "vfsPrefix":cityPath.lowercased(),"baseGi":source.cityGI,"baseOpt":source.cityOpt,"baseReslist":source.cityList
        ]
        let variants = (0..<source.variants).map { index in
            ["id":identifier("variant/" + String(index)), "name":token + "_V" + String(index + 1)]
        }
        let world:[String:Any] = [
            "id":identifier("world"),"name":token,"baseScene":source.world,"sceneName":worldPath,
            "vfsPrefix":worldPath.lowercased(),"baseGi":source.worldGI,"baseOpt":source.worldOpt,
            "baseReslist":source.worldList,"variations":variants
        ]
        let technology = ["setupId":identifier("setup"),"setupName":token,
                          "techSetId":identifier("technology"),"techSetName":token]
        return [
            "schema":"FrostCampaign/1","id":owner,
            "group":["id":"fe_" + identifier("group"),"label":label],
            "scenario":scenario,"city":city,"worldmap":world,"technology":technology
        ]
    }
}
