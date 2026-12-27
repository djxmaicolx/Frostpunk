import SceneKit
import SwiftUI
import UniformTypeIdentifiers

enum TextureChannel { case albedo, properties, normal, packed }

extension LocalAsset {
  var previewKey:String {
    [id,albedo,pbr,normal ?? "",String(packedPBR == true),String(invertY == true),
     String(snow?.depth ?? 0),String(snow?.slope ?? 0)].joined(separator:"/")
  }
}

extension Studio {
  func importAsset(forType target:String? = nil, albedoOf mesh:String? = nil,channel:TextureChannel = .albedo) {
    let panel = NSOpenPanel()
    let extensions = mesh != nil ? ["png"] : ["obj", "fbx", "gltf", "glb"] + (target == nil ? ["png"] : [])
    panel.allowedContentTypes = extensions.compactMap {
      UTType(filenameExtension: $0)
    }
    panel.message = "Mallas estáticas de hasta 100 000 triángulos o PNG de hasta 4096 × 4096."
    guard panel.runModal() == .OK, let url = panel.url else { return }
    importFile(url,forType:target,albedoOf:mesh,channel:channel)
  }
  func importFile(_ url:URL,forType target:String? = nil,albedoOf mesh:String? = nil,channel:TextureChannel = .albedo) {
    guard !busy else { return }
    let asset = LocalAsset(
      name: url.lastPathComponent, png: url.pathExtension.lowercased() == "png")
    let folder = engine.folder
    let session = mapSession
    busy = true
    report = "Importando " + asset.name
    DispatchQueue.global(qos: .userInitiated).async {
      let result = Result { () throws -> Data in
        guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
          size <= (asset.png ? 16_777_216 : 134_217_728)
        else { throw Problem("El archivo supera el límite de importación.") }
        let data: Data
        if asset.png {
          data = try Data(contentsOf: url)
          if channel != .albedo { _ = try MaterialMap(png:data,packed:channel == .packed) }
        } else {
          let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
          try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: false)
          defer { try? FileManager.default.removeItem(at: tmp) }
          let dest = tmp.appendingPathComponent("mesh")
          _ = try editorTool(folder, ["convert", url.path, dest.path])
          data = try Data(contentsOf: dest)
        }
        try AssetCodec.validate(asset, data)
        return data
      }
      DispatchQueue.main.async {
        self.busy = false
        guard session == self.mapSession else { return }
        do {
          let data = try result.get()
          guard self.binaries.values.reduce(data.count, { $0 + $1.count }) <= 134_217_728
          else { throw Problem("Máximo de 128 MB por proyecto.") }
          var next=self.extra
          if let target {
            guard let index=next.definitions.firstIndex(where:{$0.id==target}) else {
              throw Problem("Se retiró el edificio durante la importación.")
            }
            if let mesh {
              guard asset.png, next.definitions[index].asset==mesh,
                    let i=next.assets.firstIndex(where:{$0.id==mesh && !$0.png}) else {
                throw Problem("La malla de destino ha cambiado.")
              }
              if channel != .albedo && (next.assets[i].packedPBR == true) != (channel == .packed) {
                throw Problem("El formato del material de destino ha cambiado.")
              }
              switch channel {
              case .albedo: next.assets[i].albedo=asset.id
              case .properties,.packed: next.assets[i].pbr=asset.id
              case .normal: next.assets[i].normal=asset.id
              }
            } else {
              guard !asset.png else { throw Problem("Selecciona una malla.") }
              next.types?[index].asset=asset.id
            }
          }
          next.assets.append(asset)
          self.binaries[asset.id] = data
          self.extra = next
          if target == nil || self.currentType?.id == target { self.assetSelection = mesh ?? asset.id }
          self.report = "Importado · " + asset.name + " · Pendiente de validar"
        } catch { self.report = error.localizedDescription }
      }
    }
  }
}

// El visor consume la rueda solo cuando AppKit le entrega el evento.
final class ModelViewport: SCNView {
  private var wheelMonitor: Any?
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    if let wheelMonitor { NSEvent.removeMonitor(wheelMonitor); self.wheelMonitor=nil }
    guard window != nil else { return }
    // El ScrollView de SwiftUI puede interceptar la rueda antes del primer respondedor.
    wheelMonitor=NSEvent.addLocalMonitorForEvents(matching:.scrollWheel) { [weak self] event in
      guard let self, let window=self.window, event.window === window,
            let host=window.contentView,
            let hit=host.hitTest(host.convert(event.locationInWindow,from:nil)),
            hit === self || hit.isDescendant(of:self) else { return event }
      self.scrollWheel(with:event)
      return nil
    }
  }
  deinit {
    if let wheelMonitor { NSEvent.removeMonitor(wheelMonitor) }
  }
  func zoom(_ delta:CGFloat) {
    guard let lens=pointOfView?.camera else { return }
    lens.fieldOfView = min(105,max(8,lens.fieldOfView * exp(-delta * 0.015)))
    needsDisplay=true
  }
  override func scrollWheel(with event:NSEvent) {
    zoom(event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 7))
  }
  override func magnify(with event:NSEvent) { zoom(event.magnification * 60) }
}
struct MeshInspector: NSViewRepresentable {
  let bytes: Data, asset: LocalAsset, files: [String: Data], box: Bool
  func makeNSView(context: Context) -> SCNView {
    let v = ModelViewport(
      frame: .zero,
      options: [SCNView.Option.preferredRenderingAPI.rawValue: SCNRenderingAPI.metal.rawValue])
    v.allowsCameraControl = true
    v.autoenablesDefaultLighting = true
    v.backgroundColor = .clear
    let scene = SCNScene()
    func makeGeometry(_ bytes: Data) -> SCNGeometry {
      let count = bytes.count / 32
      func source(_ kind: SCNGeometrySource.Semantic, _ offset: Int, _ n: Int) -> SCNGeometrySource {
        SCNGeometrySource(
          data: bytes, semantic: kind, vectorCount: count, usesFloatComponents: true,
          componentsPerVector: n, bytesPerComponent: 4, dataOffset: offset, dataStride: 32)
      }
      return SCNGeometry(
        sources: [source(.vertex, 0, 3), source(.normal, 12, 3), source(.texcoord, 24, 2)],
        elements: [SCNGeometryElement(indices: Array(0..<Int32(count)), primitiveType: .triangles)])
    }
    let geometry = makeGeometry(bytes)
    let node = SCNNode(geometry: geometry)
    let material = SCNMaterial()
    material.lightingModel = .physicallyBased
    material.isDoubleSided = true
    if let albedo = files[asset.albedo] { material.diffuse.contents = NSImage(data: albedo) }
    do {
      if let settings = asset.snow {
        let cap = try SnowCover.make(bytes,settings)
        let surface = makeGeometry(cap.mesh)
        let white = SCNMaterial()
        white.isDoubleSided = true
        white.lightingModel = .physicallyBased
        white.diffuse.contents = NSColor(srgbRed:CGFloat(cap.color >> 11)/31,
          green:CGFloat((cap.color >> 5) & 63)/63,blue:CGFloat(cap.color & 31)/31,alpha:1)
        white.roughness.contents = CGFloat(cap.normal >> 11)/31
        white.metalness.contents = 0
        surface.materials = [white]
        node.addChildNode(SCNNode(geometry:surface))
      }
      if let map = try MaterialMap.make(asset,files), let gpu = v.device {
        let channels = try map.texture(gpu)
        material.roughness.contents = channels
        material.roughness.textureComponents = .red
        material.metalness.contents = channels
        material.metalness.textureComponents = .blue
        material.normal.contents = try map.texture(gpu,inspectorNormals:true)
      }
    } catch {
      let label = NSTextField(wrappingLabelWithString:error.localizedDescription)
      label.textColor = .systemOrange
      label.frame = NSRect(x:8,y:8,width:350,height:52)
      v.addSubview(label)
    }
    geometry.materials = [material]
    scene.rootNode.addChildNode(node)
    let (lo, hi) = node.boundingBox
    let center = SCNVector3((hi.x + lo.x) / 2, (hi.y + lo.y) / 2, (hi.z + lo.z) / 2)
    let span = max(0.01, hi.x - lo.x, hi.y - lo.y, hi.z - lo.z)
    if box {
      let outline = SCNBox(
        width: hi.x - lo.x, height: hi.y - lo.y, length: hi.z - lo.z, chamferRadius: 0)
      outline.firstMaterial?.fillMode = .lines
      outline.firstMaterial?.lightingModel = .constant
      outline.firstMaterial?.diffuse.contents = NSColor.systemOrange
      let frame = SCNNode(geometry: outline)
      frame.position = center
      scene.rootNode.addChildNode(frame)
    }
    let eye = SCNNode()
    eye.camera = SCNCamera()
    eye.camera?.automaticallyAdjustsZRange = true
    eye.position = SCNVector3(center.x + span, center.y + span, center.z + span * 1.6)
    eye.look(at: center)
    scene.rootNode.addChildNode(eye)
    v.scene = scene
    v.pointOfView = eye
    v.defaultCameraController.target = center
    return v
  }
  func updateNSView(_ v: SCNView, context: Context) {}
}

struct MaterialControls:View {
  @ObservedObject var s:Studio
  let mesh:String
  let owner:String?
  func edit(_ change:(inout LocalAsset)->Void) {
    guard let i=s.extra.assets.firstIndex(where:{$0.id==mesh && !$0.png}) else {return}
    change(&s.extra.assets[i])
  }
  func channel(_ label:String,_ value:String,_ target:TextureChannel) -> some View {
    HStack {
      Picker(tr(label),selection:Binding(get:{value},set:{ key in
        edit { asset in
          if target == .normal { asset.normal=key.isEmpty ? nil:key }
          else { asset.pbr=key }
        }
      })) {
        Text(tr("Sin textura")).tag("")
        ForEach(s.extra.assets.filter(\.png)) { Text($0.name).tag($0.id) }
      }
      if let owner {
        Button(tr("Importar…")) { s.importAsset(forType:owner,albedoOf:mesh,channel:target) }
          .disabled(s.busy).help(tr("Importar y asignar "+label))
      }
    }
  }
  var body:some View {
    if let a=s.extra.assets.first(where:{$0.id==mesh && !$0.png}) {
      Picker(tr("Material"),selection:Binding(get:{a.packedPBR == true},set:{ packed in
        edit { asset in
          guard (asset.packedPBR == true) != packed else {return}
          asset.packedPBR=packed
          asset.pbr=""
          asset.normal=nil
          asset.invertY=nil
        }
      })) {
        Text(tr("Mapas separados")).tag(false)
        Text(tr("_NOR de Liquid")).tag(true)
      }.pickerStyle(.segmented)
      if a.packedPBR == true {
        channel("_NOR",a.pbr,.packed)
        Text(tr("R rugosidad · G normal Y · B metal · A normal X")).font(.caption).foregroundStyle(dim)
      } else {
        channel("PBR · G rugosidad, B metal",a.pbr,.properties)
        channel("Normales RGB",a.normal ?? "",.normal)
        if !(a.normal ?? "").isEmpty {
          Toggle(tr("Invertir Y · mapa DirectX"),isOn:Binding(get:{a.invertY == true},
            set:{ value in edit { $0.invertY=value } }))
        }
      }
      Text(tr("PNG de datos de 8 bits por canal")).font(.caption).foregroundStyle(dim)
      if s.extra.definitions.filter({$0.asset==mesh}).count>1 {
        Text(tr("Los tipos que usan este modelo comparten su material.")).font(.caption).foregroundStyle(amber)
      }
    }
  }
}

struct ImportPane: View {
  @ObservedObject var s: Studio
  var selected:String { s.assetSelection }
  @State var box = true
  private func changeSnow(_ id:String,_ edit:(inout SnowSettings?)->Void) {
    if let index=s.extra.assets.firstIndex(where:{$0.id==id}) { edit(&s.extra.assets[index].snow) }
  }
  private func controls(_ a:LocalAsset,_ bytes:Data) -> some View {
    VStack(spacing:10) {
      if a.png, let image = NSImage(data: bytes) {
        Image(nsImage: image).resizable().scaledToFit().frame(maxHeight:320)
      } else if !a.png {
        MeshInspector(
          bytes: bytes, asset: a, files: s.binaries, box: box
        )
        .id(a.previewKey+String(box)).frame(height:220).card()
        HStack {
          Text(bytes.count==96 ? authorText("1 triángulo","1 triangle") : tr("\(bytes.count/96) triángulos"))
          Toggle(tr("Caja de límites"), isOn: $box)
        }
        texture("Albedo", a, \.albedo)
        Button(tr("Crear edificio con este modelo…")) {
          s.originalSheet=OriginalRequest(id:"",recipient:.model(a.id))
        }.disabled(s.busy)
        ForEach(s.extra.definitions.filter { $0.asset == a.id }) { type in
          Button { s.openTypeBlocks(type) } label: { Label(tr("Programar " + type.blockName),systemImage:"puzzlepiece.extension") }
        }
        MaterialControls(s:s,mesh:a.id,owner:nil)
        Toggle(tr("Cubierta automática de nieve"), isOn:Binding(
          get:{ a.snow != nil },set:{ flag in changeSnow(a.id) { $0 = flag ? SnowSettings() : nil } }))
          .disabled(bytes.count > 9_600_000)
        if let snow = a.snow {
          HStack {
            Stepper(tr("Espesor \(snow.depth) ‰"),value:Binding(get:{ snow.depth },
              set:{ depth in changeSnow(a.id) { $0?.depth = depth } }),in:1...15)
            Stepper(tr("Pendiente máxima \(snow.slope)°"),value:Binding(get:{ snow.slope },
              set:{ slope in changeSnow(a.id) { $0?.slope = slope } }),in:15...65)
          }
          Text(tr("Espesor relativo al lado mayor en planta. Nieve fija para todas las instancias y estaciones."))
            .font(.caption).foregroundStyle(dim)
        }
        if let type=s.currentType {
          Button(tr("Usar en " + type.title)) {
            if let index=s.extra.definitions.firstIndex(where:{$0.id==type.id}) {
              s.extra.types?[index].asset=a.id
              s.returnToBuilding()
            }
          }
        }
        Menu(tr("Instancias · " + String(s.extra.instances.filter{$0.asset==a.id}.count))) {
          ForEach(s.extra.instances.filter{$0.asset==a.id}) { o in
            Button(tr(o.name+" · "+o.id.prefix(8))) { s.showInstance(o) }
          }
        }
        Button(tr("Ir a Objetos para colocar")) {
          s.section = .map
          s.tool = .assets
          s.selected = nil
          s.outliner = false
          s.painting = false
          s.objectQuery = a.name
        }
      }
    }.padding(.horizontal,4)
  }
  func texture(_ label: String, _ asset: LocalAsset, _ key: WritableKeyPath<LocalAsset, String>) -> some View {
    Picker(
      tr(label),
      selection: Binding(
        get: { asset[keyPath:key] }, set: { value in
          if let index=s.extra.assets.firstIndex(where:{$0.id==asset.id}) { s.extra.assets[index][keyPath:key]=value }
        })
    ) {
      Text(tr("Sin textura")).tag("")
      ForEach(s.extra.assets.filter { $0.png }) { a in Text(tr(a.name)).tag(a.id) }
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Button(tr("‹ Ficha de edificio")) { s.returnToBuilding() }
        Text(tr("Inspector de activos")).font(.title.bold())
        Spacer()
        Button(tr("Deshacer")) { s.undo() }.disabled(s.scenePast.isEmpty)
        Button(tr("Rehacer")) { s.undo(true) }.disabled(s.sceneFuture.isEmpty)
        Button(tr("Importar…")) { s.importAsset() }.disabled(s.busy)
      }
      Text(authorText("Importa OBJ, FBX, glTF o GLB con Blender local. Asigna la textura PNG por separado.",
                      "Import OBJ, FBX, glTF or GLB with local Blender. Assign the PNG texture separately.")).foregroundStyle(dim)
      HStack {
        ScrollView {
          ForEach(s.extra.assets) { a in
            HStack(spacing:4) {
              Entry(title:s.assetLabel(a),icon:a.png ? "photo":"cube",active:a.id==selected,verbatim:true) {
                s.assetSelection = a.id
              }
              EraseAssetButton(s:s,asset:a,compact:true)
            }
          }
        }.frame(width: 210)
        Divider()
        if let i = s.extra.assets.firstIndex(where: { $0.id == selected }),
          let bytes = s.binaries[selected]
        {
          let a = s.extra.assets[i]
          VStack {
            HStack {
              Text(s.assetLabel(a)).bold().lineLimit(1).truncationMode(.middle)
              Spacer()
              EraseAssetButton(s:s,asset:a)
            }
            if let issue=s.assetRemovalIssue(a.id) { Text(issue).font(.callout).foregroundStyle(treeGold) }
            ScrollView {
              controls(a,bytes)
            }.id(a.id)
          }.frame(maxWidth: .infinity)
        } else {
          Text(tr(s.currentType.map { "Importa un modelo o selecciona uno y pulsa «Usar en " + $0.title + "»." } ?? "El modelo original se consulta en la ficha. Para sustituirlo en un tipo nuevo, créalo y asígnale aquí una malla importada.")).foregroundStyle(dim)
        }
      }
    }
  }
}
