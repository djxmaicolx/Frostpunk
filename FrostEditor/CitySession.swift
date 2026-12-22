import SwiftUI

// Copia transitoria de la geometría y red de calles. Ninguna referencia entra en ModWorkspace.
extension Studio {
    var trialObjects:[Placed] {
        trialLayout.objects.filter { !trialBuildings.contains($0.id) || trial.units[$0.id] != nil }
    }
    var trialGrid:Polar {trialNetwork(trialLayout.streets)}
    func trialNetwork(_ streets:[StreetPlan]?)->Polar {
        var file=maps.now
        var layout=trialLayout
        layout.streets=streets
        layout.objects=trialObjects
        file.setDesign(layout)
        let data=extra.construction(engine,city)
        return Polar(Construction(grids:data.grids,lots:data.lots.merging(trialLots){a,_ in a}),city,file,mode)
    }
    func endTrial() {
        trialTimer?.invalidate()
        trialTimer=nil
        trial=TestCity()
        trialBuildings=[]
        trialBindings=[:]
        trialSites=[:]
        trialLots=[:]
        trialPrograms=[:]
        trialLayout=MapDesign()
        trialMessage=""
        trialChoice=""
        selected=nil
        panelSessions.removeAll()
    }
    func beginTrial() {
        endTrial()
        trial.start(scenario:rules.scenario,difficulty:trialDifficulty,
                    population:rules.population,supplies:design.rules == nil ? [:]:rules.supplies,
                    hour:rules.hour,minute:rules.minute,researched:rules.researched,mode:rules.mode,changes:mod.changes)
        guard trial.active else {report=trial.notice;trialMessage=trial.notice;return}
        trial.paused=true
        trialLayout=design
        trialLayout.objects += extra.instances
        let terrain=trialGrid
        trial.terrain(center:terrain.center,zones:terrain.zones,markers:activePoints.filter{!extra.hidden.contains($0.id)},
                      moves:maps.now.moves,objects:trialLayout.objects)
        identifySites(terrain)
        var skipped=[String]()
        for object in trialLayout.objects where object.enabled && object.buildingID != nil {
            do { try registerTrial(object,existing:true) }
            catch { skipped.append(object.name+" · "+error.localizedDescription) }
        }
        refreshTrialBridges()
        trialMessage=skipped.joined(separator:" · ")
        painting=false
        outliner=false
        tool = .assets
        let timer=Timer(timeInterval:0.5,repeats:true) { [weak self] timer in
            guard let self else {timer.invalidate();return}
            if self.trial.active && !self.trial.paused { self.stepTrial(self.trial.speed) }
        }
        trialTimer=timer
        RunLoop.main.add(timer,forMode:.common)
    }
    func stepTrial(_ minutes:Int) {
        guard trial.active else {return}
        trial.advance(minutes)
        clearRetired()
        refreshTrialBridges()
    }
    func clearRetired() {
        trialBindings=trialBindings.filter{trial.units[$0.key] != nil}
        if let id=selected,trialBuildings.contains(id),trial.units[id]==nil {selected=nil}
    }
    func order(_ id:String,_ action:TestCity.Action) {
        guard trial.active,trial.units[id] != nil else {return}
        trialMessage=""
        if case .dismantle=action,let root=trialBindings[id],
           trialBindings.values.contains(where:{$0.hasPrefix(root+"/reload/")}) {
            trialMessage="Retira primero los puntos de carga asociados al muelle."
            return
        }
        trial.command(id,action)
        clearRetired()
        refreshTrialBridges()
    }
    func updatePrograms() {
        for o in trialObjects {
            if let type=o.previewType, trial.units[o.id] != nil {
                let program=extra.typeLogic?[type] ?? ""
                if trialPrograms[type] != program {trial.command(o.id,.logic(program))}
            }
        }
        trialPrograms=extra.typeLogic ?? [:]
    }
    func hasRoad(_ object:Placed,_ network:Polar)->Bool {
        guard let sector=object.polar else { return frontageContact(object,network) }
        return network.roads.contains{$0.touches(sector)}
    }
    func trialRoad(_ plan:StreetPlan) throws {
        try trialRoads([plan])
    }
    private func trialRoads(_ additions:[StreetPlan],reaching object:Placed?=nil) throws {
        guard trial.active,additions.allSatisfy(\.valid) else {throw Problem("El tramo queda fuera de la malla de calles.")}
        let plans=(trialLayout.streets ?? [])+additions
        let network=trialNetwork(plans)
        try network.validateStreets()
        if let object,!hasRoad(object,network) {throw Problem("La calle no toca el edificio.")}
        trialLayout.streets=plans
        for o in trialObjects where trial.units[o.id] != nil {
            if hasRoad(o,network) {trial.command(o.id,.street(true))}
        }
    }
    // Orden explícita de la ficha. Validar juntos la radial y el posible arco de acceso.
    func connectTrial(_ id:String) {
        guard trial.active,let object=trialObjects.first(where:{$0.id==id}),let sector=object.polar,
              let unit=trial.units[id],!unit.street else {return}
        let network=trialGrid
        let candidates=[sector.start,sector.start+sector.span].compactMap { edge -> StreetPlan? in
            let angle=degrees(edge)
            let origins=network.roads.filter{$0.connected && $0.outer<=sector.ring && $0.containsAngle(angle)}
            guard let from=origins.map(\.outer).max() else {return nil}
            return StreetPlan(inner:from,outer:sector.end,start:angle,span:0)
        }.sorted{$0.inner>$1.inner}
        for plan in candidates {
            do {
                try trialRoads([plan],reaching:object)
                trialMessage="Calle lateral de prueba · sin coste calculado"
                return
            } catch {trialMessage=error.localizedDescription}
        }
        let obstacles=network.occupied+network.objects.compactMap(\.polar)
        let edges=obstacles.filter{$0.ring<sector.ring}.flatMap{[$0.start,$0.start+$0.span]}
        let unique=Set<Double>(edges.map{degrees($0-sector.middle+180)-180})
        let turns=unique.filter{abs($0)>=1}.sorted { (a:Double,b:Double) -> Bool in
            if abs(a)==abs(b) {return a<b}
            return abs(a)<abs(b)
        }
        for delta in turns.prefix(24) {
            let angle=degrees(sector.middle+delta)
            let origins=network.roads.filter{$0.connected && $0.outer<sector.ring && $0.containsAngle(angle)}
            guard let from=origins.map(\.outer).max() else {continue}
            let spur=StreetPlan(inner:from,outer:sector.ring,start:angle,span:0)
            let arc=StreetPlan(inner:sector.ring,outer:sector.ring,start:degrees(sector.middle+min(delta,0)),span:abs(delta))
            if (try? trialRoads([spur,arc],reaching:object)) != nil {
                trialMessage="Calle y arco de prueba · sin coste calculado"
                return
            }
        }
        trialMessage="Traza un desvío desde Calles. "+(candidates.isEmpty ? "Sin enlace radial.":trialMessage)
    }
    func registerTrial(_ object:Placed,existing:Bool,binding:String?=nil) throws {
        guard let key=object.buildingID,let source=engine.buildings[key] else {throw Problem("Sin contrato de edificio.")}
        let type=extra.definitions.first{$0.id==object.previewType}
        guard object.previewType == nil || type?.base==key else {throw Problem("El tipo ya no tiene esa función.")}
        let inherited=NativeRoute.scenarios[rules.scenario]
        let scenario=type?.scenario ?? object.previewScenario ?? (source.variant(inherited) == nil ? nil:inherited)
        guard let variant=source.variant(scenario) else {throw Problem("La variante no existe.")}
        let logic=type.flatMap{extra.typeLogic?[$0.id]}
        var costs=type?.costs ?? variant.costs
        if type == nil {
            for field in costs.keys {
                if let change=mod.changes[key+".construction."+field] {costs[field]=change.after}
            }
        }
        if !existing && type?.menuEnabled==false {throw Problem("Entrada de construcción oculta por el tipo.")}
        let network=trialGrid
        let street=hasRoad(object,network)
        let access=type?.accessOverride ?? variant.access
        let needed=type?.requirementOverride.map{[$0]}
        var slot=binding
        if existing {
            let tags=TrialArea.required(OriginalRecord.identity(key,variant.scenario))
            slot=freeAreas(tags).first(where:{$0.distance(object.pos)<0.01 &&
                (!$0.snapRotation || abs(degrees($0.rotation-object.rotation+180)-180)<0.01)})?.id
        }
        try trial.place(id:object.id,key:key,variant:variant.scenario,costs:costs,street:street,existing:existing,
                        logic:logic,requirements:needed,access:access,position:object.pos,area:slot != nil,typeID:type?.id)
        trialBindings[object.id]=slot
        trialBuildings.insert(object.id)
        if let type {trialPrograms[type.id]=logic ?? ""}
    }
    func buildTrial(_ key:String,model:String,type:BuildingType?,scenario:String?,at point:[Double]?=nil) throws {
        guard trial.active,let source=engine.buildings[key],let item=items[key] else {throw Problem("Elige un edificio.")}
        let role=ObjectRole(kind:ObjectRole.homes.contains(key) ? .housing:.building,template:key)
        let bounds=binaries[model].map(AssetCodec.bounds) ??
            (source.models.first?.key==model ? engine.buildingBounds[key]:nil) ?? engine.footprints[model]
        guard let bounds else {throw Problem("Falta la huella del modelo.")}
        var o=Placed(asset:model,name:type?.title ?? item.name,pos:point ?? grid.point(grid.radius(grid.first),0),footprint:bounds,role:role)
        o.previewType=type?.id
        o.previewScenario=scenario
        if o.lot(grid.lots)==nil {
            // Cuando falta un donante de escena, estimar el sector con la caja del modelo original.
            let box=engine.buildingBounds[key] ?? source.models.first.flatMap{engine.footprints[$0.key]} ?? bounds
            let step=grid.net.step
            trialLots[key]=Lot(width:max(1,Int(ceil((box[2]-box[0])/step))),
                               depth:max(1,Int(ceil((box[3]-box[1])/step))),bearing:0,minimum:nil)
        }
        let inherited=scenario ?? NativeRoute.scenarios[rules.scenario]
        let tags=TrialArea.required(OriginalRecord.identity(key,source.variant(inherited)?.scenario ?? ""))
        var slot:String?
        if tags.isEmpty {
            o=try trialGrid.snap(o,turn:0,search:point==nil,preferRoad:point==nil)
        } else {
            slot=try bindTrial(&o,tags:tags,at:point)
        }
        guard extra.mask(at:o.pos) != false else {throw Problem("Zona excluida por el pincel.")}
        try registerTrial(o,existing:false,binding:slot)
        trialLayout.objects.append(o)
        trialChoice=""
        trialMessage=""
        showInstance(o)
    }
    func buildChoice(_ point:[Double]?=nil) {
        let type=extra.definitions.first{$0.id==trialChoice}
        let key=type?.base ?? trialChoice
        guard let source=engine.buildings[key],let model=source.models.first?.key else {trialMessage="Este tipo carece de modelo de construcción.";return}
        do {try buildTrial(key,model:type.flatMap{$0.asset.isEmpty ? nil:$0.asset} ?? model,type:type,scenario:type?.scenario,at:point)}
        catch {trialMessage=error.localizedDescription}
    }
}
