import SwiftUI

// Site113 shares visits across both draws. Edges use story IDs and only positions vary.
struct WorldEdits: Codable, Equatable {
    private typealias Row = [String:Any]
    static let names = ["Raíles oxidados","Ferrocarril","Estación de tren","Meseta helada",
                        "Almacén francés","Terminal de carga","Crève-neige n.º 12"]
    static let visits = ["Rails","Crossing","Station","Plateau","Store","Terminal","Train"]
    static let original = [[36,57,30,56,39,62,35],[13,17,63,25,21,24,23]]
    static let initial = [-1,0,1,1,2,2,5]
    var points = original
    var parents = initial
    var coordinates = [[-5900,8950],[-7650,8150]]
    var journeys: [String:LandVisit]?
    var shipments: [String:Int]?
    var independentPosts: Set<String>?
    var teamInterval: Int?

    init() {}

    // To change the first visit, reverse the path to the root and preserve the branches.
    mutating func start(at site: Int) {
        guard isTree, parents.indices.contains(site) else { return }
        var previous = -1, index = site
        while index >= 0 {
            let next = parents[index]
            parents[index] = previous
            previous = index
            index = next
        }
    }

    var isTree: Bool {
        guard parents.count == Self.names.count, parents.filter({ $0 == -1 }).count == 1 else { return false }
        for index in parents.indices {
            var p = index, visited = Set<Int>()
            while p != -1 {
                guard parents.indices.contains(p), visited.insert(p).inserted else { return false }
                p = parents[p]
            }
        }
        return true
    }

    func validParent(_ parent: Int, for site: Int) -> Bool {
        var next = self
        next.parents[site] = parent
        return next.isTree
    }

    func validate() throws {
        guard isTree else { throw Problem("La ruta necesita un inicio y siete lugares accesibles sin ciclos.") }
        guard points.count == 2, coordinates.count == 2 else { throw Problem("Falta una variante de Tierrahelada.") }
        for v in 0...1 {
            guard points[v].sorted() == Self.original[v].sorted() else {
                throw Problem("Un punto se repite o pertenece a otro sorteo de Tierrahelada.")
            }
            let p = coordinates[v]
            guard p.count == 2, let map = CampaignWorldMap.current,
                  map.contains(x:p[0],z:p[1]) else {
                throw Problem("Coordenadas fuera de Tierrahelada o relieve de Builders no disponible.")
            }
            let mask: UInt32 = v == 0 ? 2 : 1
            guard !map.points.contains(where: {
                ($0.mask & mask) != 0 && hypot($0.x - Double(p[0]),$0.z - Double(p[1])) < 1
            }) else { throw Problem("Ya hay un punto de esta variante en esa posición.") }
        }
    }

    // Run once before renaming events. Preserve dilemma options and visit variables.
    func apply(to document: inout [String:Any]) throws {
        guard self != WorldEdits() else { return }
        guard journeys == nil else { throw Problem("Los encuentros adicionales requieren una campaña derivada.") }
        try validate()
        let invalid = Problem("No se reconoce la ruta de siete lugares de Site113. Revisa la campaña de origen.")
        guard var world = document["worldmap"] as? Row, world["baseScene"] as? String == "45ebc3de",
              var random = world["randomization"] as? Row,
              var variants = random["variants"] as? [Row], variants.count == 2,
              var added = random["addedPoints"] as? [Row], [14,18].contains(added.count),
              added.compactMap({$0["number"] as? Int}) == Array(62..<(62+added.count)),
              var trees = document["trees"] as? [Row] else { throw invalid }
        var labels = [[String]]()
        for v in 0...1 {
            let base = Self.original[v]
            var fixedPoints = v == 0 ? Array(64...69) : Array(70...75)
            if added.count == 18 { fixedPoints += v == 0 ? [47,76,78] : [61,77,79] }
            guard let index = added.firstIndex(where:{ $0["number"] as? Int == 62 + v }),
                  added[index]["layer"] as? Int == (v == 0 ? 11 : 55),
                  var slots = variants[v]["slots"] as? [Row], slots.count == base.count + fixedPoints.count,
                  slots.dropFirst(base.count).compactMap({$0["point"] as? Int}) == fixedPoints,
                  variants[v]["pruneLayerReveals"] as? Bool == true else { throw invalid }
            for fixed in added.dropFirst(2) where fixed["layer"] as? Int == (v == 0 ? 11 : 55) {
                guard let x=fixed["x"] as? Int, let z=fixed["z"] as? Int,
                      x != coordinates[v][0] || z != coordinates[v][1] else { throw invalid }
            }
            added[index]["x"] = coordinates[v][0]
            added[index]["z"] = coordinates[v][1]
            for i in base.indices {
                let targets = base.indices.filter { Self.initial[$0] == i }.map { base[$0] }
                guard slots[i]["point"] as? Int == base[i], slots[i]["revealsPoints"] as? [Int] == targets,
                      let tags = slots[i]["tags"] as? [String], tags.count == 1 else { throw invalid }
                if v == 0 { labels.append(tags) } else if labels[i] != tags { throw invalid }
                slots[i]["point"] = points[v][i]
                slots[i]["initiallyRevealed"] = parents[i] == -1
                slots[i]["revealsPoints"] = parents.indices.filter { parents[$0] == i }.map { points[v][$0] }
            }
            variants[v]["slots"] = slots
        }
        guard Set(labels).count == 7 else { throw invalid }
        let indices = try Self.visits.map { name -> Int in
            let matches = trees.indices.filter {
                let row = trees[$0]["set"] as? Row
                return trees[$0]["type"] as? String == "event" && row?["name"] as? String == "Site113_Visit" + name
            }
            guard matches.count == 1 else { throw invalid }
            return matches[0]
        }
        let templates = try indices.map { index -> String in
            guard let row = trees[index]["set"] as? Row,
                  (row["enabled"] as? Bool) != false,
                  let conditions = row["conditions"] as? [Row],
                  let template = conditions.first(where:{ $0["kind"] as? String == "FrostpunkEntityTemplateCheckExpression" })?["template"] as? String,
                  let triggers = row["triggers"] as? [Row], triggers.count == 1,
                  triggers[0]["kind"] as? String == "FrostpunkExpeditionSiteStateChangedEventTrigger",
                  triggers[0]["change"] as? Int == 1, triggers[0]["template"] as? String == template else {
                throw Problem("Cada lugar necesita su evento de llegada activo.")
            }
            return template
        }
        guard Set(templates).count == 7 else { throw invalid }
        for i in parents.indices {
            let index = indices[i]
            guard var row = trees[index]["set"] as? Row, var effects = row["effects"] as? [Row], !effects.isEmpty,
                  effects[0]["kind"] as? String == "FrostpunkSwitchEffect",
                  var cases = effects[0]["cases"] as? [Row], !cases.isEmpty,
                  let original = cases[0]["effects"] as? [Row],
                  let seen = original.first, seen["variable"] as? String == "Site113" + Self.visits[i] + "Seen" else { throw invalid }
            let known = parents.indices.filter { Self.initial[$0] == i }.map { templates[$0] }
            let reveals = try original.dropFirst().map { effect -> String in
                guard effect["kind"] as? String == "FrostpunkSelectEffect",
                      let selector = effect["selector"] as? Row,
                      selector["kind"] as? String == "FrostpunkExpeditionSitesSelector",
                      let target = selector["site_type"] as? String,
                      let actions = effect["effects"] as? [Row], actions.count == 1,
                      actions[0]["kind"] as? String == "FrostpunkRevealWorldMapEntityEffect" else { throw invalid }
                return target
            }
            guard reveals == known else { throw invalid }
            let children = parents.indices.filter { parents[$0] == i }.map { templates[$0] }
            if children == known { continue }
            let links: [Row] = children.map { target in
                ["kind":"FrostpunkSelectEffect",
                 "selector":["kind":"FrostpunkExpeditionSitesSelector","site_type":target],
                 "conditions":[] as [Row],"probability":NSNull(),"max_count":NSNull(),"max_fraction":NSNull(),
                 "effects":[["kind":"FrostpunkRevealWorldMapEntityEffect"]]]
            }
            cases[0]["effects"] = [seen] + links
            effects[0]["cases"] = cases
            row["effects"] = effects
            trees[index]["set"] = row
        }
        try applyLandRules(to:&trees,document:&document)
        random["addedPoints"] = added
        random["variants"] = variants
        world["randomization"] = random
        document["worldmap"] = world
        document["trees"] = trees
    }
}

// Parse the JSON after the assignment without executing code and project it onto the atlas X/Z axes.
private struct CampaignWorldMap: Decodable {
    struct Point: Decodable {
        let source: String
        let x,z: Double
        let mask: UInt32
        var number: Int? { Int(source.suffix(3)) }
    }
    struct Grid: Decodable { let x,z,width,depth: Double }
    let id: String
    let points: [Point]
    let grid: Grid
    static let current: Self? = {
        guard let text = try? String(contentsOf:EditorRuntime.cache.appendingPathComponent("Trees/Worlds.js"),encoding:.utf8),
              text.hasPrefix("const WORLDS="),text.hasSuffix(";"),
              let worlds = try? JSONDecoder().decode([Self].self,from:Data(text.dropFirst(13).dropLast().utf8)) else { return nil }
        return worlds.first { $0.id == "45ebc3de" }
    }()
    func contains(x:Int,z:Int) -> Bool {
        (grid.x...grid.x+grid.width).contains(Double(x)) && (grid.z...grid.z+grid.depth).contains(Double(z))
    }
}

struct CampaignWorld: View {
    @ObservedObject var s: Studio
    let source: Data
    @State private var variant = 0
    @State private var selected = 0
    @State private var x = ""
    @State private var z = ""
    @State private var warning = ""
    private var edits: WorldEdits { s.extra.campaign?.world ?? WorldEdits() }
    private var names: [String] { WorldEdits.names }
    private var point: Int { edits.points.indices.contains(variant) && edits.points[variant].indices.contains(selected) ? edits.points[variant][selected] : 0 }

    // Validate both text fields before changing the project.
    private func change(_ update: (inout WorldEdits) -> Void) {
        guard var campaign = s.extra.campaign else { return }
        var candidate = campaign.world
        update(&candidate)
        do {
            guard var original = try JSONSerialization.jsonObject(with:source) as? [String:Any] else {
                throw Problem("Falta el documento de campaña.")
            }
            try candidate.apply(to:&original)
            campaign.world = candidate
            s.extra.campaign = campaign
            warning = ""
        } catch { warning = error.localizedDescription }
    }

    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Label(tr("Tierrahelada"),systemImage:"location.north.circle").font(.title2.bold())
                Spacer()
                Picker(tr("Sorteo"),selection:$variant) {
                    Text(tr("Variante 1")).tag(0)
                    Text(tr("Variante 2")).tag(1)
                }.labelsHidden().pickerStyle(.segmented).frame(width:210)
            }
            Text(tr("Elige un lugar para cambiar su posición. Cada variante tiene su propia distribución. Las dos comparten los eventos de llegada y el orden de descubrimiento."))
                .fixedSize(horizontal:false,vertical:true).foregroundStyle(.secondary)
            if let map = CampaignWorldMap.current, (try? edits.validate()) != nil {
                HStack(spacing:16) {
                    SiteRouteMap(map:map,edits:edits,variant:variant,selected:$selected)
                        .frame(maxWidth:.infinity).frame(height:287)
                    VStack(spacing:3) {
                        ForEach(names.indices,id:\.self) { i in
                            Button { selected = i } label: {
                                HStack(spacing:8) {
                                    Text(String(edits.points[variant][i])).monospacedDigit().bold().frame(width:24)
                                    Text(tr(names[i])).lineLimit(1)
                                    Spacer()
                                    if edits.parents[i] == -1 { Image(systemName:"flag.fill").foregroundStyle(amber) }
                                }.padding(9).background(i == selected ? ice.opacity(0.17) : Color.clear,in:RoundedRectangle(cornerRadius:7))
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }.frame(width:223)
                }
                inspector
            } else {
                Text(tr("No se pudo leer la distribución de Builders. Comprueba la caché y las coordenadas del proyecto."))
                    .foregroundStyle(amber)
            }
            if !warning.isEmpty { Text(tr(warning)).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true) }
            HStack {
                Button(tr("Restaurar las dos variantes")) { change { $0 = WorldEdits() } }
                    .disabled(edits == WorldEdits())
                Spacer()
                Button(tr("Guía de mapas y Blender")) { s.guideStep = 6 }
            }
        }.onChange(of:variant) { _,_ in warning = "" }
    }

    private var inspector: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text(tr(names[selected])).font(.headline)
                Spacer()
                Picker(tr("Posición"),selection:Binding(get:{ point },set:{ value in
                    guard let other = edits.points[variant].firstIndex(of:value) else { return }
                    change { $0.points[variant].swapAt(selected,other) }
                })) {
                    ForEach(WorldEdits.original[variant].sorted(),id:\.self) { n in
                        let other = edits.points[variant].firstIndex(of:n) ?? selected
                        Text(tr("\(n) · " + (other == selected ? "Actual" : names[other]))).tag(n)
                    }
                }.frame(width:275).help(tr("Intercambia las posiciones de estos dos lugares en esta variante."))
            }
            if point >= 62 {
                HStack {
                    Text(tr("X"))
                    TextField(tr("X"),text:$x).frame(width:85)
                    Text(tr("Z"))
                    TextField(tr("Z"),text:$z).frame(width:85)
                    Button(tr("Mover punto \(point)")) {
                        guard let left = Int(x), let top = Int(z) else {
                            warning = "Escribe dos coordenadas enteras."
                            return
                        }
                        change { $0.coordinates[variant] = [left,top] }
                    }
                }.textFieldStyle(.roundedBorder)
                    .onChange(of:edits.coordinates[variant],initial:true) { _,pair in
                        x = String(pair[0])
                        z = String(pair[1])
                    }
            } else {
                Text(tr("Al elegir otra posición, los dos lugares se intercambian. El punto \(62+variant) permite editar también X y Z."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
            Divider()
            HStack {
                if edits.parents[selected] == -1 {
                    Label(tr("Primer lugar visible"),systemImage:"flag.fill").foregroundStyle(amber)
                } else {
                    Picker(tr("Se descubre al visitar"),selection:Binding(get:{ edits.parents[selected] },set:{ index in
                        change { $0.parents[selected] = index }
                    })) {
                        ForEach(names.indices.filter { edits.validParent($0,for:selected) },id:\.self) { i in
                            Text(tr(names[i])).tag(i)
                        }
                    }.frame(width:310)
                    Spacer()
                    Button(tr("Empezar aquí")) { change { $0.start(at:selected) } }
                        .help(tr("Invierte la ruta hasta el inicio actual en ambas variantes."))
                }
            }
            let children = names.indices.filter { edits.parents[$0] == selected }.map { names[$0] }
            Text(tr(children.isEmpty ? "Aquí termina esta rama." : "Esta visita descubre " + children.joined(separator:" y ") + "."))
                .foregroundStyle(ice).fixedSize(horizontal:false,vertical:true)
            Text(tr("Los descubrimientos se actualizan en los eventos de las dos variantes. Los requisitos de los diálogos se conservan. Tras cambiar la ruta puede hacer falta volver a un lugar."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }.padding(14).background(Color.black.opacity(0.16),in:RoundedRectangle(cornerRadius:10))
    }
}

private struct SiteRouteMap: View {
    let map: CampaignWorldMap
    let edits: WorldEdits
    let variant: Int
    @Binding var selected: Int
    private static let relief = NSImage(contentsOf:EditorRuntime.cache.appendingPathComponent("Trees/95945aef.jpg"))

    var body: some View {
        GeometryReader { geo in
            let positions = edits.points[variant].map { n -> CGPoint in
                if let p = map.points.first(where:{ $0.number == n }) { return CGPoint(x:p.x,y:p.z) }
                let xy = edits.coordinates[variant]
                return CGPoint(x:xy[0],y:xy[1])
            }
            let xs = positions.map(\.x), zs = positions.map(\.y)
            let minX = xs.min() ?? 0, maxX = xs.max() ?? 0
            let minZ = zs.min() ?? 0, maxZ = zs.max() ?? 0
            let scale = min((geo.size.width-55)/max(maxX-minX,1),(geo.size.height-55)/max(maxZ-minZ,1))
            let left = geo.size.width/2 - (maxX+minX)*scale/2
            let top = geo.size.height/2 - (maxZ+minZ)*scale/2
            let nodes = positions.map { CGPoint(x:left+$0.x*scale,y:top+$0.y*scale) }
            ZStack(alignment:.topLeading) {
                if let image = Self.relief {
                    Image(nsImage:image).resizable().opacity(0.44)
                        .frame(width:map.grid.width*scale,height:map.grid.depth*scale)
                        .offset(x:left+map.grid.x*scale,y:top+map.grid.z*scale)
                }
                Canvas { context,_ in
                    for i in nodes.indices where edits.parents[i] >= 0 {
                        let parent = edits.parents[i]
                        let a = nodes[parent], b = nodes[i]
                        let color = i == selected || parent == selected ? amber : ice
                        var path = Path()
                        path.move(to:a)
                        path.addLine(to:b)
                        context.stroke(path,with:.color(color),lineWidth:1.75)
                        let arrow = CGPoint(x:(a.x+b.x)/2,y:(a.y+b.y)/2)
                        let angle = atan2(b.y-a.y,b.x-a.x)
                        var head = Path()
                        head.move(to:arrow)
                        for offset in [-0.55,0.55] {
                            head.addLine(to:CGPoint(x:arrow.x-10*cos(angle+offset),y:arrow.y-10*sin(angle+offset)))
                        }
                        head.closeSubpath()
                        context.fill(head,with:.color(color))
                    }
                }
                ForEach(nodes.indices,id:\.self) { i in
                    Button { selected = i } label: {
                        Text(String(edits.points[variant][i])).bold().monospacedDigit()
                            .frame(width:31,height:31).foregroundStyle(Color.black)
                            .background(edits.parents[i] < 0 ? amber : ice,in:Circle())
                            .overlay(Circle().strokeBorder(.white,lineWidth:i == selected ? 3 : 0))
                            .shadow(radius:4)
                    }.buttonStyle(.plain).position(nodes[i])
                        .help(tr(WorldEdits.names[i])).accessibilityLabel(tr(WorldEdits.names[i]))
                }
            }.frame(width:geo.size.width,height:geo.size.height,alignment:.topLeading)
                .background(Color.black.opacity(0.5)).clipShape(RoundedRectangle(cornerRadius:12))
        }
    }
}
