#!/usr/bin/env python3
"""Probe, acquire and verify one paper's public inputs under a persistent budget."""
import argparse
import base64
from contextlib import contextmanager
import fcntl
import hashlib
import http.client
import io
import ipaddress
import json
import math
import os
from pathlib import Path
import re
import shutil
import signal
import socket
import sqlite3
import ssl
import sys
import tempfile
import time
from urllib.error import HTTPError, URLError
from urllib.parse import unquote, urljoin, urlsplit
from urllib.request import HTTPRedirectHandler, ProxyHandler, Request, build_opener

ROOT = Path(__file__).resolve().parents[3]
BYTE_LIMIT = 100_000_000_000
SECOND_LIMIT = 12 * 3600
CHUNK = 4 * 1024**2
SOCKET_TIMEOUT = 30
DEFAULT_RATE = 256 * 1024
PAPER = re.compile(r'(?:W[0-9]+|jar-[a-f0-9]{12})\Z')
SOURCE = re.compile(r'[A-Za-z0-9][A-Za-z0-9_-]{0,127}\Z')


class Stop(Exception):

    def __init__(self, reason, detail):
        self.reason = reason
        super().__init__(detail)


def fail(reason, detail):
    raise Stop(reason, detail)


def positive(value):
    return type(value) is int and value > 0


def digest(value):
    return hashlib.sha256(
        json.dumps(value, sort_keys=True, separators=(',', ':'), allow_nan=False).encode()).hexdigest()


def file_sha(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def inside(base, *parts):
    path = base.joinpath(*parts)
    for item in (path, *path.parents):
        if item == base:
            break
        if item.is_symlink():
            fail('invalid', 'Symlink in acquisition path')
    if not path.resolve().is_relative_to(base):
        fail('invalid', 'Path outside acquisition directory')
    return path


def paper_id(value):
    if not isinstance(value, str) or not PAPER.fullmatch(value):
        fail('invalid', 'Invalid catalog paper ID')
    return value


def public_url(value):
    url = urlsplit(value)
    if url.scheme not in ('http',
                          'https') or not url.hostname or url.username or url.password or url.fragment:
        fail('invalid', 'Expected a public HTTP(S) URL without credentials or fragment')
    return value


def read_plan(path):
    plan = json.loads(path.read_bytes())
    paper_id(plan['paper_id'])
    sources = plan['sources']
    if not isinstance(sources, list) or not sources:
        fail('invalid', 'List at least one acquisition source')
    ids = set()
    for src in sources:
        sid = src['id']
        if not isinstance(sid, str) or not SOURCE.fullmatch(sid) or sid in ids or src['region'] not in (
                'us', 'other'):
            fail('invalid', 'Each source needs a distinct ID and region us or other')
        ids.add(sid)
        pace = src.get('pace_seconds', 1)
        if type(pace) not in (int, float) or not math.isfinite(pace) or pace < 0:
            fail('invalid', 'pace_seconds must be finite and nonnegative')
        by_phase = {'pilot': set(), 'bulk': set()}
        for req in src['requests']:
            phase, name = req['phase'], req['path']
            if phase not in by_phase or not isinstance(
                    name, str) or not name or name.startswith('/') or '\\' in name or any(
                        x in ('', '.', '..') for x in name.split('/')):
                fail('invalid', 'Invalid phase or relative asset path')
            if any(name == old or name.startswith(old + '/') or old.startswith(name + '/')
                   for old in by_phase[phase]):
                fail('invalid', 'Asset paths overlap within a source and phase')
            by_phase[phase].add(name)
            target = urlsplit(public_url(req['url']))
            if target.hostname.lower().rstrip('.').endswith(('.gov', '.mil')) and src['region'] != 'us':
                fail('proxy_required',
                     'US government sources require region us and the configured proxy')
            size = req.get('estimated_bytes')
            if phase == 'pilot' and not positive(size):
                fail('invalid', 'Every pilot needs a hard positive byte bound')
            if size is not None and not positive(size):
                fail('invalid', 'Use positive estimated_bytes or null for unknown bulk size')
            if req.get('estimated_seconds') is not None and not positive(req['estimated_seconds']):
                fail('invalid', 'Expected a positive time estimate or null')
            if phase == 'bulk' and size is not None and not str(
                    req.get('size_basis') or src.get('size_basis') or '').strip():
                fail('invalid',
                     'Document a source-level or request-level size_basis, or use null estimated_bytes')
            method = req.get('method', 'GET')
            if method not in ('GET', 'POST') or (method == 'POST') != ('body' in req):
                fail('invalid', 'Use GET, or POST with a JSON body for a public read-only query')
            interval = req.get('byte_range')
            if interval is not None and (phase != 'pilot' or method != 'GET'
                                         or not isinstance(interval, list) or len(interval) != 2 or any(
                                             type(x) is not int
                                             for x in interval) or not 0 <= interval[0] <= interval[1]):
                fail('invalid', 'A byte_range is an inclusive pair for a pilot GET')
            if 'sha256' in req and not re.fullmatch('[0-9a-f]{64}', req['sha256']):
                fail('invalid', 'Invalid expected SHA-256')
        if not all(by_phase.values()):
            fail('invalid', 'Each source needs a pilot and a bulk request')
    return plan


def request_key(req):
    return digest({
        'url': req['url'],
        'method': req.get('method', 'GET'),
        'body': req.get('body'),
        'byte_range': req.get('byte_range')
    })


@contextmanager
def session(root, pid):
    folder = inside(root, '.local', 'preparations', 'acquisition', paper_id(pid))
    folder.mkdir(parents=True, exist_ok=True, mode=0o700)
    with inside(folder, 'lock').open('a+') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        db = sqlite3.connect(inside(folder, 'usage.sqlite3'))
        try:
            db.executescript("""
                CREATE TABLE IF NOT EXISTS usage (id INTEGER PRIMARY KEY, bytes INTEGER NOT NULL, seconds REAL NOT NULL);
                INSERT OR IGNORE INTO usage VALUES (1,0,0);
                CREATE TABLE IF NOT EXISTS initial_cap (id INTEGER PRIMARY KEY, bytes INTEGER, seconds INTEGER);
                CREATE TABLE IF NOT EXISTS latest (id INTEGER PRIMARY KEY, plan TEXT, data TEXT);
                CREATE TABLE IF NOT EXISTS assets (plan TEXT, src TEXT, phase TEXT, name TEXT,
                    request_key TEXT, hash TEXT, bytes INTEGER, seconds REAL, PRIMARY KEY(plan,src,phase,name));
                CREATE TABLE IF NOT EXISTS accepted_files (path TEXT PRIMARY KEY, hash TEXT NOT NULL,
                    bytes INTEGER NOT NULL, plan TEXT NOT NULL, src TEXT NOT NULL, review_note TEXT NOT NULL);
                CREATE TABLE IF NOT EXISTS pilot_review (plan TEXT, src TEXT, note TEXT, PRIMARY KEY(plan,src));
                CREATE TABLE IF NOT EXISTS approvals (plan TEXT PRIMARY KEY, bytes INTEGER, seconds INTEGER, reference TEXT);
                CREATE TABLE IF NOT EXISTS events (time INTEGER, plan TEXT, src TEXT, phase TEXT, event TEXT, detail TEXT);
            """)
            yield folder, db
        finally:
            db.close()


def event(db, key, src, phase, kind, detail):
    with db:
        db.execute('INSERT INTO events VALUES (?,?,?,?,?,?)',
                   (int(time.time()), key, src, phase, kind, detail))


def initial_limits(db):
    return db.execute('SELECT bytes,seconds FROM initial_cap WHERE id=1').fetchone() or (BYTE_LIMIT,
                                                                                         SECOND_LIMIT)


def freeze_initial(db, byte_cap=None, second_cap=None):
    existing = db.execute('SELECT bytes,seconds FROM initial_cap WHERE id=1').fetchone()
    if existing and byte_cap is not None and (byte_cap, second_cap) != existing:
        fail('frozen_limits',
             'Initial per-paper limits are fixed; use explicit plan-specific operator approval')
    if not existing:
        with db:
            db.execute('INSERT INTO initial_cap VALUES (1,?,?)',
                       (byte_cap if byte_cap is not None else BYTE_LIMIT,
                        second_cap if second_cap is not None else SECOND_LIMIT))


def limits(db, key):
    row = db.execute('SELECT bytes,seconds FROM approvals WHERE plan=?', (key, )).fetchone()
    return row or initial_limits(db)


def usage(db):
    return db.execute('SELECT bytes,seconds FROM usage WHERE id=1').fetchone()


def bill(db, amount, seconds):
    with db:
        db.execute('UPDATE usage SET bytes=bytes+?,seconds=seconds+? WHERE id=1', (amount, seconds))


def timeout(*_):
    fail('timeout', 'Timed out during transfer; check provider and network access')


def metered(db, key, amount, seconds, operation):
    used, elapsed = usage(db)
    byte_limit, time_limit = limits(db, key)
    if used + amount > byte_limit or elapsed >= time_limit:
        fail('approval_required', 'The combined per-paper acquisition budget is exhausted')
    reserve = min(seconds, time_limit - elapsed)
    # Crash-safe upper bounds. An interrupted process can overcount at most one read
    # reservation. A later process never starts an unmetered retry.
    bill(db, amount, reserve)
    start = time.monotonic()
    old = signal.signal(signal.SIGALRM, timeout)
    signal.setitimer(signal.ITIMER_REAL, reserve)
    try:
        result = operation()
    except BaseException as exc:
        duration = time.monotonic() - start
        bill(db, 0, min(duration, reserve) - reserve)
        if isinstance(exc, Stop) and exc.reason == 'timeout' and reserve < seconds:
            fail('approval_required', 'Cumulative per-paper transfer time reached its limit')
        raise
    finally:
        signal.setitimer(signal.ITIMER_REAL, 0)
        signal.signal(signal.SIGALRM, old)
    duration = time.monotonic() - start
    actual = len(result) if amount else 0
    bill(db, actual - amount, min(duration, reserve) - reserve)
    return result


def asset(db, key, folder, src, phase, req):
    name = req['path']
    row = db.execute('SELECT hash,bytes FROM assets WHERE plan=? AND src=? AND phase=? AND name=?',
                     (key, src, phase, name)).fetchone()
    path = inside(folder, 'staging', key, src, phase, name)
    return (path, *row) if row and path.is_file() and path.stat().st_size == row[1] else None


def reusable(db, key, folder, sid, req):
    row = db.execute(
        'SELECT name,hash,bytes FROM assets WHERE plan=? AND src=? AND phase=? AND request_key=?',
        (key, sid, 'pilot', request_key(req))).fetchone()
    if not row:
        return None
    path = inside(folder, 'staging', key, sid, 'pilot', row[0])
    return (path, *row[1:]) if path.is_file() and path.stat().st_size == row[2] else None


def estimate(plan, db, folder):
    key = digest(plan)
    used, elapsed = usage(db)
    new_bytes = new_seconds = requests = 0
    unknown_size = unknown_time = False
    for src in plan['sources']:
        rate_row = db.execute(
            'SELECT SUM(bytes),SUM(seconds) FROM assets WHERE src=? AND seconds>0 AND bytes>=65536',
            (src['id'], )).fetchone()
        rate = min(DEFAULT_RATE, rate_row[0] /
                   rate_row[1]) if rate_row[1] and rate_row[0] else DEFAULT_RATE
        pilots = {}
        for r in sorted(src['requests'], key=lambda x: x['phase'] != 'pilot'):
            if asset(db, key, folder, src['id'], r['phase'], r):
                continue
            request_id = request_key(r)
            if r['phase'] == 'bulk' and reusable(db, key, folder, src['id'], r):
                continue
            if r['phase'] == 'bulk' and request_id in pilots:
                # Count a full-file pilot once, but only rely on a documented bulk
                # estimate. A small pilot ceiling is not evidence of the full size.
                if r.get('estimated_bytes') is None:
                    unknown_size = True
                    unknown_time = True
                else:
                    difference = max(0, r['estimated_bytes'] - pilots[request_id])
                    new_bytes += difference
                    new_seconds += math.ceil(difference / rate)
                continue
            if r['phase'] == 'pilot':
                pilots[request_id] = r['estimated_bytes']
            requests += 1
            size = r.get('estimated_bytes')
            if size is None:
                unknown_size = True
                unknown_time |= r.get('estimated_seconds') is None
                size = 0
            new_bytes += size
            new_seconds += max(1, math.ceil(size / rate),
                               r.get('estimated_seconds') or 0) + src.get('pace_seconds', 1)
    max_bytes, max_seconds = limits(db, key)
    approval = db.execute('SELECT 1 FROM approvals WHERE plan=?', (key, )).fetchone()
    return {
        'paper_id': plan['paper_id'],
        'plan_sha256': key,
        'requests_remaining': requests,
        'used_bytes': used,
        'used_seconds': round(elapsed, 3),
        'estimated_total_bytes': None if unknown_size else used + new_bytes,
        'estimated_total_seconds': None if unknown_time else math.ceil(elapsed + new_seconds),
        'max_bytes': max_bytes,
        'max_seconds': max_seconds,
        'approval_required': ((unknown_size or unknown_time) and not approval)
        or used + new_bytes > max_bytes or elapsed + new_seconds > max_seconds
    }


def save_projection(db, plan, folder):
    data = estimate(plan, db, folder)
    with db:
        db.execute('INSERT OR REPLACE INTO latest VALUES (1,?,?)', (digest(plan), json.dumps(data)))
    return data


def download_budget(db=None, projection=None, local_only=False):
    used, elapsed = usage(db) if db is not None else (0, 0)
    limit_bytes, limit_seconds = initial_limits(db) if db is not None else (BYTE_LIMIT, SECOND_LIMIT)
    if projection is None and db is not None:
        saved = db.execute('SELECT data FROM latest WHERE id=1').fetchone()
        projection = json.loads(saved[0]) if saved else None
    projection = projection or {}
    est_bytes = projection.get('estimated_total_bytes')
    est_seconds = projection.get('estimated_total_seconds')
    approved = (db.execute('SELECT reference,bytes,seconds FROM approvals WHERE plan=?',
                           (projection.get('plan_sha256'), )).fetchone() if db is not None else None)
    note = (
        "Cumulative HTTP response-body bytes and transfer time, including pacing, pilots and retries. "
        "Interrupted reads retain conservative in-flight reservations. Projected time accounts for "
        "remaining request count, provider pacing and transfer rate.")
    if local_only:
        est_bytes, est_seconds = used, math.ceil(elapsed)
        note += ' All mandatory inputs are already available locally; no further transfer is planned.'
    elif not projection:
        note += ' No source plan with credible bounds has been assessed.'
    else:
        note += ' Acquisition plan ' + projection['plan_sha256'] + '.'
    return {
        'limit_bytes': limit_bytes,
        'limit_seconds': limit_seconds,
        'estimated_bytes': max(est_bytes, used) if est_bytes is not None else None,
        'estimated_seconds': max(est_seconds, math.ceil(elapsed)) if est_seconds is not None else None,
        'actual_bytes': used,
        'actual_seconds': round(elapsed, 3),
        'basis': note,
        'approval': {
            'reference': approved[0],
            'max_bytes': approved[1],
            'max_seconds': approved[2]
        } if approved else None
    }


def read_download_budget(root, pid, *, local_only=False):
    """Read ledger provenance for validation without creating or changing private job files."""
    path = inside(
        Path(root).resolve(), '.local', 'preparations', 'acquisition', paper_id(pid), 'usage.sqlite3')
    if not path.exists(): return download_budget(local_only=local_only)
    db = sqlite3.connect(path.as_uri() + '?mode=ro', uri=True)
    try:
        return download_budget(db, local_only=local_only)
    finally:
        db.close()


def accepted_file(root, pid, relative_path, sha256, bytes):
    """Return whether the exact project-local input has a durable acquisition acceptance receipt.

    The caller's physical-input validator separately verifies file bytes when needed.
    Read-only; returns False for a paper with no acquisition ledger.
    """
    project = Path(root).resolve()
    prefix = f'output/preparations/data/{paper_id(pid)}/'
    name = str(relative_path)
    if (not name.startswith(prefix) or '..' in Path(name).parts or str(Path(name)) != name
            or not re.fullmatch('[a-f0-9]{64}', str(sha256)) or not positive(bytes)):
        return False
    ledger = inside(project, '.local', 'preparations', 'acquisition', pid, 'usage.sqlite3')
    if not ledger.is_file(): return False
    db = sqlite3.connect(ledger.as_uri() + '?mode=ro', uri=True)
    try:
        if not db.execute(
                "SELECT 1 FROM sqlite_master WHERE type='table' AND name='accepted_files'").fetchone():
            return False
        return bool(
            db.execute('SELECT 1 FROM accepted_files WHERE path=? AND hash=? AND bytes=?',
                       (name, sha256, bytes)).fetchone())
    finally:
        db.close()


def parse_size(value):
    m = re.fullmatch(r'([1-9][0-9]*)(B|KB|MB|GB|TB)?', value.upper())
    if not m: raise argparse.ArgumentTypeError('Expected positive decimal bytes, e.g. 100GB')
    return int(m[1]) * 1000**{None: 0, 'B': 0, 'KB': 1, 'MB': 2, 'GB': 3, 'TB': 4}[m[2]]


class NoRedirect(HTTPRedirectHandler):

    def redirect_request(self, *args):
        return None


def public_destination(url):
    target = urlsplit(public_url(url))
    host = target.hostname.rstrip('.').lower()
    if host == 'localhost' or host.endswith(('.localhost', '.local', '.internal', '.localdomain')):
        fail('invalid_destination', 'Public acquisition cannot contact a local hostname')
    try:
        endpoints = socket.getaddrinfo(host, target.port or (443 if target.scheme == 'https' else 80),
                                       type=socket.SOCK_STREAM)
    except (socket.gaierror, PermissionError):
        fail('dns_unavailable',
             'Public source DNS lookup failed; check sandbox permissions or approved host runner')
    if not endpoints or any(not address.is_global or address.is_multicast
                            for address in (ipaddress.ip_address(entry[4][0].split('%')[0])
                                            for entry in endpoints)):
        fail('invalid_destination', 'Public acquisition cannot contact a non-public IP address')
    return target


class TLSReader(io.RawIOBase):
    """Give HTTPResponse a buffered stream of verified origin TLS plaintext."""

    def __init__(self, tunnel):
        self.tunnel = tunnel

    def readable(self):
        return True

    def readinto(self, buffer):
        return self.tunnel.exchange(lambda: self.tunnel.inner.read(len(buffer), buffer))

    def close(self):
        if not self.closed:
            self.tunnel.transport.close()
        super().close()


class TLSInTLS:
    """A TLS session to the origin inside an authenticated TLS forward proxy."""

    def __init__(self, transport, context, hostname):
        self.transport = transport
        self.incoming = ssl.MemoryBIO()
        self.outgoing = ssl.MemoryBIO()
        self.inner = context.wrap_bio(self.incoming, self.outgoing, server_hostname=hostname)
        self.reader_opened = False
        self.exchange(self.inner.do_handshake)

    def exchange(self, operation):
        while True:
            try:
                result = operation()
            except ssl.SSLWantReadError:
                self.flush_tls()
                block = self.transport.recv(65536)
                if not block:
                    if self.incoming.eof:
                        raise ssl.SSLEOFError('TLS proxy closed the origin stream')
                    self.incoming.write_eof()
                else:
                    self.incoming.write(block)
            except ssl.SSLWantWriteError:
                self.flush_tls()
            else:
                self.flush_tls()
                return result

    def flush_tls(self):
        while self.outgoing.pending:
            self.transport.sendall(self.outgoing.read())

    def sendall(self, data):
        remaining = memoryview(data)
        while remaining:
            written = self.exchange(lambda: self.inner.write(remaining))
            remaining = remaining[written:]

    def makefile(self, mode):
        if mode != 'rb' or self.reader_opened:
            raise ValueError('Expected one HTTP response stream')
        self.reader_opened = True
        return io.BufferedReader(TLSReader(self))

    def close(self):
        # After headers, the HTTPResponse file owns the underlying TLS transport.
        if not self.reader_opened:
            self.transport.close()


def tls_proxy_request(proxy, target, method, headers, body, credentials):
    context = ssl.create_default_context()
    raw = socket.create_connection((proxy.hostname, proxy.port or 443), SOCKET_TIMEOUT)
    try:
        tls = context.wrap_socket(raw, server_hostname=proxy.hostname)
    except BaseException:
        raw.close()
        raise
    try:
        upstream = http.client.HTTPConnection(proxy.hostname)
        auth = {'Proxy-Authorization': credentials} if credentials else {}
        upstream.set_tunnel(target.hostname, target.port or 443, headers=auth)
        upstream.sock = tls
        upstream._tunnel()
        origin = http.client.HTTPConnection(target.hostname, target.port or 443)
        origin.sock = TLSInTLS(tls, context, target.hostname)
        origin.request(method, (target.path or '/') + ('?' + target.query if target.query else ''),
                       body=body, headers={
                           **headers, 'Connection': 'close'
                       })
        return origin.getresponse()
    except BaseException:
        tls.close()
        raise


def open_remote(src, req):
    # Set the proxy on each request, including redirects. This avoids the implicit
    # NO_PROXY bypass of ProxyHandler and never falls back to a direct US request.
    proxy = None
    if src['region'] == 'us':
        proxy_value = os.environ.get('ACCTREPL_US_DATA_PROXY')
        if not proxy_value:
            fail('proxy_unavailable', 'Set ACCTREPL_US_DATA_PROXY before contacting this US source')
        proxy = urlsplit(proxy_value)
        if proxy.scheme not in ('http', 'https') or not proxy.hostname or proxy.path not in (
                '', '/') or proxy.query or proxy.fragment:
            fail('proxy_unavailable', 'ACCTREPL_US_DATA_PROXY needs an HTTP(S) forward-proxy address')
    agent = os.environ.get('ACCTREPL_DATA_USER_AGENT', 'acctrepl-preparation/1')
    sec_agent = os.environ.get('ACCTREPL_SEC_USER_AGENT', '').strip()
    method = req.get('method', 'GET')
    body = json.dumps(req['body'], allow_nan=False).encode() if 'body' in req else None
    headers = {'User-Agent': agent, 'Accept-Encoding': 'identity'}
    if body is not None:
        headers['Content-Type'] = 'application/json'
    if 'byte_range' in req:
        left, right = req['byte_range']
        headers['Range'] = f'bytes={left}-{right}'
    url = req['url']
    opener = build_opener(ProxyHandler({}), NoRedirect())
    for _ in range(6):
        target = public_destination(url)
        host = target.hostname.lower().rstrip('.')
        if not proxy and host.endswith(('.gov', '.mil')):
            fail('proxy_required', 'US redirect requires a reviewed US-proxy source plan')
        request_headers = headers
        if sec_agent and target.scheme == 'https' and (host == 'sec.gov' or host.endswith('.sec.gov')):
            if not all(' ' <= character <= '~' for character in sec_agent):
                fail('invalid_contact', 'ACCTREPL_SEC_USER_AGENT must contain printable ASCII on one line')
            request_headers = {**headers, 'User-Agent': sec_agent}
        request = Request(url, data=body, method=method, headers=request_headers)
        authorization = None
        if proxy:
            # urllib derives Host from request.host, which set_proxy replaces.
            request.add_unredirected_header('Host', request.host)
            proxy_address = proxy.netloc.rsplit('@', 1)[-1]
            request.set_proxy(proxy_address, proxy.scheme)
            if proxy.username is not None:
                credentials = f'{unquote(proxy.username)}:{unquote(proxy.password or "")}'.encode()
                authorization = 'Basic ' + base64.b64encode(credentials).decode()
                request.add_unredirected_header('Proxy-Authorization', authorization)
        try:
            if proxy and proxy.scheme == 'https' and target.scheme == 'https':
                response = tls_proxy_request(proxy, target, method, request_headers, body, authorization)
                if response.status >= 300:
                    raise HTTPError(url, response.status, 'HTTP error', response.headers, response)
                return response
            return opener.open(request, timeout=SOCKET_TIMEOUT)
        except HTTPError as err:
            code = err.code
            location = err.headers.get('Location')
            err.close()
            if code in (301, 302, 303, 307, 308) and location and (method == 'GET'
                                                                   or code in (307, 308)):
                url = public_url(urljoin(url, location))
                continue
            if code == 407:
                fail('proxy_unavailable', 'HTTP 407 from the configured proxy')
            if code in (401, 403, 451):
                fail('access_denied', f'HTTP {code}; verify official public access and provider policy')
            if code in (408, 425, 429) or code >= 500:
                fail('transient', f'HTTP {code}; check rate or service availability')
            fail('http_error', f'HTTP {code}; review the source locator')
        except (URLError, OSError, http.client.HTTPException) as err:
            reason = getattr(err, 'reason', err)
            if 'Tunnel connection failed: 407' in str(reason):
                fail('proxy_unavailable', 'The configured proxy requires authentication')
            if isinstance(reason, PermissionError):
                fail('permission_required', 'Network permissions prevented the request')
            if isinstance(reason, ssl.SSLError):
                fail('tls_error', 'The secure connection could not be verified')
            fail(
                'network_error', 'Check sandbox network permission and configured proxy connectivity'
                if proxy else 'Check sandbox network permission and source connectivity')
    fail('http_error', 'Too many redirects')


def transfer(plan, src, req, db, folder):
    key, sid, phase, name = digest(plan), src['id'], req['phase'], req['path']
    existing = asset(db, key, folder, sid, phase, req)
    if existing and file_sha(existing[0]) == existing[1]:
        return {
            'source_id': sid,
            'phase': phase,
            'path': str(existing[0]),
            'sha256': existing[1],
            'bytes': existing[2],
            'cached': True
        }
    dest = inside(folder, 'staging', key, sid, phase, name)
    dest.parent.mkdir(parents=True, exist_ok=True)
    reuse = reusable(db, key, folder, sid, req) if phase == 'bulk' else None
    duration = 0
    if reuse and file_sha(reuse[0]) == reuse[1]:
        path, h, size = reuse
        if req.get('sha256') is not None and h != req['sha256']:
            fail('unusable', 'Reused full-file pilot differs from the expected bulk checksum')
        if dest.exists(): dest.unlink()
        os.link(path, dest)
    else:
        start = time.monotonic()
        b, t = limits(db, key)
        u, spent = usage(db)
        if (req.get('estimated_bytes') or 0) + u > b or spent + src.get(
                'pace_seconds', 1) + (req.get('estimated_seconds') or 1) > t:
            fail('approval_required', 'This request estimate exceeds the remaining per-paper budget')
        pace = src.get('pace_seconds', 1)
        if pace:
            metered(db, key, 0, pace + 1, lambda: time.sleep(pace))
        with metered(db, key, 0, SOCKET_TIMEOUT + 1, lambda: open_remote(src, req)) as response:
            length = response.headers.get('Content-Length')
            expected = int(length) if length is not None and length.isdecimal() else None
            if length is not None and expected is None:
                fail('unusable', 'Invalid Content-Length')
            if req.get('byte_range') is not None:
                left, right = req['byte_range']
                m = re.fullmatch(r'bytes (\d+)-(\d+)/(\d+|\*)',
                                 response.headers.get('Content-Range', ''))
                if response.status != 206 or not m or (int(m[1]), int(m[2])) != (left, right):
                    fail('unusable', 'Provider did not honor the requested bounded range')
                if expected is not None and expected != right - left + 1:
                    fail('unusable', 'Range response length disagrees with its boundaries')
                expected = right - left + 1
            elif response.status != 200:
                fail('unusable', f'Expected a full HTTP 200 response; received {response.status}')
            if phase == 'pilot' and expected is not None and expected > req['estimated_bytes']:
                fail('estimate_exceeded',
                     'Pilot response exceeds its approved per-request byte estimate')
            if expected is not None and expected + u > b:
                fail('approval_required', 'Declared response length exceeds remaining per-paper bytes')
            size = 0
            hasher = hashlib.sha256()
            with tempfile.NamedTemporaryFile(dir=dest.parent, delete=False, prefix='.partial-') as out:
                temp = Path(out.name)
                try:
                    while expected is None or size < expected:
                        available = b - usage(db)[0]
                        n = min(CHUNK, expected - size if expected is not None else CHUNK, available)
                        if phase == 'pilot':
                            n = min(n, req['estimated_bytes'] - size + 1)
                        if n <= 0: fail('approval_required', 'Stream reached the per-paper byte limit')
                        data = metered(db, key, n, SOCKET_TIMEOUT + 1, lambda: response.read1(n))
                        if not data: break
                        if phase == 'pilot' and size + len(data) > req['estimated_bytes']:
                            fail('estimate_exceeded',
                                 'Streaming pilot exceeded its declared upper bound')
                        out.write(data)
                        hasher.update(data)
                        size += len(data)
                    if not size or (expected is not None and size != expected):
                        fail('unusable', 'Empty or incomplete response body')
                    h = hasher.hexdigest()
                    if 'sha256' in req and h != req['sha256']:
                        fail('unusable', 'Checksum disagrees with the source plan')
                    out.flush()
                    os.fsync(out.fileno())
                    os.replace(temp, dest)
                finally:
                    temp.unlink(missing_ok=True)
        duration = time.monotonic() - start
    with db:
        db.execute('INSERT OR REPLACE INTO assets VALUES (?,?,?,?,?,?,?,?)',
                   (key, sid, phase, name, request_key(req), h, size, duration))
    return {
        'source_id': sid,
        'phase': phase,
        'path': str(dest),
        'sha256': h,
        'bytes': size,
        'cached': bool(reuse)
    }


def pilot_reviewed(plan, db, folder, src):
    key = digest(plan)
    if not db.execute('SELECT 1 FROM pilot_review WHERE plan=? AND src=?', (key, src['id'])).fetchone():
        return False
    for req in src['requests']:
        if req['phase'] == 'pilot':
            entry = asset(db, key, folder, src['id'], 'pilot', req)
            if not entry or file_sha(entry[0]) != entry[1]:
                return False
    return True


def accept(root, plan, src, db, folder, note):
    key = digest(plan)
    for s in plan['sources']:
        if not pilot_reviewed(plan, db, folder, s) or any(not asset(db, key, folder, s['id'], 'bulk', r)
                                                          for r in s['requests']
                                                          if r['phase'] == 'bulk'):
            fail('incomplete', 'Finish and review all sources before accepting data')
    parent = inside(root, 'output', 'preparations', 'data', plan['paper_id'])
    parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    target = inside(parent, src['id'])
    files = []
    with tempfile.TemporaryDirectory(dir=parent, prefix='.acquisition-') as td:
        stage = Path(td) / 'source'
        stage.mkdir()
        for r in src['requests']:
            if r['phase'] != 'bulk': continue
            path, h, size = asset(db, key, folder, src['id'], 'bulk', r)
            if file_sha(path) != h: fail('unusable', 'Staged full input failed checksum validation')
            f = inside(target, r['path'])
            dst = inside(stage, r['path'])
            if target.exists():
                if not f.is_file() or file_sha(f) != h:
                    fail('conflict', 'A previously accepted source has different bytes')
            else:
                dst.parent.mkdir(parents=True, exist_ok=True)
                with path.open('rb') as source, dst.open('xb') as copied:
                    try:
                        fcntl.ioctl(copied.fileno(), 0x40049409, source.fileno())  # Linux FICLONE
                    except OSError:
                        shutil.copyfileobj(source, copied, length=CHUNK)
                if file_sha(dst) != h: fail('unusable', 'Accepted copy failed checksum verification')
            files.append({
                'source_id': src['id'],
                'path': str(f.relative_to(root)),
                'bytes': size,
                'sha256': h
            })
        if target.exists():
            if {f.relative_to(root).as_posix()
                    for f in target.rglob('*') if f.is_file()} != {f['path']
                                                                   for f in files}:
                fail('conflict', 'Previously accepted source has a different set of files')
        else:
            stage.rename(target)
    # Keep the receipt independent of staging and source-plan changes. A crash
    # between promotion and this transaction is recoverable by revalidating the
    # identical promoted directory. An existing receipt cannot be rewritten.
    with db:
        for item in files:
            row = db.execute('SELECT hash,bytes FROM accepted_files WHERE path=?',
                             (item['path'], )).fetchone()
            if row and row != (item['sha256'], item['bytes']):
                fail('conflict', 'Accepted input disagrees with the original private receipt')
            db.execute('INSERT OR IGNORE INTO accepted_files VALUES (?,?,?,?,?,?)',
                       (item['path'], item['sha256'], item['bytes'], key, src['id'], note))
    event(db, key, src['id'], 'bulk', 'accepted', note)
    return {'paper_id': plan['paper_id'], 'plan_sha256': key, 'files': files}


def command(args):
    root = args.root.resolve()
    if args.action == 'configure':
        if not positive(args.max_download_size) or not math.isfinite(
                args.max_download_hours) or args.max_download_hours <= 0:
            fail('invalid', 'Initial per-paper size and time limits must be positive')
        with session(root, args.paper) as (_, db):
            freeze_initial(db, args.max_download_size, math.ceil(args.max_download_hours * 3600))
            return download_budget(db)
    if args.action == 'budget':
        if not args.plan:
            return read_download_budget(root, args.paper, local_only=args.local_only)
        plan = read_plan(args.plan)
        if plan['paper_id'] != paper_id(args.paper): fail('invalid', 'Budget paper differs from plan')
        with session(root, args.paper) as (folder, db):
            return download_budget(db, estimate(plan, db, folder), args.local_only)
    if args.action == 'prune':
        with session(root, args.paper) as (folder, db):
            stage = inside(folder, 'staging')
            if stage.exists(): shutil.rmtree(stage)
            with db:
                db.execute('DELETE FROM pilot_review')
            event(db, '', '', '', 'pruned',
                  'Removed private staging; preserved the cumulative meter and accepted data')
            return {'paper_id': args.paper, 'staging_removed': True, 'used_bytes': usage(db)[0]}
    plan = read_plan(args.plan)
    key = digest(plan)
    with session(root, plan['paper_id']) as (folder, db):
        freeze_initial(db)
        if args.action == 'estimate': return save_projection(db, plan, folder)
        try:
            return plan_command(args, root, plan, key, folder, db)
        finally:
            save_projection(db, plan, folder)


def plan_command(args, root, plan, key, folder, db):
    if args.action == 'approve':
        b, t = args.max_bytes, args.max_seconds
        if not positive(b) or not positive(t) or not args.reference.strip():
            fail('invalid', 'Provide positive explicit limits and a user authorization reference')
        with db:
            db.execute('INSERT OR REPLACE INTO approvals VALUES (?,?,?,?)', (key, b, t, args.reference))
        event(db, key, '', '', 'approved', f'{b} bytes / {t} seconds; ' + args.reference)
        return estimate(plan, db, folder)
    sources = [s for s in plan['sources'] if getattr(args, 'source', None) in (None, s['id'])]
    if not sources: fail('invalid', 'Unknown source ID')
    if args.action == 'fetch':
        if args.phase == 'bulk':
            if not all(pilot_reviewed(plan, db, folder, s) for s in plan['sources']):
                fail('incomplete',
                     'Every required source needs a reviewed pilot before bulk acquisition')
        outputs = []
        for src in sources:
            if args.phase == 'bulk':
                e = estimate(plan, db, folder)
                if e['approval_required']:
                    fail(
                        'approval_required',
                        f"Projected cumulative consumption is {e['estimated_total_bytes']} bytes / {e['estimated_total_seconds']} seconds"
                    )
            for req in src['requests']:
                if req['phase'] != args.phase: continue
                try:
                    if args.phase == 'pilot' and 'byte_range' not in req and any(
                            request_key(r) == request_key(req)
                            for r in src['requests'] if r['phase'] == 'bulk'):
                        projection = estimate(plan, db, folder)
                        if projection['approval_required']:
                            fail(
                                'approval_required',
                                'Full-file pilot also serves as bulk input and exceeds the combined estimated budget'
                            )
                    outputs.append(transfer(plan, src, req, db, folder))
                except (http.client.HTTPException, OSError) as exc:
                    event(db, key, src['id'], args.phase, 'interrupted', type(exc).__name__)
                    fail(
                        'interrupted',
                        'Transfer or storage failed; inspect local capacity, permissions and connectivity'
                    )
                except Stop as exc:
                    event(db, key, src['id'], args.phase, exc.reason, str(exc))
                    raise
        return {'paper_id': plan['paper_id'], 'plan_sha256': key, 'files': outputs}
    src, = sources
    if not args.note.strip(): fail('invalid', 'Record the source-specific semantic validation')
    if args.action == 'pilot-ok':
        for req in src['requests']:
            if req['phase'] != 'pilot': continue
            got = asset(db, key, folder, src['id'], 'pilot', req)
            if not got or file_sha(got[0]) != got[1]:
                fail('incomplete', 'All pilot bodies must be downloaded and verified')
        with db:
            db.execute('INSERT OR REPLACE INTO pilot_review VALUES (?,?,?)', (key, src['id'], args.note))
        event(db, key, src['id'], 'pilot', 'reviewed', args.note)
        return {'source_id': src['id'], 'plan_sha256': key, 'pilot_review': args.note}
    return accept(root, plan, src, db, folder, args.note)


def main(argv=None):
    cli = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter, epilog="""
Example source plan (save as plan.json):
{"paper_id":"W123","sources":[{"id":"series","region":"us","size_basis":"Provider file size list, retrieved YYYY-MM-DD","requests":[
  {"phase":"pilot","url":"https://example.gov/data.csv","path":"head.csv","byte_range":[0,511],"estimated_bytes":512},
  {"phase":"bulk","url":"https://example.gov/data.csv","path":"series.csv","estimated_bytes":250000}]}]}

Run estimate, fetch --phase pilot, inspect payload, pilot-ok --source ID --note TEXT,
fetch --phase bulk, validate full coverage, then accept --source ID --note TEXT.
Use configure --paper ID --max-download-size 100GB --max-download-hours 12 to
freeze initial bounds before the first plan action. Use budget --paper ID to
export the preparation record download_budget, or add --local-only for a verified
local/deposit-only paper. Use null estimated_bytes for unknown bulk size; estimated
sizes for bulk need an evidence-backed size_basis on that request or source.
Commands for transfers take --plan PLAN. Use identical full GET
requests for small files to reuse pilot bytes. List the exact pages/partitions for
bulk. Public POST query requests may add method POST and a JSON body. Declare
provider pacing with pace_seconds on each source. Export ACCTREPL_US_DATA_PROXY
for us and ACCTREPL_DATA_USER_AGENT for contact-aware providers. Set
ACCTREPL_SEC_USER_AGENT privately to your organization and contact email for
HTTPS requests to sec.gov. Budget approvals require a prior explicit user decision.
""")
    cli.add_argument('--root', type=Path, default=ROOT)
    sub = cli.add_subparsers(dest='action', required=True)
    for name in ('estimate', 'fetch', 'pilot-ok', 'accept', 'approve', 'prune', 'configure', 'budget'):
        p = sub.add_parser(name)
        if name in ('prune', 'budget', 'configure'):
            p.add_argument('--paper', required=True)
            if name == 'configure':
                p.add_argument('--max-download-size', type=parse_size, default=BYTE_LIMIT,
                               help='combined response bytes (default: 100GB decimal)')
                p.add_argument('--max-download-hours', type=float, default=12,
                               help='combined transfer hours (default: 12)')
            elif name == 'budget':
                p.add_argument('--plan', type=Path)
                p.add_argument('--local-only', action='store_true')
            continue
        p.add_argument('--plan', type=Path, required=True)
        if name == 'fetch':
            p.add_argument('--phase', choices=('pilot', 'bulk'), required=True)
            p.add_argument('--source')
        elif name in ('pilot-ok', 'accept'):
            p.add_argument('--source', required=True)
            p.add_argument('--note', required=True)
        elif name == 'approve':
            p.add_argument('--max-bytes', type=int, required=True)
            p.add_argument('--max-seconds', type=int, required=True)
            p.add_argument('--reference', required=True)
    args = cli.parse_args(argv)
    try:
        result = command(args)
    except Stop as e:
        print(json.dumps({'error': e.reason, 'detail': str(e)}), file=sys.stderr)
        return 2
    except (ValueError, TypeError, KeyError, OSError, sqlite3.Error) as e:
        print(json.dumps({'error': 'invalid_or_local_error', 'detail': str(e)}), file=sys.stderr)
        return 2
    print(json.dumps(result, indent=2))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
