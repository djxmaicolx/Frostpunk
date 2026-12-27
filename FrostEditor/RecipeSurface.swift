import SwiftUI

// Inspección de capas declaradas. Las propiedades dinámicas dependen del controlador de cada ruta.
struct RecipeSurface:View {
    struct Layer:Decodable {
        let id,name,texture:String
        let matrix,size,rgba:[CGFloat]
        let tile:[Int]
        let clips:[[CGFloat]]
    }
    struct Drawing:Decodable {
        let draw:[Layer]
        let deferred:[String]
    }
    static var cache=[String:Drawing]()
    static func drawing(_ name:String)->Drawing? {
        guard NativeRoute.all[name] != nil else {return nil}
        if let result=cache[name] {return result}
        let url=EditorRuntime.cache.appendingPathComponent("PanelArt/Layers-"+name+".json")
        guard let data=try? Data(contentsOf:url),let result=try? JSONDecoder().decode(Drawing.self,from:data) else {return nil}
        cache[name]=result
        return result
    }
    let route:String
    var image:String=""
    var session:PanelSession?
    private func transform(_ m:[CGFloat])->CGAffineTransform {
        CGAffineTransform(a:m[0],b:m[1],c:m[2],d:m[3],tx:m[4],ty:m[5])
    }
    var body:some View {
        let world=NativeRoute.all[route]?.world==true
        let width:CGFloat=world ? 358:331
        let height:CGFloat=world ? 741:500
        let drawing=Self.drawing(route)
        VStack(spacing:4) {
            if let drawing,!drawing.draw.isEmpty {
                // Se resuelve el atlas en el hilo principal, fuera de la pasada de dibujo.
                let layers=drawing.draw.compactMap{ layer -> (Layer,CGImage)? in
                    let picture=layer.name=="PICTURE_PREVIEW" && !image.isEmpty
                    guard let cg=SelectorArt.crop(picture ? image:layer.texture,picture ? [0,0,1,1]:layer.tile) else {return nil}
                    return (layer,cg)
                }
                Canvas { context,size in
                    let factor=min(size.width/width,size.height/height)
                    context.translateBy(x:(size.width-width*factor)/2,y:0)
                    context.scaleBy(x:factor,y:factor)
                    for (layer,cg) in layers {
                        var local=context
                        for clip in layer.clips {
                            let path=Path(CGRect(x:0,y:0,width:clip[6],height:clip[7]))
                            local.clip(to:path.applying(transform(clip)))
                        }
                        local.concatenate(transform(layer.matrix))
                        let c=layer.rgba
                        local.opacity=c[3]
                        local.addFilter(.colorMultiply(Color(.sRGB,red:c[0],green:c[1],blue:c[2])))
                        local.draw(Image(decorative:cg,scale:1),in:CGRect(x:0,y:0,width:layer.size[0],height:layer.size[1]))
                    }
                }.clipped().overlay {
                    if let session,let node=NativeRoute.all[route]?.closeNode {
                        GeometryReader { proxy in
                            let factor=min(proxy.size.width/width,proxy.size.height/height)
                            let rect=RecipeClose.bounds(drawing,node)
                            let x=(proxy.size.width-width*factor)/2
                            RecipeClose(name:route,node:node,session:session,embedded:rect != nil)
                                .position(x:rect.map{x+$0.midX*factor} ?? (proxy.size.width-24),
                                          y:rect.map{max(14,$0.midY*factor)} ?? 20)
                        }
                    }
                }
                Text(tr("Capas de la receta · \(layers.count) dibujadas · \(drawing.deferred.count+drawing.draw.count-layers.count) pendientes"))
                    .font(.caption).foregroundStyle(dim)
            } else {
                if let session,let node=NativeRoute.all[route]?.closeNode {
                    RecipeClose(name:route,node:node,session:session)
                }
                Text(tr(drawing==nil ? "No se pudo leer la receta":"La receta carece de capas estáticas visibles."))
                    .foregroundStyle(amber)
            }
        }.frame(width:348,height:560)
    }
}

extension NativeRoute {
    var closeNode:String? {
        guard registration?.world==true else {return nil}
        return buttons.first {button in
            button.name=="CLOSE_BUTTON" && button.receivers.contains{
                $0.method=="OnCloseButtonClicked" && $0.calls.contains("FrostpunkUIPanelControllerBase::Close")
            }
        }?.node
    }
}

// El área de clic sigue las capas originales ya proyectadas. El visor conserva la sesión
// cuando el creador cierra la ficha, de modo que puede volver a la misma selección.
struct RecipeClose:View {
    struct Tree:Decodable {
        struct Node:Decodable {let children:[String]}
        let nodes:[String:Node]
    }
    static let children:[String:Set<String>] = {
        let path=EditorRuntime.cache.appendingPathComponent("PanelArt/Tree.json")
        guard let data=try? Data(contentsOf:path,options:.mappedIfSafe),
              let tree=try? JSONDecoder().decode(Tree.self,from:data) else {return [:]}
        var result=[String:Set<String>]()
        for route in NativeRoute.all.values {
            if let key=route.closeNode,let node=tree.nodes[key] {result[key]=Set(node.children)}
        }
        return result
    }()
    static func bounds(_ drawing:RecipeSurface.Drawing,_ node:String)->CGRect? {
        guard let layers=children[node] else {return nil}
        var area=CGRect.null
        for part in drawing.draw where layers.contains(part.id) {
            let m=part.matrix
            let rect=CGRect(x:0,y:0,width:part.size[0],height:part.size[1])
            area=area.union(rect.applying(CGAffineTransform(a:m[0],b:m[1],c:m[2],d:m[3],tx:m[4],ty:m[5])))
        }
        return area.isNull ? nil:area
    }
    let name,node:String
    @ObservedObject var session:PanelSession
    var embedded=false
    @State private var hovering=false
    var body:some View {
        Button {session.closed=true} label:{
            ZStack {
                if !embedded {
                    if let layers=Self.children[node],let parts=RecipeSurface.drawing(name)?.draw,
                       let icon=parts.first(where:{layers.contains($0.id) && $0.name=="X ico"}) {
                        SelectorArt.sprite(icon.texture,icon.tile,32,20)
                    } else {Image(systemName:"xmark.circle.fill").font(.title3)}
                }
                RoundedRectangle(cornerRadius:4).stroke(hovering ? ice:.clear,lineWidth:1)
            }.frame(width:32,height:24).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover{hovering=$0}.accessibilityLabel(tr("Cerrar ficha"))
            .help(tr("Cerrar ficha")).trialTarget("Cerrar ficha")
    }
}
