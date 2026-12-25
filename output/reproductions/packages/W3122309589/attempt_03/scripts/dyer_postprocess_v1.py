"""Add disclosure-number and excess-repeat measures to verified Dyer text rows.

This is a separate post-processing stage. It never cleans filings, launches NER,
or recomputes phrase measures. The number parser is an implementation of the
published Appendix C rules in Blankespoor (2019), not the original Perl code.
"""

from __future__ import annotations

import argparse
import csv
from collections import Counter
from concurrent.futures import FIRST_COMPLETED, ProcessPoolExecutor, wait
from datetime import datetime, timezone
import hashlib
import importlib.util
import json
import math
import os
from pathlib import Path
import re
import statistics
import sys
import time
from typing import Any, Iterable


ATTEMPT = Path(__file__).resolve().parents[1]
PROJECT_ROOT = None


def find_project_root(start: Path) -> Path:
    for parent in (start, *start.parents):
        if ((parent / "scripts" / "prepared_reproduction.py").is_file() and
                (parent / "scripts" / "reproduction_runs.py").is_file()):
            return parent
    raise RuntimeError("Could not locate the project runner from this attempt")


PROJECT_ROOT = find_project_root(ATTEMPT)
sys.path.insert(0, str(PROJECT_ROOT))
from scripts import prepared_reproduction  # noqa: E402
EXPECTED_MANIFEST_SHA256 = "fb9ea72c171051d667848e98fc060404b548e6c1a259e178af01cd2387c2c34e"
PORTABLE_MANIFEST_SHA256 = "17a2560b9d5e64b0bfcef50a81338d354cf885527c3ce34f5d33ef66c6b95c9d"
EXPECTED_METRICS_SHA256 = "8a78731341f5b82a44a3c001b3257b66776a647a24d1ec500b396fe20f2ffe9f"
EXPECTED_METRICS_RECEIPT_SHA256 = "e6248e3dd62b4adc4abeebd93fe1c3ca984fd205cad396cf33358da2712ff752"
EXPECTED_FIRST_PASS_HELPER_SHA256 = "a32e7da34489617a09e1cf958c52836f69a93a9a47414681ac20c1751e00c8cb"
EXPECTED_NER_HELPER_SHA256 = "3f606de0525f7aadfdaf71cd78fad9eaab764c200cfd34c7fcef28f91df99f47"

TOKEN_RE = re.compile(r"(?u)[^\W_]+(?:[’'-][^\W_]+)*")
SENTENCE_RE = re.compile(r"(?<=[.!?])(?:[\"'”’\)\]]*)\s+(?=[A-Z0-9(\"'“])")

# Original frozen numeric approximation, retained only as an integrity check.
LEGACY_NUMBER_RE = re.compile(r"(?<![\w])(?:\d{1,4}(?:[.,/\-]\d{1,4})+|\d+(?:,\d{3})*(?:\.\d+)?%?)(?![\w])")
LEGACY_DATE_RE = re.compile(r"\b(?:\d{1,2}[/-]\d{1,2}[/-]\d{2,4}|(?:19|20)\d{2})\b")
LEGACY_ITEM_RE = re.compile(r"\b(?:item|section|part|note)\s+\d+(?:\.\d+)?[a-z]?\b", re.I)

BASE_NUMBER = r"(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d+)?%?"
INFORMATIVE_NUMBER_RE = re.compile(
    rf"(?<![\w,]){BASE_NUMBER}(?:[ \t]*(?:/|:|-for-)[ \t]*{BASE_NUMBER})?(?![\w]|,\d)",
    re.I,
)
NUMERIC_DATE_RE = re.compile(
    r"(?<!\d)(?:\d{4}[-/]\d{1,2}[-/]\d{1,2}|\d{1,2}[-/]\d{1,2}[-/]\d{2,4})(?!\d)"
)
MONTH = (
    r"(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|jun(?:e)?|"
    r"jul(?:y)?|aug(?:ust)?|sep(?:tember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)"
)
MONTH_DATE_RE = re.compile(
    rf"\b{MONTH}\s+\d{{1,2}}(?:st|nd|rd|th)?(?:,?\s+)\d{{2,4}}\b|"
    rf"\b\d{{1,2}}(?:st|nd|rd|th)?\s+{MONTH}(?:,?\s+)\d{{2,4}}\b",
    re.I,
)
MONTH_DAY_RE = re.compile(
    rf"\b{MONTH}\s+\d{{1,2}}(?:st|nd|rd|th)?\b|\b\d{{1,2}}(?:st|nd|rd|th)?\s+{MONTH}\b",
    re.I,
)
REFERENCE_RE = re.compile(
    r"\b(?:items?|sections?|parts?|notes?)\s+(?:no\.?\s*)?\d+(?:\.\d+)?[a-z]?(?:\([a-z]\))?"
    r"(?:\s*(?:,\s*and|,|\band\b|&|/|through|to|[-–])\s*\d+(?:\.\d+)?[a-z]?(?:\([a-z]\))?)*\b|"
    r"\b(?:form\s*)?10\s*-\s*k\b",
    re.I,
)
LIST_MARK_RE = re.compile(r"(?<![\w])(?:\(\s*\d+\s*\)|\d+\s*[).])(?=\s|$)")
LEVEL_RE = re.compile(
    r"\blevels?\s+\d+(?:\s*(?:[,/]|\band\b)\s*(?:levels?\s*)?\d+)*\b",
    re.I,
)
RANGE_RE = re.compile(
    r"\b(?:under|over|above|below|within|up\s+to|less\s+than|more\s+than)\s+"
    r"\d+(?:,\d{3})*(?:\.\d+)?(?:\s*(?:to|through|[-–])\s*\d+(?:,\d{3})*(?:\.\d+)?)?"
    r"\s*(?:years?|months?|days?|weeks?|levels?)\b|"
    r"\b(?:from|between)\s+\d+(?:,\d{3})*(?:\.\d+)?\s*"
    r"(?:to|through|and|[-–])\s*\d+(?:,\d{3})*(?:\.\d+)?"
    r"\s*(?:years?|months?|days?|weeks?|levels?)\b",
    re.I,
)


def sha256_bytes(value: bytes) -> str:
    return hashlib.sha256(value).hexdigest()


def file_sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(4 * 1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def canonical_rows_sha(rows: Iterable[dict[str, Any]], fields: tuple[str, ...]) -> str:
    digest = hashlib.sha256()
    for row in rows:
        digest.update("\t".join(str(row.get(field, "")) for field in fields).encode("utf-8"))
        digest.update(b"\n")
    return digest.hexdigest()


def legacy_numeric_count(body: str) -> int:
    count = 0
    for line in body.splitlines():
        if LEGACY_ITEM_RE.search(line.casefold()):
            continue
        date_spans = [match.span() for match in LEGACY_DATE_RE.finditer(line)]
        for match in LEGACY_NUMBER_RE.finditer(line):
            if any(start <= match.start() and match.end() <= end for start, end in date_spans):
                continue
            raw = match.group(0)
            if raw.isdigit() and len(raw) == 4 and raw.startswith(("19", "20")):
                continue
            count += 1
    return count


def _list_marker_spans(text: str) -> list[tuple[int, int]]:
    markers: list[tuple[int, int, int, int]] = []
    for match in LIST_MARK_RE.finditer(text):
        raw = match.group(0)
        number_match = re.search(r"\d+", raw)
        assert number_match is not None
        markers.append((match.start(), match.end(), int(number_match.group(0)), match.start() - text.rfind("\n", 0, match.start()) - 1))

    keep: set[int] = set()
    for index, (start, _, _, _) in enumerate(markers):
        # A label at paragraph/line start is unambiguous. A mid-line marker also
        # needs whitespace after a clause delimiter; this avoids decimal tails
        # such as the "05." in "$0.05." and a ratio denominator in "1/2.".
        line_start = text.rfind("\n", 0, start) + 1
        line_prefix = text[line_start:start]
        if not line_prefix.strip():
            keep.add(index)
            continue
        cursor = start - 1
        while cursor >= 0 and text[cursor].isspace():
            cursor -= 1
        if cursor >= 0 and cursor < start - 1 and text[cursor] in ".!?;:":
            keep.add(index)

    # Mid-line enumerations are a label family when adjacent labels advance
    # consecutively and are separated by comma, conjunction, or semicolon.
    for left in range(len(markers) - 1):
        a_start, a_end, a_num, _ = markers[left]
        for right in range(left + 1, min(left + 5, len(markers))):
            b_start, _, b_num, _ = markers[right]
            if b_start - a_end > 300 or "\n" in text[a_end:b_start]:
                break
            between = text[a_end:b_start]
            if b_num == a_num + 1 and re.search(r",|;|\band\b", between, re.I):
                keep.update((left, right))
    return [markers[index][:2] for index in sorted(keep)]


def _merge_spans(spans: list[tuple[int, int]]) -> list[tuple[int, int]]:
    if not spans:
        return []
    merged: list[tuple[int, int]] = []
    for start, end in sorted(spans):
        if not merged or start > merged[-1][1]:
            merged.append((start, end))
        else:
            merged[-1] = (merged[-1][0], max(merged[-1][1], end))
    return merged


def informative_number_count(text: str) -> int:
    """Count candidate numbers after span-level reference/date/list/range filters."""
    excluded: list[tuple[int, int]] = []
    for pattern in (NUMERIC_DATE_RE, MONTH_DATE_RE, MONTH_DAY_RE, REFERENCE_RE, LEVEL_RE, RANGE_RE):
        excluded.extend(match.span() for match in pattern.finditer(text))
    excluded = _merge_spans(excluded + _list_marker_spans(text))

    count = 0
    exclusion_index = 0
    for match in INFORMATIVE_NUMBER_RE.finditer(text):
        span = match.span()
        while exclusion_index < len(excluded) and excluded[exclusion_index][1] <= span[0]:
            exclusion_index += 1
        if exclusion_index < len(excluded) and excluded[exclusion_index][0] < span[1]:
            continue
        raw = match.group(0)
        # Appendix C's ungrouped four-digit exclusion applies to all such integers,
        # not only calendar years. Grouped four-digit quantities remain eligible.
        if raw.isdigit() and len(raw) == 4:
            continue
        count += 1
    return count


def sentence_metrics(body: str) -> tuple[int, int, int]:
    sentences: list[tuple[str, int]] = []
    for paragraph in body.splitlines():
        for raw in SENTENCE_RE.split(paragraph):
            sentence = re.sub(r"\s+", " ", raw).strip()
            words = TOKEN_RE.findall(sentence)
            if words:
                sentences.append((sentence, len(words)))
    if not sentences:
        raise RuntimeError("Cleaned filing has no sentences")
    counts = Counter(sentence for sentence, _ in sentences)
    word_counts = {sentence: words for sentence, words in sentences}
    all_instances = sum(words for sentence, words in sentences if counts[sentence] > 1)
    excess_instances = sum(word_counts[sentence] * (multiplicity - 1)
                           for sentence, multiplicity in counts.items() if multiplicity > 1)
    total_words = sum(words for _, words in sentences)
    return total_words, all_instances, excess_instances


def read_verified_inputs(run_dir: Path, source_mode: str, cold_helper: Path | None,
                         candidate_roster: Path | None) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    metrics_path = run_dir / "metrics.csv"
    metrics_receipt_path = run_dir / "metrics_receipt.json"
    manifest_path = run_dir / "input_manifest.json"
    for path in (metrics_path, metrics_receipt_path, manifest_path):
        if path.is_symlink() or not path.is_file():
            raise RuntimeError(f"Required frozen first-pass input is not a regular file: {path.name}")

    metrics_digest = file_sha256(metrics_path)
    receipt_digest = file_sha256(metrics_receipt_path)
    receipt = json.loads(metrics_receipt_path.read_text(encoding="utf-8"))
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    expected_manifest = EXPECTED_MANIFEST_SHA256 if source_mode == "verified-cache" else PORTABLE_MANIFEST_SHA256
    if (manifest.get("manifest_sha256") != expected_manifest or manifest.get("rows") != 66523):
        raise RuntimeError("Normalized candidate manifest differs from the assigned text source mode")
    if source_mode == "verified-cache":
        if manifest.get("candidate_file_sha256") != "0b753fd2b1fae1fc70cd24e8bbd5a6b4e140abe4ebc94486889abf4d67aa5c18":
            raise RuntimeError("Verified-cache raw candidate roster hash differs from the assigned roster")
    elif source_mode == "cold":
        if candidate_roster is None or candidate_roster.is_symlink() or not candidate_roster.is_file():
            raise RuntimeError("Cold replay requires the current private financial roster")
        if manifest.get("candidate_file_sha256") != file_sha256(candidate_roster):
            raise RuntimeError("Cold manifest does not match the actual current financial roster bytes")
        prep = json.loads((ATTEMPT / "preparation.json").read_text(encoding="utf-8"))
        file_vars, _ = prepared_reproduction.file_resources(PROJECT_ROOT, prep)
        filing_roots = prepared_reproduction.filing_roots(PROJECT_ROOT, prep)
        lm_root = Path(filing_roots["ACCTREPL_LM10X"])
        spec = importlib.util.spec_from_file_location("dyer_text_portable_for_manifest", cold_helper)
        if spec is None or spec.loader is None:
            raise RuntimeError("Could not load the exact corrected cold text helper")
        text_module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(text_module)
        normalized_rows = text_module.read_manifest(candidate_roster, lm_root)
        normalized_sha = text_module.canonical_rows_sha(
            normalized_rows,
            ["doc_id", "cik", "accession", "filing_date", "period_date", "fyear", "gvkey", "source_path", "header_sha256"],
        )
        if len(normalized_rows) != 66523 or normalized_sha != PORTABLE_MANIFEST_SHA256:
            raise RuntimeError("Cold financial roster does not independently reproduce the portable keyed manifest")
    if receipt.get("candidate_manifest_sha256") != expected_manifest:
        raise RuntimeError("First-pass receipt refers to a different candidate manifest")
    if (not receipt.get("complete") or receipt.get("metrics_sha256") != metrics_digest or
            receipt.get("metrics_rows") != 66456):
        raise RuntimeError("First-pass receipt does not match the metric file and expected row count")

    if source_mode == "verified-cache":
        if (metrics_digest != EXPECTED_METRICS_SHA256 or
                receipt_digest != EXPECTED_METRICS_RECEIPT_SHA256 or
                receipt.get("label") != "dyer_main_v1" or
                receipt.get("python_sha256") != EXPECTED_FIRST_PASS_HELPER_SHA256 or
                receipt.get("java_sha256") != EXPECTED_NER_HELPER_SHA256):
            raise RuntimeError("Frozen first-pass cache differs from the independently verified source hashes")
    elif source_mode == "cold":
        if cold_helper is None or not cold_helper.is_file() or cold_helper.is_symlink():
            raise RuntimeError("Cold replay requires the exact executable text helper path")
        if (receipt.get("python_sha256") != file_sha256(cold_helper) or
                receipt.get("java_sha256") != EXPECTED_NER_HELPER_SHA256):
            raise RuntimeError("Cold text receipt does not match the supplied corrected helper")
    else:
        raise RuntimeError("Unknown text source mode")

    rows: list[dict[str, Any]] = []
    with metrics_path.open("r", encoding="utf-8-sig", newline="") as stream:
        reader = csv.DictReader(stream)
        required = {
            "doc_id",
            "gvkey",
            "fyear",
            "word_count",
            "redundant_words",
            "informative_numbers",
            "hard_info_mix",
            "clean_sha256",
            "source_sha256",
        }
        if not reader.fieldnames or not required.issubset(reader.fieldnames):
            raise RuntimeError("Frozen metrics file is missing required keyed text fields")
        for item in reader:
            item["fyear"] = int(item["fyear"])
            item["word_count"] = int(item["word_count"])
            item["redundant_words"] = int(item["redundant_words"])
            item["informative_numbers"] = int(item["informative_numbers"])
            item["_hard_info_mix"] = float(item["hard_info_mix"])
            rows.append(item)
    if len(rows) != 66456 or len({row["doc_id"] for row in rows}) != len(rows):
        raise RuntimeError("Frozen metrics rows are incomplete or repeat a document key")
    if any(row["fyear"] < 1995 or row["fyear"] > 2013 for row in rows):
        raise RuntimeError("Frozen metrics include an unexpected fiscal year")

    rows_by_year: dict[int, list[dict[str, Any]]] = {}
    for row in rows:
        rows_by_year.setdefault(row["fyear"], []).append(row)
    if set(rows_by_year) != set(range(1995, 2014)):
        raise RuntimeError("Frozen metrics do not cover the complete lag and study period")

    clean_receipts: dict[int, dict[str, Any]] = {}
    clean_receipt_hashes: dict[str, str] = {}
    total_clean_receipt_rows = 0
    for year, year_rows in sorted(rows_by_year.items()):
        receipt_path = run_dir / "clean_receipts" / f"fy{year}.json"
        if receipt_path.is_symlink() or not receipt_path.is_file():
            raise RuntimeError(f"Missing clean receipt for FY{year}")
        year_receipt = json.loads(receipt_path.read_text(encoding="utf-8"))
        clean_receipt_hashes[str(year)] = file_sha256(receipt_path)
        if (not year_receipt.get("complete") or year_receipt.get("fyear") != year or
                year_receipt.get("python_sha256") != receipt.get("python_sha256")):
            raise RuntimeError(f"Incomplete clean receipt for FY{year}")
        docs = year_receipt.get("documents", {})
        if year_receipt.get("rows") != len(docs):
            raise RuntimeError(f"Clean receipt row count differs from its keyed documents for FY{year}")
        total_clean_receipt_rows += len(docs)
        metric_ids = {row["doc_id"] for row in year_rows}
        if not metric_ids.issubset(docs):
            raise RuntimeError(f"Clean receipt omits one or more kept metric keys for FY{year}")
        excluded_ids = set(docs) - metric_ids
        if any(int(docs[key].get("word_count", 0)) >= 3000 for key in excluded_ids):
            raise RuntimeError(f"A cleaned document above the 3,000-word eligibility threshold is absent from FY{year} metrics")
        for row in year_rows:
            clean = docs[row["doc_id"]]
            same = (
                clean.get("clean_sha256") == row["clean_sha256"] and
                clean.get("source_sha256") == row["source_sha256"] and
                int(clean.get("word_count", -1)) == row["word_count"] and
                int(clean.get("redundant_words", -1)) == row["redundant_words"] and
                int(clean.get("informative_numbers", -1)) == row["informative_numbers"] and
                math.isclose(float(clean.get("hard_info_mix", float("nan"))), row["_hard_info_mix"],
                             rel_tol=1e-12, abs_tol=1e-12) and
                row["word_count"] >= 3000
            )
            if not same:
                raise RuntimeError(f"Metric row is inconsistent with its FY{year} clean receipt")
        clean_receipts[year] = year_receipt
    if total_clean_receipt_rows != manifest["rows"]:
        raise RuntimeError("Year-level clean receipts do not cover the exact candidate manifest")

    provenance = {
        "source_mode": source_mode,
        "metrics_sha256": metrics_digest,
        "metrics_receipt_sha256": receipt_digest,
        "candidate_manifest_sha256": manifest["manifest_sha256"],
        "candidate_file_sha256": manifest.get("candidate_file_sha256"),
        "metrics_rows": len(rows),
        "clean_receipt_sha256_by_fyear": clean_receipt_hashes,
        "clean_receipt_documents": total_clean_receipt_rows,
        "text_screened_metric_rows": len(rows),
        "text_helper_sha256": receipt.get("python_sha256"),
        "ner_helper_sha256": receipt.get("java_sha256"),
    }
    return rows, provenance


def process_one(payload: tuple[str, str, str, int, int, int, int]) -> dict[str, Any]:
    doc_id, path_text, expected_clean_sha, year, expected_words, expected_redundant, expected_legacy_numbers = payload
    path = Path(path_text)
    if path.is_symlink() or not path.is_file():
        raise RuntimeError(f"Cleaned filing is absent or not a regular file for key {doc_id}")
    raw = path.read_bytes()
    digest = sha256_bytes(raw)
    if digest != expected_clean_sha:
        raise RuntimeError(f"Cleaned filing digest differs from its frozen receipt for key {doc_id}")
    body = raw.decode("utf-8", errors="strict")
    legacy_numbers = legacy_numeric_count(body)
    words, redundant_all, redundant_excess = sentence_metrics(body)
    if words != expected_words:
        raise RuntimeError(f"Frozen word count does not reconcile for key {doc_id}")
    if redundant_all != expected_redundant:
        raise RuntimeError(f"All-instance redundancy does not reconcile for key {doc_id}")
    if legacy_numbers != expected_legacy_numbers:
        raise RuntimeError(f"Frozen numeric count does not reconcile for key {doc_id}")
    informative = informative_number_count(body)
    return {
        "doc_id": doc_id,
        "fyear": year,
        "clean_sha256_verified": digest,
        "recomputed_word_count": words,
        "redundant_words_all_verified": redundant_all,
        "redundant_words_excess": redundant_excess,
        "informative_numbers_revised": informative,
        "hard_info_mix_revised": 1000.0 * informative / words,
    }


def bounded_process(pool: ProcessPoolExecutor, payloads: Iterable[tuple[str, str, str, int, int, int, int]],
                    max_pending: int):
    iterator = iter(payloads)
    pending = set()
    for _ in range(max_pending):
        try:
            pending.add(pool.submit(process_one, next(iterator)))
        except StopIteration:
            break
    while pending:
        complete, pending = wait(pending, return_when=FIRST_COMPLETED)
        for future in complete:
            yield future.result()
            try:
                pending.add(pool.submit(process_one, next(iterator)))
            except StopIteration:
                pass


def enrich_row(row: dict[str, Any], measured: dict[str, Any]) -> dict[str, Any]:
    out = {key: value for key, value in row.items() if not key.startswith("_")}
    all_words = int(measured["redundant_words_all_verified"])
    excess = int(measured["redundant_words_excess"])
    out.update({
        "informative_numbers_revised": int(measured["informative_numbers_revised"]),
        "hard_info_mix_revised": f"{float(measured['hard_info_mix_revised']):.17g}",
        "redundant_words_excess": excess,
        "ln_redundant_words_all": f"{math.log(all_words):.17g}" if all_words > 0 else "",
        "ln1p_redundant_words_all": f"{math.log1p(all_words):.17g}",
        "ln_redundant_words_excess": f"{math.log(excess):.17g}" if excess > 0 else "",
        "ln1p_redundant_words_excess": f"{math.log1p(excess):.17g}",
    })
    return out


def output_fields(rows: list[dict[str, Any]]) -> list[str]:
    fields = [key for key in rows[0] if not key.startswith("_")]
    additions = [
        "informative_numbers_revised", "hard_info_mix_revised", "redundant_words_excess",
        "ln_redundant_words_all", "ln1p_redundant_words_all",
        "ln_redundant_words_excess", "ln1p_redundant_words_excess",
    ]
    for field in additions:
        if field not in fields:
            fields.append(field)
    if len(fields) != len(set(fields)):
        raise RuntimeError("Post-processing output schema repeats a column name")
    return fields


def safe_private_path(path: Path, label: str) -> Path:
    private_root = (ATTEMPT / ".work" / "dyer").resolve()
    candidate = path.absolute()
    resolved = candidate.resolve()
    if resolved != private_root and private_root not in resolved.parents:
        raise RuntimeError(f"{label} must remain under the assigned private Dyer workspace")
    cursor = candidate
    while cursor != private_root and cursor != cursor.parent:
        if cursor.exists() and cursor.is_symlink():
            raise RuntimeError(f"{label} contains a symbolic link")
        cursor = cursor.parent
    return resolved


def stable_csv_bytes(rows: list[dict[str, Any]], fields: list[str]) -> bytes:
    from io import StringIO
    buff = StringIO(newline="")
    writer = csv.DictWriter(buff, fieldnames=fields, lineterminator="\n", extrasaction="ignore")
    writer.writeheader()
    writer.writerows(rows)
    return buff.getvalue().encode("utf-8")


def write_new(path: Path, data: bytes) -> str:
    path.parent.mkdir(parents=True, exist_ok=True)
    temp = path.with_name(path.name + ".new")
    if path.exists() or path.is_symlink() or temp.exists() or temp.is_symlink():
        raise RuntimeError(f"Refusing to overwrite a prior post-processing artifact: {path.name}")
    with temp.open("xb") as stream:
        stream.write(data)
        stream.flush()
        os.fsync(stream.fileno())
    temp.replace(path)
    return sha256_bytes(data)


def sample_rows(rows: list[dict[str, Any]], per_year: int, seed: str) -> list[dict[str, Any]]:
    selected: list[dict[str, Any]] = []
    for year in range(1996, 2014):
        group = [row for row in rows if row["fyear"] == year]
        group.sort(key=lambda row: (hashlib.sha256(f"{seed}\t{row['doc_id']}".encode()).hexdigest(), row["doc_id"]))
        if len(group) < per_year:
            raise RuntimeError(f"Not enough fixed-sample documents in FY{year}")
        selected.extend(group[:per_year])
    if len(selected) != per_year * 18:
        raise RuntimeError("Fixed sample does not cover all study years exactly")
    return selected


def run_sample(run_dir: Path, output_dir: Path, rows: list[dict[str, Any]], provenance: dict[str, Any],
               workers: int, per_year: int) -> dict[str, Any]:
    selected = sample_rows(rows, per_year, "dyer-number-postprocess-v1")
    payloads = []
    for row in selected:
        path = run_dir / "text" / str(row["fyear"]) / f"{row['doc_id']}.txt"
        payloads.append((row["doc_id"], str(path), row["clean_sha256"], row["fyear"], row["word_count"], row["redundant_words"], row["informative_numbers"]))
    started = time.monotonic()
    measured: dict[str, dict[str, Any]] = {}
    with ProcessPoolExecutor(max_workers=workers) as pool:
        for result in bounded_process(pool, payloads, max_pending=workers * 2):
            measured[result["doc_id"]] = result
    if set(measured) != {row["doc_id"] for row in selected}:
        raise RuntimeError("Fixed sample processor omitted or duplicated document keys")

    sample_output = [enrich_row(row, measured[row["doc_id"]]) for row in selected]
    fields = output_fields(sample_output)
    data = stable_csv_bytes(sample_output, fields)
    code_sha = file_sha256(Path(__file__))
    output_sha = write_new(output_dir / "number_fixed_sample_v1.csv", data)

    old_densities = [1000 * row["informative_numbers"] / row["word_count"] for row in selected]
    new_densities = [float(measured[row["doc_id"]]["hard_info_mix_revised"]) for row in selected]
    all_repeat = [int(measured[row["doc_id"]]["redundant_words_all_verified"]) for row in selected]
    excess_repeat = [int(measured[row["doc_id"]]["redundant_words_excess"]) for row in selected]
    sample_digest = canonical_rows_sha(selected, ("doc_id", "fyear", "clean_sha256"))
    summary = {
        "complete": True,
        "label": "dyer_number_fixed_sample_v1",
        "created_utc": datetime.now(timezone.utc).isoformat(),
        "code_sha256": code_sha,
        "input_provenance": provenance,
        "fixed_sample_rule": f"first {per_year} doc_ids per FY sorted by SHA256(seed, doc_id), seed fixed in source",
        "sample_rows": len(selected),
        "sample_keyed_sha256": sample_digest,
        "verified_clean_text_bytes": sum((run_dir / "text" / str(row["fyear"]) / f"{row['doc_id']}.txt").stat().st_size for row in selected),
        "elapsed_seconds": round(time.monotonic() - started, 3),
        "workers": workers,
        "legacy_number_counts_match": len(selected),
        "word_counts_match": len(selected),
        "all_instance_redundancy_matches": len(selected),
        "old_number_density_median_per_1000": statistics.median(old_densities),
        "revised_number_density_median_per_1000": statistics.median(new_densities),
        "median_redundant_words_all_instances": statistics.median(all_repeat),
        "median_redundant_words_excess_instances": statistics.median(excess_repeat),
        "zero_all_instance_redundancy": sum(value == 0 for value in all_repeat),
        "zero_excess_instance_redundancy": sum(value == 0 for value in excess_repeat),
        "output_file": "number_fixed_sample_v1.csv",
        "output_sha256": output_sha,
    }
    receipt_bytes = (json.dumps(summary, indent=2, sort_keys=True) + "\n").encode("utf-8")
    write_new(output_dir / "number_fixed_sample_v1_receipt.json", receipt_bytes)
    return summary


def run_full(run_dir: Path, output_dir: Path, rows: list[dict[str, Any]], provenance: dict[str, Any], workers: int) -> dict[str, Any]:
    code_sha = file_sha256(Path(__file__))
    groups: dict[int, list[dict[str, Any]]] = {}
    for row in rows:
        groups.setdefault(row["fyear"], []).append(row)
    all_enriched: list[dict[str, Any]] = []
    year_receipts: dict[str, dict[str, Any]] = {}
    started = time.monotonic()
    with ProcessPoolExecutor(max_workers=workers) as pool:
        for year in sorted(groups):
            year_rows = sorted(groups[year], key=lambda row: row["doc_id"])
            payloads = []
            for row in year_rows:
                path = run_dir / "text" / str(year) / f"{row['doc_id']}.txt"
                payloads.append((row["doc_id"], str(path), row["clean_sha256"], year, row["word_count"], row["redundant_words"], row["informative_numbers"]))
            measured: dict[str, dict[str, Any]] = {}
            for result in bounded_process(pool, payloads, max_pending=workers * 2):
                measured[result["doc_id"]] = result
            expected_ids = {row["doc_id"] for row in year_rows}
            if set(measured) != expected_ids or len(measured) != len(year_rows):
                raise RuntimeError(f"Full processor omitted or duplicated keys in FY{year}")
            enriched = [enrich_row(row, measured[row["doc_id"]]) for row in year_rows]
            fields = output_fields(enriched)
            shard_bytes = stable_csv_bytes(enriched, fields)
            shard_name = f"fy{year}.csv"
            shard_hash = write_new(output_dir / "years" / shard_name, shard_bytes)
            key_hash = canonical_rows_sha(year_rows, (
                "doc_id",
                "gvkey",
                "fyear",
                "clean_sha256",
                "word_count",
                "redundant_words",
                "informative_numbers",
            ))
            text_hash = canonical_rows_sha([measured[key] for key in sorted(measured)], (
                "doc_id",
                "clean_sha256_verified",
                "recomputed_word_count",
                "redundant_words_all_verified",
                "redundant_words_excess",
                "informative_numbers_revised",
            ))
            receipt = {
                "complete": True,
                "fyear": year,
                "rows": len(year_rows),
                "code_sha256": code_sha,
                "input_keyed_sha256": key_hash,
                "verified_text_keyed_sha256": text_hash,
                "output_file": shard_name,
                "output_sha256": shard_hash,
            }
            receipt_bytes = (json.dumps(receipt, indent=2, sort_keys=True) + "\n").encode("utf-8")
            year_receipts[str(year)] = {**receipt, "receipt_sha256": write_new(output_dir / "years" / f"fy{year}.json", receipt_bytes)}
            all_enriched.extend(enriched)

    if len(all_enriched) != len(rows):
        raise RuntimeError("Full post-processing output row count differs from the frozen first pass")
    all_enriched.sort(key=lambda row: (int(row["fyear"]), row["gvkey"], row["doc_id"]))
    fields = output_fields(all_enriched)
    out_bytes = stable_csv_bytes(all_enriched, fields)
    out_sha = write_new(output_dir / "metrics_extended_v1.csv", out_bytes)

    all_redundancy = [int(row["redundant_words"]) for row in all_enriched if 1996 <= int(row["fyear"]) <= 2013]
    excess_redundancy = [int(row["redundant_words_excess"]) for row in all_enriched if 1996 <= int(row["fyear"]) <= 2013]
    old_hard = [float(row["hard_info_mix"]) for row in all_enriched if 1996 <= int(row["fyear"]) <= 2013]
    revised_hard = [float(row["hard_info_mix_revised"]) for row in all_enriched if 1996 <= int(row["fyear"]) <= 2013]
    old_numbers = [int(row["informative_numbers"]) for row in all_enriched if 1996 <= int(row["fyear"]) <= 2013]
    revised_numbers = [int(row["informative_numbers_revised"]) for row in all_enriched if 1996 <= int(row["fyear"]) <= 2013]
    receipt = {
        "complete": True,
        "label": "dyer_main_v1_numbers_v1",
        "created_utc": datetime.now(timezone.utc).isoformat(),
        "code_sha256": code_sha,
        "input_provenance": provenance,
        "rows": len(all_enriched),
        "study_rows_1996_2013": sum(1996 <= row["fyear"] <= 2013 for row in rows),
        "years": year_receipts,
        "elapsed_seconds": round(time.monotonic() - started, 3),
        "workers": workers,
        "original_number_density_median_per_1000_study_rows": statistics.median(old_hard),
        "all_instance_redundancy_zero_study_rows": sum(value == 0 for value in all_redundancy),
        "excess_instance_redundancy_zero_study_rows": sum(value == 0 for value in excess_redundancy),
        "original_number_count_median_study_rows": statistics.median(old_numbers),
        "revised_number_count_median_study_rows": statistics.median(revised_numbers),
        "number_count_changed_study_rows": sum(old != new for old, new in zip(old_numbers, revised_numbers)),
        "revised_number_density_median_per_1000_study_rows": statistics.median(revised_hard),
        "median_number_density_change_per_1000_study_rows": statistics.median(new - old for old, new in zip(old_hard, revised_hard)),
        "metrics_extended_file": "metrics_extended_v1.csv",
        "metrics_extended_sha256": out_sha,
        "claims": [
            "Existing word, NER, boilerplate, sticky, fog and original number fields are copied from the verified first pass.",
            "The revised number count follows published Appendix C rules and is not claimed to reproduce the original Perl.",
            "All-instance redundancy was recomputed from the digest-verified clean text and reconciled to the frozen metric.",
            "Excess-instance redundancy uses sum of distinct-sentence words times (multiplicity minus one).",
        ],
    }
    receipt_bytes = (json.dumps(receipt, indent=2, sort_keys=True) + "\n").encode("utf-8")
    write_new(output_dir / "metrics_extended_v1_receipt.json", receipt_bytes)
    return receipt


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--mode", choices=("sample", "full"), default="sample")
    parser.add_argument("--source-mode", choices=("verified-cache", "cold"), default="verified-cache")
    parser.add_argument("--run-dir", type=Path, default=ATTEMPT / ".work" / "dyer" / "dyer_main_v1")
    parser.add_argument("--output-dir", type=Path, default=None)
    parser.add_argument("--cold-helper", type=Path)
    parser.add_argument("--candidate-roster", type=Path, default=ATTEMPT / ".work" / "dyer" / "financial_roster.csv")
    parser.add_argument("--workers", type=int, default=4)
    parser.add_argument("--sample-per-year", type=int, default=8)
    args = parser.parse_args()
    if not 1 <= args.workers <= 8:
        raise ValueError("Post-processing worker count must be between 1 and 8")
    if not 1 <= args.sample_per_year <= 48:
        raise ValueError("Fixed sample size per year must be between 1 and 48")
    run_dir = safe_private_path(args.run_dir, "Input run directory")
    output_dir = safe_private_path(args.output_dir or (ATTEMPT / ".work" / "dyer" /
                                      ("number_fixed_sample_v1" if args.mode == "sample" else "dyer_numbers_v1")),
                                   "Output directory")
    if (run_dir == output_dir or run_dir in output_dir.parents or output_dir in run_dir.parents):
        raise RuntimeError("Post-processing output must be outside the frozen first-pass workspace")
    if args.cold_helper and (args.cold_helper.is_symlink() or not args.cold_helper.is_file()):
        raise RuntimeError("Cold text helper must be a regular file in the assignment")
    cold_helper = args.cold_helper.resolve() if args.cold_helper else None
    if cold_helper is not None and (ATTEMPT / "scripts").resolve() not in cold_helper.parents:
        raise RuntimeError("Cold text helper must be an assigned construction source")
    candidate_roster = safe_private_path(args.candidate_roster, "Candidate roster")
    rows, provenance = read_verified_inputs(run_dir, args.source_mode, cold_helper, candidate_roster)
    if args.mode == "sample":
        result = run_sample(run_dir, output_dir, rows, provenance, args.workers, args.sample_per_year)
    else:
        result = run_full(run_dir, output_dir, rows, provenance, args.workers)
    print(json.dumps(result, sort_keys=True))


if __name__ == "__main__":
    main()
