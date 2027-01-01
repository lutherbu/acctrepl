"""Check the public Pages inventory and its reader under a project-site URL."""
from collections import Counter
import csv
from datetime import datetime
from functools import partial
from hashlib import sha256
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import re
import subprocess
import tempfile
from threading import Thread
import unittest
from unittest.mock import patch
from urllib.parse import parse_qs, quote, unquote, urlencode, urlsplit

from scripts.rebuild_site_inventory import inventory
from scripts import sample_scope, site_progress
from scripts.site_progress import cohort_progress
from scripts.update_paper_catalog import RESULT_FIELDS, read_jsonl
from test_reviewer import BROWSER, HAS_PLAYWRIGHT, ROOT


def tracked_files(root=ROOT):
    return set(subprocess.check_output(['git', 'ls-files', '-z'], cwd=root).decode().split('\0')) - {''}


def flowchart_source():
    """The standalone print chart names its counts, nodes and branch junctions."""
    source = re.sub(r'%[^\n]*', '', (ROOT/'flowchart.tex').read_text())
    counts = {name: int(value) for name, value in re.findall(r'\\newcommand\{\\(\w+)\}\{(\d+)\}', source)}
    return counts, source.split(r'\begin{tikzpicture}', 1)[1]


class InventoryTests(unittest.TestCase):
    def test_flowchart_static_counts_match_latex(self):
        """Compare the numbers present before JS supplies the linked catalog counts."""
        counts, drawing = flowchart_source()
        homepage = (ROOT/'index.html').read_text()
        headline = homepage.split('id="project-extension-summary"', 1)[1].split('</div>', 1)[0]
        self.assertEqual([int(n) for n in re.findall(r'\b\d+\b', headline)],
                         [counts['Extended'], counts['Full'], counts['Partial']])
        html = homepage.split('id="workflow-chart"', 1)[1].split('</figure>', 1)[0]
        boxes = re.findall(r'<div data-node="(\w+)"[^>]*>(.*?)</div>', html, re.S)
        steps = re.findall(r'\\node\[[^\]]+\]\s+\((\w+)\) at ', drawing)
        self.assertCountEqual(steps, [name for name, _ in boxes] + re.findall(r'data-review="(\w+)"', html))
        # Check each location in reading order. Equal totals on different branches
        # must stay tied to their own named quantities when the records change.
        labels = {
            'samples': ['Cited', 'Journal', 'Overlap'], 'archive': ['Archival'],
            'manual': ['ScreenedOut'], 'baseline': ['Baseline'],
            'na': ['NotApplicable', 'Nonarchival', 'NoBaseline'], 'screen': ['AuthorCodeChecks', 'DirectChecks'],
            'reproductions': ['DirectReproductions', 'Referred', 'Reproduced'], 'executions': ['Executions'],
            'blocked': ['LateBlocked', 'NoAttempt', 'RunBlocked'], 'original': ['Analyzed', 'Attempts', 'Analyzed'],
            'extended': ['Extended', 'Full', 'Partial'],
            'remaining': ['NotExtended', 'ExtensionBlocked', 'NoAdded', 'ExtensionNA', 'Failed'],
        }
        for key, body in boxes:
            with self.subTest(stage=key):
                text = re.sub(r'<[^>]*>', ' ', body)
                self.assertEqual([int(n) for n in re.findall(r'\b\d+\b', text)],
                                 [counts[name] for name in labels.get(key, [])])

    def test_flowchart_counts_match_published_studies(self):
        rows = {row['paper_id']: row for row in read_jsonl(ROOT/'docs/papers.jsonl')}

        def linked(field):
            return {key for key, row in rows.items() if row[field]}

        def record(key, field):
            return json.loads((ROOT/rows[key][field]).read_bytes())

        papers = set(rows)
        cited = {key for key, row in rows.items() if 'top_100_cited' in row['cohorts']}
        jar = linked('jar_packages')
        self.assertEqual(cited | jar, papers)
        self.assertEqual(linked('sample_path'), papers)
        excluded = {key for key in papers if sample_scope.excluded(record(key, 'sample_path'))}
        archival = papers - excluded
        models = linked('model_path')
        self.assertLessEqual(models, archival)
        manual = archival - models
        self.assertLessEqual(manual, set(site_progress.read_overrides(ROOT)['cited']['ids_by_verdict']['blocked']))
        no_baseline = {key for key in models if sample_scope.no_regression(record(key, 'model_path'))}
        baseline = models - no_baseline
        author = linked('feasibility_execution_path')
        direct = baseline - jar
        checks = linked('feasibility_reproduction_path')
        self.assertEqual(author, baseline & jar)
        self.assertEqual(checks | author, baseline)
        self.assertEqual(len(checks & author), 1)
        reproductions = linked('reproduction_path')
        executions = linked('execution_path')
        self.assertFalse(reproductions & executions)
        self.assertLessEqual(executions, author)
        attempts = reproductions | executions
        self.assertLessEqual(attempts, baseline)
        reproduced = {key for key in reproductions if site_progress._reconstruction_ran(record(key, 'reproduction_path'))}
        for key in executions:
            review = (ROOT/rows[key]['execution_path']).with_name('review.json')
            self.assertTrue(site_progress._author_ran(record(key, 'execution_path'), json.loads(review.read_bytes())), key)
        analyzed = reproduced | executions
        self.assertEqual(linked('replication_path'), analyzed)
        outcomes = Counter()
        for key in analyzed:
            report = record(key, 'replication_path')
            self.assertEqual(report['years'], 5, key)
            outcomes[report['outcome']] += 1
        extended = outcomes['extended_full'] + outcomes['extended_partial']
        counts, _ = flowchart_source()
        self.assertEqual(counts, dict(
            TotalPapers=len(papers), Cited=len(cited), Journal=len(jar), Overlap=len(cited & jar),
            Nonarchival=len(excluded), Archival=len(archival), ScreenedOut=len(manual), Models=len(models),
            NoBaseline=len(no_baseline), NotApplicable=len(excluded | no_baseline), Baseline=len(baseline),
            DirectChecks=len(direct), AuthorCodeChecks=len(author), ReproductionChecks=len(checks),
            WithPrep=len(linked('preparation_path')), NoAttempt=len(baseline - attempts),
            DirectReproductions=len(direct & reproductions), Referred=len(author & reproductions),
            Reproductions=len(reproductions), Executions=len(executions), Attempts=len(attempts),
            RunBlocked=len(reproductions - reproduced), Reproduced=len(reproduced),
            LateBlocked=len(baseline - analyzed), Analyzed=len(analyzed), Extended=extended,
            Full=outcomes['extended_full'], Partial=outcomes['extended_partial'], NotExtended=len(analyzed) - extended,
            ExtensionBlocked=outcomes['blocked'], NoAdded=outcomes['no_added_observations'],
            ExtensionNA=outcomes['not_applicable'], Failed=outcomes['failed']))

    def test_publication_and_catalog_coverage(self):
        files = tracked_files()
        published = json.loads((ROOT/'site/files.json').read_bytes())
        self.assertEqual(published, inventory(ROOT))
        rows = read_jsonl(ROOT/'docs/papers.jsonl')
        self.assertEqual(len(rows), len({r['paper_id'] for r in rows}))
        links = {r[key] for r in rows for key in RESULT_FIELDS if r[key]}
        self.assertTrue(links <= files)
        package_roots = {'/'.join(p.split('/')[:4]) for p in links if '/packages/' in p}
        self.assertEqual(package_roots, set(published['packages']))
        package_files = {base+'/'+f for base, members in published['packages'].items() for f in members}
        self.assertEqual(set(published['reviews']), {p for p in files
                         if p.startswith('output/feasibility_') and '/reviews/' in p and p.endswith('.json')})
        for path in published['reviews']:
            review = json.loads((ROOT/path).read_bytes())
            self.assertIn(review['evidence']['assessment'], links)
            self.assertEqual(Path(path).stem, review['package_id'] or review['paper_id'])
        self.assertEqual(package_files, {p for p in files if '/'.join(p.split('/')[:4]) in package_roots
                                        and not p.endswith('/.gitkeep')})
        for file in links | package_files | set(published['documents']):
            self.assertTrue((ROOT/file).is_file(), file)

    def test_catalog_publication_windows(self):
        jar_volumes = {f'JAR-Volume {v}' for v in range(51, 59)}
        rows = read_jsonl(ROOT/'docs/papers.jsonl')
        packages_by_doi = set()
        package_ids = set()
        for row in rows:
            if 'top_100_cited' in row['cohorts']:
                self.assertIn(row['publication_year'], range(2000, 2021), row['paper_id'])
            self.assertLessEqual(len(row['jar_packages']), 1, row['paper_id'])
            for package in row['jar_packages']:
                directory = Path(package['directory_path'])
                self.assertIn(directory.parts[2], jar_volumes, package['package_id'])
                doi = row['doi'].casefold()
                self.assertNotIn(doi, packages_by_doi)
                self.assertNotIn(package['package_id'], package_ids)
                packages_by_doi.add(doi)
                package_ids.add(package['package_id'])

    def test_site_progress_matches_publications(self):
        progress = json.loads((ROOT/'site/progress.json').read_bytes())
        stamp = progress.pop('updated_at')
        self.assertEqual(datetime.fromisoformat(stamp).isoformat(timespec='seconds'), stamp.removesuffix('Z') + '+00:00')
        self.assertEqual(progress, cohort_progress(ROOT))
        rows = read_jsonl(ROOT/'docs/papers.jsonl')
        totals = {'cited': sum('top_100_cited' in row['cohorts'] for row in rows),
                  'jar': len({p['package_id'] for row in rows for p in row['jar_packages']})}
        schema = ROOT/'skills/check-replication-feasibility/references/feasibility_classification.schema.json'
        categories = set(json.loads(schema.read_bytes())['$defs']['classification']['enum'])
        for cohort, total in totals.items():
            data = progress[cohort]
            self.assertEqual(set(data['classes']), categories | {'unclassified'})
            self.assertEqual(data['total'], total)
            self.assertEqual(sum(sum(counts.values()) for counts in data['classes'].values()), total)
            for category, assignments in data['manual_verdicts'].items():
                self.assertIn(category, categories)
                self.assertLessEqual(assignments, sum(data['classes'][category].values()))

    def test_inventory_follows_git_index(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            subprocess.run(['git', 'init', '-q'], cwd=root, check=True)
            path = 'output/executions/packages/example'
            folder = root/path
            folder.mkdir(parents=True)
            (folder/'report.json').write_text('{}')
            (folder/'data.dta').write_text('local only')
            (folder/'code with spaces.do').touch()
            subprocess.run(['git', 'add', '--', path+'/report.json', path+'/code with spaces.do'], cwd=root, check=True)
            self.assertEqual(inventory(root)['packages'], {path: ['code with spaces.do', 'report.json']})
            subprocess.run(['git', 'mv', path+'/code with spaces.do', path+'/next.do'], cwd=root, check=True)
            self.assertEqual(inventory(root)['packages'], {path: ['next.do', 'report.json']})


class ManualVerdictTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        schema = Path('skills/check-replication-feasibility/references/feasibility_classification.schema.json')
        (self.root/schema.parent).mkdir(parents=True)
        (self.root/schema).write_bytes((ROOT/schema).read_bytes())
        (self.root/'site').mkdir()
        (self.root/'docs').mkdir()
        rows = [
            {'paper_id': 'W100', 'cohorts': ['top_100_cited'], 'jar_packages': []},
            {'paper_id': 'W101', 'cohorts': ['top_100_cited'], 'jar_packages': []},
        ]
        for package_id, verdict in [('jar-111111111111', 'undetermined'), ('jar-222222222222', 'local_available')]:
            rows.append({'paper_id': package_id, 'cohorts': ['jar_package'],
                         'jar_packages': [{'package_id': package_id}]})
            folder = self.root/'output/feasibility_execution/packages'/package_id
            folder.mkdir(parents=True)
            (folder/'assessment.json').write_text(json.dumps({
                'package_id': package_id, 'scopes': [{'id': 'full_pipeline', 'data_status': verdict, 'execution_readiness': 'preparation_required'}]}))
        (self.root/'docs/papers.jsonl').write_text(''.join(json.dumps(r)+'\n' for r in rows))
        overrides = {'cited': {'ids_by_verdict': {'access_blocked': ['W100']}},
                     'jar': {'reclassify': {'undetermined': 'public_acquisition_required'}}}
        (self.root/'site/progress_overrides.json').write_text(json.dumps(overrides))

    def test_sample_screen_survives_retirement_of_both_assessments(self):
        folder = self.root / 'output/samples/records'
        folder.mkdir(parents=True)
        for paper in ['W100', 'jar-111111111111']:
            (folder / (paper + '.json')).write_text('{"uses_archival_data":false}\n')
        path = self.root / 'output/feasibility_execution/packages/jar-111111111111'
        (path / 'assessment.json').unlink()
        path.rmdir()
        counts = cohort_progress(self.root)
        for group in ('cited', 'jar'):
            self.assertEqual(counts[group]['classes']['not_applicable'], {'executed': 0, 'unexecuted': 1})
        self.assertEqual(counts['project']['executed_papers'], 0)

    def test_zero_model_has_priority_and_text_unavailable_is_not_zero(self):
        folder = self.root / 'output/models/records'
        folder.mkdir(parents=True)
        for paper in ['W100', 'W101', 'jar-111111111111']:
            status = 'text_unavailable' if paper == 'W101' else 'no_baseline_regression'
            (folder / (paper + '.json')).write_text(json.dumps(
                {'paper_id': paper, 'status': status, 'models': []}))
        path = self.root / 'output/feasibility_execution/packages/jar-111111111111'
        (path / 'assessment.json').unlink()
        path.rmdir()
        counts = cohort_progress(self.root)
        for group in ('cited', 'jar'):
            self.assertEqual(counts[group]['classes']['not_applicable'], {'executed': 0, 'unexecuted': 1})
        self.assertEqual(counts['project']['executed_papers'], 0)

    def test_id_assignments_and_scope_rule_are_distinct(self):
        before = {p: p.read_bytes() for p in (self.root/'output').rglob('assessment.json')}
        data = cohort_progress(self.root)
        cited, jar = data['cited'], data['jar']
        self.assertEqual(cited['classes']['blocked']['unexecuted'], 1)
        self.assertEqual(cited['classes']['unclassified']['unexecuted'], 1)
        self.assertEqual(cited['manual_verdicts']['blocked'], 1)
        self.assertEqual(jar['classes']['preparation_required']['unexecuted'], 1)
        self.assertEqual(jar['classes']['ready']['unexecuted'], 1)
        self.assertEqual(jar['manual_verdicts']['preparation_required'], 1)
        self.assertEqual(sum(jar['manual_verdicts'].values()), 1)
        self.assertEqual(before, {p: p.read_bytes() for p in before})

    def test_prepared_jar_reconstruction_counts_for_package_without_deposited_rows(self):
        pid = 'jar-222222222222'
        attempt = self.root/'output/reproductions/packages'/pid/'attempt_02'
        attempt.mkdir(parents=True)
        data = dict(paper_id=pid, package_id=pid, route='prepared_reconstruction',
                    attempt=2, status='executed', executed_scopes=1, total_scopes=1,
                    used_deposited_observations=False)
        raw = site_progress.encoded(data)
        (attempt/'outcome.json').write_bytes(raw)
        (attempt.parent/'accepted.json').write_text(json.dumps({
            'attempt':2, 'path':attempt.relative_to(self.root).as_posix(),
            'outcome_sha256':sha256(raw).hexdigest()}))
        progress = cohort_progress(self.root)
        self.assertEqual(progress['jar']['classes']['ready']['executed'], 1)
        self.assertEqual(progress['project']['executed_papers'], 1)
        self.assertEqual(sum(c['executed'] for c in progress['cited']['classes'].values()), 0)

    def test_project_counts_success_once_per_paper_across_routes(self):
        catalog = self.root/'docs/papers.jsonl'
        rows = read_jsonl(catalog)
        # Two catalog IDs and two routes describe the same paper.
        rows[0]['doi'] = '10.1234/SHARED'
        rows[2]['doi'] = '10.1234/shared'
        rows[1]['doi'] = rows[3]['doi'] = '10.1234/deposit'
        # A second deposit for the same article has never been used.
        rows[3]['jar_packages'].append({'package_id': 'jar-333333333333'})
        rows.append({'paper_id': 'W102', 'cohorts': ['top_100_cited', 'jar_package'],
                     'jar_packages': [{'package_id': 'jar-444444444444'}]})
        catalog.write_text(''.join(json.dumps(row) + '\n' for row in rows))

        for paper_id, ran, status, deposit in [
            ('W100', 1, 'partial', None), ('W101', 2, 'executed', 'jar-222222222222'),
            ('W102', 0, 'blocked', 'jar-444444444444'),
        ]:
            attempt = self.root/'output/reproductions/packages'/paper_id/'attempt_01'
            attempt.mkdir(parents=True)
            outcome = {'paper_id': paper_id, 'attempt': 1, 'executed_scopes': ran,
                       'total_scopes': 2, 'status': status}
            if deposit:
                outcome.update(route='author_deposit', package_id=deposit)
            raw = site_progress.encoded(outcome)
            (attempt/'outcome.json').write_bytes(raw)
            (attempt.parent/'accepted.json').write_text(json.dumps({
                'attempt': 1, 'path': attempt.relative_to(self.root).as_posix(),
                'outcome_sha256': sha256(raw).hexdigest()}))

        for row, outcome in [(rows[2], 'completed'), (rows[3], 'not_run')]:
            package_id = row['jar_packages'][0]['package_id']
            folder = self.root/'output/executions/packages'/package_id
            folder.mkdir(parents=True)
            report = {'package_id': package_id, 'scope_id': 'full_pipeline', 'outcome': outcome}
            if outcome == 'completed':
                report.update(run_receipt={'path': 'run.json'}, stage_results=[
                    {'required': True, 'status': 'succeeded', 'log_check': 'passed'}])
            (folder/'report.json').write_text(json.dumps(report))

        progress = cohort_progress(self.root)
        self.assertEqual(progress['project'], {'attempted_papers': 3, 'executed_papers': 2})
        self.assertEqual(progress['project'], cohort_progress(self.root, overrides={})['project'])
        self.assertEqual(sum(c['executed'] for c in progress['cited']['classes'].values()), 1)
        self.assertEqual(progress['jar']['classes']['ready'], {'executed': 1, 'unexecuted': 0})
        self.assertEqual(progress['jar']['classes']['preparation_required'], {'executed': 1, 'unexecuted': 0})
        self.assertEqual(progress['jar']['classes']['unclassified'], {'executed': 0, 'unexecuted': 2})

    def test_partial_author_run_needs_a_result_from_a_successful_analysis(self):
        report = {'package_id': 'jar-example', 'outcome': 'partial', 'run_receipt': {'path': 'run.json'},
                  'stage_results': [{'stage_id': 's1', 'required': True, 'status': 'succeeded',
                                     'log_check': 'passed', 'output_ids': ['out1']}], 'artifacts': []}
        for kind, freshness, stage_id, counts in [('other', 'new', 's1', False),
                                                 ('result_table', 'unchanged', 's1', False),
                                                 ('model_result', 'new', 's2', False),
                                                 ('native_result_log', 'changed', 's1', True)]:
            with self.subTest(kind=kind, freshness=freshness, stage_id=stage_id):
                report['artifacts'] = [{'id': 'out1', 'stage_id': stage_id, 'kind': kind, 'freshness': freshness}]
                self.assertEqual(site_progress._author_ran(report), counts)

    def test_only_verified_baseline_stages_count_when_coverage_is_reviewed(self):
        report = {'package_id': 'jar-example', 'outcome': 'completed', 'run_receipt': {'path': 'receipt.json'},
                  'stage_results': [{'stage_id': 'analysis', 'required': True, 'status': 'succeeded',
                                     'log_check': 'passed'}]}
        self.assertTrue(site_progress._author_ran(report))
        for note, ran in [({'verified': False}, False),
                          ({'verified': True, 'stage_id': 'preflight'}, False),
                          ({'verified': True, 'stage_id': 'analysis'}, True)]:
            for review in ({'handoff': {'coverage': {'target': note}}},
                           {'baseline_coverage': {'target': note}}):
                self.assertEqual(site_progress._author_ran(report, review), ran)
        with self.assertRaisesRegex(ValueError, 'baseline coverage'):
            site_progress._author_ran(report, {'handoff': {'coverage': {}}})

    def test_two_confirmations_before_writing(self):
        for responses in (['no'], [EOFError()], ['yes', 'no'], ['yes', EOFError()], ['yes', 'yes']):
            with (self.subTest(responses=responses), patch.object(site_progress, 'PROJECT', self.root),
                  patch('sys.argv', ['site_progress.py']), patch('sys.stdin.isatty', return_value=True),
                  patch('builtins.input', side_effect=responses) as ask, patch.object(site_progress, '_atomic_write') as write):
                if responses == ['yes', 'yes']:
                    site_progress.main()
                    write.assert_called_once()
                    target, raw = write.call_args.args
                    self.assertEqual(target, self.root/'site/progress.json')
                    saved = json.loads(raw)
                    self.assertRegex(saved.pop('updated_at'), r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$')
                    self.assertEqual(saved, cohort_progress(self.root))
                else:
                    with self.assertRaises(SystemExit):
                        site_progress.main()
                    write.assert_not_called()
                self.assertEqual(ask.call_count, len(responses))

    def test_noninteractive_write_refuses_before_prompting(self):
        with (patch.object(site_progress, 'PROJECT', self.root), patch('sys.argv', ['site_progress.py']),
              patch('sys.stdin.isatty', return_value=False), patch('builtins.input') as ask,
              patch.object(site_progress, '_atomic_write') as write):
            with self.assertRaises(SystemExit):
                site_progress.main()
            ask.assert_not_called()
            write.assert_not_called()

    def test_check_is_unattended_and_read_only(self):
        snapshot = self.root/'site/progress.json'
        counts = cohort_progress(self.root)
        current = {'updated_at': '2025-02-27T08:43:12Z', **counts}
        snapshot.write_bytes(site_progress.encoded(current))
        with patch.object(site_progress, 'PROJECT', self.root), patch('sys.argv', ['site_progress.py', '--check']), \
                patch('builtins.input') as ask, patch.object(site_progress, '_atomic_write') as write:
            site_progress.main()
            for invalid in (counts, {**current, 'updated_at': '2025-02-30T08:43:12Z'},
                            {**current, 'updated_at': '2025-02-27T08:43:12'}, {**current, 'cited': {}}):
                snapshot.write_bytes(site_progress.encoded(invalid))
                with self.assertRaises(SystemExit):
                    site_progress.main()
            ask.assert_not_called()
            write.assert_not_called()

    def test_update_time_changes_only_when_counts_change(self):
        path = self.root/'site/progress.json'
        old_stamp = '2020-01-15T09:20:04Z'
        old = {'updated_at': old_stamp, **cohort_progress(self.root)}
        path.write_bytes(site_progress.encoded(old))
        with (patch.object(site_progress, 'PROJECT', self.root), patch('sys.argv', ['site_progress.py']),
              patch('sys.stdin.isatty', return_value=True), patch('builtins.input', return_value='yes') as ask):
            site_progress.main()
            self.assertEqual(json.loads(path.read_bytes()), old)
            self.assertEqual(ask.call_count, 2)
            with (self.root/'docs/papers.jsonl').open('a') as catalog:
                catalog.write(json.dumps({'paper_id': 'W102', 'cohorts': ['top_100_cited'], 'jar_packages': []}) + '\n')
            site_progress.main()
            new = json.loads(path.read_bytes())
            self.assertNotEqual(new.pop('updated_at'), old_stamp)
            self.assertEqual(new, cohort_progress(self.root))
            self.assertEqual(ask.call_count, 4)


class PagesHandler(SimpleHTTPRequestHandler):
    """Serve the site's public files only, mounted at /acctrepl/ as on Pages."""
    def do_GET(self):
        path = unquote(urlsplit(self.path).path)
        prefix = '/acctrepl/'
        relative = path[len(prefix):] or 'index.html'
        if not path.startswith(prefix) or relative not in self.server.public_files:
            self.send_error(404)
            return
        self.path = '/' + quote(relative)
        super().do_GET()

    def log_message(self, *args):
        pass


@unittest.skipUnless(HAS_PLAYWRIGHT and BROWSER, 'Optional Playwright/Chromium unavailable')
class PaperBrowserTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        from playwright.sync_api import sync_playwright
        cls.rows = read_jsonl(ROOT/'docs/papers.jsonl')
        cls.inventory = inventory(ROOT)
        cls.server = ThreadingHTTPServer(('127.0.0.1', 0), partial(PagesHandler, directory=ROOT))
        site_assets = {f.relative_to(ROOT).as_posix() for f in (ROOT/'site').rglob('*') if f.is_file()}
        files = tracked_files()
        cls.server.public_files = {p for p in files if p.startswith(('docs/', 'output/', 'skills/', 'utils/'))}
        cls.server.public_files.update(site_assets | {'index.html', 'README.md', 'LICENSE', 'flowchart.pdf', 'flowchart.tex'})
        cls.base = f'http://127.0.0.1:{cls.server.server_port}/acctrepl/'
        Thread(target=cls.server.serve_forever, daemon=True).start()
        cls.addClassCleanup(cls.server.server_close)
        cls.addClassCleanup(cls.server.shutdown)
        cls.pw = sync_playwright().start()
        cls.addClassCleanup(cls.pw.stop)
        cls.browser = cls.pw.chromium.launch(executable_path=BROWSER, headless=True)
        cls.addClassCleanup(cls.browser.close)

    def setUp(self):
        self.context = self.browser.new_context(viewport={'width': 1600, 'height': 960})
        self.addCleanup(self.context.close)
        self.page = self.context.new_page()
        self.page.set_default_timeout(8000)
        self.errors, self.requests = [], []
        self.page.on('pageerror', lambda e: self.errors.append(str(e)))
        self.page.on('request', lambda r: self.requests.append(r.url))

    def tearDown(self):
        self.assertEqual(self.errors, [])
        self.assertTrue(all(url.startswith(self.base) for url in self.requests), self.requests)

    def visit(self, **params):
        self.page.goto(self.base+'index.html?'+urlencode(params))

    def test_interactive_flowchart_matches_latex(self):
        counts, source = flowchart_source()

        def printed(text):
            # Ignore line breaks and font commands, preserving the words and the order of numbers.
            text = re.sub(r'\\\\(?:\[\d+pt\])?', ' ', text)
            text = re.sub(r'\\(?:head|subline|textbf|textit)\b', '', text)
            text = re.sub(r'\\(\w+)', lambda m: str(counts[m[1]]), text)
            return ' '.join(text.replace('{', '').replace('}', '').split())

        nodes = re.findall(r'\\node\[([^\]]+)\]\s+\((\w+)\) at \([^)]+\)\s+\{(.*?)\};', source, re.S)
        self.page.goto(self.base+'#deliverables')
        chart = self.page.locator('#workflow-chart')
        chart.locator('.flow-lines [data-from]').first.wait_for(state='attached')
        self.assertIn(chart.get_attribute('aria-label'), source)
        self.assertIn(chart.locator('.flow-review > p').inner_text(), source)
        self.assertNotRegex(chart.inner_text(), r'(?i)author[- ]package')
        parts = chart.locator('[data-node], [data-review]').evaluate_all("""els => els.map(el => [
            el.dataset.node || el.dataset.review,
            el.querySelector('h3, h4, strong')?.innerText || el.innerText,
            el.querySelector('.flow-count')?.innerText || '',
            el.querySelector('p')?.innerText || '',
            el.matches('.flow-end') ? 'endbox' : el.matches('.flow-question') ? 'question' : 'box'
        ])""")
        self.assertCountEqual([name for _, name, _ in nodes], [row[0] for row in parts])
        web = {key: (title, count, note, shape) for key, title, count, note, shape in parts}
        for style, key, body in nodes:
            with self.subTest(stage=key):
                title, count, note, shape = web[key]
                self.assertEqual(shape, style.split(',')[0])
                # The web chart separates each skill link from its catalog link.
                if key == 'samples':
                    title += ' for'
                elif key in ('executions', 'reproductions'):
                    title = ''  # The print heading is the linked count itself.
                elif key in ('feasibility_execution', 'replications'):
                    expected = counts['AuthorCodeChecks' if key == 'feasibility_execution' else 'Analyzed']
                    self.assertEqual(count, f'{expected} papers assessed')
                    count = ''  # Repeated on the web for navigation.
                self.assertEqual(' '.join(f'{title} {count} {note}'.split()), printed(body))

        # Named junctions such as archive-selection belong to the upstream node.
        arrows = []
        reviews = []
        for kind, both, path in re.findall(r'\\draw\[(flow|review)(,<->)?\]([^;]*);', source):
            names = re.findall(r'\((\w+)', path)
            label = re.search(r'node\[[^\]]+\]\{(.*?)\}', path)
            if kind == 'review':
                reviews.append((names[0], names[-1]))
            else:
                arrows.append([names[0], names[-1], bool(both), printed(label[1]) if label else ''])
        lines = chart.locator('.flow-lines [data-from]').evaluate_all("""els => els.map(el => [
            el.dataset.from, el.dataset.to, el.querySelector('path').hasAttribute('marker-start'), el.textContent
        ])""")
        self.assertCountEqual(lines, arrows)
        self.assertIn(['executions', 'blocked', False, ''], lines)
        steps = chart.locator('[data-review]').evaluate_all('els => els.map(e => e.dataset.review)')
        self.assertEqual(list(zip(steps, steps[1:])), reviews)

    def test_flowchart_navigation_and_layout(self):
        self.page.goto(self.base+'#deliverables')
        chart = self.page.locator('#workflow-chart')
        chart.wait_for()
        self.page.wait_for_function('Math.abs(document.querySelector("#deliverables").getBoundingClientRect().top) < 2')
        cards = self.page.locator('#workflow-cards')
        self.assertTrue(cards.is_hidden())
        self.assertEqual(chart.locator('.flow-skill').count(), len(RESULT_FIELDS))
        for link in cards.locator('a').all():
            href = link.get_attribute('href')
            self.assertEqual(chart.locator(f'a[href="{href}"]').count(), 1, href)
        for link in chart.locator('a[href*="SKILL.md"]').all():
            path = parse_qs(urlsplit(link.get_attribute('href')).query)['doc'][0]
            self.assertIn(path, self.inventory['documents'])
        for width in [1600, 900, 768, 390, 320, 1280]:
            with self.subTest(width=width):
                self.page.set_viewport_size({'width': width, 'height': 900})
                self.assertTrue(self.page.evaluate('document.documentElement.scrollWidth <= innerWidth'))
                toolbar = self.page.locator('#project #deliverables')
                self.assertTrue(toolbar.get_by_role('group', name='Deliverables view').is_visible())
                self.assertEqual(toolbar.get_by_role('link').all_text_contents(), ['PDF', 'LaTeX'])
                self.assertLessEqual(toolbar.bounding_box()['y'] + toolbar.bounding_box()['height'],
                                     chart.bounding_box()['y'])
                self.assertEqual(chart.locator('.flow-lines').is_visible(), width >= 900)
                boxes = chart.locator('[data-node], [data-review]').evaluate_all(
                    'els => els.map(el => el.getBoundingClientRect().toJSON())')
                for i, a in enumerate(boxes):
                    for b in boxes[i+1:]:
                        self.assertTrue(a['bottom'] <= b['top'] or b['bottom'] <= a['top'] or
                                        a['right'] <= b['left'] or b['right'] <= a['left'], (a, b))
        self.page.get_by_role('button', name='Cards', exact=True).click()
        self.assertTrue(cards.is_visible())
        self.page.get_by_role('button', name='Flowchart', exact=True).click()
        self.assertTrue(chart.is_visible())
        chart.locator('[data-node="executions"] .flow-skill').click()
        self.page.locator('.prose h1').wait_for()
        self.assertEqual(parse_qs(urlsplit(self.page.url).query)['doc'], ['skills/execute-author-analysis/SKILL.md'])
        self.page.go_back()
        chart.locator('[data-node="executions"] .flow-count').click()
        total = sum(bool(row.get('execution_path')) for row in self.rows)
        self.page.get_by_role('heading', name=f'{total} catalog records', exact=True).wait_for()
        self.assertEqual(self.page.locator('#filter-workflow').input_value(), 'executions')
        chart.get_by_role('link', name='Review method').click()
        self.page.locator('#review-the-published-numbers').wait_for()
        self.page.go_back()
        chart.get_by_role('link', name='Link reported results skill').click()
        self.page.locator('.prose h1').wait_for()
        self.assertEqual(self.page.locator('.doc-menu [aria-current]').inner_text(), 'Link reported results')

    def test_homepage_links_and_responsive_alignment(self):
        self.page.goto(self.base)
        papers = self.page.locator('#papers')
        papers.get_by_role('heading', name=f'{len(self.rows)} catalog records', exact=True).wait_for()
        self.assertEqual(self.page.locator('#top > section').evaluate_all('(items) => items.map(el => el.id)'),
                         ['project', 'papers'])
        self.assertEqual(self.page.get_by_role('heading', level=1).count(), 1)
        self.assertTrue(self.page.get_by_role('heading', level=1, name='Accounting Paper Replications',
                                              exact=True).is_visible())
        self.assertEqual(self.page.locator('.hero h1').count(), 0)
        project = self.page.get_by_role('region', name='Project overview and deliverables')
        self.assertEqual(project.locator('h2').count(), 1)
        self.assertTrue(project.locator('.cohort-details summary').is_visible())
        self.assertTrue(project.locator('#workflow-chart').is_visible())
        self.assertEqual(project.locator('#workflow-cards').count(), 1)
        nav = self.page.get_by_role('navigation', name='Main navigation')
        self.assertEqual(nav.locator('a[href^="#"]').all_text_contents(), ['Project', 'Papers'])
        self.assertEqual(self.page.evaluate('scrollY'), 0)
        summary = self.page.get_by_role('group', name='Project at a glance')
        progress = json.loads((ROOT/'site/progress.json').read_bytes())
        self.page.locator('#project-run-summary strong').wait_for()
        counts, _ = flowchart_source()
        self.assertEqual(summary.locator('strong').all_text_contents(),
                         [str(len(self.rows)), str(progress['project']['executed_papers']), str(counts['Extended'])])
        extensions = summary.locator('#project-extension-summary')
        self.assertIn('replications using extended samples', extensions.inner_text())
        self.assertIn(f"{counts['Full']} full extensions and {counts['Partial']} partial extensions", extensions.inner_text())
        self.assertIn('Each paper counts once when at least one required analysis succeeds', summary.inner_text())
        for workflow, field in [('reproductions', 'reproduction_path'), ('executions', 'execution_path'),
                                ('preparations', 'preparation_path')]:
            total = sum(bool(row.get(field)) for row in self.rows)
            label = project.locator(f'[data-workflow-count="{workflow}"]')
            self.assertEqual(label.text_content(), f'{total:,}')
        overlap = sum('top_100_cited' in row['cohorts'] and bool(row['jar_packages']) for row in self.rows)
        self.assertIn(f"{progress['cited']['total']} top-cited papers + {progress['jar']['total']} JAR papers "
                      f"− {overlap} overlaps", summary.inner_text())
        for width in [1600, 768, 390, 320]:
            self.page.set_viewport_size({'width': width, 'height': 900})
            stats = summary.bounding_box()
            self.assertAlmostEqual(stats['x']*2 + stats['width'], width, delta=1)
            boxes = [box.bounding_box() for box in summary.locator('.stat').all()]
            self.assertEqual(len({box['y'] for box in boxes}), 1 if width >= 768 else 3)
            self.assertTrue(all(stats['x'] <= b['x'] and b['x'] + b['width'] <= stats['x'] + stats['width']
                                for b in boxes))
        self.page.get_by_role('button', name='Cards', exact=True).click()
        cards = self.page.locator('#workflow-cards article')
        self.assertTrue(cards.first.is_visible())
        self.assertFalse(self.page.locator('#workflow-chart').is_visible())
        for i, workflow, skill in [(3, 'reproductions', 'reproduce-accounting-models'),
                                   (4, 'feasibility_execution', 'check-execution-feasibility')]:
            self.assertEqual(cards.nth(i).locator('.number').inner_text(), f'{i+1:02}')
            self.assertEqual(cards.nth(i).locator('a').first.get_attribute('href'), 'index.html?workflow='+workflow+'#papers')
            self.assertIn(skill, cards.nth(i).locator('a').last.get_attribute('href'))
        self.assertEqual(self.page.locator('a[href*="github.com"]').all_text_contents(), ['GitHub ↗', 'Source repository'])
        self.page.get_by_role('link', name='Browse the paper catalog').click()
        self.page.wait_for_url(self.base+'#papers')
        catalog_at_top = 'Math.abs(document.querySelector("#papers").getBoundingClientRect().top) < 2'
        self.page.wait_for_function(catalog_at_top)
        self.assertEqual(self.requests.count(self.base+'docs/papers.jsonl'), 1)
        self.assertTrue(self.page.evaluate('document.documentElement.scrollWidth <= innerWidth'))
        self.page.get_by_role('link', name='Next page →').click()
        self.page.get_by_text('Page 2 of', exact=False).wait_for()
        self.page.wait_for_function(catalog_at_top)
        self.assertFalse(any('/output/' in url or 'site/files.json' in url for url in self.requests))

    def test_project_and_flowchart_links_share_one_section(self):
        self.page.emulate_media(reduced_motion='reduce')
        self.visit(doc='README.md')
        self.page.locator('.prose h1').wait_for()
        self.assertEqual(self.page.locator('h1').count(), 1)
        self.assertTrue(self.page.get_by_role('link', name='Accounting Paper Replications home').is_visible())
        nav = self.page.get_by_role('navigation', name='Main navigation')
        nav.get_by_role('link', name='Project', exact=True).click()
        self.page.wait_for_url(self.base+'index.html#project')
        self.page.locator('#workflow-chart').wait_for()
        self.page.wait_for_function('Math.abs(document.querySelector("#project").getBoundingClientRect().top) < 2')
        self.page.get_by_role('link', name='Explore project outputs').click()
        self.page.wait_for_url(self.base+'index.html#deliverables')
        self.page.wait_for_function('Math.abs(document.querySelector("#deliverables").getBoundingClientRect().top) < 2')
        self.assertLess(self.page.locator('#project-title').bounding_box()['y'], 0)
        self.assertTrue(self.page.locator('#project #workflow-chart').is_visible())

    def test_project_headline_uses_snapshot_independently_of_cohort_counts(self):
        progress = json.loads((ROOT/'site/progress.json').read_bytes())
        progress['project'] = {'attempted_papers': 71, 'executed_papers': 58}
        self.page.route(self.base+'site/progress.json', lambda route: route.fulfill(json=progress))
        self.page.goto(self.base)
        card = self.page.locator('#project-run-summary')
        card.get_by_text('58', exact=True).wait_for()
        self.assertEqual(card.locator('.stat-heading').text_content(), '58 successful executions')
        self.assertFalse(self.page.locator('.cohort-details').evaluate('el => el.open'))
        self.assertFalse(any('feasibility_classification.schema.json' in url for url in self.requests))
        self.assertEqual(self.requests.count(self.base+'site/progress.json'), 1)

    def test_report_counts_are_independent_of_catalog_filters(self):
        self.visit(workflow='executions')
        executions = sum(bool(row.get('execution_path')) for row in self.rows)
        self.page.get_by_role('heading', name=f'{executions} catalog records', exact=True).wait_for()
        overall = sum(bool(row.get('reproduction_path')) for row in self.rows)
        self.assertEqual(self.page.locator('[data-workflow-count="reproductions"]').inner_text(), f'{overall:,}')

    def test_project_headline_fallback_when_counts_cannot_load(self):
        self.page.route(self.base+'site/progress.json', lambda route: route.fulfill(status=503, body=''))
        self.page.goto(self.base)
        self.page.locator('.cohort-details summary').click()
        self.page.get_by_text('The cohort counts could not be loaded.').wait_for()
        card = self.page.locator('#project-run-summary')
        self.assertTrue(card.get_by_role('link', name='View project totals (JSON)').is_visible())
        self.assertEqual(card.locator('strong').count(), 0)

    def test_homepage_deep_links_open_filters_packages_and_guide_sections(self):
        row = next(r for r in self.rows if r['feasibility_execution_path'])
        package = urlencode({'paper': row['paper_id'], 'view': 'feasibility_execution', 'file': 'patch_proposal.md'})
        for suffix, selector in [
                ('#papers', '#papers .catalog-table'),
                ('?workflow=models&page=2#papers', '#papers .catalog-table'),
                ('?' + package, '.reading .prose'),
                ('?doc=README.md#build-a-local-resource-catalog', '#build-a-local-resource-catalog')]:
            with self.subTest(link=suffix):
                url = self.base+'index.html'+suffix
                self.page.goto(url)
                self.page.locator(selector).wait_for()
                self.assertEqual(self.page.url, url)
        self.assertFalse(self.page.locator('#project').is_visible())
        self.page.get_by_role('navigation', name='Main navigation').get_by_role('link', name='Papers').click()
        self.page.wait_for_url(self.base+'index.html#papers')
        self.page.locator('#papers .catalog-table').wait_for()
        self.assertTrue(self.page.locator('#project').is_visible())

    def test_footer_license_matches_published_file(self):
        self.page.goto(self.base)
        footer = self.page.locator('footer')
        self.assertIn('© 2026 Luther Bu', footer.inner_text())
        footer.get_by_role('link', name='MIT License', exact=True).click()
        self.page.get_by_role('heading', name='MIT License', exact=True).wait_for()
        license_text = (ROOT/'LICENSE').read_text()
        self.assertEqual(self.page.locator('.reading .prose').inner_text().split(), license_text.split())
        self.assertEqual(self.page.get_by_role('link', name='Download file').get_attribute('href'), 'LICENSE')
        self.assertTrue(footer.get_by_role('link', name='MIT License').is_visible())

    def test_catalog_downloads_without_javascript(self):
        context = self.browser.new_context(java_script_enabled=False)
        self.addCleanup(context.close)
        page = context.new_page()
        page.goto(self.base+'index.html#papers')
        self.assertTrue(page.locator('#workflow-cards').is_visible())
        for ext in ['pdf', 'tex']:
            path = 'flowchart.' + ext
            self.assertTrue(page.locator(f'#deliverables a[href="{path}"][download]').is_visible())
            self.assertEqual(page.request.get(self.base+path).body(), (ROOT/path).read_bytes())
        catalog = page.locator('#papers')
        self.assertIn('Enable JavaScript', catalog.inner_text())
        for label in ['CSV', 'JSONL']:
            self.assertEqual(catalog.get_by_role('link', name=label).get_attribute('href'), 'docs/papers.'+label.lower())
        self.assertEqual(page.locator('footer [rel=license]').get_attribute('href'), 'LICENSE')
        page.locator('.cohort-details summary').press('Enter')
        self.assertTrue(page.locator('#project a[href="site/progress.json"]').is_visible())
        summary = page.locator('#project-run-summary')
        self.assertEqual(summary.get_by_role('link', name='View project totals (JSON)').get_attribute('href'),
                         'site/progress.json')

    def test_cohort_tables_open_on_demand_without_progress_bars(self):
        self.page.goto(self.base)
        self.page.locator('#project-run-summary strong').wait_for()
        details = self.page.locator('.cohort-details')
        self.assertTrue(details.locator('#cohort-tables').is_hidden())
        details.locator('summary').click()
        details.locator('.cohort-table').first.wait_for()
        self.assertEqual(details.locator('.cohort-table').count(), 2)
        self.assertEqual(self.page.locator('.cohort-track, .progress-key, .cohort-swatch, [role="progressbar"]').count(), 0)
        progress = json.loads((ROOT/'site/progress.json').read_bytes())
        updated = self.page.locator('time#progress-updated')
        self.assertTrue(updated.is_visible())
        self.assertEqual(updated.get_attribute('datetime'), progress['updated_at'])
        self.assertTrue(updated.inner_text().strip())
        self.assertEqual(self.requests.count(self.base+'site/progress.json'), 1)
        for cohort in ('cited', 'jar'):
            data = progress[cohort]
            summary = details.locator(f'figure[data-cohort="{cohort}"]')
            with self.subTest(cohort=cohort):
                self.assertTrue(summary.locator('figcaption').is_visible())
                if cohort == 'jar':
                    self.assertIn('author code or newly written code with data from the paper’s supplements',
                                  summary.locator('.cohort-note').inner_text())
                rows = summary.locator('.cohort-table tbody tr[data-category]')
                rows.first.wait_for(state='attached')
                entries = rows.evaluate_all("""items => items.map(el => [el.dataset.category,
                    ...Array.from(el.querySelectorAll('td'), cell => Number(cell.innerText.replaceAll(',', '')))])""")
                expected = {category: [counts['executed'], counts['unexecuted']]
                            for category, counts in data['classes'].items()
                            if category != 'unclassified' or sum(counts.values())}
                self.assertEqual({category: counts for category, *counts in entries}, expected)
                self.assertEqual(rows.locator('th small').count(), int('unclassified' in expected))
                for width in (1600, 390, 320):
                    self.page.set_viewport_size({'width': width, 'height': 900})
                    box = summary.locator('table').bounding_box()
                    self.assertGreaterEqual(box['x'], 0)
                    self.assertLessEqual(box['x'] + box['width'], width)
        details.locator('summary').click()
        details.locator('summary').click()
        self.assertEqual(sum('feasibility_classification.schema.json' in url for url in self.requests), 1)

    def test_filter_merged_package_by_doi_and_restore_search(self):
        doi = '10.1111/1475-679x.12208'
        row = next(row for row in self.rows if (row.get('doi') or '').casefold() == doi)
        self.visit()
        search = self.page.get_by_role('searchbox')
        search.fill(doi)
        self.page.get_by_role('heading', name='1 catalog record', exact=True).wait_for()
        self.page.get_by_label('Journal', exact=True).select_option(row['journal'])
        self.assertEqual(len(row['jar_packages']), 1)
        workflow = 'feasibility_execution' if row['feasibility_execution_path'] else 'samples'
        self.page.get_by_label('Workflow', exact=True).select_option(workflow)
        saved = self.page.url
        self.page.locator('.paper-title').first.click()
        self.page.get_by_role('heading', name='Paper overview').wait_for()
        self.assertEqual(parse_qs(urlsplit(self.page.url).query)['paper'], [row['paper_id']])
        self.assertEqual(self.page.get_by_role('link', name='Next paper →').count(), 0)
        self.page.go_back()
        self.assertEqual(self.page.url, saved)
        self.assertEqual(search.input_value(), doi)
        self.page.go_forward()
        self.page.get_by_role('heading', name='Paper overview').wait_for()

    def test_nonarchival_screen_without_sample_fields(self):
        row = next(r for r in self.rows if r.get('sample_path'))
        self.page.route(self.base + row['sample_path'], lambda route: route.fulfill(json={'uses_archival_data': False}))
        self.visit(paper=row['paper_id'], view='samples')
        self.page.get_by_text('This paper has no eligible archival study.', exact=False).wait_for()
        self.page.get_by_text('Full JSON', exact=True).click()
        self.page.get_by_text('uses_archival_data', exact=False).first.wait_for()

    def test_empty_model_distinguishes_checked_zero_from_unavailable(self):
        rows = [r for r in self.rows if r.get('model_path')]
        for row, (status, message) in zip(rows, [
                ('no_baseline_regression', 'N/A · No baseline regression.'),
                ('text_unavailable', 'Model extraction needs review.')]):
            self.page.route(self.base + row['model_path'], lambda route: route.fulfill(json={
                'paper_id': row['paper_id'], 'status': status, 'results_status': status, 'models': []}))
            self.visit(paper=row['paper_id'], view='models')
            self.page.get_by_text(message, exact=False).first.wait_for()
        self.assertGreaterEqual(len(rows), 2)

    def test_seven_workflow_summaries_and_full_json(self):
        flows = [('samples', 'sample_path'), ('models', 'model_path'),
                 ('feasibility_reproduction', 'feasibility_reproduction_path'), ('reproductions', 'reproduction_path'),
                 ('feasibility_execution', 'feasibility_execution_path'), ('executions', 'execution_path'),
                 ('replications', 'replication_path')]
        for view, field in flows:
            with self.subTest(workflow=view):
                self.visit(workflow=view)
                n = sum(bool(row[field]) for row in self.rows)
                self.page.get_by_role('heading', name=f'{n} catalog records', exact=True).wait_for()
                row = next(row for row in self.rows if row[field])
                self.page.locator('.output-links').first.locator('a[href*="view='+view+'"]').click()
                full = self.page.get_by_text('Full JSON', exact=True)
                full.click()
                self.page.locator('.json-leaf strong').first.wait_for()
                self.assertIn(self.base+row[field], self.requests)
                if view == 'models':
                    self.page.get_by_role('heading', name='Reported estimates').first.wait_for()
                    self.visit(paper=row['paper_id'], view='models')
                    self.page.get_by_role('link', name='Next paper →').click()
                    self.page.get_by_role('heading', name='Models & reported results', exact=True).wait_for()
                    next_id = [r['paper_id'] for r in self.rows if r[field]][1]
                    self.assertEqual(parse_qs(urlsplit(self.page.url).query)['paper'], [next_id])
                if view == 'reproductions':
                    self.page.get_by_role('link', name='accepted.json', exact=True).click()
                    self.page.get_by_text('JSON contents', exact=True).wait_for()

    def test_feasibility_reviews_preserve_original_reports(self):
        overrides = json.loads((ROOT/'site/progress_overrides.json').read_bytes())
        schema = ROOT/'skills/check-replication-feasibility/references/feasibility_classification.schema.json'
        labels = json.loads(schema.read_bytes())['x_class_labels']
        for view, cohort in [('feasibility_execution', 'jar'), ('feasibility_reproduction', 'cited')]:
            with self.subTest(view=view):
                reviews = [p for p in self.inventory['reviews'] if p.startswith(f'output/{view}/')]
                if not reviews:
                    continue
                path = next((p for p in reviews if 'jar-9f26710aafff' in p), reviews[0])
                review = json.loads((ROOT/path).read_bytes())
                self.visit(paper=review['paper_id'], view=view)
                panel = self.page.locator('.baseline-review')
                panel.get_by_text('Original assessment', exact=True).wait_for()
                groups = overrides[cohort]['ids_by_verdict']
                verdict = next((k for k, ids in groups.items() if Path(path).stem in ids), None)
                if verdict in labels:
                    self.assertEqual(panel.locator('.facts dd').first.inner_text(), labels[verdict])
                panel.get_by_text('Sources and coverage', exact=True).click()
                self.assertIn(review['coverage_check'], panel.inner_text())
                self.assertEqual(panel.get_by_role('link', name='Download review (JSON)').get_attribute('href'), path)
                self.page.get_by_text('Full JSON', exact=True).wait_for()
                self.assertIn(self.base + review['evidence']['assessment'], self.requests)

    def test_package_alias_nested_file_and_unknown_file(self):
        row = next(r for r in self.rows if r['paper_id'].startswith('W') and r['feasibility_execution_path'])
        self.visit(paper=row['paper_id'], view='feasibility_execution')
        self.page.get_by_role('link', name='patch_proposal.md', exact=True).click()
        self.page.locator('.reading .prose').wait_for()
        self.assertIn(self.base+row['feasibility_execution_path'].replace('assessment.json', 'patch_proposal.md'), self.requests)
        row = next(r for r in self.rows if r['execution_path'] and any(' ' in f and f.endswith('.do')
                   for f in self.inventory['packages'][r['execution_path'].rsplit('/', 1)[0]]))
        base = row['execution_path'].rsplit('/', 1)[0]
        file = next(f for f in self.inventory['packages'][base] if ' ' in f and f.endswith('.do'))
        self.visit(paper=row['paper_id'], view='executions', file=file)
        self.page.locator('pre.code').wait_for()
        self.assertEqual(self.page.locator('.file-tree [aria-current]').inner_text(), Path(file).name)
        self.page.set_viewport_size({'width': 390, 'height': 844})
        self.page.locator('.package-files:not([open])').wait_for()
        self.page.get_by_text('Package files', exact=True).click()
        self.page.locator('.file-tree [aria-current]').wait_for()
        self.visit(paper=row['paper_id'], view='executions', file='../../README.md')
        self.page.get_by_role('alert').wait_for()
        self.assertNotIn(self.base+'README.md', self.requests)

    def test_table_preview_download_and_year_filter(self):
        row = next(r for r in self.rows if r['reproduction_path'] and any(f.endswith('.csv')
                   for f in self.inventory['packages'][r['reproduction_path'].rsplit('/', 2)[0]]))
        base = row['reproduction_path'].rsplit('/', 2)[0]
        file = next(f for f in self.inventory['packages'][base] if f.endswith('.csv'))
        self.visit(workflow='reproductions')
        self.page.get_by_label('Year', exact=True).select_option(str(row['publication_year']))
        n = sum(bool(r['reproduction_path']) and r['publication_year'] == row['publication_year'] for r in self.rows)
        self.page.get_by_role('heading', name=f'{n} catalog record' + ('s' if n != 1 else ''), exact=True).wait_for()
        self.page.get_by_role('searchbox').fill('missing-paper-example-000')
        self.page.get_by_text('No catalog records match these filters.').wait_for()
        self.page.get_by_role('link', name='Clear filters').click()
        self.page.get_by_role('heading', name=f'{len(self.rows)} catalog records', exact=True).wait_for()
        self.visit(paper=row['paper_id'], view='reproductions', file=file)
        self.page.locator('.reading .data-table').wait_for()
        with (ROOT/base/file).open(encoding='utf-8-sig', newline='') as f:
            header = next(f)
            if header.startswith('="'):
                header = re.sub(r'(^|,)=(?=")', r'\1', header)
            self.assertEqual(self.page.locator('.reading th').all_text_contents(), next(csv.reader([header])))
        with self.page.expect_download() as event:
            self.page.get_by_role('link', name='Download file', exact=True).click()
        self.assertEqual(event.value.suggested_filename, Path(file).name)
        self.assertEqual(event.value.path().read_bytes(), (ROOT/base/file).read_bytes())

    def test_stata_and_standard_table_cells(self):
        self.visit()
        cases = [
            ('esttab.csv', '\ufeff\r\n="Term",="(1)",="(2)"\r\n'
             '="Cost, ""net""",="-0.150***",=""\r\n="",="(0.002)",="=1+2"\r\n',
             [['Term', '(1)', '(2)'], ['Cost, "net"', '-0.150***', ''], ['', '(0.002)', '=1+2']]),
            ('standard.csv', 'Term,Estimate\n"A, B",=1+2\n"multi\nline","=""literal"""\n',
             [['Term', 'Estimate'], ['A, B', '=1+2'], ['multi\nline', '="literal"']]),
            ('standard.tsv', 'Term\tEstimate\n="literal"\t1.23\n',
             [['Term', 'Estimate'], ['="literal"', '1.23']]),
        ]
        for name, contents, expected in cases:
            with self.subTest(name=name):
                self.page.route(self.base+name, lambda route: route.fulfill(body=contents, content_type='text/plain'))
                actual = self.page.evaluate("""async name => {
                    const {previewFile} = await import('./site/files.js');
                    const preview = await previewFile(name);
                    return Array.from(preview.querySelectorAll('tr'),
                        row => Array.from(row.cells, cell => cell.textContent));
                }""", name)
                self.assertEqual(actual, expected)

    def test_documentation_headings_and_sources(self):
        self.visit(doc='README.md')
        self.page.get_by_role('link', name='Build a local resource catalog', exact=True).click()
        self.assertEqual(urlsplit(self.page.url).fragment, 'build-a-local-resource-catalog')
        self.page.get_by_role('link', name='bundled aliases').click()
        self.page.get_by_text('JSON contents', exact=True).wait_for()
        for skill in sorted(p for p in self.inventory['documents'] if p.endswith('/SKILL.md')):
            self.visit(doc=skill)
            self.page.locator('.prose h1').wait_for()
            self.assertEqual(self.page.locator('.doc-menu a[href^="#"]').count(),
                             self.page.locator('.prose h2, .prose h3').count(), skill)
        self.visit(doc='skills/check-execution-feasibility/SKILL.md')
        self.page.get_by_role('link', name='Catalog setup').click()
        self.page.locator('#build-a-local-resource-catalog').wait_for()
        self.assertEqual(urlsplit(self.page.url).fragment, 'build-a-local-resource-catalog')
        self.page.get_by_role('link', name='Browse papers on GitHub Pages').click()
        self.page.get_by_role('heading', name='Paper catalog', exact=True).wait_for()
