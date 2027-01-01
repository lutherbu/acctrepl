#!/usr/bin/env python3
"""Create, validate and accept a portable per-paper preparation handoff."""
import argparse
from functools import lru_cache
import importlib.util
import json
from pathlib import Path
import re
import sys
from urllib.parse import urlsplit, parse_qsl

PROJECT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT))
from scripts import publication as pub
from scripts import preparation_paths as paths
from scripts.sample_scope import require_paper
from scripts.frozen_extractions import find_extraction
from scripts.pinned_records import pinned_as
from scripts.preparation_release_files import validate_public_file
from scripts.rebuild_indexes import encoded
from scripts.update_paper_catalog import read_jsonl, _atomic_write

SKILL = Path('skills/prepare-reproduction-data')
RECORDS = Path('output/preparations/records')


def read(path):
    return json.loads(Path(path).read_bytes())


@lru_cache(maxsize=8)
def validator(schema_bytes):
    from jsonschema import Draft202012Validator, FormatChecker
    schema = json.loads(schema_bytes)
    Draft202012Validator.check_schema(schema)
    return Draft202012Validator(schema, format_checker=FormatChecker())


def catalog_row(root, pid):
    if not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9_.-]*', pid):
        raise ValueError('Invalid paper ID')
    for row in read_jsonl(root / 'docs/papers.jsonl'):
        if row['paper_id'] == pid:
            return row
    raise ValueError(f'Paper is absent from catalog: {pid}')


def expected_pairs(models):
    return [(m['model_id'], fit['result_set_id'] if fit else None)
            for m in models if m['model_role'] == 'baseline'
            for fit in (m.get('result_sets') or [None])]


def skill_manifest(folder):
    return {p.relative_to(folder).as_posix(): pub.sha(p) for p in sorted(folder.rglob('*'))
            if p.is_file() and '__pycache__' not in p.parts and p.suffix != '.pyc'}


def directory_digest(folder):
    return pub.byte_hash(encoded(skill_manifest(folder)))


def skill_digest(root, pid=None):
    if pid:
        job = pub.inside(paths.campaign(root), f'jobs/{pid}')
        state = job / 'state.json'
        active = read(state).get('active_job') if state.is_file() else None
        if active:
            frozen = pub.inside(job, active)
            assignment = read(frozen / 'assignment.json')
            if assignment['paper']['paper_id'] != pid:
                raise ValueError('Frozen skill belongs to another paper')
            pins = {Path(name).relative_to(SKILL).as_posix(): sha
                    for name, sha in sorted(assignment['skill_hashes'].items())}
            checksum = directory_digest(frozen / 'skill')
            if checksum != pub.byte_hash(encoded(pins)):
                raise ValueError('The skill assigned to this worker has changed')
            return checksum
    return directory_digest(root / SKILL)


def template(root, pid, cohort=None):
    root = Path(root).resolve()
    require_paper(root, pid)
    row = catalog_row(root, pid)
    if not cohort:
        from scripts.site_progress import preparation_selection
        queue = paths.campaign(root) / 'queue.json'
        rows = read(queue)['papers'] if queue.is_file() else preparation_selection(root)
        cohorts = {r['cohort'] for r in rows if r['paper_id'] == pid}
        if len(cohorts) != 1:
            raise ValueError('Supply --cohort for a paper outside the frozen selection or with two routes')
        cohort = cohorts.pop()
    packages = row['jar_packages']
    if cohort == 'jar' and len(packages) != 1:
        raise ValueError('Expected one matching JAR deposit')
    pkg = packages[0]['package_id'] if cohort == 'jar' else None
    field = 'feasibility_execution_path' if cohort == 'jar' else 'feasibility_reproduction_path'
    locations = dict(sample=row['sample_path'], model=row['model_path'], feasibility=row[field])
    model = read(root / locations['model'])
    assessment = read(root / locations['feasibility'])
    proof = {name: {'path': path, 'sha256': pub.sha(pub.inside(root, path))}
             for name, path in locations.items()}
    for name in ('reading', 'pdf'):
        ref = model['source_inputs'][name]
        if pub.sha(pub.inside(root, ref['path'])) != ref['sha256']:
            raise ValueError(f'Mismatched {name} input')
        proof[name] = {k: ref[k] for k in ('path', 'sha256')}
    proof['skill_sha256'] = skill_digest(root, pid)
    pairs = expected_pairs(model['models'])
    fit_map = {}
    if cohort == 'cited':
        fit_map = {(f['model_id'], f['result_set_id']): f['requirement_ids'] for f in assessment['assessments']}
        if set(fit_map) != set(pairs):
            raise ValueError('Current baseline fits differ from the reproduction assessment')
    requirements = []
    for r in assessment['requirements']:
        rid = r.get('requirement_id') or r['id']
        coverage = r.get('required_coverage', {})
        requirements.append(dict(id=rid, description=r['description'], fields=[], identifiers=[],
                                 coverage=coverage.get('detail') or 'Determine original-period coverage from the paper.',
                                 status='unresolved', input_ids=[], evidence=[f"{locations['feasibility']}#{rid}"]))
    from scripts import feasibility_review
    issues = []
    review = feasibility_review.load(root, pid, pkg)
    if review:
        note = feasibility_review.locations(pid, pkg)[1]
        if review['basis'] == 'preparation':
            # Carry forward the reviewed fit scope, including corrected mappings and
            # baseline-only JAR inputs. A new worker must verify every source again.
            evidence = review['evidence']
            if any(evidence[key + '_sha256'] != proof[key]['sha256'] for key in ('sample', 'model')):
                raise ValueError('Recheck the feasibility review against the current extractions')
            prior = read(pub.inside(root, evidence['preparation']))
            fit_map = {(f['model_id'], f['result_set_id']): f['requirement_ids'] for f in prior['fits']}
            if set(fit_map) != set(pairs):
                raise ValueError('Recheck the feasibility review against the current baseline fits')
            requirements = [dict(r, status='unresolved', input_ids=[]) for r in prior['requirements']]
            if cohort == 'cited':
                issues.extend(i for i in prior['issues'] if i['code'] == 'design_note' and
                              any(e.startswith(locations['feasibility'] + '#/assessments/')
                                  for e in i['evidence']))
        issues.append(dict(code='design_note',
                           requirement_ids=sorted(i for c in review['checks'] for i in c['requirement_ids']),
                           evidence=[note],
                           description='Check the feasibility review and its definition alternatives. '
                                       + review['coverage_check']))
    return dict(schema_version='1.0', paper_id=pid, package_id=pkg, cohort=cohort, status='unresolved',
                recommended_verdict=None, provenance=proof, inputs=[], issues=issues, requirements=requirements,
                fits=[dict(model_id=m, result_set_id=s, requirement_ids=fit_map.get((m, s), [])) for m, s in pairs],
                download_budget=acquisition().read_download_budget(root, pid),
                review=dict(status='pending', reviewer=None, notes=[]))


def staged_paper_id(item):
    """Identify a downloaded file or extracted deposit member by its portable locator."""
    loc = item['locator'] or {}
    if 'path' not in loc or item['kind'] not in ('public_download', 'author_deposit'):
        return None
    rel = Path(pub.relative(loc['path']))
    for base in (paths.LEGACY_DATA, paths.HANDOFF_DATA):
        if rel != base and rel.is_relative_to(base):
            return paths.paper_id(rel.relative_to(base).parts[0])
    if item['kind'] == 'public_download':
        raise ValueError('Public download locator must belong to this paper')
    return None


def resolve_input(root, item, paper_id=None):
    """Return a readable file locator or None for a logical database resource."""
    root = Path(root).resolve()
    loc = item['locator']
    if loc is None or 'resource_id' in loc:
        return None
    if 'path' in loc:
        staged = staged_paper_id(item)
        if staged:
            return paths.locate(root, paper_id or staged, loc['path'])
        return pub.inside(root, loc['path'])
    mapping = read(paths.prefix_map(root))
    if loc['prefix'] not in mapping:
        raise ValueError(f"Unconfigured local data prefix: {loc['prefix']}")
    base = Path(mapping[loc['prefix']])
    if not base.is_absolute() or base == Path(base.anchor):
        raise ValueError('Configure the prefix as a specific absolute data directory')
    relative = pub.relative(loc['relative_path'])
    candidate = (base / relative).resolve()
    if not candidate.is_relative_to(base.resolve()) or candidate == base.resolve():
        raise ValueError('File escapes configured data prefix')
    return candidate


def clean_url(value):
    uri = urlsplit(value)
    private_query = re.compile(r'(token|secret|signature|password|credential|api[_-]?key|^key$|^sig$)', re.I)
    if (uri.scheme not in ('http', 'https') or not uri.hostname or uri.username is not None
            or uri.password is not None or uri.hostname in {'localhost', '127.0.0.1', '::1'}
            or any(private_query.search(key) for key, _ in parse_qsl(uri.query, keep_blank_values=True))):
        raise ValueError('Record a public URL without credentials or signed query parameters')


def check_public_text(record):
    encoded_text = json.dumps(record, ensure_ascii=False)
    if re.search(r'(?<![\w./])/(?:home|mnt|storage|usr|opt|tmp|Users|sastmp)/|(?i:[a-z]:\\\\)|(?i:BEGIN [A-Z ]*PRIVATE KEY)|(?i:postgres(?:ql)?://)', encoded_text):
        raise ValueError('Private filesystem path or connection detail in public preparation record')
    if re.search(r'(?<![\w.-])(?:\.local/|candidate_search/|\.ssh/|output/preparations/map\.json)', encoded_text):
        raise ValueError('Keep private campaign and installation paths out of the public record')
    for url in re.findall(r'https?://[^\s"<>]+', encoded_text):
        clean_url(url.rstrip('.,;)'))


def unique(items, what):
    result = {v['id']: v for v in items}
    if len(result) != len(items):
        raise ValueError(f'Repeated {what} ID')
    return result


class DraftCorrectionNeeded(ValueError):
    """The worker can correct its draft while the pinned source records stay intact."""


def check_assessed_requirements(root, record, assessment, *, with_data):
    original = {(a['model_id'], a['result_set_id']): (i, a['requirement_ids'])
                for i, a in enumerate(assessment['assessments'])}
    source = record['provenance']
    reading_path = source['reading']['path']
    page_ref = re.compile(re.escape(reading_path) + r'#page=([1-9][0-9]{0,4})')
    paper_pages = None
    for fit in record['fits']:
        key = fit['model_id'], fit['result_set_id']
        index, assessed = original[key]
        omitted = set(assessed) - set(fit['requirement_ids'])
        if not omitted:
            continue
        reference = f"{source['feasibility']['path']}#/assessments/{index}"
        documented = set()
        for note in record['issues']:
            if note['code'] != 'design_note' or reference not in note['evidence'] or not note['description'].strip():
                continue
            cited = {int(m[1]) for ref in note['evidence'] if (m := page_ref.fullmatch(ref))}
            if not cited:
                continue
            if with_data:
                if paper_pages is None:
                    reading = read(pub.inside(root, reading_path))
                    paper_pages = {page['page'] for page in reading['pages']}
                if not cited <= paper_pages:
                    raise DraftCorrectionNeeded(f'Scope correction for {key} cites an absent paper page')
            specified = set(note['requirement_ids'])
            if specified <= omitted:
                documented.update(specified)
        missing = omitted - documented
        if missing:
            raise DraftCorrectionNeeded(
                f'Fit {key} omits assessed requirements {sorted(missing)}. Include each applicable ID. '
                f'For an input outside this fit, explain the scope in a design_note naming its omitted IDs '
                f'and cite both {reference} and {reading_path}#page=NUMBER in evidence.')


def validate_record(root, record, *, with_data=False, required_only=False):
    root = Path(root).resolve()
    check = validator((root / SKILL / 'references/output.schema.json').read_bytes())
    errors = list(check.iter_errors(record))
    if errors:
        e = errors[0]
        raise ValueError(f'{e.json_path}: {e.message}')
    pid = record['paper_id']
    require_paper(root, pid)
    try:
        check_public_text(record)
        validate_public_file((RECORDS / (pid + '.json')).as_posix(), encoded(record), paper_id=pid)
    except ValueError as exc:
        if record['review']['status'] == 'pending':
            raise DraftCorrectionNeeded(str(exc)) from exc
        raise
    row = catalog_row(root, pid)
    jar = record['cohort'] == 'jar'
    package = next((p for p in row['jar_packages'] if p['package_id'] == record['package_id']), None)
    if (jar and not package) or (not jar and (record['package_id'] is not None or 'top_100_cited' not in row['cohorts'])):
        raise ValueError('Preparation cohort or deposit does not match the paper')
    proof = record['provenance']
    source_docs = {}
    for key, workflow in [('sample','samples'),('model','models')]:
        ref = proof[key]
        if ref['path'] != row[key + '_path']:
            raise ValueError(f'Mismatched {key} record path')
        pin = find_extraction(root, workflow, pid, ref['sha256'])
        if pin is None:
            raise ValueError(f'Unavailable pinned {key} extraction')
        source_docs[key] = read(pin)
    feas = proof['feasibility']
    assessment_path = row['feasibility_execution_path' if jar else 'feasibility_reproduction_path']
    if feas['path'] != assessment_path or pinned_as(pub.sha(pub.inside(root, assessment_path))) != pinned_as(feas['sha256']):
        raise ValueError('Feasibility pin mismatch')
    for key in ('reading', 'pdf'):
        ref = proof[key]
        if ref != source_docs['model']['source_inputs'][key]:
            raise ValueError(f'{key} differs from the model source')
        if with_data and pub.sha(pub.inside(root, ref['path'])) != ref['sha256']:
            raise ValueError(f'Changed {key} file')
    fits = [(f['model_id'], f['result_set_id']) for f in record['fits']]
    if sorted(map(repr, fits)) != sorted(map(repr, expected_pairs(source_docs['model']['models']))):
        raise ValueError('The prepared fit list differs from the baseline model extraction')
    reqs = unique(record['requirements'], 'requirement')
    inputs = unique(record['inputs'], 'input')
    used_inputs = set()
    for fit in record['fits']:
        if not fit['requirement_ids'] or set(fit['requirement_ids']) - reqs.keys():
            raise ValueError(f"Missing requirement mapping for {fit['model_id']}")
    if not jar:
        assessment = read(pub.inside(root, assessment_path))
        check_assessed_requirements(root, record, assessment, with_data=with_data)
    linked = {rid for f in record['fits'] for rid in f['requirement_ids']}
    for req in reqs.values():
        if set(req['input_ids']) - inputs.keys():
            raise ValueError('Unknown requirement input')
        if req['status'] == 'verified' and (not req['input_ids'] or not req['evidence']):
            raise ValueError('Verified requirements need inputs and evidence')
        if req['id'] in linked and req['status'] == 'verified':
            used_inputs.update(req['input_ids'])
    for item in inputs.values():
        loc = item['locator']
        if item['id'] in used_inputs and (not loc or not item['evidence']):
            raise ValueError('Verified inputs need usable locators and evidence')
        if item['source_url']:
            clean_url(item['source_url'])
        if not loc:
            continue
        staged = staged_paper_id(item)
        if 'path' in loc:
            rel = Path(pub.relative(loc['path']))
            if staged:
                paths.file_tail(pid, loc['path'])
            if item['kind'] == 'public_download':
                if not item['source_url'] or not item['recipe']:
                    raise ValueError('Public data need a paper-local destination, source URL and recipe')
            elif item['kind'] != 'author_deposit' or not package or not (
                    staged or rel.is_relative_to(Path(package['directory_path']))):
                raise ValueError('Invalid paper-relative input path or source identity')
            if not item['sha256'] or not item['bytes']:
                raise ValueError('Acquired files must carry a nonzero byte count and SHA-256')
        elif item['kind'] != 'local_resource':
            raise ValueError('Only existing local resources use prefix or database locators')
        elif 'relative_path' in loc:
            pub.relative(loc['relative_path'])
        elif not re.fullmatch(r'[A-Za-z_][A-Za-z0-9_]*\.[A-Za-z_][A-Za-z0-9_]*', loc['table']):
            raise ValueError('Expected a schema-qualified table name')
        if with_data and (item['id'] in used_inputs or not required_only and staged):
            file = resolve_input(root, item, pid)
            if file is not None and (not file.is_file() or (item['bytes'] is not None and file.stat().st_size != item['bytes'])
                                     or (item['sha256'] and pub.sha(file) != item['sha256'])):
                raise ValueError(f"Missing or changed input: {item['id']}")
            if file is None and 'resource_id' in loc:
                catalog = read(root / 'output/feasibility_reproduction/resources/catalog.json')
                if not any(x['resource_id'] == loc['resource_id'] and x['kind'] == 'local_postgres' for x in catalog['resources']):
                    raise ValueError('Database resource is absent from the local catalog')
    for issue in record['issues']:
        if set(issue['requirement_ids']) - reqs.keys():
            raise ValueError('Unknown issue requirement')
    codes = {i['code'] for i in record['issues'] if linked.intersection(i['requirement_ids'])}
    status = record['status']
    recommendation = record['recommended_verdict']
    if status == 'prepared':
        if recommendation or any(reqs[r]['status'] != 'verified' for r in linked) or codes - {'design_note'}:
            raise ValueError('A prepared handoff requires all mandatory inputs verified')
    elif status == 'blocked':
        if recommendation != 'blocked' or not any(i['code']=='access_barrier' and
                any(r in linked and reqs[r]['status']=='blocked' for r in i['requirement_ids']) for i in record['issues']):
            raise ValueError('Blocked needs a documented mandatory access barrier')
    elif status == 'unresolved':
        if recommendation != ('undetermined' if 'evidence_gap' in codes else None) or not codes.intersection({'evidence_gap','temporary_failure'}):
            raise ValueError('Unresolved needs an evidence gap or a temporary operational failure')
    elif recommendation is not None or 'budget' not in codes:
        raise ValueError('Awaiting approval requires a budget issue')
    budget = record['download_budget']
    approval = budget['approval'] or {}
    time_cap = approval.get('max_seconds', budget['limit_seconds'])
    if status == 'prepared' and (budget['estimated_bytes'] is None
            or max(budget['actual_bytes'], budget['estimated_bytes']) > approval.get('max_bytes', budget['limit_bytes'])
            or (time_cap and (budget['estimated_seconds'] is None
                              or max(budget['actual_seconds'], budget['estimated_seconds']) > time_cap))):
        raise ValueError('Prepared inputs exceed the known acquisition bounds')
    review = record['review']
    if (review['status'] == 'accepted') != bool(review['reviewer']):
        raise ValueError('Inconsistent review identity')
    return record


@lru_cache(maxsize=1)
def acquisition():
    script = PROJECT / SKILL / 'scripts/acquire.py'
    spec = importlib.util.spec_from_file_location('preparation_acquisition', script)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def verify_acquisition(root, record):
    """Verify local transfer accounting while accepting a draft on its originating installation."""
    pid = record['paper_id']
    downloaded = [i for i in record['inputs']
                  if i['kind'] == 'public_download' and (i['locator'] or {}).get('path')]
    helper = acquisition()
    budget = helper.read_download_budget(root, pid, local_only=record['status'] == 'prepared' and not downloaded)
    legacy_local = ((record['download_budget']['limit_bytes'], record['download_budget']['limit_seconds'])
                    == helper.LEGACY_LIMITS and not (paths.transfers(root)/'acquisition'/pid/'usage.sqlite3').exists())
    for field, value in budget.items():
        if legacy_local and field in ('limit_bytes', 'limit_seconds'):
            continue  # Older zero-transfer records had the former default limits and no ledger.
        if field != 'basis' and record['download_budget'][field] != value:
            raise ValueError(f'Download budget {field} differs from the paper acquisition ledger')
    for item in downloaded:
        if not helper.accepted_file(root, pid, item['locator']['path'], item['sha256'], item['bytes']):
            raise ValueError(f"Public input lacks its matching acquisition receipt: {item['id']}")


class DraftSkillMismatch(DraftCorrectionNeeded):
    """The assigned skill is intact but the worker supplied the wrong provenance digest."""


def verify_assigned_skill(root, record):
    pid = record['paper_id']
    state = pub.inside(paths.campaign(root), f'jobs/{pid}/state.json')
    if state.is_file() and read(state).get('active_job'):
        expected = skill_digest(root, pid)
        if record['provenance']['skill_sha256'] != expected:
            raise DraftSkillMismatch(
                f"Use {expected} for provenance.skill_sha256. The paper's template computes it "
                "from all files in the assigned skill directory.")


def validate_for_review(root, record):
    validate_record(root, record, with_data=True)
    verify_acquisition(root, record)
    verify_assigned_skill(root, record)
    return record


def load_prepared(root, paper_id, *, with_data=True):
    root = Path(root).resolve()
    path = pub.inside(root, (RECORDS / (paper_id + '.json')).as_posix())
    record = validate_record(root, read(path), with_data=with_data, required_only=True)
    if record['paper_id'] != paper_id or record['status'] != 'prepared' or record['review']['status'] != 'accepted':
        raise ValueError('The paper needs an accepted prepared record before reproduction')
    return record


def accept(root, draft, review_path, worker):
    raw = Path(draft).read_bytes()
    review = read(review_path)
    if (review.get('accepted') is not True or not review.get('reviewer') or review['reviewer'] == worker
            or not worker or review.get('draft_sha256') != pub.byte_hash(raw)):
        raise ValueError('Independent acceptance must identify the worker, reviewer and exact draft')
    rec = json.loads(raw)
    if rec['review']['status'] != 'pending':
        raise ValueError('Expected a pending worker draft')
    rec['review'] = dict(status='accepted',reviewer=review['reviewer'],notes=review['notes'])
    validate_for_review(root, rec)
    target = pub.inside(root, (RECORDS / (rec['paper_id'] + '.json')).as_posix())
    _atomic_write(target, encoded(rec))
    return target


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    subs = parser.add_subparsers(dest='action', required=True)
    t = subs.add_parser('template')
    t.add_argument('--paper', required=True); t.add_argument('--cohort', choices=['cited','jar'])
    t.add_argument('--output', type=Path, required=True)
    v = subs.add_parser('validate'); v.add_argument('file', type=Path); v.add_argument('--with-data', action='store_true')
    v.add_argument('--for-review', action='store_true',
                   help='Check local inputs, acquisition receipts and the frozen skill assignment.')
    a = subs.add_parser('accept'); a.add_argument('--draft', type=Path, required=True)
    a.add_argument('--review', type=Path, required=True); a.add_argument('--worker', required=True)
    args = parser.parse_args()
    try:
        if args.action == 'template':
            if args.output.exists():
                raise ValueError('Choose a new draft path to preserve existing work')
            _atomic_write(args.output, encoded(template(PROJECT,args.paper,args.cohort)))
            print(args.output)
        elif args.action == 'validate':
            record = read(args.file)
            if args.for_review:
                rec = validate_for_review(PROJECT, record)
            else:
                rec = validate_record(PROJECT, record, with_data=args.with_data)
                if rec['review']['status'] == 'pending':
                    verify_assigned_skill(PROJECT, rec)
            print(rec['paper_id'], rec['status'], pub.sha(args.file))
        else:
            print(accept(PROJECT, args.draft, args.review, args.worker))
    except DraftCorrectionNeeded as exc:
        parser.exit(3, f'{exc}\n')
    except (ValueError, OSError, KeyError, TypeError) as exc:
        parser.exit(1, f'{exc}\n')


if __name__ == '__main__':
    main()
