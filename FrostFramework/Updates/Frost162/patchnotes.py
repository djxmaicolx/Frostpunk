"""Ficha de Novedades 1.6.2 sobre el historial y los controles nativos de Mac."""
import ui
from verify_162 import check

CONFIG = 'configs/frostpunkpatchnotesconfig.bin'
MENU = 'ui/menu/mainmenuscreen.binarytemplate'
SCREEN = 'ui/menu/mainmenusplashscreen.binarytemplate'
NAME = 'PATCHNOTES_1.6.2'
ART = b'illustration/monument-illustration.texture'
PREFIX = b'UI/Menu/Patch_1_6_2_notes_'
KEYS = tuple(PREFIX+k for k in (b'0_header', b'0_description', b'1_bug_fix_header', b'1_bug_fix_description'))

# En Mac lo desbloquea el evento de inicio de ciudad. No hay suscripción.
INTRO = {
    'spanish': 'El monumento se desbloquea al empezar una partida nueva en el modo Infinito. No se añade a partidas anteriores.\nUn aviso te confirmará que ya puedes construirlo.',
    'english': 'Start a new game in Endless Mode to unlock the monument. It is unavailable in older saves.\nA pop-up confirms the unlock.',
    'polish': 'Aby odblokować pomnik, rozpocznij nową grę w trybie nieskończonym. Pomnik nie jest dostępny w starszych zapisach.\nOdblokowanie potwierdzi komunikat.',
    'french': 'Le monument se débloque au début d’une nouvelle partie en mode Sans fin. Il est indisponible dans les anciennes sauvegardes.\nUn message confirme le déblocage.',
    'italian': 'Il monumento si sblocca iniziando una nuova partita in modalità Infinita. Non è disponibile nei vecchi salvataggi.\nUn messaggio ne conferma lo sblocco.',
    'german': 'Das Denkmal wird zu Beginn einer neuen Partie im Endlosmodus freigeschaltet. In älteren Spielständen ist es nicht verfügbar.\nEine Meldung bestätigt die Freischaltung.',
    'japanese': 'エンドレスモードで新しいゲームを開始すると記念碑が解放されます。以前のセーブデータでは利用できません。\n解放時に確認メッセージが表示されます。',
    'chinese': '在无尽模式中开始新游戏即可解锁纪念碑。旧存档中无法使用。\n解锁后会弹出确认消息。',
    'korean': '무한 모드에서 새 게임을 시작하면 기념비가 잠금 해제됩니다. 이전 저장 파일에서는 사용할 수 없습니다.\n잠금 해제 시 확인 메시지가 표시됩니다.',
    'russian': 'Памятник открывается в начале новой игры в бесконечном режиме. В старых сохранениях он недоступен.\nПри открытии появится уведомление.',
    'brazilian': 'O monumento é desbloqueado ao iniciar um novo jogo no modo Infinito. Ele não está disponível em partidas salvas anteriormente.\nUma mensagem confirma o desbloqueio.',
    'turkish': 'Anıtın kilidi Sonsuz Mod’da yeni bir oyuna başladığında açılır. Eski kayıtlarda kullanılamaz.\nKilidin açıldığını bildiren bir mesaj görünür.',
}

# Precisar la plataforma de la lista publicada. No certifica una partida en Mac.
HEADINGS = {
    'english': 'Fixes in Windows 1.6.2', 'spanish': 'Correcciones en Windows 1.6.2',
    'polish': 'Poprawki w wersji 1.6.2 na Windows', 'french': 'Correctifs de la version Windows 1.6.2',
    'italian': 'Correzioni per Windows 1.6.2', 'german': 'Korrekturen für Windows 1.6.2',
    'japanese': 'Windows 版 1.6.2 の修正点', 'chinese': 'Windows 版 1.6.2 修复内容',
    'korean': 'Windows 버전 1.6.2 수정 사항', 'russian': 'Исправления в версии 1.6.2 для Windows',
    'brazilian': 'Correções da versão 1.6.2 para Windows', 'turkish': 'Windows 1.6.2 düzeltmeleri',
}

FIXES_ES = """- Se ha ajustado la zona de colisión del monumento a los constructores.
- Los controles de dificultad de Economía vuelven a funcionar en los escenarios.
- Tras perder en modo Superviviente, «Un nuevo hogar» ya no se inicia en ese modo por error.
- El taller de máquinas ya no emite vapor cuando está inactivo.
- Se ha mejorado la interfaz del Libro de leyes en «El último otoño».
- Se ha corregido la aparición de comas al principio de muchas palabras.
- Se han revisado y corregido las traducciones.
- Se han corregido otros errores menores y se han introducido pequeñas mejoras."""


def notes(language, reference):
    values = {k:v.removeprefix('|old|').strip() for k,v in reference.items() if k.startswith(PREFIX)}
    check(values.keys()==set(KEYS) and all(values.values()), 'Notas de Windows incompletas')
    title, intro, heading, fixes = KEYS
    values[intro] = '- '+INTRO[language].replace('\n','\n- ')
    values[fixes] = values[fixes].removeprefix(values[heading]+'\n')
    if language=='spanish':
        check(values[title]=='Monumento a los constructores' and values[heading]=='Correcciones de errores',
              'Títulos de la ficha española')
        values[fixes] = FIXES_ES
    check(len(values[fixes].splitlines())==8 and all('|old|' not in v for v in values.values()),
          'Lista de correcciones incompleta')
    values[heading] = HEADINGS[language]
    values[title], = [v for k,v in reference.items() if b'/Cultural/Statue/' in k and k.endswith(b'/Display name')]
    return values


def config(base, reference, codec):
    kind = 'FrostpunkPatchnotesConfig'
    model, source = (codec.parse(raw,kind) for raw in (base,reference))
    rows = model['Patchnotes']
    latest = source['Patchnotes'][-1]
    check(len(rows)==10 and rows[-1]['Splash panel element name']=='PATCHNOTES_1.6.0' and
          rows[-1]['Show in splash panel'] and latest['Splash panel element name']==NAME and
          latest['Show in splash panel'] and latest['Full patchnotes url'].startswith(
              'https://store.steampowered.com/news/app/323190/view/'), 'Historial inesperado')
    rows[-1]['Show in splash panel'] = False
    rows.append(latest)
    result = codec.encode(kind,model)
    check(result==reference, 'Diferencias adicionales en las notas')
    # OnClose escribe la versión del proyecto Mac. La comparación automática
    # debe usar esa misma versión, independientemente del título de la ficha.
    version = latest['Version']
    check([version[k] for k in ('Major','Minor','Patch')] == [1,6,2], 'Versión de las notas')
    version['Patch'] = 1
    return codec.encode(kind,model)


def watermark(base):
    tree = ui.parse(base)
    check(ui.serialize(tree) == base, 'Formato del menú de Mac')
    button, = [n for n in ui.walk(tree['screen']) if n['name'] == 'WATERMARK']
    label, = button['children']
    check(button['class_name'] == 'UIButtonRecipe' and label['name'] == 'TEXT' and
          label['class_name'] == 'UITextRecipe' and not label['children'] and
          not label['properties']['Localized']['value'], 'Rótulo de versión inesperado')
    # Init solo sobrescribe el hijo llamado TEXT. Conservar WATERMARK y sus eventos.
    label['name'] = 'FROST162_VERSION'
    for state in [label, *label['presets']]:
        prop = state['properties'].get('Text')
        if prop is not None:
            check(prop['value'] == 'FROSTPUNK  v1.0 ', 'Texto de versión inesperado')
            prop['value'] = 'FROSTPUNK v1.6.2'
    result = ui.serialize(tree)
    check(ui.serialize(ui.parse(result)) == result, 'Reconstrucción del menú')
    return result


def layout(tree):
    node, = [n for n in ui.walk(tree['screen']) if n['name']=='SPLASH_LAYOUT']
    return node['children']


def screen(base, reference):
    tree, source = map(ui.parse,(base,reference))
    check(ui.serialize(tree)==base and ui.serialize(source)==reference and tree['guid']==source['guid'],
          'Formato de Novedades incompatible')
    history, windows = layout(tree), layout(source)
    entry = windows[0]
    check(entry['name']==NAME and [n['name'] for n in history]==[n['name'] for n in windows[1:]],
          'Orden de las fichas')
    # Los offsets son identidades internas de F4. Los de ambas raíces se solapan.
    classes = {n['class_name'] for n in ui.walk(tree['screen'])}
    for node in ui.walk(entry):
        check(node['class_name'] in classes, 'Control ajeno a Mac')
        node['offset'] += len(base)
        for preset in node['presets']:
            preset['offset'] += len(base)
            preset['owner_offset'] = node['offset']
    history.insert(0,entry)
    result = ui.serialize(tree)
    check(ui.serialize(ui.parse(result))==result,'Reconstrucción de Novedades')
    return result
