"""Review of extended-sample replications: evidence, code comparison, period split and verdicts."""
import json
from pathlib import Path

import pytest

from review import review, review_execution as E, review_extended as X

RULES = {'p': [.1], 'coef_tolerance': None}
CELL = '''regress y x if ok==1
quietly count if e(sample) & fyear <= 2008
local original = r(N)
quietly count if e(sample) & fyear > 2008
local added = r(N)
quietly summarize fyear if e(sample)
local last = r(max)
display "EXT_SAMPLE s1 `original' `added' `last'"
est store m1'''


def estimate(b=1., se=.1, n=100, terms=('x', '_cons'), **macros):
    fit = {'name': 'm1', 'found': True, 'scalars': {'N': n}, 'macros': {'cmd': 'regress', 'cmdline': 'regress y x if fyear<=2008', **macros}, 'order': list(terms),
           'terms': {t: {'b': b, 'se': se, 't': b / se, 'p': None, 'df': 50} for t in terms}, 'V': {}, 'matrices': {}}
    return fit


def test_a_split_call_follows_the_count_line_and_keeps_the_cell():
    text, pairs = X.with_splits(CELL)
    lines = text.split('\n')
    assert [line for line in lines if 'review_split' not in line] == CELL.split('\n')
    assert lines[8] == 'quietly review_split, key("s1") original(e(sample) & fyear <= 2008) added(e(sample) & fyear > 2008) out("splits.tsv")'
    assert pairs == {'s1': ('e(sample) & fyear <= 2008', 'e(sample) & fyear > 2008')}


def test_counts_made_before_a_loop_are_read_but_not_split():
    code = 'count if e(sample) & y <= 1999\ncount if e(sample) & y > 1999\nforeach key in s1 s2 {\n    display "EXT_SAMPLE `key\' `a\' `b\' `c\'"\n}'
    text, pairs = X.with_splits(code)
    assert text == code and list(pairs.values()) == [('e(sample) & y <= 1999', 'e(sample) & y > 1999')]


def test_other_counts_between_the_two_do_not_confuse_the_pair():
    assert X.period_pair(['e(sample) & fyear > 2008', 'e(sample) & loss == 1', 'e(sample) & fyear <= 2008']) == ('e(sample) & fyear <= 2008', 'e(sample) & fyear > 2008')
    assert X.period_pair(['e(sample) & loss == 1', 'e(sample)']) is None


@pytest.mark.parametrize('condition, year', [('e(sample) & fyear <= 2008', 2008), ('e(sample) & fyear<2009', 2008), ('e(sample) & date <= td(31dec2001)', 2001),
                                             ('e(sample) & fyear+1<=1999', 1998), ('e(sample) & inrange(monthid, 204, 503)', 2001), ('`sample\'==1 & year<=2001', 2001)])
def test_the_cutoff_year_of_a_count(condition, year):
    assert year in X.cutoff_years(condition)


def test_code_changes_are_sorted_by_what_they_do():
    old = """data a; set b; if fy>=2003 and fy<=2008; run; /* note */ data c; set a; where date<='31dec2009'd; sic2=floor(sich/100); run;
             data d; set a; if fyear between 2000 and 2008; run;"""
    new = """data a; set b; if fy>=2003 and fy<=2013; run; data c; set a; where date<='31dec2011'd; sic2=floor(sich/10); if x>0; run;
             data d; set a; if fyear between 2000 and 2008; run; title 'to 2013'; proc freq; tables fy;"""
    found = X.code_changes(old, new, 'sas', {5})
    assert [t.split(':')[0] for t in found['date moved']] == ['2008 to 2013'] and [t.split(':')[0] for t in found['date moved by fewer years']] == ['2009 to 2011']
    assert found['other number changed'] == ['sic2=floor(sich/100)  =>  sic2=floor(sich/10)'] and found['other change'] == ['+ if x>0']
    assert found['date not moved'] == ['2008: if fyear between 2000 and 2008']


def test_counting_lines_and_a_new_folder_are_not_code_changes():
    old = 'adopath ++ "../../../resources/ado"\nregress y x if ok==1\nest store m1'
    found = X.code_changes(old, 'adopath ++ "../../../../../../../output/reproductions/resources/ado"\n' + CELL, 'stata', {5})
    assert not any(v for k, v in found.items() if k != 'counting')
    found = X.code_changes(old, old.replace('y x', 'y'), 'stata', {5})
    assert found['other change'] == ['- regress y x if ok==1', '+ regress y if ok==1']


def test_years_added_to_a_list_count_as_a_moved_date():
    found = X.code_changes('post=(fyear in (2006,2007));', 'post=(fyear in (2006,2007,2008,2009,2010,2011,2012));', 'sas', {5})
    assert len(found['date moved']) == 1 and not found['other change']


def test_the_model_may_gain_dummies_but_no_other_term():
    old = estimate(terms=['x', '2007.year', '2008.year', '_cons'])
    assert X.model_change(old, estimate(terms=['x', '2007.year', '2008.year', '2012.year', '_cons'], cmdline='regress y x if fyear<=2013')) is None
    assert 'terms gone (x)' in X.model_change(old, estimate(terms=['2007.year', '_cons']))
    assert 'clustering: none and gvkey' in X.model_change(old, estimate(terms=old['order'], clustvar='gvkey'))
    assert 'command line' in X.model_change(old, estimate(terms=old['order'], cmdline='regress y x if fyear<=2013 & loss==0'))
    assert X.model_change(estimate(terms=[f'ceo{i}' for i in range(20)]), estimate(terms=[f'ceo{i}' for i in range(30)])) is None


@pytest.mark.parametrize('ours, longer, outcome, conclusion', [
    ((1, .01), (2, .05), 'same direction and significance', 'same conclusion'), ((1, .01), (1, .3), 'lost significance', 'different conclusion'),
    ((1, .01), (-1, .01), 'significant in the opposite direction', 'different conclusion'), ((1, .4), (-1, .6), 'insignificant in both periods', 'same conclusion'),
    ((1, .4), (1, .02), 'became significant', 'different conclusion')])
def test_against_our_original_estimate(ours, longer, outcome, conclusion):
    found = X.against(dict(zip('bp', ours)), dict(zip('bp', longer)), RULES)
    assert X.AGAINST_US[found] == outcome and X.verdict([found]) == conclusion


def test_missing_values_give_no_verdict():
    assert X.against({'b': None, 'p': None}, {'b': 1, 'p': .1}, RULES) is None and X.verdict([None]) is None
    assert X.verdict([X.GONE, X.GONE]) == 'cannot be estimated' and X.verdict([X.GONE, 'pass']) == 'open'


def test_changes_between_the_two_verdicts():
    assert [X.CHANGE[p] for p in (('pass', 'pass'), ('pass', 'fail'), ('fail', 'pass'), ('fail', 'fail'))] == ['held', 'lost', 'gained', 'still fails']


def capture(path, table, **values):
    path.parent.mkdir(parents=True, exist_ok=True)
    lines = [] if not path.is_file() else [path.read_text().rstrip('\n')]
    lines += [f'fit\t{table}\t.\t1', f"scalar\tN\t{values.get('n', 100)}", 'macro\tcmd: regress', f"b\t\tx\t{values['b']}\t{values['se']}\t\t\t50"]
    path.write_text('\n'.join(lines) + '\n')


class Place:
    def __init__(self, folder):
        self.folder = folder

    def place(self, cell_id):
        return self.folder

    def split_term(self, scope, estimate):
        return estimate


def test_a_split_counts_only_when_the_command_repeats_the_pooled_estimate(tmp_path):
    link = {'model_id': 'm', 'result_set_id': 'r', 'estimate': 'm1', 'links': [{'parameter_id': 'x', 'link': 'linked', 'research_interest': True, 'expression': '_b[x]', 'statistic_expression': None, 'scale': 1, 'estimate': None}]}
    for part, b in (('all', 1.), ('original', 1.2), ('added', .7)):
        capture(tmp_path / 'splits.tsv', f's1:{part}', b=b, se=.1)
    parts, why = X.split_estimates(Place(tmp_path), {'cell_id': 'c'}, link, 's1', {'m1': estimate()})
    assert why is None and parts['original']['terms']['x']['b'] == 1.2 and parts['added']['terms']['x']['b'] == .7
    assert X.split_estimates(Place(tmp_path), {'cell_id': 'c'}, link, 's1', {'m1': estimate(b=1.1)})[1] == 'repeating the command does not return the pooled estimate'
    assert X.split_estimates(Place(tmp_path), {'cell_id': 'c'}, link, 's2', {'m1': estimate()})[1] == 'no period condition beside the count line'
    (tmp_path / 'splits.tsv').write_text('missing\ts1:all\tthe command stopped with r(198)\t1\n')
    assert X.split_estimates(Place(tmp_path), {'cell_id': 'c'}, link, 's1', {'m1': estimate()})[1] == 'the command stopped with r(198)'


def test_estimate_differences_are_measured_in_standard_errors(tmp_path):
    capture(tmp_path / 'a.tsv', 't', b=1., se=.1)
    capture(tmp_path / 'b.tsv', 't', b=1.05, se=.1)
    assert X.estimate_difference(tmp_path / 'a.tsv', tmp_path / 'a.tsv') == (0, None)
    shift, where = X.estimate_difference(tmp_path / 'a.tsv', tmp_path / 'b.tsv')
    assert shift == pytest.approx(.5) and '1 and 1.05' in where
    assert X.estimate_difference(tmp_path / 'none.tsv', tmp_path / 'b.tsv')[1] == 'the job kept no estimates'


@pytest.fixture
def project(tmp_path):
    """One accepted reproduction with a sample record, and a report on its extension."""
    attempt = tmp_path / E.PACKAGES / 'W1/attempt_01'
    attempt.mkdir(parents=True)
    (attempt / 'outcome.json').write_text(json.dumps({'fits': [{'model_id': 'm', 'result_set_id': 'r', 'execution_status': 'executed'}]}))
    (attempt.parent / 'accepted.json').write_text(json.dumps({'path': str(E.PACKAGES / 'W1/attempt_01')}))
    record = tmp_path / 'output/samples/records/W1.json'
    record.parent.mkdir(parents=True)
    record.write_text(json.dumps({'samples': [{'sample_id': 'main', 'sample_period': {'begin': 2000, 'end': 2008}}]}))
    row = {'scope_id': 'm / r', 'key': 's1', 'status': 'extended_full', 'sample_ids': ['main'], 'reason': 'All years are covered.', 'original_end': 2008, 'requested_end': 2013,
           'supported_end': 2013, 'last_added': '2013', 'original_n': 60, 'added_n': 40}
    return tmp_path, {'years': 5, 'inputs': {'predecessor': str(E.PACKAGES / 'W1/attempt_01/outcome.json')}, 'input_hashes': {'predecessor': E.sha(attempt / 'outcome.json')},
                      'analyses': [row]}


def flags(project, **change):
    root, report = project
    report['analyses'][0].update(change)
    return {c['check'] for c in X.report_checks('W1', report, root) if c['status'] != 'ok'}


@pytest.mark.parametrize('change, check', [({}, None), ({'requested_end': 2012}, 'requested end'), ({'original_end': 2007, 'requested_end': 2012}, 'original end'),
                                           ({'supported_end': 2012}, 'full or partial'), ({'last_added': '2008'}, 'last added period'),
                                           ({'scope_id': 'm / other'}, 'every executed regression has a row'), ({'sample_ids': ['submission:x']}, 'original end')])
def test_dates_and_coverage_of_the_report(project, change, check):
    found = flags(project, **change)
    assert check in found if check else not found


@pytest.mark.parametrize('values, shared', [(('2006-06-30', '2006-12-31'), [(2006, 6, 30), (2006, 12, 31)]), (('2006-06-30', 2006), [(2006,), (2006,)]),
                                            (('2009-06', '2009-12-31'), [(2009, 6), (2009, 12)]), ((None, 2006), [(), ()])])
def test_dates_are_compared_at_the_precision_they_share(values, shared):
    assert X.moments(*values) == shared


def test_six_months_short_of_the_request_is_a_partial_extension(project):
    end = {'original_end': '2006-06-30', 'requested_end': '2011-06-30', 'last_added': '2010-12-31'}
    assert not flags(project, **end, supported_end='2010-12-31', status='extended_partial') & {'full or partial', 'last added period'}
    assert 'full or partial' in flags(project, supported_end='2011-03-31', status='extended_full')
    assert 'last added period' in flags(project, last_added='2006-03-31', supported_end='2011-06-30')


@pytest.mark.parametrize('counted, estimated, other', [(78479, 221, True), (7, 4223, True), (9689, 12615, False), (100, 228, False), (0, 5, False)])
def test_counts_of_a_first_step_are_told_from_a_smaller_sample(counted, estimated, other):
    assert X.another_unit(counted, estimated) == other


def test_terms_stata_left_out_do_not_count_as_a_difference(tmp_path):
    for name, term, b, se in (('a', '1b.x', 0., 1e-10), ('b', '1b.x', 0., 7e-10), ('c', '1b.x', .5, 7e-10), ('d', 'c.x', 0., 1e-10), ('e', 'c.x', 0., 7e-10)):
        capture(tmp_path / f'{name}.tsv', 't', b=b, se=se)
        text = (tmp_path / f'{name}.tsv').read_text()
        (tmp_path / f'{name}.tsv').write_text(text.replace('\tx\t', f'\t{term}\t'))
        assert term in (tmp_path / f'{name}.tsv').read_text()
    assert X.estimate_difference(tmp_path / 'a.tsv', tmp_path / 'b.tsv') == (0, None)
    assert X.estimate_difference(tmp_path / 'a.tsv', tmp_path / 'c.tsv')[1] and X.estimate_difference(tmp_path / 'd.tsv', tmp_path / 'e.tsv')[1]


def test_a_table_moved_to_another_folder_keeps_its_link(tmp_path):
    (tmp_path / 'job/work').mkdir(parents=True), (tmp_path / X.review_compare.LINKS).mkdir(parents=True)
    fits = [{'model_id': 'm', 'result_set_id': name, 'cell_id': 'c', 'table_basename': f'artifacts/{name}'} for name in ('r', 'other')]
    (tmp_path / 'job/work/submission.json').write_text(json.dumps({'fits': fits}))
    (tmp_path / 'job/work/stata.ipynb').write_text(json.dumps({'cells': []}))
    (tmp_path / X.review_compare.LINKS / 'W1.json').write_text(json.dumps({'fits': [{'model_id': 'm', 'result_set_id': 'r', 'table': 'tables/r'}]}))
    extension = X.Extension('W1', tmp_path, {'analyses': []}, tmp_path / 'job')
    assert [f['linked_table'] for f in extension.fits()[1]] == ['tables/r', 'artifacts/other']


def test_an_extension_of_a_replaced_reproduction_is_flagged(project):
    root, report = project
    report['input_hashes']['predecessor'] = 'old'
    assert 'extends the accepted reproduction' in flags(project)


def test_a_blocked_report_lists_its_reason_without_a_verdict(project):
    root, report = project
    report['analyses'][0].update(status='blocked', reason='The roster\nends in 2011.')
    checks, numbers, fits, changes = X.without_run('W1', report, root)
    assert not numbers and not changes and fits == [{'paper_id': 'W1', 'model_id': 'm', 'result_set_id': 'r', 'key': 's1', 'status': 'blocked', 'note': 'The roster ends in 2011.'}]
    assert {c['status'] for c in checks} == {'ok'}


def test_the_job_must_hold_the_published_code(project):
    root, _ = project
    job, package = root / X.JOBS / 'years_5/paper/W1/work', root / X.PACKAGES / 'W1'
    job.mkdir(parents=True), package.mkdir(parents=True)
    (job / 'build.sas').write_text('data a; run;')
    report = {'years': 5, 'replay_code': [{'path': 'code/build.sas', 'working_path': 'work/build.sas', 'sha256': E.sha(job / 'build.sas')}]}
    assert X.job_of('W1', report, root) == job.parent
    (job / 'build.sas').write_text('data b; run;')
    assert X.job_of('W1', report, root) is None


def test_an_extension_without_its_private_job_keeps_its_rows_and_the_summary(project, capsys):
    root, report = project
    def package(paper, text):
        (root / X.PACKAGES / paper).mkdir(parents=True)
        (root / X.PACKAGES / paper / 'report.json').write_text(json.dumps(text))
        review.step_extended(root, set(), 1, 60, RULES, False)
        return [(root / review.OUT / name).read_text() for name in ('extended_summary.md', 'extended_checks.csv')]
    summary, checks = package('W1', report | {'analyses': [report['analyses'][0] | {'status': 'blocked'}]})
    assert '| nothing to rerun | 1 |' in summary and '| blocked | 1 |' in summary
    (root / review.OUT / 'extended_checks.csv').write_text(checks + checks.splitlines()[1].replace('W1', 'W2', 1) + '\n')
    again, kept = package('W2', report)
    assert again == summary and [r.split(',')[0] for r in kept.splitlines()[1:]].count('W2') == 1
    assert 'their extension is not in this checkout: W2' in capsys.readouterr().out
    assert not list((root / X.PACKAGES).rglob('*.csv'))


@pytest.mark.parametrize('added', ['e(sample) & fyear > 2014 & fyear <= 2019', 'e(sample) & fyear >= 2015 & fyear < 2020', 'e(sample) & inrange(fyear, 2015, 2019)'])
def test_added_years_may_have_both_ends(added):
    original = 'e(sample) & fyear <= 2014'
    assert X.period_pair([original, added]) == X.period_pair([added, original]) == (original, added)
    assert X.cutoff_years(original) == {2014} and X.cutoff_years('e(sample) & fyear >= 1963 & fyear <= 2014') == {2014}


def test_a_month_before_january_belongs_to_the_year_before():
    assert X.cutoff_years('used==1 & mdate < tm(2003m1)') == {2002} and X.cutoff_years('used==1 & mdate <= tm(2003m6)') == {2003}
    assert X.period_pair(['event_month<0', 'event_month>0']) is None


def book(path, **cells):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps({'cells': [{'id': k, 'cell_type': 'code', 'source': [v], 'outputs': [], 'execution_count': None} for k, v in cells.items()]}))


def test_a_retained_run_counts_when_its_cells_are_the_published_cells(project):
    root, _ = project
    run = root / X.RETAINED / 'W1/run_a'
    book(root / X.PACKAGES / 'W1/code/stata.ipynb', describe='summarize x', fit='adopath ++ "../../../../reproductions/resources/ado"\nregress y x')
    book(run / 'work/stata.ipynb', fit='adopath ++ "../../../../../../git/output/reproduction/ado"\nregress y x')
    (run / 'manifest.json').write_text('{}')
    report = {'years': 5, 'replay_code': []}
    assert X.job_of('W1', report, root) == run
    book(run / 'work/stata.ipynb', fit='regress y x z')
    assert X.job_of('W1', report, root) is None


def test_rounding_noise_is_not_a_table_difference(tmp_path):
    (tmp_path / 'a.csv').write_text('b\n2.06542402013238e-02\n')
    (tmp_path / 'b.csv').write_text('b\n2.06542402013234e-02\n')
    (tmp_path / 'c.csv').write_text('b\n2.06642402013234e-02\n')
    assert X.table_difference(tmp_path / 'a.csv', tmp_path / 'b.csv') is None
    assert '1 cells differ' in X.table_difference(tmp_path / 'a.csv', tmp_path / 'c.csv')


@pytest.mark.parametrize('text, value, same', [('0.196', .19612, True), ('0.195', .19612, False), ('-1,234.5', -1234.52, True), ('2.0654e-02', .0206541, True), ('3', 3., False), ('19.6', .19612, True)])
def test_a_written_figure_is_matched_at_its_own_precision(text, value, same):
    assert X.quotes(text, value) is same


def test_figures_are_read_from_text_and_from_lists():
    assert X.figures('from 0.099 (t = 7.55) to \u22120.091, N=22,951') == ['0.099', '7.55', '-0.091', '22,951']
    assert X.figures({'extended': {'estimate': .091}}) == ['0.091']


def test_an_author_script_reads_from_the_job_and_writes_in_the_review_folder(project):
    root, report = project
    job = root / X.JOBS / 'years_5/paper/W1'
    (job / 'work/Data').mkdir(parents=True), (job / 'work/fits').mkdir(), (root / X.execution.ADO).mkdir(parents=True), (root / X.BY_AUTHOR).parent.mkdir(parents=True)
    (root / X.execution.ADO / 'review_split.ado').write_text('')
    (job / 'work/Data/final.dta').write_text(''), (job / 'work/panel.dta').write_text('')
    (job / 'work/fits/q1.do').write_text('use "$directory/Data/final.dta", clear\nuse panel, clear\nsave panel.dta, replace\nfile open x using "$directory/Results/T/a.csv", write\n' + CELL)
    (root / X.BY_AUTHOR).write_text(json.dumps({'W1': [{'estimate': 'q1', 'key': 's1', 'script': 'fits/q1.do', 'export': 'a', 'terms': {'beta': 'x'}}]}))
    links = root / X.review_compare.LINKS / 'W1.json'
    links.parent.mkdir(parents=True, exist_ok=True)
    links.write_text(json.dumps({'fits': [{'model_id': 'm', 'result_set_id': 'r', 'estimate': 'q1'}]}))
    extension = X.extension_of('W1', root, report | {'route': 'author'}, job)
    text = extension.prepared('q1')
    home = '../../../../../runs/extended_replications/years_5/paper/W1/work'
    assert f'use "{home}/Data/final.dta"' in text and f'use "{home}/panel"' in text and 'save panel, replace' in text and 'capture mkdir "Results/T"' in text
    assert 'quietly review_capture ., table("s1") out("estimates.tsv")' in text
    capture(extension.place('q1') / 'estimates.tsv', 's1', b=2., se=.5)
    fit = extension.fits()[1][0]
    assert X.scope_of(fit) == 'm / r' and extension.captured(fit)[0]['terms']['beta']['b'] == 2. and extension.captured(fit)[0]['name'] == 'q1'


def test_a_date_function_or_a_macro_can_name_the_period():
    assert X.cutoff_years('e(sample) & year(actdats) <= 1994') == {1994} and X.cutoff_years("e(sample) & `file_year'<=2014") == {2014}
    assert X.period_pair(["e(sample) & `file_year'<=2014", "e(sample) & `file_year'>2014"])


def test_two_results_may_share_one_count():
    text, pairs = X.with_splits(CELL.replace('est store m1', 'display "EXT_SAMPLE s2 `original\' `added\' `last\'"'))
    assert pairs['s1'] == pairs['s2'] and text.count('review_split') == 2


def test_a_cell_gets_the_output_folders_it_writes_to(tmp_path):
    (tmp_path / X.execution.ADO).mkdir(parents=True), (tmp_path / X.execution.ADO / 'review_split.ado').write_text('')
    text = X.prepared('esttab m1 using "artifacts/a.csv"\nesttab m1 using "tables/a.csv"', tmp_path, tmp_path / 'runs/W1/c')
    assert text.count('mkdir') == 1 and 'capture mkdir "artifacts"\n' in text


def test_a_deposit_study_reads_its_table_and_takes_full_precision_from_the_rerun(project):
    root, report = project
    job = root / X.JOBS / 'years_5/paper/W1'
    (job / 'work/data').mkdir(parents=True), (root / X.execution.ADO).mkdir(parents=True, exist_ok=True)
    (root / X.execution.ADO / 'review_split.ado').write_text('')
    (job / 'receipt.json').write_text('{"state_sha256": "abc"}')
    (job / 'work/deposit_analysis.do').write_text('import sas using "data/reg.sas7bdat", clear\nsave "data/reg.dta", replace\nuse "data/reg.dta", clear\n' + CELL
                                                  + '\nesttab using "tables/t.csv", replace\nlog using "logs/a.log"')
    links = root / X.review_compare.LINKS / 'W1.json'
    links.parent.mkdir(parents=True, exist_ok=True)
    links.write_text(json.dumps({'fits': [{'model_id': 'm', 'result_set_id': 'r', 'table': 'tables/t', 'estimate': '1'}]}))
    extension = X.extension_of('W1', root, report | {'route': 'author_deposit'}, job)
    program = extension.PROGRAM
    text = X.execution.instrument(extension.prepared(program), job / 'work', extension.place(program), root)
    home = X.execution.os.path.relpath(job / 'work', extension.place(program))
    assert f'import sas using "{home}/data/reg.sas7bdat"' in text and 'save "reg_review", replace' in text and 'use "reg_review", clear' in text
    assert 'capture mkdir "logs"' in text and 'quietly review_capture ., table("s1")' in text and '* run abc' in text
    place = extension.place(program)
    (place / 'tables').mkdir(parents=True)
    rows = [['', '(1)'], ['', 'b/p'], ['My label', '2.123***'], ['', ''], ['Printed only', '9.000'], ['', '(0.500)']]
    (place / 'tables/t.csv').write_text('\n'.join(','.join(f'="{c}"' for c in row) for row in rows))
    capture(place / 'estimates.tsv', 's1', b=2.1234, se=.1)
    fit = extension.fits()[1][0]
    found = extension.captured(fit)[0]
    assert found['name'] == '1' and found['terms']['My label']['b'] == 2.1234 and found['terms']['Printed only']['b'] == 9.
    assert extension.split_term('m / r', {'terms': {'x': {'b': 5.}}})['terms']['My label'] == {'b': 5.}


def test_an_explanation_settles_its_entries_until_one_of_them_changes(tmp_path):
    def write(found, statement):
        review.save(tmp_path / 'extended_checks.csv', [
            {'paper_id': 'P', 'scope_id': 'm / r', 'check': 'original end', 'status': 'flag', 'found': found, 'expected': '2000'},
            {'paper_id': 'P', 'scope_id': '', 'check': 'code: other change', 'status': 'flag', 'found': '1 statements', 'expected': ''},
            {'paper_id': 'Q', 'scope_id': 'm / r', 'check': 'original end', 'status': 'flag', 'found': '1999', 'expected': '2000'}])
        review.save(tmp_path / 'extended_code_changes.csv', [{'paper_id': 'P', 'file': 'build.sas', 'kind': 'other change', 'statement': statement}])
        review.save(tmp_path / 'extended_runs.csv', [], ('paper_id',))
    causes = lambda queue: sorted((q['paper_id'], q['cause']) for q in queue)
    write('2001', '+ x=1')
    queue, _, settled = review.extended_queue(tmp_path, [])
    assert len(queue) == 3 and not settled
    explained = {'P': [{'reason': 'why', 'causes': {q['cause']: q['digest'] for q in queue if q['paper_id'] == 'P'}}]}
    queue, size, settled = review.extended_queue(tmp_path, [], explained)
    assert causes(queue) == [('Q', 'original end')] and sum(size.values()) == 1 and sum(settled.values()) == 2
    write('2002', '+ x=1')
    assert causes(review.extended_queue(tmp_path, [], explained)[0]) == [('P', 'original end'), ('Q', 'original end')]
    write('2001', '+ x=2')                                         # the entry only counts statements, but the explanation covers their text
    assert causes(review.extended_queue(tmp_path, [], explained)[0]) == [('P', 'code: other change'), ('Q', 'original end')]


def test_a_paper_can_ask_for_its_own_number_of_processors(tmp_path):
    assert E.processors('P', tmp_path) == E.THREADS
    path = tmp_path / E.SETTINGS
    path.parent.mkdir(parents=True)
    path.write_text(json.dumps({'papers': {'P': {'processors': 8, 'reason': 'why'}}}))
    assert (E.processors('P', tmp_path), E.processors('Q', tmp_path)) == (8, E.THREADS)
    folder, workdir = tmp_path / 'output/reproductions/packages/P/attempt_01', tmp_path / '.local/reviews/runs/P/c1'
    assert E.instrument(CELL, folder, workdir, tmp_path, 8).startswith('capture set processors 8\n')


def test_published_explanations_and_settings_are_complete():
    root = Path(__file__).resolve().parents[1]
    explained = review.explanations(root)
    assert explained and all(e['reason'] and e['causes'] for entries in explained.values() for e in entries)
    assert not review.extended_queue(root / review.OUT, [], explained)[0]
    assert all(s['reason'] and s['processors'] > 0 for s in json.loads((root / E.SETTINGS).read_text())['papers'].values())
