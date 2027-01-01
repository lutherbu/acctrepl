"""The match rule and the comparison arithmetic of the script-based review."""
import json
import math

import pytest

from review import review_compare as C
from review import review
from review.review import far_off

ONE = C.check_rules({'p': [0.1], 'coef_tolerance': None})
MANY = C.check_rules({'p': [0.05, 0.01, 0.1]})


def judge(p, b, reproduced_p, rules, ratio=1.0, sign=1):
    return C.judge((p, p, 't'), sign, {'b': b, 'p': reproduced_p}, ratio, rules)[0]


@pytest.mark.parametrize('rules', [{}, {'p': 0.1}, {'p': []}, {'p': [10]}, {'p': [True]}, {'p': [0.1], 'coef_tolerance': 0},
                                   {'p': [0.1], 'tolerance': 0.1}])
def test_bad_rules_are_rejected(rules):
    with pytest.raises(ValueError):
        C.check_rules(rules)


def test_rules_are_sorted():
    assert MANY == {'p': [0.01, 0.05, 0.1], 'coef_tolerance': None}


@pytest.mark.parametrize('published, b, reproduced, outcome', [
    (0.001, 1, 0.099, 'pass'), (0.09, 1, 0.0001, 'pass'), (0.001, 1, 0.1, 'fail: not significant'),
    (0.001, -1, 0.001, 'fail: opposite direction'), (0.001, -1, 0.5, 'fail: opposite direction, not significant'),
    (0.4, 1, 0.5, 'insignificant in both'), (0.4, 1, 0.01, 'insignificant in paper, significant in reproduction')])
def test_one_cutoff(published, b, reproduced, outcome):
    assert judge(published, b, reproduced, ONE) == outcome


@pytest.mark.parametrize('published, reproduced, outcome', [
    (0.001, 0.009, 'pass'), (0.001, 0.02, 'fail: weaker p range'), (0.03, 0.001, 'pass'), (0.03, 0.049, 'pass'),
    (0.03, 0.06, 'fail: weaker p range'), (0.07, 0.09, 'pass'), (0.07, 0.2, 'fail: not significant')])
def test_same_or_better_range(published, reproduced, outcome):
    assert judge(published, 1, reproduced, MANY) == outcome


def test_coefficient_tolerance():
    rules = C.check_rules({'p': [0.1], 'coef_tolerance': 0.1})
    assert judge(0.01, 1, 0.01, rules, ratio=1.1) == 'pass'
    assert judge(0.01, 1, 0.01, rules, ratio=0.89) == 'fail: coefficient size'
    assert judge(0.01, 1, 0.2, rules, ratio=1.0) == 'fail: not significant'


def test_negative_published_sign():
    assert judge(0.01, -2, 0.01, ONE, sign=-1) == 'pass'
    assert judge(0.01, 2, 0.01, ONE, sign=-1) == 'fail: opposite direction'


def test_borderline_when_rounding_crosses_a_cutoff():
    assert C.judge((0.095, 0.105, 't'), 1, {'b': 1, 'p': 0.01}, 1, ONE)[1]
    assert not C.judge((0.001, 0.002, 't'), 1, {'b': 1, 'p': 0.01}, 1, ONE)[1]


def row(estimate='0.50', se=None, stat=None, p=None, marker=None, test=None, kind='t'):
    cell = lambda t: t and {'text': t, 'value': float(t.strip('()<').replace('−', '-'))}
    return {'result': {'reported': {
        'estimate': cell(estimate), 'standard_error': cell(se), 'statistic': stat and {'kind': kind, 'cell': cell(stat)},
        'p_value': p and cell(p) | {'relation': 'lt' if '<' in p else 'eq'}, 'significance_marker': marker},
        'estimate_kind': 'coefficient', 'estimate_multiplier': 1, 'standard_error_multiplier': 1, 'test': test}}


LEGEND = {'significance_legend': [{'marker': '*', 'p_threshold': .1}, {'marker': '**', 'p_threshold': .05}], 'test_context': None}


def test_published_p_order_of_sources():
    low, high, source = C.published_p(row(stat='(1.96)', p='0.90', marker='*'), LEGEND)
    assert source == 't' and low < 0.05 < high
    low, high, source = C.published_p(row(se='0.25', p='0.90'), LEGEND)
    assert source == 'b/SE' and 0.03 < low < 0.0455 < high < 0.06
    assert C.published_p(row(p='<0.01'), LEGEND) == (0, 0.01, 'printed p')
    assert C.published_p(row(marker='*'), LEGEND) == (.05, .1, 'stars')
    assert C.published_p(row(), LEGEND) == (.1, 1, 'no stars')
    assert C.published_p(row(), {'significance_legend': [], 'test_context': None}) is None


@pytest.mark.parametrize('printed, side, source', [
    (dict(estimate='0.001', se='0.001', marker='*'), 0, 'b/SE and stars'),                  # rounding allows p from 0.003 to 0.74
    (dict(estimate='0.001', se='0.001'), 1, 'b/SE and no stars'),
    (dict(estimate='0.012', se='0.007', marker='**'), 0, 'b/SE and stars'),                 # the star settles the cutoff, not its own range
    (dict(stat='1.6', p='0.11', marker='*'), 1, 't and printed p'),
    (dict(stat='1.6', p='0.10', marker='*'), 0, 't and stars'),
    (dict(stat='3.00'), 0, 't')])                                                           # nothing open, so a missing star is ignored
def test_printed_p_and_stars_decide_what_rounding_leaves_open(printed, side, source):
    low, high, used = C.published_p(row(**printed), LEGEND, cutoffs=[.1])
    assert used == source and (low >= .1 if side else high <= .1) and low < high
    wide = C.published_p(row(**printed), LEGEND)
    assert wide[0] <= low and high <= wide[1] and wide[2] in ('b/SE', 't')


def test_one_sided_p_is_doubled_but_t_is_not():
    one = {'sidedness': 'one-sided'}
    assert C.published_p(row(p='0.040', test=one), LEGEND)[1] == pytest.approx(0.081)
    assert C.published_p(row(stat='1.645', p='0.05', test=one), LEGEND)[2] == 't'


def captured():
    return {'terms': {'a': {'b': 2.0, 'se': 1.0, 't': 2.0, 'p': .05, 'df': 100}, 'c': {'b': 1.0, 'se': 1.0, 't': 1.0, 'p': .3, 'df': 100}},
            'order': ['a', 'c'], 'V': {'a': [1.0], 'c': [0.5, 1.0]}, 'scalars': {}, 'matrices': {}}


def test_linear_expressions():
    assert C.linear('_b[a] - 2*_b[eq:c]/4') == {'a': 1, 'eq:c': -.5}
    for bad in ('_b[a]*_b[c]', '3', '_b[a]+0.2', '', '_b[a]/_b[c]', 'exp(_b[a])'):
        with pytest.raises(ValueError):
            C.linear(bad)


def test_sum_uses_the_covariance():
    value = C.value_of('_b[a] + _b[c]', captured())
    assert value['b'] == 3 and value['se'] == pytest.approx(math.sqrt(3))
    value = C.value_of('_b[a] - _b[c]', captured())
    assert value['b'] == 1 and value['se'] == pytest.approx(1)


def test_single_term_keeps_its_p_and_flips_its_t():
    assert C.value_of('_b[a]', captured()) == {'b': 2, 'se': 1, 't': 2, 'p': .05, 'df': 100}
    assert C.value_of('-1*_b[a]', captured())['t'] == -2
    assert C.value_of('_b[missing]', captured()) is None


def test_agreement_at_printed_precision():
    assert C.agree({'text': '0.12', 'value': .12}, 1, .1249)
    assert not C.agree({'text': '0.12', 'value': .12}, 1, .1251)
    assert C.agree({'text': '12.0', 'value': 12.0}, 100, .1204)


def test_unit_factor_needs_most_rows():
    rows = [{'quantity': 'coefficient', 'published': 1, 'ratio': r} for r in (100, 95, 130, 90)]
    assert C.unit_factor(rows) == 100
    assert C.unit_factor([dict(r, ratio=1.2) for r in rows]) is None


def fit(command='reghdfe y x, absorb(industry_year) vce(cluster gvkey)', **macros):
    return {'macros': {'cmdline': command} | macros, 'scalars': {'N': 500, 'r2': .3, 'r2_a': .25}, 'terms': {}, 'order': [], 'V': {}, 'matrices': {}}


def model(clusters=(), effects=()):
    return {'sample_size': 510, 'specifications': {
        'standard_errors': {'status': 'reported' if clusters else 'not_reported', 'cluster_groups': [list(clusters)]},
        'fixed_effects': {'status': 'reported' if effects else 'not_reported', 'groups': [[x] for x in effects]}}}


@pytest.mark.parametrize('clusters, command, labels, verdict', [
    (['firm'], 'regress y x, vce(cluster gvkey)', {}, 'same'),
    (['firm'], 'regress y x, vce(cluster sic2)', {}, 'different'),
    (['firm'], 'regress y x', {}, 'different'),
    (['firm'], 'regress y x, vce(cluster g1)', {'g1': ['Company identifier']}, 'same'),
    (['country-year'], 'regress y x, vce(cluster cy)', {'cy': ['group(iso3 issueyear)']}, 'same'),
    (['firm', 'year'], 'regress y x, vce(cluster gvkey fyear)', {}, 'same'),
    (['firm'], '', {}, 'unclear')])
def test_clustering(clusters, command, labels, verdict):
    assert C.specification(model(clusters), fit(command), labels)['clustering'][0] == verdict


@pytest.mark.parametrize('effects, command, verdict', [
    (['industry', 'year'], 'reghdfe y x, absorb(sic2 fyear)', 'same'),
    (['industry', 'year'], 'regress y x i.sic2 i.fyear', 'same'),
    (['industry', 'year'], 'reghdfe y x, absorb(industry_year)', 'finer groups in Stata'),
    (['country', 'industry'], 'reghdfe y x, absorb(sic2)', 'different'),
    (['industry'], 'mean x', 'unclear')])
def test_fixed_effects(effects, command, verdict):
    assert C.specification(model(effects=effects), fit(command))['fixed effects'][0] == verdict


def test_a_reading_of_the_code_settles_a_difference_until_the_code_changes(tmp_path):
    (tmp_path / 'build.sas').write_text('t = fyear;')
    cell = 'reghdfe y x, absorb(sic2 t)'
    reading = {'cell_id': 'c', 'check': 'fixed effects', 'paper': 'industry, year', 'stata': 'sic2 t', 'result': 'same',
               'reason': 't is the fiscal year', 'code_sha256': C.code_hash(cell, tmp_path)}
    file = tmp_path / C.SPECIFICATION_CHECKS
    file.parent.mkdir(parents=True)
    file.write_text(json.dumps({'papers': {'P': {'readings': [reading]}}}))
    saved = C.specification_readings(tmp_path, 'P', {'c': cell}, tmp_path)['c', 'fixed effects']
    assert C.with_reading('unclear', 'industry, year', 'sic2 t', saved) == 'same, read in the code'
    assert C.with_reading('same', 'industry, year', 'sic2 t', saved) == 'same'
    assert C.with_reading('different', 'industry, year, state', 'sic2 t', saved) == 'different'      # the record changed
    assert C.with_reading('different', 'industry, year', 'sic2 t', None) == 'different'
    assert not C.specification_readings(tmp_path, 'P', {'c': cell + ' vce(robust)'}, tmp_path)
    assert not C.specification_readings(tmp_path, 'Q', {'c': cell}, tmp_path)
    (tmp_path / 'build.sas').write_text('t = month;')
    assert not C.specification_readings(tmp_path, 'P', {'c': cell}, tmp_path)


def test_far_off_lists_passes_of_another_size():
    row = {'quantity': 'coefficient', 'research_interest': 'True', 'outcome': 'pass'}
    found = far_off([row | {'ratio': '25.9'}, row | {'ratio': '0.0352'}, row | {'ratio': '9.9'}, row | {'ratio': ''}, row | {'ratio': '0.0'},
                     row | {'ratio': '40', 'outcome': 'fail: not significant'}, row | {'ratio': '40', 'research_interest': 'False'}])
    assert [r['times'] for r in found] == ['26 times larger', '28 times smaller']


def test_queue_leaves_out_rounding_and_rows_without_a_printed_test(tmp_path, monkeypatch):
    fit = {'paper_id': 'P', 'model_id': 'm', 'result_set_id': 's', 'cell_id': 'c', 'result': 'pass'}
    changed = ["1 cells differ, last digit only, first ('5.892**', '5.891**')", "2 cells differ, largest relative difference 4.2e-07, first ('1', '2')",
               "7 cells differ, largest relative difference 0.031, first ('(0.113)', '(0.114)')", '9 rows published, 8 regenerated', '']
    row = {'paper_id': 'P', 'model_id': 'm', 'result_set_id': 's', 'research_interest': 'False', 'outcome': 'no published significance', 'note': ''}
    rows = [row | {'parameter_id': 'a', 'label': 'read', 'note': ''}, row | {'parameter_id': 'b', 'label': 'not read'},
            row | {'parameter_id': 'c', 'label': 'other row tested', 'note': C.UNTESTED_ROW},
            row | {'parameter_id': 'a', 'label': 'read, no value', 'outcome': 'no reproduced value'}]
    open_p = row | {'research_interest': 'True', 'borderline': 'True', 'published': '1', 'published_p_low': '0.05', 'published_p_high': '1',
                    'outcome': 'insignificant in both', 'published_p_source': 'b/SE'}
    rows += [open_p | {'parameter_id': 'd', 'label': 'text settles it'}, open_p | {'parameter_id': 'e', 'label': 'weakest star is 5%', 'published_p_source': 'no stars'},
             open_p | {'parameter_id': 'd', 'label': 'text disagrees', 'outcome': 'pass', 'published_p_high': '0.2'}]
    fits = [fit | {'table_difference': d} for d in changed] + [fit | {'table_difference': changed[2], 'table_difference_explained': 'processors'}]
    review.save(tmp_path / review.STEPS / 'fits.csv', fits + [fit | {'unit_factor': '0.01'}])
    review.save(tmp_path / review.STEPS / 'numbers.csv', rows)
    (tmp_path / review.OUT).mkdir(parents=True, exist_ok=True)
    reading = {'model_id': 'm', 'result_set_id': 's', 'parameter_id': 'a', 'check': 'significance', 'recorded': None}
    said = reading | {'parameter_id': 'd', 'recorded': 'insignificant'}
    (tmp_path / review.PDF_CHECKS).write_text(json.dumps({'papers': {'P': {'pdf_sha256': 'x', 'numbers': [reading, said]}}}))
    record = tmp_path / 'output/models/records/P.json'
    record.parent.mkdir(parents=True)
    monkeypatch.setattr(review, 'summary', lambda root, queue, size, closed: json.dumps(closed))
    def left(pdf, tolerance=None):
        (tmp_path / review.OUT / 'rules_used.json').write_text(json.dumps({'p': [.1], 'coef_tolerance': tolerance}))
        record.write_text(json.dumps({'source_inputs': {'pdf': {'sha256': pdf}}}))
        review.step_queue(tmp_path)
        return sorted(r['found'] or r['item'] for r in review.read(tmp_path / review.OUT / 'queue.csv'))
    kept = changed[2:4] + ['not read', 'read, no value', 'p between 0.05 and 0.2']
    assert left('x') == sorted(kept)
    assert json.loads((tmp_path / review.OUT / 'summary.md').read_text()) == {'rounding': 2, 'explained': 1, 'units': 1, 'no test': 2, 'text': 1, 'unmarked': 1}
    assert left('x', tolerance=.5) == sorted(kept + ['0.01'])
    assert left('another PDF') == sorted(kept + ['read', 'p between 0.05 and 1'])


def auxiliary(pid, label, text):
    return {'id': pid, 'role': 'auxiliary', 'cells': {'estimate': {'text': text, 'value': float(text)}},
            'result': {'label': label, 'estimate_multiplier': 1}}


def test_fit_statistics_match_like_with_like():
    rows = [auxiliary('a', 'Adjusted R2 (%)', '25.0'), auxiliary('n', 'Observations', '510')]
    base = {'model_id': 'm', 'result_set_id': 's'}
    found = {r['quantity']: r for r in C.fit_statistics(rows, model(), fit(), base)}
    assert found['R2 (adjusted)']['published'] == .25 == found['R2 (adjusted)']['reproduced'] and found['N']['reproduced'] == 500
    typed = {('m', 's', 'f'): {'kind': 'r2', 'scale': 1}}
    found = C.fit_statistics([auxiliary('f', 'Fit', '0.30')], model(), fit(), base, typed)
    assert found[0]['quantity'] == 'R2 (plain)' and found[0]['reproduced'] == .3


def named(pid, name='IR', **cells):
    return row(**cells) | {'id': pid, 'role': True, 'name': name}


def test_missing_stars_say_nothing_about_an_untested_row():
    before, after, change = named('before'), named('after'), named('change', stat='2.68', marker='*')
    assert C.untested_rows([before, after, change]) == {'before', 'after'}
    assert C.untested_rows([before, after]) == set()                                   # no tests at all: stars decide
    assert C.untested_rows([named('other', name='SIZE'), change]) == set()             # another variable: a missing star counts
    assert C.untested_rows([before, named('after', marker='*'), change]) == set()      # stars also mark untested rows


def test_group_means_take_their_test_from_the_group_itself(tmp_path):
    def block(name, sub, *lines):
        return [f'fit\tt{name}\t{name}\t1', 'macro\tcmd: estpost', f'macro\tsubcmd: {sub}', *lines]
    text = [*block('ci', 'ci', 'b\t\tpost\t.1045750287683118', 'matrix\tse\t\tpost\t.05946202121358965', 'matrix\tcount\t\tpost\t3'),
            *block('tt', 'ttest', 'b\t\tpost\t.03', 'matrix\tmu_1\t\tpost\t.135', 'matrix\tN_1\t\tpost\t10',
                   'matrix\tmu_2\t\tpost\t.1045750287683118', 'matrix\tN_2\t\tpost\t3')]
    (tmp_path / 'estimates.tsv').write_text('\n'.join(text) + '\n')
    fit = C.execution.parse(tmp_path / 'estimates.tsv')['ttt'][0]
    found = C.value_of('_b[mu_2:post]', fit)
    assert found['df'] == 2 and math.isclose(found['t'], 1.7587, abs_tol=1e-4) and math.isclose(found['p'], 0.2207, abs_tol=1e-4)
    assert C.value_of('_b[mu_1:post]', fit)['p'] is None                               # no estimate for that group
