"""Private exact-file text scoring helper for W2886457890."""

from __future__ import annotations

import collections
import datetime as dt
import math
import os
from pathlib import Path
import re
import sys


START = re.compile(
    rb"(?im)^[ \t]*(?:ITEM[ \t]*1[ \t]*A|1[ \t]*A)(?=[ \t.:;\-\r\n]|$)"
)
ITEM1A = re.compile(rb"(?i)ITEM[ \t]*1[ \t]*A\b")
RISK_TITLE = re.compile(rb"(?i)RISK[ \t\r\n]+FACTORS\b")
STOP = re.compile(
    rb"(?im)^[ \t]*(?:ITEM[ \t]*)?(?:1[ \t]*B|2)(?=[ \t.:;\-\r\n]|$)"
)
WORD = re.compile(rb"[A-Z]+")
REDIRECT = re.compile(
    rb"(?i)(?:incorporat.{0,40}by reference|"
    rb"\b(?:refer(?:s|red)? to|see|set forth in|described in|discussed in|contained in)\b"
    rb".{0,120}\b(?:part|item|section|md[& ]?a|form|10[ -]?k|annual report|quarterly report)\b|"
    rb"\b(?:part|item|section|md[& ]?a|form|10[ -]?k|annual report|quarterly report)\b"
    rb".{0,120}\b(?:refer(?:s|red)? to|see|incorporat.{0,20}by reference)\b)"
)
NOT_DISCLOSURE = re.compile(rb"(?i)\b(?:none|not applicable|n/?a)\b")
SUBSTANTIVE = re.compile(
    rb"(?i)\b(?:may|might|could|would|will|adversely|affect|impact|result|lead|cause|"
    rb"loss|failure|threat|compete|depend|rely|capital|cash|revenue|earnings|customer|"
    rb"product|market|regulatory|litigation|price|costs?|expect|anticipate|face|experience|"
    rb"subject|material|significant)\b"
)
CIK_HEADER = re.compile(rb"CENTRAL INDEX KEY:\s*0*([0-9]+)\b", re.I)
ACCESSION_HEADER = re.compile(rb"ACCESSION NUMBER:\s*([0-9-]+)", re.I)


def clean_acc(value: str) -> str:
    return re.sub(r"\D", "", value)


def load_records(list_path: Path) -> list[list[str]]:
    rows: list[list[str]] = []
    with list_path.open("r", encoding="ascii", newline="") as source:
        header = source.readline().rstrip("\r\n").split("\t")
        if header != ["docid", "fyear", "gvkey", "cik", "accession", "fdate", "rdate", "itemwords"]:
            raise RuntimeError("Unexpected exact-file input header")
        for row in source:
            fields = row.rstrip("\r\n").split("\t")
            if len(fields) != 8:
                raise RuntimeError("Malformed exact-file input row")
            rows.append(fields)
    return rows


def read_doc(fields: list[str], root: Path) -> tuple[dict[str, object], list[bytes]]:
    docid, fy, gvkey, cik, accession, fdate, rdate, itemwords = fields
    meta: dict[str, object] = {
        "docid": docid, "fyear": int(fy), "gvkey": gvkey, "cik": str(int(cik)),
        "accession": accession, "fdate": fdate, "rdate": rdate, "itemwords": itemwords,
        "status": "bad_metadata", "bytes": 0, "maxline": 0, "nstart": 0, "nstop": 0,
        "words": 0, "stems": 0, "recovered": 0,
    }
    try:
        day = dt.datetime.strptime(fdate, "%Y%m%d").date()
        cnum = int(cik)
        anum = clean_acc(accession)
        expected_words = int(itemwords)
        if len(anum) != 18 or int(fy) not in range(2004, 2012) or expected_words <= 0:
            raise ValueError("date or accession")
    except Exception:
        return meta, []
    qtr = (day.month - 1) // 3 + 1
    filename = f"{day:%Y%m%d}_10-K_edgar_data_{cnum}_{accession}.txt"
    path = root / str(day.year) / f"QTR{qtr}" / filename
    if path.is_symlink() or not path.is_file():
        meta["status"] = "missing"
        return meta, []
    resolved = path.resolve()
    if not resolved.is_relative_to(root):
        meta["status"] = "outside_root"
        return meta, []
    raw = resolved.read_bytes()
    meta["bytes"] = len(raw)
    meta["maxline"] = max((len(line) for line in raw.splitlines()), default=0)
    head = raw[:65536]
    cik_match = CIK_HEADER.search(head)
    acc_match = ACCESSION_HEADER.search(head)
    header_cik = str(int(cik_match.group(1))) if cik_match else ""
    header_acc = clean_acc(acc_match.group(1).decode("ascii", "ignore")) if acc_match else ""
    if header_cik != str(cnum) or header_acc != anum:
        meta["status"] = "header_mismatch"
        return meta, []
    body, status, nstart, nstop, recovered = section(raw, expected_words)
    meta["nstart"] = nstart
    meta["nstop"] = nstop
    meta["recovered"] = recovered
    if status != "ok" or body is None:
        meta["status"] = status
        return meta, []
    tokens = WORD.findall(body.upper())
    if not tokens:
        meta["status"] = "empty_section"
        return meta, []
    meta["status"] = "ok"
    meta["words"] = len(tokens)
    if is_cross_reference_only(body, expected_words, len(tokens)):
        meta["status"] = "cross_reference"
        return meta, []
    return meta, tokens


def score(list_path: Path) -> int:
    root_value = os.environ.get("ACCTREPL_LM10X")
    if not root_value:
        raise RuntimeError("ACCTREPL_LM10X is not set by the registered runner")
    from nltk.stem.porter import PorterStemmer

    root = Path(root_value).resolve()
    porter = PorterStemmer(mode=PorterStemmer.ORIGINAL_ALGORITHM)
    cache: dict[bytes, bytes] = {}

    def stem(word: bytes) -> bytes:
        if word not in cache:
            cache[word] = porter.stem(word.decode("ascii")).encode("ascii")
        return cache[word]

    rows = load_records(list_path)
    frequency: collections.Counter[bytes] = collections.Counter()
    metadata: dict[str, dict[str, object]] = {}
    valid_docs = 0
    for fields in rows:
        meta, tokens = read_doc(fields, root)
        if meta["status"] == "ok":
            terms = {stem(term) for term in tokens}
            frequency.update(terms)
            meta["stems"] = len(terms)
            valid_docs += 1
        metadata[str(meta["docid"])] = meta

    by_firm: dict[str, list[list[str]]] = collections.defaultdict(list)
    for fields in rows:
        by_firm[fields[2]].append(fields)
    for group in by_firm.values():
        group.sort(key=lambda row: (int(row[1]), row[4], row[0]))

    print(f"ENDDOCS\t{len(rows)}\t{valid_docs}\t{len(frequency)}")
    for meta in metadata.values():
        print("DOC\t" + "\t".join(str(meta[key]) for key in (
            "docid", "status", "bytes", "maxline", "nstart", "nstop", "words",
            "itemwords", "stems", "recovered"
        )))

    pair_count = 0
    for group in by_firm.values():
        vectors: dict[str, collections.Counter[bytes]] = {}
        for fields in group:
            meta, tokens = read_doc(fields, root)
            if meta["status"] == "ok":
                vectors[str(meta["docid"])] = collections.Counter(stem(term) for term in tokens)
        for left, right in zip(group, group[1:]):
            left_meta = metadata[left[0]]
            right_meta = metadata[right[0]]
            if int(right[1]) != int(left[1]) + 1 or left[3] != right[3]:
                continue
            pair_count += 1
            status = "ok"
            cosine = ""
            common = 0
            if "cross_reference" in (left_meta["status"], right_meta["status"]):
                status = "cross_reference"
            elif left_meta["status"] != "ok" or right_meta["status"] != "ok":
                status = "text_missing"
            elif valid_docs == 0:
                status = "zero_norm"
            else:
                lv = vectors[left[0]]
                rv = vectors[right[0]]
                lnorm = math.sqrt(sum((count * math.log(valid_docs / frequency[term])) ** 2
                                      for term, count in lv.items() if frequency[term] < valid_docs))
                rnorm = math.sqrt(sum((count * math.log(valid_docs / frequency[term])) ** 2
                                      for term, count in rv.items() if frequency[term] < valid_docs))
                if lnorm <= 0 or rnorm <= 0:
                    status = "zero_norm"
                else:
                    if len(lv) > len(rv):
                        lv, rv = rv, lv
                    dot = sum(lcount * rcount * math.log(valid_docs / frequency[term]) ** 2
                              for term, lcount in lv.items() if (rcount := rv.get(term)))
                    value = dot / (lnorm * rnorm)
                    if value < -1e-12 or value > 1 + 1e-10:
                        raise RuntimeError("Cosine fell outside its mathematical range")
                    value = min(1.0, max(0.0, value))
                    cosine = f"{value:.15g}"
                    common = sum(term in rv for term in lv)
            print("PAIR\t" + "\t".join((left[2], left[1], left[0], right[0], status, cosine, str(common))))
    print(f"END\t{len(rows)}\t{valid_docs}\t{pair_count}")
    return 0


def section(raw: bytes, expected_words: int = 0) -> tuple[bytes | None, str, int, int, int]:
    starts = list(START.finditer(raw))
    stops = list(STOP.finditer(raw))
    candidates = _section_candidates(raw, starts, stops)
    if len(candidates) == 1:
        begin, end = candidates[0]
        text = raw[begin:end]
        tokens = WORD.findall(text.upper())
        if not tokens:
            status = "empty_section"
        elif expected_words <= 0 or abs(len(tokens) - expected_words) / expected_words <= 0.20:
            return text, "ok", len(starts), len(stops), 0
        else:
            status = "wordcount_mismatch"
    elif candidates:
        initial_matches = []
        if expected_words > 0:
            for begin, end in candidates:
                observed = len(WORD.findall(raw[begin:end].upper()))
                if abs(observed - expected_words) / expected_words <= 0.20:
                    initial_matches.append((begin, end))
        if len(initial_matches) == 1:
            begin, end = initial_matches[0]
            return raw[begin:end], "ok", len(starts), len(stops), 1
        status = "ambiguous"
    else:
        status = "no_boundary"

    # Some LM10X filings keep the table-of-contents item on its own line but
    # place the actual "Item 1A. Risk Factors" heading mid-line. Recover that
    # heading form only when its text agrees with the independent SEC Item 1A
    # word count and the existing Item 1B/Item 2 boundary rule.
    if expected_words > 0:
        recovered_starts = {m.start(): m for m in starts}
        for match in ITEM1A.finditer(raw):
            title_window = raw[match.end() : min(len(raw), match.end() + 200)]
            if RISK_TITLE.search(title_window):
                recovered_starts[match.start()] = match
        recovered_candidates = _section_candidates(
            raw, sorted(recovered_starts.values(), key=lambda m: m.start()), stops
        )
        matches = []
        for begin, end in recovered_candidates:
            observed = len(WORD.findall(raw[begin:end].upper()))
            if abs(observed - expected_words) / expected_words <= 0.20:
                matches.append((begin, end))
        if len(matches) == 1:
            begin, end = matches[0]
            text = raw[begin:end]
            if WORD.findall(text.upper()):
                return text, "ok", len(starts), len(stops), 1
        if len(matches) > 1:
            return None, "ambiguous", len(starts), len(stops), 0
        if len(recovered_candidates) > 1:
            return None, "ambiguous", len(starts), len(stops), 0
        if len(recovered_candidates) == 1:
            return None, "wordcount_mismatch", len(starts), len(stops), 0
    return None, status, len(starts), len(stops), 0


def _section_candidates(
    raw: bytes, starts: list[re.Match[bytes]], stops: list[re.Match[bytes]]
) -> list[tuple[int, int]]:
    pairs: list[tuple[int, int]] = []
    for i, begin in enumerate(starts):
        end = next((m for m in stops if m.start() > begin.end()), None)
        if end is None:
            continue
        if any(begin.end() < later.start() < end.start() for later in starts[i + 1 :]):
            continue
        if end.start() > begin.end():
            pairs.append((begin.end(), end.start()))
    return pairs


def is_cross_reference_only(body: bytes, expected_words: int, observed_words: int) -> bool:
    """Conservatively identify a short, count-confirmed section that only redirects."""
    if expected_words <= 0 or observed_words > 50 or expected_words > 50:
        return False
    cleaned = re.sub(rb"(?i)^\W*(?:risk[ \t\r\n]+factors\b[\W]*)?", b"", body).strip()
    if not cleaned or NOT_DISCLOSURE.search(cleaned) or not REDIRECT.search(cleaned):
        return False
    # A redirect embedded in a substantive sentence stays in the disclosure.
    if SUBSTANTIVE.search(cleaned):
        return False
    # Keep narrative sections that mention a different part of the filing.
    if len(re.findall(rb"[.!?]", cleaned)) > 1:
        return False
    return True


def extract(list_path: Path) -> int:
    root_value = os.environ.get("ACCTREPL_LM10X")
    if not root_value:
        raise RuntimeError("ACCTREPL_LM10X is not set by the registered runner")
    root = Path(root_value).resolve()
    expected = 0
    good = 0
    term_rows = 0
    with list_path.open("r", encoding="ascii", newline="") as source:
        header = source.readline().rstrip("\r\n").split("\t")
        if header != ["docid", "fyear", "gvkey", "cik", "accession", "fdate", "rdate", "itemwords"]:
            raise RuntimeError("Unexpected exact-file input header")
        for row in source:
            fields = row.rstrip("\r\n").split("\t")
            if len(fields) != 8:
                raise RuntimeError("Malformed exact-file input row")
            docid, fy, gvkey, cik, accession, fdate, rdate, itemwords = fields
            expected += 1
            try:
                day = dt.datetime.strptime(fdate, "%Y%m%d").date()
                cnum = int(cik)
                anum = clean_acc(accession)
                if len(anum) != 18 or int(fy) not in range(2004, 2012):
                    raise ValueError("date or accession")
            except Exception:
                print(f"DOC\t{docid}\tbad_metadata\t0\t0\t0\t0\t0\t{itemwords}\t0\t0")
                continue
            qtr = (day.month - 1) // 3 + 1
            filename = f"{day:%Y%m%d}_10-K_edgar_data_{cnum}_{accession}.txt"
            path = root / str(day.year) / f"QTR{qtr}" / filename
            if path.is_symlink() or not path.is_file():
                print(f"DOC\t{docid}\tmissing\t0\t0\t0\t0\t0\t{itemwords}\t0\t0")
                continue
            resolved = path.resolve()
            if not resolved.is_relative_to(root):
                print(f"DOC\t{docid}\toutside_root\t0\t0\t0\t0\t0\t{itemwords}\t0\t0")
                continue
            raw = resolved.read_bytes()
            head = raw[:65536]
            cik_match = CIK_HEADER.search(head)
            acc_match = ACCESSION_HEADER.search(head)
            header_cik = str(int(cik_match.group(1))) if cik_match else ""
            header_acc = clean_acc(acc_match.group(1).decode("ascii", "ignore")) if acc_match else ""
            if header_cik != str(cnum) or header_acc != anum:
                print(f"DOC\t{docid}\theader_mismatch\t{len(raw)}\t0\t0\t0\t0\t{itemwords}\t0\t0")
                continue
            body, status, nstart, nstop, recovered = section(raw, int(itemwords))
            maxline = max((len(line) for line in raw.splitlines()), default=0)
            if status != "ok" or body is None:
                print(f"DOC\t{docid}\t{status}\t{len(raw)}\t{maxline}\t{nstart}\t{nstop}\t0\t{itemwords}\t0\t0")
                continue
            words = [token.decode("ascii").lower() for token in WORD.findall(body.upper())]
            counts = collections.Counter(words)
            if not counts:
                print(f"DOC\t{docid}\tempty_section\t{len(raw)}\t{maxline}\t{nstart}\t{nstop}\t0\t{itemwords}\t0\t0")
                continue
            good += 1
            print(f"DOC\t{docid}\tok\t{len(raw)}\t{maxline}\t{nstart}\t{nstop}\t{len(words)}\t{itemwords}\t0\t{recovered}")
            for term, count in counts.items():
                if len(term) > 2048:
                    raise RuntimeError("A word exceeds the declared SAS dictionary width")
                print(f"TERM\t{docid}\t{term}\t{count}")
                term_rows += 1
    print(f"END\t{expected}\t{good}\t{term_rows}")
    return 0


def stem() -> int:
    from nltk.stem.porter import PorterStemmer

    porter = PorterStemmer(mode=PorterStemmer.ORIGINAL_ALGORITHM)
    n = 0
    seen: set[str] = set()
    out = sys.stdout.buffer
    for raw in sys.stdin.buffer:
        form = raw.rstrip(b"\r\n")
        if not form:
            continue
        if not re.fullmatch(rb"[a-z]+", form):
            raise RuntimeError("Dictionary input is not ASCII lowercase words")
        value = form.decode("ascii")
        result = porter.stem(value)
        if not result or not result.isascii() or not result.isalpha():
            raise RuntimeError("Porter returned an invalid dictionary key")
        out.write(form + b"\t" + result.encode("ascii") + b"\n")
        n += 1
        seen.add(result)
    out.write(f"END\t{n}\t{len(seen)}\n".encode("ascii"))
    return 0


def main(argv: list[str]) -> int:
    if len(argv) < 2:
        raise SystemExit("usage: text_build.py stem | score DOC_LIST | extract DOC_LIST")
    if argv[1] == "stem" and len(argv) == 2:
        return stem()
    if argv[1] == "score" and len(argv) == 3:
        return score(Path(argv[2]))
    if argv[1] == "extract" and len(argv) == 3:
        return extract(Path(argv[2]))
    raise SystemExit("usage: text_build.py stem | score DOC_LIST | extract DOC_LIST")


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
