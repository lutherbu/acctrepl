#!/usr/bin/env python3
"""Review the availability of baseline inputs without rewriting a signed assessment."""
import argparse
from collections import Counter
from datetime import date
import json
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from scripts import publication as pub
from scripts.sample_scope import require_paper
from scripts.feasibility_verdict import execution_verdict, reproduction_verdict
from scripts.pinned_records import pinned_as
from scripts.preparation_record import catalog_row, check_public_text, clean_url, expected_pairs, read
from scripts.update_paper_catalog import _atomic_write

# Order matters. A single missing mandatory observation source stops a paper.
PRIORITY = ('access_blocked', 'undetermined', 'public_acquisition_required', 'local_available')
RESULT_KEYS = {'data_status', 'execution_readiness', 'classification', 'route'}


def locations(paper, package=None):
    for key in (paper, package) if package is not None else (paper,):
        if not isinstance(key, str) or not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9_.-]*', key):
            raise ValueError('Expected a paper or package ID')
    if package:
        folder = 'output/feasibility_execution'
        assessment = f'{folder}/packages/{package}/assessment.json'
    else:
        folder = 'output/feasibility_reproduction'
        assessment = f'{folder}/records/{paper}.json'
    return assessment, f'{folder}/reviews/{package or paper}.json'


def scope(root, paper, package, basis):
    require_paper(root, paper)
    name, _ = locations(paper, package)
    assessment_path = pub.inside(root, name)
    assessment = read(assessment_path)
    if assessment.get('classification') == 'not_applicable':
        raise ValueError('Do not replace a no-data assessment with an availability review')
    proof = {'assessment': name, 'assessment_sha256': pinned_as(pub.sha(assessment_path))}
    code = None
    if package:
        if assessment['package_id'] != package:
            raise ValueError('Mismatched package ID')
        if package not in {p['package_id'] for p in catalog_row(root, paper)['jar_packages']}:
            raise ValueError('The assessment package belongs to another paper')
        selected = ('analysis_only' if any(s['id'] == 'analysis_only' for s in assessment['scopes'])
                    else 'full_pipeline')
        if assessment.get('classification_scope', selected) != selected:
            raise ValueError('The assessment does not select its preferred execution scope')
        selected_scope, = [s for s in assessment['scopes'] if s['id'] == selected]
        code = selected_scope['execution_readiness']
        proof['execution_scope'] = selected
        if code in ('blocked', 'undetermined'):
            proof['execution_issue_ids'] = sorted(selected_scope.get('issue_ids', []))
        rows = [selected_scope]
    else:
        if assessment['paper_id'] != paper:
            raise ValueError('Mismatched paper ID')
        rows = assessment['assessments']
    source = assessment
    if basis == 'preparation':
        path = f'output/preparations/records/{paper}.json'
        prep = read(pub.inside(root, path))
        if (prep['review']['status'] != 'accepted' or prep['paper_id'] != paper
                or prep['package_id'] != package or prep['cohort'] != ('jar' if package else 'cited')
                or prep['provenance']['feasibility']['path'] != name
                or pinned_as(prep['provenance']['feasibility']['sha256']) != proof['assessment_sha256']):
            raise ValueError('Expected the matching reviewed preparation and assessment')
        rows = prep['fits']
        source = prep
        proof['preparation'] = path
        for key in ('sample', 'model'):
            proof[key + '_sha256'] = prep['provenance'][key]['sha256']
    elif basis != 'assessment':
        raise ValueError('Choose assessment or preparation as the requirement source')
    mandatory = {key for row in rows for key in row['requirement_ids']}
    if not mandatory:
        raise ValueError('No observed baseline inputs to review')
    ids = [r.get('requirement_id') or r.get('id') for r in source['requirements']]
    if len(set(ids)) != len(ids) or not mandatory <= set(ids):
        raise ValueError('Expected unique source requirements for every baseline link')
    # Changes to input receipts during acquisition need not invalidate the design.
    # A change to which requirements feed which fit does require a fresh review.
    links = [(r.get('model_id') or r.get('id'), r.get('result_set_id'), sorted(r['requirement_ids']))
             for r in rows]
    if len(set((model, fit) for model, fit, _ in links)) != len(links):
        raise ValueError('Duplicate baseline fit')
    proof['scope_sha256'] = pub.byte_hash(pub.encode(sorted(links, key=repr)))
    return mandatory, code, proof


def setup_template(root, required, code, proof):
    """Use the branch that actually supplies the reviewed baseline inputs."""
    if 'preparation' not in proof or code != 'undetermined':
        raise ValueError('Setup checks require an unresolved package and an accepted preparation')
    data = read(pub.inside(root, proof['assessment']))
    branches = {s['id']: s for s in data['scopes']}
    branch = branches[proof['execution_scope']]
    # A deposited simulation can be the preferred native scope while the
    # empirical regressions need the full pipeline's accounting inputs.
    if not required <= set(branch['requirement_ids']):
        branch = branches['full_pipeline']
    if (not required <= set(branch['requirement_ids']) or not branch.get('issue_ids')
            or branch['execution_readiness'] != 'undetermined'):
        raise ValueError('No unresolved code scope covers all baseline requirements')
    return dict(baseline_source_scope=branch['id'], original_execution_readiness=code,
                checked_on='', runtime_check='', public_sources=[],
                issue_checks=[dict(issue_ids=sorted(branch['issue_ids']), disposition='unresolved',
                                   finding='')], next_step='')


def template(root, paper, package=None, basis='assessment', *, setup=False):
    required, code, proof = scope(root, paper, package, basis)
    draft = dict(schema_version='1.0', paper_id=paper, package_id=package, basis=basis, evidence=proof,
                 checks=[dict(requirement_ids=sorted(required), status='undetermined', finding='')],
                 coverage_check='', definition_checks=[])
    if setup:
        draft['setup_review'] = setup_template(root, required, code, proof)
    return draft


def text(value):
    if not isinstance(value, str) or not value.strip():
        raise ValueError('Provide a nonempty explanation or definition')
    return ' '.join(value.casefold().split())


def check_recommendation(root, paper, package, note):
    """Check a private post-attempt recommendation without changing any verdict."""
    keys = {'paper_id', 'package_id', 'recommended_verdict', 'basis', 'affected_targets',
            'finding', 'alternatives_checked', 'evidence', 'next_step'}
    if not isinstance(note, dict) or set(note) != keys:
        raise ValueError('Expected the private post-attempt fields only')
    if (note['paper_id'], note['package_id']) != (paper, package):
        raise ValueError('Recommendation does not match the assigned paper and package')
    if (note['recommended_verdict'] not in ('blocked', 'preparation_required')
            or note['basis'] not in ('best_effort', 'definitive')):
        raise ValueError('Expected a supported downgrade and decision basis')
    for key in ('finding', 'next_step'):
        text(note[key])
    for key in ('affected_targets', 'alternatives_checked', 'evidence'):
        values = note[key]
        if not isinstance(values, list) or not values or len(set(map(text, values))) != len(values):
            raise ValueError(f'Provide distinct nonempty entries for {key}')
    check_public_text(note)
    row = catalog_row(root, paper)
    if package is not None and package not in {p['package_id'] for p in row['jar_packages']}:
        raise ValueError('The package belongs to another paper')
    path = locations(paper, package)[0]
    assessment = read(pub.inside(root, path))
    key, expected = ('package_id', package) if package is not None else ('paper_id', paper)
    if assessment.get(key) != expected or assessment.get('classification') == 'not_applicable':
        raise ValueError('Expected an applicable assessment for this route')
    model = read(pub.inside(root, row['model_path']))
    if model.get('paper_id') != paper:
        raise ValueError('The model record belongs to another paper')
    pairs = expected_pairs(model['models'])
    targets = {model_id for model_id, _ in pairs}
    targets.update(f'{model_id}__{result_id}' for model_id, result_id in pairs if result_id)
    if set(note['affected_targets']) - targets:
        raise ValueError('Use the assigned baseline model IDs or model_id__result_set_id')
    return {k: note[k] for k in ('paper_id', 'package_id', 'recommended_verdict', 'basis', 'affected_targets')}


def baseline_readiness(check, expected, status):
    """A later setup check can support preparation, never a run or a success claim."""
    if (not isinstance(check, dict) or set(check) != set(expected)
            or any(check[k] != expected[k] for k in ('baseline_source_scope', 'original_execution_readiness'))):
        raise ValueError('Use the setup template for the matching baseline scope')
    checked = check['checked_on']
    if not isinstance(checked, str) or date.fromisoformat(checked).isoformat() != checked:
        raise ValueError('Use YYYY-MM-DD for the setup check date')
    text(check['runtime_check'])
    text(check['next_step'])
    sources = check['public_sources']
    if not isinstance(sources, list) or (status == 'public_acquisition_required' and not sources):
        raise ValueError('Identify the public sources checked for this baseline')
    for source in sources:
        if not isinstance(source, dict) or set(source) != {'url', 'finding'}:
            raise ValueError('Give a public URL and finding for each source')
        text(source['url'])
        clean_url(source['url'])
        text(source['finding'])
    if not isinstance(check['issue_checks'], list):
        raise ValueError('Expected a list of execution issue checks')
    seen, dispositions = [], set()
    for item in check['issue_checks']:
        if (not isinstance(item, dict) or set(item) != {'issue_ids', 'disposition', 'finding'}
                or not isinstance(item['issue_ids'], list) or not item['issue_ids']
                or not all(isinstance(i, str) for i in item['issue_ids'])
                or item['disposition'] not in ('verified', 'preparation_required', 'outside_baseline',
                                               'pending_setup', 'unresolved')):
            raise ValueError('Invalid execution issue check')
        text(item['finding'])
        seen.extend(item['issue_ids'])
        dispositions.add(item['disposition'])
    if sorted(seen) != expected['issue_checks'][0]['issue_ids']:
        raise ValueError('Account for each original execution issue exactly once')
    if dispositions & {'pending_setup', 'unresolved'}:
        return 'undetermined'
    if 'preparation_required' not in dispositions:
        raise ValueError('Identify the remaining baseline preparation before routing an attempt')
    return 'preparation_required'


def finalize(root, draft):
    """Compute a planning verdict. This cannot sign a preparation or authorize a run."""
    keys = {'schema_version', 'paper_id', 'package_id', 'basis', 'evidence', 'checks',
            'coverage_check', 'definition_checks'}
    if isinstance(draft, dict) and 'setup_review' in draft:
        keys.add('setup_review')
    if not isinstance(draft, dict) or set(draft) != keys or draft['schema_version'] != '1.0':
        raise ValueError('Use a version 1.0 review template without computed results')
    paper, package = draft['paper_id'], draft['package_id']
    mandatory, code, proof = scope(root, paper, package, draft['basis'])
    if draft['evidence'] != proof:
        raise ValueError('The frozen assessment or its baseline requirement links have changed')
    seen, statuses = set(), set()
    if not isinstance(draft['checks'], list) or not draft['checks']:
        raise ValueError('Supply at least one source check')
    for item in draft['checks']:
        fields = {'requirement_ids', 'status', 'finding'}
        status = item.get('status') if isinstance(item, dict) else None
        if status == 'access_blocked':
            fields.add('alternatives_checked')
            text(item.get('alternatives_checked'))
        if status not in PRIORITY or set(item) != fields:
            raise ValueError('Invalid source check')
        ids = item['requirement_ids']
        if (not isinstance(ids, list) or not ids or not all(isinstance(i, str) for i in ids)
                or len(ids) != len(set(ids)) or seen.intersection(ids) or not set(ids) <= mandatory):
            raise ValueError('Use each linked mandatory requirement at most once')
        text(item['finding'])
        seen.update(ids)
        statuses.add(status)
    if seen != mandatory and 'access_blocked' not in statuses:
        raise ValueError('Unreviewed mandatory inputs: ' + ', '.join(sorted(mandatory - seen)))
    text(draft['coverage_check'])
    if len(draft['coverage_check']) > 5800:
        raise ValueError('Shorten the coverage check to fit the preparation design note')
    if not isinstance(draft['definition_checks'], list):
        raise ValueError('Expected a list of alternative definitions')
    choices = set()
    for item in draft['definition_checks']:
        if not isinstance(item, dict) or set(item) != {'choice', 'options'}:
            raise ValueError('Each definition check needs a choice and options')
        name, options = text(item['choice']), item['options']
        if (name in choices or not isinstance(options, list) or len(options) < 2
                or len({text(option) for option in options}) != len(options)):
            raise ValueError('Give each choice once with at least two distinct options')
        choices.add(name)
    check_public_text(draft)
    raw = pub.encode(draft)
    if pub.PublicPaths(package or paper).data('review.json', raw) != raw:
        raise ValueError('Remove private paths from the feasibility review')
    status = next(s for s in PRIORITY if s in statuses)
    if 'setup_review' in draft:
        expected = setup_template(root, mandatory, code, proof)
        code = baseline_readiness(draft['setup_review'], expected, status)
    if package:
        verdict, route = execution_verdict(status, code)
    else:
        verdict = reproduction_verdict(status)
        route = 'reproduce' if verdict == 'ready' else None
    return dict(draft, data_status=status, execution_readiness=code,
                classification=verdict, route=route)


def load(root, paper, package=None):
    path = pub.inside(root, locations(paper, package)[1])
    if not path.exists():
        return None
    value = read(path)
    if not isinstance(value, dict) or (value.get('paper_id'), value.get('package_id')) != (paper, package):
        raise ValueError(f'Mismatched review identity in {path.name}')
    draft = {k: v for k, v in value.items() if k not in RESULT_KEYS}
    if finalize(root, draft) != value:
        raise ValueError(f'Inconsistent feasibility review in {path.name}')
    return value


class RunBarrier(ValueError):
    """A known stop for one study, distinct from a malformed or unverified input."""


def check_run_barriers(root, paper, package=None):
    """Check the selected cohort at launch, without changing frozen historical reports."""
    from scripts.site_progress import read_overrides
    require_paper(root, paper)
    cohort = 'jar' if package else 'cited'
    groups = read_overrides(root).get(cohort, {}).get('ids_by_verdict', {})
    decisions = [key for key, ids in groups.items() if (package or paper) in ids]
    if len(decisions) > 1:
        raise ValueError(f'Conflicting feasibility decisions for {paper}')
    manual = decisions[0] if decisions else None
    if manual in ('access_blocked', 'blocked', 'not_applicable', 'no_observed_data_required', 'undetermined'):
        raise RunBarrier(f'{paper}: {cohort} feasibility decision is {manual}')
    path = pub.inside(root, f'output/preparations/records/{paper}.json')
    prepared = False
    if path.exists():
        record = read(pub.safe_regular(path))
        if record['paper_id'] != paper:
            raise ValueError('Preparation identity mismatch')
        if record['cohort'] == cohort and record['package_id'] == package:
            if record['status'] == 'blocked' or record.get('recommended_verdict') == 'blocked':
                raise RunBarrier(f'{paper}: preparation is blocked')
            if record['status'] == 'awaiting_approval':
                raise RunBarrier(f'{paper}: preparation needs approval')
            prepared = record['status'] == 'prepared' and record['review']['status'] == 'accepted'
    if manual in ('public_acquisition_required', 'preparation_required') and not prepared:
        raise RunBarrier(f'{paper}: data preparation required before a run')
    return manual, prepared


def check_reproduction_route(root, paper, package=None):
    """Check new assignments against the current review and any matching preparation."""
    manual, prepared = check_run_barriers(root, paper, package)
    name, _ = locations(paper, package)
    doc = read(pub.safe_regular(pub.inside(root, name)))
    key = 'package_id' if package else 'paper_id'
    if doc.get(key) != (package or paper):
        raise ValueError(f'{paper}: mismatched feasibility record')
    review = load(root, paper, package)
    decision = (review or doc).get('classification')
    # Earlier cohorts have a manual local-resource decision over an unresolved
    # static assessment. A later scoped review supersedes that older evidence.
    if decision == 'undetermined' and not review and manual in ('ready', 'local_available'):
        decision = 'ready'
    if decision == 'preparation_required' and not prepared:
        raise RunBarrier(f'{paper}: data preparation required before reconstruction')
    if decision not in ('ready', 'preparation_required'):
        raise RunBarrier(f'{paper}: feasibility is {decision or "unavailable"}')
    return review


def prepared_reconstruction_binding(root, report, review):
    """Bind new prepared JAR referrals to the same reconstruction check as deposit work."""
    package = report.get('package_id')
    if not package:
        return {}
    paper = report['paper_id']
    name, _ = locations(paper)
    if (not pub.inside(root, name).exists() and review and review['basis'] == 'preparation'
            and review['execution_readiness'] == 'no_runnable_code'
            and review['evidence'].get('preparation') == f'output/preparations/records/{paper}.json'):
        # Earlier signed baseline reviews already checked these exact prepared inputs.
        # The caller pins the review and report in both the campaign and assignment.
        return {}
    refs = reconstruction_binding(root, paper, package)
    rows = read(pub.inside(root, name))['assessments']
    targets = {(f['model_id'], f['result_set_id']) for f in rows}
    if any((f['model_id'], f['result_set_id']) not in targets for f in report['fits']):
        raise ValueError('Prepared fits are outside the reconstruction assessment')
    return refs


def reconstruction_binding(root, paper, package):
    """Bind a new JAR reconstruction to a separate, cleared reconstruction assessment."""
    check_run_barriers(root, paper, package)
    assessment_name, review_name = locations(paper)
    path = pub.inside(root, assessment_name)
    if not path.is_file():
        raise ValueError(f'{paper}: run check-replication-feasibility before reconstruction')
    doc = read(pub.safe_regular(path))
    if doc['paper_id'] != paper or doc.get('eligibility') != 'eligible' or not doc.get('assessments'):
        raise ValueError('Expected a reconstruction assessment of this paper’s baseline models')
    refs = {assessment_name: pub.sha(path)}
    review = load(root, paper)
    if review:
        refs[review_name] = pub.sha(pub.inside(root, review_name))
    decision = (review or doc)['classification']
    if decision == 'preparation_required':
        from scripts.preparation_record import load_prepared
        name = f'output/preparations/records/{paper}.json'
        if not pub.inside(root, name).is_file():
            raise ValueError(f'{paper}: data preparation required before reconstruction')
        record = load_prepared(root, paper, with_data=False)
        if record['package_id'] != package or record['cohort'] != 'jar':
            raise ValueError('Preparation is for a different workflow')
        refs[name] = pub.sha(pub.inside(root, name))
    elif decision != 'ready':
        raise ValueError(f'{paper}: reconstruction feasibility is {decision}')
    return refs


def reviewed_package_route(root, package, assessment_path, scope, paper=None):
    """Use a linked baseline review only for the matching retained assessment."""
    _, name = locations(paper or package, package)
    path = pub.inside(root, name)
    if not path.exists():
        verdict, route = execution_verdict(scope['data_status'], scope['execution_readiness'])
        return verdict, route, scope, None
    before = pub.sha(pub.safe_regular(path))
    paper = paper or read(path)['paper_id']
    review = load(root, paper, package)
    evidence = review['evidence']
    if (pub.inside(root, evidence['assessment']) != Path(assessment_path).resolve()
            or scope['id'] != evidence['execution_scope'] or pub.sha(path) != before):
        raise ValueError('The package review does not match the assigned assessment and scope')
    baseline = review.get('setup_review', {}).get('baseline_source_scope', scope['id'])
    source = read(assessment_path)
    branch, = [item for item in source['scopes'] if item['id'] == baseline]
    ref = {'path': name, 'sha256': before}
    verdict, route = review['classification'], review['route']
    if verdict == 'preparation_required' and evidence.get('preparation'):
        # Preserve the signed pre-acquisition assessment. A subsequent accepted
        # handoff can resolve data availability only for that reviewed scope.
        path = pub.inside(root, evidence['preparation'])
        digest = pub.sha(path)
        if read(path).get('status') == 'prepared':
            from scripts.preparation_record import load_prepared
            report = load_prepared(root, paper, with_data=False)
            if (report['package_id'] != package or report['cohort'] != 'jar'
                    or pub.sha(path) != digest):
                raise ValueError('Prepared report changed or belongs to another package')
            verdict, route = execution_verdict('local_available', review['execution_readiness'])
            ref['preparation'] = {'path': evidence['preparation'], 'sha256': digest}
    return verdict, route, branch, ref


def check_all(root):
    counts = Counter()
    for folder in ('feasibility_reproduction', 'feasibility_execution'):
        base = pub.inside(root, f'output/{folder}/reviews')
        if not base.exists():
            continue
        for path in sorted(base.iterdir()):
            if path.is_symlink() or not path.is_file() or path.suffix != '.json':
                raise ValueError(f'Unexpected review file: {path.name}')
            value = read(path)
            paper, package = value['paper_id'], value['package_id']
            if pub.inside(root, locations(paper, package)[1]) != path:
                raise ValueError(f'Wrong review location: {path.name}')
            counts[load(root, paper, package)['classification']] += 1
    return counts


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='command', required=True)
    start = commands.add_parser('template')
    start.add_argument('--paper', required=True)
    start.add_argument('--package')
    start.add_argument('--basis', choices=['assessment', 'preparation'], default='assessment')
    start.add_argument('--setup', action='store_true',
                       help='Include a baseline setup recheck for an unresolved package with --basis preparation')
    finish = commands.add_parser('finalize')
    finish.add_argument('draft', type=Path)
    finish.add_argument('--write', action='store_true', help='Save the review alongside the assessment.')
    advisory = commands.add_parser('recommendation', help='Validate a private verdict without applying it.')
    advisory.add_argument('note', type=Path)
    advisory.add_argument('--paper', required=True)
    advisory.add_argument('--package')
    commands.add_parser('check')
    args = parser.parse_args()
    try:
        if args.command == 'template':
            result = template(ROOT, args.paper, args.package, args.basis, setup=args.setup)
        elif args.command == 'finalize':
            result = finalize(ROOT, read(args.draft))
            if args.write:
                rel = locations(result['paper_id'], result['package_id'])[1]
                _atomic_write(pub.inside(ROOT, rel), pub.encode(result))
        elif args.command == 'recommendation':
            result = check_recommendation(ROOT, args.paper, args.package, read(args.note))
        else:
            result = check_all(ROOT)
        print(json.dumps(result, indent=2, ensure_ascii=False))
    except (ValueError, KeyError, OSError, TypeError) as error:
        parser.exit(1, f'{error}\n')


if __name__ == '__main__':
    main()
