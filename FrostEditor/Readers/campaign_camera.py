from sequences import strict_zip
"""Lecturas de hitos en las seis fotos (1200 px) y los seis fotogramas (960 px)."""
import math
import statistics
from new_home import project

# Sufijos completos para evitar emparejamientos por proximidad entre depósitos.
# x,y de la foto, x,y del vídeo. Se ajusta el centro aparente de cada grupo.
MARKS = {
 '13c36b98': (224,224,3.92,[
    ('RES_Pickable_Coal_004_000',667,114,609,196),
    ('RES_Pickable_Coal_004_001',214,279,410,304),
    ('RES_Pickable_Coal_004_002',563,129,558,201),
    ('RES_Pickable_Coal_004_003',210,211,394,255),
    ('RES_Pickable_Coal_004_004',990,284,766,305),
    ('Stockpiles_002',663,493,625,410),
    ('RES_Pickable_Materials_001',87,603,415,456),
    ('RES_Pickable_Wood_000',377,673,525,482)]),
 '06a7bdeb': (184,171,8.8,[
    ('silo_004',584,161,406,80),('silo_001',300,590,291,433),('silo_000',918,537,790,290),
    ('Stockpiles_002',715,448,597,248),('RES_Pickable_Coal_004_RE_002',385,211,254,134),
    ('RES_Pickable_Coal_004_RE_003',165,390,100,310),
    ('RES_Pickable_Steel_RE_STOCK_000',895,260,681,106),
    ('RES_Pickable_Steel_RE_STOCK_002',915,320,709,142),
    ('RES_Pickable_Wood_RE_STOCK_02_000',690,209,514,91)]),
 '814a3248': (182,220,4.2,[
    ('Stockpiles_000',714,441,509,335),('RES_Pickable_Coal_004_RE_007',280,383,395,223),
    ('RES_Pickable_Coal_002_RE_002',266,438,376,239),
    ('RES_Pickable_Steel_RE_STOCK_002',275,510,360,269),
    ('RES_Pickable_Steel_RE_STOCK_001',543,185,546,198),
    ('RES_Pickable_Steel_RE_001',675,185,595,226),
    ('RES_Pickable_SteamCore_RE_1_000',612,178,571,211),
    ('RES_Pickable_SteamCore_RE_002',906,583,506,420),
    ('RES_Pickable_Wood_RE_STOCK_03_000',490,632,382,344)]),
 'f3b88360': (206,207,3.92,[
    ('MedicalPost_001',367,216,324,134),('FoodProcessing_001',426,205,370,126),
    ('GatheringPost_000',519,196,442,119),('MedicalPost_000',374,526,337,369),
    ('MedicalPost_002',344,547,314,386),('MedicalPost_003',398,554,356,391),
    ('FoodProcessing_000',581,322,494,215),('SteelMine_000',958,363,788,247),
    ('PublicHouse_000',639,326,540,218),('GatheringPost_001',879,484,729,339),
    ('Sawmill_000',402,389,356,267)]),
 '0d8ed6c5': (47,65,5.3,[
    ('RES_Pickable_Wood_01_000',380,441,364,288),('RES_Pickable_Wood_01_001',478,604,379,377),
    ('RES_Pickable_Steel_RE_000',445,308,431,227),('RES_Pickable_Steel_RE_001',640,642,449,423),
    ('Stockpiles_000',859,579,559,428),('RES_Pickable_SteamCore_RE_002',682,264,564,230)]),
 '5c086a66': (340,350,3.92,[
    ('Stockpiles_000',477,399,430,292),('RES_Pickable_Wood_001',862,450,579,339),
    ('RES_Pickable_Wood_002',772,216,575,222),('RES_Pickable_Wood_000',216,416,330,285),
    ('RES_Pickable_Coal_004_001',687,185,541,198),
    ('RES_Coal_4_single_refreshed_v01_000',128,349,298,252)])}

# Centro de la base (no necesariamente el centro óptico), estimado en el vídeo.
ORIGIN = {'13c36b98':(598,368),'06a7bdeb':(505,253),'814a3248':(480,305),
          'f3b88360':(509,278),'0d8ed6c5':(478,306),'5c086a66':(479,304)}


def fit(scene, points, movie):
    a,b,scale,marks = MARKS[scene]
    center_point=ORIGIN[scene]
    if movie==2:
        _,b,scale,center_point,observed=DETAIL[scene]
        marks=[(*r[:3],*q) for r,q in strict_zip(marks,observed) if q]
    wide = scene=='f3b88360'
    size = scale if movie else 3.915 if wide else 7.85
    slope = .863 if size<4.5 else .838 if size<6 else .800
    # El vídeo recorta los 66 píxeles superiores. El centro óptico en la foto
    # está 33 px por debajo del centro de la pantalla completa del Mac.
    ratio = 1512/(960 if movie else 1200)
    middle = 474.5 if movie else 507.5
    initial = [b if movie else a,size,0.,0.]
    targets = []
    for name,x,y,u,v in marks:
        pos = points[name][:]
        pos[1] = 12 if wide else 0
        targets.append((pos,(u,v) if movie else (x,y)))
    if movie==2:
        for name,x,y in EXTRA.get(scene,[]):
            p=points[name][:]
            p[1]=0
            targets.append((p,(x,y)))
    def camera(t):
        angle,s,x,z = t
        return [angle,s,slope,491,914,x,z,middle]

    def error(t,p,q):
        angle,s,e,cy,f,x,z,m = camera(t)
        u,v = project([angle,s,e,cy,f],(p[0]-x,p[1],p[2]-z))
        return math.dist([u,v+m-491],[c*ratio for c in q])

    def cost(t):
        errors = [error(t,p,q) for p,q in targets]
        center = error(t,[0,0,0],center_point) if movie else 0
        return math.fsum((32*r-256 if r>16 else r*r) for r in errors)+6*center**2+((t[1]-size)*50)**2

    t = initial.copy()
    steps = [2,.18,4,4] if movie else [1,.04]
    for _ in range(120):
        last = t.copy()
        for k,step in enumerate(steps):
            for sign in (-1,1):
                trial=t.copy()
                trial[k]+=sign*step
                if abs(trial[1]-size)<(.95 if movie else .12) and cost(trial)<cost(t):
                    t=trial
        if last==t:
            steps=[v*.6 for v in steps]
            if max(steps)<.0001:
                break
    if not movie and scene=='13c36b98':
        t=[224.4561,7.8523,0,0]
    residuals=[round(2*error(t,p,q)) for p,q in targets]
    print(scene,'vídeo' if movie else 'foto', [round(v,2) for v in t],residuals)
    return dict(cam=[round(v,5) for v in camera(t)],median=statistics.median(residuals),count=len(targets))

# Tercera vista por campaña. Las coordenadas comparten el orden de MARKS.
# En Invernia y Al límite se miden las mismas tomas que muestran las calles.
DETAIL = {
    '13c36b98':(80,32,7.0,(515,448),[None,None,None,None,None,(444,385),(740,292),(575,252)]),
    '06a7bdeb':(74,5,5.3,(541,330),[None,(649,236),(383,289),(475,302),(782,475),(789,313),(350,452),(350,399),(500,509)]),
    '814a3248':(21,302,7.85,(480,304),[(396,347),(599,161),(565,146),(505,132),(772,399),(774,525),(803,459),(218,380),(385,194)]),
    'f3b88360':(82,204,5.1,(399,200),[(179,61),(234,48),(324,42),(162,313),(127,336),(185,340),(379,130),(736,147),(434,127),(672,252),(202,197)]),
    '0d8ed6c5':(108,25,5.1,(411,255),[(310,301),(400,357),(323,228),(468,345),(558,298),(432,171)]),
    '5c086a66':(75,310,5.2,(540,374),[(470,391),(680,331),(548,209),(329,492),(492,202),(239,480)])}

EXTRA = {
    '13c36b98':[('Materials_000',744,298),('Materials_001',250,248),
                ('RES_Pickable_Materials_LARGE_001',156,345),('RES_Pickable_Materials_LARGE_000',143,291),
                ('RES_Coal_4_single_000',635,120)],
    '06a7bdeb':[('silo_002',405,160),('RES_Pickable_Coal_004_RE_004',558,104),
                ('RES_Pickable_Coal_004_RE_000',504,103)],
    '814a3248':[('RES_Pickable_Wood_RE_STOCK_03_002',207,451),('RES_Pickable_Wood_RE_02_000',324,222)]}
