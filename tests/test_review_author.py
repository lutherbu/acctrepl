"""Packages without a rerun and author scripts: their estimates in the form the comparison expects."""
import hashlib
import json

import pytest

from scripts import review_author as A
from scripts import review_execution as E
from scripts.estimate_capture import captured_names

TABLE = '''="",="(1)",="(2)"
="",="Levels, all firms",="Changes"
="",="b/p",="b/p"
="CFO, t-1",="-0.016",=""
="",="(0.200)",=""
="Size",="1.240***",="0.500"
="",="(0.000)",="(0.310)"
="Observations",="1,234",="1200"
="Adjusted R-squared",="0.030",="0.020"
="Standard errors clustered by firm."
'''


def test_stored_table_keeps_commas_and_empty_cells(tmp_path):
    (tmp_path / 't.csv').write_text(TABLE)
    one, two = E.stored_table(tmp_path / 't.csv')
    assert one['title'] == 'Levels, all firms' and one['order'] == ['CFO, t-1', 'Size'] and two['order'] == ['Size']
    assert one['terms']['Size'] == {'b': 1.24, 'se': None, 't': None, 'p': 0, 'df': None}
    assert one['scalars'] == {'N': 1234, 'r2_a': .03}
    (tmp_path / 'd.csv').write_text('="",="N",="mean"\n="x",="5",="1.2"\n')
    assert E.stored_table(tmp_path / 'd.csv') == [] and E.stored_table(tmp_path / 'missing.csv') == []


def test_author_script_is_captured_after_each_estimation_command():
    code = 'use "Table 3.dta", clear\nqui reg y x ///\n    i.year, r\n* reg y x\nregister\npoisson n x\n'
    lines = A.with_capture(code, 'e.tsv', 'ado').split('\n')
    calls = [i for i, x in enumerate(lines) if 'review_capture' in x]
    assert len(calls) == 2 and lines[calls[0] - 1] == '    i.year, r' and 'line_2' in lines[calls[0]] and 'line_6' in lines[calls[1]]
    assert [x for x in lines if 'review_capture' not in x and 'adopath' not in x] == code.split('\n')


def test_printed_tables_give_the_largest_p_that_rounding_allows(tmp_path):
    (tmp_path / 'result').mkdir()
    (tmp_path / 'result/t.tex').write_text('b & -0.0588*** \\\\\n & (0.021) \\\\\noreo\\_ratio & 0.0975 \\\\\n & (0.097) \\\\\nObservations & 310,499 \\\\\n')
    fit, = A.printed(tmp_path)
    assert fit['order'] == ['b', 'oreo_ratio'] and fit['scalars'] == {'N': 310499}
    assert fit['terms']['b']['b'] == -.0588 and .0051 < fit['terms']['b']['p'] < .01


def test_listed_figures_become_one_estimate_per_prefix():
    metric = lambda name, value: {'id': name, 'label': f'Table 3: Size {"coefficient" if name.endswith("_B") else ""}'.strip(), 'observed': value}
    fit, = A.listed([metric('T3_C1_B', 2.0), metric('T3_C1_SE', 1.0), metric('T3_C1_N', 500), metric('T3_C1_CLUSTERS', 50), metric('other', 1)])
    assert fit['name'] == 't3_c1' and fit['scalars'] == {'N': 500, 'N_clust': 50}
    assert fit['terms']['Size']['t'] == 2 and fit['terms']['Size']['p'] == pytest.approx(.0511, abs=.001)


@pytest.fixture
def author(tmp_path):
    folder = tmp_path / A.PACKAGES / 'P'
    (folder / 'work').mkdir(parents=True)
    (folder / 'work/T3.do').write_text('use "Table 3.dta"\nreg y x\n')
    (folder / 'work/Table 3.dta').write_text('data')
    (folder / 'report.json').write_text(json.dumps({'comparison': {'metrics': []}}))
    record = {'models': [{'model_id': 'm', 'result_sets': [{'result_set_id': 's', 'label': 'Table 3, column 1'}]}]}
    (tmp_path / 'output/models/records').mkdir(parents=True)
    (tmp_path / 'output/models/records/P.json').write_text(json.dumps(record))

    def write(**local):
        stages = [{'id': i, 'language': 'stata', 'script': 'work/T3.do'} for i in ('T1', 'T3')]
        (folder / 'local_inputs.json').write_text(json.dumps({'stages': stages} | local))
        return tmp_path
    return write


def test_author_package_reruns_only_with_all_its_data(author):
    root = author()
    folder, fits, cells = E.fits_of('P', root)
    assert fits[0]['cell_id'] == 'T3' and not fits[0]['stored'] and set(cells) == {'T1', 'T3'}
    assert [f.name for f in E.data_files(cells['T3'], folder)] == ['Table 3.dta']
    _, fits, cells = E.fits_of('P', author(local_input_files=[{'path': 'x'}]))
    assert not cells and fits[0]['stored'] and fits[0]['blocked_reason'] == 'the execution package keeps no estimates'


def test_captured_names(tmp_path):
    (tmp_path / 'c.tsv').write_text('format\t1\nfit\ttables/a\tm1\t1\nfit\ttables/b\tm2\t1\nmissing\ttables/a\tm3\t2\n')
    assert captured_names(tmp_path / 'c.tsv', 'tables/a') == ['m1'] and captured_names(tmp_path / 'none.tsv', 'tables/a') == []


LOG = '''. cluster2 y x1 x2 if group==1, fcluster(firm) tclu
> ster(quarter)

Linear regression with 2D clustered SEs                Number of obs =    5,878
                                                       F( 93,    20) =       .
Number of clusters (firm) =     1129                   R-squared     =  0.5167
           y | Coefficient  Std. err.      t    P>|t|     [95% conf. interval]
-------------+----------------------------------------------------------------
          x1 |   2.000000   1.0000000     2.00   0.059    -.0860000    4.086000
          x2 |          0  (omitted)
          x3 |   .2290043          .        .       .            .           .
. display "__TARGET_T3C1_COMPLETE__"
__TARGET_T3C1_COMPLETE__
. regress y x1
      Source |       SS           df       MS      Number of obs   =        74
          x1 |  -1.500000   .5000000    -3.00   0.004    -2.500000   -.5000000
'''


def test_private_log_is_read_by_its_recorded_checksum(author):
    root = author(local_input_files=[{'path': 'x'}])
    folder, place = root / A.PACKAGES / 'P', root / A.LOGS / 'P/attempts/a01'
    place.mkdir(parents=True)
    (place / 'changed.log').write_text(LOG + 'later edit\n')
    report = lambda: (folder / 'report.json').write_text(json.dumps({'comparison': {'metrics': []}, 'artifacts': [
        {'kind': 'native_result_log', 'sha256': hashlib.sha256(LOG.encode()).hexdigest()}]}))
    report()
    assert A.stored(folder) == []                                  # a log with another checksum is not evidence
    A.private_log.cache_clear()
    (place / 'run.log').write_text(LOG)
    first, second = A.stored(folder)
    assert first['name'] == 'T3C1' and first['title'] == 'Table 3, column (1)' and first['scalars'] == {'N': 5878, 'r2': .5167}
    assert first['macros']['cmdline'] == 'cluster2 y x1 x2 if group==1, fcluster(firm) tcluster(quarter)'
    assert first['order'] == ['x1', 'x3'] and first['terms']['x1']['p'] == pytest.approx(.0593, abs=.0001) and first['terms']['x3']['p'] is None
    assert second['name'].startswith('line_') and second['terms']['x1']['t'] == -3
    _, fits, _ = E.fits_of('P', root)
    assert fits[0]['stored'] and fits[0]['blocked_reason'] is None
