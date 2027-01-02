"""FrostEditor local. El lector instalado valida los cambios sin publicar suplementos."""
from contextlib import contextmanager, ExitStack
from pathlib import Path
import fcntl
import hashlib
import json
import os
import re
import stat
import subprocess
import sys
import tempfile
import zipfile

HERE = Path(__file__).resolve().parent
sys.path.insert(0,str(HERE))
from installation import locate, blender, optional_tool
GAME = locate(os.environ.get('FROSTPUNK_APP')).parent
ROOT = GAME/'FrostFramework'
CODE = ROOT/'Developer/AppEntry'
JOURNAL = 'Runtime/FrostEditor-Test.json'
ROLE_JOURNAL = 'Runtime/FrostEditor-Roles.json'
SUFFIXES = ('.frostmap.json','.frostdesign.json')
ID=r'[a-z][a-z0-9_]{0,63}'
OUTPUT=re.compile(rf'Mods/{ID}/(?:Config/(?:common|templates)_[0-9a-f]{{8}}\.frostconfig\.json|Buildings/Types\.json|Behaviors/main\.json|Assets/(?:Snow_[0-9a-f]{{32}}\.json|Static(?:_[0-9a-f]{{32}})?\.mesh|(?:Albedo|Material)(?:_[0-9a-f]{{32}})?\.dds)|Menu/{ID}\.frostmenu\.json|mod\.json|Gameplay/Gameplay\.json|Maps/{ID}\.frost(?:terrain|scene)|Maps/{ID}\.frost(?:design|map|endless)\.json|(?:Laws|Technologies|Events|Campaigns)/{ID}\.frosttree\.json)')
CAMPAIGN_OUTPUT=re.compile(rf'Mods/{ID}/Campaigns/(?:[a-zA-Z0-9_]+\.frostcampaign\.json|Assets/[a-zA-Z0-9_]+\.(?:bin|dds))')
SITE='el_ultimo_otono_whatif'
SITE_NATIVE={
    'Native/Mod.m':'40266f07c52879ecb6440c13adb1e042524853d08f93fe6d304da9dd129847d1',
    'Native/mod.dylib':'0f799ce41844c02434153f371e47dd1b232d7667d733d8f714ba2f5b9118b73d',
}
# Las dos fuentes revisadas de Site113 comparten la misma biblioteca de reserva.
SITE_SOURCES=(SITE_NATIVE['Native/Mod.m'],'12395d250d3c604225d58d03e5eceeba71026d3d819928257ee5cd5d3d85e56a')
OLD_OUTPUT=re.compile(rf'Mods/{ID}/(?:Gameplay|mod)\.json|Maps/{ID}\.frost(?:design|map|tree)\.json')
TOOLS = {
    'Developer/AppEntry/mods.py':'661a15a052f59576338896c0af68d2f62f4b092216b652b71fff7c443c2699a2',
    'Developer/AppEntry/menu_templates.py':'4373fc2eb1fa2c5ba1cd861f959d68c62489b191a6987c5b1bb02b6bc56d5e1c',
    'Developer/AppEntry/frost_ui.py':'05675f33a41c225bba5e6c3e64d9b138a31682216e31e0b8ab99f3414ef43201',
    'Developer/AppEntry/DeveloperR2.json':'55c366b609d6c3218f3f91224b777e501998e9d805b4dc6b80b0f0d2c2938747',
    'Developer/AppEntry/tree_tables.py':'1519163666ac7b4920ca1ef5dc1060ac6251ad45ec7d96dac66a7cbc67abaa0d',
    'Developer/AppEntry/tree_society.py':'a91e707ea940840bc1870019319a6254ec949e0e8aeb0519e3ce4ebf389c8b5e',
    'Developer/AppEntry/tree_scenarios.py':'288778dbc958ec6c47da8d56decad8a748d8a95480eed96b934de9fcc183e279',
    'Developer/AppEntry/tree_modifiers.py':'19841de16f234395d04d4be2afc1490b7236b027abaad119d7d2e080f19ba8df',
    'Developer/AppEntry/tree_gameevents.py':'9e03d8fa5c03bdf5fb9abfd491c9f43dd0d43287c7c9d0e8fd2420bf8c725a45',
    'Developer/AppEntry/tree_effects.py':'0d5c3aeac73de89137a3ec92abaaa278977cc32e2f366c47605e452a6aa7afae',
    'Developer/AppEntry/tree_economy.py':'abc55e6b1701b65887e37c52ec5d82a8f7d0532df26a2e37b662c8ee07e468c9',
    'Developer/AppEntry/tree_dilemmas.py':'1334e5d6c07236751b53b62bb6344cca6e5a09823ac693c7a60c322ff6e258f4',
    'Developer/AppEntry/tree_difficulty.py':'6729a2549736e1db437980384b1e2c21960318bdca9bfe03740f74dc35dec8da',
    'Developer/AppEntry/tree_agent_statistics.py':'ba7dd47e97cfb6a18df0227549f493f7f310aefe20419860ee1bd4c112a84c4f',
    'Developer/AppEntry/tree_abilities.py':'ca586e7d77b685897194a80fb5449c650dd92d6201987bc2c756def8fcc7ee09',
    'Developer/AppEntry/frosttrees.py':'ad19907e64d6365727f982f5bdf5ac06d74313bedc8ba9ff5c9c2b3f9e9055e7',
    'Developer/AppEntry/TreeProfile.json':'53988bb48b545b5c31e73d14e65bc4e7430581dbbd91e9d3bd753c0d42fa08fe',
    'Developer/AppEntry/integration.py':'9168313f9d49c4605cab791f77be7fdbbd9465f1737fbf4360590d12f632100a',
    'Developer/AppEntry/gameplay_resources.py':'bf3c9d02679a5cd5106562265cfe863fe90306fdd44db2be6d470619235b88fe',
    'Developer/AppEntry/MapProfile.json':'cb80c6336c6f0dba049737b919a431c33de2b9c8c9d1a7bffc2455f6cf289596',
    'Developer/AppEntry/frostmaps.py':'879824697fa35b42f0f3f526d95a26fb6b80af8e771c06a251d2d6a95149c0d6',
    'Bridge/frostcmd':'2ed982a3bb284667d524e0bebc5dfdeeef0933845b1be3ba25354cd9111e32a8',
    'Bridge/frostctl':'012f47c9450ff574eefa871ab3c5c8e41ef52aa251e67058b454580fe4e161cc',
    'Bridge/frosttransport.py':'c9dc536ee4a7e6fe09c8ba463e7018d8df14d19f6d2b92953e81a1c690491382',
}


def require(ok, message):
    if not ok:
        raise ValueError(message)


def checked(path):
    require(path.resolve()==path, 'Ruta indirecta · '+path.name)
    return path


def checked_bytes(path):
    info=checked(path).lstat()
    require(stat.S_ISREG(info.st_mode) and info.st_size<=(48*1024*1024 if path.suffix in (".frostterrain",".frostscene") else 12*1024*1024 if path.parent.name=="Assets" else max(1048576,os.sysconf('SC_PHYS_PAGES')*os.sysconf('SC_PAGE_SIZE')//512)) and info.st_nlink==1, 'Archivo no admitido · '+path.name)
    return path.read_bytes()


def checksum(path):
    return hashlib.sha256(checked_bytes(path)).hexdigest()


LANDSHIP_READER='7c77ebf41b72103bcd2558750e7efb4f04a07ef58e212caf4f84962d7b651795'

PRIVATE_READER='654091856f6b1957d1df4c57e2dec248366583d77392f52c46cf7f1b333baebb'
TINTED_READER='3f6a7748e9fc5e3ae7d321ad2def6a2ced35e4724b66546558729ea66ca5f7d6'
STEEL_READER='d594c37fecc43da8c4a110d41d6c3886a6f3cb3aa5832033d6f65287ae82c865'
STEEL_PROFILE='f0fa83c1b8b54c37c38cf46955703ae8d6cc447feec27cd9036553d4e290893d'

STATIC_READER='7ad2e5158472c3346c23caf2ba91a905dddcdaf95e0c9af920531853508a23f4'
STATIC_TOOLS={
    'Developer/AppEntry/frostmaps.py':STATIC_READER,
    'Developer/AppEntry/MapProfile.json':STEEL_PROFILE,
    'Developer/AppEntry/frostmesh.py':'a26951d5756d99e5cc4d91f522914b53013cfd71f1810b49a02cf3ed638ea8c0',
    'Developer/AppEntry/mods.py':'0b4829e8bc7c7d939f360c3ac479515087231a1bc847dc27b27504ce0618dc3a',
    'Developer/AppEntry/gameplay_resources.py':'fe5367155a88ce117157976ce191a90f309e8bbd0eb3b2a90ea4e7909cef29dc',
}

MULTI_READER='eb3392c2cb6905671563090c335c28ff5d54e073574a828bc8c1e08a1c3182a5'
MULTI_TOOLS={
    'Developer/AppEntry/frostmaps.py':MULTI_READER,
    'Developer/AppEntry/MapProfile.json':STEEL_PROFILE,
    'Developer/AppEntry/frostmesh.py':'6aae628b857f75f32e015a04fcfa1225d04e79d9e791b7115acbbb002b368da2',
    'Developer/AppEntry/mods.py':'df3a83e10c903435bb94bad5362d7680bba2cb7f884e25e3d71886198aac05d4',
    'Developer/AppEntry/gameplay_resources.py':'d56de3feb2f2aa29a9337ec66a345904cb950419459678980c78d07978f058e0',
}

PBR_MESH='9abe49c09f604d028d12eb988a85eed812022a405c930d732db714af7d511afb'
PBR_TOOLS={**MULTI_TOOLS,
    'Developer/AppEntry/frostmesh.py':PBR_MESH,
    'Developer/AppEntry/mods.py':'8d1435b8945dad6df461353ee478533f4a1020d7e63eb2b6daf940045db92991',
}

SNOW_MESH='8bb353bf61ef6a51c4e880620921d5cffd95b3452d08b2102821c4d7c9c9a331'
SNOW_TOOLS={**MULTI_TOOLS,
    'Developer/AppEntry/frostmesh.py':SNOW_MESH,
    'Developer/AppEntry/mods.py':'1d0383c6a7d4c5c5b5884730258403630c0028c43348c78b45f0306400dd00bb',
    'Developer/AppEntry/frostsnow.py':'2c6e6241f5b470968a3cbc2925dbd8f49931822d83ee9fe74ace5978fad25ce9',
}

TERRAIN_TOOLS={**SNOW_TOOLS,
    'Developer/AppEntry/frostterrain.py':'77580e3fb02bbb5073aa2c52384c615be01215425e4df3912711c50dc92c6936',
    'Developer/AppEntry/TerrainProfile.json':'b547ee1f54b18d496e8ba4113c8797fe013cb1087c06a8bec7f24d3b3b0270b1',
    'Developer/AppEntry/mods.py':'b50e59ad13712e980e3733f229a634d77e5a87794a96c326bea145307d0b39e5',
    'Developer/AppEntry/gameplay_resources.py':'d5444a3620be219bbc200e9c188398caf6b6af042ec743847cd62c8a50be436f',
}

MENU_TOOLS={**TERRAIN_TOOLS,
    'Developer/AppEntry/mods.py':'70c998a2243dd1e983b5f57921eb3d3a2ace8e25322ad2278e46459ff725ec19',
    'Developer/AppEntry/gameplay_resources.py':'c49f5ef9db40e8ac3f316b1554d94b9669ae01869e6be88533ed70fe5cdb4111',
    'Developer/AppEntry/frostmenu.py':'e32c93acfa71627fd2532b76c0963596022b8aeaee2031b015265ac8feaa389b',
    'Developer/AppEntry/ui.py':'8f5939fb862b3095c6031f57800c7ea33484bfd7bc0bd31516b8d3256f107996',
    'Developer/AppEntry/menu_recipe.py':'c48aabdf29f981708d9db6cad9fe2d5125097df1793ae57d02e9d93fc4a2564b',
    'Developer/AppEntry/menu_catalog.py':'1f191cbd00c4a8e6b2a51ae58a0d97e3d6e6b3f0c6cb24134622aedcdbd1ffe2',
    'Developer/AppEntry/recipe_reader.py':'e02bc8bda5b9808f839ae0da8b1e120bd699793a3f9eec0606c4277a7095f60d',
    'Developer/AppEntry/recipe_roundtrip.py':'d5b96835ad43933dde350b4f1c2ab61b1efe72d0611c57aab2696ca3d66cd9d7',
}

ENDLESS_TOOLS={**MENU_TOOLS,
    'Developer/AppEntry/frostendless.py':'47fb36382e7de95af570e27d1b59fcaefff7f7156b9ea5b8f829a7ff6794f602',
    'Developer/AppEntry/EndlessProfile.json':'9b25e2038c421233284b5e6b364e2b5b602afceae94bcff4d6dff9d9addccd4b',
    'Developer/AppEntry/frostmesh.py':'cb458693f2a76267ff990ec51d8665b5a1607bae12c3e0a7d527db9041b64dc0',
    'Developer/AppEntry/mods.py':'27cb05486d764eb13a7003baa70febfec4b1f172705ace126cd26a153b5356cb',
    'Developer/AppEntry/gameplay_resources.py':'48fc67844ea796769041c525a7dd7bf1d54e3e51554cecd712541c19b244d567',
}

CITY_TOOLS={**ENDLESS_TOOLS,
    'Developer/AppEntry/mods.py':'e177a01f31ff3202a3d2ff0c5189ce79cc4292ed71f4bcc4597d6fdfea000e73',
    'Developer/AppEntry/gameplay_resources.py':'aeafe69bea2632945df03943afd4df0a8a502fafe1edbb74d3263894882323b0',
    'Developer/AppEntry/frostcity.py':'db6f97007e19b20f8bf3e57204af5d4d5258673ca89d65d938478e0d8bfc2ff0',
}

MOTION_TOOLS={**CITY_TOOLS,
    'Developer/AppEntry/mods.py':'a69b348059ad16d005dd5f09e35bba525cd45f61abac6fc0ba878124d5aa692f',
    'Developer/AppEntry/frostcity.py':'1aeb66c29112d79f12823b95e8f46442eb8923a1e2a59e64746d340afb92b5e1',
}

CITY_BUNDLE_TOOLS={**MOTION_TOOLS,
    'Developer/AppEntry/mods.py':'61045468226343112419d3025d0506dd6301489a7f6bfb9a7805f89eec7c545c',
    'Developer/AppEntry/frostcity.py':'5bb7166a4a73dfdbceef73e57c47b19408eae9274aeac0ee82ffab60af43c758',
}

ROLE_TOOLS={**CITY_BUNDLE_TOOLS,
    'Developer/AppEntry/MapProfile.json':'c415e90a3531fd56c369b777ce296313ba17b485ea30f4379e33bf403c46b01c',
    'Developer/AppEntry/frostmaps.py':'d73153da57690e87e7235ed40594d7a979f839444e6b1cdd3b43bbb1f96ef38f',
    'Developer/AppEntry/frostroles.py':'55d9c8e32e687aaf87726d2c09ae4b650fa0021100247974d60471362ca87b3e',
    'Developer/AppEntry/frostcity.py':'ee390b26c58b20acf425b3b17692587f71272d11c91359a9039f6d35d9f45f0f',
    'Developer/AppEntry/frostendless.py':'dd3763c84da667f12146f895b8ca309f0ec3b0227b31e6ab1ca5f642c0a3ff60',
    'Developer/AppEntry/frostmesh.py':'26fd28ebcdfa40d893c27b61b99ebd01b07cf51ca1e818cb9e3f7a2a8972b36f',
    'Developer/AppEntry/gameplay_resources.py':'4d0e3e08572f8d73b8d404bc64e2323a061c62bddfe1bdeedac32905f1d98d17',
    'Developer/AppEntry/mods.py':'d4862ae167beaf20800549333b54b291490a3689be97af24fb0d932b6305ac5e',
}
ROLE_READER=ROLE_TOOLS['Developer/AppEntry/frostmaps.py']

# r4.58 conserva el lector de ciudad de r4.51. Verificar el conjunto completo
# para rechazar mezclas de herramientas de ambas revisiones.
UPDATE_TOOLS={**ROLE_TOOLS,
    'Developer/AppEntry/mods.py':'c843315f9d70448e3b5993bb3ea720c2c42f0082f8eef9cfb9e243ceaa01af3f',
    'Developer/AppEntry/gameplay_resources.py':'b4780f1e2f7c2e4a4f23c65b1c62442284e2305ec32cc93f8f0925ff8a4cdc9b',
    'Developer/AppEntry/frostupdates.py':'7b1dc2a19cf8093eb773a344318683198530333ff25bbf8f281f4be041521391',
}

UNIVERSAL_TOOLS={**UPDATE_TOOLS,
    'Developer/AppEntry/mods.py':'f7e093fab349f96ccf008bda9a1d8ddf9e781609109f1a509f14bea5f6ec29ae',
    'Developer/AppEntry/frostmaps.py':'8335cb970b1994e38a059f1db5b8420f0b96653191b4bf2e3408e795ba4c6fb2',
    'Developer/AppEntry/frostmesh.py':'9641c6a4adff9d351c81b49d1f603aadc5539fa9e7f224bcc467f1ffa4d02678',
    'Developer/AppEntry/gameplay_resources.py':'4a0d76f545a4a850b94399daafbd2b9e030874be7218fbce477f1e4c4e2a8d2b',
    'Developer/AppEntry/frostcity.py':'d265afef1c9cc6ee44c99517665de7ecda72ca72d41ba3c07525866a356b0a3d',
}
UNIVERSAL_READER=UNIVERSAL_TOOLS['Developer/AppEntry/frostmaps.py']

STABLE_TOOLS={**UNIVERSAL_TOOLS,
    'Developer/AppEntry/frostendless.py':'d9361edbaf979a0009b674a4bd01c1f85905c38434599aebd1c09c5191362b1d',
    'Developer/AppEntry/frostmaps.py':'efaa7e8713225f3f25fef5ed6e58615ced03bfd7a8c2bb73f2309611b0cdc26c',
    'Developer/AppEntry/frostmenu.py':'80286d77baa1e0d10ef9e5a09ef457c11374cadbcb3659f91339552f355aea15',
    'Developer/AppEntry/frostmesh.py':'b2141bf4e18a8a948b27cbfe4fb7c572fd2e17e7e084a78699bc192716cc9805',
    'Developer/AppEntry/frostroles.py':'9d9b63bccfd45f67109b1fcf7e4d00aac9f9355898565e0b8ac82bc039302723',
    'Developer/AppEntry/frostterrain.py':'a595106266d635902590901a475c8bb5d5a6c1a15d46a45db644973278a005a2',
    'Developer/AppEntry/frostupdates.py':'2ef298f66e0eac38fedb689aedaf5f54cdb905bd811347bfadf88e9041581cbe',
    'Developer/AppEntry/gameplay_resources.py':'9710d2dff713221f764fd0bdf2bcd9760d5ec1ad1b5239635b29c649260ea7a7',
    'Developer/AppEntry/integration.py':'e358a4ef55bd4457a81323ccb47d6b936abb6fb0ba675bcd7d4113e207be6b7d',
    'Developer/AppEntry/menu_templates.py':'f3dc8f81d55cd9c56651ad27b0c93141b2de0770a9f85f672c4ba03e50719420',
    'Developer/AppEntry/mods.py':'7b97beb8c3a4b70975344a01e2ede84f52f4e3f98691d4ec98fd567acefa78f5',
}
STABLE_READER=STABLE_TOOLS['Developer/AppEntry/frostmaps.py']

BEHAVIOR='Behaviors/main.json'
CONTRACT=HERE/'BehaviorContract.json'
BEHAVIOR_TOOLS=json.loads(CONTRACT.read_bytes()) if CONTRACT.is_file() else {}
B5_CONTRACT=HERE/'BehaviorB5.json'
B5_TOOLS=json.loads(B5_CONTRACT.read_bytes()) if B5_CONTRACT.is_file() else {}
B4_CONTRACT=HERE/'BehaviorB4.json'
B4_TOOLS=json.loads(B4_CONTRACT.read_bytes()) if B4_CONTRACT.is_file() else {}
B2_CONTRACT=HERE/'BehaviorB2.json'
B2_TOOLS=json.loads(B2_CONTRACT.read_bytes()) if B2_CONTRACT.is_file() else {}
LEGACY_CONTRACT=HERE/'BehaviorLegacy.json'
LEGACY_BEHAVIOR_TOOLS=json.loads(LEGACY_CONTRACT.read_bytes()) if LEGACY_CONTRACT.is_file() else {}

B8_FILE=HERE/'BehaviorB8.json'
B8=json.loads(B8_FILE.read_bytes()) if B8_FILE.is_file() else {}

# b8–b11 comparten los lectores de tipos, ciudad y mods. El menú de b9 y los
# documentos de cada revisión deben pertenecer al mismo AppEntry verificado.
APPENTRY_MANIFESTS={
    8:'abd2c88447496cfc6280e144d2664888c56e4e19f45f69b054007df25b83925e',
    9:'0104febfe1d114a2ff87b0034f920a2b0cebe5a5f9ffe10a0c37320ba8b6116b',
    10:'1629ca2c4d1e315239a0530fd7c991b1945c21a1889bee49b57a889e904ad318',
    11:'212cd852af2c9fc8cc7f2f362e81eda3bf84574d31e175e4e2840121460ad71f',
    12:'fb9a91e493c52393e7a9e9d2dfee9c08117c0f29580f680852927ed2cf7aff7a',
}

PINS=HERE/'FrameworkPins.json'
if PINS.is_file():
    APPENTRY_MANIFESTS.update(json.loads(PINS.read_bytes()))

def portable_profile():
    if (CODE/'Manifest.json').is_file() and hashlib.sha256(checked_bytes(CODE/'Manifest.json')).hexdigest() in {v for k,v in APPENTRY_MANIFESTS.items() if k==12 or isinstance(k,str)}:
        return appentry_profile()
    return {}

def appentry_profile():
    raw=checked_bytes(CODE/'Manifest.json')
    require(hashlib.sha256(raw).hexdigest() in APPENTRY_MANIFESTS.values(),
            'Manifiesto de FrostFramework no reconocido. Se requiere 0.6 para este lector.')
    files=json.loads(raw)['files']
    return {'Developer/AppEntry/'+name:record['sha256'] for name,record in files.items()}


def verify(prefix):
    portable=portable_profile() if prefix in ('','Developer/') else {}
    if portable:
        for rel,expected in {**TOOLS,**STABLE_TOOLS,**portable}.items():
            if rel.startswith(prefix):
                require(checksum(ROOT/rel)==expected,'Componente de FrostFramework incompatible · '+rel)
        return True
    reader=checksum(CODE/'frostmaps.py') if prefix in ('','Developer/') else None
    if reader in (STATIC_READER,MULTI_READER,ROLE_READER,UNIVERSAL_READER,STABLE_READER):
        selected=MULTI_TOOLS if reader==MULTI_READER else STATIC_TOOLS
        if reader==MULTI_READER and checksum(CODE/'frostmesh.py')==PBR_MESH:
            selected=PBR_TOOLS
        elif reader==MULTI_READER and checksum(CODE/'frostmesh.py')==SNOW_MESH:
            selected=TERRAIN_TOOLS if (CODE/'frostterrain.py').exists() else SNOW_TOOLS
        if (CODE/'frostmenu.py').exists():
            selected=ENDLESS_TOOLS if (CODE/'frostendless.py').exists() else MENU_TOOLS
        if (CODE/'frostcity.py').exists():
            city=checksum(CODE/'frostcity.py')
            selected=next((group for group in (UNIVERSAL_TOOLS,ROLE_TOOLS,CITY_BUNDLE_TOOLS,MOTION_TOOLS,CITY_TOOLS)
                           if city==group['Developer/AppEntry/frostcity.py']),None)
            require(selected is not None,'Lector de ciudad incompatible.')
            if reader==STABLE_READER:
                selected=STABLE_TOOLS
                # Las revisiones de 0.6 comparten frostmaps.py. Solo se admite
                # el juego completo de herramientas de una misma revisión.
                for profile in (B8,BEHAVIOR_TOOLS,B5_TOOLS,B4_TOOLS,B2_TOOLS,LEGACY_BEHAVIOR_TOOLS):
                    if profile and (not profile.get('Developer/AppEntry/frostbuilding.py') or ((CODE/'frostbuilding.py').exists() and checksum(CODE/'frostbuilding.py')==profile['Developer/AppEntry/frostbuilding.py'])) and all(checksum(CODE/name)==profile['Developer/AppEntry/'+name]
                                       for name in ('mods.py','gameplay_resources.py')):
                        selected={**STABLE_TOOLS,**(appentry_profile() if profile is B8 else profile)}
                        break
            if selected is ROLE_TOOLS and checksum(CODE/'mods.py')==UPDATE_TOOLS['Developer/AppEntry/mods.py']:
                selected=UPDATE_TOOLS
                new='4afc09d901eb5ba5d44a22407d9165565c67db2208a69816fa2afe5c8dc35207'
                if checksum(CODE/'gameplay_resources.py')==new:
                    selected={**UPDATE_TOOLS,'Developer/AppEntry/gameplay_resources.py':new}
        for rel,expected in {**TOOLS,**selected}.items():
            if rel.startswith(prefix):
                require(checksum(ROOT/rel)==expected,'Componente de FrostFramework incompatible · '+rel)
        return 'Developer/AppEntry/frostbuilding.py' in selected
    for rel,expected in TOOLS.items():
        if rel.startswith(prefix):
            allowed={expected}
            if rel=='Developer/AppEntry/gameplay_resources.py':
                allowed.add('d859015a617641f582bce21aa6ffd7b876f4d0faa9985e7a5f56b2bf23567395')
            if rel=='Developer/AppEntry/frostmaps.py':
                allowed.update((LANDSHIP_READER,PRIVATE_READER,TINTED_READER,STEEL_READER))
            if rel=='Developer/AppEntry/MapProfile.json' and checksum(CODE/'frostmaps.py') in (PRIVATE_READER,TINTED_READER,STEEL_READER):
                allowed={STEEL_PROFILE}
            require(checksum(ROOT/rel) in allowed, 'Componente de FrostFramework incompatible · '+rel)


class PrivateCopy:
    @staticmethod
    def write_bytes(path,data):
        with path.open('xb') as f:
            f.write(data)


def behavior_lab(data):
    require(len(data)<=4*1024**2,'Solicitud del banco demasiado grande.')
    cmd=HERE/'BehaviorLab'
    result=subprocess.run([cmd],input=data,capture_output=True,timeout=8)
    require(result.returncode==0 and 0<len(result.stdout)<=8*1024**2,'No se pudo ejecutar BehaviorLab.')
    out=json.loads(result.stdout)
    require('results' in out and not out.get('errors'), ' · '.join(out.get('errors') or ['Error en la máquina Lua.']))
    return out


def verify_sheet_routes(report,panels):
    bases={t['id']:t['base'] for t in report.get('types',[])}
    for key,link in report.get('typeSheets',{}).items():
        panel=panels.get(bases.get(key))
        require(panel,'Falta la ruta de selección del tipo '+key)
        target=panel if '_SUBPANEL' in panel else panel+'_SUBPANEL'
        require(link.get('route')==target and link.get('tab')=='FF_'+key,
                'El perfil del framework dirige la pestaña a '+str(link.get('route'))+' pero el selector usa '+target+'.')


TYPES_PROFILE='Frost162/1.0.0+MacTypes/dev1'
CITY_PROFILE='Frost162/1.0.0+MacCity/dev1'


def use_development_profile():
    # Ninguna carpeta de datos participa en sys.path. La tabla verificada se
    # pasa como bytes al mismo compositor que usará el framework.
    bank=HERE/'Bank'
    pins=json.loads((HERE/'Bank.json').read_bytes())
    types=checked(Path(os.environ['FROSTEDITOR_RESOURCES'])/'BuildingTypes.json').read_bytes()
    require(hashlib.sha256(types).hexdigest()==pins.pop('BuildingTypes.json'),
            'Perfil de caché incompatible. Prepara la caché con Frost162 1.0.0.')
    modules={'mods.py','gameplay_resources.py','frostbuilding.py','frostcity.py'}
    require(modules=={n for n in pins if n.endswith('.py')},'Faltan módulos del banco de desarrollo')
    for name,sha in pins.items():
        require(checksum((bank if name in modules else CODE)/name)==sha,'Perfil de desarrollo incompatible · '+name)
    sys.path.insert(0,str(bank))
    import frostbuilding,gameplay_resources,mods,frostcity
    require(all(Path(m.__file__)==bank/(m.__name__+'.py') for m in (mods,gameplay_resources,frostbuilding,frostcity))
            and mods.TYPES_PROFILE==TYPES_PROFILE and mods.CITY_PROFILE==CITY_PROFILE,'Se mezclaron lectores de perfiles distintos')
    frostbuilding.use_editor_types(types,hashlib.sha256(types).hexdigest())


def validate(stage, live=False, *, native_zip=None):
    with tempfile.TemporaryDirectory() as work:
        return validate_files(stage,live,Path(work).resolve(),native_zip)


def validate_files(stage, live, work, native_zip):
    construction=verify('Developer/')
    building=False
    sys.path.append(str(CODE))
    multi=False
    development=False
    local_city=False
    for manifest in stage.glob('Mods/*/mod.json'):
        spec=json.loads(checked(manifest).read_bytes())
        require(not re.fullmatch(r'(?i)con|prn|aux|nul|com[0-9]|lpt[0-9]',manifest.parent.name),
                'Identificador reservado en Windows. Cambia el identificador del mod.')
        if 'cityProfile' in spec:
            require(not local_city and spec['cityProfile']==CITY_PROFILE,'Perfil de ciudad incompatible.')
            local_city=True
        behavior=manifest.parent/BEHAVIOR
        own=False
        if behavior.exists():
            obj=json.loads(checked(behavior).read_bytes())
            own=isinstance(obj,dict) and obj.get('schema')=='FrostBehaviors/2'
            multi=multi or own
        types=manifest.parent/'Buildings/Types.json'
        phase=types.exists() and any(row['costs'].get('hours')==0 for row in json.loads(checked(types).read_bytes()))
        if own or phase:
            require(spec.get('typesProfile')==TYPES_PROFILE,'Se requiere el perfil '+TYPES_PROFILE)
            development=True
        else:
            require('typesProfile' not in spec,'Perfil de tipos ajeno al contenido de '+manifest.parent.name)
    if development or local_city:
        require(not live,'El perfil dev1 solo permite validar y exportar. No se puede activar en partida.')
        require(not (development and local_city),'Separa la ciudad y los tipos propios.')
        require(construction and any(p and checksum(CODE/'mods.py')==p['Developer/AppEntry/mods.py']
                                     for p in (portable_profile(),B8,BEHAVIOR_TOOLS)),'El banco necesita datos de FrostFramework 0.6.')
        use_development_profile()
        print('Banco aislado · '+(CITY_PROFILE if local_city else TYPES_PROFILE)+' · no instalar en el juego')
    import integration as api
    import gameplay_resources as gp
    import mods
    api.module_manifest()
    old=checksum(CODE/'mods.py')==STABLE_TOOLS['Developer/AppEntry/mods.py']
    if any(stage.glob('Mods/*/Buildings/Types.json')):
        require(construction and any(t and checksum(CODE/'frostbuilding.py')==t['Developer/AppEntry/frostbuilding.py'] for t in (portable_profile(),B8,BEHAVIOR_TOOLS,B5_TOOLS)),
                'Los tipos independientes requieren FrostFramework 0.6 en Mac (b5 para Casa y Caldera heredadas) y Frost162.')
    mixed=list(stage.glob('Mods/*/'+BEHAVIOR))
    if mixed:
        expected=set()
        building_sheet=None
        if old:
            require(not live,'Instala FrostFramework 0.6 antes de preparar una partida.')
            require(BEHAVIOR_TOOLS and checksum(HERE/'behavior_contract.py')==BEHAVIOR_TOOLS['Developer/AppEntry/mods.py'],
                    'Falta el lector de FrostFramework 0.6 en la aplicación.')
            import behavior_contract as mods
        for path in sorted(mixed):
            raw=checked(path)
            checksum(raw)
            doc=api.parse_json(raw.read_bytes())
            many=isinstance(doc,dict) and doc.get('schema')=='FrostBehaviors/2'
            if many:
                expected.update(k for k,d in doc['documents'].items() if 'sheet' in d)
            if isinstance(doc,dict) and 'building' in doc:
                building=True
                building_sheet=doc['building'].get('sheet')
                require(construction,'Edificio propio requiere la revisión de FrostFramework 0.6 con construcción y Frost162 en macOS.')
                if 'sheet' in doc['building']:
                    require(any(p and checksum(CODE/'frostbuilding.py')==p['Developer/AppEntry/frostbuilding.py'] for p in (portable_profile(),B8,BEHAVIOR_TOOLS,B5_TOOLS,B4_TOOLS)),
                            'Las pestañas nativas requieren FrostFramework 0.6 b4 con Frost162.')
            for program in (doc['documents'].values() if many else [doc]):
                behavior_lab(json.dumps(dict(behavior=program,frames=[]),ensure_ascii=False).encode())
        print('Comportamientos · Grafo y Lua compilados en BehaviorLab. La ejecución en partida requiere 0.6.')

    staged=[]
    files={}
    declared={}
    scene=None
    expansion=False
    windows='Native/mod.dll'
    for f in sorted(stage.rglob('*')):
        checked(f)
        if f.is_dir():
            continue
        rel=f.relative_to(stage).as_posix()
        if rel in ('Expansion/cover.png','Expansion/card.json'):
            expansion=True
            continue
        site_native=rel in ('Mods/'+SITE+'/'+key for key in (*SITE_NATIVE,windows))
        campaign=CAMPAIGN_OUTPUT.fullmatch(rel)
        if campaign or site_native:
            require(not live and (CODE/'frostcampaign.py').is_file(),'Las campañas necesitan el lector de FrostFramework 0.6 y una validación aislada.')
        require(OUTPUT.fullmatch(rel) or campaign or site_native,'Contenido de salida inesperado · '+rel)
        if f.name.endswith('.frostendless.json'):
            require((CODE/'frostendless.py').is_file(),'Instala FrostFramework 0.5 para la novena ficha.')
        if f.name.endswith('.frostmenu.json'):
            require((CODE/'frostmenu.py').is_file(),'Instala FrostFramework 0.5 para probar el menú.')
        if f.suffix=='.frostterrain':
            require((CODE/'frostterrain.py').is_file() and checksum(CODE/'mods.py') in
                    {group['Developer/AppEntry/mods.py'] for group in
                     (TERRAIN_TOOLS,MENU_TOOLS,ENDLESS_TOOLS,CITY_TOOLS,MOTION_TOOLS,CITY_BUNDLE_TOOLS,ROLE_TOOLS,UPDATE_TOOLS,UNIVERSAL_TOOLS,STABLE_TOOLS,portable_profile(),B8,BEHAVIOR_TOOLS,B5_TOOLS,B4_TOOLS,B2_TOOLS,LEGACY_BEHAVIOR_TOOLS) if group},
                    'Instala FrostFramework 0.5 para exportar el terreno.')
        if '/Assets/' in rel and not campaign:
            if f.name.startswith('Snow_'):
                require(portable_profile() or checksum(CODE/'frostmaps.py') in (MULTI_READER,ROLE_READER,UNIVERSAL_READER,STABLE_READER) and checksum(CODE/'frostmesh.py') in (STABLE_TOOLS['Developer/AppEntry/frostmesh.py'],UNIVERSAL_TOOLS['Developer/AppEntry/frostmesh.py'],ROLE_TOOLS['Developer/AppEntry/frostmesh.py'],SNOW_MESH,ENDLESS_TOOLS['Developer/AppEntry/frostmesh.py']),
                        'Actualiza a FrostFramework 0.5 para generar cubiertas de nieve.')
            if f.name.startswith('Material_'):
                require(portable_profile() or checksum(CODE/'frostmaps.py') in (MULTI_READER,ROLE_READER,UNIVERSAL_READER,STABLE_READER) and checksum(CODE/'frostmesh.py') in (STABLE_TOOLS['Developer/AppEntry/frostmesh.py'],UNIVERSAL_TOOLS['Developer/AppEntry/frostmesh.py'],ROLE_TOOLS['Developer/AppEntry/frostmesh.py'],PBR_MESH,SNOW_MESH,ENDLESS_TOOLS['Developer/AppEntry/frostmesh.py']),
                        'Actualiza a FrostFramework 0.5 para exportar materiales PBR.')
            readers=(STATIC_READER,MULTI_READER) if f.name in ('Static.mesh','Albedo.dds') else (MULTI_READER,)
            require(portable_profile() or checksum(CODE/'frostmaps.py') in readers+(ROLE_READER,UNIVERSAL_READER,STABLE_READER),'Actualiza a FrostFramework 0.5 para exportar estos modelos.')
        files[rel]=checksum(f)
        if f.name=='mod.json':
            spec,digest=mods.manifest(f.parent)
            require(spec.get('type')=='bundle','Formato de mod incompatible.')
            if spec.get('framework')=='>=0.5':
                require(portable_profile() or checksum(CODE/'frostmaps.py')==STABLE_READER,'Instala FrostFramework 0.5 para esta exportación.')
            if spec.get('framework')=='>=4.51':
                require(portable_profile() or checksum(CODE/'frostmaps.py') in (ROLE_READER,UNIVERSAL_READER,STABLE_READER),'Actualiza a FrostFramework 0.5 para exportar funciones de objetos.')
            staged.append((f.parent,spec))
            declared[rel]=digest
            for key,sha in mods.contents(f.parent,spec).items():
                if key in SITE_NATIVE:
                    # mods.prepare verifica la firma local antes de invocar el compilador.
                    signed='nativeSignature' in spec and hasattr(mods,'verify_native_author')
                    legacy=(spec.get('version')=='0.3.4' and spec['content'].get('Native/Mod.m') in SITE_SOURCES
                            and spec['content'].get('Native/mod.dylib')==SITE_NATIVE['Native/mod.dylib'])
                    require(not live and spec.get('id')==SITE and (signed or legacy)
                            and 'Campaigns/site113.frostcampaign.json' in spec['content'],
                            'Se necesita un controlador firmado de Site113 o una versión antigua compatible.')
                declared[str(Path(rel).parent/key)]=sha
            if 'windows' in spec:
                require(not live and spec.get('id')==SITE and hasattr(mods,'check_windows_target'),
                        'El paquete de campaña necesita FrostFramework 0.6 con adaptadores de ambos sistemas.')
                mods.check_windows_target(spec)
                declared[str(f.parent.relative_to(stage)/windows)]=spec['windows']['sha256']
        elif f.name.endswith(SUFFIXES):
            require(scene is None,'El proyecto solo admite una escena.')
            plan=api.read_json(f)
            scene=plan['scene']
            if any(o.get('asset')=='wh_dreadnought' and o.get('enabled',True) for o in plan.get('design',{}).get('objects',[])):
                require(portable_profile() or checksum(CODE/'frostmaps.py') in (LANDSHIP_READER,TINTED_READER,STEEL_READER,STATIC_READER,MULTI_READER,ROLE_READER,UNIVERSAL_READER,STABLE_READER),
                        'Usa FrostFramework 0.5 para probar el acero. En r4.36 y r4.38 se ve naranja. En r4.37 las dos piezas desaparecen. Puedes guardar el proyecto y verlo en 3D.')
    require(staged and files==declared,'Los archivos no coinciden con mod.json.')
    campaigns=[key for key in files if key.endswith('.frostcampaign.json')]
    native_site=any('/Native/' in key for key in files)
    if campaigns:
        require(not live and len(staged)==len(campaigns)==1 and (staged[0][1]['id']==SITE)==native_site,
                'Exporta una campaña por proyecto y conserva el controlador de Site113.')
        world=api.read_json(stage/campaigns[0]).get('worldmap')
        if isinstance(world,dict) and isinstance(world.get('variations'),dict):
            import frostcampaign
            require(hasattr(frostcampaign,'_world_variations'),
                    'Actualiza FrostFramework 0.6 a una revisión que admita variantes de Tierrahelada por nombre.')
    hosted=native_site and bool(campaigns) and 'windows' in staged[0][1]
    require(not expansion or hosted,'La portada de Expansiones requiere la variante actual de What If.')
    require(not native_site or hosted or native_zip is None,'La referencia anterior de Site113 requiere una carpeta local.')
    game_uuid=api.r2_reference()['baseline']['game_uuid']
    if hosted:
        require(hasattr(mods,'_hosted_campaign') and hasattr(mods,'SELECTOR_ASSET'),
                'Actualiza FrostFramework 0.6 para validar la ficha de Expansiones.')
        import campaign_export
        staged.append(campaign_export.provider(ROOT,stage,work,staged[0],game_uuid))
    packages=[]
    # Validar también las dependencias nativas sin cargar código ni publicar archivos.
    menus=[]
    result=mods.prepare(ROOT,work,PrivateCopy,game_uuid,menus,packages,staged=staged,isolated=not live)
    if native_site:
        for folder,spec in staged:
            require(any(row['id']==spec['id'] and row.get('early') and row.get('reserve')==spec['content']['Native/mod.dylib']
                        for row in result['load']),'Falta el controlador temprano de '+folder.name+'. Comprueba Xcode.')
        print('Site113 · controladores compilados en privado y reservas verificadas')
    if live:
        require(not result['skipped'],'Revisa los mods instalados · '+str(result['skipped'][:1]))
    if old and mixed:
        require(mods.behavior_plan(packages),"No se ha podido compilar el plan.")
        # El contrato 0.6 ya ha comprobado el paquete. El compilador de datos
        # anterior solo conoce la parte de mapas, árboles, menús y perfiles.
        packages=[(folder,spec,{k:v for k,v in content.items() if k!=BEHAVIOR}) for folder,spec,content in packages]
    independent=any(k.endswith('.frostendless.json') for k in files)
    try:
        options={}
        if local_city:
            path=Path(os.environ['FROSTEDITOR_RESOURCES'])/'Invernia.zip'
            require(path.is_file(),'Falta el perfil local de Invernia. Prepara la caché de nuevo.')
            options['city_motion']=api.read_verified(checked(path),max_bytes=8*1024**2)[0]
        if (CODE/'session_composer.py').is_file():
            import frostupdates
            options.update(base_updates=frostupdates.load(ROOT),native_menus=menus)
        payload,report=gp.compile_content(ROOT,packages,legacy=live,replace_scene=None if independent else scene,**options)
    except (RuntimeError,ValueError) as error:
        messages={
            'ROLE_GENERATOR_CENTER':'El modelo debe estar en el centro de un generador estándar. Revisa la posición y el modo.',
            'ROLE_MODEL':'Elige un modelo con geometría compatible.',
            'CITY_SESSION_CONFLICT':'La ciudad independiente activa solo admite diseños de funciones sin cambios de terreno, menús, leyes o reglas globales.',
            'CITY_LOCAL_REQUIRED':'FrostCity/3 requiere el perfil local de desarrollo para Paso del Acorazado.',
            'CITY_LOCAL_PROFILE':'Las piezas de Invernia no corresponden a la versión 0.2.3.',
            'MAP_POLAR_BLOCKED':'Hay un edificio bloqueado. Comprueba el sector, las calles y los recursos.',
        }
        if str(error) in messages:
            raise ValueError(messages[str(error)]) from error
        raise
    if campaigns:
        require(len(report.get('campaigns',[]))==1,'No se compiló la campaña.')
        if hosted:
            require(report.get('campaignHosts')==[campaign_export.HOST],'No se compiló el selector de Expansiones.')
        print('FrostCampaign/1 · ciudad y Tierrahelada compiladas · '+('Site113' if native_site else 'selector general'))
    if building:
        require(report.get('building'),'No se pudo registrar el edificio. Revisa las plantillas de Taller en Un nuevo hogar.')
    if report.get('building') or report.get('types'):
        import frostupdates
        layer=frostupdates.load(ROOT)
        require(any(info['id']=='frost162' for info in layer[2]),'Activa Frost162 para el edificio propio experimental.')
        payload,report=frostupdates.compose(layer,(payload,report))
        require(report.get('buildingApplied') is True and not report.get('updatePriority'),
                'Frost162 no pudo integrar el edificio sin conflictos.')
        if multi:
            require(set(report.get('typeSheets',{}))==expected and (not expected or 0xb30fcbf7 in payload['templates']),
                    'Faltan pestañas por tipo.')
            if expected:
                verify_sheet_routes(report,json.loads((Path(os.environ['FROSTEDITOR_RESOURCES'])/'PanelArt/BuildingRoutes.json').read_bytes()))
            for key,link in report.get('typeSheets',{}).items():
                print('Pestaña',key,link['route'],link['tab'])
        if building and building_sheet is not None:
            require(report.get('buildingSheet') and 0xb30fcbf7 in payload['templates'],
                    'Falta la plantilla de la ficha nativa.')
            print('Ficha nativa ·',building_sheet,'·',report['buildingSheet'])
        for item in report.get('types') or [report['building']]:
            print('Edificio propio experimental · Frost162 ·',item['title'])
    elif any(key.endswith('.frostscene') for key in files):
        supported=('FrostCity/3',) if local_city else ('FrostCity/1','FrostCity/2')
        require(report.get('endless',{}).get('schema') in supported,'La ciudad no se cargó.')
        print(report['endless']['schema'],'· Infinito → Resistencia')
        if (CODE/'frostupdates.py').exists():
            import frostupdates
            layer=frostupdates.load(ROOT)
            if local_city:
                require(any(info['id']=='frost162' for info in layer[2]),'FrostCity/3 requiere Frost162.')
            payload,report=frostupdates.compose(layer,(payload,report))
            require(not report.get('updatePriority'),'Una actualización sustituiría archivos de la ciudad.')
            if any(info['id']=='frost162' for info in layer[2]):
                print('Composición validada con Frost162 · 1.6.2 no oficial')
    if report.get('configs'):
        if not (report.get('building') or report.get('types')):
            payload,report=frostupdates.compose(options['base_updates'],(payload,report))
        print('Sistemas ·',report['configs']['splices'],'cambios en',len(report['configs']['members']),'recursos · macOS 1.6.1 · prueba en juego pendiente')
    for family,group in payload.items():
        if family=='videos':
            require(set(group)=={gp.INTRO_ID} and len(group[gp.INTRO_ID])==gp.INTRO_BYTES,'Vídeo incompatible.')
        elif family in ('textures-s3','localizations'):
            try:
                gp.pack(group,gp.slot_limit(family+'_001.dat'))
            except (ValueError,RuntimeError) as error:
                if family=='textures-s3' and str(error)=='GAMEPLAY_SIZE_LIMIT' and gp.slot_limit(family+'_001.dat')<144*1024**2:
                    raise ValueError('Usa FrostFramework 0.5 para combinar Frost162 con una ciudad completa.') from error
                raise
        else:
            gp.pack(group,gp.slot_limit(family+'_001.dat'))
    if 'menu' in report:
        menu=report['menu']
        require('3763b071' not in menu['templates'] or not any('schema' in m for m in menus),
                'Otro mod controla el menú principal. Desactiva uno antes de iniciar la prueba.')
        print('Menú ·',len(menu['templates']),'plantillas ·',menu['spanish'],'textos en español ·',menu['decorative'],'botones sin acción')
    if 'endless' in report:
        print('Novena ficha ·',report['endless']['name'],'·',report['endless']['route'])
    if 'terrain' in report:
        terrain=report['terrain']
        print('Terreno ·',terrain['scene'],'·',sum(terrain['pixels'].values()),'píxeles modificados')
        if terrain['shared']:
            print('Superficie compartida con',', '.join(terrain['shared']))
    roles=report.get('maps',{}).get(scene,{}).get('roles',{})
    if roles:
        print('Funciones verificadas en la escena · '+', '.join(k+' × '+str(n) for k,n in sorted(roles.items())))
    models=report.get('maps',{}).get(scene,{}).get('external',{})
    for key,model in models.items():
        if 'snow' in model:
            print('Nieve ·',key,'·',model['snow']['triangles'],'triángulos')
        if model.get('degenerateUV'):
            print('Aviso ·',key,'·',model['degenerateUV'],'triángulos sin base UV. Se usó una tangente auxiliar.')
    markers=report.get('maps',{}).get(scene,{}).get('markers',{})
    require(not sum(markers.values()),'Hay marcadores sin representación en FrostMaps. Desactívalos antes de exportar.')
    if hosted and native_zip is not None:
        campaign_export.write_archive(native_zip,staged[0],staged[1],files)
    return files,None if independent else scene


@contextmanager
def closed(root):
    runtime=root/'Runtime/Developer'
    with ExitStack() as stack:
        for name in ('AutoDevConsole/session.lock','AppEntry/install.lock','AppEntry/launch.lock'):
            f=stack.enter_context(checked(runtime/name).open('rb'))
            fcntl.flock(f,fcntl.LOCK_EX|fcntl.LOCK_NB)
        result=subprocess.run(['/usr/bin/pgrep','-x','Frostpunk'],capture_output=True,timeout=5)
        require(result.returncode==1 and not result.stderr,'Cierra Frostpunk y FrostShell antes de continuar.')
        require(json.loads(checked(runtime/'AppEntry/StartMode.json').read_bytes())['mode']=='AUTO','Se requiere el perfil AUTO.')
        yield


def restore(root):
    journal=checked(root/ROLE_JOURNAL)
    if not journal.exists():
        journal=checked(root/JOURNAL)
    plan=json.loads(journal.read_bytes())
    require(plan['schema'] in ('FrostEditorTest/1','FrostEditorTest/2'),'Registro de prueba incompatible.')
    pattern=OUTPUT if plan['schema']=='FrostEditorTest/2' else OLD_OUTPUT
    files=plan['files']
    dirs=set()
    for rel,sha in files.items():
        require(pattern.fullmatch(rel),'Ruta de prueba no válida.')
        path=checked(root/rel)
        if path.exists():
            require(checksum(path)==sha,'El archivo de prueba ha cambiado. Se conserva · '+rel)
        if rel.startswith('Mods/'):
            dirs.add(path.parent)
            dirs.add(root/Path(rel).parts[0]/Path(rel).parts[1])
    # Finder crea .DS_Store al inspeccionar la carpeta de prueba. Aceptar únicamente
    # su cabecera conocida en archivos regulares sin enlaces y dentro de este mod temporal.
    metadata={}
    for folder in dirs:
        if folder.exists():
            for f in folder.iterdir():
                if f in dirs or str(f.relative_to(root)) in files:
                    continue
                require(f.name=='.DS_Store' and checked(f).lstat().st_uid==os.geteuid(),
                        'La carpeta temporal contiene archivos ajenos.')
                metadata[f]=checksum(f)
                require(f.read_bytes().startswith(b'\x00\x00\x00\x01Bud1'),
                        'Metadatos de Finder desconocidos. Se conserva la prueba.')
    backup=plan['previous']
    if backup:
        name,sha=backup
        require(Path(name).name==name and name.lower().endswith(SUFFIXES),'Nombre de mapa incompatible.')
        old=checked(root/'Maps'/name)
        parked=checked(old.with_name(name+'.FrostEditor.disabled'))
        require((parked.exists() and checksum(parked)==sha and (not old.exists() or 'Maps/'+name in files)) or
                (not parked.exists() and old.exists() and checksum(old)==sha),'La variante original cambió. Se conserva el registro.')
    approval=checked(root/'Runtime/LocalCity.json')
    cities=[(rel,h) for rel,h in files.items() if rel.endswith('.frostscene')]
    if cities and approval.exists():
        (rel,h),=cities
        require(json.loads(approval.read_bytes())==dict(id=Path(rel).parts[1],sha256=h),
                'El registro local de ciudad ha cambiado.')
        approval.unlink()
    for path,sha in metadata.items():
        require(checksum(path)==sha,'Los metadatos de Finder han cambiado.')
        path.unlink()
    # Si se interrumpió la creación, un mapa antiguo con el mismo nombre
    # puede seguir en su ubicación original.
    for rel in files:
        if backup and not parked.exists() and root/rel==old:
            continue
        (root/rel).unlink(missing_ok=True)
    for folder in sorted(dirs,key=lambda d:len(d.parts),reverse=True):
        if folder.exists():
            folder.rmdir()
    if backup and parked.exists():
        parked.rename(old)
    journal.unlink()


def clear_missing_test(root,journal):
    # Solo bajo los bloqueos de play. No tocar pruebas parciales, variantes
    # apartadas, ciudades autorizadas ni registros con un formato desconocido.
    if not journal.exists() or checked(root/'Runtime/LocalCity.json').exists():
        return
    digest=checksum(journal)
    plan=json.loads(journal.read_bytes())
    if not isinstance(plan,dict) or set(plan)!={'schema','files','previous'} or plan['schema']!='FrostEditorTest/2' or plan['previous'] is not None:
        return
    files=plan['files']
    if not isinstance(files,dict) or not files:
        return
    for rel,sha in files.items():
        if not OUTPUT.fullmatch(rel) or not isinstance(sha,str) or not re.fullmatch('[0-9a-f]{64}',sha):
            return
        mod=Path(rel).parts[1]
        if f'Mods/{mod}/mod.json' not in files or any(
                checked(root/'Mods'/name).exists() for name in (mod,mod+'.disabled')):
            return
    if any(checked(root/'Maps').glob('*.FrostEditor.disabled')):
        return
    require(checksum(journal)==digest,'El registro de prueba ha cambiado.')
    journal.unlink()
    print('Registro de prueba sin archivos retirado.')


def stage_test(root,stage,files,scene):
    journal=checked(root/JOURNAL)
    roles=checked(root/ROLE_JOURNAL)
    clear_missing_test(root,roles)
    require(not roles.exists(),'Retira primero la prueba de funciones.')
    clear_missing_test(root,journal)
    if journal.exists():
        # Una ciudad independiente puede haber recibido actualizaciones manuales.
        # Mantener su registro intacto y retirar primero la prueba más reciente.
        old=json.loads(journal.read_bytes())
        cities=[rel for rel in old['files'] if rel.endswith('.frostscene')]
        require(scene and old.get('schema')=='FrostEditorTest/2' and old.get('previous') is None
                and len(cities)==1 and set(old['files'])=={cities[0],str(Path(cities[0]).parents[1]/'mod.json')}
                and not (set(files)&set(old['files']))
                and any(rel.endswith('.frostdesign.json') and
                        any('role' in o for o in json.loads((stage/rel).read_bytes())['design']['objects'])
                        for rel in files),'Retira primero la prueba anterior.')
        journal=roles
    for rel in files:
        require(OUTPUT.fullmatch(rel),'Ruta de prueba no válida.')
        dst=checked(root/rel)
        require(not dst.exists() and not (root/'Mods'/Path(rel).parts[1]).exists(),'El destino ya existe · '+rel)
    backup=None
    if scene and checked(root/'Maps').exists():
        for f in (root/'Maps').iterdir():
            if f.name.startswith('.') or not f.name.lower().endswith(SUFFIXES):
                continue
            sha=checksum(f)
            if json.loads(f.read_bytes())['scene']==scene:
                require(not backup,'Hay varias variantes activas de la escena.')
                parked=checked(f.with_name(f.name+'.FrostEditor.disabled'))
                require(not parked.exists(),'Ya existe una variante apartada.')
                backup=[f.name,sha]
    with journal.open('x') as out:
        json.dump(dict(schema='FrostEditorTest/2',files=files,previous=backup),out)
        out.flush()
        os.fsync(out.fileno())
    try:
        if backup:
            (root/'Maps'/backup[0]).rename(parked)
        for rel in sorted(files,key=lambda k:k.endswith('/mod.json')):
            sha=files[rel]
            dest=root/rel
            dest.parent.mkdir(parents=True,exist_ok=True)
            data=(stage/rel).read_bytes()
            require(hashlib.sha256(data).hexdigest()==sha,'Cambio durante la preparación.')
            with dest.open('xb') as out:
                out.write(data)
            require(checksum(dest)==sha,'No se pudo verificar '+rel)
    except BaseException:
        restore(root)
        raise


def syntax(scripts):
    # Mismo LuaJIT local del banco SDK. Sin abrir bibliotecas ni ejecutar el bloque.
    import ctypes as ct
    path=optional_tool('FROST_LUAJIT',['IINA.app/Contents/Frameworks/libluajit-5.1.2.dylib'])
    require(checksum(path)=='d7fb6741ba489d634aefc1e216e704fab26bb4386885bb1faf1fc8876d50cca2',
            'La biblioteca LuaJIT local no coincide con el banco del SDK.')
    lua=ct.CDLL(str(path))
    lua.luaL_newstate.restype=ct.c_void_p
    lua.luaL_loadbuffer.argtypes=[ct.c_void_p,ct.c_char_p,ct.c_size_t,ct.c_char_p]
    lua.lua_tolstring.argtypes=[ct.c_void_p,ct.c_int,ct.c_void_p]
    lua.lua_tolstring.restype=ct.c_char_p
    lua.lua_close.argtypes=[ct.c_void_p]
    lua.lua_close.restype=None
    for i,source in enumerate(scripts,1):
        data=source.encode()
        require(0<len(data)<=4096 and not data.startswith(b'\x1b') and b'\x00' not in data,'Lua requiere código fuente de hasta 4096 bytes.')
        vm=lua.luaL_newstate()
        require(vm,'No se pudo iniciar el lector de Lua')
        try:
            if lua.luaL_loadbuffer(vm,data,len(data),('Lua '+str(i)).encode()):
                raise ValueError(lua.lua_tolstring(vm,-1,None).decode(errors='replace'))
        finally:
            lua.lua_close(vm)


def bridge(action,*args):
    verify('Bridge/')
    # Evitar crear una solicitud sin juego. El cliente vuelve a comprobar
    # proceso, ejecutable, sesión y registro antes de publicar y al leer.
    result=subprocess.run(['/usr/bin/pgrep','-x','Frostpunk'],capture_output=True,timeout=5)
    ids=result.stdout.split()
    if result.returncode==1 and not ids and not result.stderr:
        message='Frostpunk está cerrado. Abre el juego con FrostFramework y espera a que cargue.'
        if action=='status':
            print(message)
            return
        raise ValueError(message+(' No se envió ninguna orden.' if action=='lua' else ' No hay registro en vivo.'))
    require(result.returncode==0 and not result.stderr and ids and all(pid.isdigit() for pid in ids),
            'No se pudo consultar el proceso de Frostpunk. Comprueba los permisos.')
    require(len(ids)==1,'Hay varias instancias de Frostpunk. Deja abierta solo la que vas a usar.')
    if action=='lua':
        syntax([args[0]])
        command=[ROOT/'Bridge/frostcmd',args[0]]
    else:
        command=[ROOT/'Bridge/frostctl',action]
    try:
        p=subprocess.run(['/usr/bin/python3','-I','-B',*command],timeout=45)
    except subprocess.TimeoutExpired:
        if action!='lua':
            raise ValueError('FrostBridge tardó demasiado en responder a la consulta.')
        raise ValueError('Tiempo agotado. La orden podría haberse ejecutado. Revisa el registro antes de repetirla.')
    if p.returncode:
        if action!='lua':
            raise ValueError('No se pudo consultar la sesión de FrostBridge. Comprueba que el juego haya terminado de arrancar.')
        raise ValueError('FrostBridge no confirmó la orden. Revisa el registro antes de repetirla.')


def main(action,*args):
    if action in ('read-map','write-map'):
        verify('Developer/')
        sys.path.append(str(CODE))
        from map_exchange import transfer
        return transfer(action,ROOT,CODE,Path(args[0]),Path(args[1]))
    if action=='systems':
        verify('Developer/')
        require('Developer/AppEntry/frostconfig.py' in portable_profile(),
                'Actualiza FrostFramework 0.6 para usar Sistemas.')
        sys.path.append(str(CODE))
        import frostconfig, system_recipes
        values = json.loads(checked_bytes(Path(args[1])))
        return print(json.dumps(system_recipes.compile_files(ROOT, HERE/'Systems.json',args[0],values,frostconfig)))
    if action=='simulate-behavior':
        data=Path(args[0]).read_bytes()
        doc=json.loads(data)
        require(isinstance(doc,dict) and set(doc)=={'behavior','frames'} and type(doc['frames']) is list and
                len(doc['frames'])<=100,'Consulta de simulación incompatible.')
        out=behavior_lab(data)
        history=out['results']
        out['results']=history[-1:]
        out['log']=[dict(events=f.get('events'),messages=f.get('messages'),errors=f.get('errors'),spend=f.get('spend'),change=f.get('change'),ms=f.get('ms'))
                    for f in history]
        text=json.dumps(out,ensure_ascii=False)
        require(len(text.encode())<=2_000_000,'Reduce el número de eventos del banco.')
        return print(text)
    if action=='inspect-behavior':
        path=checked(ROOT/'Runtime/Behaviors/latest.json')
        require(path.is_file(),'Sin captura del adaptador. Abre una ciudad de prueba con un comportamiento activo en macOS.')
        info=path.lstat()
        require(stat.S_ISREG(info.st_mode) and info.st_size<=2_000_000 and info.st_nlink==1,'Captura no válida o demasiado grande.')
        return print(json.dumps(json.loads(path.read_bytes()),ensure_ascii=False,separators=(',',':')))
    if action=='export-city':
        verify('Developer/')
        sys.path[:0]=[str(HERE/'Readers'),str(CODE),str(HERE/'Build')]
        from city_scene import export
        return export(Path(args[0]),Path(os.environ['FROSTEDITOR_RESOURCES'])/'Invernia.zip')
    if action=='import-terrain':
        source,dest=map(Path,args)
        require(not dest.is_symlink() and dest.is_absolute(),'Carpeta temporal no válida.')
        dest=dest.resolve(strict=True)
        require(source.is_absolute() and source.suffix.lower()=='.blend' and checked(source).is_file()
                and source.stat().st_size<=512*1024**2,'Selecciona un .blend local de hasta 512 MiB.')
        require(checked(dest).is_dir() and not list(dest.iterdir()),'El directorio temporal debe estar vacío.')
        p=subprocess.run([blender(),'--background','--factory-startup','--disable-autoexec',
                          '--python-exit-code','1','--python',str(HERE/'export_map.py'),'--',
                          str(dest/'terrain.json'),str(source)],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=90)
        return require(p.returncode==0,'Error de Blender · '+p.stdout.decode(errors='replace')[-800:])
    if action=='import-city':
        sys.path.insert(0,str(HERE/'Readers'))
        from custom_city import convert
        return convert(*args)
    if action=='menu':
        folder=Path(os.environ['FROSTEDITOR_RESOURCES'])/'MenuRecipe'
        sys.path.insert(0,str(HERE/'Readers'))
        from menu_recipe import compose
        stage=Path(args[0])
        raw=compose((folder/'base.bin').read_bytes(),json.loads((stage/'menu.json').read_bytes()))
        with (stage/'mainmenupanel.binarytemplate').open('xb') as out:
            out.write(raw)
        print('Plantilla privada verificada ·',len(raw),'bytes · Sin instalar')
    elif action=='syntax':
        syntax(json.loads(Path(args[0]).read_bytes()))
    elif action=='albedo':
        import struct
        folder=Path(args[0]).resolve(strict=True)
        source=checked(folder/'albedo.png')
        png=source.read_bytes()
        require(png[:8]==b'\x89PNG\r\n\x1a\n' and 24<=len(png)<=16777216,'PNG no válido.')
        def side(n):
            require(1<=n<=4096,'Dimensiones del albedo no válidas.')
            return max(256,1<<(n-1).bit_length())
        w,h=map(side,struct.unpack_from('>II',png,16))
        if w==h==4096:
            raise ValueError('El atlas BC3 supera 12 MiB. Reduce un lado a 2048 píxeles o menos.')
        tool=optional_tool('FROST_MAGICK',['magick'])
        result=subprocess.run([tool,'-limit','thread','4','png:-','-resize',f'{w}x{h}!',
                               '-alpha','opaque','-define','dds:compression=dxt5','-define',
                               'dds:mipmaps='+str(max(w,h).bit_length()-1),'dds:-'],
                              input=png,capture_output=True,timeout=60)
        require(not result.returncode and result.stdout[84:88]==b'DXT5','No se pudo codificar el atlas BC3 con ImageMagick.')
        with (folder/'albedo.dds').open('xb') as f:
            f.write(result.stdout)
    elif action=='convert':
        source,dest=args
        command=[blender(),'--background','--factory-startup',
                 '--disable-autoexec','--python-exit-code','1','--python',str(Path(__file__).with_name('convert_mesh.py')),'--',source,dest]
        p=subprocess.run(command,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=75)
        require(p.returncode==0,'Error de Blender · '+p.stdout.decode(errors='replace')[-600:])
    elif action in ('status','logs','lua'):
        bridge(action,*args)
    elif action=='restore':
        with closed(ROOT):
            restore(ROOT)
        if (ROOT/JOURNAL).exists():
            print('Prueba de funciones retirada. La ciudad independiente conserva sus archivos y su registro.')
        else:
            print('Prueba retirada. Se restauró la configuración anterior.')
    else:
        stage=Path(args[0]).resolve(strict=True)
        if action=='play':
            with closed(ROOT):
                files,scene=validate(stage,True)
                stage_test(ROOT,stage,files,scene)
            if any(k.endswith('.frostscene') for k in files):
                print('Abre Infinito → Resistencia en una ciudad nueva. Al cerrar el juego usa Retirar prueba.')
            elif any(k.endswith('.frostendless.json') for k in files):
                print('Comprueba la novena ficha sin iniciar partida. Cierra el juego y pulsa Retirar prueba.')
            elif any(k.endswith('.frostmenu.json') for k in files):
                print('Prueba de menú preparada. Al cerrar el juego usa Retirar prueba.')
            else:
                print('Prueba preparada. Abre una partida nueva. Al cerrar el juego usa Retirar prueba.')
        else:
            require(action in ('check','zip'),'Operación desconocida')
            out=stage.parent/'export.zip'
            files,scene=validate(stage,native_zip=out if action=='zip' else None)
            if action=='zip' and not any('/Native/' in key for key in files):
                with zipfile.ZipFile(out,'x',zipfile.ZIP_DEFLATED) as z:
                    city=any(k.endswith('.frostscene') for k in files)
                    behavior=any(key.endswith('/'+BEHAVIOR) for key in files)
                    if city:
                        require(len(files)==(4 if behavior else 2),'Exporta una sola ciudad y su comportamiento.')
                        local_city=any('cityProfile' in json.loads((stage/key).read_bytes()) for key in files if key.endswith('/mod.json'))
                        if local_city:z.comment=b'FrostCity/3 | MacCity/dev1 | Offline editor only'
                        else:z.comment=b'FrostCity + Behaviors | Extract both folders' if behavior else b'FrostCity | macOS + Frost162 | Windows Steam 1.6.2'
                    for rel in sorted(files):
                        name=rel[len('Mods/'):]
                        if city or behavior:
                            member=zipfile.ZipInfo(name,(2026,12,21,0,0,0))
                            z.writestr(member,(stage/rel).read_bytes(),zipfile.ZIP_DEFLATED)
                        else:
                            z.write(stage/rel,name)
                with zipfile.ZipFile(out) as z:
                    require({'Mods/'+k:hashlib.sha256(z.read(k)).hexdigest() for k in z.namelist()}==files,'Fallo en el ZIP.')
                if any(key.endswith('.frostconfig.json') for key in files) and len(list(stage.glob('Mods/*/mod.json')))==1:
                    import mods
                    packet=mods.read_archive(out.read_bytes())
                    print('ZIP de sistemas verificado por FrostFramework · '+packet.name)
                if any(key.endswith('.frostcampaign.json') for key in files):
                    import mods
                    mods.read_archive(out.read_bytes())
                    print('ZIP de campaña releído por FrostFramework · macOS · prueba en juego pendiente')
                specs=[json.loads(p.read_bytes()) for p in stage.glob('Mods/*/mod.json')]
                local=any('buildingProfile' in spec or 'typesProfile' in spec or 'cityProfile' in spec for spec in specs)
                monument=any(row['base']=='63fb8ae8eb540cbff341e6ec8bf6b404' for p in stage.glob('Mods/*/Buildings/Types.json') for row in json.loads(p.read_bytes()))
                if local or monument:print('Perfil local de Mac. No instalar en Windows.')
                elif not city:
                    print('FrostFramework 0.6 · macOS + Frost162 · '+('Copia el ZIP en Mods.' if len(specs)==1 and out.stat().st_size<=64*1024**2 and sum((stage/key).stat().st_size for key in files)<=64*1024**2 else 'Extrae las carpetas en Mods.'))
                if behavior and not local:print('Windows: sin gasto de carbón de Liquid ni cambios de temperatura. Comprueba las acciones en partida.')
                if city and local_city:print('FrostCity/3 · Referencias locales de Invernia · Solo banco de desarrollo')
                elif city: print('Extrae las dos carpetas del ZIP en Mods · FrostFramework 0.6' if behavior else 'ZIP universal · macOS + Frost162 · Windows Steam 1.6.2')
            print('Verificado con FrostFramework ·',len(files),'archivo' if len(files)==1 else 'archivos',('· escena '+scene) if scene else '')


if __name__=='__main__':
    try:
        main(*sys.argv[1:])
    except Exception as error:
        print(str(error)[:900])
        sys.exit(1)
