import errno
import json
import os
from pathlib import Path
import shutil
import tempfile
import unittest
from unittest.mock import patch
from zipfile import ZipFile

from scripts import feasibility_review
from scripts import prepared_reproduction as binding
from scripts import preparation_paths as paths
from scripts import preparation_record
from scripts import reproduction_runs as runs
from scripts.frozen_extractions import preserve_replaced_extraction


class PreparedReproductionTests(unittest.TestCase):
    """Exercise the preparation and reproduction handoff on checked synthetic inputs."""

    def setUp(self):
        temporary = self.enterContext(tempfile.TemporaryDirectory())
        self.root = Path(temporary) / 'repo'
        self.root.mkdir()
        self.scratch = Path(temporary) / 'scratch'
        self.enterContext(patch.dict(os.environ, {paths.ENV: str(self.scratch)}))
        self.pid = 'W123'
        self.runs = self.root / '.local/runs/reproduction' / self.pid
        self.campaign = self.runs / 'campaign.json'
        for name, path in [('PROJECT', self.root), ('RUNS', self.runs), ('CAMPAIGN', self.campaign)]:
            self.enterContext(patch.object(runs, name, path))
        self.report_path = self.root / binding.record_path(self.pid)
        self.locator = (paths.HANDOFF_DATA/self.pid/'public/source.csv').as_posix()
        self.final, self.raw, self.legacy = paths.file_locations(self.root, self.pid, self.locator)
        self.raw.parent.mkdir(parents=True)
        self.raw.write_text('synthetic source\n')
        schema = Path('skills/prepare-reproduction-data/references/output.schema.json')
        (self.root/schema).parent.mkdir(parents=True)
        shutil.copyfile(Path(__file__).resolve().parents[1]/schema, self.root/schema)
        self.row = {
            'paper_id': self.pid, 'title': 'Example', 'journal': 'JAR', 'doi': '10.0/example',
            'publication_year': 2000, 'cohorts': ['top_100_cited','jar_package'],
            'jar_packages': [{'package_id': 'jar-123', 'directory_path': 'papers/packages/deposit'}],
            'feasibility_execution_path': 'output/feasibility_execution/packages/jar-123/assessment.json',
            'model_path': 'output/models/records/W123.json', 'sample_path': 'output/samples/records/W123.json',
            'feasibility_reproduction_path': None,
        }
        self.catalog = self.root / 'docs/papers.jsonl'
        self.catalog.parent.mkdir()
        self.catalog.write_text(json.dumps(self.row) + '\n')
        runs.write(self.root / self.row['feasibility_execution_path'],
                   {'package_id': 'jar-123', 'requirements': [{'id': 'R1', 'description': 'Input'}]})
        runs.write(self.root / self.row['sample_path'], {'paper_id': self.pid, 'samples': []})
        sources = {}
        for key in ('pdf', 'reading'):
            path = self.root / 'papers' / f'fixture.{key}'
            path.parent.mkdir(exist_ok=True)
            path.write_text(key)
            sources[key] = {'path': path.relative_to(self.root).as_posix(), 'sha256': runs.sha(path)}
        runs.write(self.root / self.row['model_path'], {'paper_id': self.pid, 'doi': self.row['doi'],
                                                     'models': [{'model_id': 'model', 'model_role':'baseline',
                                                                 'result_sets':[{'result_set_id':'fit'}]}],
                                                     'source_inputs': sources})
        runs.write(self.root / 'output/feasibility_reproduction/resources/catalog.json', {'datasets': []})
        self.make_report('jar')

    def make_report(self, cohort):
        self.report = preparation_record.template(self.root, self.pid, cohort)
        self.report.update(status='prepared', review={'status':'accepted','reviewer':'fixture-reviewer','notes':['Checked.']})
        self.report['download_budget'].update(estimated_bytes=17, estimated_seconds=2, actual_bytes=17, actual_seconds=1)
        self.report['fits'][0]['requirement_ids'] = ['R1']
        self.report['requirements'][0].update(status='verified', input_ids=['data'])
        item = dict(id='data', name='Synthetic fixture', kind='public_download', role='observations',
                    source_url='https://example.org/source', fields=['value'], identifiers=['id'], coverage='2000',
                    locator={'path':self.locator}, bytes=self.raw.stat().st_size,
                    sha256=runs.sha(self.raw), recipe='Read the fixture.', evidence=['fixture'])
        self.report['inputs'] = [item]
        if cohort == 'jar':
            self.report['requirements'][0]['input_ids'].extend(['keys','code'])
            for key, role in [('keys','identifiers'),('code','reference')]:
                path = self.root/'papers/packages/deposit'/key
                path.parent.mkdir(exist_ok=True,parents=True)
                path.write_text(key)
                self.report['inputs'].append(dict(item, id=key, role=role, kind='author_deposit', source_url=None,
                                                 locator={'path':path.relative_to(self.root).as_posix()},
                                                 bytes=path.stat().st_size, sha256=runs.sha(path)))
        runs.write(self.report_path, self.report)

    def start(self):
        runs.prepare(self.pid)
        return Path(runs.assign(self.pid, 'build')['path'])

    def add_availability_review(self):
        name, note = feasibility_review.locations(self.pid, 'jar-123')
        original = runs.read(self.root/name)
        original['scopes'] = [dict(id='full_pipeline', requirement_ids=['R1'],
                                   execution_readiness='no_runnable_code')]
        runs.write(self.root/name, original)
        self.report['provenance']['feasibility']['sha256'] = runs.sha(self.root/name)
        runs.write(self.report_path, self.report)
        draft = feasibility_review.template(self.root, self.pid, 'jar-123', 'preparation')
        draft['checks'][0].update(status='local_available', finding='Dated source available.')
        draft['coverage_check'] = 'Report lost years and unmatched issuers.'
        draft['definition_checks'] = [dict(choice='Price', options=['Report date', 'Fiscal close'])]
        runs.write(self.root/note, feasibility_review.finalize(self.root, draft))
        return note

    def test_review_preserves_scope_and_reaches_the_reproduction_worker(self):
        note = self.add_availability_review()
        frozen = self.report_path.read_bytes()
        draft = preparation_record.template(self.root, self.pid, 'jar')
        self.assertEqual(draft['fits'], self.report['fits'])
        self.assertEqual(draft['issues'][-1]['evidence'], [note])
        self.assertIn('lost years', draft['issues'][-1]['description'])
        self.assertEqual(draft['requirements'][0]['status'], 'unresolved')
        self.assertEqual(draft['requirements'][0]['input_ids'], [])
        self.assertFalse(draft['inputs'])
        self.assertEqual(self.report_path.read_bytes(), frozen)
        work = runs.read(self.start()/'work_item.json')
        self.assertEqual(work['feasibility_review_path'], note)
        self.assertEqual(work['source_hashes'][str(self.root/note)], runs.sha(self.root/note))
        self.assertEqual(runs.read(self.campaign)['inputs'][note], runs.sha(self.root/note))

    def test_review_drift_after_freezing_is_rejected(self):
        note = self.add_availability_review()
        runs.prepare(self.pid)
        changed = runs.read(self.root/note)
        changed['coverage_check'] = 'A different plan.'
        runs.write(self.root/note, changed)
        with self.assertRaisesRegex(ValueError, 'Frozen campaign input changed'):
            runs.assign(self.pid, 'build')

    def second_download(self, *, required):
        name = (paths.HANDOFF_DATA / self.pid / 'supplement/second.csv').as_posix()
        final, cached, _ = paths.file_locations(self.root, self.pid, name)
        cached.parent.mkdir(parents=True)
        cached.write_bytes(b'additional fixture')
        item = dict(self.report['inputs'][0], id='extra', locator={'path':name},
                    bytes=cached.stat().st_size, sha256=runs.sha(cached))
        self.report['inputs'].append(item)
        if required:
            self.report['requirements'][0]['input_ids'].append('extra')
        runs.write(self.report_path, self.report)
        return final, cached

    def test_read_only_checks_and_mandatory_only_handoff(self):
        extra_final, extra_cached = self.second_download(required=False)
        # A licensed file lives under a separately configured external prefix.
        licensed = self.scratch/'licensed/table'
        licensed.parent.mkdir(parents=True)
        licensed.write_bytes(b'licensed fixture')
        runs.write(paths.prefix_map(self.root), {'SAS':str(licensed.parent)})
        self.report['inputs'].append(dict(self.report['inputs'][0], id='licensed', kind='local_resource',
            locator={'prefix':'SAS','relative_path':'table'}, source_url=None,
            sha256=runs.sha(licensed), bytes=licensed.stat().st_size))
        self.report['requirements'][0]['input_ids'].append('licensed')
        runs.write(self.report_path, self.report)
        record_bytes = self.report_path.read_bytes()
        binding.current(self.root, self.pid)
        preparation_record.validate_record(self.root, self.report, with_data=True)
        self.assertFalse((self.root/paths.HANDOFF_DATA).exists())
        attempt = self.start()
        self.assertEqual(self.report_path.read_bytes(), record_bytes)
        self.assertEqual((attempt/'preparation.json').read_bytes(), record_bytes)
        self.assertEqual(self.final.read_bytes(), b'synthetic source\n')
        self.assertFalse(self.raw.exists())
        self.assertFalse(extra_final.exists())
        self.assertTrue(extra_cached.is_file())
        self.assertTrue(licensed.is_file())
        work = runs.read(attempt/'work_item.json')
        self.assertEqual(work['prepared_file_variables'], {'data':'ACCTREPL_INPUT_1', 'keys':'ACCTREPL_INPUT_2',
                         'code':'ACCTREPL_INPUT_3', 'licensed':'ACCTREPL_INPUT_5'})
        resources, _ = binding.file_resources(self.root, self.report)
        self.assertEqual(Path(resources['ACCTREPL_INPUT_1']), self.final)
        self.assertEqual(Path(resources['ACCTREPL_INPUT_2']), self.root/'papers/packages/deposit/keys')
        self.assertEqual(Path(resources['ACCTREPL_INPUT_5']), licensed)
        extra_cached.unlink()
        self.assertTrue(runs.validate(attempt)['valid'])
        self.assertTrue(runs.prepare(self.pid)['existing'])

    def test_legacy_locator_and_storage_are_read_without_rewriting_report(self):
        name = (paths.LEGACY_DATA/self.pid/'public/source.csv').as_posix()
        self.report['inputs'][0]['locator'] = {'path':name}
        runs.write(self.report_path, self.report)
        record_bytes = self.report_path.read_bytes()
        self.assertEqual(preparation_record.resolve_input(self.root, self.report['inputs'][0]), self.raw)
        self.legacy.parent.mkdir(parents=True)
        self.raw.rename(self.legacy)
        self.assertEqual(preparation_record.resolve_input(self.root, self.report['inputs'][0]), self.legacy)
        attempt = self.start()
        self.assertFalse(self.legacy.exists())
        self.assertTrue(self.final.is_file())
        self.assertEqual((attempt/'preparation.json').read_bytes(), record_bytes)

    def test_offline_deposit_members_use_scratch_and_preserve_the_original_archive(self):
        package = self.root/'papers/packages/deposit'
        archive = package/'author.zip'
        self.report['inputs'] = self.report['inputs'][1:]  # Two direct, original deposit files.
        inputs = self.report['requirements'][0]['input_ids']
        inputs.remove('data')
        members = [('old', paths.LEGACY_DATA), ('new', paths.HANDOFF_DATA)]
        with ZipFile(archive, 'w') as zipped:
            for name, _ in members:
                zipped.writestr(name + '.csv', 'x\n' + name)
        original = archive.read_bytes()
        locations = []
        with ZipFile(archive) as zipped:
            for name, base in members:
                locator = (base / self.pid / 'author_zip' / (name+'.csv')).as_posix()
                final, cached, _ = paths.file_locations(self.root, self.pid, locator)
                cached.parent.mkdir(exist_ok=True, parents=True)
                cached.write_bytes(zipped.read(name+'.csv'))
                item = dict(self.report['inputs'][0], id=name, role='observations', locator={'path':locator},
                            bytes=cached.stat().st_size, sha256=runs.sha(cached))
                inputs.append(name)
                self.report['inputs'].append(item)
                locations.append((item, final, cached))
        self.report['download_budget'] = preparation_record.acquisition().read_download_budget(
            self.root, self.pid, local_only=True)
        runs.write(self.report_path, self.report)
        before = self.report_path.read_bytes()
        preparation_record.validate_for_review(self.root, self.report)
        for item, final, cached in locations:
            self.assertEqual(preparation_record.resolve_input(self.root, item, self.pid), cached)
            self.assertFalse(final.exists())
        attempt = self.start()
        variables, _ = binding.file_resources(self.root, self.report)
        names = runs.read(attempt/'work_item.json')['prepared_file_variables']
        for item, final, cached in locations:
            self.assertEqual(runs.sha(final), item['sha256'])
            self.assertEqual(Path(variables[names[item['id']]]), final)
            self.assertFalse(cached.exists())
        self.assertEqual(Path(variables[names['keys']]), package/'keys')
        self.assertEqual(archive.read_bytes(), original)
        self.assertFalse((paths.transfers(self.root)/'acquisition'/self.pid/'usage.sqlite3').exists())
        self.assertEqual((attempt/'preparation.json').read_bytes(), before)

    def test_conflicting_duplicate_aborts_before_progress_or_source_release(self):
        dest, cached = self.second_download(required=True)
        dest.parent.mkdir(parents=True)
        dest.write_bytes(cached.read_bytes())
        cached.write_bytes(b'conflicting second copy')
        with self.assertRaisesRegex(ValueError, 'changed input'):
            runs.prepare(self.pid)
        self.assertTrue(self.raw.is_file())
        self.assertFalse(self.final.exists())
        self.assertFalse(self.campaign.exists())
        self.assertEqual(cached.read_bytes(), b'conflicting second copy')

    def test_interrupted_partial_install_retries_without_resource_loss(self):
        dest, cached = self.second_download(required=True)
        link = os.link
        def interrupted(source, target, **kw):
            if source == cached:
                raise OSError(errno.ENOSPC, 'fixture failure', str(target))
            return link(source, target, **kw)
        with patch.object(os, 'link', side_effect=interrupted), self.assertRaises(OSError):
            runs.prepare(self.pid)
        self.assertTrue(all(p.is_file() for p in (self.raw, cached)))
        self.assertFalse((self.root/paths.HANDOFF_DATA/self.pid).exists())
        self.assertFalse(dest.exists() or self.campaign.exists())
        runs.prepare(self.pid)
        self.assertTrue(all(p.is_file() for p in (self.final, dest)))
        self.assertFalse(self.raw.exists() or cached.exists())
        self.assertTrue(runs.prepare(self.pid)['existing'])

    def test_cross_device_copy_and_interrupted_staging_recovery(self):
        stage = self.root / paths.HANDOFF_DATA / '.handoff' / self.pid
        stage.mkdir(parents=True)
        (stage/'partial').write_bytes(b'interrupted previous copy')
        link = os.link
        def cross_device(source, target, **kw):
            if source == self.raw:
                raise OSError(errno.EXDEV, 'fixture mounts differ')
            return link(source, target, **kw)
        with patch.object(os, 'link', side_effect=cross_device):
            runs.prepare(self.pid)
        self.assertEqual(self.final.read_bytes(), b'synthetic source\n')
        self.assertFalse(self.raw.exists() or stage.exists())

    def test_failed_merge_rolls_back_only_new_targets_in_existing_paper(self):
        dest, cached = self.second_download(required=True)
        paper = self.root / paths.HANDOFF_DATA / self.pid
        paper.mkdir(parents=True)
        existing = paper/'previous.txt'
        existing.write_text('Previously handed off')
        rename = binding.rename_new
        def fail_second(source, target):
            if target == dest:
                raise OSError(errno.ENOSPC, 'fixture publication failed')
            return rename(source, target)
        with patch.object(binding, 'rename_new', side_effect=fail_second), self.assertRaises(OSError):
            runs.prepare(self.pid)
        self.assertEqual(list(paper.iterdir()), [existing])
        self.assertTrue(self.raw.is_file() and cached.is_file())
        self.assertFalse(self.campaign.exists())
        # Recover also when a prior process died with an existing matching target.
        self.final.parent.mkdir()
        shutil.copyfile(self.raw, self.final)
        runs.prepare(self.pid)
        self.assertEqual(existing.read_text(), 'Previously handed off')
        self.assertEqual(dest.read_bytes(), b'additional fixture')
        self.assertFalse(self.raw.exists() or cached.exists())

    def test_disallows_symlink_source_and_parent(self):
        elsewhere = self.scratch/'elsewhere'
        self.raw.rename(elsewhere)
        self.raw.symlink_to(elsewhere)
        with self.assertRaisesRegex(ValueError, 'symlink'):
            runs.prepare(self.pid)
        self.raw.unlink()
        elsewhere.rename(self.raw)
        self.final.parent.parent.mkdir(parents=True)
        self.final.parent.symlink_to(self.raw.parent, target_is_directory=True)
        with self.assertRaisesRegex(ValueError, 'symlink'):
            runs.prepare(self.pid)
        self.assertTrue(self.raw.is_file())
        self.assertFalse(self.campaign.exists())

    def test_catalog_relink_and_frozen_public_snapshot(self):
        attempt = self.start()
        self.row['replication_path'] = 'unrelated/catalog/relink'
        self.catalog.write_text(json.dumps(self.row) + '\n')
        self.assertTrue(runs.prepare(self.pid)['existing'])
        work = runs.read(attempt / 'work_item.json')
        self.assertEqual(work['package_id'], 'jar-123')
        self.assertEqual(work['expected_scopes'], self.report['fits'])
        self.assertEqual(Path(work['feasibility_path']).name, 'assessment.json')
        self.assertEqual(work['preparation_sha256'], runs.sha(attempt/'preparation.json'))
        self.assertTrue(runs.validate(attempt)['valid'])
        self.final.write_text('changed')
        with patch.object(runs.subprocess, 'run') as native, self.assertRaisesRegex(ValueError, 'changed input'):
            runs.run(attempt)
        native.assert_not_called()
        self.final.write_text('synthetic source\n')
        self.report['review']['notes'].append('Updated review.')
        runs.write(self.report_path, self.report)
        with self.assertRaisesRegex(ValueError, 'Frozen prepared reproduction inputs changed'):
            runs.prepare(self.pid)
        self.assertFalse(runs.validate(attempt)['valid'])
        binding.verify_snapshot(self.root, attempt, work)

    def test_blocked_or_wrong_paper_cannot_dispatch(self):
        self.report['review'] = {'status':'pending','reviewer':None,'notes':[]}
        runs.write(self.report_path, self.report)
        with self.assertRaisesRegex(ValueError, 'accepted prepared record'):
            runs.prepare(self.pid)
        self.assertFalse(self.campaign.exists())
        self.assertFalse((self.root/paths.HANDOFF_DATA).exists())
        self.assertTrue(self.raw.is_file())
        with self.assertRaisesRegex(ValueError, 'this paper'):
            runs.prepare(self.pid, 'output/preparations/records/another.json')
        self.report.update(status='prepared', package_id='jar-other')
        runs.write(self.report_path, self.report)
        with self.assertRaisesRegex(ValueError, 'does not match'):
            runs.prepare(self.pid)
        self.assertFalse((self.root/paths.HANDOFF_DATA).exists())

    def test_cited_preparation_finds_reproduction_evidence(self):
        self.row['jar_packages'] = []
        self.row['feasibility_reproduction_path'] = 'output/feasibility_reproduction/records/W123.json'
        runs.write(self.root/self.row['feasibility_reproduction_path'],
                   {'paper_id': self.pid, 'requirements':[{'requirement_id':'R1','description':'Input'}],
                    'assessments':[{'model_id':'model','result_set_id':'fit','requirement_ids':['R1']}]})
        self.catalog.write_text(json.dumps(self.row) + '\n')
        self.make_report('cited')
        attempt = self.start()
        self.assertEqual(Path(runs.read(attempt/'work_item.json')['feasibility_path']),
                         self.root/self.row['feasibility_reproduction_path'])

    def test_historical_sample_survives_without_dispatching_stale_preparation(self):
        attempt = self.start()
        sample = self.root / self.row['sample_path']
        before = sample.read_bytes()
        after = json.dumps({'paper_id': self.pid, 'samples': [], 'status': 'updated'}).encode()
        frozen = preserve_replaced_extraction(self.root, 'samples', self.pid, before, after)
        self.assertEqual(frozen.read_bytes(), before)
        sample.write_bytes(after)
        binding.verify_snapshot(self.root, attempt, runs.read(attempt/'work_item.json'))
        with self.assertRaisesRegex(ValueError, 'Current sample differs'):
            runs.prepare(self.pid)
        self.assertFalse(runs.validate(attempt)['valid'])

    def test_independent_review_and_private_restart(self):
        first = self.start()
        runs.register(first, 'interrupted')
        self.assertEqual(runs.abandon(first, 'Transport loss')['status'], 'abandoned')
        self.assertTrue((first/'preparation.json').exists())
        self.assertFalse(runs.validate(first)['valid'])
        build = Path(runs.assign(self.pid, 'build')['path'])
        runs.register(build, 'builder')
        runs.finish(build)
        reviewer = Path(runs.assign(self.pid, 'review')['path'])
        with self.assertRaisesRegex(ValueError, 'fresh agent'):
            runs.register(reviewer, 'builder')
        runs.register(reviewer, 'reviewer')
        (reviewer/'review.md').write_text('Independent fixture review.\n')
        with patch('scripts.rebuild_indexes.rebuild'):
            outcome = runs.finish(reviewer, accept=True)
        self.assertEqual(outcome['status'], 'blocked')
        published = self.root/'output/reproductions/packages'/self.pid/reviewer.name
        self.assertEqual(runs.sha(self.report_path), runs.sha(published/'preparation.json'))
        self.assertFalse(runs.read(published/'outcome.json')['used_deposited_observations'])
        self.assertEqual(len(list(published.parent.glob('attempt_*'))), 1)

    def test_retry_preserves_interrupted_unregistered_allocation(self):
        runs.prepare(self.pid)
        orphan = self.runs/'papers'/self.pid/'attempt_01'
        orphan.mkdir(parents=True)
        (orphan/'partial.txt').write_text('interrupted copy')
        attempt = Path(runs.assign(self.pid, 'build')['path'])
        self.assertTrue((attempt/'work_item.json').is_file())
        preserved, = (self.runs/'incomplete_assignments').glob('*/attempt/partial.txt')
        self.assertEqual(preserved.read_text(), 'interrupted copy')
        self.assertEqual(len(runs.read(self.campaign)['papers'][0]['assignments']), 1)

    def test_actual_input_use_controls_deposit_credit(self):
        source = self.report['inputs']
        fits = [{'model_id':'model', 'result_set_id':'fit', 'execution_status':'executed', 'input_ids':['data', 'code']}]
        binding.validate_fit_inputs(fits, self.report)
        self.assertFalse(binding.used_deposit(fits, source))
        fits.append({'model_id':'n','result_set_id':'n','execution_status':'blocked',
                     'blocked_reason':'unavailable','input_ids':['keys']})
        self.assertFalse(binding.used_deposit(fits, source))
        fits[0]['input_ids'].append('keys')
        self.assertTrue(binding.used_deposit(fits, source))
        fits[0]['input_ids'].append('invented')
        with self.assertRaisesRegex(ValueError, 'verified preparation input'):
            binding.validate_fit_inputs(fits, self.report)

    def test_accepted_fit_keeps_native_evidence_private(self):
        build = self.start()
        runs.register(build, 'builder')
        runs.finish(build)
        attempt = Path(runs.assign(self.pid, 'review')['path'])
        runs.register(attempt, 'reviewer')
        sas, dta = 'data/sample.sas7bdat', 'data/reg.dta'
        for name in (sas, dta):
            path = attempt / name
            path.parent.mkdir(exist_ok=True)
            path.write_bytes(b'synthetic handoff')
        table = 'tables/main'
        for ext in runs.FORMATS:
            path = attempt / (table + '.' + ext)
            path.parent.mkdir(exist_ok=True)
            path.write_text('estimate 0.2')
        code = '\n'.join(['version 18', 'set more off', 'use "data/reg.dta", clear', 'regress y x',
                           *[f'esttab using {table}.{ext}, cells(b(star fmt(3)) p(par)) '
                             'starlevels(* 0.1 ** 0.05 *** 0.01) replace' for ext in runs.FORMATS]])
        runs.write(attempt/'stata.ipynb', runs.notebook([dict(id='baseline', cell_type='code',
                   source=code, outputs=[{'output_type':'stream','name':'stdout','text':'private native data'}],
                   execution_count=1, metadata={})], 'stata'))
        sub = runs.read(attempt/'submission.json')
        sub['fits'][0].update(input_ids=['data','keys'], cell_id='baseline', table_basename=table, blocked_reason=None)
        sub['samples'] = [dict(sample_id='sample', sas_file=sas, dta_file=dta, key=['id'])]
        runs.write(attempt/'submission.json', sub)
        (attempt/'build.sas').write_text('data out.sample; set raw.fixture; run;\n')
        (attempt/'design.md').write_text('Synthetic integration fixture.')
        (attempt/'review.md').write_text('Reviewed the source and fit.')
        runs.sync(attempt)
        log = attempt/'runtime/native.log'
        log.parent.mkdir()
        log.write_text('Private fixture native output')
        sas_state = dict(ok=True, log=str(log), signature=runs.construction_signature(attempt, sub),
                         outputs=runs.outputs_fingerprint(attempt,[sas,dta]))
        cell_state = dict(ok=True, log=str(log), stdout='private stdout fixture',
                          signature=runs.digest([code, runs.outputs_fingerprint(attempt,[dta])]),
                          outputs=runs.outputs_fingerprint(attempt,[table+'.'+ext for ext in runs.FORMATS]))
        runs.write(attempt/'runtime/latest.json', dict(sas=sas_state,cells={'baseline':cell_state}))
        with patch('scripts.rebuild_indexes.rebuild'):
            result = runs.finish(attempt, accept=True)
        self.assertEqual(result['executed_scopes'], 1)
        package = self.root/'output/reproductions/packages'/self.pid/attempt.name
        state = runs.read(package/'runtime/latest.json')
        self.assertEqual(state['sas']['log'], 'urn:sha256:' + runs.sha(log))
        self.assertNotIn('stdout',state['cells']['baseline'])
        self.assertFalse((package/'runtime/native.log').exists())
        self.assertFalse(runs.read(package/'stata.ipynb')['cells'][0]['outputs'])
        self.assertTrue(runs.read(package/'outcome.json')['used_deposited_observations'])
