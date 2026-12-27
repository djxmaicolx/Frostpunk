import SwiftUI

// Connections group related resources without imposing unlock conditions.
private struct ResourceBranch {
    enum Emblem {
        case building(Int,Int)
        case artwork(String)
    }
    let type:String, emblem:Emblem, cover:String, es:String, en:String
    init(_ type:String,_ emblem:Emblem,_ cover:String,_ es:String,_ en:String) {
        self.type=type;self.emblem=emblem;self.cover=cover;self.es=es;self.en=en
    }
    static let all:[Self]=[
        .init("Modelos",.building(2,2),"5f67c000","Explora las estructuras de la ciudad, desde el núcleo del generador hasta las viviendas y los talleres.","Explore the city's structures, from the generator core to homes and workshops."),
        .init("Mapas",.artwork("d414d4e4"),"34853e3d","Recorre los escenarios de Tierrahelada y consulta el relieve y la geometría de cada asentamiento.","Explore the Frostland scenarios and inspect the terrain and geometry of each settlement."),
        .init("Imágenes",.artwork("63a04fdc"),"272c9697","Descubre las ilustraciones de la ciudad, los dilemas y las decisiones que marcan cada historia.","Discover illustrations of the city, its dilemmas and the choices that shape each story."),
        .init("Audio",.building(8,6),"110a58ea","Escucha las máquinas, las señales de aviso y los sonidos ambientales de la ciudad.","Listen to machinery, warning signals and the ambient sounds of the city."),
        .init("Miniaturas",.building(4,0),"f55b20b6","Identifica edificios y objetos por las vistas previas de sus modelos en el editor.","Identify buildings and objects from the editor's model previews."),
        .init("Materiales",.building(0,0),"251f9d26","Consulta las superficies del terreno, las imágenes del visor y sus descriptores.","Inspect terrain surfaces, viewer images and their descriptors."),
        .init("Interfaz",.artwork("6d69b672"),"527a5ffd","Examina los paneles, menús, tipografías y elementos del árbol de tecnologías.","Examine panels, menus, fonts and technology tree elements."),
        .init("Animaciones",.artwork("0aee2cfa"),"af54bae3","Localiza los movimientos de los habitantes, las máquinas y los autómatas.","Find movements for citizens, machines and automatons."),
        .init("Plantillas",.artwork("8f6f70e8"),"985b4d1a","Consulta las definiciones de entidades, actividades y marcadores del juego.","Review definitions of game entities, activities and markers."),
        .init("Configuración",.building(5,1),"9e8254b4","Encuentra los archivos que definen el funcionamiento de los sistemas y del motor.","Find the files that control game systems and engine settings."),
        .init("Textos",.artwork("f5b5c682"),"090ecd5b","Revisa las tablas de idiomas y los archivos de localización de la ciudad.","Browse language tables and localization files for the city."),
        .init("Secuencias",.building(7,2),"403ff5e0","Localiza los archivos de secuencias del juego y revisa sus datos de origen.","Find game sequence files and inspect their source data."),
        .init("Datos del editor",.artwork("6d670418"),"20572d4b","Consulta los índices del editor, la geometría del visor y los datos de las campañas.","Browse editor indexes, viewer geometry and campaign data."),
        .init("Shaders",.building(11,4),"2d261eb7","Explora los programas gráficos por etapa de renderizado, desde los vértices hasta los píxeles.","Browse shaders by rendering stage, from vertices to pixels."),
        .init("Bibliotecas Metal",.artwork("69e3dcbf"),"0d81ff0c","Busca las bibliotecas gráficas de macOS por su función en el motor de renderizado.","Find macOS graphics libraries by their role in the rendering engine."),
        .init("Efectos",.building(2,0),"ca549a36","Explora las partículas, la luz diurna y los efectos atmosféricos que dan vida a la ciudad.","Explore particles, daylight and the atmospheric effects that bring the city to life.")
    ]
    static func path(_ id:String)->String {"Recursos/Galeria/\(id.prefix(1))/\(id).webp"}
}

let treeFont="AvenirNextCondensed-DemiBold"
let treeGold=Color(red:1,green:0.80,blue:0.51)
let treeSilver=Color(red:0.81,green:0.88,blue:0.92)
let treeBlack=Color(red:0.035,green:0.08,blue:0.11)
let treeBlue=Color(red:0.1,green:0.18,blue:0.23)
let treeAmber=LinearGradient(colors:[Color(red:1,green:0.91,blue:0.72),Color(red:0.93,green:0.67,blue:0.37)],startPoint:.top,endPoint:.bottom)

private struct BranchSummary {
    var count=0
    var groups=[String:Int]()
    var sections:[String] {
        Array(groups.keys.sorted { a,b in
            let x=groups[a] ?? 0, y=groups[b] ?? 0
            return x == y ? a < b : x > y
        }.prefix(4))
    }
}
struct TreeAtlas {
    @MainActor static var cached:(root:URL, art:TreeAtlas)?
    var rim:CGImage?, paper:CGImage?
    var icons=[String:CGImage]()
    static func load(_ root:URL)->Self {
        var atlas=Self()
        let folder="Recursos/Editor/Trees/"
        atlas.paper=ResourceIndex.artwork(root,folder+"paper.png",768)
        if let source=ResourceIndex.artwork(root,folder+"tech.png",2048) {
            // The original 2048 px sheet centers the frame at (307,102).
            atlas.rim=source.cropping(to:CGRect(x:207,y:42,width:200,height:120))
        }
        let buildings=ResourceIndex.artwork(root,folder+"buildings.png",3072)
        for node in ResourceBranch.all {
            switch node.emblem {
            case let .building(x,y):
                if let buildings {
                    let tile=buildings.width/16
                    atlas.icons[node.type]=buildings.cropping(to:CGRect(x:x*tile,y:y*tile,width:tile,height:tile))
                }
            case let .artwork(id):
                atlas.icons[node.type]=ResourceIndex.artwork(root,ResourceBranch.path(id),240)
            }
        }
        return atlas
    }
}

struct LibraryTree:View {
    let root:URL
    let english:Bool
    let rows:[ResourceIndex.Item]
    @Binding var selection:String
    let open:(String,String)->Void
    @State private var summaries=[String:BranchSummary]()
    @State private var atlas=TreeAtlas()
    @State private var cover:CGImage?
    @State private var hover:String?
    private let levels=["I","II","III","IV"]
    private var selected:Int {ResourceBranch.all.firstIndex{$0.type==selection} ?? 0}
    private func title(_ text:String)->String { LibraryText.label(text,english) }
    private func number(_ count:Int)->String { LibraryText.count(count,english) }
    var body:some View {
        GeometryReader { geo in
            let width=max(875,min(1750,geo.size.width))
            let height=max(420,geo.size.height)
            let inset=min(40,max(12,height*0.04))
            let gap=max(16,min(50,width*0.025))
            let cardWidth=max(285,min(435,width*0.26))
            let side=width < 1150 ? 14 : width*0.032
            let treeWidth=width-cardWidth-gap-side*2
            let available=height-2*inset
            ScrollView([.vertical,.horizontal]) {
                HStack(spacing:gap) {
                    grid(width:treeWidth,height:available)
                    inspector(ResourceBranch.all[selected],height:available)
                        .frame(width:cardWidth,height:available)
                }
                .padding(.horizontal,side).padding(.vertical,inset)
                .frame(minWidth:geo.size.width,minHeight:geo.size.height)
            }
        }
        .buttonStyle(.plain)
        .task(id:root) {
            let stats=await Task.detached {
                var values=[String:BranchSummary]()
                for r in rows {
                    values[r.type,default:BranchSummary()].count+=1
                    if !r.group.isEmpty { values[r.type,default:BranchSummary()].groups[r.group,default:0]+=1 }
                }
                return values
            }.value
            guard !Task.isCancelled else{return}
            summaries=stats
            if let cached=TreeAtlas.cached,cached.root==root {
                atlas=cached.art
            } else {
                let art=await Task.detached(priority:.userInitiated){TreeAtlas.load(root)}.value
                guard !Task.isCancelled else{return}
                atlas=art
                if art.icons.count==ResourceBranch.all.count {TreeAtlas.cached=(root,art)}
            }
        }
    }

    private func grid(width:CGFloat,height:CGFloat)->some View {
        let marker=min(62,width*0.075)
        let spacing:CGFloat=height<480 ? 7:10
        let band=(height-3*spacing)/4
        let cell=(width-marker)/4
        let label=height<480 ? 24.0:29.0
        let diameter=min(106,cell*0.49,band*0.57)
        return VStack(spacing:spacing) {
            ForEach(0..<4,id:\.self){ row in
                HStack(spacing:0){
                    level(row,width:marker)
                    HStack(spacing:0){
                        ForEach(0..<4,id:\.self){ col in
                            node(ResourceBranch.all[4*row+col],diameter:diameter,width:cell,label:label)
                        }
                    }
                    .frame(height:band)
                    .background { bandBackground }
                }
            }
        }.frame(width:width,height:height)
        .overlay {
            Canvas {context,_ in
                let half=(diameter+label-3)/2
                for row in 0..<3 {
                    let center=CGFloat(row)*(band+spacing)+band/2
                    let y=center+(band+spacing)/2
                    for col in 0..<4 {
                        let x=marker+cell*(CGFloat(col)+0.5)
                        var path=Path()
                        path.move(to:CGPoint(x:x,y:center+half))
                        path.addLine(to:CGPoint(x:x,y:center+band+spacing-half))
                        if col%2==0 {
                            path.move(to:CGPoint(x:x,y:y))
                            path.addLine(to:CGPoint(x:x+cell,y:y))
                            let joint=Path(CGRect(x:x+cell/2-2.5,y:y-2.5,width:5,height:5))
                            var local=context
                            local.translateBy(x:x+cell/2,y:y)
                            local.rotate(by:.degrees(45))
                            local.translateBy(x:-x-cell/2,y:-y)
                            local.fill(joint,with:.color(treeSilver.opacity(0.9)))
                        }
                        context.stroke(path,with:.color(treeSilver.opacity(0.6)),lineWidth:1.25)
                        if selected%4==col && (selected/4==row || selected/4==row+1) {
                            var active=Path()
                            active.move(to:CGPoint(x:x,y:y))
                            active.addLine(to:CGPoint(x:x,y:selected/4==row ? center+half : center+band+spacing-half))
                            context.stroke(active,with:.color(treeGold),lineWidth:1.5)
                        }
                    }
                }
            }.allowsHitTesting(false)
        }
    }
    private var bandBackground:some View {
        ZStack {
            treeBlack.opacity(0.66)
            if let paper=atlas.paper {
                Color.clear.overlay {
                    Image(decorative:paper,scale:1).resizable().scaledToFill().opacity(0.31).blendMode(.screen)
                }.clipped()
            }
        }.clipShape(RoundedRectangle(cornerRadius:7))
            .overlay(RoundedRectangle(cornerRadius:7).stroke(treeSilver.opacity(0.26)))
    }
    private func level(_ row:Int,width:CGFloat)->some View {
        VStack(spacing:6){
            Text(levels[row]).font(.custom("Baskerville",size:min(30,width*0.55)))
            ZStack{
                if let rim=atlas.rim {
                    Image(decorative:rim,scale:1).renderingMode(.template).resizable()
                        .frame(width:width*0.79,height:width*0.47).offset(y:-width*0.115)
                        .mask(Rectangle().frame(height:width*0.31))
                }
                Rectangle().fill(treeBlack).frame(width:13,height:13).border(treeSilver.opacity(0.4))
                    .overlay(Rectangle().stroke(treeSilver).frame(width:7,height:7)).rotationEffect(.degrees(45))
            }.frame(height:17)
        }.foregroundStyle(treeSilver).shadow(radius:3).frame(width:width)
    }
    private func node(_ item:ResourceBranch,diameter d:CGFloat,width:CGFloat,label:CGFloat)->some View {
        let active=selection==item.type
        let hot=hover==item.type
        return Button {
            if active {open(item.type,"")} else {selection=item.type}
        } label:{
            TreeMedallion(title:title(item.type),atlas:atlas,icon:atlas.icons[item.type],active:active,hot:hot,d:d,width:width,label:label)
        }.onHover {inside in if inside {hover=item.type} else if hover==item.type {hover=nil}}
            .accessibilityAddTraits(active ? .isSelected:[])
            .accessibilityIdentifier("library.branch."+item.type)
    }
    private func inspector(_ item:ResourceBranch,height h:CGFloat)->some View {
        let compact=h<490
        let summary=summaries[item.type] ?? BranchSummary()
        let heading=(english ? "LEVEL ":"NIVEL ")+levels[selected/4]+" · "+number(summary.count)+(english ? " RESOURCES":" RECURSOS")
        let deck=title(item.type)
        return VStack(spacing:0){
            Color.clear.overlay {
                if let cover {Image(decorative:cover,scale:1).resizable().scaledToFill()}
            }.clipped().mask(LinearGradient(stops:[.init(color:.black,location:0.72),.init(color:.clear,location:1)],startPoint:.top,endPoint:.bottom))
                .frame(height:min(305,h*(compact ? 0.30:0.34))).padding([.horizontal,.top],6)
            VStack(spacing:compact ? 5:9){
                Text(heading).font(.custom(treeFont,size:compact ? 12:14)).tracking(1.3).foregroundStyle(treeGold)
                Text(deck).font(.custom("Baskerville",size:min(39,h*0.061))).lineLimit(1).minimumScaleFactor(0.75)
                Text(english ? item.en:item.es).font(.system(size:compact ? 13:15)).lineLimit(3).minimumScaleFactor(0.82)
                    .multilineTextAlignment(.center).foregroundStyle(treeSilver)
                HStack(spacing:9){
                    Rectangle().fill(treeSilver.opacity(0.22)).frame(height:1)
                    Text(english ? "SECTIONS":"SECCIONES").font(.custom(treeFont,size:13)).tracking(1.4).fixedSize()
                    Rectangle().fill(treeSilver.opacity(0.22)).frame(height:1)
                }.foregroundStyle(treeSilver).padding(.top,compact ? 1:6)
                let groups=summary.sections
                VStack(spacing:6){
                    ForEach(0..<((groups.count+1)/2),id:\.self){row in
                        HStack(spacing:6){
                            ForEach(Array(groups.dropFirst(row*2).prefix(2)),id:\.self){group in
                                Button {open(item.type,group)} label:{
                                    HStack(spacing:4) {
                                        Text(title(group)).lineLimit(2).minimumScaleFactor(0.82)
                                            .multilineTextAlignment(.center)
                                        Text(number(summary.groups[group] ?? 0)).lineLimit(1).fixedSize()
                                            .foregroundStyle(treeSilver).monospacedDigit()
                                    }.font(.system(size:compact ? 12:13))
                                        .padding(.horizontal,10).frame(height:compact ? 31:35)
                                        .background(Capsule(style:.circular).fill(treeBlue))
                                        .overlay(Capsule(style:.circular).strokeBorder(treeSilver.opacity(0.48)))
                                        .contentShape(Capsule())
                                }
                            }
                        }
                    }
                }
                Spacer(minLength:1)
                Button {open(item.type,"")} label:{
                    HStack(spacing:10){
                        Text((english ? "EXPLORE ":"EXPLORAR ")+deck.uppercased())
                            .font(.custom(treeFont,size:compact ? 14:16)).tracking(1).lineLimit(1).minimumScaleFactor(0.76)
                        Image(systemName:"chevron.right").font(.system(size:13))
                    }.frame(maxWidth:.infinity).frame(height:compact ? 36:44)
                        .background(RoundedRectangle(cornerRadius:4).fill(treeAmber))
                        .foregroundStyle(treeBlack).contentShape(Rectangle())
                }.accessibilityIdentifier("library.explore")
            }.padding(.horizontal,compact ? 13:18).padding(.bottom,compact ? 12:19)
        }.frame(height:h)
            .background(LinearGradient(colors:[treeBlue,treeBlack],startPoint:.top,endPoint:.bottom))
            .overlay(RoundedRectangle(cornerRadius:5).stroke(treeSilver.opacity(0.69)))
            .overlay(RoundedRectangle(cornerRadius:3).stroke(treeSilver.opacity(0.21)).padding(4))
            .overlay {
                VStack(spacing:0){
                    diamond.offset(y:-4)
                    Spacer()
                    diamond.offset(y:4)
                }.allowsHitTesting(false)
            }
            .task(id:item.cover){
                cover=nil
                let image=await Task.detached {ResourceIndex.artwork(root,ResourceBranch.path(item.cover),1000)}.value
                if !Task.isCancelled {cover=image}
            }
    }
    private var diamond:some View {
        Rectangle().fill(treeBlue).frame(width:8,height:8).border(treeSilver).rotationEffect(.degrees(45))
    }
}

struct TreeMedallion:View {
    let title:String, atlas:TreeAtlas, icon:CGImage?
    let active:Bool, hot:Bool, d:CGFloat, width:CGFloat, label:CGFloat
    var body:some View {
        let edge=active ? treeGold : treeSilver
            VStack(spacing:-3) {
                ZStack {
                    Circle().fill(RadialGradient(colors:active ? [treeGold,Color.brown,treeBlack] : [Color.gray.opacity(0.6),treeBlue,treeBlack],center:.center,startRadius:0,endRadius:d/2))
                        .overlay(Circle().strokeBorder(edge.opacity(0.5),lineWidth:1).padding(4))
                        .overlay(Circle().stroke(edge,lineWidth:active ? 2:1))
                        .shadow(color:active ? treeGold : hot ? treeSilver:.black,radius:active || hot ? 10:4)
                    if let rim=atlas.rim {
                        Image(decorative:rim,scale:1).renderingMode(.template).resizable()
                            .foregroundStyle(edge).frame(width:d*1.7,height:d*1.02)
                    }
                    if let icon=icon {
                        Image(decorative:icon,scale:1).resizable().scaledToFill()
                            .frame(width:d*0.83,height:d*0.83).clipShape(Circle()).shadow(radius:2,y:2)
                    } else { GameIcon(name:"gearshape.2",size:d*0.5).foregroundStyle(edge) }
                }.frame(width:d,height:d)
                Text(title).font(.custom(treeFont,size:min(18,label*0.58)))
                    .lineLimit(1).minimumScaleFactor(0.72).padding(.horizontal,6)
                    .frame(width:min(164,width*0.84),height:label)
                    .foregroundStyle(active ? treeBlack:.white)
                    .background {
                        Capsule(style:.circular).fill(active ? treeAmber : LinearGradient(colors:[hot ? Color(red:0.15,green:0.35,blue:0.44):treeBlue,treeBlack],startPoint:.top,endPoint:.bottom))
                            .overlay(Capsule(style:.circular).strokeBorder(edge.opacity(0.85)))
                    }.shadow(radius:3,y:2)
            }.frame(width:width).contentShape(Rectangle())
    }
}
