import SwiftUI
import ImageIO

// Solo vive durante la sesión. La caché validada ya contiene los atlas y el
// perfil de plantillas de esta instalación. No se escriben imágenes en la app.
struct GameInterface {
    private struct Profile: Decodable {
        struct Texture: Decodable { let id: String }
        struct Node: Decodable { let texture: String?; let tile: [Int?]? }
        struct Panel: Decodable { let nodes: [Node] }
        let textures: [String: Texture?]
        let panels: [String: Panel]
    }

    static let covers = [
        "13c36b98":"cover-34853e3d", "06a7bdeb":"cover-af54bae3",
        "814a3248":"cover-110a58ea", "f3b88360":"cover-272c9697",
        "0d8ed6c5":"banner-251f9d26", "5c086a66":"banner-f55b20b6",
        "ad2e7259":"banner-f1e73ccd", "e4fef29c":"cover-74250831",
        "d6a6e392":"cover-d958ce74", "fb7bd11e":"cover-527a5ffd"
    ]
    private(set) var images = [String:CGImage]()
    private(set) var missing = [String]()
    var status: String {
        missing.isEmpty ? "Interfaz de Frostpunk · \(images.count) elementos locales"
            : "Interfaz parcial · Faltan \(missing.joined(separator: ", ")). Regenera la caché al abrir."
    }
    func landscape(_ city: String) -> CGImage? { images[city] ?? images["landscape"] }

    init() {}
    init(folder: URL) {
        let root = folder.appendingPathComponent("Trees")
        func read(_ name: String) -> CGImage? {
            let url = root.appendingPathComponent(name + ".png")
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  CGImageSourceGetType(source) as String? == "public.png" else { return nil }
            return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately:true] as CFDictionary)
        }
        let prefix = Data("const UI=".utf8)
        let profile: Profile
        do {
            let data = try Data(contentsOf: root.appendingPathComponent("Profile.js"))
            guard data.starts(with:prefix), data.last == 59 else { throw Problem("Perfil de interfaz") }
            profile = try JSONDecoder().decode(Profile.self, from: data.dropFirst(prefix.count).dropLast())
        } catch {
            missing.append("Profile.js")
            return
        }
        func texture(_ name: String, grid: (Int,Int)? = nil) -> CGImage? {
            guard let (path, entry) = profile.textures.first(where: { $0.key.hasSuffix("\\" + name + ".dds") }),
                  let id = entry?.id, id.count == 8, id.allSatisfy({ $0.isHexDigit }) else { return nil }
            if let grid {
                // Comprobar la cuadrícula contra los nodos reales antes de recortar.
                guard profile.panels.values.contains(where: { panel in
                    panel.nodes.contains { $0.texture == path && $0.tile?.suffix(2) == [grid.0,grid.1] }
                }) else { return nil }
            }
            return read("Textures/" + id)
        }
        func save(_ key: String, _ image: CGImage?) {
            if let image { images[key] = image } else { missing.append(key) }
        }
        func atlas(_ name: String, _ columns: Int, rows: Int? = nil, _ cells: [String:(Int,Int)]) {
            let rows = rows ?? columns
            guard let source = texture(name, grid:(columns,rows)) else { missing.append(name); return }
            for (key,(x,y)) in cells {
                let w = source.width, h = source.height
                let left = w*x/columns, top = h*y/rows
                save(key, source.cropping(to:CGRect(x:left,y:top,width:w*(x+1)/columns-left,height:h*(y+1)/rows-top)))
            }
        }
        atlas("Icons",16,[
            "shippingbox":(1,12), "menubar.rectangle":(13,4), "gearshape.2":(0,15),
            "slider.horizontal.3":(14,0), "books.vertical":(6,11),
            "play.fill":(15,3), "cube":(13,13), "magnifyingglass":(12,4),
            "house":(14,0), "cross.case":(11,0), "hammer":(1,12), "clock":(5,13),
            "building.2":(14,0), "building.columns":(10,9), "sun.max":(11,3),
            "flame":(10,0), "pencil":(0,12), "mountain.2":(15,10)
        ])
        atlas("ability_icons_atlas",10,[
            "book":(1,0), "bubble.left.and.bubble.right":(5,2),
            "list.bullet.rectangle":(2,5), "play.circle":(0,5), "shield":(5,4), "flag":(5,4)
        ])
        // ExpeditionsPanel (b899c05e), ENTER_WORLD_MAP_BUTTON/buttonImage/GoToMapIcon.
        atlas("ButtonsAtlas",4,rows:8,["location.north.circle":(0,6)])
        atlas("Resources_Icos",4,[
            "map":(2,2),
            "wood":(3,1), "steel":(0,0), "coal":(2,1), "steam_cores":(1,0),
            "food_rations":(2,0), "raw_food":(0,2), "fork.knife":(2,0)
        ])
        save("ice",texture("BG_Iceblock"))
        save("metal",texture("iceblock_04"))
        save("rule",texture("title_underline"))
        save("landscape",texture("BG_02"))
        save("city",texture("city_choise_buildeers"))
        save("dial",read("cover-08314754"))
        save("rim",read("cover-c6dddcd5"))
        if let source = texture("SelectionPanelAtlas") {
            let row = source.height/8
            for (i,key) in ["fill","border"].enumerated() {
                save(key,source.cropping(to:CGRect(x:0,y:i*row,width:source.width,height:row)))
            }
        } else { missing.append("SelectionPanelAtlas") }
        for (city,name) in Self.covers { save(city,read(name)) }
    }
}

private struct InterfaceKey: EnvironmentKey {
    static let defaultValue = GameInterface()
}
extension EnvironmentValues {
    var gameArt: GameInterface {
        get { self[InterfaceKey.self] }
        set { self[InterfaceKey.self] = newValue }
    }
}

struct GameIcon: View {
    @Environment(\.gameArt) private var art
    let name: String
    var size: CGFloat = 17
    var fallback: String? = nil
    var body: some View {
        Group {
            if let icon = art.images[name] ?? fallback.flatMap({ art.images[$0] }) {
                Image(decorative:icon,scale:1).renderingMode(.template).resizable().scaledToFit()
            } else {
                Image(systemName:fallback ?? name).resizable().scaledToFit()
            }
        }.frame(width:size,height:size).accessibilityHidden(true)
    }
}

struct GameSurface: View {
    @Environment(\.gameArt) private var art
    var texture = "metal"
    var strength = 0.55
    var body: some View {
        Rectangle().fill(ink).overlay {
            if let image = art.images[texture] {
                Image(decorative:image,scale:1).resizable().scaledToFill().opacity(strength)
            }
        }.clipped().allowsHitTesting(false)
    }
}

struct GameRule: View {
    @Environment(\.gameArt) private var art
    var body: some View {
        if let image = art.images["rule"] {
            Image(decorative:image,scale:1).renderingMode(.template).resizable()
                .frame(height:12).foregroundStyle(ice.opacity(0.75))
        } else { Divider() }
    }
}

// Conservar los extremos al estirar una placa, incluso en los botones cortos.
struct GamePlate: View {
    @Environment(\.gameArt) private var art
    var color: Color
    var fill: Color
    var body: some View {
        if let mask = art.images["fill"], let edge = art.images["border"] {
            let cap = EdgeInsets(top:0,leading:17,bottom:0,trailing:17)
            ZStack {
                Image(decorative:mask,scale:2).renderingMode(.template).resizable(capInsets:cap).foregroundStyle(fill)
                Image(decorative:edge,scale:2).renderingMode(.template).resizable(capInsets:cap).foregroundStyle(color)
            }.allowsHitTesting(false)
        } else {
            Rectangle().fill(fill).overlay(Rectangle().stroke(color))
        }
    }
}

struct GameButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var primary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size:13,weight:.semibold,design:.serif))
            .lineLimit(1).padding(.horizontal,17).frame(minWidth:55,minHeight:34)
            .foregroundStyle(primary ? ink : Color.white)
            .background(GamePlate(color:primary ? .white : ice,fill:primary ? amber : ice.opacity(0.12)))
            .contentShape(Rectangle()).opacity(!enabled ? 0.38 : configuration.isPressed ? 0.65 : 1)
    }
}
