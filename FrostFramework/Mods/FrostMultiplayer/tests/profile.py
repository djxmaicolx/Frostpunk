"""Verifica los símbolos y bytes del perfil, sin ejecutar el juego."""
from pathlib import Path
import hashlib, re, subprocess, sys
root=Path(__file__).resolve().parents[1]
exe=Path(sys.argv[1])
image=exe.read_bytes()
digest=hashlib.sha256(image).hexdigest()
assert digest=='1c239d4a3c61ec97bac3f1e624cf9353d5a119e6e4f491ea5b0a39cb2c92ec7a',digest
print('Frostpunk macOS x86_64',digest)
exports={name:int(address,16) for address,name in re.findall(r'(?m)^([a-f0-9]+) T _([^\s]+)$',
    subprocess.check_output(['/usr/bin/nm','-gU',exe],text=True))}
src='\n'.join((root/file).read_text() for file in ('Vanilla.h','Difficulty.h','NativeBoard.h','NativePages.h','Scenario.h','Endless.h','LobbyLua.h','Economy.h','ProbeReader.h','Pause.h','Placement.h'))
src+='\n'+(root.parents[1]/'AppEntry/Native/FrostUI.h').read_text()
symbols=re.findall(r'services->resolve\(\s*"([^"]+)",(0x[0-9a-f]+)\)',src)
assert len(symbols)==41
for name,addr in symbols:
    assert exports.get(name)==int(addr,16),(name,addr,exports.get(name))
    print('PASS export',addr,name)
profiles=re.findall(r'services->verifyCode\((0x[0-9a-f]+),(\d+),"([0-9a-f]{64})"\)',src)
assert len(profiles)==47
for addr,n,digest in profiles:
    offset=int(addr,16)-0x100000000
    assert hashlib.sha256(image[offset:offset+int(n)]).hexdigest()==digest,addr
    print('PASS code',addr,n,digest)

data={name:int(address,16) for address,name in re.findall(r'(?m)^([a-f0-9]+) S _(\S+)$',
    subprocess.check_output(['/usr/bin/nm','-gU',exe],text=True))}
for name,addr in [('_ZTV11UITextInput',0x10190d5b0),('_ZTI11UITextInput',0x10190d9f0),('_ZTV9UITextBox',0x1019268d0),('_ZTI9UITextBox',0x101926d10),
                  ('_ZTV17FrostpunkUISlider',0x101791d98),('_ZTI17FrostpunkUISlider',0x1017921c0),('_ZTV8UILayout',0x1019277d8),('_ZTI8UILayout',0x101927c00),('_ZTV6UIText',0x101902bd0),('_ZTI6UIText',0x101903010),('_ZTV9UIPicture',0x10191a260),('_ZTI9UIPicture',0x10191a688),('_ZTV8UIButton',0x10190f718),('_ZTI8UIButton',0x10190fb40),
                  ('_ZTV9UIElement',0x1019057b0),('_ZTI9UIElement',0x101906018),
                  ('gFrostpunkGameConfig',0x102dc8100),('gFrostpunkBuildingsConfig',0x102dbadd8),('gBuildingPlacementSystem',0x102dbacc0),
                  ('_ZTV15FrostpunkEntity',0x10182cf28),('_ZTI15FrostpunkEntity',0x10182d178),
                  ('_ZTV23FrostpunkEntityTemplate',0x10187cfa8),('_ZTI23FrostpunkEntityTemplate',0x10187d1b8),
                  ('_ZTV25FrostpunkUISociotechPanel',0x1018d8860),('_ZTI25FrostpunkUISociotechPanel',0x1018d8a08),
                  ('_ZTV32FrostpunkBuildingPlacementSystem',0x1017c3ce8),('_ZTI32FrostpunkBuildingPlacementSystem',0x1017c3e80),
                  ('gTimeSystem',0x102dbf120),('gSequenceSystem',0x102ddbf18),('gDifficultySystem',0x102db9f60),
                  ('_ZTV19FrostpunkTimeSystem',0x101816c88),('_ZTI19FrostpunkTimeSystem',0x101816db8),
                  ('_ZTV25FrostpunkDifficultySystem',0x1017a9568),('_ZTI25FrostpunkDifficultySystem',0x1017a9698),
                  ('gBuildingSystem',0x102dbfd28),('gFrostpunkGameplayCameraSystem',0x102dbbac8),
                  ('_ZTV23FrostpunkBuildingSystem',0x101835060),('_ZTI23FrostpunkBuildingSystem',0x1018351c8),
                  ('_ZTV6Entity',0x101915bb8),('_ZTI6Entity',0x101915e08),
                  ('_ZTV29FrostpunkGameplayCameraSystem',0x1017d82f8),('_ZTI29FrostpunkGameplayCameraSystem',0x1017d8428)]:
    assert data.get(name)==addr,name
    print('PASS data',hex(addr),name)
