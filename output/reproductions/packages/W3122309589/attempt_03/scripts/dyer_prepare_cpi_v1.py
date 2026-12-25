"""Prepare the assigned BLS monthly CPI-U inputs as fiscal-year annual means."""
from __future__ import annotations

import csv
import hashlib
import json
from pathlib import Path
import sys


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def project_root(attempt: Path) -> Path:
    for parent in (attempt, *attempt.parents):
        if ((parent / "scripts" / "prepared_reproduction.py").is_file() and
                (parent / "scripts" / "reproduction_runs.py").is_file()):
            return parent
    raise RuntimeError("Could not locate the project runner from this attempt")


def main() -> None:
    attempt = Path(__file__).resolve()
    while attempt != attempt.parent and not (attempt / "preparation.json").is_file():
        attempt = attempt.parent
    if not (attempt / "preparation.json").is_file():
        raise RuntimeError("Could not locate this attempt's preparation record")
    project = project_root(attempt)
    sys.path.insert(0, str(project))
    from scripts.preparation_record import resolve_input

    record = json.loads((attempt / "preparation.json").read_text(encoding="utf-8"))
    parts: dict[int, float] = {}
    sources = []
    for item in record.get("inputs", []):
        if not str(item.get("id", "")).startswith("cpiu_"):
            continue
        path = resolve_input(project, item, record["paper_id"])
        if path is None or not path.is_file():
            raise RuntimeError(f"Assigned CPI input is missing: {item.get('id')}")
        expected = item.get("sha256")
        observed = sha256(path)
        if expected and observed != expected:
            raise RuntimeError(f"Assigned CPI input hash mismatch: {item['id']}")
        payload = json.loads(path.read_text(encoding="utf-8"))
        if payload.get("status") != "REQUEST_SUCCEEDED":
            raise RuntimeError(f"Assigned BLS response is not successful: {item['id']}")
        series = payload.get("Results", {}).get("series", [])
        if len(series) != 1 or series[0].get("seriesID") != "CUUR0000SA0":
            raise RuntimeError(f"Unexpected BLS series in {item['id']}")
        for observation in series[0].get("data", []):
            period = observation.get("period", "")
            if not period.startswith("M") or period == "M13":
                continue
            year = int(observation["year"])
            month = int(period[1:])
            value = float(observation["value"])
            if 1996 <= year <= 2013:
                key = year * 100 + month
                if key in parts:
                    raise RuntimeError(f"Duplicate monthly CPI record: {year}-{month:02d}")
                parts[key] = value
        sources.append({"id": item["id"], "sha256": observed})

    if not sources:
        raise RuntimeError("No assigned CPI-U inputs were found")
    annual = {}
    for year in range(1996, 2014):
        values = [parts.get(year * 100 + month) for month in range(1, 13)]
        if len(values) != 12 or any(value is None for value in values):
            raise RuntimeError(f"CPI-U monthly coverage is incomplete for {year}")
        annual[year] = sum(values) / 12
    base = annual[1996]
    out = attempt / ".work" / "dyer" / "dyer_final_v1" / "cpi_annual.csv"
    out.parent.mkdir(parents=True, exist_ok=True)
    from io import StringIO
    buffer = StringIO(newline="")
    writer = csv.writer(buffer, lineterminator="\n")
    writer.writerow(["fyear", "cpiu_annual_mean", "usd_1996_factor"])
    for year, value in sorted(annual.items()):
        writer.writerow([year, f"{value:.10f}", f"{base / value:.12f}"])
    output_bytes = buffer.getvalue().encode("utf-8")
    output_digest = hashlib.sha256(output_bytes).hexdigest()
    receipt = {
        "series_id": "CUUR0000SA0",
        "period": "1996-2013",
        "annual_means_use_all_12_months": True,
        "base_year": 1996,
        "base_cpiu_annual_mean": annual[1996],
        "sources": sources,
        "output_sha256": output_digest,
    }
    receipt_bytes = (json.dumps(receipt, indent=2, sort_keys=True) + "\n").encode("utf-8")
    receipt_path = out.parent / "cpi_receipt.json"
    if out.exists() or out.is_symlink() or receipt_path.exists() or receipt_path.is_symlink():
        if (out.is_symlink() or receipt_path.is_symlink() or not out.is_file() or not receipt_path.is_file() or
                out.read_bytes() != output_bytes or receipt_path.read_bytes() != receipt_bytes):
            raise RuntimeError("Existing private CPI outputs differ from the exact assigned inputs")
        reused = True
    else:
        with out.open("xb") as stream:
            stream.write(output_bytes)
        with receipt_path.open("xb") as stream:
            stream.write(receipt_bytes)
        reused = False
    print(json.dumps({"years": len(annual), "output": str(out.relative_to(attempt)),
                      "sha256": receipt["output_sha256"], "reused_exact": reused}))


if __name__ == "__main__":
    main()
