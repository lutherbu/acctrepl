"""Clean assigned Dyer filings and construct keyed, resumable Table 2 text measures."""

from __future__ import annotations

import argparse
import csv
from collections import Counter, defaultdict
from concurrent.futures import FIRST_COMPLETED, ProcessPoolExecutor, wait
from datetime import date
import hashlib
import html
import json
import math
import os
from pathlib import Path
import re
import shutil
import subprocess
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


TOKEN_RE = re.compile(r"(?u)[^\W_]+(?:[’'-][^\W_]+)*")
TAG_RE = re.compile(r"<[^>]*>")
DOC_RE = re.compile(r"<DOCUMENT\b[^>]*>(.*?)</DOCUMENT\s*>", re.I | re.S)
TYPE_RE = re.compile(r"<TYPE\s*>\s*([^\r\n<]+)", re.I)
TEXT_RE = re.compile(r"<TEXT\s*>(.*?)</TEXT\s*>", re.I | re.S)
HEADER_END_RE = re.compile(r"</Header\s*>|</SEC-HEADER\s*>", re.I)
SENTENCE_RE = re.compile(r"(?<=[.!?])(?:[\"'”’\)\]]*)\s+(?=[A-Z0-9(\"'“])")
NUMBER_RE = re.compile(r"(?<![\w])(?:\d{1,4}(?:[.,/\-]\d{1,4})+|\d+(?:,\d{3})*(?:\.\d+)?%?)(?![\w])")
DATE_RE = re.compile(r"\b(?:\d{1,2}[/-]\d{1,2}[/-]\d{2,4}|(?:19|20)\d{2})\b")
ITEM_RE = re.compile(r"\b(?:item|section|part|note)\s+\d+(?:\.\d+)?[a-z]?\b", re.I)


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def file_sha(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(4 * 1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def canonical_rows_sha(rows: list[dict[str, object]], fields: list[str]) -> str:
    digest = hashlib.sha256()
    for row in rows:
        values = []
        for field in fields:
            value = row.get("_source_relpath", "") if field == "source_path" else row.get(field, "")
            values.append(str(value))
        digest.update("\t".join(values).encode("utf-8"))
        digest.update(b"\n")
    return digest.hexdigest()


def clean_body(raw: bytes) -> str:
    text = raw.decode("utf-8", errors="replace")
    header = HEADER_END_RE.search(text[:262144])
    if header:
        text = text[header.end():]

    blocks = DOC_RE.findall(text)
    if blocks:
        bodies: list[str] = []
        for block in blocks:
            kind_match = TYPE_RE.search(block)
            kind = kind_match.group(1).strip().upper() if kind_match else ""
            if kind and kind != "10-K" and not re.fullmatch(r"EX-\d{1,2}(?:\.\d+)?", kind):
                continue
            if kind in {"EX-100", "EX-101"}:
                continue
            content_match = TEXT_RE.search(block)
            bodies.append(content_match.group(1) if content_match else block)
        text = "\n\n".join(bodies)

    text = re.sub(r"(?is)<XBRL\b[^>]*>.*?</XBRL\s*>", " ", text)
    text = re.sub(r"(?is)<XML\b[^>]*>.*?</XML\s*>", " ", text)
    text = text.replace("\r\n", "\n").replace("\r", "\n")

    paragraphs: list[str] = []
    current: list[str] = []

    def finish() -> None:
        if not current:
            return
        paragraph = " ".join(current).strip()
        current.clear()
        if len(paragraph) >= 80:
            letters = sum(ch.isalpha() for ch in paragraph)
            if letters / len(paragraph) >= 0.5:
                paragraphs.append(paragraph)

    for line in text.split("\n"):
        if re.search(r"<\s*[SC]\s*>", line, re.I):
            finish()
            continue
        line = html.unescape(TAG_RE.sub(" ", line))
        line = re.sub(r"\s+", " ", line).strip()
        if len(line) < 20 or sum(ch.isalnum() for ch in line) < 15:
            finish()
            continue
        current.append(line)
    finish()
    return "\n".join(paragraphs)


def split_sentences(body: str) -> list[tuple[str, list[str]]]:
    result: list[tuple[str, list[str]]] = []
    for paragraph in body.splitlines():
        for raw in SENTENCE_RE.split(paragraph):
            sentence = re.sub(r"\s+", " ", raw).strip()
            tokens = TOKEN_RE.findall(sentence)
            if tokens:
                result.append((sentence, tokens))
    return result


def syllables(word: str) -> int:
    value = re.sub(r"[^a-z]", "", word.casefold())
    if not value:
        return 0
    groups = len(re.findall(r"[aeiouy]+", value))
    if value.endswith("e") and not value.endswith(("le", "ye")) and groups > 1:
        groups -= 1
    if value.endswith("es") and groups > 1 and not value.endswith(("ses", "zes", "xes", "ches", "shes")):
        groups -= 1
    return max(1, groups)


def numeric_count(body: str) -> int:
    count = 0
    for line in body.splitlines():
        lowered = line.casefold()
        if ITEM_RE.search(lowered):
            continue
        date_spans = [match.span() for match in DATE_RE.finditer(line)]
        for match in NUMBER_RE.finditer(line):
            if any(start <= match.start() and match.end() <= end for start, end in date_spans):
                continue
            raw = match.group(0)
            if raw.isdigit() and len(raw) == 4 and raw.startswith(("19", "20")):
                continue
            count += 1
    return count


def clean_metrics(body: str) -> dict[str, object]:
    sentences = split_sentences(body)
    words = sum(len(tokens) for _, tokens in sentences)
    if not words or not sentences:
        raise RuntimeError("Cleaned filing has no words or sentences")
    duplicates = Counter(sentence for sentence, _ in sentences)
    redundant = sum(len(tokens) for sentence, tokens in sentences if duplicates[sentence] > 1)
    complex_words = sum(syllables(token) > 2 for _, tokens in sentences for token in tokens)
    fog = 0.4 * (words / len(sentences) + 100.0 * complex_words / words)
    numbers = numeric_count(body)
    return {
        "word_count": words,
        "sentence_count": len(sentences),
        "redundant_words": redundant,
        "complex_words": complex_words,
        "informative_numbers": numbers,
        "hard_info_mix": 1000.0 * numbers / words,
        "fog": fog,
    }


def read_manifest(path: Path, lm_root: Path) -> list[dict[str, object]]:
    rows: list[dict[str, object]] = []
    with path.open("r", encoding="utf-8-sig", newline="") as stream:
        reader = csv.DictReader(stream)
        required = {"doc_id", "cik", "accession", "filing_date", "period_date", "source_path", "header_sha256"}
        if not reader.fieldnames or not required.issubset(reader.fieldnames):
            raise RuntimeError("Candidate roster does not contain the required keyed filing fields")
        for row in reader:
            filed = date.fromisoformat(row["filing_date"][:10])
            period = date.fromisoformat(row["period_date"][:10])
            cik_int = int(row["cik"])
            expected = lm_root / str(filed.year) / f"QTR{(filed.month + 2) // 3}" / (
                f"{filed:%Y%m%d}_10-K_edgar_data_{cik_int}_{row['accession']}.txt"
            )
            source = Path(row["source_path"])
            if source != expected or source.resolve() != source or source.is_symlink() or not source.is_file():
                raise RuntimeError("Candidate source path differs from its exact indexed filing name")
            fyear_raw = row.get("fyear", "")
            if fyear_raw.strip():
                fyear = int(float(fyear_raw))
            else:
                # Pilot anchor manifests contain period dates but no accounting match.
                fyear = period.year
            gvkey = row.get("gvkey", "").strip()
            item = {
                "doc_id": row["doc_id"],
                "cik": f"{cik_int:010d}",
                "accession": row["accession"],
                "filing_date": filed.isoformat(),
                "period_date": period.isoformat(),
                "fyear": fyear,
                "gvkey": gvkey,
                "source_path": str(source),
                "_source_relpath": source.relative_to(lm_root).as_posix(),
                "header_sha256": row["header_sha256"],
                "source_bytes_expected": int(float(row.get("source_bytes", "0") or 0)),
            }
            if item["doc_id"] != hashlib.sha256(f"{item['cik']}\t{item['accession']}".encode()).hexdigest()[:24]:
                raise RuntimeError("Candidate doc key does not match its CIK/accession issuance key")
            rows.append(item)
    if not rows:
        raise RuntimeError("Candidate roster is empty")
    if len({row["doc_id"] for row in rows}) != len(rows):
        raise RuntimeError("Candidate roster repeats a document key")
    if any(row["fyear"] < 1995 or row["fyear"] > 2013 for row in rows):
        raise RuntimeError("Candidate roster includes a fiscal year outside the lag/sample window")
    linked = [row for row in rows if row["gvkey"]]
    if linked and len({(row["gvkey"], row["fyear"]) for row in linked}) != len(linked):
        raise RuntimeError("Candidate roster repeats a selected GVKEY/fiscal-year key")
    rows.sort(key=lambda row: (int(row["fyear"]), str(row["gvkey"]), str(row["doc_id"])))
    return rows


def verify_header(raw: bytes, doc: dict[str, object]) -> None:
    header_bytes = raw[:65536]
    marker = b"</Header>"
    if marker not in header_bytes:
        raise RuntimeError("Full filing header is not closed in the checked prefix")
    header_bytes = header_bytes.split(marker, 1)[0] + marker
    if sha256(header_bytes) != doc["header_sha256"]:
        raise RuntimeError("Full filing header hash differs from the preflight receipt")
    text = header_bytes.decode("latin1")
    pairs = re.findall(r"(?im)^\s*([A-Z][A-Z0-9 _-]+):[ \t]*([^\r\n]+)", text)
    fields = {key.strip().upper(): value.strip() for key, value in pairs}
    ciks = {f"{int(value):010d}" for value in re.findall(r"(?mi)^\s*CENTRAL INDEX KEY:[ \t]*([0-9]+)\s*$", text)}
    period_raw = fields.get("CONFORMED PERIOD OF REPORT", "")
    period_ok = period_raw == date.fromisoformat(str(doc["period_date"])).strftime("%Y%m%d")
    if (fields.get("ACCESSION NUMBER") != doc["accession"] or
            fields.get("CONFORMED SUBMISSION TYPE") != "10-K" or
            fields.get("FILED AS OF DATE") != date.fromisoformat(str(doc["filing_date"])).strftime("%Y%m%d") or
            not period_ok or
            date.fromisoformat(str(doc["filing_date"])) < date(1996, 6, 1) or
            str(doc["cik"]) not in ciks):
        raise RuntimeError("Filing identity failed the full-body header recheck")


def write_bytes_new(path: Path, data: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temp = path.with_name(path.name + ".new")
    if temp.exists() or temp.is_symlink():
        raise RuntimeError("A previous staging write exists; preserve it and use a new run label")
    with temp.open("xb") as stream:
        stream.write(data)
        stream.flush()
        os.fsync(stream.fileno())
    if path.exists() or path.is_symlink():
        if path.is_symlink() or not path.is_file() or file_sha(path) != sha256(data):
            temp.unlink()
            raise RuntimeError("Existing keyed output differs; preserve it and use a new run label")
        temp.unlink()
    else:
        temp.replace(path)


def clean_one_task(payload: tuple[dict[str, object], str, dict[str, object] | None]) -> tuple[str, dict[str, object]]:
    doc, clean_path_text, cached = payload
    source = Path(str(doc["source_path"]))
    raw = source.read_bytes()
    if doc["source_bytes_expected"] and len(raw) != doc["source_bytes_expected"]:
        raise RuntimeError("Filing byte length differs from its header manifest")
    source_hash = sha256(raw)
    clean_path = Path(clean_path_text)
    if cached and cached.get("source_sha256") == source_hash and clean_path.is_file() and not clean_path.is_symlink():
        clean_hash = file_sha(clean_path)
        if clean_hash == cached.get("clean_sha256"):
            return str(doc["doc_id"]), dict(cached)
    verify_header(raw, doc)
    body = clean_body(raw)
    clean_bytes = body.encode("utf-8")
    write_bytes_new(clean_path, clean_bytes)
    metric = clean_metrics(body)
    return str(doc["doc_id"]), {
        "source_sha256": source_hash,
        "clean_sha256": sha256(clean_bytes),
        **metric,
    }


def bounded_results(pool: ProcessPoolExecutor, tasks, max_pending: int):
    iterator = iter(tasks)
    pending = set()
    for _ in range(max_pending):
        try:
            pending.add(pool.submit(clean_one_task, next(iterator)))
        except StopIteration:
            break
    while pending:
        complete, pending = wait(pending, return_when=FIRST_COMPLETED)
        for future in complete:
            yield future.result()
            try:
                pending.add(pool.submit(clean_one_task, next(iterator)))
            except StopIteration:
                pass


def load_clean_docs(rows: list[dict[str, object]], run_dir: Path, workers: int = 8) -> dict[str, dict[str, object]]:
    clean_dir = run_dir / "text"
    receipts_dir = run_dir / "clean_receipts"
    clean_dir.mkdir(parents=True, exist_ok=True)
    receipts_dir.mkdir(parents=True, exist_ok=True)
    helper_hash = file_sha(Path(__file__))
    by_year: dict[int, list[dict[str, object]]] = defaultdict(list)
    for doc in rows:
        by_year[int(doc["fyear"])].append(doc)
    base: dict[str, dict[str, object]] = {}
    for year, year_docs in sorted(by_year.items()):
        year_docs.sort(key=lambda doc: str(doc["doc_id"]))
        roster_hash = canonical_rows_sha(year_docs, [
            "doc_id", "cik", "accession", "filing_date", "period_date", "fyear", "gvkey", "source_path", "header_sha256"
        ])
        receipt_path = receipts_dir / f"fy{year}.json"
        cached: dict[str, dict[str, object]] = {}
        prior_receipt = None
        if receipt_path.exists():
            if receipt_path.is_symlink() or not receipt_path.is_file():
                raise RuntimeError("Clean receipt is not a regular file")
            prior_receipt = json.loads(receipt_path.read_text(encoding="utf-8"))
            if (prior_receipt.get("fyear") != year or prior_receipt.get("roster_sha256") != roster_hash or
                    prior_receipt.get("python_sha256") != helper_hash):
                raise RuntimeError("Clean receipt is stale for this year; preserve it and use a new run label")
            cached = prior_receipt.get("documents", {})
        tasks = []
        for doc in year_docs:
            clean_path = clean_dir / str(year) / f"{doc['doc_id']}.txt"
            tasks.append((doc, str(clean_path), cached.get(str(doc["doc_id"]))))
        cleaned: dict[str, dict[str, object]] = {}
        with ProcessPoolExecutor(max_workers=workers) as pool:
            for doc_id, meta in bounded_results(pool, tasks, max_pending=workers * 2):
                cleaned[doc_id] = meta
        if set(cleaned) != {str(doc["doc_id"]) for doc in year_docs}:
            raise RuntimeError("Bounded cleaning pool omitted one or more filing keys")
        receipt = {
            "schema": 1,
            "complete": True,
            "fyear": year,
            "rows": len(year_docs),
            "roster_sha256": roster_hash,
            "python_sha256": helper_hash,
            "documents": dict(sorted(cleaned.items())),
        }
        if prior_receipt is not None:
            if prior_receipt != receipt:
                raise RuntimeError("Existing clean receipt differs from recomputed keyed content; use a new run label")
        else:
            receipt_path.write_text(json.dumps(receipt, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        for doc in year_docs:
            doc_id = str(doc["doc_id"])
            info = cleaned[doc_id]
            if int(info["word_count"]) >= 3000:
                base[doc_id] = {
                    **doc, **info,
                    "source_hash": info["source_sha256"],
                    "clean_hash": info["clean_sha256"],
                    "clean_path": clean_dir / str(year) / f"{doc_id}.txt",
                }
        print(json.dumps({"event": "clean_year_complete", "fyear": year, "roster_rows": len(year_docs),
                          "kept_3000_words": sum(int(cleaned[str(doc["doc_id"])]["word_count"]) >= 3000 for doc in year_docs),
                          "receipt_sha256": file_sha(receipt_path)}), flush=True)
    return base


def doc_sentences(doc: dict[str, object]) -> list[tuple[str, list[str]]]:
    return split_sentences(Path(str(doc["clean_path"])).read_text(encoding="utf-8"))


def phrase_digest(phrase: tuple[str, ...]) -> bytes:
    return hashlib.blake2b("\x1f".join(phrase).encode("utf-8"), digest_size=16).digest()


def grams(sentences: list[tuple[str, list[str]]], n: int):
    for _, tokens in sentences:
        for start in range(len(tokens) - n + 1):
            yield tuple(tokens[start:start + n])


def boiler_words(year_docs: list[dict[str, object]], block_size: int = 32) -> tuple[dict[str, int], dict[str, object]]:
    block_candidates: set[bytes] = set()
    for start in range(0, len(year_docs), block_size):
        block = year_docs[start:start + block_size]
        incidence: Counter[bytes] = Counter()
        for doc in block:
            doc_hashes = {phrase_digest(p) for p in grams(doc_sentences(doc), 4)}
            incidence.update(doc_hashes)
        cutoff = math.ceil(0.75 * len(block))
        block_candidates.update(key for key, n in incidence.items() if n >= cutoff)

    phrase_candidates: set[tuple[str, ...]] = set()
    for doc in year_docs:
        for phrase in grams(doc_sentences(doc), 4):
            if phrase_digest(phrase) in block_candidates:
                phrase_candidates.add(phrase)

    incidence: Counter[tuple[str, ...]] = Counter()
    firm_phrases: dict[str, set[tuple[str, ...]]] = {}
    for doc in year_docs:
        present = {p for p in grams(doc_sentences(doc), 4) if p in phrase_candidates}
        firm_phrases[str(doc["doc_id"])] = present
        incidence.update(present)
    cutoff = math.ceil(0.75 * len(year_docs))
    qualifying = {phrase for phrase, n in incidence.items() if n >= cutoff}
    counts: dict[str, int] = {}
    for doc in year_docs:
        total = 0
        for _, tokens in doc_sentences(doc):
            if len(tokens) >= 4 and any(tuple(tokens[i:i + 4]) in qualifying for i in range(len(tokens) - 3)):
                total += len(tokens)
        counts[str(doc["doc_id"])] = total
    return counts, {
        "firms": len(year_docs),
        "block_size": block_size,
        "block_candidate_hashes": len(block_candidates),
        "exact_candidate_phrases": len(phrase_candidates),
        "qualifying_phrases": len(qualifying),
        "incidence_cutoff": cutoff,
    }


def sticky_firm_chunk(docs: list[dict[str, object]]) -> dict[str, int | None]:
    by_firm: dict[str, list[dict[str, object]]] = defaultdict(list)
    for doc in docs:
        if doc["gvkey"]:
            by_firm[str(doc["gvkey"])].append(doc)
    result: dict[str, int | None] = {}
    for firm_docs in by_firm.values():
        firm_docs.sort(key=lambda doc: (int(doc["fyear"]), str(doc["doc_id"])))
        previous: dict[str, object] | None = None
        for doc in firm_docs:
            year = int(doc["fyear"])
            if previous is None or int(previous["fyear"]) != year - 1:
                result[str(doc["doc_id"])] = None
            else:
                prior_phrases = set(grams(doc_sentences(previous), 8))
                total = 0
                for _, tokens in doc_sentences(doc):
                    if len(tokens) >= 8 and any(tuple(tokens[i:i + 8]) in prior_phrases for i in range(len(tokens) - 7)):
                        total += len(tokens)
                result[str(doc["doc_id"])] = total
            previous = doc
    return result


def sticky_words(docs: list[dict[str, object]], workers: int = 5) -> dict[str, int | None]:
    firms: dict[str, list[dict[str, object]]] = defaultdict(list)
    unlinked: list[dict[str, object]] = []
    for doc in docs:
        if doc["gvkey"]:
            firms[str(doc["gvkey"])].append(doc)
        else:
            unlinked.append(doc)
    ordered = sorted(firms)
    chunks: list[list[dict[str, object]]] = [[] for _ in range(workers)]
    for index, firm in enumerate(ordered):
        chunks[index % workers].extend(firms[firm])
    result: dict[str, int | None] = {}
    with ProcessPoolExecutor(max_workers=workers) as pool:
        futures = [pool.submit(sticky_firm_chunk, chunk) for chunk in chunks if chunk]
        for future in futures:
            result.update(future.result())
    for doc in unlinked:
        result[str(doc["doc_id"])] = None
    return result


def sha_of_key_map(values: dict[str, str]) -> str:
    digest = hashlib.sha256()
    for key, value in sorted(values.items()):
        digest.update(f"{key}\t{value}\n".encode("utf-8"))
    return digest.hexdigest()


def read_ner_file(path: Path, expected_ids: set[str]) -> dict[str, dict[str, object]]:
    output: dict[str, dict[str, object]] = {}
    with path.open("r", encoding="utf-8", newline="") as stream:
        for row in csv.reader(stream, delimiter="\t"):
            if len(row) != 5 or row[0] not in expected_ids or row[0] in output:
                raise RuntimeError("NER checkpoint has a malformed, unexpected, or repeated key")
            output[row[0]] = {
                "ner_tokens": int(row[1]),
                "ner_tagged": int(row[2]),
                "ner_spans": int(row[3]),
                "ner_digest": row[4],
            }
    if set(output) != expected_ids:
        raise RuntimeError("NER checkpoint omits one or more expected document keys")
    return output


def valid_ner_receipt(receipt_path: Path, output_path: Path, expected: dict[str, object]) -> bool:
    if not receipt_path.is_file() or receipt_path.is_symlink() or not output_path.is_file() or output_path.is_symlink():
        return False
    try:
        receipt = json.loads(receipt_path.read_text(encoding="utf-8"))
        if any(receipt.get(key) != value for key, value in expected.items()):
            return False
        if receipt.get("complete") is not True or receipt.get("output_sha256") != file_sha(output_path):
            return False
        return True
    except (OSError, ValueError, TypeError):
        return False


def build_ner_cache(
    eligible: dict[str, dict[str, object]],
    run_dir: Path,
    java_helper: Path,
    jar: Path,
    model: Path,
    workers: int,
    heap_mb: int,
    label: str,
) -> dict[str, dict[str, object]]:
    targets = [doc for doc in eligible.values() if 1996 <= int(doc["fyear"]) <= 2013]
    by_year: dict[int, list[dict[str, object]]] = defaultdict(list)
    for doc in targets:
        by_year[int(doc["fyear"])].append(doc)
    for year_docs in by_year.values():
        year_docs.sort(key=lambda doc: str(doc["doc_id"]))

    python_hash = file_sha(Path(__file__))
    java_hash = file_sha(java_helper)
    jar_hash = file_sha(jar)
    model_hash = file_sha(model)
    clean_hashes = {str(doc["doc_id"]): str(doc["clean_hash"]) for doc in targets}
    source_hashes = {str(doc["doc_id"]): str(doc["source_hash"]) for doc in targets}
    headers = {
        year: canonical_rows_sha(docs, ["doc_id", "cik", "accession", "filing_date", "period_date", "gvkey", "fyear", "header_sha256"])
        for year, docs in by_year.items()
    }
    expected: dict[int, dict[str, object]] = {}
    existing: dict[str, dict[str, object]] = {}
    pending_years: list[int] = []
    doc_year = {str(doc["doc_id"]): year for year, docs in by_year.items() for doc in docs}
    for year, docs in sorted(by_year.items()):
        output = run_dir / "ner" / f"fy{year}.tsv"
        receipt = run_dir / "receipts" / f"fy{year}.json"
        key_sha = canonical_rows_sha(docs, ["doc_id"])
        source_sha = sha_of_key_map({str(doc["doc_id"]): str(doc["source_hash"]) for doc in docs})
        clean_sha = sha_of_key_map({str(doc["doc_id"]): str(doc["clean_hash"]) for doc in docs})
        meta = {
            "schema": 1,
            "label": label,
            "fyear": year,
            "rows": len(docs),
            "doc_ids_sha256": key_sha,
            "roster_sha256": headers[year],
            "source_keyed_sha256": source_sha,
            "clean_keyed_sha256": clean_sha,
            "python_sha256": python_hash,
            "java_sha256": java_hash,
            "jar_sha256": jar_hash,
            "model_sha256": model_hash,
        }
        expected[year] = meta
        if valid_ner_receipt(receipt, output, meta):
            existing.update(read_ner_file(output, {str(doc["doc_id"]) for doc in docs}))
        else:
            if receipt.exists() or output.exists() or receipt.is_symlink() or output.is_symlink():
                raise RuntimeError(f"Existing FY{year} NER receipt is stale; preserve it and choose a new run label")
            pending_years.append(year)

    if pending_years:
        queued = [doc for year in pending_years for doc in by_year[year]]
        manifest = run_dir / "ner" / "active_manifest.tsv"
        manifest.parent.mkdir(parents=True, exist_ok=True)
        rows_bytes = "".join(f"{doc['doc_id']}\t{doc['clean_path']}\n" for doc in queued).encode("utf-8")
        write_bytes_new(manifest, rows_bytes)
        log_path = run_dir / "ner" / f"java_{time.time_ns()}.stderr.log"
        command = [
            shutil.which("java") or "java",
            "-XX:-UsePerfData",
            f"-XX:ActiveProcessorCount={workers + 1}",
            f"-Djava.io.tmpdir={run_dir}",
            f"-Duser.home={run_dir}",
            f"-Xmx{heap_mb}m",
            "-cp", str(jar),
            str(java_helper), str(model), str(manifest), str(workers),
        ]
        expected_ids = {str(doc["doc_id"]) for doc in queued}
        year_counts = {year: len(by_year[year]) for year in pending_years}
        rows_by_year: dict[int, list[str]] = defaultdict(list)
        seen_ids: set[str] = set()
        expected_year = pending_years[0]
        done_marker = None
        ready_count = 0
        classified_count = 0
        started = time.monotonic()
        with log_path.open("x", encoding="utf-8") as stderr_stream:
            process = subprocess.Popen(command, cwd=ATTEMPT, stdout=subprocess.PIPE,
                                       stderr=stderr_stream, text=True, encoding="utf-8")
            assert process.stdout is not None
            for line in process.stdout:
                line = line.rstrip("\r\n")
                fields = line.split("\t")
                if fields[0] == "DONE":
                    if len(fields) != 2:
                        process.terminate()
                        raise RuntimeError("Malformed Java completion marker")
                    done_marker = int(fields[1])
                    continue
                if len(fields) != 5 or fields[0] not in expected_ids:
                    process.terminate()
                    raise RuntimeError("Java emitted a malformed or unexpected keyed output")
                doc_id = fields[0]
                if doc_id in seen_ids:
                    process.terminate()
                    raise RuntimeError("Java emitted a repeated document key")
                seen_ids.add(doc_id)
                year = doc_year[doc_id]
                if year != expected_year:
                    process.terminate()
                    raise RuntimeError("Java output order differs from the sorted year/key manifest")
                rows_by_year[year].append("\t".join(fields))
                if len(rows_by_year[year]) == year_counts[year]:
                    out_path = run_dir / "ner" / f"fy{year}.tsv"
                    receipt_path = run_dir / "receipts" / f"fy{year}.json"
                    payload = ("\n".join(rows_by_year[year]) + "\n").encode("utf-8")
                    write_bytes_new(out_path, payload)
                    receipt = dict(expected[year])
                    receipt.update({"complete": True, "output_sha256": sha256(payload), "seconds_through_year": round(time.monotonic() - started, 3)})
                    receipt_path.parent.mkdir(parents=True, exist_ok=True)
                    if receipt_path.exists() or receipt_path.is_symlink():
                        raise RuntimeError("Unexpected existing year receipt during this NER pass")
                    receipt_path.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
                    print(json.dumps({"event": "ner_year_complete", "fyear": year,
                                      "rows": year_counts[year], "receipt_sha256": file_sha(receipt_path)}), flush=True)
                    i = pending_years.index(year)
                    if i + 1 < len(pending_years):
                        expected_year = pending_years[i + 1]
                elif len(rows_by_year[year]) > year_counts[year]:
                    process.terminate()
                    raise RuntimeError("Java emitted more rows than the year manifest contains")
        return_code = process.wait()
        stderr_text = log_path.read_text(encoding="utf-8", errors="replace")
        loaded = Counter(re.findall(r"MODELREADY\t([0-9a-f]{24})(?=\r?\n)", stderr_text))
        classified = Counter(re.findall(r"CLASSIFIED\t([0-9a-f]{24})\t(\d+)\t(\d+)(?=\r?\n)", stderr_text))
        token_rows = Counter(tuple(row.split("\t")[:3]) for batch in rows_by_year.values() for row in batch)
        expected_total = sum(year_counts.values())
        if (return_code != 0 or done_marker != expected_total or seen_ids != expected_ids
                or len(expected_ids) != expected_total or loaded != Counter(expected_ids)
                or classified != token_rows or sum(token_rows.values()) != expected_total
                or stderr_text.count("MODELREADY\t") != expected_total
                or stderr_text.count("CLASSIFIED\t") != expected_total):
            raise RuntimeError("Java exit, classifier-load and result records must match the expected documents")
        for year in pending_years:
            year_output = run_dir / "ner" / f"fy{year}.tsv"
            rows = read_ner_file(year_output, {str(doc["doc_id"]) for doc in by_year[year]})
            existing.update(rows)
    if set(existing) != {str(doc["doc_id"]) for doc in targets}:
        raise RuntimeError("Complete NER cache does not match the current eligible roster")
    return existing


def boiler_year_task(payload: tuple[int, list[dict[str, object]]]) -> tuple[int, dict[str, int], dict[str, object]]:
    year, docs = payload
    counts, receipt = boiler_words(docs, block_size=32)
    return year, counts, receipt


def calculate_text_measures(
    eligible: dict[str, dict[str, object]], ner: dict[str, dict[str, object]]
) -> tuple[list[dict[str, object]], dict[str, object]]:
    by_year: dict[int, list[dict[str, object]]] = defaultdict(list)
    for doc in eligible.values():
        by_year[int(doc["fyear"])].append(doc)
    boiler: dict[str, int] = {}
    boiler_receipts: dict[str, object] = {}
    tasks = []
    for year, docs in sorted(by_year.items()):
        if 1996 <= year <= 2013:
            docs.sort(key=lambda doc: (str(doc["gvkey"]), str(doc["doc_id"])))
            tasks.append((year, docs))
    with ProcessPoolExecutor(max_workers=min(5, len(tasks) or 1)) as pool:
        futures = [pool.submit(boiler_year_task, task) for task in tasks]
        for future in futures:
            year, counts, receipt = future.result()
            boiler.update(counts)
            boiler_receipts[str(year)] = receipt
    boiler_receipts = dict(sorted(boiler_receipts.items()))
    sticky = sticky_words(list(eligible.values()), workers=5)

    result: list[dict[str, object]] = []
    for doc in sorted(eligible.values(), key=lambda item: (int(item["fyear"]), str(item["doc_id"]))):
        year = int(doc["fyear"])
        token = ner.get(str(doc["doc_id"]))
        words = int(doc["word_count"])
        span = int(token["ner_spans"]) if token else None
        tagged = int(token["ner_tagged"]) if token else None
        sticky_n = sticky.get(str(doc["doc_id"]))
        boiler_n = boiler.get(str(doc["doc_id"])) if 1996 <= year <= 2013 else None
        result.append({
            "doc_id": doc["doc_id"], "gvkey": doc["gvkey"], "fyear": year,
            "cik": doc["cik"], "accession": doc["accession"],
            "word_count": words,
            "redundant_words": int(doc["redundant_words"]),
            "boiler_words": boiler_n,
            "sticky_words": sticky_n,
            "specificity": 1000.0 * span / words if span is not None else None,
            "specificity_tagged": 1000.0 * tagged / words if tagged is not None else None,
            "hard_info_mix": float(doc["hard_info_mix"]),
            "informative_numbers": int(doc["informative_numbers"]),
            "fog": float(doc["fog"]),
            "ner_tokens": int(token["ner_tokens"]) if token else None,
            "ner_tagged_tokens": tagged,
            "ner_entity_spans": span,
            "ner_digest": token["ner_digest"] if token else "",
            "source_sha256": doc["source_hash"], "clean_sha256": doc["clean_hash"],
        })
    return result, boiler_receipts


def write_csv(path: Path, rows: list[dict[str, object]], fields: list[str]) -> str:
    import io
    buffer = io.StringIO(newline="")
    writer = csv.DictWriter(buffer, fieldnames=fields, lineterminator="\n")
    writer.writeheader()
    writer.writerows(rows)
    data = buffer.getvalue().encode("utf-8")
    write_bytes_new(path, data)
    return sha256(data)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--manifest", required=True)
    parser.add_argument("--java-helper", required=True)
    parser.add_argument("--label", default="dyer_main")
    parser.add_argument("--workers", type=int, default=12)
    parser.add_argument("--heap-mb", type=int, default=21600)
    parser.add_argument("--clean-workers", type=int, default=8)
    args = parser.parse_args()
    if not re.fullmatch(r"[A-Za-z0-9_]+", args.label):
        raise ValueError("Label must contain only letters, digits, and underscores")
    if (args.workers < 1 or args.workers > 14 or args.heap_mb < 20000 or args.heap_mb > 24000 or
            args.clean_workers < 1 or args.clean_workers > 8):
        raise ValueError("Use 1–14 NER workers, a 20,000–24,000 MB heap, and 1–8 cleaning workers")
    manifest_path = Path(args.manifest)
    if not manifest_path.is_absolute():
        manifest_path = (ATTEMPT / manifest_path).resolve()
    if manifest_path.is_symlink() or not manifest_path.is_file():
        raise RuntimeError("Candidate roster is not a regular private file")

    prep = json.loads((ATTEMPT / "preparation.json").read_text(encoding="utf-8"))
    work = json.loads((ATTEMPT / "work_item.json").read_text(encoding="utf-8"))
    file_vars, _ = prepared_reproduction.file_resources(GIT_ROOT, prep)
    roots = prepared_reproduction.filing_roots(GIT_ROOT, prep)
    lm_root = Path(roots["ACCTREPL_LM10X"])
    jar = Path(file_vars[work["prepared_file_variables"]["local_ner_jar"]])
    model = Path(file_vars[work["prepared_file_variables"]["local_ner_model"]])
    java_helper = Path(args.java_helper)
    if not java_helper.is_absolute():
        java_helper = (ATTEMPT / java_helper).resolve()
    for source in (jar, model, java_helper):
        if source.is_symlink() or not source.is_file():
            raise RuntimeError("Assigned Java/model sources are not regular files")

    rows = read_manifest(manifest_path, lm_root)
    run_dir = ATTEMPT / ".work" / "dyer" / args.label
    if run_dir.exists() and run_dir.is_symlink():
        raise RuntimeError("Private text workspace may not be a symlink")
    run_dir.mkdir(parents=True, exist_ok=True)
    manifest_hash = canonical_rows_sha(rows, ["doc_id", "cik", "accession", "filing_date", "period_date", "fyear", "gvkey", "source_path", "header_sha256"])
    manifest_receipt = run_dir / "input_manifest.json"
    manifest_info = {"rows": len(rows), "manifest_sha256": manifest_hash, "candidate_file_sha256": file_sha(manifest_path)}
    if manifest_receipt.exists():
        old = json.loads(manifest_receipt.read_text(encoding="utf-8"))
        if old != manifest_info:
            raise RuntimeError("Run label is already bound to another candidate roster")
    else:
        manifest_receipt.write_text(json.dumps(manifest_info, indent=2) + "\n", encoding="utf-8")

    started = time.monotonic()
    eligible = load_clean_docs(rows, run_dir, workers=args.clean_workers)
    counts = Counter(int(doc["fyear"]) for doc in eligible.values())
    print(json.dumps({"event": "cleaning_complete", "candidate_rows": len(rows),
                      "kept_3000_words": len(eligible), "kept_by_fyear": dict(sorted(counts.items())),
                      "manifest_sha256": manifest_hash}), flush=True)
    ner = build_ner_cache(eligible, run_dir, java_helper, jar, model, args.workers, args.heap_mb, args.label)
    measures, boiler_receipts = calculate_text_measures(eligible, ner)
    fields = [
        "doc_id", "gvkey", "fyear", "cik", "accession", "word_count", "redundant_words",
        "boiler_words", "sticky_words", "specificity", "specificity_tagged", "hard_info_mix",
        "informative_numbers", "fog", "ner_tokens", "ner_tagged_tokens", "ner_entity_spans",
        "ner_digest", "source_sha256", "clean_sha256",
    ]
    metrics_path = run_dir / "metrics.csv"
    if metrics_path.exists() or metrics_path.is_symlink():
        raise RuntimeError("Final metrics output already exists; choose a new run label")
    metrics_hash = write_csv(metrics_path, measures, fields)
    phrase_receipt = {
        "complete": True,
        "label": args.label,
        "candidate_manifest_sha256": manifest_hash,
        "python_sha256": file_sha(Path(__file__)),
        "java_sha256": file_sha(java_helper),
        "metrics_rows": len(measures),
        "metrics_sha256": metrics_hash,
        "boiler_by_fyear": boiler_receipts,
        "seconds": round(time.monotonic() - started, 3),
    }
    receipt_path = run_dir / "metrics_receipt.json"
    receipt_path.write_text(json.dumps(phrase_receipt, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"event": "text_pass_complete", "candidates": len(rows), "kept": len(eligible),
                      "metrics_rows": len(measures), "metrics_sha256": metrics_hash,
                      "clean_workers": args.clean_workers, "post_ner_measure_workers": 5,
                      "seconds": round(time.monotonic() - started, 3)}), flush=True)


if __name__ == "__main__":
    main()
