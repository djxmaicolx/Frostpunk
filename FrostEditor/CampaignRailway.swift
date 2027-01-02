import SwiftUI

struct CampaignRailway: View {
    typealias Rules = CampaignRailEdits
    @ObservedObject var s:Studio
    let source:Data
    @State private var section = 0
    @State private var stop = Rules.Stop.station
    @State private var finishDay = 52
    @State private var score = 5
    @State private var confirmReset = false

    private var rule:Rules { s.extra.campaign?.railway ?? Rules() }
    private var original:Rules { Rules() }
    private var change:Bool { rule != original || s.extra.campaign?.world.shipments?.isEmpty == false }
    private var issue:String? {
        do { try rule.validate() } catch { return error.localizedDescription }
        for item in LandCargo.lines {
            for ship in [true,false] where !item.accepts(amount(item,ship).wrappedValue,ship:ship) {
                return authorText("Cada lote del diario debe ser múltiplo de 4 entre 4 y 240. Cada pedido admite de 1 a 9999 unidades.",
                                  "Journal loads must be multiples of 4 from 4 to 240. Orders must contain 1 to 9999 units.")
            }
        }
        return nil
    }
    private func bind(_ key:WritableKeyPath<Rules,Int>) -> Binding<Int> {
        Binding(get:{rule[keyPath:key]},set:{ value in
            var next = rule
            next[keyPath:key] = value
            s.extra.campaign?.railway = next == original ? nil : next
        })
    }

    private func amount(_ line:LandCargo,_ ship:Bool) -> Binding<Int> {
        let key = line.key(ship), base = line.original(ship)
        return Binding(get:{ s.extra.campaign?.world.shipments?[key] ?? base },set:{ value in
            var inputs = s.extra.campaign?.world.shipments ?? [:]
            inputs[key] = value == base ? nil : value
            s.extra.campaign?.world.shipments = inputs.isEmpty ? nil : inputs
        })
    }

    private func note(_ text:String,_ color:Color = ice) -> some View {
        Text(text).font(.system(size:14)).foregroundStyle(color)
            .fixedSize(horizontal:false,vertical:true).lineSpacing(3)
    }

    private func group<Content:View>(_ title:String,@ViewBuilder content:() -> Content) -> some View {
        VStack(alignment:.leading,spacing:10) {
            Text(title).font(.custom("Georgia-Bold",size:18))
            content()
        }.frame(maxWidth:.infinity,alignment:.leading).padding(16).card()
    }

    private func field(_ label:String,_ key:WritableKeyPath<Rules,Int>,_ range:ClosedRange<Int>,step:Int = 1) -> some View {
        value(label,bind(key),original[keyPath:key],range,step:step)
    }

    private func value(_ label:String,_ input:Binding<Int>,_ base:Int,_ range:ClosedRange<Int>,step:Int = 1) -> some View {
        let different = input.wrappedValue != base
        let valid = range.contains(input.wrappedValue) && (step != 4 || input.wrappedValue.isMultiple(of:4))
        let allowed = "\(range.lowerBound)–\(range.upperBound)"
        return HStack(spacing:10) {
            Text(label).fixedSize(horizontal:false,vertical:true)
            Spacer(minLength:4)
            if !valid { Text(allowed).font(.caption).foregroundStyle(amber) }
            Button(authorText("Original · \(base)","Original · \(base)")) { input.wrappedValue = base }
                .buttonStyle(.plain).foregroundStyle(different ? amber : dim).disabled(!different)
                .accessibilityLabel(authorText("Restaurar \(label) a \(base)","Reset \(label) to \(base)"))
            TextField(label,value:input,format:.number.grouping(.never))
                .multilineTextAlignment(.trailing).monospacedDigit().frame(width:64)
                .help(allowed)
            Stepper(label,value:input,in:range,step:step).labelsHidden()
        }
    }

    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            if source.isEmpty || !SiteKit.hosted(s.extra.campaign?.sitePin) {
                note(authorText("Localiza la referencia v28 o v27 para editar la estación.","Locate the v28 or v27 reference to edit the station."),amber)
            } else {
                Picker(authorText("Estación","Station"),selection:$section) {
                    Text(authorText("Calendario","Schedule")).tag(0)
                    Text(authorText("Construcción","Construction")).tag(1)
                    Text(authorText("Equipos","Teams")).tag(2)
                    Text(authorText("Comercio","Trade")).tag(3)
                }.pickerStyle(.segmented)
                if let issue { note(tr(issue),amber) }
                switch section {
                case 0: schedule
                case 1: construction
                case 2: teams
                default: trade
                }
                HStack {
                    note(authorText("Pulsa «Original» para recuperar un valor. Guarda el proyecto con ⌘S.",
                                    "Click “Original” to reset a value. Save the project with ⌘S."),dim)
                    Spacer()
                    Button(authorText("Restaurar estación…","Reset station…")) { confirmReset = true }
                        .disabled(!change)
                }
                if change && s.extra.campaign?.stories.texts.isEmpty == false {
                    note(authorText("Los textos propios de Eventos tienen prioridad. Revisa las cifras que hayas escrito a mano.",
                                    "Custom text from Events takes precedence. Check any numbers you entered by hand."),amber)
                }
            }
        }
        .confirmationDialog(authorText("¿Restaurar las reglas de la estación, los pedidos y los lotes del diario?",
                                       "Reset the station rules, orders and journal loads?"),
                            isPresented:$confirmReset,titleVisibility:.visible) {
            Button(authorText("Restaurar","Reset"),role:.destructive) {
                s.extra.campaign?.railway = nil
                s.extra.campaign?.world.shipments = nil
            }
            Button(authorText("Cancelar","Cancel"),role:.cancel) {}
        }
    }

    @ViewBuilder private var schedule:some View {
        group(authorText("Del regreso a la primera línea","From the return to the first rail link")) {
            note(authorText("Al volver al campamento el día 45, la ciudad busca una salida por tierra. El explorador trae el plano y la ruta se evalúa después. Ambos eventos ocurren a mediodía.",
                            "After returning on day 45, the camp needs an overland route. The scout delivers the blueprint before the route review. Both events occur at noon."))
            field(authorText("Día de entrega del plano","Blueprint delivery day"),\.arrival,46...89)
            field(authorText("Día de evaluación de la ruta","Route review day"),\.review,47...90)
            field(authorText("Puntos para ofrecer el pacto","Points needed for the pact"),\.points,1...6)
            field(authorText("Días de juego tras terminar la estación","Game days after station completion"),\.graceDays,1...30)
            note(authorText("El plazo empieza al completar la estación por primera vez. Reconstruirla conserva el vencimiento.",
                            "The timer starts when the station is first completed. Rebuilding keeps the original deadline."),dim)
        }
        if issue == nil {
            group(authorText("Ensayar el desenlace","Rehearse the ending")) {
                let earliest = max(finishDay,rule.arrival)
                let end = earliest + rule.graceDays
                HStack {
                    Stepper(authorText("Fin de obra · día \(earliest)","Completion · day \(earliest)"),
                            value:Binding(get:{earliest},set:{finishDay = $0}),in:rule.arrival...180)
                    Spacer(minLength:24)
                    Stepper(authorText("Puntos · \(score)","Points · \(score)"),value:$score,in:0...6)
                }
                if end <= rule.review {
                    note(authorText("El capítulo terminaría el día \(end). La evaluación del día \(rule.review) podría quedar fuera. Amplía el plazo para ver ambas decisiones.",
                                    "The chapter would end on day \(end). You might miss the review on day \(rule.review). Allow more time to see both decisions."),amber)
                } else {
                    let result = score >= rule.points ? authorText("Pacto o independencia","Pact or independence") : authorText("Solo independencia","Independence only")
                    note(authorText("Día \(rule.review) · \(result). Fin del capítulo el día \(end), tras \(rule.graceDays * 24) horas.",
                                    "Day \(rule.review) · \(result). The chapter ends on day \(end), after \(rule.graceDays * 24) hours."))
                }
                note(authorText("El ensayo supone la obra terminada a mediodía. El día y los puntos de esta prueba no se exportan.",
                                "This rehearsal assumes completion at noon. The test date and score are not exported."),dim)
            }
        }
    }

    @ViewBuilder private var construction:some View {
        group(authorText("Construir la estación","Build the station")) {
            note(authorText("El jugador necesita el plano, la firma de Economía y la vía despejada. La parcela y la conexión a la calle se conservan.",
                            "The player needs the blueprint, the Economy law and a clear track. The plot and street connection stay in place."))
            field(authorText("Horas de construcción","Construction hours"),\.buildHours,1...120)
            field(authorText("Madera","Wood"),\.wood,1...500)
            field(authorText("Acero","Steel"),\.steel,1...500)
            field(authorText("Núcleos de vapor","Steam cores"),\.cores,1...20)
            note(authorText("Si faltan núcleos al recibir el plano, el transporte perdido aparece con los necesarios para construir la estación.",
                            "If the city lacks cores when the blueprint arrives, the lost transport appears with enough for construction."),dim)
        }
        group(authorText("Puesta en servicio","Starting operations")) {
            field(authorText("Plazas para ingenieros","Engineer positions"),\.engineers,1...5)
            field(authorText("Equipos simultáneos al inicio","Initial team limit"),\.seats,1...3)
            if (1...3).contains(rule.seats) {
                note(authorText("Las dos mejoras elevan el límite a \(rule.seats+1) y \(rule.seats+2) equipos. Siguen disponibles los tres tipos.",
                                "The two upgrades raise the team limit to \(rule.seats+1) and \(rule.seats+2). All three types remain available."),dim)
            }
        }
    }

    @ViewBuilder private var teams:some View {
        group(authorText("Exploradores","Scouts")) {
            field(authorText("Madera para formar el equipo","Wood to form the team"),\.scoutWood,1...500)
            field(authorText("Velocidad frente a recolectores (%)","Speed relative to foragers (%)"),\.scoutSpeed,50...300,step:25)
        }
        group(authorText("Equipo de puesto remoto","Outpost team")) {
            field(authorText("Madera para formar el equipo","Wood to form the team"),\.outpostWood,1...500)
            field(authorText("Acero para formar el equipo","Steel to form the team"),\.outpostSteel,1...500)
            field(authorText("Velocidad frente a recolectores (%)","Speed relative to foragers (%)"),\.outpostSpeed,50...300,step:25)
            note(authorText("La ruta conocida duplica la velocidad base de ambos equipos. El equipo remoto carga un 50 % más de material y un 75 % con la mejora.",
                            "A known route doubles both teams’ base speed. An outpost team carries 50% more material, or 75% with the upgrade."),dim)
        }
        group(authorText("Recolectores","Foragers")) {
            note(authorText("Conservan el coste y la velocidad de El último otoño para respetar los equipos existentes. Con la estación en servicio traen un 50 % más de comida.",
                            "Existing teams keep The Last Autumn’s cost and speed. With the station in service, they bring back 50% more food."))
        }
    }

    @ViewBuilder private var trade:some View {
        Picker(authorText("Punto de intercambio","Trading post"),selection:$stop) {
            Text(authorText("Estación · Madera","Station · Wood")).tag(Rules.Stop.station)
            Text(authorText("Almacén · Acero","Warehouse · Steel")).tag(Rules.Stop.store)
            Text(authorText("Terminal · Carbón","Terminal · Coal")).tag(Rules.Stop.terminal)
        }
        if let line = LandCargo.lines.first(where:{ $0.stop == stop.rawValue }) {
            order(line).id(stop.rawValue)
        }
    }

    @ViewBuilder private func order(_ line:LandCargo) -> some View {
        let names = [authorText("Carbón","Coal"),authorText("Madera","Wood"),authorText("Raciones","Rations")]
        let first = stop == .station ? names[0] : stop == .store ? names[1] : names[2]
        let second = stop == .terminal ? authorText("Acero","Steel") : names[2]
        let cargo = amount(line,true), load = amount(line,false)
        group(authorText("Pedido desde la estación","Order at the station")) {
            note(authorText("Visitar la parada habilita el pedido. La ciudad paga al enviarlo y recibe la mercancía cuando llega el convoy. Si falta el destino se devuelve el pago.",
                            "Visiting the stop enables orders. The city pays on dispatch and receives goods when the convoy arrives. Missing destinations trigger a refund."))
            field(authorText("Entregar · \(first)","Send · \(first)"),stop.path.appending(path:\.first),1...500)
            field(authorText("Entregar · \(second)","Send · \(second)"),stop.path.appending(path:\.second),1...500)
            field(authorText("Horas entre pedidos","Hours between orders"),stop.path.appending(path:\.hours),1...168)
            value(authorText("Recibir · \(line.resource)","Receive · \(tr(line.resource))"),cargo,line.trade,1...9999)
            if line.accepts(cargo.wrappedValue,ship:true) {
                let total = LandCargo.pactAmount(cargo.wrappedValue)
                note(authorText("Con pacto llegan \(total) unidades. El envío se duplica y se descuenta una cuota del 25 %.",
                                "With the pact, \(total) units arrive. The shipment doubles and a 25% levy is deducted."),dim)
            }
            field(authorText("Velocidad de todos los convoyes (%)","All convoys’ speed (%)"),\.convoySpeed,50...300,step:25)
        }
        group(authorText("Carga al leer el diario","Journal cargo")) {
            value(authorText("Unidades por lote","Units per load"),load,line.freight,4...240,step:4)
            if line.accepts(load.wrappedValue,ship:false) {
                let n = load.wrappedValue
                note(authorText("Hay tres lotes por parada. El equipo remoto recoge \(n*3/2) unidades o \(n*7/4) con la mejora. El equipo debe regresar para entregarlas.",
                                "Each stop holds three loads. Outpost teams take \(n*3/2) units or \(n*7/4) with the upgrade. The team must return to deliver them."),dim)
            }
        }
    }
}
