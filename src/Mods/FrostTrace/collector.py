"""Local single-session collector using the private channel inherited from the game."""
import hashlib
import json
import os
from pathlib import Path
import select
import shutil
import stat
import struct
import subprocess
import sys
import time
import uuid

IMAGE_SHA = '1c239d4a3c61ec97bac3f1e624cf9353d5a119e6e4f491ea5b0a39cb2c92ec7a'
BLOCK = 1024*1024
RESERVE = 512*BLOCK


def require(ok, message):
    if not ok:
        raise ValueError(message)


def source(path):
    require(path.is_absolute() and path.resolve()==path, 'Indirect path')
    f = os.fdopen(os.open(path, os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK),'rb')
    st = os.fstat(f.fileno())
    if not stat.S_ISREG(st.st_mode) or st.st_uid!=os.geteuid():
        f.close()
        raise ValueError('Incompatible source')
    return f


def digest(path):
    with source(path) as f:
        return hashlib.file_digest(f,'sha256').hexdigest()


def save(path, data):
    with path.open('x') as out:
        json.dump(data, out, ensure_ascii=False, indent=2)
        out.write('\n')


class Mirror:
    """Match the session before copying. Only the log may rotate."""
    def __init__(self, path, out, run, pid, html=False):
        self.path, self.out, self.html = path, out, html
        self.run, self.pid = run.encode(), pid
        self.position = self.rotations = 0
        self.anchor = b''
        self.started = self.ended = False
        self.error = self.outcome = None
        self.sha = hashlib.sha256()
        self.size = 0

    def poll(self):
        if self.error or self.ended:
            return False
        try:
            with source(self.path) as f:
                return self.copy(f)
        except FileNotFoundError:
            if self.started:
                self.error = 'source_missing'
        except (ValueError,OSError) as exc:
            self.error = str(exc)
        return False

    def copy(self, f):
        if not self.started:
            # Scan incrementally while waiting for the game to echo the marker.
            if self.html:
                token = b'FROST DEVELOPER '+self.run[:8]
                if os.fstat(f.fileno()).st_size<self.position:
                    self.position = 0
                f.seek(self.position)
                buf = f.read(BLOCK)
                if token not in buf:
                    self.position += max(0,len(buf)-len(token))
                    return len(buf)==BLOCK
                self.position = 0
            else:
                data = f.read(8*BLOCK+1)
                require(len(data)<=8*BLOCK,'Log too large')
                marker = b' AUTO \xc2\xb7 session '+self.run
                pos = data.find(marker)
                if pos<0 or b' BOOT run='+self.run+b' pid='+str(self.pid).encode()+b'\n' not in data[pos:]:
                    return False
                self.position = data.rfind(b'\n',0,pos)+1
            with self.out.open('xb'):
                pass
            self.started = True
        if self.anchor:
            f.seek(self.position-len(self.anchor))
            if f.read(len(self.anchor))!=self.anchor:
                require(not self.html,'Console replaced or truncated')
                f.seek(0)
                data = f.read(8*BLOCK+1)
                require(len(data)<=8*BLOCK and data.count(self.anchor)==1,'Ambiguous rotation')
                self.position = data.index(self.anchor)+len(self.anchor)
                self.rotations += 1
        f.seek(self.position)
        raw = f.read(BLOCK)
        more = len(raw)==BLOCK
        if not self.html:
            raw = raw[:raw.rfind(b'\n')+1]
            require(raw or not more,'Log line too long')
            used = 0
            for line in raw.splitlines(keepends=True):
                require(b' AUTO \xc2\xb7 session ' not in line or self.run in line,'Another session')
                used += len(line)
                if self.run[:8]+b'  [End] ' in line:
                    self.ended = True
                    words = line.split(b'[End] ',1)[1].split()
                    self.outcome = words[0].decode('ascii','replace') if words else 'INVALID'
                    raw = raw[:used]
                    break
        if raw:
            with self.out.open('ab') as out:
                out.write(raw)
            self.sha.update(raw)
            self.size += len(raw)
            self.position += len(raw)
            self.anchor = (self.anchor+raw)[-256:]
        return more and not self.ended

    def report(self):
        return dict(bytes=self.size,sha256=self.sha.hexdigest() if self.started else None,
                    rotations=self.rotations,started=self.started,error=self.error,outcome=self.outcome)


def private(folder):
    st = folder.lstat()
    require(folder.is_absolute() and folder.resolve()==folder and stat.S_ISDIR(st.st_mode)
            and st.st_uid==os.geteuid() and not st.st_mode&0o077,'Destination must be private')


def drain_counter(control,header):
    """Check the last sample after the parent closes its channel."""
    try:
        info=os.fstat(control)
        if not (stat.S_ISREG(info.st_mode) and info.st_nlink==0 and info.st_uid==os.geteuid()
                and info.st_size==32 and not info.st_mode&0o077):
            return None
        pid,start,attempts,seq=struct.unpack('<4Q',os.pread(control,32,0))
        if pid==header['pid'] and start==header['start_ns'] and seq:
            return dict(pid=pid,start_ns=start,attempts=attempts,sequence=seq)
    except (OSError,struct.error):
        pass
    return None


def collect(fd, folder, run, pid, log, html, *, grace=185, birth=None,control=None):
    private(folder)
    require(str(uuid.UUID(run)).upper()==run and pid>0,'Invalid identity')
    dest = folder/run
    dest.mkdir(mode=0o700)
    fw = Mirror(log,dest/'FrostFramework.log',run,pid)
    engine = Mirror(html,dest/'ConsoleOutput.html',run,pid,True)
    report = dict(schema='FrostTrace/1',run=run,pid=pid,birth=birth,started_utc=time.time(),
                  samples=0,city=0,lost=0,max_gap_ns=0,max_cost_ns=0,segments=0,issues=[])
    buf = b''
    last_seq = last_ns = 0
    due = 0
    sha = hashlib.sha256()
    issues = report['issues']
    if birth is None: issues.append('birth_unavailable')
    header = None
    try:
        with (dest/'native.jsonl').open('xb') as out:
            while True:
                now = time.monotonic()
                if now>=due:
                    require(shutil.disk_usage(dest).free>RESERVE,'Disk reserve reached')
                    more = engine.poll()
                    more = fw.poll() or more
                    out.flush()
                    due = now+(.05 if more else .75)
                if not select.select([fd],[],[],.5)[0]:
                    if os.getppid()!=pid:
                        issues.append('lost_parent')
                        break
                    continue
                chunk = os.read(fd,65536)
                if not chunk:
                    if control is not None and header and header.get('drain_counter') is True and not buf:
                        report['drain_counter']=drain_counter(control,header)
                    break
                buf += chunk
                while b'\n' in buf:
                    raw,buf = buf.split(b'\n',1)
                    require(0<len(raw)<65535,'Record too large')
                    row = json.loads(raw)
                    if header is None:
                        require(row['schema']=='FrostTrace/1' and row['run']==run and row['pid']==pid
                                and row['collector_sha256']==digest(Path(__file__).resolve()),'Header mismatch')
                        header = row
                        report['producer'] = header
                        report['image_sha256'] = IMAGE_SHA
                        save(dest/'session.json',report)
                        print('[FFTRACE] CAPTURE_READY',run,file=sys.stderr,flush=True)
                    else:
                        seq,stamp = row['seq'],row['ns']
                        require(seq>last_seq and stamp>=last_ns and row['end_ns']>=stamp and
                                seq==report['samples']+1+row['lost'],'Unreported loss or invalid clock')
                        report['samples'] += 1
                        report['city'] += int('city' in row)
                        report['lost'] = row['lost']
                        report['segments'] = max(report['segments'],row.get('segment',0))
                        report['max_cost_ns'] = max(report['max_cost_ns'],row['previous_cost_ns'])
                        if last_ns:
                            report['max_gap_ns'] = max(report['max_gap_ns'],stamp-last_ns)
                        last_seq,last_ns = seq,stamp
                    out.write(raw+b'\n')
                    sha.update(raw+b'\n')
                require(len(buf)<65535,'Fragment too large')
        # The socket usually closes before the framework end event.
        if buf: issues.append('short_tail')
        if not report['samples']: issues.append('no_samples')
        if not report['city']: issues.append('no_city_samples')
        if report['lost']: issues.append('backpressure')
        deadline = time.monotonic()+grace
        while True:
            require(shutil.disk_usage(dest).free>RESERVE,'Disk reserve reached')
            more = engine.poll()
            more = fw.poll() or more
            if (fw.ended or fw.error) and not more: break
            if time.monotonic()>=deadline:
                issues.append('drain_timeout')
                break
            time.sleep(.02 if more else .5)
        if fw.outcome!='SESSION_COMPLETE' or fw.error: issues.append('framework_incomplete')
        if not engine.started or engine.error or digest(html)!=engine.sha.hexdigest():
            issues.append('console_unverified')
    except (ValueError,TypeError,KeyError,OSError,OverflowError) as exc:
        issues.append(str(exc))
    report.update(finished_utc=time.time(),native_sha256=sha.hexdigest(),
                  framework=fw.report(),console=engine.report())
    save(dest/'manifest.json',report)
    return report


def main():
    os.umask(0o077)
    run,pid = sys.argv[1],int(sys.argv[2])
    require(os.getppid()==pid,'Parent process lost')
    here=Path(__file__).resolve().parent
    with source(here/'CaptureRoot.txt') as f:
        folder=Path(f.read(4096).decode().strip())
    framework=here.parents[1]
    image=framework.parent/'Frostpunk.app/Contents/MacOS/Frostpunk'
    require(digest(image)==IMAGE_SHA,'Incompatible image')
    try:
        process=subprocess.check_output(['/bin/ps','-ww','-p',str(pid),'-o','lstart=,comm='],
                                        timeout=4,text=True).strip()
    except (OSError,subprocess.SubprocessError):
        process=''
    require(os.getppid()==pid and (not process or process.endswith(' '+str(image))),'Incompatible process')
    birth=process[:-len(str(image))].strip() or None
    html=Path.home()/'Library/Application Support/11bitstudios/Frostpunk/ConsoleOutput.html'
    result=collect(0,folder,run,pid,framework/'Logs/FrostFramework.log',html,
                   birth=birth,control=1)
    print('[FFTRACE] FINISHED',run,result['samples'],len(result['issues']),file=sys.stderr,flush=True)
    return 2 if result['issues'] else 0


if __name__=='__main__':
    try:
        sys.exit(main())
    except Exception as exc:
        print('[FFTRACE] COLLECTOR_FAILED', type(exc).__name__, file=sys.stderr)
        sys.exit(2)
