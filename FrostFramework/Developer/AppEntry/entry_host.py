#!/usr/bin/env python3
'Terminal entry point for Finder launches and the shared log.'
from __future__ import annotations

import contextlib
from datetime import datetime, timezone
import fcntl
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import sys
import uuid
import time

sys.dont_write_bytecode = True
import integration
import presentation
import universal_log

HERE = Path(__file__).resolve().parent
MAX_PENDING = 256
MAX_ENTRY = 64 * 1024
INFO = 'Contents/Info.plist'


def require(value, message):
    if not value:
        raise RuntimeError(message)


def private_directory(path, *, create=False):
    path = Path(path)
    require(path.is_absolute() and path.resolve() == path, 'Finder directory is a symbolic link.')
    if create:
        path.mkdir(mode=0o700, exist_ok=True)
    metadata = path.lstat()
    require(stat.S_ISDIR(metadata.st_mode) and metadata.st_uid == os.geteuid() and
            stat.S_IMODE(metadata.st_mode) == 0o700, 'Finder directory must be private · ' + str(path))
    return path


def stat_identity(value):
    return {'device': value.st_dev, 'inode': value.st_ino, 'uid': value.st_uid,
            'nlink': value.st_nlink, 'mode': stat.S_IMODE(value.st_mode),
            'bytes': value.st_size, 'mtime_ns': value.st_mtime_ns, 'ctime_ns': value.st_ctime_ns}


def read_private(path, limit):
    before = path.lstat()
    require(stat.S_ISREG(before.st_mode) and before.st_uid == os.geteuid() and
            before.st_nlink == 1 and stat.S_IMODE(before.st_mode) == 0o600,
            'Expected a regular, private and exclusive Finder request · ' + str(path))
    raw, identity = integration.read_verified(path, required_mode=0o600, max_bytes=limit)
    after = path.lstat()
    require(stat_identity(before) == stat_identity(after), 'Launch request changed while being read.')
    return raw, dict(identity, **stat_identity(after))


def json_bytes(value):
    return (json.dumps(value, ensure_ascii=False, indent=2, allow_nan=False) + '\n').encode('utf-8')


def write_private(path, raw):
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, 'wb') as stream:
        os.fchmod(stream.fileno(), 0o600)
        stream.write(raw)
        stream.flush()
        os.fsync(stream.fileno())
    copied, _ = read_private(path, max(len(raw), 1))
    require(copied == raw, 'Finder evidence copy mismatch.')


@contextlib.contextmanager
def launch_lock(runtime):
    private_directory(runtime)
    path = runtime / 'launch.lock'
    fd = os.open(path, os.O_RDWR | os.O_NOFOLLOW | os.O_NONBLOCK)
    try:
        value = os.fstat(fd)
        require(stat.S_ISREG(value.st_mode) and value.st_uid == os.geteuid() and
                value.st_nlink == 1 and stat.S_IMODE(value.st_mode) == 0o600,
                'Incompatible Finder lock.')
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as error:
            raise RuntimeError('Another Finder launch request is being prepared.') from error
        yield
    finally:
        os.close(fd)


def read_delivery(runtime):
    raw, pending_identity = read_private(runtime / 'Pending.txt', MAX_PENDING)
    text = raw.decode('ascii', errors='strict')
    match = re.fullmatch(r'([A-F0-9-]{36})\n([1-9][0-9]*)\n([1-9][0-9]*)\n', text)
    require(match is not None, 'Unrecognized Pending.txt format. File retained.')
    entry_id, pid, created = match.groups()
    require(-5 <= time.time() - int(created) <= 120, 'Launch request expired. Use manage.py to recover the pending request before trying again.')
    require(str(uuid.UUID(entry_id)).upper() == entry_id, 'Noncanonical entry UUID.')
    directory = private_directory(private_directory(runtime / 'Entries') / entry_id)
    entry_raw, entry_identity = read_private(directory / 'Entry.json', MAX_ENTRY)
    entry = integration.parse_json(entry_raw)
    require(isinstance(entry, dict) and type(entry.get('schema')) is int and entry['schema'] == 1 and
            entry.get('kind') == 'FROST_FINDER_ENTRY' and entry.get('run') == entry_id and
            type(entry.get('finder_pid')) is int and entry['finder_pid'] == int(pid) and
            type(entry.get('created_unix')) is int and entry['created_unix'] == int(created) and
            entry.get('status') == 'EXEC_OPEN_REQUESTED', 'Entry.json does not match Pending.txt.')

    return {'entry': entry, 'directory': directory, 'entry_raw': entry_raw,
            'entry_identity': entry_identity, 'pending_raw': raw, 'pending_identity': pending_identity}


def preserve_delivery(output, context, delivery):
    write_private(output / 'Finder-Entry.Original.json', delivery['entry_raw'])
    write_private(output / 'Finder-Pending.txt', delivery['pending_raw'])
    profile = delivery['directory'] / 'Session.terminal'
    if profile.exists():
        raw, _ = read_private(profile, 128 * 1024)
        write_private(output / 'Terminal-Session.terminal', raw)
    write_private(output / 'NativeBaseline.Original.json', json_bytes(context.original_baseline))
    write_private(output / 'NativeBaseline.Installed.json', json_bytes(context.effective_baseline))
    record = dict(context.provenance, entry_run=delivery['entry']['run'],
                  finder_pid=delivery['entry']['finder_pid'], host_pid=os.getpid(),
                  developer_run=output.name, entry_original='Finder-Entry.Original.json',
                  pending_original='Finder-Pending.txt',
                  entry_identity=delivery['entry_identity'], pending_identity=delivery['pending_identity'])
    write_private(output / 'Finder-Integration.json', json_bytes(record))
    return record


def recheck_delivery(runtime, delivery):
    for path, key, limit in ((runtime / 'Pending.txt', 'pending', MAX_PENDING),
                             (delivery['directory'] / 'Entry.json', 'entry', MAX_ENTRY)):
        raw, identity = read_private(path, limit)
        require(raw == delivery[key + '_raw'] and identity == delivery[key + '_identity'],
                'Finder request changed after backup. Request preserved.')


class ProvenanceReader:
    'Attach launch information before saving the session result.'
    def __init__(self, reader, output, context, delivery, provenance):
        self.reader, self.output, self.context = reader, output, context
        self.delivery, self.provenance = delivery, provenance

    def __getattr__(self, name):
        return getattr(self.reader, name)

    def write_json(self, path, value):
        if Path(path) != self.output / 'Result.json':
            return self.reader.write_json(path, value)
        require(isinstance(value, dict) and 'finder_integration' not in value,
                'Session result incompatible with Finder integration.')
        linked = dict(self.provenance, game_pid=value.get('pid'),
                      entry_link='Finder-Entry.json', entrypoint=integration.VERSION)
        linkage = {'schema': 1, 'kind': 'FROST_FINDER_HOST_HANDOFF',
                   'finder_run': self.delivery['entry']['run'],
                   'finder_pid': self.delivery['entry']['finder_pid'], 'host_pid': os.getpid(),
                   'game_pid': value.get('pid'), 'developer_run': self.output.name,
                   'original_entry': 'Finder-Entry.Original.json',
                   'pid_scope': 'Native app main delegates to open; the useful game PID belongs to r2 Popen.'}
        self.reader.write_json(self.output / 'Finder-Entry.json', linkage)
        decorated = dict(value, finder_integration=linked)
        if 'integrity' in value:
            require(isinstance(value['integrity'], dict), 'Incompatible r2 integrity record.')
            decorated['integrity'] = dict(value['integrity'],
                reference_scope='APPENTRY_INSTALLED_CONFIGURATION', bundle_modified_by_installation=True,
                info_original_reference_sha256=self.context.original_baseline['protected'][INFO],
                info_installed_reference_sha256=self.context.effective_baseline['protected'][INFO],
                main_original_reference_sha256=self.context.original_baseline['protected']['Contents/MacOS/Frostpunk'],
                main_installed_reference_sha256=self.context.effective_baseline['protected']['Contents/MacOS/Frostpunk'])
        return self.reader.write_json(path, decorated)


def save_failure(paths, delivery, output, stage, error, consumption_attempted, consumed, delegated):
    record = {'schema': 1, 'kind': 'FROST_FINDER_HOST_FAILURE', 'version': integration.VERSION,
              'created_utc': datetime.now(timezone.utc).isoformat(), 'status': 'BLOCKED',
              'stage': stage, 'error': str(error) or type(error).__name__, 'host_pid': os.getpid(),
              'entry_run': delivery['entry']['run'] if delivery else None,
              'finder_pid': delivery['entry']['finder_pid'] if delivery else None,
              'developer_run': output.name if output is not None else None,
              'delegated_to_r2': delegated, 'game_started': None if delegated else False,
              'pending_consumption_attempted': consumption_attempted, 'pending_consumed': consumed,
              'automatic_retry': False}
    private_directory(paths.runtime)
    if delivery is not None:
        directory = private_directory(delivery['directory'])
        destination = directory / 'HostFailure.json'
        if not os.path.lexists(destination):
            write_private(destination, json_bytes(record))
            return destination

    failures = private_directory(paths.runtime / 'Failures', create=True)
    destination = failures / (str(uuid.uuid4()).upper() + '.json')
    write_private(destination, json_bytes(record))
    return destination


def main(argv=None):
    paths = context = delivery = output = None
    consumption_attempted, consumed, delegated = False, False, False
    stage = 'VERIFY_INSTALLATION'
    try:
        paths = integration.paths_for_game(HERE.parents[2])
        require(paths.module == HERE, 'Run the installed Finder module.')
        require(not (sys.argv[1:] if argv is None else argv), 'This entry point takes no arguments.')
        require(sys.platform == 'darwin' and os.geteuid() != 0,
                'Run Finder on macOS with your usual account, without sudo.')
        context = integration.load_installed(HERE)
        host = integration.load_r2(context)
        session, reader, codec, terminal, original_baseline, install = host.components()
        require(host.act.same_json_value(original_baseline, context.original_baseline),
                'The original r2 baseline differs from the Finder installation.')
        environment = {k: v for k, v in host.act.clean_environment(session).items()
                       if not k.startswith(('DYLD_', 'FF_'))}
        stage = 'ACQUIRE_SESSION_LOCK'
        with host.startup_lock(install, context.framework):
            stage = 'REVALIDATE_INSTALLATION'
            context = integration.load_installed(HERE)
            require(host.act.same_json_value(original_baseline, context.original_baseline),
                    'Original r2 baseline changed before accepting the launch request.')
            stage = 'ACQUIRE_DELIVERY_LOCK'
            with launch_lock(context.runtime):
                stage = 'VERIFY_DELIVERY'
                delivery = read_delivery(context.runtime)
                session.game_closed(environment)
                stage = 'PRESERVE_DELIVERY'
                output = host.new_run(install, reader, context.framework, 'START')
                provenance = preserve_delivery(output, context, delivery)
                recheck_delivery(context.runtime, delivery)

                write_private(output / 'Finder-Admission.json', json_bytes({
                    'schema': 1, 'kind': 'FROST_FINDER_ADMISSION', 'entry_run': delivery['entry']['run'],
                    'developer_run': output.name, 'status': 'COPIED_BEFORE_PENDING_REMOVAL'}))
                stage = 'CONSUME_DELIVERY'
                consumption_attempted, consumed = True, None
                (context.runtime / 'Pending.txt').unlink()
                consumed = True
                require(not os.path.lexists(context.runtime / 'Pending.txt'),
                        'A second Finder request arrived during startup. Request preserved.')
                write_private(output / 'Finder-Consumed.json', json_bytes({
                    'schema': 1, 'kind': 'FROST_FINDER_CONSUMED', 'entry_run': delivery['entry']['run'],
                    'developer_run': output.name, 'pending_consumed': True}))
            stage = 'RECOVER_GAMEPLAY'
            import gameplay_resources
            if gameplay_resources.recover(context.framework):
                universal_log.event(context.framework, 'Gameplay', 'RECOVERED')
            stage = 'RUN_DEVELOPER_R2'
            proxy = ProvenanceReader(reader, output, context, delivery, provenance)
            delegated = True
            mode = integration.read_json(context.runtime / 'StartMode.json', 0o600)
            require(mode.get('schema') == 1 and mode.get('mode') in {'AUTO', 'MANUAL'},
                    'Invalid startup mode. Diagnostics retained.')
            proxy.write_json(output / 'StartMode.json', mode)
            with universal_log.track(context.framework, output, mode['mode'], delivery):
                host.recover_closed_probe(context.framework, session, proxy, install, environment)
                if mode['mode'] == 'AUTO':
                    import auto_start
                    status = auto_start.run_start(host, session, proxy, codec, terminal,
                        context.effective_baseline, install, context.game, output, environment)
                else:
                    status = host.run_start(session, proxy, codec, terminal, context.effective_baseline,
                                            install, context.game, output, environment)
                host.recover_closed_probe(context.framework, session, proxy, install, environment)
                return status
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError, EOFError, KeyboardInterrupt) as error:
        universal_log.event(HERE.parents[1], 'Startup', stage+' · '+str(error), 'ERROR')
        print('FrostFramework AppEntry: ' + (str(error) or type(error).__name__), file=sys.stderr, flush=True)
        if paths is not None:
            try:
                destination = save_failure(paths, delivery, output, stage, error,
                                           consumption_attempted, consumed, delegated)
                print('Diagnostics saved · ' + str(destination), file=sys.stderr, flush=True)
            except (OSError, ValueError, RuntimeError) as failure_error:
                print('Could not save diagnostics · ' + str(failure_error), file=sys.stderr, flush=True)
        return 2


if __name__ == '__main__':
    raise SystemExit(main())
