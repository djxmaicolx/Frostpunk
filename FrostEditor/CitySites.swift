import SwiftUI

// Asociar solo la raíz de la instancia local cuando sus mallas identifican una única ficha.
extension Studio {
    func identifySites(_ terrain:Polar) {
        struct Scene:Decodable {
            struct Part:Decodable {let root,mesh:String}
            let instances:[Part]
        }
        let base=city.id=="0d8ed6c5" ? "Terrain":"Terrain/"+city.id
        let path=engine.folder.appendingPathComponent(base+"/Scene/scene.json")
        guard let data=try? Data(contentsOf:path,options:.mappedIfSafe),let scene=try? JSONDecoder().decode(Scene.self,from:data) else {return}
        let parts=Dictionary(grouping:scene.instances,by:{$0.root})
        for (root,list) in parts where root==terrain.net.id || trial.heaps[root] != nil {
            let cards=Set(list.compactMap{engine.assets[$0.mesh]?.source}.compactMap{NativeRoute.byName[$0]})
            guard cards.count==1,let key=cards.first,let entity=NativeRoute.entities[key] else {continue}
            if root==terrain.net.id {
                guard entity.panel=="GENERATOR",!["BUILDERS","RECONQUEST","Builders"].contains(trial.mode) else {continue}
            } else if !entity.components.contains("ResourceSource") {continue}
            trialSites[root]=key
        }
    }
}

struct TrialSiteControls:View {
    @ObservedObject var s:Studio
    let id,tab:String
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            if let heap=s.trial.heaps[id] {
                Text(tr(resources[heap.key] ?? heap.key)).font(.title2)
                Text(tr("Reserva · "+String(heap.remaining)))
                Text(tr(heap.distance>=0 ? "Trayecto estimado · "+String(heap.distance)+" m":"Sin acceso"))
                if heap.manual {
                    Stepper(tr("Obreros · "+String(heap.workers)),value:Binding(get:{heap.workers},set:{s.trial.collect(id,$0)}),in:0...min(15,heap.workers+s.trial.workers))
                    Button(tr("Asignar disponibles")){s.trial.collect(id,min(15,heap.workers+s.trial.workers))}.disabled(heap.remaining==0 || heap.distance<0)
                    Button(tr("Retirar obreros")){s.trial.collect(id,0)}.disabled(heap.workers==0)
                } else if heap.source=="pile" && heap.remaining==0 {Text(tr("Pila agotada"))}
                else if heap.source=="pile" && heap.distance<0 {Text(tr("Sin ruta de recogida disponible"))}
                else {Text(tr("Esta fuente no admite recogida manual."))}
                Text(tr("En tránsito · "+String(s.trial.inTransit[heap.key,default:0])))
                Text(tr("Volumen y trayecto estimados para la prueba.")).font(.caption).foregroundStyle(dim)
            } else if tab=="GENERATOR_MALFUNCTION_EFFECTS" {
                Text(tr("Averías")).bold()
                Text(tr("Falta comprobar los disparadores de avería y su efecto sobre la ciudad."))
            } else if tab=="STEAM_DISTRIBUTION" {
                let hubs=s.trial.units.values.filter{$0.heater>0}
                Text(tr("Distribución de vapor")).bold()
                Text(tr("Centrales de vapor · "+String(hubs.count)))
                Text(tr("Carbón disponible · "+String(s.trial.stock["coal",default:0])))
                Text(tr("Temperatura exterior · "+String(s.trial.temperature)+" °C"))
                Text(tr("El radio y la exposición térmica son aproximados.")).foregroundStyle(dim)
            } else {
                Text(tr("Potencia de vapor")).bold()
                HStack {
                    ForEach(0...4,id:\.self) {level in
                        Button(tr(level==0 ? "Apagar":String(level))){s.trial.heat(level)}
                            .trialTarget("Vapor "+String(level)).disabled(level==s.trial.generator)
                    }
                }
                Text(tr(s.trial.generator==0 ? "Apagado":s.trial.heatAvailable ? "Calentando · nivel "+String(s.trial.generator):"Sin carbón"))
                Text(tr("Carbón disponible · "+String(s.trial.stock["coal",default:0])))
                Text(tr(s.trial.notice)).foregroundStyle(amber)
            }
        }.frame(maxWidth:.infinity,alignment:.leading).padding(10).font(.callout).buttonStyle(.bordered).controlSize(.small)
    }
}
