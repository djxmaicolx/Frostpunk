import SwiftUI

struct RecipeButton:View {
    struct Layer:Decodable {
        let node,texture:String
        let tile:[Int]
        let rect,color:[CGFloat]
        let blur:Bool
    }
    struct Definition:Decodable {
        let rect:[CGFloat]
        let states:[String:[Layer]]
    }
    static let definitions:[String:Definition]=OriginalRecord.read("PanelArt/ButtonLayers")
    let info:Definition
    let selected:Bool
    let label:String
    let action:()->Void
    var help:String?=nil
    @State private var hovering=false

    private struct Appearance:ButtonStyle {
        let info:Definition
        let selected,hovering:Bool
        @Environment(\.isEnabled) var enabled
        func makeBody(configuration:Configuration)->some View {
            let state=(!enabled ? "DISABLED":configuration.isPressed ? "PRESSED":hovering ? "HIGHLIGHTED":"ENABLED")
            let items=info.states[(selected ? "SELECTED_":"UNSELECTED_")+state] ?? []
            return ZStack(alignment:.topLeading) {
                configuration.label
                ForEach(items,id:\.node) { layer in
                    // El desenfoque de la escena necesita el framebuffer del motor.
                    if !layer.blur {
                        let box=layer.rect
                        let c=layer.color
                        SelectorArt.sprite(layer.texture,layer.tile,abs(box[2]),abs(box[3]))
                            .colorMultiply(Color(.sRGB,red:c[0],green:c[1],blue:c[2]))
                            .opacity(c[3])
                            .scaleEffect(x:box[2]<0 ? -1:1,y:box[3]<0 ? -1:1,anchor:.topLeading)
                            .offset(x:box[0],y:box[1])
                    }
                }
            }.frame(width:info.rect[2],height:info.rect[3],alignment:.topLeading).contentShape(Rectangle())
        }
    }
    var body:some View {
        Button(action:action) {Color.clear.frame(width:info.rect[2],height:info.rect[3]).contentShape(Rectangle())}
            .buttonStyle(Appearance(info:info,selected:selected,hovering:hovering))
            .onHover {hovering=$0}
            .trialTarget(label).accessibilityLabel(tr(label)).help(tr(help ?? label))
            .offset(x:info.rect[0],y:info.rect[1])
    }
}

extension PlayerCard {
    @ViewBuilder func recipeButton(_ method:String,_ label:String,selected:Bool=false,action:@escaping ()->Void)->some View {
        if let route,route.registration != nil,
           let button=route.buttons.first(where:{$0.receivers.contains{$0.method==method}}),
           let info=RecipeButton.definitions[button.node] {
            let tip=button.name=="DECONSTRUCT_BUTTON" ? button.pointer?.help("UI/Buttons/Dismantle"):nil
            RecipeButton(info:info,selected:selected,label:label,action:action,help:tip)
        }
    }
    var workControls:some View {
        ZStack(alignment:.topLeading) {
            let hold=live?.paused ?? session.workOnHold
            if let live {
                VStack(spacing:10) {
                    Text(tr(live.dismantling ? "Desmontaje":"Construcción")).bold()
                    ProgressView(value:min(1,max(0,live.progress)))
                    let remaining=live.efficiency>0 ? Int(ceil((1-live.progress)*live.workMinutes/live.efficiency-1e-8)):0
                    Text(tr(remaining>0 ? String(remaining)+" min al ritmo actual":"En espera")).monospacedDigit()
                }.frame(width:276).offset(x:22,y:22)
                VStack(spacing:5) {
                    if !live.dismantling {
                        Text(tr("Reserva de obra")).bold()
                        Text(tr(live.costs.keys.sorted().map{String(live.costs[$0]!)+" "+(resources[$0] ?? $0)}.joined(separator:" · ")))
                    }
                    if (live.plan.phase ?? 0)>0 && !live.dismantling {
                        Text(tr("Personal asignado · "+String(live.staff)+" / "+String(live.limit)))
                    } else {Text(tr("Obreros · "+String(live.builders)+"    Ingenieros · "+String(live.specialists)))}
                }.font(.callout).frame(width:276).offset(x:22,y:166)
            }
            recipeButton("OnCancelButtonClicked","Cancelar obra") {
                if let owner {owner.order(unit,.cancel);session.selectPage(0)}
                else {session.work(false)}
            }
            recipeButton("OnHoldButtonToggled",hold ? "Reanudar":"Pausar",selected:hold) {
                if let owner {owner.order(unit,.hold(!hold))}
                else {session.workOnHold.toggle()}
            }
        }.frame(width:331,height:242,alignment:.topLeading)
    }
}
