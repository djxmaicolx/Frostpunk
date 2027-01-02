import SwiftUI

struct TemplateMap:View {
    @ObservedObject var s:Studio
    let code:String, radius:Double, arc:Bool
    var asset:String=""
    @Binding var x:Double
    @Binding var z:Double
    @Binding var line:[[Double]]
    @State private var zoom=1.0
    @State private var drawing=false

    var body:some View {
        VStack {
            GeometryReader { geo in
                let projection=Projection(s.city,s.maps.now,geo.size,zoom,.zero)
                MapCanvas(s:s,zoom:$zoom,pan:.constant(.zero),bounds:false,references:true)
                    .allowsHitTesting(false)
                if code=="T40" {
                    if line.count==2 {
                        let grid=s.grid
                        let path=grid.trace(line[0],line[1],arc:arc).map{grid.streetPath($0.road)} ?? line
                        Path { p in p.addLines(path.map(projection.screen)) }.stroke(treeGold,lineWidth:4)
                    }
                } else if x.isFinite,z.isFinite {
                    let p=projection.screen([x,z])
                    if code=="T41" && !line.isEmpty {
                        Path {path in path.addLines(line.map(projection.screen))}
                            .stroke(treeGold.opacity(0.25),style:StrokeStyle(lineWidth:radius*2*projection.scale,lineCap:.round,lineJoin:.round))
                    }
                    if code != "T39" {
                        Circle().fill(treeGold.opacity(0.18)).overlay(Circle().stroke(treeGold))
                            .frame(width:radius*2*projection.scale,height:radius*2*projection.scale).position(p)
                    }
                    if code=="T39",s.engine.assets[asset] != nil,let image=TemplateArt.load("Thumbnails/"+asset+".png") {
                        ProfileImage(image:image).scaledToFit().frame(width:68,height:68)
                            .shadow(color:.black,radius:3).position(x:p.x,y:p.y-30)
                    }
                    Image(systemName:"scope").font(.title2).foregroundStyle(treeGold).position(p)
                }
                Color.clear.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onChanged{ drag in
                    let pos=projection.world(drag.location)
                    if code=="T40" {line=[projection.world(drag.startLocation),pos]}
                    else {
                        x=pos[0];z=pos[1]
                        if code=="T41" {
                            if !drawing {line=[];drawing=true}
                            if line.count<512 {line.append(pos)}
                        }
                    }
                }.onEnded{_ in drawing=false})
            }.frame(height:368).clipped().sceneRect("map."+String(x)+"."+String(z)+"."+String(line.count))
            HStack {
                Text(code=="T40" ? authorText("Arrastra entre dos puntos","Drag between two points"):
                        code=="T41" ? authorText("Arrastra para trazar una pincelada.","Drag to draw one stroke."):
                        authorText("Arrastra para situar el centro","Drag to position the center")).foregroundStyle(ice)
                Spacer()
                if code=="T41",!line.isEmpty {Button(tr("Descartar")) {line=[]}}
                Slider(value:$zoom,in:0.6...5){Text("Zoom")}.frame(width:165)
            }
            if code=="T40",line.count==2 {
                let check=s.grid.streetPreview(line[0],line[1],arc:arc)
                HStack {
                    Text(check.issue.isEmpty ? authorText("Tramo válido","Valid segment"):tr(check.issue)).foregroundStyle(treeGold)
                    Spacer()
                    Button(tr("Descartar")) {line=[]}
                }
            }
        }
    }
}

struct TemplateMenu:View {
    struct Profile:Decodable {
        struct Item:Decodable {let id,label:String}
        let plan:MenuDesign,buttons:[Item]
        static let current:Profile? = {
            let url=EditorRuntime.cache.appendingPathComponent("Trees/Profile.js")
            guard let data=try? Data(contentsOf:url),data.starts(with:Data("const UI=".utf8)) else {return nil}
            return try? JSONDecoder().decode(Profile.self,from:data.dropFirst(9).dropLast())
        }()
    }
    let raw:String?
    @Binding var edits:[String:String]
    @Binding var x:Double
    @Binding var z:Double
    let scale:Int,gap:Int
    @State private var start:CGPoint?
    private static let background=NSImage(contentsOf:EditorRuntime.cache.appendingPathComponent("Trees/MainMenu.jpg"))
    var body:some View {
        if let source=Profile.current {
            let items=raw.flatMap{try? JSONDecoder().decode(MenuDesign.self,from:Data($0.utf8))}?.items ?? source.plan.items
            GeometryReader {geo in
                let ratio=geo.size.width/1280
                let factor=ratio*Double(scale)/100
                if let image=Self.background {
                    Image(nsImage:image).resizable().frame(width:geo.size.width,height:geo.size.height)
                }
                Color.clear.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:1).onChanged {d in
                    let origin=start ?? CGPoint(x:x,y:z)
                    start=origin
                    x=min(1060,max(220,(origin.x+d.translation.width/ratio).rounded()))
                    z=min(580,max(140,(origin.y+d.translation.height/ratio).rounded()))
                }.onEnded{_ in start=nil})
                VStack(spacing:Double(7+gap)*factor) {
                    ForEach(items.filter(\.visible),id:\.id){item in
                        let label=source.buttons.first{$0.id==item.id}?.label ?? item.id
                        let value=Binding<String>(get:{edits[item.id] ?? item.text},set:{edits[item.id]=$0})
                        ZStack {
                            if value.wrappedValue.isEmpty {
                                Text(tr(label).uppercased()).foregroundStyle(.white.opacity(0.9)).allowsHitTesting(false)
                            }
                            TextField("",text:value)
                                .textFieldStyle(.plain).multilineTextAlignment(.center).accessibilityLabel(tr(label))
                        }
                            .font(.custom("Futura-Medium",size:18*factor))
                            .frame(height:34*factor).lineLimit(1).shadow(color:.black,radius:2)
                            .sceneRect("menu."+item.id)
                            .background(alignment:.bottom) {
                                Path {p in p.move(to:.zero);p.addLine(to:CGPoint(x:120*factor,y:0))}
                                    .stroke(Color.white.opacity(0.42),style:StrokeStyle(lineWidth:0.7,dash:[1,2]))
                                    .frame(width:120*factor,height:1).offset(y:4*factor)
                            }
                    }
                }.frame(width:388*factor)
                    .background(RadialGradient(colors:[.black.opacity(0.9),.clear],center:.center,startRadius:20,endRadius:200))
                    .position(x:(640+x-Double(source.plan.x))*ratio,y:(365+z-Double(source.plan.y))*ratio)
            }.aspectRatio(16/9,contentMode:.fit).clipped()
            Text(authorText("Edita cada rótulo. Arrastra el fondo para mover la columna.","Edit each label. Drag the background to move the column.")).foregroundStyle(ice)
        }
    }
}

struct TemplateTerrain:View {
    @Binding var selected:HeightSource
    private static let shapes:[HeightSource]=[.ridge,.basin,.plateau]
    private static let samples=shapes.map{try? $0.samples()}
    var body:some View {
        HStack {
            ForEach(Self.shapes.indices,id:\.self) { i in
                let shape=Self.shapes[i]
                Button {selected=shape} label:{
                    VStack {
                        Canvas {ctx,size in
                            guard let data=Self.samples[i] else {return}
                            let unit=size.width/64
                            for y in 0..<64 {
                                for x in 0..<64 {
                                    let h=Double(data[(y*256+x)*4])/255
                                    let rect=CGRect(x:Double(x)*unit,y:Double(y)*unit,width:unit+0.3,height:unit+0.3)
                                    ctx.fill(Path(rect),with:.color(ice.opacity(h)))
                                }
                            }
                        }.aspectRatio(1,contentMode:.fit).background(ink)
                        Text(tr(shape.rawValue))
                    }.padding(5).overlay(Rectangle().stroke(selected==shape ? treeGold:ice.opacity(0.25)))
                }.buttonStyle(.plain).accessibilityAddTraits(selected==shape ? .isSelected:[])
            }
        }
    }
}

private enum ScenarioArt {
    static let selection:StoryEdits.Row = {
        guard let data=try? Data(contentsOf:EditorRuntime.cache.appendingPathComponent("Trees/Profile.js")),
              let doc=try? JSONSerialization.jsonObject(with:data.dropFirst(9).dropLast()) as? StoryEdits.Row
        else {return [:]}
        return doc["selection"] as? StoryEdits.Row ?? [:]
    }()
    static func description(_ cover:String)->String {
        let rows=selection["stories"] as? [StoryEdits.Row] ?? []
        let id=rows.first{$0["art"] as? String==cover}?["description"] as? String ?? ""
        return (selection["texts"] as? [String:String])?[id] ?? ""
    }
}

struct ScenarioPanel:View {
    @Binding var key:String
    @Binding var title:String
    @Binding var summaries:[String:String]
    let choices:[(String,String)]
    static func inherited(_ key:String)->String? {
        let cover=(GameInterface.covers[key] ?? "").replacingOccurrences(of:"banner-",with:"cover-")
        let text=ScenarioArt.description(cover)
        return text.isEmpty ? nil:text
    }
    private func cycle(_ delta:Int) {
        guard let i=choices.firstIndex(where:{$0.0==key}) else {return}
        key=choices[(i+delta+choices.count)%choices.count].0
    }
    var body:some View {
        let cover=(GameInterface.covers[key] ?? "").replacingOccurrences(of:"banner-",with:"cover-")
        let name=choices.first{$0.0==key}?.1 ?? ""
        HStack(spacing:0) {
            Color.clear.frame(maxWidth:.infinity).overlay {
                ProfileImage(image:TemplateArt.load("Trees/"+cover+".png")).scaledToFill()
            }.clipped().mask(LinearGradient(colors:[.white,.white,.white,.white,.clear],startPoint:.leading,endPoint:.trailing))
            VStack(spacing:14) {
                Text(tr("Seleccionar escenario").uppercased()).font(.custom("Futura-Medium",size:18)).foregroundStyle(treeGold)
                HStack(spacing:10) {
                    ForEach(choices,id:\.0){choice in
                        Button {key=choice.0} label:{
                            Circle().fill(choice.0==key ? treeGold:Color.gray).frame(width:10,height:10)
                        }.buttonStyle(.plain).help(tr(choice.1))
                    }
                }
                Divider()
                HStack {
                    Button("◀"){cycle(-1)}
                    SceneText(value:$title,label:tr(name),size:23,bold:true,limit:3).sceneRect("scenarioTitle")
                    Button("▶"){cycle(1)}
                }.buttonStyle(.plain).foregroundStyle(treeGold)
                Divider()
                SceneText(value:Binding(get:{summaries[key] ?? Self.inherited(key) ?? ""},set:{summaries[key]=$0}),
                          label:tr("Descripción"),size:14,limit:15).sceneRect("summary")
            }.padding(.vertical,35).padding(.trailing,24).frame(maxWidth:.infinity)
        }.frame(minHeight:396).background(Color.black).clipped()
    }
}
