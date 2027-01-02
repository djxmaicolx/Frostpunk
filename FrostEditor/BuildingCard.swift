import SwiftUI
import SceneKit

enum LibraryBuildingAction { case inspect, edit, derive, place }

extension Studio {
    // A part may serve several buildings. Select by GUID and retain the complete template model.
    func buildingsForModel(_ model:String) -> [String] {
        engine.buildings.keys.filter { key in
            engine.buildings[key]?.models.contains(where:{$0.key==model}) == true
        }.sorted { lhs,rhs in
            let a=items[lhs]?.name ?? lhs, b=items[rhs]?.name ?? rhs
            return a == b ? lhs < rhs : a.localizedStandardCompare(b) == .orderedAscending
        }
    }
    func libraryBuildingKeys(_ row:ResourceIndex.Item)->[String] {
        if let model=row.buildingModelID {return buildingsForModel(model)}
        guard let member=row.entityMember else {return []}
        return engine.buildings.keys.filter {engine.buildings[$0]?.member==member}.sorted()
    }
    func useBuildingFromLibrary(_ key:String, action:LibraryBuildingAction, scenario:String? = nil) throws {
        guard let source=engine.buildings[key],let variant=source.variant(scenario),
              let model=source.models.first?.key,items[key] != nil else {
            throw Problem(EditorLanguage.shared.english ? "The selected building or variant is unavailable." : "El edificio o la variante elegida no está disponible.")
        }
        let base=variant.scenario.isEmpty ? nil : variant.scenario
        switch action {
        case .inspect:
            originalSheet=OriginalRequest(id:OriginalRecord.identity(key,variant.scenario))
        case .edit,.derive:
            selected=nil
            selectItem(key)
            originalScenario=variant.scenario
            if action == .derive {createType(scenario:base)}
        case .place:
            guard !trial.active,engine.assets[model] != nil else {
                throw Problem(EditorLanguage.shared.english ? "Finish the simulation and check the base model." : "Termina la simulación y comprueba el modelo base.")
            }
            try placeBuilding(key,model:model,scenario:base)
        }
    }

    var currentType:BuildingType? { extra.definitions.first { $0.id == typeSelection && $0.base == picked } }
    var cardObject:Placed? { currentType == nil && activeObject?.buildingID == picked ? activeObject : nil }
    var usesLocalMotion:Bool {
        extra.customGround != nil && active=="paso_del_acorazado" &&
        (design.objects+extra.instances).contains { $0.enabled && $0.asset != Landship.id && binaries[$0.asset] != nil }
    }
    var developmentNotice:String? {
        if usesLocalMotion {
            return "FrostCity/3 · El acorazado animado usa los recursos locales de Invernia. Solo para validar en MacCity/dev1. Conserva el .frostmod para editarlo. La escena suelta omite la lógica."
        }
        if extra.requiresDevelopmentProfile {
            return "Las fases y la lógica por tipo requieren MacTypes/dev1. Puedes validar y exportar el ZIP en el editor, pero no instalarlo en el juego."
        }
        return nil
    }
    var profileLabel:String {
        if usesLocalMotion { return "Mac · Frost162 · MacCity/dev1 · solo banco" }
        if extra.requiresDevelopmentProfile { return "Mac · Frost162 · Desarrollo dev1 · solo banco" }
        if extra.definitions.contains(where: { $0.base == "63fb8ae8eb540cbff341e6ec8bf6b404" }) { return "Monumento · solo Mac con Frost162" }
        if extra.systems != nil {return "FrostFramework 0.6 · macOS · sistemas experimentales"}
        if !extra.definitions.isEmpty { return "Mac + Frost162 / Windows 1.6.2 · FrostFramework 0.6 · experimental" }
        if let raw=extra.behaviors, let doc=try? JSONSerialization.jsonObject(with:Data(raw.utf8)) as? [String:Any], doc["building"] != nil {
            return "Mac · Frost162 · FrostFramework 0.6 · "+BuildingProfile.profile(doc)
        }
        return extra.behaviors == nil ? "FrostFramework ≥ 0.5" : "FrostFramework ≥ 0.6"
    }
    var changeSummary:String {
        var count = total + design.objects.count + extra.instances.count + maps.now.relocationCount + extra.assets.count + extra.definitions.count
        count += extra.systems?.count ?? 0
        count += extra.typeLogic?.count ?? 0
        count += extra.treeCount + extra.brushes.count + extra.rows.count
        count += [extra.behaviors,extra.menu,extra.land].compactMap{$0}.count
        if let d = maps.now.design, d.rules != nil || d.zones != nil || d.streets != nil || !d.anchors.isEmpty { count += 1 }
        if let c=extra.campaign {count += 1 + c.stories.count + c.chapters.count}
        if extra.customGround != nil { count += 1 }
        let types=extra.definitions.count
        let itemsLabel=authorText(count==1 ? "elemento":"elementos",count==1 ? "item":"items")
        let editsLabel=authorText(total==1 ? "cambio de catálogo":"cambios de catálogo",total==1 ? "catalog change":"catalog changes")
        let typesLabel=authorText(types==1 ? "tipo nuevo":"tipos nuevos",types==1 ? "new type":"new types")
        return "\(count) \(itemsLabel) · \(total) \(editsLabel) · \(types) \(typesLabel)"
    }
    func returnToBuilding() {
        if let key=activeObject?.previewType,let owner=extra.definitions.first(where:{$0.id==key}) {openType(owner);return}
        let type = currentType
        let key = type?.base ?? activeObject?.buildingID ?? picked
        selectItem(key)
        typeSelection = type?.id
        if let scenario=activeObject?.previewScenario {originalScenario=scenario}
    }
    func showInstance(_ o:Placed) {
        typeSelection = nil
        selected = o.id
        painting = false
        outliner = false
        tool = .assets
        section = .map
    }
    func openType(_ type:BuildingType) {
        selected = nil
        selectItem(type.base)
        typeSelection = type.id
        assetSelection = type.asset
    }
    func createEmitter(from object:Placed) {
        guard activeObject == object,
              let item=items[BuildingType.hub], allowed(object) else { return }
        var type=BuildingType(BuildingType.hub,item)
        var next=extra
        if let i=next.instances.firstIndex(where:{$0.id == object.id}) {
            type.asset=object.asset
            next.instances[i].enabled=false
        } else {
            var disabled=object
            disabled.enabled=false
            storeObject(disabled)
            guard activeObject == disabled else { return }
        }
        next.types=next.definitions+[type]
        extra=next
        openType(type)
    }
    func applyBase(_ key:String, scenario:String?, to type:inout BuildingType) {
        guard let item=items[key], let source=engine.buildings[key]?.variant(scenario) else { return }
        let previous=items[type.base].map { BuildingType(type.base,$0) }
        let defaults=BuildingType(key,item)
        if type.title == previous?.title { type.title=defaults.title }
        let former = engine.buildings[type.base]?.variant(type.scenario)?.description
        if type.description == previous?.description || type.description == former {
            type.description=defaults.description.isEmpty ? source.description : defaults.description
        }
        type.costs=source.costs
        type.base=key
        type.scenario=scenario
        type.categoryOverride=nil
        type.accessOverride=nil
        type.menuEnabled=nil
        type.requirementOverride=nil
    }
    func changeBase(_ key:String, scenario:String? = nil) {
        guard var type=currentType, let i=extra.definitions.firstIndex(where:{$0.id==type.id}) else { return }
        applyBase(key,scenario:scenario,to:&type)
        extra.types?[i]=type
        openType(type)
    }
    func createBuilding() {
        let draft=BuildingType()
        extra.types=extra.definitions+[draft]
        openType(draft)
    }
    func createType(scenario:String? = nil) {
        guard engine.buildings[picked]?.variant(scenario) != nil, let item = items[picked] else { return }
        var type = BuildingType(picked,item)
        applyBase(picked,scenario:scenario,to:&type)
        if let asset = cardObject?.asset, binaries[asset] != nil { type.asset = asset }
        extra.types = extra.definitions + [type]
        openType(type)
    }
    func placeBuilding(_ key:String, model:String, type:BuildingType?=nil, scenario:String?=nil) throws {
        if trial.active {try buildTrial(key,model:model,type:type,scenario:scenario);return}
        let point = grid.point(19,0)
        let footprint = binaries[model].map { AssetCodec.bounds($0) } ?? engine.footprints[model] ?? [-2,-2,2,2]
        let role = ObjectRole(kind:ObjectRole.homes.contains(key) ? .housing : .building,template:key)
        var object = Placed(asset:model,name:items[key]!.name,pos:point,footprint:footprint,role:role)
        object.previewType=type?.id
        object.previewScenario=scenario
        if let type,!type.title.isEmpty { object.name=type.title }
        if object.lot(grid.lots) != nil { object = try grid.snap(object,turn:0,search:true) }
        storeObject(object,copy:true)
        if allObjects.contains(object) { showInstance(object) }
    }
}

// La geometría del catálogo permanece en la caché. La vista usa sus índices
// y materiales directamente, sin convertir un modelo del juego en activo del mod.
struct OriginalViewport:NSViewRepresentable {
    let scene:SCNScene
    func makeNSView(context:Context) -> ModelViewport {
        let v=ModelViewport(frame:.zero)
        v.scene=scene
        v.autoenablesDefaultLighting=true
        v.allowsCameraControl=true
        v.pointOfView=scene.rootNode.childNodes.first{$0.camera != nil}
        v.defaultCameraController.target=scene.rootNode.boundingSphere.center
        return v
    }
    func updateNSView(_ view:ModelViewport,context:Context) {}
}
struct OriginalPreview: View {
    var throughPart:Int?=nil
    private func reveal(_ scene:SCNScene,_ last:Int?) {
        for (i,node) in scene.rootNode.childNodes.filter({$0.geometry != nil}).enumerated() {
            node.isHidden=last.map{i>$0} ?? false
        }
    }
    @State private var failure:String?
    let model:MapAsset
    let folder:URL
    @State private var scene:SCNScene?
    var body: some View {
        Group {
            if let scene { OriginalViewport(scene:scene).onChange(of:throughPart,initial:true){_,value in reveal(scene,value)} }
            else if let failure { Text(tr(failure)).foregroundStyle(amber) }
            else { ProgressView(tr("Cargando modelo…")) }
        }.task(id:model.id) {
            let item = model, root = folder
            do {
                let loaded = try await Task.detached(priority:.utility) { try Self.load(item,root) }.value
                if !Task.isCancelled { scene = loaded }
            } catch {
                if !Task.isCancelled { failure = "Modelo no disponible · "+error.localizedDescription }
            }
        }
    }
    nonisolated static func load(_ model:MapAsset,_ root:URL) throws -> SCNScene {
        let scene = SCNScene()
        scene.background.contents = NSColor(calibratedWhite:0.09,alpha:1)
        let directory = model.directory+"/"
        let atlas = model.external == true ? nil : try MetalAtlas.read(root)
        for part in model.parts {
            let mesh:MetalAtlas.Mesh
            if let data = atlas?.meshes[part.key] { mesh = data }
            else { mesh = try .readModel(Data(contentsOf:root.appendingPathComponent(directory+part.key+".json"))) }
            let p = mesh.v.withUnsafeBytes { Array($0.bindMemory(to:Int16.self)) }
            let n = mesh.normals.withUnsafeBytes { Array($0.bindMemory(to:Int8.self)) }
            let uv = mesh.uv.withUnsafeBytes { Array($0.bindMemory(to:Float16.self)) }
            guard p.count == n.count, p.count%3 == 0, uv.count == p.count/3*2 else { throw Problem("Modelo incompleto") }
            var vertices=[SCNVector3](), normals=[SCNVector3](), coords=[CGPoint]()
            for i in 0..<p.count/3 {
                let j=i*3
                let v=mesh.o + SIMD3<Float>(SIMD3(p[j],p[j+1],p[j+2]))*mesh.u
                vertices.append(SCNVector3(v.x,v.y,v.z))
                normals.append(SCNVector3(Float(n[j])/127,Float(n[j+1])/127,Float(n[j+2])/127))
                coords.append(CGPoint(x:Double(uv[i*2]),y:Double(uv[i*2+1])))
            }
            var elements=[SCNGeometryElement](), materials=[SCNMaterial]()
            for slice in mesh.parts {
                let range = (2*slice.first)..<(2*(slice.first+slice.count))
                guard range.lowerBound>=0,range.upperBound<=mesh.f.count else { throw Problem("Índices incompletos") }
                elements.append(SCNGeometryElement(data:mesh.f.subdata(in:range),primitiveType:.triangles,primitiveCount:slice.count/3,bytesPerIndex:2))
                let mat=SCNMaterial()
                mat.isDoubleSided=true
                if let key=slice.texture,let bytes=atlas?.textures[key] ?? (try? Data(contentsOf:root.appendingPathComponent(directory+key+".image"))) {
                    mat.diffuse.contents=NSImage(data:bytes)
                    mat.diffuse.wrapS = .repeat
                    mat.diffuse.wrapT = .repeat
                }
                materials.append(mat)
            }
            let geometry=SCNGeometry(sources:[.init(vertices:vertices),.init(normals:normals),.init(textureCoordinates:coords)],elements:elements)
            geometry.materials=materials
            let node=SCNNode(geometry:geometry)
            let m=part.matrix.map(Float.init)
            if m.count==12 {
                node.simdTransform=simd_float4x4(columns:(SIMD4(m[0],m[1],m[2],0),SIMD4(m[3],m[4],m[5],0),SIMD4(m[6],m[7],m[8],0),SIMD4(m[9],m[10],m[11],1)))
            }
            scene.rootNode.addChildNode(node)
        }
        let (lo,hi)=scene.rootNode.boundingBox
        let span=max(hi.x-lo.x,hi.y-lo.y,hi.z-lo.z)
        let center=SCNVector3((hi.x+lo.x)/2,(hi.y+lo.y)/2,(hi.z+lo.z)/2)
        let camera=SCNNode()
        camera.camera=SCNCamera()
        camera.camera?.automaticallyAdjustsZRange=true
        camera.position=SCNVector3(center.x+span,center.y+span*0.7,center.z+span*1.35)
        camera.look(at:center)
        scene.rootNode.addChildNode(camera)
        return scene
    }
}

struct BuildingCard: View {
    @ObservedObject var s:Studio
    var item:Item { s.items[s.picked]! }
    private var en:Bool {EditorLanguage.shared.english}
    @State private var framing=0
    @State private var materials=false
    var source:BuildingSource { s.engine.buildings[s.picked]! }
    var variant:BuildingVariant {
        source.variant(type == nil ? s.originalScenario : type?.scenario) ?? source.variants[0]
    }
    var model:String? { source.models.first?.key }
    var original:MapAsset {
        MapAsset(id:source.member,name:item.name,group:item.category,icon:"building.2",kind:"city",
                 parts:source.models,source:source.template,
                 external:source.member == "faefc19a" || source.models.allSatisfy{s.engine.assets[$0.key]?.external == true})
    }
    var instance:Placed? { s.cardObject }
    var type:BuildingType? { s.currentType }
    var asset:String { type.flatMap{$0.asset.isEmpty ? nil : $0.asset} ?? instance?.asset ?? (s.picked.isEmpty ? "" : model ?? "") }
    var heading:String { type?.title ?? instance?.name ?? item.name }
    func binding<T>(_ t:BuildingType,_ path:WritableKeyPath<BuildingType,T>) -> Binding<T> {
        Binding(get:{ (s.extra.definitions.first{$0.id==t.id} ?? t)[keyPath:path] },set:{ value in
            if let i=s.extra.definitions.firstIndex(where:{$0.id==t.id}) { s.extra.types?[i][keyPath:path]=value }
        })
    }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            if let t=type, t.base.isEmpty {
                Text(tr("Crear edificio")).font(.custom("Georgia",size:27))
                identity(t)
                HStack(alignment:.top,spacing:22) {
                    viewer.frame(width:280)
                    VStack(alignment:.leading,spacing:10) {
                        Text(tr("El modelo define el aspecto. Busca un edificio que haga lo que necesitas y sigue sus conexiones antes de elegirlo.")).fixedSize(horizontal:false,vertical:true)
                        Text(tr("Al aplicar el comportamiento, el editor enlaza las reglas y la ficha. Después puedes ajustar la construcción o añadir lógica propia.")).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
                    }
                }.padding(14).card()
                behavior
            } else {
            buildingActions
            if s.picked == BuildingType.hub && type == nil {
                Text(tr("La instancia en mapa es solo de diseño. Para exportar un emisor construible, crea un tipo nuevo.")).foregroundStyle(amber)
            }
            if let t=type { identity(t) }
            else if let o=instance {
                Text(tr("Instancia · \(o.name) · \(s.city.name(s.mode)) · \(o.id.prefix(8))")).bold()
                if !o.enabled { Text(tr("Desactivada · fuera del ZIP")).foregroundStyle(dim) }
                else if o.role == nil && !s.engine.exportableAssets.contains(o.asset) && s.engine.assets[o.asset] != nil {
                    Text(tr("Solo en el diseño. Asigna una función compatible para exportar.")).foregroundStyle(amber)
                } else {
                    Text(tr(o.polar == nil ? "Sin sector ajustado." : s.grid.warnings(o).first ?? "Sector ajustado · verifica el acceso por calle")).foregroundStyle(amber)
                }
                Text(tr("El nombre de instancia identifica el ejemplar en el proyecto. El juego conserva la ficha de "+item.name+".")).font(.caption).foregroundStyle(dim)
                HStack {
                    Button(tr("Editar posición y función en el mapa")) { s.showInstance(o) }
                    ErasePlacedButton(s:s,id:o.id,name:o.name)
                }
                if let issue=s.placedRemovalIssue(o.id) { Text(issue).foregroundStyle(treeGold) }
            } else {
                Text(en ? "Edits here affect the original. Create a separate building to keep both in the construction menu." : "Los cambios aquí afectan al original. Crea un edificio independiente para conservar ambos en el menú de construcción.").foregroundStyle(dim).help(s.picked)
            }
            if source.variants.count > 1 {
                Picker(tr("Variante de escenario"),selection:Binding(get:{variant.scenario},set:{ value in
                    if type == nil { s.originalScenario=value }
                    else { s.changeBase(s.picked,scenario:value.isEmpty ? nil : value) }
                })) {
                    ForEach(source.variants,id:\.scenario) { Text(tr($0.label)).tag($0.scenario) }
                }
            }
            ViewThatFits(in:.horizontal) {
                HStack(alignment:.top,spacing:14) {
                    viewer.frame(width:215)
                    settings.frame(minWidth:440)
                }
                VStack(spacing:12) {viewer;settings}
            }
            if type != nil {
                Text(tr("Las instancias de ensayo permanecen en el proyecto. El ZIP registra el tipo construible.")).font(.caption).foregroundStyle(dim)
            }
            s.player(s.picked,variant.scenario,type,instance)
                .id(s.picked+variant.scenario).frame(maxWidth:.infinity)
            inherited
            if type == nil {
                ForEach(s.allObjects.filter{$0.buildingID==s.picked}) { o in
                    Button(tr("Mapa · \(o.name) · \(o.id.prefix(8))" + (o.enabled ? "" : " · inactiva"))) { s.showInstance(o) }
                }
            }
            behavior
            }
        }.fixedSize(horizontal:false,vertical:true)
    }
    private var settings:some View {
        VStack(alignment:.leading,spacing:10) {
            if type == nil && instance == nil && variant.scenario.isEmpty {
                CatalogFields(s:s,target:s.picked,item:item)
            }
            construction
            if type == nil && instance == nil && !variant.scenario.isEmpty {
                CatalogFields(s:s,target:s.picked,item:item)
            }
        }
    }
    private var buildingActions:some View {
        HStack(spacing:10) {
            if type == nil {
                Button(en ? "Create a separate building" : "Crear edificio independiente") {
                    s.createType(scenario:variant.scenario.isEmpty ? nil : variant.scenario)
                }.buttonStyle(GameButton(primary:true))
            }
            if type != nil || instance != nil {
                Button(en ? "Back to original":"Volver al original") {
                    s.typeSelection=nil; s.removedType=nil; s.selected=nil
                }
            }
            Button(s.trial.active ? tr("Construir en la prueba") : (en ? "Place on map":"Colocar en el mapa")) {
                do {try s.placeBuilding(s.picked,model:asset,type:type,scenario:variant.scenario.isEmpty ? nil : variant.scenario)}
                catch {inform(error)}
            }.disabled(s.engine.assets[asset] == nil && s.binaries[asset] == nil)
            Spacer()
            Button(tr("Validar mod")) {s.cook(.check)}.disabled(s.busy)
        }
    }
    var viewer:some View {
        VStack(spacing:8) {
            Group {
                if let a=s.extra.assets.first(where:{$0.id==asset}),let bytes=s.binaries[asset] {
                    MeshInspector(bytes:bytes,asset:a,files:s.binaries,box:false).id(a.previewKey)
                } else if s.picked.isEmpty {
                    Label(tr("Sin modelo"),systemImage:"cube").foregroundStyle(dim)
                } else if let a=instance == nil ? original : s.engine.assets[asset] {
                    OriginalPreview(model:a,folder:s.engine.folder).id(s.picked+asset)
                } else { Text(tr("Modelo ausente")).foregroundStyle(amber) }
            }.frame(height:202).id(framing).background(ink).clipped()
            HStack {
                Text(tr("Rueda · zoom\nArrastrar · girar")).font(.caption).foregroundStyle(dim)
                Spacer()
                Button(tr("Reencuadrar")) { framing += 1 }
            }
            if let t=type {
                Picker(tr("Modelo"),selection:binding(t,\.asset)) {
                    Text(tr(t.base.isEmpty ? "Sin modelo" : "Original · "+item.name)).tag("")
                    ForEach(s.extra.assets.filter{!$0.png}) { a in Text(tr(a.name)).tag(a.id) }
                }.labelsHidden().frame(maxWidth:.infinity)
                Button(tr("Importar y asignar modelo…")) { s.importAsset(forType:t.id) }.disabled(s.busy)
                if let a=s.extra.assets.first(where:{$0.id==t.asset}) {
                    Picker(tr("Albedo"),selection:Binding(get:{a.albedo},set:{ value in
                        if let i=s.extra.assets.firstIndex(where:{$0.id==a.id}) { s.extra.assets[i].albedo=value }
                    })) {
                        Text(tr("Sin PNG")).tag("")
                        ForEach(s.extra.assets.filter(\.png)) { Text($0.name).tag($0.id) }
                    }
                    Button(tr("Asignar PNG…")) { s.importAsset(forType:t.id,albedoOf:a.id) }.disabled(s.busy)
                    Button(tr("Texturas PBR…")) { materials=true }
                        .popover(isPresented:$materials) {
                            VStack(alignment:.leading,spacing:10) {
                                Text(tr(a.name)).bold()
                                MaterialControls(s:s,mesh:a.id,owner:t.id)
                            }.frame(width:420).padding(14)
                        }
                    Button(tr("Materiales y nieve")) {
                        s.assetSelection=a.id; s.workshopTab=2; s.section = .workshop
                    }
                }
            } else {
                Text(tr(source.template+" · "+asset)).font(.caption).textSelection(.enabled)
            }
        }
    }
    var categories:[String] {
        Set(s.engine.buildings.keys.compactMap{s.items[$0]?.category}).subtracting(["Recetas",""]).sorted()
    }
    func functionName(_ key:String)->String {
        guard let choice=s.items[key] else {return key}
        let repeated=s.engine.buildings.keys.contains { $0 != key && s.items[$0]?.name==choice.name }
        return repeated ? choice.name+" · "+String(key.prefix(8)):choice.name
    }
    func identity(_ t:BuildingType) -> some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Button(tr(t.base.isEmpty ? "Elegir comportamiento…":"Cambiar comportamiento…")) {
                    let id=OriginalRecord.identity(t.base,t.scenario ?? "")
                    s.originalSheet=OriginalRequest(id:id,recipient:.type(t.id))
                }.disabled(s.busy)
                if !t.base.isEmpty {Text(tr(functionName(t.base))).lineLimit(2)}
                Spacer()
                Button { s.openTypeBlocks(t) } label: { Label(tr("Programar con bloques"),systemImage:"puzzlepiece.extension.fill") }
                    .buttonStyle(.borderedProminent).tint(.orange)
                EraseTypeButton(s:s,type:t)
            }
            if let issue=s.typeRemovalIssue(t.id) {
                Text(issue).font(.callout).foregroundStyle(treeGold)
            }
            DisclosureGroup(tr("Identificadores")) {
                Text(tr("Tipo propio · "+t.id)).textSelection(.enabled)
                if !t.base.isEmpty {Text(tr("Función · "+t.base)).textSelection(.enabled)}
            }
            HStack {
                Text(tr("Nombre")).frame(width:84,alignment:.leading)
                TextField(tr("Nombre"),text:binding(t,\.title))
            }
            HStack(alignment:.top) {
                Text(tr("Descripción")).frame(width:84,alignment:.leading)
                TextField(tr("Descripción"),text:binding(t,\.description),axis:.vertical).lineLimit(2...5)
            }
            if t.title.unicodeScalars.count > 64 || t.description.unicodeScalars.count > 160 {
                Text(tr("Antes de exportar, acorta los campos que superen el límite. Nombre \(t.title.unicodeScalars.count)/64 · Descripción \(t.description.unicodeScalars.count)/160")).foregroundStyle(amber)
            }
            if !t.base.isEmpty {
                Text(tr(t.costs["hours"] == 0 ? "Fase del generador · duración y conversión heredadas. Solo se valida en el banco dev1." :
                    "Registro experimental · "+s.profileLabel))
                    .foregroundStyle(t.costs["hours"] == 0 ? amber : ice).font(.callout)
            }
        }.textFieldStyle(.roundedBorder)
    }
    var construction:some View {
        VStack(alignment:.leading,spacing:9) {
            Text(tr("CONSTRUCCIÓN · "+(type?.categoryOverride ?? item.category).uppercased())).captionStyle()
            Text(tr(type?.accessOverride ?? variant.access))
            if let step=s.engine.generatorSteps[s.picked] {
                Text(tr(step.scenario+" · "+number(step.hours)+" h base por pieza · "+String(step.count)+" por paso"))
                Text(tr("Paso "+step.step+" · Al completar "+step.finished))
                    .font(.caption).textSelection(.enabled).foregroundStyle(dim)
                if step.last != String(repeating:"0",count:32) {
                    Text(tr("Última pieza · "+step.last)).font(.caption).textSelection(.enabled)
                }
            }
            ForEach(variant.requirements.indices,id:\.self) { Text(tr(variant.requirements[$0])) }
            if !source.locked.isEmpty {
                Text(tr("Bloqueos de grupo · "+source.locked.joined(separator:", "))).foregroundStyle(dim)
            }
            if let t=type {
                Text(t.menuEnabled == false ? (en ? "Hidden from the construction menu" : "Oculto en el menú de construcción") : (en ? "Own entry in the construction menu" : "Entrada propia en el menú de construcción")).font(.callout).foregroundStyle(ice)
                ForEach(variant.costs.keys.sorted(),id:\.self) { key in
                    let base=variant.costs[key]!
                    HStack {
                        Text(tr(resources[key] ?? key)); Spacer()
                        if key=="hours" && base==0 { Text(tr("Heredado de la fase")) }
                        else {
                            Text(tr("Original · "+number(base))).foregroundStyle(dim)
                            TextField(tr(key),value:Binding(get:{t.costs[key] ?? base},set:{
                                binding(t,\.costs[key]).wrappedValue=$0
                            }),format:.number).frame(width:86).textFieldStyle(.roundedBorder)
                                .accessibilityLabel(tr(resources[key] ?? key))
                            Button {binding(t,\.costs[key]).wrappedValue=base} label:{Image(systemName:"arrow.counterclockwise")}
                                .disabled((t.costs[key] ?? base)==base)
                                .accessibilityLabel(tr("Restaurar")+" · "+tr(resources[key] ?? key)).help(tr("Restaurar"))
                        }
                    }
                }
                DisclosureGroup(tr("Reglas de construcción")) {
                    VStack(alignment:.leading,spacing:8) {
                        Text(tr("La investigación adicional se suma a las condiciones originales. La categoría determina la pestaña del menú.")).foregroundStyle(dim)
                        Picker(tr("Categoría"),selection:Binding(get:{t.categoryOverride ?? item.category},set:{
                            binding(t,\.categoryOverride).wrappedValue = $0 == item.category ? nil : $0
                        })) { ForEach(categories,id:\.self) { Text(tr($0)).tag($0) } }
                        Toggle(tr("Entrada en construcción"),isOn:Binding(get:{t.menuEnabled ?? true},set:{
                            binding(t,\.menuEnabled).wrappedValue=$0 ? nil : false
                        }))
                        Picker(tr("Acceso"),selection:Binding(get:{t.accessOverride ?? ""},set:{
                            binding(t,\.accessOverride).wrappedValue=$0.isEmpty ? nil : $0
                        })) {
                            Text(tr("Heredado · "+variant.access)).tag("")
                            if variant.access=="Conexión a calle" { Text(tr("Sin calle")).tag("Sin calle") }
                            if let a=t.accessOverride, a != "Sin calle" || variant.access != "Conexión a calle" { Text(tr(a+" · revisar")).tag(a) }
                        }
                        Picker(tr("Investigación adicional"),selection:Binding(get:{t.requirementOverride ?? ""},set:{
                            binding(t,\.requirementOverride).wrappedValue=$0.isEmpty ? nil : $0
                        })) {
                            Text(tr("Ninguna")).tag("")
                            ForEach(s.engine.technologies.keys.sorted{ s.engine.technologies[$0]! < s.engine.technologies[$1]! },id:\.self) { id in
                                Text(tr(s.engine.technologies[id]!+" · "+id.prefix(6))).tag(id)
                            }
                        }
                    }.padding(.top,6)
                }
            } else if !variant.scenario.isEmpty || item.fields.isEmpty {
                Text(tr(variant.costs.keys.sorted().map{(resources[$0] ?? $0)+" "+number(variant.costs[$0]!)}.joined(separator:" · ")))
                Text(tr(item.fields.isEmpty ? "Frost162 · original de solo lectura" : "Los campos del catálogo inferior editan la plantilla base.")).foregroundStyle(amber)
            }
        }.padding(12).card()
    }
    static let activityRules:[String:[String:[[String]]]] = {
        guard let data=try? Data(contentsOf:EditorRuntime.cache.appendingPathComponent("BuildingLogic.json")) else { return [:] }
        return (try? JSONDecoder().decode([String:[String:[[String]]]].self,from:data)) ?? [:]
    }()
    var inherited:some View {
        VStack(alignment:.leading,spacing:8) {
            let graph=OriginalRecord.identity(s.picked,variant.scenario)
            OriginalGraph(root:graph,engine:s.engine).id(graph)
            DisclosureGroup(tr("Propiedades originales y componentes")) {
                VStack(alignment:.leading,spacing:6) {
                    Text(tr(source.entry+" · "+source.template+" · "+source.member)).font(.callout)
                    ForEach(item.fields.indices,id:\.self) { i in
                        let field=item.fields[i]
                        if field.group != "construction" {
                            Text(tr((groups[field.group] ?? field.group)+" · "+field.title+" "+number(field.base)))
                        }
                    }
                    ForEach(variant.facts.indices,id:\.self) { Text(tr(variant.facts[$0])) }
                    if !variant.changes.isEmpty { Text(tr("Sustituciones de "+variant.label+" · "+variant.changes.joined(separator:", "))).foregroundStyle(amber) }
                    Text(tr(source.components.joined(separator:" · ")))
                    Text(tr("Conjuntos referenciados · "+source.sets.joined(separator:", ")))
                    Text(tr(source.selector == -2 ? "Sin Selection directo · ruta por componentes · "+source.panel :
                        "Selection · "+source.group+" · selector "+String(source.selector)))
                    Text(tr("Plantilla · "+s.picked))
                    Text(tr("Pestañas de la receta · "+source.tabs.joined(separator:", ")))
                }.textSelection(.enabled).padding(.top,6)
            }
        }
    }
    @ViewBuilder var behavior:some View {
        let targets=BuildingProfile.destinations(s.city.id,s.allObjects)
        let key=type?.id ?? targets.first(where:{$0.value.id==instance?.id})?.key ?? s.picked
        if let raw=s.extra.typeLogic?[key] ?? s.extra.behaviors,let doc=try? JSONSerialization.jsonObject(with:Data(raw.utf8)) as? [String:Any] {
            let linked = (doc["template"] as? String)==key || (doc["templates"] as? [String] ?? []).contains(key)
            if linked, let panel=doc["panel"] as? [String:Any] {
                let sheet=doc["sheet"] as? String ?? (doc["building"] as? [String:Any])?["sheet"] as? String
                Text(tr((panel["title"] as? String ?? "Componente") + " · " + (sheet ?? "Panel de comportamiento"))).bold()
                let values=doc["defaults"] as? [String:Any] ?? [:]
                ForEach(panel["lines"] as? [String] ?? [],id:\.self) { line in
                    Text(tr(values.reduce(line){$0.replacingOccurrences(of:"{"+$1.key+"}",with:String(describing:$1.value))}))
                }
                ForEach(panel["buttons"] as? [[String:String]] ?? [],id:\.self) { b in Text(tr((b["label"] ?? "")+" → "+(b["event"] ?? ""))) }
            } else { Text(tr("El componente actual tiene otro destino.")).foregroundStyle(dim) }
            let warning=BuildingProfile.capabilityWarning(raw)
            if !warning.isEmpty { Text(tr(warning)).foregroundStyle(amber) }
        }
        Button(tr("Editor avanzado de comportamiento…")) { s.beginLogic() }
            .help(tr("Grafo del mod, Lua, variables, panel y simulación · "+key))
    }
}
