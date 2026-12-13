#!/usr/bin/env python3
'Experimental FFMSG/1 transport independent of ConsoleOutput.html.\n'
from collections import namedtuple
from contextlib import contextmanager
from pathlib import Path
import fcntl
import json
import os
import re
import stat
import subprocess
import time
import unicodedata
import uuid

FRAME_PREFIX = b"FROSTLOGGER_FRAME_V1: "
MAX_PAYLOAD = 4096
MAX_HEADER = 1024
MAX_BODY = 3072
MAX_FILE = 16 * 1024 * 1024
MAX_LINE = len(FRAME_PREFIX) + 4 + 1 + 2 * MAX_PAYLOAD + 1
MAX_COUNTER = (1 << 53) - 1
TIMEOUT = 20
IMAGE_SHA256 = "e3c9d56e44c9452cc42f6d5a93600eeec230ec9de3dd6dd17ea514ab10a86c95"
BRIDGE_VERSION = "0.1.4-l3b.1"
DECLARED_LIMITS = {
    "frame_max": "4096", "body_max": "3072", "startup_records_max": "64",
    "startup_bytes_max": "65536", "output_bytes_max": "65536",
    "output_records_max": "256", "nonessential_physical_bytes_max": "524288",
    "file_bytes_max": "16777216", "control_reserve_bytes": "65536",
    "client_timeout_ms": "20000",
}
GUID = r"[A-F0-9]{8}(?:-[A-F0-9]{4}){3}-[A-F0-9]{12}"
HEX256 = r"[0-9a-f]{64}"
NONCE = r"[A-F0-9]{32}"
PHASES = {"BOOT", "ATTACH", "VALIDATION", "COMPILE", "EXECUTE", "STOP", "POLL", "TRANSPORT", "OUTPUT"}
DIAGNOSTICS = {
    "ALREADY_ACTIVE", "ONTICK_UNAVAILABLE", "LOADSTRING_UNAVAILABLE",
    "INVALID_SESSION", "SESSION_REUSED", "HOOK_INSTALL_FAILED", "INIT_ERROR",
    "REQUEST_LOAD_ERROR", "INVALID_ENVELOPE", "POLL_ERROR", "OWNERSHIP_LOST",
    "RESTORE_FAILED", "TRANSPORT_FAILED", "CLEANUP_FAILED", "OUTPUT_SCOPE_CHANGED", "LOG",
}
CONTROLS = {
    "REGISTERED": ("DIAGNOSTIC", "pid process_start image_sha256 build_id core_version logger_version bridge_version profile frame_max body_max startup_records_max startup_bytes_max output_bytes_max output_records_max nonessential_physical_bytes_max file_bytes_max control_reserve_bytes client_timeout_ms".split()),
    "ATTACHED": ("PROTOCOL", "pid process_start build_id core_ready bridge_active hook_owned startup_coverage output_scope".split()),
    "HELLO_RESULT": ("PROTOCOL", "nonce pid process_start build_id core_ready bridge_active hook_owned startup_coverage output_scope".split()),
    "VERSION": ("PROTOCOL", "core_version logger_version bridge_version schema build_id".split()),
    "READY": ("PROTOCOL", "bridge_version hook_owned".split()),
    "BEGIN": ("PROTOCOL", ["action"]),
    "STOPPED": ("PROTOCOL", ["cause", "restored"]),
    "STARTUP_GAP": ("DIAGNOSTIC", ["lost_records", "lost_bytes"]),
    "OUTPUT_TRUNCATED": ("DIAGNOSTIC", "admitted_bytes omitted_bytes emitted_records omitted_records diagnostic_omitted_records counts_saturated limit_bytes record_limit physical_limit_bytes".split()),
}
INTEGER_FIELDS = {
    "pid", "frame_max", "body_max", "startup_records_max", "startup_bytes_max",
    "output_bytes_max", "output_records_max", "nonessential_physical_bytes_max",
    "file_bytes_max", "control_reserve_bytes", "client_timeout_ms", "lost_records",
    "lost_bytes", "admitted_bytes", "omitted_bytes", "emitted_records",
    "omitted_records", "diagnostic_omitted_records", "limit_bytes", "record_limit",
    "physical_limit_bytes",
}
BOOL_FIELDS = {"core_ready", "bridge_active", "hook_owned", "restored", "counts_saturated"}
Record = namedtuple("Record", "run seq channel event session request origin phase text_state body original_bytes fields")


class TransportError(RuntimeError):
    pass


def require(condition, message):
    if not condition:
        raise TransportError(message)


def guid(value, absent=False):
    if absent and value == "-":
        return value
    require(isinstance(value, str) and re.fullmatch(GUID, value) is not None, "Invalid canonical GUID")
    require(str(uuid.UUID(value)).upper() == value, "Invalid GUID")
    return value


def integer(value, positive=False):
    require(isinstance(value, str) and re.fullmatch(r"0|[1-9][0-9]*", value) is not None, "Invalid integer")
    require(len(value) <= 16, "Counter exceeds representation")
    result = int(value)
    require(result <= MAX_COUNTER and (not positive or result > 0), "Counter out of range")
    return result


def _control_body(body, keys):
    if not keys:
        require(body == b"", "Unexpected control body")
        return {}
    try:
        rows = [line.split("\t") for line in body.decode("ascii").split("\n")]
    except UnicodeError as error:
        raise TransportError("Non-ASCII control body") from error
    require(len(rows) == len(keys), "Control field count mismatch")
    fields = {}
    for key, row in zip(keys, rows):
        require(len(row) == 2 and row[0] == key, "Control fields not canonical")
        value = row[1]
        require(value and all(32 <= ord(ch) < 127 for ch in value), "Invalid control value")
        if key in INTEGER_FIELDS:
            if not (key == "lost_bytes" and value == "-"):
                integer(value, positive=(key == "pid"))
        elif key in BOOL_FIELDS:
            require(value in {"0", "1"}, "Invalid boolean")
        elif key in {"image_sha256", "build_id"}:
            require(re.fullmatch(HEX256, value) is not None, "Invalid fingerprint")
        elif key == "nonce":
            require(re.fullmatch(NONCE, value) is not None, "Invalid hello nonce")
        elif key.endswith("_version"):
            require(re.fullmatch(r"[A-Za-z0-9._+\-]{1,64}", value) is not None, "Invalid version token")
        elif key == "process_start":
            require(re.fullmatch(r"[A-Z][a-z]{2} [A-Z][a-z]{2} +[0-9]{1,2} [0-9]{2}:[0-9]{2}:[0-9]{2} [0-9]{4}", value) is not None, "Invalid process start identity")
        elif key == "startup_coverage":
            require(value in {"COMPLETE", "PARTIAL", "NOT_CAPTURED"}, "Invalid startup coverage")
        elif key == "output_scope":
            require(value == "COMMAND_ENV", "Unsupported output scope")
        elif key == "profile":
            require(value == "NATIVE", "Unsupported transport profile")
        elif key == "schema":
            require(value == "FFMSG/1", "Unsupported logical schema")
        elif key == "action":
            require(value in {"code", "stop", "hello"}, "Unknown request action")
        elif key == "cause":
            require(value in {"request", "poll"}, "Unknown stop cause")
        fields[key] = value
    return fields


def decode_payload(payload):
    require(isinstance(payload, bytes) and 1 <= len(payload) <= MAX_PAYLOAD, "Payload length out of range")
    header, separator, body = payload.partition(b"\n")
    require(separator and len(header) + 1 <= MAX_HEADER, "Missing or oversized logical header")
    try:
        fields = header.decode("ascii").split("\t")
    except UnicodeError as error:
        raise TransportError("Non-ASCII logical header") from error
    require(len(fields) == 12 and fields[0] == "FFMSG/1", "Unsupported logical envelope")
    require(all(x and all(32 <= ord(c) < 127 for c in x) for x in fields), "Invalid header value")
    _, run, seq, channel, event, session, request, origin, phase, text_state, stored, original = fields
    guid(run); guid(session, True); guid(request, True)
    seq = integer(seq, True)
    require(channel in {"PROTOCOL", "OUTPUT", "DIAGNOSTIC"}, "Unknown channel")
    require(phase in PHASES, "Unknown phase")
    if origin != "LIVE":
        require(origin.startswith("STARTUP:"), "Unknown capture origin")
        integer(origin[8:], True)
    require(integer(stored) == len(body) and len(body) <= MAX_BODY, "Body length mismatch")
    require(text_state in {"COMPLETE", "TRUNCATED", "UNAVAILABLE"}, "Unknown text state")
    if text_state == "UNAVAILABLE":
        require(body == b"" and original == "-", "Invalid unavailable body")
        original_size = None
    else:
        original_size = integer(original)
        require(original_size == len(body) if text_state == "COMPLETE" else original_size > len(body), "Invalid text length state")

    control_keys = None
    if event == "ACK":
        require(channel == "PROTOCOL" and phase in {"EXECUTE", "ATTACH", "STOP"}, "Invalid ACK")
        control_keys = ["restored"] if phase == "STOP" else []
    elif event in CONTROLS:
        wanted_channel, control_keys = CONTROLS[event]
        require(channel == wanted_channel, "Event/channel mismatch")
    elif event == "ERROR":
        require(channel == "PROTOCOL" and phase in {"VALIDATION", "COMPILE", "EXECUTE", "ATTACH", "STOP"}, "Invalid ERROR")
    elif event == "PRINT":
        require(channel == "OUTPUT" and phase == "OUTPUT", "Invalid PRINT")
    else:
        require(channel == "DIAGNOSTIC" and event in DIAGNOSTICS, "Unknown event")

    data = {}
    if control_keys is not None:
        require(text_state == "COMPLETE", "Incomplete structured control")
        data = _control_body(body, control_keys)
    if event in {"BEGIN", "ACK", "ERROR", "HELLO_RESULT", "PRINT", "OUTPUT_TRUNCATED"}:
        require(session != "-" and request != "-" and origin == "LIVE", "Request event lacks live identity")
    if event in {"REGISTERED", "ATTACHED", "VERSION", "READY", "STARTUP_GAP"}:
        require(request == "-", "Unexpected request on lifecycle event")
    if event == "REGISTERED":
        require(phase == "ATTACH" and origin == "LIVE" and session == "-", "Invalid registration context")
        require(all(data[key] == value for key, value in DECLARED_LIMITS.items()), "Unsupported candidate limits")
        require(data["core_version"] == "0.1.0" and data["bridge_version"] in {"-", BRIDGE_VERSION}, "Unsupported framework version")
    if event in {"ATTACHED", "HELLO_RESULT"}:
        require(phase == "ATTACH" and origin == "LIVE" and session != "-", "Invalid attachment context")
        if event == "ATTACHED":
            require(all(data[x] == "1" for x in ("core_ready", "bridge_active", "hook_owned")), "Attachment does not report a live Bridge")
    if event in {"VERSION", "READY", "STARTUP_GAP"}:
        require(phase == "BOOT", "Invalid startup phase")
    if event == "READY":
        require(session != "-" and data["hook_owned"] == "1" and data["bridge_version"] == BRIDGE_VERSION, "Invalid READY")
    if event == "BEGIN":
        require(phase == {"code": "VALIDATION", "stop": "STOP", "hello": "ATTACH"}[data["action"]], "BEGIN phase/action mismatch")
    if event == "ACK" and phase == "STOP":
        require(data["restored"] == "1", "STOP ACK did not confirm restoration")
    if event == "STOPPED":
        require(session != "-" and origin == "LIVE" and data["restored"] == "1", "Invalid STOPPED")
        require((data["cause"] == "request" and request != "-" and phase == "STOP") or
                (data["cause"] == "poll" and request == "-" and phase == "POLL"), "Stop cause/identity mismatch")
    if event == "OUTPUT_TRUNCATED":
        require(phase == "OUTPUT", "Invalid output summary phase")
    return Record(run, seq, channel, event, session, request, origin, phase, text_state, body, original_size, data)


class FrameDecoder:
    'Incremental decoder that preserves the accepted prefix on failure.'
    def __init__(self, run=None):
        self.run = guid(run) if run is not None else None
        self.next_seq = 1
        self.records = []
        self.partial = b""
        self.error = None
        self.registered = None
        self.startup_ordinal = 0
        self.startup_closed = False
        self.total_bytes = 0
        self.bridge_session = None
        self.attached = False
        self.requests = {}
        self.active_request = None

    def _order(self, record):
        if record.session != "-":
            if self.bridge_session is None:
                self.bridge_session = record.session
            require(record.session == self.bridge_session, "Bridge session changed")
        if record.event == "ATTACHED":
            require(not self.attached, "Duplicate ATTACHED")
            self.attached = True
        if record.request == "-":
            return
        key = (record.session, record.request)
        event = record.event
        state = self.requests.get(key)
        if event == "BEGIN":
            require(self.attached, "Request admitted before attachment")
            require(state is None and self.active_request is None, "Duplicate or overlapping BEGIN")
            self.requests[key] = {"action": record.fields["action"], "terminal": None,
                                  "hello": None, "summary": False, "stopped": False}
            self.active_request = key
            return
        if event not in {"PRINT", "OUTPUT_TRUNCATED", "HELLO_RESULT", "ACK", "ERROR", "STOPPED"}:
            return
        require(state is not None, "Request event without BEGIN")
        action = state["action"]
        if event == "STOPPED":
            require(action == "stop" and state["terminal"] == "ACK" and not state["stopped"], "STOPPED without matching stop ACK")
            state["stopped"] = True
            self.active_request = None
            return
        require(state["terminal"] is None, "Event after request terminal")
        if event in {"PRINT", "OUTPUT_TRUNCATED"}:
            require(action == "code" and not state["summary"], "Output after summary or outside code")
            if event == "OUTPUT_TRUNCATED":
                state["summary"] = True
        elif event == "HELLO_RESULT":
            require(action == "hello" and state["hello"] is None, "Unexpected or duplicate HELLO_RESULT")
            state["hello"] = record
        elif event in {"ACK", "ERROR"}:
            phases = {"code": {"VALIDATION", "COMPILE", "EXECUTE"}, "hello": {"ATTACH"}, "stop": {"STOP"}}
            require(record.phase in phases[action], "Terminal phase/action mismatch")
            if event == "ACK" and action == "hello":
                require(state["hello"] is not None and all(state["hello"].fields[x] == "1" for x in
                        ("core_ready", "bridge_active", "hook_owned")), "Incomplete or negative hello ACK")
            if event == "ACK" and action == "code":
                require(record.phase == "EXECUTE", "Code ACK outside EXECUTE")
            state["terminal"] = event
            if action != "stop" or event == "ERROR":
                self.active_request = None

    def feed(self, chunk):
        if self.error is not None:
            return []
        accepted = []
        try:
            require(isinstance(chunk, bytes), "Expected bytes from transport")
            self.total_bytes += len(chunk)
            require(self.total_bytes <= MAX_FILE, "Native file limit exceeded")

            data = self.partial + chunk
            while b"\n" in data:
                physical, _, data = data.partition(b"\n")
                require(len(physical) + 1 <= MAX_LINE, "Oversized physical frame")
                match = re.fullmatch(rb"FROSTLOGGER_FRAME_V1: ([1-9][0-9]{0,3}):([0-9a-f]+)", physical)
                require(match is not None, "Malformed or unaligned physical frame")
                length = int(match.group(1))
                require(length <= MAX_PAYLOAD and len(match.group(2)) == 2 * length, "Physical length mismatch")
                record = decode_payload(bytes.fromhex(match.group(2).decode("ascii")))
                require(record.seq == self.next_seq, "Transport sequence discontinuity")
                if self.run is None:
                    self.run = record.run
                require(record.run == self.run, "Native execution changed")
                if self.next_seq == 1:
                    require(record.event == "REGISTERED", "REGISTERED must be the first frame")
                    self.registered = record
                else:
                    require(record.event != "REGISTERED", "Duplicate REGISTERED")
                    if record.origin.startswith("STARTUP:"):
                        require(not self.startup_closed, "Startup event after live stream")
                        ordinal = integer(record.origin[8:], True)
                        require(ordinal > self.startup_ordinal, "Startup ordinal is not increasing")
                        self.startup_ordinal = ordinal
                    else:
                        self.startup_closed = True
                self._order(record)
                self.records.append(record)
                accepted.append(record)
                self.next_seq += 1
            require(len(data) < MAX_LINE, "Unterminated physical frame exceeds limit")
            self.partial = data
        except (TransportError, ValueError) as error:
            self.error = str(error)
            self.partial = b""
        return accepted


def _no_duplicate_keys(pairs):
    result = {}
    for key, value in pairs:
        require(key not in result, "Duplicate descriptor key")
        result[key] = value
    return result


def _canonical_file(path, root):
    path = Path(os.path.abspath(os.path.expanduser(str(path))))
    root = root.resolve()
    require(path.is_relative_to(root) and path != root, "Native path is outside this framework runtime")
    require(path.resolve(strict=True) == path and not path.is_symlink(), "Symlink or noncanonical native path")
    return path


def _read_regular(path, limit):
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW)
    try:
        before = os.fstat(fd)
        require(stat.S_ISREG(before.st_mode) and before.st_size <= limit, "Invalid regular file or size")
        data = bytearray()
        while len(data) <= limit:
            part = os.read(fd, min(65536, limit + 1 - len(data)))
            if not part:
                break
            data.extend(part)
        after = os.fstat(fd)
        current = path.lstat()
        require(len(data) <= limit and (before.st_dev, before.st_ino, before.st_size, before.st_mtime_ns) ==
                (after.st_dev, after.st_ino, after.st_size, after.st_mtime_ns), "File changed during read")
        require((after.st_dev, after.st_ino) == (current.st_dev, current.st_ino), "File replaced during read")
        return bytes(data), (after.st_dev, after.st_ino)
    finally:
        os.close(fd)


def select_descriptor(bridge, explicit=None, environ=None):
    env = os.environ if environ is None else environ
    if explicit is not None:
        require(bool(explicit), "Empty native descriptor option")
        return Path(explicit).expanduser().absolute()
    if "FF_NATIVE_DESCRIPTOR" in env:
        require(bool(env["FF_NATIVE_DESCRIPTOR"]), "Empty FF_NATIVE_DESCRIPTOR")
        return Path(env["FF_NATIVE_DESCRIPTOR"]).expanduser().absolute()
    default = Path(bridge).parent / "Runtime" / "L3b" / "active.json"
    return default if os.path.lexists(default) else None


def parse_cli(args):
    args = list(args)
    explicit = None
    if args and args[0] == "--native-descriptor":
        require(len(args) >= 2, "--native-descriptor requires a path")
        explicit = args[1]
        args = args[2:]
    if args and args[0] == "--":
        args = args[1:]
    return explicit, args


class NativeReader:
    def __init__(self, path, run):
        self.path = path
        self.fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW)
        initial = os.fstat(self.fd)
        try:
            require(stat.S_ISREG(initial.st_mode), "Native log is not regular")
            self.identity = (initial.st_dev, initial.st_ino)
            self.offset = 0
            self.anchor = b""
            self.decoder = FrameDecoder(run)
        except BaseException:
            os.close(self.fd)
            raise

    def close(self):
        if self.fd is not None:
            os.close(self.fd)
            self.fd = None

    def poll(self):
        if self.decoder.error is not None:
            return []
        accepted = []
        try:
            current = self.path.lstat()
            opened = os.fstat(self.fd)
            require(stat.S_ISREG(current.st_mode) and self.identity == (current.st_dev, current.st_ino) ==
                    (opened.st_dev, opened.st_ino), "Native log replaced")
            require(self.offset <= opened.st_size <= MAX_FILE, "Native log truncated or oversized")
            if self.anchor:
                require(os.pread(self.fd, len(self.anchor), self.offset - len(self.anchor)) == self.anchor,
                        "Previously read log suffix changed")
            remaining = opened.st_size - self.offset
            while remaining:
                chunk = os.pread(self.fd, min(65536, remaining), self.offset)
                require(chunk, "Native log changed during read")
                self.offset += len(chunk)
                remaining -= len(chunk)
                self.anchor = (self.anchor + chunk)[-128:]
                accepted.extend(self.decoder.feed(chunk))
                if self.decoder.error:
                    break
            current = self.path.lstat()
            require(self.identity == (current.st_dev, current.st_ino) and current.st_size >= self.offset,
                    "Native log replaced or truncated during read")
        except (OSError, TransportError) as error:
            self.decoder.error = str(error)
        return accepted


def parse_request(payload):
    'Parse B6.2 and hello requests without evaluating Lua.'
    prefix = r'FFBridgeV01Request = \{\n    session = "(' + GUID + r')",\n    id = "(' + GUID + r')",\n'
    tail = r'\n\}\n'
    code = re.fullmatch(prefix + r'    code = "((?:\\[0-9]{3})*)"' + tail, payload)
    if code:
        guid(code[1]); guid(code[2])
        require(all(int(x) <= 255 for x in re.findall(r"\\([0-9]{3})", code[3])), "Invalid encoded code byte")
        return {"session": code[1], "id": code[2], "action": "code"}
    stop = re.fullmatch(prefix + r'    action = "stop"' + tail, payload)
    if stop:
        return {"session": guid(stop[1]), "id": guid(stop[2]), "action": "stop"}
    hello = re.fullmatch(prefix + r'    action = "hello",\n    run = "(' + GUID + r')",\n    nonce = "(' + NONCE + r')"' + tail, payload)
    if hello:
        return {"session": guid(hello[1]), "id": guid(hello[2]), "action": "hello", "run": guid(hello[3]), "nonce": hello[4]}
    raise TransportError("Unknown request contents; preserve for inspection")


def control_request(session, request_id, action, run=None, nonce=None):
    guid(session); guid(request_id)
    base = 'FFBridgeV01Request = {\n' + f'    session = "{session}",\n    id = "{request_id}",\n'
    if action == "stop":
        return base + '    action = "stop"\n}\n'
    require(action == "hello", "Unsupported control action")
    guid(run)
    require(re.fullmatch(NONCE, nonce or "") is not None, "Invalid nonce")
    return base + f'    action = "hello",\n    run = "{run}",\n    nonce = "{nonce}"\n}}\n'


def request_result(records, info, descriptor):
    'Return a verified terminal result or None when evidence is missing.'
    begin = terminal = hello = stopped = None
    output = []
    for record in records:
        if record.session != info["session"] or record.request != info["id"]:
            continue
        if record.event == "BEGIN" and record.channel == "PROTOCOL":
            require(begin is None and terminal is None, "Duplicate BEGIN")
            require(record.fields["action"] == info["action"], "Response action mismatch")
            begin = record
        elif record.channel == "OUTPUT":
            require(begin is not None and terminal is None and info["action"] == "code" and
                    not any(item.event == "OUTPUT_TRUNCATED" for item in output), "Output outside its request context")
            output.append(record)
        elif record.event == "OUTPUT_TRUNCATED":
            require(begin is not None and terminal is None and info["action"] == "code" and
                    not any(item.event == "OUTPUT_TRUNCATED" for item in output), "Invalid or repeated output summary")
            output.append(record)
        elif record.event == "HELLO_RESULT":
            require(begin is not None and terminal is None and hello is None and info["action"] == "hello", "Unexpected HELLO_RESULT")
            require(record.fields["nonce"] == info["nonce"], "Hello nonce mismatch")
            for key in ("pid", "process_start", "build_id"):
                require(record.fields[key] == str(descriptor[key]), "Hello identity mismatch")
            hello = record
        elif record.channel == "PROTOCOL" and record.event in {"ACK", "ERROR"}:
            require(begin is not None and terminal is None, "Missing BEGIN or duplicate terminal")
            expected_phases = {"hello": {"ATTACH"}, "stop": {"STOP"}, "code": {"VALIDATION", "COMPILE", "EXECUTE"}}[info["action"]]
            require(record.phase in expected_phases, "Terminal phase/action mismatch")
            if record.event == "ACK":
                if info["action"] == "hello":
                    require(hello is not None, "Hello ACK without HELLO_RESULT")
                    require(all(hello.fields[x] == "1" for x in ("core_ready", "bridge_active", "hook_owned")), "Hello did not confirm live ownership")
                elif info["action"] == "code":
                    require(record.phase == "EXECUTE", "Code ACK outside EXECUTE")
            terminal = record
            if terminal.event == "ERROR" or info["action"] != "stop":

                break
        elif record.event == "STOPPED":
            require(info["action"] == "stop" and terminal is not None and terminal.event == "ACK" and stopped is None,
                    "STOPPED without matching stop ACK")
            require(record.fields["cause"] == "request" and record.fields["restored"] == "1", "Stop restoration unconfirmed")
            stopped = record
            break
    if terminal is None:
        return None
    if terminal.event == "ACK" and info["action"] == "stop" and stopped is None:
        return None
    return {"status": 0 if terminal.event == "ACK" else 1, "terminal": terminal, "output": output, "hello": hello, "stopped": stopped}


def safe_text(data):
    text = data.decode("utf-8", errors="backslashreplace")
    return "".join(c if c in "\n\t" or not unicodedata.category(c).startswith("C") else
                   ("\\x%02x" % ord(c) if ord(c) < 256 else "\\u%04x" % ord(c)) for c in text)


class NativeConnection:
    def __init__(self, client, descriptor_path):
        self.client = client
        self.br = Path(client["BR"])
        self.identity = client["live_identity"]()
        self.root = self.br.parent / "Runtime" / "L3b"
        self.descriptor_path = _canonical_file(descriptor_path, self.root)
        raw, self.descriptor_file_id = _read_regular(self.descriptor_path, 16384)
        self.descriptor_raw = raw
        try:
            desc = json.loads(raw, object_pairs_hook=_no_duplicate_keys)
        except (ValueError, UnicodeError) as error:
            raise TransportError("Invalid native descriptor JSON") from error
        keys = {"schema", "run", "pid", "process_start", "image_sha256", "build_id", "log_path", "native"}
        require(isinstance(desc, dict) and set(desc) == keys, "Unexpected native descriptor fields")
        require(type(desc["schema"]) is int and desc["schema"] == 1 and desc["native"] is True, "Unsupported descriptor schema/profile")
        guid(desc["run"])
        require(type(desc["pid"]) is int and desc["pid"] > 0, "Invalid descriptor PID")
        require(str(desc["pid"]) == self.identity[0] and desc["process_start"] == self.identity[1], "Descriptor does not match live process")
        require(desc["image_sha256"] == IMAGE_SHA256 and isinstance(desc["build_id"], str) and re.fullmatch(HEX256, desc["build_id"]), "Descriptor build identity mismatch")
        require(isinstance(desc["log_path"], str) and Path(desc["log_path"]).is_absolute(), "Descriptor log path must be absolute")
        self.descriptor = desc
        self.log_path = _canonical_file(desc["log_path"], self.root)
        self.reader = NativeReader(self.log_path, desc["run"])
        try:
            self.poll()
            registered = self.reader.decoder.registered
            require(registered is not None, self.reader.decoder.error or "Native registration missing")
            for key in ("pid", "process_start", "build_id", "image_sha256"):
                require(registered.fields[key] == str(desc[key]), "Registration/descriptor identity mismatch")
            self.session = self.candidate_session()
        except BaseException:
            self.reader.close()
            raise

    @property
    def records(self):
        return self.reader.decoder.records

    def close(self):
        self.reader.close()

    def poll(self):
        try:
            require(self.client["live_identity"]() == self.identity, "Game changed during native operation")
            raw, ident = _read_regular(self.descriptor_path, 16384)
            require(ident == self.descriptor_file_id and raw == self.descriptor_raw, "Native descriptor changed")
            accepted = self.reader.poll()
            require(self.client["live_identity"]() == self.identity, "Game changed during native read")
            return accepted
        except (OSError, RuntimeError, subprocess.SubprocessError) as error:
            self.reader.decoder.error = str(error)
            return []

    def ensure_healthy(self, complete=True):
        require(self.reader.decoder.error is None, self.reader.decoder.error or "Native transport failed")
        require(not complete or not self.reader.decoder.partial, "Native record still incomplete")
        require(not any(r.event in {"TRANSPORT_FAILED", "CLEANUP_FAILED", "OWNERSHIP_LOST", "RESTORE_FAILED", "REQUEST_LOAD_ERROR", "INVALID_ENVELOPE"}
                        and r.origin == "LIVE" for r in self.records), "Native stream reports unavailable Bridge")

    def await_complete(self):
        'Wait for a partial tail to complete before publishing another request.'
        deadline = time.monotonic() + TIMEOUT
        while self.reader.decoder.partial and self.reader.decoder.error is None:
            if time.monotonic() >= deadline:
                self.reader.decoder.error = "Incomplete native record timed out before publication"
                break
            time.sleep(0.25)
            self.poll()
        self.ensure_healthy()

    def candidate_session(self):
        sessions = {r.session for r in self.records if r.event in {"READY", "ATTACHED", "HELLO_RESULT"} and r.session != "-"}
        require(len(sessions) <= 1, "Bridge session changed or is ambiguous")
        attached = {r.session for r in self.records if r.event == "ATTACHED"}

        return next(iter(attached), None)

    def is_stopped(self):
        return any(r.event == "STOPPED" and r.session == self.session for r in self.records)

    def _pending_request(self):
        req = Path(self.client["REQUEST"])
        require(req.is_file() and not req.is_symlink(), "Invalid pending request path")
        text, raw, identity = self._request_snapshot(req)
        return parse_request(text), raw, identity

    @staticmethod
    def _request_snapshot(path):

        raw, identity = _read_regular(path, path.lstat().st_size)
        try:
            return raw.decode("ascii"), raw, identity
        except UnicodeError as error:
            raise TransportError("Noncanonical request encoding; preserve for inspection") from error

    @classmethod
    def _request_text(cls, path):
        return cls._request_snapshot(path)[0]

    def reconcile(self):
        flag = Path(self.client["FLAG"])
        if not os.path.lexists(flag):
            return
        require(flag.is_file() and not flag.is_symlink(), "Invalid pending signal")
        flag_raw, flag_identity = _read_regular(flag, 128)
        info, request_raw, request_identity = self._pending_request()
        require(flag_raw == f'{info["session"]} {info["id"]}\n'.encode("ascii") and info["session"] == self.session,
                "Signal/request/session mismatch")
        if info["action"] == "hello":
            require(info["run"] == self.descriptor["run"], "Pending hello is from another native run")
        result = request_result(self.records, info, self.descriptor)
        require(result is not None, "Pending request unresolved; preserve request and signal")
        require(_read_regular(flag, 128) == (flag_raw, flag_identity), "Pending signal changed during reconciliation")
        request = Path(self.client["REQUEST"])
        require(_read_regular(request, len(request_raw)) == (request_raw, request_identity),
                "Request changed during reconciliation")
        flag.unlink()

    def prepare(self):
        require(not os.path.lexists(self.client["FLAG"]), "Pending request unresolved; refusing rollover")
        request = Path(self.client["REQUEST"])
        if not os.path.lexists(request):
            with request.open("x") as file:
                file.write("-- Waiting for request\n")
            return
        require(request.is_file() and not request.is_symlink(), "Invalid request path")
        previous = self._request_text(request)
        if previous.strip() == "-- Waiting for request":
            return
        info = parse_request(previous)
        if info["session"] == self.session:
            if info["action"] == "hello":
                require(info["run"] == self.descriptor["run"], "Previous hello run mismatch")
            require(request_result(self.records, info, self.descriptor) is not None, "Previous request unresolved")
            return

        if info["action"] != "hello":
            self.client["prepare_request"](self.session, [])
            return
        archive = self.br.parent / "Runtime" / "DirectBridge-Requests"
        archive.mkdir(parents=True, exist_ok=True)
        require(not archive.is_symlink(), "Unsafe archive path")
        target = archive / (info["session"] + "-" + info["id"] + ".lua")
        if os.path.lexists(target):
            require(not target.is_symlink() and target.is_file() and target.read_text() == previous, "Previous request archive mismatch")
        else:
            with target.open("x") as file:
                file.write(previous); file.flush(); os.fsync(file.fileno())
        require(target.read_text() == previous and not os.path.lexists(self.client["FLAG"]), "Rollover verification failed")

    def _write_control(self, payload):

        import tempfile
        fd, tmp = tempfile.mkstemp(prefix="request.", dir=self.br)
        try:
            with os.fdopen(fd, "w") as file:
                file.write(payload); file.flush(); os.fsync(file.fileno())
            os.replace(tmp, self.client["REQUEST"])
        finally:
            if os.path.exists(tmp):
                os.unlink(tmp)

    def submit(self, action, code=None):
        self.poll(); self.reconcile(); self.await_complete()
        require(self.session is not None and self.candidate_session() == self.session, "No current Bridge candidate")
        require(not self.is_stopped(), "FrostBridge has stopped")
        self.prepare()
        request_id = str(uuid.uuid4()).upper()
        info = {"session": self.session, "id": request_id, "action": action}
        if action == "hello":
            info.update(run=self.descriptor["run"], nonce=uuid.uuid4().hex.upper())
        if action == "code":
            self.client["write_request"](self.session, request_id, code)
        else:
            self._write_control(control_request(self.session, request_id, action, info.get("run"), info.get("nonce")))
        original = Path(self.client["REQUEST"]).read_bytes()
        self.poll(); self.await_complete()

        try:
            self.client["publish_signal"](self.session, request_id)
            print(f"[NativeBridge] {action} request: {request_id}")
            deadline = time.monotonic() + TIMEOUT
            while True:
                self.poll()
                result = request_result(self.records, info, self.descriptor)
                if result is not None:


                    try:
                        require(not Path(self.client["REQUEST"]).is_symlink() and
                                Path(self.client["REQUEST"]).read_bytes() == original, "Published request changed")
                        self.reconcile()
                    except (OSError, RuntimeError) as error:
                        result["cleanup_error"] = str(error)
                        print("[NativeBridge] Confirmed result; pending cleanup failed: " + str(error))
                        print("Preserve pending.flag and request.lua; do not retry the command.")
                    warning = self.reader.decoder.error
                    if warning:
                        print("[NativeBridge] Confirmed result; transport unavailable: " + warning)
                    elif self.reader.decoder.partial:
                        print("[NativeBridge] Confirmed result; a subsequent record is incomplete")
                    return result
                require(self.reader.decoder.error is None, self.reader.decoder.error or "Native transport failed")
                if time.monotonic() >= deadline:
                    raise TransportError("Timeout; result unknown")
                time.sleep(0.25)
        except (OSError, RuntimeError, KeyboardInterrupt) as error:
            print("[NativeBridge] Result unknown: " + str(error))
            print("Preserve pending.flag and request.lua; do not retry the command.")
            return {"status": 3, "terminal": None, "output": [], "error": str(error)}


@contextmanager
def client_lock(bridge):
    path = Path(bridge) / ".frostcmd.lock"
    require(not path.is_symlink(), "Unsafe Bridge lock")
    fd = os.open(path, os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW, 0o600)
    try:
        require(stat.S_ISREG(os.fstat(fd).st_mode), "Bridge lock is not regular")
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as error:
            raise TransportError("Another bridge client is running") from error
        yield
    finally:
        os.close(fd)


def print_result(result):
    for record in result.get("output", []):
        if record.event == "PRINT":
            print(safe_text(record.body))
            if record.text_state != "COMPLETE":
                print(f"[NativeBridge] Output {record.text_state.lower()}; original bytes: {record.original_bytes}")
        else:
            print("[NativeBridge] Output incomplete: " + ", ".join(f"{k}={v}" for k, v in record.fields.items()))
    terminal = result.get("terminal")
    if terminal is not None and terminal.event == "ERROR":
        print(f"[NativeBridge] ERROR {terminal.phase}: " + safe_text(terminal.body))
        if terminal.text_state != "COMPLETE":
            print(f"[NativeBridge] Error text {terminal.text_state.lower()}; original bytes: {terminal.original_bytes}")


def main_native(client, descriptor_path, action, code=None):
    'Run a single operation. Status and logs are read-only. Other operations acquire the lock.'
    connection = None
    try:
        if action in {"status", "logs"}:
            connection = NativeConnection(client, descriptor_path)
            if action == "logs":
                for record in connection.records[-30:]:
                    print(f"[{record.seq}] {record.channel}/{record.event} {record.session} {record.request} " + safe_text(record.body))
            else:
                print("FrostCTL 0.1.4-l3b.1 — native transport")
                print("PID:", connection.descriptor["pid"])
                print("Run:", connection.descriptor["run"])
                print("Session:", connection.session or "-")
                print("Bridge:", "STOPPED (record)" if connection.is_stopped() else "ATTACHED/READY (record)" if connection.session else "NOT ATTACHED")
                print("Live connection: not tested; use frostctl hello")
            if connection.reader.decoder.error:
                print("Transport unavailable:", connection.reader.decoder.error)
            elif connection.reader.decoder.partial:
                print("Transport: trailing record incomplete")
            failed = [r for r in connection.records if r.event in
                      {"TRANSPORT_FAILED", "CLEANUP_FAILED", "OWNERSHIP_LOST", "RESTORE_FAILED", "REQUEST_LOAD_ERROR", "INVALID_ENVELOPE"}
                      and r.origin == "LIVE"]
            if failed:
                print("Bridge diagnostic:", failed[-1].event)
            return 0
        with client_lock(client["BR"]):
            connection = NativeConnection(client, descriptor_path)
            if action == "stop" and connection.is_stopped():
                connection.reconcile()
                print("[NativeBridge] Bridge already stopped (confirmed record)")
                return 0
            hello = connection.submit("hello")
            print_result(hello)
            if hello["status"] != 0:
                return hello["status"]
            print("[NativeBridge] HELLO confirmed; live session:", connection.session)
            if action == "hello":
                return 0
            require(action in {"code", "stop"}, "Unknown native operation")
            result = connection.submit(action, code)
            print_result(result)
            if result["status"] == 0:
                print("[NativeBridge] STOPPED; original callback restored" if action == "stop" else "[frostcmd] OK")
            return result["status"]
    except (OSError, RuntimeError, subprocess.SubprocessError) as error:
        print("[NativeBridge] Rejected before publication: " + str(error))
        return 2
    finally:
        if connection is not None:
            connection.close()
