from pathlib import Path
import sys

import pytest

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'scripts'))
import extended_replication_runs as r


@pytest.mark.parametrize('stages,extra,expected', [
    (3, [], 'extended_full'),
    (5, [dict(status='extended_partial')], 'extended_partial'),
    (1, [dict(status='not_applicable', sample_ids=['main'], original_end=None)], 'extended_partial'),
    (1, [dict(status='not_applicable', sample_ids=[], original_end=2013)], 'extended_partial'),
    (1, [dict(status='failed', sample_ids=[], original_end=None)], 'extended_partial'),
])
def test_paper_outcome_keeps_stage_counts(stages, extra, expected):
    rows = [dict(status='extended_full'), dict(status='prior_unexecuted')]
    rows.extend(dict(status='not_applicable', sample_ids=[], original_end=None)
                for _ in range(stages))
    outcome, counts = r.paper_outcome(rows + extra)
    assert outcome == expected
    assert counts['not_applicable'] == stages + sum(x['status']=='not_applicable' for x in extra)
    assert sum(counts.values()) == len(rows) + len(extra)


@pytest.mark.parametrize('eligible', [True, False])
def test_reviewed_filing_timeout_and_receipt(tmp_path, monkeypatch, eligible):
    job = tmp_path/'W3123833412'
    (job/'work').mkdir(parents=True)
    task = dict(paper_id=job.name, years=5, phase='paper', route='reconstruction')
    r.write(job/'task.json', task)
    r.write(job/'worker.json', dict(r.WORKER, agent='filer'))
    codes = {'work/build.sas': 'a'*64, 'work/stata.ipynb': 'b'*64}
    digest = r.sha(job/'task.json')
    packed = r.json.dumps(codes, sort_keys=True, separators=(',', ':')).encode()
    monkeypatch.setattr(r, 'FILING_TASK_SHA256', digest)
    monkeypatch.setattr(r, 'FILING_CODE_SHA256', r.hashlib.sha256(packed).hexdigest())
    assert r.filing_timeout(job, task, digest, codes) == 64800
    for change in [dict(years=4), dict(phase='sweep'), dict(route='author'), dict(paper_id='other')]:
        assert r.filing_timeout(job, {**task, **change}, digest, codes) is None
    assert r.filing_timeout(tmp_path/'other', task, digest, codes) is None
    assert r.filing_timeout(job, task, '0'*64, codes) is None
    if not eligible:
        codes['work/build.sas'] = 'c'*64
    monkeypatch.setattr(r, 'context', lambda _: (job, task))
    monkeypatch.setattr(r, 'validate', lambda _: {'valid': True})
    monkeypatch.setattr(r, 'selected_cells', lambda *_: {'model-car', 'model-abvol'})
    monkeypatch.setattr(r, 'payloads', lambda *_: codes)
    monkeypatch.setattr(r, 'source_vintage', lambda *_: [])
    def stub(path, **options):
        assert path == job/'work'
        assert options.pop('frozen') is True
        assert options.pop('include_cells') == {'model-car','model-abvol'}
        assert options == ({'timeout': 64800} if eligible else {})
        assert r.read(job/'launch.json').get('timeout_seconds') == options.get('timeout')
        return {'ok': True}
    monkeypatch.setattr(r.reproduction, 'run', stub)
    result = r.execute(job)
    assert result['ok'] and 'integrity_error' not in result
    assert result.get('timeout_seconds') == (64800 if eligible else None)
    assert r.read(job/'receipt.json') == result
    launch = r.read(job/'launch.json')
    if eligible:
        assert r.collect_receipt(job, task, ok=False)['timeout_seconds'] == 64800
    with pytest.raises(ValueError, match='timeout'):
        r.check_timeout(job, task, launch, dict(result, timeout_seconds=72))
    with pytest.raises(ValueError, match='timeout'):
        r.check_timeout(job, task, dict(launch, timeout_seconds=72), dict(result, timeout_seconds=72))
    with pytest.raises(ValueError, match='already reserved'):
        r.execute(job)


def test_filing_retain_only_on_reviewed_retry(tmp_path, monkeypatch):
    job = tmp_path/'W3123833412'
    old = job/'earlier_launches'/'1'
    old.mkdir(parents=True)
    task = dict(paper_id=job.name, years=5, phase='paper', route='reconstruction')
    r.write(job/'task.json', task)
    task_hash = r.sha(job/'task.json')
    monkeypatch.setattr(r, 'FILING_TASK_SHA256', task_hash)
    codes = {'work/build.sas': 'c'*64, 'work/stata.ipynb': 'b'*64}
    packed = r.json.dumps(codes, sort_keys=True, separators=(',', ':')).encode()
    monkeypatch.setattr(r, 'FILING_RETAIN_SHA256', r.hashlib.sha256(packed).hexdigest())
    previous = dict(r.WORKER, agent='first')
    r.write(old/'launch.json', dict(worker=previous, code={**codes, 'work/build.sas': 'a'*64}))
    r.write(old/'receipt.json', dict(ok=False, proofs={}))
    r.write(old/'record.json', dict(launch=1, ok=False, verified_cells=[], focal_results=[]))
    pins = {name: r.sha(old/name) for name in r.FILING_FAILURE}
    monkeypatch.setattr(r, 'FILING_FAILURE', pins)
    r.write(job/'worker.json', dict(r.WORKER, agent='second'))
    def limit():
        return r.filing_timeout(job, task, task_hash, codes)
    assert limit() == 64800
    launch = dict(code=codes, task_sha256=task_hash, timeout_seconds=64800)
    receipt = dict(timeout_seconds=64800)
    r.check_timeout(job, task, launch, receipt)
    for name in codes:
        assert r.filing_timeout(job, task, task_hash, {**codes, name: '0'*64}) is None
    assert r.filing_timeout(job, task, 'e'*64, codes) is None
    assert r.filing_timeout(job, dict(task, years=4), task_hash, codes) is None
    for name in pins:
        path = old/name
        data = path.read_bytes()
        path.write_bytes(data + b' ')
        with pytest.raises(ValueError, match='reviewed failed launch'):
            r.check_timeout(job, task, launch, receipt)
        path.write_bytes(data)
    for worker in [previous, dict(previous, agent='other', fresh_context=False),
                   dict(previous, agent='other', reasoning_effort='low')]:
        r.write(job/'worker.json', worker)
        with pytest.raises(ValueError, match='fresh worker'):
            limit()
    r.write(job/'worker.json', dict(r.WORKER, agent='second'))
    assert limit() == 64800
    (old.parent/'2').mkdir()
    r.write(old.parent/'2'/'record.json', dict(launch=2))
    with pytest.raises(ValueError, match='reviewed failed launch'):
        limit()

    interrupted = old.parent/'2'
    r.write(interrupted/'launch.json', dict(launch, worker=dict(r.WORKER, agent='second')))
    stop = dict(ok=False, recovered_after_interruption=True, state=None, proofs={},
                code_unchanged=True, inputs_unchanged=True, timeout_seconds=64800,
                launch_sha256=r.sha(interrupted/'launch.json'))
    r.write(interrupted/'receipt.json', stop)
    r.write(interrupted/'record.json', dict(launch=2, ok=False, verified_cells=[], focal_results=[]))
    stopped = {name: r.sha(interrupted/name) for name in r.FILING_INTERRUPTION}
    monkeypatch.setattr(r, 'FILING_INTERRUPTION', stopped)
    for name in ('first', 'second'):
        r.write(job/'worker.json', dict(r.WORKER, agent=name))
        with pytest.raises(ValueError, match='fresh worker'):
            limit()
    r.write(job/'worker.json', dict(r.WORKER, agent='third'))
    assert limit() == 64800
    r.check_timeout(job, task, launch, receipt)
    for path in [old, interrupted]:
        for name in pins:
            item = path/name
            content = item.read_bytes()
            item.write_bytes(content + b' ')
            with pytest.raises(ValueError, match='reviewed failed launch'):
                r.check_timeout(job, task, launch, receipt)
            item.write_bytes(content)
    for update in (dict(ok=True), dict(state='work/runtime/latest.json'),
                   dict(proofs={'unexpected': True}), dict(recovered_after_interruption=False),
                   dict(inputs_unchanged=False), dict(code_unchanged=False), dict(launch_sha256='0'*64)):
        r.write(interrupted/'receipt.json', {**stop, **update})
        monkeypatch.setitem(stopped, 'receipt.json', r.sha(interrupted/'receipt.json'))
        with pytest.raises(ValueError, match='Unverified filing interruption'):
            limit()
    r.write(interrupted/'receipt.json', stop)
    monkeypatch.setitem(stopped, 'receipt.json', r.sha(interrupted/'receipt.json'))
    assert limit() == 64800
    assert r.filing_timeout(job, task, task_hash, {**codes, 'other': '0'*64}) is None
    (old.parent/'3').mkdir()
    r.write(old.parent/'3'/'record.json', dict(launch=3))
    with pytest.raises(ValueError, match='reviewed failed launch'):
        limit()


@pytest.fixture
def rate_assignment(tmp_path, monkeypatch):
    monkeypatch.setattr(r, 'ROOT', tmp_path)
    old = tmp_path/r.RATE_ARCHIVE
    base = tmp_path/'output/reproductions/packages'/r.RATE_PAPER/'attempt_02'
    job = tmp_path/'paper'/r.RATE_PAPER
    work = job/'work'
    parser = old/'helpers/parse_inputs.py'
    r.write_bytes(parser, b'print("synthetic parser")\n')
    log = old/'runtime/first/build.log'
    r.write_bytes(log, b'synthetic successful SAS build\n')
    for folder in (old,base,work):
        r.write_bytes(folder/'build.sas', b'filename pyout pipe "python -B helpers/parse_inputs.py";\n')
        r.write(folder/'submission.json', dict(paper_id=r.RATE_PAPER, attempt=2))
    outputs = {}
    for name in ('data/reg.dta','data/reg.sas7bdat'):
        for folder in (old,base):
            r.write_bytes(folder/name, name.encode())
        outputs[name] = r.sha(old/name)
    r.write(old/'runtime/latest.json', {'sas':dict(ok=True,log=str(log),signature='sas',outputs=outputs)})
    r.write(base/'runtime/latest.json', {'sas':dict(ok=True,log='urn:sha256:'+r.sha(log),signature='sas',
        outputs=outputs,historical_predecessor={'paper_id':r.RATE_PAPER,'attempt':1})})
    r.write(work/'preparation.json', {})
    csv = {}
    for name in r.RATE_PIN['csv']:
        r.write_bytes(old/'data'/name, name.encode())
        csv[name] = r.sha(old/'data'/name)
    monkeypatch.setattr(r, 'RATE_PIN', dict(helper=r.sha(parser),build=r.sha(base/'build.sas'),
        sas_log=r.sha(log),state=r.sha(old/'runtime/latest.json'),accepted_state=r.sha(base/'runtime/latest.json'),
        preparation=r.sha(work/'preparation.json'),csv=csv))
    sources = dict(predecessor=str((base/'outcome.json').relative_to(tmp_path)))
    r.write(base/'outcome.json', {})
    task = dict(paper_id=r.RATE_PAPER, phase='paper', years=5, route='reconstruction', sources=sources,
                hashes=dict(predecessor=r.sha(base/'outcome.json')), base_code={
                    'work/'+n:dict(path=str((base/n).relative_to(tmp_path)),sha256=r.sha(base/n))
                    for n in ('build.sas','submission.json')})
    r.write(job/'task.json', task)
    monkeypatch.setattr(r, 'RATE_TASK', r.sha(job/'task.json'))
    monkeypatch.setattr(r, 'context', lambda _: (job,task))
    return job, task, parser, base


def test_rate_restoration_receipt_and_export(rate_assignment, monkeypatch):
    job, task, parser, base = rate_assignment
    work = job/'work'
    original = r.tree(base)
    result = r.restore_rate_parser(job)
    assert result['sha256'] == r.sha(parser) == r.sha(work/r.RATE_SCRIPT)
    assert r.read(work/'submission.json')['construction_sources'] == [r.RATE_SCRIPT]
    assert (work/'build.sas').read_bytes() == (base/'build.sas').read_bytes().replace(b'helpers/',b'scripts/')
    assert set(r.code_changes(job,task)) == {'work/build.sas','work/submission.json','work/'+r.RATE_SCRIPT}
    assert 'synthetic parser' in (job/'changes.diff').read_text()
    with pytest.raises(ValueError,match='pristine'):
        r.restore_rate_parser(job)
    monkeypatch.setattr(r, 'source_vintage', lambda *_: [])
    monkeypatch.setattr(r, 'selected_cells', lambda *_: {'one'})
    monkeypatch.setattr(r, 'validate', lambda *_: {'valid':True})
    r.write(job/'worker.json', dict(r.WORKER,agent='test'))
    def stub(folder, **options):
        assert options == dict(frozen=True,include_cells={'one'})
        for name in r.RATE_PIN['csv']:
            r.write_bytes(folder/'data'/name, name.encode())
        return {'ok':True}
    monkeypatch.setattr(r.reproduction, 'run', stub)
    receipt = r.execute(job)
    launch = r.read(job/'launch.json')
    assert launch['code']['work/'+r.RATE_SCRIPT] == r.sha(parser)
    assert launch['rate_parser'] == receipt['rate_parser'] == r.RATE_PIN and receipt['ok']
    monkeypatch.setattr(r, 'finish', lambda _: dict(outcome='extended_full',counts={}))
    r.write(job/'report.json', {'analyses':[], 'native_receipt':receipt})
    dest = r.ROOT/'public'
    r.publish_one(job,dest)
    report = r.read(dest/'report.json')
    [restored] = report['restored_sources']
    assert restored['sha256'] == r.sha(dest/restored['path']) == r.sha(parser)
    assert report['native_receipt']['working_code_hashes'][restored['working_path']] == restored['sha256']
    assert '.local/' not in str(report) and r.tree(base) == original
    (work/'data/cpi_long.csv').write_text('altered')
    bad = r.collect_receipt(job,task,ok=True)
    assert not bad['ok'] and 'Unexpected parser output' in bad['integrity_error']


@pytest.mark.parametrize('damaged', ['parser','log','old DTA','accepted SAS','csv','preparation','state','task','launched'])
def test_restore_rate_parser_rejects_changed_sources(rate_assignment, damaged):
    job, task, parser, base = rate_assignment
    archived = parser.parents[1]
    paths = {'parser':parser,'log':archived/'runtime/first/build.log','old DTA':archived/'data/reg.dta',
             'accepted SAS':base/'data/reg.sas7bdat','csv':archived/'data/euribor_long.csv',
             'preparation':job/'work/preparation.json','state':base/'runtime/latest.json',
             'task':job/'task.json','launched':job/'launch.json'}
    paths[damaged].write_bytes(b'changed')
    with pytest.raises(ValueError):
        r.restore_rate_parser(job)
    assert not (job/'work'/r.RATE_SCRIPT).exists()


def test_restored_rate_helper_is_not_editable(rate_assignment):
    job, task, parser, _ = rate_assignment
    for change in [dict(years=6),dict(phase='sweep'),dict(route='author'),dict(paper_id='other')]:
        with pytest.raises(ValueError, match='No parser'):
            r.rate_source(job,{**task,**change})
    r.restore_rate_parser(job)
    helper = job/'work'/r.RATE_SCRIPT
    helper.write_bytes(b'changed')
    with pytest.raises(ValueError, match='invocation'):
        r.payloads(job,task)
    helper.write_bytes(parser.read_bytes())
    sas = job/'work/build.sas'
    sas.write_bytes(sas.read_bytes()*2)
    with pytest.raises(ValueError, match='invocation'):
        r.source_checks(job,task)


@pytest.fixture
def portable_author(tmp_path, monkeypatch):
    from scripts import materialize_execution_inputs as inputs, publication
    monkeypatch.setattr(r, 'ROOT', tmp_path)
    monkeypatch.setenv('ACCTREPL_SAS_ROOT', str(tmp_path))
    pid = 'jar-13184a3373b5'
    package = tmp_path/'output/executions/packages'/pid
    job = tmp_path/'jobs'/pid
    original = package/'code/001_script.sas'
    rel = 'work/script.sas'
    body = (b'libname comp "@@ACCTREPL_SAS_ROOT@@/comp" access=readonly;\r\n'
            b'filename in "@@ACCTREPL_PREPARED@@/a.txt";\r\n'
            b'filename out "@@ACCTREPL_WORK@@/output.csv";\r\n'
            b'filename aux "@@ACCTREPL_AUTHOR@@/agent.do";\r\n'
            b'filename res "@@ACCTREPL_RESOURCES@@/aux.csv";\r\n'
            b'%let end=2014;\r\n')
    r.write_bytes(original, body)
    entry = dict(template='code/001_script.sas', template_sha256=r.sha(original))
    script = inputs.rendered(tmp_path, package, entry, job)
    r.write_bytes(job/rel, script)
    task = dict(paper_id=pid, route='author', years=5, phase='paper',
                sources={'predecessor':str((package/'report.json').relative_to(tmp_path))},
                base_code={rel:dict(path=str(original.relative_to(tmp_path)), sha256=r.sha(original))})
    policy = publication.PublicPaths(pid)
    return job, task, rel, policy, original, script


def test_export_only_round_trip_and_source_identity(portable_author, monkeypatch):
    from scripts import materialize_execution_inputs as inputs, publication
    job, task, rel, policy, original, script = portable_author
    monkeypatch.setattr(r, 'context', lambda _: (job, task))
    monkeypatch.setattr(r, 'finish', lambda _: dict(outcome='blocked', counts={'blocked':1}))
    r.write(job/'report.json', dict(analyses=[{'status':'blocked'}]))
    dest = r.ROOT/'export'
    r.publish_one(job, dest)
    assert r.read(dest/'report.json')['replay_code'] == []
    assert (job/rel).read_bytes() == script
    # A real period change is exported with the portable template, never the local paths.
    revised = script.replace(b'2014',b'2019') + b'%put complete;\r\n'
    (job/rel).write_bytes(revised)
    r.publish_one(job, dest)
    [row] = r.read(dest/'report.json')['replay_code']
    path = dest/row['path']
    assert path.read_bytes() == original.read_bytes().replace(b'2014',b'2019') + b'%put complete;\r\n'
    assert row['sha256'] == r.sha(path) and row['predecessor_sha256'] == r.sha(original)
    entry = dict(template=row['path'], template_sha256=row['sha256'])
    assert inputs.rendered(r.ROOT, dest, entry, job) == (job/rel).read_bytes() == revised
    assert str(r.ROOT).encode() not in path.read_bytes()
    publication.verify_receipt(dest)
    for change in [dict(years=10), dict(phase='pilot'), dict(route='reconstruction'), dict(paper_id='unknown')]:
        with pytest.raises(ValueError, match='No approved author'):
            r.portable_author_code(job, {**task, **change}, rel, policy)
    original.write_bytes(b'changed')
    with pytest.raises(ValueError, match='source template'):
        r.portable_author_code(job, task, rel, policy)


@pytest.mark.parametrize('bad', ['private', 'unknown', 'duplicate', 'other', 'removed', 'comment'])
def test_refuse_unreviewed_author_paths(portable_author, bad):
    job, task, rel, policy, original, script = portable_author
    first = script.splitlines(True)[0]
    edited = {
        'private':script + b'libname a "/home/other/private";\n',
        'unknown':script + b'filename x "@@ACCTREPL_UNKNOWN@@/x";\n',
        'duplicate':script + first, 'other':script.replace(b'/comp"',b'/other"'),
        'removed':script[len(first):], 'comment':script + b'/* /home/private/data */\n'
    }[bad]
    (job/rel).write_bytes(edited)
    with pytest.raises(ValueError):
        r.portable_author_code(job, task, rel, policy)
    assert (job/rel).read_bytes() == edited


def make_warning_stop(tmp_path, monkeypatch, *, rate=False):
    """Synthetic warning stop. Run both real runner stages with native processes stubbed."""
    runs = r.reproduction
    monkeypatch.setattr(runs, 'PROJECT', tmp_path)
    monkeypatch.setattr(runs, 'RUNS', tmp_path)
    (tmp_path/'heavy.lock').touch()
    job = tmp_path/(r.RATE_PAPER if rate else 'W3121319242')
    work = job/'work'
    runtime = work/'runtime/20261225T111235927371Z'
    runtime.mkdir(parents=True)
    cells = sorted(r.RATE_CELLS) if rate else ['panel_a_col6', 'panel_b_col6']
    sample = 'data/reg.sas7bdat' if rate else 'data/liquidity_panel.sas7bdat'
    imported = 'data/reg.dta' if rate else 'data/liquidity_panel/reg.dta'
    key = ['code','fye' if rate else 'calq']
    table = work/sample
    table.parent.mkdir()
    table.write_bytes(b'synthetic SAS data')
    dta = work/imported
    dta.parent.mkdir(exist_ok=True)
    task = dict(paper_id=job.name, years=5, phase='paper', route='reconstruction',
                base_code={'work/build.sas': {}, 'work/stata.ipynb': {}},
                scopes=[dict(cell=c, scope_id=c, worked=True) for c in cells])
    r.write(job/'task.json', task)
    r.write(job/'worker.json', dict(r.WORKER, agent='runner'))
    r.write(work/'work_item.json', {'route': r.prepared_reproduction.ROUTE})
    sub = dict(paper_id=job.name, attempt=2, samples=[dict(sas_file=sample, dta_file=imported, key=key)],
               fits=[dict(cell_id=c) for c in cells])
    build = 'proc nlmixed data=panel; run;\n'
    if rate:
        build = 'filename pyout pipe "python -B scripts/parse_inputs.py";\n'+build
        sub['construction_sources'] = [r.RATE_SCRIPT]
        for root in (runtime, work):
            r.write_bytes(root/r.RATE_SCRIPT, b'# synthetic helper\n')
        csv = {}
        for name in r.RATE_PIN['csv']:
            r.write_bytes(work/'data'/name, name.encode())
            csv[name] = r.sha(work/'data'/name)
        monkeypatch.setattr(r, 'RATE_TASK', r.sha(job/'task.json'))
        monkeypatch.setattr(r, 'RATE_PIN', dict(helper=r.sha(work/r.RATE_SCRIPT),csv=csv))
    r.write(work/'submission.json', sub)
    r.write(runtime/'submission_snapshot.json', sub)
    for root in (work, runtime):
        (root/'build.sas').write_text(build)
    r.write(work/'stata.ipynb', {'cells': [
        dict(id=c, cell_type='code', source=[f'esttab using "tables/{c}.csv", replace\n'],
             execution_count=None, outputs=[])
        for c in cells+['unassigned']]})
    monkeypatch.setattr(r, 'context', lambda _: (job, task))
    monkeypatch.setattr(r, 'source_checks', lambda *_: None)
    monkeypatch.setattr(r, 'source_vintage', lambda *_: [])
    monkeypatch.setattr(runs, 'validate', lambda *a, **k: {'valid': True})
    monkeypatch.setattr(runs, 'construction_signature', lambda *_: 'sig')
    monkeypatch.setattr(runs.subprocess, 'run', lambda *a, **k: pytest.fail('Never rerun SAS'))
    calls = []
    def native(code, attempt, rt, name, timeout):
        calls.append(name)
        log = rt/(name+'.log')
        log.write_text('clean synthetic native log\nend of do-file\n')
        if name == 'handoff':
            assert 'isid '+' '.join(key) in code
            dta.write_bytes(b'synthetic Stata data')
        else:
            cell = name.removeprefix('cell_')
            (work/'tables'/(cell+'.csv')).write_text('term,b\n')
            (work/'estimates'/(cell+'.tsv')).write_text('estimate\tcoefficient\n')
        return dict(ok=True, returncode=0, log=str(log))
    monkeypatch.setattr(runs, 'exec_stata', native)
    launch = dict(code=r.payloads(job,task), worker=r.read(job/'worker.json'),
                  task_sha256=r.sha(job/'task.json'), inputs=[])
    if rate:
        launch['rate_parser'] = r.RATE_PIN
    r.write(job/'launch.json', launch)
    log = runtime/'build.log'
    log.write_text(runs._NLMIXED_WARNING+'\nNOTE: The SAS System used:\n')
    state = dict(sas=dict(ok=False,returncode=1,signature='sig',log=str(log),
                 outputs={sample:r.sha(table)}), cells={})
    runs.write(runtime/'execution.json',state)
    runs.write(work/'runtime/latest.json',state)
    r.write(job/'receipt.json',r.collect_receipt(job,task,ok=False))
    if rate:
        diagnostics = {}
        for path in r.RATE_STOP['diagnostics']:
            r.write_bytes(work/path, path.encode())
            diagnostics[path] = r.sha(work/path)
        monkeypatch.setattr(r, 'RATE_STOP', dict(launch=r.sha(job/'launch.json'), receipt=r.sha(job/'receipt.json'),
                            log=r.sha(log),dataset=r.sha(table),diagnostics=diagnostics))
    diag = runtime/'nlmixed_diagnostics.md'
    diag.write_text('Reviewed every warned group. No warned cost included.')
    def attest(reviewer='checker', warnings=1, used=0, **changes):
        proof = dict(execution_sha256=r.sha(runtime/'execution.json'),log_sha256=r.sha(log),
                     diagnostics_sha256=r.sha(diag),hessian_warnings=warnings,warned_groups_used=used)
        r.write(runtime/'nlmixed_review.json',proof)
        check = dict(paper_id=job.name,reviewer=dict(r.WORKER,agent=reviewer),
                     launch_sha256=r.sha(job/'launch.json'),receipt_sha256=r.sha(job/'receipt.json'),
                     review_sha256=r.sha(runtime/'nlmixed_review.json'),checked_hessian_groups=warnings,
                     excluded_from_cost_and_factor=warnings, verified_exact_medians=True)
        if rate:
            del check['verified_exact_medians']
            check.update(excluded_from_both_draws=1, excluded_from_benchmark=1,
                         verified_pair_exclusion=True, verified_covariance_rank=True,
                         diagnostic_files=diagnostics)
        check.update(changes)
        r.write(runtime/'extension_review.json',check)
        return r.sha(runtime/'extension_review.json')
    return job, task, runtime, calls, attest


@pytest.fixture
def liquidity_stop(tmp_path, monkeypatch):
    return make_warning_stop(tmp_path, monkeypatch)


@pytest.fixture
def rate_stop(tmp_path, monkeypatch):
    return make_warning_stop(tmp_path, monkeypatch, rate=True)


def test_rate_warning_resumes_only_seven_cells_once(rate_stop):
    job, task, rt, calls, attest = rate_stop
    token = attest()
    receipt = r.resume_nlmixed(job, token)
    assert receipt['ok'] and len(receipt['proofs']) == 7 and set(receipt['proofs']) == r.RATE_CELLS
    assert len(calls) == 8 and calls[0] == 'handoff' and set(calls[1:]) == {'cell_'+c for c in r.RATE_CELLS}
    assert r.sha(rt/'extension_stop.json') == r.RATE_STOP['receipt']
    assert r.sha(job/'launch.json') == r.RATE_STOP['launch']
    assert receipt['nlmixed_handoff']['proof']['hessian_warnings'] == 1
    assert receipt['rate_parser'] == r.RATE_PIN and r.native_proofs(job,task,receipt) == receipt['proofs']
    with pytest.raises(ValueError):
        r.resume_nlmixed(job, token)
    assert len(calls) == 8 and not (job/'earlier_launches').exists()
    (job/'work/data/lot_covariance.sas7bdat').write_bytes(b'changed')
    with pytest.raises(ValueError,match='Changed rate warning diagnostic'):
        r.native_proofs(job, task, receipt)


@pytest.mark.parametrize('problem', ['remove_review', 'missing_cell', 'missed_dta', 'unrelated_log', 'prior_changed'])
def test_rate_warning_cannot_drop_evidence_after_stata(rate_stop, problem):
    job, task, rt, calls, attest = rate_stop
    receipt = r.resume_nlmixed(job, attest())
    assert receipt['ok']
    latest = job/receipt['state']
    state = r.read(latest)
    if problem == 'remove_review':
        del state['sas']['nlmixed_review'], receipt['nlmixed_handoff']
        state['sas']['returncode'] = 0
    elif problem == 'missing_cell':
        del state['cells']['table4_zero_returns'], receipt['proofs']['table4_zero_returns']
    elif problem == 'missed_dta':
        del state['sas']['outputs']['data/reg.dta']
    elif problem == 'unrelated_log':
        state['sas']['log'] = str(rt/'other.log')
    elif problem == 'prior_changed':
        path = rt/'extension_stop.json'
        path.write_bytes(path.read_bytes()+b'\n')
    r.write(latest, state)
    receipt['state_sha256'] = r.sha(latest)
    with pytest.raises(ValueError):
        r.native_proofs(job, task, receipt)
    assert len(calls) == 8


@pytest.mark.parametrize('problem', [
    'worker','used','draws','benchmark','rank','pair','other_log','two_warnings','diagnostic',
    'dta','output','csv','task','launch','receipt','extra_cell','missing_cell','wrong_stop','wrong_key',
])
def test_rate_warning_handoff_pins_and_exclusions(rate_stop, monkeypatch, problem):
    job, task, rt, calls, attest = rate_stop
    changes = {'worker':dict(reviewer='runner'), 'used':dict(used=1), 'draws':dict(excluded_from_both_draws=0),
               'benchmark':dict(excluded_from_benchmark=0), 'rank':dict(verified_covariance_rank=False),
               'pair':dict(verified_pair_exclusion=False)}
    if problem in ('other_log','two_warnings'):
        log = rt/'build.log'
        log.write_text((r.reproduction._NLMIXED_WARNING if problem=='two_warnings' else 'NOTE: changed')+'\n'+log.read_text())
    elif problem in ('diagnostic','dta','output','csv'):
        path = dict(diagnostic='runtime/lot_parameters.sas7bdat', dta='data/reg.dta',
                    output='data/reg.sas7bdat', csv='data/cpi_long.csv')[problem]
        (job/'work'/path).write_bytes(b'changed')
    elif problem in ('task','launch','receipt'):
        path = job/(problem+'.json')
        path.write_bytes(path.read_bytes()+b'\n')
    elif problem in ('extra_cell','missing_cell'):
        selected = r.RATE_CELLS|{'unassigned'} if problem == 'extra_cell' else r.RATE_CELLS-{'table5_tobins_q'}
        monkeypatch.setattr(r,'selected_cells',lambda *_:selected)
    elif problem == 'wrong_stop':
        monkeypatch.setitem(r.RATE_STOP, 'dataset', '0'*64)
    elif problem == 'wrong_key':
        for path in (job/'work/submission.json',rt/'submission_snapshot.json'):
            sub = r.read(path)
            sub['samples'][0]['key'] = ['code','calq']
            r.write(path,sub)
    token = attest(warnings=2 if problem=='two_warnings' else 1, **changes.get(problem,{}))
    prior = r.sha(job/'receipt.json')
    with pytest.raises(ValueError):
        r.resume_nlmixed(job,token)
    assert not calls and not (rt/'extension_stop.json').exists() and r.sha(job/'receipt.json') == prior


def test_liquidity_warning_continues_to_stata_only_once(liquidity_stop):
    job, task, rt, calls, attest = liquidity_stop
    token = attest()
    earlier = r.sha(job/'receipt.json')
    before = r.sha(job/'launch.json')
    receipt = r.resume_nlmixed(job, token)
    assert receipt['ok'] and set(receipt['proofs']) == {'panel_a_col6','panel_b_col6'}
    assert calls == ['handoff','cell_panel_a_col6','cell_panel_b_col6']
    assert receipt['nlmixed_handoff']['sas_returncode'] == 1
    assert receipt['nlmixed_handoff']['stopped_receipt_sha256'] == earlier == r.sha(rt/'extension_stop.json')
    assert r.sha(job/'launch.json') == before
    assert not (job/'earlier_launches').exists()
    assert r.native_proofs(job,task,receipt) == receipt['proofs']
    with pytest.raises(ValueError):
        r.resume_nlmixed(job, token)
    assert len(calls) == 3
    (rt/'nlmixed_diagnostics.md').write_text('changed')
    with pytest.raises(ValueError):
        r.native_proofs(job,task,receipt)


@pytest.mark.parametrize('problem', ['wrong_paper','wrong_reviewer','used','missing_group','medians','memory',
                                     'other_warning','site','code','native','data','token','stale','already_reserved',
                                     'existing_dta','sources','review_changed','state_changed'])
def test_liquidity_warning_stop_is_strict(liquidity_stop, monkeypatch, problem):
    job, task, rt, calls, attest = liquidity_stop
    token = attest()
    if problem == 'wrong_paper':
        task['paper_id']='W2'
    elif problem == 'wrong_reviewer':
        token = attest(reviewer='runner')
    elif problem == 'used':
        token = attest(used=1)
    elif problem == 'missing_group':
        token = attest(excluded_from_cost_and_factor=0)
    elif problem == 'medians':
        token = attest(verified_exact_medians=False)
    elif problem in ('memory','other_warning','site'):
        note = dict(memory='WARNING: A shortage of memory has caused the quantile computations to terminate prematurely for QMETHOD=OS.',
                    other_warning='WARNING: unexpected issue.', site=r.reproduction._SITE_WARNING)[problem]
        log = rt/'build.log'
        log.write_text(note+'\n'+log.read_text())
        token = attest()
    elif problem == 'code':
        (job/'work/build.sas').write_text('changed')
    elif problem == 'native':
        (rt/'build.sas').write_text('changed')
    elif problem == 'data':
        (job/'work/data/liquidity_panel.sas7bdat').write_bytes(b'changed')
    elif problem == 'token':
        token = '0'*64
    elif problem == 'stale':
        token = attest(receipt_sha256='0'*64)
    elif problem == 'already_reserved':
        (rt/'extension_stop.json').write_text('earlier')
    elif problem == 'existing_dta':
        (job/'work/data/liquidity_panel/reg.dta').write_bytes(b'already imported')
    elif problem == 'sources':
        monkeypatch.setattr(r,'source_vintage',lambda *_: ['different'])
    elif problem == 'review_changed':
        (rt/'nlmixed_diagnostics.md').write_text('changed')
    elif problem == 'state_changed':
        r.write(job/'work/runtime/latest.json',{})
    original = r.sha(job/'receipt.json')
    with pytest.raises(ValueError):
        r.resume_nlmixed(job,token)
    assert not calls and original == r.sha(job/'receipt.json')


def test_liquidity_cli_fails_after_printing_unsuccessful_receipt(monkeypatch, capsys):
    monkeypatch.setattr(sys, 'argv', ['controller', 'resume-nlmixed', '--job', 'job', '--review-sha256', 'a'*64])
    monkeypatch.setattr(r, 'resume_nlmixed', lambda *args: {'ok': False})
    with pytest.raises(SystemExit) as caught:
        r.main()
    assert caught.value.code == 1 and '"ok": false' in capsys.readouterr().out


def test_liquidity_handoff_failure_preserves_stop(liquidity_stop, monkeypatch):
    job, task, rt, calls, attest = liquidity_stop
    def failed(code, attempt, runtime, name, timeout):
        calls.append(name)
        return dict(ok=False,returncode=1)
    monkeypatch.setattr(r.reproduction,'exec_stata',failed)
    token = attest()
    old = r.sha(job/'receipt.json')
    receipt = r.resume_nlmixed(job,token)
    assert not receipt['ok'] and not receipt['proofs'] and calls == ['handoff']
    assert old == r.sha(rt/'extension_stop.json')
    with pytest.raises(ValueError):
        r.resume_nlmixed(job,token)
    assert calls == ['handoff']


@pytest.mark.parametrize('end,n,expected', [('1992',5,'1997'),('2017-06',5,'2022-06'),
                                            ('2020-02-29',1,'2021-02-28'),('2019-03-31',3,'2022-03-31')])
def test_observation_clock(end,n,expected):
    assert r.extend(end,n) == expected


def test_fit_proof_requires_native_counts_and_same_stage(tmp_path):
    log=tmp_path/'runtime.log';log.write_text('  . display "EXT_SAMPLE fit 50 5 2019"\n')
    table=tmp_path/'table.csv';table.write_text('term,b\nx,1.2\n')
    scope={'scope_id':'A','cell':'a','worked':True}
    row=r.initial_row(scope,1)
    row.update(key='fit',status='extended_partial',reason='Coverage ends one year early.',source_evidence=['source SAS line 21'],
               sample_ids=['s'],count_unit='firm-year',original_begin='2000',original_end='2015',requested_end='2020',
               supported_end='2019',last_added='2019',original_n=50,added_n=5,
               native_log='runtime.log',artifacts=['table.csv'],comparison='Archived table reports 1.4 and extended table 1.2.')
    def proof():
        return {'a':({'runtime.log':r.sha(log)},{'table.csv':r.sha(table)})}
    with pytest.raises(ValueError,match='native log'):
        r.check_row(row,scope,{'s'},5,proof(),tmp_path,True)
    log.write_text('EXT_SAMPLE fit 50 5 2019\n')
    r.check_row(row,scope,{'s'},5,proof(),tmp_path,True)
    for field,value in [('status','extended_full'),('added_n',0),('last_added','2015'),('requested_end','2021')]:
        with pytest.raises(ValueError):
            r.check_row(dict(row,**{field:value}),scope,{'s'},5,proof(),tmp_path,True)
    with pytest.raises(ValueError,match='did not succeed'):
        r.check_row(row,dict(scope,cell='another'),{'s'},5,proof(),tmp_path,True)
    old=proof();table.write_text('tampered\n')
    with pytest.raises(ValueError,match='fresh hash'):
        r.check_row(row,scope,{'s'},5,old,tmp_path,True)


def test_notebook_runtime_output_is_excluded_from_code_hash(tmp_path):
    p=tmp_path/'stata.ipynb'
    cell={'id':'fit','cell_type':'code','source':['regress y x'],'outputs':[],'execution_count':None}
    r.write(p,{'cells':[cell]}); before=r.code_digest(p)
    cell.update(outputs=[{'text':'native stdout'}],execution_count=1);r.write(p,{'cells':[cell]})
    assert r.code_digest(p)==before
    assert b'native stdout' not in r.sanitized_notebook(p)
    cell['source']=['regress x y'];r.write(p,{'cells':[cell]})
    assert r.code_digest(p)!=before


@pytest.mark.parametrize('other', [
    'use "data/other/reg.dta", clear', 'quietly use "data/other/reg.dta", clear',
    'append using "other"', 'merge 1:1 id using "other"', 'import delimited "other.csv", clear',
    'frame change other', 'do "other.do"', 'capture u other, clear',
    'snapshot restore 1', 'quietly clear', 'xmluse "other.xml"',
])
def test_submission_link_rejects_ambiguous_stata_inputs(other):
    code = 'version 18\nuse "data/eq2/reg.dta", clear\nreg y x\n'
    assert r.single_stata_input(code) == 'data/eq2/reg.dta'
    with pytest.raises(ValueError):
        r.single_stata_input(code + other)
    with pytest.raises(ValueError):
        r.single_stata_input('if 0 {\n' + code + '}')


def test_edgar_links_only_audited_cell_and_disjoint_estimates(monkeypatch):
    import hashlib
    # Synthetic source has the same three literal loads, stores and output order.
    raw = 'version 18\n'
    replay = raw
    rows = []
    focal = []
    for i, (sid, name, path) in enumerate(r.EDGAR_BLOCKS, 1):
        block = f'use "{path}", clear\nreg y x\nest store {name}\n'
        raw += block
        replay += block + r.edgar_counts(f's{i}')
        rows.append(dict(scope_id=sid, key=f's{i}'))
        focal.append(dict(scope_id=sid, cell='baseline-model4', table='tables/table6_model4', estimate=name))
    export = 'esttab m10k m10ksb m10q using "tables/table6_model4.csv", replace\n'
    raw += export
    replay += export
    task = dict(paper_id='W1264111865', focal=focal)
    with pytest.raises(ValueError, match='exact reviewed'):
        r.edgar_inputs(raw, task, rows, True)
    monkeypatch.setattr(r, 'EDGAR_CELL_SHA256', hashlib.sha256(raw.encode()).hexdigest())
    expected = dict(zip([a['scope_id'] for a in rows],
                        ['data/tenk/reg.dta', 'data/tenksb/reg.dta', 'data/tenq/reg.dta']))
    assert r.edgar_inputs(raw, task, rows, True) == expected
    assert r.edgar_inputs(replay, task, list(reversed(rows)), False) == expected
    assert r.count_lines(replay) == ({'s1', 's2', 's3'}, [])
    for changed in (raw, replay + 'quietly use other, clear\n',
                    replay.replace('tenksb/', 'tenq/'), replay.replace('m10ksb', 'm10q'),
                    replay.replace('e(sample)', '1', 1), replay.replace('s3 ', 's2 '),
                    replay.replace('calyear > 2001', 'calyear > 1999')):
        with pytest.raises(ValueError):
            r.edgar_inputs(changed, task, rows, False)
    for bad in (rows[:2], rows + rows[:1], rows[:2]+[dict(rows[2], key='s2')]):
        with pytest.raises(ValueError):
            r.edgar_inputs(replay, task, bad, False)
    for bad in (dict(task, paper_id='other'), dict(task, focal=focal[:2]),
                dict(task, focal=focal+[dict(focal[1], estimate='m10q')])):
        with pytest.raises(ValueError):
            r.edgar_inputs(replay, bad, rows, False)
    for bad in (raw.replace('tenksb/', 'tenq/'), raw.replace('esttab m10k m10ksb', 'esttab m10ksb m10k')):
        monkeypatch.setattr(r, 'EDGAR_CELL_SHA256', hashlib.sha256(bad.encode()).hexdigest())
        with pytest.raises(ValueError, match='table columns'):
            r.edgar_inputs(bad, task, rows, True)


@pytest.mark.parametrize('panel,outcome,start', [('a', 'adjroa', 1), ('b', 'adjcfo', 5)])
def test_rm_panel_links_are_bound_to_the_code_and_the_column(monkeypatch, panel, outcome, start):
    import hashlib
    cid = f'table6-panel-{panel}'
    table = f'tables/table6_panel_{panel}'
    raw = replay = ''
    rows, focal, expected = [], [], {}
    for i, name in enumerate(('rd', 'sga', 'production', 'aggregate'), start):
        path = f'data/{name}/reg.dta'
        sid = f'{outcome}_{name} / table6_{panel}_{name}'
        expected[sid] = path
        rows.append(dict(scope_id=sid, key=f's{i}'))
        focal.append(dict(scope_id=sid, cell=cid, table=table, estimate=name))
        load = f'use "{path}", clear\nreg y x\n'
        store = f'est store {name}\n'
        raw += load + store
        replay += load + f'display "EXT_SAMPLE s{i} 1 2 2007"\n' + store
    export = f'esttab rd sga production aggregate using "{table}.csv", replace\n'
    raw += export
    replay += export
    task = dict(paper_id='W2046757114', focal=focal)
    with pytest.raises(ValueError, match='exact reviewed'):
        r.rm_panel_inputs(raw, cid, task, rows, True)

    def pin(code):
        hashes = tuple(hashlib.sha256(v.encode()).hexdigest() for v in (code, replay))
        monkeypatch.setitem(r.RM_PANEL_HASHES, cid, hashes)

    pin(raw)
    assert r.rm_panel_inputs(raw, cid, task, rows, True) == expected
    assert r.rm_panel_inputs(replay, cid, task, rows[::-1], False) == expected
    for bad in [raw, replay.replace('sga/', 'rd/'), replay + 'drop x\n']:
        with pytest.raises(ValueError, match='exact reviewed'):
            r.rm_panel_inputs(bad, cid, task, rows, False)
    for bad in [rows[1:], rows + rows[:1], [dict(rows[0], key='s99')] + rows[1:]]:
        with pytest.raises(ValueError, match='scope'):
            r.rm_panel_inputs(raw, cid, task, bad, True)
    for bad in [dict(task, paper_id='other'), dict(task, focal=focal[:-1]),
                dict(task, focal=focal + [dict(focal[0], estimate='aggregate')])]:
        with pytest.raises(ValueError):
            r.rm_panel_inputs(raw, cid, bad, rows, True)
    for bad in [raw.replace('sga/', 'rd/'), raw.replace('est store rd', 'est store sga'),
                raw.replace('esttab rd sga', 'esttab sga rd')]:
        pin(bad)
        with pytest.raises(ValueError, match='table columns'):
            r.rm_panel_inputs(bad, cid, task, rows, True)


def test_submission_link_requires_unlinked_model_and_matching_native_data(tmp_path, monkeypatch):
    monkeypatch.setattr(r, 'ROOT', tmp_path)
    base, job = tmp_path/'prior', tmp_path/'job'
    fit = dict(model_id='m', result_set_id='rs', cell_id='loss', table_basename='tables/loss')
    samples = [dict(sample_id=s, dta_file=f'data/{s}/reg.dta', sas_file=f'data/{s}.sas7bdat')
               for s in ('eq1','eq2')]
    code = 'version 18\nuse "data/eq2/reg.dta", clear\nreg y x\n'
    for root in (base, job/'work'):
        r.write(root/'submission.json', dict(paper_id='p', fits=[fit], samples=samples))
        r.write(root/'stata.ipynb', {'cells':[dict(id='loss', cell_type='code', source=code)]})
        files = {}
        for sample in samples:
            path = sample['dta_file']
            r.write(root/path, [root.name, path])
            files[path] = r.sha(root/path)
        log = root/'runtime/fit.log'
        log.parent.mkdir()
        log.write_text('EXT_SAMPLE s1 12 7 2012\n')
        cell = dict(ok=True, log=str(log), outputs={}, signature=r.reproduction.digest([code,files]))
        outputs = files.copy()
        for sample in samples:
            path = sample['sas_file']
            r.write(root/path, [root.name, path])
            outputs[path] = r.sha(root/path)
        sas = dict(ok=True, handoff=dict(ok=True), outputs=outputs)
        r.write(root/'runtime/latest.json', dict(sas=sas, cells={'loss':cell}))

    model = dict(model_id='m', sample_id=None, result_sets=[dict(result_set_id='rs')])
    r.write(base/'models.json', dict(paper_id='p', models=[model]))
    originals = {f:r.sha(base/f) for f in ('submission.json','stata.ipynb')}
    r.write(base/'outcome.json', dict(paper_id='p', files=originals, fits=[dict(fit,execution_status='executed')]))
    scope = dict(scope_id='m / rs', cell='loss', table='tables/loss', worked=True)
    sources = dict(models='prior/models.json', predecessor='prior/outcome.json')
    task = dict(phase='paper', route='reconstruction', paper_id='p', scopes=[scope], sources=sources,
                samples=[dict(sample_id='accrual')], hashes={k:r.sha(tmp_path/v) for k,v in sources.items()},
                base_code={'work/'+f:dict(path='prior/'+f,sha256=h) for f,h in originals.items()})
    row = dict(scope_id='m / rs', sample_ids=['submission:eq2'], status='extended_full')
    assert r.submission_sample_ids(job,task,[dict(row,sample_ids=['accrual'])],None,{}) == {'m / rs':{'accrual'}}
    with pytest.raises(ValueError):
        r.submission_sample_ids(job,task,[row],None,{})

    monkeypatch.setattr(r, 'source_vintage', lambda *args: {})
    # Bind the receipt to the task, actual cell, code, and handoff hashes.
    def verify(candidate):
        r.write(job/'task.json', task)
        r.write(job/'launch.json', dict(task_sha256=r.sha(job/'task.json'),code=r.payloads(job,task),inputs={}))
        receipt = r.collect_receipt(job,task,ok=True)
        proofs = r.native_proofs(job,task,receipt)
        return r.submission_sample_ids(job,task,[candidate],receipt,proofs)

    assert verify(row) == {'m / rs':{'submission:eq2'}}
    for bad in (['eq2'],['submission:eq1'],['submission:unknown'],['submission:eq2','accrual'],
                'submission:eq2', [123], None):
        with pytest.raises(ValueError):
            verify(dict(row,sample_ids=bad))
    with pytest.raises(ValueError):
        verify(dict(row,status='blocked'))
    for key,value in [('table','tables/other'),('cell','wrong')]:
        with monkeypatch.context() as context:
            context.setitem(scope,key,value)
            with pytest.raises(ValueError):
                verify(row)
    for source_id in ('accrual', None):
        model['sample_id'] = source_id
        r.write(base/'models.json', dict(paper_id='p', models=[model]))
        task['hashes']['models'] = r.sha(base/'models.json')
        if source_id:
            with pytest.raises(ValueError, match='existing extracted'):
                verify(row)
    for root in (base, job/'work'):
        path = root/'data/eq2/reg.dta'
        original = path.read_bytes()
        path.write_bytes(b'changed data')
        with pytest.raises(ValueError, match='Stata handoff'):
            verify(row)
        path.write_bytes(original)
        path = root/'data/eq2.sas7bdat'
        original = path.read_bytes()
        path.write_bytes(b'changed handoff')
        with pytest.raises(ValueError, match='SAS handoff'):
            verify(row)
        path.write_bytes(original)
    extended = job/'work/submission.json'
    original = extended.read_bytes()
    altered = r.read(extended)
    altered['samples'][1]['sas_file'] = 'data/eq1.sas7bdat'
    r.write(extended, altered)
    with pytest.raises(ValueError, match='dataset paths differ'):
        verify(row)
    extended.write_bytes(original)
    # Even a changed notebook with a new launch hash must match the Stata execution.
    path = job/'work/stata.ipynb'
    path.write_text(path.read_text().replace('data/eq2','data/eq1'))
    with pytest.raises(ValueError, match='signature'):
        verify(row)


def test_author_native_stage_uses_actual_runner_id_and_hashes(tmp_path,monkeypatch):
    table=tmp_path/'work'/'table.csv'
    table.parent.mkdir();table.write_text('term,estimate\nx,2\n')
    log=tmp_path/'stdout.bin';log.write_text('EXT_SAMPLE main 35 9 2017\n')
    state=tmp_path/'run.json'
    r.write(state,{'original_inputs_unchanged':True,'stages':[{
        'id':'table3','status':'succeeded','stdout':{'path':str(log),'sha256':r.sha(log)},
        'outputs':[{'path':str(table),'fresh':True,'after_sha256':r.sha(table)}]}]})
    r.write(tmp_path/'launch.json',{'code':{}})
    monkeypatch.setattr(r,'payloads',lambda *args:{})
    receipt={'state':'run.json','state_sha256':r.sha(state),'launch_sha256':r.sha(tmp_path/'launch.json'),
             'code_unchanged':True,'inputs_unchanged':True}
    proofs=r.native_proofs(tmp_path,{'route':'author'},receipt)
    assert proofs=={'table3':[{'stdout.bin':r.sha(log)},{'work/table.csv':r.sha(table)}]}
    log.write_text('changed after the run\n')
    with pytest.raises(ValueError,match='Native log changed'):
        r.native_proofs(tmp_path,{'route':'author'},receipt)


def test_shared_id_rejected_across_two_jobs(tmp_path,monkeypatch):
    monkeypatch.setattr(r,'BASE',tmp_path)
    for pid in ('W1','W2'):
        d=tmp_path/'years_5/pilot'/pid
        (d/'skill').mkdir(parents=True)
        r.write(d/'task.json',{'phase':'pilot','years':5,'paper_id':pid,'skill_files':{}})
        r.write(d/'identity.json',{'task_sha256':r.sha(d/'task.json'),'skill_files':{}})
    a,b=(tmp_path/'years_5/pilot'/pid for pid in ('W1','W2'))
    r.register(a,'thread_1',r.MODEL,'max')
    with pytest.raises(ValueError,match='already uses'):
        r.register(b,'thread_1',r.MODEL,'max')
    with pytest.raises(ValueError,match='actually uses'):
        r.register(b,'thread_2','',' ')
    # The record names whichever model did the work, not a default.
    assert r.register(b,'thread_2','another-model','high')['model']=='another-model'
    r.write(a/'launch.json',{'started_at':'a previous launch'})
    with pytest.raises(ValueError,match='already reserved'):
        r.execute(a)


def test_only_working_and_currently_eligible_cells_are_selected(tmp_path):
    task={'scopes':[{'scope_id':'A','cell':'fit_a','worked':True},{'scope_id':'B','cell':None,'worked':False},
                    {'scope_id':'C','cell':'fit_c','worked':True}]}
    r.write(tmp_path/'work/submission.json',{'fits':[{'cell_id':'fit_a','blocked_reason':None},
            {'cell_id':'fit_unused','blocked_reason':None},{'cell_id':None,'blocked_reason':'Unavailable'}]})
    assert r.selected_cells(tmp_path,task)=={'fit_a'}
    # Another reading of an eligible fit runs with it, a reading of an ineligible fit does not.
    task['focal']=[{'scope_id':'A','cell':'fit_a_firms'},{'scope_id':'C','cell':'fit_c_firms'}]
    assert r.selected_cells(tmp_path,task)=={'fit_a','fit_a_firms'}




def test_setup_preflight_rejects_moved_ado_and_identifies_handoff_case(tmp_path,monkeypatch):
    pyreadstat=pytest.importorskip('pyreadstat')
    pd=pytest.importorskip('pandas')
    monkeypatch.setattr(r,'ROOT',tmp_path)
    ado=tmp_path/'checkout with spaces/output/reproductions/resources/ado';ado.mkdir(parents=True)
    monkeypatch.setattr(r.layout,'active_path',lambda key:ado)
    prior=tmp_path/'accepted';prior.mkdir()
    work=tmp_path/'job/work';work.mkdir(parents=True)
    task={'sources':{'predecessor':'accepted/outcome.json'}}
    samples={'samples':[{'sample_id':'s','dta_file':'data/reg.dta'}]}
    for p in (prior,work):r.write(p/'submission.json',samples)
    (prior/'data').mkdir()
    pyreadstat.write_dta(pd.DataFrame({'ACTDATS':[1000]}),prior/'data/reg.dta')
    lines=['use "data/reg.dta", clear\n','quietly count if e(sample) & year(actdats)>2000\n',
           'display "EXT_SAMPLE key " r(N)\n']
    bad={'id':'analysis','source':['adopath ++ "../git/output/reproduction/ado"\n',*lines]}
    with pytest.raises(ValueError,match='wrong shared ado path'):
        r.preflight_stata_setup(work,task,[bad])
    missing={'id':'analysis','source':['adopath ++ "missing/output/reproductions/resources/ado"\n',*lines]}
    with pytest.raises(ValueError,match='wrong shared ado path'):
        r.preflight_stata_setup(work,task,[missing])
    good={'id':'analysis','source':[f'adopath ++ "{ado}"\n',*lines]}
    assert any('ACTDATS' in w for w in r.preflight_stata_setup(work,task,[good]))


def test_prepared_predecessor_brings_its_record_helpers_and_lock(tmp_path,monkeypatch):
    monkeypatch.setattr(r.reproduction,'RUNS',tmp_path/'runs')
    monkeypatch.setattr(r.reproduction,'PROJECT',tmp_path)
    prior=tmp_path/'attempt_01'
    (prior/'skill_snapshot').mkdir(parents=True);(prior/'scripts').mkdir()
    (prior/'skill_snapshot/SKILL.md').write_text('skill\n')
    for name in ('stata.ipynb','work_item.json','stata.template.ipynb'):r.write(prior/name,{'cells':[]})
    (prior/'design.md').write_text('design\n')
    (prior/'build.sas').write_text('filename code "scripts/classify.py";\n')
    (prior/'scripts/classify.py').write_text('print(1)\n')
    (prior/'preparation.json').write_text('{"inputs": []}\n')
    r.write(prior/'submission.json',{'paper_id':'W1','attempt':1,'construction_sources':['scripts/classify.py'],'fits':[],'samples':[]})
    work=tmp_path/'work';work.mkdir()
    r.stage_reconstruction(work,prior)
    assert (work/'preparation.json').read_bytes()==(prior/'preparation.json').read_bytes()
    assert (work/'scripts/classify.py').read_text()=='print(1)\n'
    assert (tmp_path/'runs/heavy.lock').is_file()


@pytest.mark.parametrize('sas,expected', [
    ('label x="S&P rating";',['p']), ("label x='S&P rating';",[]), ('/* "S&P" */ run;',[]),
    ('%let dir=/a; libname a "&dir";',[]), ('%macro go(year); data "&year"; %mend;',[]),
    ('%bindfile(3,ccmdir) libname ccm "&ccmdir";',[]), ('libname &lib "&&indir&n";',['n']),
    ("call symputx('root',path); libname a \"&root/b\";",[]), ('select max(y) into :last from a; %put "&last &sysdate";',[])])
def test_undefined_macro_in_double_quotes(sas,expected):
    assert r.loose_macros(sas)==expected


def test_table_requested_after_its_estimates_were_cleared():
    good='est clear\nregress y x\nest store m1\nesttab m1 using "a.csv", replace\n'
    assert r.lost_estimates(good)==[]
    assert r.lost_estimates(good+'est clear\nesttab m1 using "b.csv", replace\n')==['m1']
    assert r.lost_estimates("est clear\nregress y x\nest store m`i'\nesttab m1 using \"a.csv\"\n")==[]


@pytest.mark.parametrize('line,keys,faulty', [
    ("display \"EXT_SAMPLE s1 `o' `a' `l'\"",{'s1'},0),
    ("display as text \"EXT_SAMPLE s1 \" as result %9.0f `o' \" \" %9.0f `a' \" \" %4.0f `l'",{'s1'},0),
    ("di \"EXT_SAMPLE s`i' `o' `a' `y'-`m'\"",{'s@'},0),
    ("display \"EXT_SAMPLE s1 \" %9.0f `o' %9.0f `a' %4.0f `l'",set(),1),
    ('display "EXT_SAMPLE s1 50 5 2019"',set(),1),
    ('regress y x',set(),0)])
def test_count_line_must_print_three_separate_computed_numbers(line,keys,faulty):
    found,wrong=r.count_lines(line+'\n')
    assert found==keys and len(wrong)==faulty


def test_focal_results_compare_each_reading_with_its_own_original(tmp_path):
    def captured(b):
        return {'found':True,'name':'m1','terms':{'x':{'b':b,'se':0.5,'t':None,'p':None,'df':30.0}},'matrices':{},
                'scalars':{'N':40.0,'df_r':30.0},'V':{}}
    link={'expression':'_b[x]','statistic_expression':None,'scale':10}
    original=r.focal_value(link,captured(2.0))
    assert original['estimate']==20 and original['se']==5 and original['n']==40 and 0<original['p']<0.001
    assert r.focal_value(link,None) is None
    row={'scope_id':'A','cell':'fit','table':'tables/t','estimate':'m1','link':link,'label':'X','published':'1.9','original':original}
    task={'focal':[dict(row,reading='baseline'),dict(row,reading='firms only',cell='other'),dict(row,scope_id='B')]}
    import unittest.mock as mock
    from scripts import review_execution
    stored={'fit.tsv':{'tables/t':[captured(-1.0)]}}
    with mock.patch.object(review_execution,'parse',lambda path:stored.get(path.name,{})):
        found=r.focal_results(tmp_path,task,'A')
    assert [(x['reading'],x['extended'] and x['extended']['estimate'],x['same_direction']) for x in found]==[
        ('baseline',-10,False),('firms only',None,None)]


def test_relaunch_keeps_the_first_launch_and_needs_a_reason(tmp_path,monkeypatch):
    monkeypatch.setattr(r,'BASE',tmp_path)
    job=tmp_path/'years_5/paper/W1';work=job/'work'
    for name in ('skill','work/data','work/tables','work/runtime/one','work/estimates'):(job/name).mkdir(parents=True)
    task={'phase':'paper','years':5,'paper_id':'W1','skill_files':{},'route':'reconstruction','focal':[],
          'base_code':{'work/build.sas':{},'work/stata.ipynb':{}},'scopes':[{'scope_id':'A','cell':'fit','worked':True}]}
    r.write(job/'task.json',task);r.write(job/'identity.json',{'task_sha256':r.sha(job/'task.json'),'skill_files':{}})
    (work/'build.sas').write_text('data a; run;\n')
    r.write(work/'stata.ipynb',{'cells':[{'id':'fit','cell_type':'code','source':'regress y x','outputs':[{'text':'r(111);'}],'execution_count':1}]})
    (work/'data/reg.dta').write_text('rows');(work/'runtime/one/build.log').write_text('log')
    row=r.initial_row(task['scopes'][0],1);row.update(status='failed',reason='stopped')
    r.write(job/'draft.json',{'analyses':[row]})
    with pytest.raises(ValueError,match='No finished launch'):
        r.relaunch(job,'fix the name')
    for count in range(1,r.MAX_LAUNCHES+1):
        r.write(job/'launch.json',{'started_at':'a'});r.write(job/'receipt.json',{'finished_at':'b','ok':False,'error':'r(111)','proofs':{}})
        with pytest.raises(ValueError,match='State the error'):
            r.relaunch(job,' ')
        if count==r.MAX_LAUNCHES:
            with pytest.raises(ValueError,match='at most'):
                r.relaunch(job,'again')
            break
        assert r.relaunch(job,'fix the name')['launch']==count
        assert not (job/'launch.json').exists() and not list((work/'data').iterdir()) and not (work/'runtime').exists()
    kept=job/'earlier_launches/1'
    assert (kept/'work/runtime/one/build.log').read_text()=='log' and (kept/'code/work/build.sas').is_file()
    assert not list(kept.rglob('*.dta'))                                  # rebuilt data are never kept twice
    assert r.read(job/'draft.json')['analyses'][0]['status']=='pending'
    assert [x['reason'] for x in r.earlier_launches(job)]==['fix the name']*(r.MAX_LAUNCHES-1)


def test_replay_accepts_records_corrected_after_the_accepted_run(tmp_path,monkeypatch):
    """New reproductions need current inputs. A replay needs the inputs that the accepted run recorded."""
    calls=[]
    monkeypatch.setattr(r.reproduction,'matches_frozen_input',lambda *args:calls.append(args) or True)
    monkeypatch.setattr(r.reproduction.prepared_reproduction,'verify_snapshot',lambda *args,**kw:{'fits':[]})
    monkeypatch.setattr(r.reproduction.prepared_reproduction,'sas_root',lambda *args:None)
    monkeypatch.setattr(r.reproduction.prepared_reproduction,'validate_fit_inputs',lambda *args:None)
    monkeypatch.setattr(r.reproduction,'PROJECT',tmp_path)
    (tmp_path/'record.json').write_text('corrected');(tmp_path/'preparation_now.json').write_text('newer')
    work=tmp_path/'work';(work/'skill_snapshot').mkdir(parents=True)
    r.write(work/'stata.template.ipynb',{});r.write(work/'submission.json',{'paper_id':'W1','attempt':1,'fits':[],'samples':[]})
    r.write(work/'work_item.json',{'paper_id':'W1','attempt':1,'skill_sha256':r.reproduction.tree_hash(work/'skill_snapshot'),
        'template_sha256':r.sha(work/'stata.template.ipynb'),'preparation_path':'preparation_now.json','preparation_sha256':'0'*64,
        'source_hashes':{'record.json':'1'*64},'expected_scopes':[]})
    assert len(r.reproduction.validate(work)['errors'])==2 and not calls
    assert r.reproduction.validate(work,frozen=True)['errors']==[] and calls


def test_source_versions_use_the_folder_map_of_prepared_inputs(tmp_path,monkeypatch):
    monkeypatch.setattr(r,'ROOT',tmp_path)
    monkeypatch.delenv('ACCTREPL_SASHELP_ROOT',raising=False)
    monkeypatch.setattr(r.preparation_paths,'prefix_map',lambda root:tmp_path/'map.json')
    monkeypatch.setattr(r.prepared_reproduction,'file_resources',lambda root,report:({},{'zip':{'size':4,'mtime_ns':1}}))
    monkeypatch.setattr(r.layout,'resolve_path',lambda value:tmp_path/value)
    (tmp_path/'sashelp').mkdir();(tmp_path/'sashelp/zipcode.sas7bdat').write_text('rows')
    r.write(tmp_path/'map.json',{'ACCTREPL_SASHELP_ROOT':str(tmp_path/'sashelp')})
    location='${ACCTREPL_SASHELP_ROOT}/zipcode.sas7bdat'
    r.write(tmp_path/'catalog.json',{'datasets':[{'dataset':'sashelp.zipcode','path':location}]})
    work=tmp_path/'job/work';work.mkdir(parents=True)
    r.write(work/'preparation.json',{});r.write(work/'work_item.json',{'catalog_path':'catalog.json'})
    r.write(work/'submission.json',{'source_datasets':['sashelp.zipcode']})
    prepared,library=r.source_vintage(tmp_path/'job',{'route':'reconstruction'})
    assert prepared=={'dataset':'zip','path':None,'bytes':4,'mtime_ns':1}
    assert library['bytes']==4 and library['path']==location              # no private folder in the public record
