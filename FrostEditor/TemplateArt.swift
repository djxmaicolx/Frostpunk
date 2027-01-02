import SwiftUI

enum TemplateArt {
    private static let store=NSCache<NSString,NSImage>()
    static func load(_ file:String)->NSImage? {
        let root=EditorRuntime.cache
        let url=root.appendingPathComponent(file)
        let key=url.path as NSString
        if let hit=store.object(forKey:key) {return hit}
        guard let image=NSImage(contentsOf:url) else {return nil}
        store.countLimit=80
        store.setObject(image,forKey:key)
        return image
    }
    private static let reliefs:[String:String] = {
        guard let text=try? String(contentsOf:EditorRuntime.cache.appendingPathComponent("Trees/Worlds.js"),encoding:.utf8),
              text.hasPrefix("const WORLDS="),text.hasSuffix(";"),
              let worlds=try? JSONSerialization.jsonObject(with:Data(text.dropFirst(13).dropLast().utf8)) as? [StoryEdits.Row]
        else {return [:]}
        var files=[String:String]()
        for world in worlds {
            if let city=world["city"] as? String,let grid=world["grid"] as? StoryEdits.Row,
               let file=grid["file"] as? String,file.count==12,file.hasSuffix(".jpg"),file.prefix(8).allSatisfy(\.isHexDigit) {
                files[city]=file
            }
        }
        return files
    }()
    static func relief(_ city:String)->NSImage? {
        reliefs[city].flatMap{load("Trees/"+$0)}
    }
    static func texture(_ id:String)->NSImage? {
        guard id.count==8,id.allSatisfy(\.isHexDigit) else {return nil}
        return load("../Galeria/"+id.prefix(1)+"/"+id+".webp") ?? load("Trees/Textures/"+id+".png")
    }
    static func tile(_ id:String,_ x:Int,_ y:Int,_ columns:Int,_ rows:Int)->NSImage? {
        let key=(EditorRuntime.cache.path+"/\(id):\(x):\(y):\(columns):\(rows)") as NSString
        if let hit=store.object(forKey:key) {return hit}
        let image=["law","tech","buildings"].contains(id) ? load("Trees/"+id+".png"):texture(id)
        guard let src=image?.cgImage(forProposedRect:nil,context:nil,hints:nil),
            (0..<columns).contains(x),(0..<rows).contains(y) else {return nil}
        let left=x*src.width/columns,top=y*src.height/rows
        guard let crop=src.cropping(to:CGRect(x:left,y:top,width:(x+1)*src.width/columns-left,height:(y+1)*src.height/rows-top)) else {return nil}
        let result=NSImage(cgImage:crop,size:.zero)
        store.setObject(result,forKey:key)
        return result
    }
    static let art:[String:String] = {
        guard let data=try? Data(contentsOf:EditorRuntime.cache.appendingPathComponent("Trees/Base.js")),
            let base=try? JSONSerialization.jsonObject(with:data.dropFirst(11).dropLast()) as? StoryEdits.Row
        else {return [:]}
        return base["art"] as? [String:String] ?? [:]
    }()
    static func picture(_ path:String?)->NSImage? {
        guard let path else {return nil}
        if let id=art[path],id.count==8,id.allSatisfy(\.isHexDigit) {
            return load("Trees/Gallery/"+id+".png") ?? texture(id)
        }
        let parts=path.split(separator:"\\")
        guard parts.count==3,parts[0]=="UI",parts[1]=="Site113" else {return nil}
        let key="Campaigns/Assets/"+parts[2].lowercased()
        if let hit=store.object(forKey:key as NSString) {return hit}
        guard let data=try? SiteKit.read()[key],let cg=LibraryCompositions.Texture.campaignImage(data) else {return nil}
        let result=NSImage(cgImage:cg,size:.zero)
        store.setObject(result,forKey:key as NSString)
        return result
    }
}
struct ProfileImage:View {
    let image:NSImage?
    var tint:Color?=nil
    var body:some View {
        if let image {
            Image(nsImage:image).renderingMode(tint==nil ? .original:.template).resizable()
                .interpolation(.high).foregroundStyle(tint ?? .white).allowsHitTesting(false)
        } else {Color.clear.allowsHitTesting(false)}
    }
}

struct SceneText:View {
    let value:Binding<String>,label:String,size:CGFloat
    var bold=false
    var upper=false
    var limit=8
    var editable=true
    @State private var hot=false
    @FocusState private var focus:Bool
    var body:some View {
        let font=Font.custom(bold ? "Rockwell-Bold":"Rockwell",size:size)
        ZStack {
            if editable {
                if value.wrappedValue.isEmpty && !focus {
                    Text(label).foregroundStyle(ice.opacity(0.84)).allowsHitTesting(false)
                }
                TextField("",text:value,axis:.vertical)
                    .textFieldStyle(.plain).lineLimit(1...limit).focused($focus)
                    .opacity(upper && !focus && !value.wrappedValue.isEmpty ? 0.03:1)
                    .accessibilityLabel(label).help(label)
            }
            if !editable || (upper && !focus && !value.wrappedValue.isEmpty) {
                if upper && limit==2 {
                    Text(value.wrappedValue.uppercased()).lineLimit(2)
                        .minimumScaleFactor(0.65).allowsHitTesting(false)
                } else {
                    Text(upper ? value.wrappedValue.uppercased():value.wrappedValue)
                        .fixedSize(horizontal:false,vertical:true).allowsHitTesting(false)
                }
            }
        }.font(font).multilineTextAlignment(.center).foregroundStyle(.white)
            .frame(maxWidth:.infinity).padding(.vertical,2)
            .background((hot || focus) && editable ? ice.opacity(0.12):.clear)
            .overlay(alignment:.bottom){if focus {Rectangle().fill(treeGold).frame(height:1)}}
            .onHover{hot=$0}
    }
}

struct DilemmaStage:View {
    let title:Binding<String>, story:Binding<String>
    var subtitle:Binding<String>?=nil
    var answers:[Binding<String>]=[]
    var illustration:NSImage?=nil
    var city="city"
    var full=false
    var expedition=false
    var backdrop:NSImage?=nil
    var appendix=""
    var locked=false
    var lockTitle=false
    var lockStory=false
    var editableAnswers:Set<Int>?=nil
    @Environment(\.gameArt) private var art
    private var ornament:some View {
        HStack(spacing:0) {
            Rectangle().fill(Color.white.opacity(0.36)).frame(height:1)
            ProfileImage(image:TemplateArt.tile("96e1329a",1,1,2,6),tint:.white)
                .frame(width:180,height:44).rotationEffect(.degrees(180))
            Rectangle().fill(Color.white.opacity(0.36)).frame(height:1)
        }.frame(height:30)
    }
    private func answer(_ index:Int)->some View {
        SceneText(value:answers[index],label:authorText("Respuesta ","Answer ")+String(index+1),size:15,upper:true,limit:5,editable:editableAnswers?.contains(index) ?? !locked).sceneRect("answer"+String(index))
            .padding(.horizontal,18).frame(minHeight:43)
            .background {
                ZStack {
                    GamePlate(color:Color(white:0.36),fill:Color(red:0.02,green:0.095,blue:0.115))
                    ForEach(0..<2,id:\.self){i in
                        ProfileImage(image:TemplateArt.tile("0f516b61",12,8,16,16),tint:.white)
                            .frame(width:21,height:21)
                            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:i==0 ? .topLeading:.bottomTrailing)
                            .padding(.horizontal,55).padding(.vertical,-10)
                    }
                }
            }
    }
    var body:some View {
        DilemmaLayout { width in
            let column=width*(expedition && illustration==nil ? 0.62:full ? 0.36:0.53)
            let shift=width*(expedition && illustration==nil ? 0:full ? -0.195:0.132)
            VStack(spacing:3) {
                if !full {ornament.frame(width:column)} else {Divider().frame(width:column)}
                if let subtitle {
                    SceneText(value:subtitle,label:tr("Subtítulo"),size:17,bold:true,limit:3,editable:!locked)
                }
                SceneText(value:title,label:tr("Título"),size:full ? 30:26,bold:true,limit:4,editable:!locked && !lockTitle).sceneRect("title")
                if full {ornament.frame(width:column)} else {Divider().background(Color.white.opacity(0.25)).frame(width:column)}
                VStack(spacing:4) {
                    SceneText(value:story,label:tr("Relato"),size:14,limit:18,editable:!locked && !lockStory).sceneRect("story")
                    if !appendix.isEmpty {Text(appendix).font(.custom("Rockwell",size:13)).multilineTextAlignment(.center)}
                    Spacer(minLength:12)
                }.padding(.top,7).frame(width:column).frame(minHeight:full ? 149:111,alignment:.top)
                ForEach(answers.indices,id:\.self){i in answer(i).frame(width:column)}
            }.frame(width:column*1.17).offset(x:shift).padding(.vertical,54)
                .frame(maxWidth:.infinity,minHeight:full ? 480:399)
                .background {
                    GeometryReader { geo in
                        let h=geo.size.height
                        if full {
                            if let illustration {
                                ProfileImage(image:illustration).scaledToFill().frame(width:width,height:h).clipped()
                            }
                            LinearGradient(stops:[.init(color:.black.opacity(0.85),location:0),
                                .init(color:.black.opacity(0.75),location:0.38),.init(color:.clear,location:0.82)],
                                startPoint:.leading,endPoint:.trailing)
                        } else {
                        let side=width*0.435
                        let splash=expedition ? "8036210e":"9023a8a4"
                        ProfileImage(image:TemplateArt.texture(splash))
                            .frame(width:width*1.18,height:h*1.56)
                            .position(x:width*0.52,y:h*0.49)
                        ProfileImage(image:illustration).scaledToFit().frame(width:side,height:side)
                            .mask {if expedition {Rectangle()} else {ProfileImage(image:TemplateArt.texture("fb7d8cb8")).scaleEffect(1.75)}}
                            .position(x:width*0.268,y:h*0.54)
                        ProfileImage(image:TemplateArt.tile("0891da1b",0,0,2,2))
                            .frame(width:column*1.34,height:h*1.12)
                            .position(x:width/2+shift,y:h/2)
                        }
                    }.allowsHitTesting(false)
                }
                .background {
                    if let backdrop {ProfileImage(image:backdrop)}
                    else if expedition {ProfileImage(image:TemplateArt.relief(city)).brightness(-0.2)}
                    else {
                        GameSurface(texture:art.images[city]==nil ? "city":city,strength:1)
                            .blur(radius:5).scaleEffect(1.05).brightness(0.1)
                    }
                }.clipped()
        }
    }
}
private struct DilemmaLayout<Content:View>:View {
    @State private var width:CGFloat=740
    @ViewBuilder let content:(CGFloat)->Content
    var body:some View {
        content(width).frame(maxWidth:.infinity)
            .background(GeometryReader {geo in
                Color.clear.onChange(of:geo.size.width,initial:true){_,w in
                    if w>0 {width=min(920,w)}
                }
            })
    }
}

struct SceneRects:PreferenceKey {
    static var defaultValue:[String:CGRect]=[:]
    static func reduce(value:inout [String:CGRect],nextValue:()->[String:CGRect]) {
        value.merge(nextValue()){_,rect in rect}
    }
}
extension View {
    func sceneRect(_ key:String)->some View {
        background(GeometryReader {geo in
            Color.clear.preference(key:SceneRects.self,value:[key:geo.frame(in:.global)])
        })
    }
}

struct WeatherStage:View {
    let city:String
    var snow:Bool?=nil
    var temperature:Binding<Int>?=nil
    var body:some View {
        ZStack {
            GameSurface(texture:city,strength:1)
            VStack(spacing:18) {
            HStack(spacing:16) {
                ProfileImage(image:TemplateArt.tile("22ec9a2d",6,6,8,16)).frame(width:62,height:62)
                if let temperature {
                    TextField(tr("Temperatura"),value:temperature,format:.number.grouping(.never))
                        .font(.custom("Rockwell-Bold",size:26)).textFieldStyle(.plain)
                        .multilineTextAlignment(.center).frame(width:74)
                    Text("°C").font(.title)
                } else {Text(snow.map{$0 ? tr("Empezar nevada"):tr("Detener nevada")} ?? tr("Clima")).font(.custom("Rockwell-Bold",size:21))}
                ProfileImage(image:TemplateArt.tile("94c4d3a8",snow==false ? 4:5,2,8,4)).frame(width:52,height:52)
            }.padding(.horizontal,35).background(SelectorArt.bar(400,82))
            if snow==nil && !ProjectMapBlocks.startingDegrees(city).isEmpty {
                HStack {
                    Text(authorText("Al inicio","At start")).font(.caption)
                    ForEach(ProjectMapBlocks.startingDegrees(city),id:\.self){degree in
                        if let temperature {
                            Button(String(degree)+"°"){temperature.wrappedValue=degree}.buttonStyle(.plain)
                                .foregroundStyle(temperature.wrappedValue==degree ? treeGold:ice)
                        } else {Text(String(degree)+"°")}
                    }
                }.monospacedDigit().padding(10).background(ink.opacity(0.9))
            }
            }
        }.frame(height:214).clipped()
    }
}

extension TemplateArt {
    typealias Row=StoryEdits.Row
    static func layer(_ value:Any?)->NSImage? {
        guard let row=value as? Row,let path=row["texture"] as? String else {return nil}
        if let source=art[path],let index=row["index"] as? [String:Int],let count=row["count"] as? [String:Int],
           let x=index["x"],let y=index["y"],let w=count["x"],let h=count["y"],w>1 || h>1 {
            return tile(source,x,y,w,h)
        }
        return picture(path)
    }
    static let catalog:[String:[Row]] = {
        guard let data=try? Data(contentsOf:EditorRuntime.cache.appendingPathComponent("Trees/Base.js")),
            let base=try? JSONSerialization.jsonObject(with:data.dropFirst(11).dropLast()) as? Row
        else {return [:]}
        return base["catalog"] as? [String:[Row]] ?? [:]
    }()
    static func row(_ kind:String,_ id:String)->Row {
        catalog[kind]?.first{$0["id"] as? String==id} ?? [:]
    }
}

struct ExpeditionFrame:View {
    var body:some View {
        ZStack {
            ForEach([0,3],id:\.self) { shift in
                VStack(spacing:0) {
                    ForEach(0..<3,id:\.self) { j in
                        HStack(spacing:0) {
                            ForEach(0..<3,id:\.self) { i in
                                SelectorArt.sprite("frostland_selection_panel_atlas",[shift+i,6+j,16,16],i==1 ? 260:44,j==1 ? 472:44,shift==0 ? SelectorArt.plate:(i==1 && j==1 ? .clear:SelectorArt.edge))
                            }
                        }
                    }
                }
            }
        }.allowsHitTesting(false)
    }
}
