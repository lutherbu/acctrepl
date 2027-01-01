"""Rerun reproduction cells from their supplied data and capture full-precision estimates. Makes no model calls.

Packages are only read. Every run lives in .local/reviews/runs/<paper>/<cell>/ and is reused until the
cell code, its data or this harness changes. Set REVIEW_WORK to another private folder to rerun everything beside it.
"""
from concurrent.futures import ThreadPoolExecutor, as_completed
import csv
import hashlib
import json
from math import isclose
import os
from pathlib import Path
import re
import shutil
import subprocess
import threading
import time

from review import review_author as author
from scripts.estimate_capture import plain_equations, with_capture
from scripts.reproduction_runs import STATA, source, stata_failed

ROOT = Path(__file__).resolve().parents[1]
PACKAGES, WORK = Path('output/reproductions/packages'), Path(os.environ.get('REVIEW_WORK') or '.local/reviews')
RUNS = WORK / 'runs'
ADO = Path('scripts/stata')
THREADS = 4
SETTINGS = Path('output/reviews/rerun_settings.json')


def sha(path):
    with Path(path).open('rb') as handle:
        return hashlib.file_digest(handle, 'sha256').hexdigest()


def package(paper_id, root=ROOT):
    """The accepted reproduction package, else the author-code execution."""
    if not (Path(root) / PACKAGES / paper_id / 'accepted.json').is_file():
        return author.folder_of(paper_id, root)
    accepted = json.loads((Path(root) / PACKAGES / paper_id / 'accepted.json').read_bytes())
    return Path(root) / accepted['path']


def fits_of(paper_id, root=ROOT):
    """Fits of an accepted package, their notebook cells, and why a fit cannot be rerun."""
    folder = package(paper_id, root)
    if (folder / 'report.json').is_file() and folder.parent.name == 'packages':
        return folder, *author.fits(folder, root)
    submission = folder / 'submission.json'
    if not submission.is_file():                                   # built from a data deposit: no data here, only its tables
        fits = json.loads((folder / 'result.json').read_bytes())['fits'] if (folder / 'result.json').is_file() else []
        return folder, [{'model_id': f['model_id'], 'result_set_id': f['result_set_id'], 'cell_id': None, 'stored': True,
                         'table_basename': stored_name(folder, f.get('evidence_path')),
                         'blocked_reason': f.get('blocked_reason') if f['execution_status'] != 'executed' else None} for f in fits], {}
    fits = json.loads(submission.read_bytes())['fits']
    notebook = json.loads((folder / 'stata.ipynb').read_bytes())
    return folder, fits, {c['id']: source(c) for c in notebook['cells'] if c['cell_type'] == 'code'}


def processors(paper_id, root=ROOT):
    """Stata's processors for one paper. Some estimates found by iteration differ in their last digits, or are not found, with another number."""
    path = Path(root) / SETTINGS
    return json.loads(path.read_text())['papers'].get(paper_id, {}).get('processors', THREADS) if path.is_file() else THREADS


def instrument(code, folder, workdir, root=ROOT, threads=THREADS):
    """Same commands, read from the package folder, with a capture call before every CSV export."""
    if folder.parent == Path(root) / author.PACKAGES:              # runs unchanged next to a copy of its data
        code = author.with_capture(code, 'estimates.tsv', os.path.relpath(Path(root) / ADO, workdir))
        return f'capture set processors {threads}\n{code.rstrip()}\nexit, clear\n'
    home = os.path.relpath(folder, workdir)
    code = re.sub(r'(?<=["\s])(?:\.\./){3}resources/', os.path.relpath(Path(root) / 'output/reproductions/resources', workdir) + '/', code)
    code = re.sub(r'(?<=[\s"])(?=(?:data/|[\w./-]*\.dta\b))(?![./]*\.\./)', home + '/', code)
    # The reproduction runner passes these two locations as environment variables.
    for name, place in (('ACCTREPL_ADO', 'output/reproductions/resources/ado'), ('ACCTREPL_PROJECT_ROOT', '.')):
        code = re.sub(r'(?im)^(\s*local\s+\w+)\s*:\s*env\w*\s+' + name + r'\s*$',
                      lambda m: f'{m[1]} "{os.path.relpath(Path(root) / place, workdir)}"', code)
    code, _ = with_capture(code, 'estimates.tsv', os.path.relpath(Path(root) / ADO, workdir))
    # Stata/MP takes every core it may; a cap keeps parallel cells from slowing each other and the host.
    return f'capture set processors {threads}\n{code.rstrip()}\nexit, clear\n'


def data_names(code):
    """Data named literally in the cell."""
    return sorted(set(re.findall(r'(?<=[\s"])([\w.][\w./-]*?\.dta)\b', code)))


def data_files(code, folder):
    if folder.parent.parent.name == 'executions':
        return sorted((folder / 'work').glob('*.dta'))
    return [folder / n for n in data_names(code) if (folder / n).is_file()]


def lacks_files(paper_id, root=ROOT):
    folder = package(paper_id, root)
    return folder.parent == Path(root) / author.PACKAGES and author.lacks_files(folder)


def lacks_data(paper_id, root=ROOT):
    """Whether the licensed data behind a package are missing, as in a fresh clone. Packages compared from stored tables need none."""
    if lacks_files(paper_id, root):
        return True
    jobs = jobs_for([paper_id], root)
    return bool(jobs) and not any(data_files(code, folder) for *_, code, folder, _ in jobs)


def lacks_estimates(paper_id, root=ROOT):
    """The same for the comparison, which can also use the estimates of an earlier rerun."""
    return lacks_files(paper_id, root) or not (Path(root) / RUNS / paper_id).is_dir() and lacks_data(paper_id, root)


class Hashes:
    """File hashes remembered by size and modification time, because the data total several gigabytes."""

    def __init__(self, path):
        self.path, self.lock = Path(path), threading.Lock()
        self.known = json.loads(self.path.read_text()) if self.path.is_file() else {}

    def get(self, file):
        stat = file.stat()
        key, mark = str(file), [stat.st_size, stat.st_mtime_ns]
        if self.known.get(key, [None])[0] != mark:
            value = sha(file)
            with self.lock:
                self.known[key] = [mark, value]
        return self.known[key][1]

    def save(self):
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self.path.write_text(json.dumps(self.known))


def statements(code):
    code = re.sub(r'///[^\n]*\n', ' ', code)
    return [re.sub(r'\s+', ' ', x).strip() for x in code.split('\n')]


def quoted_labels(code):
    """Human labels that the cell itself gives to its variables and coefficients."""
    labels, definitions = {}, {}
    for line in statements(code):
        if m := re.match(r'(?i)(?:cap\w* |qui\w* )*la(?:bel)? var(?:iable)? (\w+) `?"(.*?)"\'?$', line):
            labels.setdefault(m[1], []).append(m[2])
        if m := re.match(r'(?i)(?:cap\w* |qui\w* |by\w* [^:]*: ?)*e?gen(?:erate)?(?: (?:byte|int|long|float|double))? (\w+) ?= ?(.*)$', line):
            definitions.setdefault(m[1], m[2][:200])
        for block in re.findall(r'(?i)coeflabels?\((.*?"[^"]*")\s*\)', line) + re.findall(r'(?i)varlabels?\((.*?"[^"]*")\s*\)', line):
            for name, label in re.findall(r'([^\s"]+)\s+"([^"]*)"', block):
                if label not in labels.setdefault(name, []):
                    labels[name].append(label)
    return labels, definitions


def data_labels(files):
    import pandas as pd
    labels = {}
    for file in files:
        try:
            with pd.io.stata.StataReader(file) as reader:
                labels.update({k: v for k, v in reader.variable_labels().items() if v})
        except (ValueError, OSError):
            continue
    return labels


def stored_name(folder, evidence):
    """The regression table behind a deposit fit: its evidence file, else the package's only regression table."""
    if evidence and (folder / evidence).with_suffix('.csv').is_file() and stored_table((folder / evidence).with_suffix('.csv')):
        return str(Path(evidence).with_suffix(''))
    found = [f for f in sorted((folder / 'tables').glob('*.csv')) if 'descriptive' not in f.name and stored_table(f)]
    return f'tables/{found[0].stem}' if len(found) == 1 else None


def stored_table(path):
    """Estimates printed in an esttab CSV, one per column, in the form that `parse` returns."""
    try:
        lines = Path(path).read_text(encoding='utf-8-sig', errors='replace').splitlines()
        rows = [[c.strip() for c in re.findall(r'="([^"]*)"', line)] for line in lines]      # commas inside labels are not separators
    except OSError:
        return []
    layout = next((r for r in rows if len(r) > 1 and re.fullmatch(r'b(?:/(?:p|se|t|z))+', r[1])), None)
    if layout is None:
        return []
    order, width = layout[1].split('/')[1:], len(layout)
    heads = [r for r in rows[:rows.index(layout)] if len(r) == width and not r[0]]
    titles = next((h[1:] for h in reversed(heads) if not re.fullmatch(r'\(\d+\)', h[1])), [str(i) for i in range(1, width)])
    fits = [{'name': str(i + 1), 'title': title, 'found': True, 'scalars': {}, 'macros': {}, 'order': [], 'terms': {}, 'V': {}, 'matrices': {}}
            for i, title in enumerate(titles)]
    label, below = None, 0
    read = lambda text: float(plain) if re.fullmatch(r'[-+]?\d*\.?\d+(?:e[-+]?\d+)?', plain := re.sub(r'[*()\[\],]', '', text)) else None
    for row in rows[rows.index(layout) + 1:]:
        if len(row) != width:
            continue
        label, below = (row[0], 0) if row[0] else (label, below + 1)
        kind = next((k for k, p in (('N', r'(?i)^(?:observations|n)$'), ('r2_a', r'(?i)^adj.*r'), ('r2_p', r'(?i)^pseudo'), ('r2', r'(?i)^r.?.?squared$|^r2$'))
                     if label and re.search(p, label)), None)
        for fit, text in zip(fits, row[1:]):
            value = read(text)
            if value is None or not label:
                continue
            if kind:
                fit['scalars'].setdefault(kind, value)
            elif below == 0:
                fit['order'].append(label)
                fit['terms'][label] = {'b': value, 'se': None, 't': None, 'p': None, 'df': None}
            elif below <= len(order) and label in fit['terms']:
                fit['terms'][label][{'z': 't'}.get(order[below - 1], order[below - 1])] = value
    return [f for f in fits if f['terms']]


def captured(paper_id, fit, root=ROOT):
    """Stored estimates behind the table of one fit, from the rerun or, without data, from the published table."""
    if not fit.get('table_basename'):
        return []
    by_author = package(paper_id, root).parent == Path(root) / author.PACKAGES
    if by_author and fit.get('stored'):
        return author.stored(package(paper_id, root))
    if fit.get('stored'):
        return stored_table(package(paper_id, root) / f"{fit['table_basename']}.csv")
    run = Path(root) / RUNS / paper_id / re.sub(r'[^\w.-]', '_', fit['cell_id'])
    tables = parse(run / 'estimates.tsv')
    if by_author:                                                  # one capture per command, named by its line
        return [f | {'name': name, 'title': name} for name, found in tables.items() for f in found if f['found']]
    return [f for f in tables.get(fit['table_basename'], []) if f['found']]


class Reproduction:
    """Where the comparison finds the fits, runs and estimates of one accepted package."""

    def __init__(self, paper_id, root=ROOT, runs=RUNS):
        self.paper_id, self.root, self.runs = paper_id, Path(root), Path(root) / runs / paper_id

    def fits(self):
        return fits_of(self.paper_id, self.root)

    def captured(self, fit):
        return captured(self.paper_id, fit, self.root)

    def place(self, cell_id):
        return self.runs / re.sub(r'[^\w.-]', '_', cell_id)

    def state(self, cell_id):
        path = self.place(cell_id) / 'state.json'
        return json.loads(path.read_text()) if path.is_file() else None


def number(text):
    return float(text) if text not in ('', '.') else None


def full_name(equation, term):
    return f'{equation}:{term}' if equation not in ('', '_') else term


def parse(path):
    """Captured estimates as {table: [fit, ...]} in the order the table prints them."""
    tables, fit = {}, None
    if not Path(path).is_file():
        return tables
    for line in plain_equations(Path(path).read_text(encoding='utf-8', errors='replace')).splitlines():
        kind, *rest = line.split('\t')
        if kind in ('fit', 'missing'):
            fit = {'name': rest[1], 'position': int(rest[2]), 'found': kind == 'fit', 'scalars': {}, 'macros': {},
                   'terms': {}, 'order': [], 'V': {}, 'matrices': {}}
            block = tables.setdefault(rest[0], [])
            if any(f['position'] == fit['position'] for f in block):
                block.clear()                                      # the table was exported again: keep the last
            block.append(fit)
        elif kind == 'scalar':
            fit['scalars'][rest[0]] = number(rest[1])
        elif kind == 'macro':
            name, _, value = rest[0].partition(': ')
            fit['macros'][name] = value
        elif kind == 'b':
            values = [number(v) for v in rest[2:]] + [None] * 5
            name = full_name(*rest[:2])
            fit['order'].append(name)
            fit['terms'][name] = dict(zip(('b', 'se', 't', 'p', 'df'), values[:5]))
        elif kind == 'V':
            fit['V'][full_name(*rest[:2])] = [number(v) for v in rest[2:]]
        elif kind == 'matrix':
            fit['matrices'].setdefault(rest[0], {})[full_name(*rest[1:3])] = number(rest[3])
    for fits in tables.values():
        for fit in fits:
            averages(fit)
    group_tests([fit for fits in tables.values() for fit in fits])
    return tables


def averages(fit):
    """`estpost` keeps means across fits in e(mean) and similar matrices instead of e(b)."""
    if fit['macros'].get('cmd') != 'estpost':
        return
    kept, had = fit['matrices'], bool(fit['terms'])
    grouped = ('mu_1', 'mu_2') if fit['macros'].get('subcmd') == 'ttest' else () if had or 'b' in kept or 'mean' in kept else tuple(kept)
    for matrix in grouped:                                         # group means of a t test, or medians by group
        for name, value in kept.get(matrix, {}).items():
            fit['order'].append(f'{matrix}:{name}')
            fit['terms'][f'{matrix}:{name}'] = {'b': value, 'se': None, 't': None, 'p': None, 'df': None}
    if fit['macros'].get('subcmd') == 'ci':                        # a mean with its interval: a t test against zero
        for name, term in fit['terms'].items():
            se, count = kept.get('se', {}).get(name), kept.get('count', {}).get(name)
            if se and count and count > 1:
                term.update(se=se, t=term['b'] / se, df=count - 1)
    if had:
        return
    for name, value in kept.get('b', kept.get('mean', {})).items():
        t, count, sd = (kept.get(k, {}).get(name) for k in ('t', 'count', 'sd'))
        se = kept.get('se', {}).get(name) or (sd / count ** .5 if sd and count else None)
        fit['order'].append(name)
        fit['terms'][name] = {'b': value, 'se': se, 't': t if t is not None else value / se if se and value is not None else None,
                              'p': kept.get('p', {}).get(name), 'df': count - 1 if count else None}


def group_tests(fits):
    """`estpost ttest, by()` tests only the difference; take the test of each group mean from `estpost ci` on that group in the same cell."""
    kind = lambda name: [f for f in fits if f['macros'].get('cmd') == 'estpost' and f['macros'].get('subcmd') == name]
    for fit in kind('ttest'):
        for group in '12':
            for name, count in fit['matrices'].get(f'N_{group}', {}).items():
                mean = fit['terms'].get(f'mu_{group}:{name}')
                own = next((f['terms'][name] for f in kind('ci') if mean and name in f['terms'] and f['matrices'].get('count', {}).get(name) == count
                            and isclose(f['terms'][name]['b'], mean['b'], rel_tol=1e-9)), None)
                if own:
                    mean.update({k: own[k] for k in ('se', 't', 'df')})


def table_cells(path):
    """Printed cells of an exported CSV, without the ="..." wrapping."""
    if not Path(path).is_file():
        return None
    with Path(path).open(newline='', encoding='utf-8', errors='replace') as handle:
        return [[re.sub(r'^="?|"$', '', c).strip() for c in row] for row in csv.reader(handle)]


def same_table(old, new):
    """Differences between the published and the regenerated table."""
    a, b = table_cells(old), table_cells(new)
    if a is None or b is None:
        return 'published table missing' if a is None else 'table not regenerated'
    if len(a) != len(b):
        return f'{len(a)} rows published, {len(b)} regenerated'
    wrong = [(x, y) for r, s in zip(a, b) for x, y in zip(r, s) if x != y] + [
        (len(r), len(s)) for r, s in zip(a, b) if len(r) != len(s)]
    if not wrong:
        return None
    sizes = []
    for x, y in wrong:
        values = [re.sub(r'[*()\[\],\s]', '', str(v)) for v in (x, y)]
        try:
            old_value, new_value = map(float, values)
            unit = 10.0 ** -len(values[0].partition('.')[2])
            sizes.append(0 if abs(old_value - new_value) <= 1.01 * unit else abs(new_value / old_value - 1) if old_value else 1)
        except ValueError:
            sizes.append(1)
    size = 'last digit only' if max(sizes) == 0 else f'largest relative difference {max(sizes):.2g}'
    return f'{len(wrong)} cells differ, {size}, first {wrong[0]}'[:200]


def limit(seconds):
    """A time limit that applies where Stata runs. Behind an SSH wrapper a local limit would leave Stata running."""
    wrapper = shutil.which('hostrun')
    return ([wrapper] if wrapper else []) + ['timeout', '-k', '10', str(seconds)]


def run_cell(paper_id, cell_id, code, folder, tables, hashes, timeout, root=ROOT, force=False, runs=RUNS):
    workdir = Path(root) / runs / paper_id / re.sub(r'[^\w.-]', '_', cell_id)
    script = instrument(code, folder, workdir, root, processors(paper_id, root))
    data = data_files(code, folder)
    signature = hashlib.sha256(json.dumps([script, [[str(p.relative_to(root)), hashes.get(p)] for p in data],
                                           sha(Path(root) / ADO / 'review_capture.ado')]).encode()).hexdigest()
    state = workdir / 'state.json'
    if not force and state.is_file():
        old = json.loads(state.read_text())
        if old['signature'] == signature and old['finished']:
            return dict(old, cached=True)
    if workdir.exists():
        shutil.rmtree(workdir)                                     # only ever this script's own run folder
    for name in ('tables', 'figures'):
        (workdir / name).mkdir(parents=True)
    (workdir / 'cell.do').write_text(script)
    if folder.parent == Path(root) / author.PACKAGES:
        for file in data:
            shutil.copyfile(file, workdir / file.name)
    started, finished, code_out = time.monotonic(), True, None
    try:
        done = subprocess.run([*limit(timeout), STATA, '-b', 'do', 'cell.do'], cwd=workdir, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT, text=True, timeout=timeout + 60)
        code_out, finished = done.returncode, done.returncode not in (124, 137)
    except subprocess.TimeoutExpired:
        finished = False
    log = (workdir / 'cell.log').read_text(errors='replace') if (workdir / 'cell.log').is_file() else ''
    error = re.findall(r'(?m)^\s*(r\(\d+\);)', log)
    captured = parse(workdir / 'estimates.tsv')
    result = {
        'paper_id': paper_id, 'cell_id': cell_id, 'signature': signature, 'finished': finished,
        'returncode': code_out, 'seconds': round(time.monotonic() - started, 1),
        'clean': finished and code_out == 0 and bool(log) and not stata_failed(log),
        'error': 'time limit' if not finished else error[-1] if error else None,
        'data': [str(p.relative_to(root)) for p in data],
        'table_differences': {t: d for t in tables if (d := same_table(folder / (t + '.csv'), workdir / (t + '.csv')))},
        'captured': {t: [f['name'] for f in f_ if f['found']] for t, f_ in captured.items()}}
    state.write_text(json.dumps(result, indent=1))
    return dict(result, cached=False)


def alternatives(paper_id, root=ROOT):
    """Other readings of an ambiguous specification that the link file names."""
    path = Path(root) / 'output/reviews/links' / f'{paper_id}.json'
    return [x for f in json.loads(path.read_text())['fits'] for x in f.get('alternatives', [])] if path.is_file() else []


def jobs_for(papers, root=ROOT, also=()):
    jobs = []
    for paper_id in papers:
        folder, fits, cells = fits_of(paper_id, root)
        wanted = {}
        for fit in fits:
            if fit.get('cell_id') and not fit.get('blocked_reason'):
                wanted.setdefault(fit['cell_id'], []).extend([] if fit.get('author') else [fit['table_basename']])
        for other in [*alternatives(paper_id, root), *also]:
            if other['cell_id'] in cells:
                wanted.setdefault(other['cell_id'], []).append(other['table'])
        latest = folder / 'runtime/latest.json'
        states = json.loads(latest.read_bytes()).get('cells', {}) if latest.is_file() else {}
        for cell_id, tables in wanted.items():
            past = states.get(cell_id, {}) if isinstance(states, dict) else {}
            jobs.append((past.get('seconds') or 30, paper_id, cell_id, cells[cell_id], folder, sorted(set(tables))))
    return sorted(jobs, key=lambda j: -j[0])


def run(papers, workers=6, timeout=1800, root=ROOT, force=False, progress=print, also=()):
    """Rerun every cell of these papers, longest first. `also` names cells of one paper that its saved links do not list yet."""
    jobs, hashes = jobs_for(papers, root, also), Hashes(Path(root) / WORK / 'hashes.json')
    results = []
    with ThreadPoolExecutor(workers) as pool:
        waiting = [pool.submit(run_cell, p, c, code, folder, tables, hashes, timeout, root, force)
                   for _, p, c, code, folder, tables in jobs]
        for n, future in enumerate(as_completed(waiting), 1):
            result = future.result()
            results.append(result)
            if progress and (not result['clean'] or n % 25 == 0 or n == len(jobs)):
                progress(f"{n}/{len(jobs)} {result['paper_id']} {result['cell_id']} "
                         f"{'ok' if result['clean'] else result['error'] or 'failed'} {result['seconds']}s")
    hashes.save()
    return results
