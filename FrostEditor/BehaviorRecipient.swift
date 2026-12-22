import Foundation

// La consulta nunca crea borradores. Solo la confirmación vincula una base
// construible al destinatario que abrió el selector, no a otra selección.
enum BehaviorRecipient {
    case type(String), model(String)

    func title(_ s:Studio)->String {
        switch self {
        case .type:
            if let type=s.currentType {
                if !type.title.isEmpty {return type.title}
                if let asset=s.extra.assets.first(where:{$0.id==type.asset}) {return asset.name}
            }
        case .model(let id):if let asset=s.extra.assets.first(where:{$0.id==id}) {return asset.name}
        }
        return "Edificio nuevo"
    }
    func notice(_ s:Studio)->String {
        if case .type=self,let t=s.currentType,!t.base.isEmpty {
            return "Sustituye la función, los costes y las reglas de construcción. Conserva tu modelo, nombre, descripción y lógica adicional."
        }
        return "El editor enlaza la función, la ficha y las reglas del original. Puedes ajustar la construcción después."
    }
}

extension Studio {
    func behaviorChoices(_ query:String,category:String)->[String] {
        engine.buildings.keys.sorted{ (items[$0]?.name ?? "",$0)<(items[$1]?.name ?? "",$1) }.flatMap { key -> [String] in
            guard category.isEmpty || items[key]?.category==category,let source=engine.buildings[key] else {return []}
            return source.variants.compactMap { variant in
                let id=OriginalRecord.identity(key,variant.scenario)
                guard let row=OriginalRecord.index[id],query.isEmpty || row.matches(query,id:id) else {return nil}
                return id
            }
        }
    }

    func canApplyBehavior(_ key:String,to recipient:BehaviorRecipient)->Bool {
        guard !busy,let row=OriginalRecord.index[key] else {return false}
        let base=row.base.isEmpty ? key:row.base
        guard OriginalRecord.identity(base,row.variant)==key,engine.buildings[base]?.variant(row.variant) != nil,
              items[base] != nil else {return false}
        switch recipient {
        case .type(let id):
            guard let t=currentType,t.id==id else {return false}
            return t.base != base || (t.scenario ?? "") != row.variant
        case .model(let id):
            return extra.definitions.count<16 && binaries[id] != nil && extra.assets.contains{$0.id==id && !$0.png}
        }
    }

    func applyBehavior(_ key:String,to recipient:BehaviorRecipient)->Bool {
        guard canApplyBehavior(key,to:recipient),let row=OriginalRecord.index[key] else {return false}
        let base=row.base.isEmpty ? key:row.base
        let scenario=row.variant.isEmpty ? nil:row.variant
        var definitions=extra.definitions
        var type:BuildingType
        switch recipient {
        case .type(let id):
            guard let i=definitions.firstIndex(where:{$0.id==id}) else {return false}
            let previous=definitions[i]
            type=previous
            applyBase(base,scenario:scenario,to:&type)
            type.title=previous.title
            type.description=previous.description
            definitions[i]=type
        case .model(let id):
            type=BuildingType()
            type.asset=id
            applyBase(base,scenario:scenario,to:&type)
            definitions.append(type)
        }
        extra.types=definitions
        openType(type)
        return true
    }
}