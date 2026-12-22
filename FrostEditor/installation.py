"""Localización de Steam y herramientas opcionales. No abre el cliente ni modifica sus archivos."""
import os
from pathlib import Path
import re
import shutil

def steam_apps(home):
    steam=home/'Library/Application Support/Steam'
    yield steam/'steamapps'
    for config in (steam/'steamapps/libraryfolders.vdf',steam/'config/libraryfolders.vdf'):
        if config.is_file():
            for path in re.findall(r'"path"\s*"([^"]+)"',config.read_text(errors='replace'),re.I):
                if Path(path).is_absolute():
                    yield Path(path)/'steamapps'
    yield from Path('/Volumes').glob('*/SteamLibrary/steamapps')

def locate(preference=None):
    if preference:
        path=Path(preference).expanduser().resolve()
        return path if path.suffix=='.app' else path/'Frostpunk.app'
    for apps in dict.fromkeys(steam_apps(Path.home())):
        manifest=apps/'appmanifest_323190.acf'
        dirs=['Frostpunk - macOS','Frostpunk']
        if manifest.is_file():
            dirs.extend(re.findall(r'"installdir"\s*"([^"/]+)"',manifest.read_text(errors='replace'),re.I))
        for folder in dict.fromkeys(dirs):
            candidate=apps/'common'/folder/'Frostpunk.app'
            if (candidate/'Contents/Resources/scenes.idx').is_file():return candidate.resolve()
    raise ValueError('Selecciona Frostpunk.app en la biblioteca de Steam.')

def dlc_depots(app):
    manifest=app.parent.parent.parent/'appmanifest_323190.acf'
    if not manifest.is_file():return []
    return sorted(set(re.findall(r'"dlcappid"\s*"(\d+)"',manifest.read_text(errors='replace'),re.I)))

def optional_tool(variable, names):
    explicit=os.environ.get(variable)
    paths=[Path(explicit)] if explicit else []
    for name in names:
        if '/' not in name:
            found=shutil.which(name,path='/opt/homebrew/bin:/usr/local/bin:/usr/bin')
            if found:paths.append(Path(found))
        else:
            paths.extend(root/name for root in (Path('/Applications'),Path.home()/'Applications'))
    for path in paths:
        if path.is_absolute() and path.is_file():return path.resolve()
    raise ValueError('No se encontró '+names[0].split('/')[0]+'. Selecciona la herramienta en FrostEditor.')

def blender():
    return optional_tool('FROST_BLENDER',['Blender.app/Contents/MacOS/Blender','blender'])
