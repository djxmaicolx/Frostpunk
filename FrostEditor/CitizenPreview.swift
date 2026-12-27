import SwiftUI

// El encabezado original contiene cadenas de diseño. Un nombre de prueba solo existe en
// esta sesión de la ficha. Las relaciones personales requieren una población con identidad.
struct CitizenHeader:View {
    @ObservedObject var session:PanelSession
    let original:String
    let route:NativeRoute?
    @FocusState private var focused:Bool
    var name:String {session.previewName.isEmpty ? original:session.previewName}
    var canRename:Bool {
        route?.handles("EDIT_NAME_BUTTON","OnEditNameButtonClicked")==true &&
        route?.widgets["CITIZEN_HEADER"]?.contains{$0.name=="ENTITY_NAME_INPUT" && !$0.hidden}==true
    }
    var body:some View {
        VStack(spacing:12) {
            SelectorArt.caption("CIUDADANO",13)
            if session.editingName {
                TextField(tr("Nombre en la vista previa"),text:$session.draftName)
                    .focused($focused).textFieldStyle(.roundedBorder)
                    .onSubmit{session.finishName(true)}
                    .onExitCommand{session.finishName(false)}
                    .onAppear{focused=true}
                HStack {
                    Button(tr("Cancelar")){session.finishName(false)}.trialTarget("Cancelar nombre")
                    Button(tr("Confirmar")){session.finishName(true)}.trialTarget("Confirmar nombre")
                        .disabled(session.draftName.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }.buttonStyle(.bordered)
            } else {
                Button {
                    session.draftName=name
                    session.editingName=true
                } label:{
                    HStack { SelectorArt.caption(name,15);Image(systemName:"pencil") }
                        .frame(width:290,height:35).background(SelectorArt.bar(294,35)).contentShape(Rectangle())
                }.disabled(!canRename).trialTarget("Editar nombre").help(tr("Editar nombre en la vista previa"))
                if !session.previewName.isEmpty {
                    Button(tr("Restaurar nombre")){session.previewName=""}.trialTarget("Restaurar nombre")
                }
            }
            Text(tr("El nombre se conserva solo en la vista previa.")).font(.caption).foregroundStyle(dim)
        }.padding(.horizontal,10)
    }
}

struct CitizenDetails:View {
    let key:String
    let source:BuildingSource
    var body:some View {
        let edges=OriginalRecord.index[key]?.edges ?? []
        let appearances=edges.filter{$0[0]=="Apariencia de ciudadano"}
        let uses=Set(edges.filter{$0[0]=="Uso en plantilla"}.map{$0[1]}).sorted()
        ScrollView {
            VStack(alignment:.leading,spacing:9) {
                Text(tr("Plantilla")).bold()
                Text(tr(source.template)).textSelection(.enabled)
                if !appearances.isEmpty {
                    Text(tr("Apariencia declarada")).bold()
                    ForEach(appearances.indices,id:\.self) {i in
                        Text(tr(appearances[i][1]+" · "+(OriginalRecord.index[appearances[i][2]]?.name ?? appearances[i][2])))
                    }
                }
                if !uses.isEmpty {
                    Text(tr("Referencias")).bold()
                    ForEach(uses,id:\.self) { value in Text(tr(value)) }
                }
                Divider()
                Text(tr("Salud, vivienda, empleo y familia requieren una persona concreta de la ciudad."))
                    .foregroundStyle(dim)
            }.font(.callout).padding(12).frame(width:303,alignment:.leading)
        }
    }
}

// Cada fila lleva la identidad completa de la plantilla consultada. El grupo no crea habitantes.
struct CitizenSelection:View {
    let ids:Set<String>
    let select:(String)->Void
    static let route="MULTIPLE_CITIZENS"
    static func admits(_ id:String)->Bool {
        OriginalRecord.index[id]?.edges.contains(["Selección condicional","Dos o más agentes","UI-"+route])==true
    }
    static func ready(_ ids:Set<String>)->Bool {
        ids.count>=2 && ids.allSatisfy(admits) && NativeRoute.all[route]?.handles("BUTTON_SELECT","OnSelectButtonClicked")==true
    }
    var body:some View {
        let header=NativeRoute.all[Self.route]?.widgets["CITIZEN_LIST"]?.first{$0.name=="TAB_TITLE_DUMMY"}?.text
        ZStack {
            SelectorArt.frame(3,SelectorArt.plate)
            SelectorArt.frame(6,SelectorArt.edge)
            VStack(spacing:10) {
                SelectorArt.caption(header ?? "Lista de ciudadanos",16)
                Text(tr("Selección de plantillas · "+String(ids.count))).foregroundStyle(ice)
                ScrollView {
                    VStack(spacing:5) {
                        ForEach(ids.sorted(),id:\.self) {id in
                            let name=OriginalRecord.index[id]?.name ?? id
                            Button {select(id)} label:{
                                HStack {
                                    Text(tr(name)).lineLimit(1)
                                    Spacer()
                                    Image(systemName:"arrow.right")
                                }.padding(.horizontal,12).frame(width:286,height:34)
                                    .background(SelectorArt.bar(286,34)).contentShape(Rectangle())
                            }.trialTarget("Elegir "+id).help(id)
                        }
                    }
                }
            }.frame(width:296,height:418)
        }.buttonStyle(.plain).frame(width:348,height:560)
    }
}
