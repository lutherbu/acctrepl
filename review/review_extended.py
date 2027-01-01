"""Script-based review of extended-sample replications. Makes no model calls.

Reads the published extension, the private job behind it and the accepted original-period package. It changes none of them:
the reruns live in .local/reviews/extended/runs/. Each regression is judged against the paper and against our own
original-period estimate, and estimated again on the original years and on the added years alone.
"""
from collections import Counter
from difflib import SequenceMatcher
import hashlib
import json
from math import isclose
from pathlib import Path
import re

from review import review_compare, review_execution as execution

ROOT = Path(__file__).resolve().parents[1]
PACKAGES, JOBS = Path('output/replications/packages'), Path('.local/runs/extended_replications')
RETAINED = Path('.local/runs/extended_stability')                  # earlier extensions, run again without changes
BY_AUTHOR = Path('output/reviews/extended_author_links.json')      # scripts and terms behind extended author packages
RUNS = execution.WORK / 'extended/runs'
EXTENDED = ('extended_full', 'extended_partial')
WAITING, NO_JOB = 'made with an earlier skill', 'no private job matches the package'
DUMMIES = 10                                                       # numbered names that make a set of dummies
SMALL_SHIFT = .01                                                  # rerun noise of an iterative estimator, in standard errors
SAMPLE_DRIFT = .05                                                 # original-years N against the accepted reproduction
OTHER_UNIT = 5                                                     # counts this many times apart are counts of different things
PRINTED = .5001e-3                                                 # rounding of a figure printed with three decimals
DEPOSIT_ADO = ('output/reproductions/resources/ado', 'output/executions/resources/stata/plus')
YEAR = r'(?:19|20)\d\d'


def read(path):
    return json.loads(Path(path).read_bytes())


def scope_of(fit):
    return f"{fit['model_id']} / {fit['result_set_id']}"


# ---------------------------------------------------------------- evidence

def papers(root, wanted=()):
    return sorted(p.parent.name for p in (Path(root) / PACKAGES).glob('*/report.json') if not wanted or p.parent.name in wanted)


def code_digest(path):
    """Checksum of a code file as the package publishes it: a notebook without its outputs."""
    if path.suffix != '.ipynb':
        return execution.sha(path)
    book = read(path)
    for cell in book['cells']:
        if cell['cell_type'] == 'code':
            cell['outputs'], cell['execution_count'] = [], None
    from scripts.extended_replication_runs import encode
    return hashlib.sha256(encode(book)).hexdigest()


def notebook(path):
    """{cell: code}, with any older location of the shared Stata programs written the same way."""
    cells = {c.get('id'): ''.join(c['source']) for c in read(path)['cells'] if c['cell_type'] == 'code'}
    return {name: re.sub(r'(adopath\s*\+\+\s*)"[^"`$]*/ado"', r'\1"ADO"', code) for name, code in cells.items()}


def job_of(paper_id, report, root):
    """The private job whose code is the code of the published package, or None."""
    root, package = Path(root), Path(root) / PACKAGES / paper_id
    job = root / JOBS / f"years_{report['years']}" / 'paper' / paper_id
    receipt = read(package / 'publication_receipt.json')['files'] if (package / 'publication_receipt.json').is_file() else {}
    codes = report.get('replay_code', [])
    if codes and all((job / c['working_path']).is_file() and code_digest(job / c['working_path']) in
                     (c['sha256'], receipt.get(c['path'], {}).get('original_sha256')) for c in codes):
        return job
    for manifest in sorted((root / RETAINED / paper_id).glob('*/manifest.json'), reverse=True):
        kept, published = notebook(manifest.parent / 'work/stata.ipynb'), notebook(package / 'code/stata.ipynb')
        if kept and all(published.get(name) == code for name, code in kept.items()):      # it holds the analysis cells only
            return manifest.parent
    return None


def extension_of(paper_id, root, report, job):
    return {'author': ByAuthor, 'author_deposit': Deposit}.get(report.get('route'), Extension)(paper_id, root, report, job)


class Extension(execution.Reproduction):
    """The extended run of one paper, in the form the comparison reads."""

    keeps_estimates = True                                         # the job saved full-precision estimates beside its tables

    def __init__(self, paper_id, root, report, job):
        super().__init__(paper_id, root, RUNS)
        self.report, self.job = report, job
        self.rows = {a['scope_id']: a for a in report['analyses']}

    def fits(self):
        fits, tables = read(self.job / 'work/submission.json')['fits'], {scope: f['table'] for scope, f in links_of(self.paper_id, self.root).items()}
        for fit in fits:
            fit['linked_table'] = tables.get(scope_of(fit), fit['table_basename'])      # an extension may write its tables to another folder
            status = self.rows.get(scope_of(fit), {}).get('status', 'no row in the report')
            if status not in EXTENDED:
                fit['blocked_reason'] = status
        return self.job / 'work', fits, self.cells()

    def cells(self):
        book = read(self.job / 'work/stata.ipynb')
        return {c['id']: ''.join(c['source']) for c in book['cells'] if c['cell_type'] == 'code'}

    def captured(self, fit):
        return [f for f in execution.parse(self.place(fit['cell_id']) / 'estimates.tsv').get(fit['table_basename'], []) if f['found']]

    def estimates(self, cell_id):
        """The file of full-precision estimates that the extension itself kept."""
        name = re.sub(r'[^\w.-]', '_', cell_id)
        places = [self.job / 'work/estimates' / f'{cell_id}.tsv', self.job / 'work/estimates' / f'{name}.tsv', self.job / 'work/evidence' / f'estimates_{name}.tsv']
        return next((p for p in places if p.is_file()), places[0])

    def saved(self, fit):
        """Estimates that the extension itself kept, which its report quotes."""
        return [f for f in execution.parse(self.estimates(fit['cell_id'])).get(fit['table_basename'], []) if f['found']]

    def prepared(self, cell_id):
        return prepared(self.cells()[cell_id], self.root, self.place(cell_id))

    def exports(self, cell_id, tables):
        return tables

    def split_term(self, scope, estimate):
        """An estimate for part of the years, with the term names that the links use."""
        return estimate


class ByAuthor(Extension):
    """The extended run of an author package: one script per stage instead of notebook cells."""

    keeps_estimates = False

    def __init__(self, paper_id, root, report, job):
        super().__init__(paper_id, root, report, job)
        rows = {a['key']: a for a in report['analyses']}
        self.known = {f['estimate']: f for f in read(self.root / BY_AUTHOR)[paper_id]}
        scopes = {f['estimate']: scope for scope, f in links_of(paper_id, root).items()}
        self.rows = {scopes[name]: rows[f['key']] for name, f in self.known.items()}
        self.names = {scope: name for name, scope in scopes.items()}

    def fits(self):
        fits = [{'model_id': scope.split(' / ')[0], 'result_set_id': scope.split(' / ')[1], 'cell_id': Path(self.known[self.names[scope]]['script']).stem,
                 'table_basename': 'estimates', 'author': True} for scope in self.rows]
        return self.job / 'work', fits, self.cells()

    def cells(self):
        return {Path(f['script']).stem: (self.job / 'work' / f['script']).read_text(errors='replace') for f in self.known.values()}

    def captured(self, fit):
        """The estimate behind the report row, with each linked name standing for its Stata term."""
        mine = self.known[self.names[scope_of(fit)]]
        found = [f for f in execution.parse(self.place(fit['cell_id']) / 'estimates.tsv').get(mine['key'], []) if f['found']]
        return [self.renamed(f, mine) for f in found[:1]]

    @staticmethod
    def renamed(estimate, mine):
        return estimate | {'name': mine['estimate'], 'terms': estimate['terms'] | {name: estimate['terms'][term] for name, term in mine['terms'].items() if term in estimate['terms']}}

    def split_term(self, scope, estimate):
        return self.renamed(estimate, self.known[self.names[scope]])

    def saved(self, fit):
        return []

    def exports(self, cell_id, tables):
        return {f['export'] for f in self.known.values() if Path(f['script']).stem == cell_id and (self.job / 'work' / (f['export'] + '.csv')).is_file()}

    def prepared(self, cell_id):
        """The author's script reading the job's data and writing only in the review's own folder."""
        code, _ = with_splits(self.cells()[cell_id], capture=True)
        place, work = self.place(cell_id), self.job / 'work'
        home = execution.os.path.relpath(work, place)
        def from_job(m):
            name = m['quoted'] or m['bare']
            local = name.replace('$directory/', '')
            there = next((work / (local + end) for end in ('', '.dta') if (work / (local + end)).is_file()), None)
            return f'{m["command"]} "{home}/{local}"' if there else m[0]
        code = re.sub(r'(?m)^(?P<command>\s*(?:use|import\s+sas))\s+(?:"(?P<quoted>[^"]+)"|(?P<bare>[\w./$-]+))', from_job, code)
        code = re.sub(r'(?m)^(\s*save\s+)([\w-]+)\.dta\b', r'\1\2', code)          # stays in the review's own folder
        folders = {parent for m in re.finditer(r'"\$directory/([\w/]+)/[^/"]+"', code) for parent in reversed([Path(m[1]), *Path(m[1]).parents]) if str(parent) != '.'}
        make = '\n'.join(f'capture mkdir "{f}"' for f in sorted(folders, key=lambda f: len(f.parts)))
        ado = self.root / execution.ADO
        return (f'* review_split {execution.sha(ado / "review_split.ado")[:16]}\nquietly adopath ++ "{execution.os.path.relpath(ado, place)}"\n'
                f'{make}\n{code}')


class Deposit(Extension):
    """The extended run of a package built from a data deposit: one Stata program, and links that name the labels of its tables."""

    keeps_estimates = False
    PROGRAM = 'deposit_analysis'

    def fits(self):
        links, fits = links_of(self.paper_id, self.root), []
        for scope, row in self.rows.items():
            model_id, result_set_id = scope.split(' / ')
            fits.append({'model_id': model_id, 'result_set_id': result_set_id, 'cell_id': self.PROGRAM, 'table_basename': links.get(scope, {}).get('table')} |
                        ({} if row['status'] in EXTENDED else {'blocked_reason': row['status']}))
        return self.job / 'work', fits, self.cells()

    def cells(self):
        return {self.PROGRAM: (self.job / 'work' / f'{self.PROGRAM}.do').read_text(errors='replace')}

    def saved(self, fit):
        return []

    def captured(self, fit):
        return [self.labelled(scope_of(fit), e) for e in execution.stored_table(self.place(self.PROGRAM) / f"{fit['table_basename']}.csv")]

    def labels(self, key, printed):
        """{label in the table: term in Stata}, matched in the order of the table by the printed figures; and the pooled estimate."""
        pooled = next((f for f in execution.parse(self.place(self.PROGRAM) / 'estimates.tsv').get(key, []) if f['found']), None)
        found, left = {}, list(pooled['order']) if pooled else []
        for label in printed['order']:
            shown = {k: v for k, v in printed['terms'][label].items() if v is not None}
            term = next((t for t in left if all(pooled['terms'][t][k] is not None and isclose(pooled['terms'][t][k], v, abs_tol=PRINTED) for k, v in shown.items())), None)
            if term is not None:
                found[label] = term
                left = left[left.index(term) + 1:]
        return found, pooled

    def labelled(self, scope, printed):
        """One column of the table, at full precision where the rerun captured the same estimate."""
        link = links_of(self.paper_id, self.root)[scope]
        if printed['name'] != link['estimate']:
            return printed
        found, pooled = self.labels(self.rows[scope]['key'], printed)
        if not found:
            return printed
        return pooled | {'name': printed['name'], 'title': printed['title'], 'terms': printed['terms'] | {label: pooled['terms'][term] for label, term in found.items()}}

    def split_term(self, scope, estimate):
        link = links_of(self.paper_id, self.root)[scope]
        printed = next(e for e in execution.stored_table(self.place(self.PROGRAM) / f"{link['table']}.csv") if e['name'] == link['estimate'])
        found, _ = self.labels(self.rows[scope]['key'], printed)
        return estimate | {'terms': estimate['terms'] | {label: estimate['terms'][term] for label, term in found.items() if term in estimate['terms']}}

    def prepared(self, cell_id):
        """The program reading the job's data and writing only in the review's own folder."""
        code, _ = with_splits(self.cells()[cell_id], capture=True)
        place = self.place(cell_id)
        for name in set(re.findall(r'(?m)^\s*save\s+"([^"]+)"', code)):       # a copy that the program makes for itself
            code = code.replace(f'"{name}"', f'"{Path(name).stem}_review"')
        near = lambda folder: execution.os.path.relpath(self.root / folder, place)
        folders = sorted(set(re.findall(r'\busing\s+"([A-Za-z]\w*)/[^/"]+"', code)) - {'tables', 'figures', 'data'})
        return (f'* review_split {execution.sha(self.root / execution.ADO / "review_split.ado")[:16]}\n* run {read(self.job / "receipt.json")["state_sha256"]}\n'
                + ''.join(f'capture mkdir "{f}"\n' for f in folders)
                + ''.join(f'quietly adopath ++ "{near(f)}"\n' for f in (execution.ADO, *DEPOSIT_ADO)) + code)


# ---------------------------------------------------------------- reruns

PERIOD = re.compile(r'(?P<name>year\(\s*\w+\s*\)|`\w+\'|[A-Za-z_]\w*)\s*(?P<shift>[+-]\s*\d+)?\s*(?P<op><=|>=|<|>)\s*(?P<value>[^&|]+?)\s*(?=$|[&|])')
RANGE = re.compile(r'inrange\(\s*(?P<name>[A-Za-z_]\w*)\s*,\s*(?P<low>[^,()]+(?:\([^()]*\))?)\s*,\s*(?P<high>[^,()]+(?:\([^()]*\))?)\s*\)')
MARKER = re.compile(r'(?i)^(?:(?:qui|noi)\w*\s+)*di(?:splay)?\s.*"EXT_SAMPLE\s+([^\s"]+)')
COUNTED = re.compile(r'(?i)^(?:(?:qui|noi)\w*\s+)*count\s+if\s+(.+)$')


def side(condition):
    """Which end of the calendar a count takes: ('original', name, last period) or ('added', name, first period)."""
    if found := list(RANGE.finditer(condition)):
        return 'range', found[-1]['name'], (found[-1]['low'], '=' + found[-1]['high'])
    found = [m for m in PERIOD.finditer(condition) if m['value'] != '0' and m['value'] != '=0']      # a sign, not a date
    if not found:
        return None
    last = found[-1]
    for other in found[:-1]:                                       # year>2014 & year<=2019
        if (other['name'], other['shift']) == (last['name'], last['shift']) and other['op'][0] != last['op'][0]:
            low, high = (other, last) if other['op'][0] == '>' else (last, other)
            return 'range', last['name'] + (last['shift'] or '').replace(' ', ''), (low['value'], high['op'].strip('<>') + high['value'])
    return 'original' if last['op'][0] == '<' else 'added', last['name'] + (last['shift'] or '').replace(' ', ''), last['op'].strip('<>') + last['value']


def period_pair(conditions):
    """The two counts of one EXT_SAMPLE line: the original years and the added years of the same period variable."""
    known = [(c, side(c)) for c in conditions]
    known = [(c, s) for c, s in known if s]
    for i in range(len(known) - 1, 0, -1):
        for j in range(i - 1, -1, -1):
            (first, a), (second, b) = known[j], known[i]
            if a[1] == b[1] and (a[0], b[0]) in (('original', 'added'), ('range', 'range'), ('original', 'range'), ('range', 'added')):
                return first, second
            if a[1] == b[1] and (a[0], b[0]) in (('added', 'original'), ('range', 'original'), ('added', 'range')):
                return second, first
    return None


def with_splits(code, capture=False):
    """The cell plus one `review_split` call after each EXT_SAMPLE line, and the period conditions by key.

    `capture` also stores the active estimate under the key, for scripts that write no table of their own.
    """
    out, seen, outside, pairs, before = [], [], [], {}, None
    for line in code.split('\n'):
        out.append(line)
        text = line.strip()
        if found := COUNTED.match(text):
            seen.append(found[1].strip())
        elif found := MARKER.match(text):
            if capture:
                out.append(f'quietly review_capture ., table("{found[1]}") out("estimates.tsv")')
            if pair := period_pair(seen) or (before if not seen else None):      # two results may share one count
                pairs[found[1]] = pair
                out.append(f'quietly review_split, key("{found[1]}") original({pair[0]}) added({pair[1]}) out("splits.tsv")')
            elif pair := period_pair(outside):                     # counted once before a loop that only prints
                pairs[found[1]] = pair
            before, seen = pair, []
        elif re.search(r'(?:^|\s)\{\s*$|^\}', text):               # counts made outside a loop do not belong to a line inside it
            outside, seen, before = seen or outside, [], None
    return '\n'.join(out), pairs


def prepared(code, root, workdir):
    """The cell with the split calls and with the reproduction ado folder found from the review's own run folder."""
    code, _ = with_splits(code)
    place = Path(execution.os.path.relpath(Path(root) / 'output/reproductions/resources', workdir))
    code = re.sub(r'(?:\.\./)+output/reproductions/resources/', f'{place}/', code)
    code = re.sub(r'(adopath\s*\+\+\s*)"[^"`$]*/reproductions?/(?:resources/)?ado"', rf'\1"{place}/ado"', code)
    ado = Path(root) / execution.ADO
    folders = sorted(set(re.findall(r'\busing\s+"([A-Za-z]\w*)/[^/"]+"', code)) - {'tables', 'figures', 'data'})      # output folders of its own
    code = ''.join(f'capture mkdir "{f}"\n' for f in folders) + code
    return (f'* review_split {execution.sha(ado / "review_split.ado")[:16]}\n'
            f'quietly adopath ++ "{execution.os.path.relpath(ado, workdir)}"\n{code}')


def links_of(paper_id, root):
    path = Path(root) / review_compare.LINKS / f'{paper_id}.json'
    return {scope_of(f): f for f in read(path)['fits']} if path.is_file() else {}


def cells_to_run(extension):
    """{cell: tables} behind the extended rows, with the cells of other readings."""
    folder, fits, cells = extension.fits()
    links, wanted = links_of(extension.paper_id, extension.root), {}
    for fit in fits:
        if fit.get('blocked_reason') or not fit.get('cell_id'):
            continue
        wanted.setdefault(fit['cell_id'], set()).add(fit['table_basename'])
        for other in links.get(scope_of(fit), {}).get('alternatives', []):
            if other['cell_id'] in cells:
                wanted.setdefault(other['cell_id'], set()).add(other['table'])
    return folder, cells, wanted


def table_difference(old, new):
    """Differences between two tables, apart from the last digits of full-precision figures."""
    found = execution.same_table(old, new)
    size = found and re.search(r'largest relative difference ([\d.e+-]+),', found)
    return None if size and float(size[1]) < 1e-9 else found


def rerun(extension, cell_id, tables, hashes, timeout, force):
    folder, cells, _ = cells_to_run(extension)
    code = extension.prepared(cell_id)
    result = execution.run_cell(extension.paper_id, cell_id, code, folder, sorted(extension.exports(cell_id, tables)), hashes, timeout, extension.root, force, RUNS)
    if not extension.keeps_estimates:                              # the job kept its estimates in the exported table
        again = {t: d for t in result['table_differences'] if (d := table_difference(folder / f'{t}.csv', extension.place(cell_id) / f'{t}.csv'))}
        return dict(result, table_differences=again, shift=0, estimate_difference=None)
    shift, where = estimate_difference(extension.estimates(cell_id), extension.place(cell_id) / 'estimates.tsv')
    return dict(result, shift=shift, estimate_difference=where)


OMITTED = re.compile(r'(?:^|[:#])\d*(?:b|o|co|bo)\.')            # base levels and terms Stata left out


def estimate_difference(kept, new):
    """How the rerun's full-precision estimates differ from those the extension saved: (largest shift in standard errors, where)."""
    old, now, worst = execution.parse(kept), execution.parse(new), (0, None)
    if not old:
        return None, 'the job kept no estimates'
    for table, fits in old.items():
        again = {f['name']: f for f in now.get(table, [])}
        for fit in fits:
            if not fit['found']:
                continue
            if fit['name'] not in again or set(fit['terms']) != set(again[fit['name']]['terms']):
                return None, f"{table}: {fit['name']} has other terms or is missing"
            for name, a in fit['terms'].items():
                b = again[fit['name']]['terms'][name]
                if OMITTED.search(name) and not a['b'] and not b['b']:
                    continue
                if any((a[k] is None) != (b[k] is None) for k in ('b', 'se')):
                    return None, f"{table}: {fit['name']} {name} loses or gains a figure"
                for k in ('b', 'se'):
                    if a[k] is not None and not isclose(a[k], b[k], rel_tol=1e-6, abs_tol=1e-12):
                        shift = abs(a[k] - b[k]) / (a['se'] or abs(a[k]) or 1)
                        worst = max(worst, (shift, f"{table}: {fit['name']} {name} {k} {a[k]:.6g} and {b[k]:.6g}"), key=lambda x: x[0])
    return worst


# ---------------------------------------------------------------- code changes

HARMLESS_STATA = re.compile(r'(?i)^(?:(?:qui|noi|cap)\w*\s+)*(?:count|su(?:m|mm|mmarize)?|di(?:splay)?|tab(?:ulate|stat)?|tab[12]|table|describe|assert|levelsof|label|la|'
                            r'codebook|which|file|adopath|set|version|isid|duplicates report|list|notes?|exit|estadd|scalar|confirm|log|corr\w*|timer|tempname|tempvar|format)\b'
                            r'|^(?:else\b.*|if\b.*|for(?:each|values)\b.*)?[{}]?\s*$|^(?:else|if|foreach|forvalues)\b[^\n]*\{$|^\}')
COUNT_LOCAL = re.compile(r'(?i)^(?:(?:qui|cap)\w*\s+)*(?:local|scalar)\s+[^\s=]+\s*(?:=\s*|:\s*env\w*\s+\w+$)(?:.*\b[re]\(\w+\).*|.*\b_(?:b|se)\[.*|(?:strtrim\()?string\(.*|(?:[-+*/() \d.]|`\w+\')*|`?\w*\'?|[\d.\s+*/()-]*)?$')
MARK_SAMPLE = re.compile(r'(?i)^(?:(?:qui|cap)\w*\s+)*g(?:en\w*)?\s+byte\s+\S+\s*=\s*e\(sample\)$')
HARMLESS_SAS = re.compile(r'(?i)^(?:title\d*|footnote\d*|%put|options?|ods|run|quit|proc\s+(?:print|freq|means|summary|contents|univariate)|tables?|select|var|format|label|'
                          r'%end|%else|%mend|%macro|proc\s+sql|end)\b')
TEXT = re.compile(r'(?i)^(?:(?:qui|noi|cap)\w*\s+)*(?:esttab|estout|title\d*|footnote\d*|label|la|di(?:splay)?|%put|notes?|graph|twoway)\b')
DATE = re.compile(rf"(?i)(\d{{1,2}}[a-z]{{3}})({YEAR}|\d\d)(?='|\b)|(?<![\d.])({YEAR})(?:(0[1-9]|1[0-2])([0-3]\d))?(?![\d.]*\d)")


def statements(text, language):
    """Statements without comments, titles or spacing, so that only commands are compared."""
    if language == 'sas':
        text = re.sub(r'/\*.*?\*/', ' ', text, flags=re.S)
        parts = [p for p in text.split(';')]
        return [t for p in parts if (t := re.sub(r'\s+', ' ', p).strip()) and not re.match(r'%?\*', t)]
    text = re.sub(r'/\*.*?\*/', ' ', re.sub(r'///[^\n]*\n', ' ', text), flags=re.S)
    return [t for line in text.split('\n') if (t := re.sub(r'\s+', ' ', re.sub(r'(?:^|\s)//.*$', '', line)).strip()) and not t.startswith('*')]


def plain(statement):
    """The statement with descriptive text and folder locations blanked."""
    statement = re.sub(r'"(?:\.\./)*[\w./-]*/(?:resources|reproduction)/ado"', '"ADO"', statement)
    return re.sub(r'"[^"]*"', '""', statement) if TEXT.match(statement) else statement


def masked(statement):
    text = re.sub(r'YEAR(?:\s*[, ]\s*YEAR)+', 'YEAR', DATE.sub('YEAR', plain(statement)))      # a list of years counts as one period
    return re.sub(r'\d+(?:\.\d+)?', '#', text).lower()


def years_in(statement):
    return [int(m[2]) + (1900 if int(m[2]) > 30 else 2000) if m[2] and len(m[2]) == 2 else int(m[2] or m[3]) for m in DATE.finditer(plain(statement))]


def numbers_in(statement):
    return re.findall(r'\d+(?:\.\d+)?', DATE.sub('YEAR', plain(statement)))


COMPARES = re.compile(r'(?i)<|>|=\s*[\'"]?\d|between|inrange|\b(?:le|lt|ge|gt|eq|to)\b')


def code_changes(old, new, language, allowed):
    """Sort the differences between two versions of a program: moved dates, counting lines, and everything else.

    `allowed` holds the numbers of years by which the sample end moved.
    """
    a, b = statements(old, language), statements(new, language)
    moved, numbers, other, counting, same = [], [], [], 0, []
    harmless = lambda t: bool((HARMLESS_SAS if language == 'sas' else HARMLESS_STATA).match(t) or language == 'stata' and (COUNT_LOCAL.match(t) or MARK_SAMPLE.match(t)))
    for kind, i, j, k, m in SequenceMatcher(None, [masked(x) for x in a], [masked(x) for x in b], autojunk=False).get_opcodes():
        if kind == 'equal':
            for x, y in zip(a[i:j], b[k:m]):
                before, after = years_in(x), years_in(y)
                shifts = [(p, q) for p, q in zip(before, after) if p != q] if len(before) == len(after) else [(before[-1], after[-1])]
                moved += [(p, q, y) for p, q in shifts]
                if not shifts and before and not harmless(y) and COMPARES.search(plain(y)):
                    same.append((before, y))
                if numbers_in(x) != numbers_in(y) and not (TEXT.match(y) or harmless(y)):
                    numbers.append(f'{x}  =>  {y}')
            continue
        for sign, text in [('-', t) for t in a[i:j]] + [('+', t) for t in b[k:m]]:
            if harmless(text):
                counting += 1
            else:
                other.append(f'{sign} {text}')
    source = {p for p, _, _ in moved}                              # a year that moved in one filter and stayed in another
    text = lambda keep: [f'{p} to {q}: {t}' for p, q, t in moved if keep(q - p)]
    return {'date moved': text(lambda n: n in allowed), 'date moved by fewer years': text(lambda n: n < min(allowed)),
            'date moved by more years': text(lambda n: n >= min(allowed) and n not in allowed), 'other number changed': numbers, 'other change': other, 'counting': counting,
            'date not moved': [f"{', '.join(str(y) for y in before if y in source)}: {t}" for before, t in same if any(y in source for y in before)]}


def compare_code(paper_id, report, root, cells):
    """One line per changed statement of the published code against the accepted code. Of a notebook only these cells, or all as one program."""
    allowed, out = {report['years']}, []
    for row in report['analyses']:
        if row['status'] in EXTENDED:
            allowed.add(year_of(row['supported_end']) - year_of(row['original_end']))
    for file in report.get('replay_code', []):
        old, new = Path(root) / file['predecessor'], Path(root) / PACKAGES / paper_id / file['path']
        if new.name == 'submission.json':
            continue
        if new.suffix == '.ipynb':
            books = [{c.get('id'): ''.join(c['source']) for c in read(p)['cells'] if c['cell_type'] == 'code'} for p in (old, new)]
            pairs = ([(f'{new.name} {name}', books[0].get(name, ''), books[1].get(name, ''), 'stata') for name in sorted(cells)] if cells is not None else
                     [(new.name, *('\n'.join(b.values()) for b in books), 'sas' if new.stem == 'sas' else 'stata')])
        else:                                                      # build.sas and helper programs
            pairs = [(new.name, old.read_text(errors='replace'), new.read_text(errors='replace'), {'.sas': 'sas', '.do': 'stata'}.get(new.suffix, 'other'))]
        for name, before, after, language in pairs:
            found = code_changes(before, after, language, allowed)
            out += [{'paper_id': paper_id, 'file': name, 'kind': kind, 'statement': t} for kind, texts in found.items() if kind != 'counting' for t in texts]
    return out


# ---------------------------------------------------------------- checks

def year_of(value):
    found = re.match(YEAR, str(value)) if value is not None else None
    return int(found[0]) if found else None


def moments(*values):
    """Dates as tuples cut to the precision they share, so that 2006-06-30 comes before 2006-12-31 but equals 2006."""
    parts = [tuple(map(int, m.groups(default='0'))) if (m := re.match(rf'({YEAR})(?:-(\d\d))?(?:-(\d\d))?', str(v))) else (0, 0, 0) for v in values]
    return [p[:next((i for i in range(3) if any(not q[i] for q in parts)), 3)] for p in parts]


def another_unit(counted, estimated):
    """The count line and Stata's N count different things, such as firm-years and the firms of a second step."""
    return bool(counted and estimated) and not 1 / OTHER_UNIT < counted / estimated < OTHER_UNIT


def cutoff_years(condition):
    """Last calendar years that the 'original' condition can stand for, on the plain or the shifted clock."""
    end = side(condition)
    if end is None:
        return set()
    kind, name, value = end
    value = value[1] if kind == 'range' else value
    text, strict = value.lstrip('='), not value.startswith('=')
    if found := re.search(YEAR, text):
        last, shift = int(found[0]) - (strict and bool(re.fullmatch(YEAR, text.strip()) or re.search(r'(?i)[mq]1\)|\b0?1jan', text))), re.search(r'[+-]\d+$', name)
        return {last, last - int(shift[0])} if shift else {last}
    if re.fullmatch(r'\d{1,3}', text.strip()):                     # a Stata month or quarter number
        last = int(text) - strict
        return {1960 + last // 12, 1960 + last // 4}
    return set()


def terms_of(fit):
    """Regressors without factor levels or dummy numbers, so that added year, firm or manager dummies do not count as a change."""
    names = {'#'.join(re.sub(r'^(?:\d+[a-z]*|[a-z]+)\.', '', p) for p in name.split(':')[-1].split('#')) for name in fit['order']}
    names = {re.sub(rf'(?<=[a-z_]){YEAR}$', '#', n) for n in names}
    families = Counter(re.sub(r'\d+$', '', n) for n in names)
    return {re.sub(r'\d+$', '#', n) if families[re.sub(r'\d+$', '', n)] >= DUMMIES else n for n in names}


def masked_command(fit):
    return re.sub(rf'\b{YEAR}\b', 'YEAR', re.sub(r'\s+', ' ', fit['macros'].get('cmdline', ''))).strip()


def model_change(old, new):
    """What differs between the two estimated models, or None. Years inside conditions may differ."""
    out = []
    for name, label in (('cmd', 'command'), ('depvar', 'dependent variable'), ('clustvar', 'clustering'), ('absvars', 'absorbed effects'), ('absvar', 'absorbed effects'),
                        ('vce', 'variance'), ('wexp', 'weights')):
        a, b = (f['macros'].get(name, '') for f in (old, new))
        if a != b:
            out.append(f'{label}: {a or "none"} and {b or "none"}')
    a, b = terms_of(old), terms_of(new)
    if a != b:
        gone, added = sorted(a - b), sorted(b - a)
        out.append(f"{len(gone)} terms gone ({', '.join(gone[:5])}), {len(added)} added ({', '.join(added[:5])})")
    elif masked_command(old) != masked_command(new) and not out and not any(t.endswith('#') for t in a):
        out.append(f'command line: {masked_command(old)[:150]} and {masked_command(new)[:150]}')
    return '; '.join(out) or None


def printed_markers(extension):
    """EXT_SAMPLE lines of the reruns: {(cell, key): (original, added, last)}."""
    out = {}
    for cell in extension.cells():
        log = extension.place(cell) / 'cell.log'
        for key, a, b, last in re.findall(r'(?m)^EXT_SAMPLE (\S+) +([\d.,]+) +([\d.,]+) +(\S+)', log.read_text(errors='replace') if log.is_file() else ''):
            out[cell, key] = (float(a.replace(',', '')), float(b.replace(',', '')), last)
    return out


def same_number(a, b, tolerance=1e-5):
    return a is not None and b is not None and isclose(a, b, rel_tol=tolerance, abs_tol=1e-12)


def report_checks(paper_id, report, root, extension=None, estimates=None):
    """Flags of the published report against the records and the evidence. Every check that applies leaves one line."""
    root, out = Path(root), []
    def check(name, good, scope=None, found=None, expected=None):
        out.append({'paper_id': paper_id, 'scope_id': scope, 'check': name, 'status': 'ok' if good else 'unclear' if good is None else 'flag',
                    'found': found, 'expected': expected})
    accepted = root / execution.PACKAGES / paper_id / 'accepted.json'
    if accepted.is_file():
        current = Path(read(accepted)['path']) / 'outcome.json'
        same = Path(report['inputs']['predecessor']) == current and execution.sha(root / current) == report['input_hashes']['predecessor']
        check('extends the accepted reproduction', same, found=report['inputs']['predecessor'], expected=str(current))
        done = {scope_of(f) for f in read(root / current)['fits'] if f['execution_status'] == 'executed'}
        rows = {a['scope_id'] for a in report['analyses'] if a['status'] != 'prior_unexecuted'}
        check('every executed regression has a row', done == rows, found=', '.join(sorted(rows ^ done)) or None)
    elif (source := root / execution.author.PACKAGES / paper_id / 'report.json').is_file():
        current = str(source.relative_to(root))
        check('extends the accepted reproduction', report['inputs']['predecessor'] == current and execution.sha(source) == report['input_hashes']['predecessor'],
              found=report['inputs']['predecessor'], expected=current)
    record = root / 'output/samples/records' / f'{paper_id}.json'
    periods = {s['sample_id']: s['sample_period'] or {} for s in read(record)['samples']} if record.is_file() else {}
    markers = printed_markers(extension) if extension else {}
    pairs = {cell: with_splits(code)[1] for cell, code in extension.cells().items()} if extension else {}
    cell_of = {scope_of(f): f.get('cell_id') for f in extension.fits()[1]} if extension else {}
    rows = {id(a): scope for scope, a in extension.rows.items()} if extension else {}
    folder = root / read(accepted)['path'] if accepted.is_file() else None
    before = '\n'.join(f.read_text(errors='replace') for f in (folder / 'build.sas', folder / 'stata.ipynb') if f.is_file()) if folder else ''
    for row in report['analyses']:
        if row['status'] in EXTENDED and extension and id(row) not in rows:
            check('every executed regression has a row', False, row['scope_id'], 'the review found no regression for this row')
            continue
        scope, status, original, requested, supported = (row[k] for k in ('scope_id', 'status', 'original_end', 'requested_end', 'supported_end'))
        scope = rows.get(id(row), scope)
        if original is not None and requested is not None:
            check('requested end', year_of(requested) == year_of(original) + report['years'], scope, requested, f"{original} + {report['years']} years")
        if status not in EXTENDED:
            continue
        ends = {year_of(periods[s].get('end')) for s in row['sample_ids'] if s in periods} - {None}
        check('original end', year_of(original) in ends if ends else str(year_of(original)) in before or None, scope, original,
              ', '.join(map(str, sorted(ends))) or 'neither in the sample record nor in the accepted code')
        reached, asked = moments(supported, requested)
        check('full or partial', (status == 'extended_full') == (reached >= asked), scope, f'{status}, supported to {supported}', requested)
        (first, last), (seen, limit) = moments(original, row['last_added']), moments(row['last_added'], supported)
        check('last added period', first < last and seen <= limit, scope, row['last_added'], f'after {original}, to {supported}')
        if extension is None:
            continue
        cell, key = cell_of.get(scope), row['key']
        marker, mine = markers.get((cell, key)), pairs.get(cell, {})
        check('printed counts', marker is not None and marker[:2] == (row['original_n'], row['added_n']) and str(marker[2]) == str(row['last_added']), scope,
              marker and ' '.join(f'{x:g}' if isinstance(x, float) else x for x in marker), f"{row['original_n']} {row['added_n']} {row['last_added']}")
        pair = mine.get(key) or next((v for k, v in mine.items() if '`' in k), None)
        years = cutoff_years(pair[0]) if pair else set()
        check('counting cutoff', year_of(original) in years if years else None, scope, pair and pair[0], original)
        old, new = (estimates or {}).get(scope, (None, None))
        if not old or not new:
            check('estimates of both periods', False, scope, 'original' if not old else 'extended', 'both')
            continue
        n0, n1 = old['scalars'].get('N'), new['scalars'].get('N')
        both = row['original_n'] + row['added_n']                  # a study of firm averages has the same firms in both periods
        check('added up to N', None if not n1 or another_unit(both, n1) or n1 == row['original_n'] == row['added_n'] else same_number(n1, both, 1e-12), scope, both, n1)
        if n0:
            check('original years keep their sample', None if another_unit(row['original_n'], n0) else abs(row['original_n'] / n0 - 1) <= SAMPLE_DRIFT, scope, row['original_n'], n0)
        if old['macros']:                                          # an estimate read from a printed table names no command
            change = model_change(old, new)
            check('same model', change is None, scope, change)
    return out


def figures(comparison):
    """Numbers written in a comparison, as text."""
    text = comparison if isinstance(comparison, str) else json.dumps(comparison, ensure_ascii=False)
    return re.findall(r'(?<![\w.])[-+]?\d[\d,]*(?:\.\d+)?(?:[eE][-+]?\d+)?(?![\d])', text.replace('\u2212', '-'))


def quotes(text, value):
    """Whether a written number is this value, rounded to the digits shown."""
    if value is None:
        return False
    shown, digits = float(text.replace(',', '')), len(text.lower().split('e')[0].partition('.')[2])
    if 'e' in text.lower():
        return isclose(shown, value, rel_tol=max(10 ** -digits, 1e-9))
    return digits > 0 and any(isclose(shown, value * unit, abs_tol=.5000001 * 10 ** -digits) and (shown != 0) for unit in (1, 100))


def table_checks(paper_id, extension):
    """Tables in the published package against the rerun, or against the job's own copy where the cell was not run again."""
    published, wrong, seen = extension.root / PACKAGES / paper_id / 'results', [], 0
    again = {p.name: p for p in extension.runs.glob('*/**/*.csv')}
    kept = {p.name: p for p in (extension.job / 'work').rglob('*.csv')}
    for path in sorted(published.rglob('*.csv')):
        source = again.get(path.name) or kept.get(path.name)
        difference = table_difference(path, source) if source else 'the job holds no such table'
        seen += 1
        if difference:
            wrong.append(f'{path.name}: {difference}')
    return [{'paper_id': paper_id, 'scope_id': None, 'check': 'published tables', 'status': 'flag' if wrong else 'ok', 'found': '; '.join(wrong)[:400] or f'{seen} tables', 'expected': None}]


def focal_checks(paper_id, report, links, extension):
    """Research-interest coefficients in the report against the estimates that the extension saved."""
    out, table = [], {scope_of(f): f for f in extension.fits()[1]}
    for scope, row in extension.rows.items():
        link = links.get(scope)
        if row['status'] not in EXTENDED or not link or scope not in table:
            continue
        if 'focal_results' not in row:                             # earlier reports quote their coefficients in words
            now, told = {f['name']: f for f in extension.captured(table[scope])}, figures(row['comparison'])
            mine = [review_compare.reproduced(x, now[x['estimate'] or link['estimate']]) for x in link['links']
                    if x['link'] == 'linked' and x['research_interest'] and (x['estimate'] or link['estimate']) in now]
            quoted = [m for m in mine if m and any(quotes(t, m['b']) for t in told)]
            if mine:
                out.append({'paper_id': paper_id, 'scope_id': scope, 'check': 'coefficients quoted in the report', 'status': 'ok' if len(quoted) == len(mine) else 'unclear',
                            'found': f'{len(quoted)} of {len(mine)} linked coefficients appear in the comparison text', 'expected': '; '.join(f"{m['b']:.5g}" for m in mine if m and m not in quoted)[:200]})
            continue
        saved, mine = {f['name']: f for f in extension.saved(table[scope])}, []
        for x in link['links']:
            if x['link'] == 'linked' and x['research_interest'] and (x['estimate'] or link['estimate']) in saved:
                mine.append(review_compare.reproduced(x, saved[x['estimate'] or link['estimate']]))
        given = [f['extended'] for f in row.get('focal_results') or [] if f['reading'] == 'baseline']
        wrong = [g for g in given if not g or not any(m and same_number(g['estimate'], m['b']) and (g['se'] is None or same_number(g['se'], m['se'])) for m in mine)]
        if mine or given:
            out.append({'paper_id': paper_id, 'scope_id': scope, 'check': 'reported coefficients', 'status': 'flag' if wrong or len(given) < len(mine) else 'ok',
                        'found': f'{len(given)} reported, {len(wrong)} not among the saved estimates', 'expected': f'{len(mine)} linked coefficients'})
    return out


# ---------------------------------------------------------------- comparison

AGAINST_US = {'pass': 'same direction and significance', 'fail: not significant': 'lost significance', 'fail: weaker p range': 'weaker significance',
              'fail: opposite direction': 'significant in the opposite direction', 'fail: opposite direction, not significant': 'lost significance, opposite sign',
              'fail: coefficient size': 'other coefficient size', 'insignificant in both': 'insignificant in both periods',
              'insignificant in paper, significant in reproduction': 'became significant'}
GONE = 'no reproduced value'                                        # such as a treatment effect in years that are all treated
CHANGE = {('pass', 'pass'): 'held', ('pass', 'fail'): 'lost', ('fail', 'pass'): 'gained', ('fail', 'fail'): 'still fails'}


def against(first, second, rules):
    """Outcome of one estimate {'b', 'p'} judged against another instead of against the paper."""
    if not first or not second or first['b'] is None or second['b'] is None or first['p'] is None:
        return None
    ratio = second['b'] / first['b'] if first['b'] else None
    return review_compare.judge((first['p'], first['p'], 'reproduction'), 1 if first['b'] > 0 else -1, second, ratio, rules)[0]


def verdict(outcomes):
    """Whether the research-interest rows of one regression lead to the same conclusion as our original-period estimate."""
    known = Counter(o for o in outcomes if o)
    result = review_compare.settle(known, 0)[0] if known else None
    return {'pass': 'same conclusion', 'fail': 'different conclusion', 'open': 'cannot be estimated' if set(known) == {GONE} else 'open'}.get(result, result)


def split_estimates(extension, fit, link, key, pooled):
    """({part: estimate}, why not). The parts count only if repeating the command on the whole sample returns the pooled estimate."""
    parts = execution.parse(extension.place(fit['cell_id']) / 'splits.tsv')
    get = lambda part: next(iter(parts.get(f'{key}:{part}', [])), None)
    whole = get('all')
    if whole is None:
        return {}, 'no period condition beside the count line'
    if not whole['found']:
        return {}, whole['name']
    for x in link['links']:
        if x['link'] == 'linked' and x['research_interest']:
            mine, saved = review_compare.reproduced(x, extension.split_term(scope_of(link), whole)), review_compare.reproduced(x, pooled[x['estimate'] or link['estimate']])
            if mine is None:
                return {}, 'the table reports a figure computed after the regression'
            if saved is None or not same_number(mine['b'], saved['b'], 1e-6) or (saved['se'] and not same_number(mine['se'], saved['se'], 1e-6)):
                return {}, 'repeating the command does not return the pooled estimate'
    return {part: get(part) for part in ('original', 'added')}, None


def review(paper_id, root, rules, report, job):
    """Lines for checks.csv, numbers.csv, fits.csv and code_changes.csv of one paper."""
    root, extension = Path(root), extension_of(paper_id, root, report, job)
    before, first = review_compare.compare(paper_id, root, rules)
    after, second = review_compare.compare(paper_id, root, rules, store=extension)
    links, original = links_of(paper_id, root), execution.Reproduction(paper_id, root)
    table = {scope_of(f): f for f in extension.fits()[1]}
    where = lambda r: (r['model_id'], r['result_set_id'], r['quantity'], r['parameter_id'])
    old_rows, old_fits = {where(r): r for r in before}, {scope_of(f): f for f in first}
    numbers, fits, estimates = [], [], {}
    for summary in second:
        scope = scope_of(summary)
        row, link, past = extension.rows.get(scope), links.get(scope), old_fits.get(scope, {})
        if row is None or row['status'] == 'prior_unexecuted':
            continue
        line = {'paper_id': paper_id, 'model_id': summary['model_id'], 'result_set_id': summary['result_set_id'], 'key': row['key'], 'status': row['status']}
        fits.append(line)
        if row['status'] not in EXTENDED:
            line['note'] = ' '.join(row['reason'].split())[:300]
            continue
        line |= {'ran_clean': summary['ran_clean'], 'in_original_period': past.get('result'), 'in_longer_period': summary['result'],
                 'change': CHANGE.get((past.get('result'), summary['result']), 'not judged' if summary['result'] not in ('pass', 'fail') else 'no earlier verdict')}
        if line['change'] == 'lost' and past.get('judged_on') == 'results that are insignificant in the paper':
            line['change'] = 'null result became significant'
        fit = table[scope]
        if link is None:
            line['note'] = 'no link file for this regression'
            continue
        kept = {f['name']: f for f in original.captured({'cell_id': link['cell_id'], 'table_basename': link['table'], 'stored': link['cell_id'] is None})}
        now = {f['name']: f for f in extension.captured(fit)}
        estimates[scope] = kept.get(link['estimate']), now.get(link['estimate'])
        if link['estimate'] not in now:
            continue
        parts, why = split_estimates(extension, fit, link, row['key'], now)
        parts = {part: extension.split_term(scope, estimate) if estimate and estimate['found'] else estimate for part, estimate in parts.items()}
        how, outcomes, by_part = {x['parameter_id']: x for x in link['links']}, [], {p: [] for p in parts}
        for r in after:
            if scope_of(r) != scope or r.get('reproduced') is None:
                continue
            past_row, x = old_rows.get(where(r), {}), how.get(r['parameter_id'])
            if r['quantity'] not in ('coefficient', 'test'):           # standard errors, t, p, N and R2 carry no verdict of their own
                numbers.append({k: r.get(k) for k in ('paper_id', 'model_id', 'result_set_id', 'parameter_id', 'label', 'research_interest', 'quantity', 'published')}
                               | {'original': past_row.get('reproduced'), 'extended': r['reproduced'], 'note': past_row.get('note')})
                continue
            mine = {'b': r['reproduced'], 'p': r['reproduced_p']}
            ours = {'b': past_row.get('reproduced'), 'p': past_row.get('reproduced_p')}
            outcome = against(ours, mine, rules)
            entry = {k: r[k] for k in ('paper_id', 'model_id', 'result_set_id', 'parameter_id', 'label', 'research_interest', 'quantity', 'published')} | {
                'original': ours['b'], 'original_p': ours['p'], 'extended': r['reproduced'], 'extended_p': r['reproduced_p'], 'against_paper_before': past_row.get('outcome'),
                'against_paper': r['outcome'], 'against_reproduction': AGAINST_US.get(outcome, outcome), 'note': r.get('note')}
            if r['quantity'] == 'coefficient' and x:
                got = review_compare.reproduced(x, now[x['estimate'] or link['estimate']])
                was = kept.get(x['estimate'] or link['estimate'])
                was = was and review_compare.reproduced(x, was)
                entry |= {'original_se': was and was['se'], 'extended_se': got and got['se']}
                for part, estimate in parts.items():
                    value = review_compare.reproduced(x, estimate) if estimate and estimate['found'] else None
                    value = value if value and value['se'] else None   # an omitted term has no estimate in this part
                    entry |= {f'{part}_years_{k}': value and value[k] for k in ('b', 'se', 'p')}
                    if r['research_interest']:
                        by_part[part].append(against(ours, value, rules) if value else GONE)
            if r['research_interest']:
                outcomes.append(outcome)
            numbers.append(entry)
        if parts and not any(by_part.values()):
            parts, why = {}, 'the verdict rests on a joint or difference test'
        line |= {'against_reproduction': verdict(outcomes), 'what_changed': '; '.join(f'{n} {AGAINST_US.get(o, o)}' for o, n in Counter(o for o in outcomes if o).most_common()),
                 'accepted_n': kept.get(link['estimate'], {'scalars': {}})['scalars'].get('N'), 'original_n': row['original_n'], 'added_n': row['added_n'],
                 'extended_n': now[link['estimate']]['scalars'].get('N'), 'research_tested': summary.get('research_tested'), 'research_pass': summary.get('research_pass'), 'split': 'yes' if parts else 'no', 'why_not_split': why}
        for part, estimate in parts.items():
            line |= {f'{part}_years_n': estimate and estimate['scalars'].get('N'), f'{part}_years': verdict(by_part[part]) if estimate and estimate['found'] else
                     estimate and estimate['name']}
        line |= {k: summary[k] for k in ('other_readings', 'depends_on_reading') if summary.get(k)}
    changes = compare_code(paper_id, report, root, None if isinstance(extension, Deposit) else cells_to_run(extension)[2])
    checks = report_checks(paper_id, report, root, extension, estimates) + focal_checks(paper_id, report, links, extension) + table_checks(paper_id, extension)
    for name in ('other change', 'other number changed', 'date moved by fewer years', 'date not moved'):
        found = [c for c in changes if c['kind'] == name]
        checks.append({'paper_id': paper_id, 'scope_id': None, 'check': f'code: {name}', 'status': 'flag' if found else 'ok',
                       'found': f"{len(found)} statements, first in {found[0]['file']}: {found[0]['statement'][:200]}" if found else None})
    return checks, numbers, fits, changes


def without_run(paper_id, report, root):
    """Rows of a report that has nothing to rerun."""
    fits = [{'paper_id': paper_id, 'model_id': a['scope_id'].split(' / ')[0], 'result_set_id': a['scope_id'].split(' / ')[-1], 'key': a['key'], 'status': a['status'],
             'note': ' '.join(a['reason'].split())[:300]} for a in report['analyses'] if a['status'] != 'prior_unexecuted']
    return report_checks(paper_id, report, root), [], fits, []
