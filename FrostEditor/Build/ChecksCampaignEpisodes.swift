import Foundation

enum ChecksCampaignEpisodes {
    static func run() throws {
        typealias Episode=CampaignEpisode
        func require(_ value:Bool,_ what:String) throws {if !value {throw Problem(what)}}
        func rejects(_ action:() throws -> Void) throws {
            do {try action()} catch {return}
            throw Problem("Se aceptó una rama de campaña inválida")
        }
        let start=InitialRules(scenario:"custom",mode:"Builders")
        let shelter=Episode.shelter(), root=shelter[0], left=shelter[1], right=shelter[2]
        var leaf=left.followUp(2), other=Episode()
        leaf.alternateResource="Acero"
        leaf.alternateDelta=23
        leaf.hour=15
        leaf.minute=47
        other.day=7
        other.delta=3
        let events=[leaf,other,right,root,left]
        try require(Episode.review(events,start:start).isEmpty,"Aviso en una rama correcta")
        try require(Episode.branchIDs(events,root:left.id)==[left.id,leaf.id],"Descendientes de la respuesta")
        try require(root.continuations(events,answer:2)==[right],"Destino de la segunda respuesta")

        let answers=[root.id:1,left.id:2,leaf.id:2,other.id:1]
        let path=try Episode.path(events,answers:answers)
        try require(path==[root,left,leaf,other],"Orden cronológico con dos decisiones iniciales")
        try require(Episode.balance(path,answers:answers)==["Madera":-7,"Acero":23],"Balance de recompensas")
        try require(Episode.choosing(1,at:root,items:events,previous:answers)==answers,"Misma respuesta conserva las elecciones")
        let changed=Episode.choosing(2,at:root,items:events,previous:answers)
        try require(changed==[root.id:2,other.id:1],"Cambiar una decisión invalidó otra rama")
        try require(try Episode.path(events,answers:changed)==[root,right,other],"La otra ruta conserva la decisión independiente")

        let copy=try Episode.duplicates(events,root:left.id,includeChildren:true,reserved:93)
        try require(copy.count==2 && copy[0].day==8 && copy[1].day==9,"Fechas relativas de la copia")
        try require(copy[0].prerequisite==root.id && copy[1].prerequisite==copy[0].id,"Enlaces internos y externos de la copia")
        var expected=leaf
        expected.id=copy[1].id
        expected.prerequisite=copy[0].id
        expected.day=9
        try require(copy[1]==expected && expected.id != leaf.id,"La copia alteró una respuesta, hora o recurso")
        let single=try Episode.duplicates(events,root:root.id,includeChildren:false,reserved:94)
        try require(single.count==1 && single[0].id != root.id && single[0].prerequisite==nil,"Duplicar un solo evento")
        let restored=try JSONDecoder().decode([Episode].self,from:JSONEncoder().encode(events+copy))
        try require(restored==events+copy,"Reapertura de la rama duplicada")
        try rejects {_ = try Episode.duplicates(events,root:left.id,includeChildren:true,reserved:94)}
        var late=other
        late.day=998
        try rejects {_ = try Episode.duplicates(shelter+[late],root:root.id,includeChildren:true,reserved:0)}

        let removal=Episode.Removal(item:leaf,index:0)
        try require(try removal.restored(in:Array(events.dropFirst()),reserved:95)==events,"Restaurar el evento y sus referencias")
        try rejects {_ = try removal.restored(in:events,reserved:0)}
        try rejects {_ = try removal.restored(in:[other],reserved:0)}
        try rejects {_ = try removal.restored(in:[left],reserved:99)}

        var cycle=root, invalid=leaf
        cycle.prerequisite=leaf.id
        try require(Episode.branchIDs([cycle,left,leaf],root:cycle.id).count==3,"Recorrer un ciclo")
        try rejects {try Episode.validate([cycle,left,leaf])}
        try require(Episode.review([leaf],start:start).first?.id==leaf.id,"Decisión anterior ausente")
        invalid.day=left.day
        invalid.hour=left.hour
        invalid.minute=left.minute
        try require(Episode.review(shelter+[invalid],start:start).first?.id==leaf.id,"Fechas simultáneas")
        invalid=leaf
        invalid.title="  "
        try Episode.validate(shelter+[invalid])
        try require(Episode.review(shelter+[invalid],start:start).first?.id==leaf.id,"Texto incompleto en el borrador")
        invalid=leaf
        invalid.alternateDelta=10000
        try rejects {try Episode.validate(shelter+[invalid])}
        invalid=other
        invalid.day=1
        try require(Episode.review([invalid],start:start).first?.id==other.id,"Evento al comienzo de la partida")
        invalid.minute=1
        try require(Episode.review([invalid],start:start).isEmpty,"Primer minuto válido")
        invalid.day=Int.max
        try rejects {try Episode.validate([invalid])}
    }
}
