'Shared local log separate from the 11 bit HTML log.'
import contextlib
from datetime import datetime
import json
import os
from pathlib import Path
import re
import shutil
import stat
import threading
import uuid

if os.name != 'nt':
    fcntl = __import__('fcntl')

LIMIT = 8 * 1024 * 1024
PREFIX = re.compile(r'^\[f:\d+\](?:\[Day[^\]]*\])?\s*')
EVENT = re.compile(r'^\[(FF[A-Z0-9_]*|FFScenarioGroups|FrostFramework|FrostTrainer|FrostAutoDevConsole|FrostShell|FrostBridge|FrostLogger)\]\s*(.*)')
WARNING = re.compile(r'\b(error|fatal|exception|warning|failed|crash|assertion|panic|collector_failed|channel_closed|fallback)\b', re.I)


def clean(text):
    text = str(text).replace(str(Path.home()), '~')
    text = re.sub(r'/Users/[^/\s]+', '~', text)
    text = re.sub(r'\b7656\d{13}\b', '<SteamID>', text)
    text = re.sub(r'(?i)\b(password|secret|token|api_key)\s*[:=]\s*\S+', r'\1=***', text)
    return re.sub(r'[\x00-\x1f\x7f]', ' ', text)[:4096]


def gameplay_summary(message):
    """Conservar el selector y los suplementos si el detalle de Config excede la línea."""
    prefix = 'PREPARED '
    if not message.startswith(prefix) or len(message) <= 4096:
        return message
    try:
        report = json.loads(message[len(prefix):])
    except ValueError:
        return message
    if not isinstance(report, dict) or not report.get('campaignHosts'):
        return message
    keys = ('packages', 'campaignHosts', 'campaigns', 'scenarioGroups', 'files', 'merged')
    compact = {key: report[key] for key in keys if key in report}
    compact['summary'] = True
    return prefix + json.dumps(compact, ensure_ascii=False, separators=(',', ':'))


def append(framework, component, message, run='', level='INFO'):
    if component == 'Gameplay' and isinstance(message, str):
        message = gameplay_summary(message)
    if os.name == 'nt':
        import platform_windows
        return platform_windows.append_log(framework,clean(component),clean(message),run,level,LIMIT)
    folder = Path(framework)/'Logs'
    folder.mkdir(mode=0o700, exist_ok=True)
    s = folder.lstat()
    if folder.resolve()!=folder or s.st_uid!=os.geteuid() or s.st_mode & 0o022:
        raise ValueError('Unsafe Logs directory.')
    path = folder/'FrostFramework.log'
    fd = os.open(path, os.O_CREAT|os.O_RDWR|os.O_APPEND|os.O_NOFOLLOW|os.O_NONBLOCK, 0o600)
    with os.fdopen(fd, 'a+b', buffering=0) as stream:
        s = os.fstat(fd)
        if not stat.S_ISREG(s.st_mode) or s.st_uid!=os.geteuid() or s.st_nlink!=1:
            raise ValueError('Invalid log destination.')
        fcntl.flock(fd, fcntl.LOCK_EX)
        os.fchmod(fd,0o600)
        stamp = datetime.now().astimezone().isoformat(timespec='milliseconds')
        line = f'{stamp}  {level:6}  {run[:8] or "--------"}  [{clean(component)}] {clean(message)}\n'.encode('utf-8','replace')
        if os.fstat(fd).st_size+len(line)>LIMIT:
            stream.seek(-LIMIT//2,os.SEEK_END)
            tail = stream.read().partition(b'\n')[2]
            stream.truncate(0)
            stream.write(tail)
        if stream.write(line)!=len(line):
            raise OSError('Incomplete log write.')
    return path


def event(framework, component, message, level='INFO'):
    try:
        return append(framework,component,message,level=level)
    except (ValueError,OSError) as exc:
        print('FrostFramework · Could not write the log.',exc)


class Session:
    def __init__(self, framework, output, mode):
        self.framework, self.output, self.mode = framework, output, mode
        self.offset = 0
        self.fragment = b''
        self.stop = threading.Event()
        self.error = None
        self.calls = self.applied = 0
        self.command = False
        self.groups = {}
        self.seen = set()
        self.mods = set()

    def log(self, component, text, level='INFO'):
        append(self.framework,component,text,self.output.name,level)

    def action(self, data):
        if not isinstance(data,dict) or data.get('run') != self.output.name:
            self.log('Mods','Ignored receipt from a different session','WARN')
            return
        self.calls += 1
        ok = data['status']=='APPLIED'
        self.applied += int(ok)
        change = int(data['delta'])
        reason = '' if ok else ' · '+data['reason']
        self.log('FrostTrainer', f"{data['scenario']} · {data['resource']} · {data['before']} → {data.get('after') if data.get('after') is not None else '?'} ({change:+d}) · capacidad {data.get('capacity_after')} · {data['status']}{reason}",'INFO' if ok else 'WARN')

    def line(self, raw):
        text = PREFIX.sub('',raw.strip())
        if not text:
            return
        if text.startswith('[FFRecord] '):
            try:
                self.action(json.loads(text[11:]))
            except (ValueError,TypeError,KeyError,AttributeError):
                self.log('Mods','Invalid receipt · '+text,'WARN')
            return
        found = EVENT.match(text)
        if found:
            tag, detail = found.groups()
            if tag=='FrostTrainer' and detail.startswith('ACTION ') and 'receipt=LOGGED' in detail:
                return
            if tag=='FFBRIDGE':
                self.command = detail.startswith('BEGIN ')
            if tag=='FFLOG':
                self.log('Lua',detail,'ERROR' if detail.startswith('ERROR') else 'WARN' if detail.startswith('WARN') else 'INFO')
            else:
                self.log(tag,detail,'WARN' if WARNING.search(detail) or 'BLOCKED' in detail else 'INFO')
        elif text.startswith('[') and text.partition(']')[0][1:] in self.mods:
            label,_,detail=text[1:].partition(']')
            self.log(label,detail.strip(),'WARN' if WARNING.search(detail) else 'INFO')
        elif self.command:
            self.log('FrostShell',text)
        elif text.startswith(('Game closing','Game closed','Initializing steam','Initializing engine')):
            self.log('Frostpunk',text)
        elif WARNING.search(text) and 'Registered event' not in text:

            key = next((k for k in ('Resource loading failed','Failed to play sound','GetAchievement failed',
                                      'Failed to start animation','Failed to set appearance status',
                                      'Failed to stop sound','Failed to read from keybindings.settings.alt') if k in text),None)
            if key:
                self.groups[key] = self.groups.get(key,0)+1
                if self.groups[key]>1:
                    return
            self.log('Frostpunk',text,'ERROR' if re.search('fatal|crash|exception|error',text,re.I) else 'WARN')

    def drain(self, final=False):
        path = self.output/'Game-output.log'
        if path.is_file() and not path.is_symlink():
            with path.open('rb') as stream:
                stream.seek(self.offset)
                while True:
                    block = stream.read(131072)
                    if not block: break
                    self.offset += len(block)
                    lines = (self.fragment+block).split(b'\n')
                    self.fragment = lines.pop()[:65536]
                    for line in lines: self.line(line.decode('utf-8','replace'))
            if final and self.fragment:
                self.line(self.fragment.decode('utf-8','replace'))
                self.fragment=b''
        for name, message in [('Before.json','File and settings check'),
                              ('Build.json','Native module preparation'),('Ready.json','Menu detected'),
                              ('Connection.json','FrostShell connection'),('FrameworkUI.json','Game interface')]:
            path=self.output/name
            if name in self.seen or not path.is_file() or path.is_symlink(): continue
            try:
                obj=json.loads(path.read_bytes())
            except (ValueError, FileNotFoundError): continue
            self.seen.add(name)
            self.log('Start',message+' · '+str(obj.get('status','record received')))
            for mod in obj.get('mods',[]):
                self.mods.add(mod['id'])
                self.log('Mods',f"{mod['id']} {mod.get('version','')} · {mod['status']} · {mod.get('reason','')}")

    def monitor(self):
        try:
            while not self.stop.wait(.35): self.drain()
        except Exception as exc:
            self.error=exc

    def finish(self, state):
        self.drain(True)
        for key,count in self.groups.items():
            if count>1: self.log('Frostpunk',f'{key} · {count} warnings in total','WARN')
        for mod in state.get('mods',{}).get('skipped',[]):
            self.log('Mods',f"Skipped {mod['id']} · {mod['reason']}",'WARN')
        for item in state.get('errors',[]): self.log('Session',item,'ERROR')
        for path in sorted(self.output.glob('*.stderr.txt')):
            if path.is_file() and not path.is_symlink() and path.stat().st_size:
                for line in path.read_bytes()[:8192].decode('utf-8','replace').splitlines():
                    self.log(path.name.split('.')[0],line,'WARN')
        checks=state.get('integrity',{})
        if checks:
            values = [('game','game_files_match_reference'),('framework','framework_sources_unchanged'),('settings','config_unchanged')]
            self.log('Integrity',' · '.join(label+' '+{True:'unchanged',False:'changed'}.get(checks.get(k),'unverified') for label,k in values))
        if self.calls:
            self.log('FrostTrainer',f'{self.applied} of {self.calls} changes confirmed')
        console=state.get('console_output',{})
        for phase in ('before','after'):
            capture=console.get(phase,{})
            if capture.get('status') in ('SKIPPED_SIZE','SKIPPED_SPACE'):
                self.log('11 bit',f"ConsoleOutput.html · {phase} · {capture['status']} · {capture['bytes']} bytes",'WARN')
        html=console.get('assessment',{})
        if html: self.log('11 bit','ConsoleOutput.html · '+str(html.get('status')))
        status=state.get('status','INTERRUMPIDA')
        self.log('End',f"{status} · game {state.get('game_exit_code','—')} · FrostShell {state.get('shell_exit_code','—')}",
                 'INFO' if status in ('SESSION_COMPLETE','DISCONNECTED') else 'WARN')

    def cleanup(self,state,delivery):
        if state.get('process_still_running') or not state or (self.framework/'Logs/Diagnostics.flag').exists():
            self.log('Session','Temporary files retained for diagnostics or a running process.','WARN')
            return
        root=self.framework/'Runtime/Developer'
        if self.output.parent!=root/'AutoDevConsole/Runs' or self.output.resolve()!=self.output or str(uuid.UUID(self.output.name)).upper()!=self.output.name:
            raise ValueError('Unexpected session path.')

        if (state.get('mailbox_preparation',{}).get('replacement_attempted') or
            (self.output/'Mailbox.Blocked.request.lua').exists() or
            (self.framework/'Bridge/pending.flag').exists()):
            self.log('Bridge','Mailbox pending or recovered. Session preserved.', 'WARN')
            return
        if delivery:
            directory=delivery['directory']
            if (directory.parent!=root/'AppEntry/Entries' or directory.resolve()!=directory or
                directory.name!=delivery['entry']['run'] or (root/'AppEntry/Pending.txt').exists()):
                raise ValueError('Pending or unrelated entry.')
            for name in ('Entry.json','Session.terminal'):
                (directory/name).unlink(missing_ok=True)
            with contextlib.suppress(OSError): directory.rmdir()
        shutil.rmtree(self.output)


LOG_RELEASE='0.6'


@contextlib.contextmanager
def track(framework, output, mode, delivery=None):
    session=Session(framework,output,mode)
    worker=threading.Thread(target=session.monitor,name='FrostFramework.log',daemon=True)
    try:
        session.log('Start',f'──── FrostFramework {LOG_RELEASE} · {mode} · session {output.name} ────')
        worker.start()
    except (OSError,ValueError,RuntimeError) as exc:
        session.error=exc
    try:
        yield
    except BaseException as exc:
        event(framework,'Session',str(exc) or type(exc).__name__,'ERROR')
        raise
    finally:
        session.stop.set()
        if worker.ident is not None: worker.join()
        try:
            if session.error: raise session.error
            result=output/'Result.json'
            data=json.loads(result.read_bytes()) if result.is_file() and not result.is_symlink() else {}
            if data and data.get('run')!=output.name: raise ValueError('Result belongs to another session.')
            session.finish(data)
            session.cleanup(data,delivery)
        except Exception as exc:
            print('FrostFramework · Check the temporary files in',output,exc,flush=True)
            event(framework,'Log',str(exc),'ERROR')
