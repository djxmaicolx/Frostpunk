import SwiftUI

struct TrialFrames:PreferenceKey {
    static var defaultValue=[String:CGRect]()
    static func reduce(value:inout [String:CGRect],nextValue:()->[String:CGRect]) {
        value.merge(nextValue()){a,_ in a}
    }
}

@main @MainActor struct ChecksPointer {
    static func main() {
        do {try exercise()}
        catch {print("ERROR",error.localizedDescription);exit(1)}
    }
    static func exercise() throws {
        let out=URL(fileURLWithPath:CommandLine.arguments[1])
        NSApplication.shared.appearance=NSAppearance(named:.darkAqua)
        let s=Studio(try Engine(EditorRuntime.cache))
        let before=try s.work.contents(s.engine)
        let rules=try TestCityRules.load()
        let home=rules.profiles.first{$0.value.first?.mode=="DEFAULT"}!.key
        let rect=NSRect(x:0,y:0,width:348,height:560)
        let window=NSWindow(contentRect:rect,styleMask:.borderless,backing:.buffered,defer:false)
        window.setFrameOrigin(NSPoint(x:-3000,y:-3000))
        window.isReleasedWhenClosed=false
        window.orderBack(nil)
        defer {window.close()}
        func spin(){RunLoop.main.run(until:Date().addingTimeInterval(0.03));window.contentView?.layoutSubtreeIfNeeded()}
        var frames=[String:CGRect](),generation=0,context=""
        func check(_ ok:Bool,_ what:String) throws {
            if !ok {throw Problem(context+" · "+what)}
        }
        func mount(_ card:PlayerCard) {
            generation+=1
            frames.removeAll()
            let current=generation
            window.contentView=NSHostingView(rootView:card.selector.background(ink).preferredColorScheme(.dark)
                .onPreferenceChange(TrialFrames.self){if generation==current {frames=$0}})
            window.setContentSize(rect.size)
            spin()
        }
        func capture(_ name:String) throws {
            guard CommandLine.arguments.contains("--capturas"),let host=window.contentView,
                  let rep=host.bitmapImageRepForCachingDisplay(in:rect) else {return}
            host.cacheDisplay(in:rect,to:rep)
            try rep.representation(using:.png,properties:[:])?.write(to:out.appendingPathComponent(name+".png"))
        }
        func inspect(_ card:PlayerCard,_ label:String,_ notice:PlayerCard.Notice) throws {
            guard let box=frames[label+" · "+notice.help],!box.isEmpty,rect.contains(box) else {throw Problem(context+" · "+label+" ausente")}
            let u=card.live!
            let minute=s.trial.minutes,stock=s.trial.stock,page=card.session.page
            for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
                let event=NSEvent.mouseEvent(with:type,location:NSPoint(x:box.midX,y:rect.height-box.midY),
                    modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,
                    context:nil,eventNumber:1,clickCount:1,pressure:1)!
                window.sendEvent(event)
                spin()
            }
            guard let after=card.live else {throw Problem(context+" · Perdida la unidad")}
            try check(after.shift==u.shift && after.emergencyUntil==u.emergencyUntil && after.power==u.power &&
                after.dismantling==u.dismantling && after.staff==u.staff && page==card.session.page &&
                minute==s.trial.minutes && stock==s.trial.stock,"Cambió el estado al pulsar "+label)
        }
        var seed=TestCity()
        seed.start(scenario:home)
        var lines=["GUID\tvariante\truta\tcontrol\tnodo\tevidencia"]
        var normal=0,emergency=0,prices=0
        for id in rules.plans.keys.sorted() {
            context=id
            let key=String(id.prefix(32)),variant=String(id.dropFirst(33))
            let plan=rules.plans[id]!,v=s.engine.buildings[key]!.variant(variant)!
            s.trial=seed
            func place(_ unit:String,type:String?=nil) throws {
                try s.trial.place(id:unit,key:key,variant:variant,costs:v.costs,street:true,existing:true,typeID:type)
            }
            try place("A")
            let preview=s.player(key,variant,nil,nil)!
            let card=s.player(key,variant,nil,nil,site:"A")!
            let u=card.live!
            try check(preview.shiftNotice==nil && preview.upkeepNotices==nil && preview.navigationHelp(1)=="Siguiente","Se filtró una ayuda a la vista previa")
            func record(_ control:String,_ detail:String) throws {
                let buttons=card.route!.buttons.filter{$0.name==control}
                try check(buttons.count==1 && buttons[0].pointer != nil && buttons[0].receivers.isEmpty,"Procedencia de "+control)
                lines.append([key,v.label,card.routeName,control,buttons[0].node,detail].joined(separator:"\t"))
            }
            var details=[String]()
            if plan.workforce>0 && u.shifts.count<=1 {
                let expected=plan.hunt>0 ? "18:00–06:00":u.shifts.isEmpty ? "08:00–18:00":"24 h"
                guard let info=card.shiftNotice else {throw Problem(context+" · Sin horario")}
                try check(info.label==expected && info.help=="Horas de trabajo","Texto de turno")
                mount(card)
                try inspect(card,"Horario",info)
                normal+=1
                details.append("Horario "+expected)
            } else {try check(card.shiftNotice==nil,"Turno único indebido")}
            if let rule=TestCityAbilities.index[id]?.emergency.first(where:{$0.rations==0}),s.trial.laws[rule.law] != nil {
                try place("B")
                let other=s.player(key,variant,nil,nil,site:"B")!
                let initial=other.shiftNotice?.label
                s.trial.command("A",.workers(min(plan.workforce,s.trial.workers)))
                if card.live!.staff==0 {s.trial.command("A",.engineers(min(plan.workforce,s.trial.engineers)))}
                s.trial.sign(rule.law)
                s.trial.command("A",.emergency)
                guard let info=card.shiftNotice else {throw Problem(context+" · Emergencia ausente · "+s.trial.notice)}
                try check(info.help.hasPrefix("Turno de emergencia") && info.label.contains("1440") && other.shiftNotice?.label==initial,
                          "Emergencia A/B · "+s.trial.notice)
                mount(card)
                try inspect(card,"Horario",info)
                if plan.template=="FoodProcessing" && variant.isEmpty {try capture("Emergencia")}
                s.trial.advance(60)
                try check(card.shiftNotice?.label.contains("1380")==true && card.shiftNotice?.help.contains("1380")==true,"Descuento de hora")
                s.trial.advance(1380)
                try check(card.shiftNotice?.label==initial,"Retorno al turno original")
                emergency+=1
                details.append("Emergencia A/B 1440 → 1380 min y retorno")
            }
            if !details.isEmpty {try record("SINGLE_BUTTON_RIGOR",details.joined(separator:" · ")+" · Pulsación sin cambio")}
            if plan.template=="WarmSoup" || plan.template=="Bathhouse" {
                s.trial=seed
                try place("A")
                try place("B")
                try place("C",type:"Derivado")
                let single=plan.template=="Bathhouse" ? 72:24
                guard let (l,r)=card.upkeepNotices else {throw Problem(context+" · Sin mantenimiento")}
                let resource=plan.template=="Bathhouse" ? "Carbón":"Raciones"
                try check(l.label=="Este edificio · 24 h\n"+resource+" · "+String(single)
                       && r.label=="2 del tipo · 24 h\n"+resource+" · "+String(2*single)
                       && l.help.hasPrefix("Número de recursos diarios") && r.help.contains("todos los edificios")
                       && !r.help.contains("|old|"),"Mantenimiento por tipo")
                mount(card)
                try inspect(card,"Consumo individual",l)
                try inspect(card,"Consumo del tipo",r)
                try capture(plan.template)
                try check(!frames["Consumo individual · "+l.help]!.intersects(frames["Consumo del tipo · "+r.help]!),"Zonas de consumo superpuestas")
                card.session.selectPage(1)
                mount(card)
                try check(card.upkeepNotices==nil && !frames.keys.contains(where:{$0.hasPrefix("Consumo ")}),"Cambio de pestaña")
                card.session.selectPage(0)
                try record("left_resource_tooltip","Por unidad y 24 h de servicio · "+String(single)+" · Pulsación sin cambio")
                try record("right_resource_tooltip","Dos del tipo · "+String(2*single)+" · Excluye derivado · Pulsación sin cambio")
                prices+=2
            } else {try check(card.upkeepNotices==nil,"Consumo sin receptor")}
        }
        context="Catálogo"
        let after=try s.work.contents(s.engine)
        try check(before==after && prices==4 && emergency==35 && normal==31 && rules.plans.count==125 && lines.count==45,"Proyecto o recuento")
        try (lines.joined(separator:"\n")+"\n").write(to:out.appendingPathComponent("Ayudas.tsv"),atomically:true,encoding:.utf8)
        print("OK",lines.count-1,"cruces · horario",normal,"emergencia",emergency,"consumo",prices)
    }
}
