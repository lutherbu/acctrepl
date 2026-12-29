#!/usr/bin/env python3
"""Merge script links with drafted answers, check them, and save output/reviews/links/<paper>.json."""
import argparse
import importlib.util
import json
from pathlib import Path
import re
import sys

import jsonschema

HERE = Path(__file__).resolve().parent
_spec = importlib.util.spec_from_file_location('link_worksheet', HERE / 'worksheet.py')
worksheet = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(worksheet)
from scripts import review_execution as execution
from scripts.review_compare import linear

SCHEMA = json.loads((HERE.parent / 'references/output.schema.json').read_text())
LINKS = Path('output/reviews/links')


def build(paper_id, answers=None, root=worksheet.ROOT, work=None):
    """The link file for one paper, from script links plus drafted answers."""
    root, answers = Path(root), answers or {}
    drafted = {k: v['estimate'] for k, v in answers.items() if isinstance(v, dict) and 'estimate' in v}
    work = work or worksheet.prepare(paper_id, root, drafted)
    fits, notes = [], list(answers.get('review_notes', []))
    if unknown := set(answers) - {f['key'] for f in work['fits']} - {'review_notes'}:
        raise ValueError('answers for unknown fits: ' + ', '.join(sorted(unknown)))
    for fit in work['fits']:
        if 'problem' in fit:
            notes.append(f"{fit['result_set_id']}: {fit['problem']}")
            continue
        given = answers.get(fit['key'], {})
        links = []
        for row in fit['rows']:
            answer = given.get(row['parameter_id'])
            base = {
                'parameter_id': row['parameter_id'], 'research_interest': row['research_interest'],
                'estimate': answer.get('estimate') if answer else None,
                'statistic_expression': answer.get('statistic_expression') if answer else None}
            if answer and 'confirm' in answer:
                if not row.get('suggested'):
                    raise ValueError(f"{fit['key']}/{row['parameter_id']}: nothing was suggested to confirm")
                links.append(base | {'link': 'linked', 'expression': f"_b[{row['suggested']}]", 'scale': answer.get('scale', 1),
                                     'method': 'drafted', 'basis': answer['confirm'], 'reason': None})
            elif answer and 'expression' in answer:
                links.append(base | {'link': 'linked', 'expression': answer['expression'], 'scale': answer.get('scale', 1),
                                     'method': 'drafted', 'basis': answer.get('basis'), 'reason': None})
            elif answer:
                kind = 'no_counterpart' if 'no_counterpart' in answer else 'unclear'
                links.append(base | {'link': kind, 'expression': None, 'scale': None, 'method': 'drafted', 'basis': None,
                                     'reason': answer[kind]})
            elif row['link']:
                links.append(base | {'link': 'linked', 'expression': f"_b[{row['link']}]", 'scale': 1, 'method': row['method'],
                                     'basis': None, 'reason': None})
            elif row['method'] == 'absorbed':
                links.append(base | {'link': 'no_counterpart', 'expression': None, 'scale': None, 'method': 'script',
                                     'basis': None, 'reason': 'Stata absorbs the fixed effects, so its constant is not the paper intercept.'})
            elif row['method'] == 'other_kind':
                links.append(base | {'link': 'no_counterpart', 'expression': None, 'scale': None, 'method': 'script', 'basis': None,
                                     'reason': f"The paper prints a {row['estimate_kind'].replace('_', ' ')} next to the coefficient; Stata stores the coefficient."})
            elif row['method'] == 'difference':
                links.append(base | {'link': 'no_counterpart', 'expression': None, 'scale': None, 'method': 'script', 'basis': None,
                                     'reason': 'Difference between two printed columns; each column is compared on its own.'})
            elif row['method'] == 'omitted':
                links.append(base | {'link': 'no_counterpart', 'expression': None, 'scale': None, 'method': 'script',
                                     'basis': None, 'reason': f"Stata omitted {row['dropped']} from the estimate."})
            else:
                links.append(base | {'link': 'unclear', 'expression': None, 'scale': None, 'method': 'script', 'basis': None,
                                     'reason': 'Not linked by script and not drafted yet.'})
        fits.append({k: fit[k] for k in ('model_id', 'result_set_id', 'cell_id', 'table')} | {
            'estimate': given.get('estimate', fit['estimate']), 'estimate_basis': given.get('estimate_basis', fit['estimate_basis']),
            'links': links} | ({'tests': [test_link(t, given.get('tests', {}).get(t['parameter_id'])) for t in fit['tests']]} if fit['tests'] else {})
            | ({'alternatives': [{'expressions': None} | x for x in given['alternatives']]} if given.get('alternatives') else {}))
    pending = any(x['link'] == 'unclear' for f in fits for x in [*f['links'], *f.get('tests', [])]) or any(f['estimate'] is None and f['links'] for f in fits)
    place = lambda p: {'path': str(Path(p).relative_to(root)), 'sha256': worksheet.sha(p)}
    return {'schema_version': '1.0', 'paper_id': paper_id, 'status': 'needs_review' if pending else 'complete',
            'inputs': {'model_record': place(work['record']), 'notebook': place(work['notebook'])}, 'fits': fits, 'review_notes': notes}


def test_link(test, answer):
    """The saved form of one drafted answer for a joint or difference test."""
    base = {'parameter_id': test['parameter_id'], 'link': 'linked', 'scalars': None, 'difference': None, 'basis': None, 'reason': None}
    if answer and ('scalars' in answer or 'difference' in answer):
        return base | {k: answer[k] for k in ('scalars', 'difference', 'basis') if k in answer}
    kind = 'no_counterpart' if answer and 'no_counterpart' in answer else 'unclear'
    return base | {'link': kind, 'reason': (answer or {}).get(kind, 'Not drafted yet.')}


def test_problems(fit, source, captured, others):
    """Errors in the links of one fit's joint and difference tests. `others` finds the stored estimate of another fit."""
    errors, here = [], fit['result_set_id']
    if [t['parameter_id'] for t in fit.get('tests', [])] != [t['parameter_id'] for t in source['tests']]:
        errors.append(f'{here}: tests differ from verification.research_tests in the model record')
    for test in fit.get('tests', []):
        where = f"{here}/{test['parameter_id']}"
        for name in (test['scalars'] or {}).values():
            if name is not None and name not in captured.get(fit['estimate'], {'scalars': {}})['scalars']:
                errors.append(f'{where}: no stored scalar {name}')
        for side in test['difference'] or []:
            other = others(side['model_id'], side['result_set_id'])
            if other is None:
                errors.append(f"{where}: no stored estimate for {side['model_id']}/{side['result_set_id']}")
                continue
            try:
                absent = [t for t in linear(side['expression']) if t not in other['terms']]
            except ValueError as error:
                errors.append(f'{where}: {error}')
                continue
            if absent:
                errors.append(f"{where}: no such term: {', '.join(absent)}")
    return errors


def alternative_problems(fit, captured):
    """Each other reading must be a different stored estimate that holds every linked research-interest row."""
    errors, focal = [], {x['parameter_id']: x['expression'] for x in fit['links'] if x['research_interest'] and x['link'] == 'linked'}
    for other in fit.get('alternatives', []):
        here = f"{fit['result_set_id']}/{other['reading']}"
        source = captured(other).get(other['estimate'])
        if (other['cell_id'], other['table'], other['estimate']) == (fit['cell_id'], fit['table'], fit['estimate']):
            errors.append(f'{here}: this is the main estimate')
        if source is None:
            errors.append(f"{here}: no stored estimate {other['estimate']}; run the review's run step first")
            continue
        if extra := set(other['expressions'] or {}) - set(focal):
            errors.append(f"{here}: not linked research-interest rows: {', '.join(sorted(extra))}")
        for row, expression in (focal | (other['expressions'] or {})).items():
            try:
                absent = [t for t in linear(expression) if t not in source['terms']]
            except ValueError as error:
                absent = [str(error)]
            if absent:
                errors.append(f"{here}/{row}: no such term: {', '.join(absent)}")
    return errors


def problems(links, root=worksheet.ROOT, work=None):
    """Everything wrong with a link file. An empty list means it can be used."""
    root = Path(root)
    errors = [f"{'/'.join(map(str, e.path))}: {e.message[:200]}" for e in jsonschema.Draft202012Validator(SCHEMA).iter_errors(links)]
    if errors:
        return errors
    for name, item in links['inputs'].items():
        if not (root / item['path']).is_file() or worksheet.sha(root / item['path']) != item['sha256']:
            errors.append(f'{name} changed after these links were written')
    if errors:
        return errors
    work = work or worksheet.prepare(links['paper_id'], root)
    place = lambda f: (f['model_id'], f['result_set_id'], f['table'])
    known = {place(f): f for f in work['fits'] if 'problem' not in f}
    if sorted(known) != sorted(place(f) for f in links['fits']):
        errors.append('fits do not match the package')

    def estimates(fit):
        return {f['name']: f for f in execution.captured(links['paper_id'], {
            'cell_id': fit['cell_id'], 'stored': fit['cell_id'] is None, 'table_basename': fit['table']}, root)}

    def other(model_id, result_set_id):
        found = [f for f in links['fits'] if (f['model_id'], f['result_set_id']) == (model_id, result_set_id)]
        return estimates(found[0]).get(found[0]['estimate']) if found else None

    for fit in links['fits']:
        source = known.get(place(fit))
        if not source:
            continue
        here = fit['result_set_id']
        captured = estimates(fit)
        errors += test_problems(fit, source, captured, other)
        if fit['estimate'] is not None and fit['estimate'] not in captured:
            errors.append(f"{here}: no stored estimate {fit['estimate']}")
            continue
        if [x['parameter_id'] for x in fit['links']] != [r['parameter_id'] for r in source['rows']]:
            errors.append(f'{here}: rows are missing, added or reordered')
        if [x['research_interest'] for x in fit['links']] != [r['research_interest'] for r in source['rows']]:
            errors.append(f'{here}: research-interest marks differ from the model record')
        errors += alternative_problems(fit, lambda x: {f['name']: f for f in execution.captured(
            links['paper_id'], {'cell_id': x['cell_id'], 'table_basename': x['table']}, root)})
        single = {}
        for link in fit['links']:
            if link['link'] != 'linked':
                continue
            try:
                weights = linear(link['expression'])
                tested = linear(link['statistic_expression']) if link['statistic_expression'] else {}
            except ValueError as error:
                errors.append(f"{here}/{link['parameter_id']}: {error}")
                continue
            chosen = link['estimate'] or fit['estimate']
            if chosen not in captured:
                errors.append(f"{here}/{link['parameter_id']}: no stored estimate {chosen}")
                continue
            absent = [t for t in {**weights, **tested} if t not in captured[chosen]['terms']]
            if absent:
                errors.append(f"{here}/{link['parameter_id']}: no such term: {', '.join(absent)}")
            if len(weights) == 1:
                term = (chosen, next(iter(weights)))
                if term in single:
                    errors.append(f"{here}: {term[1]} is linked to both {single[term]} and {link['parameter_id']}")
                single[term] = link['parameter_id']
    return errors


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('paper_id')
    parser.add_argument('--answers', type=Path)
    parser.add_argument('--check', action='store_true', help='check the saved file without rewriting it')
    parser.add_argument('--root', type=Path, default=worksheet.ROOT)
    args = parser.parse_args()
    target = args.root / LINKS / f'{args.paper_id}.json'
    links = json.loads(target.read_text()) if args.check else build(
        args.paper_id, json.loads(args.answers.read_text()) if args.answers else None, args.root)
    if other := [x for f in links['fits'] for x in f.get('alternatives', [])]:
        execution.run([args.paper_id], root=args.root, also=other, progress=None)
    errors = problems(links, args.root)
    if errors:
        sys.exit('\n'.join(errors))
    if not args.check:
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(json.dumps(links, indent=1, ensure_ascii=False) + '\n')
    count = [x['link'] for f in links['fits'] for x in [*f['links'], *f.get('tests', [])]]
    print(f"{args.paper_id}: {links['status']}, " + ', '.join(f'{count.count(k)} {k}' for k in ('linked', 'no_counterpart', 'unclear')))


if __name__ == '__main__':
    main()
