import hashlib
import json
import os
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from scripts import preparation_fetch as broker
from scripts import preparation_paths as paths
from scripts import preparation_record as records


class PreparationRecordTests(unittest.TestCase):
    def setUp(self):
        parent = Path(self.enterContext(TemporaryDirectory()))
        self.root = parent / 'repo'
        self.root.mkdir()
        self.scratch = parent / 'scratch'
        self.enterContext(patch.dict(os.environ, {paths.ENV: str(self.scratch)}))
        self.pid = 'W101'

    def test_missing_transfer_and_unapproved_budget_cannot_be_accepted(self):
        budget = records.acquisition().read_download_budget(self.root, self.pid)
        draft = {'paper_id': self.pid, 'status': 'unresolved', 'inputs': [], 'download_budget': budget}
        records.verify_acquisition(self.root, draft)
        for field, value in [('actual_bytes', 1), ('estimated_bytes', 1),
                             ('approval', {'reference': 'worker', 'max_bytes': 1, 'max_seconds': 1})]:
            with self.subTest(field=field), self.assertRaisesRegex(ValueError, 'ledger'):
                records.verify_acquisition(self.root, dict(draft, download_budget=dict(budget, **{field: value})))
        item = {'id': 'public', 'kind': 'public_download', 'locator': {'path': 'output/preparations/data/W101/a'},
                'bytes': 4, 'sha256': 'a' * 64}
        with self.assertRaisesRegex(ValueError, 'receipt'):
            records.verify_acquisition(self.root, dict(draft, inputs=[item]))

    def test_existing_inputs_need_no_network_budget(self):
        budget = records.acquisition().read_download_budget(self.root, self.pid, local_only=True)
        draft = {'paper_id': self.pid, 'status': 'prepared', 'inputs': [], 'download_budget': budget}
        records.verify_acquisition(self.root, draft)
        self.assertEqual((budget['estimated_bytes'], budget['estimated_seconds']), (0, 0))
        self.assertFalse((self.root / '.local').exists())

    def test_running_job_keeps_its_assigned_skill_after_an_edit(self):
        skill = records.SKILL
        live = self.root / skill
        live.mkdir(parents=True)
        (live/'SKILL.md').write_text('version two')
        home = paths.campaign(self.root) / 'jobs' / self.pid
        frozen = home / 'prep-1'
        (frozen/'skill').mkdir(parents=True)
        old = frozen/'skill/SKILL.md'
        old.write_text('version one')
        (home/'state.json').write_text(json.dumps({'active_job':'prep-1'}))
        (frozen/'assignment.json').write_text(json.dumps({'paper':{'paper_id':self.pid},
            'skill_hashes':{(skill/'SKILL.md').as_posix():records.pub.sha(old)}}))
        current, assigned = records.skill_digest(self.root), records.skill_digest(self.root,self.pid)
        self.assertNotEqual(current, assigned)
        report = {'paper_id':self.pid,'provenance':{'skill_sha256':assigned}}
        records.verify_assigned_skill(self.root,report)
        with self.assertRaisesRegex(records.DraftSkillMismatch, assigned):
            records.verify_assigned_skill(self.root,dict(report,provenance={'skill_sha256':records.pub.sha(old)}))
        old.write_text('changed after assignment')
        with self.assertRaisesRegex(ValueError,'has changed') as caught:
            records.verify_assigned_skill(self.root,report)
        self.assertNotIsInstance(caught.exception, records.DraftSkillMismatch)

    def test_private_paths_and_credential_urls_are_excluded(self):
        for text in ['Based on .local/campaign/pilot', 'Review at candidate_search/archive',
                     'https://example.org/records?access_token=test', 'Private /storage/sas/table']:
            with self.subTest(text=text), self.assertRaises(ValueError):
                records.check_public_text({'evidence': [text]})
        records.check_public_text({'evidence': ['Table 3, and https://www.bls.gov/lau/']})

    def test_pending_worker_can_correct_a_publication_error_before_review(self):
        schema = self.root / records.SKILL / 'references/output.schema.json'
        schema.parent.mkdir(parents=True)
        schema.write_text('{}')
        draft = {'paper_id': self.pid, 'review': {'status': 'pending'},
                 'evidence': ['gvkey,year\n10002,1993']}
        with self.assertRaisesRegex(records.DraftCorrectionNeeded, 'identifier table'):
            records.validate_record(self.root, draft)

    def test_fit_scope_correction_requires_the_assessed_fit_and_a_page_of_the_pinned_paper(self):
        relative = 'papers/parsed/W101.json'
        file = self.root/relative
        file.parent.mkdir(parents=True)
        file.write_text(json.dumps({'pages':[{'page':7, 'text':'Table 2'}]}))
        baseline = {'model_id':'earnings', 'result_set_id':'full','requirement_ids':['accounts','opinion']}
        other = dict(baseline, model_id='going_concern')
        assessment = {'assessments':[baseline,other]}
        record = {'provenance':{'reading':{'path':relative},'feasibility':{'path':'assessment.json'}},
                  'fits':[dict(baseline,requirement_ids=['accounts']),other], 'issues':[]}
        check = lambda: records.check_assessed_requirements(self.root,record,assessment,with_data=True)
        with self.assertRaisesRegex(records.DraftCorrectionNeeded, 'opinion'):
            check()
        note = {'code':'design_note','requirement_ids':['opinion'],'description':'Table 2 uses the opinion in the going-concern fit only.'}
        reference = 'assessment.json#/assessments/0'
        for refs in (['assessment.json#/assessments/1',relative+'#page=7'], [reference],
                     [reference, 'another-paper.json#page=7'], [reference, relative+'#page=8']):
            with self.subTest(refs=refs), self.assertRaises(records.DraftCorrectionNeeded):
                record['issues'] = [dict(note,evidence=refs)]
                check()
        record['issues'] = [dict(note,evidence=[reference,relative+'#page=7'])]
        check()
        record['fits'][1] = dict(other,requirement_ids=['accounts'])
        with self.assertRaisesRegex(records.DraftCorrectionNeeded, 'going_concern'):
            check()

    def test_review_binds_phase_source_and_complete_plan(self):
        base = paths.campaign(self.root)
        folder = base / 'jobs' / self.pid / 'work'
        folder.mkdir(parents=True)
        (base / 'queue.json').write_text(json.dumps({'papers': [{'paper_id': self.pid}]}))
        plan = folder / 'plan.json'
        review = folder / 'proof.json'
        raw = json.dumps({'paper_id': self.pid, 'sources': [{'id': 'a'}, {'id': 'b'}]}).encode()
        plan.write_bytes(raw)
        proof = {'accepted': True, 'worker': 'agent1', 'reviewer': 'agent2', 'paper_id': self.pid,
                 'notes': ['Verified both endpoints'], 'source': 'a', 'sources': ['a', 'b'],
                 'plan_sha256': hashlib.sha256(raw).hexdigest(), 'phase': 'pilot'}
        review.write_text(json.dumps(proof))
        self.assertEqual(broker.checked_plan(self.root, plan, review, 'pilot', 'a'), raw)
        for phase, source in [('bulk', 'a'), ('pilot', None), ('pilot', 'b')]:
            with self.subTest(phase=phase, source=source), self.assertRaises(ValueError):
                broker.checked_plan(self.root, plan, review, phase, source)
        plan.write_bytes(raw + b' ')
        with self.assertRaises(ValueError):
            broker.checked_plan(self.root, plan, review, 'pilot', 'a')
