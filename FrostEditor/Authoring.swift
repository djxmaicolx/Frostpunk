import SwiftUI

func authorText(_ es:String, _ en:String) -> String { EditorLanguage.shared.english ? en : es }

extension SectionID {
    var isTool:Bool { ![Self.create,.review,.library,.workshop].contains(self) }
    var toolLabel:String {
        self == .guide ? authorText("Campañas","Campaigns") : tr(rawValue)
    }
}

extension Studio {
    var projectLabel:String { extra.name.isEmpty ? active : extra.name }
    func openTool(_ tool:SectionID) {
        if tool == .editor && activeObject?.buildingID != nil {returnToBuilding()}
        else if tool == .blocks {programSelection()}
        else { section = tool }
    }
    func firstGuide() {
        guide = guides.firstIndex{$0.title=="Crear tu primer mod"} ?? 0
        search = ""
        libraryStart = "@help"
        section = .library
    }
    static func folderID(_ title:String) -> String {
        let letters=title.folding(options:[.diacriticInsensitive,.caseInsensitive],locale:Locale(identifier:"en_US_POSIX"))
        let words=letters.split { !$0.isASCII || !($0.isLetter || $0.isNumber) }
        let joined=words.joined(separator:"_")
        if joined.isEmpty { return "" }
        return String((joined.first?.isLetter == true ? joined : "mod_"+joined).prefix(64))
    }
    @discardableResult
    func newMod(_ title:String, id:String, version:String, dependencies:String) throws -> Bool {
        let clean=title.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !clean.isEmpty,clean.count<=96 else { throw Problem(authorText("Usa un título de 1 a 96 caracteres.","Use a title of 1 to 96 characters.")) }
        let session=mapSession
        try configure("Nuevo proyecto",id,version,dependencies)
        guard session != mapSession else { return false }
        extra.name=clean
        lastTool=nil
        section = .create
        return true
    }
}

struct NewModForm:View {
    @ObservedObject var s:Studio
    @Environment(\.dismiss) var dismiss
    @State private var title=""
    @State private var folder=""
    @State private var version="1.0.0"
    @State private var dependencies=""
    @State private var problem=""
    @State private var advanced=false
    private var automatic:String { Studio.folderID(title) }
    private var identifier:String { folder.isEmpty ? automatic : folder }
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            Text(tr("Nuevo proyecto")).font(.custom("Georgia",size:26))
            Text(authorText("Dale un nombre a tu mod","Name your mod")).font(.headline)
            TextField(authorText("Casas del norte","Northern homes"),text:$title)
                .textFieldStyle(.roundedBorder)
            Label((identifier.isEmpty ? "mi_mod" : identifier)+".frostmod",systemImage:"folder").foregroundStyle(ice).lineLimit(1)
            DisclosureGroup(authorText("Carpeta, versión y dependencias","Folder, version and dependencies"),isExpanded:$advanced) {
                Grid(alignment:.leading,horizontalSpacing:12,verticalSpacing:9) {
                    GridRow { Text(tr("Nombre de la carpeta")); TextField(automatic,text:$folder) }
                    GridRow { Text(tr("Versión")); TextField("1.0.0",text:$version) }
                    GridRow { Text(tr("Dependencias opcionales")); TextField("madera@1.0.0",text:$dependencies) }
                }.textFieldStyle(.roundedBorder).padding(.top,10)
            }
            if !problem.isEmpty { Text(tr(problem)).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true) }
            HStack {
                Spacer()
                Button(tr("Cancelar")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(authorText("Crear proyecto","Create project")) {
                    do {
                        if try s.newMod(title,id:identifier,version:version,dependencies:dependencies) {dismiss()}
                    } catch { problem=error.localizedDescription;advanced=true }
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(26).frame(width:480).background(GameSurface(texture:"ice",strength:0.45))
    }
}

struct NavBar:View {
    @ObservedObject var s:Studio
    @State private var hover:SectionID?
    private func tab(_ item:SectionID,_ label:String)->some View {
        let active = item == s.section || (item == .create && s.section.isTool)
        let hot = item == hover
        return Button { s.section = item } label:{
            HStack(spacing:8) {
                GameIcon(name:item.icon,size:18)
                Text(label.uppercased()).font(.custom(treeFont,size:15)).tracking(0.5).lineLimit(1)
            }.padding(.horizontal,13).frame(height:38)
                .foregroundStyle(active ? treeGold : hot ? .white : treeSilver)
                .background(active ? treeGold.opacity(0.10) : hot ? ice.opacity(0.08):treeBlack.opacity(0.45))
                .border(active ? treeGold : treeSilver.opacity(0.3))
                .overlay(alignment:.top) {
                    Rectangle().fill(active ? treeGold:treeBlack).frame(width:7,height:7).border(active ? treeGold:treeSilver)
                        .rotationEffect(.degrees(45)).offset(y:-4).allowsHitTesting(false)
                }.contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { inside in
            if inside { hover=item } else if hover==item { hover=nil }
        }
            .accessibilityAddTraits(active ? .isSelected:[])
    }
    var body:some View {
        HStack(spacing:12) {
            Button { s.section = .workshop } label:{
                HStack(spacing:10){
                    LibraryImage(root:s.library.folder.deletingLastPathComponent(),path:"Recursos/Frostpunk.png",size:112).frame(width:39,height:39)
                    VStack(alignment:.leading,spacing:2) {
                        Text("FROSTEDITOR").font(.custom(treeFont,size:16)).tracking(1.7)
                        Text(s.projectLabel + (s.dirty ? " •" : "")).lineLimit(1).truncationMode(.middle).foregroundStyle(treeSilver).font(.caption)
                    }
                }
            }.frame(maxWidth:198,alignment:.leading).buttonStyle(.plain).help(s.projectLabel)
            Spacer(minLength:0)
            HStack(spacing:4) {
                tab(.workshop,authorText("Mis proyectos","Projects"))
                tab(.library,tr("Biblioteca"))
                tab(.create,tr("Crear"))
                tab(.review,tr("Probar y exportar"))
            }.fixedSize()
            Spacer(minLength:0)
            HStack(spacing:10) {
                Menu {
                    Button(authorText("Plantillas universales…","Universal templates…")) {s.templateSheet=true}
                        .keyboardShortcut("t",modifiers:[.command,.shift])
                    Divider()
                    if let back=s.lastTool,back != s.section {
                        Button(authorText("Volver a ","Back to ")+back.toolLabel) {s.section=back}
                        Divider()
                    }
                    ForEach(SectionID.allCases.filter(\.isTool),id:\.self) { item in
                        Button { s.openTool(item) } label: { Label(item.toolLabel,systemImage:item.icon) }
                    }
                    Divider()
                    Button(authorText("Guía del primer mod","First mod guide")) { s.firstGuide() }
                    Button(tr("Nuevo proyecto…")){s.newProjectSheet=true}
                } label: {
                    Text(s.section.isTool ? s.section.toolLabel : authorText("Herramientas","Tools")).lineLimit(1)
                }.frame(width:124)
                Button {s.originalSheet=s.currentOriginal ?? OriginalRequest(id:"")} label:{
                    Image(systemName:"point.3.connected.trianglepath.dotted").frame(width:22,height:32)
                }.buttonStyle(.plain).keyboardShortcut("i",modifiers:[.command,.shift])
                    .accessibilityLabel(tr("Comportamiento original")).help(tr("Comportamiento original e inventario · ⇧⌘I"))
                EditorLanguageSwitch()
            }.foregroundStyle(ice).frame(width:198,alignment:.trailing)
        }.padding(.horizontal,16).frame(height:66).background(GameSurface(texture:"ice",strength:0.67))
    }
}

struct ProjectLaunchpad:View {
    @ObservedObject var s:Studio
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text(authorText("Continuar creando","Continue creating")).font(.custom("Georgia",size:20))
                Spacer()
                if let back=s.lastTool {Button(back.toolLabel){s.section=back}.buttonStyle(GameButton())}
                Button(authorText("Elegir tarea","Choose a task")){s.section = .create}.buttonStyle(GameButton(primary:true))
            }
            if !s.shelf.isEmpty {
                DisclosureGroup(authorText("Mis proyectos","My projects")+" · \(s.shelf.count)") {
                    ForEach(s.shelf) { entry in
                        Button {do {try s.loadWorkspace(entry.url)} catch {inform(error)}} label:{
                            HStack {
                                GameIcon(name:entry.hasMap ? "map":"shippingbox")
                                Text(entry.name).lineLimit(1)
                                Spacer()
                                Text(entry.url.lastPathComponent).foregroundStyle(dim).lineLimit(1)
                            }.contentShape(Rectangle()).padding(5)
                        }.buttonStyle(.plain)
                    }
                }
            }
            if let error=s.shelfError {Text(tr(error)).foregroundStyle(amber)}
            if s.extra.pendingBlocks > 0 {
                Button(tr("Sin aplicar · \(s.extra.pendingBlocks)")){s.section = .review}
            }
        }.padding(14).card()
    }
}
