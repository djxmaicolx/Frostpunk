"""Exercise the 0.6 AUTO composer on an APFS copy without launching the game.

Run with Python 3.12 and -IB. Set TMPDIR to a writable directory on the
game volume. The optional campaign check only tests data composition.
"""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import zipfile
import zlib

if not __debug__:
    raise RuntimeError('Assertions must be enabled.')
parser = argparse.ArgumentParser(description=__doc__)
for name in ('installed','release','multiplayer','trainer'):
    parser.add_argument(name, type=Path)
parser.add_argument('--trace', action='store_true')
parser.add_argument('--site113', type=Path)
args = parser.parse_args()
installed = args.installed.resolve(strict=True)
archives = {
    "release": "068a962ba162dee115e1f4cffacfe66cf480c9a595586283bdc8af0bd2bb4978",
    "multiplayer": "730af34d4112cd1d36eb1e13f0262ab09d58bde3a5d9c869787d433679017551",
    "trainer": "ae8d26f03b990e7a3e054409812f1b3f4b8dbdebeb2e1dff43bca174e7567cdf"
}
for name, checksum in archives.items():
    archive = getattr(args, name)
    if archive.is_symlink() or hashlib.sha256(archive.read_bytes()).hexdigest() != checksum:
        raise ValueError('Expected the matching release archive: ' + name)


class Writer:
    @staticmethod
    def write_bytes(path, data):
        with path.open('xb') as f:
            f.write(data)
        path.chmod(0o600)


with tempfile.TemporaryDirectory(prefix='mp-auto-') as work:
    root = Path(work).resolve()
    subprocess.run(['/usr/bin/unzip', '-qq', args.release, '-d', root], check=True)
    fw = root / 'FrostFramework'
    sys.path.insert(0, str(fw / 'Developer/AppEntry'))
    sys.path.append(str(fw / 'Tools'))
    import frostinstall
    import auto_start, frostupdates, gameplay_resources as gp, integration, menu_templates, mods
    from recipe_reader import parse

    integration.module_manifest()
    repo = fw / 'Repository'
    resources = integration.resources(fw)
    resources.mkdir(parents=True)
    repo.mkdir()
    (fw / 'Runtime').mkdir(mode=0o700)
    for family in ('templates', 'textures-s3', 'common', 'scenes', 'localizations', 'videos'):
        for ext in ('.idx', '.dat'):
            name = family + ext
            subprocess.run(['/bin/cp', '-c', integration.resources(installed) / name, resources / name], check=True)
            (repo / name).symlink_to(resources / name)
    frostinstall.write_overlay(repo, frostinstall.bootstrap(resources))
    shutil.copytree(installed / 'updates/v1.6.2', fw / 'updates/v1.6.2', symlinks=True)
    for archive in (args.multiplayer, args.trainer):
        with zipfile.ZipFile(archive) as z:
            assert z.testzip() is None
            z.extractall(fw / 'Mods')
    if args.trace:
        shutil.copytree(installed / 'Mods/FrostTrace', fw / 'Mods/FrostTrace', symlinks=True)

    def overlays():
        return {p.name: integration.sha(p.read_bytes()) for p in repo.glob('*_001.*')}

    def session(with_campaign):
        before = overlays()
        stage = Path(tempfile.mkdtemp(dir=root))
        layer = frostupdates.load(fw)
        assert [(d['id'], d['version']) for d in layer[2]] == [('frost162', '1.0.1')]
        menus, packages = [], []
        plan = mods.prepare(fw, stage, Writer, integration.r2_reference()['baseline']['game_uuid'], menus, packages)
        expected = ['FrostMultiplayer', 'FrostTrainer']
        if args.trace:
            expected.append('FrostTrace')
        if with_campaign:
            expected.append('el_ultimo_otono_whatif')
            assert plan['load'][-1].get('early'), plan
        assert not plan['skipped'] and sorted(m['id'] for m in plan['load']) == sorted(expected), plan
        compiled, editor = auto_start.compile_resources(fw, stage, plan, packages, menus, layer)
        assert editor is None
        record = gp.prepare(fw, 'COMPOSED', compiled=compiled)
        assert set(record['files']) == {p.name for p in gp.verify_links(fw, True)}
        data = (repo / 'templates_001.dat').read_bytes()
        index = (repo / 'templates_001.idx').read_bytes()
        rows = list(menu_templates.ROW.iter_unpack(index[11:]))
        assert len(rows) == len({row[0] for row in rows})
        for ident, expected_nodes in (
            (0x3763b071, ['FFMP_LOBBY_BUTTON', 'FFMP_MODES']),
            (0x27f609fb, ['FFMP_DOTS', 'FFMP_CREATE'] + (['FF_SCENARIO_GROUP_SELECTOR'] if with_campaign else [])),
            (0x4172fc94, ['FFMP_TOOLS', 'FFMP_CITY', 'FFTR_TOOLS', 'FFTR_CARD']),
        ):
            (_, size, length, offset, _), = [row for row in rows if row[0] == ident]
            body = zlib.decompress(data[offset:offset + size], 31)
            assert len(body) == length and body == compiled[0]['templates'][ident]
            names = [entry['name'] for entry in parse(body)['recipes']]
            assert all(names.count(name) == 1 for name in expected_nodes), expected_nodes
        assert gp.recover(fw) and overlays() == before and not gp.recover(fw)
        print('PASS AUTO, Frost162,', ', '.join(expected), len(record['files']), 'files, original overlay restored')

    session(False)
    if args.site113:
        campaign = args.site113.resolve(strict=True)
        shutil.copytree(campaign, fw / 'Mods' / campaign.name, symlinks=True)
        session(True)
