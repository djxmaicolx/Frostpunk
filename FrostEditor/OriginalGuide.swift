import Foundation

// Proyección de lectura. Las ramas son relaciones independientes, no pasos
// inventados del motor. Cada conexión conserva el índice exacto de su origen.
struct OriginalGuide {
    enum Branch:String,CaseIterable {
        case start="Se activa con", needs="Necesita", work="Cómo funciona", result="Qué produce", actions="Qué permite"
        case state="Estado", changes="En esta variante", links="Se conecta con", usage="Dónde se usa", art="Aspecto", clues="Por confirmar"
    }
    struct Node {
        let text:String
        let edge:Int?
        let target:String?
    }
    let branches:[Branch]
    let nodes:[Branch:[Node]]
    static let names:[String:String]=[
        "BuildingActivationEventTrigger":"Activación de edificio", "TimeEventTrigger":"Hora programada",
        "ConsoleCommandEventTrigger":"Comando de consola", "PriorityGroupEventTrigger":"Grupo de prioridad",
        "RandomTimeOfDayEventTrigger":"Hora aleatoria", "SequenceSignalEventTrigger":"Señal de secuencia",
        "IntegerComparisonExpression":"Comparar cantidades", "FloatComparisonExpression":"Comparar valores",
        "CurrentScenarioCheckExpression":"Comprobar escenario", "SociotechIsActiveExpression":"Ley activa",
        "BooleanOperationExpression":"Combinar condiciones", "UnlockCheckExpression":"Comprobar desbloqueo",
        "PredefinedBooleanExpressionExpression":"Condición compartida", "SelectEffect":"Seleccionar destinos",
        "PredefinedEffect":"Efecto compartido", "TimedEffect":"Efecto temporizado", "SwitchEffect":"Elegir según condiciones",
        "CreateMessageEffect":"Crear mensaje", "CreateDilemmaEffect":"Plantear dilema", "ChangeResourcesEffect":"Cambiar recursos",
        "ApplyModifierEffect":"Aplicar modificador", "ChangePolicyEffect":"Cambiar política", "ModifyWorldMapEffect":"Modificar Tierrahelada",
        "SetVariableEffect":"Cambiar variable", "StartQuestEffect":"Iniciar misión", "FinishQuestEffect":"Finalizar misión",
        "StartSequenceEffect":"Iniciar secuencia", "AddUnlockEffect":"Desbloquear", "EndGameEffect":"Terminar partida",
        "ResourceGathering":"Recolección", "ResourceExtraction":"Extracción", "Workplace":"Puesto de trabajo",
        "PlaceForAgent":"Plazas", "ExpeditionSending":"Envío de expediciones", "MedicalTreatment":"Tratamiento",
        "Building":"Edificio", "Selection":"Selección", "Production":"Producción", "TechnologyResearch":"Investigación",
        "Required randomization tags":"Requiere", "Allowed randomization tags":"Admite", "enabled":"Activo",
        "True":"Sí", "False":"No", "OnShow":"Al mostrar", "OnHide":"Al ocultar",
        "BUILDING_WORK_SITE":"Obra", "RESOURCE_PROCESSING":"Producción de recursos", "GENERIC_BUILDING":"Edificio",
        "RESIDENTIAL_BUILDING":"Vivienda", "AMBULATORIUM":"Atención médica", "GENERATOR":"Generador",
        "TECHNOLOGY_RESEARCH":"Investigación", "RESOURCE_DEPOT":"Depósito de recursos", "CITIZEN":"Ciudadano",
        "EXPEDITION_SITE":"Lugar de expedición", "SURVIVOR_GROUP":"Supervivientes", "GENERATOR_CONSTRUCTION":"Construcción del generador",
        "OUTPOST_TRANSPORT":"Transporte del puesto", "WORLD_MAP_MARKER":"Marcador de Tierrahelada",
        "DefaultRandomizationPoint":"Punto de sorteo", "t-coast":"Costa", "t-plain":"Llanura",
        "Light type":"Tipo de luz", "Range":"Alcance", "Intensity":"Intensidad", "Life time":"Duración",
        "Spawn rate":"Frecuencia de emisión", "BuildingWork":"Durante la construcción",
        "Sequence":"Secuencia", "Selector":"Elegir rama", "Action":"Acción", "ActionRoot":"Inicio de la acción",
        "CheckBlackboard":"Consultar memoria", "BlackboardWrite":"Actualizar memoria", "CheckCondition":"Comprobar condición",
        "ActionApproachTarget":"Acercarse al objetivo", "ActionSetAgentTarget":"Fijar objetivo", "SendSignal":"Enviar señal",
        "EventActivityEnter":"Al comenzar la actividad", "ActionAnimationPhase":"Fase de animación",
        "SociotechRequirement":"Ley", "SociotechExclusionRequirement":"Exclusión de leyes", "UnlockRequirement":"Desbloqueo",
        "ScenarioRequirement":"Escenario", "TechnologyRequirement":"Investigación", "CompositeRequirement":"Requisito combinado"
    ]
    static func label(_ raw:String)->String {
        let text=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        if let known=names[text] ?? resources[text.lowercased().replacingOccurrences(of:" ",with:"_")] {return known}
        if text.isEmpty || text.hasPrefix("F4-") || text.hasPrefix("0x") || text.hasPrefix("@") {return "Referencia"}
        if text.split(whereSeparator:{!$0.isHexDigit}).contains(where:{$0.count>=32}) {return "Referencia"}
        return String(text.prefix(100)).replacingOccurrences(of:"_",with:" ")
    }
    static func name(_ key:String,_ row:OriginalRecord,_ engine:Engine?)->String {
        if let title=engine?.technologies[key] {return title}
        if row.kind.hasPrefix("society"),let title=TestCityRules.lawTitles[key] {return title}
        if row.kind.hasPrefix("dilemmas"),let field=row.edges.first(where:{$0[0]=="Datos" && ["display","text"].contains($0[1])}),
           let title=TestCityRules.label(field[2]),!title.isEmpty {return label(title)}
        if row.name.hasPrefix("DefaultRandomizationPoint_") {return "Punto de sorteo "+row.name.dropFirst("DefaultRandomizationPoint_".count)}
        let title=label(row.name)
        return title=="Referencia" ? label(row.kind):title
    }

    // El perfil de ciudad ya resuelve las plazas y el producto de extracción.
    // No usar sus costes ni ritmos ajustados por dificultad como valores base.
    private static let rules:TestCityRules? = {
        do {return try TestCityRules.load()}
        catch {NSLog("Guía de comportamiento · %@",error.localizedDescription);return nil}
    }()
    private static let extraction:[String:String] = {
        var products=[String:Set<String>]()
        guard let rules else {return [:]}
        for profiles in rules.profiles.values {
            for profile in profiles {
                for (id,recipe) in profile.recipes where recipe.rate != nil {
                    for output in recipe.outputs {products[id,default:[]].insert(output.key)}
                }
            }
        }
        return products.compactMapValues{$0.count==1 ? $0.first:nil}
    }()
    static func rate(_ key:String,_ row:OriginalRecord)->String? {
        guard row.kind=="blueprints · extraction",let field=row.edges.first(where:{$0[0]=="Datos" && $0[1]=="rate"}),
              field[2].hasSuffix(" · unit 2"),let amount=Double(field[2].split(separator:" ").dropFirst().first ?? "") else {return nil}
        let product=extraction[key].flatMap{resources[$0]}
        return (product.map{$0+" · "} ?? "Extracción · ")+number(amount)+"/h base"
    }

    // Conservar el árbol del lector: una exclusión no es un requisito positivo.
    private static func requirement(_ gate:TestCityRules.Requirement,engine:Engine?)->String {
        if let children=gate.children {
            let values=children.map{requirement($0,engine:engine)}
            let text=values.joined(separator:gate.test=="1" ? " o ":" y ")
            return (gate.test=="2" ? "No se cumple: ":"")+(values.count>1 ? "("+text+")":text)
        }
        guard let id=gate.key,let row=OriginalRecord.index[id] else {return "Condición por confirmar"}
        let title=name(id,row,engine)
        switch gate.test {
        case "Building","BuildingOfCategory":
            guard let count=gate.count,let op=gate.comparison,op==0 || op==1 else {return "Comprobar · "+title}
            let qualifiers=(gate.active==true ? " activos":"")+(gate.constructed==true ? " terminados":"")
            return title+" · "+(op==1 ? "menos de ":"al menos ")+String(count)+qualifiers
        case "technology":return "Investigación · "+title
        case "law":return "Ley · "+title
        case "group":return "Ley incompatible · "+title
        case "scenario":return "Escenario · "+title
        default:return "Desbloqueo · "+title
        }
    }

    init(_ key:String,_ row:OriginalRecord,engine:Engine?) {
        let base=row.base.isEmpty ? key:row.base
        let item=engine?.catalog.objects[base]
        let building=engine?.buildings[base]
        let gates=Self.rules?.plans[key]?.gates ?? []
        var gateIndex=0
        var groups=[Branch:[Node]](),seen=[Branch:Set<String>]()
        func add(_ group:Branch,_ text:String,_ i:Int?=nil,_ target:String?=nil) {
            guard !text.isEmpty,seen[group,default:[]].insert(text+"\0"+(target ?? "")).inserted else {return}
            groups[group,default:[]].append(Node(text:text,edge:i,target:target))
        }
        if let building,let variant=building.variant(row.variant) {
            let costs=variant.costs.keys.sorted().compactMap { resource -> String? in
                guard let value=variant.costs[resource],value>0 else {return nil}
                return number(value)+" "+(resource=="hours" ? "h":resources[resource] ?? resource)
            }
            if !costs.isEmpty {add(.needs,costs.joined(separator:" · "))}
            if let plan=Self.rules?.plans[key] {
                if plan.workforce>0 {add(.work,"Personal: hasta \(plan.workforce)"+(plan.minimum>0 ? " · mínimo \(plan.minimum)":""))}
                if plan.beds>0 {add(.work,"Alojamiento · \(plan.beds) plazas base")}
                if plan.patients>0 {add(.work,"Atención · \(plan.patients) pacientes")}
            }
        }
        for f in item?.fields ?? [] where f.group != "construction" {
            let value=number(f.base)+" "+f.title
            switch f.group {
            case "consumption":add(.needs,value+" por ciclo")
            case "production":add(.result,value+" por ciclo")
            case "capacity":add(.work,"Almacena "+value)
            case "upkeep":add(.needs,value+"/h")
            case "gathering":add(.result,value+"/h base")
            default:break
            }
        }
        if let rate=Self.rate(key,row) {add(.result,rate)}
        for (i,e) in row.edges.enumerated() {
            let group=e[0],field=e[1],value=e[2]
            var first:String {String(value.prefix(while:{$0 != "·"})).trimmingCharacters(in:.whitespaces)}
            func link(_ branch:Branch,_ prefix:String="") {
                for id in OriginalRecord.targets(e,from:key) {
                    guard let destination=OriginalRecord.index[id] else {continue}
                    let title=Self.rate(id,destination) ?? Self.name(id,destination,engine)
                    let suffix=destination.variant.isEmpty ? "":" · "+destination.variant
                    add(branch,prefix+title+suffix,i,id)
                }
            }
            func concept(_ branch:Branch) {
                let kind=first.components(separatedBy:" ").last ?? first
                let title=Self.label(kind)
                // Una expresión puede contener varios destinos anidados. No
                // presentar el primero como si fuera el único efecto declarado.
                let targets=OriginalRecord.targets(e,from:key).filter{!$0.hasPrefix("F4-") && OriginalRecord.index[$0]?.name.contains(kind) != true}
                let dest=targets.count==1 ? targets.first:nil
                let detail=dest.flatMap{ id in OriginalRecord.index[id].map{Self.name(id,$0,engine)} }
                add(branch,title+(detail.map{" · "+$0} ?? ""),i,dest)
            }
            switch group {
            case "Sustitución","Conjunto de escenario":add(.changes,Self.label(field),i)
            case "Evento observado · b7":add(.start,field+" → "+value+" (observado)",i)
            case "Evento":
                if field=="triggers" {concept(.start)}
                else {add(.start,Self.label(field)+" · "+value.components(separatedBy:", ").map(Self.label).joined(separator:", "),i)}
            case "Condición":
                if field=="Requisito",(first=="Visibilidad" || first=="Obra"),gates.indices.contains(gateIndex) {
                    let gate=gates[gateIndex]
                    gateIndex+=1
                    let target=gate.key.flatMap{$0 != key && OriginalRecord.index[$0] != nil ? $0:nil}
                    let prefix=first=="Obra" ? "Para construir: ":"Para mostrar: "
                    add(.needs,prefix+Self.requirement(gate,engine:engine),i,target)
                }
                else if field=="Construcción" || field=="Requisito" {add(.needs,value,i)}
                else if field.hasSuffix("randomization tags") {link(.needs,Self.label(field)+" · ")}
                else if field=="requirements" && first.hasPrefix("operator ") {
                    let prefix=["operator 0":"Todas", "operator 1":"Alguna", "operator 2":"Excluir"][first] ?? "Combinación"
                    let ids=OriginalRecord.targets(e,from:key)
                    let names=ids.compactMap{ id in OriginalRecord.index[id].map{Self.name(id,$0,engine)} }
                    if names.isEmpty || value.components(separatedBy:"operator ").count>2 {add(.needs,"Condición combinada · ver detalles",i)}
                    else {add(.needs,prefix+": "+names.joined(separator:", "),i,ids.count==1 ? ids.first:nil)}
                }
                else if field=="requirements" && value.contains("technology ") {link(.needs,"Investigación · ")}
                else {concept(.needs)}
            case "Acción":
                if field=="Habilidad" {add(.actions,value,i)}
                else if field=="Revelar" {link(.actions,"Revelar · ")}
                else {concept(.actions)}
            case "Estado":
                if field=="Propiedad" {
                    if value.hasPrefix("Personal mínimo") && groups[.work]?.first?.text.hasPrefix("Personal:")==true {continue}
                    add(.state,value.replacingOccurrences(of:" Coal",with:" carbón"),i)
                } else {add(.state,Self.label(field)+": "+Self.label(value),i)}
            case "Production","ResourceExtraction":if field=="Receta" {link(.result,group=="Production" ? "Receta · ":"")}
            case "Building":if field=="Conversión" {link(.actions,"Convertir en · ")}
            case "HuntSending","ExpeditionSending","ResourceGathering","GeneratorConstruction":
                if ["Caza","Envío","Recolección","Paso","Al completar"].contains(field) {add(.work,field+" · "+Self.label(first),i)}
            case "Panel de selección":link(.links,"Ficha · ")
            case "Selección condicional":link(.links,Self.label(field)+" · ")
            case "Elemento de":link(.usage)
            case "Apariencia condicional","Apariencia de ciudadano","Plantilla gráfica","Subreceta usada por":link(.art)
            case "Árbol de tareas":
                let parts=field.components(separatedBy:" · ")
                add(.work,(parts.first ?? "")+" · "+Self.label(parts.last ?? field),i)
            case "Ayuda del puntero":add(.links,"Ayuda · "+Self.label(first),i)
            case "Receptor nativo":if first.contains("::") {add(.links,"Control · "+Self.label(field),i)}
            case "Choices":link(.actions,"Opción · ")
            case "Entrada","Cases","Plantilla":link(.links)
            case "Objetivo","Inicio","Éxito","Fallo","Plazo","Visibilidad":add(.work,group+" · "+Self.label(first),i)
            case "Consumo","Producción":
                if item?.fields.contains(where:{$0.group==(group=="Consumo" ? "consumption":"production")})==true {continue}
                let branch:Branch=group=="Consumo" ? .needs:.result
                let parts=value.components(separatedBy:" / ")
                if parts.count==2,Double(parts[1]) != nil {add(branch,parts[1]+" "+Self.label(parts[0]),i)}
                else {link(branch)}
            case "Datos":
                switch field {
                case "positive","negative":
                    if let text=TestCityRules.label(value) {add(.actions,(field=="positive" ? "A favor · ":"En contra · ")+text,i)}
                case "needs" where row.kind=="technologies · entries":link(.needs,"Investigación · ")
                case "hours":add(.needs,value+" h",i)
                case "duration" where value.hasSuffix(" · unit 2"):add(.work,"Duración · "+first.replacingOccurrences(of:"value ",with:"")+" h",i)
                case "ignored":add(.actions,"Si se ignora · "+Self.label(String(first.dropFirst(5))),i)
                case "principles":concept(.work)
                default:break
                }
            default:break
            }
        }
        // Los recursos sin lógica propia se describen por sus vínculos reales,
        // no como entidades ejecutables. No mezclar indicios con acciones.
        if groups.keys.allSatisfy({[.links,.art,.usage].contains($0)}) {
            for (i,e) in row.edges.enumerated() {
                let group=e[0]
                if OriginalRecord.evidence(e).uncertain {continue}
                if group=="Componente" {add(.work,Self.label(e[1]),i)}
                if ["Emisión","Terreno","Iluminación"].contains(group) {
                    let value=Double(e[2]).map{number($0)}
                    add(.art,Self.label(e[1])+(value.map{" · "+$0} ?? ""),i)
                }
                if group.hasPrefix("Enlace · ") || group.hasPrefix("Uso · ") || group.hasPrefix("Usado por ") || group=="Uso en plantilla" || group=="Elemento" {
                    for id in OriginalRecord.targets(e,from:key) {
                        if let target=OriginalRecord.index[id] {add(group.hasPrefix("Us") ? .usage:.links,Self.name(id,target,engine),i,id)}
                    }
                }
            }
        }
        if groups.isEmpty {
            for (i,e) in row.edges.enumerated() {
                let group=e[0]
                if OriginalRecord.evidence(e).uncertain {add(.clues,"Relación sin verificar",i);continue}
                if group.hasPrefix("Declarado en ") || group.hasPrefix("Referencia · ") {
                    for id in OriginalRecord.targets(e,from:key) {
                        if let target=OriginalRecord.index[id] {add(.usage,Self.name(id,target,engine),i,id)}
                    }
                } else if let target=OriginalRecord.index[e[2]],e[2] != key {
                    add(.links,Self.name(e[2],target,engine),i,e[2])
                } else if ["Textura","Geometría","Colisión","Capas del efecto","Receta raíz"].contains(group) {add(.art,group,i)}
                else if group=="Registro nativo" && e[1]=="Solo receta" {add(.art,"Ficha sin control vinculado",i)}
                else if group=="Datos" {add(.state,Self.label(e[1]),i)}
                else if group.hasPrefix("F4 · ") {add(.links,Self.label(String(group.dropFirst(5))),i)}
            }
        }
        nodes=groups
        branches=Branch.allCases.filter{groups[$0] != nil}
    }
}
