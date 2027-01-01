#!/usr/bin/env python3
"""Probe, acquire and verify one paper's public inputs under a persistent budget."""
import argparse
import base64
from contextlib import closing, contextmanager, nullcontext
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
from urllib.parse import parse_qsl, unquote, urljoin, urlsplit
from urllib.request import HTTPRedirectHandler, ProxyHandler, Request, build_opener

sys.path.insert(0, str(Path(__file__).resolve().parent))
from large_queue import download_slot, queue_status

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT))
from scripts import preparation_paths as paths

SERIAL_BYTES = 100_000_000_000
BYTE_LIMIT = 500_000_000_000
SECOND_LIMIT = 0  # No default elapsed-time ceiling. Socket timeouts still apply.
LEGACY_LIMITS = (100_000_000_000, 43_200)
CHUNK = 4 * 1024**2
SOCKET_TIMEOUT = 30
MAX_SEC_DEFERRALS = 8
DEFAULT_RATE = 256 * 1024
PAPER = re.compile(r'(?:W[0-9]+|jar-[a-f0-9]{12})\Z')
SOURCE = re.compile(r'[A-Za-z0-9][A-Za-z0-9_-]{0,127}\Z')


class Stop(Exception):

    def __init__(self, reason, detail):
        self.reason = reason
        super().__init__(detail)


class RetryableSecGatewayError(Stop):
    """A reviewed bulk GET failed at the gateway before a filing body was read."""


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
    if url.hostname.rstrip('.').lower() == 'api.census.gov' and any(
            name.lower() == 'key' for name, _ in parse_qsl(url.query, keep_blank_values=True)):
        fail('invalid', 'Keep Census keys out of URLs. Use census_key_from_env instead')
    return value


def census_request(src, req):
    """Restrict key use to direct public Census table queries with no redirects."""
    if 'census_key_from_env' not in req:
        return False
    url = urlsplit(public_url(req['url']))
    fields = [name for name, _ in parse_qsl(url.query, keep_blank_values=True)]
    if (req['census_key_from_env'] is not True or src['region'] != 'us'
            or url.scheme != 'https' or url.netloc != 'api.census.gov'
            or not re.fullmatch(r'/data/[0-9]{4}/(?:acs/acs[15]|dec/sf[13])', url.path)
            or sorted(fields) not in (['for', 'get'], ['for', 'get', 'in'])
            or req.get('method', 'GET') != 'GET' or 'body' in req
            or req.get('accept_media_type') != 'application/json'
            or req.get('http_content_encoding', 'identity') != 'identity'
            or 'byte_range' in req or 'range_chunk_bytes' in req):
        fail('invalid', 'Census key use requires a direct US HTTPS Census ACS or SF table GET '
             'with get, for and optional in, and an uncompressed application/json response')
    return True


def census_key():
    value = os.environ.get('ACCTREPL_CENSUS_API_KEY', '').strip()
    if not re.fullmatch(r'[a-zA-Z0-9]{12,128}', value):
        fail('access_denied', 'Set ACCTREPL_CENSUS_API_KEY privately before contacting Census')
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
        directories = {'pilot': set(), 'bulk': set()}
        for req in src['requests']:
            phase, name = req['phase'], req['path']
            if phase not in by_phase or not isinstance(
                    name, str) or not name or name.startswith('/') or '\\' in name or any(
                        x in ('', '.', '..') for x in name.split('/')):
                fail('invalid', 'Invalid phase or relative asset path')
            parents = [name[:i] for i, char in enumerate(name) if char == '/']
            if name in by_phase[phase] or name in directories[phase] or any(
                    parent in by_phase[phase] for parent in parents):
                fail('invalid', 'Asset paths overlap within a source and phase')
            by_phase[phase].add(name)
            directories[phase].update(parents)
            target = urlsplit(public_url(req['url']))
            census_request(src, req)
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
            if 'accept_media_type' in req and (method != 'GET' or req['accept_media_type'] not in (
                    'text/html', 'text/csv', 'application/json', 'application/pdf')):
                fail('invalid', 'Use an approved media type on a GET request')
            interval = req.get('byte_range')
            encoding = req.get('http_content_encoding', 'identity')
            if encoding not in ('identity', 'gzip') or (
                    encoding == 'gzip' and (method != 'GET' or interval is not None)):
                fail('invalid', 'Request identity, or gzip for a complete GET')
            if 'byte_range' in req and (phase != 'pilot' or method != 'GET'
                                         or not isinstance(interval, list) or len(interval) != 2 or any(
                                             type(x) is not int
                                             for x in interval) or not 0 <= interval[0] <= interval[1]):
                fail('invalid', 'A byte_range is an inclusive pair for a pilot GET')
            if 'range_chunk_bytes' in req:
                chunk = req['range_chunk_bytes']
                if (target.scheme != 'https' or method != 'GET' or interval is not None
                        or encoding != 'identity' or not positive(size) or not positive(chunk)
                        or not 1024**2 <= chunk <= 64 * 1024**2 or size <= chunk or size > 10000 * chunk):
                    fail('invalid', 'A segmented download needs an exact whole-file size and 1–64 MiB '
                         'chunks for a complete identity-encoded HTTPS GET (2–10000 parts)')
            if 'sha256' in req and not re.fullmatch('[0-9a-f]{64}', req['sha256']):
                fail('invalid', 'Invalid expected SHA-256')
            if 'reuse_from' in req:
                previous = req['reuse_from']
                if (interval is not None or 'sha256' not in req or not isinstance(previous, dict)
                        or set(previous) != {'paper_id','source_id'}
                        or not isinstance(previous['source_id'], str) or not SOURCE.fullmatch(previous['source_id'])):
                    fail('invalid', 'Local reuse requires a complete file checksum and an accepted paper and source ID')
                paper_id(previous['paper_id'])
            if 'cached_bulk_from' in req:
                previous = req['cached_bulk_from']
                if (method != 'GET' or interval is not None or 'sha256' not in req or 'reuse_from' in req
                        or not isinstance(previous, dict)
                        or set(previous) != {'paper_id', 'source_id', 'plan_sha256'}
                        or not isinstance(previous['source_id'], str) or not SOURCE.fullmatch(previous['source_id'])
                        or not isinstance(previous['plan_sha256'], str)
                        or not re.fullmatch('[0-9a-f]{64}', previous['plan_sha256'])):
                    fail('invalid', 'Offline bulk cache requires a full GET, checksum and pinned paper, source and plan')
                paper_id(previous['paper_id'])
        if not all(by_phase.values()):
            fail('invalid', 'Each source needs a pilot and a bulk request')
    return plan


def request_key(req):
    identity = {
        'url': req['url'],
        'method': req.get('method', 'GET'),
        'body': req.get('body'),
        'byte_range': req.get('byte_range')
    }
    if req.get('http_content_encoding') == 'gzip':
        identity['http_content_encoding'] = 'gzip'
    if 'accept_media_type' in req:
        identity['accept_media_type'] = req['accept_media_type']
    # Segmentation changes transport only. The receipt identifies a whole file.
    return digest(identity)


@contextmanager
def session(root, pid):
    folder = inside(paths.transfers(root), 'acquisition', paper_id(pid))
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
                CREATE TABLE IF NOT EXISTS paper_scope (id INTEGER PRIMARY KEY, bytes INTEGER NOT NULL, seconds INTEGER, reference TEXT NOT NULL);
                CREATE TABLE IF NOT EXISTS range_sizes (plan TEXT, src TEXT, phase TEXT, name TEXT,
                    total_bytes INTEGER NOT NULL, PRIMARY KEY(plan,src,phase,name));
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
    if (existing == LEGACY_LIMITS and byte_cap is None
            and not db.execute("SELECT 1 FROM events WHERE event='configured' LIMIT 1").fetchone()):
        with db:
            db.execute('UPDATE initial_cap SET bytes=?,seconds=? WHERE id=1', (BYTE_LIMIT, SECOND_LIMIT))
        event(db, '', '', '', 'policy_updated', 'Applied size-only defaults to the previous standard budget')
        return
    if existing and byte_cap is not None and (byte_cap, second_cap) != existing:
        fail('frozen_limits',
             'Initial per-paper limits are fixed; use explicit plan-specific operator approval')
    if not existing:
        with db:
            db.execute('INSERT INTO initial_cap VALUES (1,?,?)',
                       (byte_cap if byte_cap is not None else BYTE_LIMIT,
                        second_cap if second_cap is not None else SECOND_LIMIT))
    if byte_cap is not None:
        event(db, '', '', '', 'configured', 'Explicit initial per-paper limits')


def limits(db, key):
    row = db.execute('SELECT bytes,seconds FROM approvals WHERE plan=?', (key, )).fetchone()
    if row:
        return row
    size, seconds = initial_limits(db)
    return min(size, BYTE_LIMIT), seconds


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
    if used + amount > byte_limit or (time_limit and elapsed >= time_limit):
        fail('approval_required', 'The combined per-paper acquisition budget is exhausted')
    reserve = min(seconds, time_limit - elapsed) if time_limit else seconds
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
    if not row:
        return None
    path = inside(folder, 'staging', key, src, phase, name)
    return (path, *row) if path.is_file() and path.stat().st_size == row[1] else None


def reusable(db, key, folder, sid, req):
    row = db.execute(
        'SELECT name,hash,bytes FROM assets WHERE plan=? AND src=? AND phase=? AND request_key=?',
        (key, sid, 'pilot', request_key(req))).fetchone()
    if not row:
        return None
    path = inside(folder, 'staging', key, sid, 'pilot', row[0])
    return (path, *row[1:]) if path.is_file() and path.stat().st_size == row[2] else None


def receipt_names(pid, tail):
    return tuple((base / pid / tail).as_posix() for base in (paths.HANDOFF_DATA, paths.LEGACY_DATA))


def accepted_copy(root, folder, req):
    previous = req.get('reuse_from')
    if not previous:
        return None
    donor, source = previous['paper_id'], previous['source_id']
    names = receipt_names(donor, Path(source, req['path']))
    path = paths.locate(root, donor, names[0])
    ledger = inside(folder.parent, donor, 'usage.sqlite3')
    if not path.is_file() or not ledger.is_file():
        return None
    db = sqlite3.connect(ledger.as_uri() + '?mode=ro', uri=True)
    try:
        row = db.execute(
            """SELECT f.hash, f.bytes FROM accepted_files f JOIN assets a
               ON a.plan=f.plan AND a.src=f.src AND a.hash=f.hash AND a.bytes=f.bytes
               WHERE f.path IN (?,?) AND f.src=? AND f.hash=? AND a.phase='bulk' AND a.name=? AND a.request_key=?""",
            (*names, source, req['sha256'], req['path'], request_key(req))).fetchone()
    finally:
        db.close()
    if row and path.stat().st_size == row[1] and file_sha(path) == row[0]:
        return (path, *row)
    return None


def cached_bulk(folder, req):
    """Recover a complete response from an interrupted batch. No source acceptance transfers."""
    ref = req.get('cached_bulk_from')
    if not ref:
        return None
    donor, source, plan = ref['paper_id'], ref['source_id'], ref['plan_sha256']
    ledger = inside(folder.parent, donor, 'usage.sqlite3')
    path = inside(folder.parent, donor, 'staging', plan, source, 'bulk', req['path'])
    if not path.is_file() or not ledger.is_file():
        return None
    db = sqlite3.connect(ledger.as_uri() + '?mode=ro', uri=True)
    try:
        row = db.execute(
            """SELECT hash,bytes FROM assets WHERE plan=? AND src=? AND phase='bulk' AND name=?
               AND hash=? AND request_key=? AND bytes>0
               AND EXISTS (SELECT 1 FROM events WHERE plan=? AND src=? AND phase='pilot' AND event='reviewed')""",
            (plan, source, req['path'], req['sha256'], request_key(req), plan, source)).fetchone()
    finally:
        db.close()
    if row and path.stat().st_size == row[1] and file_sha(path) == row[0]:
        return (path, *row)
    return None


def estimate(root, plan, db, folder):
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
            if accepted_copy(root, folder, r) or cached_bulk(folder, r):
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
            size = r.get('estimated_bytes')
            parts = math.ceil(size / r['range_chunk_bytes']) if 'range_chunk_bytes' in r else 1
            requests += parts
            if size is None:
                unknown_size = True
                unknown_time |= r.get('estimated_seconds') is None
                size = 0
            new_bytes += size
            transfer_seconds = max(1, math.ceil(size / rate), r.get('estimated_seconds') or 0)
            new_seconds += transfer_seconds + parts * src.get('pace_seconds', 1) + (parts - 1)
    max_bytes, max_seconds = limits(db, key)
    approval = db.execute('SELECT 1 FROM approvals WHERE plan=?', (key, )).fetchone()
    scope = (db.execute('SELECT bytes,seconds FROM paper_scope WHERE id=1').fetchone()
             if db.execute("SELECT 1 FROM sqlite_master WHERE name='paper_scope' AND type='table'").fetchone()
             else None)
    plan_bytes = None if unknown_size else used + new_bytes
    plan_seconds = None if unknown_time else math.ceil(elapsed + new_seconds)
    routing_bytes = max(used + new_bytes, scope[0] if scope else 0)
    routing_seconds = max(elapsed + new_seconds, (scope[1] or 0) if scope else 0)
    requires_approval = bool((unknown_size and not approval) or routing_bytes > max_bytes
                             or (max_seconds and ((unknown_time and not approval) or routing_seconds > max_seconds)))
    if unknown_size:
        routing_bytes = max(routing_bytes, max_bytes)
    return {
        'paper_id': plan['paper_id'],
        'plan_sha256': key,
        'requests_remaining': requests,
        'used_bytes': used,
        'used_seconds': round(elapsed, 3),
        'estimated_total_bytes': None if unknown_size else routing_bytes,
        'estimated_total_seconds': None if unknown_time else math.ceil(routing_seconds),
        'plan_total_bytes': plan_bytes,
        'plan_total_seconds': plan_seconds,
        'paper_scope_bytes': scope[0] if scope else None,
        'max_bytes': max_bytes,
        'max_seconds': max_seconds,
        'approval_required': requires_approval,
        'download_route': ('approval_required' if requires_approval else
                           'large_queue' if routing_bytes >= SERIAL_BYTES else 'direct')
    }


def save_projection(root, db, plan, folder):
    data = estimate(root, plan, db, folder)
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
    path = inside(paths.transfers(root), 'acquisition', paper_id(pid), 'usage.sqlite3')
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
    try:
        tail = paths.file_tail(pid, str(relative_path))
    except ValueError:
        return False
    if not re.fullmatch('[a-f0-9]{64}', str(sha256)) or not positive(bytes):
        return False
    ledger = inside(paths.transfers(root), 'acquisition', pid, 'usage.sqlite3')
    if not ledger.is_file(): return False
    db = sqlite3.connect(ledger.as_uri() + '?mode=ro', uri=True)
    try:
        if not db.execute(
                "SELECT 1 FROM sqlite_master WHERE type='table' AND name='accepted_files'").fetchone():
            return False
        return bool(
            db.execute('SELECT 1 FROM accepted_files WHERE path IN (?,?) AND hash=? AND bytes=?',
                       (*receipt_names(pid, tail), sha256, bytes)).fetchone())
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


def open_remote(src, req, check_pause=None):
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
    headers = {'User-Agent': agent, 'Accept-Encoding': req.get('http_content_encoding', 'identity')}
    if 'accept_media_type' in req:
        headers['Accept'] = req['accept_media_type']
    if body is not None:
        headers['Content-Type'] = 'application/json'
    if 'byte_range' in req:
        left, right = req['byte_range']
        headers['Range'] = f'bytes={left}-{right}'
    url = req['url']
    use_census_key = census_request(src, req)
    opener = build_opener(ProxyHandler({}), NoRedirect())
    for _ in range(6):
        if check_pause:
            check_pause()
        target = public_destination(url)
        if use_census_key:
            # Only the in-memory origin request includes the key. Do not mutate
            # the plan, the cache identity or the public URL in a receipt.
            wire_url = url + '&key=' + census_key()
            target = urlsplit(wire_url)
        else:
            wire_url = url
        if 'range_chunk_bytes' in req and target.scheme != 'https':
            fail('invalid', 'Segmented transfers require HTTPS on every redirect')
        host = target.hostname.lower().rstrip('.')
        if not proxy and host.endswith(('.gov', '.mil')):
            fail('proxy_required', 'US redirect requires a reviewed US-proxy source plan')
        request_headers = headers
        sec_https = target.scheme == 'https' and (host == 'sec.gov' or host.endswith('.sec.gov'))
        if sec_agent and sec_https:
            if not all(' ' <= character <= '~' for character in sec_agent):
                fail('invalid_contact', 'ACCTREPL_SEC_USER_AGENT must contain printable ASCII on one line')
            request_headers = {**headers, 'User-Agent': sec_agent}
        request = Request(wire_url, data=body, method=method, headers=request_headers)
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
            else:
                response = opener.open(request, timeout=SOCKET_TIMEOUT)
            if 'range_chunk_bytes' in req:
                # Pin the final resource as well as its strong validator, without logging either.
                response.segment_resource = url
            return response
        except HTTPError as err:
            code = err.code
            location = err.headers.get('Location')
            retry_after = err.headers.get('Retry-After')
            err.close()
            if use_census_key and 300 <= code < 400:
                fail('access_denied', 'Census table query redirected. Verify access and the API endpoint')
            if code in (301, 302, 303, 307, 308) and location and (method == 'GET'
                                                                   or code in (307, 308)):
                url = public_url(urljoin(url, location))
                continue
            if code == 407:
                fail('proxy_unavailable', 'HTTP 407 from the configured proxy')
            if code in (401, 403, 451):
                fail('access_denied', f'HTTP {code}; verify official public access and provider policy')
            if (sec_https and req.get('phase') == 'bulk' and method == 'GET'
                    and code in (502, 504) and retry_after is None):
                raise RetryableSecGatewayError('transient', f'HTTP {code} from the SEC filing gateway')
            if code in (408, 425, 429) or code >= 500:
                fail('transient', f'HTTP {code}; check rate or service availability')
            fail('http_error', f'HTTP {code}; review the source locator')
        except (URLError, OSError, http.client.HTTPException) as err:
            reason = getattr(err, 'reason', err)
            tunnel = re.match(r'^Tunnel connection failed: (\d{3})(?: |$)', str(reason))
            if tunnel and tunnel[1] == '407':
                fail('proxy_unavailable', 'The configured proxy requires authentication')
            if isinstance(reason, PermissionError):
                fail('permission_required', 'Network permissions prevented the request')
            if isinstance(reason, ssl.SSLError):
                fail('tls_error', 'The secure connection could not be verified')
            # The exception text may contain private URLs or credentials. Keep
            # only the failure category and never retry a partially read body.
            kind = ('proxy tunnel HTTP ' + tunnel[1] if tunnel else
                    type(reason).__name__ if isinstance(reason, BaseException) else 'connection error')
            interrupted = (tunnel[1] in ('502', '504') if tunnel else
                           isinstance(reason, (ConnectionResetError, http.client.RemoteDisconnected,
                                               TimeoutError)))
            if sec_https and req.get('phase') == 'bulk' and method == 'GET' and interrupted:
                raise RetryableSecGatewayError('network_error', f'SEC connection interrupted ({kind})') from None
            destination = 'configured proxy' if proxy else 'source'
            fail('network_error', f'Check sandbox network permission and {destination} connectivity ({kind})')
    fail('http_error', 'Too many redirects')


def open_metered(db, key, src, req, check_pause):
    delays = iter((5, 20))
    while True:
        check_pause()
        try:
            return metered(db, key, 0, SOCKET_TIMEOUT + 1, lambda: open_remote(src, req, check_pause))
        except RetryableSecGatewayError as error:
            delay = next(delays, None)
            if delay is None:
                raise
            delay = max(delay, src.get('pace_seconds', 1))
            event(db, key, src['id'], req['phase'], 'gateway_retry',
                  f'{error} for {req["path"]}. Retrying the same request after {delay} seconds.')
            check_pause()
            metered(db, key, 0, delay + 1, lambda: time.sleep(delay))


def response_size(response, req):
    range_total = None
    if 'accept_media_type' in req:
        media_type = response.headers.get('Content-Type', '').partition(';')[0].strip().lower()
        if media_type != req['accept_media_type']:
            fail('unusable', 'Provider did not serve the requested media type')
    if req.get('http_content_encoding') == 'gzip' and response.headers.get(
            'Content-Encoding', '').strip().lower() != 'gzip':
        fail('unusable', 'Provider did not serve the requested gzip representation')
    length = response.headers.get('Content-Length')
    expected = int(length) if length is not None and length.isdecimal() else None
    if length is not None and expected is None:
        fail('unusable', 'Invalid Content-Length')
    if req.get('byte_range') is not None:
        left, right = req['byte_range']
        m = re.fullmatch(r'bytes (\d+)-(\d+)/(\d+|\*)',
                         response.headers.get('Content-Range', ''))
        if response.status != 206 or not m or (int(m[1]), int(m[2])) != (left, right):
            detail = f'Provider did not honor the requested bounded range (HTTP {response.status}).'
            if response.status == 200 and expected is not None:
                detail += f' The full response declared {expected} bytes in Content-Length.'
            fail('unusable', detail + ' No response body was read.')
        if m[3] != '*':
            range_total = int(m[3])
            if range_total <= right or range_total > 2**63-1:
                fail('unusable', 'Invalid complete representation size in Content-Range')
        if expected is not None and expected != right - left + 1:
            fail('unusable', 'Range response length disagrees with its boundaries')
        expected = right - left + 1
    elif response.status != 200:
        fail('unusable', f'Expected a full HTTP 200 response; received {response.status}')
    return expected, range_total


def request_parts(req):
    chunk = req.get('range_chunk_bytes')
    if not chunk:
        yield req
        return
    total = req['estimated_bytes']
    for start in range(0, total, chunk):
        yield {**req, 'byte_range': [start, min(start + chunk, total) - 1]}


def segment_identity(response, req, total):
    """Accept strictly framed pieces of the same version at the same final URL."""
    headers = response.headers
    if (total != req['estimated_bytes'] or 'Transfer-Encoding' in headers
            or any(len(headers.get_all(field, [])) != 1
                   for field in ('Content-Length', 'Content-Range', 'ETag'))
            or any(value.strip().lower() != 'identity' for value in headers.get_all('Content-Encoding', []))):
        fail('unusable', 'Segment size, identity encoding or response framing changed')
    tag = headers['ETag'].strip()
    if not re.fullmatch(r'"[!#-~]{1,256}"', tag):
        fail('unusable', 'Segmented downloads require a strong ETag')
    return response.segment_resource, tag


def download_file(db, key, src, req, dest, check_pause, b, direct_ceiling):
    """One receipt per complete file. Discard any partial data on failure."""
    phase = req['phase']
    pace = src.get('pace_seconds', 1)
    segmented = 'range_chunk_bytes' in req
    secret = census_key().encode('ascii') if census_request(src, req) else None
    tail = b''
    identity = None
    total_size = 0
    hasher = hashlib.sha256()
    with tempfile.NamedTemporaryFile(dir=dest.parent, delete=False, prefix='.partial-') as out:
        temp = Path(out.name)
        try:
            for part in request_parts(req):
                check_pause()
                if pace:
                    metered(db, key, 0, pace + 1, lambda: time.sleep(pace))
                with open_metered(db, key, src, part, check_pause) as response:
                    expected, range_total = response_size(response, part)
                    if segmented:
                        current = segment_identity(response, part, range_total)
                        if identity is not None and current != identity:
                            fail('unusable', 'Segmented download changed resource or ETag')
                        identity = current
                    u, _ = usage(db)
                    if phase == 'pilot' and expected is not None and expected > req['estimated_bytes']:
                        fail('estimate_exceeded',
                             f'Pilot response exceeds its approved per-request byte estimate. HTTP {response.status} '
                             f'declared {expected} bytes in Content-Length against a {req["estimated_bytes"]}-byte cap. '
                             'No response body was read.')
                    if direct_ceiling and expected is not None and expected + u > b:
                        fail('estimate_exceeded', 'The observed response reaches the shared-queue threshold. Re-estimate and submit the larger scope.')
                    if expected is not None and expected + u > b:
                        fail('approval_required', 'Declared response length exceeds remaining per-paper bytes')
                    size = 0
                    while expected is None or size < expected:
                        check_pause()
                        available = b - usage(db)[0]
                        n = min(CHUNK, expected - size if expected is not None else CHUNK, available)
                        if phase == 'pilot':
                            n = min(n, req['estimated_bytes'] - total_size - size + 1)
                        if n <= 0:
                            if direct_ceiling:
                                fail('estimate_exceeded', 'The stream reached the shared-queue threshold. Re-estimate before retrying.')
                            fail('approval_required', 'Stream reached the per-paper byte limit')
                        data = metered(db, key, n, SOCKET_TIMEOUT + 1, lambda: response.read1(n))
                        check_pause()
                        if not data: break
                        if phase == 'pilot' and total_size + size + len(data) > req['estimated_bytes']:
                            fail('estimate_exceeded',
                                 'Streaming pilot exceeded its declared upper bound')
                        if secret:
                            if secret in tail + data:
                                fail('unusable', 'Census response included a private value')
                            tail = (tail + data)[1 - len(secret):]
                        out.write(data)
                        hasher.update(data)
                        size += len(data)
                    if not size or (expected is not None and size != expected):
                        fail('unusable', 'Empty or incomplete response body')
                    total_size += size
            if segmented and total_size != req['estimated_bytes']:
                fail('unusable', 'Incomplete segmented download')
            h = hasher.hexdigest()
            if 'sha256' in req and h != req['sha256']:
                fail('unusable', 'Checksum disagrees with the source plan')
            out.flush()
            os.fsync(out.fileno())
            os.replace(temp, dest)
        finally:
            temp.unlink(missing_ok=True)
    return total_size, h, range_total if not segmented else None


def transfer(root, key, src, req, db, folder, *, serialized, offline=False):
    sid, phase, name = src['id'], req['phase'], req['path']
    existing = asset(db, key, folder, sid, phase, req)
    if existing and file_sha(existing[0]) == existing[1]:
        receipt = {
            'source_id': sid,
            'phase': phase,
            'path': str(existing[0]),
            'sha256': existing[1],
            'bytes': existing[2],
            'cached': True
        }
        length = db.execute('SELECT total_bytes FROM range_sizes WHERE plan=? AND src=? AND phase=? AND name=?',
                            (key, sid, phase, name)).fetchone()
        if length:
            receipt['range_total_bytes'] = length[0]
        return receipt
    dest = inside(folder, 'staging', key, sid, phase, name)
    dest.parent.mkdir(parents=True, exist_ok=True)
    reuse = reusable(db, key, folder, sid, req) if phase == 'bulk' else None
    donor = (accepted_copy(root, folder, req) or cached_bulk(folder, req)) if not reuse else None
    reuse = reuse or donor
    duration = 0
    range_total = None
    if reuse and file_sha(reuse[0]) == reuse[1]:
        path, h, size = reuse
        if 'range_chunk_bytes' in req and size != req['estimated_bytes']:
            fail('unusable', 'Reused file differs from the exact segmented file size')
        if phase == 'pilot' and size > req['estimated_bytes']:
            fail('estimate_exceeded', 'Local file exceeds the pilot size bound')
        if req.get('sha256') is not None and h != req['sha256']:
            fail('unusable', 'Reused full-file pilot differs from the expected bulk checksum')
        if donor:
            with tempfile.NamedTemporaryFile(dir=dest.parent, prefix='.partial-', delete=False) as copied:
                temporary = Path(copied.name)
                try:
                    with path.open('rb') as original:
                        shutil.copyfileobj(original, copied, length=CHUNK)
                    copied.flush()
                    os.fsync(copied.fileno())
                    if file_sha(temporary) != h:
                        fail('unusable', 'Verified local copy changed while being read')
                    os.replace(temporary, dest)
                finally:
                    temporary.unlink(missing_ok=True)
        else:
            if dest.exists(): dest.unlink()
            os.link(path, dest)
    elif offline or 'cached_bulk_from' in req or (phase == 'pilot' and 'reuse_from' in req):
        fail('unavailable_locally', 'Offline request has no matching verified local file')
    else:
        start = time.monotonic()
        b, t = limits(db, key)
        direct_ceiling = not serialized and b >= SERIAL_BYTES
        if direct_ceiling:
            b = SERIAL_BYTES - 1
        u, spent = usage(db)
        if (req.get('estimated_bytes') or 0) + u > b or (t and spent + src.get(
                'pace_seconds', 1) + (req.get('estimated_seconds') or 1) > t):
            fail('approval_required', 'This request estimate exceeds the remaining per-paper budget')
        def check_pause():
            check_operator_pause(root, folder.name)

        size, h, range_total = download_file(db, key, src, req, dest, check_pause, b, direct_ceiling)
        duration = time.monotonic() - start
    with db:
        db.execute('INSERT OR REPLACE INTO assets VALUES (?,?,?,?,?,?,?,?)',
                   (key, sid, phase, name, request_key(req), h, size, duration))
        db.execute('DELETE FROM range_sizes WHERE plan=? AND src=? AND phase=? AND name=?', (key,sid,phase,name))
        if range_total is not None:
            db.execute('INSERT INTO range_sizes VALUES (?,?,?,?,?)', (key,sid,phase,name,range_total))
    receipt = {
        'source_id': sid,
        'phase': phase,
        'path': str(dest),
        'sha256': h,
        'bytes': size,
        'cached': bool(reuse)
    }
    if range_total is not None:
        receipt['range_total_bytes'] = range_total
    return receipt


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


def source_manifest(root, pid, sid):
    """Treat staged handoff and scratch as one accepted source after a partial move."""
    names = set()
    exists = False
    directories = (inside(root, paths.HANDOFF_DATA, pid, sid),
                   inside(paths.scratch(root), 'accepted', pid, sid),
                   inside(root, paths.LEGACY_DATA, pid, sid))
    for directory in directories:
        if not directory.exists():
            continue
        if not directory.is_dir():
            fail('conflict', 'An accepted source path is not a directory')
        exists = True
        for path in directory.rglob('*'):
            if path.is_symlink():
                fail('conflict', 'Symlink in accepted source directory')
            if path.is_file():
                names.add(path.relative_to(directory).as_posix())
    return exists, names


def accept(root, plan, src, db, folder, note):
    key = digest(plan)
    pid, sid = plan['paper_id'], src['id']
    requests = [r for r in src['requests'] if r['phase'] == 'bulk']
    exists, inventory = source_manifest(root, pid, sid)
    if exists and inventory != {r['path'] for r in requests}:
        fail('conflict', 'Previously accepted source has a different set of files')

    # The immutable receipt survives pruning pilots/staging and moving the baseline subset.
    prior = {}
    for name, h, size, prior_key in db.execute(
            'SELECT path,hash,bytes,plan FROM accepted_files WHERE src=?', (sid,)):
        tail = paths.file_tail(pid, name)
        if tail in prior and prior[tail][:2] != (h, size):
            fail('conflict', 'Accepted input has conflicting private receipts')
        prior[tail] = (h, size, prior_key)
    # Different reviewed plans can accept the same source without replacing its first receipt.
    previously_reviewed = db.execute(
        "SELECT 1 FROM events WHERE plan=? AND src=? AND phase='bulk' AND event='accepted' LIMIT 1",
        (key, sid)).fetchone() is not None
    previous = all(Path(sid, req['path']) in prior for req in requests) and (
        previously_reviewed or all(prior[Path(sid, req['path'])][2] == key for req in requests))
    if not previous:
        for s in plan['sources']:
            if not pilot_reviewed(plan, db, folder, s) or any(
                    not asset(db, key, folder, s['id'], 'bulk', r)
                    for r in s['requests'] if r['phase'] == 'bulk'):
                fail('incomplete', 'Finish and review all sources before accepting data')

    paper_dir = inside(paths.scratch(root), 'accepted', pid)
    target = inside(paper_dir, sid)
    files = []
    if not exists:
        if previous:
            fail('conflict', 'The previously accepted data are missing')
        paper_dir.mkdir(parents=True, exist_ok=True, mode=0o700)
    temporary = nullcontext(None) if exists else tempfile.TemporaryDirectory(dir=paper_dir, prefix='.acquisition-')
    with temporary as td:
        stage = Path(td) / 'source' if td else None
        if stage:
            stage.mkdir()
        for req in requests:
            tail = Path(sid, req['path'])
            name = receipt_names(pid, tail)[0]
            local = paths.locate(root, pid, name)
            if previous:
                h, size, _ = prior[tail]
            else:
                path, h, size = asset(db, key, folder, sid, 'bulk', req)
                if file_sha(path) != h:
                    fail('unusable', 'Staged full input failed checksum validation')
            if tail in prior and prior[tail][:2] != (h, size):
                fail('conflict', 'Accepted input disagrees with the original private receipt')
            if exists:
                if not local.is_file() or local.stat().st_size != size or file_sha(local) != h:
                    fail('conflict', 'A previously accepted source has different bytes')
            else:
                dst = inside(stage, req['path'])
                dst.parent.mkdir(parents=True, exist_ok=True)
                with path.open('rb') as source, dst.open('xb') as copied:
                    try:
                        fcntl.ioctl(copied.fileno(), 0x40049409, source.fileno())  # Linux FICLONE
                    except OSError:
                        shutil.copyfileobj(source, copied, length=CHUNK)
                if file_sha(dst) != h:
                    fail('unusable', 'Accepted copy failed checksum verification')
            files.append({'source_id': sid, 'path': name, 'local_path': str(local),
                          'bytes': size, 'sha256': h})
        if stage:
            stage.rename(target)
    if not previous:
        with db:
            for req, item in zip(requests, files):
                if Path(sid, req['path']) not in prior:
                    db.execute('INSERT INTO accepted_files VALUES (?,?,?,?,?,?)',
                               (item['path'], item['sha256'], item['bytes'], key, sid, note))
        event(db, key, sid, 'bulk', 'accepted', note)
    return {'paper_id': pid, 'plan_sha256': key, 'files': files}


def prune_staging(root, folder, db, pid):
    stage = inside(folder, 'staging')
    accepted = {paths.file_tail(pid, path): (checksum, size) for path, checksum, size in
                db.execute('SELECT path, hash, bytes FROM accepted_files')}
    retained = 0
    # A completed bulk transfer can be the only copy after an interrupted batch.
    # Remove its staging copy only after verifying its durable replacement.
    for directory, children, filenames in os.walk(stage, topdown=False, followlinks=False):
        current = Path(directory)
        parts = current.relative_to(stage).parts
        phase = parts[2] if len(parts) >= 3 else None
        for name in children:
            link = current / name
            if link.is_symlink():
                link.unlink()
        for name in filenames:
            file = current / name
            if file.is_symlink() or phase == 'pilot':
                file.unlink()
            elif phase == 'bulk':
                tail = Path(parts[1], *parts[3:], name)
                receipt = accepted.get(tail)
                if receipt:
                    durable = paths.locate(root, pid, receipt_names(pid, tail)[0])
                    checksum, size = receipt
                    if (durable.is_file() and durable.stat().st_size == size and file.stat().st_size == size
                            and file_sha(durable) == checksum and file_sha(file) == checksum):
                        file.unlink()
                        continue
                retained += 1
        if not any(current.iterdir()):
            current.rmdir()
    with db:
        db.execute('DELETE FROM pilot_review')
    event(db, '', '', '', 'pruned',
          f'Removed pilot staging and verified duplicate copies; retained {retained} bulk files')
    return {'paper_id': pid, 'staging_removed': not stage.exists(),
            'retained_bulk_files': retained, 'used_bytes': usage(db)[0]}


def scheduled_large_papers(root):
    """List priced campaign work in registration order, including work still under review."""
    scheduled = []
    jobs = inside(paths.campaign(root), 'jobs')
    for path in jobs.glob('*/state.json'):
        pid = paper_id(path.parent.name)
        state = json.loads(inside(jobs, pid, 'state.json').read_bytes())
        if state.get('operator_preparation_pause') or state.get('preparation') not in ('queued', 'running'):
            continue
        ledger = inside(paths.transfers(root), 'acquisition', pid, 'usage.sqlite3')
        if not ledger.is_file():
            continue
        with closing(sqlite3.connect(ledger.as_uri() + '?mode=ro', uri=True)) as db:
            if not db.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name='paper_scope'").fetchone():
                continue
            scope = db.execute('SELECT bytes, seconds FROM paper_scope WHERE id=1 AND bytes>=?', (SERIAL_BYTES,)).fetchone()
            if scope:
                registered = db.execute("SELECT MIN(time) FROM events WHERE event='scope_estimate'").fetchone()[0]
                scheduled.append({'paper_id': pid, 'preparation': state['preparation'], 'projected_bytes': scope[0],
                                  'estimated_seconds': scope[1], 'registered_at': registered})
    return sorted(scheduled, key=lambda item: (item['registered_at'] or 0, item['paper_id']))


def command(args):
    root = args.root.resolve()
    if args.action == 'locations':
        report = inside(root, 'output', 'preparations', 'records')
        info = {'scratch': str(paths.scratch(root)), 'transfers': str(paths.transfers(root)),
                'campaign': str(paths.campaign(root)), 'map': str(paths.prefix_map(root)),
                'report': str(report)}
        if args.paper:
            info['report'] = str(inside(report, paper_id(args.paper) + '.json'))
        if args.path:
            if not args.paper:
                fail('invalid', 'Supply --paper to resolve a preparation input locator')
            info['local_path'] = str(paths.locate(root, args.paper, args.path))
        return info
    if args.action == 'queue':
        return {'scheduled_papers': scheduled_large_papers(root),
                'downloads': queue_status(inside(paths.transfers(root), 'large_downloads'))}
    if args.action == 'scope':
        if not positive(args.total_bytes) or (args.estimated_seconds is not None and not positive(args.estimated_seconds)) or not args.reference.strip():
            fail('invalid', 'Document a positive whole-paper byte estimate, its basis, and optional duration')
        with session(root, args.paper) as (_, db):
            freeze_initial(db)
            if args.total_bytes < usage(db)[0]:
                fail('invalid', 'The whole-paper estimate must include prior usage')
            with db:
                db.execute('INSERT OR REPLACE INTO paper_scope VALUES (1,?,?,?)',
                           (args.total_bytes, args.estimated_seconds, args.reference))
            event(db, '', '', '', 'scope_estimate', f'{args.total_bytes} cumulative bytes; {args.reference}')
            return {'paper_id': args.paper, 'cumulative_bytes': args.total_bytes, 'estimated_seconds': args.estimated_seconds}
    if args.action == 'configure':
        if (not positive(args.max_download_size) or args.max_download_size > BYTE_LIMIT
                or not math.isfinite(args.max_download_hours) or args.max_download_hours < 0):
            fail('invalid', 'Set a positive initial size up to 500 GB and nonnegative optional hours')
        with session(root, args.paper) as (_, db):
            freeze_initial(db, args.max_download_size, math.ceil(args.max_download_hours * 3600))
            return download_budget(db)
    if args.action == 'budget':
        if not args.plan:
            return read_download_budget(root, args.paper, local_only=args.local_only)
        plan = read_plan(args.plan)
        if plan['paper_id'] != paper_id(args.paper): fail('invalid', 'Budget paper differs from plan')
        with session(root, args.paper) as (folder, db):
            return download_budget(db, estimate(root, plan, db, folder), args.local_only)
    if args.action == 'prune':
        with session(root, args.paper) as (folder, db):
            return prune_staging(root, folder, db, args.paper)
    plan = read_plan(args.plan)
    key = digest(plan)
    with session(root, plan['paper_id']) as (folder, db):
        freeze_initial(db)
        if args.action == 'estimate': return save_projection(root, db, plan, folder)
        try:
            return plan_command(args, root, plan, key, folder, db)
        finally:
            save_projection(root, db, plan, folder)


def check_operator_pause(root, pid):
    if inside(paths.transfers(root), 'download-pause.json').exists():
        fail('operator_paused', 'All preparation downloads are paused by the operator')
    state = inside(paths.campaign(root), 'jobs', pid, 'state.json')
    if state.is_file() and json.loads(state.read_bytes()).get('operator_preparation_pause'):
        fail('operator_paused', 'Preparation paused by the operator for this paper')


def sec_filing_get(req):
    target = urlsplit(req['url'])
    return (target.scheme == 'https' and target.hostname in ('www.sec.gov', 'sec.gov')
            and target.path.startswith('/Archives/edgar/data/')
            and req.get('method', 'GET') == 'GET' and 'byte_range' not in req
            and 'range_chunk_bytes' not in req)


def plan_command(args, root, plan, key, folder, db):
    if args.action == 'approve':
        b, t = args.max_bytes, args.max_seconds
        if not positive(b) or type(t) is not int or t < 0 or not args.reference.strip():
            fail('invalid', 'Provide a positive authorized byte limit, optional seconds, and an authorization reference')
        with db:
            db.execute('INSERT OR REPLACE INTO approvals VALUES (?,?,?,?)', (key, b, t, args.reference))
        event(db, key, '', '', 'approved', f'{b} bytes / {t} seconds; ' + args.reference)
        return estimate(root, plan, db, folder)
    sources = [s for s in plan['sources'] if getattr(args, 'source', None) in (None, s['id'])]
    if not sources: fail('invalid', 'Unknown source ID')
    if args.action == 'fetch':
        check_operator_pause(root, plan['paper_id'])
        defer = getattr(args, 'defer_sec_gateway_errors', False)
        if defer and (args.phase != 'bulk' or getattr(args, 'offline', False)
                      or len(sources) != 1 or sources[0]['region'] != 'us'
                      or any(not sec_filing_get(r) for r in sources[0]['requests'] if r['phase'] == 'bulk')):
            fail('invalid', 'Deferral requires one online bulk source of complete SEC filing GETs')
        if not getattr(args, 'offline', False) and any(
                'cached_bulk_from' in r for s in sources for r in s['requests']):
            fail('invalid', 'Acquiring from a prior bulk cache requires fetch --offline')
        if args.phase == 'bulk':
            if not all(pilot_reviewed(plan, db, folder, s) for s in plan['sources']):
                fail('incomplete',
                     'Every required source needs a reviewed pilot before bulk acquisition')
        projection = estimate(root, plan, db, folder)
        requests = [(src, req) for src in sources for req in src['requests'] if req['phase'] == args.phase]
        if args.phase == 'pilot':
            bulk_keys = {request_key(r) for src in sources for r in src['requests'] if r['phase'] == 'bulk'}
            full_pilot = any('byte_range' not in r and request_key(r) in bulk_keys for _, r in requests)
        else:
            full_pilot = False
        if projection['approval_required'] and (args.phase == 'bulk' or full_pilot):
            label = 'Full-file pilot' if full_pilot else 'Bulk transfer'
            fail('approval_required', f"{label} needs approval. Projected cumulative consumption is "
                 f"{projection['estimated_total_bytes']} bytes / {projection['estimated_total_seconds']} seconds")
        bound = projection['estimated_total_bytes']
        if args.phase == 'pilot' and not full_pilot and (projection['approval_required'] or bound is None):
            # A limited metadata or range probe can establish a missing full-data bound.
            bound = projection['used_bytes'] + sum(r['estimated_bytes'] for src, r in requests
                                                    if not asset(db, key, folder, src['id'], 'pilot', r))
        if bound is None:
            bound = projection['max_bytes']  # explicitly approved bounded ceiling for an unpriced plan
        if bound > projection['max_bytes']:
            fail('approval_required', 'The selected transfer exceeds the remaining approved byte bound')
        serialized = bound >= SERIAL_BYTES
        lane = (download_slot(inside(paths.transfers(root), 'large_downloads'), plan['paper_id'],
                              key, args.phase, getattr(args, 'source', None), bound,
                              lambda: check_operator_pause(root, plan['paper_id']))
                if serialized else nullcontext())
        outputs = []
        deferred = 0
        last_failed = False
        with lane:
            for src, req in requests:
                check_operator_pause(root, plan['paper_id'])
                try:
                    outputs.append(transfer(root, key, src, req, db, folder, serialized=serialized,
                                            offline=getattr(args, 'offline', False)))
                    if not outputs[-1]['cached']:
                        last_failed = False
                except (http.client.HTTPException, OSError) as exc:
                    event(db, key, src['id'], args.phase, 'interrupted', type(exc).__name__)
                    fail(
                        'interrupted',
                        'Transfer or storage failed; inspect local capacity, permissions and connectivity'
                    )
                except Stop as exc:
                    # Only isolated HTTP 502/504 responses without Retry-After and
                    # before the first body byte qualify. Never issue a partial receipt.
                    if (defer and isinstance(exc, RetryableSecGatewayError) and exc.reason == 'transient'
                            and not last_failed and deferred < MAX_SEC_DEFERRALS):
                        deferred += 1
                        last_failed = True
                        event(db, key, src['id'], args.phase, 'gateway_deferred', req['path'])
                        continue
                    event(db, key, src['id'], args.phase, exc.reason, str(exc))
                    raise
        if deferred:
            fail('transient', f'{deferred} SEC filing(s) deferred. Inspect gateway_deferred events, '
                 'then resume the same plan to retrieve missing files before acceptance.')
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
Accepted files return a portable path for the report and a private local_path for
inspection. Use locations --paper ID --path PATH to resolve it after handoff.
ACCTREPL_PREPARATION_SCRATCH overrides the private preparation workspace.
The presence of transfers/download-pause.json there pauses provider requests.
The default per-paper upper bound is 500 decimal GB with no elapsed-time limit.
Estimates below 100 GB run directly. From 100 GB up, authorized transfers share
one FIFO across all papers. Above 500 GB requires explicit operator approval.
Record a priced whole-paper scope before a series of smaller plans with
scope --paper ID --total-bytes N --reference EVIDENCE. This does not grant approval.
Use queue to list running or waiting large transfers. Use configure --paper ID
to set tighter initial limits before the first plan action. Use budget --paper ID to
export the preparation record download_budget, or add --local-only for a verified
local/deposit-only paper. Use null estimated_bytes for unknown bulk size; estimated
sizes for bulk need an evidence-backed size_basis on that request or source.
Commands for transfers take --plan PLAN. Use identical full GET
requests for small files to reuse pilot bytes. For a complete identity HTTPS GET,
range_chunk_bytes splits an exact estimated_bytes into 2–10000 sequential parts
of 1–64 MiB, except for a short last part. Every range must return a consistent
strong ETag, resource URL, size and boundaries. Only a complete file is saved.
Use byte_range instead for a partial pilot. List the exact pages/partitions for
bulk. A complete request can supply sha256 and reuse_from with paper_id and source_id
for an accepted file at the same relative path. Matching request identity and bytes
are verified before local reuse. A donor pilot is always local. Use fetch --offline
to prevent network fallback for the entire selected phase. An interrupted batch's
complete GET responses can supply sha256 and cached_bulk_from with paper_id,
source_id and normalized plan_sha256. This requires --offline and a new pilot
review and acceptance. A GET may specify accept_media_type (text/html, text/csv,
application/json or application/pdf). It sends Accept, requires a matching
Content-Type and keeps representations separate for reuse. Public POST queries
may add method POST and a JSON body. Set
http_content_encoding to "gzip" on a complete GET to request, meter and store the
compressed response. The provider must return Content-Encoding gzip. Inspect
the decompressed payload and verify its integrity before accepting the source.
Set provider pacing with pace_seconds on each source. Export ACCTREPL_US_DATA_PROXY
for us and ACCTREPL_DATA_USER_AGENT for contact-aware providers. Set
ACCTREPL_SEC_USER_AGENT privately to your organization and contact email for
HTTPS requests to sec.gov. For an authorized Census ACS or decennial SF table
query, set census_key_from_env to true and accept_media_type to application/json.
Supply ACCTREPL_CENSUS_API_KEY privately for that command. Omit the key from all
URLs, plans and receipts. Budget approvals require a prior explicit user decision.
""")
    cli.add_argument('--root', type=Path, default=ROOT)
    sub = cli.add_subparsers(dest='action', required=True)
    loc = sub.add_parser('locations', help='show private scratch, report and map locations or resolve a portable input path')
    loc.add_argument('--paper', help='paper identifier for the report or input')
    loc.add_argument('--path', help='portable public download locator from the preparation report')
    sub.add_parser('queue', help='show scheduled large papers and the live transfer queue')
    scope = sub.add_parser('scope', help='record a cumulative, evidenced whole-paper estimate across batches')
    scope.add_argument('--paper', required=True)
    scope.add_argument('--total-bytes', type=parse_size, required=True)
    scope.add_argument('--estimated-seconds', type=int)
    scope.add_argument('--reference', required=True)
    for name in ('estimate', 'fetch', 'pilot-ok', 'accept', 'approve', 'prune', 'configure', 'budget'):
        p = sub.add_parser(name)
        if name in ('prune', 'budget', 'configure'):
            p.add_argument('--paper', required=True)
            if name == 'configure':
                p.add_argument('--max-download-size', type=parse_size, default=BYTE_LIMIT,
                               help='combined response bytes (default: 500GB decimal)')
                p.add_argument('--max-download-hours', type=float, default=0,
                               help='optional combined transfer hours (default: 0, unlimited)')
            elif name == 'budget':
                p.add_argument('--plan', type=Path)
                p.add_argument('--local-only', action='store_true')
            continue
        p.add_argument('--plan', type=Path, required=True)
        if name == 'fetch':
            p.add_argument('--phase', choices=('pilot', 'bulk'), required=True)
            p.add_argument('--source')
            p.add_argument('--offline', action='store_true',
                           help='Only use verified local receipts, bulk cache files or accepted donors. Never contact a provider.')
            p.add_argument('--defer-sec-gateway-errors', action='store_true',
                           help=f'Continue past up to {MAX_SEC_DEFERRALS} isolated SEC filing gateway errors '
                                'in one bulk source. An incomplete transfer still exits with an error.')
        elif name in ('pilot-ok', 'accept'):
            p.add_argument('--source', required=True)
            p.add_argument('--note', required=True)
        elif name == 'approve':
            p.add_argument('--max-bytes', type=int, required=True)
            p.add_argument('--max-seconds', type=int, default=0, help='optional time ceiling (default: 0, unlimited)')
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
