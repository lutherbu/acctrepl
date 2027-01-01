"""The three result files: one row per statistic, per model and per paper, with the original period and the longer sample side by side.

published   the number in the paper
reproduced  our estimate for the paper's own period
extended    our estimate with later years added; blank where there is no extension

Standard errors, t and p belong to `test_expression` where a row has one: some tables print a group mean beside the test of a difference.
"""
from collections import Counter, defaultdict
import csv
import json
from pathlib import Path

TABLES = {'statistics': Path('review/statistics.csv'), 'models': Path('review/models.csv'), 'papers': Path('review/papers.csv')}
CATALOG, EXTENSIONS = Path('docs/papers.csv'), Path('output/replications/packages')
MODEL, EXTENDED = ('paper_id', 'model_id', 'result_set_id'), ('extended_full', 'extended_partial')
PARTS = [f'{part}_years_{k}' for part in ('original', 'added') for k in ('b', 'se', 'p')]
# column in the result file: column in the step file
STATISTIC = {k: k for k in (*MODEL, 'parameter_id', 'label', 'research_interest')} | {
    'statistic': 'quantity', 'published': 'published', 'reproduced': 'reproduced', 'extended': '', 'reproduced_verdict': 'outcome', 'extended_verdict': '',
    'extended_against_reproduced': '', 'reproduced_se': 'reproduced_se', 'reproduced_p': 'reproduced_p', 'extended_se': '', 'extended_p': '',
    'published_p_low': 'published_p_low', 'published_p_high': 'published_p_high', 'published_p_source': 'published_p_source', 'borderline': 'borderline',
    'difference': 'difference', 'ratio': 'ratio', 'equal_at_printed_precision': 'equal_at_printed_precision', **dict.fromkeys(PARTS, ''),
    'estimate_kind': 'estimate_kind', 'extraction': 'extraction', 'note': 'note', 'extended_note': '', 'cell_id': 'cell_id', 'link': 'link', 'expression': 'expression', 'test_expression': 'test_expression', 'method': 'method'}
LONGER_STATISTIC = {k: k for k in ('extended', 'extended_se', 'extended_p', *PARTS)} | {
    'extended_verdict': 'against_paper', 'extended_against_reproduced': 'against_reproduction'}
COUNTS = ('research_rows', 'research_tested', 'research_pass', 'research_insignificant_in_paper', 'research_open', 'all_tested', 'all_pass')
MODELS = {k: k for k in MODEL} | {
    'reproduced_verdict': 'result', 'extended_verdict': '', 'change': '', 'extended_against_reproduced': '', 'extended_status': '',
    'published_n': 'published_n', 'reproduced_n': 'reproduced_n', 'extended_n': '', 'extended_n_original_years': '', 'extended_n_added_years': '',
    **{k: k for k in COUNTS}, 'extended_research_tested': '', 'extended_research_pass': '', 'judged_on': 'judged_on', 'what_changed': '',
    'clustering': 'clustering', 'clustering_paper': 'clustering in paper', 'clustering_stata': 'clustering in Stata',
    'fixed_effects': 'fixed effects', 'fixed_effects_paper': 'fixed effects in paper', 'fixed_effects_stata': 'fixed effects in Stata',
    'other_readings': 'other_readings', 'depends_on_reading': 'depends_on_reading', 'extended_other_readings': '', 'extended_depends_on_reading': '',
    'original_years_verdict': '', 'original_years_n': '', 'added_years_verdict': '', 'added_years_n': '', 'split': '', 'why_not_split': '', 'unit_factor': 'unit_factor',
    'cell_id': 'cell_id', 'table': 'table', 'estimate': 'estimate', 'estimate_basis': 'estimate_basis', 'command': 'command', 'rows': 'rows', 'linked': 'linked',
    'ran_clean': 'ran_clean', 'run_error': 'run_error', 'table_difference': 'table_difference', 'table_difference_explained': 'table_difference_explained',
    'extended_key': '', 'extended_ran_clean': '', 'extended_note': ''}
LONGER_MODEL = {
    'extended_verdict': 'in_longer_period', 'change': 'change', 'extended_against_reproduced': 'against_reproduction', 'extended_status': 'status',
    'extended_n': 'extended_n', 'extended_n_original_years': 'original_n', 'extended_n_added_years': 'added_n', 'extended_research_tested': 'research_tested',
    'extended_research_pass': 'research_pass', 'what_changed': 'what_changed', 'extended_other_readings': 'other_readings', 'extended_depends_on_reading': 'depends_on_reading',
    'original_years_verdict': 'original_years', 'original_years_n': 'original_years_n', 'added_years_verdict': 'added_years', 'added_years_n': 'added_years_n',
    'split': 'split', 'why_not_split': 'why_not_split', 'extended_key': 'key', 'extended_ran_clean': 'ran_clean', 'extended_note': 'note'}
CHANGES = {'held': 'held', 'gained': 'gained', 'lost': 'lost', 'still_fails': 'still fails', 'null_became_significant': 'null result became significant'}


def read(path):
    if not Path(path).is_file():
        return []
    with Path(path).open(newline='', encoding='utf-8-sig') as handle:
        return list(csv.DictReader(handle))


def save(path, rows, names):
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open('w', newline='', encoding='utf-8') as handle:
        writer = csv.DictWriter(handle, names, extrasaction='raise')
        writer.writeheader()
        writer.writerows(rows)


def pick(row, columns):
    return {new: row.get(old) or '' for new, old in columns.items()}


def key(row, *more):
    return tuple(row.get(k) or '' for k in (*MODEL, *more))


def statistics(numbers, longer):
    later = {key(r, 'parameter_id', 'quantity'): r for r in longer}
    rows = []
    for r in numbers:
        row, more = pick(r, STATISTIC), later.pop(key(r, 'parameter_id', 'quantity'), None)
        if more:
            row |= pick(more, LONGER_STATISTIC) | {'extended_note': more['note'] if (more.get('note') or '') != row['note'] else ''}
        rows.append(row)
    if later:
        raise ValueError(f'{len(later)} extended statistics have no original row, first {next(iter(later))}')
    return rows


def models(fits, longer):
    """One row per regression. Author packages that stopped before any regression report whole stages instead; those cover all their regressions."""
    known, later, stages = {key(f) for f in fits}, {}, defaultdict(list)
    for f in longer:
        if key(f) in known:
            later[key(f)] = f
        else:
            stages[f['paper_id']].append(f)
    for paper_id, found in stages.items():
        if {f['status'] for f in found} & set(EXTENDED) or any(k[0] == paper_id for k in later):
            raise ValueError(f'{paper_id} extends something that is not one of its regressions')
    rows = []
    for f in fits:
        more = later.get(key(f)) or next(({'status': s['status'], 'note': s['note']} for s in stages[f['paper_id']]), {})
        rows.append(pick(f, MODELS) | pick(more, LONGER_MODEL))
    return rows


def papers(models_, statistics_, checked, catalog, notes, outcomes):
    """One row per paper. Shares count the regressions with a pass or fail."""
    mine = defaultdict(lambda: ([], [], []))
    for i, rows in enumerate((models_, statistics_, checked)):
        for r in rows:
            mine[r['paper_id']][i].append(r)
    out = []
    for paper_id in sorted({m['paper_id'] for m in models_}):
        fits, numbers, items = mine[paper_id]
        paper, row = catalog.get(paper_id, {}), {'paper_id': paper_id}
        row |= {'title': paper.get('title', ''), 'authors': paper.get('authors', ''), 'year': paper.get('publication_year', ''), 'journal': paper.get('journal_name', ''), 'doi': paper.get('doi', ''),
                'models': len(fits)}
        longer = [f for f in fits if f['extended_status'] in EXTENDED]
        for name, group in (('reproduced', fits), ('extended', longer)):
            count = Counter(f[f'{name}_verdict'] for f in group)
            judged, empty = count['pass'] + count['fail'], name == 'extended' and not longer
            if name == 'extended':
                row |= {'extended_outcome': outcomes.get(paper_id, ''), 'extended_models': len(longer) if paper_id in outcomes else ''}
            row |= {f'{name}_pass': '' if empty else count['pass'], f'{name}_fail': '' if empty else count['fail'],
                    f'{name}_share_pass': round(count['pass'] / judged, 3) if judged else '',
                    f'{name}_not_judged': '; '.join(f'{n} {k}' for k, n in count.most_common() if k not in ('pass', 'fail'))}
            tested = Counter(r[f'{name}_verdict'] for r in numbers if r['research_interest'] == 'True' and r['statistic'] in ('coefficient', 'test'))
            row |= {f'{name}_research_tested': '' if empty else sum(n for k, n in tested.items() if k == 'pass' or k.startswith('fail')),
                    f'{name}_research_pass': '' if empty else tested['pass']}
        changes = Counter(f['change'] for f in longer)
        row |= {k: changes[v] if longer else '' for k, v in CHANGES.items()}
        against = Counter(f['extended_against_reproduced'] for f in longer)
        row |= {'same_conclusion_as_reproduced': against['same conclusion'] if longer else '', 'different_conclusion_from_reproduced': against['different conclusion'] if longer else '',
                'extraction_items': len(items), 'extraction_confirmed_in_pdf': sum(r['status'] == 'confirmed in the PDF' for r in items), 'notes': notes(paper_id)}
        out.append(row)
    return out


def keep_extension(rows, published, papers_, columns, *more):
    """Papers reviewed again without the private evidence of their extension keep its columns from the last run."""
    last = {key(r, *more): r for r in published if r['paper_id'] in papers_}
    return [r | {c: last[key(r, *more)][c] for c in columns} if key(r, *more) in last else r for r in rows]


def write(root, steps, checked, notes, current):
    """Write the three files. Papers in `current` that have no step files here keep the rows of the last run."""
    step = {n: read(steps / f'{n}.csv') for n in ('numbers', 'fits', 'extended_numbers', 'extended_fits')}
    found = {f['paper_id'] for f in step['fits']}
    if not found:
        return
    for name in ('extended_numbers', 'extended_fits'):
        step[name] = [r for r in step[name] if r['paper_id'] in found]
    fits = models(step['fits'], step['extended_fits'])
    numbers = statistics(step['numbers'], step['extended_numbers'])
    published = {name: read(root / path) for name, path in TABLES.items()}
    alone = found - {r['paper_id'] for r in step['extended_fits']}
    fits = keep_extension(fits, published['models'], alone, LONGER_MODEL)
    numbers = keep_extension(numbers, published['statistics'], alone, [*LONGER_STATISTIC, 'extended_note'], 'parameter_id', 'statistic')
    outcomes = {p: json.loads((root / EXTENSIONS / p / 'report.json').read_text())['outcome'] for p in found if (root / EXTENSIONS / p / 'report.json').is_file()}
    table = papers(fits, numbers, checked, {r['paper_id']: r for r in read(root / CATALOG)}, notes, outcomes)
    for name, rows in (('statistics', numbers), ('models', fits), ('papers', table)):
        kept = [r for r in published[name] if r['paper_id'] in current and r['paper_id'] not in found]
        names = list((rows or kept or [{}])[0])
        if any(set(r) != set(names) for r in kept):
            raise ValueError(f'{TABLES[name]} has other columns; run the review for all papers')
        save(root / TABLES[name], sorted(kept + rows, key=lambda r: r['paper_id']), names)
    print('results:', ', '.join(f'{p}' for p in TABLES.values()))
