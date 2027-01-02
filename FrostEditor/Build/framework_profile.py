"""Verify the build 99 archives and keep the exported campaign reader in sync."""
import hashlib
import json
import lzma
from pathlib import Path
import stat
import zipfile

from .audit_bundle import verified_sources

EDITOR = '836e67b182121b90ae9b897a0b278bd8f85ecfe79714e7c5b6fbfac7e79346e0'
FRAMEWORK = '068a962ba162dee115e1f4cffacfe66cf480c9a595586283bdc8af0bd2bb4978'
PACKAGE = '74f7032222b7cb6a75d3d8e8d492e454d483072eda8627edeaab114e21dc6dfb'
MANIFEST = 'dcf100672c65edbab4374948311b0cf344249946b0d0de3367f7b68938444307'
PINS = 'f16207a5898424df57884c03c04af953e2c7738a9eac468e15bb2f673c5938c1'
SHIP = 'd72d1b14c4184e091c38fe8feeca23379c5ccfeef3307d8b78f9d3432c0aeb57'
APP = 'FrostEditor-0.40.0.app/Contents/'
PREFIX = 'FrostFramework/Developer/AppEntry/'


def digest(raw):
    return hashlib.sha256(raw).hexdigest()


def check_archives(editor, framework):
    for path, checksum in ((editor, EDITOR), (framework, FRAMEWORK)):
        if path.is_symlink() or not path.is_file() or digest(path.read_bytes()) != checksum:
            raise ValueError('Expected the matching macOS release ZIP: ' + path.name)
    with zipfile.ZipFile(framework) as z:
        if (digest(z.read('FrostFramework/Tools/Package.json')) != PACKAGE
                or digest(z.read(PREFIX + 'Manifest.json')) != MANIFEST):
            raise ValueError('The package and AppEntry manifest must belong to the same reader.')


def release_inputs(editor, resources):
    """Reuse the reviewed atlas and the exact offline test and export dependencies."""
    reviewed = verified_sources()
    extra = {'Resources/frostsnow.py', 'Resources/BlocksSDK/sdk/export.py'}
    with zipfile.ZipFile(editor) as z:
        for name, checksum in reviewed.items():
            if name not in extra and not name.startswith(('Resources/Frostland/', 'Resources/Bank/')):
                continue
            path = Path(name)
            if path.is_absolute() or '..' in path.parts or '\\' in name:
                raise ValueError('Invalid input path: ' + name)
            record = z.getinfo(APP + name)
            if stat.S_ISLNK(record.external_attr >> 16):
                raise ValueError('Unexpected archive link: ' + name)
            data = z.read(record)
            if digest(data) != checksum:
                raise ValueError('Unreviewed release input: ' + name)
            if path.name == 'dreadnought.glb.xz':
                atlas = Path(__file__).resolve().parents[2] / 'docs/atlas/data/dreadnought.glb'
                if digest(atlas.read_bytes()) != SHIP or lzma.decompress(data) != atlas.read_bytes():
                    raise ValueError('The Dreadnought must match the public atlas.')
            target = resources / path.relative_to('Resources')
            target.parent.mkdir(parents=True, exist_ok=True)
            with target.open('xb') as output:
                output.write(data)


def check_resources(resources, framework):
    data = (resources / 'FrameworkPins.json').read_bytes()
    pins = json.loads(data)
    if digest(data) != PINS or pins.get('shared') != MANIFEST or pins.get('installed') != MANIFEST:
        raise ValueError('The editor must recognize this release of the framework.')
    with zipfile.ZipFile(framework) as z:
        expected = {p.removeprefix('FrostFramework/'): digest(z.read(p)) for p in z.namelist()
                    if p.startswith(PREFIX) and (p.endswith('.py') or p == PREFIX + 'BuildingTypes.json')}
        for name in ('BehaviorContract.json', 'BehaviorB8.json'):
            if json.loads((resources / name).read_bytes()) != expected:
                raise ValueError('Outdated reader contract: ' + name)
        if (resources / 'behavior_contract.py').read_bytes() != z.read(PREFIX + 'mods.py'):
            raise ValueError('The mod validator differs from the framework.')
        for name in ('integration.py', 'gameplay_resources.py', 'session_composer.py', 'GameplayProfile.json'):
            if (resources / 'BlocksSDK' / PREFIX / name).read_bytes() != z.read(PREFIX + name):
                raise ValueError('Outdated Blocks module: ' + name)
