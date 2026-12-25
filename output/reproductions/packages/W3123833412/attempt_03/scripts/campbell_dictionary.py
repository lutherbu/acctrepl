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
    terms = {un.normalize('NFKC', x).casefold().replace('–', '-') for x in records}
    if len(records) != 382 or len(terms) != 380:
        raise ValueError('Table 9 row or normalized-pattern count changed')

    def variants(value):
        out = {value}
        queue = [value]
        pat = re.compile(r'\(([^()]*)\)')
        while queue:
            current = queue.pop()
            match = pat.search(current)
            if not match:
                continue
            pre, inside, post = current[:match.start()], match.group(1), current[match.end():]
            additions = [pre + inside + post, (pre + ' ' + post).strip()]
            alternatives = [x.strip() for x in re.split(r'\s*(?:/|,|\bor\b)\s*', inside) if x.strip()]
            additions.extend((pre + ' ' + alt + ' ' + post).strip() for alt in alternatives)
            for item in additions:
                if item not in out:
                    out.add(item)
                    queue.append(item)
        return out

    def phrase(value):
        tokens = re.findall(r'\w+|[^\w\s]', value, flags=re.UNICODE)
        if not tokens:
            return ''
        body = r'\s+'.join(re.escape(token) for token in tokens)
        body = body.replace('/', r'\/')
        return r'(?<!\w)(?:' + body + r')(?!\w)'

    patterns = set()
    for term in terms:
        for variant in variants(term):
            expression = phrase(variant)
            if expression:
                patterns.add(expression)
    parts = sorted(patterns, key=lambda value: (-len(value), value))
    expression = '/(?:' + '|'.join(parts) + ')/i'
    encoded = expression.encode('utf-8')
    if len(encoded) > 32767:
        raise ValueError('Table 9 expression exceeds SAS PRX length')
    out.write_text(expression + '\n', encoding='utf-8')
    d.close()
    print(f'DICTIONARY_OK rows={len(records)} distinct={len(terms)} patterns={len(parts)} bytes={len(encoded)}')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
