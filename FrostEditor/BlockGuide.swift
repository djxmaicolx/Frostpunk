import SwiftUI

enum BlockStarter: String, CaseIterable {
    case winter = "Primer invierno"
    case colony = "Ciudad con suministros"
    case weather = "Cambio de temperatura"
    case low = "Aviso de escasez"
    case research = "Investigar la baliza"
    case button = "Botón con contador"
    case production = "Producción periódica"
    case building = "Coste de construcción"
    var icon:String {
        switch self {
        case .winter:return "snowflake"
        case .colony:return "map"
        case .weather:return "thermometer.snowflake"
        case .low:return "exclamationmark.triangle"
        case .research:return "gearshape.2"
        case .button:return "plus.circle"
        case .production:return "clock"
        case .building:return "hammer"
        }
    }
}

extension BlockSession {
    var starters:[BlockStarter] {
        if let item {
            return (item.costs.isEmpty ? [] : [.building]) + [.button,.production,.low]
        }
        let campaign = studio.city.preset != nil && studio.extra.customGround == nil && studio.extra.campaign == nil
        var choices: [BlockStarter] = []
        if campaign && graph.nodes.count == 1 { choices.append(.winter) }
        if campaign { choices.append(.colony) }
        return choices + [.weather,.low,.research,.button,.production]
    }
    func start(_ starter:BlockStarter) {
        var last: String?
        edit { doc in
            var head = doc.roots.first { doc.nodes[$0]?.type == "ff_start" && doc.nodes[$0]?.fields["OWNER"] == studio.active }
            if head == nil {
                var hat = try catalog.make("ff_start")
                hat.fields["OWNER"] = studio.active
                hat.y = (doc.nodes.values.map(\.y).max() ?? 0) + Double(doc.nodes.count) * 62 + 40
                try doc.insert(hat,at:nil,catalog:catalog)
                head = hat.id
            }
            while let next = head.flatMap({ doc.nodes[$0]?.links["NEXT"] }) { head = next }
            var parent = head!
            func add(_ type:String,_ fields:[String:String] = [:],inner:Bool = false) throws {
                var node = try catalog.make(type)
                node.fields.merge(fields) { _,next in next }
                try doc.insert(node,at:FBSlot(parent:parent,key:inner ? "BODY":"NEXT"),catalog:catalog)
                parent = node.id
            }
            switch starter {
            case .winter:
                try add("ff_map_stock",["RESOURCE":"Wood","VALUE":"125"])
                try add("ff_construction",["BUILDING":"Tent","RESOURCE":"wood","VALUE":"8"])
                try add("ff_production",["BUILDING":"recipe/Canteen_FoodRations_standard","RESOURCE":"food_rations","VALUE":"7"])
                try add("ff_tree_hours")
                try add("ff_on_tick",["VALUE":"60"])
                try add("ff_if_stock",["RESOURCE":"coal","VALUE":"100"],inner:true)
                try add("ff_notify",["VALUE":"Quedan menos de 100 de carbón."],inner:true)
            case .colony:
                try add("ff_map_stock",["RESOURCE":"Wood","VALUE":"125"])
                try add("ff_map_stock",["RESOURCE":"Coal","VALUE":"200"])
                try add("ff_on_create")
                try add("ff_notify",["VALUE":"Los suministros están listos."],inner:true)
            case .weather:
                try add("ff_on_change",["RESOURCE":"temperature"])
                try add("ff_notify",["VALUE":"Ha cambiado la temperatura."],inner:true)
            case .low:
                try add("ff_on_tick",["VALUE":"60"])
                try add("ff_if_stock",["RESOURCE":"coal","VALUE":"100"],inner:true)
                try add("ff_notify",["VALUE":"Quedan menos de 100 de carbón."],inner:true)
            case .research: try add("ff_tree_hours")
            case .button:
                try add("ff_on_button",["VALUE":"Registrar"])
                try add("ff_count",["VALUE":"1"],inner:true)
            case .production:
                try add("ff_on_tick",["VALUE":"60"])
                try add("ff_change",["RESOURCE":"wood","VALUE":"2"],inner:true)
            case .building:
                let keys = options("ff_type_cost","RESOURCE",fields:[:]).map(\.0)
                guard let first = keys.first else { throw FBError("Elige primero el comportamiento nativo del edificio.") }
                try add("ff_type_cost",["RESOURCE":keys.contains("wood") ? "wood":first,"VALUE":"5"])
            }
            last = parent
        }
        if let last { canvas?.select(last,reveal:true) }
    }
}

struct BlockGuide: View {
    @ObservedObject var s:BlockSession
    private var hint: String {
        if let node = s.selected.flatMap({s.graph.nodes[$0]}) {
            if node.isEvent { return "Añade las acciones dentro del hueco. Puedes usar un material por ejecución y hasta dos botones por edificio." }
            if node.type == "ff_change" { return "Un valor positivo añade recursos. Uno negativo los consume. Si falta saldo se detiene la rama." }
            if node.type == "ff_map_technology" { return "Disponible e investigada son propiedades distintas. Activa la disponibilidad antes de darla por investigada." }
            if node.type.hasPrefix("ff_campaign_") { return "Solo afecta a la campaña activa. Pulsa Aplicar al mod y vuelve a Guía para revisar el resultado y exportarlo." }
            if node.type.hasPrefix("ff_tree_") { return "Abre el desplegable para buscar por nombre. Los cambios también se verán en la ficha original al aplicar." }
            if node.type == "ff_if_stock" || node.type == "ff_repeat" { return "Selecciona la condición y pulsa una acción para colocarla dentro. Arrastra para cambiar el orden." }
            if s.catalog.templates[node.type]?.target == "Lua" { return "El HUD y el selector necesitan un controlador propio. Guarda estas salidas en Código por separado." }
        }
        if s.area == .map && s.studio.city.preset == nil { return "En Infinito puedes mover puntos. Los ajustes iniciales están disponibles en campañas." }
        if s.area == .events { return "Elige un evento y pulsa una acción para encajarla dentro. Las condiciones también admiten acciones." }
        if s.area == .stories { return "Busca un evento para ajustar su probabilidad. Elige un dilema para cambiar el texto, el título o la pausa." }
        if s.area == .research { return "Pulsa en el nombre de la tecnología para buscarla. La duración se expresa en horas." }
        if s.area == .laws { return "Puedes activar o desactivar una ley y decidir si se permite firmarla." }
        if s.area == .catalog && s.building != nil { return "Estos valores solo afectan a este tipo de edificio. Para darle una acción, entra en Eventos." }
        if s.area == .catalog { return "Elige un bloque de la izquierda y pulsa sobre el edificio o el recurso para cambiarlo. Las recetas se programan con Producción y Consumo." }
        return "Pulsa un bloque para añadirlo a la selección. Cambia sus valores en el lienzo o arrástralo para encajarlo."
    }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:13) {
                if let item = s.item {
                    Text(tr("EDIFICIO PROPIO")).captionStyle()
                    Text(item.blockName).font(.headline)
                    if item.base.isEmpty {
                        Button(tr("Elegir comportamiento…")) { s.studio.openType(item); s.studio.originalSheet=OriginalRequest(id:"",recipient:.type(item.id)) }
                        Text(tr("Elige una función para habilitar sus costes. Puedes guardar la lógica antes de asignarla.")).foregroundStyle(amber)
                    } else { Text(tr(s.studio.items[item.base]?.name ?? "")).foregroundStyle(ice) }
                    Text(tr("La lógica por tipo usa dev1. El ZIP se puede validar en el editor. No lo instales en el juego.")).foregroundStyle(amber)
                } else {
                    if s.studio.extra.campaign != nil {
                        Button(tr("Volver a la guía de campaña")){s.studio.section = .guide}
                        Text(tr("Crea un dilema en Guía para programar su fecha y recompensa en Historias.")).foregroundStyle(ice)
                    }
                    Text(tr("MOD COMPLETO")).captionStyle()
                    Text(tr(s.studio.extra.customTitle ?? s.studio.city.name(s.studio.mode))).font(.custom("Georgia",size:20))
                    Text(tr("El mapa, las historias y las reglas de ciudad comparten este programa.")).foregroundStyle(dim)
                }
                Divider()
                if let node = s.selected.flatMap({s.graph.nodes[$0]}) {
                    Text(tr(s.description(node))).font(.headline).lineLimit(4)
                }
                Text(tr(hint)).foregroundStyle(ice)
                if s.stale {
                    Button(tr("Revisar vínculos…")) { s.confirmDetach() }
                }
                Divider()
                Toggle(EditorLanguage.shared.english ? "Advanced blocks":"Bloques avanzados",isOn:$s.advanced)
                Button(EditorLanguage.shared.english ? "View generated code":"Ver código generado") { s.inspector = 2 }
                Text(tr("AÑADIR AL PROGRAMA")).captionStyle()
                ForEach(s.starters,id:\.self) { starter in
                    Button { s.start(starter) } label: {
                        HStack(spacing:8) {
                            Image(systemName:starter.icon).foregroundStyle(amber).frame(width:17)
                            VStack(alignment:.leading,spacing:4) {
                                Text(tr(starter.rawValue))
                                if starter == .winter {
                                    Text(tr("Mapa, carpas, raciones, baliza y aviso de carbón")).font(.caption).foregroundStyle(ice)
                                }
                            }
                            Spacer()
                            Image(systemName:"plus").foregroundStyle(dim)
                        }.padding(9).background(starter == .winter ? amber.opacity(0.16):soft,in:RoundedRectangle(cornerRadius:5)).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                if let output = s.output {
                    Divider()
                    Text(tr("EN ESTE LIENZO")).captionStyle()
                    if !output.commands.isEmpty { Text(tr("Ajustes del proyecto · \(output.commands.count)")) }
                    if !output.json.isEmpty { Label(tr("Cambios de catálogo"),systemImage:"building.2") }
                    if !output.lab.isEmpty { Label(tr("Programa de eventos"),systemImage:"bolt") }
                }
            }.font(.callout).fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading).padding(14)
        }
    }
}
