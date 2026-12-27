import Foundation

// Índice reconstruido de PlacementArea. Dos piezas pueden tener el mismo centro y distinto dueño.
struct TrialArea:Decodable {
    let id,source:String
    let mask:UInt32
    let tags:[String]
    var pos:[Double]
    let height:Double?
    let rotation:Double
    let snapRotation,blocking:Bool
    let bridge:TestCity.Community.BridgeLink?
    static let index:[String:[TrialArea]]=OriginalRecord.read("TrialAreas")
    static let docks:[String:[String:[TrialArea]]]=OriginalRecord.read("TrialDocks")
    static let finished:[String:[AssetPart]]=OriginalRecord.read("TrialFinished")
    static func height(_ slot:String,_ scene:String)->Float? {
        let y=index[scene]?.first(where:{$0.id==slot})?.height
        if let y {return Float(y)}
        if let key=slot.split(separator:"/").first,let levels=docks[String(key)] {
            for areas in levels.values {
                if let y=areas.first(where:{$0.id==slot})?.height {return Float(y)}
            }
        }
        return nil
    }
    static func required(_ identity:String)->Set<String> {
        let edges=OriginalRecord.index[identity]?.edges ?? []
        let tags=edges.filter{$0[0]=="PlacementAreaBinding" && $0[1]=="Required placement tags"}
        return Set(tags.flatMap{$0[2].split(whereSeparator:{!$0.isHexDigit}).filter{$0.count==32}.map(String.init)})
    }
    func distance(_ point:[Double])->Double {hypot(pos[0]-point[0],pos[1]-point[1])}
}

extension Studio {
    func refreshTrialBridges() {
        guard trial.active,!trialBindings.isEmpty,let areas=TrialArea.index[city.id] else {return}
        var layout=trialLayout
        let map=city
        for (id,slot) in trialBindings {
            guard let link=areas.first(where:{$0.id==slot})?.bridge else {continue}
            if trial.releaseBridge(id,link,city:map,layout:&layout) {
                trialLayout.zones=layout.zones
            }
        }
    }

    func freeAreas(_ tags:Set<String>)->[TrialArea] {
        guard !tags.isEmpty,let index=city.variants?.firstIndex(of:sceneVariant) else {return []}
        let occupied=Set(trialBindings.values)
        let anchors=trialLayout.anchors
        let net=trialGrid.net
        let roots=extra.customGround.map{Set($0.roots)}
        let moves=maps.now.moves
        var areas=TrialArea.index[city.id] ?? []
        for (id,root) in trialBindings {
            guard let dock=trial.units[id],!dock.building,!dock.dismantling,
                  let slots=TrialArea.docks[root]?[dock.key] else {continue}
            areas.append(contentsOf:slots)
        }
        return areas.compactMap { original in
            var a=original
            guard a.mask & (1 << index) != 0, tags.isSubset(of:a.tags),!occupied.contains(a.id),
                  !extra.hidden.contains(a.source),!extra.hidden.contains(a.id),
                  roots?.contains(a.source) != false else {return nil}
            if let target=design.sitePositions?[a.id] {
                a.pos=target
            } else if let move=moves[a.source] {
                for i in 0...1 {a.pos[i]+=move.after[i]-move.before[i]}
            } else if let after=anchors[a.source],let before=city.landmarks.first(where:{$0.id==a.source})?.pos {
                for i in 0...1 {a.pos[i]+=after[i]-before[i]}
            } else if let center=anchors[net.id],a.distance(net.center)<0.001 {
                for i in 0...1 {a.pos[i]+=center[i]-net.center[i]}
            }
            guard extra.mask(at:a.pos) != false else {return nil}
            return a
        }
    }

    var choiceAreas:[TrialArea]? {
        guard !trialChoice.isEmpty else {return nil}
        let type=extra.definitions.first{$0.id==trialChoice}
        let key=type?.base ?? trialChoice
        guard let source=engine.buildings[key] else {return nil}
        let scenario=type?.scenario ?? NativeRoute.scenarios[rules.scenario]
        let tags=TrialArea.required(OriginalRecord.identity(key,source.variant(scenario)?.scenario ?? ""))
        return tags.isEmpty ? nil:freeAreas(tags)
    }

    func bindTrial(_ object:inout Placed,tags:Set<String>,at point:[Double]?) throws -> String {
        let target=point ?? trialGrid.center
        let slots=freeAreas(tags).sorted {a,b in
            let da=a.distance(target),db=b.distance(target)
            return da==db ? a.id<b.id:da<db
        }
        guard let area=slots.first else {
            throw Problem("Sin parcela compatible libre en esta variante de mapa.")
        }
        if point != nil && area.distance(target)>2*trialGrid.net.step {
            throw Problem("Pulsa junto a una parcela compatible o usa la búsqueda de hueco libre.")
        }
        object.pos=area.pos
        object.polar=nil
        if area.snapRotation {object.rotation=area.rotation}
        object.solid=area.blocking
        if area.blocking,trialObjects.contains(where:{
            $0.enabled && $0.solid && trialBindings[$0.id]==nil && Placement.overlap(object.corners,$0.corners)
        }) {throw Problem("La parcela está ocupada por un objeto del mapa.")}
        return area.id
    }

    // Para una parcela sin sector, contacto aproximado de la huella con la red conectada.
    func frontageContact(_ object:Placed,_ network:Polar)->Bool {
        var padded=object
        let margin=network.net.step/2
        for i in 0...3 {padded.footprint[i] += i<2 ? -margin:margin}
        let ring=padded.corners
        for road in network.roads where road.connected {
            let path=network.streetPath(road)
            if path.contains(where:{Placement.inside($0,ring)}) {return true}
            for (p,q) in zip(path,path.dropFirst()) where ring.indices.contains(where:{i in
                Placement.crosses(p,q,ring[i],ring[(i+1)%ring.count])
            }) {return true}
        }
        return false
    }
}
