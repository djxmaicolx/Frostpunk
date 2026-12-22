import SwiftUI

let palette:[String:Color] = ["Mineral de hierro":.orange,"Madera subterránea":.yellow,"Veta de carbón":.indigo,"Decoración":.gray,"Carbón":Color(white:0.91),"Madera":amber,"Acero":ice,"Árboles":Color(red:0.35,green:0.77,blue:0.61),"Núcleos de vapor":.purple,"Restos":.pink]
struct Projection {
    let cx,cz,scale:Double
    let size:CGSize,pan:CGSize
    init(_ city:City,_ file:MapFile,_ size:CGSize,_ zoom:Double,_ pan:CGSize) {
        let coords = file.layout.zones?.flatMap{$0} ?? (city.rings.flatMap{$0}+city.points.map{$0.pos})
        let xs = coords.map{$0[0]}, zs = coords.map{$0[1]}
        let l=xs.min()!,r=xs.max()!,b=zs.min()!,t=zs.max()!
        cx=(l+r)/2;cz=(b+t)/2
        scale = max(0.01,min((size.width-54)/(r-l),(size.height-54)/(t-b)))*zoom
        self.size=size;self.pan=pan
    }
    func screen(_ p:[Double])->CGPoint {
        CGPoint(x:size.width/2+pan.width+(p[0]-cx)*scale,y:size.height/2+pan.height-(p[1]-cz)*scale)
    }
    func world(_ p:CGPoint)->[Double] {
        [cx+(p.x-size.width/2-pan.width)/scale,cz-(p.y-size.height/2-pan.height)/scale]
    }
    func polygon(_ ring:[[Double]])->Path {
        var path = Path()
        path.addLines(ring.map(screen));path.closeSubpath();return path
    }
}
// Capturar la intención al pulsar. Solo un clic en terreno libre puede gastar materiales.
struct TrialMapTap {
    let hit:String?
    let choice:String
    func perform(_ s:Studio,at point:[Double]?) {
        guard s.trial.active,s.tool != .streets else{return}
        if let hit {
            s.trialChoice=""
            if let o=s.trialObjects.first(where:{$0.id==hit}) {s.showInstance(o)}
            else if s.trialSites[hit] != nil || s.trial.heaps[hit] != nil || s.activePoints.contains(where:{$0.id==hit}) {
                s.selected=hit
                s.tool = .assets
            }
        } else if let point,!choice.isEmpty,choice==s.trialChoice {
            s.buildChoice(point)
        } else {s.selected=nil}
    }
}
struct MapCanvas:View {
    @ObservedObject var s:Studio
    @Binding var zoom:Double
    @Binding var pan:CGSize
    let bounds:Bool
    let references:Bool
    @State private var previewStreet:StreetPlan?
    @State private var offset = CGSize.zero
    @State private var tracking = false
    @State private var trialTap:TrialMapTap?
    @State private var slotPosition:[Double]?
    @State private var panned=false
    @State private var moving:Marker?
    @State private var placed:Placed?
    @State private var shiftZone=false
    @State private var handle:Int?
    @State private var placingAnchor:String?
    @State private var edge:Int?
    @State private var trail=[[Double]]()
    var dragging:Bool {s.painting || s.tool == .streets || shiftZone || moving != nil || placed != nil || handle != nil || placingAnchor != nil || edge != nil}
    @GestureState private var magnification:CGFloat = 1
    var visible:[Marker] {
        s.activePoints.filter{!s.extra.hidden.contains($0.id)}.filter {s.trial.active || s.filter=="Todos" || s.filter==$0.kind || (s.filter=="Cambios" && position($0) != s.originalPoint($0))}
            .sorted{$0.kind=="Árboles" && $1.kind != "Árboles"}
    }
    func position(_ p:Marker)->[Double] {s.maps.now.moves[p.id]?.after ?? p.pos}
    var body:some View {
        GeometryReader { geo in
            let shift = CGSize(width:pan.width+(!dragging ? offset.width:0),height:pan.height+(!dragging ? offset.height:0))
            let projection = Projection(s.city,s.maps.now,geo.size,min(24,max(0.5,zoom*magnification)),shift)
            let points = visible
            Canvas {context,size in
                draw(&context,projection,points)
            }.background(RadialGradient(colors:[Color(red:0.105,green:0.20,blue:0.26),ink],center:.center,startRadius:10,endRadius:geo.size.height*0.8))
            .contentShape(Rectangle()).clipped()
            .dropDestination(for:String.self){items,point in
                guard !s.trial.active,let token=items.first,token.hasPrefix("frostasset:") else{return false}
                return s.addAsset(String(token.dropFirst(11)),at:projection.world(point))
            }
            .gesture(DragGesture(minimumDistance:0).onChanged{ drag in
                if s.painting && !s.trial.active {
                    let p=projection.world(drag.location)
                    if let q=trail.last,hypot(p[0]-q[0],p[1]-q[1])<max(0.1,s.brush.radius/5){return}
                    trail.append(p);return
                }
                if !tracking {
                    tracking=true
                    panned=false
                    begin(drag.startLocation,projection,points)
                }
                if s.tool == .streets {
                    previewStreet=s.grid.trace(projection.world(drag.startLocation),projection.world(drag.location),arc:s.streetArc)
                }
                if hypot(drag.translation.width,drag.translation.height)>3 || magnification != 1 {panned=true}
                offset=drag.translation
            }.onEnded{drag in
                if s.painting && !s.trial.active {s.commitStroke(trail);trail=[];return}
                finish(drag,projection)
                trialTap=nil;slotPosition=nil
                offset = .zero;shiftZone=false;moving=nil;tracking=false;placed=nil;handle=nil;placingAnchor=nil;edge=nil
            }).background(PlanKeyboard {dx,dy in
                guard !tracking else{return}
                pan=CGSize(width:pan.width+dx,height:pan.height+dy)
            }).simultaneousGesture(MagnificationGesture().updating($magnification){v,state,_ in state=v}.onEnded{v in zoom=min(24,max(0.5,zoom*v))})
        }
    }
    func begin(_ start:CGPoint,_ proj:Projection,_ points:[Marker]){
        if s.tool == .streets {return}
        func distance(_ p:[Double])->Double {let q=proj.screen(p);return hypot(q.x-start.x,q.y-start.y)}
        if s.trial.active {
            if let area=s.choiceAreas?.min(by:{distance($0.pos)<distance($1.pos)}),distance(area.pos)<=11 {
                slotPosition=area.pos
                trialTap=TrialMapTap(hit:nil,choice:s.trialChoice)
                return
            }
            var hit:String?,limit=13.0
            for o in s.trialObjects.reversed() where o.enabled && !s.extra.hidden.contains(o.id) {
                let d=distance(o.pos)
                if d<limit {hit=o.id;limit=d}
            }
            if hit==nil {
                for p in points {
                    let d=distance(position(p))
                    if d<limit {hit=p.id;limit=d}
                }
            }
            if hit==nil, distance(s.grid.center)<13, s.trialSites[s.grid.net.id] != nil {hit=s.grid.net.id}
            trialTap=TrialMapTap(hit:hit,choice:s.trialChoice)
            return
        }
        if s.tool == .zones,s.zones.indices.contains(s.zone) {
            let r=s.zones[s.zone]
            if let i=r.indices.min(by:{distance(r[$0])<distance(r[$1])}),distance(r[i])<=9 {
                handle=i;s.vertex=i;return
            }
            var limit=7.0
            for i in r.indices {
                let a=proj.screen(r[i]),b=proj.screen(r[(i+1)%r.count])
                let x=b.x-a.x,y=b.y-a.y
                let t=min(1,max(0,((start.x-a.x)*x+(start.y-a.y)*y)/max(0.00001,x*x+y*y)))
                let d=hypot(start.x-a.x-t*x,start.y-a.y-t*y)
                if d<limit {edge=i;limit=d}
            }
            if edge==nil && s.zone>0 && Placement.inside(proj.world(start),r){shiftZone=true}
            return
        }
        if s.tool == .start {
            placingAnchor=s.anchor ?? s.landmarks.first(where:{distance($0.pos)<14})?.id
            s.anchor=placingAnchor;return
        }
        var limit=13.0
        for o in s.allObjects.reversed() where o.enabled && !s.extra.hidden.contains(o.id) && !s.extra.locked.contains(o.id) {
            let d=distance(o.pos)
            if d<limit {placed=o;limit=d}
        }
        if let placed {s.selected=placed.id;s.tool = .assets;return}
        for p in points {
            let d=distance(position(p))
            if d<limit {moving=p;limit=d}
        }
        s.selected=moving?.id
    }
    func finish(_ drag:DragGesture.Value,_ proj:Projection){
        if s.tool == .streets {
            previewStreet=nil
            s.drawStreet(proj.world(drag.startLocation),proj.world(drag.location))
            return
        }
        let diff=drag.translation
        let moved=hypot(diff.width,diff.height)>3
        if s.trial.active {
            if panned || moved {pan=CGSize(width:pan.width+diff.width,height:pan.height+diff.height)}
            else {trialTap?.perform(s,at:slotPosition ?? proj.world(drag.startLocation))}
            return
        }
        func shift(_ p:[Double])->[Double] {[p[0]+diff.width/proj.scale,p[1]-diff.height/proj.scale]}
        if shiftZone,s.zones.indices.contains(s.zone) {
            if moved {s.setZone(s.zones[s.zone].map(shift),at:s.zone)}
        }else if let id=placingAnchor {
            let pos=proj.world(drag.location)
            s.updateDesign{$0.anchors[id]=pos}
        }else if let handle,s.zones.indices.contains(s.zone),s.zones[s.zone].indices.contains(handle) {
            if moved {s.moveVertex(shift(s.zones[s.zone][handle]))}
        }else if let i=edge,s.zones.indices.contains(s.zone) {
            var r=s.zones[s.zone]
            if r.indices.contains(i){r.insert(proj.world(drag.location),at:i+1);s.setZone(r,at:s.zone);s.vertex=i+1}
        }else if var o=placed {
            if moved {o.pos=shift(o.pos);s.replaceObject(o)}
        }else if let p=moving {
            if moved {s.move(p,to:shift(position(p)))}
        }else {pan=CGSize(width:pan.width+diff.width,height:pan.height+diff.height)}
    }
    func draw(_ ctx:inout GraphicsContext,_ proj:Projection,_ points:[Marker]){
        let step = pow(10,round(log10(68/proj.scale)))*proj.scale
        let origin = proj.screen([0,0])
        var grid = Path()
        for x in stride(from:origin.x.truncatingRemainder(dividingBy:step),to:proj.size.width,by:step){grid.move(to:CGPoint(x:x,y:0));grid.addLine(to:CGPoint(x:x,y:proj.size.height))}
        for y in stride(from:origin.y.truncatingRemainder(dividingBy:step),to:proj.size.height,by:step){grid.move(to:CGPoint(x:0,y:y));grid.addLine(to:CGPoint(x:proj.size.width,y:y))}
        if !s.drawGrid {ctx.stroke(grid,with:.color(.white.opacity(0.065)),lineWidth:0.7)}
        for (i,original) in s.zones.enumerated() {
            var ring=original
            if shiftZone && i==s.zone {ring=ring.map{[$0[0]+offset.width/proj.scale,$0[1]-offset.height/proj.scale]}}
            if i==s.zone,let j=handle,ring.indices.contains(j) {
                ring[j][0]+=offset.width/proj.scale;ring[j][1]-=offset.height/proj.scale
            }
            if i>0 && !bounds {continue}
            if s.tool == .zones && s.zone==i {
                for (j,p) in ring.enumerated(){
                    let v=proj.screen(p),radius:CGFloat=s.vertex==j ? 6:3.4
                    let dot=Path(ellipseIn:CGRect(x:v.x-radius,y:v.y-radius,width:2*radius,height:2*radius))
                    ctx.fill(dot,with:.color(s.vertex==j ? amber:.white))
                    ctx.stroke(dot,with:.color(ink),lineWidth:1)
                }
            }
            let shape = proj.polygon(ring)
            let color = i==0 ? ice:Color.orange
            ctx.fill(shape,with:.color(color.opacity(i==0 ? 0.075:0.14)))
            ctx.stroke(shape,with:.color(color.opacity(bounds ? 0.9:0.35)),lineWidth:bounds ? 1.8:1)
        }
        ctx.drawLayer{layer in
            var preview=s.brush;preview.path=trail
            let paths=s.extra.brushes + (trail.isEmpty ? []:[preview])
            for b in paths.filter({!$0.mask})+paths.filter({$0.mask}) {
                let color:Color
                switch b.tool {
                case .raise:color = .white
                case .lower:color = ice
                case .paint:color = Color(hue:Double(b.material)/16,saturation:0.8,brightness:1)
                case .allow:color = .green
                case .block:color = .red
                case .erase:color = .clear
                }
                layer.blendMode=b.tool == .erase ? .destinationOut:.normal
                let r=b.radius*proj.scale
                if let field=b.field {
                    let p=proj.screen(b.path[0]), w=field.span*proj.scale
                    let box=Path(CGRect(x:p.x-w/2,y:p.y-w/2,width:w,height:w))
                    layer.stroke(box,with:.color(ice),style:StrokeStyle(lineWidth:1.5,dash:[6,5]))
                }else if b.path.count==1 {
                    let p=proj.screen(b.path[0])
                    layer.fill(Path(ellipseIn:CGRect(x:p.x-r,y:p.y-r,width:2*r,height:2*r)),with:.color(b.tool == .erase ? .white:color.opacity(0.48)))
                }else{
                    var path=Path();path.addLines(b.path.map(proj.screen))
                    layer.stroke(path,with:.color(b.tool == .erase ? .white:color.opacity(0.48)),style:StrokeStyle(lineWidth:2*r,lineCap:.round,lineJoin:.round))
                }
            }
        }
        let layout=s.grid
        if s.drawGrid || s.tool == .streets {drawPolar(ctx,proj,layout)}
        func drawRoad(_ road:Street,_ color:Color) {
            var path=Path()
            path.addLines(layout.streetPath(road).map(proj.screen))
            ctx.stroke(path,with:.color(color),style:StrokeStyle(lineWidth:3.6,lineCap:.round))
        }
        for road in layout.roads.dropFirst(layout.net.roads.count) {drawRoad(road,ice)}
        if let plan=previewStreet,plan.valid {drawRoad(plan.road,.white)}
        if references {
            for landmark in s.landmarks {
                let spot=proj.screen(landmark.pos)
                let isGenerator=landmark.name=="Generador"
                let color = isGenerator ? amber:Color.white
                let symbol = isGenerator ? "flame.fill" : landmark.name=="Almacén" ? "shippingbox.fill":"person.2.fill"
                let rect = CGRect(x:spot.x-10,y:spot.y-10,width:20,height:20)
                ctx.fill(Path(ellipseIn:rect),with:.color(ink))
                ctx.stroke(Path(ellipseIn:rect),with:.color(color),lineWidth:1)
                ctx.draw(Image(systemName:symbol).resizable().renderingMode(.template),in:rect.insetBy(dx:4,dy:4))
                let sign = landmark.name=="Almacén" ? -1.0:1.0
                let text = Text(landmark.name).font(.system(size:10,weight:.semibold)).foregroundColor(color)
                ctx.draw(text,at:CGPoint(x:spot.x,y:spot.y+sign*18))
            }
        }
        if s.tool == .zones || s.tool == .start {ctx.opacity=0.25}
        for p in points {
            var pt = proj.screen(position(p))
            if p.id == moving?.id {pt.x += offset.width;pt.y += offset.height}
            let tree = p.kind=="Árboles"
            let r:CGFloat = tree ? 3.2:5.7
            func circle(_ d:CGFloat)->Path {Path(ellipseIn:CGRect(x:pt.x-d,y:pt.y-d,width:d*2,height:d*2))}
            if p.id==s.selected || s.maps.now.moves[p.id] != nil {
                ctx.stroke(circle(r+4),with:.color(p.id==s.selected ? .white:amber),lineWidth:2)
            }
            ctx.fill(circle(r+1),with:.color(ink.opacity(0.85)))
            ctx.fill(circle(r),with:.color(palette[p.kind] ?? .white))
        }
        ctx.opacity=1
        for var o in s.allObjects where o.enabled && !s.extra.hidden.contains(o.id) {
            if o.id==placed?.id {o.pos[0]+=offset.width/proj.scale;o.pos[1]-=offset.height/proj.scale}
            var invalid=false
            if o.id==placed?.id && o.lot(layout.lots) != nil && hypot(offset.width,offset.height)>3 {
                if let preview=try? layout.snap(o,turn:o.polar?.turn ?? 0) {o=preview}
                else {invalid=true;o.polar=nil}
            }
            let q=proj.screen(o.pos),active=o.id==s.selected
            let unit=s.trial.units[o.id]
            let works=unit?.building==true || unit?.dismantling==true
            let color:Color=invalid ? .red : active || works ? amber : unit?.power==false ? .gray:Color.mint
            if active,let u=unit,!works {
                let r=(u.workDisplayRadius>0 ? u.workDisplayRadius:u.heater>0 ? u.radius:0)*proj.scale
                if r>0 {
                    let ring=Path(ellipseIn:CGRect(x:q.x-r,y:q.y-r,width:2*r,height:2*r))
                    let tone:Color=u.power ? (u.workDisplayRadius>0 ? .mint:amber):.gray
                    ctx.fill(ring,with:.color(tone.opacity(0.09)))
                    ctx.stroke(ring,with:.color(tone),lineWidth:1.2)
                }
            }
            if o.solid && (bounds || active || s.drawGrid) {
                let box=proj.polygon(o.polar.map(layout.shape) ?? o.corners)
                ctx.fill(box,with:.color(color.opacity(0.12)))
                ctx.stroke(box,with:.color(color),lineWidth:1.6)
            }
            let rect=CGRect(x:q.x-11,y:q.y-11,width:22,height:22)
            let dot=Path(ellipseIn:rect)
            ctx.fill(dot,with:.color(ink));ctx.stroke(dot,with:.color(color),lineWidth:2)
            let icon=Image(systemName:o.role?.kind.icon ?? s.engine.assets[o.asset]?.icon ?? "cube")
            ctx.draw(icon.resizable(),in:rect.insetBy(dx:4,dy:4))
            if let unit,works {
                let box=CGRect(x:q.x-18,y:q.y-18,width:36,height:4)
                ctx.fill(Path(box),with:.color(ink))
                ctx.fill(Path(CGRect(x:box.minX,y:box.minY,width:36*unit.progress,height:4)),with:.color(amber))
            }
            if active {ctx.draw(Text(o.name).font(.caption.bold()).foregroundColor(amber),at:CGPoint(x:q.x,y:q.y+20))}
        }
        if s.trial.active,let areas=s.choiceAreas {
            for area in areas {
                let p=proj.screen(area.pos)
                let shape=Path(ellipseIn:CGRect(x:p.x-10,y:p.y-10,width:20,height:20))
                ctx.fill(shape,with:.color(ink))
                ctx.stroke(shape,with:.color(amber),lineWidth:2)
                ctx.draw(Text("+").font(.body.bold()).foregroundColor(amber),at:p)
            }
        }
    }
}
struct CityList:View {
    @ObservedObject var s:Studio
    var original: Bool {
        s.extra.customTitle == nil && !s.mapShelf.contains { $0.id == s.workURL?.path }
    }
    func row(_ c:City)->some View {
        Entry(title:c.name(s.mode),icon:c.titles["campaign"] != nil ? "flag":"mountain.2",active:original && s.city.id==c.id,marked:original && s.city.id==c.id && s.maps.dirty){s.chooseCity(c)}
    }
    var body:some View {
        ScrollView{
            VStack(alignment:.leading,spacing:2){
                Text("Mapas").font(.custom("Georgia",size:23)).padding(.bottom,8)
                Text("PERSONALIZADOS").captionStyle().padding(.bottom,5)
                if s.extra.customGround != nil {
                    Button {s.section = .workshop; s.workshopTab = 0} label: {
                        Label("Exportar FrostCity…",systemImage:"square.and.arrow.up")
                    }.buttonStyle(GameButton())
                }
                Button {s.createTerrain()} label: {Label("Crear terreno…",systemImage:"plus")}.buttonStyle(GameButton(primary:true))
                Button {s.open()} label: {Label("Abrir mapa…",systemImage:"folder")}.buttonStyle(GameButton())
                    .help("Proyecto .frostmod, mapa .frostscene, ZIP de FrostCity o diseño JSON")
                HStack {
                    Button("Ver Proyectos") { NSWorkspace.shared.open(s.library.folder) }
                    Spacer()
                    Button { s.refreshProjects() } label: { Image(systemName:"arrow.clockwise") }.help("Actualizar proyectos")
                }.padding(.vertical,6)
                if let error = s.shelfError { Text(error).font(.caption).foregroundStyle(amber) }
                else if s.mapShelf.isEmpty {
                    Text("Añade carpetas .frostmod a Proyectos para verlas aquí.").font(.caption).foregroundStyle(dim)
                }
                ForEach(s.mapShelf) { entry in
                    let current = s.workURL?.path == entry.id
                    let repeated = s.mapShelf.contains { $0.id != entry.id && $0.name == entry.name }
                    Entry(title:repeated ? entry.url.deletingPathExtension().lastPathComponent : entry.name,icon:"shippingbox",active:current,marked:current && s.dirty) {
                        guard !current else {return}
                        do { try s.loadWorkspace(entry.url) } catch { inform(error) }
                    }.help(entry.url.lastPathComponent)
                }
                if let title = s.extra.customTitle, !s.mapShelf.contains(where: { $0.id == s.workURL?.path }) {
                    Text(s.workURL == nil ? "SIN GUARDAR" : "ABIERTO FUERA DE PROYECTOS").captionStyle().padding(.top,8)
                    Entry(title:title,icon:"mountain.2.fill",active:true,marked:s.dirty){s.tool = .maps}
                }
                Divider().padding(.vertical,8)
                Button {
                    if s.extra.customGround == nil { s.extra.exportTerrain=true }
                    s.brush.tool = .raise
                    s.painting=true
                } label: {Label("Editar terreno",systemImage:"paintbrush")}.buttonStyle(GameButton()).padding(.bottom,5)
                Button {s.section = .land} label: {HStack { GameIcon(name:"location.north.circle");Text("Editar Tierrahelada") }}.buttonStyle(GameButton()).padding(.bottom,12)
                Text("ORIGINALES").font(.headline).foregroundStyle(ice).padding(.bottom,5)
                Text("ESCENARIOS").captionStyle().padding(.bottom,5)
                ForEach(campaignOrder,id:\.self){name in
                    if let c = s.engine.maps.first(where:{$0.titles["campaign"]==name}){row(c)}
                }
                Divider().padding(.vertical,13)
                Text("MODO INFINITO").captionStyle()
                Picker("",selection:$s.mode){
                    ForEach(["Endurance","Serenity","Builders"],id:\.self){Text(modes[$0]!).tag($0)}
                }.labelsHidden().padding(.vertical,7)
                ForEach(s.engine.maps.filter{$0.titles["campaign"]==nil}.sorted{$0.name(s.mode)<$1.name(s.mode)}){row($0)}
            }.padding(.horizontal,16).padding(.vertical,21)
        }.frame(maxWidth:.infinity).background(GameSurface())
        .onAppear { s.refreshProjects() }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in s.refreshProjects() }
    }
}
struct Coordinates:View {
    @ObservedObject var s:Studio
    let marker:Marker
    @State var x=""
    @State var z=""
    var body:some View {
        let pos=s.maps.now.moves[marker.id]?.after ?? marker.pos
        HStack(spacing:10){
            Circle().fill(palette[marker.kind] ?? .white).frame(width:9,height:9)
            Text(marker.kind + (marker.local == true ? " · Local" : "")).bold().help(marker.local == true ? "Traslado local. No incluido en el perfil de FrostFramework 0.5." : marker.kind)
            Spacer()
            Text("X");TextField("Horizontal",text:$x).frame(width:100)
            Text("Z");TextField("Vertical",text:$z).frame(width:100)
            Button("Mover"){do{try s.move(marker,to:[decimal(x),decimal(z)])}catch{inform(error)}}
            Button("Restaurar"){s.move(marker,to:s.originalPoint(marker))}.disabled(pos==s.originalPoint(marker))
            Button{ s.selected=nil }label:{Image(systemName:"xmark")}.buttonStyle(.plain)
        }.onChange(of:pos,initial:true){_,value in x=number(value[0]);z=number(value[1])}
    }
}
enum MapViewMode:String,CaseIterable {
    case metal="Metal",three="3D",plan="Plano"
}
extension City {
    var mapViews:[MapViewMode] {
        titles["campaign"] != nil ? [.metal,.three,.plan] : [.metal,.plan]
    }
}
struct MapScreen:View {
    @ObservedObject var s:Studio
    @State var zoom = 1.0
    @State var pan = CGSize.zero
    var preferred:MapViewMode = .metal
    @State private var chosen:MapViewMode?
    var options:[MapViewMode] {s.trial.active ? [.metal,.plan]:s.city.mapViews}
    var mode:MapViewMode {
        let request=chosen ?? preferred
        return options.contains(request) ? request:options[0]
    }
    var campaign:Bool {s.city.titles["campaign"] != nil}
    @State var bounds = false
    @State var references = true
    @State var labels3D = false
    func center(){zoom=1;pan = .zero}
    var metalChanges:BuildersChanges {
        var edits=BuildersChanges(moves:s.maps.now.moves,hidden:Set(s.extra.hidden))
        edits.variant = s.sceneVariant
        edits.customRoots = s.extra.customGround.map { Set($0.roots) }
        for ref in s.city.landmarks {
            if let pos=s.design.anchors[ref.id] {edits.moves[ref.id]=Move(before:ref.pos,after:pos)}
        }
        return edits
    }
    var lab:Bool {mode == .metal}
    var three:Bool {mode == .three}
    func chooseView(_ value:MapViewMode){
        chosen=value
        if value == .three && (s.tool == .zones || s.tool == .start || s.painting) {
            s.tool = .maps
            s.painting=false
        }
    }
    var header:some View {
        HStack(spacing:11){
            VStack(alignment:.leading,spacing:3){
                Text(s.extra.customTitle ?? s.city.name(s.mode)).font(.title3.bold()).lineLimit(1)
                Text((s.extra.customGround != nil || s.extra.includesTerrain) ? "Mapa personalizado" : s.maps.now.design != nil ? "Diseño local":campaign ? "Escenario":"Infinito · "+modes[s.mode]!).foregroundStyle(dim).font(.caption)
            }
            Spacer()
            if options.count > 1 {
                Picker("Vista",selection:Binding(get:{mode},set:chooseView)){
                    ForEach(options,id:\.self){Text($0.rawValue).tag($0)}
                }.labelsHidden().pickerStyle(.menu).frame(width:96).help("Vista del mapa")
            }
            if !s.trial.active {
            Actions(s:s)
            if s.maps.now.design != nil {
                Button {s.verify(design:true)}label:{Image(systemName:s.verifying ? "hourglass":"checkmark.diamond")}
                    .disabled(s.verifying).help("Revisar el diseño y los posibles solapes en memoria")
            }
            Menu {
                Button("Validar mod"){s.cook(.check)}.disabled(s.busy)
                Button("Exportar ZIP completo…"){s.cook(.zip)}.disabled(s.busy)
                Divider()
                if s.maps.now.design != nil {Button("Revisar diseño…"){s.verify(design:true)}.disabled(s.verifying)}
                if s.design.objects.contains(where:{$0.enabled && $0.polar==nil && $0.lot(s.engine.construction.lots) != nil}) {
                    Button("Ajustar edificios a la malla…") {
                        guard dialog("Ajustar edificios libres","Buscar huecos desde el anillo permitido y ajustar posición, giro y escala de los edificios compatibles. Puedes deshacer el conjunto con ⌘Z.","Ajustar") else{return}
                        do {
                            let next=try s.maps.now.fittingBuildings(s.extra.construction(s.engine,s.city),s.city,s.mode)
                            s.updateDesign{$0.objects=next.layout.objects}
                            s.showGrid=true
                        } catch {inform(error)}
                    }
                }
                if s.extra.customGround == nil {
                Button(s.verifying ? "Validando…":s.verified==s.maps.now ? "Traslados validados":"Validar traslados"){s.verify()}.disabled(s.verifying || s.maps.now.moves.isEmpty)
                Button("Exportar traslados · 0.5…"){s.save(movesOnly:true)}.disabled(s.maps.now.moves.isEmpty)
                }
                Divider()
                if s.maps.now.hasContent && s.extra == Extras() {
                    Button("Exportar diseño JSON…"){s.save(copy:true,looseMap:true)}
                }
                Button("Guardar como…"){s.saveWorkspace(copy:true)}.disabled(!s.maps.now.hasContent && s.extra == Extras())
                if s.extra.customGround == nil { Button("Volver al mapa original"){s.chooseCity(s.city,reset:true)} }
            }label:{Image(systemName:"ellipsis.circle")}.menuStyle(.borderlessButton).fixedSize()
            }
        }.padding(.horizontal,16).frame(height:62)
    }
    var filters:some View {
        ScrollView(.horizontal,showsIndicators:false){
            HStack(spacing:10){
                let kinds=["Todos"]+Set(s.activePoints.map{$0.kind}).sorted()+["Cambios"]
                ForEach(kinds,id:\.self){kind in
                    Button {s.filter=kind;s.selected=nil}label:{
                        HStack(spacing:5){
                            if let c=palette[kind]{Circle().fill(c).frame(width:8,height:8)}
                            Text(kind).foregroundStyle(kind==s.filter ? .white:dim).fixedSize()
                        }.padding(6).background(kind==s.filter ? ice.opacity(0.16):.clear,in:RoundedRectangle(cornerRadius:5))
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal,12).frame(height:40)
        }.font(.system(size:12)).background(soft)
        .onChange(of:s.sceneVariant){_,_ in
            if s.city.points.contains(where:{$0.id==s.selected}) && !s.activePoints.contains(where:{$0.id==s.selected}) {s.selected=nil}
            if !["Todos","Cambios"].contains(s.filter) && !s.activePoints.contains(where:{$0.kind==s.filter}) {s.filter="Todos"}
        }
    }
    var plan:some View {
        ZStack(alignment:.topTrailing){
            MapCanvas(s:s,zoom:$zoom,pan:$pan,bounds:bounds || s.tool == .zones,references:references || s.tool == .start).id(s.city.id+(s.trial.active ? "-trial":""))
            if s.drawGrid {
                Text(s.grid.label(s.activeObject)).font(.caption.bold()).foregroundStyle(Color(red:1,green:0.66,blue:0.57))
                    .padding(8).background(ink.opacity(0.9),in:RoundedRectangle(cornerRadius:7))
                    .frame(maxWidth:.infinity,alignment:.leading).padding().allowsHitTesting(false)
            }
            VStack(spacing:14){
                Button{zoom=min(24,zoom*1.35)}label:{Image(systemName:"plus")}.help("Acercar")
                Button{zoom=max(0.5,zoom/1.35)}label:{Image(systemName:"minus")}.help("Alejar")
                Button{center()}label:{Image(systemName:"scope")}.help("Centrar mapa")
            }.buttonStyle(.plain).padding(10).background(panel,in:RoundedRectangle(cornerRadius:10)).padding()
        }
    }
    @ViewBuilder var inspector:some View {
        if s.trial.active {
            VStack(alignment:.leading,spacing:4) {
                Text(s.trialMessage.isEmpty ? s.trial.notice:s.trialMessage).lineLimit(2).foregroundStyle(amber)
                Text("Prueba temporal · Las obras, las calles de prueba y el tiempo se descartan al salir.").font(.caption).foregroundStyle(dim)
            }
        }else if s.painting && !three {
            Text("Arrastra para pintar en Metal o Plano. Mantén Mayús para desplazar la cámara en Metal.").foregroundStyle(ice)
        }else if s.tool == .streets {
            Text("Calles nuevas en azul · Red original en dorado · WASD para moverte · ⌘Z para deshacer").foregroundStyle(ice)
        }else if let o=s.allObjects.first(where:{$0.id==s.selected}) {
            let issues=s.grid.warnings(o)
            VStack(alignment:.leading,spacing:4){
                Text(o.name+"   ·   "+o.roleTitle(s.engine)+"   ·   X "+number(o.pos[0])+"   Z "+number(o.pos[1])).bold()
                Text(issues.first ?? (o.solid && o.enabled ? "Huella dentro del perímetro y sin solapes en el diseño.":"Comprobación de huella desactivada.")).foregroundStyle(issues.isEmpty ? dim:amber).help(issues.joined(separator:" · "))
            }
        }else if let p=s.city.points.first(where:{$0.id==s.selected}){
            VStack(alignment:.leading,spacing:4){
                Coordinates(s:s,marker:p).id(p.id).disabled(s.extra.locked.contains(p.id))
                if let warning=Placement.pointWarning(s.maps.now.moves[p.id]?.after ?? p.pos,s.zones) {
                    Text(warning+" · Comprobación geométrica del centro").font(.caption).foregroundStyle(amber)
                }
            }
        }else{
            VStack(alignment:.leading,spacing:4){
                Text(s.tool == .zones ? "Perímetro en azul · Bloqueos en naranja · Selecciona un vértice para editarlo.":s.tool == .start ? "Selecciona un punto de inicio y pulsa en el mapa para situarlo.":lab ? "Clic para seleccionar · Arrastra para mover · Clic derecho para examinar · Arrastre derecho para mirar":three ? "WASD mover · Espacio/C subir/bajar · Arrastre derecho para mirar · Q/E girar":"Arrastra el fondo para desplazarte o un objeto para moverlo.").bold()
                Text(s.extra.customGround != nil ? (s.extra.customGround?.focus == nil ? "⌘S guarda el terreno y los objetos en un proyecto .frostmod." : "Cámara → Acorazado acerca la vista al modelo. ⌘S guarda el mapa completo.") : s.maps.now.design==nil ? "Guarda con ⌘S. Todas las vistas comparten los cambios.":"⌘S guarda todo el diseño. En (…) puedes exportar solo traslados para 0.5.").foregroundStyle(dim)
            }
        }
    }
    var body:some View {
        HStack(spacing:0){
            MapSidebar(s:s)
            Divider()
            VStack(spacing:0){
                header
                TrialClock(s:s)
                if !s.trial.active { ProjectStatus(s:s) }
                Divider()
                if !s.trial.active && s.tool != .zones && s.tool != .start && s.tool != .streets {filters}
                if lab {TerrainView(s:s,limits:bounds,references:labels3D || s.tool == .start,textures:s.terrainTextures,strokes:s.extra.brushes.filter{!$0.mask},climate:s.extra.climate,folder:s.engine.folder.appendingPathComponent(s.city.id=="0d8ed6c5" ? "Terrain":"Terrain/"+s.city.id),changes:metalChanges).id(s.variantKey + s.mapSession.uuidString)}
                else if three {
                    City3D(s:s,bounds:bounds,references:labels3D,enabled:Binding(get:{three},set:{if !$0 {chooseView(.plan)}})).frame(maxWidth:.infinity,maxHeight:.infinity)
                }else{plan}
                HStack{
                    Group {
                        Toggle("Referencias",isOn:mode != .plan ? $labels3D:$references).disabled(s.tool == .start)
                        Toggle("Malla polar",isOn:Binding(get:{s.drawGrid},set:{if s.trial.active {s.trialGridVisible=$0} else {s.showGrid=$0}})).disabled(s.tool == .streets || (s.trial.active && !s.trialChoice.isEmpty && s.choiceAreas==nil)).help("Reserva central en rojo · calles en dorado · ocupación en naranja")
                        Toggle("Límites",isOn:$bounds).disabled(s.tool == .zones)
                    }
                    Spacer()
                    if s.extra.customGround != nil {
                        Text("\(s.allObjects.count) \(s.allObjects.count == 1 ? "objeto" : "objetos") · \(s.activePoints.count) recursos")
                    } else { Text("\(s.allObjects.count) \(s.allObjects.count == 1 ? "objeto" : "objetos") · \(s.maps.now.moves.count) traslados") }
                    if s.maps.dirty || s.extra != s.savedExtra {Text("Sin guardar").foregroundStyle(amber)}
                }.font(.callout).padding(.horizontal,16).frame(height:36)
                Divider()
                inspector.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,16).frame(height:62).background(GameSurface())
            }
        }.onChange(of:s.trial.active) {_,active in
            if active {zoom=3;pan = .zero}
        }.onAppear{if three && (s.painting || s.tool == .zones || s.tool == .start) {chosen = .plan}}
        .onChange(of:s.mapSession){_,_ in center();chosen=nil;bounds=false}
        .onChange(of:s.city.id){_,_ in center();chosen=nil}
        .onChange(of:s.painting){_,painting in if painting {if three {chosen = .plan};s.selected=nil}}
        .onChange(of:s.tool){_,t in
            s.painting=false;s.outliner=false
            if t == .zones || t == .start {if three {chosen = .plan};s.selected=nil}
            if t == .streets {if !s.trial.active {s.showGrid=true};s.selected=nil}
            if t == .zones {bounds=true}
            if t == .start {references=true}
        }.onChange(of:s.zones.count){_,n in if s.zone>=n {s.zone=0;s.vertex=nil}}
    }
}
// Un monitor local por vista. Conserva los atajos del menú y la edición de coordenadas.
@MainActor final class MapKeyboard:NSObject {
    weak var view:NSView?
    private var monitor:Any?
    private var held=Set<String>()
    private var timer:Timer?
    var direction:((Double,Double,Double)->Void)?
    var scroll:((Double,Double)->Void)?
    var cancel:(()->Bool)?
    var orbit:((Double)->Void)?
    var speed=1.0
    var fly:((Double,Double,Double)->Void)?
    var look:((Double,Double)->Void)?
    var wheel:((Float)->Void)?
    private var last=0.0
    func attach(_ view:NSView){
        self.view=view
        monitor=NSEvent.addLocalMonitorForEvents(matching:[.keyDown,.keyUp,.flagsChanged,.leftMouseDown,.rightMouseDown,.scrollWheel]){ [weak self] event in
            self?.consume(event)==true ? nil:event
        }
        NotificationCenter.default.addObserver(self,selector:#selector(reset),name:NSWindow.didResignKeyNotification,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(reset),name:NSApplication.didResignActiveNotification,object:nil)
    }
    func consume(_ e:NSEvent)->Bool {
        guard let window=view?.window,e.window===window else{return false}
        if e.type == .leftMouseDown || e.type == .rightMouseDown ||
            !e.modifierFlags.intersection([.command,.control,.option]).isEmpty ||
            window.firstResponder is NSTextView || window.attachedSheet != nil {
            reset()
            return false
        }
        if e.type == .scrollWheel, let wheel, let view, view.bounds.contains(view.convert(e.locationInWindow,from:nil)) {
            let gain = e.hasPreciseScrollingDeltas ? 0.004 : 0.09
            wheel(Float(exp(min(1,max(-1,e.scrollingDeltaY*gain)))))
            return true
        }
        guard e.type == .keyDown || e.type == .keyUp else {return false}
        if e.keyCode==53 && e.type == .keyDown {return cancel?() ?? false}
        let arrow = [123:"left",124:"right",125:"down",126:"up"][Int(e.keyCode)]
        guard let key = look != nil && arrow != nil ? arrow : e.charactersIgnoringModifiers?.lowercased(),
              ["w","a","s","d"].contains(key) || ((direction != nil || fly != nil) && ["q","e"].contains(key) || (fly != nil && ["r","f"," ","c"].contains(key))) || (look != nil && arrow != nil) else{return false}
        if e.type == .keyDown {
            if e.isARepeat{return held.contains(key)}
            held.insert(key)
        } else {held.remove(key)}
        let (x,y)=vector
        direction?(x,y,(held.contains("q") ? 1:0) - (held.contains("e") ? 1:0))
        if (scroll != nil || fly != nil) && timer==nil && !held.isEmpty {
            last=ProcessInfo.processInfo.systemUptime
            let tick=Timer(timeInterval:1/60,repeats:true){[weak self] _ in
                MainActor.assumeIsolated {self?.advance()}
            }
            RunLoop.main.add(tick,forMode:.common)
            timer=tick
        }
        if held.isEmpty {timer?.invalidate();timer=nil}
        return true
    }
    var vertical:Double {
        (held.contains(" ") || held.contains("r") ? 1.0:0) - (held.contains("c") || held.contains("f") ? 1.0:0)
    }
    var vector:(Double,Double) {
        let x=(held.contains("d") ? 1.0:0)-(held.contains("a") ? 1.0:0)
        let y=(held.contains("s") ? 1.0:0)-(held.contains("w") ? 1.0:0)
        let length=max(1,hypot(x,y))
        return (x/length,y/length)
    }
    func advance(){
        guard let window=view?.window,window.isKeyWindow,!(window.firstResponder is NSTextView) else{reset();return}
        let now=ProcessInfo.processInfo.systemUptime,step=min(0.06,now-last)*840
        last=now
        let (x,y)=vector
        scroll?(-x*step,-y*step)
        if let fly {
            let speed=step*self.speed*(NSEvent.modifierFlags.contains(.shift) ? 1.1:0.22)
            func axis(_ a:String,_ b:String)->Double {(held.contains(a) ? 1:0)-(held.contains(b) ? 1:0)}
            let turn=axis("q","e")
            if turn != 0 {orbit?(turn*step*90/840)}
            let rise=vertical
            if x != 0 || y != 0 || rise != 0 {fly(-x*speed,-y*speed,rise*speed)}
            let h=axis("right","left"), v=axis("down","up")
            if h != 0 || v != 0 {look?(h*step*0.42,v*step*0.42)}
        }
    }
    @objc func reset(){
        if !held.isEmpty {held.removeAll();direction?(0,0,0)}
        timer?.invalidate();timer=nil
    }
    func detach(){
        reset()
        if let monitor {NSEvent.removeMonitor(monitor)}
        monitor=nil
        NotificationCenter.default.removeObserver(self)
    }
}
struct PlanKeyboard:NSViewRepresentable {
    let move:(Double,Double)->Void
    func makeCoordinator()->MapKeyboard {MapKeyboard()}
    func makeNSView(context:Context)->NSView {
        let view=NSView()
        context.coordinator.attach(view)
        return view
    }
    func updateNSView(_ view:NSView,context:Context){context.coordinator.scroll=move}
    static func dismantleNSView(_ view:NSView,coordinator:MapKeyboard){coordinator.detach()}
}

extension MapCanvas {
    func drawPolar(_ context:GraphicsContext,_ p:Projection,_ grid:Polar) {
        var ctx=context
        let c=p.screen(grid.center)
        func circle(_ r:Double)->Path {
            let d=r*p.scale
            return Path(ellipseIn:CGRect(x:c.x-d,y:c.y-d,width:2*d,height:2*d))
        }
        let first=grid.minimum(s.activeObject)
        ctx.fill(circle(grid.radius(first)),with:.color(.red.opacity(0.19)))
        ctx.stroke(circle(grid.radius(first)),with:.color(.red.opacity(0.88)),lineWidth:2)
        for street in grid.roads.prefix(grid.net.roads.count) {
            var path=Path()
            path.addLines(grid.streetPath(street).map(p.screen))
            ctx.stroke(path,with:.color(street.connected ? amber:.gray),lineWidth:2.1)
        }
        for area in grid.occupied.map(grid.shape)+grid.piles {
            let path=p.polygon(area)
            ctx.fill(path,with:.color(.orange.opacity(0.29)))
            ctx.stroke(path,with:.color(.orange.opacity(0.78)),lineWidth:1)
        }
        ctx.clip(to:p.polygon(grid.zones[0]))
        for z in grid.zones.dropFirst() {ctx.clip(to:p.polygon(z),options:.inverse)}
        let limit=grid.last
        guard limit>first else{return}
        var paths=Path()
        for i in (s.tool == .streets ? 0:first)...limit {paths.addPath(circle(grid.radius(i)))}
        ctx.stroke(paths,with:.color(ice.opacity(0.32)),lineWidth:0.85)
        var lines=Path()
        for b in grid.bands(s.activeObject) {
            let n=Int(b[4])
            let skip=max(1,Int(ceil(4/(grid.net.step*0.68*p.scale))))
            for j in stride(from:0,through:n,by:skip) {
                let a=b[2]+b[3]*Double(j)/b[4]
                lines.move(to:p.screen(grid.point(b[0],a)))
                lines.addLine(to:p.screen(grid.point(b[1],a)))
            }
        }
        ctx.stroke(lines,with:.color(ice.opacity(0.23)),lineWidth:0.7)
    }
}
