"""Verificar la retirada aunque Finder haya explorado el mod temporal."""
from pathlib import Path
import json
import sys
import tempfile
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import editor_tool as tool

with tempfile.TemporaryDirectory() as name:
    root=Path(name).resolve()
    (root/'Runtime').mkdir()
    mod=root/'Mods/boreas'
    assets=mod/'Assets'
    assets.mkdir(parents=True)
    (mod/'mod.json').write_bytes(b'{}')
    (assets/'Static.mesh').write_bytes(bytes(96))
    (assets/'Albedo.dds').write_bytes(b'DDS ')
    material='Material_'+'a'*32+'.dds'
    assert tool.OUTPUT.fullmatch('Mods/boreas/Assets/'+material)
    assert not tool.OUTPUT.fullmatch('Mods/boreas/Assets/Material_A.dds')
    snow='Snow_'+'a'*32+'.json'
    assert tool.OUTPUT.fullmatch('Mods/boreas/Assets/'+snow)
    assert not tool.OUTPUT.fullmatch('Mods/boreas/Assets/Snow.json')
    (assets/snow).write_bytes(b'{"depth":6,"slope":44}')
    (assets/material).write_bytes(b'DDS ')
    files={str(f.relative_to(root)):tool.checksum(f) for f in mod.rglob('*') if f.is_file()}
    journal=root/tool.JOURNAL
    journal.write_text(json.dumps(dict(schema='FrostEditorTest/2',previous=None,files=files)))
    def rejected():
        try: tool.restore(root)
        except ValueError: pass
        else: raise AssertionError('Retirada indebida')
        assert journal.exists() and all(tool.checksum(root/p)==sha for p,sha in files.items())
    finder=mod/'.DS_Store'
    finder.symlink_to(journal)
    rejected()
    finder.unlink()
    finder.write_bytes(b'unknown')
    rejected()
    finder.write_bytes(b'\x00\x00\x00\x01Bud1'+bytes(64))
    extra=assets/'Otro archivo'
    extra.write_bytes(b'keep')
    rejected()
    assert finder.exists() and extra.read_bytes()==b'keep'
    extra.unlink()
    tool.restore(root)
    assert not mod.exists() and not journal.exists()
    print('Retirada OK con Finder. Rechazados enlace, cabecera desconocida y archivo ajeno.')
