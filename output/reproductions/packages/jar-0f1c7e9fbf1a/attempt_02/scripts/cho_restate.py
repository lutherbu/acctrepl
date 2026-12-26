"""Read only assigned and indexed adoption-year segment disclosures.

The SAS build supplies the adopted BUSSEG segment amounts as numeric anchors.
This helper resolves the exact 10-K/10-K405 accession from the assigned frame,
checks the accession header, and extracts only comparative rows whose current
period numeric vectors uniquely reconcile to those anchors.
"""
from __future__ import annotations

import csv
import html
import os
import re
import sys
from collections import defaultdict, Counter
from datetime import date, datetime
from decimal import Decimal, InvalidOperation
from pathlib import Path

ACCESSION = re.compile(r"\b\d{10}-\d{2}-\d{6}\b")
NUM_TOKEN = re.compile(
    r"(?<![A-Z0-9.])(?:\([ ]*)?-?\$?\d[\d,]*(?:\.\d+)?[ ]*\)?"
    r"(?![A-Z0-9%])|(?<!\S)(?:--?)(?!\S)", re.I
)
YEAR_MIN, YEAR_MAX = 1989, 2000
METRICS = ("sales", "ops", "assets", "capx")
FIELD_CUES = {
    "sales": re.compile(r"REVENUE|SALES|TURNOVER", re.I),
    "ops": re.compile(r"PROFIT|INCOME|EARNING|MARGIN|EBIT|OPERATING\s+(?:RESULT|LOSS|PROFIT|INCOME)", re.I),
    "assets": re.compile(r"ASSETS", re.I),
    "capx": re.compile(r"CAPITAL\s+(?:EXPENDITURE|SPENDING)|EXPENDITURE|ADDITIONS", re.I),
}
SEGMENT_CUE = re.compile(r"SEGMENT|BUSINESS\s+(?:UNIT|GROUP|LINE)|REPORTABLE", re.I)


def parse_date(value: str) -> date | None:
    value = (value or "").strip()
    for fmt in ("%Y-%m-%d", "%Y%m%d", "%m/%d/%Y", "%d%b%Y"):
        try:
            return datetime.strptime(value[:10], fmt).date()
        except ValueError:
            pass
    return None


def exact_frame_rows(frame_path: Path) -> list[dict[str, str]]:
    with frame_path.open(encoding="utf-8-sig", newline="", errors="replace") as f:
        return list(csv.DictReader(f))


def choose_filing(candidates: list[dict[str, str]], frame: list[dict[str, str]]):
    indexed = []
    for c in candidates:
        cik = re.sub(r"\D", "", c["cik"]).lstrip("0") or "0"
        datadate = parse_date(c["datadate"])
        if not datadate:
            continue
        adopt = int(c["adopt_year"])
        possible = []
        for row in frame:
            rcik = re.sub(r"\D", "", row.get("cik", "")).lstrip("0") or "0"
            form = (row.get("form") or "").strip().upper()
            filed = parse_date(row.get("filing_date", ""))
            if (rcik == cik and form in {"10-K", "10-K405"} and filed
                    and filed.year in (adopt, adopt + 1)
                    and 0 <= (filed - datadate).days <= 180):
                accession = (row.get("accession") or "").strip()
                if ACCESSION.fullmatch(accession):
                    possible.append((filed, accession, form, cik))
        unique = {(x[1], x[2]) for x in possible}
        if len(unique) == 1:
            filed, accession, form, cik = sorted(possible, key=lambda x: (x[0], x[1], x[2]))[0]
            indexed.append((c, filed, accession, form, cik))
    return indexed


def locate_file(root: Path, filed: date, form: str, cik: str, accession: str) -> Path:
    quarter = (filed.month - 1) // 3 + 1
    return (root / str(filed.year) / f"QTR{quarter}" /
            f"{filed:%Y%m%d}_{form}_edgar_data_{int(cik)}_{accession}.txt")


def amount(token: str) -> Decimal:
    value = token.strip().replace(",", "").replace("$", "").replace(" ", "")
    if value in {"-", "--"}:
        return Decimal(0)
    if value.startswith("(") and value.endswith(")"):
        return -abs(Decimal(value[1:-1]))
    return Decimal(value)


def tokens(line: str):
    if len(line) > 340 or not re.search(r"\d", line):
        return None
    found = [m.group(0).strip() for m in NUM_TOKEN.finditer(line)]
    if not 2 <= len(found) <= 24:
        return None
    try:
        return [amount(x) for x in found]
    except (InvalidOperation, ValueError):
        return None


def year_header(values: list[Decimal], adopt: int) -> bool:
    if not values or len(set(values)) != len(values):
        return False
    if any(x != x.to_integral_value() or not YEAR_MIN <= int(x) <= YEAR_MAX for x in values):
        return False
    years = {int(x) for x in values}
    return adopt in years and (adopt - 1) in years


def metric_vectors(lines: list[str], header_i: int, header: list[Decimal], targets: list[Decimal],
                   metric: str, scale: Decimal, adopt: int):
    """Return one unambiguous segment vector of comparative values per prior year."""
    current_col = header.index(Decimal(adopt))
    prior_years = [y for y in (adopt - 1, adopt - 2) if Decimal(y) in header]
    if (not prior_years or len(set(targets)) != len(targets) or any(v is None for v in targets)
            or any(abs(v) < Decimal("0.01") for v in targets)):
        return None
    # A row's current-year value must be a unique adopted BUSSEG amount.
    anchor = {v * scale: i for i, v in enumerate(targets)}
    if len(anchor) != len(targets):
        return None
    candidates = []
    for row_i in range(header_i + 1, min(len(lines), header_i + 56)):
        row = tokens(lines[row_i])
        if row is None or len(row) != len(header) or max(abs(v) for v in row) == 0:
            continue
        idx = anchor.get(row[current_col])
        if idx is None:
            continue
        candidates.append((idx, row_i, row))
    by_seg: dict[int, list[tuple[int, list[Decimal]]]] = defaultdict(list)
    for idx, row_i, row in candidates:
        by_seg[idx].append((row_i, row))
    if set(by_seg) != set(range(len(targets))) or any(len(by_seg[i]) != 1 for i in range(len(targets))):
        return None
    ordered = sorted((by_seg[i][0][0], by_seg[i][0][1]) for i in range(len(targets)))
    lo, hi = ordered[0][0], ordered[-1][0]
    if hi - lo > len(targets) * 4 + 4:
        return None
    before = " ".join(lines[max(0, lo - 11):hi + 1])
    near = " ".join(lines[max(0, lo - 85):min(len(lines), hi + 20)])
    if not SEGMENT_CUE.search(near) or not FIELD_CUES[metric].search(before):
        return None
    result = {}
    for prior_year in prior_years:
        col = header.index(Decimal(prior_year))
        result[prior_year] = tuple(by_seg[i][0][1][col] / scale for i in range(len(targets)))
    return result


def extract_periods(lines: list[str], targets_by_metric: dict[str, list[Decimal]], adopt: int):
    headers = []
    for i, line in enumerate(lines):
        vals = tokens(line)
        if vals is not None and 2 <= len(vals) <= 4 and year_header(vals, adopt):
            headers.append((i, vals))
    metric_results: dict[str, dict[int, set[tuple[Decimal, ...]]]] = {
        metric: defaultdict(set) for metric in METRICS
    }
    tried = Counter()
    supported = Counter()
    for header_i, header in headers:
        for metric in METRICS:
            for scale in (Decimal(1), Decimal(1000)):
                tried[metric] += 1
                vectors = metric_vectors(lines, header_i, header, targets_by_metric[metric], metric, scale, adopt)
                if vectors:
                    supported[metric] += 1
                    for year, values in vectors.items():
                        metric_results[metric][year].add(values)
    out = {}
    for year in (adopt - 1, adopt - 2):
        if any(len(metric_results[m][year]) != 1 for m in METRICS):
            continue
        # Distinct matching disclosures must agree numerically; otherwise preserve the ambiguity.
        out[year] = {m: next(iter(metric_results[m][year])) for m in METRICS}
    return out, len(headers), tried, supported, metric_results


def main() -> int:
    if "--smoke" in sys.argv:
        print("OK")
        return 0
    attempt = Path.cwd()
    candidate_path = attempt / "data" / "cho_adoption_candidates.csv"
    output_path = attempt / "data" / "cho_restate.csv"
    frame = exact_frame_rows(Path(os.environ["ACCTREPL_INPUT_9"]))
    root = Path(os.environ["ACCTREPL_LM10X"])
    with candidate_path.open(encoding="utf-8-sig", newline="") as f:
        raw = list(csv.DictReader(f))
    groups: dict[tuple[str, int], list[dict[str, str]]] = defaultdict(list)
    for row in raw:
        groups[(row["gvkey"].strip(), int(row["adopt_year"]))].append(row)
    resolved = []
    for key, candidates in groups.items():
        firm = candidates[0]
        if any(r["cik"].strip() != firm["cik"].strip() or r["datadate"] != firm["datadate"] for r in candidates):
            continue
        resolved.extend(choose_filing([firm], frame))
    output = []
    readable = header_total = usable_firms = usable_periods = 0
    failure = Counter()
    metric_support = Counter()
    metric_vectors = Counter()
    for firm, filed, accession, form, cik in resolved:
        path = locate_file(root, filed, form, cik, accession)
        if not path.is_file():
            failure["indexed_path_absent"] += 1
            continue
        text = html.unescape(path.read_text(encoding="latin-1", errors="replace"))
        if accession.replace("-", "") not in re.sub(r"\D", "", text[:32768]):
            failure["accession_header_mismatch"] += 1
            continue
        readable += 1
        lines = text.upper().replace("\r", "").splitlines()
        firm_rows = groups[(firm["gvkey"].strip(), int(firm["adopt_year"]))]
        targets = {metric: [Decimal(r["seg_" + metric]) if r.get("seg_" + metric, "").strip() else None
                           for r in firm_rows] for metric in METRICS}
        periods, nheaders, tried, supported, vectors = extract_periods(
            lines, targets, int(firm["adopt_year"]))
        header_total += nheaders
        for metric in METRICS:
            metric_support[metric] += supported[metric]
            metric_vectors[metric] += sum(bool(vectors[metric][year]) for year in
                                          (int(firm["adopt_year"]) - 1, int(firm["adopt_year"]) - 2))
        if nheaders == 0:
            failure["no_numeric_year_header"] += 1
        for year in (int(firm["adopt_year"]) - 1, int(firm["adopt_year"]) - 2):
            if year not in periods:
                failure["no_complete_unique_segment_vector"] += 1
                continue
            values = periods[year]
            for index, segment in enumerate(firm_rows):
                output.append({
                    "gvkey": firm["gvkey"].strip(), "adopt_year": firm["adopt_year"],
                    "period_year": year, "sid": segment["sid"], "sic": segment["sic"],
                    "segment_name": segment["segment_name"],
                    "sales": str(values["sales"][index]), "ops": str(values["ops"][index]),
                    "assets": str(values["assets"][index]), "capx": str(values["capx"][index]),
                    "accession": accession,
                })
            usable_periods += 1
        if any(int(r["adopt_year"]) - 1 in periods for r in firm_rows):
            usable_firms += 1
    fields = ["gvkey", "adopt_year", "period_year", "sid", "sic", "segment_name",
              "sales", "ops", "assets", "capx", "accession"]
    with output_path.open("w", encoding="utf-8", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=fields)
        writer.writeheader()
        writer.writerows(output)
    print(f"Restatement groups: {len(groups)}; unique dated filings: {len(resolved)}; "
          f"readable headers: {readable}; numeric year-header blocks: {header_total}; "
          f"reconciled segment-vector firms: {usable_firms}; matched pre-year periods: {usable_periods}; "
          f"matched pre-year rows: {len(output)}; metric table matches: "
          f"sales={metric_support['sales']}, ops={metric_support['ops']}, "
          f"assets={metric_support['assets']}, capx={metric_support['capx']}; "
          f"metric period vectors: sales={metric_vectors['sales']}, ops={metric_vectors['ops']}, "
          f"assets={metric_vectors['assets']}, capx={metric_vectors['capx']}; parser failures: "
          f"no_path={failure['indexed_path_absent']}, header={failure['accession_header_mismatch']}, "
          f"no_numeric_year_header={failure['no_numeric_year_header']}, "
          f"unsupported_or_ambiguous_period={failure['no_complete_unique_segment_vector']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
