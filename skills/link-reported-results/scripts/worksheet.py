#!/usr/bin/env python3
"""Link paper rows to Stata terms where names and labels settle it, and list the rest for drafting.

The worksheet never contains a published or a reproduced number, so a link cannot be chosen because
the results agree. Makes no model calls.
"""
import argparse
from collections import Counter
from functools import lru_cache
import hashlib
import json
from pathlib import Path
import re
import sys

import numpy as np
from scipy.optimize import linear_sum_assignment

ROOT = Path(__file__).resolve().parents[3]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))
from scripts import review_execution as execution
from scripts.review_extraction import compact, rows_of, similar

ACCEPT, MARGIN = .85, .06
CONSTANT = re.compile(r'(?:^|:)(?:_cons|_b_cons|cons|[Cc]onstant|[Ii]ntercept)$')
ACROSS = re.compile(r'(?i)differen|contrast|minus|high.{0,5}low|low.{0,5}high')
CROSS = re.compile(r'\s*(?:×|\*|#+|∗| [xX] )\s*')
TOTALS = re.compile(r'(?i)\btotal|\bsum\b|\+|[−–-]\s*\w+\s*(?:=|coefficient)|difference|minus|\bless\b|test|=\s*0')


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


SUFFIX = re.compile(r'(?i)(?:_?rank|_(?:w\d*|win\w*|m|c|r|z|std|s|adj|main|final|raw|pct|usd|dec|rk|l\d?|lag\d?|lead\d?|f\d?|t|it|tm\d|tp\d))+$')
BEFORE = re.compile(r'(?i)t\s*[-−–]\s*(\d)|(?<![a-z])(?:lag(?:ged)?|prior|previous|beginning)(?![a-z])|_l(?:ag)?(\d?)(?![a-z])|^lag|_tm(\d)|(?<![a-z])l(\d?)\.')
AFTER = re.compile(r'(?i)t\s*\+\s*(\d)|(?<![a-z])(?:lead|future|next|following)(?![a-z])|_(?:f|lead)(\d?)(?![a-z])|_tp(\d)|(?<![a-z])f(\d?)\.')


@lru_cache(maxsize=100_000)
def shift(text):
    """Years by which a name is lagged (negative) or led; None when it does not say."""
    for pattern, sign in ((BEFORE, -1), (AFTER, 1)):
        if match := pattern.search(text):
            return sign * int(next((g for g in match.groups() if g), None) or 1)
    return 0 if re.search(r'(?:_\{?[ij]?,?t\}?|[A-Z][ij]?t)$', text) else None


@lru_cache(maxsize=200_000)
def forms(text):
    """Spellings of one label: as printed, without brackets, without time and firm subscripts."""
    text = str(text or '')
    text_ = re.sub(r'(?<=[A-Z&\d])(?:i?,?j?,?[tq])(?:\s*[-−–+]\s*\d)?$', '', text)
    out = [text, text_, re.sub(r'[Δ∆δ]\s*', 'd', text_), re.sub(r'\([^)]*\)|\[[^]]*\]|\{[^}]*\}', '', text), re.sub(r'_(?:\{[^}]*\}|\([^)]*\)|[ijkmtq](?:\s?[,+−–-]?\s?[ijkmtq\d])*(?![A-Za-z]))', '', text),
           re.sub(r'^.*?[:=]\s*', '', text), re.sub(r'(?i)\b(?:ln|log)\s*\(([^)]*)\)', r'ln\1', text)]
    return tuple(dict.fromkeys(c for c in map(compact, out) if c and c not in ('ln', 'log', 'rank', 'decilerank', 'lag', 'd')))


TIMES = re.compile(r'(?i)[_ ]?[{(\[]?\s*(?:[ij]\s*,?\s*)?t\s*[-−–+]\s*\d\s*[)}\]]?|_(?:l|lag|f|lead|tm|tp)\d?(?![a-z])|(?<![a-z])(?:lag(?:ged)?|lead|prior|previous)(?![a-z])\s*|^lag_?|(?<![a-z])[lf]\d?\.')


@lru_cache(maxsize=100_000)
def timeless(text):
    """A name without its lag or lead, so that CF_{t-1}, cf_lag and L.cf agree."""
    return re.sub(r'(?:it|i,t|_t)$', '', compact(re.sub(r'[Δ∆δ]\s*', 'd', TIMES.sub('', str(text or '')))))


@lru_cache(maxsize=200_000)
def closeness(a, b):
    together = (shift(a) or 0) == (shift(b) or 0)
    if compact(a) and compact(a) == compact(b) and together:
        return 1.0
    first, second = timeless(a), timeless(b)
    if first and first == second and together:
        return .98
    value = min(.97, max((similar(x, y) for x in forms(a) for y in forms(b)), default=0.0))
    mine, theirs = shift(a), shift(b)
    if mine != theirs and (mine or theirs):
        value *= .93 if mine is None or theirs is None else .6
    return value


PLAIN = set('a an and as at by for from in into is it its of on or the to with per if that this than over divided scaled deflated winsorized current '
            'lagged period firm fiscal year end one zero otherwise indicator equal equals equaling dummy variable value item compustat crsp ibes annual '
            'natural measured calculated using defined total'.split())
SAME = {'logarithm': 'log', 'ln': 'log', 'difference': 'change', 'delta': 'change', 'δ': 'change', '∆': 'change', 'expenditures': 'expenditure',
        'shareholders': 'equity', 'assets': 'asset', 'returns': 'return', 'earnings': 'earning', 'sales': 'sale', 'accruals': 'accrual',
        'segments': 'segment', 'analysts': 'analyst', 'squared': 'square'}


@lru_cache(maxsize=50_000)
def words(text):
    text = re.sub(r'([Δ∆δ])', r' change ', text)
    found = re.findall(r'[a-z&]+|\d{2,}', re.sub(r'([a-z])([A-Z])', r'\1 \2', text).lower())
    return frozenset(SAME.get(w, w) for w in found if w not in PLAIN and len(w) > 1)


def described(row, term):
    """Shared content words between a row's name with the start of its definition and a term's label."""
    opening = re.split(r'(?<=[a-z)])[.;] ', row['definition'] or '')[0]
    mine = words(' '.join(row['texts']) + ' ' + ' '.join(opening.split()[:18]))
    best = 0.0
    for name in term['names'][1:]:
        theirs = words(name)
        if theirs and mine:
            shared = len(theirs & mine)
            best = max(best, shared / len(theirs) * (.7 + .3 * shared / len(mine)) * (1 if shared > 1 or len(theirs) == 1 else .5))
    return best


def parts(text):
    return [p for p in CROSS.split(text) if p.strip(' ()')]


def score(row_texts, term):
    """Best agreement between any name of the row and any name of the term, crossing matched part by part."""
    best = 0.0
    for text in row_texts:
        mine = parts(text)
        if len(mine) > 1 or len(term['parts']) > 1:
            if len(mine) == 1 and term['composed']:
                best = max([best] + [closeness(text, name) for name in term['names']])
            if len(mine) != len(term['parts']):
                continue
            free, total = list(term['parts']), []
            for piece in mine:
                values = [max((closeness(piece, name) for name in names), default=0) for names in free]
                k = max(range(len(values)), key=values.__getitem__)
                total.append(values[k])
                free.pop(k)
            best = max(best, min(total))
        else:
            best = max([best] + [closeness(text, name) for name in term['names']])
    return best


def base_name(piece):
    """accr_w and accr_rank are transformed versions of accr; the time shift is kept."""
    short, moved = SUFFIX.sub('', piece), shift(piece)
    return [] if short == piece or len(short) < 2 else [short + {-1: '_l1', 1: '_f1'}.get(moved, '')]


def compose(piece, regressors, variables):
    """loss_dlnrev as loss and dlnrev, when both are variables and at least one is in the same command."""
    tokens = [t for t in piece.split('_') if t]
    links = {i for i, t in enumerate(tokens) if t.lower() in ('x', 'times', 'by') and 0 < i < len(tokens) - 1}
    def split(i):
        if i == len(tokens):
            return []
        if i in links:
            return split(i + 1)
        for j in range(len(tokens), i, -1):
            name = '_'.join(tokens[i:j])
            if name != piece and len(name) > 1 and (name in regressors or name in variables) and not links & set(range(i, j)):
                rest = split(j)
                if rest is not None:
                    return [name, *rest]
        return None
    found = split(0) or []
    if len(found) < 2 or not set(found) & set(regressors):
        whole = [(a, piece[len(a):]) for a in regressors if piece.startswith(a) and piece[len(a):] in regressors and len(a) > 1 and len(piece) - len(a) > 1]
        return list(whole[0]) if len(whole) == 1 else []
    return found


def describe(term, labels, definitions, stored, learned=None, regressors=()):
    """Every readable name of a Stata term, and the names of its crossed parts."""
    bare = re.sub(r'^_b_', '', re.sub(r'^.*?:', '', term))
    pieces = [re.sub(r'^(?:\d+[a-z]*|[a-z]+)\.', '', p) for p in bare.split('#')]
    def names(piece):
        out = [piece, *base_name(piece), *labels.get(piece, []), *([stored[piece]] if piece in stored else []), *(learned or {}).get(piece, [])]
        return [x for x in dict.fromkeys(out) if x]
    whole = [term, bare, *labels.get(term, []), *labels.get(bare, [])]
    if len(pieces) == 1:
        whole += names(pieces[0])
        product = re.fullmatch(r'\(?(\w+)\)? ?\* ?\(?(\w+)\)?(?: ?\* ?\(?(\w+)\)?)?', definitions.get(pieces[0], ''))
        composed = [] if product else compose(pieces[0], regressors, {*stored, *definitions})
        if product or composed:
            pieces = composed or [g for g in product.groups() if g]
    else:
        composed = []
    crossed = [names(p) for p in pieces]
    for label in whole:                                            # "Post × Treated" given as one label
        split = parts(label)
        if len(split) == len(crossed) and len(split) > 1:
            crossed = [c + [s] for c, s in zip(crossed, split)]
        elif len(split) > 1 and len(crossed) == 1:
            crossed = [[s] for s in split]
    return {'term': term, 'names': [x for x in dict.fromkeys(whole) if x], 'parts': crossed, 'composed': bool(composed),
            'definition': definitions.get(pieces[0] if len(pieces) == 1 else bare)}


def usable(estimate):
    """Terms a paper row could stand for: estimated, and not one of a long set of dummies."""
    out = []
    levels = {}
    for name in estimate['order']:
        family = re.sub(r'\d+[a-z]*\.', '#.', name)
        levels[family] = levels.get(family, 0) + ('.' in name and family != name)
    for name in estimate['order']:
        family = re.sub(r'\d+[a-z]*\.', '#.', name)
        if re.search(r'(?:^|[#:.])\d*[bo]n?\.|(?:^|:)o\.', name) and estimate['terms'][name]['b'] in (0, None):
            continue
        if levels[family] > 12:
            continue
        out.append(name)
    return out


def name_words(*texts):
    return re.findall(r'[a-z]+|\d+', re.sub(r'([a-z])([A-Z])', r'\1 \2', ' '.join(str(t or '') for t in texts)).lower())


def order_contradicted(columns, estimates):
    """Whether names pair a table's paper columns with its stored estimates in clearly another order than position does.

    Both arguments are lists of word lists. Words that every member shares are ignored, because they separate nothing."""
    def distinct(lists):
        seen = Counter(w for words_ in lists for w in set(words_))
        return [{w for w in words_ if seen[w] < len(lists)} for words_ in lists]

    def same(word, others):
        return max(1 if word == o else .8 if min(len(word), len(o)) > 2 and (word.startswith(o) or o.startswith(word)) else 0 for o in others)

    def likeness(a, b):
        return (sum(same(w, b) for w in a) / len(a) + sum(same(w, a) for w in b) / len(b)) / 2 if a and b else 0

    if len(columns) != len(estimates) or len(columns) < 2:
        return False
    stored = distinct(estimates)
    if all(w <= {str(i)} for i, w in enumerate(stored, 1)):            # m1, m2, ... only repeat the position
        return False
    grid = np.array([[likeness(a, b) for b in stored] for a in distinct(columns)])
    best = grid[linear_sum_assignment(-grid)].sum()
    return bool(best - np.trace(grid) > .25)


def choose_estimate(fit, position, sharing, captured, titles, label, contradicted=False):
    """Which stored estimate a paper column stands for, decided from titles and order only."""
    names = [f['name'] for f in captured]
    if len(names) == 1:
        return names[0], 'only estimate in the table'
    if fit.get('estimate') in names:
        return fit['estimate'], 'named in the submission'
    marks = [closeness(label, t) for t in titles] if len(titles) == len(names) else []
    if marks and sorted(marks)[-1] >= .9 and sorted(marks)[-1] - sorted(marks)[-2] > .1:
        return names[marks.index(max(marks))], 'column title'
    if sharing == len(names) and contradicted:
        return None, 'names contradict the column order; needs a choice'
    if sharing == len(names):
        return names[position], 'column order'
    main = [n for n, t in zip(names, titles) if re.search(r'(?i)baseline|main|primary|preferred', t)]
    if sharing == 1 and len(main) == 1:
        return main[0], 'titled as the baseline'
    if sharing == 1:
        return names[0], 'first of several alternatives'
    return None, 'several columns; needs a choice'


def outcome_equation(terms, outcome, where):
    """The equation a column reports: the one named like its outcome, else the first. None with a single equation."""
    sizes = {}
    for t in terms:
        if ':' in t and not CONSTANT.search(t):
            sizes.setdefault(t.split(':')[0], []).append(t)
    sizes = {k: v for k, v in sizes.items() if k != '/' and len(v) > 1}
    if len(sizes) < 2:
        return None
    marks = sorted(((max(closeness(outcome or '', k), closeness(where or '', k)), -i, k) for i, k in enumerate(sizes)), reverse=True)
    return marks[0][2] if marks[0][0] >= .85 and marks[0][0] - marks[1][0] > .1 else next(iter(sizes))


def link_rows(rows, terms, absorbed, by_definition=True):
    """Mutual best matches by name or label, then single gaps between linked neighbours."""
    links = {}
    grid = [[score(r['texts'], t) for t in terms] for r in rows]
    for i, r in enumerate(rows):
        if r['kind'] == 'intercept':
            constant = [t['term'] for t in terms if CONSTANT.search(t['term'])]
            if len(constant) > 1:                                  # not a variance or cutoff that has a constant only
                constant = [c for c in constant if any(t['term'].split(':')[0] == c.split(':')[0] and not CONSTANT.search(t['term']) for t in terms)]
            if len(constant) == 1 and not absorbed:
                links[i] = (constant[0], 'name')
            continue
        if not terms or r['derived']:
            continue
        j = max(range(len(terms)), key=grid[i].__getitem__)
        value = grid[i][j]
        rival_term = max((grid[i][k] for k in range(len(terms)) if k != j), default=0)
        rival_row = max((grid[k][j] for k in range(len(rows)) if k != i and rows[k]['kind'] != 'intercept' and not rows[k]['derived']), default=0)
        if value >= ACCEPT and value - rival_term >= MARGIN * (value < 1 or rival_term == 1) and value - rival_row >= MARGIN * (value < 1 or rival_row == 1):
            if value == 1 and (rival_term == 1 or rival_row == 1):
                continue
            named = any(compact(x) == compact(re.sub(r'^.*?[:.]', '', terms[j]['term'])) for x in r['texts'])
            links[i] = (terms[j]['term'], 'name' if named else 'label')
    if by_definition:
        rest = [i for i, r in enumerate(rows) if i not in links and r['kind'] != 'intercept' and not r['derived']]
        used = {t for t, _ in links.values()}
        free = [k for k, t in enumerate(terms) if t['term'] not in used and not CONSTANT.search(t['term']) and '#' not in t['term'] and '.' not in t['term']]
        match = {(i, k): described(rows[i], terms[k]) for i in rest for k in free if len(rows[i]['texts']) and not CROSS.search(rows[i]['label'])}
        for (i, k), value in match.items():
            rivals = [v for (a, b), v in match.items() if (a == i) != (b == k)]
            if value >= .72 and value - max(rivals, default=0) >= .15:
                links[i] = (terms[k]['term'], 'definition')
    order = {t['term']: k for k, t in enumerate(terms)}
    taken = {t for t, _ in links.values()}
    if len(taken) < len(links):                                    # never one term for two rows
        seen = [t for t, _ in links.values()]
        links = {i: x for i, x in links.items() if seen.count(x[0]) == 1}
        taken = {t for t, _ in links.values()}
    open_rows = [i for i, r in enumerate(rows) if i not in links and r['kind'] != 'intercept' and not r['derived']]
    open_terms = [k for k, t in enumerate(terms) if t['term'] not in taken and not CONSTANT.search(t['term'])]
    if len(open_rows) == len(open_terms):
        for i in open_rows:
            before = next((order[links[k][0]] for k in range(i - 1, -1, -1) if k in links and rows[k]['kind'] != 'intercept'), -1)
            after = next((order[links[k][0]] for k in range(i + 1, len(rows)) if k in links and rows[k]['kind'] != 'intercept'), len(terms))
            gap = [k for k in open_terms if before < k < after]
            near = [k for k in open_rows if all(x not in range(min(i, k), max(i, k)) for x in links)]
            if len(gap) == 1 and len(near) == 1 and len(links) >= 2 and grid[i][gap[0]] >= .25:
                links[i] = (terms[gap[0]]['term'], 'order')
    return links


def prepare(paper_id, root=ROOT, estimates=None):
    """Everything known about each fit, with script links filled in. `estimates` holds drafted choices by fit key."""
    root = Path(root)
    record_path = root / 'output/models/records' / f'{paper_id}.json'
    record = json.loads(record_path.read_bytes())
    folder, fits, cells = execution.fits_of(paper_id, root)
    sets = {(m['model_id'], s['result_set_id']): (m, s) for m in record['models'] for s in m['result_sets']}
    live = [f for f in fits if (f.get('cell_id') or f.get('stored')) and not f.get('blocked_reason')]
    keys, out = {}, []
    pairs, names = [(f['model_id'], f['result_set_id']) for f in live], [f['result_set_id'] for f in live]
    for fit, pair in zip(live, pairs):                             # the shortest name that is unique in the paper
        keys[id(fit)] = (str(pair[1]) if names.count(pair[1]) == 1 else '/'.join(map(str, pair)) if pairs.count(pair) == 1
                         else '/'.join(map(str, (*pair, fit['table_basename']))))
    for fit in live:
        model, result_set = sets.get((fit['model_id'], fit['result_set_id']), (None, None))
        base = {k: fit[k] for k in ('model_id', 'result_set_id', 'cell_id')} | {'table': fit['table_basename'], 'key': keys[id(fit)]}
        if model is None:
            out.append(base | {'problem': 'fit is not in the current model record', 'rows': [], 'terms': []})
            continue
        code = cells.get(fit['cell_id'], '')
        found = execution.captured(paper_id, fit, root)
        labels, definitions = execution.quoted_labels(code)
        stored = execution.data_labels(execution.data_files(code, folder))
        call = next((x for x in execution.statements(code) if fit['table_basename'] + '.csv' in x), '')
        titles = re.findall(r'"([^"]*)"', (re.search(r'(?i)mtitles?\(([^)]*(?:"[^"]*"[^)]*)*)\)', call) or ['', ''])[1])
        titles = titles or [f.get('title', '') for f in found]
        table_mates = [f for f in live if f['table_basename'] == fit['table_basename']]
        where = ' '.join([result_set['label'], *(c for x in result_set['locations'] for c in x['columns'])])
        described = [sets.get((f['model_id'], f['result_set_id'])) for f in table_mates]
        contradicted = len(titles) == len(found) == len(table_mates) and all(described) and order_contradicted(
            [name_words(f['model_id'], f['result_set_id'], s['label'], *(c for x in s['locations'] for c in x['columns']), m['dependent_variable']['name'])
             for f, (m, s) in zip(table_mates, described)],
            [name_words(f['name'], t, f['macros'].get('cmdline', '').split(',')[0]) for f, t in zip(found, titles)])
        name, basis = choose_estimate(fit, table_mates.index(fit), len(table_mates), found, titles, where, contradicted) if found else (None, 'nothing captured')
        drafted = (estimates or {}).get(keys[id(fit)])
        if drafted and drafted in [f['name'] for f in found]:
            name, basis = drafted, 'drafted'
        chosen = next((f for f in found if f['name'] == name), None)
        rows = []
        for row in rows_of(model, result_set):
            if row['role'] == 'auxiliary' or 'estimate' not in row['cells']:
                continue
            variable = next((v for v in model['independent_variables'] if v['name'] == row['name']), {})
            texts = [row['result']['label']] + ([row['name']] if row['name'] and len(row['result']['variable_ids']) == 1 else [])
            rows.append({'parameter_id': row['id'], 'label': row['result']['label'], 'variable': row['name'],
                         'definition': (variable.get('definition') or '')[:300], 'research_interest': row['focal'],
                         'kind': 'intercept' if row['role'] == 'intercept' else row['result']['target_kind'],
                         'estimate_kind': row['result']['estimate_kind'], 'texts': texts,
                         'derived': bool(TOTALS.search(TIMES.sub('', row['result']['label']))) and not any(CROSS.search(t) for t in texts)
                         or row['result']['target_kind'] not in ('predictor', 'intercept')})
        kept = usable(chosen) if chosen else []
        grouped = any(t.startswith('mu_1:') for t in kept) or chosen is not None and chosen['macros'].get('subcmd') == 'tabstat' and bool(kept) and all(
            chosen['terms'][t]['se'] is None and ':' in t for t in kept)
        equation = None if grouped else outcome_equation(kept, model['dependent_variable']['name'], where)
        if equation:                                               # not the selection or treatment equation
            kept = [t for t in kept if t.split(':')[0] == equation]
        regressors = {re.sub(r'^(?:.*:)?(?:_b_)?', '', t) for t in kept if '#' not in t}
        terms = [describe(t, labels, definitions, stored, None, regressors) for t in kept]
        printed = {r['variable'] for r in rows if r['estimate_kind'] == 'coefficient' and r['kind'] == 'predictor'}
        for row in rows:                                           # a marginal effect printed next to its coefficient
            if row['kind'] == 'predictor' and row['estimate_kind'] != 'coefficient' and row['variable'] in printed:
                row['derived'], row['other_kind'] = True, True
        dropped = [describe(re.sub(r'(^|[:#])(?:o\.|(\d+)o\.)', lambda m: m[1] + (f'{m[2]}.' if m[2] else ''), t), labels, definitions, stored, None, regressors)
                   for t in (chosen['order'] if chosen else []) if re.search(r'(?:^|[:#])\d*o\.', t) and chosen['terms'][t]['b'] in (0, None)]
        absorbed = bool(chosen) and bool(re.search(r'(?i)\b(?:absorb|a)\(', chosen['macros'].get('cmdline', ''))) and 'noabsorb' not in chosen['macros'].get('cmdline', '')
        # Group means and their difference share names, and a name does not say which column is which group.
        links = {} if grouped else link_rows(rows, terms, absorbed)
        first = set(links)
        learned = {}                                               # a linked main effect names its variable in interactions
        for i, (term, _) in links.items():
            piece = re.sub(r'^(?:\d+[a-z]*|[a-z]+)\.', '', re.sub(r'^.*?:', '', term))
            if '#' not in piece and rows[i]['kind'] != 'intercept':
                learned.setdefault(piece, []).extend(x for x in rows[i]['texts'] if not CROSS.search(x))
        if learned and len(links) < len(rows):
            again = [describe(t['term'], labels, definitions, stored, learned, regressors) for t in terms]
            links = {**link_rows(rows, again, absorbed), **links}
            kept = [t for t, _ in links.values()]
            links = {i: x for i, x in links.items() if kept.count(x[0]) == 1 or i in first}
        for i, row in enumerate(rows):
            row['link'], row['method'] = links.get(i, (None, None))
            if row['kind'] == 'intercept' and row['link'] is None and absorbed:
                row['method'] = 'absorbed'
        open_rows = [r for r in rows if r['link'] is None and r['kind'] != 'intercept' and not r['derived']]
        for i, (term, _) in link_rows(open_rows, dropped, False, by_definition=False).items():
            open_rows[i]['method'], open_rows[i]['dropped'] = 'omitted', term
        linked = {r['variable'] for r in rows if r['link'] and r['kind'] != 'intercept'}
        for row in rows:                                           # the same variable compared across columns or groups
            if row['link'] and row['kind'] != 'intercept' and row['estimate_kind'] != 'coefficient':
                row['suggested'], row['link'], row['method'] = row['link'], None, None    # is the stored estimate this quantity?
            if row.get('other_kind') and row['link'] is None:
                row['method'] = 'other_kind'
            if row['link'] is None and row['kind'] not in ('predictor', 'intercept') and row['variable'] in linked and ACROSS.search(
                    row['label'] + ' ' + row['parameter_id']):
                row['method'] = 'difference'
        wanted = {t['parameter_id']: t['reason'] for t in record.get('verification', {}).get('research_tests', [])
                  if (t['model_id'], t['result_set_id']) == (fit['model_id'], fit['result_set_id'])}
        tests = [{'parameter_id': r['id'], 'label': r['result']['label'], 'reason': wanted[r['id']]} for r in rows_of(model, result_set) if r['id'] in wanted]
        out.append(base | {'tests': tests, 'scalars': sorted(chosen['scalars']) if chosen else [], 'estimate': name, 'estimate_basis': basis, 'estimates': [f['name'] for f in found], 'titles': titles,
                           'equation': equation, 'column': where, 'outcome': model['dependent_variable']['name'],
                           'command': chosen['macros'].get('cmdline') or chosen['macros'].get('cmd') if chosen else None,
                           'commands': {f['name']: f['macros'].get('cmdline', '')[:300] for f in found} if len(found) > 1 else {},
                           'rows': rows, 'terms': terms})
    return {'paper_id': paper_id, 'record': record_path, 'notebook': folder / ('report.json' if (folder / 'report.json').is_file() else 'stata.ipynb'), 'fits': out, 'cells': cells}


def unsettled(fit):
    return [r for r in fit['rows'] if r['link'] is None and r['method'] not in ('absorbed', 'omitted', 'difference', 'other_kind')]


def text(work):
    """The part of a worksheet that needs drafting, as plain text without any results."""
    lines = [f"# {work['paper_id']}"]
    for fit in work['fits']:
        left = unsettled(fit)
        tests = fit.get('tests', [])
        if not left and not tests and fit.get('estimate'):
            continue
        lines += ['', f"## {fit['key']} | cell {fit['cell_id']} | column: {fit.get('column', '')[:150]}",
                  f"outcome: {fit.get('outcome')}", f"estimate: {fit.get('estimate')} ({fit.get('estimate_basis')}) of {fit.get('estimates')} titles {fit.get('titles')}",
                  f"command: {(fit.get('command') or '')[:700]}"] + ([f"equation: {fit['equation']}"] if fit.get('equation') else [])
        lines += [f'  {k}: {v}' for k, v in fit.get('commands', {}).items()]
        used = {r['link'] for r in fit['rows'] if r['link']}
        lines.append('linked: ' + '; '.join(f"{r['label']} -> {r['link']}" for r in fit['rows'] if r['link']))
        lines.append('free terms:')
        lines += [f"  {t['term']} | {' / '.join(x for x in t['names'][1:] if x != t['term'])[:120]}" + (f" | = {t['definition']}" if t['definition'] else '')
                  for t in fit['terms'] if t['term'] not in used]
        lines.append('rows to link:')
        lines += [f"  {r['parameter_id']}{' *' if r['research_interest'] else ''} | {r['label']} | {r['variable'] or ''} | {r['estimate_kind']} | {r['definition'][:220]}"
                  + (f" | suggested: {r['suggested']}" if r.get('suggested') else '') for r in left]
        if tests:
            lines += ['tests to link:'] + [f"  {t['parameter_id']} * | {t['label']} | {t['reason']}" for t in tests]
            lines.append('stored scalars: ' + ', '.join(fit['scalars']))
    return '\n'.join(lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('paper_id')
    parser.add_argument('--root', type=Path, default=ROOT)
    args = parser.parse_args()
    print(text(prepare(args.paper_id, args.root)))


if __name__ == '__main__':
    main()
