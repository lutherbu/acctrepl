import copy
import hashlib
import json
from pathlib import Path
import tempfile
import unittest

from scripts.estimate_capture import plain_equations
from scripts.preparation_release_files import construction_sources, reviewed_reproduction, validate_public_file


PID = 'W104'
PREFIX = f'output/reproductions/packages/{PID}'
BASE = PREFIX + '/attempt_01'
PREPARATION = f'output/preparations/records/{PID}.json'


def encoded(value):
    return json.dumps(value, ensure_ascii=False).encode()


class PublicationFileChecks(unittest.TestCase):
    def test_only_whole_relative_helper_paths_count_as_references(self):
        member = 'scripts/Tag.java'
        declared = {'construction_sources': [member]}
        for name in (member, './' + member):
            self.assertEqual(construction_sources(declared, f'filename src "{name}";'), [member])
        for name in ('../' + member, '/tmp/' + member, 'other/' + member, member + '.bak',
                     member + '-old', member + '/nested', 'other-' + member):
            with self.subTest(name=name), self.assertRaisesRegex(ValueError, 'script references'):
                construction_sources(declared, f'filename src "{name}";')

    def check(self, name, body):
        validate_public_file(name, body, paper_id=PID)

    def test_pdf_stamps_are_rejected_in_notes_and_multiline_notebooks(self):
        stamp = ['This content downloaded from\n', '192.0.2.1 on Thu, 1 Dec 2022 14:25:00 UTC']
        with self.assertRaisesRegex(ValueError, 'PDF download address'):
            self.check(BASE + '/design.md', ''.join(stamp).encode())
        for source in (stamp, ''.join(stamp)):
            notebook = {'cells': [{'cell_type': 'markdown', 'source': source}]}
            with self.subTest(source=source), self.assertRaisesRegex(ValueError, 'PDF download address'):
                self.check(BASE + '/stata.ipynb', encoded(notebook))
        clean = {'cells': [{'cell_type': 'markdown', 'source': [
            'Data downloaded from\n', 'EDGAR. [PDF download details removed]']}]}
        self.check(BASE + '/stata.ipynb', encoded(clean))

    def test_public_metadata_and_clean_urls(self):
        self.check(PREPARATION, encoded({'paper_id': PID, 'notes': [
            'These are publicly available (https://www.sec.gov/edgar/search?year=2000).'],
            'coverage': {'rows': 450, 'columns': ['gvkey', 'year']}}))
        self.check(BASE + '/build.sas', b"libname crsp '%sysget(ACCTREPL_SAS_ROOT)';")
        self.check(BASE + '/tables/table1.csv',
                   b'="",="(1)"\n="",="b/p"\n="Variable, first",="-0.25***"\n')
        estimates = 'format\t1\tcoefficient\nfit\ttables/table1\tm1\t1\nb\t/var(e.y)\t_cons\t1.5\t.2\t7.5\t0\n'
        with self.assertRaisesRegex(ValueError, 'host filesystem path'):
            self.check(BASE + '/estimates/cell-1.tsv', estimates.encode())
        self.check(BASE + '/estimates/cell-1.tsv', plain_equations(estimates).encode())
        self.check(BASE + '/tables/test_effects.csv', b'Effect,df_numerator,F,p\nTreatment,1,10,.005\n')

    def test_sas_select_with_aggregate_is_code(self):
        query = (b"proc sql;\n create table work.flags as\n"
                 b" SELECT gvkey, cik, form, accession,\n"
                 b" max(item='7') as has7,max(item='7A') as has7a,\n"
                 b" sum(words) as n from items group by gvkey,cik,form,accession;\nquit;")
        self.check(BASE + '/build.sas', query)
        def notebook(kind, source):
            return encoded({'cells': [{'cell_type': kind, 'source': source, 'outputs': []}]})

        for source in (query.decode(), query.decode().splitlines(keepends=True)):
            self.check(BASE + '/sas.ipynb', notebook('code', source))
            with self.assertRaisesRegex(ValueError, 'identifier table'):
                self.check(BASE + '/sas.ipynb', notebook('markdown', source))
            with self.assertRaisesRegex(ValueError, 'identifier table'):
                self.check(BASE + '/stata.ipynb', notebook('code', source))
        for raw in (query + b'\n/*\ngvkey,cik,year\n123,456,2005\n*/',
                    query.replace(b"max(item='7') as has7,max(item='7A') as has7a,", b'123,456,2005'),
                    b"gvkey,cik,year\nmax(item='7') as has7,456,2005"):
            with self.assertRaisesRegex(ValueError, 'identifier table'):
                self.check(BASE + '/build.sas', raw)
            for source in (raw.decode(), raw.decode().splitlines(keepends=True)):
                with self.assertRaisesRegex(ValueError, 'identifier table'):
                    self.check(BASE + '/sas.ipynb', notebook('code', source))
        with self.assertRaisesRegex(ValueError, 'identifier table'):
            self.check(BASE + '/design.md', query)

    def test_sas_grouped_key_check_requires_matching_fields_and_no_rows(self):
        query = (b"proc sql;\n select count(*) as ambiguous_keys from\n"
                 b" (select permno,permco,date,monthid from work.link0\n"
                 b" group by PERMNO, permco, date, monthid having count(distinct gvkey)>1);\nquit;")
        self.check(BASE + '/build.sas', query)
        def notebook(source):
            return encoded({'cells': [{'cell_type': 'code', 'source': source, 'outputs': []}]})
        for source in (query.decode(), query.decode().splitlines(True)):
            self.check(BASE + '/sas.ipynb', notebook(source))
        with self.assertRaisesRegex(ValueError, 'identifier table'):
            self.check(BASE + '/sas.ipynb', notebook(['gvkey,year', '123,2005']))
        for raw in (query + b'\n/*\npermno,permco,date\n123,456,2005\n*/',
                    query.replace(b'group by PERMNO, permco, date, monthid', b'123,456,2005'),
                    query.replace(b'date, monthid having', b'date, year having'),
                    query.replace(b'select count(*)', b'select gvkey')):
            with self.assertRaisesRegex(ValueError, 'identifier table'):
                self.check(BASE + '/build.sas', raw)
        with self.assertRaisesRegex(ValueError, 'identifier table'):
            self.check(BASE + '/review.md', query)

    def test_formatted_metadata_and_identifier_tables(self):
        metadata = {'paper_id': PID, 'identifiers': ['CIK', 'Form 10-K accession number'],
                    'evidence': ['Requested CIK, GVKEY, and filing date.',
                                 'Coverage checked for 24 quarters, 1996 through 2001.']}
        for indent in (None, 2, 4):
            self.check(PREPARATION, json.dumps(metadata, indent=indent).encode())
            for rows in ('gvkey,year\n10002,1993', ['gvkey,year', '10002,1993'],
                         [['gvkey', 'year'], ['10002', 1993]]):
                with self.subTest(indent=indent, rows=rows), self.assertRaisesRegex(ValueError, 'identifier table'):
                    self.check(PREPARATION, json.dumps({'paper_id': PID, 'detail': rows}, indent=indent).encode())

    def test_only_exact_public_paths(self):
        for name in ('output/preparations/map.json', PREPARATION.replace(PID, 'W11'),
                     PREFIX + '/../../stashed/data.json', BASE + '/work/source.json',
                     BASE + '/data.dta', BASE + '/tables/.hidden.csv', BASE + '/runtime/x.log',
                     BASE + '/tables/data.json', BASE + '/estimates/data.csv', BASE + '/estimates/../data.tsv', BASE + '/tables/../work_item.json', BASE + '//build.sas',
                     'campaign/queue.json', 'candidate_search/preparations/transfers/raw.csv', BASE + '/foo.json',
                     'output/preparations/records/.local/W104.json'):
            with self.subTest(name=name), self.assertRaises(ValueError):
                self.check(name, b'{}')
        with self.assertRaises(ValueError):
            self.check(PREPARATION, encoded({'paper_id':'W5'}))

    def test_secrets_paths_and_row_data(self):
        for payload in (
            {'url': 'https://example.org/file?X-Amz-Signature=012345'},
            {'url': 'https://example.org/#access_token=TEST'},
            {'url': 'https://user:pass@example.org/api'},
            {'url': 'http://127.0.0.1:5432/source'},
            {'message': 'Authorization: Bearer abcdef1234567890'},
            {'password': 'example-password'},
            {'note': 'copied from /storage/sas/restricted'}, {'note': 'password=sensitive'},
            {'path': r'C:\private\operator\data'},
            {'payload': 'data:application/zip;base64,abcd'},
            {'rows': [[1, 2]]}, {'response': 'permno,year,return\n104,2000,.013'},
            {'observations': [{'gvkey': 10204, 'value': 3}]},
        ):
            with self.subTest(payload=payload), self.assertRaises(ValueError):
                self.check(PREPARATION, encoded({'paper_id':PID, **payload}))
        with self.assertRaises(ValueError):
            self.check(PREPARATION, b'{"paper_id":"W104","x":[[2,3]],"x":{}}')

    def test_active_payloads_and_disguised_exports(self):
        cases = [
            ('tables/result.csv', b'identifier,count\n=HYPERLINK(1),42\n'),
            ('tables/result.csv', b'GVKEY,year,estimate\n10002,1993,.52'),
            ('tables/result.csv', b'x,y\n1,2\n5,6'),
            ('tables/result.md', b'|participant_id|year|\n|--|--|\n|1|2001|'),
            ('tables/result.rtf', rb'{\rtf1{\object\objdata abc}}'),
            ('tables/result.tex', rb'\input{secret}'),
            ('tables/result.md', b'<script>alert(1)</script>'),
            ('stata.ipynb', encoded({'cells':[{'outputs':[{'text':['rows']}]}]})),
            ('stata.ipynb', encoded({'cells':[{'source':'', 'attachments':{'x':'abc'}}]})),
            ('build.sas', b'data leaks;input id v;datalines;\n1 345\n2 456\n;'),
            ('stata_run.do', b'input gvkey value\n1234 5.4\nend'),
        ]
        for name, data in cases:
            with self.subTest(name=name), self.assertRaises(ValueError):
                self.check(BASE + '/' + name, data)


class PublicationManifestChecks(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        self.files = {}
        self.review = {'status': 'accepted', 'reviewer': 'second', 'files': self.files}
        self.snapshot = self.write(BASE + '/preparation.json', encoded({'paper_id': PID}))
        self.write(BASE + '/work_item.json', encoded({
            'paper_id': PID, 'agent': 'first', 'preparation_sha256': self.snapshot}))
        self.write(BASE + '/submission.json', b'{}')
        self.write(BASE + '/stata.ipynb', encoded({'cells': [{'cell_type':'code', 'source':'reg y x', 'outputs':[]}]}))
        self.write(BASE + '/runtime/latest.json', encoded({'cells':{}}))
        self.set_outcome({'paper_id': PID, 'attempt':1, 'fits':[], 'files':{}})

    def write(self, name, raw):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(raw)
        self.files[name] = hashlib.sha256(raw).hexdigest()
        return self.files[name]

    def set_outcome(self, outcome):
        self.outcome = outcome
        self.accepted = {'attempt': 1, 'path': BASE,
                         'outcome_sha256': self.write(BASE + '/outcome.json', encoded(outcome))}
        self.write(PREFIX + '/accepted.json', encoded(self.accepted))

    def check(self, review=None):
        return reviewed_reproduction(self.root, PID, self.review if review is None else review)

    def test_only_reviewed_files_are_returned(self):
        local = self.root / BASE / 'data' / 'raw.dta'
        local.parent.mkdir(); local.write_bytes(b'private')
        self.assertEqual(self.check(), self.files)
        self.assertNotIn(local.relative_to(self.root).as_posix(), self.check())
        self.review.update(status='pending')
        with self.assertRaises(ValueError): self.check()

    def test_helper_needs_a_literal_reference_declaration_and_outcome_hash(self):
        name = 'scripts/Tag.java'
        h = self.write(BASE + '/' + name, b'class Tag {}\n')
        with self.assertRaises(ValueError):
            self.check()
        a = self.write(BASE + '/submission.json', encoded({'construction_sources': [name]}))
        with self.assertRaises(ValueError):
            self.check()
        s = self.write(BASE + '/build.sas', b'filename src "scripts/Tag.java";\n')
        with self.assertRaises(ValueError):
            self.check()
        self.set_outcome(dict(self.outcome, files={
            'build.sas': s, 'submission.json': a, name: h}))
        self.assertEqual(self.check(), self.files)
        self.files.pop(BASE + '/' + name)
        with self.assertRaises(ValueError):
            self.check()
        self.review.update(status='accepted', reviewer='first')
        with self.assertRaises(ValueError): self.check()

    def test_symlink_escape_and_hash_drift(self):
        expected = self.root / BASE / 'work_item.json'
        alternate = self.root / 'unexpected.json'
        expected.rename(alternate)
        expected.symlink_to(alternate)
        with self.assertRaises(ValueError): self.check()
        expected.unlink(); alternate.rename(expected)
        expected.write_bytes(b'{"paper_id":"other"}')
        with self.assertRaises(ValueError): self.check()

    def test_identity_and_acceptance_are_bound(self):
        self.write(PREFIX + '/accepted.json', encoded(dict(self.accepted, outcome_sha256='0'*64)))
        with self.assertRaises(ValueError): self.check()
        self.set_outcome(dict(self.outcome, paper_id='W1'))
        with self.assertRaises(ValueError): self.check()
        self.set_outcome(dict(self.outcome, paper_id=PID))
        self.write(PREFIX + '/attempt_02/design.md', b'other attempt')
        with self.assertRaises(ValueError): self.check()

    def test_completeness_and_sibling_paper(self):
        review = copy.deepcopy(self.review)
        del review['files'][BASE + '/runtime/latest.json']
        with self.assertRaises(ValueError): self.check(review)
        review = copy.deepcopy(self.review)
        review['files'][PREPARATION] = '0' * 64
        with self.assertRaises(ValueError): self.check(review)
        self.set_outcome(dict(self.outcome, files={'build.sas':'0'*64}))
        with self.assertRaises(ValueError): self.check()

    def test_fully_blocked_fit_needs_no_unused_stata_notebook(self):
        del self.files[BASE + '/stata.ipynb']
        self.set_outcome(dict(self.outcome, executed_scopes=0, status='blocked',
                              fits=[{'execution_status':'blocked', 'blocked_reason':'Source no longer retained'}]))
        self.assertEqual(self.check(), self.files)

    def test_bound_data_and_figure_hold(self):
        self.write(BASE + '/preparation.json', encoded({'paper_id':PID, 'date':'new'}))
        with self.assertRaises(ValueError): self.check()
        self.write(BASE + '/preparation.json', encoded({'paper_id':PID}))
        self.write(BASE + '/runtime/latest.json', encoded({'cells':{'plot':{'outputs':{'figures/out.pdf':'a'*64}}}}))
        with self.assertRaisesRegex(ValueError, 'figure review'): self.check()

    def test_executed_fit_links_every_table_format_to_its_native_cell(self):
        tables = {}
        for suffix in ('.csv', '.md', '.tex', '.rtf'):
            name = 'tables/baseline' + suffix
            tables[name] = self.write(BASE + '/' + name, b'metric,estimate\nalpha,0.42\n')
        self.write(BASE + '/runtime/latest.json', encoded({'cells':{'reg':{'outputs':tables}}}))
        self.set_outcome(dict(self.outcome, fits=[{
            'execution_status':'executed', 'cell_id':'reg', 'table_basename':'tables/baseline'}]))
        self.assertEqual(self.check(), self.files)
        del self.files[BASE + '/tables/baseline.csv']
        with self.assertRaisesRegex(ValueError, 'table exports'): self.check()
