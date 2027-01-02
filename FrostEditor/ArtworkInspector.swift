import AppKit
import SwiftUI
import UniformTypeIdentifiers

private actor ArtworkQueue {
    static let shared=ArtworkQueue()
    func thumbnail(_ scene:LibraryScene,_ art:LibraryCompositions,_ root:URL)throws->CGImage? {
        try Task.checkCancellation()
        return try ArtworkCanvas(scene,art,root,preview:true).render(width:480)
    }
}

struct ArtworkThumbnail:View {
    let scene:LibraryScene,art:LibraryCompositions,root:URL
    @State private var image:CGImage?
    @State private var failed=false
    var body:some View {
        Color.black.overlay {
            if let image {Image(decorative:image,scale:1).resizable().scaledToFit()}
            else if failed {Image(systemName:"photo.badge.exclamationmark").foregroundStyle(amber)}
        }.allowsHitTesting(false).task(id:scene.path){
            image=nil;failed=false
            do {
                let result=try await ArtworkQueue.shared.thumbnail(scene,art,root)
                if !Task.isCancelled {image=result}
            } catch {if !Task.isCancelled {failed=true}}
        }
    }
}

extension ArtworkCanvas {
    func binding(_ i:Int)->String {scene.id+":"+String(i)+":"+scene.layers[i].id}
    mutating func replace(_ i:Int,_ data:Data)throws {
        try AssetCodec.validate(LocalAsset(name:binding(i)+".png",png:true),data)
        guard let source=CGImageSourceCreateWithData(data as CFData,nil),
              let image=CGImageSourceCreateImageAtIndex(source,0,nil) else {throw Problem("PNG")}
        edits[i].png=data
        edits[i].replacement=image
        edits[i].visible=true
    }
    mutating func restore(_ assets:[LocalAsset],_ binaries:[String:Data])throws {
        for i in edits.indices {
            if let saved=assets.first(where:{$0.illustration==binding(i)}),let data=binaries[saved.id] {
                try replace(i,data)
            }
        }
    }
}

extension Studio {
    func applyArtwork(_ canvas:ArtworkCanvas,_ i:Int)throws {
        guard !busy,!trial.active,canvas.edits.indices.contains(i) else {throw Problem("Proyecto no disponible.")}
        let key=canvas.binding(i)
        let current=extra.assets.first(where:{$0.illustration==key}).flatMap{binaries[$0.id]}
        guard current != canvas.edits[i].png else {return}
        var assets=extra.assets
        for index in assets.indices where assets[index].illustration==key {assets[index].illustration=nil}
        if let data=canvas.edits[i].png {
            let name=canvas.scene.id+"-"+String(i+1)+"-"+canvas.scene.layers[i].id+".png"
            if let index=assets.firstIndex(where:{$0.illustration==nil && $0.name==name && $0.png && binaries[$0.id]==data}) {
                assets[index].illustration=key
                extra.assets=assets
                return
            }
            guard binaries.values.reduce(data.count,{$0+$1.count})<=134_217_728 else {throw Problem("Máximo de 128 MB por proyecto.")}
            let asset=LocalAsset(name:name,png:true,illustration:key)
            try AssetCodec.validate(asset,data)
            binaries[asset.id]=data
            assets.append(asset)
            assetSelection=asset.id
        }
        extra.assets=assets
    }
}

struct ArtworkInspector:View {
    @ObservedObject var s:Studio
    let root:URL,art:LibraryCompositions,row:ResourceIndex.Item,ids:[String],en:Bool
    @State private var choice:String?
    @State private var loaded:ArtworkCanvas?
    @State private var failed=false
    private var current:String {choice ?? ids[0]}
    var body:some View {
        VStack(spacing:8) {
            if let scene=art.scenes[current] {
                HStack {
                    if ids.count>1 {
                        Picker(en ? "Composition":"Composición",selection:Binding(get:{current},set:{choice=$0})){
                            ForEach(ids,id:\.self) {id in Text(art.scenes[id]?.label(en) ?? id).tag(id)}
                        }.frame(maxWidth:510)
                    } else {
                        Text(scene.label(en)).font(.custom("Baskerville",size:23)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    Spacer()
                    Text(scene.id).font(.system(.caption,design:.monospaced)).textSelection(.enabled).foregroundStyle(ice)
                    Label(String(scene.layers.count)+(scene.composite ? (en ? " layers":" capas"):(en ? " layer":" capa")),
                          systemImage:"square.stack.3d.up").foregroundStyle(amber)
                }.frame(height:30)
                if let loaded,loaded.scene.id==current {
                    ArtworkPanel(s:s,root:root,en:en,canvas:loaded,selected:scene.layers.firstIndex(where:{$0.id==row.id}) ?? 0)
                        .id(current)
                } else {
                    Spacer()
                    if failed {
                        Text(en ? "The original textures could not be verified. Check the library files." : "No se pudieron comprobar las texturas originales. Revisa los archivos de la biblioteca.")
                    } else {ProgressView(en ? "Reading original layers…":"Leyendo las capas originales…")}
                    Spacer()
                }
            }
        }.padding(.horizontal,16).padding(.vertical,10).task(id:current){
            loaded=nil;failed=false
            guard let scene=art.scenes[current] else {return}
            let assets=s.extra.assets,files=s.binaries
            let job=Task.detached(priority:.userInitiated){[root,art] in
                var canvas=try ArtworkCanvas(scene,art,root)
                try canvas.restore(assets,files)
                return canvas
            }
            do {
                let result=try await withTaskCancellationHandler(operation:{try await job.value},onCancel:{job.cancel()})
                if !Task.isCancelled {loaded=result}
            } catch {if !Task.isCancelled {failed=true}}
        }
    }
}

private struct ArtworkPanel:View {
    @ObservedObject var s:Studio
    let root:URL,en:Bool
    @State var canvas:ArtworkCanvas
    @State var selected:Int
    @State private var solo=false
    @State private var revision=0
    @State private var preview:CGImage?
    @State private var message=""
    private var scene:LibraryScene {canvas.scene}
    private var plane:LibraryScene.Plane {scene.layers[selected]}
    private var edit:ArtworkEdit {canvas.edits[selected]}
    private var texture:ResourceIndex.Item? {canvas.textures[plane.id]?.row}
    private var saved:Data? {
        guard let asset=s.extra.assets.first(where:{$0.illustration==canvas.binding(selected)}) else {return nil}
        return s.binaries[asset.id]
    }
    private func refresh(){solo=false;revision+=1;message=""}
    private func save(_ image:CGImage?,_ name:String){
        guard let image else {return}
        let panel=NSSavePanel()
        panel.allowedContentTypes=[.png]
        panel.nameFieldStringValue=name+".png"
        guard panel.runModal() == .OK,let url=panel.url else {return}
        do {
            let folder=url.deletingLastPathComponent().resolvingSymlinksInPath().path+"/"
            guard !folder.hasPrefix(root.resolvingSymlinksInPath().path+"/Recursos/") else {
                throw Problem(en ? "Choose a location outside the library.":"Elige un destino fuera de la biblioteca.")
            }
            try ArtworkCanvas.png(image).write(to:url,options:.atomic)
            message=(en ? "Saved · ":"Guardado · ")+url.lastPathComponent
        } catch {message=error.localizedDescription}
    }
    private func replace() {
        let picker=NSOpenPanel()
        picker.allowedContentTypes=[.png]
        picker.message=en ? "Layer PNG, up to 4096 × 4096 and 16 MiB.":"PNG de capa de hasta 4096 × 4096 y 16 MiB."
        guard picker.runModal() == .OK,let file=picker.url else {return}
        do {
            guard let size=try file.resourceValues(forKeys:[.fileSizeKey]).fileSize,size<=16_777_216 else {throw Problem("PNG")}
            try canvas.replace(selected,Data(contentsOf:file))
            refresh()
        } catch {message=en ? "Invalid PNG. Maximum 4096 × 4096 and 16 MiB.":"PNG no válido. Máximo de 4096 × 4096 y 16 MiB."}
    }
    private func apply(){
        do {
            try s.applyArtwork(canvas,selected)
            message=en ? "Applied. Save the project to keep this choice.":"Aplicado. Guarda el proyecto para conservar el cambio."
        } catch {message=tr(error.localizedDescription)}
    }
    private var picture:some View {
        Color.black.overlay {
            if let image=solo ? canvas.piece(selected):preview {
                Image(decorative:image,scale:1).resizable().scaledToFit()
                    .overlay {
                        if !solo {
                            GeometryReader {view in
                                Color.clear.contentShape(Rectangle()).onTapGesture {point in
                                    let at=CGPoint(x:2048*point.x/view.size.width,y:1024*point.y/view.size.height)
                                    if let i=canvas.hit(at) {selected=i}
                                }
                            }
                        }
                    }
            } else {ProgressView()}
        }.aspectRatio(2,contentMode:.fit)
            .task(id:revision){
                let snapshot=canvas
                let job=Task.detached(priority:.userInitiated){snapshot.render(width:1152)}
                let result=await withTaskCancellationHandler(operation:{await job.value},onCancel:{job.cancel()})
                if !Task.isCancelled {preview=result}
            }
    }
    private var stage:some View {
        VStack(alignment:.leading,spacing:9) {
            picture
            HStack {
                Button(en ? "Show all":"Ver conjunto"){
                    for i in canvas.edits.indices {canvas.edits[i].visible=true}
                    refresh()
                }
                Button(solo ? (en ? "Back to scene":"Volver al montaje"):(en ? "Isolate layer":"Aislar capa")) {solo.toggle()}
                Spacer()
                Button(en ? "Save composition PNG…":"Guardar montaje PNG…"){
                    save(canvas.render(),scene.id+"-montage")
                }
            }
            Text(en ? "Click a visible part to select its layer. Static framing is approximate. Camera motion, lighting and effects may differ in the game." :
                "Pulsa en la imagen para seleccionar una capa. Encuadre estático aproximado. La cámara, la iluminación y los efectos pueden variar en el juego.")
                .font(.caption).foregroundStyle(ice)
            Text(en ? "Only applied PNG replacements are saved in the project. Visibility and adjustments are for preview and PNG export. This does not replace game textures in the mod ZIP." :
                "El proyecto conserva los PNG aplicados. La visibilidad y los ajustes solo afectan a la vista y al PNG exportado. El ZIP del mod no sustituye las texturas del juego.")
                .font(.caption).foregroundStyle(ice)
            if !message.isEmpty {Text(message).font(.caption).foregroundStyle(amber).lineLimit(2)}
            Spacer(minLength:0)
        }
    }
    private func row(_ i:Int)->some View {
        HStack(spacing:6){
            Button {
                canvas.edits[i].visible.toggle()
                refresh()
            } label:{
                Image(systemName:canvas.edits[i].visible ? "eye":"eye.slash").frame(width:22,height:32)
            }.buttonStyle(.plain)
                .accessibilityLabel((canvas.edits[i].visible ? (en ? "Hide ":"Ocultar "):(en ? "Show ":"Mostrar "))+scene.planeName(i,en))
            Button {selected=i} label:{
                HStack(spacing:8){
                    Color.black.overlay {
                        if let image=canvas.piece(i) {Image(decorative:image,scale:1).resizable().scaledToFit()}
                    }.frame(width:52,height:32)
                    Text(String(i+1)+" · "+scene.planeName(i,en)).lineLimit(1)
                    Spacer(minLength:0)
                    if canvas.edits[i].png != nil {Image(systemName:"pencil")}
                    if selected==i {Image(systemName:"checkmark")}
                }.padding(.horizontal,6).padding(.vertical,3).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(selected==i ? .isSelected:[])
        }.padding(.horizontal,4).foregroundStyle(selected==i ? amber:ice)
            .background(selected==i ? amber.opacity(0.12):.clear)
            .overlay(Rectangle().stroke(selected==i ? amber:.clear).allowsHitTesting(false))
    }
    private var layers:some View {
        ScrollViewReader {reader in
            ScrollView {
                LazyVStack(spacing:1) {ForEach(scene.layers.indices,id:\.self) {i in row(i).id(i)}}.padding(1)
            }.frame(height:166).background(ink.opacity(0.68))
                .onChange(of:selected,initial:true){_,i in reader.scrollTo(i);message=""}
        }
    }
    private func adjustment(_ key:WritableKeyPath<ArtworkEdit,Double>,_ label:String,_ range:ClosedRange<Double>)->some View {
        HStack{
            Text(label).frame(width:85,alignment:.leading)
            Slider(value:Binding(get:{edit[keyPath:key]},set:{canvas.edits[selected][keyPath:key]=$0;refresh()}),in:range,step:0.01)
            Text(String(Int((edit[keyPath:key]*100).rounded()))+" %").monospacedDigit().frame(width:50,alignment:.trailing)
        }.font(.caption)
    }
    private var controls:some View {
        let r=plane.frames[edit.frame]
        return ScrollView {
            VStack(alignment:.leading,spacing:6) {
                Text(scene.planeName(selected,en)+" · "+plane.id).font(.headline).textSelection(.enabled)
                Text("\(r[2]) × \(r[3]) px · (\(r[0]), \(r[1])) · "+plane.name).font(.caption.monospaced()).textSelection(.enabled)
                if let texture {
                    Text(texture.name).font(.caption).foregroundStyle(ice).textSelection(.enabled)
                }
                if plane.frames.count>1 && edit.replacement==nil {
                    Picker(en ? "Frame":"Fotograma",selection:Binding(get:{edit.frame},set:{canvas.edits[selected].frame=$0;refresh()})){
                        ForEach(plane.frames.indices,id:\.self){i in Text(String(i+1)).tag(i)}
                    }
                }
                HStack{
                    Button(en ? "Save layer PNG…":"Guardar capa PNG…") {
                        save(canvas.piece(selected),scene.id+"-"+String(selected+1)+"-"+plane.id)
                    }
                    Button(en ? "Replace PNG…":"Sustituir PNG…"){replace()}
                }
                HStack{
                    Button(en ? "Reset layer":"Restaurar capa"){
                        canvas.edits[selected]=ArtworkEdit(opacity:plane.opacity ?? 1)
                        refresh()
                    }
                    if edit.png != saved {
                        Button(edit.png==nil ? (en ? "Unlink PNG":"Desvincular PNG"):(en ? "Apply to project":"Aplicar al proyecto")){apply()}
                            .disabled(s.busy || s.trial.active).tint(amber)
                    } else if saved != nil {
                        Label(en ? "In project":"En el proyecto",systemImage:"checkmark").foregroundStyle(amber)
                    }
                }
                if edit.png != saved {
                    Text(en ? "Unapplied changes are discarded when you leave this composition." : "Al cambiar de composición o cerrar la ficha se descartan los cambios sin aplicar.").font(.caption).foregroundStyle(amber)
                }
                if let texture,let url=ResourceIndex.file(root,texture.path) {
                    Button(en ? "Show source in Finder":"Ver origen en Finder"){NSWorkspace.shared.activateFileViewerSelecting([url])}
                }
                Divider()
                adjustment(\.opacity,en ? "Opacity":"Opacidad",0...1)
                adjustment(\.scale,en ? "Scale":"Escala",0.05...3)
                adjustment(\.x,"Horizontal",-1...1)
                adjustment(\.y,"Vertical",-1...1)
                Button(en ? "Reset preview":"Restablecer vista"){
                    for i in canvas.edits.indices {
                        let old=canvas.edits[i]
                        canvas.edits[i]=ArtworkEdit(opacity:scene.layers[i].opacity ?? 1,replacement:old.replacement,png:old.png)
                    }
                    refresh()
                }
            }.frame(maxWidth:.infinity,alignment:.leading).padding(.trailing,10)
        }
    }
    var body:some View {
        HStack(alignment:.top,spacing:14) {
            stage
            Divider()
            VStack(alignment:.leading,spacing:10) {layers;controls}.frame(width:342)
        }
    }
}
