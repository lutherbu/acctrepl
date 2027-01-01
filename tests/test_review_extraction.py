"""Layouts and damage that the extraction review must read, and errors that it must catch."""
import copy
import json
from pathlib import Path

import pytest

from scripts import review_extraction as X, review_position as P


def cell(text):
    digits = X.digits(text)
    value = float(digits)
    return {'text': text, 'value': -value if text.strip(' (').startswith(('−', '-')) else value}


def record(rows, sample_size=None, columns=('(1)',)):
    """One model with one result set per column; a row is (label, focal, [(estimate, t), ...])."""
    evidence = [{'page': 1, 'quote': 'Standard errors are clustered by firm'}]
    sets = [{'result_set_id': f's{n}', 'label': c, 'parameter_order': [f'p{i}' for i in range(len(rows))], 'significance_legend': [],
             'test_context': None, 'locations': [{'table': 'Table 1', 'panel': None, 'columns': [c], 'page_begin': 1, 'page_end': 1}]}
            for n, c in enumerate(columns)]
    variables = [{'variable_id': f'v{i}', 'name': label, 'is_research_interest': focal, 'results': [
        {'result_set_id': f's{n}', 'parameter_id': f'p{i}', 'label': label, 'variable_ids': [f'v{i}'], 'estimate_kind': 'coefficient',
         'estimate_multiplier': 1, 'standard_error_multiplier': 1, 'evidence': [], 'reported': {
             'estimate': cell(b), 'statistic': {'kind': 't', 'cell': cell(t)}, 'standard_error': None, 'p_value': None,
             'significance_marker': None}} for n, (b, t) in enumerate(values)]} for i, (label, focal, values) in enumerate(rows)]
    return {'paper_id': 'P', 'models': [{
        'model_id': 'm', 'model_role': 'baseline', 'independent_variables': variables, 'result_sets': sets, 'locations': sets[0]['locations'],
        'sample_size': sample_size, 'dependent_variable': {'name': 'ROA', 'evidence': []}, 'specifications': {
            'standard_errors': {'status': 'reported', 'method': 'cluster_robust', 'cluster_groups': [['firm']], 'evidence': evidence},
            'fixed_effects': {'status': 'not_reported', 'groups': [], 'evidence': []}}}]}


ROWS = [('Treatment', True, [('0.125', '(2.31)'), ('−0.342', '(−4.05)')]), ('Size', False, [('0.561', '(3.13)'), ('0.478', '(2.98)')]),
        ('Leverage', False, [('−0.218', '(−1.97)'), ('−0.224', '(−2.02)')]), ('Growth', False, [('0.037', '(0.66)'), ('0.041', '(0.71)')])]
NOTE = '\nN 1,234 1,234\nStandard errors are clustered by firm. ROA is the outcome.'
WIDE = '''Table 1
(1) (2)
Treatment 0.125** -0.342***
(2.31) (-4.05)
Size 0.561*** 0.478***
(3.13) (2.98)
Leverage -0.218** -0.224**
(-1.97) (-2.02)
Growth 0.037 0.041
(0.66) (0.71)''' + NOTE


def review(text, rows=ROWS, **more):
    found = X.review(record(rows, 1234, ('(1)', '(2)'), **more), {'pages': [{'page': 1, 'text': text}]})
    return found, {(r['result_set_id'], r['check']): r['status'] for r in found if r['role'] == 'research interest'}


def test_ordinary_table_is_settled():
    found, focal = review(WIDE)
    assert set(focal.values()) == {X.VERIFIED} and len(focal) == 4
    assert not [r for r in found if r['status'] in X.OPEN]


def test_one_number_per_line():
    text = 'Table 1\n' + '\n'.join('\n'.join([label] + [b for b, _ in v] + [t for _, t in v]) for label, _, v in ROWS) + NOTE
    assert set(review(text)[1].values()) == {X.VERIFIED}


def test_lost_minus_glyph_is_learned():
    assert set(review(WIDE.replace('-', '\ufffd'))[1].values()) == {X.VERIFIED}


def test_minus_printed_as_a_leading_two():
    rows = [(a, f, [('−' + b.strip('−'), '(−' + t.strip('(−)') + ')') for b, t in v]) for a, f, v in ROWS]
    text = 'Table 1\n' + '\n'.join(f"{a} {' '.join('2' + b.strip('−') for b, _ in v)}\n{' '.join('(2' + t.strip('(−)') + ')' for _, t in v)}" for a, _, v in rows)
    assert set(review(text + NOTE, rows)[1].values()) == {X.VERIFIED}


def test_split_decimals_and_markdown():
    assert set(review(WIDE.replace('0.125**', '0 _._ 125 _**_').replace('0.561', '0 . 561'))[1].values()) == {X.VERIFIED}


def change(edit):
    rows = copy.deepcopy(ROWS)
    edit(rows)
    return review(WIDE, rows)


def test_changed_digit_is_caught():
    _, focal = change(lambda r: r[0][2].__setitem__(0, ('0.152', '(2.31)')))
    assert focal['s0', 'estimate'] != X.VERIFIED and focal['s1', 'estimate'] == X.VERIFIED


def test_flipped_sign_is_caught():
    _, focal = change(lambda r: r[0][2].__setitem__(0, ('−0.125', '(2.31)')))
    assert focal['s0', 'estimate'] == X.SIGN


def test_value_from_another_column_or_row_is_caught():
    for value in (('−0.342', '(−4.05)'), ('0.561', '(3.13)')):
        found, focal = change(lambda r: r[0][2].__setitem__(0, value))
        assert focal['s0', 'estimate'] != X.VERIFIED or any(r['check'] == 'column' for r in found)


def test_value_copied_from_the_next_column_is_flagged():
    """The t-statistic is right, so only the count of printed values gives the error away."""
    found, _ = change(lambda r: r[0][2].__setitem__(1, ('0.125', '(−4.05)')))
    assert {r['result_set_id'] for r in found if (r['check'], r['status']) == ('column', 'conflict')} == {'s0', 's1'}


def test_wrong_statistic_is_caught():
    _, focal = change(lambda r: r[0][2].__setitem__(0, ('0.125', '(2.13)')))
    assert focal['s0', 'statistic'] in (X.MISMATCH, X.MISSING)


def test_invented_and_dropped_controls_are_caught():
    found, _ = change(lambda r: r.append(('Dividend payer', False, [('0.777', '(5.55)'), ('0.888', '(6.66)')])))
    assert {r['status'] for r in found if r['label'] == 'Dividend payer'} == {X.MISSING}
    found, _ = change(lambda r: r.pop(2))
    assert any(r['check'] == 'unrecorded row' and 'Leverage' in r['note'] for r in found)


def test_wrong_sample_size_and_cluster_are_caught():
    source = record(ROWS, 1243, ('(1)', '(2)'))
    source['models'][0]['specifications']['standard_errors']['cluster_groups'] = [['country']]
    found = {r['check']: r['status'] for r in X.review(source, {'pages': [{'page': 1, 'text': WIDE}]}) if r['role'] == 'model'}
    assert found['sample size'] == X.MISSING and found['clustering'] != X.VERIFIED


def test_unreadable_page_is_not_called_an_error():
    _, focal = review('Table 1\nI £ 1 « 5 o\n3 q 9\nS ~ i')
    assert set(focal.values()) == {X.UNREADABLE}


def test_arithmetic_conflict():
    found, _ = change(lambda r: r[0][2].__setitem__(0, ('0.125', '(−2.31)')))
    assert any(r['check'] == 'sign of b and t' for r in found)


def anchored(text, field='estimate', **anchor):
    rows = [('Treatment', True, [('0.777', '(2.31)'), ('−0.342', '(−4.05)')]), *ROWS[1:]]
    given = record(rows, 1234, ('(1)', '(2)'))
    given['verification'] = {'fit_statistics': [], 'text_anchors': [
        {'model_id': 'm', 'result_set_id': 's0', 'parameter_id': 'p0', 'field': field, 'page': 1, 'line': None, 'image_only': False} | anchor]}
    found = X.review(given, {'pages': [{'page': 1, 'text': text}]})
    return next(r for r in found if r['result_set_id'] == 's0' and r['parameter_id'] == 'p0' and r['check'] == field)


def test_anchor_settles_only_what_the_line_shows():
    text = 'Table 1 appears here as an image.' + NOTE
    assert anchored(text)['status'] == X.UNREADABLE
    assert anchored(text + '\nappendix 0.777', line=text.count('\n') + 2)['status'] == X.VERIFIED
    assert anchored(text, line=1)['cause'] == 'the anchored line does not have it'
    assert anchored(text, image_only=True)['cause'] == X.IMAGE
    assert anchored(text + '\nappendix 0.777', image_only=True)['status'] == 'conflict'


def test_anchor_cannot_silence_a_sign_conflict():
    given = record([('Treatment', True, [('−0.125', '(2.31)'), ('−0.342', '(−4.05)')]), *ROWS[1:]], 1234, ('(1)', '(2)'))
    page = {'pages': [{'page': 1, 'text': WIDE}]}
    pick = lambda found: next(r['status'] for r in found if r['result_set_id'] == 's0' and r['parameter_id'] == 'p0' and r['check'] == 'estimate')
    before = pick(X.review(given, page))
    given['verification'] = {'fit_statistics': [], 'text_anchors': [{'model_id': 'm', 'result_set_id': 's0', 'parameter_id': 'p0',
                             'field': 'estimate', 'page': 1, 'line': 3, 'image_only': False}]}
    assert before == X.SIGN == pick(X.review(given, page))


CASES = Path(__file__).parent / 'fixtures/review_cases.json'


def test_settled_cases_stay_settled():
    """Outcomes settled in earlier rounds. Runs where the parsed papers are available; they are not in the repository."""
    root = Path(__file__).resolve().parents[1]
    cases, checked, wrong = json.loads(CASES.read_text())['cases'], 0, []
    for paper_id in sorted({c['paper_id'] for c in cases}):
        found, reading, error = X.load(root, root / f'output/models/records/{paper_id}.json')
        if error or reading is None:
            continue
        got = {(r['model_id'], r['result_set_id'], r['parameter_id'], r['check'], r['status']) for r in X.review(found, reading)}
        for c in (c for c in cases if c['paper_id'] == paper_id):
            checked += 1
            if (c['model_id'], c['result_set_id'], c['parameter_id'], c['check'], c['status']) not in got:
                wrong.append(c)
    if not checked:
        pytest.skip('parsed papers are not available')
    assert wrong == []


def test_pdf_check_settles_only_the_same_open_number():
    row = {'model_id': 'm', 'result_set_id': 's', 'parameter_id': 'p', 'check': 'p_value', 'recorded': '0.46', 'status': X.UNCLEAR}
    record = {'source_inputs': {'pdf': {'sha256': 'a'}}}
    number = {k: row[k] for k in ('model_id', 'result_set_id', 'parameter_id', 'check', 'recorded')}
    checks = {'pdf_sha256': 'a', 'numbers': [number]}
    status = lambda r, c: X.confirm([r], c, record)[0]['status']
    assert status(row, checks) == X.CONFIRMED
    assert status(row | {'recorded': '0.64'}, checks) == X.UNCLEAR            # the record changed after the check
    assert status(row, checks | {'pdf_sha256': 'b'}) == X.UNCLEAR             # another PDF was read
    assert status(row | {'status': X.VERIFIED}, checks) == X.VERIFIED and status(row, None) == X.UNCLEAR


def test_pdf_check_confirms_that_a_control_has_no_printed_coefficient():
    row = {'model_id': 'm', 'result_set_id': 's', 'parameter_id': None, 'label': 'Size', 'check': 'included', 'recorded': None, 'status': X.UNREADABLE}
    record = {'source_inputs': {'pdf': {'sha256': 'a'}}}
    reading = {'model_id': 'm', 'result_set_id': 's', 'parameter_id': None, 'item': 'Size', 'check': 'included', 'recorded': None}
    status = lambda r, *numbers: X.confirm([r], {'pdf_sha256': 'a', 'numbers': list(numbers)}, record)[0]['status']
    assert status(row, reading) == X.CONFIRMED
    assert status(row) == X.UNREADABLE                                        # nobody read it
    assert status(row | {'label': 'Leverage'}, reading) == X.UNREADABLE       # another control of the same column
    assert status(row | {'parameter_id': 'p', 'recorded': '0.12'}, reading) == X.UNREADABLE
    dash = row | {'label': None, 'note': 'Asset Growth', 'check': 'unrecorded row', 'status': X.UNCLEAR}
    assert status(dash, reading | {'check': 'unrecorded row', 'item': 'Asset Growth'}) == X.CONFIRMED
    assert status(dash, reading | {'check': 'unrecorded row', 'item': 'Industry q'}) == X.UNCLEAR


def on_page(rows, sideways=False, gap=80):
    """Numbers of a page as review_position reads them; a row lists its cells by column, None where the cell is empty."""
    spots = [(X.canonical(n), 200 + gap * c, 100 + 12 * i, True) for i, row in enumerate(rows) for c, n in enumerate(row) if n]
    return [(n, y, 700 - x, fine) for n, x, y, fine in spots] if sideways else spots


@pytest.mark.parametrize('sideways', [False, True])
@pytest.mark.parametrize('column, status', [('(1)', 'conflict'), ('(3)', X.VERIFIED)])
def test_value_of_a_row_with_an_empty_cell_is_checked_on_the_page(sideways, column, status):
    """The parsed row 'Treatment 0.125 0.342' does not show that column (1) is the empty one."""
    cells = [(None, '0.125', '0.342'), (None, '2.31', '4.05'), ('0.561', '0.478', '0.533'), ('3.13', '2.98', '3.01'),
             ('0.218', '0.224', '0.231'), ('1.97', '2.02', '2.05'), ('0.037', '0.041', '0.039'), ('0.66', '0.71', '0.69')]
    names = ['Treatment', 'Size', 'Leverage', 'Growth']
    text = 'Table 1\n(1) (2) (3)\n' + '\n'.join(f"{a} {' '.join(filter(None, cells[2 * i]))}\n{' '.join(f'({t})' for t in cells[2 * i + 1] if t)}"
                                                for i, a in enumerate(names)) + NOTE
    printed, own = {'(1)': (1, 0), '(3)': (2, 2)}[column]                        # column (1) was given the value of column (2)
    rows = [(a, not i, [(cells[2 * i][own if i else printed], f'({cells[2 * i + 1][own if i else printed]})')]) for i, a in enumerate(names)]
    pages = lambda page: on_page(cells, sideways)
    found = X.review(record(rows, 1234, (column,)), {'pages': [{'page': 1, 'text': text}]}, lambda *a: P.grade(*a, pages))
    assert [r['status'] for r in found if r['check'] == 'column on the page'] == [status]
    without = X.review(record(rows, 1234, (column,)), {'pages': [{'page': 1, 'text': text}]})
    assert not [r for r in without if r['check'] == 'column on the page']         # nothing is claimed without the PDF


def test_place_on_the_page_is_left_open_when_it_does_not_tell():
    rows = [(['0.561', '0.478', '0.533'], 2), (['0.218', '0.224', '0.231'], 2), (['0.037', '0.041', '0.039'], 2)]
    full = [('0.561', '0.478', '0.533'), ('0.218', '0.224', '0.231'), ('0.037', '0.041', '0.039')]
    row = ['0.125', '0.342']
    assert P.in_column(on_page([(None, '0.125', '0.342'), *full]), rows, row, 1) is True
    assert P.in_column(on_page([(None, '0.125', '0.342'), *full]), rows, row, 0) is False
    assert P.in_column(on_page(full), rows, row, 1) is None                                              # the row is not on the page
    assert P.in_column(on_page([(None, '0.125', '0.342'), *full, (None, '0.342', None)]), rows, ['0.342'], 0) is None     # printed twice
    stretched = [(n, x, y, y > 100) for n, x, y, _ in on_page([(None, '0.125', '0.342'), *full])]
    assert P.in_column(stretched, rows, row, 1) is None                                                  # words of a stretched line


def test_pages_are_read_only_from_the_pdf_of_the_record(tmp_path):
    fitz = pytest.importorskip('fitz')
    document = fitz.open()
    page = document.new_page()
    page.insert_text((100, 200), 'Size 0.561***')
    page.insert_text((300, 200), '(-2.98)')
    page.set_rotation(90)
    document.save(tmp_path / 'p.pdf')
    source = {'path': 'p.pdf', 'sha256': X.sha(tmp_path / 'p.pdf')}
    numbers = P.pages_of(tmp_path, {'source_inputs': {'pdf': source}})(1)
    assert [n[0] for n in numbers] == ['0.561', '2.98'] and abs(numbers[0][1] - numbers[1][1]) < 2       # turned with the page
    assert P.pages_of(tmp_path, {'source_inputs': {'pdf': source | {'sha256': 'x'}}}) is None
    assert P.pages_of(tmp_path, {'source_inputs': {'pdf': source | {'path': 'q.pdf'}}}) is None
