"""Verify the completed private numeric/redundancy post-processing bundle."""

from __future__ import annotations

import ast
import csv
import hashlib
import json
import math
from pathlib import Path


ATTEMPT = Path(__file__).resolve().parents[1]
RUN = ATTEMPT / ".work" / "dyer" / "dyer_main_v1"
OUTPUT = ATTEMPT / ".work" / "dyer" / "dyer_numbers_v1"
METRICS_SHA = "8a78731341f5b82a44a3c001b3257b66776a647a24d1ec500b396fe20f2ffe9f"
METRICS_RECEIPT_SHA = "e6248e3dd62b4adc4abeebd93fe1c3ca984fd205cad396cf33358da2712ff752"
COMPLETED_POSTPROCESS_CODE_SHA = "97573ee91a7d883bdf02a5899bc329319be454f2d52627a5f4b5e1ec51dfb761"
POSTPROCESS_CORE_AST_SHA = "dd453e804e5a2c26edf91b5da316e94ddaa3880e7a21eeaf019426d2dbdb5c25"
CORE_FUNCTIONS = (
    "sha256_bytes", "file_sha256", "canonical_rows_sha", "legacy_numeric_count",
    "_list_marker_spans", "_merge_spans", "informative_number_count", "sentence_metrics",
    "process_one", "bounded_process", "enrich_row", "output_fields", "safe_private_path",
    "stable_csv_bytes", "write_new", "sample_rows", "run_sample", "run_full",
)
CORE_CONSTANTS = (
    "EXPECTED_MANIFEST_SHA256", "PORTABLE_MANIFEST_SHA256", "EXPECTED_METRICS_SHA256",
    "EXPECTED_METRICS_RECEIPT_SHA256", "EXPECTED_FIRST_PASS_HELPER_SHA256",
    "EXPECTED_NER_HELPER_SHA256", "TOKEN_RE", "SENTENCE_RE", "LEGACY_NUMBER_RE",
    "LEGACY_DATE_RE", "LEGACY_ITEM_RE", "BASE_NUMBER", "INFORMATIVE_NUMBER_RE",
    "NUMERIC_DATE_RE", "MONTH", "MONTH_DATE_RE", "MONTH_DAY_RE", "REFERENCE_RE",
    "LIST_MARK_RE", "LEVEL_RE", "RANGE_RE",
)


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(4 * 1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def keyed_sha(rows: list[dict[str, str]], fields: tuple[str, ...]) -> str:
    digest = hashlib.sha256()
    for row in rows:
        digest.update("\t".join(row.get(field, "") for field in fields).encode("utf-8"))
        digest.update(b"\n")
    return digest.hexdigest()


def read_csv(path: Path) -> tuple[list[str], list[dict[str, str]]]:
    with path.open("r", encoding="utf-8-sig", newline="") as stream:
        reader = csv.DictReader(stream)
        if not reader.fieldnames:
            raise RuntimeError(f"CSV has no header: {path.name}")
        if len(reader.fieldnames) != len(set(reader.fieldnames)):
            raise RuntimeError(f"CSV header repeats a column: {path.name}")
        return list(reader.fieldnames), list(reader)


def close(left: float, right: float) -> bool:
    return math.isclose(left, right, rel_tol=1e-11, abs_tol=1e-11)


def postprocess_core_sha(path: Path) -> str:
    tree = ast.parse(path.read_text(encoding="utf-8"))
    functions = {node.name: node for node in tree.body if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef))}
    assignments = {}
    for node in tree.body:
        if isinstance(node, (ast.Assign, ast.AnnAssign)):
            targets = node.targets if isinstance(node, ast.Assign) else [node.target]
            for target in targets:
                if isinstance(target, ast.Name):
                    assignments[target.id] = node
    if any(name not in functions for name in CORE_FUNCTIONS) or any(name not in assignments for name in CORE_CONSTANTS):
        raise RuntimeError("Portable postprocessor is missing part of the sealed measurement implementation")
    parts = []
    for name in CORE_FUNCTIONS:
        parts.append("FUNC:" + name + "\n" + ast.dump(functions[name], include_attributes=False))
    for name in CORE_CONSTANTS:
        parts.append("CONST:" + name + "\n" + ast.dump(assignments[name], include_attributes=False))
    return hashlib.sha256("\n".join(parts).encode("utf-8")).hexdigest()


def main() -> None:
    metrics_path = RUN / "metrics.csv"
    first_receipt_path = RUN / "metrics_receipt.json"
    full_path = OUTPUT / "metrics_extended_v1.csv"
    full_receipt_path = OUTPUT / "metrics_extended_v1_receipt.json"
    for path in (metrics_path, first_receipt_path, full_path, full_receipt_path):
        if path.is_symlink() or not path.is_file():
            raise RuntimeError(f"A required metrics artifact is missing or unsafe: {path.name}")
    if sha256(metrics_path) != METRICS_SHA or sha256(first_receipt_path) != METRICS_RECEIPT_SHA:
        raise RuntimeError("Frozen first-pass metrics or receipt hash differs")

    first_receipt = json.loads(first_receipt_path.read_text(encoding="utf-8"))
    receipt = json.loads(full_receipt_path.read_text(encoding="utf-8"))
    helper_path = ATTEMPT / "scripts" / "dyer_postprocess_v1.py"
    if (not receipt.get("complete") or receipt.get("code_sha256") != COMPLETED_POSTPROCESS_CODE_SHA or
            postprocess_core_sha(helper_path) != POSTPROCESS_CORE_AST_SHA or
            receipt.get("metrics_extended_sha256") != sha256(full_path) or
            receipt.get("input_provenance", {}).get("metrics_sha256") != METRICS_SHA or
            receipt.get("input_provenance", {}).get("metrics_receipt_sha256") != METRICS_RECEIPT_SHA):
        raise RuntimeError("Full post-processing receipt does not bind current code and exact input/output hashes")

    input_fields, input_rows = read_csv(metrics_path)
    output_fields, output_rows = read_csv(full_path)
    if len(input_rows) != 66456 or len(output_rows) != 66456:
        raise RuntimeError("Full post-processing output row count differs from the frozen first pass")
    if not set(input_fields).issubset(output_fields):
        raise RuntimeError("Extended output dropped a frozen first-pass field")
    input_by_id = {row["doc_id"]: row for row in input_rows}
    output_by_id = {row["doc_id"]: row for row in output_rows}
    if len(input_by_id) != len(input_rows) or len(output_by_id) != len(output_rows) or set(input_by_id) != set(output_by_id):
        raise RuntimeError("Extended output keys do not exactly match the first-pass keys")
    for key, old in input_by_id.items():
        new = output_by_id[key]
        if any(new[field] != old[field] for field in input_fields):
            raise RuntimeError("Extended output changed a first-pass measure or key")
        words = int(new["word_count"])
        all_words = int(new["redundant_words"])
        excess = int(new["redundant_words_excess"])
        numbers = int(new["informative_numbers_revised"])
        if words <= 0 or not 0 <= excess <= all_words or numbers < 0:
            raise RuntimeError("A post-processed count is outside its valid range")
        if not close(float(new["hard_info_mix_revised"]), 1000.0 * numbers / words):
            raise RuntimeError("Revised hard-information density does not match count and word denominator")
        for count, ln, ln1p in (
            (all_words, "ln_redundant_words_all", "ln1p_redundant_words_all"),
            (excess, "ln_redundant_words_excess", "ln1p_redundant_words_excess"),
        ):
            if (bool(new[ln]) != (count > 0) or not close(float(new[ln1p]), math.log1p(count)) or
                    (count > 0 and not close(float(new[ln]), math.log(count)))):
                raise RuntimeError("Redundancy log construction does not match its count")

    expected_years = {str(year) for year in range(1995, 2014)}
    if set(receipt.get("years", {})) != expected_years:
        raise RuntimeError("Year receipt coverage is incomplete")
    year_rows_checked = 0
    for year in sorted(expected_years):
        year_rows = [row for row in input_rows if row["fyear"] == year]
        record = receipt["years"][year]
        receipt_path = OUTPUT / "years" / f"fy{year}.json"
        shard_path = OUTPUT / "years" / f"fy{year}.csv"
        if (not record.get("complete") or record.get("fyear") != int(year) or
                not receipt_path.is_file() or receipt_path.is_symlink() or
                not shard_path.is_file() or shard_path.is_symlink() or
                sha256(receipt_path) != record.get("receipt_sha256") or
                sha256(shard_path) != record.get("output_sha256")):
            raise RuntimeError(f"Year output or receipt hash failed for FY{year}")
        year_receipt = json.loads(receipt_path.read_text(encoding="utf-8"))
        if year_receipt.get("input_keyed_sha256") != keyed_sha(
                year_rows, ("doc_id", "gvkey", "fyear", "clean_sha256", "word_count", "redundant_words", "informative_numbers")):
            raise RuntimeError(f"Year input key hash failed for FY{year}")
        shard_fields, shard_rows = read_csv(shard_path)
        if len(shard_rows) != len(year_rows) or not set(input_fields).issubset(shard_fields):
            raise RuntimeError(f"Year shard schema or row count failed for FY{year}")
        shard_by_id = {row["doc_id"]: row for row in shard_rows}
        if len(shard_by_id) != len(shard_rows) or set(shard_by_id) != {row["doc_id"] for row in year_rows}:
            raise RuntimeError(f"Year shard key set failed for FY{year}")
        for old in year_rows:
            new = shard_by_id[old["doc_id"]]
            if any(new[field] != old[field] for field in input_fields):
                raise RuntimeError(f"Year shard altered a frozen field for FY{year}")
        year_rows_checked += len(shard_rows)

    study = [row for row in output_rows if 1996 <= int(row["fyear"]) <= 2013]
    if len(study) != 66182:
        raise RuntimeError("Post-processing study-period count differs from the frozen text sample")
    result = {
        "complete": True,
        "metrics_rows": len(output_rows),
        "study_rows_1996_2013": len(study),
        "year_shard_rows_checked": year_rows_checked,
        "postprocess_code_sha256": receipt["code_sha256"],
        "portable_postprocess_core_ast_sha256": POSTPROCESS_CORE_AST_SHA,
        "extended_metrics_sha256": receipt["metrics_extended_sha256"],
        "first_pass_metrics_sha256": METRICS_SHA,
        "first_pass_receipt_sha256": METRICS_RECEIPT_SHA,
        "all_frozen_fields_unchanged": True,
        "all_derived_counts_and_logs_valid": True,
    }
    print(json.dumps(result, sort_keys=True))


if __name__ == "__main__":
    main()
