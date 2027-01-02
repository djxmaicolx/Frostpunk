import Foundation

enum FrostlandNames {
    private static let worlds = [
        "0a51dc79": "Story Randomized", "cbd9eef2": "TechHaven", "36e0182e": "Refugees",
        "56ff6540": "Winterhome", "45ebc3de": "Builders", "bdd6e656": "Reconquest",
        "5f427d36": "EndlessMap1", "9bde0ac0": "EndlessMap2", "66273539": "EndlessMap3",
        "c007fb5e": "EndlessMap4", "0b66b229": "EndlessMap5", "e6196e53": "EndlessMap6",
        "07100bdf": "EndlessMap7", "80b4ca39": "EndlessMap8"
    ]

    private struct Row: Decodable {
        let kind: String
        let name: String
        let variant: String
        let edges: [[String]]

        enum CodingKeys: CodingKey { case kind, name, variant, edges }

        init(from decoder: Decoder) throws {
            let data = try decoder.container(keyedBy: CodingKeys.self)
            kind = try data.decode(String.self, forKey: .kind)
            guard ["Tierrahelada · Sorteo", "scenarios · worlds", "scenarios · randomization", "Plantilla 5"].contains(kind) else {
                name = ""; variant = ""; edges = []
                return
            }
            name = try data.decode(String.self, forKey: .name)
            variant = try data.decodeIfPresent(String.self, forKey: .variant) ?? ""
            edges = try data.decode([[String]].self, forKey: .edges).filter {
                $0.count == 3 && ["Condición", "Datos", "World map scene variations",
                                  "Dynamic entities setups", "ExpeditionSite"].contains($0[0])
            }
        }

        func values(_ group: String, _ key: String) -> [String] {
            edges.compactMap { $0[0] == group && $0[1] == key ? $0[2] : nil }
        }
    }

    private struct Card: Decodable {
        struct Variant: Decodable { let facts: [String]? }
        let template: String
        let variants: [Variant]
    }

    private struct Site {
        let tags: Set<String>
        let title: String?
        let before: String?
    }

    private struct Match: Encodable {
        let names: [String]
        let before: [String]
        let tags: [String]
        let certain = false
    }

    private static func pools(_ rows: [String: Row]) -> [String: Set<String>] {
        var pools = [String: Set<String>]()
        func register(_ world: String, _ variant: String, _ setup: Row) {
            let key = world + ":" + variant
            for id in setup.values("Datos", "tables") {
                guard let table = rows[id], table.kind == "scenarios · randomization" else {
                    pools[key] = []
                    continue
                }
                let sites = Set(table.values("Datos", "templates"))
                pools[key] = pools[key]?.intersection(sites) ?? sites
            }
        }
        for world in rows.values where world.kind == "scenarios · worlds" {
            for edge in world.edges where edge[0] == "World map scene variations" {
                guard let setup = rows[edge[2]], setup.kind == world.kind, setup.name == edge[1] else { continue }
                let dynamic = setup.edges.filter { $0[0] == "Dynamic entities setups" }
                if dynamic.isEmpty { register(world.name, setup.name, setup) }
                for set in dynamic {
                    guard let layout = rows[set[2]], layout.kind == world.kind else { continue }
                    for variant in layout.values("Datos", "variations") {
                        register(world.name, variant, layout)
                    }
                }
            }
        }
        return pools
    }

    static func read(folder: URL, english: [String:String] = [:]) throws -> String {
        let root = folder.standardizedFileURL.resolvingSymlinksInPath()
        func load<T: Decodable>(_ path: String) throws -> T {
            let file = root.appendingPathComponent(path)
            guard file.isFileURL, file.resolvingSymlinksInPath().path == file.path else {
                throw URLError(.noPermissionsToReadFile)
            }
            return try JSONDecoder().decode(T.self, from: Data(contentsOf: file, options: .mappedIfSafe))
        }
        let rows: [String: Row] = try load("OriginalIndex.json")
        let cards: [String: Card] = try load("PanelArt/Entities.json")
        var sites = [String: Site]()
        for (id, card) in cards {
            guard let row = rows[id], row.kind == "Plantilla 5" else { continue }
            let tags = row.values("ExpeditionSite", "Randomization tags").flatMap { $0.components(separatedBy: " / ") }
            guard !tags.isEmpty else { continue }
            func label(_ text: String?) -> String? {
                guard let value = text?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !value.isEmpty, value != row.name, !value.hasPrefix("@") else { return nil }
                return english[value] ?? value
            }
            sites[id] = Site(tags: Set(tags), title: label(card.template), before: label(card.variants.first?.facts?.first))
        }
        let candidates = pools(rows).mapValues { ids in ids.compactMap { sites[$0] } }
        var result = [String: Match]()
        for (key, point) in rows where point.kind == "Tierrahelada · Sorteo" {
            guard let region = key.split(separator: ":").first, let world = worlds[String(region)],
                  let variant = point.variant.components(separatedBy: " · ").last,
                  let pool = candidates[world + ":" + variant] else { continue }
            var required = Set<String>(), allowed = Set<String>(), tags = Set<String>()
            for edge in point.edges where edge[0] == "Condición" {
                let parts = edge[2].components(separatedBy: " · ")
                guard parts.count == 2, parts[1].count == 32 else { continue }
                if edge[1] == "Required randomization tags" { required.insert(parts[1]) }
                else if edge[1] == "Allowed randomization tags" { allowed.insert(parts[1]) }
                else { continue }
                if !parts[0].isEmpty { tags.insert(parts[0]) }
            }
            let possible = required.union(allowed)
            guard !possible.isEmpty else { continue }
            let matches = pool.filter { required.isSubset(of: $0.tags) && $0.tags.isSubset(of: possible) }
            result[key] = Match(names: Set(matches.compactMap(\.title)).sorted(),
                                before: Set(matches.compactMap(\.before)).sorted(), tags: tags.sorted())
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return String(decoding: try encoder.encode(result), as: UTF8.self)
    }
}
