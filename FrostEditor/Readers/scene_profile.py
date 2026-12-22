BODIES = {
    0:'Entity', 1:'MeshEntity', 2:'FlagEntity', 3:'GraphEntity', 5:'CompoundEntity',
    6:'ParticleEntity', 7:'SFXEntity', 8:'LightEntity', 9:'SceneParametersEntity',
    10:'UIRecipeEntity', 19:'PhysicalPointLightEntity', 22:'TerrainEntity',
    25:'WaterEntity', 1281:'FrostpunkEntity'
}

TEMPLATES = {
    1:('MeshTemplate',0xad0394b5), 3:('GraphTemplate',0x525419a1),
    6:('ParticleTemplate',0x6a344498), 7:('SFXTemplate',0x8d9f8175),
    8:('LightTemplate',0xf1deabe4), 9:('SceneParametersTemplate',0x53d79724),
    19:('PhysicalPointLightTemplate',0x23ea239f), 22:('TerrainTemplate',0x30e30216),
    23:('DayLightParametersTemplate',0x27d32e39), 25:('WaterTemplate',0x709d9841)
}

def schema():
    import frost
    return frost.layout()['classes']
