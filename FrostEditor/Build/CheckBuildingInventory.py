"""Cotejar las tablas locales con el perfil firmado y el compositor de desarrollo, sin instalar nada."""
from pathlib import Path
import csv
import json
import sys
import uuid

src=Path(__file__).resolve().parents[1]
folder,output=(Path(path).resolve(strict=True) for path in sys.argv[1:3])
sys.path.insert(0,str(src/'Readers'))
import frost, buildings, scenarios, entities, scene_profile, resource_names
framework=frost.ARCHIVE.base.parents[2]/'FrostFramework'
sys.path.insert(0,str(src/'Build'))
from CheckTypeBank import activate,check_package
tool=activate(folder)
import integration, frostupdates, frostbuilding, difficulty
layer=frostupdates.load(framework)
patch=layer[0]
raw=patch['common'][frostbuilding.BUILDINGS]
config=buildings.parse(raw)
assert buildings.serialize(config)==raw
entries=config['entries']
steam=buildings.parse(frost.ARCHIVE.unpack('common','7ba8d72d'))['entries']
assert entries[:len(steam)]==steam and len(steam)==117 and len(entries)==118
cards=json.loads((folder/'BuildingCards.json').read_bytes())
visible={v['template']:v for v in entries if v['enabled']}
assert visible.keys()==cards.keys() and len(cards)==113
registry=frostbuilding.profile_data()
assert registry['types'].keys()==visible.keys()
disabled=[v for v in entries if not v['enabled']]
print('Sin habilitar',[(v['name'],v['template']) for v in disabled])
source=scenarios.parse(frost.load(frost.configs('scenarios')['scenarios']))
scenes={'Builders':'El último otoño','TechHaven':'Las Arcas'}
keys={(key,'Plantilla base') for key in visible}
for group in source['overrides']:
    for change in group['entries']:
        key=change['template']
        if key not in visible: continue
        name=scenes[group['name']]
        v,=[v for v in cards[key]['variants'] if v['scenario']==name]
        assert v['changes']==sorted(c['kind'].removeprefix('Frostpunk').removesuffix('ComponentTemplate')
                                    for c in change['components'])
        keys.add((key,name))
rows=list(csv.DictReader((output/'Cobertura.tsv').read_text().splitlines(),delimiter='\t'))
assert len(rows)==len(keys)==125 and keys=={(r['GUID'],r['variante']) for r in rows}
assert sum(r['perfil ZIP']=='b7' for r in rows)==113 and sum(r['perfil ZIP']=='dev1' for r in rows)==12
assert len(set(r['categoría'] for r in rows))==10
schema=dict(scene_profile.schema())
extra=json.loads((src/'Readers/BuildingLayout.json').read_bytes())
assert not schema.keys() & extra.keys()
codec=entities.Codec({**schema,**extra})
index=resource_names.template_index(patch['templates'][frostbuilding.CATALOG])
templates={row['key']:row for row in index.values()}
# Ensayo mínimo de registro estático. La comprobación de paquetes sigue a continuación.
for key,card in cards.items():
    member=card['member']
    data=patch['templates'].get(int(member,16)) or frost.ARCHIVE.unpack('templates',member)
    obj=codec.decode_template(data,templates[key])
    assert codec.serialize(obj)==data
    assert visible[key]['name']==card['entry']
    assert all(len(matrix)==12 and any((folder/f'{directory}/{mesh}.{ext}').exists()
              for directory,ext in [('Models','json'),('Supplement','json'),('Thumbnails','png')])
              for mesh,matrix in card['models'])
    test=uuid.uuid5(uuid.NAMESPACE_OID,'FrostEditor/ensayo/'+key).hex
    assert test not in templates
    addition=dict(visible[key],template=test,name='FF'+test)
    combined=buildings.serialize(dict(config,entries=entries+[addition]))
    checks=buildings.parse(combined)['entries']
    assert checks[:-1]==entries and checks[-1]['tab']==visible[key]['tab'] and checks[-1]['template']==test
    assert buildings.serialize(config)==raw
print('OK · 118 registros, 5 inactivos, 113 plantillas reserializadas, 12 sustituciones, 125 fichas, 10 categorías')
import tempfile,zipfile,struct
import mods,gameplay_resources as gp
seen=set()
def check_zip(path):
    with tempfile.TemporaryDirectory() as work, zipfile.ZipFile(path) as archive:
        assert not archive.testzip() and len(set(archive.namelist()))==len(archive.namelist())
        assert all(integration.canonical(n) for n in archive.namelist())
        assert sum(i.file_size for i in archive.infolist())<8*1024**2
        archive.extractall(work)
        mod,=Path(work).resolve().iterdir()
        types=json.loads((mod/mods.TYPES).read_bytes())
        phase_rows=[t for t in types if registry['types'][t['base']]['phase']]
        profile=tool.TYPES_PROFILE if phase_rows else None
        spec=check_package(mod,archive,profile)
        contents=list(mods.resolve([(mod,spec)],[]))
        if phase_rows:
            missing={k:v for k,v in spec.items() if k!='typesProfile'}
            try:gp.compile_content(framework,list(mods.resolve([(mod,missing)],[])),legacy=False)
            except Exception as error:assert 'TYPES_GENERATOR_PROFILE' in str(error),str(error)
            else:raise AssertionError('Se admitieron las obras sin el perfil de desarrollo')
        compiled=gp.compile_content(framework,contents,legacy=False)
        merged,report=frostupdates.compose(layer,compiled)
        assert report['buildingApplied'] and not report['updatePriority']
        assert (0x5b8c693b in merged['common'])==bool(phase_rows)
        if phase_rows:
            assert 0xc988ece7 not in merged['common']
            mismatched=phase_rows[0]
            row=registry['types'][mismatched['base']]
            for change in (dict(count=row['generator']['count']+1),dict(canonical=mismatched['id'])):
                cross={'types':{mismatched['base']:dict(row,generator=dict(row['generator'],**change))}}
                trial={}
                try:frostbuilding.register_generators(framework,gp.members,trial,[mismatched],cross)
                except Exception as error:assert 'TYPES_GENERATOR_SEQUENCE' in str(error) and not trial,error
                else:raise AssertionError('Se admitió una cabecera de paso distinta a PlaceActivity')
            raw=frost.ARCHIVE.unpack('common','5b8c693b')
            diff=difficulty.parse(merged['common'][0x5b8c693b])
            for t in reversed(phase_rows):
                adjustments={}
                for setting,level in difficulty.levels(diff):
                    for change in level['modifications']:
                        if t['id'] not in change.get('templates',[]):continue
                        assert setting['name']=='Generator' and t['base'] in change['templates']
                        assert change['templates'].pop()==t['id']
                        adjustments[level['name']]=round(change['duration']['multiplier'],3)
                assert adjustments=={'Easy':0.85,'Hard':1.1,'Frostbite':1.2}
            assert difficulty.serialize(diff)==raw
        cfg=merged['common'][frostbuilding.BUILDINGS]
        model=buildings.parse(cfg)
        assert buildings.serialize(model)==cfg and model['entries'][:118]==entries
        refs=resource_names.template_index(merged['templates'][frostbuilding.CATALOG])
        by_guid={v['key']:v for v in refs.values()}
        assert templates.keys()<=by_guid.keys()
        full=merged['common'].get(0xe4b887d4)
        after=scenarios.parse(full) if full else source
        if full: assert scenarios.serialize(after)==full
        for field,items in [('overrides','entries'),('buildings','locked')]:
            for old,new in zip(source[field],after[field],strict=True):
                kind='*+override' if items=='entries' else '*id'
                assert scenarios.encode(kind,old[items])==scenarios.encode(kind,new[items][:len(old[items])])
        texts={k:t for _,k,t in frostbuilding.lang.parse_lang(merged['localizations'][0x93d6426a])}
        for item,entry in zip(types,model['entries'][118:],strict=True):
            base,key=item['base'],item['id']
            if path.name.startswith('catalogo-'):
                pair=(base,item.get('scenario','Plantilla base'))
                assert pair not in seen
                seen.add(pair)
            assert key not in templates and key==entry['template']
            assert entry['enabled']==item.get('menuEnabled',True)
            assert entry['tab']==registry['tabs'].get(item.get('categoryOverride'),visible[base]['tab'])
            assert entry['name']=='FF'+key
            ref=by_guid[key]
            mid=int(cards[base]['member'],16)
            original=patch['templates'].get(mid) or frost.ARCHIVE.unpack('templates',cards[base]['member'])
            assert merged['templates'].get(mid,original)==original
            data=merged['templates'][frostbuilding.murmur2(('graphics/'+ref['name']+'.binarytemplate').encode())]
            new=codec.decode_template(data,ref)
            assert codec.serialize(new)==data
            prior=codec.decode_template(original,templates[base])['body']
            body=new['body']
            for at in registry['types'][base]['points']:
                old=original[at:at+16]
                unique=bytes.fromhex(integration.sha(bytes.fromhex(key)+old)[:32])
                assert old not in data and data.count(unique)==1
            assert body['Component sets']==prior['Component sets']
            base_parts={c['$type']:c for c in prior['Components']}
            parts={c['$type']:c for c in body['Components']}
            if item.get('accessOverride')=='Sin calle':base_parts.pop('FrostpunkBuildingStreetConnectionComponentTemplate')
            assert base_parts.keys()==parts.keys()
            for cls,c in parts.items():
                assert c['GUID']!=base_parts[cls]['GUID']
                if cls=='FrostpunkSelectionComponentTemplate':
                    for field in ('Selection group','Custom selection subpanel'):
                        assert c[field]==base_parts[cls][field]
            b=buildings.component(data,buildings.BUILDING)
            econ=buildings.component(data,buildings.ECONOMICS)
            assert b['title']==b['display'] and texts[b['title'][1:].encode()]==item['title']
            assert b['selection']==b['description'] and texts[b['selection'][1:].encode()]==item['description']
            if 'requirementOverride' in item:assert b['show'][-1]['technology']==item['requirementOverride']
            assert {registry['goods'][a['resource']]:a['amount'] for a in econ['construction']}|{'hours':b['build_time']['value']}==item['costs']
            if registry['types'][base]['phase']:
                assert b['build_time']=={'unit':2,'value':0}
                gen=buildings.component(data,buildings.GENERATOR)
                prior_gen=buildings.component(original,buildings.GENERATOR)
                assert {k:v for k,v in gen.items() if k not in ('at','end','id')}=={
                    k:v for k,v in prior_gen.items() if k not in ('at','end','id')}
                assert gen['id']!=prior_gen['id'] and gen['duration']['value']>0
                assert [v for v in (gen['finished'],gen['last']) if v!=buildings.ZERO]==b['conversions']
                assert set(b['conversions'])<=by_guid.keys()
                assert all(any(c.get('building')==key for c in b[group]) and
                           not any(c.get('building')==base for c in b[group]) for group in ('show','construction'))
                profile=registry['types'][base]
                for invalid in [True,-1,1]:
                    bad=dict(item,costs=dict(item['costs'],hours=invalid))
                    try:frostbuilding.derive(original,profile,bad,[])
                    except Exception as error:assert 'TYPES_GENERATOR_DURATION' in str(error),error
                    else:raise AssertionError('Se alteró el tiempo de una fase')
                crossed=dict(profile,generator=dict(profile['generator'],step=key))
                try:frostbuilding.derive(original,crossed,item,[])
                except Exception as error:assert 'TYPES_GENERATOR_DURATION' in str(error),error
                else:raise AssertionError('Se aceptó un paso de otra plantilla')
            if item['asset']:
                token=integration.sha(('FrostMesh/1/'+mod.name+'/'+item['asset']).encode())
                mesh='graphics/ff_'+token[:24]+'_1'
                assert any(e['Template name']==mesh for g in body['Element groups']+[body] for e in g['Elements'])
                assert frostbuilding.murmur2((mesh+'.binarytemplate').encode()) in merged['templates']
            for g in after['buildings']:
                assert (key in g['locked'])==(base in g['locked'] or (bool(item.get('scenario')) and scenes.get(g['name'])!=item['scenario']))
            for g in after['overrides']:
                a=[e for e in g['entries'] if e['template']==base]
                z=[e for e in g['entries'] if e['template']==key]
                assert len(a)==len(z)
                if z:
                    assert a[0]['sets']==z[0]['sets']
                    for orig,clone in zip(a[0]['components'],z[0]['components'],strict=True):
                        assert orig['kind']==clone['kind'] and orig['id']!=clone['id']
                        if clone['kind']==buildings.BUILDING:assert clone['title']==b['title']
                        elif clone['kind']==buildings.ECONOMICS and 'scenario' in item:
                            assert clone['construction']==econ['construction']
                        elif 'points' in orig:
                            for x,y in zip(orig['points'],clone['points'],strict=True):
                                for src,dst in zip([x]+x['spaces'],[y]+y['spaces'],strict=True):
                                    assert dst['id']==integration.sha(bytes.fromhex(key+src['id']))[:32]
                                    dst['id']=src['id']
                            assert scenarios.encode('*+point',orig['points'])==scenarios.encode('*+point',clone['points'])
        print('OK',path.name,len(types))
for path in sorted(output.glob('catalogo-*.zip')):check_zip(path)
assert seen==keys
for path in sys.argv[3:]:check_zip(Path(path))
print('OK ·',len(seen),'tipos y variantes del catálogo con registro')
