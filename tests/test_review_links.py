"""The link skill: script linking, blinding, and rejection of unusable link files."""
import copy
import importlib.util
import json
from pathlib import Path

import pytest

from scripts import review_compare as C
from scripts import review_execution as E

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('validate_links', ROOT / 'skills/link-reported-results/scripts/validate_links.py')
V = importlib.util.module_from_spec(spec)
spec.loader.exec_module(V)
W = V.worksheet

CODE = '''version 18
set more off
use "data/reg.dta", clear
gen treat_post = treated * post
label variable lnat "Firm size"
label variable lev "Leverage"
reghdfe roa treated post treat_post lnat lev growth_w ib3.stage, noabsorb vce(cluster gvkey)
est store m1
esttab m1 using "tables/t1.csv", cells(b(star fmt(3)) p(par)) ///
    replace label coeflabels(treated "Treated" post "Post")
'''
LABELS = ['Treated × Post', 'Treated', 'Post', 'Size', 'Leverage', 'Sales growth', 'Growth stage', 'Intercept']
TERMS = ['treated', 'post', 'treat_post', 'lnat', 'lev', 'growth_w', '1.stage', '2.stage', '3b.stage', '_cons']


@pytest.fixture
def root(tmp_path):
    result = lambda i, label: {
        'result_set_id': 's1', 'parameter_id': f'p{i}', 'label': label, 'variable_ids': [f'v{i}'], 'target_kind': 'intercept' if label == 'Intercept' else 'predictor',
        'estimate_kind': 'coefficient', 'estimate_multiplier': 1, 'standard_error_multiplier': 1, 'evidence': [], 'reported': {
            'estimate': {'text': f'0.7{i}7', 'value': .707 + i / 100}, 'statistic': {'kind': 't', 'cell': {'text': f'8.8{i}', 'value': 8.8 + i / 100}},
            'standard_error': None, 'p_value': None, 'significance_marker': '***'}}
    model = {'model_id': 'm', 'model_role': 'baseline', 'dependent_variable': {'name': 'ROA'}, 'sample_size': 98765,
             'independent_variables': [{'variable_id': f'v{i}', 'name': x, 'definition': 'as defined', 'is_research_interest': i == 0,
                                        'results': [result(i, x)]} for i, x in enumerate(LABELS[:-1])],
             'intercept_results': [result(7, 'Intercept')],
             'result_sets': [{'result_set_id': 's1', 'label': 'Column 1', 'significance_legend': [], 'parameter_order': [f'p{i}' for i in range(8)], 'locations': [{'columns': ['1']}]}]}
    files = {
        'output/models/records/P.json': {'paper_id': 'P', 'models': [model]},
        'output/reproductions/packages/P/accepted.json': {'path': 'output/reproductions/packages/P/attempt_01'},
        'output/reproductions/packages/P/attempt_01/submission.json': {'fits': [
            {'model_id': 'm', 'result_set_id': 's1', 'cell_id': 'c1', 'table_basename': 'tables/t1', 'blocked_reason': None}]},
        'output/reproductions/packages/P/attempt_01/stata.ipynb': {'cells': [{'cell_type': 'code', 'id': 'c1', 'source': CODE}]}}
    for name, value in files.items():
        (tmp_path / name).parent.mkdir(parents=True, exist_ok=True)
        (tmp_path / name).write_text(json.dumps(value))
    run = tmp_path / E.RUNS / 'P/c1'
    run.mkdir(parents=True)
    lines = ['fit\ttables/t1\tm1\t1', 'scalar\tN\t54321', 'macro\tcmdline: reghdfe roa treated post treat_post lnat, noabsorb vce(cluster gvkey)']
    lines += [f'b\t\t{t}\t{0 if "b." in t else 0.6789 + i}\t0.4321\t9.8765\t0.0123\t100' for i, t in enumerate(TERMS)]
    (run / 'estimates.tsv').write_text('\n'.join(lines) + '\n')
    return tmp_path


def links_of(root, answers=None):
    return V.build('P', answers, root)


def test_script_links_by_label_name_product_and_order(root):
    found = {x['parameter_id']: (x['expression'], x['method']) for x in links_of(root)['fits'][0]['links']}
    assert found['p0'] == ('_b[treat_post]', 'label') and found['p1'][0] == '_b[treated]' and found['p2'][0] == '_b[post]'
    assert found['p3'][0] == '_b[lnat]' and found['p4'][0] == '_b[lev]' and found['p7'][0] == '_b[_cons]'
    assert found['p6'] == (None, 'script')


def test_worksheet_shows_no_results(root):
    text = W.text(W.prepare('P', root))
    assert 'Growth stage' in text and '2.stage' in text
    for secret in ('0.7', '8.8', '98765', '54321', '0.4321', '9.8765', '0.0123', '***', '6789'):
        assert secret not in text


ANSWER = {'s1': {'p6': {'expression': '_b[_cons] + _b[2.stage]', 'basis': 'Paper prints stage totals, Stata contrasts.'},
                 'p5': {'expression': '_b[growth_w]', 'basis': 'Winsorized sales growth.'}}}


def test_drafted_answers_complete_the_file(root):
    links = links_of(root, ANSWER)
    assert links['status'] == 'complete' and V.problems(links, root) == []
    assert links_of(root)['status'] == 'needs_review' and V.problems(links_of(root), root) == []


@pytest.mark.parametrize('edit, message', [
    (lambda f: f['links'][0].__setitem__('expression', '_b[nothing]'), 'no such term'),
    (lambda f: f['links'][0].__setitem__('expression', '_b[treated]'), 'linked to both'),
    (lambda f: f['links'][0].__setitem__('expression', '_b[treated] * _b[post]'), 'not linear'),
    (lambda f: f['links'][0].__setitem__('expression', '0.707'), 'not linear'),
    (lambda f: f['links'][0].__setitem__('value', 1), 'value'),
    (lambda f: f['links'][0].__setitem__('scale', 0), '0'),
    (lambda f: f['links'][0].__setitem__('research_interest', False), 'research-interest'),
    (lambda f: f['links'].pop(), 'rows are missing'),
    (lambda f: f.__setitem__('estimate', 'm9'), 'no stored estimate'),
    (lambda f: f['links'][5].__setitem__('basis', None), 'None'),
    (lambda f: f['links'][0].update(link='no_counterpart'), 'null')])
def test_unusable_links_are_rejected(root, edit, message):
    links = links_of(root, ANSWER)
    edit(links['fits'][0])
    errors = V.problems(links, root)
    assert errors and any(message in e for e in errors)


def test_stale_inputs_are_rejected(root):
    links = links_of(root, ANSWER)
    notebook = root / links['inputs']['notebook']['path']
    notebook.write_text(notebook.read_text() + ' ')
    assert V.problems(links, root) == ['notebook changed after these links were written']


def test_capture_call_precedes_each_csv_export(tmp_path):
    folder, workdir = tmp_path / 'output/reproductions/packages/P/attempt_01', tmp_path / '.local/reviews/runs/P/c1'
    code = E.instrument(CODE.replace('set more off', 'adopath ++ "../../../resources/ado"'), folder, workdir, tmp_path).split('\n')
    call = next(i for i, x in enumerate(code) if x.startswith('quietly review_capture m1, table("tables/t1")'))
    assert code[call + 1].startswith('esttab m1 using')
    assert any(x == 'use "../../../../../output/reproductions/packages/P/attempt_01/data/reg.dta", clear' for x in code)
    assert any(x == 'adopath ++ "../../../../../output/reproductions/resources/ado"' for x in code)


def test_repeated_export_keeps_the_last_estimates(tmp_path):
    file = tmp_path / 'e.tsv'
    file.write_text('fit\tt\tm\t1\nb\t\tx\t1\t\t\t\t\nfit\tt\tm\t1\nb\t\tx\t2\t.5\t4\t.01\t9\n')
    fits = E.parse(file)['t']
    assert len(fits) == 1 and fits[0]['terms']['x'] == {'b': 2, 'se': .5, 't': 4, 'p': .01, 'df': 9}


def compared(root, answers=None, change=None):
    record = root / 'output/models/records/P.json'
    if change:
        data = json.loads(record.read_text())
        change(data['models'][0])
        record.write_text(json.dumps(data))
    (root / E.RUNS / 'P/c1/state.json').write_text(json.dumps({'clean': True, 'error': None, 'table_differences': {}}))
    links = V.build('P', answers or ANSWER, root)
    assert V.problems(links, root) == []
    (root / V.LINKS).mkdir(parents=True, exist_ok=True)
    (root / V.LINKS / 'P.json').write_text(json.dumps(links))
    numbers, fits = C.compare('P', root, {'p': [.1]})
    return {r['parameter_id']: r for r in numbers if r['quantity'] == 'coefficient'}, fits[0]


SPEC = {'standard_errors': {'status': 'reported', 'cluster_groups': [['firm']]}, 'fixed_effects': {'status': 'not_reported', 'groups': []}}


def test_comparison_end_to_end(root):
    rows, fit = compared(root, change=lambda m: m.update(specifications=SPEC))
    assert fit['result'] == 'pass' and fit['clustering'] == 'same' and rows['p0']['outcome'] == 'pass'


def test_printed_test_of_another_quantity(root):
    total = {'expression': '_b[_cons] + _b[2.stage]', 'statistic_expression': '_b[2.stage]', 'basis': 'total with the t of its increment'}
    rows, _ = compared(root, {'s1': ANSWER['s1'] | {'p6': total}}, lambda m: m.update(specifications=SPEC))
    assert rows['p6']['reproduced'] == pytest.approx(.6789 * 2 + 16) and rows['p6']['reproduced_p'] == .0123


def test_unknown_units_leave_only_direction_and_significance(root):
    rows, _ = compared(root, {'s1': ANSWER['s1'] | {'p5': {'expression': '_b[growth_w]', 'scale': None, 'basis': 'units not stated'}}},
                       lambda m: m.update(specifications=SPEC))
    assert rows['p5']['outcome'] == 'pass' and rows['p5']['ratio'] is None and rows['p5']['equal_at_printed_precision'] is None


def test_paper_without_significance_is_not_left_open(root):
    def silence(m):
        m['specifications'] = SPEC
        m['independent_variables'][0]['results'][0]['reported'].update(statistic=None, significance_marker=None)
    rows, fit = compared(root, change=silence)
    assert rows['p0']['outcome'] == 'no published significance' and fit['result'] == 'no significance in the paper: same direction'


def test_marginal_effect_next_to_its_coefficient_is_an_extra_row(root):
    def add(m):
        m['specifications'] = SPEC
        extra = json.loads(json.dumps(m['independent_variables'][0]['results'][0]))
        extra.update(parameter_id='p9', label='Marginal effect', estimate_kind='marginal_effect')
        m['independent_variables'][0]['results'].append(extra)
        m['result_sets'][0]['parameter_order'].append('p9')
    rows, fit = compared(root, change=add)
    assert rows['p9']['outcome'] == 'extra row' and fit['result'] == 'pass'


def test_submission_can_name_the_estimate():
    captured = [{'name': n} for n in ('m1', 'm2', 'm3')]
    assert W.choose_estimate({'estimate': 'm2'}, 0, 1, captured, ['', '', ''], 'Column 1') == ('m2', 'named in the submission')


def test_names_overrule_the_column_order_only_when_they_contradict_it():
    paper = [W.name_words(f'trend_{n}', f'{n} trend') for n in ('size', 'turn', 'r1', 'r212')]
    stored = lambda order: [W.name_words(f'm_{n}', n.upper(), f'regress y_{n} t10') for n in order]
    assert W.order_contradicted(paper, stored(('size', 'r1', 'r212', 'turn')))
    assert not W.order_contradicted(paper, stored(('size', 'turn', 'r1', 'r212')))
    assert not W.order_contradicted(paper, [W.name_words(f'm{i}', f'({i})', 'regress y x') for i in (1, 2, 3, 4)])
    captured = [{'name': n} for n in ('m1', 'm2')]
    assert W.choose_estimate({}, 1, 2, captured, ['', ''], 'Column', True) == (None, 'names contradict the column order; needs a choice')
    assert W.choose_estimate({}, 1, 2, captured, ['', ''], 'Column', False) == ('m2', 'column order')


def test_outcome_equation_is_preferred_to_the_selection_equation():
    assert W.outcome_equation(['selected:x', 'selected:z', 'spread:x', 'spread:z', 'spread:_cons'], 'Spread', 'column 1') == 'spread'
    assert W.outcome_equation(['spread:x', 'spread:z', '/:sigma'], 'Spread', 'column 1') is None


def test_legend_for_other_cells_does_not_make_coefficients_insignificant(root):
    def legend_only(m):
        m['specifications'] = SPEC
        m['result_sets'][0]['significance_legend'] = [{'marker': '*', 'p_threshold': .01}]
        for r in [c for v in m['independent_variables'] for c in v['results']] + m['intercept_results']:
            r['reported'].update(statistic=None, significance_marker=None)
    rows, _ = compared(root, change=legend_only)
    assert rows['p0']['outcome'] == 'no published significance'


def test_missing_star_counts_where_other_coefficients_have_stars(root):
    def one_star(m):
        m['specifications'] = SPEC
        m['result_sets'][0]['significance_legend'] = [{'marker': '***', 'p_threshold': .01}, {'marker': '*', 'p_threshold': .1}]
        m['independent_variables'][0]['results'][0]['reported'].update(statistic=None, significance_marker=None)
    rows, _ = compared(root, change=one_star)
    assert rows['p0']['outcome'] == 'insignificant in paper, significant in reproduction'


def test_regression_without_a_valid_standard_error_cannot_be_judged(root):
    run = root / E.RUNS / 'P/c1/estimates.tsv'
    run.write_text(run.read_text().replace('\t0.4321\t9.8765\t0.0123\t100', '\t.\t.\t.\t100').replace('macro\t', 'macro\tcmd: reghdfe\nmacro\t', 1))
    rows, fit = compared(root, change=lambda m: m.update(specifications=SPEC))
    assert rows['p0']['outcome'] == C.NO_SE and fit['result'] == f'cannot be judged: {C.NO_SE}'


def test_a_regression_without_numbers_of_its_own_is_a_first_step(root):
    compared(root, change=lambda m: m.update(specifications=SPEC))
    record = root / 'output/models/records/P.json'
    data = json.loads(record.read_text())
    data['models'][0]['result_sets'] = []
    record.write_text(json.dumps(data))
    assert C.compare('P', root, {'p': [.1]})[1][0]['result'] == C.STEP
    data['models'][0]['model_id'] = 'renamed'
    record.write_text(json.dumps(data))
    assert C.compare('P', root, {'p': [.1]})[1][0]['result'] == 'not in the current model record'


def test_a_known_table_difference_is_explained_only_while_it_stays_the_same(root):
    compared(root, change=lambda m: m.update(specifications=SPEC))
    folder = root / 'output/reproductions/packages/P/attempt_01'
    note = {'cell_id': 'c1', 'check': 'table', 'paper': 't1', 'stata': '7 cells differ', 'result': 'same with 8 processors', 'reason': 'processors',
            'code_sha256': C.code_hash(CODE, folder)}
    (root / C.SPECIFICATION_CHECKS).write_text(json.dumps({'papers': {'P': {'readings': [note]}}}))
    def explained(difference):
        (root / E.RUNS / 'P/c1/state.json').write_text(json.dumps({'clean': True, 'error': None, 'table_differences': {'tables/t1': difference}}))
        return C.compare('P', root, {'p': [.1]})[1][0].get('table_difference_explained')
    assert explained('7 cells differ') == 'processors' and explained('9 cells differ') is None


def only_focal(marker, **reported):
    """The research-interest row prints this inference; every other row keeps its own."""
    def change(m):
        m['specifications'] = SPEC
        m['independent_variables'][0]['results'][0]['reported'].update({'statistic': None, 'significance_marker': marker} | reported)
    return change


@pytest.mark.parametrize('reproduced, result', [('0.4500', 'pass'), ('0.0123', 'fail')])
def test_null_result_passes_only_when_it_stays_null(root, reproduced, result):
    run = root / E.RUNS / 'P/c1/estimates.tsv'
    run.write_text(run.read_text().replace('0.0123', reproduced))
    rows, fit = compared(root, change=only_focal(None, p_value={'text': '0.40', 'value': .4, 'relation': 'eq'}))
    assert fit['result'] == result and fit['judged_on'] == 'results that are insignificant in the paper'


def with_tests(root, *names):
    """Silence the coefficients and name auxiliary tests of the research question. The table stars only those tests."""
    record = root / 'output/models/records/P.json'
    data = json.loads(record.read_text())
    m = data['models'][0]
    m['specifications'], base = SPEC, m['independent_variables'][0]['results'][0]
    for r in [c for v in m['independent_variables'] for c in v['results']] + m['intercept_results']:
        r['reported'].update(statistic=None, significance_marker=None)
    m['result_sets'][0]['significance_legend'] = [{'marker': '***', 'p_threshold': .01}]
    m['auxiliary_results'] = [copy.deepcopy(base) | {'parameter_id': n, 'label': f'Joint test {n}', 'target_kind': 'auxiliary', 'variable_ids': [], 'estimate_kind': 'other'} for n in names]
    for r in m['auxiliary_results']:
        r['reported'].update(estimate=None, statistic={'kind': 'other', 'cell': {'text': '7.77', 'value': 7.77}}, significance_marker='***')
    data['verification'] = {'text_anchors': [], 'fit_statistics': [], 'research_tests': [
        {'model_id': 'm', 'result_set_id': 's1', 'parameter_id': n, 'reason': 'carries the question'} for n in names]}
    record.write_text(json.dumps(data))


@pytest.mark.parametrize('p, result', [('0.0200', 'pass'), ('0.3000', 'fail')])
def test_joint_test_stands_in_for_silent_coefficients(root, p, result):
    run = root / E.RUNS / 'P/c1/estimates.tsv'
    run.write_text(run.read_text().replace('scalar\tN\t54321', f'scalar\tN\t54321\nscalar\tF_A\t1.23\nscalar\tP_A\t{p}'))
    with_tests(root, 'joint')
    text = W.text(W.prepare('P', root))
    assert 'joint * | Joint test joint' in text and 'F_A' in text and '7.77' not in text and p not in text
    answer = {'s1': ANSWER['s1'] | {'tests': {'joint': {'scalars': {'statistic': 'F_A', 'p': 'P_A'}, 'basis': 'stored joint test'}}}}
    rows, fit = compared(root, answer)
    assert fit['result'] == result and fit['judged_on'] == 'joint or difference tests' and rows['p0']['outcome'] == 'no published significance'


def test_test_links_are_checked(root):
    with_tests(root, 'joint', 'other')
    undrafted = links_of(root, ANSWER)
    assert undrafted['status'] == 'needs_review' and V.problems(undrafted, root) == []
    side = {'model_id': 'm', 'result_set_id': 's1', 'expression': '_b[treated]'}
    for answer, message in (({'scalars': {'statistic': None, 'p': 'P_NONE'}, 'basis': 'stored joint test'}, 'no stored scalar P_NONE'),
                            ({'difference': [side, side | {'expression': '_b[none]'}], 'basis': 'slope difference'}, 'no such term: none'),
                            ({'difference': [side, side | {'result_set_id': 's9'}], 'basis': 'slope difference'}, 'no stored estimate for m/s9'),
                            ({'difference': [side], 'basis': 'slope difference'}, 'is not valid'),
                            ({'scalars': {'statistic': None, 'p': 'N'}}, 'None')):
        links = links_of(root, {'s1': ANSWER['s1'] | {'tests': {'joint': answer, 'other': {'no_counterpart': 'not computed by the cell'}}}})
        assert any(message in e for e in V.problems(links, root)), message
    links['fits'][0].pop('tests')
    assert any('tests differ' in e for e in V.problems(links, root))


def test_difference_between_two_fits():
    fit = lambda b, se: {'terms': {'x': {'b': b, 'se': se, 't': None, 'p': None, 'df': 50}}, 'matrices': {}, 'scalars': {}}
    fits = {('a', '1'): fit(1.0, .3), ('b', '1'): fit(3.0, .4)}
    link = {'scalars': None, 'difference': [{'model_id': m, 'result_set_id': '1', 'expression': '_b[x]'} for m in 'ab']}
    got = C.value_of_test(link, None, lambda m, s: fits.get((m, s)))
    assert got['b'] == -2 and got['t'] == pytest.approx(-4) and got['p'] < .001
    assert C.value_of_test(link, None, lambda m, s: None) is None


def with_reading(root, p='0.3000', clean=True, **change):
    """A second reading of the same regression, stored in its own cell."""
    run = root / E.RUNS / 'P/c2'
    run.mkdir(parents=True, exist_ok=True)
    text = (root / E.RUNS / 'P/c1/estimates.tsv').read_text().replace('tables/t1\tm1', 'tables/t2\talt').replace('0.0123', p)
    (run / 'estimates.tsv').write_text(text)
    (run / 'state.json').write_text(json.dumps({'clean': clean}))
    reading = {'reading': 'adds office effects', 'source': 'The table notes list them.', 'cell_id': 'c2', 'table': 'tables/t2', 'estimate': 'alt'}
    fit, answer = next(iter(ANSWER.items()))
    return {fit: answer | {'alternatives': [reading | change]}}


@pytest.mark.parametrize('p, clean, depends', [('0.3000', True, 'yes'), ('0.0200', True, 'no'), ('0.3000', False, 'not rerun')])
def test_other_reading_is_judged_beside_the_main_verdict(root, p, clean, depends):
    _, fits = compared(root, with_reading(root, p, clean), lambda m: m.update(specifications=SPEC))
    assert fits['result'] == 'pass' and fits['depends_on_reading'] == depends
    assert fits['other_readings'].startswith('adds office effects: ' + {'yes': 'fail', 'no': 'pass', 'not rerun': 'not rerun'}[depends])


def test_regression_with_one_reading_has_no_reading_fields(root):
    assert 'other_readings' not in compared(root, change=lambda m: m.update(specifications=SPEC))[1]


@pytest.mark.parametrize('change, message', [
    ({'estimate': 'gone'}, 'no stored estimate gone'), ({'expressions': {'p0': '_b[missing]'}}, 'no such term'),
    ({'expressions': {'p4': '_b[lev]'}}, 'not linked research-interest rows'),
    ({'cell_id': 'c1', 'table': 'tables/t1', 'estimate': 'm1'}, 'this is the main estimate')])
def test_unusable_readings_are_rejected(root, change, message):
    assert any(message in e for e in V.problems(links_of(root, with_reading(root, **change)), root))


def test_reading_must_say_where_the_paper_supports_it(root):
    assert V.problems(links_of(root, with_reading(root, source='')), root)


def test_cells_of_other_readings_are_rerun(root):
    links = links_of(root, with_reading(root))
    path = root / 'output/reviews/links/P.json'
    path.parent.mkdir(parents=True, exist_ok=True)
    book = root / 'output/reproductions/packages/P/attempt_01/stata.ipynb'
    cells = json.loads(book.read_text())
    cells['cells'].append({'cell_type': 'code', 'id': 'c2', 'source': CODE.replace('t1', 't2')})
    book.write_text(json.dumps(cells))
    assert {j[2] for j in E.jobs_for(['P'], root)} == {'c1'}
    assert {j[2] for j in E.jobs_for(['P'], root, links['fits'][0]['alternatives'])} == {'c1', 'c2'}
    path.write_text(json.dumps(links))
    assert {j[2] for j in E.jobs_for(['P'], root)} == {'c1', 'c2'}
