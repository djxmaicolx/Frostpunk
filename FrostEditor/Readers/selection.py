"""Steam macOS 381A9DB7. Índices de Initialize, en orden de ranura, no de creación."""
CITY = """GENERIC_ENTITY AMBULATORIUM AREA_EFFECT_BUILDING AREA_EFFECT_WORKPLACE_BUILDING
BUILDING_WORK_SITE CEMETERY MORGUE CANTEEN EXPEDITION_BUILDING GENERATOR
GENERATOR_CONSTRUCTION GENERIC_BUILDING GENERIC_WORKPLACE REPAIR_CENTER TECHNOLOGY_RESEARCH
RESIDENTIAL_BUILDING RESOURCE_DEPOT RESOURCE_DROP_OFF_POINT RESOURCE_NOT_GATHERABLE
RESOURCE_PROCESSING SOCIETY_INFORMATOR_BUILDING TELEGRAPH_STATION STEAM_HUB CITIZEN
DESTRUCTABLE_DOODAD MULTIPLE_CITIZENS ARTIFACT_DEPOT CATHEDRAL CHURCH_GUARDS CRIPPLE_SHELTER
EXECUTION_PLACE EVACUATION_CENTER FIGHTING_ARENA KIDS_SHELTER PRISON PUBLIC_HOUSE SEED_ARK
SHRINE SOUL_KITCHEN RESOURCE_PROCESSING_SUBPANEL_BUILDERS ENGINEERS_LODGINGS FACTORY_INSPECTORATE
LABOR_UNION PEOPLE_MILITIA PANOPTICON GENERATOR_CONSTRUCTION_FINISHED GENERIC_BUILDING_UPKEEP
BRAZIER PENAL_COLONY VENTILATION_PLANT SECURITY_OUTPOST COUNCIL_SQUARE SETTLEMENT_CONTROL_BUILDING
TRANSPORT_DEPOT""".split()
WORLD = """CITY EXPEDITION_SITE WORLD_MAP_MARKER SURVIVOR_GROUP OUTPOST_TRANSPORT
SETTLEMENT_TRANSPORT UNLOAD_POINT FULL_SETTLEMENT_SUBPANEL_NEW""".split()
HOME_ACTIVITY = '328807b399fe61a3d84045b39652ed4c'

def has_home(components):
    # La capacidad efectiva (rol 0) en partida puede cambiar al activar o quitar POI.
    return any(p.get('Activity') == HOME_ACTIVITY and
               any(s['Max citizens'] > 0 for s in p['Label spaces'])
               for p in components.get('PlaceForAgent', {}).get('POIs', []))

def city(types, custom=-1, *, home=False, remove_costs=False):
    """GetSubPanel 0x10062cd14 para una entidad, después de FilterSelection."""
    building = 'Building' in types
    if building and 'BuildingWork' in types:
        return CITY[4]
    if custom != -1:
        if not 0 <= custom < len(CITY)-26:
            raise ValueError(f'Selector fuera del perfil {custom}')
        return CITY[26 + custom]
    if not building:
        if 'Agent' in types or 'Citizen' in types:
            return CITY[23]
        if 'ResourceSource' in types:
            return CITY[19 if 'ResourceExtraction' in types else 18]
        return CITY[24 if 'DestructableDoodad' in types else 0]
    for key, slot in [('GeneratorConstruction',10), ('GeneratorConstructionFinished',10),
                      ('Generator',9), ('Heater',22)]:
        if key in types:
            return CITY[slot]
    if home:
        return CITY[15]
    for key, slot in [('ResourceDropOffPoint',17), ('MedicalTreatment',1), ('Canteen',7),
                      ('ExpeditionSending',8), ('ResourceExtraction',19), ('Production',19),
                      ('ResourceGathering',19), ('HuntSending',19), ('TechnologyResearch',14),
                      ('BurialPlace',6 if remove_costs else 5), ('ShipmentRequest',21),
                      ('SocietyInformator',20), ('ResourceDepot',16), ('UndesignatedResourceDepot',16),
                      ('PassiveEffects',3 if 'Workplace' in types else 2), ('PlaceMalfunctionRepair',13)]:
        if key in types:
            return CITY[slot]
    return CITY[12 if 'Workplace' in types else 11]

def world(types, *, explored=False, transport_enabled=False, improvement=False):
    """InitSubPanel 0x10095b492. None conserva la búsqueda entre las entidades restantes."""
    if transport_enabled and ('OutpostTransport' in types or ('Expedition' in types and improvement)):
        return WORLD[5]
    if explored and 'SettlementSlot' in types:
        return WORLD[7]
    for key, slot in [('ExpeditionUnloadPoint',6), ('ExpeditionSite',1), ('SurvivorGroup',3),
                      ('OutpostTransport',4), ('City',0)]:
        if key in types:
            return WORLD[slot]
    if 'WorldMapEntity' in types and 'Expedition' not in types:
        return WORLD[2]
