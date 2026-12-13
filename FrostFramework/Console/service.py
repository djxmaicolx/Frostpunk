'Local console service shared by both interfaces.'
from __future__ import annotations

import hmac
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import secrets
import threading
import time
from urllib.parse import parse_qs, urlsplit
import uuid

MAX_BODY = 512 * 1024
MAX_PAGE = 128


class SessionHost:
    def __init__(self):
        self.console_id = str(uuid.uuid4()).upper()
        self.session = None
        self.phase = 'WAITING_GAME'
        self.message = 'Preparing native session.'
        self._lock = threading.RLock()

    def set_phase(self, phase, message):
        with self._lock:
            self.phase, self.message = phase, message

    def set_session(self, session):
        with self._lock:
            if self.session is not None:
                raise RuntimeError('Console already bound to a session.')
            self.session = session

    def get_session(self):
        with self._lock:
            session = self.session
        if session is None:
            raise RuntimeError('Native log unavailable.')
        return session

    def snapshot(self, after=0, paginate=True):
        with self._lock:
            session, phase, message = self.session, self.phase, self.message
        if session is None:
            value = dict(state=phase, busy=False, identity=None, events=[],
                         last_event=0, first_event=0, dropped_events=0,
                         gap=False, last_result=None, closed=False)
        else:
            value = session.snapshot(after=after)
        value['console_id'] = self.console_id
        value['service_message'] = message
        value['latest_event'] = value['last_event']
        if paginate and len(value['events']) > MAX_PAGE:
            value['events'] = value['events'][:MAX_PAGE]
            value['last_event'] = value['events'][-1]['id']
        return value

    def submit(self, action, code=None):
        session = self.get_session()
        if action == 'connect':
            return session.connect()
        return session.submit(action=action, code=code)


class ConsoleHTTPServer(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = False
    request_queue_size = 8

    def __init__(self, host):
        self.console_host = host
        self.token = secrets.token_hex(32)
        super().__init__(('127.0.0.1', 0), ConsoleHandler)
        self.expected_host = '127.0.0.1:' + str(self.server_port)
        self.endpoint = 'http://' + self.expected_host
        self.thread = None

    def start(self):
        if self.thread is not None:
            raise RuntimeError('Service already running')
        self.thread = threading.Thread(target=self.serve_forever,
                                       kwargs={'poll_interval': 0.2}, daemon=True)
        self.thread.start()

    def finish(self):
        if self.thread is not None:
            self.shutdown()
            self.thread.join(timeout=3)
        self.server_close()

    def descriptor(self):
        return {'schema': 1, 'console_id': self.console_host.console_id,
                'endpoint': self.endpoint, 'token': self.token}


class ConsoleHandler(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'
    server_version = 'FrostConsole/0.1.0-exp1'
    sys_version = ''

    def setup(self):
        super().setup()
        self.connection.settimeout(6)

    def log_message(self, format, *args):

        pass

    def _reply(self, status, value):
        data = (json.dumps(value, ensure_ascii=False, separators=(',', ':')) + '\n').encode('utf-8')
        try:
            self.send_response(status)
            self.send_header('Content-Type', 'application/json; charset=utf-8')
            self.send_header('Content-Length', str(len(data)))
            self.send_header('Cache-Control', 'no-store')
            self.send_header('X-Content-Type-Options', 'nosniff')
            self.send_header('Connection', 'close')
            self.end_headers()
            self.wfile.write(data)
        except (BrokenPipeError, ConnectionResetError, TimeoutError):
            pass
        self.close_connection = True

    def _authorized(self):
        if self.client_address[0] != '127.0.0.1':
            self._reply(403, {'error': 'Only the local interface is supported.'})
            return False
        hosts = self.headers.get_all('Host', [])
        if hosts != [self.server.expected_host]:
            self._reply(403, {'error': 'Unsupported host.'})
            return False
        origins = self.headers.get_all('Origin', [])
        if origins and origins != [self.server.endpoint]:
            self._reply(403, {'error': 'Unsupported origin.'})
            return False
        auth = self.headers.get_all('Authorization', [])
        expected = 'Bearer ' + self.server.token
        if len(auth) != 1 or not auth[0].isascii() or not hmac.compare_digest(auth[0], expected):
            self._reply(403, {'error': 'Local authentication failed.'})
            return False
        return True

    def _url(self):
        url = urlsplit(self.path)
        if url.scheme or url.netloc or url.fragment:
            raise ValueError('Unsupported HTTP path.')
        return url

    def do_GET(self):
        if not self._authorized():
            return
        try:
            url = self._url()
            if url.path == '/v1/state':
                query = parse_qs(url.query, strict_parsing=True, keep_blank_values=True)
                if set(query) - {'after'} or len(query.get('after', ['0'])) != 1:
                    raise ValueError('Unsupported query.')
                text = query.get('after', ['0'])[0]
                if not text.isascii() or not text.isdigit() or len(text) > 16:
                    raise ValueError('Invalid cursor.')
                self._reply(200, self.server.console_host.snapshot(int(text)))
            elif url.path == '/v1/export' and not url.query:
                self._reply(200, {'schema': 1, 'kind': 'console_session_snapshot',
                                  'created_at_utc': time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime()),
                                  'snapshot': self.server.console_host.snapshot(0, paginate=False)})
            else:
                self._reply(404, {'error': 'Path unavailable.'})
        except (ValueError, RuntimeError) as error:
            self._reply(400, {'error': str(error)})

    def _body(self):
        if self.headers.get_all('Transfer-Encoding', []):
            raise ValueError('Unsupported Transfer-Encoding.')
        lengths = self.headers.get_all('Content-Length', [])
        if len(lengths) != 1 or not lengths[0].isdigit() or len(lengths[0]) > 7:
            raise ValueError('Invalid Content-Length.')
        length = int(lengths[0])
        if length > MAX_BODY:
            raise ValueError('Request too large.')
        if self.headers.get_all('Content-Type', []) != ['application/json']:
            raise ValueError('Expected application/json.')
        data = self.rfile.read(length)
        if len(data) != length:
            raise ValueError('Incomplete request.')
        def pairs(items):
            result = {}
            for key, value in items:
                if key in result:
                    raise ValueError('Duplicate field.')
                result[key] = value
            return result
        value = json.loads(data.decode('utf-8'), object_pairs_hook=pairs)
        if not isinstance(value, dict):
            raise ValueError('Expected a JSON object.')
        return value

    def do_POST(self):
        if not self._authorized():
            return
        try:
            url = self._url()
            if url.query:
                raise ValueError('This operation does not accept a query.')
            body = self._body()
            if url.path == '/v1/execute':
                if set(body) != {'code'} or not isinstance(body['code'], str):
                    raise ValueError('Invalid Lua code.')
                job = self.server.console_host.submit('code', body['code'])
            elif url.path in {'/v1/connect', '/v1/stop'}:
                if body:
                    raise ValueError('This operation takes no fields.')
                job = self.server.console_host.submit('connect' if url.path.endswith('connect') else 'stop')
            else:
                self._reply(404, {'error': 'Path unavailable.'})
                return
            self._reply(202, {'job': job})
        except (UnicodeError, ValueError) as error:
            self._reply(400, {'error': str(error)})
        except RuntimeError as error:
            code = getattr(error, 'code', 'unavailable')
            status = 409 if code in {'busy', 'unknown', 'blocked'} else 410 if code == 'closed' else 400 if code == 'invalid_code' else 503
            self._reply(status, {'error': str(error), 'code': code})
        except TimeoutError:
            self._reply(408, {'error': 'Incomplete HTTP request.'})

    def do_OPTIONS(self):
        self._reply(403, {'error': 'CORS access unavailable.'})
