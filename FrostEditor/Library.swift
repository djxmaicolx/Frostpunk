import SwiftUI

struct Guide {
    let area,title,icon,summary:String
    let steps:[(String,String)]
    let target:String
    init(_ area:String,_ title:String,_ icon:String,_ summary:String,_ target:String,_ steps:[(String,String)]) {
        self.area=area;self.title=title;self.icon=icon;self.summary=summary;self.steps=steps;self.target=target
    }
    func matches(_ text:String)->Bool {text.isEmpty || ([title,area,summary,target]+steps.flatMap{[$0.0,$0.1]}).contains{$0.localizedStandardContains(text)}}
}
let guides = [
    Guide("Mapas","Ciudad de prueba","clock","Simula el proyecto en Metal o en Plano sin abrir Frostpunk.","",[
        ("Inicio","En Mapa elige dificultad e inicia la prueba. Empieza en pausa. La ciudad comparte el reloj y las reservas incluso con la ficha cerrada."),
        ("Construir","Selecciona un tipo y pulsa en el terreno o utiliza un hueco libre. Comprueba el acceso, la reserva de materiales y la cuadrilla. Asigna personal cuando termine la obra."),
        ("Ciudad","Controla el generador, firma leyes e investiga con el taller. Los ajustes de recursos y las señales manuales sirven para ensayar condiciones concretas."),
        ("Persistencia","El proyecto conserva los diseños, tipos y lógicas. Al salir se descartan el tiempo, las órdenes, las existencias y las instancias creadas en la prueba."),
        ("Alcance","El cálculo térmico, el transporte y la salud son aproximaciones. Los acontecimientos narrativos y los controladores originales requieren contraste en partida.")]),
    Guide("Mapas","Exportar FrostCity","mountain.2","Crea una ciudad independiente de Infinito en Resistencia.","",[
        ("Crear","Usa Mapa → Mapas → Personalizados. Crea un terreno o abre un .frostmod, un .frostscene o su ZIP. Mantén el generador y el almacén en el anillo inicial. Coloca pilas, vetas y árboles desde Objetos."),
        ("Preparar","En Proyecto → Proyecto y exportación completa la ficha y pulsa Validar ciudad. Las mallas de biblioteca son decorativas salvo los recursos reconocidos. El acorazado de Invernia usa su perfil animado 0.2.3."),
        ("Exportación","El acorazado animado requiere el perfil local de desarrollo MacCity/dev1. Conserva el .frostmod para editar. Escena suelta guarda solo el .frostscene."),
        ("macOS","Con el juego cerrado, coloca el ZIP en FrostFramework/Mods. Usa FrostFramework 0.5 con Frost162 y abre el juego desde Steam."),
        ("Windows","Con el juego cerrado, guarda un solo ZIP en FrostFramework/Mods. Pulsa Jugar en Steam 1.6.2 y comprueba READY. Al salir espera EXIT OK en FrostFramework.log antes de cambiar el ZIP.")]),
    Guide("Proyectos","Proyecto .frostmod","shippingbox","Reúne la jugabilidad, una escena y los activos locales en una carpeta.","",[
        ("Crear","Elige un ID en Edificios y recetas. Abre un diseño desde Mapa o prepara un mapa. En Proyecto añade nombre y autor. Guardar proyecto crea una carpeta .frostmod en FrostEditor Cache/Proyectos o en otra ubicación. Solo las carpetas .frostmod de Proyectos aparecen en Personalizados."),
        ("Editar","Jerarquía permite ocultar y bloquear objetos. Usa Pincel en Plano o Metal. Cada mapa permite elevar y hundir terreno, pintar 16 materiales y revisar el resultado en Metal."),
        ("Revisar","En Proyecto pulsa Validar con FrostFramework. Cada carpeta del ZIP incluye un mod.json. El mapa y los árboles se asignan al mod seleccionado. Los datos locales se conservan en .frostmod."),
        ("Probar","Con Frostpunk y FrostShell cerrados, usa Probar en Frostpunk y luego Preparar y abrir. Inicia una ciudad nueva. Al cerrar ambos, pulsa Retirar prueba antes de volver a jugar.")]),
    Guide("Proyectos","Modelo estático","cube.transparent","Exporta modelos y sus cubiertas de nieve con FrostFramework 0.5.","",[
        ("Preparar","En Activos propios, importa una malla y un PNG opaco. Asigna el albedo y coloca el modelo en la escena. El exportador usa ImageMagick 7 y admite hasta ocho modelos por sesión según el tamaño comprimido. Cada modelo admite dos piezas de hasta 65.535 vértices."),
        ("Material","Usa PNG de datos RGB de 8 bits con rugosidad en verde y metalicidad en azul. Añade normales tangentes OpenGL o invierte Y para DirectX. También se admite un _NOR RGBA ya empaquetado con rugosidad, Y, metalicidad y X. El alfa del _NOR es un dato de relieve. Mantén al menos un eje del atlas en 2048 o menos."),
        ("Nieve","Activa Cubierta automática de nieve en la malla. Ajusta el espesor en milésimas del lado mayor en planta y la inclinación máxima. Las caras resguardadas por el mismo modelo quedan protegidas. Comprueba el resultado en Metal. Es una pieza fija que se conserva al cambiar el clima."),
        ("Probar","Cada modelo tiene identificadores propios. Valida el proyecto para comprobar los límites del paquete. Inicia una ciudad nueva. Tras cerrar el juego usa Retirar prueba antes de abrir otras campañas.")]),
    Guide("Proyectos","Libro de leyes","book","Coloca una ley propia en un libro original.","Leyes",[
        ("Elegir","Selecciona Adaptación, Propósito, Trabajo o Administración. El número sobre una casilla indica que contiene alternativas."),
        ("Crear","Usa + Ley para elegir una plantilla o duplica la selección. Arrastra la copia a su casilla. Revisa el nombre, las exclusiones, los requisitos, los efectos y el tiempo."),
        ("Conectar","Selecciona la ley anterior, pulsa Conectar y elige qué ley desbloquea. Quita una conexión en Caminos de entrada. Las campañas permiten firmar o bloquear al inicio.")]),
    Guide("Proyectos","Tecnologías y pestañas","gearshape.2","Diseña una rama o añade una investigación.","Investigaciones",[
        ("Elegir","Abre una de las nueve pestañas del juego o crea otra con + Pestaña. Niveles reúne las entradas sin pestaña."),
        ("Investigar","Pulsa + Investigación, elige una plantilla y revisa el coste, la duración y las campañas. Una copia no hereda las referencias externas que desbloquean edificios."),
        ("Efectos","En Modificadores puedes editar el original compartido o crear una copia propia. Valida antes de probar en una ciudad nueva.")]),
    Guide("Proyectos","Eventos y dilemas","bubble.left.and.bubble.right","Crea un evento con una decisión para el jugador.","Eventos",[
        ("Elegir","Filtra Ciudad o Tierrahelada y elige un evento de la campaña. Una copia hereda la carpeta de su plantilla. Revisa el desencadenante, las condiciones y la probabilidad."),
        ("Decidir","En Dilemas edita las respuestas y sus consecuencias. Vincular a un evento agrega la decisión a los efectos del evento. Revisa si ya tiene otro dilema.")]),
    Guide("Proyectos","Crear tu primer mod","plus.square","Cambia el coste de una carpa y revisa el resultado antes de exportar.","Carpa",[
        ("Dale un nombre","En Edificios y recetas, pulsa Nuevo proyecto. Elige un nombre de carpeta como casas_baratas y conserva la versión 1.0.0."),
        ("Cambia la madera","Abre Carpa en Edificios. Pulsa el lápiz de Madera, escribe 5 y aplica el cambio. La columna Original conservará el coste de 10."),
        ("Guarda el proyecto","Usa ⌘S. El archivo .frostproject.json conserva los originales y tus cambios. Puedes volver a abrirlo con ⌘O.")]),
    Guide("Proyectos","Compartir e instalar","shippingbox","El ZIP contiene una carpeta lista para instalar por cada mod del proyecto.","",[
        ("Prepara la entrega","Guarda el proyecto. Pulsa Exportar ZIP y elige una ubicación. Cada mod debe tener al menos un cambio."),
        ("Instala las carpetas","Cierra Frostpunk y FrostShell. Descomprime el ZIP y copia las carpetas de los mods en FrostFramework/Mods. Requiere Frostpunk 1.6.1 para Mac y FrostFramework 4.34 o posterior."),
        ("Desactiva un mod","Con el juego cerrado, añade .disabled al final del nombre de su carpeta. Retira ese sufijo para volver a activarlo.")]),
    Guide("Proyectos","Combinar mods","square.stack.3d.up","Un proyecto puede agrupar varios mods que se exportan juntos.","",[
        ("Añade un mod","Abre el menú con el nombre del mod y elige Añadir mod. Cambia de mod desde ese mismo menú."),
        ("Evita conflictos","Cada propiedad puede pertenecer a un solo mod del proyecto. Por ejemplo, uno puede cambiar la madera de la Carpa y otro el tiempo de construcción."),
        ("Define requisitos","En Editar mod, despliega Dependencias opcionales. Escribe madera@1.0.0 para exigir esa versión o una superior. Separa varios requisitos con comas. El cargador comprobará los mods externos al arrancar.")]),
    Guide("Jugabilidad","Costes y tiempos","clock","Cada edificio muestra los materiales y el tiempo que admite su configuración.","Carpa",[
        ("Elige la variante","Busca el edificio por su nombre. Cuando hay versiones específicas, comprueba el escenario en el título. Las variantes numeradas distinguen registros cuyo uso exacto sigue sin confirmarse."),
        ("Ajusta el valor","Los materiales de construcción admiten cantidades enteras positivas. Para reducir el tiempo a 45 minutos, escribe 0,75 horas."),
        ("Recupera el original","Pulsa la flecha circular de la fila para restablecer solo esa propiedad. Con ⌘Z puedes deshacer la última operación.")]),
    Guide("Jugabilidad","Producción y consumo","fork.knife","Una receta puede modificar lo que se gasta, lo que se obtiene o ambas cantidades.","Raciones normales",[
        ("Elige una receta","En Recetas, busca raciones. Las raciones normales y la sopa son recetas distintas."),
        ("Compara las cantidades","Consumo indica lo que se necesita y Producción indica lo que se obtiene. Revisa las dos cantidades por separado antes de exportar.")]),
    Guide("Jugabilidad","Almacenamiento","archivebox","Ajusta la capacidad de los depósitos por recurso.","Depósito de recursos",[
        ("Elige el tamaño","Busca Depósito de recursos o Almacén grande de recursos. Cada edificio tiene sus propios valores."),
        ("Define la capacidad","En Almacenamiento, cambia la fila del material que te interesa. La capacidad determina cuánto cabe. La producción se controla aparte.")]),
    Guide("Mapas","Mapas personalizados","mountain.2","Crea relieve sobre una de las 14 ciudades y expórtalo con FrostFramework 0.5.","map",[
        ("Base","Elige la ciudad en Mapa. Abre Pincel y activa Incluir terreno en el ZIP. Revisa las escenas que comparten ese terreno. El juego usará su entrada habitual."),
        ("Relieve","En Crear relieve elige un perfil o un PNG cuadrado en escala de grises sin alfa. Se suma al terreno inicial. Proteger el centro deja libres las primeras 15 unidades. Revisa el resultado en Metal. Cada aplicación se deshace con ⌘Z."),
        ("Materiales","Pinta con las capas 1 a 9 en invierno y 1 a 16 en El último otoño. Los PNG de material, el clima y las máscaras de pincel son locales. Los límites de Zonas siguen siendo independientes."),
        ("Probar","Guarda el .frostmod, valida en Proyecto y exporta o prepara una prueba. Activa un único terreno por sesión. Usa una ciudad nueva y revisa recursos, elevación y calles antes de jugar. Retira la prueba tras cerrar.")]),
    Guide("Mapas","Malla polar","circle.grid.cross","Construye en anillos desde el generador y comprueba la huella de cada edificio.","map",[
        ("Lee la malla","Activa Malla polar en Plano, Metal o 3D. El rojo indica la reserva central, el naranja las ocupaciones originales y el dorado las calles conectadas."),
        ("El último otoño","La campaña reserva los anillos 0 a 5 para la obra. Las carpas y el puesto médico empiezan en el 6. El puesto de recolección admite el anillo 0."),
        ("Ajusta el edificio","En Objetos, arrastra una carpa o pulsa su ficha. Usa Girar 90° o Buscar hueco cercano. Revisa los avisos de calle y guarda una copia para 0.5. La conexión efectiva se comprueba en partida.")]),
    Guide("Mapas","Dibujar calles","point.topleft.down.to.point.bottomright.curvepath","Une edificios al generador con rectas y arcos. Resistencia y Apacible comparten las calles. Constructores tiene su propia red.","map",[
        ("Empieza en la red dorada","Abre Calles en Plano, Metal o 3D. Con Radial arrastra desde el círculo del generador hasta la fachada. Con Arco recorre el anillo desde la recta hasta los demás edificios. Usa varios arcos para superar media vuelta."),
        ("Conectar edificios","Prueba una recta y un arco para cada fila de edificios ajustados. Si hay un obstáculo, traza un desvío a mano. ⌘Z deshace toda la propuesta."),
        ("Prueba una ciudad nueva","Comprueba los contactos y guarda una copia. Deja un solo diseño activo por escena entre todos los mods y los archivos antiguos de Maps. El acceso real se comprueba en partida.")]),
    Guide("Mapas","Mover recursos","move.3d","Los 14 mapas se abren en Metal. Las seis campañas admiten 3D. El plano sigue disponible en los catorce mapas.","map",[
        ("Busca el mapa","Elige un escenario o un modo infinito. Algunos nombres cambian según el modo. Roca colgante y Montañas de nieve aparecen en Constructores como Gran roca y Montículos nevados."),
        ("Orienta la vista","Usa WASD para desplazarte. En 3D, gira con Q/E y ajusta la velocidad de WASD en Cámara. Inicio recupera el encuadre de la foto. Los botones de vídeo encuadran otros dos momentos. Comparar superpone la referencia y bloquea la cámara hasta que salgas."),
        ("Explora la escena","Luz cambia el perfil horario. Activa Calles para resaltar la red original y usa Animación para detener o reanudar los efectos. Son ajustes de la vista. Los objetos y las reglas se guardan junto a los traslados en un diseño local."),
        ("Coloca el recurso","En Metal arrastra el recurso directamente. En 3D activa Editar 3D y arrastra el recurso o su punto. Pulsa Esc para cancelar antes de soltar. Puedes filtrar por material. Para un ajuste preciso, selecciónalo y escribe sus coordenadas. En el plano, X aumenta a la derecha y Z hacia arriba."),
        ("Recorre el plano","Arrastra el fondo para desplazarte. Usa los botones de zoom o el gesto del trackpad. El botón de la mira recupera la vista completa.")]),
    Guide("Mapas","Diseñar la ciudad","square.3.layers.3d","Añade objetos, define el perímetro y prepara las reglas de partida.","map",[
        ("Objetos","Busca una miniatura y arrástrala al mapa en cualquier vista. Los edificios compatibles se ajustan a sectores. En objetos libres edita el giro, la escala o la huella. Desde Propiedades → Función puedes usar otra plantilla sin cambiar la malla. Para una casa elige Vivienda → Casa y aplica el cambio. Pulsa Buscar hueco cercano y comprueba la calle. En 0.5 se exportan viviendas, edificios con sector y pilas compatibles. Las opciones marcadas solo diseño no se pueden exportar."),
        ("Zonas","Arrastra vértices del límite o de un bloqueo. Pulsa una arista para añadir un punto. Los bloqueos se pueden desplazar desde el interior."),
        ("Inicio","Selecciona una referencia y pulsa en el mapa. Elige la campaña base antes de personalizar población, suministros, hora, clima y tecnologías."),
        ("Metal","Con el selector puedes volver a Plano o, en campaña, a 3D. Clic izquierdo para seleccionar, arrastra para mover y clic derecho para examinar. Q y E giran, Espacio sube y C baja. Arrastra con el botón derecho para inclinar y girar la cámara. Mayús y arrastre desplaza la cámara. En Capas puedes mostrar los puntos editables.")]),
    Guide("Mapas","Validar y guardar","checkmark.circle","Comprueba los movimientos antes de guardar tu proyecto de mapa.","map",[
        ("Revisa los límites","Activa Límites para ver el perímetro y las zonas de bloqueo conocidas. Las colisiones y las variaciones de la partida requieren comprobación en el juego."),
        ("Valida los datos","En (…) elige Validar traslados para comprobar la reconstrucción y la restauración de la escena. Revisar diseño también analiza las huellas y las configuraciones compatibles."),
        ("Conserva el trabajo","Guarda el proyecto con ⌘S. En (…) puedes exportar el diseño JSON de una escena sin activos ni ajustes adicionales. Para llevar solo los traslados al juego, exporta .frostmap.json. No se instala nada automáticamente.")])
]
struct Library:View {
    @ObservedObject var s:Studio
    var body:some View {
        let list = guides.indices.filter{guides[$0].matches(s.search)}
        HStack(spacing:0){
            VStack(alignment:.leading,spacing:15){
                Text("Biblioteca").font(.custom("Georgia",size:23))
                Search(text:$s.search,prompt:"Buscar en las guías")
                ScrollView {
                    VStack(alignment:.leading,spacing:3){
                        ForEach(["Proyectos","Jugabilidad","Mapas"],id:\.self){section in
                            let ids=list.filter{guides[$0].area==section}
                            if !ids.isEmpty {
                                Text(section.uppercased()).captionStyle().padding(.top,13).padding(.bottom,5)
                                ForEach(ids,id:\.self){i in
                                    Entry(title:guides[i].title,icon:guides[i].icon,active:s.guide==i){s.guide=i}
                                }
                            }
                        }
                    }
                }
            }.padding(.horizontal,16).padding(.top,21).frame(width:276).background(GameSurface())
            if let current = list.contains(s.guide) ? s.guide:list.first {
                article(guides[current]).id(current)
            } else {ContentUnavailableView("Sin resultados",systemImage:"magnifyingglass",description:Text("Prueba con madera, mapa o instalar."))}
        }.onChange(of:list){_,ids in if !ids.contains(s.guide),let i=ids.first{s.guide=i}}
    }
    func article(_ g:Guide)->some View {
        ScrollView{
            VStack(alignment:.leading,spacing:22){
                Label(g.area.uppercased(),systemImage:g.icon).foregroundStyle(ice).font(.headline)
                Text(g.title).font(.custom("Georgia",size:30))
                Text(g.summary).font(.title3).foregroundStyle(dim)
                Divider()
                ForEach(g.steps.indices,id:\.self){i in
                    HStack(alignment:.top,spacing:18){
                        Text(String(i+1)).font(.headline).foregroundStyle(ice).frame(width:29,height:29).background(ice.opacity(0.13),in:Circle())
                        VStack(alignment:.leading,spacing:7){
                            Text(g.steps[i].0).font(.system(size:16,weight:.semibold))
                            Text(g.steps[i].1).font(.system(size:14)).foregroundStyle(dim).lineSpacing(4).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                        }
                    }
                }
                Button {
                    if let dest=SectionID.allCases.first(where: { $0.rawValue==g.target }) {s.section=dest}
                    else if g.target=="map" {s.section = .map}
                    else if let id=s.items.first(where:{$0.value.name==g.target && $0.value.visible})?.key {s.selectItem(id)}
                    else {s.section = .editor}
                } label:{Label("Abrir "+(g.target=="map" ? "Mapa":g.target.isEmpty ? "Edificios y recetas":g.target),systemImage:"arrow.up.right")}.buttonStyle(.borderedProminent).controlSize(.large).tint(.blue)
            }.frame(maxWidth:730,alignment:.leading).padding(40).frame(maxWidth:.infinity)
        }
    }
}
