"""Bind prepared reproduction assignments and accepted outputs to a reviewed source record."""
import ctypes
import errno
import fcntl
import os
from pathlib import Path
import shutil

from scripts import preparation_paths as paths
from scripts import publication as pub


ROUTE = 'prepared_reconstruction'
MAX_FILE_ARGUMENTS = 256
INPUT_LIST = 'ACCTREPL_INPUT_LIST'


def record_path(paper_id):
    return f'output/preparations/records/{paper_id}.json'


def current(root, paper_id, expected=None):
    from scripts.preparation_record import load_prepared
    path = pub.inside(root, record_path(paper_id))
    before = pub.sha(path)
    if expected is not None and before != expected:
        raise ValueError(f'Frozen preparation changed for {paper_id}')
    report = load_prepared(root, paper_id, with_data=True)
    for name in ('model', 'sample', 'feasibility'):
        reference = report['provenance'][name]
        if pub.sha(pub.inside(root, reference['path'])) != reference['sha256']:
            raise ValueError(f'Current {name} differs from the reviewed preparation for {paper_id}')
    if pub.sha(path) != before:
        raise ValueError(f'Preparation changed while verifying {paper_id}')
    return report, before


def validate_fit_inputs(fits, report):
    allowed = {item['id'] for _, item in assigned_inputs(report)}
    data = {item['id'] for item in report['inputs'] if item['role'] in ('observations', 'identifiers')}
    required = {}
    for item in report['requirements']:
        sources = set(item['input_ids'])
        required[item['id']] = (sources & data) or sources
    scopes = {(f['model_id'], f['result_set_id']): f['requirement_ids'] for f in report['fits']}
    for fit in fits:
        used = fit.get('input_ids')
        if (not isinstance(used, list) or any(not isinstance(key, str) or key not in allowed for key in used)
                or len(set(used)) != len(used) or (not used and not fit.get('blocked_reason'))):
            raise ValueError(f"Declare the verified preparation input IDs used for fit {fit['model_id']}")
        key = (fit['model_id'], fit['result_set_id'])
        if key not in scopes:
            raise ValueError(f'Fit lies outside preparation coverage: {key}')
        if not fit.get('blocked_reason'):
            groups = [required[rid] for rid in scopes[key]]
            if any(not group.intersection(used) for group in groups) or (set(used) & data) - set.union(*groups):
                raise ValueError(f'Fit inputs must match its prepared requirements: {key}')


def used_deposit(fits, inputs):
    deposit = {i['id'] for i in inputs if i['kind'] == 'author_deposit' and i['role'] in ('observations', 'identifiers')}
    return any(deposit.intersection(fit['input_ids']) for fit in fits if fit['execution_status'] == 'executed')


def assigned_inputs(record):
    """Retain original input ordinals for requirements of assigned regression fits."""
    required = {rid for fit in record['fits'] for rid in fit['requirement_ids']}
    inputs = {iid for req in record['requirements'] if req['id'] in required for iid in req['input_ids']}
    for i, item in enumerate(record['inputs'], 1):
        if item['id'] in inputs:
            yield i, item


def check_file(path, item, verified):
    stat = pub.safe_regular(path).stat()
    identity = (stat.st_dev, stat.st_ino, stat.st_size, stat.st_mtime_ns)
    if stat.st_size != item['bytes']:
        raise ValueError(f"Missing or changed input: {item['id']}")
    if identity not in verified:
        verified[identity] = pub.sha(path)
    if verified[identity] != item['sha256']:
        raise ValueError(f"Missing or changed input: {item['id']}")


def stage_file(source, staged, item, verified):
    staged.parent.mkdir(parents=True, exist_ok=True)
    try:
        os.link(source, staged, follow_symlinks=False)
    except OSError as exc:
        if exc.errno not in (errno.EXDEV, errno.EPERM, errno.EOPNOTSUPP, errno.EMLINK):
            raise
        with source.open('rb') as src, staged.open('xb') as dst:
            shutil.copyfileobj(src, dst, length=1024 * 1024)
            dst.flush()
            os.fsync(dst.fileno())
    check_file(staged, item, verified)


def rename_new(source, destination):
    """Install within one filesystem without replacing a conflicting file."""
    rename = getattr(ctypes.CDLL(None, use_errno=True), 'renameat2', None)
    if rename is not None:
        if rename(-100, os.fsencode(source), -100, os.fsencode(destination), 1) == 0:  # RENAME_NOREPLACE
            return
        code = ctypes.get_errno()
        if code not in (errno.ENOSYS, errno.EINVAL, errno.EOPNOTSUPP):
            raise OSError(code, os.strerror(code), str(destination))
    # The acquisition lease serializes older filesystems without RENAME_NOREPLACE.
    if destination.exists() or destination.is_symlink():
        raise FileExistsError(destination)
    source.rename(destination)


def handoff(root, record, fingerprint):
    """Promote downloaded files and extracted deposit members needed by the assigned fits."""
    from scripts.preparation_record import staged_paper_id
    pid = record['paper_id']
    files = {}
    for _, item in assigned_inputs(record):
        if not staged_paper_id(item):
            continue
        locations = paths.file_locations(root, pid, item['locator']['path'])
        previous = files.setdefault(locations, item)
        if (previous['sha256'], previous['bytes']) != (item['sha256'], item['bytes']):
            raise ValueError('Conflicting preparation records for the same input path')
    if not files:
        return
    lock = pub.inside(paths.transfers(root), f'acquisition/{pid}/lock')
    stage = pub.inside(root, (paths.HANDOFF_DATA/'.handoff'/pid).as_posix())
    package = pub.inside(root, (paths.HANDOFF_DATA/pid).as_posix())
    lock.parent.mkdir(parents=True, exist_ok=True)
    with lock.open('a') as stream:
        fcntl.flock(stream, fcntl.LOCK_EX)
        report_path = pub.inside(root, record_path(pid))
        if pub.sha(report_path) != fingerprint:
            raise ValueError('Preparation changed before handoff')
        finals = {locations[0] for locations in files}
        verified = {}
        missing = []
        for locations, item in files.items():
            final, cached, legacy = locations
            if not any(p.exists() for p in locations):
                raise ValueError(f"Missing or changed input: {item['id']}")
            for p in locations:
                if p.exists():
                    check_file(p, item, verified)
            if any(p in finals or p.exists() and not p.is_dir() for p in final.parents):
                raise ValueError('Prepared input destination has a non-directory parent')
            if not final.exists():
                staged = stage / final.relative_to(package)
                missing.append((cached if cached.exists() else legacy, staged, final, item))

        # A previous interruption can leave only this paper's private staging directory.
        if stage.exists():
            shutil.rmtree(stage)
        installed = []
        created_dirs = set()
        new_package = False
        try:
            if missing:
                stage.mkdir(mode=0o700, parents=True)
            for source, staged, final, item in missing:
                stage_file(source, staged, item, verified)
            if missing and not package.exists():
                rename_new(stage, package)
                new_package = True
            else:
                # A preexisting full/partial handoff can contain other accepted inputs.
                # Preserve them. Only names created during this transaction are rolled back.
                for _, staged, final, _ in missing:
                    created_dirs.update(parent for parent in final.parents if not parent.exists())
                    final.parent.mkdir(parents=True, exist_ok=True)
                    rename_new(staged, final)
                    installed.append(final)
            for (final, cached, legacy), item in files.items():
                check_file(final, item, verified)
                for source in (cached, legacy):
                    if source.exists():
                        check_file(source, item, verified)
            # Persist the new directory entries before releasing the accepted sources.
            directories = {p for final in finals for p in final.parents if p.is_relative_to(root)}
            for directory in sorted(directories, key=lambda path: len(path.parts), reverse=True):
                descriptor = os.open(directory, os.O_RDONLY | os.O_DIRECTORY)
                try:
                    os.fsync(descriptor)
                finally:
                    os.close(descriptor)
            if pub.sha(report_path) != fingerprint:
                raise ValueError('Preparation changed during handoff')
        except BaseException:
            if new_package:
                package.rename(stage)
            for path in reversed(installed):
                path.unlink()
            for directory in sorted(created_dirs, key=lambda path: len(path.parts), reverse=True):
                if directory.exists():
                    directory.rmdir()
            raise
        finally:
            if stage.exists():
                shutil.rmtree(stage)

        # All final files match. A retry can finish cleanup after any interruption.
        for _, cached, legacy in files:
            cached.unlink(missing_ok=True)
            legacy.unlink(missing_ok=True)


def _assigned_root(root, record, name):
    """Verify a named operator prefix against its assigned, reviewed file."""
    from scripts.preparation_record import read, resolve_input
    for _, item in assigned_inputs(record):
        if (item.get('locator') or {}).get('prefix') != name:
            continue
        file = resolve_input(root, item, record['paper_id'])
        configured = Path(read(paths.prefix_map(root))[name]).resolve()
        if not configured.is_dir() or configured == Path(configured.anchor):
            raise ValueError(f'{name} must identify an existing data directory')
        if name != 'ACCTREPL_SAS_ROOT' and not file.is_file():
            raise ValueError(f'Missing assigned filing for {name}')
        supplied = os.environ.get(name)
        if supplied and Path(supplied).resolve() != configured:
            raise ValueError(f'{name} differs from the reviewed preparation prefix map')
        return str(configured)
    return None


def sas_root(root, record):
    return _assigned_root(root, record, 'ACCTREPL_SAS_ROOT')


def filing_roots(root, record):
    """Resolve only recognized filing prefixes represented by actual assigned inputs."""
    names = ('ACCTREPL_LM10X', 'ACCTREPL_SEC_RAW', 'ACCTREPL_SEC_PARSED')
    return {name: path for name in names if (path := _assigned_root(root, record, name))}


def file_resources(root, record):
    """Expose only assigned resources. Staged inputs must be at their handoff destination."""
    from scripts.preparation_record import resolve_input, staged_paper_id
    variables = {}
    local_versions = {}
    for i, item in assigned_inputs(record):
        file = resolve_input(root, item, record['paper_id'])
        if file is None:
            continue
        if staged_paper_id(item):
            final, _, _ = paths.file_locations(root, record['paper_id'], item['locator']['path'])
            if file != final or not final.is_file():
                raise ValueError(f"Run reproduction prepare to hand off {item['id']}")
        name = f'ACCTREPL_INPUT_{i}'
        variables[name] = str(file)
        if not item.get('sha256'):
            stat = file.stat()
            local_versions[item['id']] = {'size': stat.st_size, 'mtime_ns': stat.st_mtime_ns}
    return variables, local_versions


def file_bindings(record):
    """Describe the SAS interface without putting a path to each filing on the command line."""
    files = [(i, item) for i, item in assigned_inputs(record)
             if item['locator'] and 'resource_id' not in item['locator']]
    result = {}
    direct = files
    if len(files) > MAX_FILE_ARGUMENTS:
        result['prepared_file_list'] = dict(variable=INPUT_LIST, count=len(files),
                                            columns=['ordinal', 'input_id', 'filename'])
        direct = [(i, item) for i, item in files if item['kind'] != 'public_download'][:MAX_FILE_ARGUMENTS]
    result['prepared_file_variables'] = {item['id']: f'ACCTREPL_INPUT_{i}' for i, item in direct}
    return result


def sas_file_arguments(root, record, runtime):
    """Materialize the verified input list in the private runtime only for large assignments."""
    variables, _ = file_resources(root, record)
    bindings = file_bindings(record)
    if 'prepared_file_list' not in bindings:
        return variables
    direct = {name: variables[name] for name in bindings['prepared_file_variables'].values()}
    listing = pub.inside(runtime, 'prepared-files.tsv')
    with listing.open('x', encoding='utf-8', newline='') as stream:
        os.fchmod(stream.fileno(), 0o600)
        stream.write('\t'.join(bindings['prepared_file_list']['columns']) + '\n')
        for i, item in assigned_inputs(record):
            name = f'ACCTREPL_INPUT_{i}'
            if name in variables:
                path = variables[name]
                if any(ch in path for ch in ('\t', '\r', '\n')):
                    raise ValueError(f"Unsupported control character in filename for {item['id']}")
                stream.write(f"{i}\t{item['id']}\t{path}\n")
    direct[INPUT_LIST] = str(listing)
    return direct


def verify_snapshot(root, folder, work, *, with_data=False, outcome=None):
    """Check the accepted attempt's exact copy even if its current preparation is superseded."""
    import json
    from scripts.preparation_record import validate_record
    paper_id = work['paper_id']
    snapshot = pub.safe_regular(Path(folder) / 'preparation.json')
    report = json.loads(snapshot.read_bytes())
    if (work.get('route') != ROUTE or work.get('preparation_path') != record_path(paper_id)
            or work.get('preparation_sha256') != pub.sha(snapshot)
            or report['paper_id'] != paper_id or report.get('package_id') != work.get('package_id')
            or report['status'] != 'prepared' or report['review']['status'] != 'accepted'
            or work['expected_scopes'] != report['fits']):
        raise ValueError(f'Invalid frozen preparation or fit coverage for {paper_id}')
    validate_record(root, report, with_data=with_data, required_only=True)
    if with_data:
        file_resources(root, report)
    if outcome is not None:
        fits = outcome['fits']
        validate_fit_inputs(fits, report)
        keys = [(f['model_id'], f['result_set_id']) for f in fits]
        expected = {(f['model_id'], f['result_set_id']) for f in report['fits']}
        if (set(keys) != expected or len(keys) != len(expected) or outcome.get('route') != ROUTE
                or outcome.get('package_id') != report.get('package_id')
                or outcome.get('used_deposited_observations') is not used_deposit(fits, report['inputs'])):
            raise ValueError(f'Outcome disagrees with preparation coverage for {paper_id}')
    return report
