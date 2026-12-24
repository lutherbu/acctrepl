"""Exercise preparation transfers using in-memory public HTTP fixtures."""
import argparse
from contextlib import closing
from email.message import Message
import gzip
import hashlib
import importlib.util
from io import BytesIO
import json
import multiprocessing
import os
import select
import shutil
import socket
import ssl
import subprocess
import sys
import threading
import time
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

PROJECT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location(
    'acquire', PROJECT / 'skills/prepare-reproduction-data/scripts/acquire.py')
acquire = importlib.util.module_from_spec(spec)
spec.loader.exec_module(acquire)


def hold_download(directory, paper, entered, release):
    with acquire.download_slot(directory, paper, 'plan', 'bulk', None, 200_000_000_000, lambda: None):
        entered.set()
        release.wait(15)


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
        self.root = Path(tmp.name) / 'checkout'
        self.root.mkdir()
        self.scratch = Path(tmp.name) / 'scratch'
        self.enterContext(patch.dict(os.environ, {'ACCTREPL_PREPARATION_SCRATCH': str(self.scratch)}))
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

    def locations(self, *arguments):
        result = subprocess.run([sys.executable, spec.origin, '--root', str(self.root), 'locations', *arguments],
                                capture_output=True, text=True, check=True)
        return json.loads(result.stdout)

    def accept_two_files(self):
        extra_payload = b'date,value\n1992,30\n'
        self.remote.side_effect = lambda src, req, *_: Response(
            extra_payload if req['url'] == 'https://example.gov/extra.csv' else self.data)
        self.source['requests'].append({**self.source['requests'][1], 'path': 'extra.csv',
                                        'estimated_bytes': len(extra_payload),
                                        'url': 'https://example.gov/extra.csv'})
        self.write_plan()
        self.run_command('fetch', phase='pilot')
        self.run_command('pilot-ok', source='archive', note='Checked the original sample')
        self.run_command('fetch', phase='bulk')
        return self.run_command('accept', source='archive', note='Checked both inputs')['files']

    def handoff(self, receipt):
        destination = self.root / receipt['path']
        destination.parent.mkdir(parents=True, exist_ok=True)
        Path(receipt['local_path']).rename(destination)
        return destination

    def test_locations_is_read_only_and_paper_scoped(self):
        record_dir = self.root / 'output/preparations/records'
        snapshot = self.locations()
        self.assertEqual(Path(snapshot['report']), record_dir)
        snapshot = self.locations('--paper', 'W123')
        self.assertEqual(Path(snapshot['scratch']), self.scratch)
        self.assertEqual(Path(snapshot['report']), record_dir / 'W123.json')
        self.assertEqual(Path(snapshot['map']), self.scratch / 'map.json')
        tail = 'W123/archive/subdir/example.csv'
        for prefix in ('output/reproductions/resources/prepared_inputs', 'output/preparations/data'):
            result = self.locations('--paper', 'W123', '--path', f'{prefix}/{tail}')
            self.assertEqual(Path(result['local_path']), self.scratch / 'accepted' / tail)
            with self.assertRaises(subprocess.CalledProcessError):
                self.locations('--paper', 'W124', '--path', f'{prefix}/{tail}')
        self.assertFalse(self.scratch.exists())
        self.assertEqual(list(self.root.iterdir()), [self.plan])

    def test_size_routes_waived_duration_and_approval(self):
        for size, expected in ((100_000_000_000-1, 'direct'), (100_000_000_000, 'large_queue'),
                               (500_000_000_000, 'large_queue'), (500_000_000_001, 'approval_required')):
            with self.subTest(size=size):
                for req in self.source['requests']:
                    req.update(estimated_bytes=size, estimated_seconds=4*24*3600)
                self.write_plan()
                result = self.run_command('estimate')
                self.assertEqual(result['download_route'], expected)
                self.assertEqual(result['max_seconds'], 0)
                self.assertGreater(result['estimated_total_seconds'], 12*3600)
                self.assertEqual(result['approval_required'], expected == 'approval_required')
        with self.assertRaisesRegex(acquire.Stop, 'approval'):
            self.run_command('fetch', phase='pilot')
        self.remote.assert_not_called()
        allowed = self.run_command('approve', max_bytes=size, max_seconds=0, reference='Authorized test fixture')
        self.assertEqual(allowed['download_route'], 'large_queue')
        with patch.object(acquire, 'download_slot', wraps=acquire.download_slot) as lane:
            self.run_command('fetch', phase='pilot')
            self.assertEqual(lane.call_args.args[5], size)

    def test_legacy_budget_moves_on_new_work_and_cumulative_usage_counts(self):
        with acquire.session(self.root, 'W123') as (_, db):
            with db:
                db.execute('INSERT INTO initial_cap VALUES (1,?,?)', acquire.LEGACY_LIMITS)
            acquire.bill(db, 95_000_000_000, 60*60*18)
        self.assertEqual(acquire.read_download_budget(self.root, 'W123')['limit_seconds'], 43_200)
        for req in self.source['requests']:
            req['estimated_bytes'] = 10_000_000_000
        self.write_plan()
        e = self.run_command('estimate')
        self.assertEqual((e['download_route'], e['estimated_total_bytes'], e['max_seconds']),
                         ('large_queue', 105_000_000_000, 0))

    def test_small_batches_obey_a_documented_whole_paper_bound(self):
        self.run_command('scope', paper='W123', total_bytes=500_000_000_001,
                         estimated_seconds=1_000_000, reference='Historical issuer roster')
        e = self.run_command('estimate')
        self.assertEqual(e['plan_total_bytes'], len(self.data))
        self.assertTrue(e['approval_required'])
        with self.assertRaisesRegex(acquire.Stop, 'approval'):
            self.run_command('fetch', phase='pilot')
        self.remote.assert_not_called()
        self.run_command('approve', max_bytes=500_000_000_001, max_seconds=0, reference='Operator authorization')
        with patch.object(acquire,'download_slot',wraps=acquire.download_slot) as lane:
            self.run_command('fetch',phase='pilot')
            self.assertEqual(lane.call_args.args[5],500_000_000_001)

    def test_understated_direct_filing_stops_before_large_transfer(self):
        self.source['requests'][0].update(url='https://example.gov/pilot', estimated_bytes=1)
        self.source['requests'][1]['estimated_bytes'] = 2
        self.write_plan()
        self.remote.side_effect = lambda *_: Response(b'x')
        with patch.object(acquire, 'SERIAL_BYTES', 10):
            self.run_command('fetch', phase='pilot')
            self.run_command('pilot-ok', source='archive', note='One byte verified')
            self.remote.side_effect = lambda *_: Response(b'0123456789abcdef')
            with self.assertRaisesRegex(acquire.Stop, 'shared-queue threshold'):
                self.run_command('fetch', phase='bulk')
        self.assertEqual(self.run_command('estimate')['used_bytes'], 1)

    def test_small_download_can_run_while_large_lane_is_occupied(self):
        directory = self.scratch / 'transfers/large_downloads'
        with acquire.download_slot(directory, 'W900', 'other-plan', 'bulk', None,
                                   150_000_000_000, lambda: None):
            with patch.object(acquire, 'download_slot', side_effect=AssertionError('small transfer queued')):
                receipt = self.run_command('fetch', phase='pilot')['files'][0]
            self.assertEqual(receipt['bytes'], len(self.data))
            queue = acquire.queue_status(directory)
            self.assertEqual([(r['paper_id'], r['status']) for r in queue], [('W900', 'running')])

    def test_queue_shows_large_scheduled_paper_before_its_first_transfer(self):
        job=self.scratch/'campaign/jobs/W123'
        job.mkdir(parents=True)
        state=job/'state.json'
        state.write_text(json.dumps({'preparation':'queued'}))
        self.run_command('scope',paper='W123',total_bytes=450_000_000_000,estimated_seconds=1_900_000,
                         reference='Approved paper placed on the shared lane')
        result=self.run_command('queue')
        self.assertEqual(result['downloads'], [])
        self.assertEqual([(p['paper_id'],p['preparation'],p['projected_bytes']) for p in result['scheduled_papers']],
                         [('W123','queued',450_000_000_000)])
        state.write_text(json.dumps({'preparation':'paused','operator_preparation_pause':True}))
        self.assertEqual(self.run_command('queue')['scheduled_papers'], [])

    def segmented_fixture(self, fault=None):
        chunk = 1024**2
        body = b'A' * chunk + b'B' * chunk + b'end of the archive'
        for req in self.source['requests']:
            req.update(range_chunk_bytes=chunk, estimated_bytes=len(body),
                       sha256=hashlib.sha256(body).hexdigest())
        self.write_plan()

        def serve(src, req, *_):
            start, end = req['byte_range']
            response = Response(body[start:end + 1], 206,
                                content_range=f'bytes {start}-{end}/{len(body)}')
            response.headers['ETag'] = '"archive-v1"'
            response.segment_resource = req['url']
            if start == chunk and fault:
                fault(response)
            return response

        self.remote.side_effect = serve
        return chunk, body

    def test_complete_segmented_get_yields_one_reusable_receipt(self):
        self.source['pace_seconds'] = 2
        chunk, body = self.segmented_fixture()
        info = self.run_command('estimate')
        self.assertEqual((info['requests_remaining'], info['plan_total_bytes']), (3, len(body)))
        self.assertGreaterEqual(info['plan_total_seconds'], 3 * 2 + 2)
        with patch.object(acquire.time, 'sleep') as pause:
            pilot, = self.run_command('fetch', phase='pilot')['files']
        self.assertEqual([call.args[0] for call in pause.call_args_list], [2, 2, 2])
        self.assertEqual([call.args[1]['byte_range'] for call in self.remote.call_args_list],
                         [[0, chunk - 1], [chunk, chunk * 2 - 1], [chunk * 2, len(body) - 1]])
        self.assertEqual(Path(pilot['path']).read_bytes(), body)
        self.assertEqual(pilot['sha256'], hashlib.sha256(body).hexdigest())
        self.assertNotIn('range_total_bytes', pilot)
        self.assertNotIn('archive-v1', json.dumps(pilot))
        self.run_command('pilot-ok', source='archive', note='Verified three pieces as one file')
        bulk, = self.run_command('fetch', phase='bulk', offline=True)['files']
        self.assertEqual(bulk['sha256'], pilot['sha256'])
        self.assertEqual(self.remote.call_count, 3)
        self.assertEqual(self.run_command('estimate')['used_bytes'], len(body))
        accepted, = self.run_command('accept', source='archive', note='Checked full payload')['files']
        self.assertEqual(Path(accepted['local_path']).read_bytes(), body)

    def test_segmented_get_rejects_inconsistent_pieces_and_charges_bytes(self):
        def change(field, value):
            def mutate(r):
                del r.headers[field]
                if value is not None:
                    r.headers[field] = value
            return mutate

        chunk, body = self.segmented_fixture()
        faults = {
            'no tag': change('ETag', None),
            'weak': change('ETag', 'W/"archive-v1"'),
            'changed': change('ETag', '"archive-v2"'),
            'changed target': lambda r: setattr(r, 'segment_resource', 'https://example.gov/b.csv'),
            'wrong total': change('Content-Range', f'bytes {chunk}-{2*chunk-1}/{len(body)+1}'),
            'missing total': change('Content-Range', f'bytes {chunk}-{2*chunk-1}/*'),
            'wrong interval': change('Content-Range', f'bytes 0-{chunk-1}/{len(body)}'),
            'bad status': lambda r: setattr(r, 'status', 200),
            'encoded': change('Content-Encoding', 'gzip'),
            'framing': change('Transfer-Encoding', 'chunked'),
            'extra length': lambda r: r.headers.add_header('Content-Length', str(chunk)),
            'no length': change('Content-Length', None),
            'truncated': lambda r: r.truncate(17),
        }
        for name, fault in faults.items():
            with self.subTest(name=name):
                self.segmented_fixture(fault)
                before = self.run_command('estimate')['used_bytes']
                with self.assertRaises(acquire.Stop):
                    self.run_command('fetch', phase='pilot')
                used = self.run_command('estimate')['used_bytes'] - before
                self.assertEqual(used, chunk + (17 if name == 'truncated' else 0))
                self.assertFalse(list(self.scratch.rglob('.partial-*')))
                self.assertFalse(list(self.scratch.rglob('sample.csv')))
                with self.assertRaisesRegex(acquire.Stop, 'downloaded and verified'):
                    self.run_command('pilot-ok', source='archive', note='Incomplete file')

    def test_segmented_checksum_and_reused_size_must_match(self):
        chunk, body = self.segmented_fixture()
        pilot, bulk = self.source['requests']
        pilot['sha256'] = '0' * 64
        self.write_plan()
        with self.assertRaisesRegex(acquire.Stop, 'Checksum'):
            self.run_command('fetch', phase='pilot')
        self.assertFalse(list(self.scratch.rglob('sample.csv')))
        pilot.pop('range_chunk_bytes')
        pilot['sha256'] = hashlib.sha256(body).hexdigest()
        bulk['estimated_bytes'] += 1
        self.write_plan()
        self.remote.side_effect = lambda *_: Response(body)
        self.run_command('fetch', phase='pilot')
        self.run_command('pilot-ok', source='archive', note='Checked full payload')
        with self.assertRaisesRegex(acquire.Stop, 'exact segmented file size'):
            self.run_command('fetch', phase='bulk', offline=True)

    def test_segmented_plan_is_a_bounded_complete_https_get(self):
        chunk, body = self.segmented_fixture()
        for override in (dict(method='POST', body={}), dict(byte_range=[0, 9]),
                         dict(http_content_encoding='gzip'), dict(range_chunk_bytes=True),
                         dict(range_chunk_bytes=chunk-1), dict(range_chunk_bytes=65*chunk),
                         dict(estimated_bytes=chunk), dict(estimated_bytes=10000*chunk+1),
                         dict(estimated_bytes=None), dict(url='http://example.gov/data.csv')):
            with self.subTest(override=override):
                self.segmented_fixture()
                self.source['requests'][0].update(override)
                self.write_plan()
                with self.assertRaises(acquire.Stop):
                    self.run_command('estimate')
        self.remote.assert_not_called()

    def test_range_receipt_prices_the_complete_representation(self):
        self.source['requests'][0].update(byte_range=[1,1], estimated_bytes=1)
        self.source['requests'][1]['estimated_bytes'] = None
        self.write_plan()
        self.remote.side_effect = lambda *_: Response(b'K',206,content_range='bytes 1-1/144000000000')
        first = self.run_command('fetch', phase='pilot')['files'][0]
        cached = self.run_command('fetch', phase='pilot')['files'][0]
        self.assertEqual((first['bytes'],first['range_total_bytes']), (1,144000000000))
        self.assertEqual(cached['range_total_bytes'], first['range_total_bytes'])
        self.assertEqual(self.remote.call_count, 1)

    def test_offline_reuse_never_falls_back_to_a_provider(self):
        with self.assertRaisesRegex(acquire.Stop, 'no matching verified local file'):
            self.run_command('fetch', phase='pilot', offline=True)
        self.remote.assert_not_called()
        self.run_command('fetch', phase='pilot')
        self.assertTrue(self.run_command('fetch', phase='pilot', offline=True)['files'][0]['cached'])
        self.assertEqual(self.remote.call_count, 1)

    def test_verified_donor_can_supply_both_phases_entirely_offline(self):
        old, _ = self.accept_two_files()
        self.remote.reset_mock()
        request = dict(self.source['requests'][1], sha256=old['sha256'],
                       reuse_from={'paper_id':'W123','source_id':'archive'})
        def plan(**changes):
            self.source['requests'] = [dict(request, phase='pilot', **changes), request]
            self.plan.write_text(json.dumps({'paper_id':'W124','sources':[self.source]}))
        plan(url='https://example.gov/other.csv')
        with self.assertRaisesRegex(acquire.Stop, 'no matching verified'):
            self.run_command('fetch', phase='pilot')
        plan(estimated_bytes=1)
        with self.assertRaisesRegex(acquire.Stop, 'pilot size'):
            self.run_command('fetch', phase='pilot', offline=True)
        plan()
        self.assertEqual(self.run_command('estimate')['requests_remaining'], 0)
        self.assertTrue(self.run_command('fetch', phase='pilot', offline=True)['files'][0]['cached'])
        self.run_command('pilot-ok', source='archive', note='Checked the local donor')
        self.assertTrue(self.run_command('fetch', phase='bulk', offline=True)['files'][0]['cached'])
        received = self.run_command('accept', source='archive', note='Confirmed local checksum')['files'][0]
        self.assertEqual(received['sha256'], old['sha256'])
        self.assertEqual(acquire.read_download_budget(self.root,'W124')['actual_bytes'], 0)
        self.remote.assert_not_called()

    def test_other_paper_reuse_matches_request_and_checksum_after_partial_handoff(self):
        old, extra = self.accept_two_files()
        final = self.handoff(old)
        self.assertTrue(Path(extra['local_path']).is_file())
        self.assertTrue(self.run_command('prune', paper='W123')['staging_removed'])
        self.source['requests'].pop()
        bulk = self.source['requests'][1]
        bulk.update(sha256=old['sha256'], reuse_from={'paper_id':'W123','source_id':'archive'})
        self.source['requests'][0].update(url='https://example.gov/another.csv', path='different.csv')
        def save_other():
            self.plan.write_text(json.dumps({'paper_id':'W124','sources':[self.source]}))
        save_other()
        self.assertEqual(self.run_command('estimate')['requests_remaining'], 1)
        bulk['url'] = 'https://example.gov/wrong.csv'
        save_other()
        self.assertEqual(self.run_command('estimate')['requests_remaining'], 2)
        bulk['url'] = 'https://example.gov/data.csv'
        save_other()
        self.run_command('fetch', phase='pilot')
        self.run_command('pilot-ok', source='archive', note='Checked')
        self.assertTrue(self.run_command('fetch', phase='bulk', offline=True)['files'][0]['cached'])
        fresh = self.run_command('accept', source='archive', note='Compared against the original')['files'][0]
        self.assertEqual(self.remote.call_count, 3)
        self.assertTrue(acquire.accepted_file(self.root,'W124',fresh['path'],old['sha256'],old['bytes']))
        self.assertEqual(Path(fresh['local_path']).read_bytes(), final.read_bytes())
        self.assertNotEqual(Path(fresh['local_path']).stat().st_ino, final.stat().st_ino)

    def staged_bulk_plan(self):
        original = acquire.digest(acquire.read_plan(self.plan))
        self.run_command('fetch', phase='pilot')
        self.run_command('pilot-ok', source='archive', note='Verified the original provider')
        receipt = self.run_command('fetch', phase='bulk')['files'][0]
        self.run_command('prune', paper='W123')
        self.remote.reset_mock()
        self.assertTrue(Path(receipt['path']).is_file())
        donor = {'paper_id': 'W123', 'source_id': 'archive', 'plan_sha256': original}
        for req in self.source['requests']:
            req.update(sha256=receipt['sha256'], cached_bulk_from=donor.copy())
        self.plan.write_text(json.dumps({'paper_id': 'W124', 'sources': [self.source]}))
        return Path(receipt['path'])

    def test_recover_metered_bulk_requires_new_pilot_and_independent_acceptance(self):
        prior = self.staged_bulk_plan()
        self.assertEqual(self.run_command('estimate')['requests_remaining'], 0)
        with self.assertRaisesRegex(acquire.Stop, 'requires fetch --offline'):
            self.run_command('fetch', phase='pilot')
        pilot = self.run_command('fetch', phase='pilot', offline=True)['files'][0]
        self.assertTrue(pilot['cached'])
        with self.assertRaisesRegex(acquire.Stop, 'reviewed pilot'):
            self.run_command('fetch', phase='bulk', offline=True)
        with self.assertRaisesRegex(acquire.Stop, 'Finish and review'):
            self.run_command('accept', source='archive', note='Premature')
        self.run_command('pilot-ok', source='archive', note='Verified the new paper and fields')
        self.run_command('fetch', phase='bulk', offline=True)
        fresh = self.run_command('accept', source='archive', note='Verified full batch')['files'][0]
        final = Path(fresh['local_path'])
        self.assertEqual(final.read_bytes(), self.data)
        self.assertNotEqual(final.stat().st_ino, prior.stat().st_ino)
        self.assertTrue(acquire.accepted_file(self.root, 'W124', fresh['path'], fresh['sha256'], fresh['bytes']))
        self.assertFalse((self.scratch / 'accepted' / 'W123').exists())
        self.assertEqual(self.run_command('estimate')['used_bytes'], 0)
        self.remote.assert_not_called()

    def test_prior_bulk_rejects_wrong_request_or_changed_bytes_without_downloading(self):
        prior = self.staged_bulk_plan()
        original = self.plan.read_text()
        for change in ({'url': 'https://example.gov/other.csv'}, {'path': 'other.csv'},
                       {'sha256': '0'*64}, {'http_content_encoding': 'gzip'},
                       {'cached_bulk_from': {'paper_id': 'W123', 'source_id': 'archive', 'plan_sha256': 'a'*64}}):
            doc = json.loads(original)
            doc['sources'][0]['requests'][0].update(change)
            self.plan.write_text(json.dumps(doc))
            with self.subTest(change=change), self.assertRaisesRegex(acquire.Stop, 'no matching verified'):
                self.run_command('fetch', phase='pilot', offline=True)
        self.plan.write_text(original)
        prior.write_bytes(b'!' * len(self.data))
        with self.assertRaisesRegex(acquire.Stop, 'no matching verified'):
            self.run_command('fetch', phase='pilot', offline=True)
        self.remote.assert_not_called()

    def test_prior_bulk_requires_pinned_full_get(self):
        self.staged_bulk_plan()
        original = self.plan.read_text()
        for change in ({'method': 'POST', 'body': {}}, {'byte_range': [0, 2]},
                       {'reuse_from': {'paper_id': 'W123', 'source_id': 'archive'}},
                       {'cached_bulk_from': {'paper_id': 'W123', 'source_id': 'archive'}},
                       {'cached_bulk_from': {'paper_id': 'W123', 'source_id': 'archive', 'plan_sha256': '../bad'}}):
            doc = json.loads(original)
            doc['sources'][0]['requests'][0].update(change)
            self.plan.write_text(json.dumps(doc))
            with self.subTest(change=change), self.assertRaisesRegex(acquire.Stop, 'Offline bulk cache'):
                self.run_command('fetch', phase='pilot', offline=True)
        self.remote.assert_not_called()

    def test_large_fifo_and_recovery_from_killed_holder(self):
        # Each broker starts independently, without locks held by test threads.
        ctx = multiprocessing.get_context('spawn')
        directory = self.root / 'large'
        workers = []
        def enqueue(pid):
            entered, release = ctx.Event(), ctx.Event()
            worker = ctx.Process(target=hold_download, args=(directory, pid, entered, release))
            worker.start()
            workers.append((worker,release))
            return worker, entered, release
        def wait_status(pid):
            end = time.monotonic() + 5
            while time.monotonic() < end:
                if any(r['paper_id']==pid and r['status']=='waiting' for r in acquire.queue_status(directory)):
                    return
                time.sleep(0.02)
            self.fail(f'{pid} never entered the queue')
        try:
            first, started, _ = enqueue('W101')
            self.assertTrue(started.wait(5))
            _, second, release_second = enqueue('W102')
            wait_status('W102')
            _, third, release_third = enqueue('W103')
            wait_status('W103')
            self.assertFalse(second.is_set() or third.is_set())
            first.terminate()
            first.join(5)
            self.assertTrue(second.wait(5))
            self.assertFalse(third.is_set())
            self.assertIn(('W101','interrupted'), [(r['paper_id'],r['status']) for r in acquire.queue_status(directory)])
            release_second.set()
            self.assertTrue(third.wait(5))
            release_third.set()
        finally:
            for worker, done in workers:
                if worker.is_alive():
                    done.set()
                    worker.join(5)
                    if worker.is_alive():
                        worker.kill()
                        worker.join(5)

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
        tail = 'W123/archive/sample.csv'
        self.assertEqual(files[0]['path'], f'output/reproductions/resources/prepared_inputs/{tail}')
        emitted = Path(files[0]['local_path'])
        self.assertEqual(emitted, self.scratch / 'accepted' / tail)
        self.assertFalse((self.root / files[0]['path']).exists())
        self.assertTrue(Path(result['files'][0]['path']).is_relative_to(self.scratch / 'transfers/acquisition'))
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

    def test_historical_receipts_survive_subset_handoff_prune_and_reaccept(self):
        first, second = self.accept_two_files()
        legacy = first['path'].replace('output/reproductions/resources/prepared_inputs/', 'output/preparations/data/')
        with acquire.session(self.root, 'W123') as (_, db), db:
            db.execute('UPDATE accepted_files SET path=? WHERE path=?', (legacy, first['path']))
        final = self.handoff(first)
        self.assertEqual(Path(self.locations('--paper', 'W123', '--path', legacy)['local_path']), final)
        for locator in (legacy, first['path']):
            self.assertTrue(acquire.accepted_file(self.root, 'W123', locator, first['sha256'], first['bytes']))
        self.assertTrue(self.run_command('prune', paper='W123')['staging_removed'])
        self.assertTrue(self.run_command('prune', paper='W123')['staging_removed'])
        repeated = self.run_command('accept', source='archive', note='Verified existing accepted inputs')['files']
        self.assertEqual({(r['path'], r['sha256'], r['bytes']) for r in repeated},
                         {(r['path'], r['sha256'], r['bytes']) for r in (first, second)})
        locations = {r['path']: Path(r['local_path']) for r in repeated}
        self.assertEqual(locations, {first['path']: final, second['path']: Path(second['local_path'])})
        self.assertEqual(final.read_bytes(), self.data)
        self.assertNotEqual(second['sha256'], first['sha256'])
        self.assertEqual(hashlib.sha256(Path(second['local_path']).read_bytes()).hexdigest(), second['sha256'])
        self.assertFalse(Path(first['local_path']).exists())
        self.assertFalse((self.root / legacy).exists())
        self.assertEqual(self.remote.call_count, 2)

    def test_prune_preserves_only_bulk_copy_after_an_interrupted_batch(self):
        self.source['requests'].append({**self.source['requests'][1], 'path': 'second.csv',
                                        'url': 'https://example.gov/second.csv'})
        self.write_plan()
        pilot = self.run_command('fetch', phase='pilot')['files'][0]
        self.run_command('pilot-ok', source='archive', note='Verified the sample')
        self.remote.side_effect = lambda *_: Response(b'')
        with self.assertRaisesRegex(acquire.Stop, 'incomplete response'):
            self.run_command('fetch', phase='bulk')
        bulk = Path(pilot['path']).parents[1] / 'bulk/sample.csv'
        self.assertEqual(self.run_command('prune', paper='W123')['retained_bulk_files'], 1)
        self.assertFalse(Path(pilot['path']).exists())
        self.assertEqual(bulk.read_bytes(), self.data)
        self.assertFalse(self.run_command('prune', paper='W123')['staging_removed'])

    def test_prune_checks_the_accepted_copy_before_dropping_the_staged_original(self):
        self.run_command('fetch', phase='pilot')
        self.run_command('pilot-ok', source='archive', note='Verified the sample')
        receipt = self.run_command('fetch', phase='bulk')['files'][0]
        final = self.run_command('accept', source='archive', note='Verified coverage')['files'][0]
        durable = Path(final['local_path'])
        durable.write_bytes(b'?' * len(self.data))
        self.assertEqual(self.run_command('prune', paper='W123')['retained_bulk_files'], 1)
        self.assertEqual(Path(receipt['path']).read_bytes(), self.data)
        durable.write_bytes(self.data)
        self.assertTrue(self.run_command('prune', paper='W123')['staging_removed'])
        self.assertEqual(durable.read_bytes(), self.data)

    def test_media_type_is_explicit_and_part_of_the_cache_identity(self):
        pilot, bulk = self.source['requests']
        page = b'<html>source</html>'
        implicit = acquire.request_key(pilot)
        for request in (pilot, bulk):
            request.update(accept_media_type='text/html', estimated_bytes=len(page), path='index.html')
        self.assertNotEqual(implicit, acquire.request_key(pilot))
        self.assertNotEqual(acquire.request_key(pilot),
                            acquire.request_key({**pilot, 'accept_media_type': 'text/csv'}))
        self.write_plan()
        for received in (None, 'text/csv'):
            with self.subTest(content_type=received):
                response = Response(page)
                if received is not None:
                    response.headers['Content-Type'] = received
                self.remote.side_effect = lambda *args: response
                with self.assertRaisesRegex(acquire.Stop, 'requested media type'):
                    self.run_command('fetch', phase='pilot')
        response = Response(page)
        response.headers['Content-Type'] = 'Text/HTML; charset=UTF-8'
        self.remote.side_effect = lambda *args: response
        receipt, = self.run_command('fetch', phase='pilot')['files']
        self.run_command('pilot-ok', source='archive', note='Checked the HTML table')
        final, = self.run_command('fetch', phase='bulk')['files']
        self.assertTrue(final['cached'])
        self.assertEqual(receipt['sha256'], final['sha256'])
        self.assertEqual(self.remote.call_count, 3)

    def test_media_type_rejects_freeform_headers_and_post(self):
        for value in (None, [], 'text/*', 'text/html\r\nOther: secret', 'text/html; charset=ascii'):
            with self.subTest(value=value):
                self.source['requests'][0]['accept_media_type'] = value
                self.write_plan()
                with self.assertRaisesRegex(acquire.Stop, 'approved media type'):
                    acquire.read_plan(self.plan)
        self.source['requests'][0].update(method='POST', body={}, accept_media_type='application/json')
        self.write_plan()
        with self.assertRaisesRegex(acquire.Stop, 'approved media type'):
            acquire.read_plan(self.plan)

    def test_media_type_is_sent_only_when_requested(self):
        request = self.source['requests'][0]
        settings = {'ACCTREPL_US_DATA_PROXY': 'http://proxy.invalid:3128'}
        with patch.dict('os.environ', settings), patch.object(
                acquire.socket, 'getaddrinfo', return_value=[(2, 1, 6, '', ('93.184.216.34', 443))]), patch.object(
                acquire, 'build_opener') as make:
            opener = make.return_value.open
            opener.side_effect = [Response(self.data), Response(self.data)]
            for req in (request, {**request, 'accept_media_type': 'text/html'}):
                with closing(OPEN_REMOTE(self.source, req)):
                    pass
            self.assertEqual([c.args[0].get_header('Accept') for c in opener.call_args_list],
                             [None, 'text/html'])

    def test_explicit_gzip_response_is_metered_and_preserved(self):
        packed = gzip.compress(self.data)
        for req in self.source['requests']:
            self.assertEqual(acquire.request_key(req), acquire.request_key({**req, 'http_content_encoding': 'identity'}))
            self.assertNotEqual(acquire.request_key(req), acquire.request_key({**req, 'http_content_encoding': 'gzip'}))
            req.update(http_content_encoding='gzip', estimated_bytes=len(packed), path='sample.csv.gz')
        self.write_plan()
        with self.assertRaisesRegex(acquire.Stop, 'gzip representation'):
            self.run_command('fetch', phase='pilot')
        response = Response(packed)
        response.headers['Content-Encoding'] = 'gzip'
        self.remote.side_effect = lambda *args: response
        pilot, = self.run_command('fetch', phase='pilot')['files']
        self.assertEqual(pilot['bytes'], len(packed))
        self.assertEqual(gzip.decompress(Path(pilot['path']).read_bytes()), self.data)
        self.run_command('pilot-ok', source='archive', note='Verified gzip checksum and two original rows')
        bulk, = self.run_command('fetch', phase='bulk')['files']
        self.assertTrue(bulk['cached'])
        self.assertEqual(self.run_command('estimate')['used_bytes'], len(packed))
        self.source['requests'][0]['byte_range'] = [0, 3]
        self.write_plan()
        with self.assertRaisesRegex(acquire.Stop, 'complete GET'):
            acquire.read_plan(self.plan)

    def test_nested_file_paths_conflict_in_either_order(self):
        pilot = self.source['requests'][0]
        for a, b in [('x', 'x/y/z'), ('x/y/z', 'x'), ('x/y', 'x/y')]:
            with self.subTest(paths=(a,b)):
                self.source['requests'] = [{**pilot, 'phase':'pilot', 'path':'x'},
                                           {**pilot, 'phase':'bulk', 'path':a},
                                           {**pilot, 'phase':'bulk', 'path':b}]
                self.write_plan()
                with self.assertRaisesRegex(acquire.Stop, 'overlap'):
                    acquire.read_plan(self.plan)
        self.source['requests'][-1]['path'] = 'x/y2'
        self.write_plan()
        acquire.read_plan(self.plan)

    def test_operator_hold_stops_only_the_assigned_paper_before_network(self):
        state = self.scratch / 'campaign/jobs/W123/state.json'
        state.parent.mkdir(parents=True)
        state.write_text(json.dumps({'operator_preparation_pause': True}))
        with self.assertRaisesRegex(acquire.Stop, 'paused by the operator'):
            self.run_command('fetch', phase='pilot')
        self.remote.assert_not_called()
        acquire.check_operator_pause(self.root, 'W124')
        state.write_text('{}')
        self.assertEqual(len(self.run_command('fetch', phase='pilot')['files']), 1)

    def test_global_pause_stops_fetch_before_network(self):
        marker = self.scratch / 'transfers/download-pause.json'
        marker.parent.mkdir(parents=True)
        marker.touch()
        with self.assertRaises(acquire.Stop) as stopped:
            self.run_command('fetch', phase='pilot')
        self.assertEqual(stopped.exception.reason, 'operator_paused')
        self.remote.assert_not_called()
        marker.unlink()
        self.assertEqual(len(self.run_command('fetch', phase='pilot')['files']), 1)

    def test_global_pause_after_first_chunk_prevents_next_read_and_partial_promotion(self):
        marker = self.scratch / 'transfers/download-pause.json'
        response = Response(self.data)
        received = []

        def first_chunk(size):
            self.assertFalse(received, 'read another chunk after the operator paused acquisition')
            chunk = response.read(min(size, 3))
            received.append(chunk)
            marker.touch()
            return chunk

        self.remote.side_effect = None
        self.remote.return_value = response
        with patch.object(response, 'read1', side_effect=first_chunk):
            with self.assertRaises(acquire.Stop) as stopped:
                self.run_command('fetch', phase='pilot')
        self.assertEqual(stopped.exception.reason, 'operator_paused')
        self.assertEqual(received, [self.data[:3]])
        self.assertEqual(self.run_command('estimate')['used_bytes'], 3)
        self.assertFalse(list(self.scratch.rglob('.partial-*')))
        self.assertFalse(list(self.scratch.rglob('sample.csv')))
        self.assertEqual(self.remote.call_count, 1)

    def test_partial_range_and_paper_wide_bulk_gate(self):
        self.source['requests'][0]['byte_range'] = [0, 3]
        second = {**self.source, 'id': 'other'}
        self.write_plan([second])
        self.remote.side_effect = lambda src, r, *_: Response(self.data[:4], 206, content_range=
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
        with self.assertRaisesRegex(acquire.Stop, 'bounded range') as rejected:
            self.run_command('fetch', phase='pilot')
        self.assertIn('HTTP 200',str(rejected.exception))
        self.assertIn(f'{len(self.data)} bytes in Content-Length',str(rejected.exception))
        self.assertEqual(self.run_command('estimate')['used_bytes'],0)
        self.remote.side_effect = lambda *args: Response(b'ab', 206, declared=4, content_range=
                                                         'bytes 0-3/22')
        with self.assertRaisesRegex(acquire.Stop, 'incomplete response'):
            self.run_command('fetch', phase='pilot')
        self.assertEqual(self.run_command('estimate')['used_bytes'], 2)
        self.assertFalse(list(self.scratch.rglob('.partial-*')))
        with self.assertRaisesRegex(acquire.Stop, 'downloaded and verified'):
            self.run_command('pilot-ok', source='archive', note='Checked')

    def test_approval_matches_exact_plan_and_bounds(self):
        self.source['requests'][0]['byte_range'] = [0, 3]
        self.source['requests'][0]['estimated_bytes'] = 4
        self.source['requests'][1]['estimated_bytes'] = acquire.BYTE_LIMIT
        self.write_plan()
        self.remote.side_effect = lambda src, r, *_: Response(self.data[:4], 206, content_range=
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
        stage = self.scratch / 'transfers/acquisition/W123/staging'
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
        self.assertFalse(self.scratch.exists())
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

    def census_plan(self):
        url = 'https://api.census.gov/data/2012/acs/acs5?get=B15002_001E&for=county:*'
        for req in self.source['requests']:
            req.update(url=url, census_key_from_env=True, accept_media_type='application/json',
                       estimated_bytes=1024)
        self.write_plan()
        return self.source['requests'][0]

    def test_census_key_is_private_on_the_wire_and_not_needed_for_reuse(self):
        req = self.census_plan()
        token = 'SyntheticCensusValue000'
        fixture = Response(b'[["B15002_001E","state","county"],["100","01","001"]]')
        fixture.headers['Content-Type'] = 'application/json; charset=UTF-8'
        self.remote.side_effect = OPEN_REMOTE
        with patch.dict(os.environ, {'ACCTREPL_US_DATA_PROXY': 'http://proxy.invalid:3128',
                                     'ACCTREPL_CENSUS_API_KEY': token}), patch.object(
                acquire, 'public_destination', side_effect=acquire.urlsplit), patch.object(
                    acquire, 'build_opener') as make:
            make.return_value.open.return_value = fixture
            pilot = self.run_command('fetch', phase='pilot')
            request = make.return_value.open.call_args.args[0]
            self.assertEqual(request.full_url, req['url'] + '&key=' + token)
            self.assertEqual(request.host, 'proxy.invalid:3128')
            self.assertEqual(request._tunnel_host, 'api.census.gov')
            self.assertNotIn(token, repr(request.header_items()))
        with patch.dict(os.environ, {'ACCTREPL_CENSUS_API_KEY': ''}):
            self.run_command('pilot-ok', source='archive', note='County fields checked')
            bulk = self.run_command('fetch', phase='bulk', offline=True)
            accepted = self.run_command('accept', source='archive', note='County fields checked')
        self.assertEqual(self.remote.call_count, 1)
        self.assertNotIn(token, repr((pilot, bulk, accepted, req)))
        for f in self.root.parent.rglob('*'):
            if f.is_file():
                self.assertNotIn(token.encode(), f.read_bytes())

    def test_census_opt_in_is_limited_to_public_table_queries(self):
        req = self.census_plan()
        base = req.copy()
        for change in [
            {'url': base['url'].replace('https:', 'http:')},
            {'url': base['url'].replace('api.census.gov', 'api.census.gov.example.org')},
            {'url': base['url'].replace('api.census.gov', 'api.census.gov:8443')},
            {'url': base['url'].replace('acs/acs5', 'other')},
            {'url': base['url'] + '&%6bey=private'},
            {'url': base['url'] + '&callback=test'},
            {'census_key_from_env': 'true'}, {'accept_media_type': 'text/html'},
            {'method': 'POST', 'body': {}}, {'byte_range': [0, 10]},
            {'http_content_encoding': 'gzip'}, {'range_chunk_bytes': 1024**2}
        ]:
            with self.subTest(change=change):
                self.source['requests'][0] = {**base, **change}
                self.write_plan()
                with self.assertRaises(acquire.Stop):
                    acquire.read_plan(self.plan)
        with self.assertRaisesRegex(acquire.Stop, 'out of URLs'):
            acquire.public_url(base['url'] + '&key=private')
        with patch.dict(os.environ, {'ACCTREPL_CENSUS_API_KEY': ''}):
            with self.assertRaisesRegex(acquire.Stop, 'ACCTREPL_CENSUS_API_KEY'):
                acquire.census_key()

    def test_census_redirect_and_split_token_are_discarded(self):
        req = self.census_plan()
        token = 'OnlyForPrivateRequests'
        headers = Message()
        headers['Location'] = 'https://example.org/?key=' + token
        with patch.dict(os.environ, {'ACCTREPL_US_DATA_PROXY': 'http://proxy.invalid:3128',
                                     'ACCTREPL_CENSUS_API_KEY': token}), patch.object(
                acquire, 'public_destination', side_effect=acquire.urlsplit), patch.object(
                    acquire, 'build_opener') as make:
            make.return_value.open.side_effect = acquire.HTTPError(
                req['url'], 302, 'redirect', headers, BytesIO())
            with self.assertRaisesRegex(acquire.Stop, 'redirected') as stop:
                OPEN_REMOTE(self.source, req)
            self.assertNotIn(token, str(stop.exception))
            self.assertEqual(make.return_value.open.call_count, 1)
            body = Response(json.dumps([['error'], [token]]).encode())
            body.headers['Content-Type'] = 'application/json'
            self.remote.side_effect = lambda *args: body
            with patch.object(acquire, 'CHUNK', 5), self.assertRaisesRegex(acquire.Stop, 'private value'):
                self.run_command('fetch', phase='pilot')
            self.assertFalse(list(self.scratch.rglob('.partial-*')))
        for f in self.root.parent.rglob('*'):
            if f.is_file():
                self.assertNotIn(token.encode(), f.read_bytes())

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

    def test_sec_bulk_gateway_retries_are_bounded_and_completed_files_resume(self):
        first, second = ('https://www.sec.gov/Archives/' + name for name in ('first.txt', 'second.txt'))
        self.source['requests'][1].update(url=first, path='first.txt')
        self.source['requests'].append({**self.source['requests'][1], 'url':second, 'path':'second.txt'})
        self.write_plan()
        self.run_command('fetch', phase='pilot')
        self.run_command('pilot-ok', source='archive', note='Verified the pilot')
        self.remote.side_effect = OPEN_REMOTE
        with (patch.dict(os.environ, {'ACCTREPL_US_DATA_PROXY':'http://proxy.invalid:3128'}),
              patch.object(acquire.socket, 'getaddrinfo', return_value=[(2, 1, 6, '', ('93.184.216.34', 443))]),
              patch.object(acquire, 'build_opener') as make, patch.object(acquire.time, 'sleep') as sleep):
            gateway = make.return_value.open
            def error(url, code):
                return acquire.HTTPError(url, code, 'Gateway error', Message(), BytesIO())
            gateway.side_effect = [error(first, 502), error(first, 504), Response(self.data),
                                   error(second, 504), error(second, 502), error(second, 504)]
            with self.assertRaisesRegex(acquire.Stop, 'HTTP 504'):
                self.run_command('fetch', phase='bulk')
            self.assertEqual([call.args[0].full_url for call in gateway.call_args_list], [first]*3 + [second]*3)
            self.assertEqual([call.args[0] for call in sleep.call_args_list], [5, 20, 5, 20])
            gateway.side_effect = [Response(self.data)]
            files = self.run_command('fetch', phase='bulk')['files']
            self.assertEqual([f['cached'] for f in files], [True, False])
            self.assertEqual(gateway.call_count, 7)
            self.assertEqual(gateway.call_args.args[0].full_url, second)
        self.assertEqual(self.run_command('estimate')['used_bytes'], len(self.data)*3)

    def sec_batch(self, count):
        pilot, template = self.source['requests']
        self.source['requests'] = [pilot] + [
            {**template, 'url': f'https://www.sec.gov/Archives/edgar/data/123/{i}.txt',
             'path': f'{i}.txt'} for i in range(count)]
        self.write_plan()
        self.run_command('fetch', phase='pilot')
        self.run_command('pilot-ok', source='archive', note='Verified the representative pilot')
        self.remote.reset_mock()

    def test_deferred_sec_filing_requires_completion_and_resumes_exact_gap(self):
        self.sec_batch(3)
        error = acquire.RetryableSecGatewayError('transient', 'HTTP 504')
        self.remote.side_effect = [Response(self.data), error, error, error, Response(self.data)]
        with patch.object(acquire.time, 'sleep'), self.assertRaisesRegex(acquire.Stop, '1 SEC filing'):
            self.run_command('fetch', phase='bulk', defer_sec_gateway_errors=True)
        with acquire.session(self.root, 'W123') as (_, db):
            self.assertEqual(db.execute("SELECT detail FROM events WHERE event='gateway_deferred'").fetchall(),
                             [('1.txt',)])
        with self.assertRaisesRegex(acquire.Stop, 'Finish and review'):
            self.run_command('accept', source='archive', note='Must refuse missing files')
        self.assertEqual(self.run_command('estimate')['requests_remaining'], 1)
        self.remote.side_effect = [Response(self.data)]
        files = self.run_command('fetch', phase='bulk')['files']
        self.assertEqual([f['cached'] for f in files], [True, False, True])
        self.assertEqual(self.remote.call_args.args[1]['path'], '1.txt')
        self.assertEqual(self.run_command('estimate')['used_bytes'], 4 * len(self.data))
        self.assertEqual(len(self.run_command('accept', source='archive', note='Checked all files')['files']), 3)

    def test_sec_deferral_stops_on_consecutive_failures_even_across_cached_success(self):
        self.sec_batch(4)
        error = acquire.RetryableSecGatewayError('transient', 'HTTP 502')
        self.remote.side_effect = [error] * 3 + [Response(self.data)] + [error] * 3
        with patch.object(acquire.time, 'sleep'), self.assertRaisesRegex(acquire.Stop, 'HTTP 502'):
            # A second isolated failure exceeds this test's one-file cap.
            with patch.object(acquire, 'MAX_SEC_DEFERRALS', 1):
                self.run_command('fetch', phase='bulk', defer_sec_gateway_errors=True)
        self.assertEqual(self.remote.call_count, 7)
        self.remote.reset_mock()
        self.remote.side_effect = error
        with patch.object(acquire.time, 'sleep'), self.assertRaisesRegex(acquire.Stop, 'HTTP 502'):
            self.run_command('fetch', phase='bulk', defer_sec_gateway_errors=True)
        self.assertEqual([c.args[1]['path'] for c in self.remote.call_args_list], ['0.txt']*3 + ['2.txt']*3)

    def test_sec_deferral_rejects_pilots_other_sources_and_non_gateway_errors(self):
        for phase in ('pilot', 'bulk'):
            with self.assertRaisesRegex(acquire.Stop, 'Deferral requires'):
                self.run_command('fetch', phase=phase, defer_sec_gateway_errors=True)
        self.remote.assert_not_called()
        self.sec_batch(2)
        with self.assertRaisesRegex(acquire.Stop, 'Deferral requires'):
            self.run_command('fetch', phase='bulk', offline=True, defer_sec_gateway_errors=True)
        for error in (acquire.Stop('transient', 'HTTP 429'), acquire.Stop('transient', 'Retry-After'),
                      acquire.Stop('unusable', 'incomplete response'),
                      acquire.RetryableSecGatewayError('network_error', 'network interrupted')):
            with self.subTest(error=str(error)):
                self.remote.reset_mock()
                self.remote.side_effect = error
                with patch.object(acquire.time, 'sleep'), self.assertRaisesRegex(acquire.Stop, str(error)):
                    self.run_command('fetch', phase='bulk', defer_sec_gateway_errors=True)
                self.assertEqual({c.args[1]['path'] for c in self.remote.call_args_list}, {'0.txt'})

    def test_gateway_retry_respects_source_phase_method_and_provider_directives(self):
        cases = [('sec.gov','bulk','GET',502,'120'), ('sec.gov','bulk','GET',429,None),
                 ('sec.gov','bulk','GET',403,None), ('sec.gov','pilot','GET',502,None),
                 ('sec.gov','bulk','POST',502,None), ('example.gov','bulk','GET',504,None)]
        with (patch.dict(os.environ, {'ACCTREPL_US_DATA_PROXY':'http://proxy.invalid:3128'}),
              patch.object(acquire.socket, 'getaddrinfo', return_value=[(2, 1, 6, '', ('93.184.216.34', 443))]),
              patch.object(acquire, 'build_opener') as make):
            for host, phase, method, code, after in cases:
                with self.subTest(host=host, phase=phase, method=method, code=code, after=after):
                    url = f'https://{host}/filing'
                    headers = Message()
                    if after:
                        headers['Retry-After'] = after
                    make.return_value.open.side_effect = acquire.HTTPError(url, code, 'HTTP error', headers, BytesIO())
                    with self.assertRaises(acquire.Stop) as caught:
                        OPEN_REMOTE(self.source, {'url':url, 'phase':phase, 'method':method})
                    self.assertNotIsInstance(caught.exception, acquire.RetryableSecGatewayError)

    def test_sec_connection_retry_is_limited_to_pre_body_bulk_interruptions(self):
        marker = 'private-proxy-value'
        errors = [(acquire.http.client.RemoteDisconnected(marker), True),
                  (acquire.URLError(ConnectionResetError(marker)), True),
                  (acquire.URLError(socket.timeout(marker)), True),
                  (acquire.URLError(OSError('Tunnel connection failed: 502 ' + marker)), True),
                  (OSError('Tunnel connection failed: 504 ' + marker), True),
                  (acquire.URLError(OSError('Tunnel connection failed: 429 ' + marker)), False),
                  (OSError('Tunnel connection failed: 407 ' + marker), False),
                  (acquire.URLError(ConnectionRefusedError(marker)), False),
                  (acquire.URLError(ssl.SSLError(marker)), False),
                  (PermissionError(marker), False), (acquire.URLError(marker), False)]
        with (patch.dict(os.environ, {'ACCTREPL_US_DATA_PROXY':'http://proxy.invalid:3128'}),
              patch.object(acquire.socket, 'getaddrinfo', return_value=[(2, 1, 6, '', ('93.184.216.34', 443))]),
              patch.object(acquire, 'build_opener') as make):
            for host, phase, method in [('sec.gov','bulk','GET'), ('sec.gov','pilot','GET'),
                                        ('sec.gov','bulk','POST'), ('example.gov','bulk','GET')]:
                req = {'url':f'https://{host}/filing', 'phase':phase, 'method':method}
                for error, retryable in errors:
                    with self.subTest(host=host, phase=phase, method=method, error=error):
                        make.return_value.open.side_effect = error
                        with self.assertRaises(acquire.Stop) as caught:
                            OPEN_REMOTE(self.source, req)
                        self.assertNotIn(marker, str(caught.exception))
                        expected = retryable and host == 'sec.gov' and phase == 'bulk' and method == 'GET'
                        self.assertEqual(isinstance(caught.exception, acquire.RetryableSecGatewayError), expected)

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
        with self.assertRaisesRegex(acquire.Stop, 'approved per-request') as rejected:
            self.run_command('fetch', phase='pilot')
        self.assertIn(f'{len(self.data)} bytes in Content-Length against a 7-byte cap',str(rejected.exception))
        self.assertEqual(self.run_command('estimate')['used_bytes'],0)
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
            request = {**self.source['requests'][0], 'http_content_encoding': 'gzip'}
            with closing(OPEN_REMOTE(self.source, request)):
                pass
            tls_opener.assert_called_once()
            proxy, target, method, headers, body, credential = tls_opener.call_args.args
            self.assertEqual((proxy.hostname, target.hostname, method),
                             ('proxy.invalid', 'example.gov', 'GET'))
            self.assertEqual(headers['Accept-Encoding'], 'gzip')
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
