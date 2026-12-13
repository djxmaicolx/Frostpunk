'Experimental B7-L3b r1 session with a single native reader and worker.\n'
import base64
from collections import deque, OrderedDict
import copy
import hashlib
import json
import os
from pathlib import Path
import stat
import threading
import time
import uuid

R1_BUILD_ID = "d49b3bd0c74668c681e6adc92fd6954983d018ee80e48e8a07332ee2d40f6e5d"
R1_FILES = {
    "Bridge/frosttransport.py": "c9dc536ee4a7e6fe09c8ba463e7018d8df14d19f6d2b92953e81a1c690491382",
    "Bridge/frostcmd": "2ed982a3bb284667d524e0bebc5dfdeeef0933845b1be3ba25354cd9111e32a8",
}
MAX_CODE_BYTES = 65536
MAX_EVENTS = 1000
MAX_EVENT_BYTES = 1024 * 1024
MAX_RESULTS = 64
HEARTBEAT_SECONDS = 2.0


class ConsoleSessionError(RuntimeError):
    def __init__(self, code, message):
        super().__init__(message)
        self.code = code


def _read_backend(path, expected):
    'Compile the verified bytes without reopening the source.'
    if path.resolve(strict=True) != path or path.is_symlink():
        raise ConsoleSessionError("backend", 'Backend path contains symbolic links')
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW)
    try:
        before = os.fstat(fd)
        if not stat.S_ISREG(before.st_mode) or before.st_size > 256 * 1024:
            raise ConsoleSessionError("backend", 'Invalid or oversized backend file')
        with os.fdopen(fd, "rb", closefd=False) as file:
            raw = file.read(256 * 1024 + 1)
        after = os.fstat(fd)
        current = path.lstat()
        if ((before.st_dev, before.st_ino, before.st_size, before.st_mtime_ns) !=
                (after.st_dev, after.st_ino, after.st_size, after.st_mtime_ns) or
                (after.st_dev, after.st_ino) != (current.st_dev, current.st_ino) or
                hashlib.sha256(raw).hexdigest() != expected):
            raise ConsoleSessionError("backend", 'Backend differs from B7-L3b r1 or changed while being read')
        return raw
    finally:
        os.close(fd)


def _load_backend(framework):
    namespaces = []
    for relative, expected in R1_FILES.items():
        path = framework / relative
        raw = _read_backend(path, expected)
        namespace = {"__file__": str(path), "__name__": "_frostconsole_" + path.name.replace(".", "_"),


                     "print": lambda *args, **kwargs: None}
        exec(compile(raw, str(path), "exec"), namespace)
        namespaces.append(namespace)
    return namespaces[0], namespaces[1]


class ConsoleSession:
    'Local session API shared by the console interfaces.\n    '
    def __init__(self, framework, descriptor_path, *, test_dependencies=None):
        self.framework = Path(framework).expanduser().resolve(strict=True)
        self.descriptor_path = Path(descriptor_path).expanduser().absolute()
        if not self.framework.is_dir():
            raise ConsoleSessionError("framework", 'Framework unavailable')
        if test_dependencies is None:
            self._transport, client = _load_backend(self.framework)
            interval = HEARTBEAT_SECONDS
        else:
            self._transport = test_dependencies["transport"]
            client = test_dependencies["client"]
            interval = test_dependencies.get("heartbeat_interval", HEARTBEAT_SECONDS)
        self._client = dict(client)
        self._heartbeat_interval = max(0.01, float(interval))
        self._condition = threading.Condition(threading.RLock())
        self._closed_event = threading.Event()
        self._closing = False
        self._closed = False
        self._busy = False
        self._job = None
        self._active_job = None
        self._connection = None
        self._identity = None
        self._state = "DISCONNECTED"
        self._reason = None
        self._last_result = None
        self._results = OrderedDict()
        self._completed_result_id = None
        self._events = deque()
        self._event_bytes = 0
        self._last_event = 0
        self._dropped_events = 0
        self._phase = None
        self._phase_publication_started = False
        self._phase_published = False
        self._phase_info = None
        self._phase_finished = True
        self._unresolved_info = None
        self._hello_confirmed = False
        self._original_publish = self._client["publish_signal"]
        self._client["publish_signal"] = self._publish_signal
        self._worker = threading.Thread(target=self._worker_loop, name="FrostConsoleSession", daemon=True)
        self._emit("state", 'Console disconnected', state=self._state)
        self._worker.start()

    def _text(self, value):
        data = value if isinstance(value, bytes) else str(value).encode("utf-8", errors="backslashreplace")
        return self._transport["safe_text"](data)

    def _emit(self, kind, text="", **fields):
        with self._condition:
            self._last_event += 1
            event = dict(id=self._last_event, kind=kind, text=self._text(text), **fields)
            size = len(json.dumps(event, ensure_ascii=True, separators=(",", ":")).encode("ascii"))
            self._events.append((event, size)); self._event_bytes += size
            while len(self._events) > MAX_EVENTS or self._event_bytes > MAX_EVENT_BYTES:
                _, removed = self._events.popleft()
                self._event_bytes -= removed; self._dropped_events += 1

    def _set_state(self, state, reason=None):
        with self._condition:
            changed = state != self._state or reason != self._reason
            self._state, self._reason = state, reason
            if changed:
                self._emit("state", reason or state, state=state)

    def _check_open(self):
        with self._condition:
            if self._closing:
                raise ConsoleSessionError("closed", 'Console closing. No further operations will be sent')

    def _admit(self, action, code=None, input_code=None):
        with self._condition:
            if self._closing or self._closed:
                raise ConsoleSessionError("closed", 'Console session closed')
            if self._busy or self._job is not None:
                raise ConsoleSessionError("busy", 'An operation is already running. New request skipped')
            if self._state == "UNKNOWN":
                raise ConsoleSessionError("unknown", 'Unknown result. Keep the pending request and avoid retrying')
            if self._state == "BLOCKED":
                raise ConsoleSessionError("blocked", 'Session needs review. New commands are blocked')
            if action == "connect":
                allowed = self._state in {"DISCONNECTED", "READY"} or (self._state == "UNAVAILABLE" and self._identity is None)
            else:
                allowed = self._state == "READY"
            if not allowed:
                raise ConsoleSessionError("unavailable", 'Unsupported session operation · ' + self._state)
            job_id = str(uuid.uuid4()).upper()
            self._busy = True
            self._job = {"job_id": job_id, "action": action, "code": code}
            self._set_state("CONNECTING" if action == "connect" else "BUSY")
            self._emit("job", 'Operation accepted', job_id=job_id, action=action)
            if action == "code":
                original = code if input_code is None else input_code
                details = {"job_id": job_id, "action": action, "stage": "ADMITTED",
                           "code_b64": base64.b64encode(code.encode("utf-8")).decode("ascii"),
                           "translated": original != code}
                if original != code:
                    details["input_b64"] = base64.b64encode(original.encode("utf-8")).decode("ascii")
                self._emit("command", original, **details)
            self._condition.notify_all()
            return job_id

    def connect(self):
        return self._admit("connect")

    def submit(self, action="code", code=None):
        if action not in {"code", "stop"}:
            raise ConsoleSessionError("invalid_action", 'Unknown action')
        if action == "stop":
            if code is not None:
                raise ConsoleSessionError("invalid_code", 'STOP does not accept code')
            return self._admit(action)
        if not isinstance(code, str) or not code.strip():
            raise ConsoleSessionError("invalid_code", 'Enter nonempty Lua code')
        try:
            size = len(code.encode("utf-8"))
        except UnicodeError as error:
            raise ConsoleSessionError("invalid_code", 'Invalid UTF-8 code') from error
        if size > MAX_CODE_BYTES:
            raise ConsoleSessionError("invalid_code", 'Lua code exceeds 64 KiB in UTF-8')
        input_code = code
        if code.startswith("="):
            expression = code[1:]
            if not expression.strip():
                raise ConsoleSessionError("invalid_code", 'Missing expression after =')
            code = "print(" + expression + "\n)"
            if len(code.encode("utf-8")) > MAX_CODE_BYTES:
                raise ConsoleSessionError("invalid_code", 'Expanded expression exceeds 64 KiB in UTF-8')
        return self._admit(action, code, input_code)

    def snapshot(self, after=0):
        if type(after) is not int or after < 0:
            raise ConsoleSessionError("invalid_cursor", 'Invalid event cursor')
        with self._condition:
            first = self._events[0][0]["id"] if self._events else self._last_event + 1
            return copy.deepcopy({
                "state": self._state, "reason": self._reason, "identity": self._identity,
                "busy": self._busy, "last_result": self._last_result,
                "results": dict(self._results), "completed_result_id": self._completed_result_id,
                "events": [event for event, _ in self._events if event["id"] > after],
                "last_event": self._last_event, "first_event": first,
                "dropped_events": self._dropped_events, "gap": after < first - 1,
                "closed": self._closed,
            })

    def close(self):
        'Request cooperative shutdown. Published Lua continues running.'
        with self._condition:
            if self._closed:
                return
            self._closing = True
            self._set_state("CLOSING", 'Closing the console leaves Lua running and does not send STOP')
            self._condition.notify_all()

    def wait_closed(self, timeout=5.0):
        return self._closed_event.wait(max(0.0, float(timeout)))

    def _publish_signal(self, session, request_id):
        self._check_open()
        text, _, _ = self._connection._request_snapshot(Path(self._client["REQUEST"]))
        info = self._transport["parse_request"](text)
        if info["session"] != session or info["id"] != request_id or info["action"] != self._phase:
            raise ConsoleSessionError("identity", 'Request changed before publication')
        self._phase_info = info
        self._phase_publication_started = True
        self._emit("request", 'Publishing request', job_id=self._active_job["job_id"],
                   action=info["action"], request=request_id, stage="PUBLISHING")
        self._original_publish(session, request_id)
        self._phase_published = True
        self._emit("request", 'Request published', job_id=self._active_job["job_id"],
                   action=info["action"], request=request_id, stage="PUBLISHED")

    def _make_connection(self):
        owner = self
        base = self._transport["NativeConnection"]
        class ObservedConnection(base):
            def __init__(self, *args, **kwargs):
                self._console_cursor = 0
                super().__init__(*args, **kwargs)

            def poll(self):
                owner._check_open()
                accepted = super().poll()


                records = self.reader.decoder.records[self._console_cursor:]
                self._console_cursor += len(records)
                for record in records:
                    owner._record(record)
                return accepted

        connection = ObservedConnection(self._client, self.descriptor_path)
        try:
            if connection.descriptor["build_id"] != R1_BUILD_ID:
                raise ConsoleSessionError("backend", 'Descriptor does not match the supported r1 build')
            identity = {key: connection.descriptor[key] for key in
                        ("run", "pid", "process_start", "image_sha256", "build_id")}
            identity.update(session=connection.session, framework=str(self.framework),
                            descriptor_path=str(connection.descriptor_path),
                            descriptor_sha256=hashlib.sha256(connection.descriptor_raw).hexdigest(),
                            descriptor_file_id=list(connection.descriptor_file_id),
                            log_path=str(connection.log_path), log_file_id=list(connection.reader.identity))
            if self._identity is not None and identity != self._identity:
                raise ConsoleSessionError("identity", 'Pinned session identity changed')
            with self._condition:
                self._identity = identity
            return connection
        except BaseException:
            connection.close()
            raise

    def _record(self, record):
        kind = "output" if record.channel == "OUTPUT" else "diagnostic" if record.channel == "DIAGNOSTIC" else "protocol"
        self._emit(kind, record.body, seq=record.seq, channel=record.channel, event=record.event,
                   run=record.run, session=record.session, request=record.request,
                   phase=record.phase, origin=record.origin, text_state=record.text_state,
                   original_bytes=record.original_bytes, fields=dict(record.fields),
                   body_b64=base64.b64encode(record.body).decode("ascii"))

    def _operation(self, action, code=None):
        self._check_open()
        self._phase = action
        self._phase_publication_started = False
        self._phase_published = False
        self._phase_info = None
        self._phase_finished = False
        result = self._connection.submit(action, code)
        self._phase_finished = result["status"] in {0, 1}
        return result

    def _health_error(self):
        if self._connection is None:
            return None
        try:
            self._connection.ensure_healthy(complete=False)
        except (OSError, RuntimeError) as error:
            return str(error)
        return None

    def _save_result(self, report):
        'Keep results by job for clients polling at different rates.'
        with self._condition:
            self._last_result = report
            job_id = report["job_id"]
            self._results[job_id] = copy.deepcopy(report)
            self._results.move_to_end(job_id)
            while len(self._results) > MAX_RESULTS:
                self._results.popitem(last=False)
            self._completed_result_id = job_id

    def _job_result(self, job, result):
        terminal = result.get("terminal")
        info = self._phase_info
        report = {"job_id": job["job_id"], "action": job["action"], "status": result["status"],
                  "request_id": info["id"] if info else None, "request_action": self._phase,
                  "phase": terminal.phase if terminal is not None else None,
                  "error": self._text(result["error"]) if result.get("error") else None,
                  "cleanup_error": self._text(result["cleanup_error"]) if result.get("cleanup_error") else None,
                  "publication_attempted": self._phase_publication_started,
                  "published": self._phase_published,
                  "user_code_published": bool(info and info["action"] == "code" and self._phase_published)}
        if terminal is not None:
            report.update(terminal=terminal.event, text=self._text(terminal.body),
                          text_state=terminal.text_state, original_bytes=terminal.original_bytes)
        health_error = self._health_error()
        report["transport_error"] = self._text(health_error) if health_error else None
        with self._condition:
            self._save_result(report)
            if result["status"] == 3:
                self._unresolved_info = dict(info) if info else None
                self._set_state("UNKNOWN", 'Unknown result. The command will not run again')
            elif report["cleanup_error"]:
                self._set_state("BLOCKED", 'Result confirmed. Check pending request cleanup')
            elif health_error:
                self._set_state("UNAVAILABLE", self._text(health_error))
            elif job["action"] == "stop" and result["status"] == 0:
                self._set_state("STOPPED", 'Bridge stopped and restoration confirmed')
            elif self._hello_confirmed and self._connection is not None:
                self._set_state("READY", 'Connection verified' if result["status"] in {0, 1} else 'Operation rejected before publication')
            else:
                self._set_state("DISCONNECTED", report["error"])
            self._emit("result", report.get("text") or report["error"] or 'Operation complete',
                       **{key: value for key, value in report.items() if key != "text"})

    def _run_job(self, job):
        self._active_job = job
        self._phase, self._phase_info = None, None
        self._phase_publication_started = False
        self._phase_published, self._phase_finished = False, True
        try:
            self._check_open()
            with self._transport["client_lock"](self._client["BR"]):
                self._check_open()
                if self._connection is None:
                    self._connection = self._make_connection()
                self._hello_confirmed = False
                result = self._operation("hello")
                self._hello_confirmed = result["status"] == 0
                if result["status"] == 0 and job["action"] != "connect":
                    self._check_open()
                    result = self._operation(job["action"], job["code"])
                self._job_result(job, result)
        except Exception as error:
            unknown = self._phase_publication_started and not self._phase_finished
            self._job_result(job, {"status": 3 if unknown else 2, "error": str(error)})
        finally:
            with self._condition:
                self._busy = False
                self._active_job = None
                self._condition.notify_all()

    def _heartbeat(self):
        try:
            self._connection.poll()
            error = self._health_error()
            if error:
                self._set_state("UNAVAILABLE", self._text(error))
                return False
            if self._unresolved_info is not None and self._state == "UNKNOWN":
                late = self._transport["request_result"](self._connection.records, self._unresolved_info,
                                                         self._connection.descriptor)
                if late is not None:
                    terminal = late["terminal"]
                    with self._condition:
                        self._last_result.update(status=late["status"], phase=terminal.phase,
                                                 terminal=terminal.event, text=self._text(terminal.body),
                                                 late=True, error=None)
                        self._save_result(self._last_result)
                        self._set_state("BLOCKED", 'Late response. Pending request kept for review without replay')
                        self._emit("result", 'Result confirmed after the deadline',
                                   **{key: value for key, value in self._last_result.items() if key != "text"})
            return True
        except (OSError, RuntimeError) as error:
            if not self._closing:
                self._set_state("UNAVAILABLE", self._text(error))
            return False

    def _worker_loop(self):
        try:
            while True:
                with self._condition:
                    if self._closing:
                        break
                    if self._job is None:
                        self._condition.wait(self._heartbeat_interval if self._connection is not None else None)
                    if self._closing:
                        break
                    job = self._job
                    self._job = None
                if job is not None:
                    self._run_job(job)
                elif self._connection is not None and not self._heartbeat():
                    break
        except Exception as error:
            self._set_state("UNAVAILABLE", self._text(error))
        finally:
            if self._connection is not None:
                self._connection.close()
            with self._condition:
                if self._job is not None:
                    result = {"job_id": self._job["job_id"], "action": self._job["action"], "status": 2,
                              "request_id": None, "phase": None, "publication_attempted": False,
                              "published": False, "user_code_published": False,
                              "error": 'Closed before starting the operation'}
                    self._save_result(result)
                    self._emit("result", result["error"], **result)
                    self._job = None
                self._busy = False
                self._closed = True
                if self._closing:
                    self._set_state("CLOSED", 'Console closed without sending STOP')
                self._closed_event.set()
                self._condition.notify_all()
