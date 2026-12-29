#!/usr/bin/env python3
'Automatic game and console startup.'
from datetime import datetime, timezone
from pathlib import Path
import os
import subprocess
import time
import stat
import uuid
import integration
import json
import mods
import presentation
import contextlib
import sys

HERE = Path(__file__).absolute().parent
RETURN_MANIFESTS = {
    '1.0.0': 'd94980a97191c3abc355a12d1c3d8853cc980fb347cf8a0ba2cae4873f92e9ab',
    '0.3.2': '2ff0e4595b72b3ea928856a1c747acffc48e58346847aa1686930afd50708023',
    '0.3.1': '93633bfb612ed5a9ee6e6ec9e8e82adf22343d37d1879fde1315589ffe3a88e7',
    '0.3.0': 'd0d38ec26ac8bab01dbc7fdd3ce56f1790b399166c87572752fa675b5d5580f2',
    '0.2.0': '61466ec4656eea38b70b565594d76d69be4d7c2b4213031291a720c9b94b7c05',
    '0.2.1': 'bfd1aa9e0b5a2a38172a72be1bf958b8c0b2b4e571290da9af8c153a2eef61a6',
}


def build_native(host, reader, output, environment, sdl):
    integration.module_manifest()
    framework = HERE.parents[1]
    integration.verify_r2(framework)
    source = HERE / 'Native/AutoMenu.m'
    native = framework / 'Developer/AutoDevConsole/Native'
    library = output / 'libFrostAutoDevConsole.dylib'
    command = ['/usr/bin/clang', '-arch', 'x86_64', '-dynamiclib', '-fobjc-arc', '-fblocks',
               '-mmacosx-version-min=10.13', '-O2', '-Wall', '-Wextra', '-Werror',
               '-I', str(native), str(source), str(sdl), '-framework', 'Cocoa', '-framework', 'QuartzCore', '-o', str(library)]
    inputs = {
        'mod_loader_sha256': reader.sha((HERE / 'Native/ModLoader.m').read_bytes()),
        'scenario_group_selector_sha256': reader.sha((HERE / 'Native/ScenarioGroupSelector.h').read_bytes()),
    }
    if (output/'Behaviors.json').exists():
        inputs['behaviors_sha256'] = reader.sha((HERE / 'Native/Behaviors.a').read_bytes())
        command.extend(['-DFF_BEHAVIORS_ENABLED',str(HERE/'Native/Behaviors.a')])
    records = []
    for label, args in [('Compile', command),
                       ('Codesign', ['/usr/bin/codesign', '--sign', '-', str(library)]),
                       ('Verify-signature', ['/usr/bin/codesign', '--verify', '--strict', str(library)])]:
        record, _ = reader.run_tool(args, output, label)
        records.append(record)
        if record['status'] != 'OK' or record['truncated']:
            reader.write_json(output / 'Build.json', {'status': 'FAILED', 'commands': records, **inputs})
            raise ValueError('Automatic setup stopped · ' + label + '.stderr.txt')
    record, _ = reader.read_file(library)
    reader.write_json(output / 'Build.json', {'status': 'BUILT', 'commands': records, **inputs,
        'dylib': record, 'source_sha256': reader.sha(source.read_bytes()),
        'gate_sha256': reader.sha((HERE / 'Native/MenuGate.h').read_bytes()),
        'interface_sha256': reader.sha((HERE / 'Native/Interface.m').read_bytes()),
        'scene_sha256': reader.sha((HERE / 'Native/SceneGate.h').read_bytes()),
        'appentry_version': integration.VERSION,
        'r2_native_sha256': reader.sha((native / 'AutoDevConsole.m').read_bytes()),
        'linked_sdl_path': str(sdl), 'startup_revision': 'FrostFramework-AutoMenu-r2-hidden'})
    return library


def read_auto_menu(host, reader, output, pid, opening):
    _, record = host.act.read_private_json(reader, output / 'AutoMenu.json')
    host.act.native_identity(record, output.name, pid, 'FROST_AUTO_MENU')
    host.act.require(record.get('status') == 'READY' and record.get('main_thread') is True and
                     record.get('user_confirmed') is False and record.get('main_panel_open_and_top') is True and
                     type(record.get('stable_samples')) is int and record['stable_samples'] >= 2 and
                     type(record.get('panel_id')) is int and record['panel_id'] == 0x58 and
                     record.get('executable_uuid') == host.act.GAME_UUID and
                     record.get('vmaddr_slide') == opening['native']['identity']['vmaddr_slide'] and
                     host.act.same_json_value(record, opening['native'].get('auto_menu')),
                     'Launch record does not confirm automatic menu detection for this session.')
    return record


def wait_ready(host, reader, output, process, sdl, timeout=195):
    act = host.act
    deadline = time.monotonic() + timeout
    while True:
        path = output / 'Ready.json'
        if os.path.lexists(path):
            info = path.lstat()
            act.require(stat.S_ISREG(info.st_mode), 'Ready.json is a symbolic link.')
            if info.st_nlink == 1:
                metadata, native = act.read_private_json(reader, path)
                act.native_identity(native, output.name, process.pid, 'FROST_FRAMEWORK_NATIVE_READY')
                bootstrap = act.read_bootstrap(reader, output / 'Bootstrap.json', output.name, process.pid, sdl)
                act.require(native.get('status') == 'READY' and native.get('main_thread') is True and
                            native.get('toggle_called') is False and type(native.get('console_active')) is bool and
                            native.get('profile') == 'DEVELOPER' and bootstrap['status'] == 'READY' and
                            act.same_json_value(native.get('bootstrap'), bootstrap['native']) and
                            native.get('identity', {}).get('vmaddr_slide') ==
                                bootstrap['native']['identity']['vmaddr_slide'], 'Could not verify readiness.')
                result = dict(file=metadata, native=native, bootstrap=bootstrap, status='READY')
                read_auto_menu(host, reader, output, process.pid, result)
                return result
        if (output / 'Open.json').exists():
            _, failure = act.read_private_json(reader, output / 'Open.json')
            raise RuntimeError('Initialization blocked · ' + str(failure.get('reason')))
        act.require(process.poll() is None, 'Game closed before Ready.')
        act.require(time.monotonic() < deadline, 'Ready timed out. Launch will not be retried.')
        time.sleep(.2)


def publish_framework_ready(reader, output):
    'Publish the AppEntry signal for this session only.'
    run = output.name
    integration.require(str(uuid.UUID(run)).upper() == run, 'Invalid interface UUID.')
    directory = output.lstat()
    integration.require(output.resolve() == output and stat.S_ISDIR(directory.st_mode)
                        and directory.st_uid == os.geteuid() and stat.S_IMODE(directory.st_mode) == 0o700,
                        'Interface directory must be private.')
    target = output / 'FrameworkReady.trigger'
    prepared = output / 'FrameworkReady.trigger.preparing'
    reader.write_bytes(prepared, (run + '\n').encode('ascii'))

    try:
        os.link(prepared, target, follow_symlinks=False)
    finally:
        prepared.unlink()


def start_interface(host, reader, output, process, connection):
    'Keep FrostShell running if the optional interface fails.'
    if process.poll() is not None:
        return {'status': 'BLOCKED', 'reason': 'GAME_CLOSED_BEFORE_INTERFACE'}
    if (connection.get('verified') is not True or connection.get('status') != 'ACK_AND_EXACT_OUTPUT'
            or connection.get('identity', {}).get('pid') != process.pid):
        return {'status': 'BLOCKED', 'reason': 'CONNECTION_NOT_VERIFIED'}
    try:
        publish_framework_ready(reader, output)
    except (OSError, RuntimeError, ValueError) as error:
        return {'status': 'BLOCKED', 'reason': 'READY_SIGNAL_FAILED', 'detail': str(error)}
    deadline = time.monotonic() + 15
    while time.monotonic() < deadline and process.poll() is None:
        path = output / 'FrameworkUI.json'
        try:
            if os.path.lexists(path) and path.lstat().st_nlink != 2:
                _, record = host.act.read_private_json(reader, path)
                host.act.native_identity(record, output.name, process.pid, 'FROST_FRAMEWORK_UI')
                host.act.require(record.get('status') == 'BLOCKED' or (
                    record.get('status') == 'ATTACHED' and record.get('core_connection_acknowledged') is True
                    and type(record.get('input_hook_installed')) is bool and isinstance(record.get('mods'), list)
                    and all(isinstance(m, dict) and isinstance(m.get('id'), str) and
                            m.get('status') in ('LOADED', 'LIMITED', 'BLOCKED') and isinstance(m.get('reason'), str)
                            for m in record['mods'])
                    and type(record.get('window_number')) is int),
                    'Incomplete interface response.')
                return record
        except (OSError, ValueError, RuntimeError) as error:
            return {'status': 'BLOCKED', 'reason': 'INTERFACE_RECEIPT_INVALID', 'detail': str(error)}
        time.sleep(.2)
    return {'status': 'UNCONFIRMED', 'reason': 'INTERFACE_RECEIPT_TIMEOUT'}


def compile_resources(framework, output, plan, packages, menus, layer):
    """El editor necesita decidir sobre FFME antes de incorporar las entradas nativas."""
    import frostupdates, gameplay_resources
    is_editor = any(m['id'] == 'FrostMapEditor' for m in plan['load'])
    compiled = gameplay_resources.compile_content(
        framework, packages, base_updates=None if is_editor else layer,
        native_menus=() if is_editor else menus)
    if not is_editor:
        return frostupdates.compose(layer, compiled), None

    import editor_resources, menu_resources, session_composer
    compiled, editor = editor_resources.prepare(
        framework, output, plan, menus, layer, compiled, RETURN_MANIFESTS['1.0.0'])
    try:
        payload, info = compiled

        bus = getattr(info, 'composer', None)
        if bus is None:
            bus = session_composer.SessionComposer(payload)
            info = gameplay_resources.CompilationReport(bus, **info)
        integration.require(bus.payload is payload, 'UPDATE_COMPOSER_PAYLOAD')
        menu_resources.compose(framework, menus, bus)
        return (payload, info), editor
    except BaseException:
        if editor is not None:
            editor.close()
        raise


def retire_interrupted_probe(framework, output, host, session, reader, install, environment):



    require = integration.require
    flag = framework / 'Bridge/pending.flag'
    if not os.path.lexists(flag):
        return False
    session.require_developer_output(output, framework)
    with session.bridge_guard(framework):
        session.game_closed(environment)
        host.verify_backend(framework, install)
        for name in ('Console/active.json', 'L3b/active.json', 'L3b/TrialState.json'):
            require(not os.path.lexists(framework / 'Runtime' / name), 'Native session retained.')
        result = integration.read_json(output / 'Result.json', 0o600)
        probe = integration.read_json(output / 'Connection.json', 0o600)
        require(result['run'] == output.name and result['status'] == 'BLOCKED'
                and result['game_started'] is True and result['evidence_scope'] == 'POST_EXIT'
                and result['process_still_running'] is False and result['game_exit_code'] == 0
                and 'connection' not in result and 'shell_exit_code' not in result
                and all(result['integrity'][key] is True for key in
                        ('game_files_match_reference', 'framework_sources_unchanged', 'config_unchanged')),
                'Incomplete game exit.')
        sid, rid = integration.read_verified(flag, 0o600, 128)[0].decode('ascii').split()
        token = 'FROST DEVELOPER ' + output.name[:8]
        require(all(str(uuid.UUID(v)).upper() == v for v in (sid, rid))
                and result['pid'] == probe['identity']['pid'] and result['bridge'] == probe['identity']
                and result['bridge']['session'] == sid and probe['attempts'] == 1
                and probe['automatic_retries'] is False and probe['status'] == 'UNVERIFIED'
                and probe['verified'] is False and probe['returncode'] == 2
                and probe['code'] == 'print("' + token + '")' and probe['expected_output'] == token,
                'Not an interrupted startup probe.')
        receipt = (f'[frostcmd] Request: {rid}\n'
                   '[frostcmd] ERROR: Expected exactly one Frostpunk process\n')
        require(integration.read_verified(output / 'Connection.stdout.txt', 0o600, 1024)[0]
                == receipt.encode('ascii'), 'Unexpected startup receipt.')
        log = result['console_output']
        assessment = log['assessment']
        require(assessment['status'] == 'FRESH_NO_EXACT_OUTPUT' and assessment['fresh'] is True
                and assessment['expected_output'] == token and assessment['exact_output_line_count'] == 0,
                'Ambiguous probe output.')
        lines = host.archived_probe_lines(output / 'ConsoleOutput.After.html', reader,
                                          log['after']['file']['sha256'], token)
        require(lines == ['[FFBRIDGE] VERSION 0.1.4-l3b.1', f'[FFBRIDGE] READY {sid}'],
                'Unexpected Bridge activity.')
        client = host.bridge_client(framework)
        original = host.probe_mailbox(framework, reader, client, sid, rid, token)
        require(integration.read_json(output / 'Mailbox.Blocked.json', 0o600) == probe['mailbox'],
                'Mailbox report changed.')
        for name, snapshot in original.items():
            saved = integration.read_verified(output / ('Mailbox.Blocked.' + name), 0o600, 1024)[1]
            require(saved['sha256'] == snapshot['sha256']
                    and probe['mailbox']['files'][name]['snapshot'] == snapshot, 'Probe backup mismatch.')


        target = output / 'Mailbox.Unconfirmed.pending.flag'
        session.game_closed(environment)
        require(not os.path.lexists(target) and
                host.probe_mailbox(framework, reader, client, sid, rid, token) == original,
                'Mailbox changed before retirement.')
        flag.rename(target)
        return True


def run_start(host, session, reader, codec, terminal, baseline, install, game, output, environment):
    act = host.act
    state = {'schema': 1, 'kind': 'FROSTFRAMEWORK_DEVELOPER_SESSION', 'version': act.VERSION,
             'profile': 'DEVELOPER', 'run': output.name, 'status': 'PREPARING', 'game_started': False,
             'started_utc': datetime.now(timezone.utc).isoformat(), 'errors': [],
             'game_writes_by_controller': False, 'framework_source_writes_by_controller': False,
             'config_writes_by_controller': False, 'external_panel_created': False,
             'terminal_close_policy': 'OWN_SESSION_PROFILE_CLOSE_ON_CLEAN_EXIT',
             'terminal_window_closed': None,
             'native_observer_finished': False, 'console_output': {'source': str(act.console_output_path())}}
    language = state['language'] = presentation.system_language()

    if sys.stdout.isatty():
        print('\033[2J\033[H', end='')
    print('Starting Frostpunk…', flush=True)
    process, context, log, before_html_summary = None, None, None, None
    editor = None
    try:
        with presentation.diagnostics(state):
            context = session.preflight(reader, codec, baseline, game, output, environment,
                                        allow_developer_output=True)
        app, framework, config, executable, sdl, before = context


        with session.bridge_guard(framework):
            host.verify_backend(framework, install)
            session.verify_inactive_framework(framework)
            with presentation.diagnostics(state):
                state['mailbox_preparation'] = host.prepare_mailbox(
                    framework, session, reader, install, output, environment)
            import frostupdates, universal_log
            try:
                layer = frostupdates.load(framework)
            except (OSError, ValueError, RuntimeError) as error:
                universal_log.event(framework, 'Updates', 'BLOCKED '+str(error)[:180], 'ERROR')
                raise
            state['updates'] = layer[2]
            for update in layer[2]:
                universal_log.append(framework, 'Updates', 'VERIFIED '+json.dumps(update), output.name)
            menus = []
            packages = []
            plan = mods.prepare(framework, output, reader, act.GAME_UUID, menus, packages)
            state['mods'] = plan
            behaviors = mods.behavior_plan(packages)
            if behaviors:
                reader.write_bytes(output/'Behaviors.json', behaviors)
            library = build_native(host, reader, output, environment, sdl)
            for item in plan['skipped']:
                print('Skipped mod', item['id'], item['reason'], flush=True)
            session.game_closed(environment)
            session.verify_inactive_framework(framework)
            import gameplay_resources, universal_log
            scenario_groups_bytes = None
            try:
                compiled, editor = compile_resources(framework, output, plan, packages, menus, layer)
                del layer
                state['menu_resources'] = 'COMPOSED' if menus else 'NONE'
                state['gameplay'] = gameplay_resources.prepare(framework, state['menu_resources'], compiled=compiled)
                if state['gameplay'] and 'scenarioGroups' in state['gameplay']:
                    scenario_groups_bytes = json.dumps(
                        state['gameplay']['scenarioGroups'],
                        ensure_ascii=False,
                        allow_nan=False,
                        separators=(',', ':'),
                    ).encode('utf-8')
                    reader.write_bytes(output / 'ScenarioGroups.json', scenario_groups_bytes)
                if state['updates']:
                    universal_log.append(framework, 'Updates', 'PREPARED '+json.dumps(
                        dict(active=state['updates'],priority=compiled[1]['updatePriority'])), output.name)
                del compiled
            except (OSError, RuntimeError, ValueError) as error:
                universal_log.event(framework, 'Gameplay', 'BLOCKED '+str(error)[:150], 'ERROR')
                raise
            if state['gameplay']:
                for scene, info in state['gameplay'].get('maps',{}).items():
                    universal_log.append(framework, 'Maps', 'PREPARED '+scene+' '+json.dumps(info), output.name)
                universal_log.append(framework, 'Gameplay', 'PREPARED '+json.dumps(state['gameplay']), output.name)
            else:
                universal_log.append(framework, 'Gameplay', 'NO_ACTIVE_PLAN', output.name)
            prior, before_html_summary = act.capture_console_output(
                reader, output, 'Before', act.console_output_path())
            state['console_output']['before'] = prior
        state['bridge_preparation_lock_released'] = True
        env = dict(environment, FF_UNIFIED_LOG='1', FF_UI_LANGUAGE=language, LC_ALL='C', LANG='C', DYLD_INSERT_LIBRARIES=str(library),
                   FF_ORIGINAL_CONSOLE_RUN=output.name, FF_ORIGINAL_CONSOLE_DIRECTORY=str(output),
                   FF_ORIGINAL_CONSOLE_EXECUTABLE=str(executable), FF_AUTO_DEVCONSOLE_SDL=str(sdl),
                   FF_AUTO_DEVCONSOLE_PROFILE='DEVELOPER',
                   FF_CITY_MODS=json.dumps(dict(run=output.name, load=plan['load'])))

        env.pop('FF_BEHAVIORS',None)
        if behaviors:
            env['FF_BEHAVIORS']=integration.sha(behaviors)
        env.pop('FF_SCENARIO_GROUPS',None)
        if scenario_groups_bytes is not None:
            env['FF_SCENARIO_GROUPS']=integration.sha(scenario_groups_bytes)
        env.pop('FF_162_RETURN',None)
        if any(u['id']=='frost162' and u['version'] in RETURN_MANIFESTS and
               u['sha256']==RETURN_MANIFESTS[u['version']]
               for u in state['updates']):
            env['FF_162_RETURN']=output.name
        log = (output / 'Game-output.log').open('xb')
        (output / 'Game-output.log').chmod(0o600)
        state['process_launch_local'] = datetime.now().astimezone().isoformat()
        process = subprocess.Popen([str(executable)], cwd=str(game), env=env,
                                   stdout=log, stderr=subprocess.STDOUT, start_new_session=True)
        state.update(game_started=True, pid=process.pid, status='WAITING_FOR_MENU')
        state.update(menu_confirmed_by_user=False, menu_confirmation='AUTOMATIC_NATIVE_GATE',
                     startup_revision='FrostFramework-AutoMenu-r2-hidden', status='WAITING_FOR_AUTOMATIC_MENU')
        opening = wait_ready(host, reader, output, process, sdl)
        state['readiness'] = opening
        act.require(opening['status'] == 'READY', 'Native backend is not ready.')
        act.require(opening['native'].get('profile') == 'DEVELOPER' and
                    opening['bootstrap']['native'].get('profile') == 'DEVELOPER',
                    'Loaded module does not match the development profile.')
        state['auto_menu'] = read_auto_menu(host, reader, output, process.pid, opening)
        state.update(native_observer_finished=True, status='NATIVE_READY')


        with host.client_environment(environment):
            client, identity = host.bridge_ready(framework, process.pid)
            state['bridge'] = identity
            with presentation.diagnostics(state):
                state['connection'] = host.connection_probe(framework, reader, output, environment, client, identity)
        state['status'] = 'SHELL_CONNECTED'
        ui = start_interface(host, reader, output, process, state['connection'])
        state['interface'] = ui
        connected = ['FrostShell connected']
        if ui['status'] != 'ATTACHED':
            print('Interface unavailable', ui.get('reason', 'UNKNOWN'), flush=True)
        else:
            for mod in ui['mods']:
                if mod['status'] == 'LOADED':
                    connected.append(mod['id'])
                else:
                    print(mod['id'], 'unavailable', mod['reason'], flush=True)
        print(' · '.join(connected), flush=True)
        with contextlib.redirect_stdout(presentation.ShellOutput(language)):
            state['shell_exit_code'] = host.existing_shell(framework, terminal,
                lambda: process.poll() is not None, environment)
        act.wait_for_normal_exit(process)
        state['status'] = ('SESSION_COMPLETE' if state['shell_exit_code'] == 0 else 'SHELL_REVIEW_REQUIRED')
    except terminal.SessionEnded:
        state['status'] = 'GAME_CLOSED_BEFORE_READY'
        state['errors'].append('Game closed before setup completed.')
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError, EOFError, KeyboardInterrupt) as error:
        state['status'] = 'INTERRUPTED' if isinstance(error, KeyboardInterrupt) else 'BLOCKED'
        state['errors'].append(str(error) or type(error).__name__)
        if process is not None and process.poll() is None:
            if not state['native_observer_finished']:
                try:
                    act.publish_trigger(reader, output / 'Abort.trigger', output.name)
                    state['abort_requested'] = True
                except (OSError, ValueError) as abort_error:
                    state['errors'].append('Abort signal · ' + str(abort_error))
            print('Close Frostpunk to finish the report.', flush=True)
            try:
                act.wait_for_normal_exit(process)
            except KeyboardInterrupt:
                state['errors'].append('Second interruption. Preserving pre-exit evidence.')
    finally:
        state['session_outcome_before_integrity'] = state['status']
        running = bool(process is not None and process.poll() is None)
        state.update(process_still_running=running,
                     game_exit_code=process.returncode if process is not None else None,
                     evidence_scope='PRE_EXIT' if running else 'POST_EXIT' if process is not None else 'PRE_LAUNCH')
        if log is not None:
            log.close()
        if editor is not None:
            try:
                editor.close()
            except (OSError, RuntimeError) as error:
                state['status'] = 'EDITOR_REVIEW_REQUIRED'
                state['errors'].append(str(error))
        if state.get('gameplay') and not running:
            try:
                integration.require(gameplay_resources.recover(framework), 'GAMEPLAY_JOURNAL_MISSING')
                if state.get('updates'):
                    universal_log.append(framework, 'Updates', 'REMOVED', output.name)
                if state['gameplay'].get('maps'):
                    universal_log.append(framework, 'Maps', 'REMOVED', output.name)
                universal_log.append(framework, 'Gameplay', 'REMOVED', output.name)
            except (OSError, RuntimeError, ValueError) as error:
                state['status'] = 'GAMEPLAY_RECOVERY_REQUIRED'
                state['errors'].append(str(error))
                universal_log.event(framework, 'Gameplay', 'RECOVERY_REQUIRED '+str(error)[:150], 'ERROR')
        host.finish_output(reader, output, state, before_html_summary)
        if context is not None and not running:
            try:
                app, framework, config, _, _, before = context
                with presentation.diagnostics(state):
                    state['integrity'] = session.finish_checks(reader, codec, baseline, app, framework,
                                                              config, output, before)
                checks = state['integrity']
                if not checks['game_files_match_reference'] or not checks['framework_sources_unchanged']:
                    state['status'] = 'INTEGRITY_REVIEW_REQUIRED'
                elif checks['config_unchanged'] is not True:
                    state['status'] = 'CONFIG_REVIEW_REQUIRED'
            except (OSError, ValueError) as error:
                state['status'] = 'INTEGRITY_REVIEW_REQUIRED'
                state['errors'].append('Final integrity check · ' + str(error))
        if process is not None and not running and process.returncode != 0:
            state['status'] = 'GAME_EXIT_REVIEW_REQUIRED'
        reader.write_json(output / 'Result.json', state)
        if (state['status'] == 'BLOCKED' and state['evidence_scope'] == 'POST_EXIT'
                and 'bridge' in state and 'connection' not in state and context is not None):
            try:
                if retire_interrupted_probe(framework, output, host, session, reader, install, environment):
                    universal_log.append(framework, 'Bridge',
                                         'Startup probe archived without confirmation or replay', output.name)
            except (OSError, ValueError, RuntimeError, TypeError, KeyError, subprocess.SubprocessError) as error:
                universal_log.event(framework, 'Bridge', 'Probe review required · ' + str(error), 'WARN')
        archive = host.finish_log(reader, output)
        if state['status'] != 'SESSION_COMPLETE':
            print('Review session', state['status'], flush=True)
            for error in state['errors']:
                print(error, flush=True)
            print('Log', archive, flush=True)
    return 0 if state['status'] == 'SESSION_COMPLETE' else 2

