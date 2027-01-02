"""Reviewed, isolated SAS-to-Stata replays for the seven accepted deposit studies.

The accepted inventory has tests, not executable Stata cells. Explicitly bind a
test to its accepted and extended code and table before granting a native stage.

This is a record of how we ran and checked these studies on our own installation.
Its paths, models and study rules are fixed on purpose. To rerun a study, use the
code in output/replications/packages/PAPER_ID/code/ and the README section "Run
the code of an extended sample".
"""
from __future__ import annotations

import hashlib
import os
from pathlib import Path
import re
import zipfile

import project_layout as layout

# Only these native handoffs occur in the accepted code. The ICFR file has
# a fixed inspection cohort. It cannot be replaced by a commercial proxy.
HANDOFFS = {
    'W3121551309': ('insider_trades.sas7bdat',),
    'jar-239fb7148174': ('reg.csv',),
    'jar-9fea545b7144': (),
    'jar-be296727cd0c': tuple(name + '.sas7bdat' for name in (
        'reg', 'agreement_summary', 'agreement_gap', 'dq_availability', 'restruct_audit',
        'support', 'summary_actual_audit', 'summary_actual_selection', 'detail_basis_audit',
        'currency_source_audit', 'currency_rate_audit', 'currency_panel_year')),
    'jar-cc4abdad77b1': ('reg.sas7bdat',),
    'jar-edfaefd88238': ('panelA.csv', 'panelB.csv'),
    'jar-f80564c90bf8': ('reg.dta', 'reg_lit.dta'),
}
NOTEBOOK_ONLY = 'jar-239fb7148174'
ROSTER = 'jar-cc4abdad77b1'
ROSTER_HASH = '54778e6d821f0bca50f5caec97525580d5f5cc3f30f6d06334dd8c24c8882754'
ROSTER_FILE = 'work/data/author_cusip_roster.txt'
PLAN = 'frozen/extension_plan.json'
POLICY = 'frozen/runtime_policy.json'
SCRIPT = 'work/deposit_analysis.do'
WRAPPER = 'work/sas_wrapper.sas'
PROPOSAL = 'deposit_proposal.json'
REVIEW = 'deposit_review.json'
GENERATED = (PLAN, POLICY, 'work_item.json', SCRIPT, WRAPPER)
# The owner assigned these seven studies to Claude Sonnet on 2026-12-31. Its effort setting is not visible to the coordinator.
SONNET = {'model': 'claude-sonnet-5-6', 'reasoning_effort': 'not recorded', 'fresh_context': True}
LIMITS = {'wall_seconds': 14400, 'memory_bytes': 16 * 1024**3, 'threads': 2}


def require(ok, why):
    if not ok:
        raise ValueError(why)


def plain(api, root, name):
    p = api.inside(root, name)
    require(p.is_file() and p.stat().st_nlink == 1, 'Expected a plain file: ' + name)
    return p


def checked_write(api, job, name, data):
    p = api.inside(job, name)
    if p.exists():
        plain(api, job, name)
    api.write_bytes(p, data)


def stata_text(api, root, pid):
    parts = []
    if pid != NOTEBOOK_ONLY:
        parts.append(plain(api, root, 'stata_run.do').read_text())
    if pid in (NOTEBOOK_ONLY, ROSTER):
        cells = api.read(plain(api, root, 'stata.ipynb'))['cells']
        parts += [''.join(c['source']) for c in cells if c['cell_type'] == 'code']
    return '\n\n'.join(t.rstrip() for t in parts) + '\n'


def roster(api, job, task):
    item = api.read(api.inside(api.ROOT, task['sources']['deposit_inventory']))
    path = item['deposit_path']
    src = api.inside(api.ROOT, path)
    require(api.sha(src) == item['input_hashes'][path], 'Unverified deposit archive')
    with zipfile.ZipFile(src) as z:
        files = [f for f in z.infolist() if f.filename == 'JohnsonSo_ATC_CUSIP.txt']
        require(len(files) == 1 and files[0].file_size == 87728, 'Unknown CUSIP roster')
        data = z.read(files[0])
    require(hashlib.sha256(data).hexdigest() == ROSTER_HASH, 'CUSIP roster changed')
    checked_write(api, job, ROSTER_FILE, data)
    return {'path': ROSTER_FILE, 'sha256': ROSTER_HASH}


def cohort(task):
    pid = task['paper_id']
    require(task['route'] == 'author_deposit' and task['phase'] == 'paper'
            and task['years'] == 5 and pid in HANDOFFS, 'No authorized deposit replay')
    require(HANDOFFS[pid], 'The fixed ICFR inspection file has no verified continuation')
    return pid


def line_range(code, span):
    lines = code.splitlines()
    require(isinstance(span, list) and len(span) == 2 and all(type(x) is int for x in span)
            and 1 <= span[0] <= span[1] <= len(lines), 'Invalid Stata line range')
    return '\n'.join(lines[span[0]-1:span[1]])


def table_fit(code, span, table, column, width):
    """Follow the specified regression to its stored result and actual table column."""
    segment = line_range(code, span)
    fit = re.compile(r'(?im)^[ \t]*(?:(?:qui\w*|cap\w*|noi\w*)[ \t]+)*'
                     r'(?:reg(?:ress)?|reghdfe|newey|est(?:imates)?\s+restore)\b[^\n]*')
    commands = list(fit.finditer(segment))
    require(len(commands) == 1 and commands[0].start() == 0,
            'Start the line range at one active estimation and end before the next fit')
    start = span[0] - 1
    lines = code.splitlines()
    skip = start
    while skip < len(lines) and lines[skip].rstrip().endswith('///'):
        skip += 1
    require(skip < span[1], 'Include the entire estimator command and its continuation lines')
    estimate = ' '.join(' '.join(lines[start:skip+1]).replace('///', '').split())
    require(not re.search(r'\best(?:imates)?\s+restore\b', estimate, re.I), 'Expected an estimation command')
    target = re.compile(r'^\s*esttab\s+(\w+(?:\s+\w+)*)\s+using\s+"' + re.escape(table) + r'"')
    exports = [(i, m[1].split()) for i, line in enumerate(lines) if (m := target.match(line))]
    require(len(exports) == 1 and len(exports[0][1]) == width,
            'Expected one complete export of the assigned aggregate table')
    end, names = exports[0]
    result = names[column]
    store = re.compile(r'^\s*est(?:imates)?\s+store\s+' + re.escape(result) + r'(?:\s|,|$)')
    slots = [i for i, line in enumerate(lines[:end]) if store.match(line)]
    require(len(slots) == 1 and skip < slots[0] and span[1] <= end
            and not fit.search('\n'.join(lines[skip+1:slots[0]])),
            'Fit does not feed the assigned estimate and table column')
    return estimate, names


def verify_period(pid, sample, binding, original, replay):
    """Match the test's observation dates, including clocks inside the raw source period."""
    begin, end = (sample['sample_period'][k] for k in ('begin', 'end'))
    first, last, later = (binding[k] for k in ('original_begin', 'original_end', 'supported_end'))
    if pid == 'W3121551309':
        # The extracted years contain the half-year split in the accepted SAS program.
        require((begin, end) == (2001, 2012) and sample['sample_id'] == 'insider_trades'
                and binding['scope_id'] == 'h1_alpha / table4_model3'
                and (first, last, later) == ('2001-01-01', '2012-06-30', '2017-06-30'),
                'Use the exact June 30 trade-date cutoff and its five-year extension')
        return
    if pid == NOTEBOOK_ONLY:
        # AQS availability truncates the annual estimates. DD also needs CFO at t+1.
        sid = binding['scope_id']
        levels = re.fullmatch(r'trend_dechow_(levels|changes)_(beta|adj_r2) / time_trend', sid)
        dd = re.fullmatch(r'trend_dd_((lag|current|future)_beta|adj_r2) / time_trend', sid)
        require((begin, end) == (1964, 2014) and sample['sample_id'] == 'main_firm_year'
                and (levels or dd), 'Only the eight accepted annual trends can be extended')
        begin, end = 1974, 2013 if dd else 2014
        table = 'tables/trends_table3_baseline.csv' if dd else 'tables/trends_table2_baseline.csv'
        require(binding['table'] == table, 'Wrong trend table for this time series')
        for program, key, stop in ((original, 'accepted_lines', end), (replay, 'replay_lines', later)):
            line_range(program, binding[key])
            prefix = '\n'.join(program.splitlines()[:binding[key][0] - 1])
            loops = re.findall(r'(?m)^\s*foreach y of numlist (\d{4})/(\d{4})\s*\{\s*$', prefix)
            require(loops and loops[-1] == (str(begin), str(stop)),
                    'Annual trend window differs from the loop supplying the estimates')
    require(all(type(v) is int for v in (first, last, later))
            and (first, last) == (begin, end) and end < later <= end + 5,
            'Test period or verified later coverage differs')


def bindings(api, job, task, plan, original, replay):
    """Check scope coverage, literal evidence, sample clock and counted unit."""
    pid = cohort(task)
    scopes = {s['scope_id']: (i, s) for i, s in enumerate(task['scopes'], 1) if s['worked']}
    rows = api.read(plain(api, job, 'draft.json'))['analyses']
    pending = {r['scope_id']: r['key'] for r in rows if r['status'] == 'pending'}
    require(len(rows) == len(task['scopes']) and {r['scope_id'] for r in rows} ==
            {s['scope_id'] for s in task['scopes']}, 'Missing or repeated draft scope')
    planned = plan['bindings']
    require(isinstance(planned, list) and planned and len(pending) == len(planned)
            and set(pending) == {b['scope_id'] for b in planned},
            'Bind every pending test once and only pending tests')
    require(not re.search(r'(?im)^(?![ \t]*(?:\*|//)).*\blog\s+(?:close|off)\s+(?:_all|AA_RUNNER)\b',
                          replay), 'Keep the native runner capture log open')
    keys, bad_lines = api.count_lines(replay)
    require(not bad_lines and keys == set(pending.values()),
            'Expected a computed sample marker for each planned scope')
    require(len(task['samples']) == 1, 'Ambiguous sample')
    sample = task['samples'][0]
    previous = api.inside(api.ROOT, task['sources']['predecessor'])
    accepted = api.read(previous)['files']
    if pid == 'W3121551309':
        for root, upper in ((previous.parent, '30jun2012'), (job/'work', '30jun2017')):
            sas = plain(api, root, 'build.sas').read_text()
            dates = re.findall(r'(?im)^\s*%let\s+(tr[01])\s*=\s*([^;]+);', sas)
            require(dates == [('tr0', "'01jan2001'd"), ('tr1', f"'{upper}'d")]
                    and 'TRANDATE >= &tr0 and TRANDATE <= &tr1' in sas,
                    'Trade window differs from the reviewed SAS bounds')
    for b in planned:
        sid = b['scope_id']
        require(sid in scopes, 'Only previously executed tests are eligible')
        i, scope = scopes[sid]
        table = scope['table']
        require(table and re.fullmatch(r'tables/[A-Za-z0-9_-]+\.(?:csv|md)', table)
                and b['table'] == table and table in accepted and
                api.sha(api.inside(previous.parent, table)) == accepted[table],
                'Test lacks its hash-bound original aggregate table')
        require(b['key'] == pending[sid] == f's{i}' and b['sample_id'] == sample['sample_id'],
                'Test key or original sample differs')
        verify_period(pid, sample, b, original, replay)
        require(all(isinstance(b[k], str) and b[k].strip() for k in ('basis', 'count_unit')),
                'Describe the actual fit and its counting unit')
        # The pinned outcomes list the supported tests in the accepted esttab column order.
        columns = [name for name, (_, test) in scopes.items() if test['table'] == table]
        args = (table, columns.index(sid), len(columns))
        require(table_fit(original, b['accepted_lines'], *args) == table_fit(replay, b['replay_lines'], *args),
                'Accepted and replay estimators or table columns differ')
        segment = line_range(replay, b['replay_lines'])
        marker = re.compile(r'(?im)^\s*(?:noi\w*\s+)?(?:di|disp\w*)\s+"EXT_SAMPLE\s+'
                            + re.escape(b['key']) + r'\s+')
        require(len(marker.findall(replay)) == 1 and marker.search(segment),
                'Expected one explicit computed marker per reviewed test')
    return sorted({'work/' + b['table'] for b in planned})


def fingerprints(api, job, files, root):
    """Cache large preflight reads only. The runner rehashes all inputs independently."""
    cache = api.inside(job, 'deposit_hashes.json')
    saved = api.read(plain(api, job, cache.name)) if cache.exists() else {}
    result, stamps = [], {}
    for p in files:
        def identity():
            s = p.stat()
            return [s.st_dev, s.st_ino, s.st_size, s.st_mtime_ns, s.st_ctime_ns]
        key = p.relative_to(root).as_posix()
        stamp = identity()
        record = saved.get(key, {})
        digest = record['sha256'] if record.get('stamp') == stamp else api.sha(p)
        require(identity() == stamp and re.fullmatch('[a-f0-9]{64}', digest),
                'Source changed while fingerprinting ' + key)
        stamps[key] = {'stamp': stamp, 'sha256': digest}
        result.append({'dataset': key, 'path': None, 'bytes': stamp[2], 'mtime_ns': stamp[3], 'sha256': digest})
    checked_write(api, job, cache.name, api.encode(stamps))
    return result


def environment():
    sas_root = Path(os.environ.get('ACCTREPL_SAS_ROOT', ''))
    require(sas_root == Path('/storage/sas/base') and sas_root.is_dir(), 'Use the assigned local SAS root')
    runtimes = {k: [layout.runtime_executable(k)] for k in ('sas', 'stata')}
    require(runtimes == {'sas': ['/usr/local/SAS/SASFoundation/9.4/bin/sas_u8'],
                         'stata': ['/usr/local/bin/stata']}, 'Unreviewed runtime')
    libraries = [str(layout.active_path('ado').resolve(strict=True)),
                 str((layout.PROJECT / 'output/executions/resources/stata/plus').resolve(strict=True)),
                 str(Path.home() / 'ado/plus')]
    require(all(Path(p).is_dir() for p in libraries), 'Stata dependency directory missing')
    return sas_root, runtimes, libraries


def resolved(job, task, root, sas_root, members):
    from scripts.extended_deposit_inputs import resolve_inputs
    return resolve_inputs(job, task, root, sas_root, members)


def ado_inputs(api, libraries, program):
    """Pin project runtime files and the installed packages needed by the Stata program."""
    files = set()
    dirs = [Path(name) for name in libraries]
    # The first two are the small, project-managed ado trees. The user's
    # installation is restricted to named package entries in Stata's registry.
    for root in dirs[:2]:
        for path in root.rglob('*'):
            if path.suffix.lower() in {'.ado', '.mata', '.mlib', '.plugin', '.def'}:
                files.add(api.inside(root, path.relative_to(root)))
    if len(dirs) > 2:
        root = dirs[2]
        packages = {'estout.pkg'}
        if re.search(r'(?im)^\s*(?:qui\w*\s+)?(?:reghdfe|ftools)\b', program):
            packages.update(('ftools.pkg', 'reghdfe.pkg'))
        selected, found = False, set()
        for entry in api.inside(root, 'stata.trk').read_text(errors='replace').splitlines():
            kind, _, rel = entry.partition(' ')
            rel = rel.strip()
            if kind == 'N':
                selected = rel in packages
                if selected:
                    found.add(rel)
            elif selected and kind.lower() == 'f' and Path(rel).suffix in {'.ado', '.mata', '.mlib', '.plugin', '.def'}:
                require(re.fullmatch(r'[a-z_]/[A-Za-z0-9_-]+\.[a-z]+', rel), 'Invalid ado dependency')
                files.add(api.inside(root, rel))
        require(packages == found and {Path(p).stem + '.ado' for p in packages} <= {p.name for p in files},
                'Incomplete installed Stata dependencies')
    require(all(p.is_file() for p in files), 'Missing project or installed Stata dependency')
    return [{'path': str(p), 'sha256': api.sha(p)} for p in sorted(files)]


def stages(api, job, task, files, tables, script, env, sources):
    pid = task['paper_id']
    sas_root, runtimes, libraries = env
    sas = f'options set=ACCTREPL_SAS_ROOT "{sas_root}";\n%include "build.sas";\n'
    checked_write(api, job, WRAPPER, sas.encode())
    checked_write(api, job, SCRIPT, script.encode())
    mounts = libraries + [str(p) for p in files]
    policy = dict(schema_version='1.0', sandbox_profile='bwrap', allowed_read_only_roots=mounts,
                  runtime_paths=runtimes, stata_ado_paths=libraries, limits=LIMITS)
    checked_write(api, job, POLICY, api.encode(policy))
    item = {'runtime_policy': {'path': str(job/POLICY), 'sha256': api.sha(job/POLICY)}}
    checked_write(api, job, 'work_item.json', api.encode(item))
    inputs = [{'path': 'work/build.sas', 'sha256': api.sha(job/'work/build.sas')}]
    inputs += [{'path': str(sas_root/s['dataset']), 'sha256': s['sha256']} for s in sources]
    inputs.extend(ado_inputs(api, libraries, script))
    if pid == ROSTER:
        inputs.append(roster(api, job, task))
    outputs = ['work/data/' + f for f in HANDOFFS[pid]]
    require(all(f[5:] in script for f in outputs), 'Stata must read the accepted SAS handoff')
    native = []
    for lang, rel, products in [('sas', WRAPPER, outputs), ('stata', SCRIPT, tables)]:
        native.append(dict(id=lang, language=lang, script=rel, script_sha256=api.sha(job/rel),
                           cwd='work', executable=runtimes[lang][0],
                           depends_on=['sas'] if lang == 'stata' else [],
                           expected_outputs=products, source_entry_points=[Path(rel).name]))
    plan = dict(schema_version='1.0', attempt_id=pid, limits=LIMITS, inputs=inputs, stages=native,
                sandbox={'profile': 'bwrap', 'read_only_paths': mounts})
    checked_write(api, job, PLAN, api.encode(plan))


def assigned(api, person):
    """One of the two kinds of agent that the owner assigned, under the model it actually uses."""
    return any(all(person.get(k) == v for k, v in kind.items()) for kind in (api.WORKER, SONNET))


def verify_review(api, job, proposal):
    review = api.read(plain(api, job, REVIEW))
    worker = proposal['worker']
    require(review.get('proposal_sha256') == api.sha(job/PROPOSAL)
            and review.get('decision') == 'accept', 'Missing or stale independent deposit review')
    reviewer = review['reviewer']
    require(assigned(api, reviewer) and
            re.fullmatch(r'[A-Za-z0-9_-]+', reviewer['agent']) and
            reviewer['agent'] != worker['agent'], 'A separate fresh assigned reviewer is required')
    checks = review['scope_checks']
    require(isinstance(checks, dict) and set(checks) == {b['scope_id'] for b in proposal['bindings']}
            and all(isinstance(v, str) and v.strip() for v in checks.values()),
            'Review every test against the original and extended programs')
    require(review.get('coverage_verified') is True and review.get('unchanged_design') is True and
            isinstance(review.get('source_check'), str) and review['source_check'].strip(),
            'Independent review of later coverage and the design is required')
    return reviewer


def plan_files(api, job, task, evidence):
    paths = ['task.json', 'worker.json', 'deposit_plan.json', 'changes.diff', *task['base_code'],
             *GENERATED, *evidence]
    if task['paper_id'] == ROSTER:
        paths.append(ROSTER_FILE)
    return {p: api.sha(plain(api, job, p)) for p in sorted(paths)}


def runner_hash(api):
    return api.sha(Path(__file__).resolve().parents[1]/'skills/execute-author-analysis/scripts/runner.py')


def prepare(api, job, task):
    """Make a reviewable proposal. A proposal by itself never permits execution."""
    pid = cohort(task)
    require(not (job/'launch.json').exists(), 'Cannot rebuild a launched proposal')
    worker = api.read(plain(api, job, 'worker.json'))
    require(assigned(api, worker), 'A fresh assigned worker is required')
    plan = api.read(plain(api, job, 'deposit_plan.json'))
    prior = api.inside(api.ROOT, task['sources']['predecessor']).parent
    original, replay = (stata_text(api, path, pid) for path in (prior, job/'work'))
    tables = bindings(api, job, task, plan, original, replay)
    evidence = plan['coverage_files']
    require(isinstance(evidence, list) and evidence and len(evidence) == len(set(evidence))
            and all(re.fullmatch(r'work/scratch/[A-Za-z0-9_.-]+\.(?:txt|csv|json|log|lst)', f)
                    and plain(api, job, f).stat().st_size > 0 for f in evidence),
            'List the nonempty, private source coverage checks')
    changed = api.code_changes(job, task)
    require('work/build.sas' in changed and replay != original, 'Missing extended SAS or Stata program')
    env = environment()
    files = resolved(job, task, api.ROOT, env[0], plan['members'])
    require(files, 'Missing licensed inputs')
    sources = fingerprints(api, job, files, env[0])
    for folder in ('work/data', 'work/tables', 'work/logs'):
        api.inside(job, folder).mkdir(exist_ok=True)
    stages(api, job, task, files, tables, replay, env, sources)
    proposal = {'paper_id': pid, 'worker': worker, 'bindings': plan['bindings'], 'inputs': sources,
                'runner_sha256': runner_hash(api), 'files': plan_files(api, job, task, evidence)}
    checked_write(api, job, PROPOSAL, api.encode(proposal))
    blockers = []
    if (job/REVIEW).exists():
        verify_review(api, job, proposal)
    else:
        blockers.append('Independent deposit review required for ' + api.sha(job/PROPOSAL))
    return {'valid': True, 'route': task['route'], 'ready': not blockers, 'blockers': blockers,
            'changed_files': changed, 'native_plan': PLAN, 'proposal_sha256': api.sha(job/PROPOSAL)}


def seal(api, job, task):
    """Pin the pre-launch decision and every reviewed file, including coverage records."""
    pid = cohort(task)
    proposal = api.read(plain(api, job, PROPOSAL))
    plan = api.read(plain(api, job, 'deposit_plan.json'))
    require(proposal['paper_id'] == pid and proposal['bindings'] == plan['bindings']
            and proposal['worker'] == api.read(plain(api, job, 'worker.json'))
            and proposal['files'] == plan_files(api, job, task, plan['coverage_files']),
            'Reviewed files or scope changed after proposal')
    reviewer = verify_review(api, job, proposal)
    return {'proposal_sha256': api.sha(job/PROPOSAL), 'review_sha256': api.sha(job/REVIEW),
            'reviewer': reviewer}


def pristine(api, job, task):
    require(not (job/'runtime').exists(), 'Prior native run found')
    for folder in ['work/data', 'work/tables', 'work/logs']:
        expected = {job/ROSTER_FILE} if task['paper_id'] == ROSTER and folder == 'work/data' else set()
        require(set(api.inside(job, folder).iterdir()) == expected, 'Clear prior handoffs, tables or logs before review')


def vintages(api, job):
    """Check current sizes and times. The isolated runner also checks the content hashes."""
    sources = api.read(plain(api, job, PROPOSAL))['inputs']
    plan = api.read(plain(api, job, PLAN))
    root, _, libraries = environment()
    external = [f for f in plan['inputs'] if Path(f['path']).is_absolute()]
    members = {Path(f['path']): f['sha256'] for f in external if Path(f['path']).is_relative_to(root)}
    ado = [f for f in external if Path(f['path']) not in members]
    require(ado == ado_inputs(api, libraries, plain(api, job, SCRIPT).read_text()),
            'Stata dependencies changed')
    require(len(members) == len(sources) and sources, 'Incomplete deposit input inventory')
    for source in sources:
        p = api.inside(root, source['dataset'])
        stat = p.stat()
        require(members.get(p) == source['sha256'] and source['bytes'] == stat.st_size
                and source['mtime_ns'] == stat.st_mtime_ns, 'Reviewed input changed')
    return sources


def check_run(api, job, task, launch, state):
    proposal = api.read(plain(api, job, PROPOSAL))
    plan = api.read(plain(api, job, PLAN))
    require(launch['deposit_replay'] == seal(api, job, task)
            and launch['task_sha256'] == api.sha(job/'task.json')
            and launch['inputs'] == proposal['inputs']
            and state['plan_sha256'] == api.sha(job/PLAN)
            and state.get('plan_unchanged') is True and state.get('runtime_policy_unchanged') is True
            and state.get('launch_intent_unchanged') is True, 'Unverified deposit execution or plan')
    if not state.get('execution_verified'):
        return False
    sandbox = state['sandbox']
    intent = plain(api, job, 'runtime/intent.json')
    record = api.read(intent)
    inputs = [{'path': str(job/f['path']), 'sha256': f['sha256']} for f in plan['inputs']]
    require(sandbox['profile'] == 'bwrap' and sandbox['setup_verified'] is True
            and sandbox['filesystem_isolation'] is True and sandbox['network_isolation'] is True
            and sandbox['host_home_exposed'] is False
            and state['intent'] == {'path': str(intent), 'sha256': api.sha(intent)}
            and record['runner_sha256'] == proposal['runner_sha256']
            and record['plan_sha256'] == state['plan_sha256']
            and record['inputs'] == state['inputs'] == inputs
            and state['runtime_policy'] == record['runtime_policy'] == api.read(job/'work_item.json')['runtime_policy'],
            'Unverified sandbox, inputs or runner intent')
    stages_by_id = state['stages']
    require([s['id'] for s in stages_by_id] == ['sas', 'stata'], 'Missing deposit stage')
    for stage, expected in zip(stages_by_id, plan['stages'], strict=True):
        require(stage['status'] == 'succeeded' and stage['returncode'] == 0
                and not stage['native_error_detected'] and not stage['timeout']
                and stage['execution_profile'] == 'bwrap'
                and stage['script'] == {'path': str(job/expected['script']), 'sha256': expected['script_sha256']},
                'Unverified deposit stage or program')
        outputs = {o['path']: o for o in stage['outputs']}
        for rel in expected['expected_outputs']:
            p = plain(api, job, rel)
            o = outputs.get(str(p))
            require(o and o['fresh'] and not o.get('before_sha256') and
                    p.stat().st_size > 0 and o['after_sha256'] == api.sha(p),
                    'Missing, stale or changed deposit handoff or aggregate table')
    return True


def bind_scopes(api, job, task, rows, scopes, proofs):
    """Assign the shared Stata stage only to bound tests with matching native evidence."""
    if not any(r['status'] in api.EXTENDED for r in rows):
        return scopes
    require(set(proofs) == {'sas', 'stata'}, 'Missing verified deposit replay')
    by_id = {b['scope_id']: b for b in api.read(job/PROPOSAL)['bindings']}
    native = api.read(job/'runtime/run.json')['stages'][1]
    logs = {Path(f['path']).relative_to(job).as_posix() for f in native['native_logs']}
    result = dict(scopes)
    for r in rows:
        if r['status'] not in api.EXTENDED:
            continue
        sid = r['scope_id']
        b = by_id.get(sid)
        require(b and all(str(r[k]) == str(b[k]) for k in
                ('key', 'original_begin', 'original_end', 'supported_end', 'count_unit'))
                and r['sample_ids'] == [b['sample_id']] and r['artifacts'] == ['work/' + b['table']]
                and r['native_log'] in logs, 'Test, period, table or native log differs from deposit review')
        with plain(api, job, r['native_log']).open(errors='replace') as stream:
            require(sum(line.split()[:2] == ['EXT_SAMPLE', b['key']] for line in stream) == 1,
                    'Expected exactly one output marker for this test')
        result[sid] = dict(scopes[sid], cell='stata')
    return result
