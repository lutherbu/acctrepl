"""The three result files: statistics, models and papers, with the original period and the longer sample side by side."""
import json
from pathlib import Path

import pytest

from review import review, review_tables as T

ROOT = Path(__file__).resolve().parents[1]
FIT = {'paper_id': 'P', 'model_id': 'm', 'result_set_id': 'a', 'result': 'pass', 'reproduced_n': '100', 'clustering in paper': 'firm'}
LONG = {'paper_id': 'P', 'model_id': 'm', 'result_set_id': 'a', 'status': 'extended_full', 'in_longer_period': 'fail', 'change': 'lost', 'extended_n': '150',
        'original_n': '100', 'added_n': '50', 'against_reproduction': 'different conclusion', 'note': ''}
NUMBER = {'paper_id': 'P', 'model_id': 'm', 'result_set_id': 'a', 'parameter_id': 'x', 'label': 'X', 'research_interest': 'True', 'quantity': 'coefficient',
          'published': '1', 'reproduced': '1.1', 'outcome': 'pass', 'note': ''}


def test_a_regression_without_extension_has_blank_extended_columns():
    first, second = T.models([FIT, FIT | {'result_set_id': 'b'}], [LONG])
    assert (first['reproduced_verdict'], first['extended_verdict'], first['change'], first['extended_n'], first['clustering_paper']) == ('pass', 'fail', 'lost', '150', 'firm')
    assert second['reproduced_verdict'] == 'pass' and not any(v for k, v in second.items() if k.startswith(('extended', 'change', 'added', 'split')))


def test_every_statistic_keeps_its_row_and_gets_its_own_extended_value():
    rows = [NUMBER, NUMBER | {'quantity': 't', 'published': '2', 'reproduced': '2.2', 'outcome': ''}, NUMBER | {'result_set_id': 'b'}]
    longer = [NUMBER | {'extended': '1.3', 'extended_p': '.2', 'against_paper': 'fail: not significant', 'note': 'n'}, NUMBER | {'quantity': 't', 'extended': '1.2', 'note': ''}]
    b, t, other = T.statistics(rows, longer)
    assert (b['extended'], b['extended_verdict'], b['extended_note'], t['statistic'], t['extended'], t['extended_verdict']) == ('1.3', 'fail: not significant', 'n', 't', '1.2', '')
    assert other['extended'] == '' and other['reproduced'] == '1.1'
    with pytest.raises(ValueError, match='no original row'):
        T.statistics(rows[:1], longer)


def test_a_blocked_package_covers_its_regressions_but_an_unknown_extension_is_an_error():
    stage = LONG | {'model_id': 'stage', 'result_set_id': 'stage', 'status': 'blocked', 'note': 'no data'}
    assert [(m['extended_status'], m['extended_note'], m['extended_verdict']) for m in T.models([FIT], [stage])] == [('blocked', 'no data', '')]
    for longer in ([stage | {'status': 'extended_full'}], [LONG, stage]):
        with pytest.raises(ValueError, match='not one of its regressions'):
            T.models([FIT], longer)


def test_writing_some_papers_keeps_the_others(tmp_path):
    def write(*papers, current=('P', 'Q')):
        review.save(tmp_path / 'steps/fits.csv', [FIT | {'paper_id': p} for p in papers])
        review.save(tmp_path / 'steps/numbers.csv', [NUMBER | {'paper_id': p} for p in papers])
        review.save(tmp_path / 'steps/extended_fits.csv', [LONG | {'paper_id': p} for p in papers])
        T.write(tmp_path, tmp_path / 'steps', [], lambda p: '', set(current))
        return [[r['paper_id'] for r in T.read(tmp_path / path)] for path in T.TABLES.values()]
    assert write('P', 'Q') == [['P', 'Q']] * 3
    assert write('Q') == [['P', 'Q']] * 3
    assert write('Q', current=['Q']) == [['Q']] * 3
    paper = T.read(tmp_path / T.TABLES['papers'])[0]
    assert (paper['reproduced_pass'], paper['extended_models'], paper['extended_fail'], paper['lost'], paper['held']) == ('1', '', '1', '1', '0')


def test_a_paper_reviewed_without_its_private_extension_keeps_the_extended_columns(tmp_path):
    steps = {'fits': [FIT], 'numbers': [NUMBER], 'extended_fits': [LONG], 'extended_numbers': [NUMBER | {'extended': '1.3', 'against_paper': 'fail: not significant', 'note': 'n'}]}
    for name, rows in steps.items():
        review.save(tmp_path / f'steps/{name}.csv', rows)
    T.write(tmp_path, tmp_path / 'steps', [], lambda p: '', {'P'})
    before = [T.read(tmp_path / path) for path in T.TABLES.values()]
    for name in ('extended_fits', 'extended_numbers'):
        (tmp_path / f'steps/{name}.csv').unlink()
    review.save(tmp_path / 'steps/numbers.csv', [NUMBER | {'reproduced': '1.2'}])
    T.write(tmp_path, tmp_path / 'steps', [], lambda p: '', {'P'})
    (number,), (model,), (paper,) = (T.read(tmp_path / path) for path in T.TABLES.values())
    assert number == before[0][0] | {'reproduced': '1.2'} and [model] == before[1] and [paper] == before[2]


def test_published_files_agree_with_each_other():
    statistics, models, papers = (T.read(ROOT / path) for path in T.TABLES.values())
    assert len({T.key(m) for m in models}) == len(models) and len({T.key(s, 'parameter_id', 'statistic') for s in statistics}) == len(statistics)
    assert {T.key(s) for s in statistics} <= {T.key(m) for m in models} and [p['paper_id'] for p in papers] == sorted({m['paper_id'] for m in models})
    for p in papers:
        mine = [m for m in models if m['paper_id'] == p['paper_id']]
        assert int(p['models']) == len(mine) and int(p['reproduced_pass']) == sum(m['reproduced_verdict'] == 'pass' for m in mine)
        assert int(p['extended_pass'] or 0) == sum(m['extended_verdict'] == 'pass' for m in mine) and p['doi']
        report = ROOT / T.EXTENSIONS / p['paper_id'] / 'report.json'
        assert p['extended_outcome'] == (json.loads(report.read_text())['outcome'] if report.is_file() else '')
    assert all(m['extended_status'] in T.EXTENDED for m in models if m['extended_verdict'] or m['extended_n'])
