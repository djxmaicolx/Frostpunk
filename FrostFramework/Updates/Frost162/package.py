"""Build the unofficial Frost162 update from two local Steam installations."""
import argparse
import hashlib
import json
from importlib.util import module_from_spec, spec_from_file_location
import os
from pathlib import Path
import struct
import sys
import tempfile
VERSION = '1.0.0'
FOLDER = 'v1.6.2'
HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
sys.path.append(str(REPO / "FrostEditor/Readers"))
from verify_162 import arc, check, dlc_endings, member, quests, update_quests, verify
from archive_tables import parse_lang, encode_lang


def sha(raw):
    return hashlib.sha256(raw).hexdigest()


def build(mac, windows, dest):
    import content, localization, monument, patchnotes, cliffs, repairs, scene_codec
    verify(mac,windows)
    resources = []
    def add(family,name,edits,expected):
        idx = mac/(family+'.idx')
        pack = arc.read_index(idx)
        key = arc.murmur2(name.encode())
        entry, = pack[1][key]
        size,_,pos,_ = entry
        with pack[0].open('rb') as f:
            f.seek(pos)
            stream = f.read(size)
        resources.append(dict(family=family,key=f'{key:08x}',base=sha(member(pack,name)),
                              result=sha(expected),index=sha(idx.read_bytes()),stream=sha(stream),edits=edits))

    pack = arc.read_index(mac/'common.idx')
    path = 'configs/frostpunkquestsconfig.bin'
    source = member(pack,path)
    model = quests.parse(source)
    endings = dlc_endings([member(pack,'configs/frostpunkgameconfig.bin')])
    titles = update_quests(model,endings)
    edits = []
    for row in quests.indexes(model)['quests'].values():
        if row['name'] not in titles:
            continue
        obj, = [o for o in row['objectives'] if o['kind']=='FrostpunkEndGameQuestObjective']
        old = struct.pack('<I',3)+bytes.fromhex(''.join(obj['endings'][:3]))
        pos = source.index(old,obj['at'],obj['end'])
        check(source.count(old,obj['at'],obj['end'])==1,'Objetivo ambiguo')
        edits.append([pos,len(old),(struct.pack('<I',7)+bytes.fromhex(''.join(obj['endings']))).hex()])
    target = quests.serialize(model)
    check(len(edits)==3 and target==member(arc.read_index(windows/'common.idx'),path),'Quests incompatible')
    add('common',path,sorted(edits),target)
    def replace(family,name,target):
        source=member(arc.read_index(mac/(family+'.idx')),name)
        start=next(i for i,(a,b) in enumerate(zip(source,target)) if a!=b)
        end=0
        while end<min(len(source),len(target))-start and source[-1-end]==target[-1-end]:
            end+=1
        add(family,name,[[start,len(source)-start-end,target[start:len(target)-end].hex()]],target)

    def add_file(family,key,data,exists):
        idx=mac/(family+'.idx')
        dat,index=arc.read_index(idx)
        check((key in index)==exists,'Conflicto de recurso')
        base=stream=None
        if exists:
            (size,_,offset,_),=index[key]
            with dat.open('rb') as f:
                f.seek(offset)
                stream=sha(f.read(size))
            base=sha(content.texture((dat,index),key))
        label=f'{key:08x}'
        with (dest/(family+'-'+label+'.bin')).open('xb') as f:
            f.write(data)
        resources.append(dict(family=family,key=label,base=base,stream=stream,
                              index=sha(idx.read_bytes()),result=sha(data),edits=None))

    codec=scene_codec.Codec(scene_codec.schema())
    win=arc.read_index(windows/'common.idx')
    def config(name):
        return 'configs/frostpunk'+name+'config.bin'
    for name in ('buildings','unlocks'):
        replace('common',config(name),member(win,config(name)))
    msg=config('messages')
    replace('common',msg,monument.confirmation(member(pack,msg),member(win,msg)))
    events=config('gameevents')
    replace('common',events,content.start_event(member(pack,events),member(win,events),
                                               member(pack,config('scenarios'))))
    replace('common',config('ui'),content.economy(member(pack,config('ui')),codec))
    notes=patchnotes.CONFIG
    replace('common',notes,patchnotes.config(member(pack,notes),member(win,notes),codec))
    menu=patchnotes.MENU
    replace('templates',menu,patchnotes.watermark(member(arc.read_index(mac/'templates.idx'),menu)))
    panel=patchnotes.SCREEN
    replace('templates',panel,patchnotes.screen(*(member(arc.read_index(root/'templates.idx'),panel)
                                                 for root in (mac,windows))))
    smoke=content.SMOKE
    replace('templates',smoke,content.inactive(member(arc.read_index(mac/'templates.idx'),smoke),codec))
    active=content.ACTIVE_SMOKE
    replace('templates',active,content.smoke_curve(member(arc.read_index(mac/'templates.idx'),active),
                                                   member(arc.read_index(windows/'templates.idx'),active),codec))
    for name,data in cliffs.models(mac,windows,codec):
        add_file('templates',arc.murmur2(name.encode()),data,True)
    cliffs.snow(mac,windows,codec,add_file)
    content.assets(mac,windows,codec,add_file)
    resources.append(repairs.repair(mac,windows,add_file))
    profiles = json.loads((HERE/'languages.json').read_text())
    check(profiles.keys()==localization.NOTICE.keys(), 'Perfiles de idioma')
    for name in profiles:
        profile = profiles[name]
        path = name+'.lang'
        a,b = [member(arc.read_index(root/'localizations.idx'),path) for root in (mac,windows)]
        check(sha(a)==profile['mac'] and sha(b)==profile['windows'],'Perfil de idioma distinto')
        reference = {k:v for _,k,v in parse_lang(b)}
        edits = {k:reference[k.encode()] for k in profile['keys']}
        # Títulos largos del libro de El último otoño.
        titles={'spanish':{'Mantenimiento del equipo fuera del horario':'Mantenimiento tras el turno',
                           'Coordinación del trabajo por turnos':'Coordinación de turnos',
                           'Oficina de inspección de fábricas':'Inspección de fábricas'},
                'english':{'After-Hours Equipment Maintenance':'After-Hours Maintenance'}}.get(name,{})
        short={k.decode():titles[v] for k,v in reference.items() if v in titles and
               k.startswith(b'Generated/SocietyConfig/Sociotechs/Builders ') and k.endswith(b'/Display name')}
        check(len(short)==len(titles),'Títulos del libro de leyes')
        edits.update(short)
        rows = parse_lang(a)
        extra={k:v for k,v in reference.items() if b'/Buildings/Cultural/Statue/' in k}
        check(len(extra)==2 and not any(k in extra for _,k,_ in rows),'Textos de Statue')
        local=localization.local_changes(name,rows,extra)
        check(edits.keys().isdisjoint(local),'Solapamiento de traducciones')
        edits.update(local)
        extra.update(patchnotes.notes(name,reference))
        for key in ('Title','Description'):
            label=localization.CLAIM+key
            extra[label.encode()]=edits.pop(label)
        if name=='brazilian':
            # En Mac estas siete despedidas en portugués solo aparecían en turco.
            missing={k:v for k,v in reference.items() if b'[Diplomacy]' in k and
                     k.endswith(b'/Choices/Farewell/Description') and k in
                     {key.encode() for key in profiles['turkish']['keys']}}
            check(len(missing)==7 and set(missing.values())=={'Fechar tela de comunicação'},'Diplomacia PT-BR')
            extra.update(missing)
        updates={k.encode():v for k,v in edits.items()}
        check(sum(k in updates and updates[k]!=v for _,k,v in rows)==len(edits),'Clave de idioma ambigua')
        check(not any(k in extra for _,k,_ in rows),'Alta de texto duplicada')
        edits.update({k.decode():v for k,v in extra.items()})
        target = encode_lang(sorted([(i,k,updates.get(k,v)) for i,k,v in rows]+
                                    [(0,k,v) for k,v in extra.items()],key=lambda row:row[1]))
        add('localizations',path,edits,target)
    return dict(schema='FrostUpdate/2',id='frost162',version=VERSION,gameVersion='1.6.1',order=162,resources=resources)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mac", type=Path, help="Frostpunk.app/Contents/Resources from Steam macOS 1.6.1")
    parser.add_argument("windows", type=Path, help="Steam Windows 1.6.2 game directory")
    parser.add_argument("output", type=Path, help="Existing work directory for the generated ZIP")
    args = parser.parse_args()
    output = args.output.resolve()
    archive = output / f"Frost162-{VERSION}-macOS.zip"
    if not output.is_dir() or archive.exists():
        parser.error("Choose an existing output directory without a Frost162 ZIP.")

    package_spec = spec_from_file_location("framework_package", REPO / "FrostFramework/package.py")
    packer = module_from_spec(package_spec)
    package_spec.loader.exec_module(packer)
    with tempfile.TemporaryDirectory(dir=output, prefix=".frost162-") as work:
        dest = Path(work) / FOLDER
        dest.mkdir()
        doc = build(args.mac, args.windows, dest)
        manifest = (json.dumps(doc, ensure_ascii=False, indent=2) + "\n").encode()
        check(sha(manifest) == "d94980a97191c3abc355a12d1c3d8853cc980fb347cf8a0ba2cae4873f92e9ab",
              "The generated manifest does not match Frost162 1.0.0.")
        (dest / "update.json").write_bytes(manifest)
        (dest / "README.txt").write_bytes((HERE / "README.txt").read_bytes())
        files = {f"{row['family']}-{row['key']}.bin": row["result"]
                 for row in doc["resources"] if row["edits"] is None}
        check({file.name for file in dest.iterdir()} == set(files) | {"README.txt", "update.json"},
              "Unexpected file in the update.")
        for file in dest.iterdir():
            check(file.is_file() and not file.is_symlink(), "Unexpected entry in the update.")
            if file.name in files:
                check(sha(file.read_bytes()) == files[file.name], "Generated resource mismatch.")
            file.chmod(0o644)
        candidate = Path(work) / archive.name
        packer.pack(dest, candidate)
        os.link(candidate, archive)
    print(f"{archive} ({len(doc['resources'])} resources)")


if __name__ == "__main__":
    main()
