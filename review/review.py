#!/usr/bin/env python3
"""Script-based review of extractions, reruns and results. Makes no model calls.

  review.py extraction   check model records against the parsed papers
  review.py run          rerun package cells and capture full-precision estimates
  review.py links        report which paper rows still lack a link to a Stata term
  review.py compare      compare published and reproduced numbers under a match rule
  review.py queue        list what the scripts could not settle, by cause, and write summary.md
  review.py all          everything above, in that order
  review.py extended     review the extended-sample replications; not part of `all`

The results are review/statistics.csv, review/models.csv and review/papers.csv. Summaries, checks and open cases
go to output/reviews/, where the files of `extended` start with extended_. Reruns and caches stay in .local/reviews/.
Add --papers ID [ID ...] to review only some papers. Papers whose data, parsed text or private job is not in this
checkout keep their published results.
"""
import argparse
from collections import Counter, defaultdict
from concurrent.futures import ThreadPoolExecutor
import csv
from datetime import datetime, timezone
import hashlib
import importlib.util
import json
from multiprocessing import Pool
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
if not __package__:                          # run as a file: the project root comes first, so that `review` is the folder, not this file
    sys.path.insert(0, str(ROOT))
from review import review_compare, review_execution, review_extended, review_extraction as extraction, review_position, review_tables

OUT, RULES = Path('output/reviews'), Path('review/review_rules.json')
STEPS = review_execution.WORK / 'steps'                # private: what the three files in review/ are built from
PDF_CHECKS = Path('output/reviews/pdf_checks.json')
EXPLAINED = Path('output/reviews/extended_explanations.json')
SETTLED = {extraction.VERIFIED, extraction.INCLUDED, extraction.OMITTED, extraction.CONFIRMED}
SOURCE = {extraction.UNREADABLE}


def save(path, rows, first=()):
    path.parent.mkdir(parents=True, exist_ok=True)
    names = list(dict.fromkeys([*first, *(k for r in rows for k in r)]))
    with path.open('w', newline='', encoding='utf-8') as handle:
        writer = csv.DictWriter(handle, names)
        writer.writeheader()
        writer.writerows(rows)


def read(path):
    with Path(path).open(newline='', encoding='utf-8') as handle:
        return list(csv.DictReader(handle))


def merge(path, rows, papers, first=()):
    """Replace the reviewed papers and keep the others from the last run."""
    if papers and path.is_file():
        rows = [r for r in read(path) if r['paper_id'] not in papers] + rows
    save(path, sorted(rows, key=lambda r: r['paper_id']), first)
    return rows


def here(papers, wanted, missing, what):
    """The papers that can be reviewed in this checkout, and the ones whose rows to replace (empty: all). The others keep the rows of the last run."""
    absent = sorted(p for p in papers if missing(p))
    if not absent:
        return papers, wanted
    print(f"{len(absent)} papers keep their published results; {what} not in this checkout: {', '.join(absent[:5])}{' ...' if absent[5:] else ''}")
    left = [p for p in papers if p not in absent]
    return left, set(left)


def not_reviewed(root, name, published):
    """Published papers without step files here. A summary written now would leave them out."""
    path = root / STEPS / f'{name}.csv'
    left = set(published) - {r['paper_id'] for r in (read(path) if path.is_file() else [])}
    if left:
        print(f'Summary and open cases stay as published: {len(left)} of {len(set(published))} papers were not reviewed in this checkout')
    return left


def model_papers(root, papers):
    return sorted(p for p in (root / 'output/models/records').glob('*.json') if not papers or p.stem in papers)


def package_papers(root, papers):
    found = {p.parent.name for p in (root / review_execution.PACKAGES).glob('*/accepted.json')} | set(review_execution.author.papers(root))
    return sorted(p for p in found if not papers or p in papers)


def _extract(job):
    root, path, checks = job
    record, reading, error = extraction.load(root, path)
    if error:
        return [{'paper_id': path.stem, 'role': 'model', 'check': 'reading', 'status': extraction.UNREADABLE, 'cause': error}]
    return extraction.confirm(extraction.review(record, reading, _places(root, record)), checks, record) if reading else []


def _places(root, record):
    """How to check a value's column on the PDF page; None without the PDF."""
    pages = review_position.pages_of(root, record)
    return pages and (lambda stream, placed, row: review_position.grade(stream, placed, row, pages))


def step_extraction(root, papers, workers):
    path = root / PDF_CHECKS
    checks = json.loads(path.read_text())['papers'] if path.is_file() else {}
    with Pool(min(workers, 8)) as pool:
        rows = [r for found in pool.imap_unordered(_extract, [(root, p, checks.get(p.stem)) for p in model_papers(root, papers)], chunksize=4) for r in found]
    unread = {r['paper_id'] for r in rows if r.get('cause') == extraction.NO_READING}
    done, papers = here(sorted({r['paper_id'] for r in rows}), papers, unread.__contains__, 'their parsed text is')
    if not done:
        return
    rows = merge(root / OUT / 'extraction.csv', [r for r in rows if r['paper_id'] not in unread], papers)
    for role in ('research interest', 'other', 'model'):
        count = Counter(r['status'] for r in rows if r['role'] == role)
        print(f"{role}: {sum(count.values())} checked, {sum(count[s] for s in SETTLED)} settled, "
              + ', '.join(f'{n} {s}' for s, n in count.most_common() if s not in SETTLED))


def one_record(root, path):
    """Open items of a record that is not published yet, for the extraction skill. Writes nothing."""
    record, reading, error = extraction.load(root, path)
    if error or not reading:
        raise SystemExit(error or 'the record has no models or no source_inputs.reading')
    left = [r for r in extraction.review(record, reading, _places(root, record)) if r['status'] not in SETTLED and r['cause'] != extraction.IMAGE
            and (r['role'] != 'other' or r['check'] == 'included')]
    for r in left:
        where = '/'.join(str(r[k]) for k in ('model_id', 'result_set_id', 'parameter_id') if r[k])
        print(f"{where} | {r['label'] or ''} | {r['check']} | {r['status']} | recorded {r['recorded']} | page {r['page']} line {r['line']}: "
              f"{r['text']} | {r['cause'] or r['note'] or ''}")
    print(f'{len(left)} open')


def step_run(root, papers, workers, timeout, force):
    todo, _ = here(package_papers(root, papers), papers, lambda p: review_execution.lacks_data(p, root), 'their data are')
    results = review_execution.run(todo, workers, timeout, root, force)
    print(f"{len(results)} cells, {sum(r['clean'] for r in results)} clean, {sum(bool(r['table_differences']) for r in results)} with a table that "
          f"differs from the published one, {sum(r['cached'] for r in results)} reused")


def validator(root):
    path = root / 'skills/link-reported-results/scripts/validate_links.py'
    spec = importlib.util.spec_from_file_location('validate_links', path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def _links(job):
    root, paper_id = job
    module = validator(root)
    work = module.worksheet.prepare(paper_id, root)
    file = root / module.LINKS / f'{paper_id}.json'
    if not file.is_file():
        rows = [r for f in work['fits'] for r in f['rows']]
        return paper_id, 'no link file', len(rows), sum(len(module.worksheet.unsettled(f)) for f in work['fits']), []
    links = json.loads(file.read_text())
    states = [x['link'] for f in links['fits'] for x in f['links']]
    return paper_id, links['status'], len(states), states.count('unclear'), module.problems(links, root, work)


def step_links(root, papers, workers):
    todo, papers = here(package_papers(root, papers), papers, lambda p: review_execution.lacks_estimates(p, root), 'their data are')
    todo = [p for p in todo if any((f.get('cell_id') or f.get('stored')) and not f.get('blocked_reason') for f in review_execution.fits_of(p, root)[1])]
    if not todo:
        return
    with Pool(min(workers, 8)) as pool:
        found = pool.map(_links, [(root, p) for p in todo], chunksize=2)
    for paper_id, status, rows, waiting, errors in found:
        if status != 'complete' or errors:
            print(f"{paper_id}: {status}, {waiting} of {rows} rows open" + ''.join(f'\n  {e}' for e in errors[:5]))
    merge(root / OUT / 'links.csv', [{'paper_id': p, 'status': s, 'rows': n, 'open': w, 'errors': '; '.join(e)} for p, s, n, w, e in found], papers)
    print(f"{len(found)} papers, {sum(s == 'complete' and not e for _, s, _, _, e in found)} complete, "
          f"{sum(bool(e) for *_, e in found)} rejected")


def _compare(job):
    root, paper_id, rules, grades = job
    return review_compare.compare(paper_id, root, rules, grades)


def link_notes(root, paper_id):
    """Remarks saved with a paper's links, such as inferred units or a pass that rests on few observations."""
    path = root / 'output/reviews/links' / f'{paper_id}.json'
    return ' | '.join(json.loads(path.read_text())['review_notes']) if path.is_file() else ''


def step_compare(root, papers, workers, rules):
    grades = defaultdict(lambda: defaultdict(dict))
    checked = root / OUT / 'extraction.csv'
    for r in read(checked) if checked.is_file() else []:
        if r['role'] == 'research interest' and r['check'] in extraction.FIELDS:
            grades[r['paper_id']][(r['model_id'], r['result_set_id'], r['parameter_id'])][r['check']] = r['status']
        elif r['check'] == 'included' and r['parameter_id']:
            grades[r['paper_id']][(r['model_id'], r['result_set_id'], r['parameter_id'])]['estimate'] = r['status']
    todo, papers = here(package_papers(root, papers), papers, lambda p: review_execution.lacks_estimates(p, root), 'their data are')
    if not todo:
        return
    with Pool(min(workers, 8)) as pool:
        found = pool.map(_compare, [(root, p, rules, dict(grades[p])) for p in todo], chunksize=2)
    numbers = merge(root / STEPS / 'numbers.csv', [r for n, _ in found for r in n], papers)
    fits = merge(root / STEPS / 'fits.csv', [r for _, f in found for r in f], papers)
    papers_out = []
    for paper_id in sorted({f['paper_id'] for f in fits}):
        mine = [f for f in fits if f['paper_id'] == paper_id]
        count = Counter(f['result'] for f in mine)
        judged = count['pass'] + count['fail']
        papers_out.append({'paper_id': paper_id, 'fits': len(mine), 'pass': count['pass'], 'fail': count['fail'],
                           'share_pass': round(count['pass'] / judged, 3) if judged else None, 'open': count['open'],
                           **{k: n for k, n in count.items() if k not in ('pass', 'fail', 'open')}, 'notes': link_notes(root, paper_id)})
    save(root / STEPS / 'papers.csv', papers_out)
    write_tables(root)
    (root / OUT / 'rules_used.json').write_text(json.dumps(rules))
    print('rule:', json.dumps(rules))
    print('fits:', ', '.join(f'{n} {k}' for k, n in Counter(f['result'] for f in fits).most_common()))
    if other := [f for f in fits if f.get('other_readings')]:
        print(f"{len(other)} described in more than one way, {sum(f['depends_on_reading'] == 'yes' for f in other)} with a verdict that depends on the reading")
    for interest, name in (('True', 'research-interest rows'), ('False', 'other rows')):
        count = Counter(r.get('outcome') for r in numbers if r['quantity'] in ('coefficient', 'test') and str(r.get('research_interest')) == interest)
        print(f'{name}:', ', '.join(f'{n} {k}' for k, n in count.most_common()))


def rounding(difference):
    """Whether a regenerated table differs from the published one only in its last printed digits."""
    size = re.search(r'largest relative difference ([\d.e+-]+),', difference)
    return ', last digit only,' in difference or bool(size) and float(size[1]) < 1e-6


def significance_read(root):
    """What the PDF says about a row's test: None if it prints no test, 'insignificant' if its text says so.

    A reading lapses when the PDF changes.
    """
    found = {}
    for paper_id, checks in json.loads((root / PDF_CHECKS).read_text())['papers'].items() if (root / PDF_CHECKS).is_file() else ():
        mine = [x for x in checks['numbers'] if x['check'] == 'significance']
        if mine and json.loads((root / f'output/models/records/{paper_id}.json').read_bytes())['source_inputs']['pdf']['sha256'] == checks['pdf_sha256']:
            found |= {(paper_id, x['model_id'], x['result_set_id'], x['parameter_id']): x['recorded'] for x in mine}
    return found


def write_tables(root):
    checked = root / OUT / 'extraction.csv'
    review_tables.write(root, root / STEPS, read(checked) if checked.is_file() else [], lambda p: link_notes(root, p), set(package_papers(root, None)))


def step_queue(root):
    """Everything still open, one line per case, most frequent cause first."""
    results = root / review_tables.TABLES['papers']
    if results.is_file() and not_reviewed(root, 'fits', {r['paper_id'] for r in read(results)}):
        return
    folder, steps, queue, closed = root / OUT, root / STEPS, [], Counter()
    if (folder / 'extraction.csv').is_file():
        for r in read(folder / 'extraction.csv'):
            if r['status'] not in SETTLED and (r['role'] != 'other' or r['check'] == 'included') and r['cause'] != extraction.IMAGE:
                queue.append({'step': 'extraction', 'cause': r['cause'] or r['status'], 'paper_id': r['paper_id'], 'model_id': r['model_id'],
                              'result_set_id': r['result_set_id'], 'item': r['label'] or r['check'], 'check': r['check'], 'recorded': r['recorded'],
                              'found': r['text'], 'page': r['page'], 'line': r['line'], 'research_interest': r['role'] == 'research interest'})
    if (steps / 'fits.csv').is_file():
        sizes = json.loads((folder / 'rules_used.json').read_text())['coef_tolerance'] is not None
        for f in read(steps / 'fits.csv'):
            where = {k: f[k] for k in ('paper_id', 'model_id', 'result_set_id')} | {'item': f['cell_id'], 'research_interest': True}
            if f['result'] in ('not in the current model record', 'no link file', 'no estimate captured', 'not rerun', 'did not run cleanly'):
                queue.append(where | {'step': 'run', 'cause': f['result'], 'found': f.get('run_error')})
            if f.get('table_difference') and rounding(f['table_difference']):
                closed['rounding'] += 1
            elif f.get('table_difference_explained'):
                closed['explained'] += 1
            elif f.get('table_difference'):
                queue.append(where | {'step': 'run', 'cause': 'regenerated table differs from the published one', 'found': f['table_difference']})
            if f.get('unit_factor') and not sizes:
                closed['units'] += 1                           # the rule looks at direction and p only
            elif f.get('unit_factor'):
                queue.append(where | {'step': 'compare', 'cause': 'constant factor, probably units', 'found': f['unit_factor']})
            for name in ('clustering', 'fixed effects'):
                if f.get(name) in ('different', 'unclear'):
                    queue.append(where | {'step': 'compare', 'cause': f'{name} differs from the record', 'recorded': f[name + ' in paper'],
                                          'found': f[name + ' in Stata']})
        said = significance_read(root)
        for r in read(steps / 'numbers.csv'):
            key = r['paper_id'], r['model_id'], r['result_set_id'], r['parameter_id']
            where = {k: r[k] for k in ('paper_id', 'model_id', 'result_set_id', 'research_interest')} | {'item': r['label']}
            if r.get('outcome') in ('no reproduced p-value', 'no published significance') and (
                    r.get('note') in (review_compare.UNTESTED, review_compare.UNTESTED_ROW)
                    or said.get(key, '') is None):
                closed['no test'] += 1                         # nothing there for a person to settle
            elif r.get('outcome') in ('unclear', 'no reproduced value', 'no reproduced p-value', 'no published significance'):
                queue.append(where | {'step': 'compare', 'cause': r['outcome'], 'found': r.get('note')})
            elif r.get('borderline') == 'True' and r['research_interest'] == 'True':
                if r['outcome'].startswith('insignificant') and (said.get(key) == 'insignificant' or r['published_p_source'] == 'no stars'):
                    closed['text' if said.get(key) else 'unmarked'] += 1
                    continue
                queue.append(where | {'step': 'compare', 'cause': 'borderline published p', 'recorded': r['published'],
                                      'found': f"p between {float(r['published_p_low']):.3g} and {float(r['published_p_high']):.3g}"})
    size = Counter((q['step'], q['cause']) for q in queue)
    queue.sort(key=lambda q: (-size[(q['step'], q['cause'])], q['cause'], q['paper_id']))
    save(folder / 'queue.csv', queue, ('step', 'cause', 'paper_id', 'model_id', 'result_set_id', 'research_interest', 'item', 'check',
                                       'recorded', 'found', 'page', 'line'))
    (folder / 'summary.md').write_text(summary(root, queue, size, closed))
    print(f'{len(queue)} open cases in {folder / "queue.csv"}')
    for (step, cause), n in size.most_common(12):
        print(f'  {n:5d}  {step}: {cause}')


def table(header, rows):
    return ['| ' + ' | '.join(header) + ' |', '|' + '---|' * len(header)] + ['| ' + ' | '.join(map(str, r)) + ' |' for r in rows] + ['']


def far_off(numbers, times=10):
    """Research-interest coefficients that pass on direction and p although their size differs by `times` or more."""
    found = []
    for r in numbers:
        if r['quantity'] == 'coefficient' and r['research_interest'] == 'True' and r['outcome'] == 'pass' and r['ratio']:
            ratio = abs(float(r['ratio']))
            if ratio >= times or 0 < ratio <= 1 / times:
                found.append(r | {'times': f'{ratio:.0f} times larger' if ratio > 1 else f'{1 / ratio:.0f} times smaller'})
    return found


def summary(root, queue, size, closed):
    folder, steps = root / OUT, root / STEPS
    lines = ['# Review summary', '', f"Written {datetime.now(timezone.utc):%Y-%m-%d %H:%M} UTC by `review/review.py`. No model calls.", '']
    settled = opened = 0
    if (folder / 'extraction.csv').is_file():
        rows = read(folder / 'extraction.csv')
        lines += ['## 1. Extraction against the parsed paper', '']
        body = []
        for role in ('research interest', 'other', 'model'):
            mine = [r for r in rows if r['role'] == role]
            good, source = sum(r['status'] in SETTLED for r in mine), sum(r['status'] in SOURCE for r in mine)
            read_by_eye = sum(r['status'] == extraction.CONFIRMED for r in mine)
            settled, opened = settled + good, opened + len(mine) - good
            body.append([{'other': 'other variables (inclusion only)', 'model': 'model level'}.get(role, role + ' (numbers)'), len(mine),
                         f'{good - read_by_eye} ({(good - read_by_eye) / max(1, len(mine)):.1%})', read_by_eye, source, len(mine) - good - source])
        lines += table(['Checked', 'Items', 'Settled by script', 'Confirmed in the PDF', 'Source unreadable', 'Open'], body)
    if (steps / 'fits.csv').is_file():
        fits, numbers = read(steps / 'fits.csv'), read(steps / 'numbers.csv')
        ran = [f for f in fits if f.get('ran_clean') in ('True', 'False')]
        rules = json.loads((folder / 'rules_used.json').read_text())
        lines += ['## 2. Reruns', '', f"{len(ran)} fits rerun from the supplied data, {sum(f['ran_clean'] == 'True' for f in ran)} clean, "
                  f"{sum(bool(f.get('table_difference')) for f in ran)} with a table that differs from the published one.", '',
                  '## 3. Published against reproduced', '', f'Match rule: `{json.dumps(rules)}`', '']
        lines += table(['Fits', 'Count'], Counter(f['result'] for f in fits).most_common())
        for interest, name in (('True', 'Research-interest rows'), ('False', 'Other rows')):
            lines += table([name, 'Count'], Counter(r.get('outcome') for r in numbers if r['quantity'] in ('coefficient', 'test')
                                                     and r.get('research_interest') == interest).most_common())
        if other := [f for f in fits if f.get('other_readings')]:
            lines += ['Regressions that the paper describes in more than one way:', '']
            lines += table(['Paper', 'Column', 'Main reading', 'Other readings', 'Verdict depends on it'],
                           [[f['paper_id'], f['result_set_id'], f['result'], f['other_readings'].replace(' | ', '<br>'), f['depends_on_reading']] for f in other])
        if far := far_off(numbers):
            verdicts = {(f['paper_id'], f['model_id'], f['result_set_id']): f['result'] for f in fits}
            lines += ['Coefficients that pass on direction and p although their size is at least 10 times off (information only, no effect on the verdict):', '']
            lines += table(['Paper', 'Column', 'Coefficient', 'Published', 'Reproduced', 'Size', 'Regression'],
                           [[r['paper_id'], r['result_set_id'], r['label'], f"{float(r['published']):.4g}", f"{float(r['reproduced']):.4g}", r['times'],
                             verdicts[r['paper_id'], r['model_id'], r['result_set_id']]] for r in far])
        methods = Counter(r['method'] for r in numbers if r['quantity'] == 'coefficient')
        drafted = methods.pop('drafted', 0)
        lines += [f'Links: {sum(methods.values())} rows settled by script, {drafted} drafted by a model and checked by script.', '']
    lines += ['## Still open', ''] + (table(['Step', 'Cause', 'Cases'], [[s, c, n] for (s, c), n in size.most_common()]) if queue else ['Nothing.', ''])
    reasons = {'no test': 'coefficients for which the paper prints no test',
               'rounding': 'regressions whose regenerated table differs only by rounding',
               'explained': 'regressions whose regenerated table differs for a known reason (`specification_checks.json`)',
               'units': 'regressions in which most coefficients differ by the same factor, probably units; the match rule ignores size (`unit_factor` in `review/models.csv`)',
               'text': 'coefficients that the text of the paper calls insignificant although its table leaves p < 0.1 possible',
               'unmarked': 'coefficients without a star in a table whose weakest star stands for less than 10%; they count as insignificant, but p could still be below 0.1'}
    if any(closed.values()):
        lines += ['Not listed because there is nothing to settle:', ''] + table(['Cases', 'Count'], [[text, closed[k]] for k, text in reasons.items() if closed[k]])
    history = root / review_execution.WORK / 'rounds.json'
    history.parent.mkdir(parents=True, exist_ok=True)
    past = json.loads(history.read_text()) if history.is_file() else []
    past.append({'time': f'{datetime.now(timezone.utc):%Y-%m-%d %H:%M}', 'settled': settled, 'open_extraction': opened, 'queue': len(queue)})
    history.write_text(json.dumps(past))
    lines += ['## Rounds', ''] + table(['Time (UTC)', 'Extraction items settled', 'Extraction items open', 'Queue'], [list(r.values()) for r in past[-15:]])
    return '\n'.join(lines)


def _extended(job):
    root, paper_id, rules, place = job
    report = review_extended.read(root / review_extended.PACKAGES / paper_id / 'report.json')
    return review_extended.review(paper_id, root, rules, report, place) if place else review_extended.without_run(paper_id, report, root)


def step_extended(root, papers, workers, timeout, rules, force):
    """Check, rerun and compare every extension that has a private job."""
    found, state = {}, {}
    for paper_id in review_extended.papers(root, papers):
        report = review_extended.read(root / review_extended.PACKAGES / paper_id / 'report.json')
        found[paper_id] = None
        if not any(a['status'] in review_extended.EXTENDED for a in report['analyses']):
            state[paper_id] = 'nothing to rerun'
        else:
            found[paper_id] = review_extended.job_of(paper_id, report, root)
            state[paper_id] = 'rerun' if found[paper_id] else review_extended.NO_JOB
            if found[paper_id]:
                found[paper_id] = found[paper_id], review_extended.extension_of(paper_id, root, report, found[paper_id])
    done, papers = here(sorted(found), papers, lambda p: state[p] == review_extended.NO_JOB, 'the private job behind their extension is')
    if not done:
        return
    found, state = {p: found[p] for p in done}, {p: state[p] for p in done}
    folder, hashes, runs = root / OUT, review_execution.Hashes(root / review_execution.WORK / 'extended/hashes.json'), []
    cells = [(e, c, t) for pair in found.values() if pair for e in [pair[1]] for c, t in review_extended.cells_to_run(e)[2].items()]
    with ThreadPoolExecutor(workers) as pool:
        for r in pool.map(lambda x: review_extended.rerun(*x, hashes, timeout, force), cells):
            runs.append({'paper_id': r['paper_id'], 'cell_id': r['cell_id'], 'clean': r['clean'], 'error': r['error'], 'seconds': r['seconds'], 'reused': r['cached'],
                         'table_difference': '; '.join(f'{t}: {d}' for t, d in r['table_differences'].items()), 'estimate_difference': r['estimate_difference'], 'shift_in_standard_errors': r['shift'] or None})
            print(f"{len(runs)}/{len(cells)} {r['paper_id']} {r['cell_id']} {'ok' if r['clean'] else r['error'] or 'failed'} {r['seconds']}s", flush=True)
    hashes.save()
    todo = [(root, p, rules, found[p] and found[p][0]) for p in found if state[p] in ('rerun', 'nothing to rerun')]
    with Pool(min(workers, 8)) as pool:
        results = pool.map(_extended, todo, chunksize=1)
    for i, (name, place) in enumerate((('checks', OUT), ('numbers', STEPS), ('fits', STEPS), ('code_changes', OUT))):
        merge(root / place / f'extended_{name}.csv', [r for result in results for r in result[i]], papers)
    merge(folder / 'extended_runs.csv', runs, papers)
    merge(root / STEPS / 'extended_papers.csv', [{'paper_id': p, 'state': s} for p, s in state.items()], papers)
    write_tables(root)
    print(f'{len(found)} papers reviewed')
    if not not_reviewed(root, 'extended_papers', review_extended.papers(root)):
        (folder / 'extended_summary.md').write_text(extended_summary(root, rules, explanations(root)))
        print(f"summary in {folder / 'extended_summary.md'}")


def explanations(root):
    return json.loads((root / EXPLAINED).read_text())['papers'] if (root / EXPLAINED).is_file() else {}


def digest(lines):
    """Short checksum of what an explanation covers, so that it lapses when any of it changes."""
    return hashlib.sha256('\n'.join(sorted(lines)).encode()).hexdigest()[:16]


def extended_queue(folder, fits, explained=None):
    """What a reader still has to look at, most frequent cause first, and the number of entries that `explained` settles by cause."""
    queue = [{'cause': c['check'] + (' (unclear)' if c['status'] == 'unclear' else ''), 'paper_id': c['paper_id'], 'where': c['scope_id'], 'found': c['found'], 'expected': c['expected']}
             for c in read(folder / 'extended_checks.csv') if c['status'] != 'ok' and c['check'] != 'coefficients quoted in the report']      # free text
    for r in read(folder / 'extended_runs.csv'):
        small = r['shift_in_standard_errors'] and float(r['shift_in_standard_errors']) < review_extended.SMALL_SHIFT
        cause = ('the rerun stopped' if r['error'] or r['clean'] != 'True' else f'the rerun moves a coefficient by less than {review_extended.SMALL_SHIFT} standard errors' if small else
                 'the rerun gives other estimates' if r['estimate_difference'] or r['table_difference'] else None)
        if cause:
            queue.append({'cause': cause, 'paper_id': r['paper_id'], 'where': r['cell_id'], 'found': ' | '.join(filter(None, (r['error'], r['estimate_difference'], r['table_difference'])))})
    for f in fits:
        where = {'paper_id': f['paper_id'], 'where': review_extended.scope_of(f)}
        if f['status'] in review_extended.EXTENDED and f.get('in_longer_period') in ('open', 'no estimate captured', 'no link file', 'not rerun', 'did not run cleanly', '', None):
            queue.append(where | {'cause': 'no verdict for the longer sample', 'found': f.get('in_longer_period') or f.get('note')})
        if f.get('original_years') == 'different conclusion':
            queue.append(where | {'cause': 'the original years alone give another result than the accepted reproduction', 'found': f['what_changed']})
    groups, statements = {}, {}
    for c in read(folder / 'extended_code_changes.csv'):
        statements.setdefault((c['paper_id'], 'code: ' + c['kind']), []).append(f"{c['file']}|{c['statement']}")
    for q in queue:
        groups.setdefault((q['paper_id'], q['cause']), []).append('|'.join(q.get(k) or '' for k in ('where', 'found', 'expected')))
    marks = {key: digest(statements.get(key, lines)) for key, lines in groups.items()}
    known = {(p, cause): mark for p, entries in (explained or {}).items() for e in entries for cause, mark in e['causes'].items()}
    settled = Counter(q['cause'] for q in queue if known.get((q['paper_id'], q['cause'])) == marks[q['paper_id'], q['cause']])
    queue = [q | {'digest': marks[q['paper_id'], q['cause']]} for q in queue if known.get((q['paper_id'], q['cause'])) != marks[q['paper_id'], q['cause']]]
    size = Counter(q['cause'] for q in queue)
    return sorted(queue, key=lambda q: (-size[q['cause']], q['cause'], q['paper_id'])), size, settled


def extended_summary(root, rules, explained=None):
    folder, steps = root / OUT, root / STEPS
    fits, states = read(steps / 'extended_fits.csv'), read(steps / 'extended_papers.csv')
    queue, size, settled = extended_queue(folder, fits, explained)
    save(folder / 'extended_queue.csv', queue, ('cause', 'paper_id', 'where', 'found', 'expected', 'digest'))
    runs = read(folder / 'extended_runs.csv')
    mine = [f for f in fits if f['status'] in review_extended.EXTENDED]
    count = lambda name, rows=mine: Counter(f.get(name) or 'none' for f in rows).most_common()
    lines = ['# Review of the extended-sample replications', '', f"Written {datetime.now(timezone.utc):%Y-%m-%d %H:%M} UTC by `review/review.py extended`. No model calls.", '',
             f'Match rule: `{json.dumps(rules)}`', '']
    lines += table(['Papers', 'Count'], Counter(s['state'] for s in states).most_common()) + table(['Regressions', 'Count'], count('status', fits))
    lines += ['## Reruns', '', f"{len(runs)} cells, {sum(r['clean'] == 'True' for r in runs)} clean, {sum(not r['table_difference'] and not r['estimate_difference'] for r in runs)} "
              'with the same tables and estimates as the extension.', '', '## Longer sample against the paper', '']
    lines += table(['Original period', 'Longer sample', 'Change', 'Regressions'],
                   [[*k, n] for k, n in Counter((f['in_original_period'], f['in_longer_period'], f['change']) for f in mine).most_common()])
    lines += ['## Longer sample against our original-period estimate', ''] + table(['Verdict', 'Regressions'], count('against_reproduction'))
    split = [f for f in mine if f.get('split') == 'yes']
    lines += ['## Original years and added years alone', '', 'Information only. Each part is judged against our original-period estimate.', '']
    lines += table(['Original years alone', 'Added years alone', 'Regressions'], [[*k, n] for k, n in Counter((f['original_years'], f['added_years']) for f in split).most_common()])
    lines += table(['Not split', 'Regressions'], count('why_not_split', [f for f in mine if f.get('split') != 'yes']))
    checks = read(folder / 'extended_checks.csv')
    lines += ['## Checks', ''] + table(['Check', 'Good', 'Flagged', 'Unclear'], [[name, *(sum(c['check'] == name and c['status'] == s for c in checks) for s in ('ok', 'flag', 'unclear'))]
                                                                                for name in dict.fromkeys(c['check'] for c in checks)])
    lines += ['## To read', ''] + (table(['Cause', 'Cases'], size.most_common()) if queue else ['Nothing.', ''])
    if settled:
        lines += [f'Read and explained in `{EXPLAINED}`:', ''] + table(['Cause', 'Cases'], settled.most_common())
    return '\n'.join(lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('step', choices=('extraction', 'run', 'links', 'compare', 'queue', 'all', 'extended'))
    parser.add_argument('--papers', nargs='+', default=[])
    parser.add_argument('--rules', type=Path, help='match rule file; default review/review_rules.json')
    parser.add_argument('--workers', type=int, default=6)
    parser.add_argument('--timeout', type=int, default=1800, help='seconds per Stata cell')
    parser.add_argument('--force', action='store_true', help='rerun cells even when nothing changed')
    parser.add_argument('--record', type=Path, help='with extraction: check this one record file and only print what is open')
    parser.add_argument('--root', type=Path, default=ROOT)
    args = parser.parse_args()
    if args.record:
        if args.step != 'extraction':
            parser.error('--record goes with extraction')
        return one_record(args.root, args.record)
    rules = review_compare.check_rules(json.loads((args.rules or args.root / RULES).read_text()))
    papers, everything = set(args.papers), args.step == 'all'
    if args.step == 'extended':
        return step_extended(args.root, papers, args.workers, args.timeout, rules, args.force)
    if everything or args.step == 'extraction':
        step_extraction(args.root, papers, args.workers)
    if everything or args.step == 'run':
        step_run(args.root, papers, args.workers, args.timeout, args.force)
    if everything or args.step == 'links':
        step_links(args.root, papers, args.workers)
    if everything or args.step == 'compare':
        step_compare(args.root, papers, args.workers, rules)
    if everything or args.step == 'queue':
        step_queue(args.root)


if __name__ == '__main__':
    main()
