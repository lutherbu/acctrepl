"""Private helper for exact, manifest-listed filing header and Item 7 checks.

It reads only filenames supplied by build.sas from the pinned Item 7 source
keys. It never discovers files in the filing directory and writes no text.
"""

from __future__ import annotations

import csv
import hashlib
import html
import os
import re
import sys
import traceback
from pathlib import Path
from zipfile import ZipFile


HEADER_RE = re.compile(r"(?is)<SEC-HEADER>(.*?)(?:</SEC-HEADER>|<DOCUMENT>)")
FIELD_RE = {
    "cik": re.compile(r"(?im)^\s*CENTRAL INDEX KEY:\s*([0-9]+)\s*$"),
    "accession": re.compile(r"(?im)^\s*ACCESSION NUMBER:\s*([0-9-]+)\s*$"),
    "period": re.compile(r"(?im)^\s*CONFORMED PERIOD OF REPORT:\s*([0-9]{8})\s*$"),
    "form": re.compile(r"(?im)^\s*CONFORMED SUBMISSION TYPE:\s*([A-Z0-9/-]+)\s*$"),
    "state": re.compile(r"(?im)^\s*STATE OF INCORPORATION:\s*([A-Z0-9]{2})\s*$"),
}
ITEM7_RE = re.compile(
    r"(?i)\bitem\s*7\b[^\w]{0,14}(?:management(?:\S{0,4}|\s+s)\s+discussions?\b|md\s*&\s*a\b)"
)
ITEM_END_RE = re.compile(
    r"(?i)\bitem\s*(?:7\s*a|8)\b[^\w]{0,14}(?:quantitative|financial|market\s+risk)\b"
)
WORD_RE = re.compile(r"[A-Za-z]+(?:'[A-Za-z]+)?")
SENTENCE_END_RE = re.compile(r"[.!?]+(?=\s|$)")
TAG_RE = re.compile(r"(?s)<[^>]*>")
BLOCK_TAG_RE = re.compile(
    r"(?i)</?(?:br|p|div|tr|td|th|li|h[1-6]|table|section|article)\b[^>]*>"
)


def norm_cik(value: str) -> str:
    return value.strip().lstrip("0") or "0"


def normalized_fields(header: str, key: str) -> list[str]:
    return [match.group(1).strip().upper() for match in FIELD_RE[key].finditer(header)]


def read_header(text: str) -> str:
    match = HEADER_RE.search(text[:300_000])
    if match:
        return match.group(1)
    # Some cleaned SEC members omit the closing marker but still retain the
    # original header. Stop at the first document body if present.
    start = re.search(r"(?is)<SEC-HEADER>", text[:300_000])
    if not start:
        return ""
    tail = text[start.end() : 300_000]
    stop = re.search(r"(?is)<DOCUMENT>", tail)
    return tail[: stop.start()] if stop else tail


def item7_parts(text: str) -> str:
    body_start = re.search(r"(?is)</SEC-HEADER>", text[:300_000])
    body = text[body_start.end() :] if body_start else text
    # Keep paragraph boundaries while removing markup. The source is the
    # already cleaned, named local filing; this step is a sensitivity only.
    body = BLOCK_TAG_RE.sub("\n", body)
    body = TAG_RE.sub(" ", body)
    body = html.unescape(body).replace("\xa0", " ")
    return body


def item7_text(text: str) -> str:
    body = item7_parts(text)
    starts = list(ITEM7_RE.finditer(body))
    ends = list(ITEM_END_RE.finditer(body))
    sections: list[str] = []
    for i, start in enumerate(starts):
        stop = next((m.start() for m in ends if m.start() > start.end()), None)
        if stop is None:
            continue
        if any(other.start() < stop for other in starts[i + 1 :]):
            continue
        section = body[start.end() : stop]
        if len(section) >= 3500:
            sections.append(section)
    return max(sections, key=len) if sections else ""


def parse_dictionary(path: Path) -> dict[str, int]:
    result: dict[str, int] = {}
    with path.open("r", encoding="ascii", errors="strict") as stream:
        for line in stream:
            fields = line.partition("#")[0].split()
            if len(fields) < 2:
                continue
            spelling, phones = fields[0], fields[1:]
            base = re.sub(r"\([0-9]+\)$", "", spelling)
            if spelling != base or base in result:
                continue
            result[base.lower()] = sum(bool(phone[-1:].isdigit()) for phone in phones)
    if len(result) < 100_000:
        raise ValueError("accepted CMU dictionary did not parse as expected")
    return result


def write_ff48_map(output: Path) -> tuple[int, int]:
    archive = Path(os.environ["ACCTREPL_INPUT_10"]).resolve()
    ranges: list[tuple[int, int, int]] = []
    industry = 0
    digest = hashlib.sha256(archive.read_bytes()).hexdigest()
    if digest != "f37edffc024fe7b91b794dd933244430da2de212df2549dc448c0dfcca45d740":
        raise ValueError("accepted FF48 archive checksum does not match the reviewed source")
    with ZipFile(archive) as zipped:
        members = zipped.namelist()
        if members != ["Siccodes48.txt"]:
            raise ValueError("accepted FF48 archive member is not the expected crosswalk")
        with zipped.open(members[0]) as raw:
            for byte_line in raw:
                line = byte_line.decode("latin-1").rstrip()
                group = re.match(r"^\s*([1-9]|[1-4][0-9])\s+[A-Za-z]", line)
                if group:
                    industry = int(group.group(1))
                    continue
                sic = re.match(r"^\s*([0-9]{4})(?:-([0-9]{4}))?\s+", line)
                if sic and industry:
                    low = int(sic.group(1))
                    high = int(sic.group(2) or sic.group(1))
                    ranges.append((low, high, industry))
    expected_other = {(4950, 4959), (4960, 4961), (4970, 4971), (4990, 4991)}
    other = {(low, high) for low, high, group in ranges if group == 48}
    if len(ranges) != 598 or {row[2] for row in ranges} != set(range(1, 49)):
        raise ValueError("accepted FF48 crosswalk did not parse as 598 intervals and 48 groups")
    mapped_sic: dict[int, int] = {}
    for low, high, group in ranges:
        if low > high or low < 0 or high > 9999:
            raise ValueError("accepted FF48 crosswalk has an invalid interval endpoint")
        for sic in range(low, high + 1):
            if sic in mapped_sic:
                raise ValueError("accepted FF48 crosswalk contains overlapping intervals")
            mapped_sic[sic] = group
    if len(mapped_sic) != 5054 or other != expected_other:
        raise ValueError("accepted FF48 crosswalk coverage or Other scope does not match review")
    with output.open("w", encoding="ascii", newline="") as stream:
        stream.write("sic_low\tsic_high\tff48\n")
        for low, high, group in ranges:
            stream.write(f"{low}\t{high}\t{group}\n")
    return len(ranges), len(mapped_sic)


def filing_metrics(path: Path, expected: dict[str, str], pron: dict[str, int]) -> dict[str, object]:
    result: dict[str, object] = {
        "file_ok": 0,
        "header_ok": 0,
        "state": "",
        "text_ok": 0,
        "fog_text": "",
        "words": 0,
        "sentences": 0,
        "complex_words": 0,
        "known_words": 0,
        "word_ratio": "",
    }
    if not path.is_file():
        return result
    result["file_ok"] = 1
    with path.open("r", encoding="latin-1", errors="replace") as stream:
        text = stream.read()
    header = read_header(text)
    values = {key: normalized_fields(header, key) for key in FIELD_RE}
    valid = (
        len(values["cik"]) == 1
        and norm_cik(values["cik"][0]) == norm_cik(expected["cik"])
        and len(values["accession"]) == 1
        and values["accession"][0] == expected["accession"].strip().upper()
        and len(values["period"]) == 1
        and values["period"][0] == expected["rdate"]
        and len(values["form"]) == 1
        and values["form"][0] == expected["form"].strip().upper()
    )
    if valid:
        result["header_ok"] = 1
        if len(values["state"]) == 1:
            result["state"] = values["state"][0]
    section = item7_text(text) if valid else ""
    if section:
        words = [word.lower().replace("'", "") for word in WORD_RE.findall(section)]
        sentences = len(SENTENCE_END_RE.findall(section))
        if words and sentences > 0:
            known = sum(word in pron for word in words)
            complex_words = sum(pron.get(word, 0) >= 3 for word in words)
            fog = 0.4 * (len(words) / sentences + 100 * complex_words / len(words))
            result.update(
                text_ok=1,
                fog_text=f"{fog:.12g}",
                words=len(words),
                sentences=sentences,
                complex_words=complex_words,
                known_words=known,
            )
            source_words = int(expected.get("wrdswords") or 0)
            if source_words > 0:
                result["word_ratio"] = f"{len(words) / source_words:.12g}"
    return result


def smoke() -> None:
    dictionary_path = Path(os.environ["ACCTREPL_INPUT_12"]).resolve()
    anchor = Path(os.environ["ACCTREPL_INPUT_11"]).resolve()
    root = Path(os.environ["ACCTREPL_LM10X"]).resolve()
    if not anchor.is_file() or not anchor.is_relative_to(root):
        raise ValueError("pinned filing anchor is unavailable under its declared prefix")
    pron = parse_dictionary(dictionary_path)
    with anchor.open("r", encoding="latin-1", errors="replace") as stream:
        header = read_header(stream.read(300_000))
    if not header:
        raise ValueError("pinned filing anchor has no readable SEC header")
    map_ranges, map_sic_count = write_ff48_map(Path("data/ff48_map.tsv"))
    summary = (
        f"SMOKE_OK dictionary={len(pron)} header=1 "
        f"ff48_ranges={map_ranges} ff48_sic_count={map_sic_count}"
    )
    Path("data/fog_smoke_receipt.txt").write_text(summary + "\n", encoding="ascii")
    print(summary)


def run(manifest_name: str, output_name: str) -> None:
    dictionary_path = Path(os.environ["ACCTREPL_INPUT_12"]).resolve()
    root = Path(os.environ["ACCTREPL_LM10X"]).resolve()
    pron = parse_dictionary(dictionary_path)
    manifest = Path(manifest_name)
    output = Path(output_name)
    map_ranges, map_sic_count = write_ff48_map(Path("data/ff48_map.tsv"))
    digest = hashlib.sha256()
    totals = {
        "requested": 0,
        "file_ok": 0,
        "header_ok": 0,
        "state_ok": 0,
        "text_ok": 0,
        "ratio_below_half": 0,
        "ratio_above_onehalf": 0,
        "max_file_bytes": 0,
    }
    with manifest.open("r", encoding="utf-8", newline="") as source, output.open(
        "w", encoding="utf-8", newline=""
    ) as dest:
        reader = csv.DictReader(source, delimiter="\t")
        required = {"cik", "accession", "form", "rdate", "filename", "wrdswords"}
        if reader.fieldnames is None or not required.issubset(reader.fieldnames):
            raise ValueError("filing manifest header does not match the declared schema")
        if len(reader.fieldnames) != 6:
            raise ValueError("filing manifest has an unexpected field count")
        fields = [
            "cik",
            "accession",
            "rdate",
            "file_ok",
            "header_ok",
            "state",
            "text_ok",
            "fog_text",
            "words",
            "sentences",
            "complex_words",
            "known_words",
            "word_ratio",
        ]
        writer = csv.DictWriter(dest, fieldnames=fields, delimiter="\t", lineterminator="\n")
        writer.writeheader()
        for row in reader:
            totals["requested"] += 1
            if totals["requested"] > 100_000:
                raise ValueError("filing manifest exceeds the approved row bound")
            path = Path(row["filename"]).resolve()
            if not path.is_relative_to(root):
                raise ValueError("manifest contains a path outside the declared filing prefix")
            if path.is_file():
                size = path.stat().st_size
                if size <= 0 or size > 100_000_000:
                    raise ValueError("named filing exceeds the checked file-size bounds")
                totals["max_file_bytes"] = max(totals["max_file_bytes"], size)
            result = filing_metrics(path, row, pron)
            totals["file_ok"] += int(result["file_ok"])
            totals["header_ok"] += int(result["header_ok"])
            totals["state_ok"] += int(result["header_ok"] and bool(result["state"]))
            totals["text_ok"] += int(result["text_ok"])
            if result["word_ratio"]:
                totals["ratio_below_half"] += int(float(result["word_ratio"]) < 0.5)
                totals["ratio_above_onehalf"] += int(float(result["word_ratio"]) > 1.5)
            outrow = {key: row.get(key, "") for key in ("cik", "accession", "rdate")}
            outrow.update(result)
            writer.writerow({key: outrow[key] for key in fields})
            digest.update(f"{row['cik']}|{row['accession']}|{row['rdate']}|{result['header_ok']}|{result['text_ok']}\n".encode())
    summary = (
        "TEXT_SUMMARY "
        + " ".join(f"{key}={value}" for key, value in totals.items())
        + f" ff48_ranges={map_ranges} ff48_sic_count={map_sic_count}"
        + " receipt="
        + digest.hexdigest()[:16]
    )
    Path("data/text_receipt.txt").write_text(summary + "\n", encoding="ascii")
    print(summary)


if __name__ == "__main__":
    Path("data/text_helper_error.txt").unlink(missing_ok=True)
    try:
        if len(sys.argv) == 2 and sys.argv[1] == "--smoke":
            smoke()
        elif len(sys.argv) == 4 and sys.argv[1] == "--run":
            run(sys.argv[2], sys.argv[3])
        else:
            raise ValueError("invalid helper invocation")
    except Exception as error:
        Path("data/text_helper_error.txt").write_text(
            traceback.format_exc(), encoding="utf-8"
        )
        print(f"TEXT_ERROR exception={type(error).__name__}")
        raise SystemExit(2) from None
