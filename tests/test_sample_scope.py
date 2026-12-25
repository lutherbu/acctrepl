"""Paper identity, new and legacy schema, and early exits for non-archival studies."""
import importlib
import json
from pathlib import Path
import subprocess
import sys

import pytest

from scripts import publish_record, rebuild_exports, rebuild_indexes, sample_scope
from scripts import preparation_record, feasibility_review, deposit_reproduction
from test_reviewer import record

validate = importlib.import_module('skills.extract-accounting-samples.scripts.validate_extraction')
sections = importlib.import_module('skills.extract-accounting-samples.scripts.assemble_data_sections')
NA = {'uses_archival_data': False}


def write(path, obj):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(obj) + '\n')
    return path


def test_offline_reviewer_embeds_current_sample_schema():
    root = Path(__file__).resolve().parents[1]
    html = (root / 'utils/review.html').read_text(encoding='utf-8')
    start = '<script id="extraction-schema" type="application/json">'
    assert html.count(start) == 1
    schema = json.loads(html.split(start, 1)[1].split('</script>', 1)[0])
    source = root / 'skills/extract-accounting-samples/references/output.schema.json'
    assert schema == json.loads(source.read_bytes())


def test_gate_and_legacy_extraction():
    archival = record()
    sample = archival['samples'][0]
    sample['evidence']['sample_period'][0]['quote'] = '2001–2004'
    sample['evidence']['data_sources'][0]['quote'] = 'Compustat and SEC EDGAR'
    assert not validate.validate(archival)
    current = dict(archival, schema_version='1.1', uses_archival_data=True)
    assert not validate.validate(current)
    assert validate.validate(dict(current, uses_archival_data=False))
    assert validate.validate(dict(archival, schema_version='1.1'))
    assert validate.validate(dict(current, samples=[]))
    assert not validate.validate(NA)
    assert sections.assemble(NA.copy(), {}) == NA
    unavailable = dict(archival, schema_version='1.1', status='text_unavailable',
                       samples=[], primary_sample_id=None, data_section_full_text='',
                       data_section_spans=[], data_section_status='text_unavailable',
                       review_notes=['Missing methods and results pages'])
    assert not validate.validate(unavailable)
    assert validate.validate(dict(unavailable, uses_archival_data=False))
    assert validate.validate(dict(unavailable, uses_archival_data=True))


@pytest.mark.parametrize('bad', [{}, {'uses_archival_data': 0}, {'uses_archival_data': 'false'},
                                 {'uses_archival_data': True}, dict(NA, samples=[]), dict(NA, paper_id='W1')])
def test_invalid_marker_rejected(bad):
    assert validate.validate(bad)


def test_identity_and_export(tmp_path):
    source = write(tmp_path / 'incoming/W1.json', NA)
    reading = write(tmp_path / 'reading.json', {'paper_id': 'W1', 'pages': []})
    cmd = [sys.executable, '-B', validate.__file__, str(source), '--paper-text', str(reading)]
    subprocess.run(cmd, check=True, capture_output=True)
    write(reading, {'paper_id': 'W2', 'pages': []})
    assert subprocess.run(cmd, capture_output=True).returncode == 1
    target = write(tmp_path / 'output/samples/records/W1.json', record())
    publish_record.publish(tmp_path, 'samples', source)
    assert target.read_bytes() == source.read_bytes()
    assert rebuild_indexes.index_workflow(tmp_path, 'samples')['records'][0]['id'] == 'W1'
    combined = rebuild_exports.rebuild(tmp_path, ['samples'], tmp_path/'exports')['samples']
    assert json.loads(combined.read_bytes()) == {'paper_id': 'W1', **NA}
    assert json.loads(target.read_bytes()) == NA
    write(target, dict(NA, paper_id='W1'))
    with pytest.raises(ValueError, match='only the archival flag'):
        rebuild_indexes.index_workflow(tmp_path, 'samples')


def test_downstream_work_rejected_and_prior_pins_protected(tmp_path):
    paper = 'W1'
    package = 'jar-pkg'
    row = dict(paper_id=paper, jar_packages=[{'package_id': package,
                                            'package_path': 'papers/packages/study.zip'}])
    write(tmp_path / 'docs/papers.jsonl', row)
    source = write(tmp_path / 'incoming/W1.json', NA)
    model = write(tmp_path / 'models/W1.json', {'paper_id': paper})
    original = write(tmp_path / 'output/samples/records/W1.json', record())
    dep = write(tmp_path / 'output/feasibility_execution/packages/jar-pkg/assessment.json', {})
    with pytest.raises(ValueError, match='archive downstream'):
        publish_record.publish(tmp_path, 'samples', source)
    assert json.loads(original.read_bytes()) == record()
    dep.unlink()
    dep.parent.rmdir()
    publish_record.publish(tmp_path, 'samples', source)
    for func, args in [(sample_scope.require_package, (package,)),
                       (preparation_record.template, (paper, 'jar')),
                       (feasibility_review.scope, (paper, package, 'assessment')),
                       (deposit_reproduction.freeze, (package,)),
                       (publish_record.publish, ('models', model))]:
        with pytest.raises(ValueError, match='N/A'):
            func(tmp_path, *args)
    assert not (tmp_path / 'output/models/records/W1.json').exists()


@pytest.mark.parametrize('leftover', [
    'output/feasibility_execution/reviews/other-id.json',
    'output/feasibility_reproduction/reviews/W1.json',
    'papers/extraction_snapshots/samples/W1/previous.json',
    'papers/extraction_snapshots/models/W1/previous.json',
])
def test_retire_orphan_reviews_and_snapshots_before_excluding(tmp_path, leftover):
    write(tmp_path / 'docs/papers.jsonl', {
        'paper_id': 'W1', 'jar_packages': [{'package_id': 'other-id'}],
    })
    file = write(tmp_path / leftover, {})
    with pytest.raises(ValueError, match='archive downstream'):
        sample_scope.check_retirement(tmp_path, 'W1')
    assert file.exists()
    sample_scope.check_retirement(tmp_path, 'W2')


def test_no_regression_keeps_the_model_and_stops_both_cohorts(tmp_path):
    row = {'paper_id': 'W1', 'jar_packages': [{'package_id': 'jar-1', 'package_path': 'papers/packages/a.zip'}]}
    write(tmp_path / 'docs/papers.jsonl', row)
    paper = write(tmp_path / 'output/samples/records/W1.json', {'paper_id': 'W1'})
    model = write(tmp_path / 'output/models/records/W1.json', {
        'paper_id': 'W1', 'status': 'no_baseline_regression', 'models': [],
        'results_status': 'no_baseline_regression', 'review_notes': ['Matched means in Table 3.'],
    })
    assert sample_scope.screened_out(tmp_path, 'W1')
    sample_scope.require_sample(tmp_path, 'W1')
    sample_scope.check_retirement(tmp_path, 'W1', keep_model=True)
    for func, args in [(sample_scope.require_paper, ('W1',)),
                       (sample_scope.require_package, ('jar-1',)),
                       (preparation_record.template, ('W1', 'jar')),
                       (feasibility_review.scope, ('W1', 'jar-1', 'assessment')),
                       (deposit_reproduction.freeze, ('jar-1',))]:
        with pytest.raises(ValueError, match='no baseline regression'):
            func(tmp_path, *args)
    with pytest.raises(ValueError, match='archive downstream'):
        sample_scope.check_retirement(tmp_path, 'W1')
    write(tmp_path / 'output/feasibility_execution/packages/jar-1/assessment.json', {})
    with pytest.raises(ValueError, match='archive downstream'):
        publish_record.publish(tmp_path, 'models', model)
    assert paper.is_file() and json.loads(model.read_bytes())['models'] == []


def test_unreadable_missing_and_invalid_model_results_are_not_zero_findings(tmp_path):
    path = tmp_path / 'output/models/records/W1.json'
    assert not sample_scope.screened_out(tmp_path, 'W1')
    for status in ('text_unavailable', 'incomplete', 'extracted'):
        write(path, {'paper_id': 'W1', 'status': status, 'models': []})
        assert not sample_scope.screened_out(tmp_path, 'W1')
        with pytest.raises(ValueError, match='incomplete model'):
            sample_scope.require_paper(tmp_path, 'W1')
    for models in [None, {}, [{}]]:
        write(path, {'paper_id': 'W1', 'status': 'no_baseline_regression', 'models': models})
        with pytest.raises(ValueError, match='empty models'):
            sample_scope.screened_out(tmp_path, 'W1')
    write(path, {'paper_id': 'W2', 'status': 'no_baseline_regression', 'models': []})
    with pytest.raises(ValueError, match='does not match'):
        sample_scope.screened_out(tmp_path, 'W1')


def test_imported_model_inventory_stops_before_creating_feasibility_work():
    folder = Path(__file__).resolve().parents[1] / 'skills/check-replication-feasibility/scripts'
    code = """
import feasibility as f
zero = dict(paper_id='W1', status='no_baseline_regression', models=[])
valid = dict(paper_id='W2', status='extracted', models=[{}])
assert f.eligible_models([zero,valid]) == [valid]
for status in ['no_baseline_regression','text_unavailable','extracted']:
    try:
        f.eligible_models([dict(zero, status=status)])
    except ValueError as exc:
        assert ('N/A' in str(exc)) == (status == 'no_baseline_regression')
    else:
        raise AssertionError(status)
"""
    subprocess.run([sys.executable, '-B', '-c', code], cwd=folder, check=True)


def test_author_handoff_routes_only_uncovered_baselines_to_feasibility():
    from scripts.author_analysis_runs import baseline_handoff
    targets = {'main': 'Table 2', 'other': 'Table 3'}
    coverage = {'main': {'verified': True, 'stage_id': 'reg', 'evidence': 'Table 2 reproduced.'},
                'other': {'verified': False, 'evidence': 'Missing Table 3.'}}
    outcome = {'outcome': 'partial', 'stage_results': [
        {'stage_id': 'reg', 'status': 'succeeded', 'log_check': 'passed'}]}
    handoff = baseline_handoff(targets, coverage, outcome)
    assert handoff['next_skill'] == 'check-replication-feasibility'
    assert handoff['uncovered_baselines'] == ['other']


@pytest.mark.parametrize('decision', ['blocked', 'undetermined', 'not_applicable', 'preparation_required'])
def test_reproduction_stops_for_unresolved_or_blocked_feasibility(tmp_path, decision):
    assessment, _ = feasibility_review.locations('W1')
    write(tmp_path / assessment, {'paper_id': 'W1', 'classification': decision})
    with pytest.raises(feasibility_review.RunBarrier):
        feasibility_review.check_reproduction_route(tmp_path, 'W1')


def test_cleared_reference_does_not_bypass_a_stop_or_apply_to_the_other_cohort(tmp_path):
    assessment, _ = feasibility_review.locations('W1')
    write(tmp_path / assessment, {'paper_id': 'W1', 'classification': 'undetermined'})
    write(tmp_path / 'site/progress_overrides.json', {
        'cited': {'ids_by_verdict': {'ready': ['W1']}},
        'jar': {'ids_by_verdict': {'blocked': ['jar-1']}},
    })
    check = feasibility_review.check_reproduction_route
    check(tmp_path, 'W1')
    with pytest.raises(feasibility_review.RunBarrier, match='jar feasibility'):
        check(tmp_path, 'W1', 'jar-1')
    write(tmp_path / assessment, {'paper_id': 'W1', 'classification': 'blocked'})
    with pytest.raises(feasibility_review.RunBarrier, match='feasibility is blocked'):
        check(tmp_path, 'W1')
    write(tmp_path / assessment, {'paper_id': 'W1', 'classification': 'ready'})
    for status in ('awaiting_approval', 'blocked'):
        write(tmp_path / 'output/preparations/records/W1.json',
              dict(paper_id='W1', package_id=None, cohort='cited', status=status))
        with pytest.raises(feasibility_review.RunBarrier, match='preparation'):
            check(tmp_path, 'W1')
