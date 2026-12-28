"""Reconstruct Campbell et al. filing text measures from the frozen local inputs.

The script reads only the prepared input-list TSV, the matching preparation
record, the assigned paper PDF, and the files named by the TSV. It writes all
derived material under the current attempt's data/ directory.
"""
from __future__ import annotations

import csv
import gzip
import hashlib
import html
import json
import os
import re
import sys
import unicodedata
import zipfile
from collections import Counter, defaultdict, deque
from dataclasses import dataclass
from datetime import datetime
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import unquote, urlsplit

import fitz


PAPER_ID = "W3121368557"
PREPARATION_SHA = "d258c7af945ed6858d0b56b3ebcc055c13db067f7f8877b2b4873195e866e0b9"
PDF_SHA = "5b5350dd6c15e66cd2f67bd6d8738669a16aa16da72653e98482fcae85a3eb3a"
EXPECTED_INPUTS = 15854
EXPECTED_PUBLIC = 15842
EXPECTED_LOCAL = 12
EXPECTED_SEC = 15841
EXPECTED_FILINGS = 15832
EXPECTED_INDEXES = 9
EXPECTED_DICTIONARY_ROWS = 382
EXPECTED_DICTIONARY_DISTINCT = 380
EXPECTED_EXPANDED_PHRASES = 461
EXPECTED_EXPANDED_DISTINCT = 459
EXPECTED_EXPANDED_SHA = "248b45218f5984bc344a6f8ff0462cb64788eea6a956268dd8cf601a73fed959"


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def atomic_text(path: Path, value: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(value, encoding="utf-8", newline="")
    tmp.replace(path)


def atomic_tsv(path: Path, header: list[str], rows: list[dict]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    with tmp.open("w", encoding="utf-8", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=header, delimiter="\t", lineterminator="\n")
        writer.writeheader()
        for row in rows:
            writer.writerow({name: row.get(name, "") for name in header})
    tmp.replace(path)


def batch_signature(items: list[dict], source_sha: str, dictionary_sha: str, index_sha: str) -> dict:
    identity = [{
        "input_id": item.get("id", ""),
        "source_url": item.get("source_url", ""),
        "sha256": item.get("sha256", ""),
        "bytes": item.get("bytes", None),
    } for item in items]
    return {
        "parser_sha256": source_sha,
        "preparation_sha256": PREPARATION_SHA,
        "pdf_sha256": PDF_SHA,
        "dictionary_sha256": dictionary_sha,
        "index_sha256": index_sha,
        "input_signature_sha256": sha256_text(json.dumps(identity, sort_keys=True, separators=(",", ":"))),
        "input_ids": [item.get("id", "") for item in items],
    }


def load_batch(path: Path, marker: Path, signature: dict) -> list[dict] | None:
    if not path.is_file() or not marker.is_file():
        return None
    try:
        recorded = json.loads(marker.read_text(encoding="utf-8"))
        if any(recorded.get(key) != value for key, value in signature.items()):
            return None
        if recorded.get("payload_sha256") != sha256_file(path):
            return None
        with path.open("r", encoding="utf-8", newline="") as stream:
            rows = list(csv.DictReader(stream, delimiter="\t"))
        if [row.get("input_id", "") for row in rows] != signature["input_ids"]:
            return None
        if recorded.get("row_count") != len(rows):
            return None
        return rows
    except (OSError, ValueError, KeyError, csv.Error):
        return None


def save_batch(path: Path, marker: Path, rows: list[dict], signature: dict) -> None:
    columns = sorted({key for row in rows for key in row})
    if "input_id" in columns:
        columns.remove("input_id")
    columns = ["input_id"] + columns
    atomic_tsv(path, columns, rows)
    record = dict(signature)
    record["row_count"] = len(rows)
    record["payload_sha256"] = sha256_file(path)
    atomic_text(marker, json.dumps(record, indent=2, sort_keys=True) + "\n")


def sha256_text(value: str) -> str:
    return hashlib.sha256(value.encode("utf-8")).hexdigest()


def project_root() -> Path:
    value = os.environ.get("ACCTREPL_PROJECT_ROOT", "").strip()
    if not value:
        raise RuntimeError("ACCTREPL_PROJECT_ROOT is not set")
    root = Path(value).resolve(strict=True)
    prep = root / "output" / "preparations" / "records" / f"{PAPER_ID}.json"
    if not prep.is_file():
        raise RuntimeError("the prepared record is unavailable under the project root")
    if sha256_file(prep) != PREPARATION_SHA:
        raise RuntimeError("the prepared record does not match the frozen assignment")
    return root


def read_prepared_manifest(root: Path) -> tuple[dict, list[dict], list[dict]]:
    prep_path = root / "output" / "preparations" / "records" / f"{PAPER_ID}.json"
    report = json.loads(prep_path.read_text(encoding="utf-8"))
    input_list_value = os.environ.get("ACCTREPL_INPUT_LIST", "").strip()
    if not input_list_value:
        raise RuntimeError("ACCTREPL_INPUT_LIST is not set")
    input_list = Path(input_list_value).resolve(strict=True)
    with input_list.open("r", encoding="utf-8-sig", newline="") as stream:
        reader = csv.DictReader(stream, delimiter="\t")
        if reader.fieldnames != ["ordinal", "input_id", "filename"]:
            raise RuntimeError("the prepared input list header is not ordinal/input_id/filename")
        rows = list(reader)

    declared = report.get("inputs", [])
    if report.get("paper_id") != PAPER_ID or len(declared) != EXPECTED_INPUTS:
        raise RuntimeError("the prepared record does not contain the expected assigned input set")
    if len(rows) != EXPECTED_INPUTS:
        raise RuntimeError("the prepared input list does not contain the expected number of entries")
    expected_ids = [entry.get("id", "") for entry in declared]
    actual_ids = [row.get("input_id", "") for row in rows]
    if actual_ids != expected_ids or len(set(actual_ids)) != EXPECTED_INPUTS:
        raise RuntimeError("the prepared input list does not match the frozen record by ID and order")
    for ordinal, (row, item) in enumerate(zip(rows, declared), start=1):
        if row.get("ordinal", "") != str(ordinal):
            raise RuntimeError("the prepared input list has a nonsequential ordinal")
        filename = row.get("filename", "").strip()
        if not filename:
            raise RuntimeError("a prepared input entry has an empty filename")
        path = Path(filename)
        if not path.is_file():
            raise RuntimeError("a prepared input entry does not resolve to a readable file")
        if item.get("kind") == "public_download" and item.get("bytes") is not None:
            if path.stat().st_size != int(item["bytes"]):
                raise RuntimeError("a public input length differs from the frozen preparation record")

    by_id = {item["id"]: item for item in declared}
    by_row = {row["input_id"]: row for row in rows}
    sec_items = [item for item in declared if item.get("id", "").startswith("sec_")]
    sec_index_items = [item for item in sec_items if urlsplit(item.get("source_url") or "").path.lower().endswith("index.html")]
    sec_doc_items = [item for item in sec_items if item not in sec_index_items]
    public_items = [item for item in declared if item.get("kind") == "public_download"]
    local_items = [item for item in declared if item.get("kind") == "local_resource"]
    if (len(public_items), len(local_items), len(sec_items), len(sec_doc_items), len(sec_index_items)) != (
        EXPECTED_PUBLIC, EXPECTED_LOCAL, EXPECTED_SEC, EXPECTED_FILINGS, EXPECTED_INDEXES
    ):
        raise RuntimeError("the prepared input set has unexpected public, local, filing, or index counts")
    return report, rows, declared


def normalize_cik(value: str) -> str:
    digits = re.sub(r"\D", "", value or "")
    if not digits:
        return ""
    return str(int(digits)).zfill(10)


def normalize_accession(value: str) -> str:
    digits = re.sub(r"\D", "", value or "")
    return digits if len(digits) == 18 else ""


def url_identity(url: str) -> tuple[str, str, str]:
    path = unquote(urlsplit(url).path)
    parts = [part for part in path.split("/") if part]
    cik = ""
    accession = ""
    after_edgar = False
    for index, part in enumerate(parts):
        if part.lower() == "data" and index > 0 and parts[index - 1].lower() == "edgar":
            after_edgar = True
            if index + 1 < len(parts):
                cik = normalize_cik(parts[index + 1])
            for later in parts[index + 2:]:
                accession = normalize_accession(later)
                if accession:
                    break
            break
    if not accession:
        for part in parts:
            accession = normalize_accession(part)
            if accession:
                break
    suffix = Path(parts[-1]).suffix.lower() if parts else ""
    if not after_edgar or not cik or not accession:
        raise RuntimeError("a SEC source URL does not contain a usable CIK and accession")
    return cik, accession, suffix


def read_bytes(path: Path) -> bytes:
    with path.open("rb") as stream:
        magic = stream.read(2)
    if magic == b"\x1f\x8b" or path.suffix.lower() == ".gz":
        with gzip.open(path, "rb") as stream:
            return stream.read()
    return path.read_bytes()


def decode_source(raw: bytes) -> str:
    # Latin-1 is a lossless one-byte bridge for older SEC HTML; HTML entities
    # and UTF-8 sequences are then handled by the HTML parser.
    return raw.decode("latin-1", errors="replace")


def parse_date(value: str) -> str:
    value = re.sub(r"\D", "", value or "")
    if len(value) >= 8:
        try:
            return datetime.strptime(value[:8], "%Y%m%d").strftime("%Y-%m-%d")
        except ValueError:
            return ""
    return ""


def sec_header(text: str) -> dict:
    doc_pos = re.search(r"<DOCUMENT\b", text, re.I)
    header = text[:doc_pos.start()] if doc_pos else text[:65536]
    ciks = list(dict.fromkeys(normalize_cik(x) for x in re.findall(
        r"(?im)^\s*CENTRAL\s+INDEX\s+KEY\s*:\s*([0-9]+)\s*$", header
    )))
    ciks = [x for x in ciks if x]
    def field(pattern: str) -> str:
        match = re.search(pattern, header, re.I | re.M)
        return match.group(1).strip() if match else ""
    form = field(r"^\s*CONFORMED\s+SUBMISSION\s+TYPE\s*:\s*([^\r\n<]+)")
    filed = field(r"^\s*FILED\s+AS\s+OF\s+DATE\s*:\s*([0-9]{8})")
    period = field(r"^\s*CONFORMED\s+PERIOD\s+OF\s+REPORT\s*:\s*([0-9]{8})")
    accession = normalize_accession(field(r"^\s*ACCESSION\s+NUMBER\s*:\s*([0-9-]+)"))
    return {
        "ciks": ciks,
        "form": form.upper(),
        "filed_date": parse_date(filed),
        "period_end": parse_date(period),
        "accession": accession,
        "header_bytes": min(len(header.encode("latin-1", errors="replace")), 65536),
    }


def sec_documents(text: str) -> list[dict]:
    starts = [match.start() for match in re.finditer(r"<DOCUMENT\b", text, re.I)]
    documents = []
    for number, start in enumerate(starts):
        end = starts[number + 1] if number + 1 < len(starts) else len(text)
        block = text[start:end]
        def val(tag: str) -> str:
            match = re.search(r"<" + tag + r"\s*>\s*([^\r\n<]+)", block, re.I)
            return match.group(1).strip() if match else ""
        typ = val("TYPE").upper()
        sequence = val("SEQUENCE")
        filename = val("FILENAME")
        body_match = re.search(r"<TEXT\s*>(.*?)(?:</TEXT\s*>|$)", block, re.I | re.S)
        body = body_match.group(1) if body_match else ""
        try:
            seqno = int(re.sub(r"\D", "", sequence) or "999999")
        except ValueError:
            seqno = 999999
        documents.append({"type": typ, "sequence": seqno, "filename": filename, "body": body})
    return documents


class PlainText(HTMLParser):
    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.parts: list[str] = []
        self.skip_depth = 0
    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        if tag.lower() in {"script", "style", "noscript", "svg"}:
            self.skip_depth += 1
    def handle_endtag(self, tag: str) -> None:
        if tag.lower() in {"script", "style", "noscript", "svg"} and self.skip_depth:
            self.skip_depth -= 1
        if not self.skip_depth and tag.lower() in {"p", "div", "br", "li", "tr", "h1", "h2", "h3", "h4", "h5", "h6"}:
            self.parts.append(" ")
    def handle_data(self, data: str) -> None:
        if not self.skip_depth:
            self.parts.append(data)


def visible_text(fragment: str) -> str:
    parser = PlainText()
    parser.feed(fragment)
    parser.close()
    value = html.unescape(" ".join(parser.parts))
    value = unicodedata.normalize("NFKC", value)
    value = re.sub(r"[\u2010-\u2015\u2212]", "-", value)
    value = re.sub(r"\s+", " ", value).strip()
    return value


class IndexParser(HTMLParser):
    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.cells: list[str] = []
        self.links: list[str] = []
        self.cell: list[str] | None = None
    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        attributes = dict(attrs)
        if tag.lower() in {"td", "th"}:
            self.cell = []
        if tag.lower() == "a" and attributes.get("href"):
            self.links.append(unquote(attributes["href"]))
    def handle_endtag(self, tag: str) -> None:
        if tag.lower() in {"td", "th"} and self.cell is not None:
            self.cells.append(re.sub(r"\s+", " ", " ".join(self.cell)).strip())
            self.cell = None
    def handle_data(self, data: str) -> None:
        if self.cell is not None:
            self.cell.append(data)


def index_meta(text: str) -> tuple[dict, list[str]]:
    parser = IndexParser()
    parser.feed(text)
    parser.close()
    plain = visible_text(text)
    def after(label: str, pattern: str) -> str:
        match = re.search(re.escape(label) + r"\s*[:]?\s*" + pattern, plain, re.I)
        return match.group(1) if match else ""
    filed = after("Filing Date", r"([0-9]{4}-[0-9]{2}-[0-9]{2}|[0-9]{8})")
    period = after("Period of Report", r"([0-9]{4}-[0-9]{2}-[0-9]{2}|[0-9]{8})")
    form = after("Form", r"(10-K(?:/A)?)")
    links = [link for link in parser.links if re.search(r"\.(?:htm|html)$", link, re.I)]
    return {"filed_date": parse_date(filed), "period_end": parse_date(period), "form": form.upper()}, links


BLOCK_TAGS = {"br", "hr", "p", "div", "li", "tr", "h1", "h2", "h3", "h4", "h5", "h6", "pre", "title"}
EMPH_TAGS = {"b", "strong", "h1", "h2", "h3", "h4", "h5", "u"}


class FilingBlocks(HTMLParser):
    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.blocks: list[tuple[str, bool]] = []
        self.current: list[tuple[str, bool]] = []
        self.stack: list[tuple[str, bool, bool]] = []
        self.skip_depth = 0
        self.emphasis = 0
    def flush(self) -> None:
        if not self.current:
            return
        value = " ".join(piece for piece, _ in self.current)
        value = unicodedata.normalize("NFKC", html.unescape(value))
        value = re.sub(r"[\u2010-\u2015\u2212]", "-", value)
        value = re.sub(r"\s+", " ", value).strip()
        if value:
            self.blocks.append((value, any(flag for _, flag in self.current)))
        self.current = []
    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        tag = tag.lower()
        attributes = {key.lower(): (value or "") for key, value in attrs}
        if tag in {"script", "style", "noscript", "svg"}:
            self.skip_depth += 1
            return
        if self.skip_depth:
            return
        if tag in BLOCK_TAGS:
            self.flush()
        style = attributes.get("style", "").lower()
        emphasized = tag in EMPH_TAGS or ((tag in {"font", "div", "p"}) and re.search(r"bold|underline", style) is not None)
        if emphasized:
            self.emphasis += 1
        self.stack.append((tag, emphasized, tag in {"script", "style", "noscript", "svg"}))
        if tag in {"br", "hr"}:
            self.flush()
    def handle_endtag(self, tag: str) -> None:
        tag = tag.lower()
        if tag in {"script", "style", "noscript", "svg"} and self.skip_depth:
            self.skip_depth -= 1
            return
        if self.skip_depth:
            return
        if tag in BLOCK_TAGS:
            self.flush()
        for index in range(len(self.stack) - 1, -1, -1):
            open_tag, emphasized, _ = self.stack[index]
            if open_tag == tag:
                if emphasized:
                    self.emphasis = max(0, self.emphasis - 1)
                del self.stack[index:]
                break
    def handle_startendtag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        self.handle_starttag(tag, attrs)
        self.handle_endtag(tag)
    def handle_data(self, data: str) -> None:
        if self.skip_depth:
            return
        value = re.sub(r"\s+", " ", data).strip()
        if value:
            self.current.append((value, self.emphasis > 0))


def count_words(text: str) -> int:
    return len(re.findall(r"(?u)\b[\w]+(?:['’\-][\w]+)*\b", text))


def syllables(word: str) -> int:
    value = re.sub(r"[^a-z]", "", word.lower())
    if not value:
        return 0
    groups = re.findall(r"[aeiouy]+", value)
    count = len(groups)
    if value.endswith("e") and not value.endswith(("le", "ye")) and count > 1:
        count -= 1
    if value.endswith("ed") and count > 1 and len(value) > 3 and value[-3] not in "td":
        count -= 1
    if value.endswith("es") and count > 1 and len(value) > 3 and value[-3] not in "sxz":
        count -= 1
    return max(1, count)


def fog_index(text: str) -> float | None:
    words = re.findall(r"(?u)\b[A-Za-z]+(?:['’\-][A-Za-z]+)*\b", text)
    if not words:
        return None
    protected = text
    for abbreviation in ("U.S.", "U.K.", "e.g.", "i.e.", "Inc.", "Co.", "Corp.", "No.", "vs."):
        protected = re.sub(re.escape(abbreviation), abbreviation.replace(".", "<P>"), protected, flags=re.I)
    sentence_count = max(1, len(re.findall(r"[.!?]+(?=\s|$)", protected)))
    complex_count = sum(syllables(word) >= 3 for word in words)
    return 0.4 * (len(words) / sentence_count + 100.0 * complex_count / len(words))


def pdf_dictionary(pdf_path: Path) -> tuple[list[dict], str]:
    if sha256_file(pdf_path) != PDF_SHA:
        raise RuntimeError("the assigned paper PDF does not match its frozen checksum")
    document = fitz.open(pdf_path)
    rows: list[dict] = []
    try:
        for page_number in range(49, 58):
            spans = []
            for block in document[page_number - 1].get_text("dict")["blocks"]:
                for line in block.get("lines", []):
                    if not line.get("spans"):
                        continue
                    value = "".join(span.get("text", "") for span in line["spans"])
                    spans.append((round(line["spans"][0]["origin"][0], 1), round(line["spans"][0]["origin"][1], 1),
                                  unicodedata.normalize("NFKC", value).strip()))
            keys = [value for value in spans if value[2] == "Keyword"]
            categories = [value for value in spans if value[2] == "Risk category"]
            if len(keys) != 2 or len(categories) != 2:
                raise RuntimeError("Table 9 column headings were not found as expected")
            top = keys[0][1]
            refs = min([y for _, y, value in spans if value == "References"] + [652])
            keep = sorted([(x, y, value) for x, y, value in spans if top < y < refs and value and value != "123"],
                          key=lambda item: (item[1], item[0]))
            for column in range(2):
                right = categories[1][0] - 0.5 if column == 0 else 420
                half = [item for item in keep if item[0] >= categories[column][0] - 0.5 and item[0] < right]
                leaders = [item for item in half if item[0] < categories[column][0] + 1.1]
                for row_number, (x, y, _) in enumerate(leaders, start=1):
                    next_y = leaders[row_number][1] if row_number < len(leaders) else 623
                    line_items = [item for item in half if y - 0.5 <= item[1] < next_y - 0.5]
                    category = " ".join(item[2] for item in line_items if item[0] < keys[column][0] - 1).replace("- ", "-")
                    term = " ".join(item[2] for item in line_items if item[0] >= keys[column][0] - 1).replace("- ", "-")
                    if not term:
                        raise RuntimeError("a Table 9 keyword row is empty")
                    rows.append({"category": category.strip(), "term": term.strip(), "page": page_number})
    finally:
        document.close()
    normalized = [unicodedata.normalize("NFKC", row["term"]).casefold().replace("–", "-") for row in rows]
    if len(rows) != EXPECTED_DICTIONARY_ROWS or len(set(normalized)) != EXPECTED_DICTIONARY_DISTINCT:
        raise RuntimeError("Table 9 row or normalized-pattern counts differ from the paper check")
    digest = hashlib.sha256(("\n".join(normalized) + "\n").encode("utf-8")).hexdigest()
    if digest != "1f59e5f60ff0167bb44bee9a0feefcb6de497eeda4d680722d9c973ec9dc0085":
        raise RuntimeError("Table 9 normalized-pattern checksum differs from the paper check")
    return rows, digest


def parenthetical_variants(value: str) -> set[str]:
    """Expand only the alternatives printed with a pipe in Appendix 3."""
    variants = {value.strip()}
    pending = [value.strip()]
    pattern = re.compile(r"\(([^()]*)\)")
    while pending:
        current = pending.pop()
        match = pattern.search(current)
        if not match:
            continue
        inside = match.group(1)
        if "|" not in inside:
            # Parentheses without a pipe are literal source text, not an
            # invitation to omit or rewrite words.
            continue
        pre, post = current[:match.start()], current[match.end():]
        variants.discard(current)
        alternatives = [part.strip() for part in inside.split("|") if part.strip()]
        for alternative in alternatives:
            expanded = pre + alternative + post
            if expanded not in variants:
                variants.add(expanded)
                pending.append(expanded)
    return variants


def normalize_phrase(value: str) -> str:
    value = unicodedata.normalize("NFKC", value)
    value = re.sub(r"[\u2010-\u2015\u2212]", "-", value)
    return re.sub(r"\s+", " ", value).strip()


def phrase_tokens(value: str, case_sensitive: bool) -> tuple[str, ...]:
    tokens = tuple(re.findall(r"\w+|[^\w\s]", normalize_phrase(value), flags=re.UNICODE))
    return tokens if case_sensitive else tuple(token.casefold() for token in tokens)


def is_case_sensitive(value: str) -> bool:
    uppercase = r"(?:[A-Z]{2,}(?:\.[A-Z]{1,})*|[A-Z](?:\.[A-Z])+\.)"
    return re.search(r"(?<!\w)" + uppercase + r"(?!\w)", value) is not None


class KeywordMatcher:
    """Token-level Aho–Corasick matcher with longest non-overlapping hits."""
    def __init__(self, patterns: list[dict]) -> None:
        self.patterns = patterns
        self.automata = {}
        for sensitive in (False, True):
            selected = [index for index, item in enumerate(patterns)
                        if item["case_sensitive"] == sensitive]
            if not selected:
                continue
            transitions: list[dict[str, int]] = [{}]
            failures = [0]
            outputs: list[list[int]] = [[]]
            for pattern_id in selected:
                state = 0
                for token in patterns[pattern_id]["tokens"]:
                    next_state = transitions[state].get(token)
                    if next_state is None:
                        next_state = len(transitions)
                        transitions[state][token] = next_state
                        transitions.append({})
                        failures.append(0)
                        outputs.append([])
                    state = next_state
                outputs[state].append(pattern_id)
            queue = deque()
            for child in transitions[0].values():
                queue.append(child)
            while queue:
                state = queue.popleft()
                for token, child in transitions[state].items():
                    queue.append(child)
                    fallback = failures[state]
                    while fallback and token not in transitions[fallback]:
                        fallback = failures[fallback]
                    failures[child] = transitions[fallback].get(token, 0)
                    outputs[child].extend(outputs[failures[child]])
            self.automata[sensitive] = (transitions, failures, outputs)

    def measure(self, text: str) -> tuple[int, dict[str, int], int]:
        normalized = normalize_phrase(text)
        raw_tokens = re.findall(r"\w+|[^\w\s]", normalized, flags=re.UNICODE)
        candidates: dict[tuple[int, int], set[str]] = {}
        for sensitive, (transitions, failures, outputs) in self.automata.items():
            tokens = raw_tokens if sensitive else [token.casefold() for token in raw_tokens]
            state = 0
            for end, token in enumerate(tokens, start=1):
                while state and token not in transitions[state]:
                    state = failures[state]
                state = transitions[state].get(token, 0)
                for pattern_id in outputs[state]:
                    item = self.patterns[pattern_id]
                    start = end - len(item["tokens"])
                    key = (start, end)
                    candidates.setdefault(key, set()).update(item["categories"])

        ordered = sorted(candidates.items(), key=lambda item: (-(item[0][1] - item[0][0]), item[0][0]))
        selected: list[tuple[tuple[int, int], set[str]]] = []
        for span, categories in ordered:
            if all(span[1] <= old[0][0] or span[0] >= old[0][1] for old in selected):
                selected.append((span, categories))
        category_counts: Counter[str] = Counter()
        for _, categories in selected:
            category_counts.update(categories)
        return len(selected), dict(category_counts), len(candidates) - len(selected)


def build_keyword_matcher(rows: list[dict]) -> tuple[KeywordMatcher, dict]:
    expanded = []
    grouped: dict[tuple[tuple[str, ...], bool], set[str]] = defaultdict(set)
    normalized_distinct = set()
    for row in rows:
        category = row["category"].strip()
        term = normalize_phrase(row["term"])
        for variant in parenthetical_variants(term):
            normalized = normalize_phrase(variant)
            if not normalized:
                continue
            expanded.append(normalized.casefold())
            normalized_distinct.add(normalized.casefold())
            sensitive = is_case_sensitive(normalized)
            tokens = phrase_tokens(normalized, sensitive)
            if tokens:
                grouped[(tokens, sensitive)].add(category)
    digest = hashlib.sha256(("\n".join(sorted(normalized_distinct)) + "\n").encode("utf-8")).hexdigest()
    if (len(expanded), len(normalized_distinct), digest) != (
        EXPECTED_EXPANDED_PHRASES, EXPECTED_EXPANDED_DISTINCT, EXPECTED_EXPANDED_SHA
    ):
        raise RuntimeError("Appendix 3 pipe expansion count or checksum differs from the source audit")
    patterns = [{"tokens": tokens, "case_sensitive": sensitive, "categories": categories}
                for (tokens, sensitive), categories in grouped.items()]
    matcher = KeywordMatcher(patterns)
    space_tokenized = [(tuple(value.split()), value) for value in sorted(normalized_distinct)]
    nested = sum(1 for longer, _ in space_tokenized if any(
        len(shorter) < len(longer) and any(longer[i:i + len(shorter)] == shorter
                                           for i in range(len(longer) - len(shorter) + 1))
        for shorter, _ in space_tokenized
    ))
    audit = {
        "expanded_alternatives": len(expanded),
        "expanded_distinct": len(normalized_distinct),
        "expanded_sha256": digest,
        "pipe_rows": sum("|" in row["term"] for row in rows),
        "hyphenated_distinct": sum("-" in value for value in normalized_distinct),
        "dotted_distinct": sum("." in value for value in normalized_distinct),
        "nested_longer_phrases": nested,
        "matching_policy": "longest non-overlapping phrase wins; punctuation tokens remain literal",
    }
    if audit["pipe_rows"] != 77 or audit["hyphenated_distinct"] != 6 or audit["dotted_distinct"] != 13 or nested != 86:
        raise RuntimeError("Appendix 3 parenthetical, punctuation, or nesting counts differ from the source audit")
    verify_dictionary_edges(rows)
    return matcher, audit


def verify_dictionary_edges(rows: list[dict]) -> None:
    pipe_row = next((row for row in rows if "|" in row["term"]), None)
    if pipe_row is None:
        raise RuntimeError("Appendix 3 has no pipe alternatives")
    term = normalize_phrase(pipe_row["term"])
    alternatives = sorted(parenthetical_variants(term))
    if len(alternatives) < 2:
        raise RuntimeError("a pipe alternative was not expanded")
    mini, _ = build_keyword_matcher_unchecked([pipe_row])
    if any(mini.measure(value)[0] != 1 for value in alternatives):
        raise RuntimeError("a printed pipe alternative does not match its literal phrase")
    bare = re.sub(r"\s*\([^()]*\|[^()]*\)\s*", " ", term).strip()
    if bare and mini.measure(bare)[0] != 0:
        raise RuntimeError("a pipe alternative incorrectly matches the bare prefix/suffix")
    dotted = next((value for row in rows for value in parenthetical_variants(normalize_phrase(row["term"]))
                   if "." in value), None)
    hyphenated = next((value for row in rows for value in parenthetical_variants(normalize_phrase(row["term"]))
                       if "-" in value), None)
    if dotted is None or hyphenated is None:
        raise RuntimeError("the dotted or hyphenated Appendix 3 examples are absent")
    dot_row = next(row for row in rows if dotted in parenthetical_variants(normalize_phrase(row["term"])))
    hyphen_row = next(row for row in rows if hyphenated in parenthetical_variants(normalize_phrase(row["term"])))
    dot_matcher, _ = build_keyword_matcher_unchecked([dot_row])
    hyphen_matcher, _ = build_keyword_matcher_unchecked([hyphen_row])
    if dot_matcher.measure(dotted)[0] != 1 or dot_matcher.measure(dotted.replace(".", ""))[0] != 0:
        raise RuntimeError("a dotted abbreviation did not retain its literal periods")
    if hyphen_matcher.measure(hyphenated)[0] != 1 or hyphen_matcher.measure(hyphenated.replace("-", ""))[0] != 0:
        raise RuntimeError("a hyphenated keyword did not retain its literal hyphen")
    acronym = next((value for row in rows for value in parenthetical_variants(normalize_phrase(row["term"]))
                    if is_case_sensitive(value)), None)
    if acronym is None:
        raise RuntimeError("no uppercase abbreviation is available for the case-sensitivity check")
    acronym_row = next(row for row in rows if acronym in parenthetical_variants(normalize_phrase(row["term"])))
    acronym_matcher, _ = build_keyword_matcher_unchecked([acronym_row])
    if acronym_matcher.measure(acronym)[0] != 1 or acronym_matcher.measure(acronym.lower())[0] != 0:
        raise RuntimeError("an uppercase abbreviation did not retain the source case rule")
    nested_pairs = []
    phrase_rows = []
    for row in rows:
        for value in parenthetical_variants(normalize_phrase(row["term"])):
            phrase_rows.append((phrase_tokens(value, False), value, row))
    for longer_tokens, longer_value, longer_row in phrase_rows:
        for shorter_tokens, shorter_value, shorter_row in phrase_rows:
            longer_space = tuple(normalize_phrase(longer_value).casefold().split())
            shorter_space = tuple(normalize_phrase(shorter_value).casefold().split())
            if len(shorter_space) >= len(longer_space):
                continue
            if any(longer_space[i:i + len(shorter_space)] == shorter_space
                   for i in range(len(longer_space) - len(shorter_space) + 1)):
                nested_pairs = [(longer_value, longer_row, shorter_value, shorter_row)]
                break
        if nested_pairs:
            break
    if not nested_pairs:
        raise RuntimeError("no nested Appendix 3 phrases were found")
    longer_value, longer_row, shorter_value, shorter_row = nested_pairs[0]
    nested, _ = build_keyword_matcher_unchecked([longer_row, shorter_row])
    if nested.measure(longer_value)[0] != 1:
        raise RuntimeError("nested phrases were not counted using the longest-match policy")


def build_keyword_matcher_unchecked(rows: list[dict]) -> tuple[KeywordMatcher, dict]:
    grouped: dict[tuple[tuple[str, ...], bool], set[str]] = defaultdict(set)
    for row in rows:
        term = normalize_phrase(row["term"])
        for variant in parenthetical_variants(term):
            sensitive = is_case_sensitive(variant)
            tokens = phrase_tokens(variant, sensitive)
            if tokens:
                grouped[(tokens, sensitive)].add(row["category"].strip())
    patterns = [{"tokens": tokens, "case_sensitive": sensitive, "categories": categories}
                for (tokens, sensitive), categories in grouped.items()]
    return KeywordMatcher(patterns), {}


def item_candidates(blocks: list[tuple[str, bool]]) -> list[dict]:
    candidates = []
    pattern = re.compile(r"^\s*item\s*([0-9]{1,2})(.*)$", re.I)
    suffix_pattern = re.compile(r"^\s*\.?\s*([a-z])(?=\s|[.:]|$)(.*)$", re.I)
    for index, (text, emphasized) in enumerate(blocks):
        match = pattern.match(text)
        if not emphasized or not match:
            continue
        number = match.group(1)
        rest = match.group(2)
        suffix_match = suffix_pattern.match(rest)
        suffix = suffix_match.group(1).upper() if suffix_match else ""
        if suffix_match:
            rest = suffix_match.group(2)
        label = rest.strip().lstrip(".:").strip()
        candidates.append({"index": index, "number": number + suffix, "label": label, "text": text})
    return candidates


def section_after(blocks: list[tuple[str, bool]], candidates: list[dict], candidate: dict) -> str:
    future = [entry["index"] for entry in candidates if entry["index"] > candidate["index"]]
    end = min(future) if future else len(blocks)
    return " ".join(text for text, _ in blocks[candidate["index"] + 1:end]).strip()


def choose_section(blocks: list[tuple[str, bool]], candidates: list[dict], number: str, required: tuple[str, ...], after: int | None = None) -> tuple[dict | None, str, int]:
    options = []
    for candidate in candidates:
        if candidate["number"] != number or (after is not None and candidate["index"] <= after):
            continue
        label = candidate["label"].casefold()
        if candidate["index"] + 1 < len(blocks):
            adjacent = blocks[candidate["index"] + 1][0].casefold()
            if any(token in adjacent[:180] for token in required):
                label = label + " " + adjacent[:180]
        if not any(token in label for token in required):
            continue
        content = section_after(blocks, candidates, candidate)
        options.append((count_words(content), candidate, content))
    if not options:
        return None, "", 0
    # A table-of-contents heading normally has only a short span before the
    # next item heading; choose the longest substantive body span.
    options.sort(key=lambda item: (item[0], item[1]["index"]), reverse=True)
    words, candidate, content = options[0]
    if words < 100:
        return None, "", len(options)
    return candidate, content, len(options)


def text_measures(fragment: str, matcher: KeywordMatcher) -> dict:
    blocks_parser = FilingBlocks()
    blocks_parser.feed(fragment)
    blocks_parser.close()
    blocks_parser.flush()
    blocks = blocks_parser.blocks
    candidates = item_candidates(blocks)
    rf_head, rf_text, rf_options = choose_section(blocks, candidates, "1A", ("risk factor",))
    mda_head, mda_text, mda_options = choose_section(
        blocks, candidates, "7", ("management", "discussion", "analysis")
    )
    item7a_head, item7a_text, item7a_options = choose_section(blocks, candidates, "7A", ("market risk",))
    item7a_present = item7a_head is not None
    item7a_after = bool(item7a_head and mda_head and item7a_head["index"] > mda_head["index"])
    ordered_1a_7 = bool(rf_head and mda_head and rf_head["index"] < mda_head["index"])
    order_ok = bool(ordered_1a_7 and (not item7a_present or item7a_after))
    all_three_ordered = bool(ordered_1a_7 and item7a_present and item7a_after)
    full_text = " ".join(text for text, _ in blocks)
    excluded = set()
    for head in (rf_head, mda_head):
        if head:
            future = [candidate["index"] for candidate in candidates if candidate["index"] > head["index"]]
            end = min(future) if future else len(blocks)
            excluded.update(range(head["index"], end))
    rest_text = " ".join(text for index, (text, _) in enumerate(blocks) if index not in excluded)
    rf_words = count_words(rf_text) if rf_head else None
    mda_words = count_words(mda_text) if mda_head else None
    all_words = count_words(full_text)
    if rf_head:
        rf_kw, category_counts, rf_overlap = matcher.measure(rf_text)
    else:
        rf_kw, rf_overlap, category_counts = None, None, {}
    if mda_head:
        mda_kw, _, mda_overlap = matcher.measure(mda_text)
    else:
        mda_kw, mda_overlap = None, None
    all_kw, _, all_overlap = matcher.measure(full_text)
    return {
        "is_html": int(bool(re.search(r"<\s*(?:html|body|table|p|div|span|font|b|strong)\b", fragment, re.I))),
        "rf_found": int(rf_head is not None),
        "mda_found": int(mda_head is not None),
        "item7a_found": int(item7a_present),
        "order_ok": int(order_ok),
        "all_three_ordered": int(all_three_ordered),
        "rf_options": rf_options,
        "mda_options": mda_options,
        "item7a_options": item7a_options,
        "rf_words": rf_words,
        "mda_words": mda_words,
        "all_words": all_words,
        "rf_kw": rf_kw,
        "mda_kw": mda_kw,
        "all_kw": all_kw,
        "rf_kw_overlap_suppressed": rf_overlap,
        "mda_kw_overlap_suppressed": mda_overlap,
        "all_kw_overlap_suppressed": all_overlap,
        "rf_fog": fog_index(rf_text) if rf_head else None,
        "mda_fog": fog_index(mda_text) if mda_head else None,
        "rest_fog": fog_index(rest_text) if rf_head or mda_head else None,
        "whole_fog": fog_index(full_text),
        "category_counts": category_counts,
        "heading_candidates": len(candidates),
        "reason": ("missing_item1a" if rf_head is None else
                   "missing_item7" if mda_head is None else
                   "wrong_item_order" if not order_ok else "ok"),
    }


def index_records(records: list[dict], rows_by_id: dict[str, dict]) -> tuple[dict, list[dict]]:
    indices = {}
    audits = []
    for item in records:
        source_url = item.get("source_url") or ""
        if not source_url or not urlsplit(source_url).path.lower().endswith("index.html"):
            continue
        cik, accession, _ = url_identity(source_url)
        path = Path(rows_by_id[item["id"]]["filename"])
        text = decode_source(read_bytes(path))
        meta, links = index_meta(text)
        indices[(cik, accession)] = {"item": item, "meta": meta, "links": links}
        audits.append({
            "input_id": item["id"], "target_cik": cik, "accession": accession,
            "filed_date": meta.get("filed_date", ""), "period_end": meta.get("period_end", ""),
            "form": meta.get("form", ""), "html_links": len(links),
        })
    return indices, audits


def parse_one_filing(item: dict, rows_by_id: dict[str, dict], index_map: dict,
                     matcher: KeywordMatcher) -> dict:
    source_url = item.get("source_url") or ""
    cik, accession, suffix = url_identity(source_url)
    path = Path(rows_by_id[item["id"]]["filename"])
    standalone = suffix in {".htm", ".html"}
    index = index_map.get((cik, accession))
    header = {"ciks": [], "form": "", "filed_date": "", "period_end": "", "accession": ""}
    primary_name = ""
    body = ""
    index_match = 0
    if standalone:
        body = decode_source(read_bytes(path))
        if index:
            header.update(index["meta"])
            links = [Path(unquote(link)).name.lower() for link in index["links"]]
            target_name = Path(urlsplit(source_url).path).name.lower()
            index_match = int(target_name in links)
            primary_name = target_name
        else:
            header["form"] = "10-K"
            primary_name = path.name.lower()
    else:
        raw_text = decode_source(read_bytes(path))
        header = sec_header(raw_text)
        docs = sec_documents(raw_text)
        matching = [doc for doc in docs if doc["type"] == "10-K"]
        primary = next((doc for doc in matching if doc["sequence"] == 1), None)
        if primary is None and matching:
            primary = min(matching, key=lambda doc: doc["sequence"])
        if primary:
            body = primary["body"]
            primary_name = primary["filename"].lower()
    target_in_header = int(cik in header.get("ciks", [])) if not standalone else int(bool(index))
    target_first = int(bool(header.get("ciks")) and header["ciks"][0] == cik) if not standalone else int(bool(index))
    header_accession_match = int(not header.get("accession") or header.get("accession") == accession)
    form = header.get("form", "")
    if standalone and not form:
        form = "10-K"
    document_is_html = bool(re.search(r"<\s*(?:html|body|table|p|div|span|font|b|strong)\b", body, re.I))
    if standalone:
        document_is_html = True
    measures = text_measures(body, matcher) if document_is_html else {
        "is_html": 0, "rf_found": 0, "mda_found": 0, "item7a_found": 0, "order_ok": 0,
        "all_three_ordered": 0, "rf_options": 0, "mda_options": 0, "item7a_options": 0,
        "rf_words": None, "mda_words": None,
        "all_words": None, "rf_kw": None, "mda_kw": None, "all_kw": None,
        "rf_kw_overlap_suppressed": None, "mda_kw_overlap_suppressed": None,
        "all_kw_overlap_suppressed": None,
        "rf_fog": None, "mda_fog": None, "rest_fog": None, "whole_fog": None,
        "category_counts": {}, "heading_candidates": 0, "reason": "not_html",
    }
    reason = measures["reason"]
    if not target_in_header:
        reason = "target_cik_not_in_header"
    elif not header_accession_match:
        reason = "accession_header_mismatch"
    elif form and form not in {"10-K", "10-K/A"}:
        reason = "not_10k"
    elif form == "10-K/A":
        reason = "amended_10k"
    elif standalone and not index_match:
        reason = "primary_index_mismatch"
    row = {
        "input_id": item["id"], "target_cik": cik, "accession": accession,
        "filed_date": header.get("filed_date", ""), "period_end": header.get("period_end", ""),
        "form": form, "source_kind": "standalone" if standalone else "submission",
        "primary_filename": primary_name, "header_cik_count": len(header.get("ciks", [])),
        "target_in_header": target_in_header, "target_first": target_first,
        "header_accession_match": header_accession_match, "index_match": index_match,
        "is_html": measures["is_html"], "rf_found": measures["rf_found"],
        "mda_found": measures["mda_found"], "item7a_found": measures["item7a_found"],
        "order_ok": measures["order_ok"], "all_three_ordered": measures["all_three_ordered"],
        "rf_options": measures["rf_options"], "mda_options": measures["mda_options"],
        "item7a_options": measures["item7a_options"], "heading_candidates": measures["heading_candidates"],
        "rf_words": measures["rf_words"], "mda_words": measures["mda_words"],
        "all_words": measures["all_words"], "rf_kw": measures["rf_kw"],
        "mda_kw": measures["mda_kw"], "all_kw": measures["all_kw"],
        "rf_kw_overlap_suppressed": measures["rf_kw_overlap_suppressed"],
        "mda_kw_overlap_suppressed": measures["mda_kw_overlap_suppressed"],
        "all_kw_overlap_suppressed": measures["all_kw_overlap_suppressed"],
        "rf_fog": measures["rf_fog"], "mda_fog": measures["mda_fog"],
        "rest_fog": measures["rest_fog"], "whole_fog": measures["whole_fog"],
        "reason": reason,
    }
    for name, value in measures.get("category_counts", {}).items():
        safe = re.sub(r"[^A-Za-z0-9]+", "_", name.strip()).strip("_").lower()
        row["rfcat_" + safe] = value
    return row


def ff48_map(records: list[dict], rows_by_id: dict[str, dict]) -> list[dict]:
    item = next((entry for entry in records if entry.get("id") == "ff48_sic_map"), None)
    if item is None:
        raise RuntimeError("the prepared FF48 reference is absent")
    path = Path(rows_by_id[item["id"]]["filename"])
    with zipfile.ZipFile(path) as archive:
        names = archive.namelist()
        if names != ["Siccodes48.txt"]:
            raise RuntimeError("the FF48 archive has an unexpected member list")
        text = archive.read("Siccodes48.txt").decode("latin-1")
    ranges = []
    current_code = None
    current_name = ""
    category = re.compile(r"^\s*(\d{1,2})\s+\S+\s+(.+?)\s*$")
    sic_range = re.compile(r"^\s*(\d{4})\s*-\s*(\d{4})\s+(.+?)\s*$")
    for line in text.splitlines():
        match = category.match(line)
        if match and not line.strip().startswith(tuple(str(i) + "000-" for i in range(10))):
            code = int(match.group(1))
            if 1 <= code <= 48:
                current_code = code
                current_name = match.group(2).strip()
                continue
        match = sic_range.match(line)
        if match and current_code is not None:
            ranges.append({"sic_lo": int(match.group(1)), "sic_hi": int(match.group(2)),
                           "ff48": current_code, "industry": current_name})
    if not ranges or len(set(row["ff48"] for row in ranges)) != 48:
        raise RuntimeError("the FF48 SIC-range table could not be parsed into all 48 industries")
    return ranges


def check_input_list(report: dict, rows: list[dict], records: list[dict]) -> list[dict]:
    audit = []
    for row, item in zip(rows, records):
        path = Path(row["filename"])
        expected = item.get("bytes")
        size_ok = expected is None or path.stat().st_size == int(expected)
        if item.get("kind") == "public_download" and not size_ok:
            raise RuntimeError("a public input length changed after runner validation")
        audit.append({"ordinal": row["ordinal"], "input_id": item["id"],
                      "kind": item.get("kind", ""), "size_ok": int(bool(size_ok))})
    return audit


def run(mode: str) -> int:
    root = project_root()
    report, list_rows, records = read_prepared_manifest(root)
    rows_by_id = {row["input_id"]: row for row in list_rows}
    input_audit = check_input_list(report, list_rows, records)
    sec_items = [item for item in records if item.get("id", "").startswith("sec_")]
    index_items = [item for item in sec_items if urlsplit(item.get("source_url") or "").path.lower().endswith("index.html")]
    filing_items = [item for item in sec_items if not urlsplit(item.get("source_url") or "").path.lower().endswith("index.html")]
    index_map, index_audit = index_records(records, rows_by_id)
    if len(index_audit) != EXPECTED_INDEXES:
        raise RuntimeError("not all assigned SEC index references were parsed")
    pdf = root / "papers" / "pdf" / f"{PAPER_ID}.pdf"
    dictionary_rows, dictionary_digest = pdf_dictionary(pdf)
    matcher, expansion_audit = build_keyword_matcher(dictionary_rows)

    data = Path.cwd() / "data"
    data.mkdir(parents=True, exist_ok=True)
    if mode == "smoke":
        item = filing_items[0]
        row = parse_one_filing(item, rows_by_id, index_map, matcher)
        if not row["input_id"] or not row["target_cik"] or not row["accession"]:
            raise RuntimeError("the actual SAS Python pipe could not read a named filing")
        atomic_text(data / "campbell_text_smoke.ok", "SMOKE_OK\n")
        print("TEXT_SMOKE_OK inputs=15854 filings=15832 indexes=9 dictionary=382/380")
        return 0

    source_sha = sha256_file(Path(__file__).resolve())
    index_signature = sha256_text(json.dumps([
        {"id": item.get("id", ""), "source_url": item.get("source_url", ""),
         "sha256": item.get("sha256", ""), "bytes": item.get("bytes", None)} for item in index_items
    ], sort_keys=True, separators=(",", ":")))
    dictionary_signature = sha256_text(dictionary_digest + expansion_audit["expanded_sha256"])
    batch_root = data / "campbell_text_batches"
    batch_root.mkdir(parents=True, exist_ok=True)
    batch_size = 250
    output_rows = []
    for start in range(0, len(filing_items), batch_size):
        batch_items = filing_items[start:start + batch_size]
        batch_number = start // batch_size + 1
        output_path = batch_root / f"batch_{batch_number:03d}.tsv"
        marker_path = batch_root / f"batch_{batch_number:03d}.json"
        signature = batch_signature(batch_items, source_sha, dictionary_signature, index_signature)
        cached = load_batch(output_path, marker_path, signature)
        if cached is not None:
            output_rows.extend(cached)
            print(f"TEXT_BATCH batch={batch_number} rows={len(cached)} cached=1")
            continue
        batch_rows = [parse_one_filing(item, rows_by_id, index_map, matcher) for item in batch_items]
        if [row["input_id"] for row in batch_rows] != signature["input_ids"]:
            raise RuntimeError("a filing batch returned an unexpected input ID order")
        save_batch(output_path, marker_path, batch_rows, signature)
        output_rows.extend(batch_rows)
        print(f"TEXT_BATCH batch={batch_number} rows={len(batch_rows)} cached=0")

    if len(output_rows) != EXPECTED_FILINGS or len({row["input_id"] for row in output_rows}) != EXPECTED_FILINGS:
        raise RuntimeError("the batch aggregate does not cover every assigned SEC filing exactly once")
    summary_counts = Counter()
    for row in output_rows:
        summary_counts["filings"] += 1
        summary_counts["html"] += int(row["is_html"])
        summary_counts["rf_found"] += int(row["rf_found"])
        summary_counts["mda_found"] += int(row["mda_found"])
        summary_counts["item7a_found"] += int(row["item7a_found"])
        summary_counts["ordered"] += int(row["order_ok"])
        summary_counts["all_three_ordered"] += int(row["all_three_ordered"])
        summary_counts["header_mismatch"] += int(not int(row["target_in_header"]) or not int(row["header_accession_match"]))
        summary_counts["multi_cik"] += int(int(row["header_cik_count"]) > 1)
        summary_counts["target_not_first"] += int(int(row["header_cik_count"]) > 1 and not int(row["target_first"]))
        summary_counts["standalone"] += int(row["source_kind"] == "standalone")
        summary_counts["standalone_index_match"] += int(row["source_kind"] == "standalone" and int(row["index_match"]))
        is_bare_primary = row["input_id"] in {"sec_fy06_primary2_0001", "sec_fy06_primary2_0002"}
        summary_counts["bare_filename"] += int(is_bare_primary)
        summary_counts["bare_filename_index_match"] += int(is_bare_primary and int(row["index_match"]))

    main_columns = [
        "input_id", "target_cik", "accession", "filed_date", "period_end", "form", "source_kind",
        "primary_filename", "header_cik_count", "target_in_header", "target_first", "header_accession_match",
        "index_match", "is_html", "rf_found", "mda_found", "item7a_found", "order_ok", "all_three_ordered",
        "rf_options", "mda_options", "item7a_options", "heading_candidates", "rf_words", "mda_words",
        "all_words", "rf_kw", "mda_kw",
        "all_kw", "rf_fog", "mda_fog", "rest_fog", "whole_fog", "reason",
        "rf_kw_overlap_suppressed", "mda_kw_overlap_suppressed", "all_kw_overlap_suppressed",
    ]
    category_columns = sorted({key for row in output_rows for key in row if key.startswith("rfcat_")})
    main_columns.extend(category_columns)
    atomic_tsv(data / "filing_text_features.tsv", main_columns, output_rows)
    atomic_tsv(data / "filing_input_audit.tsv", ["ordinal", "input_id", "kind", "size_ok"], input_audit)
    atomic_tsv(data / "filing_index_audit.tsv",
               ["input_id", "target_cik", "accession", "filed_date", "period_end", "form", "html_links"],
               index_audit)
    ranges = ff48_map(records, rows_by_id)
    atomic_tsv(data / "ff48_sic_map.tsv", ["sic_lo", "sic_hi", "ff48", "industry"], ranges)
    summary = {
        "paper_id": PAPER_ID,
        "preparation_sha256": PREPARATION_SHA,
        "input_entries": len(list_rows),
        "input_ids_unique": len(set(row["input_id"] for row in list_rows)),
        "input_sizes_checked": len(input_audit),
        "sec_observation_paths": summary_counts["filings"],
        "sec_indexes": len(index_audit),
        "standalone_primaries": summary_counts["standalone"],
        "standalone_index_matches": summary_counts["standalone_index_match"],
        "bare_filename_primaries": summary_counts["bare_filename"],
        "bare_filename_index_matches": summary_counts["bare_filename_index_match"],
        "multi_cik_headers": summary_counts["multi_cik"],
        "target_not_first": summary_counts["target_not_first"],
        "header_or_accession_mismatches": summary_counts["header_mismatch"],
        "html_primaries": summary_counts["html"],
        "item1a_extracted": summary_counts["rf_found"],
        "item7_extracted": summary_counts["mda_found"],
        "item7a_extracted": summary_counts["item7a_found"],
        "ordered_item1a_item7": summary_counts["ordered"],
        "ordered_item1a_item7_item7a": summary_counts["all_three_ordered"],
        "dictionary_rows": len(dictionary_rows),
        "dictionary_distinct": EXPECTED_DICTIONARY_DISTINCT,
        "dictionary_sha256": dictionary_digest,
        "dictionary_patterns": len(matcher.patterns),
        **expansion_audit,
        "ff48_ranges": len(ranges),
        "ff48_industries": len(set(row["ff48"] for row in ranges)),
    }
    if (summary["input_entries"], summary["input_ids_unique"], summary["sec_observation_paths"],
        summary["sec_indexes"], summary["standalone_primaries"], summary["standalone_index_matches"],
        summary["bare_filename_primaries"], summary["bare_filename_index_matches"],
        summary["multi_cik_headers"], summary["target_not_first"], summary["header_or_accession_mismatches"]) != (
        EXPECTED_INPUTS, EXPECTED_INPUTS, EXPECTED_FILINGS, EXPECTED_INDEXES, 9, 9, 2, 2, 409, 232, 0
    ):
        raise RuntimeError("the SEC input, issuer-header, or standalone-index audit differs from the prepared notes")
    atomic_text(data / "campbell_text_summary.json", json.dumps(summary, indent=2, sort_keys=True) + "\n")
    atomic_text(data / "campbell_text_full.ok", "TEXT_JOB_OK\n")
    print("TEXT_JOB_OK " + " ".join(f"{key}={value}" for key, value in summary.items()
                                   if isinstance(value, (int, str)) and key not in {"paper_id", "preparation_sha256", "dictionary_sha256"}))
    return 0


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in {"--smoke", "--full"}:
        print("TEXT_JOB_ERROR expected --smoke or --full", file=sys.stderr)
        return 2
    try:
        return run("smoke" if sys.argv[1] == "--smoke" else "full")
    except Exception as exc:
        print(f"TEXT_JOB_ERROR {type(exc).__name__}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
