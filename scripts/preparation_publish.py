#!/usr/bin/env python3
"""Preview preparation releases and publish approved changes to origin/main."""
import argparse
import contextlib
from copy import deepcopy
from datetime import datetime, timezone
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import stat
import subprocess
import sys
import tempfile
from zoneinfo import ZoneInfo

PROJECT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT))
from scripts import (feasibility_review, preparation_paths, publication, rebuild_indexes,
                     rebuild_site_inventory, site_progress, update_paper_catalog)
from scripts.update_paper_catalog import _atomic_write as write

# In manifests, private inputs are relative to preparation scratch; public inputs are relative to Git.
QUEUE = 'campaign/queue.json'
PRIVATE = 'campaign/publication'
RETAIN_VERDICTS = PRIVATE + '/retain_verdicts.json'
SCHEMA = 'skills/prepare-reproduction-data/references/output.schema.json'
MANUAL = 'site/progress_overrides.json'
PROGRESS = 'site/progress.json'
CATALOG = 'docs/papers.jsonl'
DERIVED = {MANUAL, PROGRESS, CATALOG, 'docs/papers.csv', 'site/files.json'}
SHA = re.compile(r'[0-9a-f]{64}\Z')
COMMIT = re.compile(r'[0-9a-f]{40}(?:[0-9a-f]{24})?\Z')
PAPER_ID = re.compile(r'(?:W\d+|jar-[0-9a-f]{12})\Z')
SGT = ZoneInfo('Asia/Singapore')


def encoded(value):
    return (json.dumps(value, ensure_ascii=False, sort_keys=True, indent=2, allow_nan=False) + '\n').encode()


def digest(raw):
    return hashlib.sha256(raw).hexdigest()


location = publication.inside


def read(root, relative):
    return publication.safe_regular(location(root, relative)).read_bytes()


def git(root, *args, data=None, check=True):
    command = ['git', '-c', 'core.hooksPath=/dev/null', '-c', 'protocol.ext.allow=never', *args]
    env = {**os.environ, 'GIT_TERMINAL_PROMPT': '0', 'GIT_ALLOW_PROTOCOL': 'file:ssh:https',
           'GIT_LFS_SKIP_SMUDGE': '1'}
    # Use the operator's previously authorized identity for this project's SSH remote.
    if 'GIT_SSH_COMMAND' not in env:
        identity = Path(env.get('ACCTREPL_SSH_IDENTITY', '~/.ssh/id_ed25519_github')).expanduser()
        env['GIT_SSH_COMMAND'] = shlex.join(['ssh', '-F', os.devnull, '-o', 'BatchMode=yes', '-o',
                                             'ConnectTimeout=20', '-o', 'IdentitiesOnly=yes', '-i', str(identity)])
    p = subprocess.run(command, cwd=root, input=data, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env)
    if check and p.returncode:
        raise ValueError(p.stderr.decode(errors='replace').strip() or 'Git operation failed')
    return p


def names(raw):
    return [s.decode('utf-8') for s in raw.split(b'\0') if s]


def remote_for(root):
    fetch = git(root, 'remote', 'get-url', 'origin').stdout.decode().strip()
    push = git(root, 'remote', 'get-url', '--push', 'origin').stdout.decode().strip()
    if fetch != push:
        raise ValueError('The fetch and push URLs must identify the same origin')
    if fetch in ('git@github.com:lutherbu/acctrepl.git', 'ssh://git@github.com/lutherbu/acctrepl.git',
                 'https://github.com/lutherbu/acctrepl.git'):
        return fetch
    # Disposable local bare remotes are supported for offline release rehearsals.
    local = Path(fetch)
    if (not local.is_absolute() or local.resolve() != local or not local.is_dir()
            or git(local, 'rev-parse', '--is-bare-repository', check=False).stdout.strip() != b'true'):
        raise ValueError('Unexpected publication destination')
    return fetch


def remote_main(root, remote):
    result = git(root, 'ls-remote', '--exit-code', remote, 'refs/heads/main').stdout.split()
    if len(result) != 2 or result[1] != b'refs/heads/main' or not COMMIT.fullmatch(result[0].decode()):
        raise ValueError('Cannot determine origin/main')
    return result[0].decode()


def ancestor(repo, older, newer):
    return git(repo, 'merge-base', '--is-ancestor', older, newer, check=False).returncode == 0


def bootstrap_files(repo, original, parent):
    if git(repo, 'rev-list', '-1', '--parents', parent).stdout.decode().split() != [parent, original]:
        raise ValueError('--include-commit must be a single reviewed commit directly above origin/main')
    changed = names(git(repo, 'diff', '--no-renames', '--name-only', '-z', original, parent).stdout)
    exact = {'.gitignore', 'README.md', 'project_layout.py', 'index.html', CATALOG, 'docs/papers.csv',
             'site/files.json', 'site/ui.js', 'site/results.js', 'site/papers.js',
             'output/preparations/records/.gitkeep'}
    for path in changed:
        if (path not in exact and not re.fullmatch(r'(?:scripts|tests)/[a-zA-Z0-9_]+\.py', path)
                and not re.fullmatch(r'skills/(?:prepare-reproduction-data|reproduce-accounting-models)/'
                                    r'(?:SKILL\.md|(?:references|scripts)/[a-zA-Z0-9_.-]+\.(?:md|json|py))', path)):
            raise ValueError(f'Unexpected first-party infrastructure file: {path}')
        meta = git(repo, 'ls-tree', parent, '--', path).stdout
        if meta and not meta.startswith((b'100644 blob ', b'100755 blob ')):
            raise ValueError(f'Unsupported infrastructure file mode: {path}')
    return changed


@contextlib.contextmanager
def candidate(root, remote, expected=None, include=None):
    # A Git checkout can materialize a tracked symlink. Keep the disposable working tree outside Dropbox.
    with tempfile.TemporaryDirectory(prefix='acctrepl-release-', dir='/tmp') as tmp:
        tree = Path(tmp) / 'git'
        git(root, 'clone', '--quiet', '--no-checkout', '--local', '--shared', '--', str(root), str(tree))
        git(tree, 'remote', 'set-url', 'origin', remote)
        for key in ('user.name', 'user.email'):
            setting = git(root, 'config', '--get', key, check=False)
            if setting.returncode == 0:
                git(tree, 'config', key, setting.stdout.decode().strip())
        git(tree, 'fetch', '--quiet', '--no-tags', 'origin', 'refs/heads/main')
        original = git(tree, 'rev-parse', 'FETCH_HEAD').stdout.decode().strip()
        if expected and expected != original:
            raise ValueError('Origin main changed after preview. Generate a new preview.')
        parent = original
        bootstrap = []
        if include:
            if not COMMIT.fullmatch(include):
                raise ValueError('Use a full immutable infrastructure commit SHA')
            if not ancestor(tree, include, original):
                bootstrap = bootstrap_files(tree, original, include)
                parent = include
        git(tree, 'checkout', '--quiet', '--detach', parent)
        if not (tree / SCHEMA).is_file():
            raise ValueError('Preparation infrastructure is missing on origin/main. Supply the reviewed --include-commit SHA.')
        yield tree, original, parent, bootstrap


@contextlib.contextmanager
def locked(root):
    private = location(preparation_paths.scratch(root), PRIVATE)
    private.mkdir(exist_ok=True, parents=True, mode=0o700)
    with location(private, 'publish.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield private


def queue_rows(root, tree, parent):
    raw = read(preparation_paths.scratch(root), QUEUE)
    job = json.loads(raw)
    commit = job.get('selection_commit', '')
    if not COMMIT.fullmatch(commit) or not ancestor(tree, commit, parent):
        raise ValueError('Queue needs its original selection_commit in the reviewed branch history')
    catalog = {r['paper_id']: r for r in update_paper_catalog.read_jsonl(tree / CATALOG)}
    seen = set()
    for row in job['papers']:
        pid, cohort = row['paper_id'], row['cohort']
        if not PAPER_ID.fullmatch(pid) or pid in seen or pid not in catalog:
            raise ValueError('Unexpected, repeated or uncataloged paper in the frozen queue')
        seen.add(pid)
        if cohort == 'jar':
            if row.get('package_id') not in {p['package_id'] for p in catalog[pid]['jar_packages']}:
                raise ValueError(f'Package identity mismatch for {pid}')
        elif cohort != 'cited' or 'top_100_cited' not in catalog[pid]['cohorts']:
            raise ValueError(f'Invalid cohort for {pid}')
    pinned_settings = git(tree, 'show', f'{commit}:{MANUAL}').stdout
    if job.get('overrides_sha256', digest(pinned_settings)) != digest(pinned_settings):
        raise ValueError('The frozen queue and selection commit disagree on manual verdicts')
    manual = json.loads(pinned_settings)
    return job['papers'], manual, digest(raw)


def individual(settings, cohort, identity):
    return next((k for k, ids in settings.get(cohort, {}).get('ids_by_verdict', {}).items() if identity in ids), None)


def decision(settings, cohort, identity):
    value = individual(settings, cohort, identity)
    return value, None if value else settings[cohort].get('reclassify', {})


def set_verdict(settings, cohort, identity, verdict):
    groups = settings[cohort]['ids_by_verdict']
    for ids in groups.values():
        if identity in ids:
            ids.remove(identity)
    groups.setdefault(verdict, []).append(identity)
    groups[verdict].sort()


def reviewed_decision(tree, paper, path, raw, verdict):
    """A later baseline review may deliberately restore the selection-day class."""
    if not location(tree, path).is_file() or read(tree, path) != raw:
        return False
    review = feasibility_review.load(tree, paper['paper_id'], paper.get('package_id'))
    return (review is not None and review['evidence'].get('preparation') == path
            and review['classification'] == verdict)


def collect(root, tree, parent, *, included=None):
    from scripts.preparation_record import validate_record
    from scripts.preparation_release_files import reviewed_reproduction, validate_public_file
    papers, frozen_manual, qhash = queue_rows(root, tree, parent)
    starting = json.loads(read(tree, MANUAL))
    local_bytes = read(root, MANUAL)
    local = json.loads(local_bytes)
    manual = deepcopy(starting)
    sources = {QUEUE: qhash, MANUAL: digest(local_bytes)}
    scratch = preparation_paths.scratch(root)
    campaign = preparation_paths.campaign(root)
    retained = set()
    if location(scratch, RETAIN_VERDICTS).is_file():
        raw_ids = read(scratch, RETAIN_VERDICTS)
        ids = json.loads(raw_ids)
        if (not isinstance(ids, list) or not all(isinstance(i, str) for i in ids)
                or len(set(ids)) != len(ids) or set(ids) - {p['paper_id'] for p in papers}):
            raise ValueError('Expected distinct frozen paper IDs for retained manual verdicts')
        retained = set(ids)
        sources[RETAIN_VERDICTS] = digest(raw_ids)
    selected, removals, changes, holds = {}, set(), [], []
    for paper in papers:
        pid, cohort = paper['paper_id'], paper['cohort']
        identity = paper['package_id'] if cohort == 'jar' else pid
        path = f'output/preparations/records/{pid}.json'
        if included is not None and path not in included:
            continue  # New reviews belong to the next preview.
        record_file = location(root, path)
        if not record_file.exists():
            continue
        raw = read(root, path)
        doc = json.loads(raw)
        # Only the coordinator's acceptance binds the exact bytes an independent reviewer saw.
        job_path = f'jobs/{pid}/state.json'
        if not location(campaign, job_path).exists():
            continue
        state = json.loads(read(campaign, job_path))
        if not state.get('preparation_sha256'):
            continue
        # During a recheck the job tracks the new work while its hash still identifies
        # the last accepted publication. The replacement becomes eligible on its own acceptance.
        retry = (doc.get('status') in {'awaiting_approval', 'unresolved'}
                 and state.get('preparation') in {'queued', 'reserved', 'running', 'paused'})
        if (state['preparation_sha256'] != digest(raw) or doc.get('review', {}).get('status') != 'accepted'
                or (state.get('preparation') != doc.get('status') and not retry)):
            raise ValueError(f'Preparation differs from the coordinator’s reviewed bytes: {pid}')
        if (doc.get('paper_id'), doc.get('package_id'), doc.get('cohort')) != (
                pid, paper.get('package_id'), cohort):
            raise ValueError(f'Accepted preparation differs from its frozen queue identity: {pid}')
        validate_record(root, doc, with_data=False)
        validate_public_file(path, raw, paper_id=pid)
        sources[path] = selected[path] = digest(raw)
        recommendation = doc['recommended_verdict']
        if recommendation in ('blocked', 'undetermined') and individual(starting, cohort, identity) != recommendation:
            original = decision(frozen_manual, cohort, identity)
            if pid in retained:
                holds.append({'paper_id': pid, 'reason': 'The operator retained the current manual verdict'})
            elif original != decision(starting, cohort, identity) or original != decision(local, cohort, identity):
                holds.append({'paper_id': pid, 'reason': 'A newer manual decision takes precedence'})
            elif reviewed_decision(tree, paper, path, raw, individual(starting, cohort, identity)):
                holds.append({'paper_id': pid, 'reason': 'The published baseline review supersedes this unchanged preparation'})
            else:
                set_verdict(manual, cohort, identity, recommendation)
                changes.append({'paper_id': pid, 'cohort': cohort, 'identity': identity,
                                'from': 'preparation_required', 'to': recommendation,
                                'issues': doc['issues']})
        proof_path = f'{PRIVATE}/reviews/{pid}.json'
        if included is not None and proof_path not in included:
            continue
        if not location(scratch, proof_path).exists():
            continue
        proof_raw = read(scratch, proof_path)
        proof = json.loads(proof_raw)
        if proof.get('status') != 'accepted':
            continue
        if doc['status'] != 'prepared':
            raise ValueError(f'Reproduction release requires a reviewed prepared record: {pid}')
        verified = reviewed_reproduction(root, pid, proof)
        frozen = [sha for name, sha in verified.items() if name.endswith('/preparation.json')]
        if frozen != [selected[path]]:
            raise ValueError(f'Reproduction and latest reviewed preparation differ: {pid}')
        sources[proof_path] = digest(proof_raw)
        sources.update(verified)
        selected.update(verified)
        base = f'output/reproductions/packages/{pid}/'
        old = set(names(git(tree, 'ls-tree', '-r', '--name-only', '-z', 'HEAD', '--', base).stdout))
        removals.update(old - verified.keys())
    return sources, selected, removals, manual, changes, holds


def files_changed(tree):
    return names(git(tree, 'diff', '--no-renames', '--cached', '--name-only', '-z').stdout)


def stage(tree, paths):
    if paths:
        git(tree, '--literal-pathspecs', 'add', '-A', '--pathspec-from-file=-', '--pathspec-file-nul',
            data=b'\0'.join(p.encode() for p in sorted(paths)) + b'\0')


def store_manifest(private, manifest):
    raw = encoded(manifest)
    token = digest(raw)
    write(location(private, f'previews/{token}.json'), raw)
    write(location(private, 'latest.json'), encoded({'preview': token}))
    return token


def load_manifest(private, token):
    if not SHA.fullmatch(token):
        raise ValueError('Use the full preview SHA-256')
    raw = read(private, f'previews/{token}.json')
    if digest(raw) != token:
        raise ValueError('Preview receipt changed')
    return json.loads(raw)


def manifest_sources(manifest):
    # Historical digests cover the original key spelling. Translate only after reading the signed bytes.
    legacy = preparation_paths.LEGACY_CAMPAIGN + '/'
    sources = {('campaign/' + key[len(legacy):] if key.startswith(legacy) else key): sha
               for key, sha in manifest['sources'].items()}
    if len(sources) != len(manifest['sources']):
        raise ValueError('Duplicate private source in preparation preview')
    return sources


def derive(root, tree, private, parent, original, bootstrap, remote, instant):
    from scripts.preparation_record import validate_record
    sources, selected, removals, manual, changes, holds = collect(root, tree, parent)
    for path in removals:
        location(tree, path).unlink()
    for path, expected in selected.items():
        raw = read(root, path)
        if digest(raw) != expected:
            raise ValueError(f'Reviewed file changed during preview: {path}')
        write(location(tree, path), raw)
    stage(tree, set(selected) | removals)
    if manual != json.loads(read(tree, MANUAL)):
        write(tree / MANUAL, rebuild_indexes.encoded(manual))
    rows = update_paper_catalog.read_jsonl(tree / CATALOG)
    linked, _ = update_paper_catalog.link_results(rows, update_paper_catalog.result_inventory(tree)[0], tree)
    catalog_bytes = update_paper_catalog.serialize_catalog(linked)
    for path, raw in zip((CATALOG, 'docs/papers.csv'), catalog_bytes):
        write(tree / path, raw)
    for path in selected:
        if path.startswith('output/preparations/records/'):
            validate_record(tree, json.loads(read(tree, path)), with_data=False)
    if any(path.startswith('output/reproductions/packages/') for path in selected):
        from scripts.verify_current_outputs import verify
        verify(tree)
    write(tree / 'site/files.json', rebuild_indexes.encoded(rebuild_site_inventory.inventory(tree)))
    stage(tree, DERIVED - {PROGRESS})
    day = instant.astimezone(SGT).date().isoformat()
    stamp = instant.isoformat(timespec='seconds').replace('+00:00', 'Z')
    before = read(tree, PROGRESS)
    previous_snapshot = json.loads(before)
    current = site_progress.cohort_progress(tree, manual)
    previous_stamp = site_progress._current_timestamp(tree / PROGRESS, current)
    daily_owed = datetime.fromisoformat(previous_snapshot['updated_at']).astimezone(SGT).date().isoformat() != day
    signature = digest(encoded({'day': day, 'parent': parent, 'original': original, 'source_hashes': sources,
                                'initial_tree': git(tree, 'write-tree').stdout.decode().strip()}))
    if location(private, 'latest.json').is_file():
        previous = load_manifest(private, json.loads(read(private, 'latest.json'))['preview'])
        if previous['signature'] == signature:
            stamp = previous['timestamp']
    if files_changed(tree) or daily_owed or previous_stamp is None:
        write(tree / PROGRESS, rebuild_indexes.encoded({'updated_at': stamp, **current}))
        stage(tree, {PROGRESS})
    changed = sorted(files_changed(tree))
    permitted = set(selected) | removals | DERIVED
    if not set(changed) <= permitted:
        raise ValueError('Staged file outside the reviewed release')
    blobs = {}
    for path in changed:
        if path in removals:
            blobs[path] = None
        else:
            raw = read(tree, path)
            sha = digest(raw)
            target = location(private, f'blobs/{sha}')
            if target.exists() and digest(target.read_bytes()) != sha:
                raise ValueError('Private preview blob changed')
            write(target, raw)
            blobs[path] = sha
    # Compare the frozen candidate bytes with the published snapshot at the new time.
    # A JSON reformat or a change of file mode also goes to manual review.
    timestamp_only = (parent == original and changed == [PROGRESS] and not changes
                      and previous_stamp is not None and stamp.endswith('Z') and previous_stamp < stamp
                      and before == rebuild_indexes.encoded(previous_snapshot)
                      and blobs[PROGRESS] == digest(rebuild_indexes.encoded({**previous_snapshot, 'updated_at': stamp}))
                      and not git(tree, 'diff', '--cached', '--summary', original, '--', PROGRESS).stdout)
    difference = git(tree, 'diff', '--cached', '--no-ext-diff', '--no-textconv', '--no-renames', original).stdout
    diff_sha = digest(difference)
    write(location(private, f'diffs/{diff_sha}.patch'), difference)
    reviewed = []
    for path in changed:
        if path.startswith('output/preparations/records/'):
            doc = json.loads(read(tree, path))
            summary = {'paper_id': doc['paper_id'], 'status': doc['status'],
                       'recommended_verdict': doc['recommended_verdict'],
                       'reviewer': doc['review']['reviewer'], 'issues': doc['issues']}
            if doc['status'] == 'awaiting_approval':
                summary['download_budget'] = doc['download_budget']
                summary['acquisition_action'] = 'Review the download estimates and limits for separate acquisition approval.'
            reviewed.append(summary)
    manifest = {'version': 1, 'parent': parent, 'origin_main': original, 'destination': digest(remote.encode()),
                'bootstrap_files': bootstrap, 'release_day': day, 'timestamp': stamp, 'signature': signature,
                'tree': git(tree, 'write-tree').stdout.decode().strip(), 'files': blobs, 'sources': sources,
                'diff_sha256': diff_sha, 'preparations': reviewed, 'timestamp_only': timestamp_only,
                'verdict_changes': changes, 'preserved_manual_decisions': holds,
                'counts': {'project': current['project'], **{
                    name: {key: values['executed'] + values['unexecuted']
                           for key, values in current[name]['classes'].items()} for name in ('cited', 'jar')}}}
    return store_manifest(private, manifest), manifest


def preview(root, include=None, now=None):
    instant = now or datetime.now(timezone.utc)
    remote = remote_for(root)
    with locked(root) as private, candidate(root, remote, include=include) as (tree, original, parent, bootstrap):
        return derive(root, tree, private, parent, original, bootstrap, remote, instant)


def matching_local_changes(root, old, new):
    """Collect only changed paths whose actual working bytes already equal the incoming blob."""
    incoming = set(names(git(root, 'diff', '--no-renames', '--name-only', '-z', old, new).stdout))
    dirty = names(git(root, 'status', '--porcelain=v1', '-z', '--untracked-files=all', '--no-renames').stdout)
    changes = {}
    for status in dirty:
        path = status[3:]
        if path not in incoming:
            continue
        file = location(root, path)
        after = git(root, 'ls-tree', '-z', new, '--', path).stdout
        if after:
            mode, kind, blob = after.split(b'\t', 1)[0].split()
            if not file.is_file() or kind != b'blob' or mode not in (b'100644', b'100755'):
                raise ValueError('Overlapping path is not a regular file')
            local_mode = b'100755' if stat.S_IMODE(file.stat().st_mode) & 0o111 else b'100644'
            if mode != local_mode or git(root, 'hash-object', '--no-filters', '--', path).stdout.strip() != blob:
                raise ValueError('Local edits differ from the incoming version')
        elif file.exists():
            raise ValueError('The incoming release removes locally edited content')
        before = git(root, 'ls-tree', '-z', old, '--', path).stdout
        drop = b'0 ' + b'0' * len(new) + b'\t' + path.encode() + b'\0'
        changes[path] = (before or drop, after or drop)
    return changes


def sync_checkout(root, remote, commit):
    result = git(root, 'fetch', '--quiet', '--no-tags', remote, 'refs/heads/main:refs/remotes/origin/main', check=False)
    if result.returncode:
        return 'Published; fetch origin/main in the research checkout when convenient.'
    if git(root, 'symbolic-ref', '-q', 'HEAD', check=False).stdout.strip() != b'refs/heads/main':
        return 'Published; the research checkout is on another branch.'
    local = git(root, 'rev-parse', 'HEAD').stdout.decode().strip()
    if local == commit:
        return 'Local main is current.'
    if not ancestor(root, local, commit):
        return 'Published; local main has independent commits.'
    if git(root, 'diff', '--cached', '--quiet', check=False).returncode != 0:
        return 'Published; local staging is in use.'
    try:
        changes = matching_local_changes(root, local, commit)
    except (ValueError, OSError):
        return 'Published; overlapping local work prevented a safe fast-forward.'
    if changes:
        # Git rejects even identical untracked files during a merge. Use the already-reviewed
        # blob as the temporary index entry, while leaving the working files in place.
        git(root, 'update-index', '-z', '--index-info', data=b''.join(after for _, after in changes.values()))
    result = git(root, 'merge', '--quiet', '--ff-only', '--no-overwrite-ignore', commit, check=False)
    if result.returncode:
        if changes and git(root, 'rev-parse', 'HEAD').stdout.decode().strip() == local:
            restore = []
            for path, (before, _) in changes.items():
                if git(root, 'diff', '--cached', '--quiet', commit, '--', path, check=False).returncode == 0:
                    restore.append(before)
            if restore:
                git(root, 'update-index', '-z', '--index-info', data=b''.join(restore))
        return 'Published; overlapping local work prevented a safe fast-forward.'
    return 'Local main fast-forwarded.'


def approve(root, token, sync=True):
    remote = remote_for(root)
    with locked(root) as private:
        manifest = load_manifest(private, token)
        if manifest['destination'] != digest(remote.encode()):
            raise ValueError('The publication destination changed')
        completed_path = f'commits/{token}.json'
        # A push may have succeeded before its receipt was written or before connectivity returned.
        prior = json.loads(read(private, completed_path)) if location(private, completed_path).exists() else None
        actual = remote_main(root, remote)
        if actual != manifest['origin_main']:
            if prior and COMMIT.fullmatch(prior.get('commit', '')) and prior.get('preview') == token:
                with candidate(root, remote, expected=actual) as (tree, _, _, _):
                    prior_id = prior['commit']
                    # Recover from a successful push with a delayed or lost response.
                    if (ancestor(tree, prior_id, actual) and git(tree, 'rev-parse', prior_id+'^{tree}').stdout.decode().strip() == manifest['tree']
                            and (prior_id == manifest['parent'] or
                                 git(tree, 'rev-list', '-1', '--parents', prior_id).stdout.decode().split() == [prior_id, manifest['parent']])):
                        write(location(private, completed_path), encoded({**prior, 'pushed': True}))
                        return prior_id, sync_checkout(root, remote, actual) if sync else 'Already published.'
            raise ValueError('Origin main advanced after preview. Generate a new preview.')
        with candidate(root, remote, actual, manifest['parent']) as (tree, original, parent, bootstrap):
            if parent != manifest['parent'] or bootstrap != manifest['bootstrap_files']:
                raise ValueError('Infrastructure base changed')
            pinned_sources = manifest_sources(manifest)
            sources, selected, removals, _, _, _ = collect(root, tree, parent, included=pinned_sources)
            # A later review of an already-published hold belongs to the next release.
            # Require the exact parent bytes and exclude any paper used in this release.
            affected = {row['paper_id'] for row in manifest['verdict_changes']}
            for path, current in list(sources.items()):
                pinned = pinned_sources.get(path)
                if current == pinned or path in manifest['files'] or not path.startswith('output/preparations/records/'):
                    continue
                pid = Path(path).stem
                if (not pinned or pid in affected or f'{PRIVATE}/reviews/{pid}.json' in pinned_sources
                        or not location(tree, path).is_file()):
                    continue
                prior_bytes = read(tree, path)
                prior_record = json.loads(prior_bytes)
                if (digest(prior_bytes) == pinned and prior_record.get('paper_id') == pid
                        and prior_record.get('status') in ('awaiting_approval','unresolved')
                        and prior_record.get('recommended_verdict') is None
                        and prior_record.get('review', {}).get('status') == 'accepted'):
                    sources[path] = pinned
            if sources != pinned_sources:
                raise ValueError('Reviewed sources, campaign, or manual decisions changed. Generate a new preview.')
            if not manifest['files'].keys() <= (selected.keys() | removals | DERIVED):
                raise ValueError('Unexpected release manifest paths')
            for path, sha in manifest['files'].items():
                target = location(tree, path)
                if sha is None:
                    if path not in removals:
                        raise ValueError(f'Unreviewed deletion: {path}')
                    target.unlink()
                    continue
                if not SHA.fullmatch(sha):
                    raise ValueError('Invalid preview blob reference')
                raw = read(private, f'blobs/{sha}')
                if digest(raw) != sha or path in selected and selected[path] != sha:
                    raise ValueError(f'Preview bytes changed: {path}')
                write(target, raw)
            stage(tree, manifest['files'])
            if git(tree, 'write-tree').stdout.decode().strip() != manifest['tree']:
                raise ValueError('Approved Git tree differs from preview')
            if not manifest['files'] and not bootstrap:
                return original, 'No new release for this Singapore date.'
            if manifest['files']:
                # Freeze the Git commit bytes so a network retry sends the identical commit.
                if prior:
                    commit_raw = read(private, f'commit_objects/{token}')
                    commit = git(tree, 'hash-object', '-t', 'commit', '-w', '--stdin', data=commit_raw).stdout.decode().strip()
                    if commit != prior['commit']:
                        raise ValueError('Stored commit mismatches the approval receipt')
                else:
                    subject = ('Refresh Pages progress timestamp' if manifest.get('timestamp_only')
                               else 'Publish reviewed preparation results')
                    commit = git(tree, 'commit-tree', manifest['tree'], '-p', parent,
                                 '-m', f"{subject} for {manifest['release_day']}").stdout.decode().strip()
                    commit_raw = git(tree, 'cat-file', 'commit', commit).stdout
                    write(location(private, f'commit_objects/{token}'), commit_raw)
                if (git(tree, 'rev-parse', commit + '^{tree}').stdout.decode().strip() != manifest['tree']
                        or git(tree, 'rev-list', '-1', '--parents', commit).stdout.decode().split() != [commit, parent]):
                    raise ValueError('Release commit has the wrong tree or parent')
            else:
                commit = parent
            if not ancestor(tree, original, commit):
                raise ValueError('Release would rewrite main history')
            write(location(private, completed_path), encoded({'commit': commit, 'preview': token}))
            git(tree, 'push', '--porcelain', '--force-with-lease=refs/heads/main:' + original,
                remote, commit + ':refs/heads/main')
            if remote_main(tree, remote) != commit:
                raise ValueError('GitHub main changed after push; inspect the branch before retrying')
            write(location(private, completed_path), encoded({'commit': commit, 'preview': token, 'pushed': True}))
    return commit, sync_checkout(root, remote, commit) if sync else 'Published.'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=PROJECT, help='Research checkout (default: this repository)')
    sub = parser.add_subparsers(dest='command', required=True)
    start = sub.add_parser('preview', help='Build an isolated preview of the daily release')
    start.add_argument('--notify', action='store_true', help='Notify the local desktop when an approval is pending')
    start.add_argument('--publish-timestamp-only', action='store_true',
                       help='Publish when the only change is a later updated_at in site/progress.json')
    sub.add_parser('pending', help='Read the latest saved preview, including resulting cohort counts, offline')
    start.add_argument('--include-commit', help='Full reviewed bootstrap commit directly above origin/main')
    release = sub.add_parser('approve', help='Approve the exact preview and push it to origin/main')
    release.add_argument('digest', help='The full SHA-256 printed by preview')
    release.add_argument('--no-sync', action='store_true', help='Leave the local main branch in place after publishing')
    args = parser.parse_args()
    try:
        root = args.root.resolve()
        if args.command in ('preview', 'pending'):
            private = location(preparation_paths.scratch(root), PRIVATE)
            if args.command == 'preview':
                token, p = preview(root, args.include_commit)
                if args.publish_timestamp_only and p['timestamp_only']:
                    approve(root, token)
            else:
                token = json.loads(read(private, 'latest.json'))['preview']
                p = load_manifest(private, token)
            receipt_path = f'commits/{token}.json'
            receipt = json.loads(read(private, receipt_path)) if location(private, receipt_path).is_file() else {}
            published = receipt.get('commit') if receipt.get('pushed') else None
            print(json.dumps({'preview': token, 'date': p['release_day'], 'origin_main': p['origin_main'],
                              'published_commit': published, 'timestamp_only': p.get('timestamp_only'),
                              'bootstrap_files': p['bootstrap_files'], 'files': sorted(p['files']),
                              'preparations': p['preparations'], 'diff': str(location(private, f"diffs/{p['diff_sha256']}.patch")),
                              'verdict_changes': p['verdict_changes'], 'preserved_manual_decisions': p['preserved_manual_decisions'],
                              'resulting_counts': p.get('counts'),
                              'receipt': str(location(private, f'previews/{token}.json'))}, indent=2))
            if args.command == 'preview' and args.notify and not published and (p['files'] or p['bootstrap_files']):
                notify = shutil.which('notify-send')
                if notify and os.environ.get('DBUS_SESSION_BUS_ADDRESS'):
                    try:
                        subprocess.run([notify, 'Accounting reproduction progress is ready for review',
                                        'Inspect the daily release with scripts/preparation_publish.py pending.'],
                                       timeout=5, check=False, capture_output=True)
                    except (OSError, subprocess.TimeoutExpired):
                        pass  # The on-disk preview also serves headless installations.
        else:
            commit, info = approve(root, args.digest, not args.no_sync)
            print(commit, info)
    except (ValueError, OSError, KeyError, TypeError) as error:
        parser.exit(1, f'{error}\n')


if __name__ == '__main__':
    main()
