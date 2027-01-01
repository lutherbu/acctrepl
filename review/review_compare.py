"""Compare published and reproduced numbers through saved links, and apply the match rule. Makes no model calls."""
from collections import Counter
import hashlib
import json
from math import sqrt
from pathlib import Path
import re

from scipy.stats import norm, t as student

from review import review_execution as execution
from review.review_extraction import N_LABEL, R2_LABEL, STEMS, cells, clean, digits, negative, r2_kind, rows_of, typed_statistics

LINKS = Path('output/reviews/links')
SPECIFICATION_CHECKS = Path('output/reviews/specification_checks.json')
UNITS = 'units differ by an unknown factor'
UNTESTED = 'the paper prints no test for any row of this column'
UNTESTED_ROW = 'the paper tests another row of this variable, not this one'
NO_SE = 'no valid standard error'
STEP = 'first step of another result'
WAITING = ('unclear', 'units differ', 'no counterpart', 'no_counterpart', 'no reproduced value', 'no reproduced p-value', NO_SE,
           'not a coefficient in the paper')
STATA_NAMES = {'firm': r'gvkey|permno|permco|cusip|cik|firm|comp|rssd|bank', 'year': r'year|yr\b|fy|annual', 'industry': r'sic|ff\d|ffi|ind|naics|gics',
               'country': r'count|nation|fic|loc|iso', 'quarter': r'q', 'month': r'month|ym|mdate', 'state': r'state', 'analyst': r'anal|amask',
               'auditor': r'aud', 'manager': r'exec|ceo|manager', 'date': r'date|day'}


def check_rules(rules):
    """The match rule, or ValueError. `p` is always a list; one value is a list with one range."""
    p, tolerance = rules.get('p'), rules.get('coef_tolerance')
    if set(rules) - {'p', 'coef_tolerance'}:
        raise ValueError('rules may only contain p and coef_tolerance')
    if not isinstance(p, list) or not p or any(isinstance(x, bool) or not isinstance(x, (int, float)) or not 0 < x < 1 for x in p):
        raise ValueError('p must be a list of cutoffs between 0 and 1, such as [0.1]')
    if tolerance is not None and (isinstance(tolerance, bool) or not isinstance(tolerance, (int, float)) or tolerance <= 0):
        raise ValueError('coef_tolerance must be null or a positive share, such as 0.1')
    return {'p': sorted(set(map(float, p))), 'coef_tolerance': tolerance}


def level(p, cutoffs):
    """Index of the p-value range: 0 is the strongest, len(cutoffs) is insignificant."""
    return next((i for i, c in enumerate(cutoffs) if p < c), len(cutoffs))


def rounding(cell):
    key = digits(cell['text'])
    return 0 if key is None or 'e' in key else .5 * 10 ** -len(key.partition('.')[2])


def sidedness(result, result_set):
    found = json.dumps([result.get('test'), result_set.get('test_context')]).lower()
    return 'one' if re.search(r'one[-_ ]?(?:sided|tailed)', found) and not re.search(r'two[-_ ]?(?:sided|tailed)', found) else 'two'


def signed_statistics(record):
    """Whether statistics the paper does not name carry the sign of their coefficients, as only t and z do."""
    pairs = []
    for model in record['models']:
        for v in [*model['independent_variables'], {'results': model.get('intercept_results') or []}]:
            for x in v['results']:
                b, stat = x['reported']['estimate'], x['reported']['statistic']
                if b and b.get('value') and stat and stat['kind'] not in ('t', 'z') and stat['cell'].get('value'):
                    pairs.append((b['value'] < 0, stat['cell']['value'] < 0))
    return any(s for _, s in pairs) and all(b == s for b, s in pairs)


def drop_unused_legends(record):
    """A missing star means insignificance only in a table that puts stars on coefficients; a legend can serve other cells."""
    table = lambda s: s['locations'][0].get('table') if s.get('locations') else None
    pairs = [(m, s) for m in record['models'] for s in m['result_sets']]
    marked = {table(s) for m, s in pairs for r in rows_of(m, s) if r['role'] != 'auxiliary' and r['result']['reported']['significance_marker']}
    for _, s in pairs:
        s['full_legend'] = s['significance_legend']                # joint and difference tests keep it
        if table(s) not in marked:
            s['significance_legend'] = []


def printed_test(row):
    """Whether the paper prints a statistic, standard error or p-value for this row."""
    R = row['result']['reported']
    return any(cell and cell.get('value') is not None for cell in (R['statistic'] and R['statistic']['cell'], R['standard_error'], R['p_value']))


def untested_rows(rows):
    """Rows without a test whose variable is tested in another row, such as group means next to their difference.

    A missing star says nothing about them, unless the paper puts stars on such rows too.
    """
    rows = [r for r in rows if r['role'] != 'auxiliary']
    tested = {r['name'] for r in rows if printed_test(r)}
    bare = [r for r in rows if not printed_test(r) and r['name'] in tested]
    return set() if any(r['result']['reported']['significance_marker'] for r in bare) else {r['id'] for r in bare}


def published_p(row, result_set, signed=False, cutoffs=()):
    """Two-sided p-value range implied by what the paper prints: (low, high, source).

    A rounded statistic or standard error can leave open on which side of a cutoff p lies. The printed p-value and
    the stars then decide, in this order.
    """
    found = list(printed_p(row, result_set, signed))
    if not found:
        return None
    (low, high, source), edges = found[0], [0, *cutoffs, 1]
    for a, b, other in found[1:]:
        if level(low, cutoffs) == level(high - 1e-12, cutoffs):
            break
        a, b = max(low, edges[level(a, cutoffs)]), min(high, edges[level(b - 1e-12, cutoffs) + 1])
        if a < b and (a, b) != (low, high):
            low, high, source = a, b, f'{source} and {other}'
    return low, high, source


def printed_p(row, result_set, signed=False):
    """The p-value range behind each thing the paper prints for a row, most precise first."""
    R, result = row['result']['reported'], row['result']
    b, se, stat, p = R['estimate'], R['standard_error'], R['statistic'], R['p_value']
    two = lambda t: 2 * norm.sf(t)
    if stat and (stat['kind'] in ('t', 'z') or signed) and stat['cell'].get('value') is not None and digits(stat['cell']['text']):
        value, half = abs(stat['cell']['value']), rounding(stat['cell'])
        yield two(value + half), two(max(0, value - half)), stat['kind'] if stat['kind'] != 'other' else 'unnamed statistic, read as t'
    if b and se and b.get('value') is not None and se.get('value') and digits(b['text']) and digits(se['text']) and result['estimate_kind'] == 'coefficient':
        b_, s_ = abs(b['value']) / result['estimate_multiplier'], abs(se['value']) / result['standard_error_multiplier']
        hb, hs = rounding(b) / result['estimate_multiplier'], rounding(se) / result['standard_error_multiplier']
        yield two((b_ + hb) / max(s_ - hs, 1e-300)), two(max(0, b_ - hb) / (s_ + hs)), 'b/SE'
    if p and p.get('value') is not None:
        factor = 2 if sidedness(result, result_set) == 'one' else 1
        low = 0 if p.get('relation') in ('lt', 'le') else max(0, p['value'] - rounding(p))
        high = p['value'] if p.get('relation') in ('lt', 'le') else 1 if p.get('relation') in ('gt', 'ge') else p['value'] + rounding(p)
        yield min(1, low * factor), min(1, high * factor), 'printed p'
    marker = R['significance_marker']
    legend = {x['marker'].replace('\u2217', '*'): x['p_threshold'] for x in result_set['significance_legend'] if x.get('p_threshold')}
    if legend:
        limit = legend.get((marker or '').replace('\u2217', '*'))
        stronger = [v for v in legend.values() if limit and v < limit]
        yield (max(stronger, default=0), limit, 'stars') if limit else (max(legend.values()), 1, 'no stars')


def value_of(expression, fit):
    """Estimate, SE, t, p and residual df of a linear expression in one captured fit."""
    weights, total = linear(expression), 0.0
    for term, weight in weights.items():
        value = fit['terms'].get(term, {}).get('b')
        if value is None:
            return None
        total += weight * value
    if len(weights) == 1:
        (term, weight), = weights.items()
        one = fit['terms'][term]
        extra = {k: fit['matrices'].get(k, {}).get(term) for k in ('se', 't', 'p')}
        se = one['se'] if one['se'] is not None else extra['se']
        stat = one['t'] if one['t'] is not None else extra['t'] if extra['t'] is not None else one['b'] / se if se else None
        p, df = one['p'] if one['p'] is not None else extra['p'], one['df']
        if se is None and stat:
            se = abs(one['b'] / stat)
        se, stat = se and abs(weight) * se, stat and stat * (1 if weight > 0 else -1)
    else:
        V, se = fit['V'], None
        index = {n: i for i, n in enumerate(V)}
        cov = lambda a, b: V[max(a, b, key=index.get)][min(index[a], index[b])] or 0
        if all(t in index for t in weights):
            variance = sum(x * y * cov(a, b) for a, x in weights.items() for b, y in weights.items())
            se = sqrt(variance) if variance > 0 else None
        df = next((fit['terms'][t]['df'] for t in weights if fit['terms'][t]['df']), None) or fit['scalars'].get('df_r')
        stat, p = total / se if se else None, None
    if p is None and stat is not None:
        p = 2 * (student.sf(abs(stat), df) if df else norm.sf(abs(stat)))
    return {'b': total, 'se': se, 't': stat, 'p': p, 'df': df}


def value_of_test(link, chosen, other):
    """Statistic and p-value of a joint test, or of the difference between two separately fitted coefficients."""
    if link['scalars']:
        name, p = link['scalars']['statistic'], chosen['scalars'].get(link['scalars']['p'])
        stat = chosen['scalars'].get(name) if name else None
        return None if p is None else {'b': 1.0, 't': stat, 'p': p}
    sides = [other(x['model_id'], x['result_set_id']) for x in link['difference']]
    first, second = (fit and value_of(x['expression'], fit) for fit, x in zip(sides, link['difference']))
    if not first or not second or not first['se'] or not second['se']:
        return None
    gap = first['b'] - second['b']                                 # the two standard errors are taken as independent
    stat = gap / sqrt(first['se'] ** 2 + second['se'] ** 2)
    return {'b': gap, 't': stat, 'p': 2 * norm.sf(abs(stat))}


def reproduced(link, fit):
    """The reproduced side of one link in the paper's units, taken from this estimate."""
    got = value_of(link['expression'], fit)
    if got and link['statistic_expression']:                       # the printed test belongs to another quantity
        tested = value_of(link['statistic_expression'], fit)
        got = tested and got | {k: tested[k] for k in ('se', 't', 'p', 'df')}
    if got is None:
        return None
    scale = link['scale'] or 1
    return got | {'b': got['b'] * scale, 'se': got['se'] and got['se'] * abs(scale), 't': got['t'] and got['t'] * (1 if scale > 0 else -1)}


def settle(focal, same_way):
    """Verdict of one regression from the outcomes of its research-interest rows, and what it was judged on."""
    tested = {k: n for k, n in focal.items() if k == 'pass' or k.startswith('fail')}
    waiting = sum(n for k, n in focal.items() if k in WAITING)
    silent = focal['no published significance']                    # nothing to test, but the direction can be read
    appeared = focal['insignificant in paper, significant in reproduction']
    quiet = not tested and not silent and not waiting and appeared + focal['insignificant in both'] > 0
    judged_on = 'significant results' if tested else 'results that are insignificant in the paper' if quiet else None
    return ('no research-interest coefficient' if not focal else
            'fail' if any(k.startswith('fail') for k in tested) else
            f'cannot be judged: {NO_SE}' if waiting and waiting == focal[NO_SE] else
            'open' if waiting else
            'pass' if tested else
            ('fail' if appeared else 'pass') if quiet else         # a null result is reproduced when it stays null
            'no significance in the paper: ' + ('same direction' if same_way == silent else 'opposite direction') if silent else
            'nothing to judge'), judged_on


def linear(expression):
    """Weights of a linear expression in _b[term]; raises ValueError for anything else."""
    weights, text, position = {}, re.sub(r'\s+(?![^\[]*\])', '', expression), 0
    pattern = re.compile(r'([+-]?)(?:(\d+(?:\.\d+)?)\*)?_b\[([^\]]+)\](?:/(\d+(?:\.\d+)?))?')
    while position < len(text):
        match = pattern.match(text, position)
        if not match or (position and not match[1]):
            raise ValueError(f'not linear arithmetic on _b[...]: {expression}')
        weights[match[3]] = weights.get(match[3], 0) + (-1 if match[1] == '-' else 1) * float(match[2] or 1) / float(match[4] or 1)
        position = match.end()
    if not weights:
        raise ValueError('empty expression')
    return weights


def judge(published, sign, reproduced, ratio, rules):
    """Outcome of one row under the match rule.

    published: (low, high, source) p-value range; sign: +1/-1 of the paper; reproduced: {'b','p'}.
    """
    cutoffs, loosest = rules['p'], rules['p'][-1]
    if published is None:
        return 'no published significance', False
    if reproduced is None or reproduced['p'] is None:
        return 'no reproduced p-value', False
    strong, weak = level(published[0], cutoffs), level(max(published[0], published[1] - 1e-12), cutoffs)
    middle = level((published[0] + published[1]) / 2, cutoffs)
    borderline = strong != weak
    same = (reproduced['b'] > 0) == (sign > 0) and reproduced['b'] != 0
    if middle == len(cutoffs):
        if reproduced['p'] >= loosest:
            return 'insignificant in both', borderline
        return 'insignificant in paper, significant in reproduction', borderline
    if not same:
        return 'fail: opposite direction' if reproduced['p'] < loosest else 'fail: opposite direction, not significant', borderline
    if reproduced['p'] >= cutoffs[middle]:
        return 'fail: not significant' if reproduced['p'] >= loosest else 'fail: weaker p range', borderline
    if rules['coef_tolerance'] is not None and ratio is None:
        return 'units differ', borderline
    if rules['coef_tolerance'] is not None and ( abs(ratio - 1) > rules['coef_tolerance'] + 1e-12):
        return 'fail: coefficient size', borderline
    return 'pass', borderline


def agree(cell, multiplier, value, squared=False):
    """Whether a reproduced value rounds to the printed one."""
    return value is not None and abs(value * multiplier - cell['value']) <= rounding(cell) * 1.0001


def line(base, quantity, published, reproduced, printed_equal, **more):
    ratio = reproduced / published if published and reproduced is not None else None
    return base | {'quantity': quantity, 'published': published, 'reproduced': reproduced,
                   'difference': None if published is None or reproduced is None else reproduced - published,
                   'ratio': ratio, 'equal_at_printed_precision': printed_equal} | more


R2_SCALARS = {'adjusted': ('r2_a', 'ar2', 'adj_r2'), 'pseudo': ('r2_p',), 'within': ('r2_within', 'r2_w'), 'plain': ('r2', 'r2_o')}


TYPED = {'r2': 'plain', 'r2_adjusted': 'adjusted', 'r2_pseudo': 'pseudo', 'r2_within': 'within'}


def fit_statistics(rows, model, fit, base, typed=None):
    """N and R2 lines. `typed` holds the record's own classification of its rows; labels decide otherwise."""
    out, seen, typed = [], set(), typed or {}
    if fit['macros'].get('cmd') in ('estpost', 'mean'):            # an average over regressions: its N counts regressions or groups
        seen.add('N')
    for row in rows:
        label, cell = row['result']['label'], row['cells'].get('estimate')
        if row['role'] != 'auxiliary' or cell is None or cell.get('value') is None:
            continue
        given = typed.get((base['model_id'], base['result_set_id'], row['id']))
        if (given['kind'] == 'n' if given else N_LABEL.search(label)) and 'N' not in seen:
            seen.add('N')
            out.append(line(base | {'parameter_id': row['id'], 'label': label}, 'N', cell['value'], fit['scalars'].get('N'),
                            fit['scalars'].get('N') == cell['value']))
        elif given and given['kind'] in TYPED or not given and R2_LABEL.search(label) and '/' not in label:
            kind = TYPED[given['kind']] if given else r2_kind(label)
            if kind in seen:
                continue
            seen.add(kind)
            value = next((fit['scalars'][k] for k in R2_SCALARS[kind] if fit['scalars'].get(k) is not None), None)
            value = value / 100 if value is not None and 1 < value <= 100 else value    # stored in percent
            scale = given['scale'] if given else 100 if '%' in str(cell['text']) + label or abs(cell['value']) > 1 else row['result']['estimate_multiplier'] or 1
            out.append(line(base | {'parameter_id': row['id'], 'label': label}, f'R2 ({kind})', cell['value'] / scale, value,
                            agree(cell, scale, value)))
    if 'N' not in seen and model['sample_size'] is not None:
        out.append(line(base | {'parameter_id': None, 'label': 'model sample size'}, 'N', model['sample_size'], fit['scalars'].get('N'),
                        fit['scalars'].get('N') == model['sample_size']))
    return out


TIME = ('date', 'month', 'quarter', 'year')


def dimensions(text, table):
    """What a cluster or fixed effect refers to; of several time units only the finest, so a year-quarter is a quarter."""
    found = {k for k, stem in table.items() if re.search(stem, text, re.I)}
    fine = next((k for k in TIME if k in found), None)
    return {k for k in found if k not in TIME or k == fine}


def matched(items, used, labels, shared=False):
    """Whether every reported dimension is among the Stata variables, read from their names, labels and definitions.

    `shared` lets one variable, such as an industry-year group, stand for several fixed effects.
    """
    texts = [' '.join([v, *labels.get(v, [])]) for v in used]
    known = [dimensions(v, STATA_NAMES) | dimensions(t, STEMS) | dimensions(' '.join(labels.get(v, [])), STATA_NAMES if 'group(' in t else {})
             for v, t in zip(used, texts)]
    free, missing, taken = list(range(len(used))), 0, []
    for item in items:
        generic = bool(re.search(r'(?i)\btime\b|period', item)) and not re.search(r'(?i)year|quarter|month|date|day', item)
        want = dimensions(re.sub(r'(?i)\btime\b|period', '', item), STEMS)
        words = [w for w in re.findall(r'[a-z]{3,}', item.lower()) if w not in ('fixed', 'effect', 'effects', 'level', 'global', 'two', 'digit')]
        hit = next((i for i in free if want and want - set(TIME) <= known[i] and (not want & set(TIME) or want & known[i] & set(TIME))
                    or generic and known[i] & set(TIME) or not want and any(w in texts[i].lower() for w in words)), None)
        if hit is None:
            if not want and not generic:
                return 'unclear', free
            missing += 1
        elif shared:
            taken.append((hit, len(want)))
        else:
            free.remove(hit)
    if not missing:                                                # one group for two separate effects absorbs more than both
        joint = any(n == 1 and sum(h == hit for h, _ in taken) > 1 and len(known[hit]) > 1 for hit, n in taken)
        return 'finer groups in Stata' if joint else 'same', free
    return 'unclear' if any(not known[i] for i in free) else 'different', free


def specification(model, fit, labels=None):
    """Clustering and fixed effects that Stata used, against the model record."""
    command, macros, spec, out, labels = fit['macros'].get('cmdline', ''), fit['macros'], model['specifications'], {}, labels or {}
    flat = lambda groups: [str(x) for g in groups for x in (g if isinstance(g, list) else [g])]
    wanted = list(dict.fromkeys(flat(spec['standard_errors']['cluster_groups'])))
    used = macros.get('clustvar', '') or ' '.join(re.findall(r'(?i)(?:cl\w*\(|vce\(cl\w* )([^)]*)\)', command))
    used = [v for v in re.split(r'[\s#]+', used) if v and v != 'and']
    if spec['standard_errors']['status'] == 'reported' and wanted:
        verdict, extra = matched(wanted, used, labels)
        if verdict == 'same' and extra:
            verdict = 'different'
        if not command:                                            # averages and transformed estimates store no command
            verdict = 'unclear'
        out['clustering'] = (verdict, ', '.join(wanted), ' '.join(used) or 'none')
    elif used:
        out['clustering'] = ('paper does not report clustering', '', ' '.join(used))
    effects = list(dict.fromkeys(flat(spec['fixed_effects']['groups'])))
    absorbed = ' '.join([macros.get('absvars', ''), macros.get('absvar', ''), *re.findall(r'(?i)\ba(?:bsorb)?\(([^)]*)\)', command),
                         *re.findall(r'\bi[bn\d.]*\.(\w+)', command), *(['firm'] if re.search(r'(?i)\bfe\b', command) else [])])
    absorbed = list(dict.fromkeys(v for v in re.split(r'[\s#]+', re.sub(r'\b[ci]\.', '', absorbed)) if v and v != '_cons'))
    if spec['fixed_effects']['status'] == 'reported' and effects:
        verdict = matched(effects, absorbed, labels, shared=True)[0] if command and not re.match(r'(?:mean|ttest|tabstat)\b', command) else 'unclear'
        out['fixed effects'] = (verdict, ', '.join(effects)[:120], ' '.join(absorbed)[:120] or 'none')
    return out


def code_hash(code, folder):
    """Identifies the Stata cell and the data build behind it; a reading of the code lapses when either changes."""
    build = Path(folder) / 'build.sas'
    return hashlib.sha256(code.encode() + b'\0' + (build.read_bytes() if build.is_file() else b'')).hexdigest()


def specification_readings(root, paper_id, cells_, folder):
    """Saved readings of the code, by cell and check, for differences that names alone cannot settle."""
    path = Path(root) / SPECIFICATION_CHECKS
    found = json.loads(path.read_text())['papers'].get(paper_id, {}).get('readings', []) if path.is_file() else []
    return {(r['cell_id'], r['check']): r for r in found if r['cell_id'] in cells_ and r['code_sha256'] == code_hash(cells_[r['cell_id']], folder)}


def with_reading(verdict, paper, stata, reading):
    """The reading's result, if it is about this same pair of specifications."""
    if verdict in ('different', 'unclear') and reading and (reading['paper'], reading['stata']) == (paper, stata):
        return reading['result'] + ', read in the code'
    return verdict


def unit_factor(rows):
    """A constant factor such as 100 across a fit's rows is probably a unit difference."""
    from math import log10
    ratios = [abs(r['ratio']) for r in rows if r['quantity'] == 'coefficient' and r['ratio'] and r['published']
              and r.get('note') in (None, UNTESTED_ROW)]
    if len(ratios) < 3:
        return None
    logs = sorted(log10(x) for x in ratios)
    middle = logs[len(logs) // 2]
    power = round(middle)
    return 10 ** power if power and sum(abs(x - power) < .25 for x in logs) >= .8 * len(logs) else None


def compare(paper_id, root, rules, grades=None, store=None):
    """Lines for numbers.csv and fits.csv for one paper. `grades` holds Step 1 outcomes by row and field.

    `store` names where the runs are kept; default the accepted original-period package.
    """
    root, rules, grades = Path(root), check_rules(rules), grades or {}
    store = store or execution.Reproduction(paper_id, root)
    record = json.loads((root / 'output/models/records' / f'{paper_id}.json').read_bytes())
    drop_unused_legends(record)
    folder, fits, cells_ = store.fits()
    link_file = root / LINKS / f'{paper_id}.json'
    links = {(f['model_id'], f['result_set_id'], f['table']): f for f in json.loads(link_file.read_text())['fits']} if link_file.is_file() else {}
    sets = {(m['model_id'], s['result_set_id']): (m, s) for m in record['models'] for s in m['result_sets']}
    numbers, summaries, signed, meanings = [], [], signed_statistics(record), {}
    for name in {f['cell_id'] for f in fits if f.get('cell_id') in cells_}:
        given, defined = execution.quoted_labels(cells_[name])
        meanings[name] = {k: [*given.get(k, []), defined.get(k, '')] for k in {*given, *defined}}
        for k, v in execution.data_labels(execution.data_files(cells_[name], folder)).items():
            meanings[name].setdefault(k, []).append(v)
    checked = specification_readings(root, paper_id, cells_, folder)
    steps = {m['model_id'] for m in record['models'] if not m['result_sets']}
    def partner(model_id, result_set_id):
        fit = next((f for f in fits if (f['model_id'], f['result_set_id']) == (model_id, result_set_id) and not f.get('blocked_reason')), None)
        link = fit and links.get((model_id, result_set_id, fit.get('linked_table', fit['table_basename'])))
        return next((f for f in store.captured(fit) if f['name'] == link['estimate']), None) if link else None

    for fit in fits:
        base = {'paper_id': paper_id, 'model_id': fit['model_id'], 'result_set_id': fit['result_set_id'], 'cell_id': fit.get('cell_id')}
        summary = base | {'table': fit.get('table_basename'), 'estimate': None, 'ran_clean': None, 'result': None}
        summaries.append(summary)
        if fit.get('blocked_reason'):
            summary['result'] = 'blocked in the package'
            continue
        if fit.get('stored'):
            state = {'clean': None, 'error': 'not rerun: no data', 'table_differences': {}}
        else:
            state = store.state(fit['cell_id'])
        if state is None:
            summary['result'] = 'not rerun'
            continue
        differences = state['table_differences'].get(fit['table_basename'])
        summary |= {'ran_clean': state['clean'], 'run_error': state['error'], 'table_difference': differences}
        if differences and (note := checked.get((fit['cell_id'], 'table'))) and note['stata'] == differences:
            summary['table_difference_explained'] = note['reason']
        link, (model, result_set) = links.get((fit['model_id'], fit['result_set_id'], fit.get('linked_table', fit['table_basename']))), sets.get((fit['model_id'], fit['result_set_id']), (None, None))
        captured = {f['name']: f for f in store.captured(fit)}
        if model is None or link is None or link['estimate'] not in captured:
            summary['result'] = (STEP if fit['model_id'] in steps else 'not in the current model record') if model is None else 'no link file' if link is None else 'no estimate captured'
            continue
        chosen = captured[link['estimate']]
        if chosen['scalars'].get('converged') == 0:
            summary |= {'ran_clean': False, 'run_error': 'did not converge'}
        summary |= {'estimate': link['estimate'], 'estimate_basis': link['estimate_basis'], 'command': chosen['macros'].get('cmdline', '')[:300]}
        rows, how, mine = {r['id']: r for r in rows_of(model, result_set)}, {x['parameter_id']: x for x in link['links']}, []
        outcomes = Counter()
        untested = not any(published_p(r, result_set, signed) for r in rows.values() if r['role'] != 'auxiliary')
        bare = untested_rows(rows.values())
        for pid, x in how.items():
            row = rows[pid]
            result, printed = row['result'], row['result']['reported']
            tag = base | {'parameter_id': pid, 'label': result['label'], 'research_interest': x['research_interest'], 'link': x['link'],
                          'expression': x['expression'], 'test_expression': x['statistic_expression'], 'method': x['method']}
            if x['link'] != 'linked':
                # A difference between columns, a count, or a marginal effect next to its coefficient leaves nothing open.
                extra = x['link'] == 'no_counterpart' and (result['target_kind'] not in ('predictor', 'intercept') or result['estimate_kind'] != 'coefficient')
                outcomes[(x['research_interest'], 'extra row' if extra else x['link'])] += 1
                numbers.append(tag | {'quantity': 'coefficient', 'published': (printed['estimate'] or {}).get('value'),
                                      'outcome': 'extra row' if extra else x['link'].replace('_', ' '), 'note': x['reason']})
                continue
            got = reproduced(x, captured[x['estimate'] or link['estimate']])
            estimate = printed['estimate']
            multiplier = result['estimate_multiplier'] or 1
            grade = grades.get((fit['model_id'], fit['result_set_id'], pid), {})
            if got is None:
                numbers.append(tag | {'quantity': 'coefficient', 'published': estimate and estimate['value'], 'outcome': 'no reproduced value'})
                outcomes[(x['research_interest'], 'no reproduced value')] += 1
                continue
            if estimate is None or estimate.get('value') is None:
                continue
            value = estimate['value'] / multiplier
            ratio = got['b'] / value if value and x['scale'] else None
            sign = -1 if negative(estimate) else 1
            published = None if pid in bare else published_p(row, result_set, signed, rules['p'])
            comparable = result['estimate_kind'] == 'coefficient' or x['method'] == 'drafted'
            outcome, borderline = judge(published, sign, got, ratio, rules) if comparable else ('not a coefficient in the paper', False)
            source = captured[x['estimate'] or link['estimate']]
            if outcome == 'no reproduced p-value' and got['se'] is None and not fit.get('stored') and source['macros'].get('cmd') not in (None, 'estpost'):
                outcome = NO_SE                                    # Stata estimated the regression but not its variance
            outcomes[(x['research_interest'], outcome)] += 1
            tag |= {'estimate_kind': result['estimate_kind']} | ({'note': UNITS} if not x['scale'] else {'note': UNTESTED} if untested else {'note': UNTESTED_ROW} if pid in bare else {})
            mine.append(line(tag, 'coefficient', value, got['b'], agree(estimate, multiplier, got['b']) if x['scale'] else None, outcome=outcome, borderline=borderline,
                             published_p_source=published and published[2], published_p_low=published and published[0],
                             published_p_high=published and published[1], reproduced_se=got['se'], reproduced_p=got['p'], extraction=grade.get('estimate', 'not checked')))
            stat = printed['statistic']
            if stat and (stat['kind'] in ('t', 'z') or signed) and stat['cell'].get('value') is not None:
                mine.append(line(tag, 't', stat['cell']['value'], got['t'], agree(stat['cell'], 1, got['t']), extraction=grade.get('statistic', 'not checked')))
            if printed['standard_error'] and printed['standard_error'].get('value') is not None:
                sm = result['standard_error_multiplier'] or 1
                mine.append(line(tag, 'standard error', printed['standard_error']['value'] / sm, got['se'],
                                 agree(printed['standard_error'], sm, got['se']) if x['scale'] else None, extraction=grade.get('standard_error', 'not checked')))
            if printed['p_value'] and printed['p_value'].get('value') is not None:
                exact = printed['p_value'].get('relation') not in ('lt', 'le', 'gt', 'ge')
                mine.append(line(tag, 'p', printed['p_value']['value'], got['p'], agree(printed['p_value'], 1, got['p']) if exact else None,
                                 extraction=grade.get('p_value', 'not checked')))
        for x in link.get('tests', []):                            # the paper prints significance only for these
            row = rows[x['parameter_id']]
            stat = row['result']['reported']['statistic']
            tag = base | {'parameter_id': x['parameter_id'], 'label': row['result']['label'], 'research_interest': True, 'link': x['link'], 'method': 'drafted',
                          'expression': json.dumps(x['scalars'] or x['difference']) if x['link'] == 'linked' else None, 'note': x['reason']}
            if x['link'] != 'linked':
                outcomes[(True, 'extra row' if x['link'] == 'no_counterpart' else x['link'])] += 1
                numbers.append(tag | {'quantity': 'test', 'published': stat and stat['cell']['value'], 'outcome': x['link'].replace('_', ' ')})
                continue
            got = value_of_test(x, chosen, partner)
            published = published_p(row, result_set | {'significance_legend': result_set['full_legend']}, cutoffs=rules['p'])
            sign = -1 if x['difference'] and stat and stat['cell']['value'] < 0 else 1
            outcome, borderline = judge(published, sign, got, None, rules | {'coef_tolerance': None})
            outcomes[(True, outcome)] += 1
            mine.append(line(tag, 'test', stat and stat['cell']['value'], got and got['t'], None, outcome=outcome, borderline=borderline,
                             published_p_source=published and published[2], published_p_low=published and published[0],
                             published_p_high=published and published[1], reproduced_p=got and got['p'], extraction='not checked'))
        for r in mine:                                             # units unknown: sizes say nothing
            if r.get('note') == UNITS and r['quantity'] in ('coefficient', 'standard error'):
                r.update(ratio=None, difference=None)
        mine += fit_statistics(rows.values(), model, chosen, base, typed_statistics(record))
        factor = unit_factor(mine)
        numbers += mine
        focal = Counter({k: n for (f, k), n in outcomes.items() if f})
        tested = {k: n for k, n in focal.items() if k == 'pass' or k.startswith('fail')}
        same_way = sum(r['published'] * r['reproduced'] > 0 for r in mine if r['quantity'] == 'coefficient' and r['research_interest']
                       and r['outcome'] == 'no published significance')
        every = Counter()
        for (_, k), n in outcomes.items():
            every[k] += n
        summary |= {'rows': len(how), 'linked': sum(x['link'] == 'linked' for x in how.values()), 'research_rows': sum(focal.values()),
                    'research_pass': tested.get('pass', 0), 'research_tested': sum(tested.values()),
                    'research_open': sum(n for k, n in focal.items() if k in WAITING),
                    'research_insignificant_in_paper': sum(n for k, n in focal.items() if k.startswith('insignificant')),
                    'all_pass': every['pass'], 'all_tested': sum(n for k, n in every.items() if k == 'pass' or k.startswith('fail')),
                    'unit_factor': factor, 'published_n': model['sample_size'], 'reproduced_n': chosen['scalars'].get('N')}
        for name, (verdict, paper, stata) in (specification(model, chosen, meanings.get(fit['cell_id'])) if not fit.get('stored') else {}).items():
            summary |= {name: with_reading(verdict, paper, stata, checked.get((fit['cell_id'], name))), name + ' in paper': paper,
                        name + ' in Stata': stata}
        verdict, summary['judged_on'] = settle(focal, same_way)
        if tested and link.get('tests'):
            summary['judged_on'] = 'joint or difference tests'
        summary['result'] = 'did not run cleanly' if summary['ran_clean'] is False else verdict
        readings = []
        for other in link.get('alternatives', []):                 # the paper describes this regression in more than one way
            state = store.state(other['cell_id'])
            source = next((f for f in store.captured(other | {'table_basename': other['table']}) if f['name'] == other['estimate']), None)
            if source is None or not state or not state['clean']:
                readings.append((other['reading'], 'not rerun', ''))
                continue
            found, shown, alike = Counter(), [], 0
            for pid, x in how.items():
                estimate = rows[pid]['result']['reported']['estimate']
                if not x['research_interest'] or x['link'] != 'linked' or not estimate or estimate.get('value') is None:
                    continue
                got = reproduced(x | {'expression': (other['expressions'] or {}).get(pid, x['expression'])}, source)
                if got is None:
                    found['no reproduced value'] += 1
                    continue
                value, sign = estimate['value'] / (rows[pid]['result']['estimate_multiplier'] or 1), -1 if negative(estimate) else 1
                outcome = judge(None if pid in bare else published_p(rows[pid], result_set, signed, rules['p']), sign, got,
                                got['b'] / value if value and x['scale'] else None, rules)[0]
                found[outcome] += 1
                alike += outcome == 'no published significance' and (got['b'] > 0) == (sign > 0)
                shown.append(f"{rows[pid]['result']['label'][:40]} {got['b']:.4g}" + (f", p = {got['p']:.3f}" if got['p'] is not None else ''))
            readings.append((other['reading'], settle(found, alike)[0], '; '.join(shown)))
        if readings:
            summary['other_readings'] = ' | '.join(f'{name}: {result}' + (f' ({shown})' if shown else '') for name, result, shown in readings)
            known = [result for _, result, _ in readings if result != 'not rerun']
            summary['depends_on_reading'] = ('yes' if any(result != summary['result'] for result in known) else
                                             'no' if len(known) == len(readings) else 'not rerun')
    return numbers, summaries
