"""Campaign concurrency, evidence and operator-intervention tests without live agents or downloads."""
from contextlib import redirect_stdout
import hashlib
import io
import json
import os
from pathlib import Path
import subprocess
import tempfile
import threading
import unittest
from unittest.mock import patch

from scripts import preparation_campaign as c


class PreparationCampaignTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name) / 'git'
        self.root.mkdir()
        self.store = c.directory(self.root)
        self.rows = [dict(paper_id=p,package_id=p if n else None,cohort='jar' if n else 'cited',
                          verdict='preparation_required',input_hashes={}) for n,p in enumerate(c.PILOTS)]
        self.row = self.rows[0]
        self.pid = self.row['paper_id']

    def test_queue_freeze_selection_and_pin_immutability(self):
        rows = self.rows + [dict(self.row,paper_id=f'W{n}') for n in range(112)] + [
            dict(self.rows[1],paper_id=f'jar-{n:012x}',package_id=f'jar-{n:012x}') for n in range(84)]
        common = 'fixtures/record.json'
        c.write(self.root/common,{'fixture':True})
        c.write(self.root/'site/progress_overrides.json',{'cited':{},'jar':{}})
        source = self.root/'docs/papers.jsonl'
        source.parent.mkdir()
        row = dict.fromkeys(('sample_path','model_path','reading_json','pdf_path','feasibility_execution_path',
                             'feasibility_reproduction_path'),common)
        source.write_text(''.join(json.dumps(dict(row,paper_id=p['paper_id']))+'\n' for p in rows))
        for cmd in (['init','-q'],['add','site/progress_overrides.json'],
                    ['-c','user.name=Fixture','-c','user.email=fixture@example.test','commit','-qm','fixture']):
            subprocess.run(['git',*cmd],cwd=self.root,check=True)
        with patch.object(c.site_progress,'preparation_selection',return_value=rows):
            doc = c.initialize(self.root)
        self.assertEqual(len(doc['papers']),198)
        self.assertEqual([p['paper_id'] for p in doc['papers'][:2]],list(c.PILOTS))
        self.assertEqual(c.initialize(self.root),doc)
        c.check_pins(self.root,doc['papers'][0])
        c.write(self.root/common,{'edited':True})
        with self.assertRaisesRegex(ValueError,'input changed'):
            c.check_pins(self.root,doc['papers'][0])

    def test_external_reservation_guards_both_pilots_and_worker_identity(self):
        later = dict(self.row,paper_id='W100')
        for p in (self.rows[1],later):
            with self.assertRaisesRegex(ValueError,'earlier pilots'):
                c.reserve(self.root,self.rows+[later],p['paper_id'],'owner')
        c.reserve(self.root,self.rows,self.pid,'external-worker')
        with self.assertRaisesRegex(ValueError,'already reserved'):
            c.reserve(self.root,self.rows,self.rows[1]['paper_id'],'other')
        home = self.store/'external'/self.pid
        draft = home/'draft.json'
        proof = home/'review.json'
        c.write(draft, dict(self.row,status='blocked'))
        c.write(proof,dict(reviewer='builder',draft_sha256=c.sha(draft),notes=['x'],accepted=True))
        with self.assertRaisesRegex(ValueError,'independent'):
            c.adopt(self.root,self.row,'external-worker',draft,'builder',proof)
        c.write(proof,dict(reviewer='reviewer',draft_sha256=c.sha(draft),notes=['x'],accepted=True))
        with self.assertRaisesRegex(ValueError,'owner'):
            c.adopt(self.root,self.row,'other',draft,'builder',proof)
        def accept(*args):
            doc = c.read(draft)
            c.write(c.artifact(self.root,self.pid),dict(doc,recommended_verdict='blocked'))
        with patch.object(c,'tool',side_effect=accept):
            self.assertEqual(c.adopt(self.root,self.row,'external-worker',draft,'builder',proof),'blocked')
        self.assertIsNone(c.paper_state(self.root,self.pid)[1]['reservation'])
        c.reserve(self.root,self.rows,self.rows[1]['paper_id'],'second')

    def test_different_cohort_never_promoted(self):
        draft = self.root/'draft.json'
        c.write(draft,dict(self.row,cohort='jar'))
        with patch.object(c,'tool') as tool, self.assertRaisesRegex(ValueError,'cohort'):
            c.accepted_draft(self.root,self.row,draft,self.root/'review.json','builder')
        tool.assert_not_called()

    def test_scientific_review_checks_canonical_evidence_first(self):
        folder = self.store / 'jobs' / self.pid / 'prep-1'
        draft = folder / 'work/draft.json'
        c.write(draft, {'paper_id': self.pid})
        c.set_state(self.root, self.pid, active_job=folder.name)
        with patch.object(c, 'tool', side_effect=ValueError('Wrong skill version')) as validate, \
                patch.object(c, 'launch') as launch:
            with self.assertRaisesRegex(ValueError, 'Wrong skill version'):
                c.review_draft(self.root, self.row, draft, 'worker', folder, 1)
            validate.assert_called_once_with(self.root, 'preparation_record.py', 'validate', draft, '--for-review')
            launch.assert_not_called()
        with patch.object(c, 'tool'), patch.object(
                c, 'launch', return_value=('reviewer', '{"accepted":true,"notes":["Evidence checked"]}')) as launch:
            proof = c.review_draft(self.root, self.row, draft, 'worker', folder, 1)
            self.assertIn(str(folder / 'skill/SKILL.md'), launch.call_args.args[3])
            self.assertEqual(c.read(proof)['draft_sha256'], c.sha(draft))

    def store_returned_draft(self, pid, error=c.REVIEW_CORRECTION):
        job = self.store / 'jobs' / pid / 'prep-correction'
        draft = job / 'work/draft.json'
        c.write(draft, {'paper_id': pid})
        digest = c.sha(draft)
        c.write(job / f'rejected-{digest}.json', c.read(draft))
        c.write(job / 'rejection.json', {'accepted': False, 'notes': ['Check the identifier'], 'draft_sha256': digest})
        c.write(job / 'revision.json', {'review': str(job/'rejection.json'), 'draft_sha256': digest,
                                        'validation_error': 'Add the missing source'})
        c.set_state(self.root, pid, preparation='paused', preparation_error=error, active_job=job.name)
        return job

    def test_scratch_setting_and_historical_review_reference(self):
        config = self.root / c.preparation_paths.CONFIG
        c.write(config, {'path':'../private-data'})
        self.store = c.directory(self.root)
        self.assertEqual(self.store, self.root.parent/'private-data/campaign')
        job = self.store_returned_draft(self.pid)
        revision = c.read(job/'revision.json')
        old_roots = (
            self.root / c.preparation_paths.LEGACY_CAMPAIGN,
            self.root.parent / c.preparation_paths.LEGACY_SCRATCH / 'campaign',
        )
        for old_root in old_roots:
            with self.subTest(old_root=old_root):
                historic = old_root / job.relative_to(self.store) / 'rejection.json'
                c.write(job/'revision.json', {**revision, 'review':str(historic)})
                self.assertEqual(c.correction_draft(job, c.REVIEW_CORRECTION, root=self.root),
                                 revision['draft_sha256'])
                self.assertEqual(c.preparation_paths.campaign_file(self.root, historic), job/'rejection.json')
                self.assertFalse(old_root.exists())
                with self.assertRaises(ValueError):
                    c.preparation_paths.campaign_file(self.root, old_root/'jobs/../../outside.json')
        for setting in ('../overridden', '.', '..'):
            with self.subTest(setting=setting), patch.dict(os.environ, {c.preparation_paths.ENV:setting}):
                if setting == '../overridden':
                    self.assertEqual(c.directory(self.root), self.root.parent/'overridden/campaign')
                else:
                    with self.assertRaisesRegex(ValueError, 'outside the repository'):
                        c.directory(self.root)

    @patch.dict(os.environ)
    def test_default_preparation_scratch_and_explicit_override(self):
        paths = c.preparation_paths
        os.environ.pop(paths.ENV, None)
        local = self.root / paths.LOCAL_SCRATCH
        outside = self.root.parent / paths.LEGACY_SCRATCH
        outside.mkdir(parents=True)
        self.assertEqual(paths.scratch(self.root), local)
        self.assertFalse(local.exists())
        c.write(self.root / paths.CONFIG, {'path': str(outside)})
        self.assertEqual(paths.scratch(self.root), outside)
        os.environ[paths.ENV] = paths.LOCAL_SCRATCH
        self.assertEqual(paths.scratch(self.root), local)

    @patch.dict(os.environ)
    def test_preparation_scratch_rejects_checkout_aliases(self):
        paths = c.preparation_paths
        local = self.root / paths.LOCAL_SCRATCH
        local.parent.mkdir()
        external = self.root.parent / 'other'
        external.mkdir()
        local.symlink_to(external, target_is_directory=True)
        os.environ[paths.ENV] = paths.LOCAL_SCRATCH
        with self.assertRaisesRegex(ValueError, 'Unexpected symlink'):
            paths.scratch(self.root)
        alias = self.root / '.local/alias'
        alias.symlink_to(external, target_is_directory=True)
        for prohibited in ('.local', '.local/alias', 'output/preparations'):
            os.environ[paths.ENV] = prohibited
            with self.subTest(prohibited=prohibited):
                with self.assertRaisesRegex(ValueError, 'outside the repository'):
                    paths.scratch(self.root)

    def test_retry_and_paper_resume_preserve_operator_maintenance_hold(self):
        pause = self.store/'paused.json'
        c.write(pause, {'operator': True, 'paper_id': None})
        c.resume(self.root, self.rows)
        with self.assertRaisesRegex(ValueError, 'operator has paused'), patch.object(c, 'launch') as worker:
            c.run_pipeline(self.root, self.rows, set(), 'all', True)
        worker.assert_not_called()
        self.assertTrue(pause.exists())

    def test_automatic_corrections_preserve_holds_proofs_and_working_copy(self):
        labels = ('review','validation','operator','size','service','reserved','bad_proof')
        rows = {label:dict(self.row,paper_id=f'W{900+n}') for n,label in enumerate(labels)}
        jobs = {k:self.store_returned_draft(row['paper_id'], c.VALIDATION_CORRECTION if k=='validation'
                                            else c.REVIEW_CORRECTION) for k,row in rows.items()}
        for key, changes in [('operator',{'operator_preparation_pause':True}),
                             ('size',{'preparation':'awaiting_approval'}), ('service',{'preparation_service_hold':'quota'}),
                             ('reserved',{'reservation':'another-controller'})]:
            c.set_state(self.root, rows[key]['paper_id'], **changes)
        c.write(jobs['bad_proof']/'rejection.json', {'accepted':True,'notes':['ok'],'draft_sha256':'0'*64})
        c.write(self.store/'paused.json', {'reason':'quota'})
        self.assertEqual(c.requeue_corrections(self.root, rows.values())['queued'], [])
        (self.store/'paused.json').unlink()
        result = c.requeue_corrections(self.root, rows.values())
        self.assertEqual(set(result['queued']), {rows[k]['paper_id'] for k in ('review','validation')})
        self.assertEqual(set(result['needs_attention']), {rows['bad_proof']['paper_id']})
        self.assertEqual(c.requeue_corrections(self.root, rows.values())['queued'], [])
        pid = rows['review']['paper_id']
        state = c.paper_state(self.root, pid)[1]
        self.assertEqual((state['active_job'],state['preparation_resumes'],state['reproduction']), ('prep-correction',1,'waiting'))
        self.assertFalse(c.artifact(self.root, pid).exists())
        c.set_state(self.root, pid, preparation='paused', preparation_error=c.REVIEW_CORRECTION)
        with patch.object(c.time,'time',return_value=0):
            self.assertEqual(c.requeue_corrections(self.root, [rows['review']])['deferred'], [pid])
        with patch.object(c.time,'time',return_value=10**10):
            self.assertEqual(c.requeue_corrections(self.root, [rows['review']])['queued'], [pid])

    def test_dispatcher_processes_returned_draft_without_operator_resume(self):
        for row in self.rows:
            c.set_state(self.root,row['paper_id'],preparation='blocked',reproduction='inapplicable')
        row = dict(self.row, paper_id='W900')
        calls = []
        def prepare(root, assigned, lease):
            calls.append(assigned['paper_id'])
            if len(calls)==1:
                self.store_returned_draft(assigned['paper_id'])
                raise ValueError(c.REVIEW_CORRECTION)
            self.assertTrue((self.store/'jobs/W900/prep-correction/revision.json').is_file())
            c.set_state(root,'W900',preparation='unresolved',reproduction='inapplicable')
        with patch.object(c,'prepare_one',side_effect=prepare):
            result=c.run_pipeline(self.root,self.rows+[row],set(),'prep',False)
        self.assertEqual(calls,['W900','W900'])
        self.assertEqual(result['failures'],[])

    def test_new_worker_gets_fresh_review_after_fixing_supporting_records(self):
        job=self.store_returned_draft(self.pid)
        draft=job/'work/draft.json'
        with patch.object(c,'tool'), patch.object(c,'launch', side_effect=[
                ('reviewer-one','{"accepted":false,"notes":["Fix the evidence pointer"]}'),
                ('reviewer-two','{"accepted":true,"notes":["Corrected pointer verified"]}')]) as launch:
            first=c.review_draft(self.root,self.row,draft,'preparer-one',job,1)
            self.assertEqual(c.review_draft(self.root,self.row,draft,'preparer-one',job,1),first)
            second=c.review_draft(self.root,self.row,draft,'preparer-two',job,1)
            self.assertTrue(c.read(second)['accepted'])
            self.assertEqual(launch.call_count,2)
        self.assertEqual(c.stop_reason('Incomplete response returned, reason: max_output_tokens'),'output_limit')

    def test_prune_failed_pilot_without_a_manual_recommendation(self):
        failed = dict(self.row, status='unresolved', recommended_verdict=None)
        draft, proof = self.root/'draft.json', self.root/'review.json'
        c.write(draft, failed)
        c.write(proof, {'reviewer':'reviewer', 'draft_sha256':c.sha(draft)})
        staging = c.preparation_paths.transfers(self.root)/'acquisition'/self.pid/'staging'
        staging.mkdir(parents=True)
        with patch.object(c,'tool',side_effect=lambda *args: c.write(c.artifact(self.root,self.pid),failed)), \
                patch.object(c.subprocess,'run') as command:
            self.assertEqual(c.accepted_draft(self.root,self.row,draft,proof,'builder'),'unresolved')
        self.assertEqual(command.call_args.args[0][-3:], ['prune','--paper',self.pid])

    def test_pipeline_prepares_serially_and_overlaps_reproduction(self):
        built = threading.Event()
        started = threading.Event()
        order = []
        def prepare(root, row, lease):
            order.append(row['paper_id'])
            if row != self.row:
                self.assertEqual(c.paper_state(root,self.pid)[1]['preparation'],'prepared')
                self.assertTrue(started.wait(9))
                built.set()
            c.set_state(root,row['paper_id'],preparation='prepared',reproduction='queued')
        def reproduce(root,row,lease):
            if row==self.row:
                started.set()
                self.assertTrue(built.wait(9))
            c.set_state(root,row['paper_id'],reproduction='accepted')
        with patch.object(c,'prepare_one',side_effect=prepare),patch.object(c,'reproduction_one',side_effect=reproduce):
            result=c.run_pipeline(self.root,self.rows,set(),'all',False,preparation_slots=2,reproduction_slots=2)
        self.assertEqual(result['failures'],[])
        self.assertEqual(order,list(c.PILOTS))
        with patch.object(c,'launch',side_effect=AssertionError('unnecessary worker')):
            self.assertEqual(c.watch(self.root,self.rows,set(),'all',1),{'finished':2})

    def test_two_slots_per_stage_overlap_without_duplicate_papers(self):
        for pilot in self.rows:
            c.set_state(self.root, pilot['paper_id'], preparation='blocked', reproduction='inapplicable')
        queued = [dict(self.row, paper_id=f'W80{i}') for i in range(3)]
        prepared = [dict(self.row, paper_id=f'W90{i}') for i in range(2)]
        for paper in prepared:
            c.set_state(self.root, paper['paper_id'], preparation='prepared', reproduction='queued')
        first_wave = threading.Barrier(4, timeout=8)
        first_pairs = {('W800', 'preparation'), ('W801', 'preparation'),
                       ('W900', 'reproduction'), ('W901', 'reproduction')}
        mutex = threading.Lock()
        active = set()
        seen = set()

        def start(pid, stage):
            with mutex:
                self.assertNotIn(pid, {paper for paper, _ in active})
                self.assertNotIn((pid, stage), seen)
                seen.add((pid, stage))
                active.add((pid, stage))
                self.assertLessEqual(sum(current == stage for _, current in active), 2)
            if (pid, stage) in first_pairs:
                first_wave.wait()

        def prepare(root, row, lease):
            pid = row['paper_id']
            start(pid, 'preparation')
            c.set_state(root, pid, preparation='prepared', reproduction='queued')
            with mutex:
                active.remove((pid, 'preparation'))

        def reproduce(root, row, lease):
            pid = row['paper_id']
            start(pid, 'reproduction')
            c.set_state(root, pid, reproduction='accepted')
            with mutex:
                active.remove((pid, 'reproduction'))

        with patch.object(c, 'prepare_one', side_effect=prepare), patch.object(c, 'reproduction_one', side_effect=reproduce):
            result = c.run_pipeline(self.root, self.rows + queued + prepared, set(), 'all', False,
                                    preparation_slots=2, reproduction_slots=2)
        self.assertEqual(result['failures'], [])
        self.assertEqual(seen, {(p['paper_id'], 'preparation') for p in queued} |
                               {(p['paper_id'], 'reproduction') for p in queued + prepared})

    def test_user_pause_survives_retry_and_general_service_recovery(self):
        c.set_state(self.root, self.pid, preparation='paused', operator_preparation_pause=True,
                    preparation_service_hold='temporary', active_job='retained', reproduction='waiting')
        self.assertEqual(c.resume(self.root, self.rows)['resumed'], [])
        state = c.paper_state(self.root, self.pid)[1]
        self.assertFalse(c.preparation_ready(self.root, state, True, {self.pid}))
        self.assertEqual(c.resume(self.root, self.rows, self.pid)['resumed'], [self.pid])
        state = c.paper_state(self.root, self.pid)[1]
        self.assertTrue(c.preparation_ready(self.root, state, False, {self.pid}))
        self.assertEqual(state['active_job'], 'retained')
        self.assertEqual(state['reproduction'], 'waiting')

    def test_service_pause_recovers_both_preparation_slots(self):
        for pilot in self.rows:
            c.set_state(self.root, pilot['paper_id'], preparation='blocked')
        first, second, next_paper = [dict(self.row, paper_id=f'W91{i}') for i in range(3)]
        barrier = threading.Barrier(2, timeout=8)

        def fail(root, row, lease):
            self.assertNotEqual(row, next_paper)
            pid = row['paper_id']
            c.set_state(root, pid, preparation='running', active_job=f'prep-{pid}')
            barrier.wait()
            raise c.WorkerFailure('quota')

        rows = self.rows + [first, second, next_paper]
        with patch.object(c, 'prepare_one', side_effect=fail):
            result = c.run_pipeline(self.root, rows, set(), 'prep', False, preparation_slots=2)
        self.assertEqual({v['paper_id'] for v in result['failures']}, {'W910','W911'})
        self.assertEqual(c.read(self.store/'paused.json')['reason'], 'quota')
        self.assertEqual(c.resume(self.root, rows), {'resumed':['W910','W911']})
        self.assertFalse((self.store/'paused.json').exists())
        for paper in (first, second):
            pid = paper['paper_id']
            state = c.paper_state(self.root, pid)[1]
            self.assertEqual((state['preparation'], state['active_job']), ('queued', f'prep-{pid}'))

    def test_explicit_resume_gets_the_next_slot_before_the_end_of_the_queue(self):
        for pilot in self.rows:
            c.set_state(self.root, pilot['paper_id'], preparation='blocked', reproduction='inapplicable')
        papers = [dict(self.row, paper_id=p) for p in ('W100', 'W200', 'W300')]
        rows = self.rows + papers
        calls = []

        def prepare(root, row, lease):
            pid = row['paper_id']
            calls.append(pid)
            if calls == ['W100']:
                raise ValueError('A previous worker requested a correction')
            if pid == 'W200':
                self.assertEqual(c.paper_state(root, 'W100')[1]['preparation'], 'paused')
                c.resume(root, rows, 'W100')
            c.set_state(root, pid, preparation='blocked', reproduction='inapplicable')

        with patch.object(c, 'prepare_one', side_effect=prepare):
            c.run_pipeline(self.root, rows, set(), 'prep', False)
        self.assertEqual(calls, ['W100', 'W200', 'W100', 'W300'])

    def test_restart_reclaims_interrupted_paper_before_queued_paper(self):
        for pilot in self.rows:
            c.set_state(self.root, pilot['paper_id'], preparation='blocked', reproduction='inapplicable')
        papers = [dict(self.row, paper_id=p) for p in ('W100', 'W200')]
        c.set_state(self.root, 'W200', preparation='running', active_job='prep-existing')
        calls = []
        def prepare(root, row, lease):
            pid = row['paper_id']
            calls.append(pid)
            if pid == 'W200':
                self.assertEqual(c.paper_state(root, pid)[1]['active_job'], 'prep-existing')
            c.set_state(root, pid, preparation='blocked', reproduction='inapplicable')
        with patch.object(c, 'prepare_one', side_effect=prepare):
            c.run_pipeline(self.root, self.rows + papers, set(), 'prep', False)
        self.assertEqual(calls,['W200','W100'])

    def test_native_operational_pause_is_paper_local_and_can_resume(self):
        for row in self.rows:
            c.set_state(self.root,row['paper_id'],preparation='prepared',reproduction='queued')
        def native(root,row,lease):
            if row == self.row:
                raise c.WorkerFailure('operational_permission: native wrapper')
            c.set_state(root,row['paper_id'],reproduction='accepted')
        with patch.object(c,'reproduction_one',side_effect=native) as run:
            c.run_pipeline(self.root,self.rows,set(),'reproduction',False)
        self.assertEqual(run.call_count,2)
        self.assertFalse((self.store/'paused.json').exists())
        self.assertEqual(c.paper_state(self.root,self.rows[1]['paper_id'])[1]['reproduction'],'accepted')
        self.assertEqual(c.resume(self.root,self.rows,self.pid),{'resumed':[self.pid]})
        self.assertEqual(c.paper_state(self.root,self.pid)[1]['reproduction'],'queued')

    def test_approved_budget_resume_preserves_old_record_and_budget(self):
        c.set_state(self.root,self.pid,preparation='awaiting_approval',active_job='prep-old')
        c.write(c.artifact(self.root,self.pid),{'recommended_verdict':None})
        stored=c.sha(c.artifact(self.root,self.pid))
        with patch.object(c,'tool',side_effect=AssertionError('resume must not approve budget')), \
                c.lock(self.store/'locks/preparation.lock'):
            c.resume(self.root,self.rows,self.pid)
        self.assertEqual(c.paper_state(self.root,self.pid)[1]['preparation'],'queued')
        self.assertIsNone(c.paper_state(self.root,self.pid)[1]['active_job'])
        self.assertEqual(c.sha(c.artifact(self.root,self.pid)),stored)

    def test_fresh_cli_receipt_and_sandbox_command_without_live_codex(self):
        from unittest.mock import MagicMock
        proc = MagicMock()
        proc.__enter__.return_value=proc
        events=[json.dumps(e)+'\n' for e in [
            {'type':'thread.started','thread_id':'abc'},
            {'type':'item.completed','item':{'type':'agent_message','text':'done'}},
            {'type':'turn.completed','usage':{'input_tokens':5}}]]
        proc.stdout=iter(events)
        proc.wait.return_value=0
        home=self.root/'logs'
        work=self.root/'work'
        work.mkdir()
        threads=[]
        settings = {'ACCTREPL_SEC_USER_AGENT': 'Example Institution admin@example.org',
                    'ACCTREPL_DATA_USER_AGENT': 'Example Institution fallback@example.org',
                    'ACCTREPL_US_DATA_PROXY': 'http://proxy.invalid:3128'}
        with patch.dict(os.environ, settings), patch.object(c.subprocess,'Popen',return_value=proc) as popen:
            self.assertEqual(c.launch(self.root,home,'test','prompt',1,thread_started=threads.append,writable=work),
                             ('abc','done'))
        cmd=popen.call_args.args[0]
        for literal in ('--ephemeral','gpt-6-luna','model_reasoning_effort="max"','workspace-write'):
            self.assertIn(literal,cmd)
        self.assertIn(('-c','web_search="disabled"'),zip(cmd,cmd[1:]))
        self.assertEqual(cmd[cmd.index('-C')+1],str(work))
        self.assertEqual(popen.call_args.kwargs['cwd'],work)
        self.assertNotIn('ACCTREPL_US_DATA_PROXY',popen.call_args.kwargs['env'])
        self.assertNotIn('ACCTREPL_SEC_USER_AGENT',popen.call_args.kwargs['env'])
        self.assertNotIn('ACCTREPL_DATA_USER_AGENT',popen.call_args.kwargs['env'])
        self.assertEqual(threads,['abc'])
        receipt,=home.glob('test-*/receipt.json')
        self.assertEqual(c.read(receipt)['usage'],{'input_tokens':5})
        proc.stdout=iter(events)
        with patch.object(c.subprocess,'Popen',return_value=proc) as popen:
            c.launch(self.root,home,'review','prompt',1,sandbox='read-only')
        cmd=popen.call_args.args[0]
        self.assertIn(('-c','web_search="disabled"'),zip(cmd,cmd[1:]))

    def test_broker_requires_exact_plan_and_records_bounded_denial(self):
        job = self.store/'jobs'/self.pid/'prep-a'
        work = job/'work'
        plan = work/'plan.json'
        req = work/'acquisition-request.json'
        requests = [
            {'phase':'pilot', 'url':'https://example.org/data', 'path':'head', 'byte_range':[0,3], 'estimated_bytes':4},
            {'phase':'bulk', 'url':'https://example.org/data', 'path':'series', 'estimated_bytes':16}]
        c.write(plan,{'paper_id':self.pid,'sources':[{'id':sid, 'region':'other', 'size_basis':'fixture',
                                                     'requests':requests} for sid in ('a','b')]})
        request=dict(plan=plan.name,phase='bulk',source='b',plan_sha256=c.sha(plan))
        c.write(req,request)
        proc = subprocess.CompletedProcess([],2,'',json.dumps({'error':'approval_required'}))
        settings = {'ACCTREPL_US_DATA_PROXY':'http://proxy.invalid:3128',
                    'ACCTREPL_SEC_USER_AGENT':'Example Institution private@example.org'}
        with patch.dict(os.environ,settings), \
                patch.object(c,'launch',return_value=('reviewer','{"accepted":true,"notes":["actual source approved"]}')) as review, \
                patch.object(c.subprocess,'run',return_value=proc) as broker:
            reply=c.review_acquisition(self.root,self.row,job,'builder',1,req)
            prompt=review.call_args.args[3]
            self.assertIn('reject an entire bulk flat file',prompt)
            self.assertIn('narrow byte range or short query window',prompt)
            self.assertIn('indivisible small archive',prompt)
            self.assertFalse(reply['ok'])
            self.assertIn('approval_required',reply['detail'])
            cmd=broker.call_args.args[0]
            self.assertEqual(cmd[2],'run')
            self.assertNotIn('approve',cmd)
            proof_path=Path(cmd[cmd.index('--review')+1])
            proof=c.read(proof_path)
            routing=proof_path.with_name('broker-routing.json')
            evidence=c.read(routing)
            self.assertIn(str(routing),prompt)
            self.assertEqual(evidence['plan_sha256'],proof['plan_sha256'])
            self.assertIs(evidence['us_proxy_configured'],True)
            self.assertIs(evidence['sec_https_contact_configured'],True)
            for private_value in settings.values():
                self.assertNotIn(private_value,prompt+routing.read_text())
            self.assertEqual(proof['sources'],['a','b'])
            self.assertEqual((proof['phase'],proof['source']),('bulk','b'))
            plan.unlink()
            self.assertEqual(c.review_acquisition(self.root,self.row,job,'builder',1,req),reply)
            self.assertEqual(broker.call_count,1)
        c.write(req,{**request,'action':'approve'})
        with self.assertRaisesRegex(ValueError,'cannot approve'):
            c.review_acquisition(self.root,self.row,job,'builder',1,req)
        c.write(req,{**request,'plan':'../escape.json'})
        with self.assertRaisesRegex(ValueError,'private plan filename'):
            c.review_acquisition(self.root,self.row,job,'builder',1,req)

    def test_malformed_download_requests_go_back_to_the_preparer_without_network(self):
        job = self.store/'jobs'/self.pid/'prep-test'
        c.set_state(self.root, self.pid, preparation='running', active_job=job.name)
        work = job/'work'
        plan = work/'plan.json'
        req = work/'acquisition-request.json'
        c.write(plan, {'paper_id':self.pid, 'operation':'local_coverage'})
        for index, (filename, digest, advice) in enumerate((
                ('query.sas', c.sha(plan), 'feasibility.py probe'),
                ('plan.json', '0'*64, 'sha256sum'),
                ('plan.json', c.sha(plan), 'sources and requests'))):
            with self.subTest(advice=advice):
                c.write(req, {'action':'estimate', 'plan':filename, 'plan_sha256':digest})
                ticket = job/'transfers'/c.sha(req)
                c.write(job/'worker.json', {'kind':'fetch', 'sha256':c.sha(req), 'worker':'first'})
                proof = job/'review-ok.json'
                c.write(proof, {'accepted':True})
                def correct_request(root, turn, role, prompt, lease, **kwargs):
                    self.assertEqual(role, 'preparer')
                    self.assertTrue((ticket/'request.json').is_file())
                    reply = c.read(job/'latest-transfer.json')
                    self.assertEqual(reply['kind'], 'invalid_request')
                    self.assertIn(advice, reply['detail'])
                    self.assertFalse((ticket/'review.json').exists())
                    c.write(work/'draft.json', {'paper_id':self.pid, 'revision':index})
                    return 'corrected', ''
                with patch.object(c, 'launch', side_effect=correct_request), \
                        patch.object(c.subprocess, 'run', side_effect=AssertionError('unexpected broker call')), \
                        patch.object(c, 'review_draft', return_value=proof), \
                        patch.object(c, 'accepted_draft', return_value='unresolved'):
                    self.assertEqual(c.prepare_one(self.root, self.row, 1), 'unresolved')
                self.assertEqual(c.read(job/'worker.json')['worker'], 'corrected')

    def test_changed_frozen_plan_keeps_paper_on_hold(self):
        job = self.store/'jobs'/self.pid/'prep-test'
        req = job/'work/acquisition-request.json'
        c.write(req, {'plan':'plan.json', 'phase':'pilot', 'plan_sha256':'0'*64})
        ticket = job/'transfers'/c.sha(req)
        c.write(ticket/'plan.json', {'paper_id':self.pid})
        c.write(ticket/'reply.json', {'ok':True})
        with self.assertRaisesRegex(ValueError, 'pinned to different bytes') as caught:
            c.review_acquisition(self.root, self.row, job, 'builder', 1, req)
        self.assertNotIsInstance(caught.exception, c.InvalidAcquisitionRequest)

    def test_completed_preparation_worker_receipt_recovers_without_another_turn(self):
        job = self.store/'jobs'/self.pid/'prep-test'
        c.set_state(self.root,self.pid,preparation='running',active_job=job.name)
        draft = job/'work/draft.json'
        c.write(draft,{'paper_id':self.pid})
        c.write(job/'pending-turn.json',{'folder':'turn-1'})
        c.write(job/'turn-1/preparer-1/receipt.json',{'returncode':0,'completed':True,'thread_id':'builder',
                'submission':{'kind':'draft','sha256':c.sha(draft)}})
        proof = job/'review-reviewed.json'
        c.write(proof,{'accepted':True})
        with patch.object(c,'launch',side_effect=AssertionError('duplicate worker')), \
                patch.object(c,'review_draft',return_value=proof), patch.object(c,'accepted_draft',return_value='blocked'):
            self.assertEqual(c.prepare_one(self.root,self.row,1),'blocked')
        self.assertEqual(c.read(job/'worker.json')['worker'],'builder')

    def test_incorrect_provenance_returns_to_preparer_before_independent_acceptance(self):
        job = self.store/'jobs'/self.pid/'prep-test'
        c.set_state(self.root, self.pid, preparation='running', active_job=job.name)
        draft = job/'work/draft.json'
        c.write(draft, {'paper_id':self.pid, 'value':'original'})
        first = c.sha(draft)
        c.write(job/'revision.json', {'evidence':['local-probe']})
        c.write(job/'worker.json', {'kind':'draft','sha256':first,'worker':'initial'})
        proof = job/'review-second.json'
        c.write(proof, {'accepted':True})
        def correct(root, turn, role, prompt, lease, **kwargs):
            self.assertEqual(role,'preparer')
            notes = c.read(job/'revision.json')
            self.assertEqual(notes['validation_error'], 'Use the template digest')
            self.assertEqual(notes['evidence'], ['local-probe'])
            self.assertEqual(c.sha(job/f'rejected-{first}.json'), first)
            c.write(draft, {'paper_id':self.pid, 'value':'corrected'})
            return 'correcting-worker',''
        with patch.object(c, 'review_draft', side_effect=[c.DraftCorrectionNeeded('Use the template digest'),proof]) as verify, \
                patch.object(c, 'launch', side_effect=correct), \
                patch.object(c, 'accepted_draft', return_value='unresolved') as accept:
            self.assertEqual(c.prepare_one(self.root, self.row, 1), 'unresolved')
        self.assertEqual(verify.call_count, 2)
        self.assertEqual(accept.call_args.args[-1], 'correcting-worker')
        self.assertEqual(c.read(job/'worker.json')['sha256'], c.sha(draft))

    def test_archived_acquisition_request_resumes_without_repeating_the_fetch(self):
        job = self.store/'jobs'/self.pid/'prep-test'
        c.set_state(self.root,self.pid,preparation='running',active_job=job.name)
        plan = job/'work/plan.json'
        request = job/'work/acquisition-request.json'
        c.write(plan,{'paper_id':self.pid,'sources':[{'id':'source'}]})
        c.write(request,{'plan':'plan.json','plan_sha256':c.sha(plan),'phase':'pilot'})
        ticket_id = c.sha(request)
        dest = job/'transfers'/ticket_id
        dest.mkdir(parents=True)
        plan.replace(dest/'plan.json')
        request.replace(dest/'request.json')
        c.write(dest/'reply.json',{'ok':False,'detail':'service outage'})
        c.write(job/'worker.json',{'kind':'fetch','sha256':ticket_id,'worker':'builder1'})
        proof = job/'review-reviewed.json'
        c.write(proof,{'accepted':True})
        def continue_preparation(root,turn,role,prompt,lease,**kwargs):
            self.assertEqual(role,'preparer')
            self.assertIn('latest-transfer',prompt)
            self.assertIn('directory listings, file sizes and coverage metadata',prompt)
            self.assertIn('independently reviewed broker',prompt)
            self.assertEqual(c.read(job/'latest-transfer.json')['detail'],'service outage')
            c.write(job/'work/draft.json',{'paper_id':self.pid})
            return 'builder2',''
        with patch.object(c,'launch',side_effect=continue_preparation), \
                patch.object(c.subprocess,'run',side_effect=AssertionError('duplicate acquisition')), \
                patch.object(c,'review_draft',return_value=proof),patch.object(c,'accepted_draft',return_value='unresolved'):
            self.assertEqual(c.prepare_one(self.root,self.row,1),'unresolved')

    def test_accepted_reproduction_recovers_independent_publication_review(self):
        record = c.artifact(self.root,self.pid)
        c.write(record,{'status':'prepared','review':{'status':'accepted'}})
        c.set_state(self.root,self.pid,preparation='prepared',preparation_sha256=c.sha(record))
        camp = self.store/'native/campaign.json'
        c.write(camp,{'papers':[{'accepted_attempt':2,'assignments':[
            {'path':str(camp.parent/'first'),'agent':'builder'},
            {'path':str(camp.parent/'second'),'agent':'scientific-reviewer'}]}]})
        def native(root,script,action,*args):
            if (script,action) == ('preparation_record.py','validate'):
                return '{}'
            self.assertEqual((script,action),('reproduction_runs.py','prepare'))
            return json.dumps({'campaign':str(camp)})
        with patch.object(c,'tool',side_effect=native), \
                patch('scripts.preparation_release_files.reviewed_reproduction') as check, \
                patch.object(c,'launch',return_value=('separate-reviewer','{"status":"accepted","files":{}}')) as worker:
            c.reproduction_one(self.root,self.row,1)
            c.reproduction_one(self.root,self.row,1)
            self.assertGreaterEqual(check.call_count,2)
            self.assertEqual(worker.call_count,1)
            self.assertEqual(worker.call_args.kwargs['sandbox'],'read-only')
        proof = self.store/'publication/reviews'/f'{self.pid}.json'
        self.assertEqual(c.read(proof)['reviewer'],'separate-reviewer')
        self.assertEqual(c.paper_state(self.root,self.pid)[1]['accepted_attempt'],2)


if __name__=='__main__':
    unittest.main()
