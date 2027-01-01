#!/usr/bin/env python3
"""Coordinate fresh assignments and one extended-period workflow per package."""
from __future__ import annotations

import argparse
import calendar
import difflib
from collections import Counter
from contextlib import contextmanager
from datetime import date, datetime, timezone
import fcntl
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import re
import shutil
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
import project_layout as layout
from scripts import reproduction_runs as reproduction
from scripts import deposit_reproduction
from scripts import extended_deposit_replay as deposits
from scripts import preparation_paths
from scripts import prepared_reproduction
from scripts.feasibility_verdict import matches_frozen_input
from scripts.frozen_extractions import find_extraction
from scripts.publication import check_private_folders
from scripts.sample_scope import require_paper

BASE = ROOT / '.local/runs/extended_replications'
SKILL = ROOT / 'skills/replicate-extended-samples'
PUBLIC = ROOT / 'output/replications/packages'
WORKER = {'model': 'gpt-6-luna', 'reasoning_effort': 'max', 'fresh_context': True}
MODEL = WORKER['model']
MAX_LAUNCHES = 3
BASELINE = 'baseline'
ID = re.compile(r'[A-Za-z0-9][A-Za-z0-9_-]*\Z')
KEY = re.compile(r'[A-Za-z][A-Za-z0-9_]{0,63}\Z')
STATUS = {'extended_full', 'extended_partial', 'no_added_observations', 'not_applicable',
          'blocked', 'prior_unexecuted', 'failed', 'unverified'}
EXTENDED = {'extended_full', 'extended_partial'}
CODE_FILES = ('build.sas', 'stata.ipynb', 'design.md', 'submission.json', 'work_item.json', 'stata.template.ipynb')


def now():
    return datetime.now(timezone.utc).isoformat()


def need(condition, message):
    if not condition:
        raise ValueError(message)


def read(path):
    return json.loads(Path(path).read_bytes())


def encode(obj):
    return (json.dumps(obj, indent=2, ensure_ascii=False, allow_nan=False) + '\n').encode()


def write(path, obj):
    write_bytes(path, encode(obj))


def write_bytes(path, data):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.is_file() and path.read_bytes() == data:
        return
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as f:
        temporary = Path(f.name)
        f.write(data)
        f.flush()
        os.fsync(f.fileno())
    temporary.replace(path)


def sha(path):
    return layout.sha(path)


def tree(root):
    return {p.relative_to(root).as_posix(): sha(p) for p in sorted(root.rglob('*'))
            if p.is_file() and '__pycache__' not in p.parts}


def inside(root, relative):
    name = Path(relative)
    need(not name.is_absolute() and '..' not in name.parts and name.parts, 'Expected a relative file path')
    result = root / name
    need(result.resolve().is_relative_to(root.resolve()) and not any(p.is_symlink() for p in (result,*result.parents)),
         f'Untrusted path: {relative}')
    return result


def bounded_years(value):
    n = int(value)
    need(n > 0, 'years must be a positive integer')
    return n


def root_for(years):
    return BASE / f'years_{bounded_years(years)}'


@contextmanager
def locked(path):
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open('a') as stream:
        fcntl.flock(stream, fcntl.LOCK_EX)
        yield


def inventory(paper=None):
    if paper is not None:
        require_paper(ROOT, paper)
    with layout.active_path('papers_jsonl').open('rb') as f:
        selected = [row for row in map(json.loads, f)
                    if (paper is None or row['paper_id'] == paper)
                    and (row.get('reproduction_path') or row.get('execution_path'))]
    ids = [row['paper_id'] for row in selected]
    need(len(ids) == len(set(ids)) and all(ID.fullmatch(x) for x in ids), 'Expected distinct paper IDs')
    result = []
    for row in selected:
        pid = row['paper_id']
        require_paper(ROOT, pid)
        previous = read(inside(ROOT, row['reproduction_path'])) if row['reproduction_path'] else None
        # Keep separate deposit follow-ups out of the historical batch inventory.
        deposit = previous is not None and previous.get('route') == 'author_deposit'
        rebuilt = previous is not None and (not deposit or paper is not None)
        if not rebuilt and not row['execution_path']:
            continue
        need(not (rebuilt and row['execution_path'] and not deposit), 'Expected one historical route per package')
        paths = {'sample': row['sample_path'], 'models': row['model_path'],
                 'predecessor': row['reproduction_path'] if rebuilt else row['execution_path'],
                 'feasibility': (rebuilt and not deposit and row['feasibility_reproduction_path']) or row['feasibility_execution_path']}
        need(all(paths.values()), f'Missing sample, model or feasibility record for {pid}')
        hashes = {key: sha(inside(ROOT, rel)) for key, rel in paths.items()}
        if rebuilt:
            need(previous['paper_id'] == pid, 'Reconstruction ID mismatch')
            accepted = read((ROOT / paths['predecessor']).parents[1] / 'accepted.json')
            need(hashes['predecessor'] == accepted['outcome_sha256'], 'Accepted reconstruction hash changed')
            if deposit:
                scopes = [{'scope_id': f"{f['model_id']} / {f['result_set_id']}", 'cell': None,
                           'table': f.get('evidence_path'), 'worked': f['execution_status'] == 'executed',
                           'previous_note': f.get('execution_detail') or f.get('blocked_reason')} for f in previous['fits']]
                work_item = Path(paths['predecessor']).with_name('work_item.json')
                paths['deposit_inventory'] = work_item.as_posix()
                hashes['deposit_inventory'] = previous['files']['work_item.json']
            else:
                scopes = [{'scope_id': f"{f['model_id']} / {f['result_set_id']}", 'cell': f['cell_id'],
                           'table': f['table_basename'], 'worked': f['execution_status'] == 'executed',
                           'previous_note': f.get('blocked_reason') or None} for f in previous['fits']]
        else:
            previous = read(ROOT / paths['predecessor'])
            need(previous['package_id'] == pid, 'Execution ID mismatch')
            review = read((ROOT / paths['predecessor']).parent / 'review.json')
            need(hashes['predecessor'] == review['report']['sha256'], 'Accepted author report hash changed')
            paths['local_inputs'] = (Path(paths['predecessor']).parent / 'local_inputs.json').as_posix()
            hashes['local_inputs'] = sha(ROOT / paths['local_inputs'])
            scopes = [{'scope_id': s['stage_id'], 'cell': s['stage_id'], 'worked': s['status'] == 'succeeded',
                       'previous_note': s.get('note')} for s in previous['stage_results']]
        need(scopes and len({s['scope_id'] for s in scopes}) == len(scopes), 'Missing or duplicate predecessor scope')
        route = ('author_deposit' if deposit else 'reconstruction') if rebuilt else 'author'
        result.append({'paper_id': pid, 'doi': row['doi'], 'title': row['title'], 'route': route,
                       'sources': paths, 'hashes': hashes, 'scopes': scopes,
                       'prior_gaps': previous.get('gaps') or previous.get('limitations', [])})
    return sorted(result, key=lambda row: row['paper_id'])


def prepare_inventory(years):
    root = root_for(years)
    with locked(root / 'control.lock'):
        p = root / 'inventory.json'
        data = inventory()
        if p.is_file():
            need(read(p) == data, 'Pinned input inventory differs from current catalog or predecessor')
        else:
            write(p, data)
    return data


def runtime_hashes():
    files = ('scripts/extended_replication_runs.py', 'scripts/reproduction_runs.py',
             'skills/execute-author-analysis/scripts/runner.py', 'project_layout.py')
    return {name: sha(ROOT/name) for name in files}


def freeze(years):
    root = root_for(years)
    prepare_inventory(years)
    with locked(root / 'control.lock'):
        for job in (root / 'pilot').glob('*/task.json'):
            need((job.parent / 'report.json').is_file(), 'Finish and evaluate reserved pilots before freezing')
        target = root / 'sweep_skill'
        if target.exists():
            need(tree(target) == tree(SKILL), 'Full sweep skill is already frozen at another revision')
        else:
            shutil.copytree(SKILL, target, ignore=shutil.ignore_patterns('__pycache__'))
        record = {'skill': tree(target), 'inventory_sha256': sha(root / 'inventory.json'),
                  'runtime_files': runtime_hashes(), 'worker': WORKER, 'years': years}
        manifest = root / 'freeze.json'
        if manifest.exists():
            existing = read(manifest)
            need(all(existing.get(k)==v for k,v in record.items()),'The frozen sweep protocol has changed')
        else:
            write(manifest, record)
    return str(target)


def stage_reconstruction(working, predecessor):
    for name in CODE_FILES:
        shutil.copy2(predecessor / name, working / name)
    shutil.copytree(predecessor / 'skill_snapshot', working / 'skill_snapshot', ignore=shutil.ignore_patterns('__pycache__'))
    reproduction.copy_construction_files(predecessor, working, read(predecessor / 'submission.json'))
    if (predecessor / 'preparation.json').is_file():
        shutil.copy2(predecessor / 'preparation.json', working / 'preparation.json')
    # A prepared run opens the shared lock read-only, so it has to exist before the launch.
    (reproduction.RUNS / 'heavy.lock').parent.mkdir(parents=True, exist_ok=True)
    (reproduction.RUNS / 'heavy.lock').touch(exist_ok=True)
    # Only the published notebook's relative reference changes when copied here.
    nb = read(working / 'stata.ipynb')
    for cell in nb['cells']:
        if cell['cell_type'] != 'code':
            continue
        text = reproduction.source(cell)
        ado = os.path.relpath(layout.active_path('ado'), working)
        text = re.sub(r'(?m)^([ \t]*adopath\s+\+\+\s+)"[^"\n]*/ado"',
                      lambda m: m[1] + '"' + ado + '"', text)
        cell['source'] = text.splitlines(keepends=True)
        cell['outputs'] = []
        cell['execution_count'] = None
    write(working / 'stata.ipynb', nb)
    for name in ['audit', 'scratch', 'data', 'tables', 'figures', '.work']:
        (working / name).mkdir(exist_ok=True)
    reproduction.sync(working)


def stage_author(job, predecessor, previous):
    from scripts import prepare_author_replay
    from scripts import materialize_execution_inputs
    materialize_execution_inputs.prepare(ROOT, predecessor.name)
    plan = prepare_author_replay.stage(predecessor, job, authorization=os.environ.get('ACCTREPL_MATLAB_AUTHORIZATION'))
    shutil.copyfile(plan, job / 'author_plan.json')


def number(value):
    return None if value is None else float(f'{value:.6g}')


def focal_rows(pid, previous):
    """Research-interest rows with their original estimates, from the saved links and the last review run.

    Each reading of an ambiguous specification is listed beside the baseline.
    """
    from review import review_execution
    path = ROOT / 'output/reviews/links' / f'{pid}.json'
    if not path.is_file():
        return []
    printed = {(m['model_id'], x['result_set_id'], x['parameter_id']): x
               for m in read(layout.active_path('model_records', ROOT) / f'{pid}.json')['models']
               for x in [x for v in m['independent_variables'] for x in v['results']] + m['intercept_results']}
    worked = {(f['model_id'], f['result_set_id']) for f in previous['fits'] if f['execution_status'] == 'executed'}
    result = []
    for fit in read(path)['fits']:
        if (fit['model_id'], fit['result_set_id']) not in worked or not fit['cell_id'] or not fit['estimate']:
            continue
        readings = [{'reading': BASELINE, 'cell_id': fit['cell_id'], 'table': fit['table'], 'estimate': fit['estimate'], 'expressions': None},
                    *fit.get('alternatives', [])]
        for reading in readings:
            stored = {f['name']: f for f in review_execution.captured(pid, reading | {'table_basename': reading['table']}, ROOT)}
            for x in fit['links']:
                if not x['research_interest'] or x['link'] != 'linked':
                    continue
                name = (x['estimate'] if reading['reading'] == BASELINE else None) or reading['estimate']
                link = {'expression': (reading['expressions'] or {}).get(x['parameter_id'], x['expression']),
                        'statistic_expression': x['statistic_expression'], 'scale': x['scale']}
                source = printed.get((fit['model_id'], fit['result_set_id'], x['parameter_id']), {})
                result.append({'scope_id': f"{fit['model_id']} / {fit['result_set_id']}", 'reading': reading['reading'],
                               'cell': reading['cell_id'], 'table': reading['table'], 'estimate': name, 'link': link,
                               'label': source.get('label') or x['parameter_id'],
                               'published': ((source.get('reported') or {}).get('estimate') or {}).get('text'),
                               'original': focal_value(link, stored.get(name))})
    return result


def focal_value(link, fit):
    from review import review_compare
    got = review_compare.reproduced(link, fit) if fit else None
    return got and {'estimate': number(got['b']), 'se': number(got['se']), 'p': number(got['p']), 'n': number(fit['scalars'].get('N'))}


def focal_results(job, task, scope_id):
    """Original and extended estimates of one fit, read by script from the captured results."""
    from review import review_execution
    result = []
    for row in task.get('focal', []):
        if row['scope_id'] != scope_id:
            continue
        stored = {f['name']: f for f in review_execution.parse(job/'work/estimates'/f"{row['cell']}.tsv").get(row['table'], []) if f['found']}
        extended, original = focal_value(row['link'], stored.get(row['estimate'])), row['original']
        both = original and extended and None not in (original['estimate'], extended['estimate'])
        result.append({k: row[k] for k in ('reading', 'label', 'published', 'original')} | {
            'extended': extended, 'same_direction': original['estimate'] * extended['estimate'] > 0 if both else None})
    return result


def initial_row(scope, i):
    return {'scope_id': scope['scope_id'], 'key': f's{i}', 'label': scope['scope_id'],
            'sample_ids': [], 'status': 'pending' if scope['worked'] else 'prior_unexecuted',
            'reason': scope.get('previous_note') if not scope['worked'] else '', 'source_evidence': [],
            'original_begin': None, 'original_end': None, 'requested_end': None, 'supported_end': None,
            'last_added': None, 'count_unit': None, 'original_n': None, 'added_n': None,
            'native_log': None, 'artifacts': [], 'comparison': None}


def prepare(phase, pid, years):
    root = root_for(years)
    need(ID.fullmatch(pid) and phase in ('paper', 'pilot', 'sweep'), 'Invalid paper or phase')
    if phase == 'paper':
        items = inventory(pid)
    else:
        items = read(root / 'inventory.json') if (root / 'inventory.json').exists() else prepare_inventory(years)
    item = next((r for r in items if r['paper_id'] == pid), None)
    need(item is not None, 'Unknown package')
    job = root / phase / pid
    with locked(root / 'control.lock'):
        if (job / 'task.json').exists():
            context(job)
            return job
        if phase in ('paper', 'pilot'):
            need(phase == 'paper' or not (root / 'freeze.json').exists(), 'Pilot selection or quota exceeded, or sweep frozen')
            skill = SKILL
        else:
            frozen = read(root / 'freeze.json')
            skill = root / 'sweep_skill'
            need(frozen['skill'] == tree(skill) and frozen['inventory_sha256'] == sha(root/'inventory.json')
                 and frozen['runtime_files'] == runtime_hashes(), 'Invalid sweep snapshot')
        need(not job.exists(), 'Interrupted preparation: inspect before continuing')
        job.mkdir(parents=True)
        try:
            sources = dict(item['sources'])
            for k, p in item['sources'].items():
                if k in ('sample', 'models'):
                    workflow = 'samples' if k == 'sample' else 'models'
                    need(p == f'output/{workflow}/records/{pid}.json', 'Unexpected extraction path: ' + p)
                    source = find_extraction(ROOT, workflow, pid, item['hashes'][k])
                    need(source is not None, 'Pinned source changed: ' + p)
                    sources[k] = source.relative_to(ROOT).as_posix()
                else:
                    need(matches_frozen_input(inside(ROOT, p), item['hashes'][k], ROOT, sha), 'Pinned source changed: ' + p)
            shutil.copytree(skill, job / 'skill', ignore=shutil.ignore_patterns('__pycache__'))
            work = job / 'work'
            work.mkdir()
            predecessor = (ROOT / item['sources']['predecessor']).parent
            previous = read(ROOT / item['sources']['predecessor'])
            base_code = {}
            if item['route'] == 'reconstruction':
                stage_reconstruction(work, predecessor)
                helpers = read(predecessor / 'submission.json').get('construction_sources', [])
                for name in ['build.sas', 'stata.ipynb', 'submission.json', *helpers]:
                    base_code['work/'+name] = {'path': (predecessor / name).relative_to(ROOT).as_posix(), 'sha256': sha(predecessor / name)}
            elif item['route'] == 'author_deposit':
                deposit_reproduction.verify_publication(ROOT, predecessor, previous, with_data=True)
                for name, digest in previous['files'].items():
                    if Path(name).suffix.lower() in deposit_reproduction.CODE:
                        target = inside(work, name)
                        target.parent.mkdir(parents=True, exist_ok=True)
                        shutil.copy2(inside(predecessor, name), target)
                        base_code['work/'+name] = {'path': (predecessor/name).relative_to(ROOT).as_posix(), 'sha256': digest}
            else:
                stage_author(job, predecessor, previous)
                for f in read(predecessor / 'local_inputs.json')['files']:
                    if f['role'] == 'code':
                        base_code[f['path']] = {'path': (predecessor / f['template']).relative_to(ROOT).as_posix(), 'sha256': f['template_sha256']}
            samples = read(ROOT / sources['sample'])
            task = dict(item, sources=sources, schema_version='1.0', phase=phase, years=years, repository=str(ROOT),
                        worker=WORKER, skill_files=tree(job/'skill'), base_code=base_code,
                        samples=[{k:s[k] for k in ('sample_id','sample_label','sample_unit','sample_period','period_detail')} for s in samples['samples']],
                        commands={cmd: [sys.executable,str(Path(__file__).resolve()),cmd,'--job',str(job)]
                                  for cmd in ('validate','execute','finish')})
            if item['route'] == 'reconstruction':
                task['focal'] = focal_rows(pid, previous)
            write(job / 'draft.json', {'paper_id': pid, 'years': years,'sources_checked': [], 'changes': [],
                                       'limitations': [], 'analyses': [initial_row(s,i) for i,s in enumerate(item['scopes'],1)]})
            write(job / 'task.json', task)
            write(job / 'identity.json', {'task_sha256': sha(job / 'task.json'), 'skill_files': tree(job/'skill')})
        except BaseException:
            # No reservation is visible before prepare returns, and nothing has been launched.
            shutil.rmtree(job)
            raise
    return job


def context(job):
    job = Path(os.path.abspath(job))
    need(job == job.resolve() and job.parents[2] == BASE and job.parent.name in ('paper','pilot','sweep')
         and ID.fullmatch(job.name), 'Expected a prepared campaign job')
    task = read(job / 'task.json')
    identity = read(job / 'identity.json')
    need(job.parents[1] == root_for(task['years']) and task['paper_id'] == job.name
         and task['phase'] == job.parent.name and identity['task_sha256'] == sha(job/'task.json')
         and identity['skill_files'] == tree(job/'skill') == task['skill_files'], 'Job identity or skill changed')
    if not (job/'report.json').is_file():
        for key in ('sample', 'models'):
            if key in task.get('sources', {}):
                assigned = inside(ROOT, task['sources'][key])
                need(assigned.is_file() and sha(assigned) == task['hashes'][key],
                     'An extraction changed at its assigned path. Prepare a fresh job with the intended inputs.')
    return job, task


def register(job, agent, model, effort):
    job, task = context(job)
    need(all(isinstance(x,str) and x.strip() for x in (agent,model,effort)),
         'Record the fresh worker with the model and reasoning effort that it actually uses')
    identity = {'agent': agent, 'model': model, 'reasoning_effort': effort, 'fresh_context': True}
    with locked(job.parents[1] / 'control.lock'):
        for p in job.parents[1].glob('*/*/worker.json'):
            if p.parent != job:
                need(read(p)['agent'] != agent, 'Another package already uses this worker')
        path = job / 'worker.json'
        need(not path.exists() or read(path) == identity, 'A worker already owns this package')
        write(path, identity)
    return identity


# Attempt 02 reuses attempt 01's SAS handoff. Its public submission predates
# construction_sources and omitted the parser called by the accepted SAS code.
RATE_PAPER = 'W2050886799'
RATE_TASK = '9d5bb8ee44f6507d8d1acc730a7b1041515ef8a68873974deae8fe0bf54630d3'
RATE_SCRIPT = 'scripts/parse_inputs.py'
RATE_ARCHIVE = Path('.local/runs/reproduction')/RATE_PAPER/'papers'/RATE_PAPER/'attempt_01'
RATE_PIN = {
    'helper': 'f0cc366bcd8b940ee3d876f66b7b544b1c80d58206d975386d182fc9d2bcb5bc',
    'build': '5d1c42c2dbf9afd5f09366ce704d156dbc95843e163043d86aba61fa6abdbf88',
    'sas_log': 'b954b71e8402579d4555277cd07011f4dec9d0da0b2245dac8120b5f83f72bb3',
    'state': '0b53122c9ba8cc9981e33dd3d6e16f6af538371397da1727e676e7f9e041234b',
    'accepted_state': '82138dd3d10c46c91b29f292150bd88ad296be87d60678e0682926cc5eb81e8b',
    'preparation': 'c6cd6afff7aca7cf57f23181af775aa72768676dd061ce7b9af1e686e6db4e86',
    'csv': {
        'cpi_long.csv': '673f1f5f8ca2c98d8def3f00cbf4bd0bda5b29069451fcadd9795aa5fc0caf86',
        'imf_rates_long.csv': '875a90986d4b31be8eb5b8fb2a95d4b4734e49b67b42a02b02c03af6fe2d397c',
        'euribor_long.csv': 'b587ae9d277804e8afb3f3d018de7da094ffcf353713890255ba883a66304a9e',
    },
}


def rate_job(job, task):
    return (job.name == task.get('paper_id') == RATE_PAPER and task.get('years') == 5
            and task.get('phase') == 'paper' and task.get('route') == 'reconstruction'
            and sha(job/'task.json') == RATE_TASK)


def check_rate_csv(root):
    for name, digest in RATE_PIN['csv'].items():
        need(sha(inside(root, 'data/'+name)) == digest, 'Unexpected parser output: '+name)


def rate_source(job, task):
    need(rate_job(job, task), 'No parser restoration approved for this task')
    archive = inside(ROOT, RATE_ARCHIVE)
    accepted = inside(ROOT, task['sources']['predecessor']).parent
    helper = inside(archive, 'helpers/parse_inputs.py')
    need(accepted == ROOT/'output/reproductions/packages'/RATE_PAPER/'attempt_02'
         and sha(helper) == RATE_PIN['helper']
         and sha(inside(archive, 'build.sas')) == sha(inside(accepted, 'build.sas')) == RATE_PIN['build']
         and sha(inside(job, 'work/preparation.json')) == RATE_PIN['preparation']
         and sha(inside(archive, 'runtime/latest.json')) == RATE_PIN['state']
         and sha(inside(accepted, 'runtime/latest.json')) == RATE_PIN['accepted_state'],
         'Rate parser, preparation, archived build or receipt changed')
    old = read(archive/'runtime/latest.json')['sas']
    current = read(accepted/'runtime/latest.json')['sas']
    log = inside(archive, Path(old['log']).relative_to(archive))
    need(current['historical_predecessor'] == {'paper_id':RATE_PAPER, 'attempt':1}
         and old['ok'] and current['ok'] and old['signature'] == current['signature']
         and sha(log) == RATE_PIN['sas_log'] and current['log'] == 'urn:sha256:'+RATE_PIN['sas_log']
         and current['outputs'] == old['outputs']
         and set(old['outputs']) == {'data/reg.dta','data/reg.sas7bdat'},
         'The accepted SAS reuse cannot be verified')
    for name, digest in old['outputs'].items():
        need(sha(inside(archive,name)) == sha(inside(accepted,name)) == digest,
             'The accepted handoff changed: '+name)
    check_rate_csv(archive)
    return helper


def check_rate_work(job):
    work = job/'work'
    sas = inside(work,'build.sas').read_text()
    need(sha(inside(work,RATE_SCRIPT)) == RATE_PIN['helper']
         and read(inside(work,'submission.json')).get('construction_sources') == [RATE_SCRIPT]
         and sas.count('parse_inputs.py') == 1
         and sas.splitlines().count('filename pyout pipe "python -B scripts/parse_inputs.py";') == 1,
         'The restored rate parser or its invocation changed')


def restore_rate_parser(job):
    job, task = context(job)
    with locked(job/'native.lock'):
        need(rate_job(job,task) and not any((job/name).exists() for name in
             ('launch.json','report.json','earlier_launches','work/runtime')),
             'Expected the approved unlaunched rate assignment')
        source_checks(job,task)
        helper = rate_source(job,task)
        target = inside(job, 'work/'+RATE_SCRIPT)
        build, sub = (inside(job, 'work/'+name) for name in ('build.sas','submission.json'))
        need(not target.exists() and sha(build) == RATE_PIN['build']
             and sha(sub) == task['base_code']['work/submission.json']['sha256'],
             'Restore only into the pristine working copy')
        spec, body = read(sub), build.read_bytes()
        need(not spec.get('construction_sources') and body.count(b'helpers/parse_inputs.py') == 1,
             'Unexpected input program')
        spec['construction_sources'] = [RATE_SCRIPT]
        write_bytes(target, helper.read_bytes())
        write_bytes(build, body.replace(b'helpers/parse_inputs.py', RATE_SCRIPT.encode()))
        write(sub, spec)
        check_rate_work(job)
        return {'paper_id':job.name, 'restored':RATE_SCRIPT, 'sha256':sha(target)}


def source_checks(job, task):
    for key, rel in task['sources'].items():
        need(matches_frozen_input(inside(ROOT, rel), task['hashes'][key], ROOT, sha), 'Pinned source changed: '+rel)
    for source in task['base_code'].values():
        need(sha(inside(ROOT,source['path'])) == source['sha256'], 'Accepted code changed: '+source['path'])
    if rate_job(job, task) and (job/'work'/RATE_SCRIPT).exists():
        check_rate_work(job)
    if task['route'] == 'author_deposit':
        deposit_reproduction.verify_work(ROOT, read(ROOT / task['sources']['deposit_inventory']), with_data=True)
    if task['phase'] == 'sweep':
        frozen = read(job.parents[1]/'freeze.json')
        need(frozen['skill'] == task['skill_files'] and frozen['runtime_files'] == runtime_hashes(),
             'Sweep protocol differs from its frozen skill or native runtime')


def author_runner():
    path = ROOT / 'skills/execute-author-analysis/scripts/runner.py'
    spec = importlib.util.spec_from_file_location('extended_author_runner', path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def author_builders(job, task, plan, original):
    """Bind existing preparation programs to the focal package's screened source inventory."""
    stages = {s['id']:s for s in original['stages']}
    extra = [s for s in plan['stages'] if s['id'] not in stages]
    if not extra:
        return {}
    needed = {parent for s in plan['stages'] for parent in s['depends_on']}
    # Verify any additional source program against this paper's authorized archive.
    import zipfile
    package_dir = inside(ROOT, task['sources']['predecessor']).parent
    recipe = read(package_dir / 'local_inputs.json')
    source_zip = inside(ROOT, recipe['archive']['path'])
    need(sha(source_zip) == recipe['archive']['sha256'], 'Author archive checksum mismatch')
    package = job / 'frozen' / 'source_builders'
    package.mkdir(exist_ok=True)
    known = {}
    with zipfile.ZipFile(source_zip) as archive:
        for stage in extra:
            entries = stage.get('source_entry_points', [])
            need(len(entries) == 1, 'Identify one source program per additional stage')
            name = entries[0]
            selected = [i for i in archive.infolist() if i.filename == name and not i.is_dir()]
            need(len(selected) == 1 and selected[0].file_size <= 16 * 1024 * 1024, 'Missing, ambiguous or oversized source program')
            target = inside(package, name)
            write_bytes(target, archive.read(selected[0]))
            known[name] = sha(target)
    suffixes = {'r':'.r','matlab':'.m','stata':'.do'}
    builders = {}
    for stage in extra:
        entries = stage.get('source_entry_points',[])
        need(stage['id'].startswith('prepare_') and stage['id'] in needed and len(entries)==1,
             'Additional author stages must be dependencies tied to one existing preparation program')
        member = entries[0]
        raw_code = inside(package,member)
        need(member in known and sha(raw_code)==known[member] and
             raw_code.suffix.lower()==suffixes.get(stage['language']), 'Unsupported or unverified author builder')
        working = inside(job,stage['script'])
        need(working.is_relative_to(job/'work') and working.suffix.lower()==raw_code.suffix.lower(),
             'Stage the existing builder as reviewed source code under work/')
        builders[stage['script']] = {'path':os.path.relpath(raw_code,ROOT), 'sha256':known[member],
                                     'member':member}
    return builders


def author_plan(job):
    plan = read(job / 'author_plan.json')
    original = read(job / 'frozen/original_plan.json')
    approved = {s['id']: s for s in original['stages']}
    task = read(job/'task.json')
    author_builders(job,task,plan,original)
    need(any(s['id'] in approved for s in plan['stages']), 'Include a previously accepted analysis stage')
    for s in plan['stages']:
        prev = approved.get(s['id'])
        if prev is not None:
            need(prev['language'] == s['language'], 'Unexpected author stage language')
    need(plan['attempt_id'] == job.name, 'Author plan must use the assigned paper ID as attempt_id')
    plan_path = job / 'frozen/extension_plan.json'
    write(plan_path, plan)
    author_runner().validate_plan(job, plan_path)
    return plan_path


def selected_cells(job,task):
    original = {s['cell'] for s in task['scopes'] if s['worked']}
    fits = read(job/'work/submission.json')['fits']
    cells = original & {f['cell_id'] for f in fits if not f.get('blocked_reason')}
    scopes = {s['scope_id'] for s in task['scopes'] if s['cell'] in cells}
    return cells | {r['cell'] for r in task.get('focal', []) if r['scope_id'] in scopes}


def loose_macros(sas):
    """Names after & inside double quotes that the program never defines, such as the P in "S&P"."""
    text = re.sub(r'/\*[\s\S]*?\*/', ' ', sas)
    used = {m.lower() for s in re.findall(r'"([^"]*)"', text) for m in re.findall(r'(?<!&)&([A-Za-z_]\w*)', s)}
    known = {m.lower() for m in re.findall(r'%(?:let|do)\s+(\w+)\s*=', text, re.I)}
    known |= {m.lower() for m in re.findall(r'''symputx?\s*\(\s*['"](\w+)''', text, re.I)} | {m.lower() for m in re.findall(r':\s*(\w+)', text)}
    # A name may also reach a macro as a call argument, as in %bindfile(3,ccmdir).
    for names in re.findall(r'%(?:global|local)\s+([^;]+);', text, re.I) + re.findall(r'%(?:macro\s+)?\w+\s*\(([^)"]*)\)', text, re.I):
        known |= {w.lower() for w in re.findall(r'\w+', names)}
    return sorted(m for m in used - known if not m.startswith('sys'))


def lost_estimates(code):
    """Stored estimates that a table requests after `est clear` has removed them."""
    kept, cleared, lost = set(), False, []
    for line in re.sub(r'///[^\n]*\n', ' ', code).splitlines():
        if re.match(r'\s*(?:est(?:imates)?|eststo)\s+clear\b', line):
            kept, cleared = set(), True
            continue
        kept |= set(re.findall(r'\b(?:est(?:imates)?\s+sto(?:re)?|eststo)\s+([^\s:,]+)', line))
        table = re.match(r'\s*(?:qui(?:etly)?\s+)?esttab\s+([^,]*?)\s*(?:\busing\b|,|$)', line)
        if table and cleared and not any(re.search(r"[`$*?]", k) for k in kept):
            lost += [n for n in table[1].split() if re.fullmatch(r'[A-Za-z_]\w*', n) and n not in kept]
    return lost


def count_lines(code):
    """Keys of the EXT_SAMPLE lines a cell prints, and the lines whose three counts are typed in or can run together."""
    keys, faulty = set(), []
    for line in re.sub(r'///[^\n]*\n', ' ', code).splitlines():
        line = line.strip()
        if not re.match(r'(?:qui\w*\s+|noi\w*\s+)*di(?:splay)?\s.*"EXT_SAMPLE\b', line):
            continue
        body = re.sub(r"`[^`']*'", '@', line[line.index('"'):])          # a macro or number becomes @
        printed = ''
        for text, other in re.findall(r'"([^"]*)"|(\S+)', body):
            printed += text if not other else '' if other.startswith('%') or other in ('as', 'text', 'result', 'txt', 'res') else '@'
        match = re.fullmatch(r'EXT_SAMPLE\s+(\S+)\s+@\s+@\s+@(?:-@)*\s*', printed)
        if match:
            keys.add(match[1])
        else:
            faulty.append(line)
    return keys, faulty


def launch_blockers(job, task):
    """Mistakes that cost earlier extensions their launch. An empty list means that the job can run."""
    work, found = job/'work', []
    if names := loose_macros((work/'build.sas').read_text()):
        found.append('build.sas: SAS would read ' + ', '.join('&'+n for n in names) + ' in double-quoted text as a macro. Use single quotes.')
    selected = selected_cells(job,task)
    cells = {c['id']: reproduction.clean_code(reproduction.source(c)) for c in read(work/'stata.ipynb')['cells'] if c.get('id') in selected}
    for cid, code in cells.items():
        if lost := lost_estimates(code):
            found.append(f"Cell {cid}: a table uses {', '.join(lost)} after `est clear`. Export before clearing.")
    lines = {cid: count_lines(code) for cid, code in cells.items()}
    for cid, (_, faulty) in lines.items():
        found += [f'Cell {cid}: print three computed numbers with a space between them: {line}' for line in faulty]
    where = {s['scope_id']: s['cell'] for s in task['scopes']}
    for row in read(job/'draft.json')['analyses']:
        cid = where.get(row['scope_id'])
        if row['status'] != 'pending' or cid not in cells:
            continue
        keys, faulty = lines[cid]
        # A key built in a loop, such as s`i', is only known once the cell runs.
        if row['key'] not in keys and not faulty and not any('@' in key for key in keys):
            found.append(f"Cell {cid}: add display \"EXT_SAMPLE {row['key']} `original' `added' `last'\" with computed locals for {row['scope_id']}")
    return found


def code_changes(job, task):
    """Write every difference from the accepted code to changes.diff and return the changed files."""
    def lines(path):
        if path.suffix != '.ipynb':
            return path.read_text(errors='replace').splitlines(keepends=True)
        return [l if l.endswith('\n') else l+'\n' for c in read(path)['cells']
                for l in [f"[{c.get('id')}]", *reproduction.source(c).splitlines(keepends=True)]]
    changed, text = [], []
    for name, origin in sorted(task['base_code'].items()):
        diff = list(difflib.unified_diff(lines(ROOT/origin['path']), lines(inside(job,name)), 'accepted/'+name, name, n=1))
        if diff:
            changed.append(name)
            text += diff
    if rate_job(job, task):
        name = 'work/'+RATE_SCRIPT
        changed.append(name)
        text += list(difflib.unified_diff([], lines(inside(job,name)), 'omitted-from-accepted-package', name))
    write_bytes(job/'changes.diff', ''.join(text).encode())
    return changed


def preflight_stata_setup(work, task, cells):
    """Check setup before reserving the only workflow; inspect column metadata, never observations."""
    ado=layout.active_path('ado').resolve()
    predecessor=inside(ROOT,task['sources']['predecessor']).parent
    prior=read(predecessor/'submission.json')['samples']
    current=read(work/'submission.json')['samples']
    originals={s['sample_id']:s['dta_file'] for s in prior}
    handoffs={s['dta_file']:originals[s['sample_id']] for s in current if s['sample_id'] in originals}
    warnings=[]
    cache={}
    for cell in cells:
        source=reproduction.source(cell)
        for name in re.findall(r'(?im)^\s*adopath\s+\+\+\s+"([^"$\n]+)"',source):
            path=Path(name)
            if path.name == 'ado':
                need((work/path).resolve()==ado and ado.is_dir(),
                     f"Stata cell {cell['id']} sets the wrong shared ado path. Use {os.path.relpath(ado,work)} from this job's work directory.")
        datasets=re.findall(r'(?im)^\s*use\s+"([^"\n]+)"\s*,\s*clear\b',source)
        if len(datasets)!=1 or datasets[0] not in handoffs or re.search(r'(?im)^\s*(?:cap(?:ture)?\s+)?ren(?:ame)?\s',source):
            continue
        original=inside(predecessor,handoffs[datasets[0]])
        if not original.is_file():
            continue
        if original not in cache:
            try:
                import pyreadstat
            except ImportError:
                names=[]
            else:
                try:
                    names=pyreadstat.read_dta(original,metadataonly=True)[1].column_names
                except (OSError,ValueError,pyreadstat.ReadstatError):
                    names=[]
            cache[original]={name.lower():name for name in names}
        schema=cache[original]
        diagnostic_lines=[]
        for block in source.split('EXT_SAMPLE')[:-1]:
            diagnostic_lines.extend(line for line in block.splitlines()[-18:]
                                    if re.match(r'^\s*(?:(?:qui(?:etly)?|cap(?:ture)?)\s+)*(?:count|su(?:mm(?:arize)?)?|tab(?:ulate)?)\s',line,re.I))
        for word in sorted(set(re.findall(r'\b[A-Za-z_]\w*\b(?!\s*\()', '\n'.join(diagnostic_lines)))):
            actual=schema.get(word.lower())
            if actual and actual!=word:
                warnings.append(f"Stata cell {cell['id']} uses {word} in a sample diagnostic; the accepted handoff contains {actual}. Verify the exact Stata name or normalize it explicitly before running.")
    return warnings


def validate(job):
    job, task = context(job)
    source_checks(job,task)
    if task['route'] == 'author_deposit':
        if (job/'launch.json').is_file():
            need(read(job/'launch.json')['deposit_replay'] == deposits.seal(sys.modules[__name__], job, task),
                 'Launched deposit plan changed')
            return {'valid': True, 'route': task['route'], 'native_plan': deposits.PLAN, 'ready': False}
        if (job/'deposit_plan.json').is_file():
            return deposits.prepare(sys.modules[__name__], job, task)
        return {'valid': True, 'route': task['route'], 'native_plan': None}
    if task['route'] == 'reconstruction':
        work = job / 'work'
        if rate_job(job, task):
            check_rate_work(job)
        need(not (work/'runtime/latest.json').exists() or (job/'launch.json').exists(), 'Found a predecessor run in the fresh work area')
        reproduction.sync(work)
        checks = reproduction.validate(work, frozen=True)
        need(checks['valid'], 'Native preflight failed: ' + '; '.join(checks['errors']))
        selected = selected_cells(job,task)
        cells=[c for c in read(work/'stata.ipynb')['cells'] if c.get('id') in selected]
        for c in cells:
            need(re.search(r'using\s+"[^"\n]+\.(?:md|rtf|csv|tex)"', reproduction.source(c), re.I),
                 'A selected Stata cell needs a literal aggregate output path: '+c['id'])
        changed, blockers = code_changes(job,task), []
        if not (job/'launch.json').exists():
            checks['warnings'].extend(preflight_stata_setup(work,task,cells))
            blockers = launch_blockers(job,task)
            if not any(name.endswith(('.sas','.py','.java')) for name in changed):
                checks['warnings'].append('The SAS construction is unchanged. Confirm where the original end date is applied.')
        return {'valid': True, 'route': task['route'], 'ready': not blockers, 'blockers': blockers,
                'warnings': checks['warnings'], 'changed_files': changed}
    if (job/'author_plan.json').exists():
        author_plan(job)
    return {'valid': True, 'route': task['route'], 'author_plan': (job/'author_plan.json').exists()}


def source_vintage(job,task):
    if task['route'] == 'author_deposit':
        return deposits.vintages(sys.modules[__name__], job)
    if task['route'] == 'author':
        plan = read(job/'author_plan.json')
        return [{'path': f['path'], 'sha256': f['sha256']} for f in plan['inputs']]
    sub = read(job / 'work/submission.json')
    item = read(job / 'work/work_item.json')
    catalog = read(layout.resolve_path(item['catalog_path']))
    paths = {d['dataset']:d['path'] for d in catalog['datasets']}
    result, folders = [], {}
    if (job/'work/preparation.json').is_file():
        report = read(job/'work/preparation.json')
        folders = read(preparation_paths.prefix_map(ROOT))
        result = [{'dataset':name,'path':None,'bytes':v['size'],'mtime_ns':v['mtime_ns']}
                  for name, v in sorted(prepared_reproduction.file_resources(ROOT, report)[1].items())]
    for name in sub.get('source_datasets', []):
        location = paths[name]
        local = re.sub(r'\$\{(\w+)\}', lambda m: folders.get(m[1], m[0]), location)
        stat = Path(os.path.expandvars(local)).stat()
        result.append({'dataset':name,'path':location,'bytes':stat.st_size,'mtime_ns':stat.st_mtime_ns})
    return result


def payloads(job,task):
    files = list(task['base_code'])
    if rate_job(job, task):
        check_rate_work(job)
        files.append('work/'+RATE_SCRIPT)
    if task['route'] == 'author_deposit':
        files.extend([deposits.WRAPPER, deposits.SCRIPT])
    if task['route'] == 'author':
        plan = read(job/'author_plan.json')
        files.extend(s['script'] for s in plan['stages'])
    return {p:code_digest(inside(job,p)) for p in sorted(set(files))}


# The reviewed filing pipeline processes each full text with eight workers.
# This allowance is bound to one five-year job and its entire reviewed code map.
FILING_TASK_SHA256 = 'bca8c0e857270584a0a9d088e9736ba2e45fecc82c84c42c229ff99cc8d2aacf'
FILING_CODE_SHA256 = '4707af2eb790eb8879c618f950876abe09dc05884c4ebaf3441206ef887e9398'
# The first fresh token stream failed before estimation. The second code
# map differs only by retaining the PRX handle initialized on row one.
FILING_RETAIN_SHA256 = '71a63f55b07639c0f97766607a5872440f8787465e7ef2f41acdd217624a7c5a'
FILING_FAILURE = {
    'launch.json': '65789a3279020b4f151640a31de0e46ff09dfc723dcb49784f64a0c8eebb99cf',
    'receipt.json': '5a511e8cce2ccce12b3e9de4db8f453dc1b8ac7c008a73091570e2e70361339e',
    'record.json': '7b221be46a2a40deb5d5f11fc8971a1e730e8fdb2a6b1686eb03d1dc66e1c7ea',
}
# The second controller session stopped during tagging. Reconciliation
# found no handoff or verified cells. Only that exact interruption permits
# one further launch of the same repaired code with the 18-hour allowance.
FILING_INTERRUPTION = {
    'launch.json': '0d27ffe0c3fee6bb25ed20532a3f8bfaf4664e9e17af6f6f02c7d24a55773479',
    'receipt.json': '21614ec3c9b92329fc9315cca2e2b1d06a5ef235b27f75ba0b6e447d8a05d1dc',
    'record.json': '2d49b3e29d86e7cba2993e66339201811a59bbf4b6cd3bb9332ded17d637e8fe',
}


def filing_timeout(job, task, task_sha256, codes):
    if (job.name == task.get('paper_id') == 'W3123833412' and task.get('phase') == 'paper'
            and task.get('route') == 'reconstruction' and task.get('years') == 5
            and task_sha256 == FILING_TASK_SHA256):
        packed = json.dumps(codes, sort_keys=True, separators=(',', ':')).encode()
        digest = hashlib.sha256(packed).hexdigest()
        if digest == FILING_CODE_SHA256:
            return 18 * 60 * 60
        if digest == FILING_RETAIN_SHA256:
            history = job/'earlier_launches'
            pins = [FILING_FAILURE]
            if (history/'2').exists():
                pins.append(FILING_INTERRUPTION)
            prior = set()
            records = []
            for index, expected in enumerate(pins, 1):
                old = history/str(index)
                need(not old.is_symlink() and all(
                    (old/name).is_file() and not (old/name).is_symlink() and sha(old/name) == pin
                    for name, pin in expected.items()), 'Filing retry requires the reviewed failed launch')
                records.append(read(old/'record.json'))
                previous = read(old/'launch.json')
                prior.add(previous['worker']['agent'])
                if index == 2:
                    stopped = read(old/'receipt.json')
                    need(previous['code'] == codes and previous['task_sha256'] == task_sha256
                         and stopped['launch_sha256'] == expected['launch.json']
                         and stopped.get('recovered_after_interruption') and not stopped['ok']
                         and not stopped['proofs'] and stopped['state'] is None
                         and stopped['code_unchanged'] and stopped['inputs_unchanged']
                         and len(prior) == 2, 'Unverified filing interruption')
            need(earlier_launches(job) == records, 'Filing retry requires the reviewed failed launch')
            worker = read(job/'worker.json')
            need(worker.get('agent') and worker == dict(WORKER, agent=worker['agent'])
                 and worker['agent'] not in prior,
                 'Filing retry requires a fresh worker')
            return 18 * 60 * 60
    return None  # Keep the native runner's default for all other jobs.


def check_timeout(job, task, launch, receipt):
    approved = filing_timeout(job, task, launch.get('task_sha256'), launch['code'])
    need(launch.get('timeout_seconds') == receipt.get('timeout_seconds') == approved,
         'Native timeout differs from the reviewed launch')
    if approved is not None:
        need(launch['task_sha256'] == sha(job/'task.json'), 'Filing task changed')


def collect_receipt(job, task, **result):
    launch = read(job/'launch.json')
    state = job/('work/runtime/latest.json' if task['route']=='reconstruction' else 'runtime/run.json')
    receipt = {'finished_at':now(), 'launch_sha256':sha(job/'launch.json'), **result,
               'state':state.relative_to(job).as_posix() if state.is_file() else None,
               'state_sha256':sha(state) if state.is_file() else None, 'proofs':{}}
    try:
        if 'timeout_seconds' in launch:
            receipt['timeout_seconds'] = launch['timeout_seconds']
        check_timeout(job, task, launch, receipt)
        receipt['code_unchanged'] = payloads(job,task)==launch['code']
        receipt['inputs_unchanged'] = source_vintage(job,task)==launch['inputs']
        if rate_job(job, task):
            need(launch.get('rate_parser') == RATE_PIN, 'Missing restored parser proof')
            receipt['rate_parser'] = launch['rate_parser']
            if receipt['ok']:
                check_rate_csv(job/'work')
        # The helper verifies a saved proof set only on subsequent reads.
        receipt['proofs'] = native_proofs(job,task,{k:v for k,v in receipt.items() if k!='proofs'})
    except (ValueError,KeyError,OSError) as error:
        receipt.update(ok=False,integrity_error=str(error))
    return receipt


def execute(job, *, deposit_review_sha256=None):
    job, task = context(job)
    with locked(job / 'native.lock'):
        if (job / 'launch.json').exists():
            raise ValueError('Scientific launch already reserved; inspect receipt/status. No automatic retry.')
        need((job/'worker.json').is_file() and not (job/'report.json').exists(), 'A fresh assigned, unfinished job is required')
        checked = validate(job)
        need(not checked.get('blockers'), 'Correct before launching: ' + ' | '.join(checked.get('blockers', [])))
        extra = {}
        if task['route'] == 'author_deposit':
            need(checked.get('ready') and checked.get('native_plan') == deposits.PLAN,
                 'This deposit outcome has no registered native stages for an extension. '
                 'A runnable extension needs a reviewed replay plan binding the accepted tests to native stages.')
            deposits.pristine(sys.modules[__name__], job, task)
            extra['deposit_replay'] = deposits.seal(sys.modules[__name__], job, task)
            need(deposit_review_sha256 == extra['deposit_replay']['review_sha256'],
                 'Supply --deposit-review-sha256 with the digest confirmed by the independent reviewer')
        elif deposit_review_sha256 is not None:
            raise ValueError('A deposit review is only valid for an authorized deposit')
        elif task['route'] == 'reconstruction':
            work = job / 'work'
            if rate_job(job, task):
                rate_source(job, task)
                extra['rate_parser'] = RATE_PIN
            need(selected_cells(job,task), 'No previously executed analysis cell is eligible for a native replay')
            need(not (work/'runtime').exists() and not any((work/'data').rglob('*.dta'))
                 and not any((work/'data').rglob('*.sas7bdat')), 'Fresh reconstruction must start without datasets or prior runtime state')
        else:
            need((job/'author_plan.json').is_file(), 'A reviewed author plan is required')
        codes = payloads(job,task)
        inputs = source_vintage(job,task)
        task_hash = sha(job/'task.json')
        timeout = filing_timeout(job, task, task_hash, codes)
        if timeout is not None:
            extra['timeout_seconds'] = timeout
        write(job/'launch.json', {'started_at':now(),'task_sha256':task_hash,
                                  'code':codes,'inputs':inputs,'worker':read(job/'worker.json'), **extra})
        try:
            if task['route'] == 'reconstruction':
                options = {'timeout': timeout} if timeout is not None else {}
                native = reproduction.run(job/'work',include_cells=selected_cells(job,task),frozen=True,**options)
            else:
                native = author_runner().run(job,job/'frozen/extension_plan.json')
        except BaseException as error:
            receipt = collect_receipt(job,task,ok=False,error=f'{type(error).__name__}: {error}')
            write(job/'receipt.json',receipt)
            raise
        receipt = collect_receipt(job,task,ok=bool(native.get('ok',native.get('execution_verified',False))))
        write(job/'receipt.json',receipt)
    return receipt


# Only this stopped build of the rate study is authorized to use a reviewed handoff.
# Keep these pins separate from RATE_PIN, which was already sealed at launch.
RATE_STOP = {
    'launch': 'b62e538c8e2b9c2dcbae34043520e3d0c6792dc7012f1626a8de36328552a788',
    'receipt': 'bb748f2e24dbfae28d851bd909c303c1d33f026b40c94eaace32fb3adca88cd7',
    'log': '55801bc674b898eaa7762671eabdafad1ed45b33b468d661e056e6e1e65a1ae0',
    'dataset': 'bb143aa87aced996cadbedee97ff29f89613eb063ff3c06ea2b805c2270ea6b7',
    'diagnostics': {
        'data/lot_covariance.sas7bdat': 'f709947806fc5625b099ebddfa82fa112adf9a99ad8e95415cc3e148baf969c8',
        'data/lot_diagnostics.sas7bdat': '0853414e067184b8460e4fcd54dcc586ecf2865c4618c71592524c0f9e2a0e7d',
        'data/lot_attrition.sas7bdat': '52f07167663933d3fa2914f5391c474f36ffa30523788847ac2c8f63233d512d',
        'runtime/lot_parameters.sas7bdat': '02c8a829d4e226a2e7fbaf27e618219dd74b9c15fe77f03846b13c6998bf524a',
    },
}
RATE_CELLS = frozenset({
    'table4_liquidity_factor', 'table4_log_bid_ask_spread', 'table4_log_price_impact',
    'table4_log_total_trading_costs', 'table4_zero_returns', 'table5_cost_of_capital', 'table5_tobins_q',
})


def rate_warning_checks(job, task, launch, stopped_receipt, sub, sas, checked):
    """The warned 13-month fit and paired 12-month fit must both be unused."""
    need(rate_job(job, task) and sha(job/'launch.json') == RATE_STOP['launch']
         and sha(stopped_receipt) == RATE_STOP['receipt']
         and launch.get('rate_parser') == read(stopped_receipt).get('rate_parser') == RATE_PIN
         and checked['log_sha256'] == RATE_STOP['log'] and checked['hessian_warnings'] == 1
         and sas['outputs'] == {'data/reg.sas7bdat': RATE_STOP['dataset']},
         'Different rate study warning stop')
    need(sub.get('paper_id') == RATE_PAPER and selected_cells(job, task) == RATE_CELLS
         and [(s['sas_file'],s['dta_file'],s['key']) for s in sub['samples']] ==
             [('data/reg.sas7bdat','data/reg.dta',['code','fye'])],
         'Unexpected rate study sample or estimation cells')
    check_rate_csv(job/'work')
    for name, digest in RATE_STOP['diagnostics'].items():
        need(sha(inside(job/'work', name)) == digest, 'Changed rate warning diagnostic: '+name)
    return dict(excluded_from_both_draws=1, excluded_from_benchmark=1, verified_pair_exclusion=True,
                verified_covariance_rank=True, diagnostic_files=RATE_STOP['diagnostics'])


def nlmixed_binding(job, task, launch, state, review_sha256, stopped_receipt):
    """Verify the separate pre-Stata review of the assigned trading-cost estimates."""
    need(task['route'] == 'reconstruction' and task['phase'] == 'paper' and task['years'] == 5
         and task['paper_id'] == job.name and job.name in ('W3121319242', RATE_PAPER),
         'No reviewed handoff authorized for this job')
    need(re.fullmatch(r'[a-f0-9]{64}', review_sha256), 'Expected the independent review SHA-256')
    work = job / 'work'
    sas = state['sas']
    rt = Path(sas['log']).parent
    need(rt.parent == work / 'runtime' and re.fullmatch(r'\d{8}T\d{12}Z', rt.name)
         and inside(work, 'runtime/' + rt.name) == rt, 'Expected the assigned SAS runtime')
    path = inside(rt, 'extension_review.json')
    need(sha(path) == review_sha256, 'Independent warning review changed')
    review = read(path)
    reviewer = review['reviewer']
    agent = reviewer['agent']
    need(isinstance(agent, str) and ID.fullmatch(agent) and agent != launch['worker']['agent']
         and reviewer == dict(WORKER, agent=agent), 'A different fresh Luna Max reviewer is required')
    sub = read(work / 'submission.json')
    need(read(work / 'work_item.json')['route'] == prepared_reproduction.ROUTE,
         'Expected a prepared reconstruction')
    signature = reproduction.construction_signature(work, sub)
    checked = reproduction.reviewed_nlmixed(work, sub, state, signature, review['review_sha256'])
    warnings = checked['hessian_warnings']
    # The general reproduction runner also tolerates a site configuration warning.
    # This extension permits only the reviewed final-Hessian warnings.
    with Path(sas['log']).open(errors='replace') as stream:
        n = sum(bool(re.match(r'^[ \t]*WARNING\b', line, re.I)) for line in stream)
    need(n == warnings, 'Additional SAS warning outside the reviewed groups')
    if job.name == RATE_PAPER:
        specific = rate_warning_checks(job, task, launch, stopped_receipt, sub, sas, checked)
    else:
        need(selected_cells(job, task) == {'panel_a_col6', 'panel_b_col6'}
             and [(s['sas_file'],s['dta_file']) for s in sub['samples']] ==
                 [('data/liquidity_panel.sas7bdat','data/liquidity_panel/reg.dta')],
             'Unexpected liquidity sample or estimation cells')
        specific = dict(verified_exact_medians=True)
    expected = dict(paper_id=job.name, reviewer=reviewer, launch_sha256=sha(job / 'launch.json'),
                    receipt_sha256=sha(stopped_receipt), review_sha256=checked['review_sha256'],
                    checked_hessian_groups=warnings, excluded_from_cost_and_factor=warnings,
                    **specific)
    need(reproduction.digest(review) == reproduction.digest(expected), 'Incomplete or mismatched independent review')
    return dict(review_sha256=review_sha256, reviewer=reviewer, sas_returncode=1,
                stopped_receipt_sha256=expected['receipt_sha256'], proof=checked)


def resume_nlmixed(job, review_sha256):
    """Continue the reviewed SAS warning stop once, without another SAS build."""
    job, task = context(job)
    with locked(job / 'native.lock'):
        need(not (job / 'report.json').exists(), 'The report is final')
        source_checks(job, task)
        work = job / 'work'
        stop = inside(job, 'receipt.json')
        prior = read(stop)
        launch = read(inside(job, 'launch.json'))
        need(prior.get('ok') is False and not prior.get('proofs') and not prior.get('error')
             and not prior.get('integrity_error') and 'nlmixed_handoff' not in prior
             and prior.get('state') == 'work/runtime/latest.json' and prior.get('code_unchanged') is True
             and prior.get('inputs_unchanged') is True, 'Expected an unreviewed SAS warning stop')
        latest = inside(job, prior['state'])
        need(prior['launch_sha256'] == sha(job / 'launch.json') and prior['state_sha256'] == sha(latest)
             and launch['task_sha256'] == sha(job / 'task.json') and launch['worker'] == read(job / 'worker.json')
             and payloads(job,task) == launch['code'] and source_vintage(job,task) == launch['inputs'],
             'Launch identity, code, sources or native state changed')
        state = read(latest)
        binding = nlmixed_binding(job, task, launch, state, review_sha256, stop)
        rt = Path(state['sas']['log']).parent
        saved = inside(rt, 'extension_stop.json')
        dta = 'data/reg.dta' if job.name == RATE_PAPER else 'data/liquidity_panel/reg.dta'
        need(not saved.exists() and not inside(work, dta).exists(),
             'A handoff has already been reserved or Stata data exist')
        # Reserve before either native step. Keep the original receipt and runtime execution.json intact.
        write_bytes(saved, stop.read_bytes())
        need(sha(saved) == binding['stopped_receipt_sha256'], 'Warning receipt changed')
        try:
            handoff = reproduction.run(work, stage='sas', reviewed_log=binding['proof']['review_sha256'], frozen=True)
            if handoff['ok']:
                new = read(latest)
                need(new['sas']['nlmixed_review'] == binding['proof'] and new['sas']['ok']
                     and new['sas']['returncode'] == 1 and not new['cells']
                     and source_vintage(job, task) == launch['inputs'] and payloads(job, task) == launch['code'],
                     'Changed inputs, code or unexpected reviewed handoff state')
                handoff = reproduction.run(work, stage='stata', include_cells=selected_cells(job, task), frozen=True)
        except BaseException as error:
            receipt = collect_receipt(job, task, ok=False, nlmixed_handoff=binding,
                                      error=f'{type(error).__name__}: {error}')
            write(stop, receipt)
            raise
        receipt = collect_receipt(job, task, ok=bool(handoff['ok']), nlmixed_handoff=binding)
        write(stop, receipt)
        return receipt


def verify_nlmixed_handoff(job, task, launch, state, receipt):
    sas = state['sas']
    binding = receipt.get('nlmixed_handoff')
    need(binding and sas.get('ok') and sas.get('returncode') == 1 and sas.get('handoff',{}).get('ok')
         and sas.get('nlmixed_review') == binding['proof'], 'Unbound reviewed SAS handoff')
    rt = Path(sas['log']).parent
    need(rt.parent == job/'work/runtime' and rt.resolve() == rt, 'Unexpected reviewed runtime')
    stopped = inside(rt, 'extension_stop.json')
    original = inside(rt, 'execution.json')
    earlier = read(stopped)
    need(earlier['state_sha256'] == sha(original) and earlier['launch_sha256'] == receipt['launch_sha256']
         and earlier['ok'] is False and not earlier['proofs'], 'Original warning receipt changed')
    checked = nlmixed_binding(job, task, launch, read(original), binding['review_sha256'], stopped)
    need(checked == binding, 'Changed review or warning evidence')
    if job.name == RATE_PAPER:
        need(sas['log'] == read(original)['sas']['log']
             and sas['outputs'].get('data/reg.sas7bdat') == RATE_STOP['dataset']
             and set(sas['outputs']) == {'data/reg.sas7bdat', 'data/reg.dta'}
             and set(state['cells']) <= RATE_CELLS
             and (not receipt.get('ok') or set(state['cells']) == RATE_CELLS),
             'Unexpected rate study handoff or Stata cells')
    for name, digest in sas['outputs'].items():
        need(sha(inside(job / 'work', name)) == digest, 'Reviewed handoff data changed')


def parse_period(value):
    s = str(value)
    need(re.fullmatch(r'\d{4}(?:-\d{2}(?:-\d{2})?)?',s), f'Invalid period {value!r}')
    parts = list(map(int,s.split('-')))
    day = date(*(parts+[1,1])[:3])
    return day, len(parts)


def extend(value, years):
    day, precision = parse_period(value)
    year = day.year + years
    last = calendar.monthrange(year,day.month)[1]
    return day.replace(year=year, day=min(day.day,last)).isoformat()[:(4,7,10)[precision-1]]


def endpoint(value):
    day, precision = parse_period(value)
    if precision == 1:
        return date(day.year,12,31)
    if precision == 2:
        return day.replace(day=calendar.monthrange(day.year,day.month)[1])
    return day


def native_proofs(job, task, receipt):
    if not receipt or receipt.get('integrity_error') or not receipt.get('state') or receipt.get('code_unchanged') is not True or receipt.get('inputs_unchanged') is not True:
        return {}
    state = inside(job,receipt['state'])
    launch = read(job/'launch.json')
    check_timeout(job, task, launch, receipt)
    if rate_job(job,task):
        need(launch.get('rate_parser') == receipt.get('rate_parser') == RATE_PIN,
             'Restored parser evidence changed')
        if receipt['ok']:
            check_rate_csv(job/'work')
    need(sha(state) == receipt['state_sha256'] and sha(job/'launch.json') == receipt['launch_sha256']
         and payloads(job,task) == launch['code'], 'Post-run state or code changed')
    d = read(state)
    scopes = {}
    def checked_path(p):
        rel = Path(p).relative_to(job).as_posix()
        return rel, inside(job,rel)
    if task['route'] == 'reconstruction':
        sas = d.get('sas', {})
        resumed_rate = (job.name == RATE_PAPER and receipt['launch_sha256'] == RATE_STOP['launch']
                        and (d.get('cells') or sas.get('handoff') or receipt.get('ok')))
        warned = job.name in ('W3121319242', RATE_PAPER) and sas.get('returncode') == 1
        if resumed_rate or sas.get('nlmixed_review') or (d.get('cells') and (receipt.get('nlmixed_handoff') or warned)):
            verify_nlmixed_handoff(job, task, launch, d, receipt)
        for cid, cell in d.get('cells',{}).items():
            if not cell.get('ok') or not reproduction.cell_log_valid(cell):
                continue
            rel, log = checked_path(cell['log'])
            outputs = {'work/'+name: value for name,value in cell['outputs'].items()}
            scopes[cid] = ({rel:sha(log)},outputs)
    else:
        need(d.get('original_inputs_unchanged') is True, 'Author input changed')
        if task['route'] == 'author_deposit':
            if not deposits.check_run(sys.modules[__name__], job, task, launch, d):
                need(not receipt.get('proofs'), 'Unsuccessful execution cannot establish deposit proof')
                return {}
        for s in d.get('stages',[]):
            if s['status'] != 'succeeded':
                continue
            logs, outputs = {}, {}
            for f in [*s.get('native_logs',[]),s.get('stdout',{})]:
                if f and f.get('path'):
                    rel, p = checked_path(f['path'])
                    need(sha(p)==f['sha256'],'Native log changed')
                    logs[rel] = f['sha256']
            for f in s.get('outputs',[]):
                if f.get('fresh') and f.get('after_sha256'):
                    rel, p = checked_path(f['path'])
                    outputs[rel] = f['after_sha256']
            scopes[s['id']] = (logs,outputs)
    sealed = {key:list(value) for key,value in scopes.items()}
    if 'proofs' in receipt:
        need(sealed == receipt['proofs'], 'Native evidence has changed since the replay completed')
    return sealed


def single_stata_input(code):
    """Only a single direct, unconditional DTA load can establish a missing sample link."""
    lines = [line.strip() for line in code.splitlines()
             if line.strip() and not line.lstrip().startswith(('*', '//'))]
    loads = [i for i, line in enumerate(lines) if re.match(r'(?i)^use\b', line)]
    need(len(loads) == 1, 'Expected one direct Stata dataset load')
    i = loads[0]
    need(all(re.match(r'(?i)^(version|set|adopath|which)\s', line) and '///' not in line
             for line in lines[:i]), 'Conditional or ambiguous Stata dataset load')
    match = re.fullmatch(r'use\s+"(data/[\w./-]+\.dta)"\s*,\s*clear', lines[i], re.I)
    need(match, 'Expected a literal Stata dataset path')
    other = '\n'.join(lines[:i] + lines[i+1:])
    # Reject indirect/multiple reads, including prefixed commands, even when one
    # of the loads is the expected dataset. An unclear link requires review.
    need(not re.search(r'(?im)\b(use|sysuse|webuse|useold|u|import|insheet|infile|infix|input|'
                       r'append|merge|joinby|cross|frlink|frames?|odbc|do|run|include|python|mata|'
                       r'snapshot|jdbc|xmluse|readstat)\b'
                       r'|^(?:(?:cap\w*|qui\w*|noi\w*)\s+)*clear\b|\.dta\b|/\*|#delimit', other),
         'Ambiguous Stata dataset source')
    return match[1]


# The reviewed EDGAR cell has three independent use/reg/store blocks followed
# by one set of table exports. Permit only this exact accepted source, with
# computed sample counts inserted after each corresponding stored estimate.
EDGAR_CELL_SHA256 = 'ba9b8c6cbfaa19c7270cc965bb776373717595fc3be826baadd5295ff0aa0e29'
EDGAR_BLOCKS = (
    ('W126_table6_m4_10k / table6_model4', 'm10k', 'data/tenk/reg.dta'),
    ('W126_table6_m4_10k_sb / table6_model4', 'm10ksb', 'data/tenksb/reg.dta'),
    ('W126_table6_m4_10q / table6_model4', 'm10q', 'data/tenq/reg.dta'),
)


def edgar_counts(key):
    need(isinstance(key, str) and KEY.fullmatch(key), 'Invalid EDGAR sample marker key')
    return ('quietly count if e(sample) & calyear <= 2001\n'
            'local ext_before = r(N)\n'
            'quietly count if e(sample) & calyear > 2001 & !missing(calyear)\n'
            'local ext_after = r(N)\n'
            'quietly summarize calyear if e(sample), meanonly\n'
            'local ext_last = r(max)\n'
            f'display "EXT_SAMPLE {key} `ext_before\' `ext_after\' `ext_last\'"\n')


def edgar_inputs(code, task, rows, original):
    """Map the three reviewed unconditional loads. No arbitrary multi-load cells."""
    keys = {a['scope_id']: a['key'] for a in rows}
    need(task['paper_id'] == 'W1264111865' and len(rows) == len(keys) == 3
         and set(keys) == {s for s, _, _ in EDGAR_BLOCKS} and len(set(keys.values())) == 3,
         'Unexpected EDGAR scopes or duplicate keys')
    links = {}
    for sid, name, path in EDGAR_BLOCKS:
        readings = {(q['cell'], q['table'], q['estimate']) for q in task['focal'] if q['scope_id'] == sid}
        need(readings == {('baseline-model4', 'tables/table6_model4', name)},
             'EDGAR result does not match the stored table column')
        store = f'est store {name}\n'
        if not original:
            instrumented = store + edgar_counts(keys[sid])
            need(code.count(instrumented) == 1, 'Expected computed counts immediately after EDGAR estimate')
            code = code.replace(instrumented, store)
        links[sid] = path
    need(hashlib.sha256(code.encode()).hexdigest() == EDGAR_CELL_SHA256,
         'EDGAR sample link requires the exact reviewed three-load cell')
    loads = re.findall(r'(?m)^use "(data/[\w./-]+\.dta)", clear$', code)
    stores = re.findall(r'(?m)^est store (\w+)$', code)
    need(loads == [p for _, _, p in EDGAR_BLOCKS] and stores == [s for _, s, _ in EDGAR_BLOCKS]
         and 'esttab ' + ' '.join(stores) + ' using "tables/table6_model4.csv"' in code,
         'EDGAR loads, estimates and table columns must agree')
    return links


# Each reviewed Table 6 panel loads four different RM samples. The only
# changes in the replay are four e(sample) counts after the regressions.
# Pin both versions because all four regressions in a panel have identical
# right-hand sides and the table columns must follow the load order.
RM_PANEL_HASHES = {
    'table6-panel-a': ('8c3e4aa9b8f00cdf5629e5170c8feee5a5d9febd7993bd9d3d2a665a7594cb0b',
                       '89bc3c56642a0379f1a9ef221101d40f3d8e3228b1aa6cc9b9f9a820f95df5a6'),
    'table6-panel-b': ('7207af5d07920a3d8062b703681530a51c370711b96d1686193a7bbfb82779ca',
                       '139849539fbe3b31059f3b552ae89b9c28d001dec859b31f78e72a9fe206eaa5'),
}


def rm_panel_inputs(code, cid, task, rows, original):
    """Bind only the audited performance panels to their actual Table 6 datasets."""
    need(task['paper_id'] == 'W2046757114' and cid in RM_PANEL_HASHES and
         hashlib.sha256(code.encode()).hexdigest() == RM_PANEL_HASHES[cid][0 if original else 1],
         'RM links require the exact reviewed panel and execution stage')
    names = ['rd', 'sga', 'production', 'aggregate']
    paths = [f'data/{name}/reg.dta' for name in names]
    panel = cid[-1]
    outcome, first = ('adjroa', 1) if panel == 'a' else ('adjcfo', 5)
    table = f'tables/table6_panel_{panel}'
    need(re.findall(r'(?m)^use "([^"]+)", clear$', code) == paths and
         re.findall(r'(?m)^est store (\w+)$', code) == names and
         f'esttab {" ".join(names)} using "{table}.csv"' in code,
         'RM loads, estimates and table columns must agree')
    links = {}
    for i, (name, path) in enumerate(zip(names, paths), first):
        sid = f'{outcome}_{name} / table6_{panel}_{name}'
        keys = [a['key'] for a in rows if a['scope_id'] == sid]
        readings = {(f['cell'], f['table'], f['estimate']) for f in task['focal'] if f['scope_id'] == sid}
        need(keys == [f's{i}'] and readings == {(cid, table, name)},
             'RM scope must match the reviewed sample marker and stored estimate')
        links[sid] = path
    return links


def submission_sample_ids(job, task, rows, receipt, proofs):
    """Resolve only requested submission:ID references, scoped to one verified fit."""
    extracted = {s['sample_id'] for s in task['samples']}
    allowed = {s['scope_id']: extracted for s in task['scopes']}
    need(all(isinstance(row['sample_ids'], list) and all(isinstance(s, str) and s for s in row['sample_ids'])
             for row in rows), 'Expected a list of sample IDs')
    requests = [row for row in rows if set(row['sample_ids']) - extracted]
    if not requests:
        return allowed
    need(task['route'] == 'reconstruction' and receipt and proofs and receipt.get('proofs') == proofs
         and receipt.get('state') == 'work/runtime/latest.json', 'Unknown extracted sample ID or missing native proof')
    need(read(job/'launch.json')['task_sha256'] == sha(job/'task.json'), 'Launch belongs to another task')
    source_checks(job, task)
    models = read(inside(ROOT, task['sources']['models']))
    predecessor = inside(ROOT, task['sources']['predecessor'])
    prior = read(predecessor)
    need(models['paper_id'] == prior['paper_id'] == task['paper_id'], 'Wrong paper in sample evidence')

    def one(matches, label):
        found = list(matches)
        need(len(found) == 1, 'Missing or ambiguous '+label)
        return found[0]

    def verified_inputs(root, original):
        if original:
            for name in ('submission.json', 'stata.ipynb'):
                need(sha(inside(root, name)) == prior['files'][name], 'Accepted sample evidence changed')
        sub = read(inside(root, 'submission.json'))
        need(sub['paper_id'] == task['paper_id'], 'Submission belongs to another paper')
        state = read(inside(root, 'runtime/latest.json'))
        sas = state['sas']
        need(sas['ok'] and sas['handoff']['ok'], 'Unverified SAS to Stata handoff')
        data = {}
        for sample in sub['samples']:
            name = sample['dta_file']
            need(name not in data and sha(inside(root, name)) == sas['outputs'].get(name),
                 'Unverified or duplicate Stata handoff: '+name)
            data[name] = sas['outputs'][name]
        cells = read(inside(root, 'stata.ipynb'))['cells']
        verified, links = {}, {}
        for row in requests:
            scope_id = row['scope_id']
            scope = one((s for s in task['scopes'] if s['scope_id'] == scope_id), 'assigned scope')
            cid = scope['cell']
            need(scope['worked'] and row['status'] in EXTENDED and cid in proofs,
                 'Only a verified extended reconstruction may use a submission sample')
            refs = row['sample_ids']
            need(len(refs) == 1 and re.fullmatch(r'submission:[A-Za-z0-9_-]+', refs[0]),
                 'Unknown extracted sample ID. Expected one explicit submission:ID')
            sample_id = refs[0].split(':', 1)[1]
            sample = one((s for s in sub['samples'] if s['sample_id'] == sample_id), 'submission sample')
            fit = one((f for f in sub['fits'] if f"{f['model_id']} / {f['result_set_id']}" == scope_id),
                      'submission fit')
            need(fit['cell_id'] == cid and fit['table_basename'] == scope['table'] and not fit.get('blocked_reason'),
                 'Submission sample must match the assigned fit, cell and table')
            if original:
                model = one((m for m in models['models'] if m['model_id'] == fit['model_id']), 'extracted model')
                need('sample_id' in model and model['sample_id'] is None,
                     'Use the existing extracted model sample ID')
                one((r for r in model['result_sets'] if r['result_set_id'] == fit['result_set_id']),
                    'extracted result set')
                one((f for f in prior['fits'] if f.get('execution_status') == 'executed' and
                     all(f[k] == fit[k] for k in ('model_id','result_set_id','cell_id','table_basename'))),
                    'accepted executed fit')
            if cid not in verified:
                cell = one((c for c in cells if c['cell_type'] == 'code' and c['id'] == cid), 'Stata cell')
                code = reproduction.source(cell)
                actual = layout.executed_cell_source(root, cid, code, ROOT)
                saved = state['cells'][cid]
                need(saved['ok'] and saved['signature'] == reproduction.digest([actual, data]),
                     'Stata cell signature does not bind the recorded data')
                if task['paper_id'] == 'W1264111865' and cid == 'baseline-model4':
                    verified[cid] = edgar_inputs(actual, task, rows, original)
                elif task['paper_id'] == 'W2046757114' and cid in RM_PANEL_HASHES:
                    verified[cid] = rm_panel_inputs(actual, cid, task, rows, original)
                else:
                    path = single_stata_input(actual)
                    verified[cid] = {s['scope_id']: path for s in task['scopes'] if s['cell'] == cid}
            need(scope_id in verified[cid], 'No verified dataset for the requested scope')
            need(sample['dta_file'] == verified[cid][scope_id], 'Stata cell uses a different submission dataset')
            sas_file = sample['sas_file']
            need(sha(inside(root, sas_file)) == sas['outputs'].get(sas_file), 'Unverified SAS handoff')
            links[scope_id] = (sas_file, verified[cid][scope_id])
        return links

    need(verified_inputs(predecessor.parent, True) == verified_inputs(job/'work', False),
         'The original and extended dataset paths differ')
    for row in requests:
        allowed[row['scope_id']] = set(row['sample_ids'])
    return allowed


def check_row(row, scope, sample_ids, years, proofs, job, launched):
    status = row['status']
    need(status in STATUS and KEY.fullmatch(row['key']), 'Invalid disposition or native proof key')
    need(bool(row['reason'].strip()) and isinstance(row['source_evidence'],list) and row['source_evidence']
         and all(isinstance(s,str) and s.strip() for s in row['source_evidence']), 'Every analysis requires a reason and source references')
    need(set(row['sample_ids']) <= sample_ids, 'Unknown extracted sample ID')
    need(scope['worked'] == (status != 'prior_unexecuted'), 'Prior execution disposition changed')
    original, target = row['original_end'], row['requested_end']
    if original is not None:
        need(target is not None and str(target)==extend(original,years), 'Requested endpoint must equal original end + configured years')
    else:
        need(target is None, 'Requested endpoint needs an established original end')
    if status in ('failed','unverified'):
        need(launched, 'A failed or unverified scientific run requires a launch')
    if status not in EXTENDED:
        need(not row['artifacts'] and row.get('added_n') in (None,0), 'Only verified fits may publish extension outputs or positive counts')
        return
    need(bool(row['sample_ids']) and bool(row['count_unit']) and bool(row['comparison']), 'A successful scope requires sample link, count unit and comparison or limits')
    need(isinstance(row['artifacts'],list) and row['artifacts'], 'Successful scope needs fresh aggregate output')
    need(type(row['original_n']) is int and row['original_n'] > 0 and type(row['added_n']) is int and row['added_n']>0,
         'A pooled extension requires original and added observations')
    need(original is not None and row['original_begin'] is not None and row['supported_end'] is not None
         and row['last_added'] is not None, 'A successful scope needs dated coverage')
    need(parse_period(row['original_begin'])[0] <= endpoint(original) < endpoint(row['last_added'])
         <= endpoint(row['supported_end']) <= endpoint(target), 'Inconsistent intended and observed extension dates')
    need((status == 'extended_full') == (endpoint(row['supported_end'])==endpoint(target)), 'Full vs partial extension contradicts supported endpoint')
    need(scope['cell'] in proofs, 'The actual native fit cell/stage did not succeed')
    logs, outputs = proofs[scope['cell']]
    log = row['native_log']
    need(log in logs and sha(inside(job,log))==logs[log], 'Native evidence must belong to the actual successful cell/stage')
    marker = f"EXT_SAMPLE {row['key']} {row['original_n']} {row['added_n']} {row['last_added']}"
    with inside(job,log).open(errors='replace') as stream:
        need(any(' '.join(line.split())==marker for line in stream), 'Cannot verify fit counts and last observation in native log: '+marker)
    for rel in row['artifacts']:
        need(rel in outputs and sha(inside(job,rel))==outputs[rel], 'Expected fresh hash-bound aggregate output of this fit')
        need(Path(rel).suffix.lower() in {'.md','.csv','.rtf','.tex','.pdf','.png','.xlsx','.xls','.xml','.txt'},
             'Publish aggregate tables/figures only')


def report_scopes(job, task, rows, scopes, proofs):
    if task['route'] == 'author_deposit':
        return deposits.bind_scopes(sys.modules[__name__], job, task, rows, scopes, proofs)
    return scopes


def paper_outcome(rows):
    """Count all stages, but grade only the study's applicable analyses."""
    counts = dict(sorted(Counter(row['status'] for row in rows).items()))
    eligible = {
        row['status'] for row in rows
        if row['status'] != 'prior_unexecuted'
        and not (row['status'] == 'not_applicable' and not row.get('sample_ids')
                 and row.get('original_end') is None)
    }
    if eligible == {'extended_full'}:
        outcome = 'extended_full'
    elif eligible & EXTENDED:
        outcome = 'extended_partial'
    elif len(eligible) == 1:
        outcome = next(iter(eligible))
    else:
        outcome = 'no_verified_extension'
    return outcome, counts


def finish(job):
    job, task = context(job)
    with locked(job/'native.lock'):
        source_checks(job,task)
        need((job/'worker.json').is_file(), 'Register the actual fresh agent before finishing')
        draft = read(job/'draft.json')
        need(draft['paper_id']==task['paper_id'] and draft['years']==task['years'], 'Mismatched draft')
        check_private_folders(draft)
        scopes = {s['scope_id']:s for s in task['scopes']}
        rows = draft['analyses']
        need(set(scopes)=={r['scope_id'] for r in rows} and len({r['key'] for r in rows})==len(rows), 'Every assigned scope must have a disposition and unique keys')
        if task['route'] in ('reconstruction', 'author_deposit'):
            need(len(rows)==len(scopes),'One row is required per reconstruction model/result-set pair')
        need(isinstance(draft['sources_checked'],list) and draft['sources_checked'], 'Record the examined inputs/source vintages')
        receipt = read(job/'receipt.json') if (job/'receipt.json').exists() else None
        need(receipt is not None or not (job/'launch.json').exists(), 'Scientific work already reserved; reconcile its native receipt first')
        proofs = native_proofs(job,task,receipt)
        scopes = report_scopes(job, task, rows, scopes, proofs)
        ids = submission_sample_ids(job,task,rows,receipt,proofs)
        native_started = (job/'runtime/intent.json').is_file() if task['route'] in ('author','author_deposit') else (
            bool(receipt and receipt.get('state')) or any((job/'work/runtime').glob('*/build.log')))
        for row in rows:
            check_row(row,scopes[row['scope_id']],ids[row['scope_id']],task['years'],proofs,job,native_started)
            if row['status'] in EXTENDED and task['route'] == 'reconstruction':
                row['focal_results'] = focal_results(job,task,row['scope_id'])
        outcome, status_counts = paper_outcome(rows)
        report = {'schema_version':'1.0', 'phase':task['phase'],'title':task['title'],'doi':task['doi'],'route':task['route'],
                  **draft, 'outcome':outcome,'counts':status_counts,'prior_gaps':task['prior_gaps'],
                  'worker':read(job/'worker.json'), 'inputs':task['sources'], 'input_hashes':task['hashes'],
                  'skill_files':task['skill_files'], 'native_receipt':receipt,
                  'native_run_launched':native_started, 'earlier_launches':earlier_launches(job)}
        final = job/'report.json'
        need(not final.exists() or read(final)==report, 'Finalized report already exists with different contents')
        write(final,report)
    return {'paper_id':job.name,'outcome':outcome,'counts':status_counts}


def earlier_launches(job):
    return [read(p) for p in sorted((job/'earlier_launches').glob('*/record.json'))]


def relaunch(job, reason):
    """Set a launch aside so that a stated code or setup error can be corrected in this job."""
    job, task = context(job)
    need(task['route'] == 'reconstruction', 'Only reconstructions can be relaunched')
    need(reason.strip(), 'State the error that will be corrected')
    with locked(job/'native.lock'):
        need(not (job/'report.json').exists(), 'The report is final')
        need((job/'launch.json').is_file() and (job/'receipt.json').is_file(), 'No finished launch. After an interruption run reconcile first.')
        count = len(earlier_launches(job)) + 1
        need(count < MAX_LAUNCHES, f'A paper has at most {MAX_LAUNCHES} launches. Report this one.')
        launch, receipt = read(job/'launch.json'), read(job/'receipt.json')
        target, work = job/'earlier_launches'/str(count), job/'work'
        target.mkdir(parents=True)
        for name in payloads(job,task):
            copy = target/'code'/name
            copy.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(inside(job,name), copy)
        verified = sorted(receipt.get('proofs',{}))
        results = [{'scope_id':s['scope_id'], **r} for s in task['scopes'] if s['cell'] in verified
                   for r in focal_results(job,task,s['scope_id'])]
        # Keep logs, tables and estimates. The next launch rebuilds the datasets, whose hashes stay in the run state.
        shutil.rmtree(work/'data', ignore_errors=True)
        for name in ('runtime','tables','figures','estimates'):
            if (work/name).exists():
                (target/'work').mkdir(exist_ok=True)
                (work/name).rename(target/'work'/name)
        for name in ('data','tables','figures'):
            (work/name).mkdir()
        write_bytes(work/'stata.ipynb', sanitized_notebook(work/'stata.ipynb'))
        draft = read(job/'draft.json')
        for row in draft['analyses']:
            if row['status'] in EXTENDED | {'failed','unverified'}:
                row.update(status='pending', original_n=None, added_n=None, last_added=None, native_log=None, artifacts=[], comparison=None)
        write(job/'draft.json', draft)
        record = {'launch':count, 'reason':reason.strip(), 'started_at':launch['started_at'], 'finished_at':receipt['finished_at'],
                  'ok':receipt.get('ok'), 'error':receipt.get('error') or receipt.get('integrity_error'),
                  'verified_cells':verified, 'focal_results':results, 'launch_sha256':sha(job/'launch.json')}
        for name in ('launch.json','receipt.json','receipt_before_reconciliation.json'):
            if (job/name).exists():
                (job/name).rename(target/name)
        write(target/'record.json', record)
    return record


def sanitized_notebook(path):
    nb = read(path)
    for c in nb['cells']:
        if c['cell_type']=='code':
            c['outputs'] = []
            c['execution_count'] = None
    return encode(nb)


def code_digest(path):
    return hashlib.sha256(sanitized_notebook(path)).hexdigest() if path.suffix=='.ipynb' else sha(path)


PORTABLE_AUTHOR_STUDIES = frozenset({
    'jar-13184a3373b5', 'jar-4ada532ef946', 'jar-5e3f248fa491', 'jar-649dbe517fab',
    'jar-fc2b281c185c', 'jar-5b21d99d25c5', 'jar-d3cfbc2f74fb',
})


def portable_author_code(job, task, rel, policy):
    """Reverse only whole, unmodified path lines rendered by the accepted author stager."""
    from scripts import materialize_execution_inputs as inputs
    need(job.name == task['paper_id'] and job.name in PORTABLE_AUTHOR_STUDIES
         and task['phase'] == 'paper' and task['years'] == 5 and task['route'] == 'author',
         'No approved author template for this assignment')
    origin = task['base_code'][rel]
    package = inside(ROOT, task['sources']['predecessor']).parent
    source = inside(ROOT, origin['path'])
    need(package == ROOT/'output/executions/packages'/job.name and source.is_relative_to(package/'code')
         and 'member' not in origin and sha(source) == origin['sha256'], 'Wrong author source template')
    entry = {'template':source.relative_to(package).as_posix(), 'template_sha256':origin['sha256']}
    rendered = inputs.rendered(ROOT, package, entry, job)
    template = source.read_bytes()
    lines = [(actual, original) for actual, original in
             zip(rendered.splitlines(True), template.splitlines(True), strict=True) if actual != original]
    reverse = dict(lines)
    forward = {v:k for k,v in lines}
    path = inside(job, rel)
    raw = path.read_bytes()
    need(b'@@ACCTREPL_' not in rendered and b'@@ACCTREPL_' not in raw, 'Unresolved author template token')
    working = raw.splitlines(True)
    need([line for line in working if line in reverse] == [pair[0] for pair in lines],
         'The staged author path lines changed')
    portable = b''.join(reverse.get(line, line) for line in working)
    need(b''.join(forward.get(line, line) for line in portable.splitlines(True)) == raw,
         'Author template does not restore the reviewed script')
    need(policy.data(path.name, portable) == portable, 'Unexpected private path in author template')
    return portable


def publish_one(job, destination):
    job, task = context(job)
    check = finish(job)
    report = read(job/'report.json')
    destination.mkdir(parents=True,exist_ok=True)
    from scripts import publication as public
    originals = {'report.json':sha(job/'report.json')}
    policy = public.PublicPaths(task['paper_id'])
    output_refs = {}
    for row in report['analyses']:
        if row['status'] not in EXTENDED:
            continue
        for rel in row['artifacts']:
            p = inside(job,rel)
            exported = 'results/' + Path(rel).relative_to('work').as_posix()
            target = inside(destination,exported)
            target.parent.mkdir(parents=True,exist_ok=True)
            if not target.exists():
                public.transform_file(p,target,policy)
            if exported in originals:
                need(originals[exported]==sha(p),'Conflicting aggregate artifact: '+exported)
            originals[exported] = sha(p)
            output_refs[rel] = exported
        row['artifacts'] = [output_refs[rel] for rel in row['artifacts']]
        log = inside(job,row['native_log'])
        row['native_evidence'] = {'path':'urn:sha256:'+sha(log),'sha256':sha(log),
                                  'marker':f"EXT_SAMPLE {row['key']} {row['original_n']} {row['added_n']} {row['last_added']}"}
        row.pop('native_log')
    report['replay_code'] = []
    origins = dict(task['base_code'])
    if task['route']=='author' and (job/'author_plan.json').is_file():
        origins.update(author_builders(job,task,read(job/'author_plan.json'),read(job/'frozen/original_plan.json')))
    for rel, origin in origins.items():
        p = inside(job,rel)
        original = (ROOT/origin['path']).resolve() if 'member' in origin else inside(ROOT,origin['path'])
        portable = None
        if (task['route'] == 'author' and task['paper_id'] in PORTABLE_AUTHOR_STUDIES
                and task['phase'] == 'paper' and task['years'] == 5 and rel in task['base_code']):
            portable = portable_author_code(job, task, rel, policy)
            if portable == original.read_bytes():
                continue
        elif 'member' not in origin and code_digest(p)==code_digest(original):
            continue
        target_rel = 'code/' + Path(rel).relative_to('work').as_posix()
        target = inside(destination,target_rel)
        target.parent.mkdir(parents=True,exist_ok=True)
        if portable is not None:
            target.write_bytes(portable)
        elif p.suffix=='.ipynb':
            target.write_bytes(policy.data(p.name,sanitized_notebook(p)))
        else:
            public.transform_file(p,target,policy)
        originals[target_rel] = sha(p)
        report['replay_code'].append({'path':target_rel,'working_path':rel,'sha256':sha(target),'predecessor':origin['path'],
                                      'predecessor_sha256':origin['sha256']})
    if rate_job(job,task) and (job/'work'/RATE_SCRIPT).is_file():
        check_rate_work(job)
        rate_source(job,task)
        script = inside(job,'work/'+RATE_SCRIPT)
        dest = inside(destination,'code/'+RATE_SCRIPT)
        public.transform_file(script,dest,policy)
        need(sha(dest) == RATE_PIN['helper'], 'Exported parser differs from the source helper')
        # The helper is unchanged from the historical build and has no published
        # predecessor path. Keep it distinct from diffs against the accepted files.
        report['restored_sources'] = [dict(path='code/'+RATE_SCRIPT, working_path='work/'+RATE_SCRIPT,
            sha256=sha(dest), historical_attempt=1, historical_sas_log_sha256=RATE_PIN['sas_log'],
            parsed_input_sha256=RATE_PIN['csv'])]
        originals['code/'+RATE_SCRIPT] = sha(script)
    if report.get('native_receipt'):
        receipt = report['native_receipt']
        launch = read(job/'launch.json')
        report['native_receipt'] = {'path':'urn:sha256:'+sha(job/'receipt.json'),'sha256':sha(job/'receipt.json'),
                                    **{k:receipt[k] for k in ('ok','error','integrity_error','state_sha256','code_unchanged','inputs_unchanged','timeout_seconds')
                                       if k in receipt},
                                    'source_vintages':launch['inputs'], 'working_code_hashes':launch['code']}
        if 'nlmixed_handoff' in receipt:
            report['native_receipt']['nlmixed_handoff'] = receipt['nlmixed_handoff']
    if task['route']=='author_deposit' and (job/'launch.json').exists():
        report['deposit_replay'] = {**launch['deposit_replay'], 'bindings':read(job/deposits.PROPOSAL)['bindings']}
    if task['route'] in ('author','author_deposit') and (job/'launch.json').exists():
        plan = read(job/'frozen/extension_plan.json')
        report['author_plan'] = {'runtime_profile':plan['sandbox']['profile'], 'limits':plan['limits'],
            'stages':[{k:s[k] for k in ('id','language','script','cwd','args','depends_on','source_entry_points',
                                       'expected_outputs','script_sha256') if k in s} for s in plan['stages']]}
    write(destination/'report.json',policy.document(report))
    public.receipt(destination,originals)
    return {'paper_id':task['paper_id'],'route':task['route'],'outcome':check['outcome'],'counts':check['counts'],
            'path':f"output/replications/packages/{job.name}/report.json",'sha256':sha(destination/'report.json')}


def summary_file(years):
    return layout.batch_reports('replications',ROOT)/f'years_{years}'/'summary.md'


def worker_outcome_tables(index):
    outcomes = index['package_outcomes']
    by_route = index['analysis_outcomes_by_route']
    lines = ['| Package outcome | Packages |','| --- | ---: |',
             *[f'| {k} | {v} |' for k,v in sorted(outcomes.items())], '',
             '| Analysis outcome | Reconstruction model/result sets | Author analyses |','| --- | ---: | ---: |']
    for status in sorted(STATUS):
        lines.append(f"| {status} | {by_route.get('reconstruction',{}).get(status,0)} | {by_route.get('author',{}).get(status,0)} |")
    return lines


def publish(years, paper=None):
    """Publish completed papers separately and keep past package versions locally."""
    from scripts import publication as public, rebuild_indexes
    root = root_for(years)
    if paper:
        need(bool(ID.fullmatch(paper)), 'Invalid paper ID')
    if paper and (root/'paper'/paper/'task.json').is_file():
        items = [{'paper_id': paper}]
    else:
        items = read(root / 'inventory.json')
        if paper:
            items = [item for item in items if item['paper_id'] == paper]
    need(items, 'No matching extended-sample assignment')
    PUBLIC.mkdir(exist_ok=True, parents=True)
    with locked(BASE / 'publication.lock'):
        papers = []
        for item in items:
            pid = item['paper_id']
            standalone = root/'paper'/pid
            job = standalone if paper and (standalone/'task.json').is_file() else root/'sweep'/pid
            if paper and job != standalone and not (job/'report.json').is_file():
                job = root / 'pilot' / pid
            need((job/'report.json').is_file(), 'Finish the assigned paper before publication: ' + pid)
            with public.staged_package(ROOT,'replications',pid) as stage:
                papers.append(publish_one(job,stage))
        rebuild_indexes.rebuild(ROOT)
    return {'published':len(papers), 'package_outcomes':dict(Counter(item['outcome'] for item in papers))}


def status(years):
    root = root_for(years)
    result = {}
    for phase in ('paper','pilot','sweep'):
        states = {}
        for p in sorted((root/phase).glob('*/task.json')):
            d = p.parent
            states[d.name] = (read(d/'report.json')['outcome'] if (d/'report.json').exists() else
                              'ran' if (d/'receipt.json').exists() else 'launch_reserved' if (d/'launch.json').exists() else
                              'assigned' if (d/'worker.json').exists() else 'prepared')
        result[phase] = states
    return {'years':years,'sweep_frozen':(root/'freeze.json').is_file(),**result}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    subs = parser.add_subparsers(dest='cmd',required=True)
    for name in ('inventory','prepare','freeze','status','publish'):
        p = subs.add_parser(name)
        p.add_argument('--years',type=bounded_years,default=5)
        if name=='publish':p.add_argument('--paper')
        if name=='prepare':
            p.add_argument('--phase',choices=('paper','pilot','sweep'),required=True)
            p.add_argument('--paper',required=True)
    for name in ('register','validate','execute','finish','reconcile','relaunch','resume-nlmixed','restore-rate-parser'):
        p = subs.add_parser(name)
        p.add_argument('--job',type=Path,required=True)
        if name=='register':
            p.add_argument('--agent',required=True)
            p.add_argument('--model',default=MODEL)
            p.add_argument('--effort',default=WORKER['reasoning_effort'])
        if name=='relaunch':
            p.add_argument('--reason',required=True)
        if name=='resume-nlmixed':
            p.add_argument('--review-sha256',required=True,help='SHA-256 of the independent extension_review.json')
        if name=='execute':
            p.add_argument('--deposit-review-sha256',help='Reviewer-confirmed deposit review digest, for deposits only')
    a = parser.parse_args()
    if a.cmd=='inventory':
        rows = prepare_inventory(a.years)
        value = {'packages':len(rows),'routes':dict(Counter(r['route'] for r in rows)),'path':str(root_for(a.years)/'inventory.json')}
    elif a.cmd=='register':
        value = register(a.job,a.agent,a.model,a.effort)
    elif a.cmd=='restore-rate-parser':
        value = restore_rate_parser(a.job)
    elif a.cmd=='relaunch':
        value = relaunch(a.job,a.reason)
    elif a.cmd=='resume-nlmixed':
        value = resume_nlmixed(a.job,a.review_sha256)
    elif a.cmd=='execute':
        value = execute(a.job, deposit_review_sha256=a.deposit_review_sha256)
    elif a.cmd=='prepare':
        value = {'job':str(prepare(a.phase,a.paper,a.years))}
    elif a.cmd=='publish':
        value = publish(a.years, a.paper)
    elif a.cmd in ('freeze','status'):
        value = {'freeze':freeze,'publish':publish,'status':status}[a.cmd](a.years)
    else:
        value = {'validate':validate,'finish':finish,'reconcile':reconcile}[a.cmd](a.job)
    print(json.dumps(value,ensure_ascii=False,indent=2,allow_nan=False))
    if a.cmd == 'resume-nlmixed' and value.get('ok') is not True:
        raise SystemExit(1)


def reconcile(job):
    """Recover available evidence after interruption, never launch a process."""
    job, task = context(job)
    with locked(job/'native.lock'):
        prior = read(job/'receipt.json') if (job/'receipt.json').is_file() else {}
        state = job/('work/runtime/latest.json' if task['route']=='reconstruction' else 'runtime/run.json')
        if prior and (prior.get('state') or not state.is_file() or (job/'report.json').exists()):
            return prior
        receipt = collect_receipt(job,task,ok=False,recovered_after_interruption=True)
        if prior:
            write(job/'receipt_before_reconciliation.json',prior)
            receipt['previous_receipt_sha256'] = sha(job/'receipt_before_reconciliation.json')
            if prior.get('error'):
                receipt['error'] = prior['error']
        write(job/'receipt.json',receipt)
        return receipt


if __name__ == '__main__':
    try:
        main()
    except (ValueError, KeyError, OSError) as error:
        raise SystemExit(str(error))
