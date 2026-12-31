"""Controller integration without real licensed files or native executions."""
from pathlib import Path
from types import SimpleNamespace

import pytest

from scripts import extended_replication_runs as ext
from scripts import extended_deposit_replay as replay


PID = 'W3121551309'
SID = 'h1_alpha / table4_model3'
TABLE = 'tables/table4_model3.csv'
STATA = 'import sas using "data/insider_trades.sas7bdat", clear\nregress y x\n'
OUTPUT = 'est store h1_alpha\nesttab h1_alpha using "' + TABLE + '", replace\n'
MARKER = 'display "EXT_SAMPLE s1 `original\' `added\' `last\'"\n'


def put(base, name, text):
    ext.write_bytes(base / name, text.encode())
    return ext.sha(base / name)


@pytest.fixture
def case(tmp_path, monkeypatch):
    root = tmp_path / 'repository'
    base = root / '.local/runs/extended_replications'
    job = base / 'years_5/paper' / PID
    work = job / 'work'
    prior = root / 'original'
    sas_root = tmp_path / 'library'
    source = sas_root / 'toy/a.sas7bdat'
    put(sas_root, 'toy/a.sas7bdat', 'synthetic local input')
    monkeypatch.setattr(ext, 'ROOT', root)
    monkeypatch.setattr(ext, 'BASE', base)
    monkeypatch.setattr(ext, 'source_checks', lambda *_: None)
    monkeypatch.setattr(replay, 'environment', lambda: (
        sas_root, {'sas': ['/usr/bin/false'], 'stata': ['/usr/bin/false']}, []))
    monkeypatch.setattr(replay, 'resolved', lambda *_: [source])
    originals = {'build.sas': ("%let tr0='01jan2001'd;\n%let tr1='30jun2012'd;\n"
                               "data out.insider_trades; where TRANDATE >= &tr0 and TRANDATE <= &tr1; run;\n"),
                 'stata_run.do': STATA + OUTPUT}
    codes = {'work/' + f: {'path': 'original/' + f, 'sha256': put(prior, f, v)}
             for f, v in originals.items()}
    ext.write(prior/'outcome.json', {'files': {TABLE: put(prior, TABLE, 'old,N\n1,3\n')}})
    put(work, 'build.sas', originals['build.sas'].replace('2012', '2017'))
    put(work, 'stata_run.do', STATA + MARKER + OUTPUT)
    put(work, 'scratch/coverage.txt', 'Synthetic coverage through 2017')
    scope = {'scope_id': SID, 'table': TABLE, 'cell': None, 'worked': True, 'previous_note': None}
    sample = {'sample_id': 'insider_trades', 'sample_period': {'begin': 2001, 'end': 2012}}
    task = dict(route='author_deposit', phase='paper', years=5, paper_id=PID,
                scopes=[scope], samples=[sample], title='Synthetic', doi='mock',
                hashes={}, sources={'predecessor': 'original/outcome.json'}, base_code=codes,
                prior_gaps=[], skill_files={})
    ext.write(job/'task.json', task)
    ext.write(job/'identity.json', {'task_sha256': ext.sha(job/'task.json'), 'skill_files': {}})
    ext.write(job/'worker.json', dict(ext.WORKER, agent='fresh_worker'))
    draft = dict(paper_id=PID, years=5, sources_checked=['toy/a'], analyses=[ext.initial_row(scope, 1)])
    ext.write(job/'draft.json', draft)
    bind = dict(scope_id=SID, key='s1', sample_id='insider_trades', original_begin='2001-01-01',
                original_end='2012-06-30', supported_end='2017-06-30',
                basis='Table 4 fitted outcome y', count_unit='trade',
                table=TABLE, accepted_lines=[2, 2], replay_lines=[2, 3])
    request = dict(members=['toy/a.sas7bdat'], coverage_files=['work/scratch/coverage.txt'], bindings=[bind])
    return SimpleNamespace(job=job, task=task, source=source, prior=prior, request=request, draft=draft)


def proposed(case):
    ext.write(case.job/'deposit_plan.json', case.request)
    res = ext.validate(case.job)
    assert not res['ready'] and res['blockers']
    return dict(reviewer=dict(ext.WORKER, agent='fresh_review'),
                decision='accept', proposal_sha256=res['proposal_sha256'],
                coverage_verified=True, unchanged_design=True, source_check='Checked toy coverage',
                scope_checks={SID: 'Matched regression and aggregate'})


def reviewed(case):
    ext.write(case.job/replay.REVIEW, proposed(case))
    assert ext.validate(case.job)['ready']


def simulated_run(job, plan_file):
    """Exercise the actual controller, receipt parser and finish with stubbed native stages."""
    plan = ext.read(plan_file)
    assert plan['sandbox']['profile'] == 'bwrap'
    assert plan['stages'][1]['depends_on'] == ['sas']
    assert plan['stages'][0]['expected_outputs'] == ['work/data/insider_trades.sas7bdat']
    assert plan['stages'][1]['expected_outputs'] == ['work/' + TABLE]
    assert all(ext.sha(job / f['path']) == f['sha256'] for f in plan['inputs'])
    assert 'ACCTREPL_SAS_ROOT' in (job/replay.WRAPPER).read_text()
    assert (job/replay.SCRIPT).read_text() == STATA + MARKER + OUTPUT
    inputs = [{'path': str(job/f['path']), 'sha256': f['sha256']} for f in plan['inputs']]
    policy = ext.read(job/'work_item.json')['runtime_policy']
    intent = job/'runtime/intent.json'
    ext.write(intent, {'plan_sha256': ext.sha(plan_file), 'runner_sha256': replay.runner_hash(ext),
                       'inputs': inputs, 'runtime_policy': policy})
    run = dict(plan_sha256=ext.sha(plan_file), plan_unchanged=True, runtime_policy_unchanged=True,
               launch_intent_unchanged=True, original_inputs_unchanged=True, execution_verified=True,
               stages=[], inputs=inputs, runtime_policy=policy,
               intent={'path': str(intent), 'sha256': ext.sha(intent)},
               sandbox=dict(profile='bwrap', setup_verified=True, filesystem_isolation=True,
                            network_isolation=True, host_home_exposed=False))
    for stage in plan['stages']:
        sid = stage['id']
        product = stage['expected_outputs'][0]
        log = f'runtime/stages/{sid}/native_000.log'
        record = dict(id=sid, status='succeeded', returncode=0, timeout=False,
                      native_error_detected=False, execution_profile='bwrap',
                      script={'path': str(job/stage['script']), 'sha256': stage['script_sha256']},
                      outputs=[dict(path=str(job/product), fresh=True, before_sha256=None,
                                    after_sha256=put(job, product, 'row,N\n1,5\n'))],
                      native_logs=[dict(path=str(job/log), sha256=put(
                          job, log, 'EXT_SAMPLE s1 3 2 2017-06-29\n' if sid == 'stata' else 'SAS done\n'))])
        run['stages'].append(record)
    ext.write(job/'runtime/run.json', run)
    return run


def launch(case, monkeypatch):
    reviewed(case)
    monkeypatch.setattr(ext, 'author_runner', lambda: SimpleNamespace(run=simulated_run))
    receipt = ext.execute(case.job, deposit_review_sha256=ext.sha(case.job/replay.REVIEW))
    assert receipt['ok'] and set(receipt['proofs']) == {'sas', 'stata'}
    row = case.draft['analyses'][0]
    row.update(sample_ids=['insider_trades'], status='extended_full', reason='All years covered',
               source_evidence=['Synthetic coverage'], original_begin='2001-01-01', original_end='2012-06-30',
               requested_end='2017-06-30', supported_end='2017-06-30', last_added='2017-06-29', count_unit='trade',
               original_n=3, added_n=2, native_log='runtime/stages/stata/native_000.log',
               artifacts=['work/' + TABLE], comparison='Synthetic comparison')
    ext.write(case.job/'draft.json', case.draft)


def test_no_plan_and_fixed_disposition(case):
    assert ext.validate(case.job)['native_plan'] is None
    with pytest.raises(ValueError, match='reviewed replay plan'):
        ext.execute(case.job)
    assert not (case.job/'launch.json').exists()
    case.draft['analyses'][0].update(status='blocked', reason='No later file', source_evidence=['inventory'])
    ext.write(case.job/'draft.json', case.draft)
    assert ext.finish(case.job)['outcome'] == 'blocked'
    assert not ext.read(case.job/'report.json')['native_run_launched']


@pytest.mark.parametrize('digest', [None, '0' * 64])
def test_confirmed_digest_required(case, digest):
    reviewed(case)
    with pytest.raises(ValueError, match='deposit-review-sha256'):
        ext.execute(case.job, deposit_review_sha256=digest)
    assert not (case.job/'launch.json').exists()


def test_isolated_replay_and_publication(case, monkeypatch, tmp_path):
    launch(case, monkeypatch)
    assert ext.finish(case.job)['outcome'] == 'extended_full'
    assert ext.read(case.job/'report.json')['native_run_launched']
    assert ext.validate(case.job)['ready'] is False
    with pytest.raises(ValueError, match='already reserved'):
        ext.execute(case.job)
    with pytest.raises(ValueError, match='Only reconstructions'):
        ext.relaunch(case.job, 'another run')
    dest = tmp_path/'published'
    ext.publish_one(case.job, dest)
    report = ext.read(dest/'report.json')
    assert report['deposit_replay']['reviewer']['agent'] == 'fresh_review'
    assert report['deposit_replay']['bindings'][0]['original_end'] == '2012-06-30'
    assert report['analyses'][0]['last_added'] == '2017-06-29'
    assert report['native_receipt']['source_vintages'][0]['path'] is None
    assert report['author_plan']['runtime_profile'] == 'bwrap'
    assert (dest/'results'/TABLE).is_file()
    assert sorted(p.name for p in (dest/'code').iterdir()) == ['build.sas', 'stata_run.do']
    assert str(tmp_path) not in (dest/'report.json').read_text()
    assert not list(dest.rglob('*.sas7bdat'))
    assert ext.sha(case.prior/'stata_run.do') == case.task['base_code']['work/stata_run.do']['sha256']


@pytest.mark.parametrize(('change', 'accepted'), [
    ({}, True), ({'model': 'claude-opus-5-6'}, False), ({'fresh_context': False}, False),
    ({'reasoning_effort': 'max'}, False), ({'agent': 'fresh_worker'}, False)])
def test_sonnet_reviews_under_its_own_name(case, change, accepted):
    review = proposed(case)
    review['reviewer'] = dict(replay.SONNET, agent='sonnet_review') | change
    ext.write(case.job/replay.REVIEW, review)
    if accepted:
        assert ext.validate(case.job)['ready']
    else:
        with pytest.raises(ValueError, match='separate fresh'):
            ext.validate(case.job)


@pytest.mark.parametrize('issue', ['missing', 'same_worker', 'uncovered', 'gap', 'changed_data',
                                   'changed_coverage', 'changed_script', 'stale_table'])
def test_execution_blocked_before_reservation(case, issue):
    review = proposed(case)
    if issue == 'same_worker':
        review['reviewer']['agent'] = 'fresh_worker'
    if issue == 'uncovered':
        review['scope_checks'] = {}
    if issue == 'gap':
        review['coverage_verified'] = False
    if issue == 'changed_data':
        case.source.write_text('different data')
    if issue == 'changed_coverage':
        put(case.job, 'work/scratch/coverage.txt', 'other coverage')
    if issue == 'changed_script':
        put(case.job, 'work/stata_run.do', STATA + MARKER + OUTPUT + '* edit\n')
    if issue == 'stale_table':
        put(case.job, 'work/' + TABLE, 'old output')
    if issue != 'missing':
        ext.write(case.job/replay.REVIEW, review)
    with pytest.raises(ValueError):
        ext.execute(case.job)
    assert not (case.job/'launch.json').exists()


@pytest.mark.parametrize('field,value', [
    ('sample_id', 'other'), ('table', 'tables/other.csv'), ('original_end', 2013),
    ('original_begin', 2001), ('original_end', 2012), ('original_end', '2012-12-31'),
    ('supported_end', '2017-07-01'), ('supported_end', 2017),
    ('supported_end', 2018), ('scope_id', 'other'), ('key', 's9'),
    ('accepted_lines', [1, 1]), ('replay_lines', [2, 2]), ('basis', '')])
def test_invalid_binding(case, field, value):
    case.request['bindings'][0][field] = value
    ext.write(case.job/'deposit_plan.json', case.request)
    with pytest.raises(ValueError):
        ext.validate(case.job)


@pytest.mark.parametrize('old,new', [('30jun2017', '31dec2017'), ('01jan2001', '01jan2002'),
                                     ('TRANDATE <= &tr1', 'TRANDATE < &tr1')])
def test_trade_cutoff_must_match_sas(case, old, new):
    path = case.job / 'work/build.sas'
    path.write_text(path.read_text().replace(old, new))
    ext.write(case.job/'deposit_plan.json', case.request)
    with pytest.raises(ValueError, match='SAS bounds'):
        ext.validate(case.job)


@pytest.mark.parametrize('trend', [
    'dechow_levels_beta', 'dechow_levels_adj_r2', 'dechow_changes_beta', 'dechow_changes_adj_r2',
    'dd_lag_beta', 'dd_current_beta', 'dd_future_beta', 'dd_adj_r2'])
def test_trend_period_is_the_annual_regression_series(trend):
    sample = dict(sample_id='main_firm_year', sample_period=dict(begin=1964, end=2014))
    end = 2013 if trend.startswith('dd_') else 2014
    table = 'tables/trends_table3_baseline.csv' if end == 2013 else 'tables/trends_table2_baseline.csv'
    binding = dict(scope_id='trend_' + trend + ' / time_trend', table=table,
                   original_begin=1974, original_end=end, supported_end=end+5,
                   accepted_lines=[5, 5], replay_lines=[5, 5])

    def code(last):
        return ('foreach y of numlist 1964/2014 {\n}\n'
                f'foreach y of numlist 1974/{last} {{\n}}\nnewey beta time, lag(3)\n')

    def check(b=binding, before=code(end), after=code(end+5)):
        replay.verify_period(replay.NOTEBOOK_ONLY, sample, b, before, after)

    check()
    for invalid in [dict(original_begin=1964), dict(original_end=end+1), dict(supported_end=end+6),
                    dict(scope_id='lev_1974 / annual'), dict(scope_id='trend_other / time_trend'),
                    dict(table='tables/other.csv'), dict(supported_end=str(end+5))]:
        with pytest.raises(ValueError):
            check({**binding, **invalid})
    with pytest.raises(ValueError):
        check(before=code(end-1))
    with pytest.raises(ValueError):
        check(after=code(end+4))


def test_other_deposit_periods_still_require_the_extracted_years():
    sample = dict(sample_id='main', sample_period=dict(begin=1976, end=2011))
    binding = dict(original_begin=1976, original_end=2011, supported_end=2016)
    replay.verify_period('jar-be296727cd0c', sample, binding, '', '')
    with pytest.raises(ValueError):
        replay.verify_period('jar-be296727cd0c', sample, dict(binding, original_end=2010), '', '')


@pytest.mark.parametrize('mutation', ['estimator', 'duplicate_marker', 'wrong_table', 'handoff'])
def test_reject_changed_code(case, mutation):
    text = STATA + MARKER + OUTPUT
    if mutation == 'estimator':
        text = text.replace('regress y x', 'regress y z')
    if mutation == 'duplicate_marker':
        text += MARKER
    if mutation == 'wrong_table':
        text = text.replace(TABLE, 'tables/substitute.csv')
    if mutation == 'handoff':
        text = text.replace('insider_trades', 'other')
    put(case.job, 'work/stata_run.do', text)
    ext.write(case.job/'deposit_plan.json', case.request)
    with pytest.raises(ValueError):
        ext.validate(case.job)


@pytest.mark.parametrize('mutation', ['table', 'review', 'coverage', 'script', 'handoff', 'log',
                                      'plan', 'unit', 'sample', 'key', 'count', 'supported_end'])
def test_post_launch_changes_rejected(case, monkeypatch, mutation):
    launch(case, monkeypatch)
    names = {'table': 'work/' + TABLE, 'review': replay.REVIEW, 'coverage': 'work/scratch/coverage.txt',
             'script': replay.SCRIPT, 'handoff': 'work/data/insider_trades.sas7bdat',
             'log': 'runtime/stages/stata/native_000.log', 'plan': replay.PLAN}
    if mutation in names:
        with (case.job / names[mutation]).open('a') as f:
            f.write(' ')
    else:
        field, value = {'unit': ('count_unit', 'company'), 'sample': ('sample_ids', []),
                        'key': ('key', 's7'), 'count': ('added_n', 100),
                        'supported_end': ('supported_end', '2016')}[mutation]
        case.draft['analyses'][0][field] = value
        ext.write(case.job/'draft.json', case.draft)
    with pytest.raises(ValueError):
        ext.finish(case.job)
    assert not (case.job/'report.json').exists()


def test_strict_column_link_and_continuations():
    source = ('regress y x ///\n i.year, vce(cluster firm)\n'
              'est store baseline\nregress y z\nestimates store comparison\n'
              'esttab baseline comparison using "tables/primary.csv", replace\n')
    name = 'tables/primary.csv'
    assert replay.table_fit(source, [1, 2], name, 0, 2) == (
        'regress y x i.year, vce(cluster firm)', ['baseline', 'comparison'])
    assert replay.table_fit(source, [4, 4], name, 1, 2)[0] == 'regress y z'
    for span, index in [([1, 1], 0), ([1, 2], 1), ([1, 4], 0), ([4, 4], 0)]:
        with pytest.raises(ValueError):
            replay.table_fit(source, span, name, index, 2)
    with pytest.raises(ValueError):
        replay.table_fit(source + source, [1, 2], name, 0, 2)


@pytest.mark.parametrize('bad_line', ['capture log close _all', 'log off AA_RUNNER',
                                     'cap log close aa_runner', 'display "EXT_SAMPLE s9 2 3 2017"'])
def test_bad_stata_instrumentation_does_not_reserve_launch(case, bad_line):
    put(case.job, 'work/stata_run.do', STATA + MARKER + OUTPUT + bad_line + '\n')
    ext.write(case.job/'deposit_plan.json', case.request)
    with pytest.raises(ValueError, match='capture log|computed sample marker'):
        ext.execute(case.job)
    assert not (case.job/'launch.json').exists()


@pytest.mark.parametrize('invalid', ['wrong_scope', 'wrong_phase', 'wrong_years', 'fixed'])
def test_route_is_narrow(case, invalid):
    changes = {'wrong_scope': {'paper_id': 'unlisted'}, 'wrong_phase': {'phase': 'sweep'},
               'wrong_years': {'years': 7}, 'fixed': {'paper_id': 'jar-9fea545b7144'}}
    with pytest.raises(ValueError):
        replay.cohort(dict(case.task, **changes[invalid]))


def test_program_uses_code_only_in_order(tmp_path):
    put(tmp_path, 'stata_run.do', 'import sas using "data/reg.sas7bdat", clear\n')
    ext.write(tmp_path/'stata.ipynb', {'cells': [
        {'cell_type': 'markdown', 'source': ['not executable']},
        {'cell_type': 'code', 'source': ['regress y x\n'], 'outputs': ['no old output']},
        {'cell_type': 'code', 'source': 'estimates store m\n'}]})
    code = 'regress y x\n\nestimates store m\n'
    assert replay.stata_text(ext, tmp_path, replay.NOTEBOOK_ONLY) == code
    assert replay.stata_text(ext, tmp_path, replay.ROSTER) == (
        'import sas using "data/reg.sas7bdat", clear\n\n' + code)
    assert replay.stata_text(ext, tmp_path, PID) == 'import sas using "data/reg.sas7bdat", clear\n'


def test_only_named_dependencies_and_both_project_roots(tmp_path):
    libs = [tmp_path / name for name in ['primary', 'extra', 'installed']]
    put(libs[0], 'a/asreg.ado', 'project command')
    put(libs[1], 'w/winsor2.ado', 'project dependency')
    put(libs[2], 'stata.trk', ('N estout.pkg\nf e/estout.ado\nf e/esttab.ado\nN ftools.pkg\n'
                              'f f/ftools.ado\nf f/ftools.mata\nN reghdfe.pkg\nf r/reghdfe.ado\n'
                              'N other.pkg\nf o/other.ado\n'))
    for f in ['e/estout.ado', 'e/esttab.ado', 'f/ftools.ado', 'f/ftools.mata', 'r/reghdfe.ado']:
        put(libs[2], f, f)
    basic = replay.ado_inputs(ext, libs, 'esttab m')
    hdfe = replay.ado_inputs(ext, libs, 'reghdfe y x')
    assert {Path(f['path']).name for f in basic} == {'asreg.ado', 'winsor2.ado', 'estout.ado', 'esttab.ado'}
    assert len(hdfe) == 7
    put(libs[2], 'f/ftools.mata', 'changed')
    assert replay.ado_inputs(ext, libs, 'reghdfe y x') != hdfe
    assert replay.ado_inputs(ext, libs, 'esttab m') == basic


@pytest.mark.parametrize('bad', ['network', 'sandbox', 'inputs', 'intent', 'profile', 'stage'])
def test_reject_invalid_stage_evidence(case, monkeypatch, bad):
    reviewed(case)

    def altered(job, plan_file):
        state = simulated_run(job, plan_file)
        if bad == 'network':
            state['sandbox']['network_isolation'] = False
        if bad == 'sandbox':
            state['sandbox']['host_home_exposed'] = True
        if bad == 'inputs':
            state['inputs'] = []
        if bad == 'intent':
            state['intent']['sha256'] = 'a' * 64
        if bad == 'profile':
            state['stages'][1]['execution_profile'] = 'host'
        if bad == 'stage':
            state['stages'][0]['returncode'] = 1
        ext.write(job/'runtime/run.json', state)
        return state

    monkeypatch.setattr(ext, 'author_runner', lambda: SimpleNamespace(run=altered))
    receipt = ext.execute(case.job, deposit_review_sha256=ext.sha(case.job/replay.REVIEW))
    assert not receipt['ok'] and not receipt['proofs'] and receipt['integrity_error']
