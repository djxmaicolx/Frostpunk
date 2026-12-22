import SwiftUI
import WebKit

@main @MainActor struct ChecksTrees {
    static func main() throws {
        let app = NSApplication.shared
        let dir = URL(fileURLWithPath:CommandLine.arguments[1])
        let out = URL(fileURLWithPath:CommandLine.arguments[2])
        let studio = Studio(try Engine(dir))
        if let legacy = ProcessInfo.processInfo.environment["FROSTEDITOR_CHECK_WORKSPACE"] {
            let (work,_) = try ModWorkspace.open(URL(fileURLWithPath:legacy),studio.engine)
            print("Proyecto anterior",work.extras.name,work.extras.treeCount,try work.cookFiles(studio.engine).count)
        }
        studio.section = .menu
        let onlyMenu=ProcessInfo.processInfo.environment["FROSTEDITOR_MENU_ONLY"] != nil
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:onlyMenu ? 1440:1160,height:onlyMenu ? 905:755),styleMask:.borderless,backing:.buffered,defer:false)
        let art = GameInterface(folder:dir)
        guard art.missing.isEmpty else { throw Problem(art.status) }
        if onlyMenu {
            window.contentView = NSHostingView(rootView:TreePane(s:studio).environment(\.gameArt,art).preferredColorScheme(.dark))
        } else {
            // Mismo marco, navegación y superficie útil de WebKit que en App.showEditor.
            window.contentView = NSHostingView(rootView:Workspace(s:studio,art:art))
            window.setContentSize(NSSize(width:1160,height:755))
        }
        window.setFrameOrigin(NSPoint(x:-3000,y:-3000))
        window.orderBack(nil)
        func web(_ v:NSView)->WKWebView?{
            if let w=v as? WKWebView{return w}
            for child in v.subviews {if let found=web(child){return found}}
            return nil
        }
        let collisions = """
            (()=>{
              const rects=[...map.querySelectorAll('.original.law b,.original.law .coin')].map(e=>e.getBoundingClientRect());
              const overlap=rects.some((r,i)=>rects.slice(i+1).some(b=>Math.min(r.right,b.right)-Math.max(r.left,b.left)>1&&Math.min(r.bottom,b.bottom)-Math.max(r.top,b.top)>1));
              if(overlap)throw Error('Solape en Trabajo');
              return rects.length
            })()
            """
        let centerMenu = """
            (()=>{
              const v=view.getBoundingClientRect();
              for(const element of [$('.mainScene'),$('.menuList')]){
                const r=element.getBoundingClientRect();
                if(Math.abs(r.left+r.right-v.left-v.right)>1||Math.abs(r.top+r.bottom-v.top-v.bottom)>1)throw Error('Menú descentrado')
              }
              if($('video')||!getComputedStyle($('.mainScene')).backgroundImage.includes('MainMenu.jpg'))throw Error('Fondo');
              if(motion!==snow.isConnected||motion!==(snowFrame!==null))throw Error('Nieve');
              return [v.width,v.height,motion]
            })()
            """
        let cancelMove = """
            (()=>{
              const selector=kind==='land'?'.site.chosen':'.node.selected',n=$(selector),r=n.getBoundingClientRect();
              const capture=view.setPointerCapture;
              try{
                view.setPointerCapture=()=>{};
                for(const [name,x] of [['pointerdown',0],['pointermove',140],['lostpointercapture',140]])
                  n.dispatchEvent(new PointerEvent(name,{bubbles:true,clientX:x,clientY:100,pointerId:42}));
              }finally{view.setPointerCapture=capture}
              if(drag||landDrag||Math.abs($(selector).getBoundingClientRect().left-r.left)>.01)throw Error('Arrastre interrumpido');
              return selector
            })()
            """
        let pan = """
            (()=>{
              const id=selected,xy=coords(row(id)).join(),before=JSON.stringify([...changes]);
              const p=(x,y)=>({clientX:x,clientY:y,target:view,button:0,pointerId:51});
              const capture=view.setPointerCapture;
              try{
                view.setPointerCapture=()=>{};view.onpointerdown(p(0,0));
                for(let i=1;i<=16;i++)view.onpointermove(p(i*9,i*6));
                view.onpointerup(p(144,96))
              }finally{view.setPointerCapture=capture}
              const r=$('.node.selected').getBoundingClientRect(),v=view.getBoundingClientRect(),[x,y]=pos(row(id));
              if(Math.abs(r.left+r.width/2-v.left-camera.x-x*camera.z)>1||Math.abs(r.top+r.height/2-v.top-camera.y-y*camera.z)>1)throw Error('Selección desalineada');
              if(selected!==id||coords(row(id)).join()!==xy||JSON.stringify([...changes])!==before||drag)throw Error('Desplazamiento editó el proyecto');
              if(getComputedStyle($('.node.selected')).filter!=='none'||map.querySelectorAll('.node.selected').length!==1)throw Error('Resaltado');
              return [title(row(id)),camera]
            })()
            """
        let previews:[(String,String)] = [
            ("Principal","$('#actions button:last-child').click();"+centerMenu),
            ("Campañas","$('.menuList [title=SCENARIO_BUTTON]').click();if(page!=='stories'||selectionList().length!==6)throw Error('Escenarios');page"),
            ("Detalle","$('.scenarioList button').click();if(page!=='story')throw Error('Ficha');page"),
            ("Escenario","$('.choiceName button:last-child').click();if(storyIndex!==1)throw Error('Siguiente');$('.nextStage').click();page"),
            ("Infinito","$('.goBack').click();$('.goBack').click();$('.goBack').click();$('.menuList [title=ENDLESS_BUTTON]').click();if(page!=='modes'||$('.modeDeck').children.length!==3)throw Error('Modos');page"),
            ("Resistencia","$('.modeCard').click();if(page!=='maps')throw Error('Mapas');$('.choiceDots').children[6].click();captionFor(selectedCard().name)"),
            ("Constructores","$('.goBack').click();$('.modeDeck').children[1].click();$('.nextStage').click();if(document.querySelectorAll('.challenge').length!==4)throw Error('Generador');page"),
            ("Apacible","$('.goBack').click();$('.goBack').click();$('.modeDeck').children[2].click();$('.choiceName button:first-child').click();captionFor(selectedCard().name)"),
            ("Regreso","$('.goBack').click();$('.goBack').click();page"),
            ("Novedades","$('.version').click();if(!$('.patchArt'))throw Error('Portada');page"),
            ("Notas","$('.down').click();if(!$('.pageScroll').scrollTop)throw Error('Desplazamiento');page"),
            ("Al límite","$('.store').click();if(UI.release.news){if(!$('#storeDialog').open||$('#storeDialog a').href!==UI.release.link)throw Error('Notas');$('#storeDialog button').click();openPage('dlc',3)}if(page!=='dlc'||pageIndex!==3)throw Error('Enlace');page"),
            ("Pase","$('.pageTabs').children[0].click();pageData().name"),
            ("Fosas","$('.pageTabs').children[1].click();pageData().name"),
            ("Expansiones","$('.pageTabs').children[2].click();pageData().name"),
            ("General","$('.return').click();$('.menuList [title=SETTINGS_BUTTON]').click();pageData().name"),
            ("Gráficos","$('.pageTabs').children[1].click();pageData().name"),
            ("Audio","$('.pageTabs').children[2].click();pageData().name"),
            ("Controles","$('.pageTabs').children[3].click();pageData().name")
        ]
        let steps:[(String,String)] = [
            ("menu","if(mode!=='menu'||document.querySelectorAll('.menuList button').length!==8)throw Error('principal'); UI.buttons.length"),
            ("storyHover","(()=>{const initial=JSON.stringify(menu),previous=chosen;for(const id of ['CONTINUE_BUTTON','NEWGAME_BUTTON']){chosen=id;renderMenu();const buttons=document.querySelectorAll('.menuList button');if(buttons.length!==8||buttons[0].title!==id||!buttons[0].classList.contains('lit')||JSON.stringify(menu)!==initial)throw Error(id)}chosen=previous;renderMenu();return '2 estados, 1 fila'})()"),
            ("center",centerMenu),
            ("wide","$('#actions button:last-child').click();"+centerMenu),
            ("restorePanel","$('#actions button:last-child').click();"+centerMenu),
            ("navigate","$('#actions button:last-child').click();if(!previewOnly())throw Error('Recorrer');[...document.querySelectorAll('.menuList button')].find(x=>x.title==='DLC_BUTTON').click();if(page!=='dlc')throw Error('Expansiones');$('.return').click();$('.version').click();if(page!=='news')throw Error('Novedades');$('.return').click();$('#actions button:last-child').click();page"),
            ("notes","openPage('news');if($('.patchNumber').textContent!==UI.release.title)throw Error('Versión');$('.down').click();if(!$('.pageScroll').scrollTop||!(parseFloat($('.thumb').style.top)>0))throw Error('Notas');$('.store').click();if(UI.release.news){if(!$('#storeDialog').open||$('#storeDialog a').href!==UI.release.link)throw Error('Enlace del parche');$('#storeDialog button').click();openPage('dlc',3)}if(page!=='dlc'||pageIndex!==3)throw Error('Enlace');pageData().name"),
            ("coverArt","if(!$('.bannerArt').naturalWidth)throw Error('Imagen');$('#actions button:last-child').click();$('.store').click();if(!$('#storeDialog').open||!$('#storeDialog a').href.endsWith('/1147010'))throw Error('Destino');$('#storeDialog button').click();$('#actions button:last-child').click();$('.pageTabs').children[0].click();if(!$('.seal'))throw Error('Pase');page"),
            ("draft","openPage('settings');$('.next').click();if(menu.pages||pending.size!==1)throw Error('Borrador');$('.return').click();if(pending.size||menu.pages)throw Error('Descartar');page"),
            ("graphics","openPage('settings',1);document.querySelectorAll('.next')[4].click();if(settingValue(pageData().options[5])!=='Muy alta')throw Error('Calidad');$('.pageTabs').children[2].click();$('.prev').click();$('.mute').click();if(!settingValue(pageData().options[0]).startsWith('9 · '))throw Error('Volumen');pending.size"),
            ("key","openPage('settings',3);$('.key').click();document.dispatchEvent(new KeyboardEvent('keydown',{key:'z'}));if(!settingValue(pageData().options[0]).startsWith('Z /'))throw Error('Asignación');$('.resetKeys').click();if(settingValue(pageData().options[0])!=='W / Flecha arr.')throw Error('Restauración');$('.apply').click();if(pending.size||menu.pages.settings[1].options[5].value!=='Muy alta'||!menu.pages.settings[2].options[0].value.includes('Silenciar'))throw Error('Aplicar');page"),
            ("undoSettings","if(menu.pages||page!=='settings')throw Error('Deshacer ajustes');openPage('main');page"),
            ("otherPanels","for(const k of Object.keys(otherPanels)){visitPanel(k);if(!$('.auxList'))throw Error(k);$('.return').click()}visitPanel('pause');$('.auxList button:nth-child(2)').click();if(page!=='save')throw Error('guardar');$('.return').click();if(page!=='pause')throw Error('volver');$('.return').click();page"),
            ("selectors","""
            (()=>{
              const initial=JSON.stringify(menu);
              if($('.version').textContent!==UI.release.watermark)throw Error('Rótulo');
              function verify(){
                const bounds=$('.mainScene').getBoundingClientRect();
                for(const e of document.querySelectorAll('.selector button,.selector input')){
                  const r=e.getBoundingClientRect();
                  if(r.width<2||r.height<2||r.top<bounds.top||r.bottom>bounds.bottom||r.left<bounds.left||r.right>bounds.right)throw Error('Fuera del marco: '+e.outerHTML.slice(0,100));
                  const hit=document.elementFromPoint(r.x+r.width/2,r.y+r.height/2);
                  if(!e.contains(hit))throw Error('Control tapado: '+e.outerHTML.slice(0,100));
                }
              }
              openPage('stories');verify();
              for(let i=0;i<6;i++){
                $('.scenarioList').children[i].click();verify();
                if(page!=='story'||storyIndex!==i)throw Error('Escenario');
                $('.survival input').click();if(!$('.nextStage').disabled)throw Error('Superviviente');
                $('.survival input').click();$('.nextStage').click();verify();
                if(document.querySelectorAll('.challenge').length!==(i===4?5:4)||!$('.challenges').innerText.toLowerCase().includes('clima'))throw Error('Clima');
                $('.globalLevel button').click();if(!trial().state.levels.every(x=>x===0))throw Error('Global');
                $('.challenge button:last-child').click();if(!$('.mixed'))throw Error('Individual');
                $('.resetTrial').click();$('.goBack').click();$('.goBack').click();
              }
              openPage('modes');verify();
              for(let j=0;j<3;j++){
                $('.modeDeck').children[j].click();
                for(let i=0;i<8;i++){
                  $('.choiceDots').children[i].click();verify();
                  if(!$('.mapInfo')||!captionFor(selectedCard().name))throw Error('Ficha');
                  $('.nextStage').click();verify();
                  const flags=document.querySelectorAll('.challenges input[type=checkbox]');
                  if(flags[0].checked!==(j===0)||flags[1].checked||!!$('.disclaimer')!==(j===2))throw Error('Ajustes');
                  flags[1].click();if(!flags[0].checked)throw Error('Asentamientos');
                  flags[0].click();if(flags[1].checked)throw Error('Peligros');
                  $('.challenge button').click();if(trial().state.levels[0]!==0)throw Error('Nivel');
                  $('.resetTrial').click();if(trial().state.levels[0]!==1||trial().state.flags[0]!== (j===0))throw Error('Restaurar');
                  $('.goBack').click();if(page!=='maps'||pageIndex!==i)throw Error('Volver');
                }
                $('.goBack').click();
              }
              openPage('main');if(JSON.stringify(menu)!==initial)throw Error('Consulta con cambios');return '6 + 24'
            })()
            """),
            ("plus","tools.firstChild.click();if(menu.items.length!==11)throw Error('alta');chosen"),
            ("layout","menu.items.find(x=>x.id===chosen).text='Colonia';bindRoute(menu.items.find(x=>x.id===chosen),'ENDLESS_BUTTON');menu.gap=1;commitMenu();menu.items.length"),
            ("undoMenu","if(menu.gap!==2)throw Error('deshacer');menu.gap"),
            ("redoMenu","if(menu.gap!==1)throw Error('rehacer');menu.gap"),
            ("motion","nav.lastChild.click();"+centerMenu),
            ("resumeMotion","nav.lastChild.click();"+centerMenu),
            ("news","openPage('news');if(UI.release.news)tools.firstChild.click();changePage((a,d)=>d.heading='Novedades de la colonia');pageData().heading"),
            ("settings","openPage('settings');changePage((a,d)=>d.options[0].value='Español de prueba');pageData().options.length"),
            ("dlc","openPage('dlc');tools.firstChild.click();changePage((a,d)=>{d.name='La colonia';d.description='Explora las ruinas de una ciudad aislada por la tormenta.';d.features='Un escenario nuevo\\nDos caminos en el libro de leyes'});pageData().name"),
            ("law","[document.title,mode,group,selected,$('footer').innerText,map.children.length,body.innerText.slice(0,200)]"),
            ("checkArt","if(sprites.law.naturalWidth!==2048||Object.values(UI.textures).filter(Boolean).length!==(UI.release.news?74:73))throw Error('recursos');UI.refs.law.length"),
            ("cover","nav.firstChild.click();if(!books||!$('.book'))throw Error('libros');books"),
            ("return","$('.book:last-child').click();if(!$('.crest')||!$('.ring'))throw Error('leyes');group"),
            ("labour","pickGroup(catalog.category[2].id);if(!visible().some(x=>title(x)==='Botica')||visible().some(x=>!x.enabled||side(x)==='Right')||map.innerText.includes('NOT USED'))throw Error('Trabajo');[visible().length,camera]"),
            ("checkLeft",collisions),
            ("terror","if(snowFrame!==null)throw Error('Animación residual');[...map.querySelectorAll('.node')].find(n=>norm(n.title).trim()==='reino del terror').click();focusRow(selected);title(row(selected))"),
            ("cancelLaw",cancelMove),
            ("panLaw",pan),
            ("farLaw","zoom(.01);if(camera.z!==.15)throw Error('Zoom');"+pan),
            ("freshLaw","draw();camera.z"),
            ("engineers","branch='Right';render();if(visible().some(x=>side(x)==='Left')||!visible().some(x=>side(x)==='Right'))throw Error('Ramas');visible().length"),
            ("checkRight",collisions),
            ("panRight",pan),
            ("flatLaw","tools.firstChild.click();"+pan),
            ("restoreLaw","tools.firstChild.click();vanilla"),
            ("resume","pickGroup(catalog.category[1].id);selected"),
            ("books","(()=>{const id=selected;for(const x of [...catalog.category,...catalog.law]){selected=x.id;inspect()}selected=id;inspect();return catalog.law.length})()"),
            ("copy","create(selected); [selected,title(row(selected))]"),
            ("move","(()=>{let b=$('.node.selected'),r=b.getBoundingClientRect();const evt=(x,y)=>({clientX:r.x+x,clientY:r.y+y,target:b,button:0});let real=view.setPointerCapture;view.setPointerCapture=()=>{};view.onpointerdown(evt(0,0));view.onpointermove(evt(step()[0]*camera.z*2,0));view.onpointerup(evt(step()[0]*camera.z*2,0));view.setPointerCapture=real;return coords(row(selected))})()"),
            ("link","connect(catalog.law[0].id,selected); [edges(requires(row(selected))),changes.size]"),
            ("tech","[mode,map.children.length,selected]"),
            ("tabs","if(techTabs().length!==4||document.querySelectorAll('.level').length!==5||visible().length!==17)throw Error('Nuevo hogar');techTabs().map(title)"),
            ("cancelTech",cancelMove),
            ("panTech",pan),
            ("freshTech","draw();camera.z"),
            ("flatTech","tools.firstChild.click();"+pan),
            ("restoreTech","tools.firstChild.click();vanilla"),
            ("profiles","(()=>{const original=campaign;for(const s of campaigns){campaign=s;for(const t of techTabs()){pickGroup(t.id);if(!visible().length)throw Error(s.name)}}campaign=original;pickGroup(catalog.tab[0].id);recipes();$('#recipes select').value='art';$('#recipes select').onchange();const atlas=[...document.querySelectorAll('.atlas')];if(atlas.length!==(UI.release.news?77:76)||UI.release.news&&!atlas.some(x=>x.querySelector('img')?.src.endsWith('/a4aed5c3.png')))throw Error('atlas');$('#recipes').close();if(UI.refs[kind].length){compare();if(!$('#reference').open)throw Error('Comparación');$('#reference').close()}else if([...$('#actions').children].some(b=>b.textContent==='Capturas'))throw Error('Capturas ausentes');return UI.sizes})()"),
            ("catalog","(()=>{const id=selected;for(const x of [...catalog.tab,...catalog.tech]){selected=x.id;inspect()}selected=id;inspect();return catalog.tech.length})()"),
            ("tab","create(catalog.tab[0].id); [group,selected]"),
            ("techcopy","create(catalog.tech[0].id);edit(selected,{hours:2.5,cost:[['Wood',11]]});[type(selected),title(row(selected)),changes.size]"),
            ("event","[mode,visible().length,title(row(selected))]"),
            ("filter","if(visible().some(technical)||!$('.story')||!$('.preview'))throw Error('filtro');visible().length"),
            ("entries","(()=>{const id=selected;for(const t of ['event','dilemma','modifier','effect'])for(const x of catalog[t].filter((x,i)=>i%17===0)){selected=x.id;inspect()}selected=id;inspect();return title(row(id))})()"),
            ("world","if(nav.children[1].textContent!=='Tierrahelada')throw Error('Traducción de Tierrahelada');nav.children[1].click(); [world,visible().length]"),
            ("dilemma","tools.children[1].click();create(selected);[type(selected),changes.size]"),
            ("back","[mode,changes.size]"),
            ("redo","[mode,changes.size]"),
            ("wizard","switchStories('event','city');eventWizard();$('#results button').click();if(!changes.has(selected)||decisions(row(selected)).length!==1)throw Error('Asistente');title(row(selected))"),
            ("story","focusRow(decisions(row(selected))[0].id);chooseArt(row(selected),'foreground');$('#results button').click();if(!$('.illustration img')||row(selected).choices.length!==2)throw Error('Galería');changes.size"),
            ("consequence","if(commonEffects.size<6)throw Error('Efectos');[...body.querySelectorAll('button')].find(x=>x.textContent.startsWith('+ Esperanza')).click();$('#results button').click();if(!row(selected).choices[0].effects.length)throw Error('Consecuencia');commonEffects.size"),
            ("land","if(mode!=='land'||WORLDS.length!==14)throw Error('Tierrahelada');[region.name,sites().length]"),
            ("cancelLand",cancelMove),
            ("panLand","landCamera.x+=1000;landCamera.z-=2000;landZoom(1.7);if(!$('.site.chosen')||$('.site.chosen').dataset.site!==site)throw Error('Selección');site"),
            ("regions","(()=>{let count=0;for(const w of WORLDS){region=w;for(const v of w.variants){variant=v;if(!sites().length)throw Error('vacío');count++}}region=WORLDS[4];variant=region.variants[0];landCamera=site=null;renderLand();return count})()"),
            ("place","tools.firstChild.click();changeSite({x:1200,z:3450,start:true,resources:1.75});landLink=true;pickSite(sites()[0]);if(sites().at(-1).reveals.length!==1)throw Error('Conexión');sites().length"),
            ("undoLand","if(sites().at(-1).reveals.length)throw Error('Historial');site"),
            ("autumn","if(sites().at(-1).reveals.length!==1)throw Error('Rehacer');site")

        ]
        let sequence=onlyMenu ? previews : steps
        let selectionSteps:Set<String>=["menu","dlc","law","copy","tech","techcopy","event","dilemma","land"]
        func next(_ i:Int) {
            guard let page=web(window.contentView!) else{print("Falta WKWebView");exit(1)}
            if i==sequence.count {
                if onlyMenu {exit(0)}
                do {
                    let bundle=studio.work
                    let tmp=out.appendingPathComponent(UUID().uuidString+".frostmod")

                    _=try bundle.save(tmp,studio.engine,previous:nil)
                    let (loaded,_)=try ModWorkspace.open(tmp,studio.engine)
                    guard bundle.extras.trees==loaded.extras.trees, loaded.extras.treeCount==6,loaded.extras.land != nil,loaded.extras.land == bundle.extras.land,loaded.extras.menu?.contains("La colonia") == true else { print("Persistencia incorrecta");exit(1) }
                    guard let menu=loaded.extras.menu,menu==bundle.extras.menu else {exit(1)}
                    try Data(menu.utf8).write(to:out.appendingPathComponent("menu.json"))
                    print(try editorTool(dir,["menu",out.path]))
                    let files=try loaded.cookFiles(studio.engine)
                    guard !files.keys.contains(where:{$0.contains("menu")}) else {exit(1)}
                    studio.extra.exportMenu=true
                    let mixed=try studio.work.cookFiles(studio.engine)
                    guard mixed.keys.contains(where:{$0.hasSuffix(".frostmenu.json")}) else {exit(1)}
                    print(try runCook(dir,mixed,.check,nil))
                    try files.first(where: { $0.key.hasSuffix(".frosttree.json") })!.value.write(to:out.appendingPathComponent("ui.frosttree.json"))
                    if CommandLine.arguments.count>3 { print(try runCook(dir,files,.zip,out.appendingPathComponent("UI.zip"))) }
                    try FileManager.default.removeItem(at:tmp)
                    print("OK · WebKit, cambios, historial, guardado y reapertura")
                    exit(0)
                } catch {print(error);exit(1)}
            }
            let (name,code)=sequence[i]
            page.evaluateJavaScript(code){ result,error in
                print(name,result ?? "sin salida",error as Any,studio.report)
                if let error=error {print((error as NSError).userInfo);exit(1)}
                func advance(){
                    if !onlyMenu && selectionSteps.contains(name) {
                        let selection=studio.currentOriginal?.id
                        guard let selection,let row=OriginalRecord.index[selection] else {
                            print("Falta el original en",name);exit(1)
                        }
                        if name=="menu" {precondition(row.name=="MainMenuPanel")}
                        if name=="dlc" {precondition(row.name=="MainMenuDLC")}
                        if name=="land" {precondition(row.kind=="Tierrahelada · Sorteo")}
                        if name=="law" || name=="copy" {precondition(row.kind.hasPrefix("society ·"))}
                        if name=="tech" || name=="techcopy" {precondition(row.kind.hasPrefix("technologies ·"))}
                        if name=="event" || name=="dilemma" {precondition(row.kind.hasPrefix("gameevents ·") || row.kind.hasPrefix("dilemmas ·"))}
                        print("OK · Selección",name,selection)
                    }
                    if name=="layout" || name=="key" {studio.undo()}
                    if name=="undoMenu" {studio.undo(true)}
                    if name=="dlc" {studio.section = .laws}
                    if name=="consequence" {studio.section = .land}
                    if name=="place" {studio.undo()}
                    if name=="undoLand" {studio.undo(true)}
                    if name=="link" {studio.section = .research}
                    if name=="techcopy" {studio.section = .events}
                    if name=="dilemma" {studio.undo()}
                    if name=="back" {studio.undo(true)}
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.35){next(i+1)}
                }
                if onlyMenu || ["panLaw","farLaw","freshLaw","panTech","freshTech","panLand","wide","law","tech","event","menu","labour","engineers","news","settings","dlc","land","autumn","consequence"].contains(name){
                    DispatchQueue.main.asyncAfter(deadline:.now()+(onlyMenu ? 1.4:0.85)) {
                        page.takeSnapshot(with:nil){image,err in
                            guard let raw=image?.tiffRepresentation,
                                  let png=NSBitmapImageRep(data:raw)?.representation(using:.png,properties:[:])
                            else {print("Falta captura",name,err as Any);exit(1)}
                            do {
                                try png.write(to:out.appendingPathComponent(name+".png"))
                                if let previous=["freshLaw":"farLaw","freshTech":"panTech"][name] {
                                    let moved=try Data(contentsOf:out.appendingPathComponent(previous+".png"))
                                    guard moved==png else {print("Diferencia después de redibujar",previous);exit(1)}
                                }
                            } catch {print(error);exit(1)}
                            advance()
                        }
                    }
                } else {advance()}
            }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+1.6){next(0)}
        DispatchQueue.main.asyncAfter(deadline:.now()+160){exit(2)}
        app.run()
    }
}
