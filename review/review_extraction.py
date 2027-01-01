"""Check recorded model results against the parsed paper they were read from. Makes no model calls.

A reading is treated as one stream of labels and numbers, so the same matching works for ordinary
rows, one value per line, and coefficient/statistic pairs printed side by side.
"""
from bisect import bisect_right
from collections import Counter, defaultdict
from difflib import SequenceMatcher
from functools import lru_cache
import hashlib
import json
from pathlib import Path
import re
import unicodedata

FIELDS = ('estimate', 'statistic', 'standard_error', 'p_value')
VERIFIED, UNCLEAR, MISMATCH = 'verified', 'on page, position unclear', 'mismatch'
SIGN, UNREADABLE, MISSING = 'sign conflict', 'source unreadable', 'not found'
INCLUDED, OMITTED_FOUND, OMITTED = 'included', 'recorded as omitted but found', 'omission confirmed'
CONFIRMED = 'confirmed in the PDF'
NO_READING = 'reading missing'
OPEN = {UNCLEAR, MISMATCH, SIGN, UNREADABLE, MISSING, OMITTED_FOUND, 'conflict'}

DASHES = '\u2212\u2013\u2014\u2010\u2011\u2012\u00ad\ufe63\uff0d'
# Glyphs that some PDF fonts leave in place of a minus sign. Each paper has to earn the reading.
ODD = '\ufffd\x00\x01\x02\x03\x04\x05\x06\x07?#~)'
GREEK = dict(zip('αβγδεζηθικλμνξπρστυφχψω', ('alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu '
                                              'xi pi rho sigma tau upsilon phi chi psi omega').split()))
NUMBER = re.compile(r'(?<![\w.])(?:\d{1,3}(?:,\d{3})+(?:\.\d+)?|\d+\.\d+|\.\d+|\d+)(?:[eE][-+]?\d+)?(?!\d|\.\d|[A-Z]\d)')
STARS = re.compile(r'\s?([*\u2217\u2020\u2021\u2022]+)')


def sha(path):
    with Path(path).open('rb') as source:
        return hashlib.file_digest(source, 'sha256').hexdigest()


def clean(text):
    """Undo damage that is unambiguous in any paper. Odd minus glyphs are left for `minus_glyphs`."""
    text = re.sub(r'</?(?:u|mark|b|i|em|strong|sub|br|sup)\s*/?>', '', text)
    text = text.replace('\u2044', '/').replace('~~', '').replace('|', ' ')
    text = re.sub(r'_([-.,*()\u2212\u2013]+)_', r'\1', text)         # 0 _._ 051 _***_
    text = unicodedata.normalize('NFKC', text)
    text = re.sub('[' + DASHES + ']', '-', text)
    text = text.replace('\u2217', '*').replace('\u2219', '.').replace('\u00b7', '.')
    text = re.sub(r'(?<![\w*])\*\*(?=[-\d.(])', '', text)           # bold opening
    text = re.sub(r'\b([Rr])[ \t]?-?[ \t]?2(?![\d.])', r'\1sq', text)  # R 2 is a label, not a number
    text = re.sub(r'(?<![\d:.])(\d):(?=\d{3}(?!\d))', r'\1.', text)   # 0:001
    text = re.sub(r'(?<=\d)[ \t]\.[ \t](?=\d)', '.', text)        # 0 . 40
    text = re.sub(r'(?<![\d.])0[ \t]?\.[ \t]?(?=\d)', '0.', text)  # 0. 40 and 0 .40
    text = re.sub(r'(?<![\w.])[Oo]\.(?=\d{2})', '0.', text)        # O.40
    text = re.sub(r'(?<=\d),[ \t](?=\d{3}(?!\d))', ',', text)      # 48, 369
    text = re.sub(r'(?<=\d)[ \t]?E[ \t]?-[ \t]?(?=\d{2}(?!\d))', 'E-', text)  # 2.50E - 05
    return text


@lru_cache(maxsize=200_000)
def compact(text):
    text = unicodedata.normalize('NFKC', text).lower().replace('\u2206', 'δ')
    text = ''.join(GREEK.get(c, c) for c in unicodedata.normalize('NFD', text))
    text = re.sub(r'[×∗*]| x |#', 'x', text)
    return re.sub(r'[^a-z0-9%]+', '', text)


@lru_cache(maxsize=400_000)
def similar(a, b):
    if not a or not b:
        return 0.0
    if a == b:
        return 1.0
    short, long = sorted((a, b), key=len)
    if len(short) >= 4 and (long.startswith(short) or long.endswith(short)):
        return max(.85, len(short) / len(long))
    return SequenceMatcher(None, a, b, autojunk=False).ratio()


def digits(text):
    """Printed digits only: sign, stars, brackets and leading zeros do not decide a match."""
    found = NUMBER.search(clean(str(text)).replace('(', ' ').replace('[', ' ').replace('-', ' '))
    return canonical(found.group()) if found else None


def canonical(number):
    number = number.replace(',', '').lower()
    if 'e' in number:
        return repr(float(number))
    whole, _, part = number.partition('.')
    return (whole.lstrip('0') or '0') + ('.' + part if part else '')


class Reading:
    """Numbers of the assigned pages in reading order, with the label that introduces each one."""

    def __init__(self, pages, glyphs='', two=False):
        self.tokens, self.lines, self.labels = [], [], []
        label, group, fresh = [], -1, True
        for page in pages:
            text = clean(page['text'])
            for glyph in glyphs:
                text = re.sub(r'(?<![\d(])\)(?=[\d.])' if glyph == ')' else re.escape(glyph) + r'(?![\d.,]*' + re.escape(glyph) + ')', '-', text)
            for number, line in enumerate(text.split('\n')):
                self.lines.append((page['page'], number, line))
                last, count = 0, 0
                for match in NUMBER.finditer(line):
                    before = line[last:match.start()]
                    words = re.sub(r'[-+()\[\]{}<>=*\s.,;:/$%\u2020\u2021\u2022' + re.escape(ODD) + ']', '', before)
                    if not count and fresh and not words and re.search(r'[A-Za-z]{2}', label[-1] if label else ''):
                        group, fresh = group + 1, False            # the label had a line of its own
                        self.labels.append((group, tuple(label[-3:]), page['page'], number))
                    elif words and not re.fullmatch(r'(?i)p|t|z|yes|no|na|n/a', words):
                        # Text between two numbers starts a new row only when it opens the line or is a word.
                        if count == 0 or len(words) > 2:
                            label = (label[-2:] if fresh and count == 0 else []) + [before]
                            group += 1
                            fresh = False
                            self.labels.append((group, tuple(label), page['page'], number))
                    lead = before.rstrip(' ([{$')
                    glued = before.endswith(('-', '(-', '[-', '-$', '-(', '{-'))
                    sign = '-' if glued else '~' if lead.endswith('-') else ''
                    if sign == '-' and re.search(r'\d-$', before if words else line[:match.start()]):
                        sign = ''                                  # 1979-98
                    odd = next((c for c in reversed(before[-3:]) if c in ODD), '') if not sign else ''
                    if odd and line[match.end():match.end() + 1] == odd:
                        odd = ''                                   # the glyph stands for both brackets
                    if odd == ')' and (not before.endswith(')') or '(' in before):
                        odd = ''
                    star = STARS.match(line, match.end())
                    closed = line[match.end():match.end() + 6]
                    self.tokens.append({
                        'text': match.group(), 'key': canonical(match.group()), 'sign': sign, 'odd': odd,
                        'paren': bool(re.search(r'[(\[{][-\s$]*$', before)) or bool(re.match(r'\**\s?[)\]}]', closed)),
                        'stars': star.group(1) if star else '', 'group': group, 'page': page['page'],
                        'line': number, 'index': count, 'percent': closed.lstrip().startswith('%')})
                    last, count = match.end(), count + 1
                rest = line[last:]
                if not count and re.search(r'[^\W\d_]', rest):
                    label = (label[-2:] if fresh else []) + [rest]
                    fresh = True
                elif count:
                    fresh = False
        self.at = defaultdict(list)
        for i, token in enumerate(self.tokens):
            token['i'] = i
            self.at[token['key']].append(i)
            if two and re.match(r'2\d*\.\d', token['text']):       # this paper's font prints -0.32 as 20.32
                token['alternate'] = canonical(token['text'][1:])
                self.at[token['alternate']].append(i)
        self.members = defaultdict(list)
        for i, token in enumerate(self.tokens):
            token['slot'] = len(self.members[token['group']])
            self.members[token['group']].append(i)
        self.names = {g: self._names(parts) for g, parts, _, _ in self.labels}

    @staticmethod
    def _names(parts):
        parts = [p for p in parts if compact(p)]
        joined = [''.join(parts[-n:]) for n in (1, 2, 3) if len(parts) >= n]
        return tuple({compact(p) for p in joined} - {''})

    def first_on_line(self, i):
        while i and self.tokens[i - 1]['line'] == self.tokens[i]['line'] and self.tokens[i - 1]['page'] == self.tokens[i]['page']:
            i -= 1
        return self.tokens[i]['text']

    def label_score(self, group, wanted):
        return max((similar(w, n) for w in wanted for n in self.names.get(group, ())), default=0.0)


def wanted_labels(label, name=None):
    out = []
    for text in (label, name):
        if text:
            out += [compact(text), compact(re.sub(r'[_{(\[].*$', '', text)),
                    compact(re.sub(r'\([^)]*\)', '', text)), compact(re.sub(r'^.*?[:=]', '', text))]
    return tuple(dict.fromkeys(x for x in out if len(x) > 1 or x == compact(label)))


def cells(reported):
    out = {}
    for field in FIELDS:
        cell = reported.get(field)
        if cell is not None:
            cell = cell.get('cell', cell)
            if cell.get('text') is not None and digits(cell['text']) is not None:
                out[field] = cell
    return out


def negative(cell):
    value = cell.get('value')
    return (value is not None and value < 0) or bool(re.match(r'[\s(\[]*-\s?[\d.]', clean(str(cell.get('text') or ''))))


def rows_of(model, result_set):
    """Every printed row of one column, in printed order, with the variable that owns it."""
    owned = {}
    for role, results, name in [(v['is_research_interest'], v['results'], v['name']) for v in model['independent_variables']] + [
            ('intercept', model.get('intercept_results') or [], 'Intercept'),
            ('auxiliary', model.get('auxiliary_results') or [], None)]:
        for result in results:
            if result['result_set_id'] == result_set['result_set_id']:
                owned.setdefault(result['parameter_id'], (result, role, name))
    order = {p: i for i, p in enumerate(result_set.get('parameter_order') or [])}
    out = []
    for pid, (result, role, name) in sorted(owned.items(), key=lambda x: order.get(x[0], 10**6)):
        found = cells(result['reported'])
        out.append({'id': pid, 'result': result, 'role': role, 'name': name, 'cells': found,
                    'want': wanted_labels(result['label'], name), 'focal': role is True})
    return out


def candidates(reading, row, column=None, offset=None, years=()):
    """Places where the printed estimate occurs, scored by label, paired inference and column."""
    found, cell = [], row['cells'].get('estimate')
    others = [digits(c['text']) for f, c in row['cells'].items() if f != 'estimate']
    bracketed = [bool(re.search(r'[(\[]', str(c['text']))) for f, c in row['cells'].items() if f != 'estimate']
    if cell is None:
        return found
    for i in reading.at.get(digits(cell['text']), []):
        token = reading.tokens[i]
        label = reading.label_score(token['group'], row['want'])
        paired = []
        for n, other in enumerate(others):
            near = [j for j in reading.at.get(other, []) if i < j <= i + 60]
            near = [j for j in near if reading.tokens[j]['paren']] or near if bracketed[n] else near
            usual = i + offset if offset and not n else None
            paired.append(usual if usual in near else next((j for j in near if j <= i + 30), near[0] if near else None))
        score = 1 + 2 * max(0, label - .5) + (1.2 if paired and all(p is not None for p in paired) else 0)
        score -= .8 if others and not any(p is not None for p in paired) else 0
        if token['paren'] and '(' not in str(cell['text']):
            score -= .6
        minus = bool(token['sign'] or token['odd']) or token.get('alternate') == digits(cell['text'])
        score += .2 if negative(cell) and minus else -.3 if negative(cell) or token['sign'] == '-' else 0
        if offset and paired and paired[0] == i + offset:
            score += .5
        if years and reading.first_on_line(i) in years:
            score += 1
        if column is not None and token['slot'] == column:
            score += .7
        found.append((i, score, label, paired))
    return found


def chain(options):
    """Best increasing path through the reading: rows are printed in the recorded order."""
    ends, best, back = [], [], {}
    for r, places in enumerate(options):
        new = []
        for i, score, *_ in places:
            k = bisect_right(ends, i - 1)
            previous = best[k - 1] if k else (0, None)
            new.append((previous[0] + score, (r, i), previous[1]))
        for total, node, parent in new:
            back[node] = parent
            k = bisect_right(ends, node[1])
            if (best[k - 1][0] if k else 0) < total:
                ends.insert(k, node[1])
                best.insert(k, (total, node))
                while k + 1 < len(best) and best[k + 1][0] <= total:
                    del best[k + 1], ends[k + 1]
    path, node = {}, best[-1][1] if best else None
    while node:
        path[node[0]] = node[1]
        node = back[node]
    return path


def consecutive(reading, rows, hints):
    """Rows printed as one run of adjacent numbers: a year or a sample per line, one parameter per column."""
    keys = [digits(r['cells']['estimate']['text']) for r in rows]
    if len(keys) < 3:
        return None
    runs = [i for i in reading.at.get(keys[0], []) if i + len(keys) <= len(reading.tokens)
            and all(k in (reading.tokens[i + n]['key'], reading.tokens[i + n].get('alternate')) for n, k in enumerate(keys))]
    if len(runs) > 1:
        runs = [i for i in runs if any(h in (reading.tokens[j]['key'] for j in range(max(0, i - 3), i)) for h in hints)
                or max((reading.label_score(reading.tokens[i]['group'], [compact(h)]) for h in hints), default=0) >= .85]
    return runs[0] if len(runs) == 1 else None


def place(reading, rows, hints=()):
    """Align one recorded column. Returns row index -> placement and the column's usual position."""
    path, column, offset = {}, None, None
    run = consecutive(reading, rows, hints)
    if run is not None:
        others = [[digits(c['text']) for f, c in r['cells'].items() if f != 'estimate'] for r in rows]
        near = [[[j for j in reading.at.get(o, []) if run + n < j <= run + n + 60] for o in found] for n, found in enumerate(others)]
        usual = [Counter(j - run - n for n, found in enumerate(near) if k < len(found) for j in found[k]).most_common(1)
                 for k in range(3)]
        placed = {n: {'i': run + n, 'label': 0, 'ordered': True, 'regular': True,
                      'pairs': [run + n + usual[k][0][0] if usual[k] and run + n + usual[k][0][0] in found else
                                found[0] if len(found) == 1 else None for k, found in enumerate(near[n])]}
                  for n in range(len(rows))}
        return placed, {'size': None, 'slot': None, 'support': len(rows), 'offset': None, 'offsets': Counter()}
    years = {h for h in hints if re.fullmatch(r'(?:19|20)\d\d', h)}
    for _ in range(3):
        options = [[c for c in candidates(reading, row, column, offset, years) if c[1] > .3] for row in rows]
        path = chain(options)
        # Equal numbers in one row leave the column open, so every place they fit counts.
        slots = Counter(s for i in path.values() for s in {
            reading.tokens[j]['slot'] for j in reading.members[reading.tokens[i]['group']]
            if reading.tokens[j]['key'] == reading.tokens[i]['key']})
        column = slots.most_common(1)[0][0] if slots else None
        gaps = Counter(c[3][0] - c[0] for r, i in path.items() for c in options[r] if c[0] == i and c[3] and c[3][0] is not None)
        offset = gaps.most_common(1)[0][0] if gaps else None
    placed, taken = {}, set(path.values())
    for r, options in enumerate(options):
        chosen = next((c for c in options if path.get(r) == c[0]), None)
        if chosen is None:                                         # printed out of the recorded order
            options = [c for c in options if c[0] not in taken]
            strong = [c for c in options if c[2] >= .85 and (not c[3] or None not in c[3])] or [
                c for c in options if c[3] and c[3][0] == c[0] + 1]
            chosen = strong[0] if len(strong) == 1 else None
        if chosen:
            placed[r] = {'i': chosen[0], 'label': chosen[2], 'pairs': chosen[3], 'ordered': path.get(r) == chosen[0],
                         'regular': bool(years) and reading.first_on_line(chosen[0]) in years}
    # Tables read column by column lose their labels but keep one constant distance between rows.
    steps = [(r1, r2, (placed[r2]['i'] - placed[r1]['i']) / (r2 - r1)) for r1, r2 in zip(sorted(placed), sorted(placed)[1:])
             if placed[r1]['ordered'] and placed[r2]['ordered']]
    usual = Counter(d for _, _, d in steps).most_common(1)
    if usual and usual[0][1] >= 3 and usual[0][1] >= .5 * len(steps):
        for r1, r2, d in steps:
            if d == usual[0][0]:
                placed[r1]['regular'] = placed[r2]['regular'] = True
    offsets = Counter(p['pairs'][0] - p['i'] for p in placed.values() if p['pairs'] and p['pairs'][0] is not None)
    inside = [reading.tokens[p['i']] for p in placed.values() if reading.tokens[p['i']]['slot'] == column]
    support = len(inside)
    sizes = Counter(len(reading.members[t['group']]) for t in inside).most_common(1)
    return placed, {'size': sizes[0][0] if sizes and sizes[0][1] >= 3 and support >= .8 * len(placed) else None, 'slot': column,
                    'support': support, 'offset': offsets.most_common(1)[0][0] if offsets else None, 'offsets': offsets}


OTHER_ROWS = re.compile(r'(?i)obs|sample|r\W{0,3}sq|adj|pseudo|within|chi|wald|stat|value|test|fixed|effect|cluster|mean|number|firms|total|table|panel|'
                        r'likelihood|column|model|year|dependent|diff|intercept|constant|^\W*[fn]\W*$|cut|dumm|control|lambda|rho|page|predict|sum|joint|vif|'
                        r'\broc\b|prob|[=<>]|percent|average|std|error|auc|sargan|hansen|ar\(|journal|continued')


def unrecorded(reading, rows, model, placed, column):
    """Complete coefficient rows inside the recorded block that no recorded row or variable accounts for."""
    if not column['size'] or column['slot'] is None or len(placed) < 3:
        return []
    names = {w for r in rows for w in r['want']} | {w for v in model['independent_variables'] for w in wanted_labels(v['name'])}
    values = {digits(c['text']) for r in rows for c in r['cells'].values()}
    groups = {reading.tokens[p['i']]['group'] for p in placed.values()}
    shape = Counter(len(reading.members[g]) for g in groups)
    out = []
    for g, parts, _, _ in reading.labels:
        if min(groups) < g < max(groups) and g not in groups and len(reading.members[g]) == column['size']:
            here = reading.tokens[reading.members[g][column['slot']]]
            text = ' '.join(parts)
            if shape[column['size']] >= .6 * len(groups) and here['key'] not in values and '.' in here['key'] and re.search(
                    r'[A-Za-z]{2}', parts[-1]) and not OTHER_ROWS.search(text) and reading.label_score(g, tuple(names)) < .75:
                out.append(g)
    return out


def minus_glyphs(pages, rows):
    """Learn from this paper's recorded signs which odd glyph, or a leading 2, stands for a minus sign."""
    reading, seen, two = Reading(pages), defaultdict(Counter), Counter()

    def labelled(key, row):
        return [i for i in reading.at.get(key, []) if reading.label_score(reading.tokens[i]['group'], row['want']) >= .7]
    for row in rows:
        for field in ('estimate', 'statistic'):
            cell = row['cells'].get(field)
            if not cell or not cell['value']:
                continue
            key = digits(cell['text'])
            hits = labelled(key, row) or (reading.at.get(key, []) if len(reading.at.get(key, [])) == 1 else [])
            for i in hits:
                token = reading.tokens[i]
                if token['odd'] and not token['sign']:
                    seen[token['odd']][negative(cell)] += 1
            if '.' in key and negative(cell):
                shifted = labelled('2' + key, row)
                two['shifted' if shifted and not labelled(key, row) else 'direct' if hits else 'absent'] += 1
    glyphs = ''.join(g for g, n in seen.items() if n[True] >= 1 and n[True] >= 3 * n[False])
    return glyphs, two['shifted'] >= 3 and two['shifted'] > 3 * two['direct']


def sign_status(token, cell, style):
    recorded = negative(cell)
    if token.get('alternate') == digits(cell['text']) or token['sign'] == '-':
        return VERIFIED if recorded else SIGN
    if token['sign'] == '~':                                       # a spaced dash can be a predicted sign
        return VERIFIED if recorded or not style['spaced'] else SIGN
    if not recorded:
        return VERIFIED
    return 'sign lost' if style['lost'] or token['odd'] else SIGN


def locate_by_label(reading, row, column, neighbours):
    """A row found by its label alone. Used only to show what the text prints where a value is missing."""
    lo, hi = neighbours
    near = {reading.tokens[i]['group'] + d for i in (lo, hi) if 0 <= i < len(reading.tokens) for d in (-2, -1, 0, 1, 2)}
    found = [(s, g) for g, _, _, _ in reading.labels
             if (s := reading.label_score(g, row['want'])) >= .9 and reading.members[g]
             and lo < reading.members[g][0] < hi and g in near]    # a row further away can belong to another panel
    if len(found) != 1 or column['slot'] is None or column['support'] < 3:
        return None
    members = reading.members[found[0][1]]
    here = members[column['slot']] if column['slot'] < len(members) else None
    return None if here is None or '.' in (digits(row['cells']['estimate']['text']) or '') and (
        '.' not in reading.tokens[here]['text']) else here


def finding(kind, status, *, recorded=None, token=None, text=None, cause=None, note=None):
    return {'check': kind, 'status': status, 'recorded': recorded, 'text': text if text is not None else token and (
        ('-' if token['sign'] else '') + token['text'] + token['stars']), 'page': token and token['page'],
        'line': token and token['line'] + 1, 'cause': cause, 'note': note}


STAR_KEY = str.maketrans({'\u2217': '*', '"': '*'})


def p_elsewhere(row, cell, token, legend, flats):
    """A recorded p-value that comes from the star legend or from the authors' discussion."""
    marker = (row['result']['reported']['significance_marker'] or '').translate(STAR_KEY)
    limits = [x['p_threshold'] for x in legend if x['marker'].translate(STAR_KEY) == marker] if marker else []
    if cell.get('relation') in ('lt', 'le') and cell['value'] in limits:
        printed = token['stars'].translate(STAR_KEY) if token else ''
        if printed == marker:
            return finding('p_value', VERIFIED, recorded=cell['text'], token=token, note='from the printed stars')
    key, places = digits(cell['text']), []
    for item in row['result']['evidence']:
        if 'quote' in item and flat(item['quote']) in flats.get(item['page'], ''):
            if key in {canonical(x) for x in NUMBER.findall(clean(item['quote']))}:
                return finding('p_value', VERIFIED, recorded=cell['text'], text=item['quote'][:160], note='from the cited passage')
    for page, text in flats.items():
        for match in re.finditer(r'(?i)p[\s-]*(?:values?)?\s*(?:of|[=<>\u2264])\s*(0?\.\d+)', clean(text)):
            if canonical(match.group(1)) == key:
                places.append((page, match.group()))
    if places:
        return finding('p_value', UNCLEAR, recorded=cell['text'], text=places[0][1], cause='p-value appears only in the discussion')
    return finding('p_value', MISSING, recorded=cell['text'], cause='p-value not printed beside the coefficient')


def grade_focal(reading, rows, r, placed, column, style, readable, legend=(), flats=None):
    row, out = rows[r], []
    spot = placed.get(r)
    printed = row['cells']
    if spot is None:
        before = max((p['i'] for k, p in placed.items() if k < r and p['ordered']), default=-1)
        after = min((p['i'] for k, p in placed.items() if k > r and p['ordered']), default=len(reading.tokens))
        there = locate_by_label(reading, row, column, (before, after)) if readable else None
        for field, cell in printed.items():
            recorded = cell['text']
            if field == 'estimate' and there is not None:
                out.append(finding(field, MISMATCH, recorded=recorded, token=reading.tokens[there],
                                   cause='different value in the labelled row'))
            elif not readable:
                out.append(finding(field, UNREADABLE, recorded=recorded, cause=style['unreadable']))
            else:
                hit = reading.at.get(digits(recorded))
                out.append(finding(field, UNCLEAR if hit else MISSING, recorded=recorded,
                                   token=reading.tokens[hit[0]] if hit else None,
                                   cause='value elsewhere on the page' if hit else 'value not in the text'))
        return out
    token = reading.tokens[spot['i']]
    supported = (spot['label'] >= .7 or spot['regular'] or (spot['pairs'] and None not in spot['pairs'])
                 or (spot['ordered'] and token['slot'] == column['slot'] and column['support'] >= 3))
    index, members = 0, reading.members[token['group']]
    owner = max(((reading.label_score(token['group'], o['want']), o['id'], o['result']['label']) for o in rows
                 if o['id'] != row['id']), default=(0, None, None))
    own = max((reading.label_score(g, row['want']) for g, _, _, _ in reading.labels if reading.members[g]), default=0)
    if owner[0] >= .9 and own >= .9 and min(owner[0], own) > spot['label'] + .04:
        alike = similar(compact(owner[2]), compact(row['result']['label'])) >= .85
        return [finding('estimate', UNCLEAR if alike else MISMATCH, recorded=printed['estimate']['text'], token=token,
                        cause='value sits in the row of another variable', note=owner[2])]
    if column['size'] and len(members) == column['size'] and token['slot'] != column['slot'] and spot['label'] >= .85:
        here = reading.tokens[members[column['slot']]]
        return [finding('estimate', UNCLEAR, recorded=printed['estimate']['text'], token=here,
                        cause='value may sit in a different column of the same row')]
    for field, cell in printed.items():
        recorded = cell['text']
        if field == 'estimate':
            here, status = token, sign_status(token, cell, style)
        else:
            j, index = spot['pairs'][index], index + 1
            if j is None and field == 'p_value' and len(printed) > 2 - ('estimate' not in printed):
                out.append(p_elsewhere(row, cell, token, legend, flats or {}))
                continue
            if j is None:
                expect = spot['i'] + column['offset'] if column['offset'] else None
                usual = column['offsets'].total() >= 3 and column['offsets'][column['offset']] >= .8 * column['offsets'].total()
                if usual and expect < len(reading.tokens) and reading.tokens[expect]['group'] == token['group'] and supported:
                    out.append(finding(field, MISMATCH, recorded=recorded, token=reading.tokens[expect],
                                       cause='different value beside the coefficient'))
                else:
                    out.append(finding(field, MISSING, recorded=recorded, cause='no matching value beside the coefficient'))
                continue
            here = reading.tokens[j]
            status = sign_status(here, cell, style) if field == 'statistic' else VERIFIED
        cause = None
        if status == 'sign lost' and field == 'statistic' and out and out[0]['check'] == 'estimate' and (
                out[0]['status'] == VERIFIED and negative(printed['estimate'])):
            status = VERIFIED if supported else status             # a t-statistic takes its coefficient's sign
        if status == 'sign lost':
            status, cause = UNCLEAR, 'minus sign lost in the text'
        elif status == SIGN:
            cause = 'text and record have different signs'
        elif not supported:
            status, cause = UNCLEAR, 'value found without a matching row label'
        out.append(finding(field, status, recorded=recorded, token=here, cause=cause))
    return out


def arithmetic(row, legend):
    """Internal consistency of one recorded row, allowing for the printed rounding."""
    R, out = row['result']['reported'], []
    def interval(cell, multiplier=1):
        key = digits(cell['text'])
        half = 0 if 'e' in key else .5 * 10 ** -len(key.partition('.')[2])
        return (abs(cell['value']) - half) / multiplier, (abs(cell['value']) + half) / multiplier
    b, se, stat = R['estimate'], R['standard_error'], R['statistic']
    ratio = row['result']['estimate_kind'] == 'coefficient' and stat and stat['kind'] in ('t', 'z')
    if b and stat and ratio and b['value'] and stat['cell']['value'] and b['value'] * stat['cell']['value'] < 0:
        out.append(finding('sign of b and t', 'conflict', recorded=f"{b['text']} / {stat['cell']['text']}",
                           cause='coefficient and statistic have opposite signs'))
    if b and se and ratio and digits(b['text']) and digits(se['text']) and digits(stat['cell']['text']):
        (b0, b1), (s0, s1) = (interval(b, row['result']['estimate_multiplier']),
                              interval(se, row['result']['standard_error_multiplier']))
        t0, t1 = interval(stat['cell'])
        if s1 > 0 and not (b0 / s1 <= t1 * 1.001 and (s0 <= 0 or b1 / s0 >= t0 * .999)):
            out.append(finding('b/SE against t', 'conflict', recorded=f"{b['text']} / {se['text']} vs {stat['cell']['text']}",
                               cause='coefficient, SE and t do not agree'))
    marker = R['significance_marker']
    if stat and ratio and marker and digits(stat['cell']['text']):
        marker = marker.replace('\u2217', '*')
        limit = min((x['p_threshold'] for x in legend if x['marker'].replace('\u2217', '*') == marker), default=None)
        if limit is not None:
            from scipy.stats import norm
            smallest = 2 * norm.sf(interval(stat['cell'])[1])      # normal gives the most lenient p
            if smallest > 2 * limit * 1.02:                        # even a one-sided test misses the star
                out.append(finding('stars against t', 'conflict', recorded=f"{stat['cell']['text']} {marker}",
                                   cause='stars claim more significance than the statistic supports'))
    return out


N_LABEL = re.compile(r'(?i)^\W*(?:n|obs\w*|no\.? of obs\w*|#? ?obs\w*|number of (?:obs\w*|firm|pooled)[\w\s-]*|sample size.*|(?:firm|total)[\w -]*obs\w*|observations.*|n \(.*|observation count|obs\. count)\W*\w{0,3}\W*$')
R2_LABEL = re.compile(r'(?i)r\s*-?\s*(?:\^?2|²|sq)')


def r2_kind(text):
    text = compact(text)
    return 'pseudo' if 'pseudo' in text or 'mcfadden' in text else 'within' if 'within' in text else (
        'adjusted' if 'adj' in text or 'rbar' in text else 'plain')


def flat(text):
    return re.sub(r'\s+', ' ', unicodedata.normalize('NFKC', text)).strip()


def quotes(items, pages):
    good, bad = [], []
    for item in items or []:
        if 'quote' in item:
            (good if flat(item['quote']) in pages.get(item['page'], '') else bad).append(item['quote'])
    return good, bad


STEMS = {'firm': r'firm|compan|gvkey|entit|client|issuer|bank', 'year': r'year|annual|time', 'industry': r'industr|sic|sector|naics',
         'country': r'countr|nation', 'quarter': r'quarter|qtr|time', 'state': r'state', 'month': r'month|time',
         'analyst': r'analyst', 'auditor': r'audit', 'manager': r'manager|ceo|executive|cfo', 'date': r'date|day|time'}
CLUSTER = re.compile(r'(?i)cluster\w*(?:[\w\s-]{0,40}?)\s(?:by|at|on|within)\s(?:the\s|both\s|each\s)?([\w\s/-]{3,60})')
EFFECT = re.compile(r'(?i)\b(firm|year|industry|time|country|quarter|month|state|analyst|auditor|date|bank)[\w\s,/-]{0,30}?'
                    r'(?:fixed[\s-]+effects?|dumm(?:y|ies)|indicators?|effects?)\b')


def named(term, text):
    term = str(term).lower()
    for key, stem in STEMS.items():
        if key in term and re.search(stem, text, re.I):
            return True
    words = [w for w in re.findall(r'[a-z]{3,}', term) if w not in ('fixed', 'effects', 'level', 'effect', 'and', 'the')]
    return any(w[:5] in text.lower() for w in words) if words else True


def model_level(model, pages, table_text):
    out, spec = [], model['specifications']
    every = ' '.join(pages.values())
    se, fe = spec['standard_errors'], spec['fixed_effects']
    good, bad = quotes(se['evidence'], pages)
    groups = sorted({str(x) for g in se['cluster_groups'] for x in g})
    said = [m.group(1) for m in CLUSTER.finditer(table_text)]
    if se['status'] == 'reported' and se['method'] == 'cluster_robust':
        source = ' '.join(good)
        absent = [g for g in groups if not named(g, source)]
        if good and not absent and 'cluster' in source.lower():
            out.append(finding('clustering', VERIFIED, recorded=', '.join(groups) or 'unspecified', text=good[0][:200]))
        elif any('cluster' in p.lower() and all(named(g, p) for g in groups) for p in
                 re.findall(r'(?i)[^.]{0,200}cluster[^.]{0,200}', every)):
            out.append(finding('clustering', VERIFIED, recorded=', '.join(groups),
                               note='found in the paper outside the cited quote'))
        else:
            out.append(finding('clustering', UNCLEAR if good else MISSING, recorded=', '.join(groups),
                               text=(good or bad or [''])[0][:200], cause='cluster group not named in the text'))
        extra = [s for s in said if groups and not any(named(g, s) for g in groups)]
        if extra and len(extra) == len(said):
            out.append(finding('clustering', 'conflict', recorded=', '.join(groups), text=extra[0][:200],
                               cause='table text names a different cluster'))
    elif se['status'] == 'reported':
        out.append(finding('standard errors', VERIFIED if good else UNCLEAR, recorded=se['method'],
                           text=(good or [''])[0][:200], cause=None if good else 'no literal quote'))
    elif said and se['status'] == 'not_reported':
        out.append(finding('clustering', 'conflict', recorded='not reported', text=said[0][:200],
                           cause='table text mentions clustering'))
    else:
        out.append(finding('standard errors', OMITTED, recorded=se['status']))
    good, bad = quotes(fe['evidence'], pages)
    groups = [g if isinstance(g, str) else g.get('name') or g.get('group') or json.dumps(g) for g in fe['groups']] if not (
        fe['groups'] and isinstance(fe['groups'][0], list)) else [' '.join(map(str, g)) for g in fe['groups']]
    near = sorted({m.group(1).lower() for m in EFFECT.finditer(table_text)})
    if fe['status'] == 'reported':
        source = ' '.join(good) + ' ' + table_text
        absent = [g for g in groups if not named(g, source)]
        effect = re.search(r'(?i)fixed|effect|dumm|indicator|intercept|\bF\.?E\b', source)
        out.append(finding('fixed effects', VERIFIED if effect and not absent else UNCLEAR, recorded='; '.join(groups),
                           text=(good or bad or [''])[0][:200],
                           cause=None if effect and not absent else 'effect not named in the text: ' + ', '.join(absent)))
    elif fe['status'] in ('not_reported', 'none') and re.search(
            r'(?i)fixed[\s-]effects?[\s:.]*(?:\w+\s){0,3}(?:yes|included)', table_text):
        out.append(finding('fixed effects', 'conflict', recorded=fe['status'], text=', '.join(near)[:200],
                           cause='table text reports fixed effects'))
    else:
        out.append(finding('fixed effects', OMITTED, recorded=fe['status']))
    dep = model['dependent_variable']
    want = wanted_labels(dep['name'])
    good, _ = quotes(dep['evidence'], pages)
    hit = good or any(w and len(w) > 2 and w in compact(every) for w in want)
    out.append(finding('dependent variable', VERIFIED if hit else UNCLEAR, recorded=dep['name'],
                       text=good[0][:200] if good else None, cause=None if hit else 'name not in the text'))
    if model['sample_size'] is not None:
        n = model['sample_size']
        forms = {f'{n:,}', str(n), f'{n:,}'.replace(',', ', '), f'{n:,}'.replace(',', ' ')}
        hit = any(re.search(r'(?<![\d,.])' + re.escape(x) + r'(?![\d]|,\d)', every) for x in forms)
        out.append(finding('sample size', VERIFIED if hit else MISSING, recorded=n, cause=None if hit else 'value not in the text'))
    return out


def grade_auxiliary(reading, row, spot, kind, readable, style):
    cell = row['cells']['estimate']
    key, label = digits(cell['text']), row['result']['label']
    pattern = N_LABEL if kind == 'N' else R2_LABEL
    if spot is not None:
        token = reading.tokens[spot['i']]
        parts = [n for n in reading.names.get(token['group'], ())]
        if kind == 'R2' and parts:
            raw = ' '.join(next((p for g, p, _, _ in reading.labels if g == token['group']), ()))
            if '/' not in label and R2_LABEL.search(raw) and {r2_kind(raw), r2_kind(label)} == {'adjusted', 'plain'}:
                return finding('R2', 'conflict', recorded=f"{label}: {cell['text']}", token=token, note=raw.strip()[:80],
                               cause='text prints a different type of R2')
        return finding(kind, VERIFIED, recorded=cell['text'], token=token)
    hits = reading.at.get(key, [])
    named_here = [i for i in hits if any(pattern.search(p) for g, ps, _, _ in reading.labels
                                         if g == reading.tokens[i]['group'] for p in ps)]
    if named_here:
        return finding(kind, VERIFIED, recorded=cell['text'], token=reading.tokens[named_here[0]])
    if hits:
        return finding(kind, UNCLEAR, recorded=cell['text'], token=reading.tokens[hits[0]], cause='value found without its label')
    return finding(kind, MISSING if readable else UNREADABLE, recorded=cell['text'],
                   cause='value not in the text' if readable else style['unreadable'])


def table_pages(result_set, model, limit=6):
    found = []
    for source in (result_set['locations'], model['locations']):
        for place_ in source:
            if place_['table'] or not found:
                found += range(place_['page_begin'], min(place_['page_end'], place_['page_begin'] + limit) + 1)
        if found:
            break
    return sorted(set(found))


def typed_statistics(record):
    """Fit statistics that the record classifies itself, by model, result set and row."""
    return {(s['model_id'], s['result_set_id'], s['parameter_id']): s for s in record.get('verification', {}).get('fit_statistics', [])}


def confirm(rows, checks, record):
    """Settle open items that were read from the PDF, as long as neither the PDF nor the record has changed since.

    A saved reading without a recorded number says that the column prints nothing for that `item`."""
    if not checks or checks['pdf_sha256'] != record['source_inputs']['pdf']['sha256']:
        return rows
    place_ = lambda x, item: (x['model_id'], x['result_set_id'], x['parameter_id'], x['check'], item, x['recorded'])
    known = {place_(x, x.get('item')) for x in checks['numbers']}
    settled = (VERIFIED, INCLUDED, OMITTED)
    named = lambda r: None if r['parameter_id'] else r.get('label') or (r.get('note') if r['check'] == 'unrecorded row' else None)
    return [r | {'status': CONFIRMED} if r['status'] not in settled and place_(r, named(r)) in known else r for r in rows]


def review(record, reading, place_on_page=None):
    """Return one finding per checked item of a model record.

    With `place_on_page` (see review_position.py), values from rows with empty cells are also checked on the PDF page."""
    pages = {p['page']: p for p in reading['pages']}
    flats = {n: flat(p['text']) for n, p in pages.items()}
    out, everything, columns, claims = [], [], defaultdict(list), defaultdict(list)
    typed = {k: s['kind'] for k, s in typed_statistics(record).items()}
    sets = [(m, s, rows_of(m, s)) for m in record['models'] if m['model_role'] == 'baseline' for s in m['result_sets']]
    for _, _, rows in sets:
        everything += rows
    valued_rows, known = {}, defaultdict(tuple)                                     # printed labels of a variable in any column
    for row in everything:
        if row['name'] and row['role'] not in ('auxiliary', 'intercept'):
            known[row['name']] = tuple(dict.fromkeys(known[row['name']] + (compact(row['result']['label']),)))
    used = sorted({n for m, s, _ in sets for n in table_pages(s, m)} & set(pages))
    glyphs, two = minus_glyphs([pages[n] for n in used], everything) if used else ('', False)
    cache = {}

    def load(numbers):
        key = tuple(n for n in numbers if n in pages)
        if key not in cache:
            stream = Reading([pages[n] for n in key], glyphs, two)
            tight = sum(t['sign'] == '-' for t in stream.tokens)
            cache[key] = stream, {'lost': False, 'unreadable': None, 'signs': tight}
        return cache[key]

    def emit(model, result_set, row, result):
        out.append({'paper_id': record['paper_id'], 'model_id': model['model_id'],
                    'result_set_id': result_set and result_set['result_set_id'], 'parameter_id': row and row['id'],
                    'label': row and row['result']['label'], 'role': 'model' if row is None or row['role'] == 'auxiliary' else
                    'research interest' if row['focal'] else 'other', **result})

    for model, result_set, rows in sets:
        numbers = table_pages(result_set, model)
        stream, style = load(numbers)
        valued = [r for r in rows if 'estimate' in r['cells']]
        said = ' '.join([result_set['label'], *(c for x in result_set['locations'] for c in x['columns'])])
        hints = [*re.findall(r'(?:19|20)\d\d', said), *(x.strip() for x in re.split(r'[:;,()]', said) if len(x.strip()) > 2)]
        placed, column = place(stream, valued, hints)
        moved = False
        if valued and len(placed) < .3 * len(valued):              # cited page may be wrong or the table may continue
            wide = sorted({n + d for n in numbers for d in (-1, 0, 1, 2)} & set(pages))
            stream2, style2 = load(wide)
            placed2, column2 = place(stream2, valued, hints)
            if len(placed2) >= max(3, .6 * len(valued)) or (len(valued) < 3 and len(placed2) == len(valued)):
                stream, style, placed, column, moved = stream2, style2, placed2, column2, True
        share = len(placed) / len(valued) if valued else 1
        labels = sum(any(stream.label_score(g, r['want']) >= .9 for g, _, _, _ in stream.labels) for r in valued)
        readable = share >= .3 or (labels >= .5 * len(valued) and labels >= 2)
        negatives = [stream.tokens[p['i']] for r, p in placed.items() if negative(valued[r]['cells']['estimate'])]
        spaced = sum(t['sign'] == '~' for t in negatives)
        style = dict(style, spaced=spaced >= 2 and spaced > .8 * len(negatives), lost=bool(negatives) and not any(t['sign'] or t['odd'] for t in negatives) and
                     (len(negatives) >= 2 or not style['signs']),
                     unreadable='no table text on the cited page' if len(stream.tokens) < 3 * len(valued) else
                     'table text is damaged or rotated')
        for r, row in enumerate(valued):
            if row['focal']:
                for result in grade_focal(stream, valued, r, placed, column, style, readable,
                                          result_set['significance_legend'], flats):
                    if moved and result['status'] == VERIFIED:
                        result['note'] = 'found on a page next to the cited one'
                    emit(model, result_set, row, result)
                for result in arithmetic(row, result_set['significance_legend']):
                    emit(model, result_set, row, result)
                if place_on_page and r in placed and (seen := place_on_page(stream, placed, r)):
                    text = row['cells']['estimate']['text']
                    status = {True: VERIFIED, False: 'conflict', None: UNCLEAR}[seen['answer']]
                    emit(model, result_set, row, finding('column on the page', status, recorded=text, token=seen['token'], cause={
                        'conflict': 'printed in another column of a row with empty cells',
                        UNCLEAR: 'row with empty cells; its column could not be measured'}.get(status)))
            elif row['role'] == 'auxiliary':
                label = row['result']['label']
                given = typed.get((model['model_id'], result_set['result_set_id'], row['id']))
                kind = {'n': 'N', 'other': None}.get(given, 'R2') if given else 'N' if N_LABEL.search(label) else 'R2' if R2_LABEL.search(label) else None
                if kind:
                    emit(model, result_set, row, grade_auxiliary(stream, row, placed.get(r), kind, readable, style))
            elif row['role'] != 'intercept':
                spot = placed.get(r)
                if spot is not None:
                    emit(model, result_set, row, finding('included', INCLUDED, token=stream.tokens[spot['i']]))
                elif any(stream.label_score(g, row['want']) >= .85 and stream.members[g] for g, _, _, _ in stream.labels):
                    emit(model, result_set, row, finding('included', INCLUDED, note='row label found; recorded value not matched'))
                else:
                    emit(model, result_set, row, finding('included', MISSING if readable else UNREADABLE,
                         recorded=row['cells']['estimate']['text'],
                         cause='no matching row in the table' if readable else style['unreadable']))
        have = {v for r in valued for v in r['result']['variable_ids']}
        for variable in model['independent_variables']:
            if variable['variable_id'] in have:
                continue
            want = known.get(variable['name'], ()) + wanted_labels(variable['name'])
            printed_row, filled = None, None
            if readable and placed and any(len(w) >= 3 for w in want):
                groups = [stream.tokens[p['i']]['group'] for p in placed.values()]
                near = [(stream.label_score(g, tuple(w for w in want if len(w) >= 3)), g) for g, _, _, _ in stream.labels
                        if min(groups) - 2 <= g <= max(groups) + 2 and stream.members[g] and g not in groups]
                near = [x for x in near if x[0] >= .93]
                if len({g for _, g in near}) == 1:
                    printed_row = near[0][1]
                    size = len(stream.members[printed_row])
                    filled = None if not column['size'] else size == column['size']
            row = {'id': None, 'result': {'label': variable['name']}, 'role': variable['is_research_interest'],
                   'focal': variable['is_research_interest'] is True}
            status = UNREADABLE if not readable else OMITTED_FOUND if filled else UNCLEAR if (
                printed_row is not None and filled is None) else OMITTED
            emit(model, result_set, row, finding('included', status,
                 token=stream.tokens[stream.members[printed_row][column['slot'] if filled else 0]] if printed_row is not None else None,
                 cause={OMITTED_FOUND: 'table prints a value for a variable recorded without a coefficient',
                        UNCLEAR: 'row is printed; unclear whether this column has a value',
                        UNREADABLE: style['unreadable']}.get(status)))
        for group in unrecorded(stream, rows, model, placed, column) if readable else ():
            token = stream.tokens[stream.members[group][column['slot']]]
            emit(model, result_set, None, finding('unrecorded row', UNCLEAR, token=token,
                 cause='table prints a row that this column does not record',
                 note=' '.join(next(p for g, p, _, _ in stream.labels if g == group)).strip()[:80]))
        table = result_set['locations'][0]['table'] if result_set['locations'] else None
        columns[(tuple(numbers), table, result_set['locations'][0]['panel'] if result_set['locations'] else None)].append(
            (model, result_set, {r['id']: placed[k]['i'] for k, r in enumerate(valued) if k in placed}, stream,
             {r['id']: r['cells']['estimate']['text'] for r in valued}))
        valued_rows[result_set['result_set_id']] = valued
        for k, row in enumerate(valued):
            if k not in placed:                                    # its number may have gone to a neighbour
                rivals = [j for j, x in placed.items() if abs(j - k) <= 2 and valued[j]['focal'] and digits(
                    valued[j]['cells']['estimate']['text']) == digits(row['cells']['estimate']['text'])]
                for j in rivals:
                    token = stream.tokens[placed[j]['i']]
                    if stream.label_score(token['group'], row['want']) >= placed[j]['label'] - .1:
                        emit(model, result_set, valued[j], finding('column', 'conflict', token=token,
                             recorded=row['cells']['estimate']['text'], cause='more recorded cells than printed numbers',
                             note='also recorded for ' + row['result']['label'][:60]))
            else:
                token = stream.tokens[placed[k]['i']]
                claims[(id(stream), token['group'], token['key'])].append((model, result_set, row, token, stream))
    # One printed number can belong to one recorded cell only.
    for (_, group, key), claimed in claims.items():
        owners = {(c[0]['model_id'], c[1]['result_set_id'], c[2]['id']): c for c in claimed}
        stream = claimed[0][4]
        available = sum(stream.tokens[i]['key'] == key or stream.tokens[i].get('alternate') == key for i in stream.members[group])
        whole = {tuple((r['id'], r['cells']['estimate']['text']) for r in valued_rows[c[1]['result_set_id']]) for c in owners.values()}
        cited = [{c for x in o[1]['locations'] for c in x['columns']} for o in owners.values()]
        repeated = len(whole) == 1 and len(next(iter(whole))) >= 3 and set.intersection(*cited)
        if len(owners) > available and not repeated:             # one printed column may be recorded twice
            for model, result_set, row, token, _ in owners.values():
                if row['focal']:
                    emit(model, result_set, row, finding('column', 'conflict', recorded=row['cells']['estimate']['text'], token=token,
                         cause='more recorded cells than printed numbers', note=f'{len(owners)} recorded, {available} printed'))
    for members in columns.values():
        order = []
        for n, (model, result_set, spots, stream, values) in enumerate(members):
            for other_model, other, other_spots, other_stream, other_values in members[:n]:
                same = [i for i in spots.values() if i in set(other_spots.values())]
                apart = any(spots.get(k) != other_spots.get(k) and k in spots and k in other_spots
                            for k in values if values[k] != other_values.get(k))
                if other_stream is stream and len(same) >= 3 and len(same) >= .8 * len(spots) and values != other_values and not apart:
                    emit(model, result_set, None, finding('column', 'conflict', recorded=result_set['label'][:100],
                         text=other['label'][:100], cause='two recorded columns match the same printed column'))
            label = ' '.join(result_set['locations'][0]['columns']) if result_set['locations'] else ''
            number = re.fullmatch(r'\W*(?:column|model|col\.?)?\s*\(?(\d{1,2})\)?\W*', label, re.I)
            if number and spots:
                order.append((int(number.group(1)), model, result_set, spots, stream))
        order.sort(key=lambda x: x[0])
        for (n1, *_, a, sa), (n2, model, result_set, b, sb) in zip(order, order[1:]):
            if sa is not sb or n1 == n2:
                continue
            pairs = [(sa.tokens[a[k]], sa.tokens[b[k]]) for k in set(a) & set(b)
                     if sa.tokens[a[k]]['group'] == sa.tokens[b[k]]['group']]
            wrong = sum(x['i'] > y['i'] for x, y in pairs)
            if len(pairs) >= 3 and wrong > .6 * len(pairs):
                emit(model, result_set, None, finding('column', 'conflict', recorded=f'column {n2}',
                     cause='columns appear in a different order from their labels'))
    for model in record['models']:
        if model['model_role'] != 'baseline':
            continue
        numbers = sorted({n for s in model['result_sets'] for n in table_pages(s, model)} |
                         {p for x in model['locations'] if x['table'] for p in (x['page_begin'], x['page_end'])})
        text = ' '.join(flats.get(n, '') for n in numbers)
        for result in model_level(model, flats, text):
            emit(model, None, None, result)
    return anchored(record, reading, out)


IMAGE = 'image only; the record cites the PDF region'


def anchored(record, reading, found):
    """Use positions that the record supplies for items the search could not settle. A sign conflict or mismatch stays."""
    anchors = {(a['model_id'], a['result_set_id'], a['parameter_id'], a['field']): a
               for a in record.get('verification', {}).get('text_anchors', [])}
    pages = {p['page']: clean(p['text']).split('\n') for p in reading['pages']} if anchors else {}
    for r in found:
        field = 'label' if r['check'] == 'included' else r['check']
        a = anchors.get((r['model_id'], r['result_set_id'], r['parameter_id'], field))
        if a is None or r['status'] not in (UNCLEAR, MISSING, UNREADABLE):
            continue
        lines = pages.get(a['page'], [])
        line = lines[a['line'] - 1] if a['line'] and a['line'] <= len(lines) else ''
        has = lambda text: (compact(r['label']) in compact(text) if field == 'label' else
                            digits(r['recorded']) in {canonical(n) for n in NUMBER.findall(text)})
        if a['image_only']:
            printed = field != 'label' and any(map(has, lines))
            r.update(status='conflict' if printed else UNREADABLE, cause='marked image only, but the page text has the number' if printed else IMAGE)
        elif has(line):
            r.update(status=INCLUDED if field == 'label' else VERIFIED, cause=None, page=a['page'], line=a['line'],
                     note='position given by the record')
        else:
            r.update(cause='the anchored line does not have it', page=a['page'], line=a['line'])
    return found


def load(root, path):
    """A model record with the exact reading that its extraction pinned."""
    root, record = Path(root), json.loads(Path(path).read_bytes())
    source = record.get('source_inputs', {}).get('reading')
    if not record['models'] or not source:
        return record, None, None
    reading = root / source['path']
    if not reading.is_file():
        return record, None, NO_READING
    if sha(reading) != source['sha256']:
        return record, None, 'reading differs from the pinned checksum'
    return record, json.loads(reading.read_bytes()), None
