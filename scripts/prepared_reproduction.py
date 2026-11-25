"""Bind prepared reproduction assignments and accepted outputs to a reviewed source record."""
from pathlib import Path

from scripts import publication as pub


ROUTE = 'prepared_reconstruction'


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
    allowed = {item['id'] for item in report['inputs']}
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


def file_resources(root, record):
    """Expose stable SAS input names and detect changes to local files without content pins."""
    from scripts.preparation_record import resolve_input
    variables = {}
    local_versions = {}
    for i, item in enumerate(record['inputs'], 1):
        file = resolve_input(root, item)
        if file is None:
            continue
        name = f'ACCTREPL_INPUT_{i}'
        variables[name] = str(file)
        if not item.get('sha256'):
            stat = file.stat()
            local_versions[item['id']] = {'size': stat.st_size, 'mtime_ns': stat.st_mtime_ns}
    return variables, local_versions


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
    validate_record(root, report, with_data=with_data)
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
