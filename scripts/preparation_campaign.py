#!/usr/bin/env python3
"""Coordinate original-period data preparation and independent reproduction workers."""
from __future__ import annotations

import argparse
from collections import Counter
from concurrent.futures import FIRST_COMPLETED, ThreadPoolExecutor, wait
from contextlib import ExitStack, contextmanager
from datetime import datetime, timezone
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from scripts import preparation_paths, site_progress
from scripts.sample_scope import require_paper
from scripts.preparation_record import DraftCorrectionNeeded, acquisition, directory_digest, skill_manifest
from scripts.publication import inside, safe_regular

PILOTS = ('W2028514109', 'jar-27b2759740c8')
SKILL = 'skills/prepare-reproduction-data'
FINAL = {'prepared', 'blocked', 'unresolved', 'awaiting_approval'}
MODEL = 'gpt-6-luna'
SERVICE_HOLDS = {'quota', 'transport', 'access'}
REVIEW_CORRECTION = 'Independent review requires further preparation; see private findings'
VALIDATION_CORRECTION = 'Draft validation still needs correction; see private revision.json'


def now():
    return datetime.now(timezone.utc).isoformat(timespec='seconds')


def read(path):
    return json.loads(safe_regular(path).read_bytes())


def write(path, doc):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile('w', dir=path.parent, encoding='utf-8', delete=False) as f:
        tmp = Path(f.name)
        try:
            json.dump(doc, f, ensure_ascii=False, indent=2, allow_nan=False)
            f.write('\n')
            f.flush()
            os.fsync(f.fileno())
        except BaseException:
            tmp.unlink(missing_ok=True)
            raise
    os.replace(tmp, path)


def sha(path):
    with safe_regular(path).open('rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()


@contextmanager
def lock(path):
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open('a') as f:
        try:
            fcntl.flock(f.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as exc:
            raise ValueError(f'Another controller holds {path.name}') from exc
        yield f.fileno()


def directory(root):
    return preparation_paths.campaign(root)


def skill_files(root, frozen=None):
    return {f'{SKILL}/{name}': digest for name, digest in skill_manifest(frozen or inside(root, SKILL)).items()}


def initialize(root):
    store = directory(root)
    store.mkdir(parents=True, exist_ok=True, mode=0o700)
    queue = store / 'queue.json'
    with lock(store / 'locks/init.lock'):
        if queue.exists():
            return read(queue)
        papers = site_progress.preparation_selection(root)
        if (Counter(p['cohort'] for p in papers) != {'cited': 113, 'jar': 85}
                or len({p['paper_id'] for p in papers}) != 198):
            raise ValueError('The current manual selection differs from the approved 113 cited + 85 JAR papers')
        papers.sort(key=lambda p: (PILOTS.index(p['paper_id']) if p['paper_id'] in PILOTS else len(PILOTS),
                                    p['cohort'], p['paper_id']))
        if tuple(p['paper_id'] for p in papers[:2]) != PILOTS:
            raise ValueError('Pilot identities differ from the approved selection')
        with (root / 'docs/papers.jsonl').open(encoding='utf-8') as source:
            catalog = {r['paper_id']: r for r in (json.loads(line) for line in source if line.strip())}
        for paper in papers:
            row = catalog[paper['paper_id']]
            keys = ['sample_path', 'model_path', 'reading_json', 'pdf_path',
                    'feasibility_execution_path' if paper['cohort'] == 'jar' else 'feasibility_reproduction_path']
            paper['input_hashes'] = {row[k]: sha(inside(root, row[k])) for k in keys}
        commit = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=root, text=True).strip()
        overrides = 'site/progress_overrides.json'
        saved = subprocess.check_output(['git', 'show', f'{commit}:{overrides}'], cwd=root)
        if (root / overrides).read_bytes() != saved:
            raise ValueError('Commit the selected manual verdicts before freezing the queue')
        doc = {'version': 1, 'selection_commit': commit, 'created_at': now(),
               'overrides_sha256': hashlib.sha256(saved).hexdigest(), 'pilot_order': list(PILOTS),
               'initial_skill': skill_files(root), 'papers': papers}
        write(queue, doc)
        return doc


def paper_state(root, pid):
    path = directory(root) / 'jobs' / pid / 'state.json'
    return path, read(path) if path.exists() else {
        'paper_id': pid, 'preparation': 'queued', 'reproduction': 'waiting', 'reservation': None}


@contextmanager
def locked_state(root, pid):
    home = inside(directory(root) / 'jobs', pid)
    home.mkdir(parents=True, exist_ok=True)
    with (home / 'state.lock').open('a') as lease:
        fcntl.flock(lease, fcntl.LOCK_EX)
        yield paper_state(root, pid)


def set_state(root, pid, **changes):
    with locked_state(root, pid) as (path, state):
        state.update(changes, updated_at=now())
        write(path, state)


def check_pins(root, paper):
    require_paper(root, paper['paper_id'])
    for name, digest in paper['input_hashes'].items():
        if sha(inside(root, name)) != digest:
            raise ValueError(f'Frozen {paper["paper_id"]} input changed: {name}')
        if name.startswith('output/models/records/'):
            sources = read(inside(root,name))['source_inputs']
            for key in ('reading','pdf'):
                ref = sources[key]
                if sha(inside(root,ref['path'])) != ref['sha256']:
                    raise ValueError(f'Changed model source: {ref["path"]}')
        if name.startswith('output/feasibility_execution/packages/'):
            for ref in read(inside(root,name))['provenance']['package_files']:
                if sha(inside(root,'papers/packages/' + ref['path'])) != ref['sha256']:
                    raise ValueError(f'Changed author deposit: {ref["path"]}')


def artifact(root, pid):
    return root / f'output/preparations/records/{pid}.json'


def tool(root, script, *args):
    result = subprocess.run([sys.executable, str(root / 'scripts' / script), *map(str, args)],
                            cwd=root, capture_output=True, text=True)
    if result.returncode:
        message = (result.stderr or result.stdout).strip()[-2300:]
        if script == 'preparation_record.py' and result.returncode == 3:
            raise DraftCorrectionNeeded(message)
        raise ValueError(message)
    return result.stdout


def stop_reason(text):
    text = str(text).casefold()
    for status, hints in {
        'quota': ('quota exceeded', 'usage limit', 'usage_limit', 'insufficient_quota', 'out of credits'),
        'access': ('not logged in', 'unauthorized', 'authentication', 'model_not_found', 'invalid api key'),
        'transport': ('stream disconnected', 'failed to connect', 'network is unreachable',
                      'error sending request', '429 too many requests'),
        'output_limit': ('max_output_tokens',),
    }.items():
        if any(value in text for value in hints):
            return status
    return 'worker_exit'


class WorkerFailure(ValueError):
    def __init__(self, reason):
        super().__init__(f'Worker stopped: {reason}. See the private worker receipt.')
        self.reason = reason


def launch(root, job, role, prompt, lease, *, thread_started=None, progress=None,
           writable=None, sandbox='workspace-write', snapshot=None):
    """Each call starts a fresh ephemeral worker. The child retains its job lease across controller exits."""
    job.mkdir(parents=True, exist_ok=True)
    attempt = Path(tempfile.mkdtemp(prefix=role + '-', dir=job))
    receipt = {'role': role, 'model': MODEL, 'reasoning_effort': 'max', 'started_at': now(),
               'sandbox': sandbox, 'thread_id': None, 'completed': False}
    write(attempt / 'receipt.json', receipt)
    (attempt / 'prompt.txt').write_text(prompt, encoding='utf-8')
    if sandbox == 'workspace-write' and not writable:
        raise ValueError('Every writable worker needs a private assigned working directory')
    cmd = ['codex', 'exec', '--ephemeral', '--json', '--skip-git-repo-check',
           '--disable', 'multi_agent', '--disable', 'multi_agent_v2', '-m', MODEL, '-c',
           'model_reasoning_effort="max"', '-c', 'web_search="disabled"',
           '-c', 'sandbox_workspace_write.network_access=false',
           '-c','shell_environment_policy.exclude=["*TOKEN*","*PASSWORD*","*SECRET*","*CREDENTIAL*",'
                '"*API_KEY*","*PROXY"]',
           '-s', sandbox, '-C', str(writable or root), '-']
    env = os.environ.copy()
    env.pop('ACCTREPL_US_DATA_PROXY', None)
    env.pop('ACCTREPL_SEC_USER_AGENT', None)
    env.pop('ACCTREPL_DATA_USER_AGENT', None)
    error = 'worker_exit'
    final_message = ''
    with (attempt / 'events.jsonl').open('w', encoding='utf-8') as log:
        with subprocess.Popen(cmd, cwd=writable or root, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              text=True, errors='replace', pass_fds=(lease,), env=env) as proc:
            try:
                proc.stdin.write(prompt)
                proc.stdin.close()
                for line in proc.stdout:
                    log.write(line)
                    log.flush()
                    try:
                        event = json.loads(line)
                    except ValueError:
                        if stop_reason(line) != 'worker_exit':
                            error = stop_reason(line)
                        continue
                    if not isinstance(event, dict):
                        continue
                    kind = event.get('type')
                    if kind == 'thread.started':
                        identifier = event.get('thread_id')
                        if (not isinstance(identifier, str) or
                                not re.fullmatch(r'[A-Za-z0-9_-]{1,128}', identifier) or receipt['thread_id']):
                            raise ValueError('Invalid fresh worker thread receipt')
                        receipt['thread_id'] = identifier
                        write(attempt / 'receipt.json', receipt)
                        if thread_started:
                            thread_started(identifier)
                    elif kind == 'turn.completed':
                        receipt.update(completed=True, usage=event.get('usage'))
                    elif kind in ('error', 'turn.failed'):
                        error = stop_reason(event)
                    elif kind == 'item.completed' and event.get('item', {}).get('type') == 'agent_message':
                        final_message = event['item'].get('text', '')
                    if progress and kind == 'item.completed':
                        progress()
            except BaseException:
                proc.terminate()
                raise
            code = proc.wait()
    receipt.update(returncode=code, finished_at=now())
    if code or not receipt['completed'] or not receipt['thread_id']:
        receipt['failure'] = error
    elif snapshot:
        receipt['submission'] = snapshot()
    write(attempt / 'receipt.json', receipt)
    if receipt.get('failure'):
        raise WorkerFailure(error)
    return receipt['thread_id'], final_message


def final_json(text):
    text = text.strip()
    if text.startswith('```') and text.endswith('```'):
        text = text.split('\n', 1)[1][:-3].strip()
    value = json.loads(text)
    if not isinstance(value, dict):
        raise ValueError('Expected a final JSON object from the reviewer')
    return value


def reserve(root, papers, pid, owner):
    if not owner or not owner.strip():
        raise ValueError('A reservation requires a worker or coordinator name')
    with lock(directory(root) / 'locks/preparation.lock'):
        for row in papers:
            _, state = paper_state(root, row['paper_id'])
            if state['reservation'] and (row['paper_id'] != pid or state['reservation'] != owner):
                raise ValueError('An external preparation is already reserved')
        _, state = paper_state(root, pid)
        if state['preparation'] in FINAL:
            raise ValueError('This paper already has an accepted preparation')
        earlier = PILOTS[:PILOTS.index(pid) if pid in PILOTS else len(PILOTS)]
        if any(paper_state(root,p)[1]['preparation'] not in FINAL for p in earlier):
            raise ValueError('Finish the earlier pilots before reserving this paper')
        check_pins(root, next(r for r in papers if r['paper_id'] == pid))
        where = directory(root) / 'external' / pid
        where.mkdir(parents=True, exist_ok=True)
        set_state(root, pid, preparation='reserved', reservation=owner, skill=skill_files(root))
        return {'paper_id': pid, 'owner': owner, 'workdir': str(where)}


def accepted_draft(root, row, draft, review, worker):
    if paper_state(root, row['paper_id'])[1].get('operator_preparation_pause'):
        raise ValueError('Preparation paused by the operator')
    check_pins(root, row)
    proposed = read(draft)
    if any(proposed.get(k) != row[k] for k in ('paper_id','cohort','package_id')):
        raise ValueError('Draft paper/cohort/package differs from assignment')
    if (not worker or not worker.strip() or read(review)['reviewer'] == worker
            or read(review)['draft_sha256'] != sha(draft)):
        raise ValueError('Expected an independent review of these exact draft bytes')
    tool(root, 'preparation_record.py', 'accept', '--draft', draft, '--review', review, '--worker', worker)
    record = read(artifact(root, row['paper_id']))
    if (record['paper_id'], record['package_id'], record['cohort']) != (
            row['paper_id'], row['package_id'], row['cohort']):
        raise ValueError('Accepted preparation identity differs from frozen queue')
    pid = row['paper_id']
    if record['status'] in ('blocked', 'unresolved') and (
            preparation_paths.transfers(root) / 'acquisition' / pid / 'staging').is_dir():
        subprocess.run([sys.executable, str(root/SKILL/'scripts/acquire.py'), 'prune', '--paper', pid],
                       cwd=root, capture_output=True, check=True)
    set_state(root, pid, preparation=record['status'], reservation=None,
              preparation_sha256=sha(artifact(root, row['paper_id'])),
              preparation_error=None,
              reproduction='queued' if record['status'] == 'prepared' else 'inapplicable')
    return record['status']


def review_draft(root, row, draft, worker, folder, lease):
    initial = sha(draft)
    tool(root, 'preparation_record.py', 'validate', draft, '--for-review')
    for path in sorted(folder.glob('review-*.json')):
        prior = read(path)
        if (prior['draft_sha256'] == initial and prior['reviewer'] != worker
                and (prior['accepted'] or prior.get('worker') == worker)):
            return path
    active = paper_state(root, row['paper_id'])[1].get('active_job')
    skill = (directory(root) / 'jobs' / row['paper_id'] / active / 'skill/SKILL.md'
             if active else root / SKILL / 'SKILL.md')
    prompt = (
        f"Independently review the original-period preparation draft {draft} for {row['paper_id']}. "
        "The coordinator already verified the source hashes, acquisition ledger and frozen skill with "
        "`preparation_record.py validate --for-review`. The skill hash represents the whole assigned "
        "directory. The assignment file lists separate hashes for its individual files. "
        f"Read {skill}, the cited records, parsed paper, deposit and acquisition receipts. "
        f"Use the current {root / SKILL / 'scripts/acquire.py'} locations --paper {row['paper_id']} "
        "--path LOCATOR to open a reported download from private scratch. "
        f"Check the findings and additional evidence listed in {folder/'revision.json'} when present. "
        "Verify scientific necessity, all fit scopes, period/key coverage, the classifications and privacy. "
        "For any source omitted from a previously assessed fit, check the design note against the cited "
        "page and fitted equation or table. Record whether the omission is supported. "
        "Check that the scientific conclusions follow from substantive evidence and operational failures carry no "
        "verdict recommendation. An unresolved report can pass review when it describes the remaining "
        "evidence gaps accurately. Review existing data read-only. Return only JSON with accepted (boolean) and "
        "notes (a nonempty list of specific findings). Never modify the draft, fetch, approve, or publish.")
    reviewer, reply = launch(root, folder, 'prep-review', prompt, lease, sandbox='read-only')
    decision = final_json(reply)
    if (worker == reviewer or initial != sha(draft) or type(decision.get('accepted')) is not bool
            or not isinstance(decision.get('notes'), list) or not decision['notes']
            or not all(isinstance(x, str) and x.strip() for x in decision['notes'])):
        raise ValueError('Invalid independent preparation review')
    proof = folder / f'review-{reviewer}.json'
    write(proof, dict(accepted=decision['accepted'], notes=decision['notes'], draft_sha256=initial,
                      reviewer=reviewer, worker=worker))
    return proof


class InvalidAcquisitionRequest(ValueError):
    """The preparer can correct its submission without changing a reviewed transfer."""


def review_acquisition(root, row, job, worker, lease, request_file):
    work = job / 'work'
    try:
        request = read(request_file)
    except (UnicodeError, json.JSONDecodeError) as exc:
        raise InvalidAcquisitionRequest('Write the request as one JSON object') from exc
    if not isinstance(request, dict):
        raise InvalidAcquisitionRequest('Write the request as one JSON object')
    action = request.get('action','fetch')
    if action not in ('fetch','estimate','pilot-ok','accept'):
        raise InvalidAcquisitionRequest('Unknown acquisition action; the controller cannot approve a budget')
    plan_name = request.get('plan')
    if (not isinstance(plan_name, str) or not re.fullmatch(r'[A-Za-z0-9_-]+\.json', plan_name) or
            (action == 'fetch' and request.get('phase') not in ('pilot', 'bulk'))):
        raise InvalidAcquisitionRequest('Expected a private plan filename ending in .json and a pilot or bulk '
                                        'phase for a public fetch. Use feasibility.py probe for local holdings.')
    plan_sha = request.get('plan_sha256')
    if not isinstance(plan_sha, str) or not re.fullmatch(r'[0-9a-f]{64}', plan_sha):
        raise InvalidAcquisitionRequest('Set plan_sha256 to the sha256sum of the saved plan file')
    ticket_id = sha(request_file)
    ticket = job / 'transfers' / ticket_id
    ticket.mkdir(parents=True, exist_ok=True)
    frozen = ticket / 'plan.json'
    if not frozen.exists():
        plan = inside(work, plan_name)
        if not plan.is_file() or sha(plan) != plan_sha:
            raise InvalidAcquisitionRequest('Use sha256sum on the saved plan bytes for plan_sha256. '
                                            'The acquisition ledger uses a separate normalized JSON digest.')
        try:
            contents = read(plan)
        except (UnicodeError, json.JSONDecodeError) as exc:
            raise InvalidAcquisitionRequest('The public acquisition plan must contain valid JSON') from exc
        if not isinstance(contents, dict) or contents.get('paper_id') != row['paper_id']:
            raise InvalidAcquisitionRequest('Use the assigned paper_id in the acquisition plan')
        shutil.copyfile(plan, frozen)
    if sha(frozen) != plan_sha or read(frozen)['paper_id'] != row['paper_id']:
        raise ValueError('Acquisition review was pinned to different bytes')
    reply_path = ticket / 'reply.json'
    if reply_path.exists():
        return read(reply_path)
    scope = request.get('source')
    helper = acquisition()
    try:
        plan = helper.read_plan(frozen)
    except (helper.Stop, ValueError, KeyError, TypeError, AttributeError) as exc:
        raise InvalidAcquisitionRequest(
            f'Invalid public download plan ({exc}). Use the sources and requests format in acquire.py --help. '
            'For local SAS, SEC/LM file or database checks use feasibility.py probe in your work directory.') from exc
    sources = [s['id'] for s in plan['sources']]
    if scope is not None and scope not in sources:
        raise InvalidAcquisitionRequest('The selected source must be an ID from this plan')
    if action != 'fetch':
        args = [sys.executable, str(root/SKILL/'scripts/acquire.py'), action, '--plan', str(frozen)]
        if action in ('pilot-ok','accept'):
            note = request.get('note')
            if not scope or not isinstance(note,str) or not note.strip():
                raise InvalidAcquisitionRequest('Verified pilot/accepted source needs a source ID and semantic evidence note')
            args.extend(['--source',scope,'--note',note])
        proc = subprocess.run(args, cwd=root, capture_output=True, text=True)
        response = {'ok':proc.returncode == 0, 'returncode':proc.returncode,
                    'detail':(proc.stdout+proc.stderr).strip()[-8000:]}
        write(reply_path, response)
        return response
    review_path = ticket / 'review.json'
    if not review_path.is_file():
        # The fetch subprocess inherits this environment. Reviewers have a separate, redacted one.
        contact = (os.environ.get('ACCTREPL_SEC_USER_AGENT', '').strip()
                   or os.environ.get('ACCTREPL_DATA_USER_AGENT', ''))
        routing = ticket / 'broker-routing.json'
        write(routing, {'plan_sha256': plan_sha, 'phase': request['phase'], 'source': scope,
                        'checked_at': now(),
                        'us_proxy_configured': bool(os.environ.get('ACCTREPL_US_DATA_PROXY', '').strip()),
                        'sec_https_contact_configured': bool(re.search(r'[^\s@]+@[^\s@]+\.[^\s@]+', contact))
                                                       and all(' ' <= char <= '~' for char in contact)})
        prompt = (f"Independently review exact proposed public download plan {frozen}, phase {request['phase']}, "
                  f"all sources {sources!r} (this fetch selects {scope or 'all'}) for paper {row['paper_id']}; "
                  "verify against its actual assessment, sample, "
                  "model and paper. Verify every request is necessary; is a legitimate public provider endpoint, "
                  "uses the proper region and proxy, and carries no private data, arbitrary commands, secrets "
                  "or unsupported assumptions about sizes, coverage or rate. "
                  f"Use the coordinator's redacted downloader settings at {routing} to check configuration. "
                  "The read-only review worker deliberately omits private proxy and contact values. "
                  "The downloader inherits the coordinator settings. Verify the requested endpoints and region "
                  "from the plan, and use actual transfer receipts for observed connectivity. "
                  "For a pilot, reject an entire "
                  "bulk flat file when a narrow byte range or short query window can verify its fields and keys. "
                  "An indivisible small archive can qualify when the plan documents why a partial response "
                  "cannot verify its contents and supports the full transfer size within budget. Cite dated "
                  "assessment evidence or prior broker receipts for provider facts. Route any additional U.S. "
                  "provider directory, size or coverage query through a separate reviewed broker request. "
                  "For bulk check observed pilot "
                  "content/keys, pilot-semantic notes and budget. Return only JSON {accepted:boolean,notes:[specific "
                  "evidence or defects]}. Read-only; do not request network, approve budgets or edit records.")
        reviewer, reply = launch(root, ticket, 'transfer-review', prompt, lease, sandbox='read-only')
        checked = final_json(reply)
        if (reviewer == worker or type(checked.get('accepted')) is not bool or
                not isinstance(checked.get('notes'), list) or not checked['notes']):
            raise ValueError('Invalid independent acquisition review')
        write(review_path, {**checked, 'paper_id': row['paper_id'], 'worker': worker, 'reviewer': reviewer,
                            'plan_sha256': plan_sha, 'sources': sources, 'phase':request['phase'], 'source':scope})
    if not read(review_path)['accepted']:
        result = {'ok': False, 'kind': 'review_rejected', 'review': str(review_path)}
    else:
        args = ['run', '--plan', frozen, '--review', review_path, '--phase', request['phase']]
        if scope:
            args += ['--source', scope]
        proc = subprocess.run([sys.executable, str(root / 'scripts/preparation_fetch.py'), *map(str,args)],
                              cwd=root, capture_output=True, text=True)
        result = {'ok': proc.returncode == 0, 'returncode': proc.returncode,
                  'detail': ((proc.stdout + proc.stderr).strip())[-8000:]}
    write(reply_path, result)
    return result


def new_preparation_job(root, row):
    home = directory(root) / 'jobs' / row['paper_id']
    home.mkdir(parents=True, exist_ok=True)
    job = Path(tempfile.mkdtemp(prefix='prep-', dir=home))
    shutil.copytree(root / SKILL, job / 'skill', ignore=shutil.ignore_patterns('__pycache__'))
    write(job / 'assignment.json', {'paper':row, 'skill_hashes':skill_files(root, job/'skill'),
                                    'skill_sha256':directory_digest(job/'skill'), 'time':now()})
    return job


def prepare_one(root, row, lease):
    pid = row['paper_id']
    _, state = paper_state(root, pid)
    if state.get('operator_preparation_pause'):
        raise ValueError('Preparation paused by the operator')
    check_pins(root, row)
    if state.get('active_job') and state['preparation'] not in FINAL:
        job = inside(directory(root) / 'jobs' / pid, state['active_job'])
    else:
        job = new_preparation_job(root, row)
    set_state(root, pid, preparation='running', preparation_error=None, active_job=job.name, reservation=None)
    work = job / 'work'
    work.mkdir(exist_ok=True)
    draft = work / 'draft.json'
    request = work / 'acquisition-request.json'
    checkpoint = job / 'worker.json'
    turn_file = job / 'pending-turn.json'
    revision_file = job / 'revision.json'
    feedback = f"Read any broker reply at {job}/latest-transfer.json."

    def snapshot():
        if request.is_file():
            digest = sha(request)
            if (job / 'transfers' / digest / 'reply.json').exists():
                raise ValueError('Repeated identical acquisition request; consult its prior result')
            return {'kind':'fetch', 'sha256':digest}
        if draft.is_file():
            return {'kind':'draft', 'sha256':sha(draft)}
        raise ValueError('Worker returned without a preparation draft or acquisition request')

    for _ in range(2):
        while True:
            result = read(checkpoint) if checkpoint.is_file() else None
            if result:
                turn_file.unlink(missing_ok=True)
                if result['kind'] == 'draft':
                    break
                if result['kind'] == 'fetch':
                    ticket_id = result['sha256']
                    archive = job / 'transfers' / ticket_id / 'request.json'
                    source_request = request if request.is_file() else archive
                    if sha(source_request) != ticket_id:
                        raise ValueError('Acquisition request changed after worker submission')
                    try:
                        reply = review_acquisition(root, row, job, result['worker'], lease, source_request)
                    except InvalidAcquisitionRequest as exc:
                        reply = {'ok': False, 'kind': 'invalid_request', 'detail': str(exc)}
                        write(archive.with_name('reply.json'), reply)
                    if source_request == request:
                        os.replace(request, archive)
                    write(job / 'latest-transfer.json', reply)
                    feedback = 'Review latest-transfer.json and all receipts in transfers/, then continue this paper.'
                    checkpoint.unlink()
            prompt = (
                f"Use {job/'skill/SKILL.md'} for one paper, {pid} (cohort {row['cohort']}, "
                f"package {row['package_id']}). The private assignment is {job/'assignment.json'}; "
                f"your writable workspace is {work}. Repository root is {root}. Run supplied helpers by their "
                f"absolute script path using Python {sys.executable}. "
                f"Preserve valid prior work, including {draft} if present. Write the finished draft there. "
                "Edit the saved JSON in small steps. Return its filename and a short summary in chat. "
                f"Apply any findings in {revision_file}. Use the provenance from the canonical paper template "
                "and run preparation_record.py validate DRAFT --for-review before submitting the draft. "
                "Study eligible local holdings and dated provider evidence in the assessment before planning "
                "transfers. For the named local holdings, run the authorized read-only helper directly: "
                f"{root}/skills/check-replication-feasibility/scripts/feasibility.py probe --catalog "
                f"{root}/output/feasibility_reproduction/resources/catalog.json --request LOCAL.json --output RECEIPT.json. "
                "Keep probe files in your work directory. For SAS use kind=sas, dataset, fields and optionally "
                "date_fields and row_limit. Use only exact local holdings relevant to this paper. "
                f"Use the current {root / SKILL / 'scripts/acquire.py'} locations --paper {pid} for the private "
                "scratch directory, prefix map and final report. This layout also applies to older assignments. "
                "Read a staged or accepted file at its private receipt path and resolve older reported file locators "
                "with locations --paper PAPER_ID --path LOCATOR. Keep pilot files, partial transfers and derived "
                "observations in the private work directory or broker scratch. In the draft copy only the portable "
                "locator, size and checksum from the receipt. The coordinator promotes the required files on "
                "reproduction handoff. Only external public "
                "HTTP(S) requests go to the downloader. Route necessary U.S. provider lookups, including directory listings, file sizes "
                "and coverage metadata, through the same independently reviewed broker as data requests. "
                "Use a bounded metadata query when the existing evidence is insufficient. "
                "For network downloads, write the exact "
                f"acquire.py JSON plan in {work} (single filename) then write {request} containing plan (filename), "
                "plan_sha256 (sha256sum of the file as saved), phase (pilot or bulk), optional source (ID), and why. Return promptly when "
                "submitting one acquisition request. The coordinator reviews and executes it through the scoped "
                "broker and resumes your paper with its reply. Reuse pilot data and counters, keep ledger/receipts, "
                "inspect semantic coverage before pilot-ok/accept. Use the current project acquisition helper "
                "through the same request mechanism for a public download plan: action estimate, pilot-ok, or accept; "
                "for the last two provide a source and a note describing the observed semantic validation. "
                "Never approve over-budget downloads, run public transfers outside this route, "
                "modify other papers, run regressions, commit, or publish. "
                "Record a real data-access barrier with evidence. Report transient infrastructure issues separately. "
                f"{feedback}")
            if turn_file.is_file():
                turn = inside(job, read(turn_file)['folder'])
            else:
                turn = Path(tempfile.mkdtemp(prefix='turn-', dir=job))
                write(turn_file, {'folder':turn.name})
            receipts = [read(p) for p in turn.glob('preparer-*/receipt.json')]
            complete = [r for r in receipts if r.get('returncode') == 0 and r.get('completed') and r.get('submission')]
            if len(complete) > 1:
                raise ValueError('Ambiguous completed worker receipts in one preparation turn')
            if complete:
                worker, submitted = complete[0]['thread_id'], complete[0]['submission']
                if snapshot() != submitted:
                    raise ValueError('Submitted bytes changed after worker completion')
            else:
                worker, _ = launch(root, turn, 'preparer', prompt, lease, writable=work, snapshot=snapshot)
                submitted = snapshot()
            write(checkpoint, {**submitted, 'worker':worker})
            turn_file.unlink()
        if sha(draft) != result['sha256']:
            raise ValueError('Preparation draft changed after worker submission')
        revision = read(revision_file) if revision_file.is_file() else {}
        stop_message = REVIEW_CORRECTION
        try:
            proof = review_draft(root, row, draft, result['worker'], job, lease)
        except DraftCorrectionNeeded as exc:
            revision['validation_error'] = str(exc)
            feedback = str(exc)
            stop_message = VALIDATION_CORRECTION
        else:
            if read(proof)['accepted']:
                return accepted_draft(root, row, draft, proof, result['worker'])
            revision.pop('validation_error', None)
            revision['review'] = str(proof)
            feedback = f'Revise the draft in light of independent findings at {proof}.'
        write(revision_file, {**revision, 'draft_sha256':result['sha256']})
        shutil.copyfile(draft, job / ('rejected-' + result['sha256'] + '.json'))
        checkpoint.unlink()
    raise ValueError(stop_message)


def adopt(root, row, owner, draft, worker, proof=None):
    pid = row['paper_id']
    with lock(directory(root) / 'locks/preparation.lock') as lease:
        _, state = paper_state(root, pid)
        if state['reservation'] != owner or not owner:
            raise ValueError('Reservation owner mismatch')
        home = directory(root) / 'external' / pid
        if not draft.is_absolute():
            draft = (root / draft).absolute()
        if draft != inside(home, 'draft.json'):
            raise ValueError(f'Use this paper’s reserved draft at {home}/draft.json')
        if proof:
            if not proof.is_absolute():
                proof = (root / proof).absolute()
            if proof != inside(home, 'review.json'):
                raise ValueError(f'Use the independent review at {home}/review.json')
        else:
            review_home = directory(root) / 'jobs' / pid / ('external-review-' + sha(draft))
            proof = review_draft(root, row, draft, worker, review_home, lease)
        return accepted_draft(root, row, draft, proof, worker)


def reproduction_one(root, row, lease):
    from scripts.preparation_release_files import reviewed_reproduction
    pid = row['paper_id']
    home = directory(root) / 'jobs' / pid
    record = artifact(root, pid)
    def runner(*args):
        return json.loads(tool(root, 'reproduction_runs.py', *args))
    accepted = read(record)
    if accepted['status'] != 'prepared' or accepted['review']['status'] != 'accepted':
        raise ValueError('Reproduction requires a scientifically accepted prepared handoff')
    if sha(record) != paper_state(root,pid)[1]['preparation_sha256']:
        raise ValueError('Prepared handoff changed after campaign acceptance')
    run = runner('prepare', '--paper', pid, '--preparation-path', record.relative_to(root))
    campaign = Path(run['campaign'])
    set_state(root, pid, reproduction='running')
    while True:
        paper, = read(campaign)['papers']
        assignments = paper['assignments']
        if paper['accepted_attempt']:
            entry = assignments[paper['accepted_attempt'] - 1]
            proof_path = Path(entry['path']) / 'public-files-review.json'
            recovered = home / 'reproduction' / 'release-recovery.json'
            if recovered.is_file():
                proof = read(recovered)
            elif proof_path.is_file():
                proof = read(proof_path)
                if proof['reviewer'] == 'assigned_reviewer':
                    proof['reviewer'] = entry['agent']
                if proof['reviewer'] != entry['agent']:
                    raise ValueError('Publication manifest must identify the recorded final reviewer')
            else:
                release_jobs = list((home/'reproduction').glob('release-review-*/receipt.json'))
                if len(assignments) + len(release_jobs) >= 6:
                    raise ValueError('Six reproduction assignments used. Independent publication review pending.')
                prompt = (f'Independently review the exact public reproduction files for {pid} under '
                          f'{root}/output/reproductions/packages/{pid} after interrupted release review. '
                          'Follow scripts/preparation_release_files.py. Return only JSON with status accepted, '
                          'and a files object mapping each permitted, inspected repo-relative code/metadata/'
                          'aggregate file to its SHA-256. Do not include raw records, runtime logs, or private '
                          'paths. Report a hold instead if the package is unsafe.')
                reviewer, raw = launch(root, home/'reproduction', 'release-review', prompt, lease, sandbox='read-only')
                if reviewer in {a.get('agent') for a in assignments}:
                    raise ValueError('Recovery publication review needs a fresh reviewer')
                proof = {**final_json(raw), 'reviewer':reviewer}
                reviewed_reproduction(root, pid, proof)
                write(recovered, proof)
            reviewed_reproduction(root, pid, proof)
            write(directory(root) / 'publication/reviews' / (pid + '.json'), proof)
            set_state(root, pid, reproduction='accepted', accepted_attempt=paper['accepted_attempt'])
            return
        prior = assignments[-1] if assignments else None
        if prior and prior['status'] in ('running', 'assigned'):
            if prior.get('agent'):
                runner('abandon', '--attempt', prior['path'], '--reason',
                       'Durable controller recovered an interrupted ephemeral assignment')
                continue
            entry = prior
        else:
            if len(assignments) >= 6:
                set_state(root, pid, reproduction='quota_exhausted')
                return
            role = 'review' if any(x['status']=='complete' for x in assignments) else 'build'
            entry = runner('assign', '--paper', pid, '--role', role)
        attempt = Path(entry['path'])
        proof_path = attempt / 'public-files-review.json'
        role = entry['role']
        prompt = (f'You are the fresh {role} agent for {pid}, original-period assignment {attempt}. '
                  f'Read the exact {attempt}/skill_snapshot/SKILL.md and {attempt}/work_item.json. '
                  f'Repository root is {root}; use {sys.executable} and full script paths for every helper. '
                  'The coordinator already reserved this assignment and registers your actual thread. '
                  'Implement every covered fit in the assigned directory, run sync/validate/run as specified, '
                  'diagnose native logs and compare outputs. Use the prepared handoff and its verified inputs. '
                  'Do not fetch, install software, delegate, commit, push, or make new assignments. '
                  'If sandbox/runtime permission prevents native execution, request permission for the exact '
                  'project runner invocation only; if unavailable, return {"action":"operational_pause",'
                  '"reason":"specific reproducible error"} rather than call this a data blocker. ')
        if role == 'build':
            prompt += 'When ready for independent review return only {"action":"finish"}.'
        else:
            prompt += (
                'Check every fit, write review.md, and repair concrete defects in this attempt. When scientifically '
                'acceptable create accept-request.json containing {"accept":true} in your assignment and wait '
                'for accept-reply.json from the coordinator. The coordinator exclusively handles finish --accept. '
                'If validation fails, fix the cause, then request acceptance again. After acceptance inspect the '
                'resulting actual public files under output/reproductions/packages/YOUR_PAPER. Follow '
                'scripts/preparation_release_files.py to select only portable source, metadata and reviewed '
                'aggregate outputs. Inspect actual bytes for raw observations or secrets. Write '
                f'{proof_path} with status "accepted", reviewer "assigned_reviewer", and files '
                '(exact repo-relative approved filenames to SHA256 digests). Read your registered agent ID from '
                f'{campaign} and use that instead of the placeholder if available. Return {{"action":"accepted"}}. '
                'If further scientific repair is needed, document it and return {"action":"finish"} so a fresh '
                'assignment can take it up. Never accept unverified native results or waive release findings.')
        def register(thread):
            runner('register','--attempt',attempt,'--agent',thread)
        def on_progress():
            request = attempt/'accept-request.json'
            if role == 'build' or not request.is_file():
                return
            if read(request) != {'accept':True}:
                raise ValueError('Unsupported reproduction action')
            try:
                result = runner('finish','--attempt',attempt,'--accept')
                outcome = {'accepted':True, 'result':result}
            except ValueError as exc:
                outcome = {'accepted':False, 'detail':str(exc)}
            write(attempt/'accept-reply.json',outcome)
            request.unlink(missing_ok=True)
        who, message = launch(root, home / 'reproduction', role, prompt, lease, thread_started=register,
                              progress=on_progress,writable=attempt)
        decision = final_json(message)
        if decision.get('action') == 'operational_pause':
            raise WorkerFailure('operational_permission: ' + str(decision.get('reason',''))[:500])
        if decision.get('action') == 'accepted' and role != 'build':
            fresh, = read(campaign)['papers']
            if fresh['accepted_attempt'] != entry['attempt']:
                raise ValueError('The reviewer did not complete native acceptance')
            proof = read(proof_path)
            if proof['reviewer'] == 'assigned_reviewer':
                proof['reviewer'] = who
                write(proof_path, proof)
            if proof['reviewer'] != who:
                raise ValueError('Publication proof has a different reviewer')
        elif decision.get('action') == 'finish':
            runner('finish', '--attempt', attempt)
        else:
            raise ValueError('Scientific worker returned an invalid completion action')


def preparation_ready(root, state, retry, only):
    if state.get('operator_preparation_pause'):
        return False
    status = state['preparation']
    if status in ('queued', 'running'):
        return True
    if not retry:
        return False
    if status == 'paused':
        return True
    pid = state['paper_id']
    return pid in only and (status == 'awaiting_approval' or
                            status == 'unresolved' and not read(artifact(root, pid))['recommended_verdict'])


def returned_for_correction(state):
    return (state['preparation'] == 'paused'
            and state.get('preparation_error') in (REVIEW_CORRECTION, VALIDATION_CORRECTION)
            and not any(state.get(k) for k in ('operator_preparation_pause', 'preparation_service_hold', 'reservation')))


def correction_draft(job, error, *, root=None):
    """Identify the rejected draft and its saved instructions for the next preparer."""
    revision = read(job / 'revision.json')
    digest = revision['draft_sha256']
    if not isinstance(digest, str) or not re.fullmatch(r'[0-9a-f]{64}', digest):
        raise ValueError('Invalid digest in the correction request')
    if sha(job / f'rejected-{digest}.json') != digest or not (job / 'work/draft.json').is_file():
        raise ValueError('The rejected draft and its working copy must be available')
    if error == VALIDATION_CORRECTION:
        if not revision.get('validation_error'):
            raise ValueError('Missing validation findings for the next preparer')
    else:
        reference = Path(revision['review'])
        if reference.is_absolute():
            if root is not None:
                reference = preparation_paths.campaign_file(root, reference)
            reference = reference.relative_to(job)
        proof = read(inside(job, reference.as_posix()))
        if proof.get('accepted') is not False or proof.get('draft_sha256') != digest or not proof.get('notes'):
            raise ValueError('The review must identify the rejected draft and its findings')
    return digest


def requeue_corrections(root, papers):
    """Return reviewed drafts to the preparation queue without granting any resource approval."""
    result = {'queued': [], 'deferred': [], 'needs_attention': {}}
    store = directory(root)
    if (store / 'paused.json').is_file():
        return result
    for row in papers:
        pid = row['paper_id']
        if not returned_for_correction(paper_state(root, pid)[1]):
            continue
        with locked_state(root, pid) as (file, state):
            if not returned_for_correction(state) or (store / 'paused.json').is_file():
                continue
            try:
                job = inside(store / 'jobs' / pid, state['active_job'])
                digest = correction_draft(job, state['preparation_error'], root=root)
            except (OSError, KeyError, TypeError, ValueError) as exc:
                result['needs_attention'][pid] = str(exc)
                continue
            previous = state.get('correction_retry') or {}
            same = (previous.get('job'), previous.get('draft_sha256')) == (job.name, digest)
            repeats = previous.get('unchanged_returns', 0) + 1 if same else 0
            if same:
                delay = min(6 * 3600, 300 * 2**min(repeats - 1, 7))
                if time.time() < datetime.fromisoformat(state['updated_at']).timestamp() + delay:
                    result['deferred'].append(pid)
                    continue
            state.update(preparation='queued', preparation_error=None, updated_at=now(),
                         preparation_resumes=state.get('preparation_resumes', 0) + 1,
                         correction_retry={'job': job.name, 'draft_sha256': digest, 'unchanged_returns': repeats})
            write(file, state)
            result['queued'].append(pid)
    return result


def run_pipeline(root, papers, only, phase, retry, *, preparation_slots=1, reproduction_slots=1):
    store = directory(root)
    selected = [r for r in papers if not only or r['paper_id'] in only]
    slots = {'preparation': preparation_slots, 'reproduction': reproduction_slots}
    stages = {'all': tuple(slots), 'prep': ('preparation',), 'reproduction': ('reproduction',)}[phase]

    def interrupted_paper(row):
        state = paper_state(root, row['paper_id'])[1]
        return any(state[stage] == 'running' for stage in stages)

    # Reattach to interrupted paper assignments before taking another paper from the queue.
    selected.sort(key=interrupted_paper, reverse=True)
    workers = {'preparation': prepare_one, 'reproduction': reproduction_one}
    pause = store / 'paused.json'
    failures = []
    reported_corrections = set()

    with ExitStack() as stack:
        # Each lane has one dispatcher even when it owns several independent workers.
        leases = {stage: stack.enter_context(lock(store / 'locks' / (stage + '.lock'))) for stage in stages}
        if 'preparation' in stages and any(paper_state(root, r['paper_id'])[1]['reservation'] for r in papers):
            raise ValueError('An external preparation is reserved; adopt or release it before dispatch')
        if pause.is_file():
            if read(pause).get('operator'):
                raise ValueError('The operator has paused the campaign')
            if not retry:
                raise ValueError('Campaign paused on a worker service failure; explicitly use --retry to resume')
            pause.unlink()

        running = {}
        dispatched = set()
        with ThreadPoolExecutor(max_workers=sum(slots[s] for s in stages)) as pool:
            while True:
                pilot_hold = False
                if not pause.is_file():
                    if 'preparation' in stages:
                        recovery = requeue_corrections(root, selected)
                        for pid, error in recovery['needs_attention'].items():
                            if (pid, error) not in reported_corrections:
                                reported_corrections.add((pid, error))
                                failures.append({'paper_id': pid, 'stage': 'preparation', 'error': error})
                                print(f'{pid} correction needs attention: {error}', file=sys.stderr, flush=True)
                    busy = {pid for _, pid in running.values()}
                    preparing = {pid for stage, pid in running.values() if stage == 'preparation'}
                    remaining = {stage: slots[stage] for stage in stages}
                    for stage, _ in running.values():
                        remaining[stage] -= 1
                    completed_pilots = {pid for pid in PILOTS if pid not in preparing and
                                        paper_state(root, pid)[1]['preparation'] in FINAL}
                    returning = set()
                    for row in selected:
                        pid = row['paper_id']
                        if pid in busy:
                            continue
                        state = paper_state(root, pid)[1]
                        prep_key = ('preparation', pid, state.get('preparation_resumes', 0))
                        repro_key = ('reproduction', pid, state.get('reproduction_resumes', 0))
                        if (remaining.get('preparation', 0) and prep_key not in dispatched
                                and preparation_ready(root, state, retry, only)):
                            earlier = PILOTS[:PILOTS.index(pid)] if pid in PILOTS else PILOTS
                            if not set(earlier) <= completed_pilots:
                                pilot_hold = True
                                continue
                            key = prep_key
                        elif (remaining.get('reproduction', 0) and repro_key not in dispatched
                              and state['preparation'] == 'prepared'
                              and (state['reproduction'] in ('queued', 'running')
                                   or retry and state['reproduction'] == 'paused')):
                            key = repro_key
                        else:
                            continue
                        stage = key[0]
                        dispatched.add(key)
                        busy.add(pid)
                        future = pool.submit(workers[stage], root, row, leases[stage])
                        running[future] = stage, pid
                        remaining[stage] -= 1
                        if stage == 'preparation' and state.get('correction_retry'):
                            returning.add(pid)
                    if returning:
                        # Give other eligible papers a turn before this paper's next correction pass.
                        selected.sort(key=lambda row: row['paper_id'] in returning)

                if not running:
                    if pilot_hold:
                        raise ValueError('An earlier pilot is awaiting review or operational recovery')
                    return {'selected': len(selected), 'failures': failures}

                completed, _ = wait(running, return_when=FIRST_COMPLETED)
                for future in completed:
                    stage, pid = running.pop(future)
                    try:
                        future.result()
                    except (ValueError, OSError, KeyError, TypeError, subprocess.CalledProcessError) as exc:
                        reason = exc.reason if isinstance(exc, WorkerFailure) else None
                        service_hold = reason if reason in SERVICE_HOLDS else None
                        error = str(exc)[:2400]
                        set_state(root, pid, **{stage: 'paused', stage + '_error': error,
                                               stage + '_service_hold': service_hold})
                        if stage != 'preparation' or error not in (REVIEW_CORRECTION, VALIDATION_CORRECTION):
                            failures.append({'paper_id': pid, 'stage': stage, 'error': error})
                        if service_hold and not pause.exists():
                            write(pause, {'paper_id': pid, 'stage': stage, 'reason': service_hold, 'time': now()})
                        print(f'{pid} {stage} paused: {exc}', file=sys.stderr, flush=True)


def resume(root, papers, pid=None):
    store = directory(root)
    # No resource approval is granted here. The downloader enforces its own paper/plan-specific ledger.
    global_pause = store / 'paused.json'
    if pid:
        ids = {pid}
    else:
        held_paper = read(global_pause).get('paper_id') if global_pause.is_file() else None
        ids = {held_paper} if held_paper else set()
        for row in papers:
            state = paper_state(root, row['paper_id'])[1]
            if any(state[stage] == 'paused' and state.get(stage + '_service_hold')
                   for stage in ('preparation', 'reproduction')):
                ids.add(row['paper_id'])
    if pid is None:
        ids = {which for which in ids if not paper_state(root, which)[1].get('operator_preparation_pause')}
    for which in ids:
        if which not in {row['paper_id'] for row in papers}:
            raise ValueError('Paper outside the frozen selection')
        # A different paper can hold the long-running lane lease during an approval or outage.
        with locked_state(root,which) as (path,state):
            if state['reservation']:
                raise ValueError('Resolve the external reservation before resuming this paper')
            if pid == which:
                state.pop('operator_preparation_pause', None)
            prep = state['preparation']
            if prep in ('paused','awaiting_approval') or (
                    prep == 'unresolved' and not read(artifact(root,which))['recommended_verdict']):
                state.update(preparation='queued',active_job=state.get('active_job') if prep=='paused' else None)
                state['preparation_resumes'] = state.get('preparation_resumes', 0) + 1
                state.pop('preparation_service_hold', None)
            if state['reproduction']=='paused':
                state['reproduction'] = 'queued'
                state['reproduction_resumes'] = state.get('reproduction_resumes', 0) + 1
                state.pop('reproduction_service_hold', None)
            state['updated_at'] = now()
            write(path,state)
    if global_pause.is_file() and read(global_pause).get('paper_id') in ids:
        global_pause.unlink(missing_ok=True)
    return {'resumed':sorted(ids)}


def watch(root, papers, only, phase, seconds, *, preparation_slots=1, reproduction_slots=1):
    store = directory(root)
    selected = [r for r in papers if not only or r['paper_id'] in only]
    previous = None
    with lock(store / 'locks/watcher.lock'):
        while True:
            states = {r['paper_id']:paper_state(root,r['paper_id'])[1] for r in selected}
            prep_settled = all(s['preparation'] in ('prepared','blocked') or
                               s['preparation']=='unresolved' and read(artifact(root,p))['recommended_verdict']
                               for p,s in states.items())
            repro_settled = all(s['reproduction'] in ('accepted','inapplicable','quota_exhausted')
                                for s in states.values())
            if prep_settled and (phase=='prep' or repro_settled):
                return {'finished':len(selected)}
            paused = (store/'paused.json').is_file()
            reserved = any(paper_state(root,r['paper_id'])[1]['reservation'] for r in papers)
            if not paused:
                current = 'reproduction' if reserved and phase=='all' else phase
                if not (reserved and current=='prep'):
                    try:
                        run_pipeline(root, papers, only, current, False,
                                     preparation_slots=preparation_slots, reproduction_slots=reproduction_slots)
                    except ValueError as exc:
                        if str(exc) != previous:
                            print(str(exc),file=sys.stderr,flush=True)
                        previous = str(exc)
            time.sleep(seconds)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=ROOT, help=argparse.SUPPRESS)
    choices = parser.add_subparsers(dest='action', required=True)
    choices.add_parser('init')
    choices.add_parser('status')
    choices.add_parser('requeue-corrections', help='Requeue preparation drafts with recorded review or validation findings')
    command = choices.add_parser('resume', help='Resume one paused paper or recover a global service pause')
    command.add_argument('--paper')
    for name in ('reserve', 'release', 'adopt'):
        command = choices.add_parser(name)
        command.add_argument('paper')
        command.add_argument('--owner', required=True)
        if name == 'adopt':
            command.add_argument('--draft', type=Path)
            command.add_argument('--review', type=Path)
            command.add_argument('--worker', required=True)
    command = choices.add_parser('run')
    subset = command.add_mutually_exclusive_group()
    subset.add_argument('--pilot', action='store_true', help='Use the two ordered pilots')
    subset.add_argument('--only', nargs='+', help='Limit work to these frozen paper IDs')
    command.add_argument('--phase', choices=['all','prep','reproduction'], default='all')
    command.add_argument('--retry',action='store_true',help='Resume interrupted or failed private assignments')
    command.add_argument('--watch',action='store_true',help='Wait through reservations, reviews and operator pauses')
    command.add_argument('--poll-seconds',type=int,default=60,help='Idle supervisor polling interval (default: 60)')
    command.add_argument('--preparation-slots', type=int, default=1, help='Concurrent preparation papers (default: 1)')
    command.add_argument('--reproduction-slots', type=int, default=1, help='Concurrent reproduction papers (default: 1)')
    args = parser.parse_args()
    root = args.root.resolve()
    try:
        store = directory(root)
        if args.action == 'init':
            result = initialize(root)
            print(json.dumps({'papers':len(result['papers']), 'selection_commit':result['selection_commit'],
                              'queue':str(store / 'queue.json')}))
            return 0
        papers = read(store / 'queue.json')['papers']
        by_id = {p['paper_id']: p for p in papers}
        pid = getattr(args, 'paper', None)
        if pid and pid not in by_id:
            raise ValueError(f'Paper outside the frozen queue: {pid}')
        if args.action == 'status':
            states = [paper_state(root,r['paper_id'])[1] for r in papers]
            result = {k: dict(Counter(s[k] for s in states)) for k in ('preparation','reproduction')}
            result['reservations'] = {s['paper_id']:s['reservation'] for s in states if s['reservation']}
            result['paused'] = read(store/'paused.json') if (store/'paused.json').is_file() else None
            result['paper_holds'] = {s['paper_id']:{k:s[k] for k in ('preparation','reproduction')}
                                     for s in states if s['preparation'] in ('paused','awaiting_approval')
                                     or s['reproduction']=='paused' or
                                     s['preparation']=='unresolved' and not read(artifact(root,s['paper_id']))['recommended_verdict']}
        elif args.action == 'requeue-corrections':
            result = requeue_corrections(root, papers)
        elif args.action == 'resume':
            result = resume(root,papers,pid)
        elif args.action == 'reserve':
            result = reserve(root, papers, pid, args.owner)
        elif args.action == 'release':
            with lock(store / 'locks/preparation.lock'):
                if paper_state(root,pid)[1]['reservation'] != args.owner:
                    raise ValueError('Reservation owner mismatch')
                set_state(root, pid, reservation=None, preparation='queued')
                result = {'released':pid}
        elif args.action == 'adopt':
            draft = args.draft or store / 'external' / pid / 'draft.json'
            result = {'accepted':adopt(root,by_id[pid],args.owner,draft,args.worker,args.review)}
        else:
            only = set(PILOTS if args.pilot else args.only or [])
            if only.difference(by_id):
                raise ValueError('Unknown paper IDs in --only')
            if min(args.preparation_slots, args.reproduction_slots) < 1:
                raise ValueError('Each worker slot count must be at least one')
            slots = dict(preparation_slots=args.preparation_slots, reproduction_slots=args.reproduction_slots)
            if args.watch:
                if args.poll_seconds < 1 or args.retry:
                    raise ValueError('Use a positive poll interval for --watch; use resume for operator interventions')
                result = watch(root, papers, only, args.phase, args.poll_seconds, **slots)
            else:
                result = run_pipeline(root, papers, only, args.phase, args.retry, **slots)
        print(json.dumps(result, ensure_ascii=False, indent=2))
        return int(bool(result.get('failures')))
    except (ValueError, OSError, KeyError, TypeError, subprocess.CalledProcessError) as exc:
        parser.exit(1, f'{exc}\n')


if __name__ == '__main__':
    raise SystemExit(main())
