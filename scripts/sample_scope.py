"""Eligibility checks at the sample and model stages for both research workflows."""
import json
from pathlib import Path
import re


FLAG = 'uses_archival_data'


def excluded(record, *, exported=False):
    """An N/A file has one boolean. A JSONL row also carries its filename ID."""
    if record is None or FLAG not in record:
        return False  # Legacy and standalone inputs may predate screening.
    value = record[FLAG]
    if type(value) is not bool:
        raise ValueError(f'{FLAG} must be a boolean')
    if value:
        return False
    allowed = {FLAG, 'paper_id'} if exported else {FLAG}
    if set(record) != allowed:
        raise ValueError('An N/A sample must contain only the archival flag')
    return True


def _record(root, paper_id, workflow):
    if not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9_.-]*', paper_id):
        raise ValueError('Invalid paper ID')
    path = Path(root).resolve() / 'output' / workflow / 'records' / (paper_id + '.json')
    if path.resolve() != path:
        raise ValueError(f'Expected a plain {workflow} file')
    if not path.is_file():
        return None
    record = json.loads(path.read_bytes())
    if not isinstance(record, dict):
        raise ValueError(f'Expected an object for {workflow} record {paper_id}')
    if workflow == 'samples' and excluded(record):
        return record
    if record.get('paper_id') != paper_id:
        raise ValueError(f'{workflow} record does not match {paper_id}')
    return record


def sample(root, paper_id):
    return _record(root, paper_id, 'samples')


def no_regression(record):
    """An affirmative extraction finding is distinct from an absent or unreadable input."""
    if record is None or record.get('status') != 'no_baseline_regression':
        return False
    if record.get('models') != []:
        raise ValueError('A no-baseline model placeholder requires an empty models list')
    return True


def screened_out(root, paper_id):
    return excluded(sample(root, paper_id)) or no_regression(_record(root, paper_id, 'models'))


def require_sample(root, paper_id):
    record = sample(root, paper_id)
    if excluded(record):
        raise ValueError(f'{paper_id}: N/A, outside study scope. Stop after sample screening.')
    if record and record.get('status') == 'text_unavailable':
        raise ValueError(f'{paper_id}: review the unavailable paper before continuing')


def require_paper(root, paper_id):
    require_sample(root, paper_id)
    record = _record(root, paper_id, 'models')
    if no_regression(record):
        raise ValueError(f'{paper_id}: N/A, no baseline regression. Stop after model extraction.')
    if record and (record.get('status') == 'text_unavailable' or record.get('models') == []):
        raise ValueError(f'{paper_id}: review the incomplete model extraction before continuing')


def package_papers(root, package_id):
    catalog = Path(root) / 'docs/papers.jsonl'
    if catalog.is_file():
        with catalog.open(encoding='utf-8') as rows:
            for line in rows:
                if line.strip():
                    row = json.loads(line)
                    if any(p['package_id'] == package_id for p in row.get('jar_packages', [])):
                        yield row['paper_id']


def require_package(root, package_id):
    for paper_id in package_papers(root, package_id):
        require_paper(root, paper_id)


def check_retirement(root, paper_id, *, keep_model=False):
    """Preserve the extraction that identifies the stopping point."""
    output = Path(root) / 'output'
    records = ['feasibility_reproduction', 'preparations']
    if not keep_model:
        records.append('models')
    targets = [output / name / 'records' / (paper_id + '.json')
               for name in records]
    targets.extend(output / name / 'packages' / paper_id for name in ('reproductions', 'replications'))
    targets.append(output / 'feasibility_reproduction/reviews' / (paper_id + '.json'))
    if not keep_model:
        targets.extend(Path(root) / 'papers/extraction_snapshots' / name / paper_id
                       for name in ('samples', 'models'))
    catalog = Path(root) / 'docs/papers.jsonl'
    if catalog.is_file():
        with catalog.open(encoding='utf-8') as rows:
            for row in map(json.loads, filter(str.strip, rows)):
                if row['paper_id'] == paper_id:
                    for package in row.get('jar_packages', []):
                        targets.extend(output / name / 'packages' / package['package_id']
                                       for name in ('feasibility_execution', 'executions'))
                        targets.append(output / 'feasibility_execution/reviews' /
                                       (package['package_id'] + '.json'))
    if any(path.exists() for path in targets):
        raise ValueError(f'{paper_id}: archive downstream results before publishing the N/A decision')
