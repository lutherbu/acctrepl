"""Exercise preparation transfers using in-memory public HTTP fixtures."""
import argparse
from contextlib import closing
from email.message import Message
import hashlib
import importlib.util
from io import BytesIO
import json
import select
import shutil
import socket
import ssl
import subprocess
import threading
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

PROJECT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location(
    'acquire', PROJECT / 'skills/prepare-reproduction-data/scripts/acquire.py')
acquire = importlib.util.module_from_spec(spec)
spec.loader.exec_module(acquire)


class Response(BytesIO):

    def __init__(self, data, status=200, declared=None, content_range=None):
        super().__init__(data)
        self.status = status
        self.headers = Message()
        if declared is None:
            declared = len(data)
        if declared is not False:
            self.headers['Content-Length'] = str(declared)
        if content_range:
            self.headers['Content-Range'] = content_range


class AcquisitionTests(unittest.TestCase):

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.plan = self.root / 'plan.json'
        self.data = b'date,value\n1991,2\n'
        self.source = {
            'id': 'archive',
            'region': 'us',
            'pace_seconds': 0,
            'requests': [{
                'phase': 'pilot',
                'url': 'https://example.gov/data.csv',
                'path': 'sample.csv',
                'estimated_bytes': len(self.data)
            }, {
                'phase': 'bulk',
                'url': 'https://example.gov/data.csv',
                'path': 'sample.csv',
                'estimated_bytes': len(self.data)
            }]
        }
        self.source['size_basis'] = 'Exact byte counts from the in-memory data fixture'
        self.write_plan()
        self.remote = self.enterContext(
            patch.object(acquire, 'open_remote', side_effect=lambda *args: Response(self.data)))

    def write_plan(self, extra=None):
        self.plan.write_text(json.dumps({'paper_id': 'W123', 'sources': [self.source, *(extra or [])]}))

    def run_command(self, action, **options):
        return acquire.command(
            argparse.Namespace(action=action, root=self.root, plan=self.plan, **options))

    def test_meter_full_file_pilot_reuse_accept_and_prune(self):
        result = self.run_command('fetch', phase='pilot')
        self.assertEqual(result['files'][0]['sha256'], hashlib.sha256(self.data).hexdigest())
        with self.assertRaisesRegex(acquire.Stop, 'reviewed pilot'):
            self.run_command('fetch', phase='bulk')
        self.run_command('pilot-ok', source='archive', note='Checked date, value and 1991 fiscal year')
        self.run_command('fetch', phase='bulk')
        files = self.run_command('accept', source='archive',
                                 note='Checked original sample coverage')['files']
        self.assertEqual(self.remote.call_count, 1)
        emitted = self.root / files[0]['path']
        self.assertEqual(emitted.read_bytes(), self.data)
        self.assertEqual(self.run_command('estimate')['used_bytes'], len(self.data))
        self.run_command('prune', paper='W123')
        ref = files[0]
        self.assertTrue(
            acquire.accepted_file(self.root, 'W123', ref['path'], ref['sha256'], ref['bytes']))
        self.assertFalse(
            acquire.accepted_file(self.root, 'W124', ref['path'], ref['sha256'], ref['bytes']))
        self.assertFalse(acquire.accepted_file(self.root, 'W123', ref['path'], '0' * 64, ref['bytes']))
        self.assertFalse(
            acquire.accepted_file(self.root, 'W123', ref['path'], ref['sha256'], ref['bytes'] + 1))
        self.assertTrue(emitted.is_file())
        self.assertEqual(self.run_command('estimate')['used_bytes'], len(self.data))
        self.source['requests'][0]['path'] = 'revised-pilot.csv'
        self.write_plan()
        self.run_command('fetch', phase='pilot')
        self.assertEqual(self.run_command('estimate')['used_bytes'], 2 * len(self.data))

    def test_partial_range_and_paper_wide_bulk_gate(self):
        self.source['requests'][0]['byte_range'] = [0, 3]
        second = {**self.source, 'id': 'other'}
        self.write_plan([second])
        self.remote.side_effect = lambda src, r: Response(self.data[:4], 206, content_range=
                                                          f'bytes 0-3/{len(self.data)}') if r.get(
                                                              'byte_range') else Response(self.data)
        self.run_command('fetch', phase='pilot', source='archive')
        self.run_command('pilot-ok', source='archive', note='Verified header bytes')
        with self.assertRaisesRegex(acquire.Stop, 'reviewed pilot'):
            self.run_command('fetch', phase='bulk', source='archive')
        self.run_command('fetch', phase='pilot', source='other')
        self.run_command('pilot-ok', source='other', note='Verified requested range')
        self.run_command('fetch', phase='bulk', source='archive')
        with self.assertRaisesRegex(acquire.Stop, 'all sources'):
            self.run_command('accept', source='archive', note='Checked')
        self.run_command('fetch', phase='bulk', source='other')
        self.assertEqual(self.run_command('estimate')['used_bytes'], 8 + 2 * len(self.data))

    def test_server_ignores_range_and_truncated_body(self):
        self.source['requests'][0]['byte_range'] = [0, 3]
        self.write_plan()
        with self.assertRaisesRegex(acquire.Stop, 'bounded range'):
            self.run_command('fetch', phase='pilot')
        self.remote.side_effect = lambda *args: Response(b'ab', 206, declared=4, content_range=
                                                         'bytes 0-3/22')
        with self.assertRaisesRegex(acquire.Stop, 'incomplete response'):
            self.run_command('fetch', phase='pilot')
        self.assertEqual(self.run_command('estimate')['used_bytes'], 2)
        self.assertFalse(list(self.root.rglob('*.partial')))
        with self.assertRaisesRegex(acquire.Stop, 'downloaded and verified'):
            self.run_command('pilot-ok', source='archive', note='Checked')

    def test_approval_matches_exact_plan_and_bounds(self):
        self.source['requests'][0]['byte_range'] = [0, 3]
        self.source['requests'][0]['estimated_bytes'] = 4
        self.source['requests'][1]['estimated_bytes'] = acquire.BYTE_LIMIT
        self.write_plan()
        self.remote.side_effect = lambda src, r: Response(self.data[:4], 206, content_range=
                                                          f'bytes 0-3/{len(self.data)}') if r.get(
                                                              'byte_range') else Response(self.data)
        self.assertTrue(self.run_command('estimate')['approval_required'])
        self.run_command('fetch', phase='pilot')
        self.run_command('pilot-ok', source='archive', note='Checked range')
        with self.assertRaisesRegex(acquire.Stop, 'Projected'):
            self.run_command('fetch', phase='bulk')
        self.assertFalse(
            self.run_command('approve', max_bytes=2 * acquire.BYTE_LIMIT, max_seconds=10**10,
                             reference='explicit user decision test fixture')['approval_required'])
        self.run_command('fetch', phase='bulk')
        self.source['requests'][1]['path'] = 'changed.csv'
        self.write_plan()
        self.assertEqual(self.run_command('estimate')['max_bytes'], acquire.BYTE_LIMIT)

    def test_stream_over_limit_keeps_meter_bounded_after_restart(self):
        for r in self.source['requests']:
            r['estimated_bytes'] = 3
        self.source['requests'][0]['url'] = 'https://example.gov/pilot.csv'
        self.write_plan()
        self.run_command('approve', max_bytes=6, max_seconds=600, reference='limit test')
        self.remote.side_effect = lambda *args: Response(b'abc')
        self.run_command('fetch', phase='pilot')
        self.run_command('pilot-ok', source='archive', note='Valid fixture')
        self.remote.side_effect = lambda *args: Response(b'abcdefghijk', declared=False)
        with self.assertRaisesRegex(acquire.Stop, 'byte limit'):
            self.run_command('fetch', phase='bulk')
        self.assertEqual(self.run_command('estimate')['used_bytes'], 6)
        self.run_command('prune', paper='W123')
        with self.assertRaisesRegex(acquire.Stop, 'remaining'):
            self.run_command('fetch', phase='pilot')

    def test_stale_or_traversing_data_refused(self):
        self.source['requests'][0]['path'] = '../other'
        self.write_plan()
        with self.assertRaisesRegex(acquire.Stop, 'relative'):
            self.run_command('fetch', phase='pilot')
        with self.assertRaisesRegex(acquire.Stop, 'catalog paper'):
            self.run_command('prune', paper='../root')
        self.source['requests'][0]['path'] = 'sample.csv'
        self.write_plan()
        self.run_command('fetch', phase='pilot')
        stage = self.root / '.local/preparations/acquisition/W123/staging'
        archive = next(stage.glob('*/archive'))
        other = self.root / 'other'
        other.mkdir()
        (other / 'marker').write_text('saved')
        self.run_command('pilot-ok', source='archive', note='Checked')
        (archive / 'bulk').symlink_to(other, target_is_directory=True)
        with self.assertRaisesRegex(acquire.Stop, 'Symlink'):
            self.run_command('fetch', phase='bulk')
        self.run_command('prune', paper='W123')
        self.assertTrue((other / 'marker').is_file())

    def test_reused_payload_still_checks_published_bulk_digest(self):
        self.source['requests'][1]['sha256'] = '2' * 64
        self.write_plan()
        self.run_command('fetch', phase='pilot')
        self.run_command('pilot-ok', source='archive', note='Reviewed file')
        with self.assertRaisesRegex(acquire.Stop, 'expected bulk checksum'):
            self.run_command('fetch', phase='bulk')
        self.assertEqual(self.remote.call_count, 1)

    def test_initial_limits_and_cumulative_budget_export(self):
        self.assertEqual(acquire.parse_size('100GB'), 100_000_000_000)
        untouched = acquire.read_download_budget(self.root, 'W123')
        self.assertIsNone(untouched['estimated_bytes'])
        self.assertFalse((self.root / '.local').exists())
        self.assertEqual(
            acquire.read_download_budget(self.root, 'W123', local_only=True)['estimated_bytes'], 0)
        self.run_command('configure', paper='W123', max_download_size=200, max_download_hours=0.5)
        declared = self.run_command('estimate')
        self.assertEqual(declared['max_seconds'], 1800)
        self.assertEqual(declared['max_bytes'], 200)
        with self.assertRaisesRegex(acquire.Stop, 'fixed'):
            self.run_command('configure', paper='W123', max_download_size=201, max_download_hours=0.5)
        self.run_command('fetch', phase='pilot')
        self.run_command('approve', max_bytes=400, max_seconds=3600, reference='operator test reference')
        before = acquire.read_download_budget(self.root, 'W123')
        self.assertEqual(before['limit_bytes'], 200)
        self.assertEqual(before['approval']['max_bytes'], 400)
        self.assertEqual(before['actual_bytes'], len(self.data))
        self.assertEqual(before['approval']['reference'], 'operator test reference')
        self.run_command('prune', paper='W123')
        self.assertEqual(before, acquire.read_download_budget(self.root, 'W123'))
        different = self.run_command('configure', paper='W124', max_download_size=320,
                                     max_download_hours=0.1)
        self.assertEqual(different['limit_bytes'], 320)

    def test_unknown_bulk_and_shared_full_file_pilot(self):
        self.source['requests'][1]['estimated_bytes'] = None
        self.write_plan()
        pending = self.run_command('estimate')
        self.assertTrue(pending['approval_required'])
        self.assertIsNone(pending['estimated_total_bytes'])
        with self.assertRaisesRegex(acquire.Stop, 'Full-file pilot'):
            self.run_command('fetch', phase='pilot')
        self.remote.assert_not_called()
        # An explicitly bounded distinct pilot is allowed while the full volume is unknown.
        self.source['requests'][0]['url'] = 'https://example.gov/onefixture'
        self.write_plan()
        self.run_command('fetch', phase='pilot')
        self.run_command('pilot-ok', source='archive', note='Verified sample fixture')
        with self.assertRaisesRegex(acquire.Stop, 'Projected'):
            self.run_command('fetch', phase='bulk')
        self.run_command('approve', max_bytes=80, max_seconds=45,
                         reference='explicit upper bounds for unknown payload')
        self.run_command('fetch', phase='bulk')
        final = acquire.read_download_budget(self.root, 'W123')
        self.assertEqual(final['estimated_bytes'], 2 * len(self.data))
        self.assertEqual(final['actual_bytes'], 2 * len(self.data))
        self.assertIn('Acquisition plan ', final['basis'])

    def test_undocumented_size_estimate_refused(self):
        self.source.pop('size_basis')
        self.write_plan()
        with self.assertRaisesRegex(acquire.Stop, 'size_basis'):
            self.run_command('fetch', phase='pilot')

    def test_proxy_fails_closed_without_leaking_credentials(self):
        # Use the original endpoint opener and intercept at the urllib opener.
        with patch.dict('os.environ',
                        {'ACCTREPL_US_DATA_PROXY': ''}), patch.object(acquire, 'build_opener') as make:
            with self.assertRaisesRegex(acquire.Stop, 'ACCTREPL_US_DATA_PROXY'):
                OPEN_REMOTE(self.source, self.source['requests'][0])
            make.assert_not_called()
        self.enterContext(
            patch.object(acquire.socket, 'getaddrinfo',
                         return_value=[(2, 1, 6, '', ('93.184.216.34', 443))]))
        with patch.dict('os.environ', {
                'ACCTREPL_US_DATA_PROXY': 'http://testuser:testpass@proxy.invalid:3128',
                'NO_PROXY': '*'
        }), patch.object(acquire, 'build_opener') as make:
            make.return_value.open.return_value = Response(self.data)
            with closing(OPEN_REMOTE(self.source, self.source['requests'][0])):
                pass
            request = make.return_value.open.call_args.args[0]
            self.assertEqual(request.host, 'proxy.invalid:3128')
            self.assertEqual(request._tunnel_host, 'example.gov')
            self.assertEqual(request.get_header('Host'), 'example.gov')
            self.assertNotIn('testpass', str(request.unredirected_hdrs))

    def test_private_addresses_rejected_including_redirects(self):
        with patch.dict('os.environ',
                        {'ACCTREPL_US_DATA_PROXY': 'http://proxy.invalid:3128'}), patch.object(
                            acquire, 'build_opener') as make:
            with patch.object(acquire.socket, 'getaddrinfo',
                              return_value=[(2, 1, 6, '', ('169.254.169.254', 443))]):
                with self.assertRaisesRegex(acquire.Stop, 'non-public IP'):
                    OPEN_REMOTE(self.source, self.source['requests'][0])
            make.return_value.open.assert_not_called()
            public = [(2, 1, 6, '', ('93.184.216.34', 443))]
            with patch.object(acquire.socket, 'getaddrinfo', return_value=public):
                headers = Message()
                headers['Location'] = 'http://localhost/secret'
                make.return_value.open.side_effect = acquire.HTTPError('https://example.gov/start', 302,
                                                                       'redirect', headers, BytesIO())
                with self.assertRaisesRegex(acquire.Stop, 'local hostname'):
                    OPEN_REMOTE(self.source, self.source['requests'][0])
            self.assertEqual(make.return_value.open.call_count, 1)

    def test_sec_contact_is_scoped_to_https_sec_hosts(self):
        urls = ['https://www.sec.gov/Archives/edgar/full-index/',
                'https://data.sec.gov/submissions/',
                'https://sec.gov.example.org/download']
        redirects = []
        for source, destination in zip(urls, urls[1:]):
            headers = Message()
            headers['Location'] = destination
            redirects.append(acquire.HTTPError(source, 302, 'redirect', headers, BytesIO()))
        contact = 'Example Institution admin@example.org'
        settings = {'ACCTREPL_US_DATA_PROXY': 'http://proxy.invalid:3128',
                    'ACCTREPL_SEC_USER_AGENT': contact,
                    'ACCTREPL_DATA_USER_AGENT': 'generic-client'}
        with patch.dict('os.environ', settings), patch.object(
                acquire.socket, 'getaddrinfo', return_value=[(2, 1, 6, '', ('93.184.216.34', 443))]), patch.object(
                acquire, 'build_opener') as make:
            opener = make.return_value.open
            opener.side_effect = [*redirects, Response(self.data)]
            request = {**self.source['requests'][0], 'url': urls[0]}
            with closing(OPEN_REMOTE(self.source, request)):
                pass
            agents = [call.args[0].get_header('User-agent') for call in opener.call_args_list]
            self.assertEqual(agents, [contact, contact, 'generic-client'])
            hosts = [call.args[0].get_header('Host') for call in opener.call_args_list]
            self.assertEqual(hosts, ['www.sec.gov', 'data.sec.gov', 'sec.gov.example.org'])

    def test_unreviewed_full_file_pilot_size_drift_and_time_limit(self):
        for r in self.source['requests']:
            r['estimated_bytes'] = acquire.BYTE_LIMIT + 1
        self.write_plan()
        with self.assertRaisesRegex(acquire.Stop, 'Full-file pilot'):
            self.run_command('fetch', phase='pilot')
        self.remote.assert_not_called()
        self.source['requests'][0]['estimated_bytes'] = 7
        self.source['requests'][0]['url'] = 'https://example.gov/oneyear'
        self.write_plan()
        self.remote.side_effect = lambda *args: Response(self.data, declared=False)
        with self.assertRaisesRegex(acquire.Stop, 'declared upper bound'):
            self.run_command('fetch', phase='pilot')
        self.assertEqual(self.run_command('estimate')['used_bytes'], 8)
        self.source['requests'][0]['estimated_seconds'] = 200
        self.write_plan()
        self.run_command('approve', max_bytes=100, max_seconds=100, reference='test bounds')
        with self.assertRaisesRegex(acquire.Stop, 'remaining'):
            self.run_command('fetch', phase='pilot')

    def test_https_proxy_reaches_dedicated_tls_in_tls_route(self):
        self.enterContext(
            patch.object(acquire.socket, 'getaddrinfo',
                         return_value=[(2, 1, 6, '', ('93.184.216.34', 443))]))
        with patch.dict(
                'os.environ',
            {'ACCTREPL_US_DATA_PROXY': 'https://user:password@proxy.invalid:443'}), patch.object(
                acquire,
                'build_opener') as make, patch.object(acquire, 'tls_proxy_request',
                                                      return_value=Response(self.data)) as tls_opener:
            with closing(OPEN_REMOTE(self.source, self.source['requests'][0])):
                pass
            tls_opener.assert_called_once()
            proxy, target, method, headers, body, credential = tls_opener.call_args.args
            self.assertEqual((proxy.hostname, target.hostname, method),
                             ('proxy.invalid', 'example.gov', 'GET'))
            self.assertNotIn('Proxy-Authorization', headers)
            self.assertTrue(credential.startswith('Basic '))
            make.return_value.open.assert_not_called()

    @unittest.skipUnless(shutil.which('openssl'),
                         'openssl executable required for disposable TLS certificate')
    def test_real_https_origin_inside_tls_forward_proxy_on_private_socketpairs(self):
        certificate = self.root / 'test.crt'
        key = self.root / 'test.key'
        subprocess.run([
            'openssl',
            'req',
            '-x509',
            '-newkey',
            'rsa:2048',
            '-nodes',
            '-days',
            '1',
            '-subj',
            '/CN=example.gov',
            '-addext',
            'subjectAltName=DNS:example.gov,DNS:proxy.invalid',
            '-out',
            str(certificate),
            '-keyout',
            str(key),
        ], check=True, capture_output=True)
        try:
            check, peer = socket.socketpair()
            with check, peer:
                check.getsockopt(socket.SOL_SOCKET, socket.SO_TYPE)
        except PermissionError:
            self.skipTest('Sandbox denies socket metadata needed for TLS fixture')
        client_context = ssl.create_default_context(cafile=str(certificate))
        server_context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        server_context.load_cert_chain(certificate, key)
        local, proxy_end = socket.socketpair()
        through, origin_end = socket.socketpair()
        for sock in [local, proxy_end, through, origin_end]:
            sock.settimeout(5)
            self.addCleanup(sock.close)
        received = {}
        errors = []

        def read_headers(stream):
            data = b''
            while not data.endswith(b'\r\n\r\n'):
                block = stream.recv(4096)
                if not block: raise RuntimeError('Missing test headers')
                data += block
            return data

        def proxy_worker():
            try:
                with server_context.wrap_socket(proxy_end, server_side=True) as external:
                    received['proxy'] = read_headers(external)
                    external.sendall(b'HTTP/1.1 200 Connection established\r\n\r\n')
                    while True:
                        ready, _, _ = select.select([external, through], [], [], 5)
                        if not ready: break
                        for incoming in ready:
                            data = incoming.recv(65536)
                            if not data: return
                            (through if incoming is external else external).sendall(data)
            except (BrokenPipeError, ConnectionResetError) as exc:
                # The HTTP client closes as soon as the complete validated body arrives.
                if 'origin' not in received:
                    errors.append(exc)
            except Exception as exc:
                errors.append(exc)

        def origin_worker():
            try:
                with server_context.wrap_socket(origin_end, server_side=True) as origin:
                    received['origin'] = read_headers(origin)
                    origin.sendall(
                        b'HTTP/1.1 200 OK\r\nContent-Length: 3\r\nConnection: close\r\n\r\nabc')
            except Exception as exc:
                errors.append(exc)

        workers = [threading.Thread(target=f, daemon=True) for f in (proxy_worker, origin_worker)]
        for worker in workers:
            worker.start()
        fake_dns = [(socket.AF_INET, socket.SOCK_STREAM, 6, '', ('93.184.216.34', 443))]
        with patch.dict(
                'os.environ',
            {'ACCTREPL_US_DATA_PROXY': 'https://tester:secret@proxy.invalid:443'}), patch.object(
                acquire.socket, 'getaddrinfo', return_value=fake_dns), patch.object(
                    acquire.socket, 'create_connection',
                    return_value=local), patch.object(acquire.ssl, 'create_default_context',
                                                      return_value=client_context):
            with closing(OPEN_REMOTE(self.source, self.source['requests'][0])) as response:
                self.assertEqual(response.read1(3), b'abc')
        for worker in workers:
            worker.join(7)
        self.assertFalse(errors, errors)
        self.assertIn(b'CONNECT example.gov:443 ', received['proxy'])
        self.assertIn(b'Proxy-Authorization: Basic ', received['proxy'])
        self.assertIn(b'GET /data.csv ', received['origin'])
        self.assertNotIn(b'Proxy-Authorization', received['origin'])


OPEN_REMOTE = acquire.open_remote

if __name__ == '__main__':
    unittest.main()
