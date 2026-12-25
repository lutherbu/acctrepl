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
from scripts import publication as pub
from scripts import publish_reproduction
from scripts import reproduction_runs as runs
from scripts.frozen_extractions import preserve_replaced_extraction


class ReviewedSASWarnings(unittest.TestCase):
    """A warning stop is resumable only with the exact privately reviewed evidence."""

    def setUp(self):
        self.root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.work = self.root / "attempt_01"
        self.rt = self.work / "runtime/20261225T111235927371Z"
        self.rt.mkdir(parents=True)
        self.enterContext(patch.object(runs, "PROJECT", self.root))
        self.enterContext(patch.object(runs, "RUNS", self.root))
        (self.root / "heavy.lock").touch()
        self.sub = {"paper_id": "W1", "attempt": 1, "samples": [
            {"sas_file": "panel.sas7bdat", "dta_file": "reg.dta", "key": ["id"]}]}
        runs.write(self.work / "submission.json", self.sub)
        runs.write(self.work / "work_item.json", {"route": binding.ROUTE})
        runs.write(self.rt / "submission_snapshot.json", self.sub)
        for folder in (self.work, self.rt):
            (folder / "build.sas").write_text("proc nlmixed data=panel; run;\n")
        self.panel = self.work / "panel.sas7bdat"
        self.panel.write_bytes(b"synthetic panel")
        self.log = self.rt / "build.log"
        warning = runs._NLMIXED_WARNING.replace("may be", "may \n\f123  The SAS System   Fri\n\n be")
        self.log.write_text(runs._SITE_WARNING + "\n" + warning + "\nNOTE: The SAS System used:\n")
        self.state = {"sas": {"ok": False, "returncode": 1, "log": str(self.log),
                               "signature": "bound", "outputs": {self.panel.name: runs.sha(self.panel)}}, "cells": {}}
        runs.write(self.rt / "execution.json", self.state)
        runs.write(self.work / "runtime/latest.json", self.state)
        self.diag = self.rt / "nlmixed_diagnostics.md"
        self.diag.write_text("All affected groups excluded in this synthetic fixture.")
        self.note = self.rt / "nlmixed_review.json"
        self.review = dict(execution_sha256=runs.sha(self.rt / "execution.json"), log_sha256=runs.sha(self.log),
                           diagnostics_sha256=runs.sha(self.diag), hessian_warnings=1, warned_groups_used=0)
        runs.write(self.note, self.review)
        self.token = runs.sha(self.note)

    def test_recognized_warning_only(self):
        self.assertEqual(runs.nlmixed_warning_count(self.log.read_text()), 1)
        for other in ["ERROR 12-34: failure", "  ERROR: stop", "WARNING: unexpected", "ABORT",
                      "NOTE: Variable X is uninitialized.", "NOTE: SAS went to syntax check mode."]:
            with self.subTest(other), self.assertRaises(ValueError):
                runs.nlmixed_warning_count(self.log.read_text() + other + "\n")
        for bad in [runs._SITE_WARNING, runs._NLMIXED_WARNING, "NOTE: The SAS System used:\n"]:
            with self.subTest(bad), self.assertRaises(ValueError):
                runs.nlmixed_warning_count(bad)

    def test_review_is_bound_to_exact_run(self):
        def check():
            return runs.reviewed_nlmixed(self.work, self.sub, self.state, "bound", self.token)
        self.assertEqual(check()["hessian_warnings"], 1)
        for file in [self.log, self.rt / "execution.json", self.note, self.diag, self.panel,
                     self.work / "build.sas", self.rt / "build.sas", self.rt / "submission_snapshot.json"]:
            with self.subTest(file):
                raw = file.read_bytes()
                file.write_bytes(raw + b"x")
                with self.assertRaises(ValueError):
                    check()
                file.write_bytes(raw)
        for changed in (dict(warned_groups_used=1), dict(hessian_warnings=2)):
            runs.write(self.note, self.review | changed)
            self.token = runs.sha(self.note)
            with self.subTest(changed), self.assertRaises(ValueError):
                check()
        for changed in (dict(returncode=2), dict(signature="other"), dict(ok=True)):
            with self.subTest(changed), self.assertRaises(ValueError):
                runs.reviewed_nlmixed(self.work, self.sub, {"sas": self.state["sas"] | changed},
                                      "bound", runs.sha(self.note))

    def test_failed_import_keeps_the_original_warning_stop(self):
        with (patch.object(runs, "validate", return_value={"valid": True}),
              patch.object(runs, "construction_signature", return_value="bound"),
              patch.object(runs, "exec_stata", return_value={"ok": False, "returncode": 1}) as stata):
            report = runs.run(self.work, stage="sas", reviewed_log=self.token)
            self.assertFalse(report["ok"])
            self.assertEqual(report["stage"], "handoff")
            self.assertEqual(runs.read(self.work / "runtime/latest.json"), self.state)
            (self.work / "reg.dta").write_bytes(b"preexisting")
            with self.assertRaisesRegex(ValueError, "preserve"):
                runs.run(self.work, stage="sas", reviewed_log=self.token)
            stata.assert_called_once()
            self.assertEqual((self.work / "reg.dta").read_bytes(), b"preexisting")

    def test_handoff_retains_return_code_and_does_not_rerun_sas(self):
        def handoff(code, *args):
            self.assertIn("isid id", code)
            (self.work / "reg.dta").write_bytes(b"synthetic Stata file")
            return {"ok": True, "returncode": 0}
        with (patch.object(runs, "validate", return_value={"valid": True}),
              patch.object(runs, "construction_signature", return_value="bound"),
              patch.object(runs, "exec_stata", side_effect=handoff) as stata,
              patch.object(runs.subprocess, "run", side_effect=AssertionError("no SAS relaunch"))):
            with self.assertRaises(ValueError):
                runs.run(self.work, stage="all", reviewed_log=self.token)
            bad = "f" * 64
            with self.assertRaises(ValueError):
                runs.run(self.work, stage="sas", reviewed_log=bad)
            stata.assert_not_called()
            self.assertTrue(runs.run(self.work, stage="sas", reviewed_log=self.token)["ok"])
            stata.assert_called_once()
            self.assertEqual(runs.read(self.rt / "execution.json"), self.state)
            data = runs.read(self.work / "runtime/latest.json")["sas"]
            self.assertTrue(data["ok"])
            self.assertEqual(data["returncode"], 1)
            self.assertEqual(data["nlmixed_review"]["review_sha256"], self.token)
            self.assertEqual(set(data["outputs"]), {"panel.sas7bdat", "reg.dta"})
            with self.assertRaises(ValueError):
                runs.run(self.work, stage="sas", reviewed_log=self.token)
            stata.assert_called_once()


class PreparedReproductionTests(unittest.TestCase):
    """Exercise the preparation and reproduction handoff on checked synthetic inputs."""

    def test_portable_evidence_displays_pdf_controls_only_in_copied_passages(self):
        evidence = [{'evidence': {'equation': [{'quote': '\x02 ln X = \x06Y\n'}]},
                     'data_section_full_text': 'A\x00B\tC', 'id': 'bad\x02id'}]
        portable = publish_reproduction.display_paper_text(evidence)
        self.assertEqual(portable[0]['evidence']['equation'][0]['quote'], '[U+0002] ln X = [U+0006]Y\n')
        self.assertEqual(portable[0]['data_section_full_text'], 'A[U+0000]B\tC')
        self.assertEqual(portable[0]['id'], 'bad\x02id')
        self.assertEqual(evidence[0]['data_section_full_text'], 'A\x00B\tC')
        self.assertEqual(publish_reproduction.display_paper_text(portable), portable)

    def test_personal_download_footers_are_removed_only_from_copied_evidence(self):
        for padding, suffix in [('\n' + '\x00' * 13, 'UTC'), ('\ufffd', 'PM'),
                                ('[U+0000]', 'GMT'), (' ', 'AM')]:
            with self.subTest(padding=repr(padding), suffix=suffix):
                stamp = ('This content downloaded from' + padding +
                         '192.0.2.40 on Mon, 4 Jul 2022 12:04:30 ' + suffix)
                excerpt = 'N=412.' + stamp + '\x00All use subject to the terms.'
                source = {'sample': {'data_section_full_text': excerpt},
                          'models': [{'quote': excerpt}], 'unrelated': stamp}
                copy = publish_reproduction.display_paper_text(source)
                expected = 'N=412.[PDF download details removed]All use subject to the terms.'
                self.assertEqual(copy['sample']['data_section_full_text'], expected)
                self.assertEqual(copy['models'][0]['quote'], expected)
                self.assertEqual(copy['unrelated'], stamp)
                self.assertEqual(source['sample']['data_section_full_text'], excerpt)
                self.assertEqual(publish_reproduction.display_paper_text(copy), copy)

    def test_downloaded_data_sentence_is_not_a_viewer_stamp(self):
        text = 'We downloaded from SEC on June 30. This content downloaded from a public data archive.'
        self.assertEqual(pub.redact_download_footer(text), text)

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
            'feasibility_reproduction_path': 'output/feasibility_reproduction/records/W123.json',
        }
        self.catalog = self.root / 'docs/papers.jsonl'
        self.catalog.parent.mkdir()
        self.catalog.write_text(json.dumps(self.row) + '\n')
        runs.write(self.root / self.row['feasibility_execution_path'],
                   {'package_id': 'jar-123', 'classification': 'ready',
                    'requirements': [{'id': 'R1', 'description': 'Input'}]})
        runs.write(self.root / self.row['feasibility_reproduction_path'],
                   {'paper_id': self.pid, 'eligibility': 'eligible', 'classification': 'ready',
                    'assessments': [{'model_id': 'model', 'result_set_id': 'fit'}]})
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

    def test_prepared_jar_reconstruction_checks_current_fit_before_handoff(self):
        name = self.row['feasibility_reproduction_path']
        location = self.root / name
        initial = runs.read(location)
        location.unlink()
        with self.assertRaisesRegex(ValueError, 'check-replication-feasibility'):
            runs.prepare(self.pid)
        runs.write(location, dict(initial, classification='blocked'))
        with self.assertRaisesRegex(ValueError, 'feasibility is blocked'):
            runs.prepare(self.pid)
        runs.write(location, dict(initial, assessments=[dict(model_id='other', result_set_id='fit')]))
        with self.assertRaisesRegex(ValueError, 'outside the reconstruction'):
            runs.prepare(self.pid)
        self.assertTrue(self.raw.is_file())
        self.assertFalse(self.final.exists())
        runs.write(location, initial)
        work = runs.read(self.start()/'work_item.json')
        self.assertEqual(work['reconstruction_feasibility'], {name: runs.sha(location)})
        self.assertEqual(work['source_hashes'][str(location)], runs.sha(location))

    def test_existing_signed_preparation_can_keep_its_frozen_route(self):
        note = self.add_availability_review()
        (self.root / self.row['feasibility_reproduction_path']).unlink()
        work = runs.read(self.start()/'work_item.json')
        self.assertEqual(work['feasibility_review_path'], note)
        self.assertNotIn('reconstruction_feasibility', work)

    def test_completed_preparation_reopens_reviewed_author_branch(self):
        assessment, note = feasibility_review.locations(self.pid, 'jar-123')
        item = runs.read(self.root/assessment)
        scope = dict(id='full_pipeline', requirement_ids=['R1'],
                     execution_readiness='preparation_required')
        item['scopes'] = [scope]
        runs.write(self.root/assessment, item)
        self.report['provenance']['feasibility']['sha256'] = runs.sha(self.root/assessment)
        runs.write(self.report_path, self.report)
        draft = feasibility_review.template(self.root, self.pid, 'jar-123', 'preparation')
        draft['checks'][0].update(status='public_acquisition_required', finding='Obtain the public series.')
        draft['coverage_check'] = 'Check monthly coverage and date alignment.'
        draft['definition_checks'] = [dict(choice='Price', options=['Report date', 'Fiscal close'])]
        runs.write(self.root/note, feasibility_review.finalize(self.root, draft))
        def route():
            return feasibility_review.reviewed_package_route(self.root, 'jar-123', self.root/assessment, scope)
        self.assertEqual(route()[:2], ('ready', 'prepare_and_execute'))
        self.assertEqual(route()[3]['preparation']['sha256'], runs.sha(self.report_path))
        self.assertEqual(runs.read(self.root/note)['classification'], 'preparation_required')
        self.assertTrue(self.raw.is_file())
        self.report['status'] = 'unresolved'
        runs.write(self.report_path, self.report)
        self.assertEqual(route()[:2], ('preparation_required', None))

    def test_author_handoff_and_replay_pin_acquired_files(self):
        from scripts import author_analysis_runs as author, materialize_execution_inputs as inputs
        unit = dict(package_id='jar-123', source_preparation=dict(
            path=str(self.report_path), sha256=runs.sha(self.report_path)))
        with patch.object(author, 'ROOT', self.root):
            with self.assertRaisesRegex(ValueError, 'isolated'):
                author._prepared_files(unit, dict(raw_data_pipeline=True, sandbox_profiles=['host']))
            self.assertTrue(self.raw.is_file())
            mapped = author._prepared_files(unit, dict(raw_data_pipeline=True, sandbox_profiles=['bwrap']))
        self.assertEqual(mapped, {str(self.final): runs.sha(self.final)})
        self.assertFalse(self.raw.exists())
        ref = dict(input_id='external', source_id='data', bytes=self.final.stat().st_size,
                   sha256=runs.sha(self.final))
        recipe = dict(package_id='jar-123', scope_id='full_pipeline', prepared_input_files=[ref],
                      preparation=dict(paper_id=self.pid, sha256=runs.sha(self.report_path)))
        self.assertEqual(inputs.local_sources(recipe, self.root), {str(self.final):ref})
        with self.assertRaisesRegex(ValueError, 'another package'):
            inputs.local_sources(dict(recipe, package_id='jar-456'), self.root)
        with self.assertRaisesRegex(ValueError, 'verified preparation'):
            inputs.local_sources(dict(recipe, prepared_input_files=[dict(ref, source_id='code')]), self.root)
        self.final.write_bytes(b'changed')
        with self.assertRaisesRegex(ValueError, 'changed prepared input'):
            inputs.local_sources(recipe, self.root)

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

    def test_sas_libraries_follow_only_the_assigned_private_prefix(self):
        key = 'ACCTREPL_SAS_ROOT'
        licensed = self.scratch/'SAS data'
        licensed.mkdir()
        runs.write(paths.prefix_map(self.root), {key: str(licensed)})
        self.report['inputs'].append({'id': 'license', 'kind': 'local_resource',
                                      'locator': {'prefix': key, 'relative_path': 'source.sas7bdat'}})
        with patch.dict(os.environ):
            os.environ.pop(key, None)
            self.assertIsNone(binding.sas_root(self.root, self.report))
            self.report['requirements'][0]['input_ids'].append('license')
            self.assertEqual(binding.sas_root(self.root, self.report), str(licensed))
            os.environ[key] = str(licensed)
            self.assertEqual(binding.sas_root(self.root, self.report), str(licensed))
            os.environ[key] = str(self.scratch)
            with self.assertRaisesRegex(ValueError, 'differs from'):
                binding.sas_root(self.root, self.report)

    def test_filing_prefix_requires_an_assigned_named_filing(self):
        name = 'ACCTREPL_LM10X'
        folder = self.scratch/'clean holdings'
        folder.mkdir()
        runs.write(paths.prefix_map(self.root), {name: str(folder), 'ACCTREPL_SEC_RAW': str(self.scratch)})
        item = dict(id='filing', kind='local_resource',
                    locator={'prefix': name, 'relative_path': 'named.txt'})
        self.report['inputs'].append(item)
        with patch.dict(os.environ):
            os.environ.pop(name, None)
            self.assertEqual(binding.filing_roots(self.root, self.report), {})
            self.report['requirements'][0]['input_ids'].append('filing')
            with self.assertRaisesRegex(ValueError, 'Missing assigned filing'):
                binding.filing_roots(self.root, self.report)
            (folder/'named.txt').write_text('Fictional reviewed text.')
            self.assertEqual(binding.filing_roots(self.root, self.report), {name: str(folder)})
            os.environ[name] = str(self.scratch)
            with self.assertRaisesRegex(ValueError, 'differs from'):
                binding.filing_roots(self.root, self.report)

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

    def test_large_handoff_binds_only_assigned_files_in_a_private_list(self):
        # Repeated references exercise the same path and preserve original record ordinals.
        for n in range(binding.MAX_FILE_ARGUMENTS + 1):
            name = f'filing_{n}'
            self.report['inputs'].append(dict(self.report['inputs'][0], id=name))
            self.report['requirements'][0]['input_ids'].append(name)
        self.report['inputs'].append(dict(self.report['inputs'][0], id='excluded'))
        runs.write(self.report_path, self.report)
        attempt = self.start()
        work = runs.read(attempt / 'work_item.json')
        self.assertEqual(work['prepared_file_variables'], {'keys':'ACCTREPL_INPUT_2', 'code':'ACCTREPL_INPUT_3'})
        self.assertEqual(work['prepared_file_list']['count'], binding.MAX_FILE_ARGUMENTS + 4)
        runtime = attempt / 'runtime' / 'private test'
        runtime.mkdir(parents=True)
        bound = binding.sas_file_arguments(self.root, self.report, runtime)
        self.assertEqual(set(bound), {'ACCTREPL_INPUT_2', 'ACCTREPL_INPUT_3', 'ACCTREPL_INPUT_LIST'})
        listing = Path(bound['ACCTREPL_INPUT_LIST'])
        self.assertEqual(listing.parent, runtime)
        self.assertEqual(listing.stat().st_mode & 0o777, 0o600)
        lines = listing.read_text().splitlines()
        self.assertEqual(lines[0], 'ordinal\tinput_id\tfilename')
        self.assertEqual(lines[1], f'1\tdata\t{self.final}')
        self.assertEqual(lines[-1], f'{len(lines)-1}\tfiling_{binding.MAX_FILE_ARGUMENTS}\t{self.final}')
        self.assertEqual(len(lines) - 1, work['prepared_file_list']['count'])
        self.assertNotIn('excluded', listing.read_text())

    def test_small_handoff_preserves_individual_sas_variables(self):
        attempt = self.start()
        self.assertNotIn('prepared_file_list', runs.read(attempt / 'work_item.json'))
        variables, _ = binding.file_resources(self.root, self.report)
        self.assertEqual(binding.sas_file_arguments(self.root, self.report, attempt), variables)
        self.assertFalse((attempt / 'prepared-files.tsv').exists())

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

    def test_preparation_can_block_only_an_evidenced_mandatory_input(self):
        req = self.report['requirements'][0]
        barrier = dict(code='access_barrier', description='The required matching keys are restricted.',
                       requirement_ids=['R1'], evidence=['Deposit inventory and data agreement, section 2.'])
        self.report.update(status='blocked', recommended_verdict='blocked', issues=[barrier])
        with self.assertRaisesRegex(ValueError, 'mandatory access barrier'):
            preparation_record.validate_record(self.root, self.report)
        req.update(status='blocked', input_ids=[])
        for change in (dict(code='temporary_failure'), dict(requirement_ids=[])):
            self.report['issues'] = [dict(barrier, **change)]
            with self.subTest(change=change), self.assertRaisesRegex(ValueError, 'mandatory access barrier'):
                preparation_record.validate_record(self.root, self.report)
        self.report['issues'] = [barrier]
        preparation_record.validate_record(self.root, self.report)
        runs.write(self.report_path, self.report)
        with self.assertRaisesRegex(ValueError, 'accepted prepared record'):
            runs.prepare(self.pid)
        self.assertFalse(self.campaign.exists())
        self.assertTrue(self.raw.is_file())
        self.assertFalse(self.final.exists())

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
                   {'paper_id': self.pid, 'classification': 'ready', 'requirements':[{'requirement_id':'R1','description':'Input'}],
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

    def test_only_rebase_project_adopath_commands(self):
        shared = self.root/'output/reproductions/resources/ado'
        work = self.root/'.local/work/attempt'
        dest = self.root/'output/reproductions/packages/W1/attempt_01'
        old = os.path.relpath(shared, work)
        cells = [f'* adopath ++ "{old}"\n', f'  adopath ++ "{old}"  // project\n',
                 f'adopath + "{old}/custom"\n', 'adopath ++ "personal"\n']
        clean = publish_reproduction._portable_adopath(cells, shared, work, dest)
        self.assertEqual(clean[1], '  adopath ++ "../../../resources/ado"  // project\n')
        self.assertEqual(clean[:1] + clean[2:], cells[:1] + cells[2:])
        self.assertEqual(publish_reproduction._portable_adopath(clean, shared, work, dest), clean)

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
        shared = self.root/'output/reproductions/resources/ado'
        native_path = os.path.relpath(shared, attempt)
        code = '\n'.join(['version 18', 'set more off', f'adopath ++ "{native_path}"',
                           'use "data/reg.dta", clear', 'regress y x',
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
        campaign_hash = runs.sha(self.campaign)
        self.assertTrue(runs.validate(attempt, with_results=True)['valid'])
        sub['samples'][0]['description'] = 'Edited after the run'
        runs.write(attempt/'submission.json', sub)
        self.assertTrue(runs.validate(attempt)['valid'])
        check = runs.validate(attempt, with_results=True)
        self.assertFalse(check['valid'])
        self.assertIn('sample declarations', check['errors'][0])
        del sub['samples'][0]['description']
        runs.write(attempt/'submission.json', sub)
        changed = attempt / (table + '.' + runs.FORMATS[0])
        changed.write_text('edited result')
        check = runs.validate(attempt, with_results=True)
        self.assertFalse(check['valid'])
        self.assertIn(changed.name, check['errors'][0])
        changed.write_text('estimate 0.2')
        self.assertEqual(campaign_hash, runs.sha(self.campaign))
        self.assertFalse((attempt/'outcome.json').exists())
        with patch('scripts.rebuild_indexes.rebuild'):
            result = runs.finish(attempt, accept=True)
        self.assertEqual(result['executed_scopes'], 1)
        package = self.root/'output/reproductions/packages'/self.pid/attempt.name
        state = runs.read(package/'runtime/latest.json')
        public_code = runs.source(runs.read(package/'stata.ipynb')['cells'][0])
        self.assertEqual(public_code, code.replace(native_path, '../../../resources/ado'))
        self.assertEqual(runs.source(runs.read(attempt/'stata.ipynb')['cells'][0]), code)
        proof = state['portable_cell_bindings']['baseline']
        self.assertEqual(proof['native_signature'], cell_state['signature'])
        self.assertEqual(proof['source_sha256'], publish_reproduction.pub.byte_hash(public_code.encode()))
        self.assertEqual(state['sas']['log'], 'urn:sha256:' + runs.sha(log))
        self.assertNotIn('stdout',state['cells']['baseline'])
        self.assertFalse((package/'runtime/native.log').exists())
        self.assertFalse(runs.read(package/'stata.ipynb')['cells'][0]['outputs'])
        self.assertTrue(runs.read(package/'outcome.json')['used_deposited_observations'])
