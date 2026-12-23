"""An isolated main branch and bare origin exercise the release / approval boundary."""
from contextlib import redirect_stdout
from datetime import datetime, timedelta, timezone
from io import StringIO
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import types
import unittest
from unittest.mock import patch

from scripts import preparation_publish as release
from scripts import preparation_paths, rebuild_indexes, rebuild_site_inventory, site_progress, update_paper_catalog


def cmd(root, *args):
    return subprocess.check_output(['git', *args], cwd=root, stderr=subprocess.PIPE).decode().strip()


def put(root, path, data):
    target = release.location(root, path)
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(rebuild_indexes.encoded(data) if isinstance(data, (list, dict)) else data)


def staged_master(origin, path):
    return json.loads(cmd(origin, 'show', 'main:' + path))


class DailyRelease(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        parent = Path(self.tmp.name)
        self.root = parent / 'research'
        self.remote = parent / 'upstream.git'
        self.enterContext(patch.dict(os.environ, {preparation_paths.ENV: str(parent / 'private scratch')}))
        self.scratch = preparation_paths.scratch(self.root)
        self.campaign = preparation_paths.campaign(self.root)
        self.private = self.campaign / 'publication'
        cmd(parent, 'init', '--bare', '-b', 'main', str(self.remote))
        cmd(parent, 'init', '-b', 'main', str(self.root))
        env = patch.dict(os.environ, {'GIT_AUTHOR_NAME':'Example researcher', 'GIT_COMMITTER_NAME':'Example researcher',
                                     'GIT_AUTHOR_EMAIL':'test@example.invalid', 'GIT_COMMITTER_EMAIL':'test@example.invalid'})
        env.start()
        self.addCleanup(env.stop)
        # The preparation validator has its own provenance and schema tests.
        fake = types.ModuleType('scripts.preparation_record')
        fake.validate_record = lambda root, record, *, with_data=False: None
        modules = patch.dict(sys.modules, {'scripts.preparation_record':fake})
        modules.start()
        self.addCleanup(modules.stop)
        cmd(self.root, 'remote', 'add', 'origin', str(self.remote))
        put(self.root, '.gitignore', b'.local/\noutput/preparations/map.json\n')
        self.schema_present()
        schema_path = 'skills/check-replication-feasibility/references/feasibility_classification.schema.json'
        put(self.root, schema_path, (release.PROJECT/schema_path).read_bytes())
        papers = []
        queue = []
        for pid, family in [('W101','cited'), ('W102','cited'), ('jar-000000000001','jar')]:
            r = dict.fromkeys(update_paper_catalog.FIELDS)
            pk = pid if family == 'jar' else None
            r.update(paper_id=pid, title=pid, doi=f'10.test/{pid}', cohorts=['jar_package' if pk else 'top_100_cited'],
                     jar_packages=[{'package_id':pk}] if pk else [])
            papers.append(r)
            queue.append({'paper_id':pid,'package_id':pk,'cohort':family})
        jl, csv = update_paper_catalog.serialize_catalog(papers)
        put(self.root, release.CATALOG, jl)
        put(self.root, 'docs/papers.csv', csv)
        settings = {'cited':{'ids_by_verdict':{'preparation_required':['W101','W102']}},
                    'jar':{'ids_by_verdict':{'preparation_required':['jar-000000000001']}}}
        put(self.root, release.MANUAL, settings)
        self.date = datetime(2030,1,2,23,0,tzinfo=timezone.utc)
        self.stamp = '2030-01-01T11:00:00Z'
        put(self.root, release.PROGRESS, {'updated_at':self.stamp, **site_progress.cohort_progress(self.root)})
        cmd(self.root, 'add', '--', '.')
        put(self.root, 'site/files.json', rebuild_site_inventory.inventory(self.root))
        cmd(self.root, 'add', '--', 'site/files.json')
        cmd(self.root, 'commit', '-m', 'Portable project')
        self.base = cmd(self.root, 'rev-parse', 'HEAD')
        cmd(self.root, 'push', '-u', 'origin', 'main')
        put(self.scratch, release.QUEUE, {'selection_commit':self.base,'papers':queue})
        self.draft()

    def schema_present(self):
        put(self.root, release.SCHEMA, {'type':'object'})

    def draft(self, paper='W101', status='accepted', verdict='blocked'):
        record = {'paper_id':paper,'status':'blocked','recommended_verdict':verdict,
                  'package_id':paper if paper.startswith('jar-') else None,
                  'cohort':'jar' if paper.startswith('jar-') else 'cited',
                  'review':{'status':status,'reviewer':'reviewer' if status=='accepted' else None,'notes':[]},
                  'issues':[{'code':'historical_access','description':'The source supplies only revised data.','evidence':['Table 1']}]}
        put(self.root, self.prep(paper), record)
        if status == 'accepted':
            put(self.campaign, f'jobs/{paper}/state.json',
                {'preparation':record['status'],'preparation_sha256':release.digest((self.root / self.prep(paper)).read_bytes())})
        return record

    @staticmethod
    def prep(pid):
        return f'output/preparations/records/{pid}.json'

    def preview(self, **kw):
        return release.preview(self.root, now=self.date, **kw)

    def publisher_cli(self, *args):
        real_preview = release.preview
        stdout = StringIO()
        with (patch.object(sys, 'argv', ['publisher', '--root', str(self.root), *args]),
              patch.object(release, 'preview', side_effect=lambda root, include: real_preview(root, include, self.date)),
              redirect_stdout(stdout)):
            release.main()
        return json.loads(stdout.getvalue())

    def test_no_changes_until_approval_and_exact_review_scope(self):
        self.draft('W102', status='pending')
        put(self.root, 'output/preparations/map.json', {'private':'/private/map'})
        put(preparation_paths.transfers(self.root), 'data/private.csv', b'Private data')
        put(self.root, 'unrelated.txt', b'user edit')
        cmd(self.root, 'add', '--', 'unrelated.txt')
        token, preview = self.preview()
        self.assertEqual(preview['counts']['cited']['blocked'], 1)
        self.assertEqual(preview['counts']['jar']['preparation_required'], 1)
        a_second_later, _ = release.preview(self.root, now=self.date+timedelta(seconds=5))
        self.assertEqual(a_second_later, token)
        self.assertEqual(cmd(self.remote,'rev-parse','main'),self.base)
        self.assertEqual(cmd(self.root,'diff','--cached','--name-only'),'unrelated.txt')
        self.assertTrue({self.prep('W101'),release.MANUAL,release.PROGRESS} <= preview['files'].keys())
        self.assertFalse({self.prep('W102'),'output/preparations/map.json','unrelated.txt'} & preview['files'].keys())
        target, message = release.approve(self.root, token)
        self.assertEqual(cmd(self.remote,'rev-parse','main'),target)
        self.assertEqual(cmd(self.root,'rev-parse','main'),self.base)
        self.assertIn('staging', message)
        self.assertEqual(cmd(self.root,'diff','--cached','--name-only'),'unrelated.txt')
        settings=staged_master(self.remote,release.MANUAL)
        self.assertEqual(settings['cited']['ids_by_verdict']['blocked'],['W101'])
        self.assertEqual(staged_master(self.remote,release.PROGRESS)['cited']['classes']['preparation_required']['unexecuted'],1)
        self.assertEqual(release.approve(self.root, token, sync=False)[0],target)
        again, next_p = self.preview()
        self.assertEqual(next_p['parent'], target)
        self.assertFalse(next_p['files'])
        self.assertEqual(release.approve(self.root,again,sync=False)[0],target)

    def test_quiet_day_timestamp_once(self):
        (self.root / self.prep('W101')).unlink()
        token, p = self.preview()
        self.assertEqual(set(p['files']),{release.PROGRESS})
        target, msg = release.approve(self.root,token)
        self.assertEqual(cmd(self.root,'rev-parse','main'),target)
        self.assertIn('fast-forwarded', msg)
        self.assertFalse(self.preview()[1]['files'])
        next_token, p = release.preview(self.root, now=self.date+timedelta(days=1))
        self.assertNotEqual(next_token,token)
        self.assertEqual(set(p['files']),{release.PROGRESS})

    def test_preview_saved_before_scratch_migration_uses_the_same_queue_and_approves(self):
        put(self.scratch, release.RETAIN_VERDICTS, ['W101'])
        _, snapshot = self.preview()
        legacy = preparation_paths.LEGACY_CAMPAIGN + '/'
        snapshot['sources'] = {(legacy + key.removeprefix('campaign/') if key.startswith('campaign/') else key): value
                               for key, value in snapshot['sources'].items()}
        token = release.store_manifest(self.private, snapshot)
        saved = self.private / 'previews' / (token + '.json')
        commit, _ = release.approve(self.root, token)
        self.assertEqual(commit, cmd(self.remote, 'rev-parse', 'main'))
        self.assertEqual(release.digest(saved.read_bytes()), token)
        self.assertFalse((self.root / preparation_paths.LEGACY_CAMPAIGN).exists())

    def test_scheduled_timestamp_push_once_and_manual_preview_stays_local(self):
        (self.root / self.prep('W101')).unlink()
        old = staged_master(self.remote, release.PROGRESS)
        inspection = self.publisher_cli('preview')
        self.assertTrue(inspection['timestamp_only'])
        self.assertIsNone(inspection['published_commit'])
        self.assertEqual(cmd(self.remote, 'rev-parse', 'main'), self.base)
        with patch.object(release.shutil, 'which', return_value=None) as notify:
            published = self.publisher_cli('preview', '--publish-timestamp-only', '--notify')
            notify.assert_not_called()
        commit = published['published_commit']
        self.assertEqual(published['preview'], inspection['preview'])
        self.assertEqual(commit, cmd(self.remote, 'rev-parse', 'main'))
        self.assertEqual(self.publisher_cli('pending')['published_commit'], commit)
        self.assertEqual(cmd(self.remote, 'diff', '--name-only', self.base, commit), release.PROGRESS)
        old['updated_at'] = self.date.isoformat(timespec='seconds').replace('+00:00', 'Z')
        self.assertEqual(staged_master(self.remote, release.PROGRESS), old)
        self.assertFalse(self.publisher_cli('preview', '--publish-timestamp-only')['files'])
        self.assertEqual(cmd(self.remote, 'rev-parse', 'main'), commit)

    def test_scheduled_report_requires_confirmation_even_with_a_retained_verdict(self):
        put(self.scratch, release.RETAIN_VERDICTS, ['W101'])
        with patch.object(release.shutil, 'which', return_value=None) as notify:
            held = self.publisher_cli('preview', '--publish-timestamp-only', '--notify')
            notify.assert_called_once_with('notify-send')
        self.assertIn(self.prep('W101'), held['files'])
        self.assertFalse(held['verdict_changes'])
        self.assertFalse(held['timestamp_only'])
        self.assertIsNone(held['published_commit'])
        self.assertEqual(cmd(self.remote, 'rev-parse', 'main'), self.base)
        release.approve(self.root, held['preview'])
        self.date += timedelta(days=1)
        quiet = self.publisher_cli('preview', '--publish-timestamp-only')
        self.assertTrue(quiet['preserved_manual_decisions'])
        self.assertTrue(quiet['timestamp_only'])
        self.assertEqual(quiet['published_commit'], cmd(self.remote, 'rev-parse', 'main'))

    def test_progress_only_file_can_still_need_review(self):
        (self.root / self.prep('W101')).unlink()
        path = self.root / release.PROGRESS
        original = path.read_bytes()
        for change in ('execution breakdown', 'reformat', 'file mode'):
            with self.subTest(change=change):
                doc = json.loads(original)
                if change == 'execution breakdown':
                    cell = doc['cited']['classes']['preparation_required']
                    cell['executed'] += 1
                    cell['unexecuted'] -= 1
                raw = json.dumps(doc, separators=(',', ':')).encode() if change == 'reformat' else rebuild_indexes.encoded(doc)
                path.write_bytes(raw)
                path.chmod(0o755 if change == 'file mode' else 0o644)
                cmd(self.root, 'add', release.PROGRESS)
                cmd(self.root, 'commit', '-m', change)
                cmd(self.root, 'push', 'origin', 'main')
                parent = cmd(self.remote, 'rev-parse', 'main')
                held = self.publisher_cli('preview', '--publish-timestamp-only')
                self.assertEqual(held['files'], [release.PROGRESS])
                self.assertFalse(held['timestamp_only'])
                self.assertIsNone(held['published_commit'])
                self.assertEqual(cmd(self.remote, 'rev-parse', 'main'), parent)

    def test_fast_forward_adopts_identical_untracked_review_and_preserves_local_edits(self):
        put(self.root,'untouched.txt', b'local work')
        token, _ = self.preview()
        target, message = release.approve(self.root, token)
        self.assertIn('fast-forwarded', message)
        self.assertEqual(cmd(self.root,'rev-parse','HEAD'),target)
        self.assertEqual((self.root/'untouched.txt').read_bytes(),b'local work')
        self.assertEqual(cmd(self.root,'diff','--cached','--name-only'),'')

    def test_source_changes_cancel_approval(self):
        token,_ = self.preview()
        self.draft(verdict='undetermined')
        with self.assertRaisesRegex(ValueError, 'changed'):
            release.approve(self.root,token)
        self.assertEqual(cmd(self.remote,'rev-parse','main'), self.base)

    def test_new_review_of_already_published_hold_waits_for_following_release(self):
        path = self.prep('W101')
        hold = self.draft(verdict=None)
        hold['status'] = 'unresolved'
        put(self.root, path, hold)
        put(self.campaign, 'jobs/W101/state.json',
            {'preparation':'unresolved','preparation_sha256':release.digest((self.root / path).read_bytes())})
        first, _ = self.preview()
        release.approve(self.root, first)
        self.draft('W102')
        token, snapshot = self.preview()
        self.assertNotIn(path, snapshot['files'])
        self.draft(verdict='undetermined')
        released, _ = release.approve(self.root, token, sync=False)
        self.assertEqual(json.loads(cmd(self.remote, 'show', released+':'+path)), hold)
        self.assertIn(path, self.preview()[1]['files'])

    def test_concurrent_new_review_waits_for_next_release(self):
        token, p = self.preview()
        diff = (self.private / 'diffs' / (p['diff_sha256'] + '.patch')).read_bytes()
        self.assertEqual(release.digest(diff), p['diff_sha256'])
        self.assertIn(self.prep('W101').encode(), diff)
        self.draft('W102')
        released, _ = release.approve(self.root, token, sync=False)
        self.assertNotIn(self.prep('W102'), cmd(self.remote, 'ls-tree', '-r', '--name-only', released))
        self.assertIn(self.prep('W102'), self.preview()[1]['files'])

    def test_coordinator_must_bind_independent_preparation_review(self):
        name = 'jobs/W101/state.json'
        path = release.location(self.campaign, name)
        path.unlink()
        self.assertNotIn(self.prep('W101'), self.preview()[1]['files'])
        put(self.campaign, name, {'preparation':'blocked','preparation_sha256':'0'*64})
        with self.assertRaisesRegex(ValueError, 'reviewed bytes'):
            self.preview()

    def test_retry_keeps_only_the_exact_last_accepted_record_and_surfaces_budget(self):
        path = self.prep('W101')
        state = 'jobs/W101/state.json'
        budget = {'estimated_bytes':120_000_000_000, 'limit_bytes':100_000_000_000,
                  'estimated_seconds':None, 'limit_seconds':43_200, 'actual_bytes':4096, 'actual_seconds':2,
                  'basis':'Historical archive size; timing estimate unavailable.', 'approval':None}
        self.draft('W102')
        for disposition in ('awaiting_approval', 'unresolved'):
            doc = self.draft(verdict=None)
            doc.update(status=disposition, download_budget=budget)
            put(self.root, path, doc)
            sha = release.digest((self.root / path).read_bytes())
            for current in ('queued', 'running', 'paused', 'reserved'):
                with self.subTest(record=disposition, job=current):
                    put(self.campaign, state, {'preparation':current, 'preparation_sha256':sha})
                    _, preview = self.preview()
                    self.assertEqual(preview['files'][path], sha)
                    self.assertIn(self.prep('W102'),preview['files'])
                    entry = next(item for item in preview['preparations'] if item['paper_id']=='W101')
                    if disposition == 'awaiting_approval':
                        self.assertEqual(entry['download_budget'], budget)
                        self.assertIn('separate acquisition approval', entry['acquisition_action'])
                    else:
                        self.assertNotIn('download_budget', entry)
            doc['review']['status'] = 'pending'
            put(self.root, path, doc)
            with self.assertRaisesRegex(ValueError, 'reviewed bytes'):
                self.preview()

    def test_file_integrity_and_head_guard(self):
        token,p = self.preview()
        sha = p['files'][self.prep('W101')]
        blob = self.private / 'blobs' / sha
        before = blob.read_bytes()
        blob.write_bytes(b'changed')
        with self.assertRaisesRegex(ValueError, 'bytes changed'):
            release.approve(self.root,token)
        blob.write_bytes(before)
        cmd(self.root, 'commit','--allow-empty','-m','outside edit')
        cmd(self.root, 'push','origin','main')
        with self.assertRaisesRegex(ValueError, 'advanced'):
            release.approve(self.root,token)

    def test_newer_manual_and_symlink_protection(self):
        settings = json.loads((self.root / release.MANUAL).read_bytes())
        release.set_verdict(settings,'cited','W101','not_applicable')
        put(self.root, release.MANUAL, settings)
        token, p = self.preview()
        self.assertEqual(p['preserved_manual_decisions'][0]['paper_id'],'W101')
        self.assertNotIn(release.MANUAL,p['files'])
        release.approve(self.root,token,sync=False)
        other = self.root/self.prep('W102')
        other.symlink_to(self.root/self.prep('W101'))
        with self.assertRaisesRegex(ValueError,'symlink'):
            self.preview()

    def test_changed_remote_manual_takes_precedence(self):
        settings = json.loads((self.root / release.MANUAL).read_bytes())
        release.set_verdict(settings,'cited','W101','not_applicable')
        put(self.root, release.MANUAL, settings)
        cmd(self.root,'add','--',release.MANUAL)
        cmd(self.root,'commit','-m','Decide against this paper')
        cmd(self.root,'push','origin','main')
        _,p = self.preview()
        self.assertEqual(p['preserved_manual_decisions'][0]['paper_id'],'W101')
        self.assertNotIn(release.MANUAL,p['files'])

    def test_review_can_restore_selection_class_until_a_new_preparation_arrives(self):
        path = self.prep('W101')
        cmd(self.root, 'add', '--', path)
        cmd(self.root, 'commit', '-m', 'Publish original preparation before reassessment')
        cmd(self.root, 'push', 'origin', 'main')
        review = {'classification': 'preparation_required', 'evidence': {'preparation': path}}
        with patch('scripts.feasibility_review.load', return_value=review):
            _, held = self.preview()
            self.assertEqual(held['verdict_changes'], [])
            self.assertEqual([r['paper_id'] for r in held['preserved_manual_decisions']], ['W101'])
            self.assertNotIn(release.MANUAL, held['files'])
            self.draft(verdict='undetermined')
            _, changed = self.preview()
            self.assertEqual(changed['verdict_changes'][0]['to'], 'undetermined')
            self.assertIn(release.MANUAL, changed['files'])

    def test_explicitly_retained_verdict_publishes_the_review_without_changing_the_class(self):
        put(self.scratch, release.RETAIN_VERDICTS, ['W101'])
        token, preview = self.preview()
        self.assertIn(self.prep('W101'), preview['files'])
        self.assertNotIn(release.MANUAL, preview['files'])
        self.assertEqual([p['paper_id'] for p in preview['preserved_manual_decisions']], ['W101'])
        self.assertIn(release.RETAIN_VERDICTS, preview['sources'])
        put(self.scratch, release.RETAIN_VERDICTS, [])
        with self.assertRaisesRegex(ValueError, 'changed'):
            release.approve(self.root, token)
        put(self.scratch, release.RETAIN_VERDICTS, ['W101'])
        release.approve(self.root, token)
        self.assertEqual(staged_master(self.remote, self.prep('W101'))['recommended_verdict'], 'blocked')
        self.assertIn('W101', staged_master(self.remote, release.MANUAL)['cited']['ids_by_verdict']['preparation_required'])

    def test_approved_infrastructure_chain(self):
        (self.root / release.SCHEMA).unlink()
        cmd(self.root,'add','-u','--',release.SCHEMA)
        cmd(self.root,'commit','-m','Older main without preparation schema')
        cmd(self.root,'push','origin','main')
        old = cmd(self.remote,'rev-parse','main')
        with self.assertRaisesRegex(ValueError,'include-commit'):
            self.preview()
        cmd(self.root,'switch','-c','create-private-bootstrap')
        self.schema_present()
        cmd(self.root,'add','--',release.SCHEMA)
        cmd(self.root,'commit','-m','Bootstrap preparation support')
        infra=cmd(self.root,'rev-parse','HEAD')
        cmd(self.root,'update-ref','refs/preparation/bootstrap',infra)
        cmd(self.root,'switch','main')
        cmd(self.root,'branch','-D','create-private-bootstrap')
        token,p = self.preview(include=infra)
        self.assertEqual(p['bootstrap_files'],[release.SCHEMA])
        self.assertEqual(p['parent'],infra)
        held = self.publisher_cli('preview', '--include-commit', infra, '--publish-timestamp-only')
        self.assertFalse(held['timestamp_only'])
        self.assertIsNone(held['published_commit'])
        self.assertEqual(cmd(self.remote,'rev-parse','main'),old)
        new,_=release.approve(self.root,token,sync=False)
        self.assertEqual(cmd(self.remote,'rev-parse',new+'^'),infra)
        self.assertFalse(self.preview(include=infra)[1]['bootstrap_files'])

    def test_disallowed_bootstrap_and_duplicate_queue(self):
        put(self.root,'local-key-material.txt',b'private')
        cmd(self.root,'add','--','local-key-material.txt')
        cmd(self.root,'commit','-m','A file outside the approved bootstrap')
        with self.assertRaisesRegex(ValueError,'Unexpected first-party'):
            self.preview(include=cmd(self.root,'rev-parse','HEAD'))
        queue=json.loads(release.read(self.scratch, release.QUEUE))
        queue['papers'].append(queue['papers'][0])
        put(self.scratch,release.QUEUE,queue)
        with self.assertRaisesRegex(ValueError,'repeated'):
            self.preview()
