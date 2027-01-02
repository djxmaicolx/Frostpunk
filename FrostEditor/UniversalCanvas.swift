import SwiftUI

struct CanvasLine: View {
    enum Role { case heading, story, answer, detail }
    let prompt:String, text:Binding<String>, role:Role
    @FocusState private var focused:Bool
    @State private var hot=false
    init(_ prompt:String,_ text:Binding<String>,_ role:Role = .detail) {
        self.prompt=prompt;self.text=text;self.role=role
    }
    private var font:Font {
        switch role {
        case .heading:return .custom("Baskerville-SemiBold",size:26)
        case .answer:return .custom("Baskerville-SemiBold",size:17)
        case .story:return .system(size:15)
        case .detail:return .system(size:13,weight:.medium)
        }
    }
    var body:some View {
        let active=focused || hot
        TextField(prompt,text:text,prompt:Text(prompt).foregroundColor(ice.opacity(0.85)),axis:.vertical)
            .textFieldStyle(.plain).font(font).foregroundStyle(.white)
            .lineLimit((role == .story ? 2:1)...12).lineSpacing(2)
            .focused($focused).accessibilityLabel(prompt).help(prompt)
            .multilineTextAlignment(role == .answer ? .center:.leading)
            .padding(.horizontal,role == .answer ? 20:4).padding(.vertical,role == .answer ? 8:4)
            .background {
                if role == .answer {
                    GamePlate(color:active ? treeGold:ice,fill:active ? treeGold.opacity(0.22):ice.opacity(0.13))
                } else {
                    Rectangle().fill(active ? ice.opacity(0.09):.clear)
                        .overlay(alignment:.bottom) {
                            Rectangle().fill(active ? treeGold:ice.opacity(0.27)).frame(height:1)
                        }
                }
            }.onHover {hot=$0}
    }
}

struct CanvasScene<Content:View>:View {
    var image:String = "landscape"
    @ViewBuilder var content:()->Content
    var body:some View {
        VStack(alignment:.leading,spacing:10,content:content)
            .padding(16).frame(maxWidth:.infinity,alignment:.leading)
            .background {
                GameSurface(texture:image,strength:0.78)
                    .overlay(LinearGradient(colors:[ink.opacity(0.45),ink.opacity(0.82),treeBlack.opacity(0.96)],startPoint:.top,endPoint:.bottom))
            }
            .overlay(Rectangle().strokeBorder(ice.opacity(0.28)).allowsHitTesting(false))
            .shadow(color:.black.opacity(0.3),radius:6,y:3)
    }
}

struct CanvasStock:View {
    @Binding var resource:String
    @Binding var amount:Int
    var rewardOnly=false
    var body:some View {
        HStack(spacing:6) {
            let icons=["Madera":"wood","Carbón":"coal","Acero":"steel","Alimentos crudos":"raw_food"]
            GameIcon(name:icons[resource] ?? "shippingbox",size:22)
            Text(amount == 0 ? authorText("Sin cambio","No change") :
                    (amount>0 ? authorText("Recibes","Receive"):authorText("Gastas","Spend")))
            TextField(tr("Cantidad"),value:$amount,format:.number.grouping(.never))
                .textFieldStyle(.plain).monospacedDigit().multilineTextAlignment(.trailing)
                .frame(width:54).padding(3).background(ice.opacity(0.12))
            Stepper(tr("Cantidad"),value:$amount,in:(rewardOnly ? 0 : -9999)...9999).labelsHidden()
            Picker(tr("Recurso"),selection:$resource) {
                ForEach(CampaignEpisode.amounts.keys.sorted(),id:\.self) {key in
                    Text(UniversalStory.stockNames[key] ?? tr(key)).tag(key)
                }
            }.labelsHidden().fixedSize()
        }.foregroundStyle(treeGold).frame(maxWidth:.infinity)
    }
}
