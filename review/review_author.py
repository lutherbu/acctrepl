"""Author-code executions in the form the review uses for reproduction packages.

Packages that hold all their data are rerun from an unchanged copy of the author script, with a capture call after
every estimation command. The others can only be read: from their printed tables, from the figures in report.json, or from the private Stata log
whose checksum the report records.
"""
from functools import lru_cache
import hashlib
import json
from pathlib import Path
import re

PACKAGES = Path('output/executions/packages')
LOGS = Path('.local/runs/author_analysis_execution')
ESTIMATES = 'estimates'                                            # one shared "table" of every estimate in the package
COMMAND = re.compile(r'(?i)^\s*(?:(?:qui|cap|noi)\w*\s+)*(?:xi\s*:\s*)?(?:reg|regress|areg|xtreg|reghdfe|ivreg\w*|poisson|nbreg|logit|probit|'
                     r'ologit|oprobit|tobit|glm|qreg|stcox|streg)\s')
QUANTITIES = {'coefficient': 'b', 'beta': 'b', 'b': 'b', 'se': 'se', 't': 't', 'p': 'p', 'n': 'N', 'observations': 'N',
              'r2': 'r2', 'r_squared': 'r2', 'adjusted_r2': 'r2_a', 'clusters': 'N_clust'}


def papers(root):
    return sorted(p.parent.name for p in (Path(root) / PACKAGES).glob('*/report.json'))


def folder_of(paper_id, root):
    folder = Path(root) / PACKAGES / paper_id
    return folder if (folder / 'report.json').is_file() else None


def stages(folder):
    """Stata stages that can run from the supplied files alone: {stage: path of its script}."""
    local = json.loads((folder / 'local_inputs.json').read_bytes())
    if local.get('local_input_files') or local.get('prepared_input_files'):
        return {}
    return {s['id']: folder / s['script'] for s in local['stages'] if s['language'] == 'stata'}


def scripts(folder):
    return {name: path.read_text(encoding='utf-8', errors='replace') for name, path in stages(folder).items()}


def lacks_files(folder):
    """Whether the author's scripts, or the private log that holds the only estimates, are missing in this checkout."""
    if paths := stages(folder).values():
        return not all(p.is_file() for p in paths)
    artifacts = json.loads((folder / 'report.json').read_bytes()).get('artifacts', [])
    return not stored(folder) and any(a.get('kind') == 'native_result_log' for a in artifacts)


def fits(folder, root):
    """Every recorded result set, with the stage whose name carries its table number."""
    record = json.loads((Path(root) / 'output/models/records' / f'{folder.name}.json').read_bytes())
    cells, out = scripts(folder), []
    missing = None if cells or stored(folder) else 'the execution package keeps no estimates'
    for model in record['models']:
        for result in model['result_sets']:
            number = (re.search(r'(?i)table\s*(\d+)', result['label']) or ['', ''])[1]
            named = [c for c in cells if number and re.search(rf'(?<!\d){number}(?!\d)', c)]
            stage = named[0] if named else next(iter(cells), None)
            out.append({'model_id': model['model_id'], 'result_set_id': result['result_set_id'], 'cell_id': stage,
                        'table_basename': ESTIMATES, 'blocked_reason': missing, 'author': True, 'stored': not cells})
    return out, cells


def with_capture(code, output, ado):
    """The author script plus one capture call after each estimation command, named by its line."""
    lines, out, i = code.split('\n'), [], 0
    while i < len(lines):
        start, block = i + 1, [lines[i]]
        while '///' in block[-1] and i + 1 < len(lines):
            i += 1
            block.append(lines[i])
        out += block
        if COMMAND.match(block[0]):
            out.append(f'quietly review_capture ., table("line_{start}") out("{output}")')
        i += 1
    return f'quietly adopath ++ "{ado}"\n' + '\n'.join(out)


def stored(folder):
    """Estimates printed by the author code, listed in report.json or kept in a private log, for packages that cannot be rerun."""
    report = json.loads((folder / 'report.json').read_bytes())
    wanted = [a['sha256'] for a in report.get('artifacts', []) if a.get('kind') == 'native_result_log']
    return printed(folder) or listed(report['comparison']['metrics']) or [f for sha in wanted for f in logged(private_log(folder, sha))]


@lru_cache(maxsize=None)
def private_log(folder, sha):
    """Text of the run log with this checksum, or an empty string where the private runs are not kept."""
    place = folder.parents[len(PACKAGES.parts)] / LOGS / folder.name
    for file in sorted(p for p in place.rglob('*') if p.suffix in ('.log', '.txt') and p.is_file() and p.stat().st_size < 2e7):
        data = file.read_bytes()
        if hashlib.sha256(data).hexdigest() == sha:
            return data.decode('utf-8', errors='replace')
    return ''


NUMBER = r'(-?[\d,]*\.?\d+(?:e[-+]?\d+)?|\.)'


def logged(log):
    """Regression tables in a Stata log, named by the completion mark that follows them, else by their line."""
    lines, out, fit = log.splitlines(), [], None
    value = lambda text: None if text == '.' else float(text.replace(',', ''))
    for i, line in enumerate(lines):
        if count := re.search(r'Number of obs\s*=\s*([\d,]+)', line):
            fit = empty(f'line_{i + 1}') | {'df': None}
            fit['scalars']['N'] = value(count[1])
            begin = next((j for j in range(i, max(-1, i - 8), -1) if lines[j].startswith('. ')), None)
            if begin is not None:                                  # the command, with its wrapped lines joined
                parts = [lines[begin][1:].strip()]
                for wrapped in lines[begin + 1:i]:
                    if not wrapped.startswith('> '):
                        break
                    parts.append(wrapped[2:])
                fit['macros']['cmdline'] = ''.join(parts)
            out.append(fit)
        elif mark := re.fullmatch(r'__TARGET_(\w+?)_COMPLETE__\s*', line):
            if fit:
                fit['name'], place = mark[1], re.fullmatch(r'T(\d+)C(\d+)', mark[1])
                fit['title'] = f'Table {place[1]}, column ({place[2]})' if place else mark[1]
            fit = None
        elif fit is None:
            continue
        if test := re.search(r'\bF\(\s*\d+,\s*(\d+)\)', line):
            fit['df'] = int(test[1])
        if square := re.search(r'(?<!Adj )R-squared\s*=\s*([\d.]+)', line):
            fit['scalars']['r2'] = float(square[1])
        row = re.match(rf'\s*([A-Za-z_][\w.~]*)\s*\|\s+{NUMBER}\s+{NUMBER}\s+{NUMBER}\s+{NUMBER}\s', line)
        if row and row[1] not in fit['terms']:
            fit['order'].append(row[1])
            fit['terms'][row[1]] = {'b': value(row[2]), 'se': value(row[3]), 't': None, 'p': None}
    for fit in out:                                                # t and p follow from the unrounded figures
        df = fit.pop('df')
        for term in fit['terms'].values():
            term['df'] = df
            term['t'] = term['b'] / term['se'] if term['se'] else None
            term['p'] = two_sided(term['t'], df) if term['t'] is not None else None
    return [f for f in out if f['terms']]


def empty(name):
    return {'name': name, 'title': name, 'found': True, 'scalars': {}, 'macros': {}, 'order': [], 'terms': {}, 'V': {}, 'matrices': {}}


def printed(folder):
    """One-column text or LaTeX tables: `name value` with the standard error below it or in a companion file."""
    fit, last = empty('printed table'), None
    for file in sorted(p for p in (folder / 'result').glob('*') if p.suffix in ('.txt', '.tex')):
        for line in file.read_text(encoding='utf-8', errors='replace').splitlines():
            found = re.fullmatch(r'\s*([A-Za-z_][\w.\\ -]*?|\d+\.\w+|)\s*(?:&|\s)\s*(\(?)(-?[\d,]*\.?\d+)\)?(\**)\s*(?:\\\\)?\s*(?:\\hline)?', line)
            if not found:
                continue
            name, bracket, number = found[1].replace('\\', '').strip(), found[2], found[3]
            value, unit = float(number.replace(',', '')), 10.0 ** -len(number.partition('.')[2])
            if name in ('N', 'Observations'):
                fit['scalars']['N'] = value
            elif name in ('r2', 'R-squared'):
                fit['scalars']['r2'] = value
            elif bracket and (name or last) in fit['terms']:
                term = fit['terms'][name or last]
                term['se'], term['se_unit'] = value, unit
            elif name and not bracket:
                last = name
                fit['order'].append(name)
                fit['terms'][name] = {'b': value, 'se': None, 't': None, 'p': None, 'df': None, 'b_unit': unit}
    for term in fit['terms'].values():
        if term['se'] is not None:                                 # rounded figures: the largest p they allow
            term['t'] = term['b'] / term['se'] if term['se'] else None
            term['p'] = two_sided((abs(term['b']) - term['b_unit'] / 2) / (term['se'] + term['se_unit'] / 2))
        term.pop('b_unit'), term.pop('se_unit', None)
    return [fit] if fit['terms'] else []


def listed(metrics):
    """Full-precision figures such as `t7_q1_beta`, one estimate per prefix."""
    fits = {}
    for metric in metrics:
        name = metric['id'].lower()
        ending = next((q for q in sorted(QUANTITIES, key=len, reverse=True) if name.endswith('_' + q)), None)
        if ending is None or metric['observed'] is None:
            continue
        fit = fits.setdefault(name[:-len(ending) - 1], empty(name[:-len(ending) - 1]))
        kind = QUANTITIES[ending]
        if kind in ('N', 'r2', 'r2_a', 'N_clust'):
            fit['scalars'][kind] = metric['observed']
            continue
        if kind == 'b':
            fit['order'].append(re.sub(r'^.*: | coefficient$', '', metric['label']))
            fit['terms'][fit['order'][-1]] = {'b': None, 'se': None, 't': None, 'p': None, 'df': None}
        if fit['order']:
            fit['terms'][fit['order'][-1]][kind] = metric['observed']
    for fit in fits.values():
        for term in fit['terms'].values():
            if term['p'] is None and term['se']:
                term['df'] = fit['scalars'].get('N_clust', 0) - 1
                term['t'] = term['b'] / term['se']
                term['p'] = two_sided(term['t'], term['df'])
    return [f for f in fits.values() if f['terms']]


def two_sided(t, df=None):
    from scipy import stats
    return float(2 * (stats.t.sf(abs(t), df) if df and df > 0 else stats.norm.sf(abs(t))))
