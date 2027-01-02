"""Comunicación por entrada y salida estándar con el editor. Solo recibe datos JSON."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import zipfile

HERE = Path(__file__).resolve().parent
PROFILE = '932c7dd828096d52088ca0b7ae5397bc396e00bd7a6cee53e94a955f9f7929c6'

class FrostHostBridge:
    def __init__(self, sdk, framework, lab):
        self.lab = lab
        sys.path.insert(0,str(sdk))
        import export
        self.sdk = export
        if framework.is_dir():
            data = (framework/'Developer/AppEntry/GameplayProfile.json').read_bytes()
        else:
            with zipfile.ZipFile(framework) as z:
                data = z.read('FrostFramework/Developer/AppEntry/GameplayProfile.json')
        self.profile = json.loads(data)
        if hashlib.sha256(json.dumps(self.profile,sort_keys=True,separators=(',',':')).encode()).hexdigest()!=PROFILE:
            raise ValueError('Perfil de jugabilidad incompatible')

    def validate(self, request, exporting):
        result = {}
        if request.get('json'):
            raw=request['json'].encode()
            if len(raw)>131072: raise ValueError('JSON supera 128 KiB')
            with tempfile.TemporaryDirectory() as work:
                source = Path(work).resolve()/'Gameplay.json'
                source.write_bytes(raw)
                plan, text = self.sdk.combine([source],self.profile)
                result['changes'] = len(text.splitlines())
                if exporting:
                    target = source.with_name('export.json')
                    self.sdk.export_plan(target,plan)
                    result['json'] = target.read_text()
        if request.get('lab'):
            raw=json.dumps(request['lab'],allow_nan=False).encode()
            if not self.lab: raise ValueError('Falta BehaviorLab')
            proc=subprocess.run([self.lab],input=raw,timeout=8,capture_output=True,check=True)
            data=json.loads(proc.stdout)
            errors=data.get('errors',[])+[err for frame in data['results'] for err in frame.get('errors',[])]
            if errors: raise ValueError(str(errors))
            result['frames']=len(data['results'])
        if not result: raise ValueError('Falta un plan de jugabilidad o de BehaviorLab')
        return result

def main():
    try:
        bridge = FrostHostBridge(HERE/'BlocksSDK/sdk', HERE/'BlocksSDK/FrostFramework', HERE/'BehaviorLab')
        request = json.load(sys.stdin)
        if request.get('method') not in ('validate','export','apply'):
            raise ValueError('Operación no admitida')
        result = bridge.validate(request, request['method'] != 'validate')
    except (ValueError,TypeError,AttributeError,KeyError,RuntimeError,RecursionError,OSError,subprocess.SubprocessError) as error:
        result = {'error':str(error)}
    print(json.dumps(result,ensure_ascii=True,allow_nan=False))

if __name__ == '__main__':
    main()
