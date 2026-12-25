"""Verify the exact official-index-derived LM paths and their SEC headers.

The helper never discovers files by walking the LM tree. It constructs one
path from each row of the assigned Dyer index and opens only that path.
"""

from __future__ import annotations

import argparse
import csv
from datetime import date
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import sys
import time


ATTEMPT = Path(__file__).resolve().parents[1]


def find_project_root(start: Path) -> Path:
    for parent in (start, *start.parents):
        if ((parent / "scripts" / "prepared_reproduction.py").is_file() and
                (parent / "scripts" / "reproduction_runs.py").is_file()):
            return parent
    raise RuntimeError("Could not locate the project source root from this attempt")


GIT_ROOT = find_project_root(ATTEMPT)
sys.path.insert(0, str(GIT_ROOT))

from scripts import prepared_reproduction  # noqa: E402


ACCESSION = re.compile(r"[0-9]{10}-[0-9]{2}-[0-9]{6}\Z")
HEADER_FIELD = re.compile(r"(?im)^\s*([A-Z][A-Z0-9 _-]+):[ \t]*([^\r\n]+)")
CIK_FIELD = re.compile(r"(?mi)^\s*CENTRAL INDEX KEY:[ \t]*([0-9]+)\s*$")
FILENAME_FIELD = re.compile(r"(?i)<Filename>([^<]+)</Filename>")


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def stable_csv(path: Path, rows: list[dict[str, object]], fields: list[str]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".new")
    if tmp.exists() or tmp.is_symlink():
        raise RuntimeError("Refusing to replace an existing staged header file")
    with tmp.open("x", encoding="utf-8", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=fields, lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)
        stream.flush()
        os.fsync(stream.fileno())
    digest = hashlib.sha256(tmp.read_bytes()).hexdigest()
    if path.exists() or path.is_symlink():
        if path.is_symlink() or not path.is_file() or sha256(path.read_bytes()) != digest:
            tmp.unlink()
            raise RuntimeError("A previous header manifest differs; preserve it and choose a new label")
        tmp.unlink()
        return
    tmp.replace(path)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--label", required=True, help="private manifest label")
    parser.add_argument("--pilot-anchors", action="store_true", help="validate the 11 assigned exact anchors only")
    args = parser.parse_args()
    if not re.fullmatch(r"[A-Za-z0-9_]+", args.label):
        raise ValueError("Label must contain only letters, digits, and underscores")

    prep = json.loads((ATTEMPT / "preparation.json").read_text(encoding="utf-8"))
    work = json.loads((ATTEMPT / "work_item.json").read_text(encoding="utf-8"))
    file_vars, _ = prepared_reproduction.file_resources(GIT_ROOT, prep)
    roots = prepared_reproduction.filing_roots(GIT_ROOT, prep)
    index_name = work["prepared_file_variables"]["local_dyer_index_75q"]
    if index_name not in file_vars or "ACCTREPL_LM10X" not in roots:
        raise RuntimeError("The reviewed official index or filing root is not bound")
    index_path = Path(file_vars[index_name])
    lm_root = Path(roots["ACCTREPL_LM10X"])

    anchor_names = {
        item["locator"]["relative_path"]
        for item in prep["inputs"]
        if (item.get("locator") or {}).get("prefix") == "ACCTREPL_LM10X"
    }
    expected = None
    if args.pilot_anchors:
        expected = set(anchor_names)
        if len(expected) != 11:
            raise RuntimeError("The reviewed preparation no longer contains eleven exact anchors")

    rows: list[dict[str, object]] = []
    failures: list[dict[str, str]] = []
    seen: set[str] = set()
    multi_accessions: dict[str, int] = {}
    started = time.monotonic()
    with index_path.open("r", encoding="utf-8-sig", newline="") as stream:
        reader = csv.DictReader(stream)
        needed = {"filing_date", "form", "accession", "cik", "issuer_paths"}
        if not reader.fieldnames or not needed.issubset(reader.fieldnames):
            raise RuntimeError("Assigned index has an unexpected schema")
        for source_row in reader:
            if source_row["form"].strip() != "10-K":
                raise RuntimeError("Assigned filing frame contains a non-10-K row")
            filed = date.fromisoformat(source_row["filing_date"].strip())
            accession = source_row["accession"].strip()
            cik_int = int(source_row["cik"].strip())
            cik = f"{cik_int:010d}"
            issuers = int(source_row["issuer_paths"])
            if not ACCESSION.fullmatch(accession) or not (1 <= cik_int <= 9_999_999_999):
                raise RuntimeError("Assigned filing identity is malformed")
            if filed < date(1996, 6, 1) or filed.year > 2014:
                raise RuntimeError("Assigned filing date lies outside the prepared frame")
            quarter = (filed.month + 2) // 3
            relative = f"{filed.year}/QTR{quarter}/{filed:%Y%m%d}_10-K_edgar_data_{cik_int}_{accession}.txt"
            if args.pilot_anchors and relative not in expected:
                continue
            if relative in seen:
                raise RuntimeError("The official index produced a duplicate exact path")
            seen.add(relative)
            path = lm_root / relative
            try:
                info = path.lstat()
            except FileNotFoundError:
                failures.append({"path": relative, "reason": "missing"})
                continue
            if not stat.S_ISREG(info.st_mode) or path.resolve() != path or info.st_size <= 0:
                failures.append({"path": relative, "reason": "not a positive regular file"})
                continue
            with path.open("rb") as source:
                header_bytes = source.read(65536)
            marker = b"</Header>"
            if marker not in header_bytes:
                failures.append({"path": relative, "reason": "header close missing in first 65536 bytes"})
                continue
            header_bytes = header_bytes.split(marker, 1)[0] + marker
            header = header_bytes.decode("latin1")
            field_map = {key.strip().upper(): value.strip() for key, value in HEADER_FIELD.findall(header)}
            ciks = sorted({f"{int(value):010d}" for value in CIK_FIELD.findall(header)})
            period_raw = field_map.get("CONFORMED PERIOD OF REPORT", "")
            try:
                period = date.fromisoformat(f"{period_raw[:4]}-{period_raw[4:6]}-{period_raw[6:8]}")
            except (ValueError, IndexError):
                period = None
            filename = FILENAME_FIELD.search(header)
            checks = {
                "closed": marker in header_bytes,
                "filename": bool(filename and filename.group(1) == path.name),
                "accession": field_map.get("ACCESSION NUMBER") == accession,
                "form": field_map.get("CONFORMED SUBMISSION TYPE") == "10-K",
                "filed": field_map.get("FILED AS OF DATE") == filed.strftime("%Y%m%d"),
                "period": period is not None,
                "cik": cik in ciks,
            }
            if not all(checks.values()):
                failures.append({"path": relative, "reason": ",".join(k for k, ok in checks.items() if not ok)})
                continue
            doc_id = hashlib.sha256(f"{cik}\t{accession}".encode()).hexdigest()[:24]
            rows.append({
                "doc_id": doc_id,
                "cik": cik,
                "accession": accession,
                "filing_date": filed.isoformat(),
                "period_date": period.isoformat(),
                "issuer_paths": issuers,
                "multi_cik_header": int(len(ciks) > 1),
                "header_ciks": "|".join(ciks),
                "source_path": str(path),
                "source_bytes": info.st_size,
                "source_mtime_ns": info.st_mtime_ns,
                "header_sha256": sha256(header_bytes),
            })
            if issuers > 1:
                multi_accessions[accession] = issuers

    if failures:
        print(json.dumps({"failures": len(failures), "examples": failures[:10]}, indent=2))
        raise RuntimeError("At least one exact filing path failed its header check")
    if args.pilot_anchors and seen != expected:
        raise RuntimeError("The exact anchor set was not fully represented by the assigned official index")
    rows.sort(key=lambda x: (str(x["filing_date"]), str(x["cik"]), str(x["accession"])))
    fields = ["doc_id", "cik", "accession", "filing_date", "period_date", "issuer_paths",
              "multi_cik_header", "header_ciks", "source_path", "source_bytes", "source_mtime_ns",
              "header_sha256"]
    outdir = ATTEMPT / ".work" / "dyer"
    out_path = outdir / f"headers_{args.label}.csv"
    stable_csv(out_path, rows, fields)
    digest = hashlib.sha256(out_path.read_bytes()).hexdigest()
    report = {
        "scope": "assigned exact Dyer index paths only",
        "pilot_anchors_only": args.pilot_anchors,
        "index_sha256": hashlib.sha256(index_path.read_bytes()).hexdigest(),
        "header_manifest_sha256": digest,
        "header_manifest_rows": len(rows),
        "path_count_checked": len(seen),
        "unique_accessions": len({str(row["accession"]) for row in rows}),
        "multi_issuer_accessions": len(multi_accessions),
        "multi_cik_headers": sum(int(row["multi_cik_header"]) for row in rows),
        "failures": len(failures),
        "seconds": round(time.monotonic() - started, 3),
        "rows_by_period_year": {},
    }
    by_year: dict[str, int] = {}
    for row in rows:
        year = str(date.fromisoformat(str(row["period_date"])).year)
        by_year[year] = by_year.get(year, 0) + 1
    report["rows_by_period_year"] = dict(sorted(by_year.items()))
    report_path = outdir / f"headers_{args.label}.json"
    report_path.parent.mkdir(parents=True, exist_ok=True)
    report_path.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
