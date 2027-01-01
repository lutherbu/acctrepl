"""Where printed numbers stand on a PDF page.

The parsed text of a table loses its empty cells, so counting the numbers of a row can give the value of the next column.
For a value from such a row, this compares its place on the page with the place where the other recorded values of its column line up."""
from collections import Counter
from pathlib import Path
from statistics import median

from scripts.review_extraction import NUMBER, canonical, clean, sha

LEVEL = 4                                                           # points between neighbours on one printed line
SAME = 9                                                            # and between values of one column, which differ in width
STRETCH = 1.3                                                       # some scans spread the words of a short line over the page
READING = ((0, 1, 1), (1, 0, 1), (1, 0, -1))                        # upright, and tables printed sideways either way


class Pages:
    """Numbers of the PDF pages, as (number, x, y) in the orientation a reader sees. Stretched words have no usable place."""

    def __init__(self, path):
        import fitz
        self.document, self.known = fitz.open(path), {}

    def __call__(self, page):
        if page not in self.known:
            words = []
            if 0 < page <= len(self.document):
                sheet = self.document[page - 1]
                for word in sheet.get_text('words'):
                    box, numbers = sheet.rect.__class__(word[:4]) * sheet.rotation_matrix, NUMBER.findall(clean(word[4]))
                    words += [(canonical(n), (box.x0 + box.x1) / 2, (box.y0 + box.y1) / 2, max(box.width, box.height) / len(word[4])) for n in numbers]
            usual = median(w[3] for w in words) if words else 0
            self.known[page] = [w[:3] + (usual / STRETCH <= w[3] <= usual * STRETCH,) for w in words]
        return self.known[page]


def pages_of(root, record):
    """The pages of the PDF that the record was made from, or None without that file or the PDF library."""
    source = record.get('source_inputs', {}).get('pdf') or {}
    path = Path(root) / source.get('path', '')
    if not path.is_file() or sha(path) != source.get('sha256'):
        return None
    try:
        return Pages(path)
    except ImportError:
        return None


def beside(numbers, start, keys, reading, way):
    """Follow the printed line from one number as long as the next keys of the parsed row are there."""
    along, across, step = reading
    here, places = start, []
    for key in keys:
        ahead = [n for n in numbers if n[0] == key and (n[1 + along] - here[1 + along]) * step * way > .5 and abs(n[1 + across] - here[1 + across]) <= LEVEL]
        if not ahead:
            break                                                   # the parsed row goes on with the line below
        here = min(ahead, key=lambda n: abs(n[1 + along] - here[1 + along]))
        places.append(here[1 + along])
    return places


def printed(numbers, row, slot, reading):
    """Places of a parsed row on the page, by distance from the recorded value in printed numbers; the longest matches only."""
    found = []
    for start in (n for n in numbers if n[0] == row[slot] and n[3]):
        left, right = beside(numbers, start, row[:slot][::-1], reading, -1), beside(numbers, start, row[slot + 1:], reading, 1)
        found.append({0: start[1 + reading[0]]} | {-i: x for i, x in enumerate(left, 1)} | dict(enumerate(right, 1)))
    longest = max(map(len, found), default=0)
    return [p for p in found if len(p) == longest]


def lined_up(numbers, row, slot, reading):
    """All places on one printed row, and those where the recorded value could stand; None when the row is not found once."""
    found = printed(numbers, row, slot, reading)
    if len({min(p.values()) for p in found}) != 1:
        return None
    places = found[0]
    return list(places.values()), [x for i, x in places.items() if row[slot + i] == row[slot]]


def columns(numbers, rows):
    """Place of the recorded column, where most of its other values line up, and of the columns beside it."""
    read = [(reading, [x for row, slot in rows for x in [lined_up(numbers, row, slot, reading)] if x]) for reading in READING]
    reading, lines = max(read, key=lambda r: sum(len(places) for places, _ in r[1] if len(places) > 1))      # longest printed lines
    votes = {x: sum(any(abs(x - y) <= SAME for y in own) for _, own in lines) for _, own in lines for x in own}
    if (most := max(votes.values(), default=0)) < 2:
        return None
    middle = median(x for x, n in votes.items() if n == most)
    if any(n == most and abs(x - middle) > 2 * SAME for x, n in votes.items()):
        return None                                                 # columns with the same values
    groups = []
    for x in sorted(x for places, _ in lines for x in places if abs(x - middle) > 2 * SAME):
        if groups and x - groups[-1][-1] <= SAME:
            groups[-1].append(x)
        else:
            groups.append([x])
    return reading, middle, [median(g) for g in groups if len(g) >= 2]


def in_column(numbers, rows, row, slot):
    """True or False when the value clearly stands in its own or in another column, None when the page does not tell."""
    if (known := columns(numbers, rows)) is None or not known[2]:
        return None                                                 # nothing to compare with
    reading, own, others = known
    if (line := lined_up(numbers, row, slot, reading)) is None:
        return None
    gaps = [(abs(x - own), min(abs(x - y) for y in others)) for x in line[1]]
    if any(here <= 2 * SAME and here < .5 * there for here, there in gaps):
        return True
    along = reading[0]                                               # the same number in the column may be the recorded one
    elsewhere = any(n[0] == row[slot] and abs(n[1 + along] - own) <= SAME for n in numbers)
    return False if not elsewhere and all(there < .5 * here for here, there in gaps) else None


def grade(stream, placed, row, numbers_of):
    """Judge one placed row by the other rows of its column. Returns None when its printed row has no empty cell."""
    sizes = {r: len(stream.members[stream.tokens[p['i']]['group']]) for r, p in placed.items()}
    usual = Counter(sizes.values())
    if sizes[row] >= max(usual, key=lambda n: (usual[n], n)):
        return None
    token = stream.tokens[placed[row]['i']]
    take = lambda t: ([stream.tokens[i]['key'] for i in stream.members[t['group']]], t['slot'])
    rest = [take(t) for r, p in placed.items() if r != row for t in [stream.tokens[p['i']]] if t['page'] == token['page']]
    across = any(stream.tokens[p['i']]['group'] == token['group'] for r, p in placed.items() if r != row)     # regressions are rows here
    return {'token': token, 'answer': None if across else in_column(numbers_of(token['page']), rest, *take(token))}
