"""Read exact indexed 10-K paths and emit aggregate-safe Exhibit 21 flags."""

from __future__ import annotations

import argparse
import csv
import html
import re
import sys
import unicodedata
from pathlib import Path


EX21_SUFFIX = rb"(?:\.(?:[A-Z0-9][A-Z0-9_-]{0,63}(?:\([A-Z0-9_-]{1,32}\))*|\([A-Z0-9_-]{1,32}\)(?:\([A-Z0-9_-]{1,32}\))*))*\.?"
PAIR = re.compile(
    rb"<EX[-_ ]?21(?![0-9])(?P<suffix>" + EX21_SUFFIX + rb")\s*>(?P<body>.*?)"
    rb"</EX[-_ ]?21(?P=suffix)\s*>",
    re.I | re.S,
)
DOC = re.compile(rb"<DOCUMENT\b.*?</DOCUMENT>", re.I | re.S)
DOC_TYPE = re.compile(rb"<TYPE>\s*EX[-_ ]?21(?![0-9])" + EX21_SUFFIX + rb"(?=\s|<|$)", re.I)
DOC_TEXT = re.compile(rb"<TEXT>(.*?)(?:</TEXT>|</DOCUMENT>)", re.I | re.S)
GROSS_SIZE = re.compile(rb"<GROSSFILESIZE>\s*([0-9]+)", re.I)


def bytes_text(value: bytes) -> str:
    try:
        text = value.decode("utf-8")
    except UnicodeDecodeError:
        text = value.decode("latin-1")
    text = html.unescape(text)
    text = re.sub(r"<[^>]{1,2048}>", " ", text)
    return unicodedata.normalize("NFKD", text).upper()


def explicit_none(body: bytes) -> bool:
    value = normalized(bytes_text(body))
    return value in {"NONE", "NO SUBSIDIARIES", "NO SUBSIDIARY", "SUBSIDIARIES NONE", "SUBSIDIARY NONE"}


def normalized(value: str) -> str:
    value = html.unescape(value).upper()
    value = unicodedata.normalize("NFKD", value).replace("&", " AND ")
    return re.sub(r"[^A-Z0-9]+", " ", value).strip()


def token_pattern(term: str) -> re.Pattern[str]:
    return re.compile(r"(?<![A-Z0-9])" + re.escape(term) + r"(?![A-Z0-9])")


def find_literal(body: str, label: str) -> bool:
    """Exact printed label: punctuation is retained and the phrase stays on one line."""
    pattern = re.compile(r"(?<![A-Z0-9])" + re.escape(label.strip()) + r"(?![A-Z0-9])", re.I)
    for match in pattern.finditer(body):
        left = body[max(0, match.start() - 30) : match.start()].upper()
        right = body[match.end() : match.end() + 30].upper()
        phrase = match.group(0).upper()
        if phrase == "JERSEY" and re.search(r"NEW\s+$", left):
            continue
        if phrase == "IRELAND" and re.search(r"NORTHERN\s+$", left):
            continue
        if phrase == "SAMOA" and re.search(r"AMERICAN\s+$", left):
            continue
        if phrase == "VIRGIN ISLANDS" and re.search(r"(?:BRITISH|U\.?S\.?)\s+$", left):
            continue
        if phrase == "DOMINICA" and re.match(r"\s+REPUBLIC\b", right):
            continue
        return True
    return False


def canonical_labels(table_path: Path) -> tuple[list[tuple[str, str]], dict[str, str]]:
    with table_path.open("r", encoding="utf-8-sig", newline="") as stream:
        reader = csv.DictReader(stream)
        fields = set(reader.fieldnames or ())
        if not {"label", "source_column", "source_row"} <= fields:
            raise ValueError("Table 1 input lacks its source-coordinate fields")
        rows = [row for row in reader if row.get("label", "").strip()]

    literal_rows: list[tuple[str, str]] = []
    broad_map: dict[str, str] = {}
    for row in rows:
        label = row["label"].strip()
        key = f"{row['source_column'].strip()}:{row['source_row'].strip()}"
        folded = normalized(label)
        if folded in {"MACAO", "MACAU"}:
            canonical = "TABLE1:MACAO_MACAU"
        elif folded == "GUERNSEY AND ALDERNEY":
            canonical = "TABLE1:GUERNSEY_ALDERNEY"
        else:
            canonical = key
        literal_rows.append((label, canonical))
        broad_map[folded] = canonical

    def source_code(*names: str) -> str:
        for name in names:
            if normalized(name) in broad_map:
                return broad_map[normalized(name)]
        return "TABLE1:UNMAPPED_ALIAS"

    aliases = {
        "ST KITTS AND NEVIS": source_code("Kitts and Nevis"),
        "SAINT KITTS AND NEVIS": source_code("Kitts and Nevis"),
        "SAINT LUCIA": source_code("St. Lucia"),
        "ST LUCIA": source_code("St. Lucia"),
        "SAINT VINCENT AND THE GRENADINES": source_code("St. Vincent and the Grenadines"),
        "U S VIRGIN ISLANDS": source_code("U.S. Virgin Islands"),
        "US VIRGIN ISLANDS": source_code("U.S. Virgin Islands"),
        "BRITISH VIRGIN ISLANDS": source_code("British Virgin Islands"),
        "BVI": source_code("British Virgin Islands"),
        "VIRGIN ISLANDS": "TABLE1:VIRGIN_ISLANDS_UNSPECIFIED",
        "GUERNSEY": "TABLE1:GUERNSEY",
        "ALDERNEY": "TABLE1:ALDERNEY",
        "AMERICAN SAMOA": "NONHAVEN:AMERICAN_SAMOA",
    }
    for alias, canonical in aliases.items():
        broad_map[alias] = canonical
    return literal_rows, broad_map


def broad_matches(body: str, mapping: dict[str, str]) -> set[str]:
    norm = normalized(body)
    hits: set[str] = set()
    terms = sorted(mapping, key=lambda term: (-len(term.split()), -len(term), term))
    for term in terms:
        if not term:
            continue
        for match in token_pattern(term).finditer(norm):
            left = norm[max(0, match.start() - 35) : match.start()]
            right = norm[match.end() : match.end() + 35]
            if term == "JERSEY" and re.search(r"NEW\s+$", left):
                continue
            if term == "IRELAND" and re.search(r"NORTHERN\s+$", left):
                continue
            if term == "SAMOA" and re.search(r"AMERICAN\s+$", left):
                continue
            if term == "VIRGIN ISLANDS" and re.search(r"(?:BRITISH|US|U S)\s+$", left):
                continue
            if term == "DOMINICA" and re.match(r"\s+REPUBLIC\b", right):
                continue
            hits.add(mapping[term])
            break
    return hits


def table1_counts(body: str, literal_rows: list[tuple[str, str]], broad_map: dict[str, str]) -> tuple[int, int, int, int]:
    literal_hits = {canonical for label, canonical in literal_rows if find_literal(body, label)}
    broad_hits = {x for x in broad_matches(body, broad_map) if not x.startswith("NONHAVEN:")}
    if "TABLE1:GUERNSEY_ALDERNEY" in broad_hits:
        broad_hits.discard("TABLE1:GUERNSEY_ALDERNEY")
        broad_hits.update({"TABLE1:GUERNSEY", "TABLE1:ALDERNEY"})
    norm = normalized(body)
    nj = len(re.findall(r"(?<![A-Z0-9])NEW\s+JERSEY(?![A-Z0-9])", norm))
    crossline = 0
    line_text = re.sub(r"[^A-Z0-9\r\n]+", " ", body.upper())
    for label, _ in literal_rows:
        words = normalized(label).split()
        if len(words) < 2:
            continue
        pattern = re.compile(r"(?<![A-Z0-9])" + r"[ \t\r\n]+".join(map(re.escape, words)) + r"(?![A-Z0-9])")
        crossline += sum("\n" in match.group(0) or "\r" in match.group(0) for match in pattern.finditer(line_text))
    return len(literal_hits), len(broad_hits), nj, crossline


def lm_bodies(path: Path) -> tuple[bytes, list[bytes], int | None]:
    raw = path.read_bytes()
    gross = GROSS_SIZE.search(raw[:8192])
    bodies = [m.group("body").strip() for m in PAIR.finditer(raw) if m.group("body").strip()]
    return raw, bodies, int(gross.group(1)) if gross else None


def raw_bodies(path: Path) -> tuple[bytes, list[bytes], int | None]:
    raw = path.read_bytes()
    gross = GROSS_SIZE.search(raw[:8192])
    bodies = []
    for match in DOC.finditer(raw):
        block = match.group(0)
        if not DOC_TYPE.search(block[:2048]):
            continue
        text = DOC_TEXT.search(block)
        if text and text.group(1).strip():
            bodies.append(text.group(1).strip())
    return raw, bodies, int(gross.group(1)) if gross else None


def identity_check(raw: bytes, row: dict[str, str]) -> tuple[bool, int]:
    upper = raw.upper()
    header_end = upper.find(b"</SEC-HEADER>")
    if header_end < 0:
        header_end = upper.find(b"</HEADER>")
    header = upper[: header_end + 20 if header_end >= 0 else min(len(raw), 131072)]
    def values(label: str) -> list[str]:
        tag = re.sub(r"[^A-Z0-9]", r"[- ]*", label)
        tag_bytes = tag.encode("ascii")
        found = re.findall(rb"<\s*" + tag_bytes + rb"\s*>\s*([^\r\n<]+)", header, re.I)
        found += re.findall(rb"(?im)^\s*" + re.escape(label.encode("ascii")) + rb"\s*:\s*([^\r\n<]+)", header)
        return [x.decode("ascii", "ignore").strip().upper() for x in found if x.strip()]

    accession_values = values("ACCESSION NUMBER")
    cik_values = values("CENTRAL INDEX KEY") + values("CIK")
    form_values = values("CONFORMED SUBMISSION TYPE") + values("FORM TYPE") + values("SUBMISSION TYPE")
    period_values = values("CONFORMED PERIOD OF REPORT") + values("PERIOD OF REPORT")
    accession = row["accession"].strip().upper().replace("-", "")
    cik = str(int(row["cik10"].strip()))
    form = row["form"].strip().upper()
    rdate = re.sub(r"\D", "", row["rdate"].strip())
    norm_ciks = {re.sub(r"\D", "", x).lstrip("0") or "0" for x in cik_values}
    normalized_accessions = {re.sub(r"\D", "", x) for x in accession_values}
    normalized_periods = {re.sub(r"\D", "", x) for x in period_values}
    ok = (
        accession in normalized_accessions
        and cik in norm_ciks
        and form in {x.strip() for x in form_values}
        and rdate in normalized_periods
        and len(norm_ciks) == 1
    )
    return ok, len(norm_ciks)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--manifest", type=Path)
    parser.add_argument("--table1", type=Path)
    parser.add_argument("--output", type=Path)
    parser.add_argument("--smoke", action="store_true")
    args = parser.parse_args()
    if args.smoke:
        print("PYTHON_PIPE_OK")
        return 0
    if not args.manifest or not args.table1 or not args.output:
        parser.error("manifest, table1 and output are required")

    literal_rows, broad_map = canonical_labels(args.table1)
    with args.manifest.open("r", encoding="utf-8-sig", newline="") as stream:
        manifest_rows = list(csv.DictReader(stream, delimiter="\t"))
    required = {"gvkey", "fyear", "cik10", "accession", "form", "rdate", "fsize", "lm_path", "raw_path"}
    if not manifest_rows or not required <= set(manifest_rows[0]):
        raise ValueError("Manifest header is incomplete or empty")

    counters = {
        "indexed": len(manifest_rows), "usable": 0, "lm": 0, "raw": 0,
        "explicit_none": 0,
        "missing": 0, "identity_fail": 0, "multiple_cik": 0, "unreadable": 0,
        "gross_match": 0, "gross_checked": 0,
        "literal_positive": 0, "broad_positive": 0, "new_jersey_mentions": 0,
        "crossline_mentions": 0,
    }
    output_rows = []
    seen = set()
    for row in manifest_rows:
        key = (row["cik10"].strip(), row["accession"].strip(), row["rdate"].strip())
        if key in seen:
            raise ValueError("Manifest repeats a filing key")
        seen.add(key)
        source, bodies, gross, raw = "missing", [], None, b""
        body_status = "usable"
        identity_failed = False
        unreadable = False
        lm_path, raw_path = Path(row["lm_path"]), Path(row["raw_path"])
        for candidate, mode, extractor in (
            (lm_path, "lm", lm_bodies),
            (raw_path, "raw", raw_bodies),
        ):
            if not candidate.is_file() or candidate.is_symlink():
                continue
            try:
                candidate_raw, candidate_bodies, candidate_gross = extractor(candidate)
            except OSError:
                unreadable = True
                continue
            if not candidate_bodies:
                continue
            header_ok, header_ciks = identity_check(candidate_raw, row)
            if not header_ok:
                identity_failed = True
                counters["multiple_cik"] += int(header_ciks > 1)
                continue
            long_bodies = [body for body in candidate_bodies if len(body) > 100]
            short_bodies = [body for body in candidate_bodies if 0 < len(body) <= 100]
            none_only = not long_bodies and bool(short_bodies) and all(explicit_none(body) for body in short_bodies)
            if not long_bodies and not none_only:
                continue
            source, raw, bodies, gross = mode, candidate_raw, long_bodies or short_bodies, candidate_gross
            body_status = "explicit_none" if none_only else "usable"
            break
        if not bodies:
            status = "unreadable" if unreadable else "identity_mismatch" if identity_failed else "missing"
            counters["unreadable"] += int(status == "unreadable")
            counters["identity_fail"] += int(status == "identity_mismatch")
            counters["missing"] += int(status == "missing")
            output_rows.append({
                "gvkey": row["gvkey"], "fyear": row["fyear"], "cik10": row["cik10"],
                "accession": row["accession"], "rdate": row["rdate"], "text_ok": 0,
                "text_status": status, "source": "missing", "haven_lit": "", "haven_broad": "",
                "nlisted_lit": "", "nlisted_broad": "", "nj_hits": 0, "crossline_hits": 0,
            })
            continue
        size_text = row["fsize"].strip()
        expected_size = None if size_text in {"", ".", "NA"} else int(float(size_text))
        if gross is not None and expected_size is not None:
            counters["gross_checked"] += 1
            counters["gross_match"] += int(gross == expected_size)
        body = bytes_text(b"\n".join(bodies))
        nl, nb, nj, cx = table1_counts(body, literal_rows, broad_map) if body_status == "usable" else (0, 0, 0, 0)
        counters["usable"] += 1
        counters["explicit_none"] += int(body_status == "explicit_none")
        counters[source] += 1
        counters["literal_positive"] += int(nl > 0)
        counters["broad_positive"] += int(nb > 0)
        counters["new_jersey_mentions"] += nj
        counters["crossline_mentions"] += cx
        output_rows.append({
            "gvkey": row["gvkey"], "fyear": row["fyear"], "cik10": row["cik10"],
            "accession": row["accession"], "rdate": row["rdate"], "text_ok": 1,
            "text_status": body_status, "source": source, "haven_lit": int(nl > 0), "haven_broad": int(nb > 0),
            "nlisted_lit": nl, "nlisted_broad": nb, "nj_hits": nj, "crossline_hits": cx,
        })

    args.output.parent.mkdir(parents=True, exist_ok=True)
    fields = list(output_rows[0])
    with args.output.open("w", encoding="utf-8", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=fields, delimiter="\t", lineterminator="\n")
        writer.writeheader()
        writer.writerows(output_rows)
    print("INDEXED", counters["indexed"], "USABLE", counters["usable"], "LM", counters["lm"],
          "RAW", counters["raw"], "MISSING", counters["missing"], "UNREADABLE", counters["unreadable"],
          "IDENTITY_FAILURE", counters["identity_fail"], "MULTI_CIK_FAILURE", counters["multiple_cik"])
    print("GROSS_SIZE_MATCH", counters["gross_match"], "OF", counters["gross_checked"],
          "LITERAL_POSITIVE", counters["literal_positive"], "BROAD_POSITIVE", counters["broad_positive"])
    print("EXPLICIT_NONE", counters["explicit_none"])
    print("NEW_JERSEY_MENTIONS", counters["new_jersey_mentions"], "CROSSLINE_LABEL_MENTIONS", counters["crossline_mentions"])
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        print(f"parse_exhibits.py failed: {type(exc).__name__}: {exc}", file=sys.stderr)
        raise
