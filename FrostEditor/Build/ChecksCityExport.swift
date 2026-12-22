import Foundation

@main struct ChecksCityExport {
  static func main() {
    do { try run() } catch { print(error.localizedDescription); exit(1) }
  }
  static func run() throws {
    setbuf(stdout,nil)
    let args = CommandLine.arguments
    let out = URL(fileURLWithPath:args[1])
    let engine = try Engine(EditorRuntime.cache)
    let ship = try ModWorkspace.open(URL(fileURLWithPath:args[2]),engine).0
    func roundTrip(_ w:ModWorkspace) throws -> ModWorkspace {
      let files = try w.cookFiles(engine)
      let path = "Mods/"+w.active+"/Maps/"+w.active+".frostscene"
      let manifest = "Mods/"+w.active+"/mod.json"
      precondition(Set(files.keys) == [path,manifest])
      let zip = out.appendingPathComponent(w.active+".zip")
      print(try runCook(engine.folder,files,.zip,zip))
      let second = out.appendingPathComponent(w.active+"-repeat.zip")
      _ = try runCook(engine.folder,files,.zip,second)
      let firstBytes = try Data(contentsOf:zip), secondBytes = try Data(contentsOf:second)
      precondition(firstBytes == secondBytes)
      let scene = out.appendingPathComponent(w.active+".frostscene")
      print(try runCook(engine.folder,files,.scene,scene))
      let standalone = try Data(contentsOf:scene)
      precondition(standalone == files[path])
      let solo = try CityImport.read(scene,engine)
      precondition(solo.active == w.active && solo.extras.behaviors == nil)
      let imported = try CityImport.read(zip,engine)
      precondition(solo.map.moves == imported.map.moves && solo.extras.instances.count == imported.extras.instances.count)
      for k in CustomGround.sizes.keys { precondition(solo.binaries[k]==imported.binaries[k]) }
      precondition(imported.extras.author == w.extras.author && imported.project.mods[w.active]?.version == w.project.mods[w.active]?.version)
      let saved = out.appendingPathComponent(w.active+".frostmod")
      _ = try imported.save(saved,engine,previous:nil)
      let copy = try ModWorkspace.open(saved,engine).0
      precondition(imported.map == copy.map && imported.binaries == copy.binaries)
      _ = try CityPlan(copy,engine)
      return copy
    }
    func mixed(_ base:ModWorkspace,_ label:String) throws {
      var custom=base.extras
      custom.behaviors = #"{"api":1,"version":1,"component":"LocalGrid","template":"$city","resources":{"power":0},"script":"resources.power = resources.power + dt"}"#
      let work=ModWorkspace(project:base.project,active:base.active,map:base.map,mode:base.mode,extras:custom,binaries:base.binaries)
      let combined = try work.cookFiles(engine)
      let key="Mods/"+base.active+"_logic/Behaviors/main.json"
      precondition(combined.count == 4 && combined[key] != nil)
      let zip=out.appendingPathComponent(label+".zip")
      print(try runCook(engine.folder,combined,.zip,zip))
      let imported=try CityImport.read(zip,engine)
      precondition(imported.extras.behaviors==custom.behaviors && imported.active==base.active)
      let saved=out.appendingPathComponent(label+".frostmod")
      _ = try imported.save(saved,engine,previous:nil)
      let reopened=try ModWorkspace.open(saved,engine).0
      let again=try reopened.cookFiles(engine)
      precondition(reopened.extras.behaviors==custom.behaviors && again[key]==combined[key])
      print("Lógica de ciudad conservada al importar, guardar, reabrir y volver a compilar",label)
    }
    let test = try roundTrip(ship)
    precondition(test.map.moves.count==367 && test.extras.instances.count==1)
    for k in CustomGround.sizes.keys { precondition(ship.binaries[k]==test.binaries[k]) }
    precondition(abs(test.extras.instances[0].elevation-0.03)<0.0001)
    print("Invernia · 367 recursos y terreno idéntico")
    try mixed(ship,"paso-mixed")
    let fresh = try ModWorkspace.newTerrain("Cañón de prueba",.ridge,nil,engine)
    var map = fresh.map, d = map.layout, extra = fresh.extras
    let center = engine.construction.grids[map.scene]!.nets["normal"]!.center
    for (j,key) in ["cffc3003","746fcfb5","5f783381","8a820911","048376c5","38424212","c275b7db","8d9556be","e05b4a0d","a48fad87"].enumerated() {
      let a = engine.assets[key]!
      d.objects.append(Placed(asset:key,name:a.name,pos:[center[0]+50,center[1]+Double(12*j)],
        rotation:10,solid:false,footprint:engine.footprints[key]!))
    }
    d.streets = [StreetPlan(inner:0,outer:3,start:90,span:0)]
    extra.brushes.append(BrushStroke(tool:.paint,radius:5,strength:1,material:2,path:[center]))
    extra.author = "Prueba de autoría"
    extra.customGround?.summary = "Descripción de prueba"
    map.setDesign(d)
    func edited() -> ModWorkspace {
      ModWorkspace(project:fresh.project,active:fresh.active,map:map,mode:fresh.mode,extras:extra,binaries:[:])
    }
    let reread = try roundTrip(edited())
    precondition(reread.map.layout.objects.count==10 && reread.map.layout.streets?.count==1)
    precondition(reread.extras.customGround?.summary==extra.customGround?.summary)
    precondition(reread.binaries["height"]!.contains(where:{$0 != 0}) && reread.binaries["layers"]!.contains(2))
    print("Ciudad nueva · relieve, material, calles y 10 objetos")
    try mixed(edited(),"city-mixed")
    d.zones![0][0]=d.zones![0][1]
    map.setDesign(d)
    do { _ = try CityPlan(edited(),engine); throw NSError(domain:"contorno aceptado",code:1) }
    catch let error as Problem { print("Rechazo ·",error.localizedDescription) }
  }
}
