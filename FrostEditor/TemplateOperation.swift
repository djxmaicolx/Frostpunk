import SwiftUI

struct TemplateOperation:View {
    @ObservedObject var s:Studio
    @ObservedObject var session:PanelSession
    let code:String
    @Binding var draft:UniversalBuilding.Draft
    let limit:Int?
    var engineers:Int {min(session.engineers,session.staff)}
    private var fields:[Field] {
        s.items[draft.id].map{UniversalBuilding.fields($0,code)} ?? []
    }
    private func rule(_ label:String)->some View {
        HStack {
            Divider().frame(height:1).frame(maxWidth:.infinity).background(ice.opacity(0.55))
            SelectorArt.caption(label.uppercased(),9)
            Color.white.opacity(0.5).frame(width:17,height:1)
        }
    }
    private func field(_ f:Field)->some View {
        let key=f.key(draft.id)
        return HStack(spacing:6) {
            TemplateResource(resource:f.resource=="hours" ? "clock":f.resource,size:21)
            SelectorArt.caption(f.title,11)
            Spacer(minLength:0)
            SceneText(value:Binding(get:{draft.values[key] ?? ""},set:{draft.values[key]=$0}),
                      label:tr(f.title),size:15,bold:true,limit:1)
                .frame(width:78).sceneRect("quantity."+f.resource)
        }.padding(.horizontal,16)
    }
    private func staff(_ role:String,_ second:Bool,_ total:Int)->some View {
        let count=second ? engineers:session.staff-engineers
        func change(_ n:Int) {
            if second {session.engineers=n}
            session.assign(session.staff-count+n,limit:total)
        }
        return HStack(spacing:2) {
            SelectorArt.caption(role,10).frame(width:81)
            SelectorArt.command("NING.",41,active:count>0){change(0)}
            SelectorArt.command("−1",33,active:count>0){change(count-1)}
            SelectorArt.caption(String(count),12).frame(width:26)
            SelectorArt.command("+1",33,active:session.staff<total){change(count+1)}
            SelectorArt.command("MÁX.",41,active:session.staff<total){change(count+total-session.staff)}
        }
    }
    private var production:some View {
        VStack(spacing:6) {
            rule("Recursos")
            Button {session.recipeOpen.toggle()} label:{
                Group {
                    if draft.id=="925cc17cc4c067ae0248aaef7ff14ed5" {
                        SelectorArt.sprite("resources_icons2",[1,0,4,4],35,35,.white)
                    } else {
                        TemplateResource(resource:fields.first{$0.group=="production"}?.resource ?? "",size:30)
                    }
                }
                    .frame(width:57,height:57).background(GamePlate(color:ice,fill:ink))
                    .contentShape(Rectangle())
            }.sceneRect("recipe").help(tr(s.items[draft.id]?.name ?? "Receta"))
            if let limit {
                rule("Mano de obra")
                SelectorArt.caption("\(session.staff) / \(limit)",13)
                if draft.id=="925cc17cc4c067ae0248aaef7ff14ed5" {
                    staff("Trabajadores",false,limit)
                    staff("Ingenieros",true,limit)
                } else {staff("Personal",false,limit)}
            }
        }
    }
    var details:some View {
                VStack(spacing:4) {
                    SelectorArt.caption((s.items[draft.id]?.name ?? "").uppercased(),12)
                    if session.staff==0 && limit != nil {
                        Text(tr("Requiere la presencia de al menos 1 trabajador(es).")).font(.caption).foregroundStyle(.red)
                    }
                    ForEach(["production","consumption"],id:\.self) {group in
                        let rows=fields.filter{$0.group==group}
                        if !rows.isEmpty {
                            SelectorArt.caption(groups[group] ?? group)
                            ForEach(rows,id:\.resource) {field($0)}
                        }
                    }
                }.padding(9).background(GamePlate(color:ice,fill:Color.black.opacity(0.95)))
                    .frame(width:311).fixedSize(horizontal:false,vertical:true)
    }
    private var steam:some View {
        HStack(spacing:8) {
            VStack(spacing:9) {
                ForEach((1...4).reversed(),id:\.self) {i in
                    SelectorArt.caption("Nivel de vapor".uppercased()+" "+String(i),9)
                        .frame(width:118,height:27).background(SelectorArt.bar(119,31)).opacity(i==1 ? 1:0.48)
                }
                SelectorArt.caption("APAGAR",10).frame(width:118,height:25).background(SelectorArt.bar(119,31))
            }
            VStack {
                SelectorArt.sprite("varioushudpanelsatlas",[15,15,24,24],26,38,.white)
                Capsule().fill(ice.opacity(0.3)).frame(width:5,height:137)
                SelectorArt.caption("0%")
            }
            VStack(spacing:7) {
                SelectorArt.caption("SOBRERRENDIMIENTO",9)
                ProgressView(value:0.0).frame(width:125)
                SelectorArt.caption("Necesitas")
                HStack(spacing:2) {
                    TemplateResource(resource:"coal",size:21)
                    SceneText(value:$draft.systemValue,label:tr("Carbón"),size:17,bold:true,limit:1)
                        .frame(width:62).sceneRect("system")
                }
                SelectorArt.caption("para encender el generador.")
                rule("Alcance")
                HStack(spacing:3) {
                    ForEach(0..<4,id:\.self) {i in
                        Button {session.heat=i} label:{
                            VStack {
                                SelectorArt.sprite("economy_panel_atlas",[7,12,8,16],30,19,session.heat==i ? treeGold:ice)
                                SelectorArt.caption(String(i+1))
                            }
                        }
                    }
                }
                SelectorArt.command("Espectro de temperatura",139){session.overlay.toggle()}
                if session.overlay {SelectorArt.caption("Alcance "+String(session.heat+1))}
            }
        }.frame(width:310)
    }
    var body:some View {
        if code=="T38" {steam}
        else if code=="T25" || code=="T37" {production}
        else {
            VStack(spacing:7) {
                    if code=="T24" {
                        Image(systemName:"hammer.fill")
                        SelectorArt.caption(session.workOnHold ? "Obra en pausa":"EN CONSTRUCCIÓN…",13)
                        ProgressView(value:0.0).frame(width:269)
                        ForEach(fields.filter{$0.resource=="hours"},id:\.resource){field($0)}
                        rule("Construcción")
                        ForEach(fields.filter{$0.resource != "hours"},id:\.resource){field($0)}
                        SelectorArt.command(session.workOnHold ? "Reanudar":"Pausar",101){session.workOnHold.toggle()}
                    } else if code=="T20" || code=="T36" {
                        rule(code=="T20" ? "Construcción":"Recursos")
                        HStack {
                            TemplateResource(resource:code=="T20" ? "clock":"raw_food",size:31)
                            SelectorArt.caption(code=="T20" ? "Horas de construcción del pozo":"Comida cruda por salida",12)
                            SceneText(value:$draft.systemValue,label:tr("Cantidad"),size:16,bold:true,limit:1)
                                .frame(width:70).sceneRect("system")
                        }
                    } else {
                        rule(groups[fields.first?.group ?? ""] ?? "Recursos")
                        ForEach(fields,id:\.resource){field($0)}
                    }
            }.frame(width:307).padding(.top,7)
        }
    }
}
