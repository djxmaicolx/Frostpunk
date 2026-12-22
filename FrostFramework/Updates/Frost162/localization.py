"""Ajustes de texto de la adaptación local, independientes de la tienda."""
from verify_162 import check

PUBLIC = 'Generated/BuildingsConfig/Building tabs/Public/Display name'
CLAIM = 'Generated/MessagesConfig/Messages/_CONFIRMATION/Entries/StatueClaimed/'
NOTICE = {
    'english': 'You can now build the monument in this city. Open the construction menu and select “{}”.',
    'spanish': 'Ya puedes construir el monumento en esta ciudad. Abre el menú de construcción y selecciona «{}».',
    'polish': 'Możesz już zbudować pomnik w tym mieście. Otwórz menu budowy i wybierz „{}”.',
    'french': 'Vous pouvez désormais construire le monument dans cette ville. Ouvrez le menu de construction et sélectionnez « {} ».',
    'italian': 'Ora puoi costruire il monumento in questa città. Apri il menu di costruzione e seleziona «{}».',
    'german': 'Du kannst das Monument jetzt in dieser Stadt errichten. Öffne das Baumenü und wähle „{}“.',
    'japanese': 'この都市に記念碑を建設できるようになりました。建設メニューで「{}」を選択してください。',
    'chinese': '现在可以在这座城市建造纪念碑了。请打开建造菜单，选择“{}”。',
    'korean': '이제 이 도시에 기념비를 건설할 수 있습니다. 건설 메뉴에서 ‘{}’ 항목을 선택하세요.',
    'russian': 'Теперь в этом городе можно построить памятник. Откройте меню строительства и выберите раздел «{}».',
    'brazilian': 'Agora você pode construir o monumento nesta cidade. Abra o menu de construção e selecione “{}”.',
    'turkish': 'Artık bu şehirde anıt inşa edebilirsin. İnşaat menüsünü aç ve “{}” seçeneğini seç.',
}

# Cada fragmento debe aparecer exactamente una vez en el perfil verificado.
# No tocar separadores de listas, marcas de tiempo ni variables.
FIXES = {
    'english': [("In return,we'd", "In return, we'd")],
    'spanish': [('construir aserraderos,|#endif| y cortarlos.', 'construir aserraderos|#endif| y cortarlos.'),
                ('ruinas y pilas de carbón,|#else|pilas de carbón', 'ruinas y pilas de carbón|#else|pilas de carbón')],
    'italian': [('Un sorvegliante ,dopo', 'Un sorvegliante, dopo')],
    'german': [(',Jeder nach seinen Fähigkeiten´', '‚Jeder nach seinen Fähigkeiten‘'),
               (',Deine Zeit ist abgelaufen’', '‚Deine Zeit ist abgelaufen‘'),
               (',neue Glaube’', '‚neue Glaube‘'), ('Lage , das mysteriöse', 'Lage, das mysteriöse')],
    'japanese': [('利益と,その一部', '利益と、その一部'), ('増員すれば,彼ら', '増員すれば、彼ら')],
    'chinese': [('升级,提高', '升级，提高')],
    'russian': [('людьми |#defaultcolor|,', 'людьми|#defaultcolor|,')],
    'brazilian': [('Pessoas |#defaultcolor|,', 'Pessoas|#defaultcolor|,')],
    'turkish': [('İnsan |#defaultcolor|,', 'İnsan|#defaultcolor|,'), ('patlamış,o andan', 'patlamış, o andan'),
                ('yere , yiyecek', 'yere, yiyecek'), ('Kurulu , en düşük', 'Kurulu, en düşük'),
                ('{ExpeditionName} , {TargetName}', '{ExpeditionName}, {TargetName}'),
                ('hastamız var ,', 'hastamız var,'), ('{EmployeesName} ,', '{EmployeesName},'),
                ('{PlaceName} , {RequiredResources', '{PlaceName}, {RequiredResources'),
                ('{PlaceName} , {ProducedResources', '{PlaceName}, {ProducedResources')],
}


SAFETY = 'Generated/SocietyConfig/Sociotechs/Builders [Labour - level 0] Safety Procedures/'
STATES = 'Generated/AbilitiesConfig/Abilities/[Builders] Safety Procedures/States/'
# El motor concatena la cantidad y una única etiqueta para todos los costes.
# Las abreviaturas y las frases nominales funcionan también con cero y uno.
SPANISH = {
    'UI/Format/AroundNHours': 'aprox. {Value} h',
    'Generated/EconomyConfig/Resources/Steam Cores/Display name': 'núcl. de vapor',
    SAFETY+'Negative effect descriptions/087': 'Los protocolos reducen la eficiencia un 25%',
    SAFETY+'Description': 'Los protocolos de seguridad obligarán a la gente a trabajar más despacio y con más cuidado. La seguridad del lugar de trabajo mejorará temporalmente a costa de la eficiencia.',
    **{STATES+state+'/Description': 'La seguridad aumenta en 1 y la eficiencia baja un 25%' for state in ('On','Off')},
    'UI/OtherPanels/Notifications/CitizensDied': 'Muertes en la ciudad: {LossCount}',
    'UI/OtherPanels/Notifications/AutomatonsDied': 'Autómatas averiados: {LossCount}',
    'UI/OtherPanels/Report/Dead': 'Muertes desde ayer: {Count}',
    'UI/SelectionPanel/Controls/PlaceForCitizens/EmployementManager/Employees/AvailableCount': 'Disponibles: {Count}',
    'UI/OtherPanels/ConstructionHUD/Research': 'Edificios de investigación: {ResearchPlaceCount}. La tasa de investigación potencial es del {CurrentPotentialResearchRate}. Si construyes otro edificio, subirá al {PotentialResearchRateAfterConstruction}.',
}


def local_changes(name, rows, extra):
    edits = {}
    tab, = [v for _, k, v in rows if k == PUBLIC.encode()]
    if name == 'spanish':
        check(tab == 'Publico', 'Nombre de la pestaña')
        edits.update(SPANISH)
        tab = edits[PUBLIC] = 'Público'
    for old, new in FIXES.get(name, ()):
        (key, value), = [(k.decode(), v) for _, k, v in rows if old in v]
        check(value.count(old) == 1 and key not in edits, 'Puntuación ambigua')
        edits[key] = value.replace(old, new)
    title, = [v for k, v in extra.items() if k.endswith(b'/Display name')]
    edits[CLAIM+'Title'] = title
    edits[CLAIM+'Description'] = NOTICE[name].format(tab)
    return edits
