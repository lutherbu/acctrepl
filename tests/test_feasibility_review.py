"""Operational availability decisions stay separate from native evidence."""
import json
import sys
from copy import deepcopy

import pytest

from scripts import feasibility_review as review, publication as pub, rebuild_indexes


def save(root, name, record):
    path = root / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(pub.encode(record))
    return path


@pytest.fixture
def project(tmp_path):
    # The same article has two separate workflow decisions.
    pid, package = 'W1', 'jar-abc'
    save(tmp_path, review.locations(pid)[0], {
        'paper_id': pid, 'classification': 'undetermined',
        'requirements': [{'requirement_id': x} for x in ['r1', 'r2', 'appendix']],
        'assessments': [
            {'model_id': 'm', 'result_set_id': 'a', 'requirement_ids': ['r1', 'r2']},
            {'model_id': 'm', 'result_set_id': 'b', 'requirement_ids': ['r1']},
        ]})
    (tmp_path/'docs').mkdir()
    (tmp_path/'docs/papers.jsonl').write_text(''.join(json.dumps({
        'paper_id': key, 'jar_packages': [{'package_id': package}] if key == pid else []
    }) + '\n' for key in (pid, 'W2')))
    save(tmp_path, review.locations(pid, package)[0], {
        'package_id': package, 'classification_scope': 'analysis_only',
        'requirements': [{'id': x} for x in ['full', 'analysis']],
        'scopes': [
            {'id': 'full_pipeline', 'requirement_ids': ['full'], 'execution_readiness': 'blocked'},
            {'id': 'analysis_only', 'requirement_ids': ['analysis'],
             'execution_readiness': 'undetermined', 'issue_ids': ['gap']},
        ]})
    return tmp_path


def complete(draft):
    draft['checks'][0].update(status='local_available', finding='Dated price and annual assets observed.')
    draft['coverage_check'] = 'Compare usable issuer and year overlap after lagging assets.'
    draft['definition_checks'] = [{'choice': 'Scale', 'options': ['Average assets', 'Lagged assets']}]
    return draft


@pytest.mark.parametrize('package', [None, 'jar-abc'])
def test_post_attempt_recommendation_checks_route_and_targets_only(project, package):
    catalog = project / 'docs/papers.jsonl'
    rows = [json.loads(line) for line in catalog.read_text().splitlines()]
    rows[0]['model_path'] = 'output/models/records/W1.json'
    catalog.write_text(''.join(json.dumps(row) + '\n' for row in rows))
    save(project, rows[0]['model_path'], {'paper_id': 'W1', 'models': [
        {'model_id': 'm', 'model_role': 'baseline', 'result_sets': [{'result_set_id': 'a'}]},
        {'model_id': 's', 'model_role': 'supporting'}]})
    before = {p: pub.sha(p) for p in project.rglob('*') if p.is_file()}
    note = dict(paper_id='W1', package_id=package, recommended_verdict='blocked', basis='definitive',
                finding='The issuer crosswalk is restricted.', alternatives_checked=['No dated public key.'],
                evidence=['Appendix A, linkage requirements'], affected_targets=['m__a'],
                next_step='Obtain the historical crosswalk from the authors.')
    check = lambda value: review.check_recommendation(project, 'W1', package, value)
    assert check(note)['recommended_verdict'] == 'blocked'
    other = dict(note, recommended_verdict='preparation_required', basis='best_effort', affected_targets=['m'],
                 finding='Public filing keys can be linked.', next_step='Build a dated match from public identifiers.')
    assert check(other)['recommended_verdict'] == 'preparation_required'
    for change in (dict(paper_id='W2'), dict(package_id='other'), dict(affected_targets=['s']),
                   dict(affected_targets=['m__b']), dict(affected_targets=['m','m']),
                   dict(recommended_verdict='ready'), dict(basis='timeout'), dict(evidence=[]),
                   dict(finding=' '), dict(alternatives_checked=[]), dict(evidence=['/storage/private'])):
        with pytest.raises(ValueError):
            check(dict(note, **change))
    assert before == {p: pub.sha(p) for p in project.rglob('*') if p.is_file()}


def test_available_variants_and_partial_history_preserve_original(project):
    original, path = review.locations('W1')
    fingerprint = pub.sha(project/original)
    draft = complete(review.template(project, 'W1'))
    assert draft['checks'][0]['requirement_ids'] == ['r1', 'r2']
    assert not (project/path).exists()
    result = review.finalize(project, draft)
    assert (result['classification'], result['route']) == ('ready', 'reproduce')
    save(project, path, result)
    assert review.load(project, 'W1') == result
    assert review.check_all(project) == {'ready': 1}
    assert pub.sha(project/original) == fingerprint
    entry, = rebuild_indexes.index_workflow(project, 'feasibility_reproduction')['records']
    assert entry['sha256'] == fingerprint
    assert entry['review'] == {'path': path, 'sha256': pub.sha(project/path)}
    assert not (project/'output/preparations').exists()
    assert not (project/'site').exists()


@pytest.mark.parametrize('status, expected', [
    ('public_acquisition_required', 'preparation_required'),
    ('undetermined', 'undetermined'), ('access_blocked', 'blocked'),
])
def test_mandatory_inputs_and_blocked_stop(project, status, expected):
    draft = complete(review.template(project, 'W1'))
    item = draft['checks'][0]
    item.update(status=status, requirement_ids=['r2'])
    with pytest.raises(ValueError):
        review.finalize(project, draft)
    if status == 'access_blocked':
        item['alternatives_checked'] = 'No dated bridge in the companion files or the issuer register.'
    else:
        draft['checks'].append(dict(status='local_available', requirement_ids=['r1'],
                                    finding='Annual assets observed.'))
    assert review.finalize(project, draft)['classification'] == expected
    for bad in (['r1', 'r2'] if status != 'access_blocked' else ['r2', 'r2'], ['appendix'], []):
        item['requirement_ids'] = bad
        with pytest.raises(ValueError):
            review.finalize(project, draft)


@pytest.mark.parametrize('change', [
    {'coverage_check': ' '}, {'coverage_check': 'A' * 6000},
    {'coverage_check': 'https://example.org/input?token=secret'},
    {'coverage_check': 'See candidate_search/private'},
    {'classification': 'blocked'},
    {'definition_checks': [{'choice': 'Scale', 'options': ['assets']}]},
    {'definition_checks': [{'choice': 'Scale', 'options': [' Assets', 'assets  ']}]},
    {'definition_checks': [{'choice': 'Scale', 'options': ['a', 'b']},
                           {'choice': 'scale ', 'options': ['c', 'd']}]},
])
def test_rejects_empty_private_or_forged_notes(project, change):
    draft = complete(review.template(project, 'W1'))
    with pytest.raises(ValueError):
        review.finalize(project, dict(draft, **change))


def test_code_matrix_and_overlapping_paper(project):
    jar = complete(review.template(project, 'W1', 'jar-abc'))
    assert jar['checks'][0]['requirement_ids'] == ['analysis']
    assert jar['evidence']['execution_scope'] == 'analysis_only'
    assert jar['evidence']['execution_issue_ids'] == ['gap']
    for status in ('local_available', 'public_acquisition_required'):
        jar['checks'][0]['status'] = status
        result = review.finalize(project, jar)
        assert result['classification'] == 'undetermined' and result['route'] is None
    jar['checks'][0].update(status='access_blocked', alternatives_checked='No compatible issuer keys.')
    result = review.finalize(project, jar)
    assert result['classification'] == 'blocked'
    save(project, review.locations('W1', 'jar-abc')[1], result)
    assert review.load(project, 'W1') is None
    assert review.load(project, 'W1', 'jar-abc') == result
    with pytest.raises(ValueError, match='another paper'):
        review.template(project, 'W2', 'jar-abc')


def test_binding_to_accepted_fit_map_not_receipts(project):
    orig = review.locations('W1', 'jar-abc')[0]
    name = 'output/preparations/records/W1.json'
    prep = dict(paper_id='W1', package_id='jar-abc', cohort='jar', review={'status': 'pending'},
                provenance={'feasibility': {'path': orig, 'sha256': pub.sha(project/orig)},
                            'sample': {'sha256': 'a'*64}, 'model': {'sha256': 'b'*64}},
                requirements=[{'id': 'first'}, {'id': 'second'}, {'id': 'outside'}],
                fits=[dict(model_id='m', result_set_id=k, requirement_ids=[k]) for k in ['first', 'second']])
    save(project, name, prep)
    with pytest.raises(ValueError, match='matching reviewed'):
        review.template(project, 'W1', 'jar-abc', 'preparation')
    prep['review']['status'] = 'accepted'
    save(project, name, prep)
    draft = complete(review.template(project, 'W1', 'jar-abc', 'preparation'))
    assert draft['checks'][0]['requirement_ids'] == ['first', 'second']
    prep['inputs'] = [{'id': 'new_receipt'}]
    prep['fits'].reverse()
    save(project, name, prep)
    review.finalize(project, draft)
    changed = deepcopy(prep)
    changed['provenance']['model']['sha256'] = 'd'*64
    save(project, name, changed)
    with pytest.raises(ValueError, match='changed'):
        review.finalize(project, draft)
    for row in prep['fits']:
        row['requirement_ids'] = ['first' if row['result_set_id'] == 'second' else 'second']
    save(project, name, prep)
    with pytest.raises(ValueError, match='changed'):
        review.finalize(project, draft)


def test_tamper_and_misplacement(project):
    original, name = review.locations('W1')
    doc = review.finalize(project, complete(review.template(project, 'W1')))
    save(project, name, dict(doc, classification='blocked'))
    with pytest.raises(ValueError, match='Inconsistent'):
        review.check_all(project)
    save(project, name, doc)
    (project/original).write_bytes((project/original).read_bytes() + b' ')
    with pytest.raises(ValueError, match='changed'):
        review.check_all(project)
    with pytest.raises(ValueError, match='differs'):
        rebuild_indexes.index_workflow(project, 'feasibility_reproduction')
    with pytest.raises(ValueError):
        review.template(project, '../W1')


def setup_project(root, *, target='analysis', code='undetermined', full_code='undetermined'):
    assessment, _ = review.locations('W1', 'jar-abc')
    source = json.loads((root / assessment).read_bytes())
    source['scopes'][0].update(execution_readiness=full_code, issue_ids=['imports', 'runtime'])
    source['scopes'][1].update(execution_readiness=code)
    save(root, assessment, source)
    save(root, 'output/preparations/records/W1.json', dict(
        paper_id='W1', package_id='jar-abc', cohort='jar', review={'status': 'accepted'},
        provenance={'feasibility': {'path': assessment, 'sha256': pub.sha(root / assessment)},
                    'sample': {'sha256': 'a'*64}, 'model': {'sha256': 'b'*64}},
        requirements=[{'id': target}],
        fits=[dict(model_id='m', result_set_id='baseline', requirement_ids=[target])]))
    draft = complete(review.template(root, 'W1', 'jar-abc', 'preparation', setup=True))
    review_note = draft['setup_review']
    review_note.update(checked_on='2026-12-23', runtime_check='Stata 18 resolved the package command.',
                       next_step='Map the input directory in a working copy.')
    review_note['issue_checks'][0].update(disposition='preparation_required',
                                         finding='The driver uses a placeholder directory.')
    return draft


def test_setup_recheck_uses_empirical_branch_and_preserves_assessment(project):
    draft = setup_project(project, target='full')
    note = draft['setup_review']
    assert draft['evidence']['execution_scope'] == 'analysis_only'
    assert note['baseline_source_scope'] == 'full_pipeline'
    assert note['issue_checks'][0]['issue_ids'] == ['imports', 'runtime']
    note['issue_checks'][0]['issue_ids'] = ['imports']
    note['issue_checks'].append(dict(issue_ids=['runtime'], disposition='verified',
                                     finding='The required command resolves in the project library.'))
    doc = review.finalize(project, draft)
    assert (doc['classification'], doc['execution_readiness'], doc['route']) == (
        'ready', 'preparation_required', 'prepare_and_execute')
    original, name = review.locations('W1', 'jar-abc')
    save(project, name, doc)
    assert review.load(project, 'W1', 'jar-abc') == doc
    assert pub.sha(project / original) == doc['evidence']['assessment_sha256']
    branches = {s['id']:s for s in json.loads((project/original).read_text())['scopes']}
    verdict, route, source, ref = review.reviewed_package_route(
        project, 'jar-abc', project/original, branches['analysis_only'])
    assert (verdict, route, source) == ('ready', 'prepare_and_execute', branches['full_pipeline'])
    assert ref == {'path': name, 'sha256': pub.sha(project/name)}
    with pytest.raises(ValueError, match='assigned assessment and scope'):
        review.reviewed_package_route(project, 'jar-abc', project/original, branches['full_pipeline'])
    with pytest.raises(ValueError, match='assigned assessment and scope'):
        review.reviewed_package_route(project, 'jar-abc', project/name, branches['analysis_only'])
    draft['checks'][0]['status'] = 'public_acquisition_required'
    with pytest.raises(ValueError, match='public sources'):
        review.finalize(project, draft)
    note['public_sources'].append({'url': 'https://www.example.org/source', 'finding': 'A dated public file.'})
    public = review.finalize(project, draft)
    assert public['classification'] == 'preparation_required' and public['route'] is None
    for pending in ('pending_setup', 'unresolved'):
        note['issue_checks'][1].update(disposition=pending, finding='Check the missing package.')
        result = review.finalize(project, draft)
        assert result['classification'] == result['execution_readiness'] == 'undetermined'
        assert result['route'] is None
    draft['checks'][0].update(status='access_blocked', alternatives_checked='The external key is absent.')
    assert review.finalize(project, draft)['classification'] == 'blocked'


@pytest.mark.parametrize('bad', [
    {'checked_on': '2026-02-30'}, {'runtime_check': ' '}, {'next_step': ''},
    {'original_execution_readiness': 'ready_to_attempt'}, {'baseline_source_scope': 'full_pipeline'},
    {'public_sources': [{'url': 'https://example.org/api?key=private', 'finding': 'Listed'}]},
    {'public_sources': [{'url': 'file:///internal', 'finding': 'Local'}]},
    {'issue_checks': []},
    {'issue_checks': [dict(issue_ids=ids, disposition=disposition, finding='Checked.') for ids, disposition in
                      [(['gap'], 'verified'), (['gap'], 'preparation_required')]]},
    {'issue_checks': [dict(issue_ids=['other'], disposition='preparation_required', finding='Checked.')]},
    {'issue_checks': [dict(issue_ids=['gap'], disposition='outside_baseline', finding='Skipped.')]},
    {'issue_checks': [dict(issue_ids=['gap'], disposition='ready_to_attempt', finding='Checked.')]},
])
def test_setup_review_rejects_bypass_or_missing_evidence(project, bad):
    draft = setup_project(project)
    draft['setup_review'].update(bad)
    with pytest.raises(ValueError):
        review.finalize(project, draft)


def test_setup_requires_unresolved_code_and_known_fit_map(project):
    for kwargs in ({}, {'package': 'jar-abc'}):
        with pytest.raises(ValueError, match='accepted preparation'):
            review.template(project, 'W1', **kwargs, setup=True)
    for code in ('blocked', 'ready_to_attempt', 'no_runnable_code'):
        with pytest.raises(ValueError, match='unresolved package'):
            setup_project(project, code=code)
    for kwargs in ({'target': 'unknown'}, {'target': 'full', 'full_code': 'blocked'}):
        with pytest.raises(ValueError, match='covers all'):
            setup_project(project, **kwargs)


def test_no_observed_inputs_are_out_of_scope(project):
    original = review.locations('W1')[0]
    data = json.loads((project/original).read_bytes())
    save(project, original, dict(data, classification='not_applicable'))
    with pytest.raises(ValueError, match='no-data'):
        review.template(project, 'W1')
    save(project, original, dict(data, assessments=[]))
    with pytest.raises(ValueError, match='No observed'):
        review.template(project, 'W1')


def test_command_preview_and_write(project, monkeypatch, capsys):
    monkeypatch.setattr(review, 'ROOT', project)

    def invoke(*args):
        monkeypatch.setattr(sys, 'argv', ['feasibility_review.py', *args])
        review.main()
        return json.loads(capsys.readouterr().out)

    draft = complete(invoke('template', '--paper', 'W1'))
    path = str(save(project, 'draft.json', draft))
    preview = invoke('finalize', path)
    assert invoke('check') == {}
    assert invoke('finalize', path, '--write') == preview
    assert invoke('check') == {'ready': 1}
