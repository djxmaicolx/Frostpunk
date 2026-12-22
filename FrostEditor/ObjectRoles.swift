import SwiftUI

struct RoleEditor: View {
    @ObservedObject var s: Studio
    let original: Placed
    @Binding var object: Placed

    private var buildings: [String] {
        s.items.keys.filter { s.items[$0]?.category != "Recetas" && !ObjectRole.homes.contains($0) }
            .sorted { s.items[$0]!.name.localizedStandardCompare(s.items[$1]!.name) == .orderedAscending }
    }
    private func assign(_ kind: ObjectRole.Kind?, _ template: String = "") {
        var next = object
        let role = kind.map { ObjectRole(kind:$0, template:template) }
        if next.role == role { return }
        next.role = role
        next.previewScenario=nil
        next.polar = nil
        next.amount = 1
        if let kind {
            next.solid = [.building,.housing,.generator,.resource].contains(kind)
        } else {
            next.solid = !["Ambiente","Jugabilidad"].contains(s.engine.assets[next.asset]?.group ?? "")
        }
        object = next
    }
    private func select(_ kind: ObjectRole.Kind?) {
        switch kind {
        case .resource: assign(kind,"Wood")
        case .housing: assign(kind,ObjectRole.house)
        case .building: assign(kind,buildings.first { ObjectRole.plots[$0] != nil } ?? "")
        default: assign(kind)
        }
    }
    @ViewBuilder private var choices: some View {
        let kind = object.role?.kind
        Picker("Función",selection:Binding(get:{object.role?.kind},set:select)) {
            Text("Original").tag(ObjectRole.Kind?.none)
            ForEach(ObjectRole.Kind.allCases,id:\.self) { k in
                Label(k == .generator ? "Sustituir generador central" : k.rawValue,systemImage:k.icon).tag(Optional(k))
            }
        }
        if kind == .resource || kind == .housing || kind == .building {
            let ids = kind == .resource ? initialStock.keys.sorted() : kind == .housing ? ObjectRole.homes : buildings
            Picker(kind == .resource ? "Material" : "Plantilla",selection:Binding(
                get:{ object.role?.template ?? "" },set:{ assign(kind,$0) })) {
                ForEach(ids,id:\.self) { id in
                    let local = kind == .resource ? !ObjectRole.gatherable.contains(id) : kind == .building && ObjectRole.plots[id] == nil
                    Text((initialStock[id] ?? s.items[id]?.name ?? id) + (local ? " · solo diseño" : "")).tag(id)
                }
            }
        }
    }
    @ViewBuilder private var building: some View {
        if let id = object.buildingID, let item = s.items[id] {
            Text(item.name + (ObjectRole.homes.contains(id) ? " · 10 plazas" : "")).bold()
            ForEach(item.fields.indices,id:\.self) { i in
                let field = item.fields[i]
                if field.group == "construction" {
                    let delta = s.project.mods.values.compactMap { $0.changes[field.key(id)] }.first
                    HStack { Text(field.title); Spacer(); Text(number(delta?.after ?? field.base)) }
                }
            }
            if item.visible {
                Button("Ver plantilla de edificio") { s.selectItem(id) }.disabled(original != object)
                    .help("Los cambios en Edificios y recetas afectan a toda la plantilla.")
            }
            if object.lot(s.engine.construction.lots) == nil {
                Text("Posición libre. Esta plantilla no tiene sector verificado.").foregroundStyle(dim)
            }
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:7) {
            Text("FUNCIÓN EN EL MAPA").captionStyle()
            choices
            if object.role?.kind == .generator || object.buildingID == BuildingType.hub {
                Text("Emisor de calor adicional · sobre una calle, con la central encendida. Cada unidad tiene su horario y consumo.").foregroundStyle(ice)
                Button("Crear emisor y desactivar instancia") { s.createEmitter(from:object) }
                    .disabled(original != object || s.extra.definitions.count >= 16 || s.extra.locked.contains(object.id))
                Text(s.binaries[object.asset] == nil ? "Usa el modelo de Caldera de vapor." : "Conserva el modelo importado. Se construye en partida.").font(.caption)
            }
            if object.role == nil {
                Text(object.roleTitle(s.engine)+" · modelo original").foregroundStyle(ice)
            } else if let role = object.role {
                switch role.kind {
                case .housing, .building:
                    if object.lot(s.engine.construction.lots) != nil {
                        Text(object.polar == nil ? "Aplica la función y ajusta el edificio a un sector. Comprueba el acceso por calle antes de exportar." : "Se exporta el edificio con este modelo y su sector.")
                            .foregroundStyle(object.polar == nil ? amber : ice)
                    }
                case .resource:
                    Text(ObjectRole.gatherable.contains(role.template) ? "Pila recolectable con la cantidad indicada." : "Solo diseño. Este material carece de una pila compatible.")
                case .generator:
                    Text("Sustituye el modelo del generador estándar en el centro. Los generadores especiales quedan excluidos.")
                default:
                    Text("Malla estática sin la función original. Para vías transitables usa Calles.")
                }
            }
            building
            if object.role?.kind == .generator {
                Text("Centro de la malla · " + number(s.grid.distance(object.pos)) + " m")
                Button("Situar en el centro") { object.pos = s.grid.center; object.elevation = 0 }
                if let anchor = s.city.landmarks.first(where: { $0.name == "Generador" }) {
                    Button("Mover generador original aquí…") {
                        if dialog("¿Mover el generador?", "Se modificará la posición inicial. El modelo asignado debe coincidir con el centro. Puedes restaurar la posición en Inicio.", "Mover") {
                            s.updateDesign { $0.anchors[anchor.id] = object.pos }
                        }
                    }.disabled(original != object || (s.design.anchors[anchor.id] ?? anchor.pos) == object.pos)
                }
            }
            if original.role != object.role && original.polar != nil {
                Text("Al cambiar la función se libera el sector. Si la huella cruza una calle, mueve el objeto o desactiva la comprobación de colisiones.").fixedSize(horizontal:false,vertical:true)
            }
            if original.role != object.role {
                Button("Aplicar función y propiedades") { s.replaceObject(object) }.buttonStyle(.borderedProminent)
            }
        }.font(.caption).padding(10).card()
    }
}
