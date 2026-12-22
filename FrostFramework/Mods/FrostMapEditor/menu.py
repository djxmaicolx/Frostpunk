"""Entrada de Editor de mapas para el compositor mainMenu de FrostFramework 0.6 b7/b8."""
from importlib.util import module_from_spec
import struct
from types import SimpleNamespace
import zlib


ENTRY_X = 940  # +138 en el lienzo 1280 × 720, unos 221 px a 2048 de ancho.
# Índice que recibe MEOpenMap, índice de la plantilla del SDK y clave de idioma.
STORIES = ((4, 'BUILDERS'), (0, 'DEFAULT'), (1, 'TechHaven'),
           (2, 'REFUGEES'), (3, 'WINTERHOME'), (5, 'Reconquest'))


def menu_spec(custom_title, blocked="No se pudo abrir el mapa"):
    """La primera tarjeta abre el selector de historia y la segunda el proyecto."""
    if not (isinstance(custom_title, str) and custom_title.strip()
            and len(custom_title) <= 64 and custom_title.isprintable()):
        raise ValueError("Nombre de mapa personalizado no válido")
    if not (isinstance(blocked, str) and blocked.strip() and len(blocked) <= 40 and blocked.isprintable()):
        raise ValueError("Aviso de bloqueo no válido")

    def page(heading):
        # El selector Infinito separa cada rótulo en título (17) y subtítulo (23).
        return dict(title=heading, choices=[
            ["Nuevo", "desde un mapa del juego", "6 mapas de historia · Lienzo vacío"],
            ["Abrir mapa", "personalizado", custom_title],
        ])

    # El esquema 4 conserva el fondo y los dos realces del juego. Para el aviso
    # se reutiliza el selector con el título cambiado y Volver siempre disponible.
    return dict(schema=4, prefix="FFME", title="Editor de mapas",
                pages={"CHOICE": page("Editor de mapas"), "BLOCKED": page(blocked)})


def story_panel(tree, ui):
    """Reducir la rama del selector de escenarios del SDK a seis lienzos.

    Cada ilustración, título, descripción y punto activo comparten visibilidad.
    Solo los cuatro UIButton de navegación interactúan con el editor.
    """
    from recipe_reader import value
    prefix = 'FRAME/FFME_MAPS'
    panel = ui.find(tree, prefix)
    nodes = [n for n in tree['recipes'] if n['path'].startswith(prefix + '/')]
    discard = {n['offset'] for n in nodes}
    presets = {}
    for p in tree['presets']:
        presets.setdefault(p['owner_offset'], []).append(p)

    def retain(path, parent=panel, name=None, **fields):
        source = prefix + '/' + path
        node, = [n for n in nodes if n['path'] == source]
        node['parent_offset'] = parent['offset']
        if name:
            node['name'] = name
        for n in (node, *presets.get(node['offset'], ())):
            for key, v in fields.items():
                if key in n['properties']:
                    prop = n['properties'][key]
                    if isinstance(v, tuple):
                        prop['value'][:len(v)] = v
                    else:
                        prop['value'] = v
        discard.difference_update(n['offset'] for n in nodes
                                  if n['path'] == source or n['path'].startswith(source+'/'))
        return node

    browse = 'FF_BROWSE/'
    selector = browse + 'SCENARIO_TITLE/SCENARIO_SELECTOR/'
    dots = browse + 'SCENARIO_TITLE/carousel_points_container/CAROUSEL_DOTS_LAYOUT/'
    details = browse + 'SCENARIO_DETAILS/'
    retain('FF_BACKDROP')
    retain('FF_PAPER')
    retain(browse+'FF_TITLE', Text='SELECCIONAR MAPA')
    retain(details+'FF_INFO_4/FF_DLC', name='FF_NOTE', Text='Lienzo vacío · Sin iniciar la campaña',
           Position=(966, 486, 0, 9), **{'Font size': 15})
    for i, x in enumerate((782, 1150)):
        retain(selector+f'FF_ACTION_{i}', Position=(x, 193, 0, 12), Size=(26, 26))
    choose = retain(browse+'FF_ACTION_2')
    retain(browse+'FF_ACTION_2/TEXT', choose, Text='ABRIR')
    retain(browse+'FF_BACK')
    for i, (src, key) in enumerate(STORIES):
        slide = retain(f'FF_SLIDE_{src}', name=f'FF_SLIDE_{i}', Hidden=bool(i))
        title = retain(selector+f'FF_NAME_{src}', slide, 'FF_NAME', Hidden=False,
                       Position=(966, 193, 0, 8), Size=(330, 42))
        text = retain(details+f'FF_INFO_{src}/DESCRIPTION_TEXT', slide,
                      Position=(966, 342, 0, 8), Size=(362, 220))
        label = 'Generated/ScenariosConfig/Scenarios/' + key
        ui.check(value(title, 'Localized') and value(title, 'Text') == label+'/DisplayName'
                 and value(text, 'Localized') and value(text, 'Text') == label+'/Description',
                 'EDITOR_MENU_LOCALIZATION')
        # Los puntos fijos del carrusel son hijos directos del panel. Mover
        # su marca a la ficha correspondiente evita forzar el UILayout.
        x = 913 + 18*i
        dot = dots + f'FF_POINT_{i}'
        retain(dot, Position=(x, 144, 0, 7))
        retain(dot+f'/FF_MARK_{i}', slide, 'FF_MARK', Position=(x, 146, 0, 8), Hidden=False)
    tree['recipes'] = [n for n in tree['recipes'] if n['offset'] not in discard]
    tree['presets'] = [p for p in tree['presets'] if p['owner_offset'] not in discard]


def compile_menu(repo, menus):
    """Adaptar únicamente los elementos propios del panel 88 compuesto con el SDK."""
    import menu_templates as ui
    from recipe_reader import parse, value
    from recipe_roundtrip import serialize

    ui.check(len(menus) == 1 and menus[0].get('prefix') == 'FFME' and
             menus[0].get('schema') == 4, 'EDITOR_MENU_SLOT')
    data, index = ui.compile_menu(repo, menus)
    header = ui.HEADER + struct.pack('<Q', 1)
    raw = zlib.decompress(data, 31)
    ui.check(index == header + ui.ROW.pack(ui.PANEL, len(data), len(raw), 0, 1),
             'EDITOR_MENU_INDEX')
    result = raw if getattr(ui, 'EDITOR_MENU', False) else adapt_panel(raw, ui)
    codec = zlib.compressobj(9, zlib.DEFLATED, 31)
    block = codec.compress(result) + codec.flush()
    return block, header + ui.ROW.pack(ui.PANEL, len(block), len(result), 0, 1)


def sync_menu(framework, menus):
    """Usar el publicador y su diario sin sustituir el compilador de otros mods."""
    import menu_resources

    # Instancia privada del publicador b7/b8. El original y el módulo compartido
    # menu_templates permanecen intactos incluso si la publicación se interrumpe.
    spec = menu_resources.__spec__
    publisher = module_from_spec(spec)
    spec.loader.exec_module(publisher)
    publisher.ui = SimpleNamespace(**(vars(publisher.ui) | {'compile_menu': compile_menu}))
    return publisher.sync(framework, menus)


def adapt_panel(raw, ui):
    from recipe_reader import parse, value
    from recipe_roundtrip import serialize
    tree = parse(raw)
    entry = ui.find(tree, 'FRAME/FFME_LOBBY_BUTTON')
    presets = [p for p in tree['presets'] if p['owner_offset'] == entry['offset']]
    ui.check(entry['class_name'] == 'UIButtonRecipe' and value(entry, 'Bi-state') and
             value(entry, 'Size')[:2] == [152, 36] and
             [p['name'] for p in presets] == ['DISABLED', 'ENABLED', 'HIGHLIGHTED', 'PRESSED'],
             'EDITOR_MENU_BUTTON')
    # Verificación independiente del serializador. No deben variar otros controles,
    # ni la geometría del selector, ni las opciones originales de Cargar partida.
    expected = bytearray(raw)
    for node in [entry, *presets]:
        position = node['properties']['Position']
        ui.check(position['value'][0] == 802 and position['value'][2:] == [0,3], 'EDITOR_MENU_POSITION')
        position['value'][0] = ENTRY_X
        struct.pack_into('<f', expected, position['offset'], ENTRY_X)
    ui.check(serialize(tree) == expected, 'EDITOR_MENU_POSITION')
    story_panel(tree, ui)
    result = serialize(tree)
    ui.check(serialize(parse(result)) == result, 'EDITOR_MENU_ROUNDTRIP')
    return result
