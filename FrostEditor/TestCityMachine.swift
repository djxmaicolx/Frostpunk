import Foundation
import Darwin

// El SDK conserva las variables del tipo y las instancias vivas. El reloj se alimenta únicamente con
// minutos de simulación. El motor de Lua limita instrucciones y memoria por contexto.
final class TestCityMachine {
    typealias Open = @convention(c) (UnsafePointer<CChar>) -> UnsafeMutableRawPointer?
    typealias Step = @convention(c) (UnsafeMutableRawPointer, UnsafePointer<CChar>) -> UnsafePointer<CChar>?
    typealias Close = @convention(c) (UnsafeMutableRawPointer) -> Void
    struct Output:Decodable {
        struct Panel:Decodable {let id:String;let lines:[String]}
        struct Change:Decodable {let name:String;let delta:Int}
        let panels:[Panel]
        let messages,errors:[String]
        let change:Change?
        let spend:Int
    }
    static let stocks=["coal":"coal","wood":"wood","steel":"steel","steamCores":"steam_cores",
                       "foodRations":"food_rations","rawFood":"raw_food"]
    private let library,vm:UnsafeMutableRawPointer
    private let run:Step, close:Close
    private let template:String

    init(program:String) throws {
        guard let directory=Bundle.main.resourceURL,
              let lib=dlopen(directory.appendingPathComponent("BehaviorCity.dylib").path,RTLD_NOW|RTLD_LOCAL) else {
            throw Problem("Falta la máquina de comportamientos de Mapa.")
        }
        var accepted=false
        defer {if !accepted {dlclose(lib)}}
        guard let f=dlsym(lib,"FFBehaviorOpen"),let g=dlsym(lib,"FFBehaviorStep"),let h=dlsym(lib,"FFBehaviorClose"),
              let doc=try JSONSerialization.jsonObject(with:Data(program.utf8)) as? [String:Any],
              let target=doc["template"] as? String else {throw Problem("Lógica sin plantilla o API incompatible.")}
        let payload=try JSONSerialization.data(withJSONObject:["behavior":doc])
        let open=unsafeBitCast(f,to:Open.self)
        guard let handle=String(decoding:payload,as:UTF8.self).withCString({open($0)}) else {
            throw Problem("La máquina del SDK rechazó el comportamiento. Valídalo en Comportamientos.")
        }
        self.library=lib
        self.vm=handle
        self.template=target
        run=unsafeBitCast(g,to:Step.self)
        close=unsafeBitCast(h,to:Close.self)
        accepted=true
    }
    deinit {close(vm);dlclose(library)}

    func step(ids:[String],city:String,time:Int,temperature:Int,paused:Bool,target:String?,event:String?,
              stock:[String:Int],capacity:[String:Int],reserved:[String:Int]) throws -> Output {
        var frame:[String:Any]=["city":city,"scenario":city,"minutes":time,"temperature":temperature,
                               "entities":ids.map{["id":$0,"template":template]},"paused":paused,"canSpend":true]
        for (field,key) in Self.stocks {
            frame[field]=stock[key,default:0]
            frame[field+"Capacity"]=max(1,capacity[key,default:0]-reserved[key,default:0])
        }
        if let target,let event {frame["action"]=["mod":"preview","id":target,"event":event]}
        let data=try JSONSerialization.data(withJSONObject:frame)
        guard let reply=String(decoding:data,as:UTF8.self).withCString({run(vm,$0)}) else {
            throw Problem("Sin respuesta del comportamiento.")
        }
        return try JSONDecoder().decode(Output.self,from:Data(bytes:reply,count:strlen(reply)))
    }
}
