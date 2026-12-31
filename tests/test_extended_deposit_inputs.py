import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from scripts import extended_deposit_inputs as binding


REPO = Path(__file__).resolve().parents[1]
PAPERS = {
    'W3121551309': [
        'comp/d_na/funda.sas7bdat', 'crsp/a_ccm/ccmxpf_linktable.sas7bdat',
        'crsp/a_stock/dsenames.sas7bdat', 'crsp/a_stock/dsf.sas7bdat',
        'crsp/a_stock/dsi.sas7bdat', 'ff/factors_daily.sas7bdat',
        'ravenpack/common/rp_entity_mapping.sas7bdat',
        *[f'ravenpack/full_edition/rp_equities_{year}.sas7bdat' for year in range(2000, 2013)],
        'tfn/insiders/table1.sas7bdat',
    ],
    'jar-239fb7148174': [
        'comp/d_na/funda.sas7bdat', 'crsp/a_ccm/ccmxpf_linktable.sas7bdat',
        'crsp/a_stock/dsenames.sas7bdat',
    ],
    'jar-9fea545b7144': [
        'audit/audit_comp/feed02_auditor_changes.sas7bdat',
        'audit/audit_comp/feed03_audit_fees.sas7bdat',
        'audit/audit_comp/feed11_sox_404_internal_controls.sas7bdat',
        'audit/audit_comp/feed34_revised_audit_opinions.sas7bdat',
        'audit/audit_comp/feed39_financial_restatements.sas7bdat',
        'comp/d_na/funda.sas7bdat', 'comp/d_seghist/wrds_segmerged.sas7bdat',
    ],
    'jar-be296727cd0c': [
        'comp/d_global/currency/g_exrt_mth.sas7bdat', 'comp/d_na/funda.sas7bdat',
        'comp/d_na/secm.sas7bdat', 'comp/d_seghist/wrds_segmerged.sas7bdat',
        'crsp/a_ccm/ccmxpf_linktable.sas7bdat', 'crsp/a_stock/msf.sas7bdat',
        'ibes/det_epsus.sas7bdat', 'ibes/statsum_epsus.sas7bdat',
        'tfn/sdc_ma/wrds_ma_details.sas7bdat',
        'wrdsapps/linking/iclink/ibcrsphist.sas7bdat',
    ],
    'jar-cc4abdad77b1': [
        'comp/d_na/fundq.sas7bdat', 'comp/d_na/namesq.sas7bdat',
        'crsp/a_ccm/ccmxpf_linktable.sas7bdat', 'crsp/a_stock/dsf.sas7bdat',
        'crsp/a_stock/dsi.sas7bdat', 'crsp/a_stock/stocknames.sas7bdat',
        'ibes/actu_epsus.sas7bdat', 'ibes/statsum_epsus.sas7bdat',
        'ibes/statsumu_epsus.sas7bdat',
    ],
    'jar-edfaefd88238': [
        'comp/d_global/currency/g_exrt_dly.sas7bdat', 'comp/d_global/g_funda.sas7bdat',
        'comp/d_global/security/g_security.sas7bdat', 'comp/d_na/funda.sas7bdat',
        'comp/d_na/secm.sas7bdat', 'comp/d_na/security/sec_idhist.sas7bdat',
        'crsp/a_stock/dsenames.sas7bdat', 'crsp/a_stock_v2/stksecurityinfohist.sas7bdat',
        'tfn/s12/s12.sas7bdat', 'tfn/worldscope/wrds_ws_funda.sas7bdat',
        'tfn/worldscope/wrds_ws_stock.sas7bdat',
        'wrdsapps/linking/wsds2link/ds2ws_linktable.sas7bdat',
    ],
    'jar-f80564c90bf8': [
        'comp/d_na/funda.sas7bdat', 'comp/d_na/fundq.sas7bdat',
        'crsp/a_ccm/ccmxpf_linktable.sas7bdat', 'crsp/a_stock/dsf.sas7bdat',
        'crsp/a_stock/msenames.sas7bdat', 'crsp/a_stock/msf.sas7bdat',
        'frb/rates_daily.sas7bdat', 'riskmetrics/governance/gset.sas7bdat',
        'tfn/s34/s34.sas7bdat',
    ],
}


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


class ActualAcceptedBuildTests(unittest.TestCase):
    def test_parser_reads_only_named_accepted_builds(self):
        for paper_id, expected in PAPERS.items():
            with self.subTest(paper_id=paper_id):
                build = REPO / 'output/reproductions/packages' / paper_id / 'attempt_01/build.sas'
                self.assertTrue(build.is_file())
                self.assertEqual(binding._member_paths(build.read_text(encoding='utf-8')), sorted(expected))

    def test_frozen_predecessor_and_build_digests_match_named_outcomes(self):
        self.assertEqual(set(binding.PREDECESSOR_SHA256), set(PAPERS))
        for paper_id in sorted(PAPERS):
            with self.subTest(paper_id=paper_id):
                package = REPO / 'output/reproductions/packages' / paper_id / 'attempt_01'
                outcome = package / 'outcome.json'
                build = package / 'build.sas'
                self.assertEqual(digest(outcome), binding.PREDECESSOR_SHA256[paper_id])
                self.assertEqual(json.loads(outcome.read_text())['files']['build.sas'], digest(build))


class SyntheticBindingTests(unittest.TestCase):
    source = '''\
%let root=%sysget(ACCTREPL_SAS_ROOT);
libname comp "&root./comp/d_na" access=readonly;
libname rpfull "&root./ravenpack/full_edition" access=readonly;
libname out "data";
data out.sample;
  set comp.funda rpfull.rp_equities_2000 rpfull.rp_equities_2001
      rpfull.rp_equities_2002 rpfull.rp_equities_2003 rpfull.rp_equities_2004
      rpfull.rp_equities_2005 rpfull.rp_equities_2006 rpfull.rp_equities_2007
      rpfull.rp_equities_2008 rpfull.rp_equities_2009 rpfull.rp_equities_2010
      rpfull.rp_equities_2011 rpfull.rp_equities_2012;
run;
'''

    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix='extended-deposit-', dir='/tmp')
        base = Path(self.temporary.name)
        self.root = base / 'repo'
        self.root.mkdir()
        self.sas_root = base / 'sas'
        (self.sas_root / 'comp/d_na').mkdir(parents=True)
        self.member = self.sas_root / 'comp/d_na/funda.sas7bdat'
        self.member.write_bytes(b'synthetic SAS member')
        ravenpack = self.sas_root / 'ravenpack/full_edition'
        ravenpack.mkdir(parents=True)
        for year in range(2000, 2013):
            (ravenpack / f'rp_equities_{year}.sas7bdat').write_bytes(b'synthetic annual member')

        pid = 'W3121551309'
        pred_rel = f'output/reproductions/packages/{pid}/attempt_01/outcome.json'
        pred = self.root / pred_rel
        pred.parent.mkdir(parents=True)
        build = pred.parent / 'build.sas'
        build.write_text(self.source, encoding='utf-8')
        outcome = {'paper_id': pid, 'route': 'author_deposit', 'files': {'build.sas': digest(build)}}
        pred.write_text(json.dumps(outcome), encoding='utf-8')
        self.predecessor_hash = digest(pred)

        self.job = self.root / '.local/runs/extended_replications/years_5/paper' / pid
        work = self.job / 'work'
        work.mkdir(parents=True)
        (work / 'build.sas').write_text(self.source, encoding='utf-8')
        self.task = {
            'paper_id': pid, 'route': 'author_deposit', 'phase': 'paper', 'years': 5,
            'repository': str(self.root), 'sources': {'predecessor': pred_rel},
            'hashes': {'predecessor': digest(pred)},
            'base_code': {'work/build.sas': {'path': build.relative_to(self.root).as_posix(),
                                             'sha256': digest(build)}},
        }
        task_file = self.job / 'task.json'
        task_file.write_text(json.dumps(self.task), encoding='utf-8')
        (self.job / 'identity.json').write_text(json.dumps({'task_sha256': digest(task_file)}), encoding='utf-8')

    def tearDown(self):
        self.temporary.cleanup()

    def resolve(self, members=None):
        if members is None:
            members = ['comp/d_na/funda.sas7bdat',
                       *[f'ravenpack/full_edition/rp_equities_{year}.sas7bdat'
                         for year in range(2000, 2013)]]
        return binding._resolve_inputs(self.job, self.task, self.root, self.sas_root,
                                       members, {'W3121551309': self.predecessor_hash})

    def test_returns_only_exact_declared_regular_member(self):
        expected = [self.member, *[(self.sas_root / 'ravenpack/full_edition' / f'rp_equities_{year}.sas7bdat')
                                   for year in range(2000, 2013)]]
        self.assertEqual(self.resolve(), sorted(expected, key=lambda p: p.as_posix()))

    def test_adds_regular_associated_index(self):
        index = self.member.with_suffix('.sas7bndx')
        index.write_bytes(b'synthetic index')
        expected = [self.member, index,
                    *[(self.sas_root / 'ravenpack/full_edition' / f'rp_equities_{year}.sas7bdat')
                      for year in range(2000, 2013)]]
        self.assertEqual(self.resolve(), sorted(expected, key=lambda p: p.as_posix()))

    def test_rejects_undeclared_or_ambiguous_member_names(self):
        with self.assertRaisesRegex(ValueError, 'declared SAS members differ'):
            self.resolve(['comp/d_na/funda.sas7bdat', 'comp/d_na/other.sas7bdat'])
        with self.assertRaisesRegex(ValueError, 'duplicate or case-ambiguous'):
            self.resolve(['comp/d_na/funda.sas7bdat', 'COMP/d_na/funda.sas7bdat'])

    def test_rejects_changed_or_writable_library_directory(self):
        current = self.job / 'work/build.sas'
        current.write_text(self.source.replace('access=readonly', 'access=readwrite'), encoding='utf-8')
        with self.assertRaisesRegex(ValueError, 'LIBNAME statements differ'):
            self.resolve()

    def test_rejects_symlinked_sas_member(self):
        target = self.member.with_name('real.sas7bdat')
        self.member.unlink()
        target.write_bytes(b'synthetic SAS member')
        self.member.symlink_to(target)
        with self.assertRaisesRegex(ValueError, 'traverses a symlink'):
            self.resolve()

    def test_allows_only_consecutive_ravenpack_years_through_2017(self):
        current = self.job / 'work/build.sas'
        addition = '''\ndata work.later;
  set rpfull.rp_equities_2013 rpfull.rp_equities_2014;
run;
'''
        current.write_text(self.source + addition, encoding='utf-8')
        extra = [f'ravenpack/full_edition/rp_equities_{year}.sas7bdat' for year in (2013, 2014)]
        for year in (2013, 2014):
            (self.sas_root / 'ravenpack/full_edition' / f'rp_equities_{year}.sas7bdat').write_bytes(b'later member')
        selected = self.resolve(['comp/d_na/funda.sas7bdat',
                                 *[f'ravenpack/full_edition/rp_equities_{year}.sas7bdat' for year in range(2000, 2015)]])
        self.assertEqual(len(selected), 16)
        self.assertEqual(selected[-1], self.sas_root / extra[-1])

    def test_rejects_ravenpack_gaps_removals_other_series_and_years_after_2017(self):
        accepted = binding._member_paths(self.source)
        add = lambda year: f'ravenpack/full_edition/rp_equities_{year}.sas7bdat'
        with self.assertRaisesRegex(ValueError, 'gap-free 2013 prefix'):
            binding._check_member_extension('W3121551309', accepted, sorted([*accepted, add(2014)]))
        with self.assertRaisesRegex(ValueError, 'removed an accepted'):
            binding._check_member_extension('W3121551309', accepted, sorted([*accepted[1:], add(2013)]))
        with self.assertRaisesRegex(ValueError, 'gap-free 2013 prefix'):
            binding._check_member_extension('W3121551309', accepted, sorted([*accepted, add(2013), add(2015)]))
        with self.assertRaisesRegex(ValueError, 'unsupported SAS member'):
            binding._check_member_extension('W3121551309', accepted, sorted([*accepted, 'comp/d_na/secm.sas7bdat']))
        with self.assertRaisesRegex(ValueError, 'gap-free 2013 prefix'):
            binding._check_member_extension('W3121551309', accepted, sorted([*accepted, add(2013), add(2018)]))
        with self.assertRaisesRegex(ValueError, 'differ from the accepted'):
            binding._check_member_extension('jar-239fb7148174', accepted, sorted([*accepted, add(2013)]))

    def test_ravenpack_continuation_requires_every_named_file(self):
        current = self.job / 'work/build.sas'
        current.write_text(self.source + '\ndata later; set rpfull.rp_equities_2013; run;\n', encoding='utf-8')
        members = ['comp/d_na/funda.sas7bdat',
                   *[f'ravenpack/full_edition/rp_equities_{year}.sas7bdat' for year in range(2000, 2014)]]
        with self.assertRaisesRegex(ValueError, 'exact SAS member is missing or not regular'):
            self.resolve(members)

    def test_rejects_modified_accepted_build_pin(self):
        self.task['base_code']['work/build.sas']['sha256'] = '0' * 64
        (self.job / 'task.json').write_text(json.dumps(self.task), encoding='utf-8')
        task_file = self.job / 'task.json'
        (self.job / 'identity.json').write_text(json.dumps({'task_sha256': digest(task_file)}), encoding='utf-8')
        with self.assertRaisesRegex(ValueError, 'does not pin the accepted SAS build'):
            self.resolve()

    def test_dynamic_macro_dataset_inputs_are_resolved_or_rejected(self):
        good = '''\
%let root=%sysget(ACCTREPL_SAS_ROOT);
libname comp "&root./comp/d_na" access=readonly;
%macro check(ds); proc sql; select * from &ds; quit; %mend;
%check(work.sample)
'''
        self.assertEqual(binding._member_paths(good), [])
        bad = good.replace('%check(work.sample)', '%check(&external)')
        with self.assertRaisesRegex(ValueError, 'cannot resolve dynamic SAS dataset argument'):
            binding._member_paths(bad)


if __name__ == '__main__':
    unittest.main()
