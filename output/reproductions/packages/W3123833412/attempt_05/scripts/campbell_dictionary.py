"""Extract aggregate-validated Campbell Table 9 patterns from the assigned PDF."""
from __future__ import annotations
import fitz
import hashlib
from pathlib import Path
import re
import sys
import unicodedata as un

EXPECTED_SHA = '5b5350dd6c15e66cd2f67bd6d8738669a16aa16da72653e98482fcae85a3eb3a'


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()


def main() -> int:
    if len(sys.argv) != 4:
        raise ValueError('expected the assigned PDF path, WORK output path, and helper hash')
    pdf = Path(sys.argv[1]).resolve(strict=True)
    if sha(Path(__file__).resolve()) != sys.argv[3]:
        raise ValueError('dictionary helper source checksum mismatch')
    if pdf.is_symlink() or sha(pdf) != EXPECTED_SHA:
        raise ValueError('assigned Campbell PDF checksum mismatch')
    out = Path(sys.argv[2])
    d = fitz.open(pdf)

    def elements(page):
        spans = [(round(s['origin'][0], 1), round(s['origin'][1], 1),
                  un.normalize('NFKC', s['text']).strip(), s['size'])
                 for block in d[page - 1].get_text('dict')['blocks']
                 for line in block.get('lines', [])
                 for s in [dict(origin=line['spans'][0]['origin'],
                                text=''.join(x['text'] for x in line['spans']),
                                size=line['spans'][0]['size'])]]
        keys = [q for q in spans if q[2] == 'Keyword']
        cats = [q for q in spans if q[2] == 'Risk category']
        if len(keys) != 2 or len(cats) != 2:
            raise ValueError('Table 9 column labels changed')
        top = keys[0][1]
        refs = min([y for x, y, z, h in spans if z == 'References'] + [652])
        keep = sorted([(x, y, z) for x, y, z, h in spans
                       if top < y < refs and z != '123' and z], key=lambda a: (a[1], a[0]))
        return cats, keys, keep

    records = []
    for page in range(49, 58):
        cats, keys, keep = elements(page)
        for j in range(2):
            right = cats[1][0] - .5 if j == 0 else 420
            half = [(x, y, z) for x, y, z in keep if x >= cats[j][0] - .5 and x < right]
            rows = [(x, y, z) for x, y, z in half if x < cats[j][0] + 1.1]
            for k, (x, y, z) in enumerate(rows):
                nxt = rows[k + 1][1] if k + 1 < len(rows) else 623
                row = [(a, b, c) for a, b, c in half if y - .5 <= b < nxt - .5]
                term = ' '.join(c for a, b, c in row if a >= keys[j][0] - 1).replace('- ', '-')
                if not term:
                    raise ValueError('empty Table 9 pattern')
                records.append(term)
    normalized_records = [un.normalize('NFKC', x).casefold().replace('–', '-') for x in records]
    terms = set(normalized_records)
    if len(records) != 382 or len(terms) != 380:
        raise ValueError('Table 9 row or normalized-pattern count changed')

    def variants(value):
        match = re.fullmatch(r'([^()]*)\(([^()]*)\)([^()]*)', value)
        if match is None:
            if any(char in value for char in '()|'):
                raise ValueError('unsupported Table 9 parenthetical or pipe placement')
            return [value]
        pre, inside, post = match.groups()
        if '|' not in inside:
            if '|' in pre or '|' in post:
                raise ValueError('Table 9 pipe is outside an alternative group')
            return [value]
        if '|' in pre or '|' in post:
            raise ValueError('Table 9 pipe is outside an alternative group')
        alternatives = inside.split('|')
        if len(alternatives) < 2 or any(not choice.strip() for choice in alternatives):
            raise ValueError('empty Table 9 pipe alternative')
        return [pre + choice + post for choice in alternatives]

    def phrase(value):
        tokens = list(re.finditer(r'\w+|[^\w\s]', value, flags=re.UNICODE))
        if not tokens or value != value.strip():
            return ''
        body = []
        prior_end = 0
        for token in tokens:
            gap = value[prior_end:token.start()]
            if gap:
                if not gap.isspace():
                    raise ValueError('unexpected non-whitespace gap in Table 9 phrase')
                body.append(r'\s+')
            body.append(re.escape(token.group()).replace('/', r'\/'))
            prior_end = token.end()
        return ''.join(body)

    groups = sum('|' in term for term in normalized_records)
    if groups != 77:
        raise ValueError('Table 9 alternative-group count changed')
    expanded = [variant for term in normalized_records for variant in variants(term)]
    distinct_expanded = set(expanded)
    if len(expanded) != 461 or len(distinct_expanded) != 459:
        raise ValueError('Table 9 expansion count changed')
    term_digest = hashlib.sha256(('\n'.join(sorted(distinct_expanded)) + '\n').encode('utf-8')).hexdigest()
    if term_digest != '248b45218f5984bc344a6f8ff0462cb64788eea6a956268dd8cf601a73fed959':
        raise ValueError('Table 9 expanded-phrase checksum mismatch')
    if sum('.' in term for term in distinct_expanded) != 13 or sum('-' in term for term in distinct_expanded) != 6:
        raise ValueError('Table 9 punctuation count changed')
    nested = {term for term in distinct_expanded
              if any(' ' + other + ' ' in ' ' + term + ' '
                     for other in distinct_expanded if other != term)}
    if len(nested) != 86:
        raise ValueError('Table 9 nested-phrase count changed')

    patterns = {}
    for term in distinct_expanded:
        body = phrase(term)
        if body:
            patterns[body] = term
    if len(patterns) != 459:
        raise ValueError('Table 9 phrase-regex count changed')
    parts = sorted(patterns, key=lambda body: (-len(patterns[body]), patterns[body]))
    expression = '/(?<!\\w)(?:' + '|'.join(parts) + r')(?!\w)/i'
    encoded = expression.encode('utf-8')
    if len(encoded) > 32767:
        raise ValueError('Table 9 expression exceeds SAS PRX length')
    out.write_text(expression + '\n', encoding='utf-8')
    d.close()
    print(f'DICTIONARY_OK rows={len(records)} distinct={len(terms)} groups={groups} expansions={len(expanded)} phrases={len(distinct_expanded)} patterns={len(parts)} bytes={len(encoded)}')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
