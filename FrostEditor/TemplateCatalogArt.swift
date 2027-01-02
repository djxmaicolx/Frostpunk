import SwiftUI

struct TemplateNode:View {
    let key:String
    var law=false
    var size:CGFloat=90
    var body:some View {
        let row=TemplateArt.row(law ? "law":"tech",key)
        ZStack {
            if law,let index=row["ornament"] as? [String:Int] {
                ProfileImage(image:TemplateArt.tile("b3733ccb",4,5,8,8),tint:ink).padding(size*0.21)
                ProfileImage(image:TemplateArt.tile("b3733ccb",2,5,8,8),tint:ice).padding(size*0.21)
                ProfileImage(image:TemplateArt.tile("law",index["x"] ?? 0,index["y"] ?? 0,4,4))
                if let picture=TemplateArt.layer(row["picture"]) ?? TemplateArt.layer(row["icon"]) {
                    ProfileImage(image:picture).scaledToFill() .frame(width:size*0.46,height:size*0.46).clipShape(Circle())
                } else {
                    ProfileImage(image:TemplateArt.tile("b3733ccb",0,0,2,2)).padding(size*0.26)
                }
            } else if let icon=row["icon"] as? [Int],icon.count==2 {
                Circle().fill(ink.opacity(0.85)).overlay(Circle().stroke(ice))
                ProfileImage(image:TemplateArt.tile("tech",icon[0],icon[1],20,20)).padding(size*0.14)
            }
        }.frame(width:size,height:size)
    }
}

struct TemplateTree:View {
    let key:String,code:String
    @Binding var amount:Int
    @Binding var enabled:Bool
    @Binding var flag:Bool
    var law:Bool {code=="T46"}
    var row:TemplateArt.Row {TemplateArt.row(law ? "law":"tech",key)}
    var section:TemplateArt.Row {
        TemplateArt.row(law ? "category":"tab",row[law ? "category":"tab"] as? String ?? "")
    }
    var body:some View {
        let texts=row["texts"] as? [String] ?? []
        let title=StoryIndex.string(law ? row["display"]:texts.first)
        let detail=StoryIndex.string(law ? row["description"]:texts.dropFirst().first)
        let name=section["name"] as? String ?? ""
        VStack(spacing:12) {
            Text(StoryIndex.string(section[law ? "display":"label"]).uppercased())
                .tracking(2).font(.custom("Rockwell",size:15))
            HStack(spacing:14) {
                ForEach((row["needs"] as? [String]) ?? [],id:\.self){other in
                    TemplateNode(key:other,size:54)
                    Image(systemName:"arrow.right")
                }
                TemplateNode(key:key,law:law,size:112)
                    .opacity((law && !enabled) || (code=="T49" && !flag) ? 0.53:1)
                    .sceneRect("node."+String(law ? enabled:flag)).contentShape(Circle()).onTapGesture {
                        if law {enabled.toggle()}
                        if code=="T49" {flag.toggle()}
                    }
                if law,let picture=TemplateArt.layer(row["picture"]) {
                    ProfileImage(image:picture).scaledToFit().frame(width:210,height:140)
                }
            }
            Text(title.isEmpty ? (row["name"] as? String ?? ""):title)
                .font(.custom("Rockwell-Bold",size:24))
            if !detail.isEmpty {
                Text(detail).font(.custom("Rockwell",size:15)).fixedSize(horizontal:false,vertical:true)
            }
            if law {
                Button(flag ? tr("FIRMAR"):tr("Firma bloqueada")){flag.toggle()}
                    .buttonStyle(GameButton(primary:flag)).help(tr("Permitir la firma"))
                if let time=row["base_time"] as? TemplateArt.Row,let value=time["value"] as? Double,time["unit"] as? Int==2 {
                    Label(number(value)+" h",systemImage:"clock")
                }
                Toggle(tr("Habilitada"),isOn:$enabled).toggleStyle(.checkbox)
            } else {
                HStack(spacing:12) {
                    let costs=(row["cost"] as? [[Any]]) ?? []
                    ForEach(costs.indices,id:\.self) { i in
                        if costs[i].count>=2,let resource=costs[i][0] as? String {
                            GameIcon(name:resource.lowercased(),size:26,fallback:"shippingbox")
                            Text(String(describing:costs[i][1])).help(resource)
                        }
                    }
                    GameIcon(name:"clock",size:23)
                    if code=="T47" {
                        TextField(tr("Horas"),value:$amount,format:.number.grouping(.never)).textFieldStyle(.plain)
                            .frame(width:68).sceneRect("duration").background(SelectorArt.bar(68,32)).foregroundStyle(treeGold)
                        Stepper(tr("Horas"),value:$amount,in:1...100000).labelsHidden()
                    } else {Text(number(row["hours"] as? Double ?? 0))}
                    Text("h")
                }.font(.custom("Rockwell-Bold",size:17))
                if code=="T49" {Toggle(tr("Ya investigada al empezar"),isOn:$flag).toggleStyle(.button)}
            }
        }.multilineTextAlignment(.center).padding(32).frame(maxWidth:.infinity,minHeight:356)
            .background {
                if law {
                    ProfileImage(image:TemplateArt.load("Trees/"+name.lowercased()+".png") ?? TemplateArt.texture("54cbcab8")).brightness(-0.2)
                } else {ProfileImage(image:TemplateArt.load("Trees/paper.png")).brightness(-0.32)}
                ProfileImage(image:TemplateArt.load("Trees/ink.png"),tint:.black).opacity(0.48)
            }.clipped()
    }
}

struct TemplateResource:View {
    let resource:String
    var size:CGFloat=30
    var body:some View {
        let key=resource.lowercased().replacingOccurrences(of:" ",with:"_")
        switch key {
        case "wooden_materials","steel_plates","steam_tools":
            let x=["wooden_materials":1,"steel_plates":2,"steam_tools":3][key] ?? 0
            SelectorArt.sprite("resources_icos",[x,2,4,4],size,size,.white)
        case "augmentation_parts":SelectorArt.sprite("resources_icos",[0,1,4,4],size,size,.white)
        default:GameIcon(name:key,size:size,fallback:"shippingbox")
        }
    }
}

struct TemplateStock:View {
    let resource:String,label:String
    @Binding var value:Int
    var body:some View {
        HStack(spacing:16) {
            TemplateResource(resource:resource,size:35)
            Text(label).font(.custom("Rockwell-Bold",size:17))
            TextField(label,value:$value,format:.number.grouping(.never)).font(.custom("Rockwell-Bold",size:22))
                .textFieldStyle(.plain).multilineTextAlignment(.center).frame(width:105).sceneRect("stock").foregroundStyle(treeGold)
        }.padding(.horizontal,38).frame(height:68)
            .background(ProfileImage(image:TemplateArt.tile("f34452e3",0,4,1,8),tint:ink))
    }
}

struct TemplateModel:View {
    let asset:MapAsset,folder:URL
    var part:Int?=nil
    var body:some View {
        VStack {
            HStack(spacing:18) {
                VStack {
                    ProfileImage(image:TemplateArt.load("Thumbnails/"+asset.id+".png")).scaledToFit().frame(width:128,height:134)
                    Text(asset.name).font(.custom("Rockwell-Bold",size:14))
                    Text(String(asset.parts.count)+" "+tr("piezas")).foregroundStyle(ice)
                    if let part,asset.parts.indices.contains(part) {
                        Text(asset.parts[part].key).foregroundStyle(treeGold).monospaced()
                    }
                }.frame(width:165)
                OriginalPreview(throughPart:part,model:asset,folder:folder).frame(maxWidth:.infinity)
            }.frame(height:253).padding(10).background(ink.opacity(0.7))
        }
    }
}

struct LawBranch:View {
    @Binding var selected:String
    let allowed:Set<String>
    struct Node:Identifiable {
        let id:String,point:CGPoint,parents:[String]
    }
    private var nodes:[Node] {
        let category=TemplateArt.row("law",selected)["category"] as? String
        let rows=(TemplateArt.catalog["law"] ?? []).filter{
            $0["category"] as? String==category && allowed.contains($0["id"] as? String ?? "")
        }
        let groups=Dictionary(grouping:rows){row in
            let pos=row["grid"] as? [String:Int] ?? [:]
            return "\(pos["x"] ?? 0),\(pos["y"] ?? 0)"
        }
        return groups.values.flatMap {group in
            group.enumerated().compactMap {index,row -> Node? in
                guard let id=row["id"] as? String,let pos=row["grid"] as? [String:Int],
                      let x=pos["x"],let y=pos["y"] else {return nil}
                let parents=(row["requirements"] as? [TemplateArt.Row] ?? []).compactMap{$0["law"] as? String}
                return Node(id:id,point:CGPoint(x:Double(x)*42+(Double(index)-Double(group.count-1)/2)*38,
                                                y:Double(y)*33),parents:parents)
            }
        }
    }
    var body:some View {
        let items=nodes
        let xs=items.map{$0.point.x},ys=items.map{$0.point.y}
        let left=(xs.min() ?? 0)-26,top=(ys.min() ?? 0)-26
        let width=(xs.max() ?? 0)-left+26,height=(ys.max() ?? 0)-top+26
        GeometryReader {geo in
            let scale=min(geo.size.width/width,geo.size.height/height)
            let diameter=max(17,min(40,scale*32))
            let points=Dictionary(uniqueKeysWithValues:items.map{item in
                (item.id,CGPoint(x:(item.point.x-left)*scale+(geo.size.width-width*scale)/2,
                                 y:(item.point.y-top)*scale))
            })
            Path {path in
                for item in items {
                    for id in item.parents {
                        if let origin=points[id],let target=points[item.id] {
                            path.move(to:origin);path.addLine(to:target)
                        }
                    }
                }
            }.stroke(ice.opacity(0.55),lineWidth:1)
            ForEach(items){item in
                if let p=points[item.id] {
                    Button {selected=item.id} label:{
                        TemplateNode(key:item.id,law:true,size:diameter)
                            .background(Circle().fill(item.id==selected ? treeGold.opacity(0.55):ink))
                            .overlay(Circle().stroke(item.id==selected ? treeGold:ice.opacity(0.35)))
                    }.buttonStyle(.plain).help(ProjectTreeBlocks.shared.names["law"]?[item.id] ?? item.id)
                        .position(p)
                }
            }
        }.frame(height:350).background(ink.opacity(0.65))
    }
}
