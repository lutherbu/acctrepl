"""Private, deterministic Exhibit 10 screen for jar-9f26710aafff.

Only reads the exact filenames in ACCTREPL_INPUT_LIST and the SAS-exported
EXHIBITS metadata table.  It emits row-level flags only under the private
attempt data directory; stdout is limited to aggregate counts.
"""
from __future__ import annotations

import argparse
import binascii
import csv
import gzip
import hashlib
import html
from html.parser import HTMLParser
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from collections import Counter, defaultdict
from urllib.parse import unquote, urlparse

ACC_DASH = re.compile(r"(?<!\d)(\d{10}-\d{2}-\d{6})(?!\d)")
ACC_18 = re.compile(r"(?<!\d)(\d{18})(?!\d)")
DOC_OPEN = re.compile(r"<\s*DOCUMENT\s*>", re.I)
DOC_CLOSE = re.compile(r"</\s*DOCUMENT\s*>", re.I)
TEXT_OPEN = re.compile(r"<\s*TEXT\s*>", re.I)
TEXT_CLOSE = re.compile(r"</\s*TEXT\s*>", re.I)
TITLE_TERMS = ("sell", "sale", "order", "procurement", "supply", "supplier", "purchase", "purchaser")
AGREEMENT_TERMS = ("agreement", "agrmt", "agree", "agmt", "form", "plan", "contract", "letter", "confirmation", "commitment", "order", "no")
ROLE_TERMS = ("seller", "purchaser", "buyer", "subscriber", "producer", "carrier", "supplier", "customer", "consumer", "manufacturer")
SELLER_TERMS = ("seller", "supplier", "vendor", "manufacturer", "producer", "provider")
BUYER_TERMS = ("buyer", "purchaser", "customer", "consumer", "subscriber")
PRODUCT_TERMS = ("product", "products", "goods", "commodity", "commodities", "material", "materials", "component", "components", "equipment", "merchandise", "items", "parts", "service", "services", "support", "maintenance", "consulting")
OUTPUT_TERMS = ("product", "products", "goods", "commodity", "commodities", "merchandise", "service", "services", "deliverable", "deliverables")
RELATED_OUTPUT_TERMS = ("material", "materials", "component", "components", "equipment", "item", "items", "part", "parts")
EXCLUSION_TERMS = (
    "interest", "registration", "receivable", "acquisition", "merge", "real estate",
    "patent", "lease", "compensation plan", "real property", "property", "properties",
    "bonus", "financing", "equity", "loan", "debt", "lend", "borrow", "debenture",
    "incentive plan", "executive", "stock", "security", "securities", "bond", "option",
    "employee", "asset", "note", "land", "credit", "warrant", "residual", "rent",
    "share", "bank", "dollar", "employ",
)
EXCLUSION_RE = re.compile(
    r"\b(?:" + "|".join(re.escape(x).replace(r"\ ", r"\s+") for x in EXCLUSION_TERMS) + r")\b",
    re.I,
)
TITLE_RE = re.compile(r"\b(?:" + "|".join(TITLE_TERMS) + r")\b", re.I)
ROLE_RE = re.compile(r"\b(?:" + "|".join(ROLE_TERMS) + r")\b", re.I)
SELLER_RE = re.compile(r"\b(?:" + "|".join(SELLER_TERMS) + r")\b", re.I)
BUYER_RE = re.compile(r"\b(?:" + "|".join(BUYER_TERMS) + r")\b", re.I)
PRODUCT_ALT = r"(?:" + "|".join(PRODUCT_TERMS) + r")"
PRODUCT_RE = re.compile(r"\b" + PRODUCT_ALT + r"\b", re.I)
OUTPUT_ALT = r"(?:" + "|".join(OUTPUT_TERMS) + r")"
OUTPUT_RE = re.compile(r"\b" + OUTPUT_ALT + r"\b", re.I)
RELATED_OUTPUT_ALT = r"(?:" + "|".join(RELATED_OUTPUT_TERMS) + r")"
RELATED_OUTPUT_RE = re.compile(r"\b" + RELATED_OUTPUT_ALT + r"\b", re.I)
COMMERCIAL_ALT = r"(?:" + "|".join(OUTPUT_TERMS + RELATED_OUTPUT_TERMS) + r")"
COMMERCIAL_RE = re.compile(r"\b" + COMMERCIAL_ALT + r"\b", re.I)
INPUT_MATERIAL_RE = re.compile(r"\b(?:materials?|components?|equipment|items?|parts?|supplies|inputs?)\b", re.I)
TRANSFER_ONLY_RE = re.compile(
    r"\b(?:sale|purchase|transfer|assignment)\s+(?:of\s+)?(?:assets?|stock|equity|licenses?|licences?)\b"
    r"|\b(?:stock|equity|assets?|licenses?|licences?)\s+(?:purchase|transfer|assignment|agreement|sale)\b",
    re.I,
)
TRANSFER_ASSET_RE = re.compile(r"\b(?:sale|purchase|transfer|assignment)\s+(?:of\s+)?assets?\b|\bassets?\s+(?:purchase|transfer|assignment|agreement|sale)\b", re.I)
TRANSFER_STOCK_RE = re.compile(r"\b(?:sale|purchase|transfer|assignment)\s+(?:of\s+)?(?:stock|equity)\b|\b(?:stock|equity)\s+(?:purchase|transfer|assignment|agreement|sale)\b", re.I)
TRANSFER_LICENSE_RE = re.compile(r"\b(?:sale|purchase|transfer|assignment)\s+(?:of\s+)?licen[cs]es?\b|\blicen[cs]es?\s+(?:purchase|transfer|assignment|agreement|sale)\b", re.I)
EMPLOYMENT_RE = re.compile(
    r"\bemployment\s+(?:agreement|contract|plan|letter)\b"
    r"|\b(?:employee|executive|officer)\s+(?:separation|severance|termination)\s+(?:agreement|contract|plan|letter)\b"
    r"|\b(?:separation|severance)\s+(?:agreement|contract|plan|letter)\s+(?:for|with)\s+(?:an?\s+)?(?:employee|executive|officer)\b"
    r"|\btermination\s+of\s+employment\b",
    re.I,
)
GENERIC_EXHIBIT_TITLE_RE = re.compile(r"^(?:(?:exhibit|ex)[\s-]*)?10(?:[._ -]+\d+)*(?:\s*[.)]?)?$", re.I)
RED_TREAT_RE = re.compile(
    r"\bconfidential\s+treatment\b.{0,180}\b(?:request(?:ed|s|ing)?|requir(?:ed|es|ing)|redact(?:ed|ion)?)\b"
    r"|\b(?:request(?:ed|s|ing)?|requir(?:ed|es|ing))\b.{0,120}\bconfidential\s+treatment\b",
    re.I | re.S,
)
RED_REQ_RE = re.compile(r"\bconfidential\s+request\b", re.I)
RED_LINK_RE = re.compile(r"\bconfidential\b.{0,180}\bredact(?:ed|ing|ion)?\b|\bredact(?:ed|ing|ion)?\b.{0,180}\bconfidential\b", re.I | re.S)
NEGATED_REQUEST_RE = re.compile(
    r"\b(?:not|never|no\s+longer|no)\b[^.!?;\n]{0,100}\b(?:request(?:ed|ing)?|seek(?:ing|s|ought)?)\b[^.!?;\n]{0,100}\bconfidential\s+treatment\b"
    r"|\bconfidential\s+treatment\b[^.!?;\n]{0,100}\b(?:not|never|no\s+longer)\b[^.!?;\n]{0,60}\b(?:request(?:ed|ing)?|sought)\b",
    re.I,
)
MASK_RE = re.compile(r"(?:\*{3,}|\\\*{3,}|\\?\[(?:\s*\*{2,}\s*|redacted)\])", re.I)
CONFIDENTIAL_OMISSION_RE = re.compile(
    r"\bconfidential\s+(?:portions?|information|material|content)\b.{0,180}\b(?:omitted|removed|deleted|redacted)\b.{0,180}\b(?:filed\s+separately|separately\s+filed)\b"
    r"|\b(?:omitted|removed|deleted|redacted)\b.{0,180}\bconfidential\s+(?:portions?|information|material|content)\b.{0,180}\b(?:filed\s+separately|separately\s+filed)\b",
    re.I | re.S,
)
NAME_STOP = {
    "inc", "incorporated", "corp", "corporation", "co", "company", "llc", "ltd", "limited",
    "plc", "lp", "llp", "sa", "ag", "nv", "holdings", "holding", "group", "the",
    "and", "of", "a", "an", "international",
}
ROLE_CODING_SHA256 = "cfd15bb6915f0c29dbf21b77d07eadefae9f73d7fc792ff81a58beaac46d75bc"
ROLE_CODING_ROWS = 817
ROLE_CANDIDATE_EXHIBIT_ROWS = 818
ROLE_FORM_CANDIDATE_EXHIBIT_ROWS = 818
ROLE_FORM_CODING_ROWS = 817
ROLE_CODES = {"S", "B", "N", "U"}
PDF_EXTRACTION_COUNTS = Counter()
PDF_EXTRACTION_KEYS = (
    "calls", "uue_decode_failed", "uue_decode_succeeded", "command_missing",
    "command_error", "timeout", "nonzero_exit", "converter_empty_output",
    "converter_nonempty_output", "text_below_role_screen",
)


def normalize_acc(value: str) -> str:
    s = str(value or "").strip()
    m = ACC_DASH.search(s)
    if m:
        return m.group(1)
    m = ACC_18.search(s)
    if m:
        a = m.group(1)
        return a[:10] + "-" + a[10:12] + "-" + a[12:]
    return ""


def norm_seq(value: str) -> str:
    s = str(value or "").strip()
    if not s:
        return ""
    try:
        f = float(s)
        if f.is_integer():
            return str(int(f))
    except (TypeError, ValueError):
        pass
    return re.sub(r"\.0+$", "", s)


def read_inputs(list_path: str | None) -> tuple[dict[str, dict], dict[str, dict]]:
    if not list_path:
        list_path = os.environ.get("ACCTREPL_INPUT_LIST")
    if not list_path:
        raise RuntimeError("ACCTREPL_INPUT_LIST is not set")
    with open(list_path, newline="", encoding="utf-8-sig") as f:
        rows = list(csv.DictReader(f, delimiter="\t"))
    if not rows or not {"ordinal", "input_id", "filename"}.issubset(rows[0]):
        raise RuntimeError("prepared input list header is invalid")
    if len(rows) != 7588:
        raise RuntimeError(f"prepared input list count mismatch: {len(rows)}")
    if len({x["input_id"] for x in rows}) != len(rows):
        raise RuntimeError("prepared input list contains duplicate input IDs")
    runtime = {x["input_id"]: x for x in rows}
    prep_path = Path("preparation.json")
    if not prep_path.exists():
        raise RuntimeError("frozen preparation is not available from the attempt root")
    prep = json.loads(prep_path.read_text(encoding="utf-8"))
    metadata = {x["id"]: x for x in prep["inputs"]}
    sec = {}
    for iid, row in runtime.items():
        if not iid.startswith("sec_"):
            continue
        x = metadata.get(iid)
        if x is None:
            raise RuntimeError("SEC input list ID does not match the frozen preparation")
        loc = x.get("locator") or {}
        parts = [str(v) for v in loc.values() if isinstance(v, (str, int, float))]
        parts.extend([str(x.get("source_url") or ""), row["filename"]])
        hint = " ".join(parts)
        accs = {normalize_acc(p) for p in parts if normalize_acc(p)}
        if len(accs) != 1:
            raise RuntimeError("SEC input accession mapping is missing or ambiguous")
        rawpath = str(loc.get("path") or loc.get("relative_path") or "")
        source_path = rawpath or str(x.get("source_url") or "")
        suffix = Path(urlparse(source_path).path).suffix.lower()
        if not suffix:
            suffix = Path(row["filename"]).suffix.lower()
        if suffix in (".gz", ".txt"):
            kind = "submission"
        elif suffix in (".html", ".htm"):
            lowbase = Path(urlparse(source_path).path).name.lower()
            kind = "index" if lowbase.startswith("index.") else ("index" if suffix == ".html" else "direct")
        elif suffix in (".jpg", ".jpeg", ".png", ".gif", ".pdf"):
            kind = "image" if suffix in (".jpg", ".jpeg", ".png", ".gif") else "direct"
        else:
            kind = "unknown"
        sec[iid] = {
            "input_id": iid,
            "filename": row["filename"],
            "accession": next(iter(accs)),
            "kind": kind,
            "source_path": source_path,
            "hint": hint,
        }
    if len(sec) != 7580:
        raise RuntimeError(f"SEC input count mismatch: {len(sec)}")
    allacc = {x["accession"] for x in sec.values()}
    if len(allacc) != 7530:
        raise RuntimeError(f"assigned accession coverage mismatch: {len(allacc)}")
    return sec, metadata


class TextParser(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.parts: list[str] = []
        self.title_parts: list[str] = []
        self.in_title = False
        self.skip_depth = 0

    def handle_starttag(self, tag, attrs):
        tag = tag.lower()
        if tag in ("script", "style"):
            self.skip_depth += 1
        if tag == "title":
            self.in_title = True
        if tag in ("br", "p", "div", "li", "tr", "td", "th", "h1", "h2", "h3", "hr"):
            self.parts.append(" ")

    def handle_endtag(self, tag):
        tag = tag.lower()
        if tag in ("script", "style") and self.skip_depth:
            self.skip_depth -= 1
        if tag == "title":
            self.in_title = False
        if tag in ("p", "div", "li", "tr", "td", "th", "h1", "h2", "h3"):
            self.parts.append(" ")

    def handle_data(self, data):
        if self.skip_depth:
            return
        if self.in_title:
            self.title_parts.append(data)
        else:
            self.parts.append(data)


class IndexTextParser(HTMLParser):
    """Keep exhibit-index table rows separate while joining their cells."""
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.parts: list[str] = []
        self.skip_depth = 0

    def handle_starttag(self, tag, attrs):
        tag = tag.lower()
        if tag in ("script", "style"):
            self.skip_depth += 1
        elif tag == "tr" or tag in ("p", "div", "li", "br", "h1", "h2", "h3", "hr"):
            self.parts.append("\n")
        elif tag in ("td", "th"):
            self.parts.append(" ")

    def handle_endtag(self, tag):
        tag = tag.lower()
        if tag in ("script", "style") and self.skip_depth:
            self.skip_depth -= 1
        elif tag == "tr" or tag in ("p", "div", "li", "h1", "h2", "h3"):
            self.parts.append("\n")
        elif tag in ("td", "th"):
            self.parts.append(" ")

    def handle_data(self, data):
        if not self.skip_depth:
            self.parts.append(data)


def clean_text(body: str) -> tuple[str, str, str]:
    title = ""
    if re.search(r"%PDF-", body[:4096], re.I) or re.search(r"(?m)^begin\s+\d{3}\s+", body[:4096]):
        return pdf_text(body), "", "pdf"
    parser = TextParser()
    try:
        parser.feed(body)
        parser.close()
    except Exception:
        pass
    text = " ".join(" ".join(parser.parts).split())
    title = " ".join(" ".join(parser.title_parts).split())
    if len(text) < 40:
        plain = re.sub(r"<[^>]{1,200}>", " ", body)
        plain = html.unescape(plain)
        plain = " ".join(plain.split())
        if len(plain) > len(text):
            text = plain
    markup = bool(re.search(r"(?is)<(?:html|body|img|object|embed)\b|<!doctype\s+html", body[:20000]))
    return text, title, "html" if markup else "text"


def decode_uue(body: str) -> bytes | None:
    doc = body.encode("latin1", errors="ignore").strip()
    if doc.startswith(b"%PDF-"):
        return doc
    head = re.search(rb"(?im)^begin \d{3} [^<\r\n]{1,200}\r?\n", doc[:1500])
    if not head:
        return None
    lines = doc[head.end():].splitlines()
    out = bytearray()
    for i, original in enumerate(lines):
        line = original
        if line.strip() == b"end":
            result = bytes(out)
            return result if result.startswith(b"%PDF-") and b"%%EOF" in result[-1024:] else None
        if not line:
            continue
        if (line.startswith(b"..") and len(line) == 22) or (line.startswith(b"- -") and len(line) == 23):
            try:
                end_i = next(j for j in range(i + 1, len(lines)) if lines[j].strip() == b"end")
            except StopIteration:
                return None
            if any(z.strip() not in (b"", b"`") for z in lines[i + 1:end_i]):
                return None
            line = line[1:] if line.startswith(b"..") else line[2:]
            declared = (line[0] - 32) & 63
            if b"%%EOF" not in binascii.a2b_uu(line[:1 + ((declared * 8 + 5) // 6)]):
                return None
        count = (line[0] - 32) & 63
        if count > 45:
            return None
        try:
            decoded = binascii.a2b_uu(line)
        except binascii.Error as exc:
            try:
                end_i = next(j for j in range(i + 1, len(lines)) if lines[j].strip() == b"end")
            except StopIteration:
                return None
            if not (str(exc) == "Trailing garbage" and count % 3 != 0 and
                    len(line) == 1 + 4 * ((count + 2) // 3) and
                    all(z.strip() in (b"", b"`") for z in lines[i + 1:end_i])):
                return None
            chars = (count * 8 + 5) // 6
            decoded = binascii.a2b_uu(line[:1 + chars])
            padded = bytes([32 + 3 * ((count + 2) // 3)]) + line[1:]
            if decoded != binascii.a2b_uu(padded)[:count]:
                return None
        if len(decoded) != count:
            return None
        out.extend(decoded)
    return None


def pdftotext_environment() -> dict[str, str]:
    """Avoid SAS's library override for the independently installed Poppler tool."""
    env = os.environ.copy()
    env.pop("LD_LIBRARY_PATH", None)
    return env


def pdf_text(body: str) -> str:
    PDF_EXTRACTION_COUNTS["calls"] += 1
    raw = body.encode("latin1", errors="ignore")
    if b"%PDF-" not in raw[:4096]:
        decoded = decode_uue(body)
        if decoded is None:
            PDF_EXTRACTION_COUNTS["uue_decode_failed"] += 1
            return ""
        PDF_EXTRACTION_COUNTS["uue_decode_succeeded"] += 1
        raw = decoded
    try:
        p = subprocess.run(
            ["pdftotext", "-layout", "-", "-"],
            input=raw,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            check=False,
            timeout=60,
            env=pdftotext_environment(),
        )
    except subprocess.TimeoutExpired:
        PDF_EXTRACTION_COUNTS["timeout"] += 1
        return ""
    except OSError as exc:
        PDF_EXTRACTION_COUNTS["command_missing" if isinstance(exc, FileNotFoundError) else "command_error"] += 1
        return ""
    if p.returncode != 0:
        PDF_EXTRACTION_COUNTS["nonzero_exit"] += 1
        return ""
    text = p.stdout.decode("utf-8", errors="replace")
    PDF_EXTRACTION_COUNTS["converter_nonempty_output" if text.strip() else "converter_empty_output"] += 1
    return text


def text_runtime() -> str:
    """Report the text-extraction runtime that affects PDF screen eligibility."""
    try:
        p = subprocess.run(
            ["pdftotext", "-v"], stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            check=False, timeout=10, env=pdftotext_environment(),
        )
        raw = (p.stdout + p.stderr).decode("utf-8", errors="replace")
        match = re.search(r"(?im)^pdftotext version\s+([^\r\n]+)", raw)
        pdf_version = match.group(1).strip() if match else "unavailable"
    except (OSError, subprocess.TimeoutExpired):
        pdf_version = "unavailable"
    return (f"python={sys.version_info.major}.{sys.version_info.minor}.{sys.version_info.micro} "
            f"pdftotext={pdf_version} conversion_cache=none ld_library_path=removed_for_pdftotext")


def pdf_extraction_status() -> str:
    return " ".join(f"pdf_{key}={PDF_EXTRACTION_COUNTS.get(key, 0)}" for key in PDF_EXTRACTION_KEYS)


def parse_blocks(submission: str) -> tuple[list[dict], str, list[str]]:
    blocks = []
    preamble = submission[:DOC_OPEN.search(submission).start()] if DOC_OPEN.search(submission) else submission[:200000]
    fmatch = re.search(r"(?is)<\s*(?:COMPANY-CONFORMED-NAME|CONFORMED-NAME|COMPANY-NAME)\s*>\s*([^<\r\n]{2,200})", preamble)
    if not fmatch:
        fmatch = re.search(r"(?im)^\s*(?:COMPANY\s+CONFORMED\s+NAME|CONFORMED\s+NAME|COMPANY\s+NAME)\s*:\s*([^\r\n]{2,200})", preamble)
    filer = " ".join(fmatch.group(1).split()) if fmatch else ""
    former = [" ".join(x.split()) for x in re.findall(r"(?is)<\s*FORMER-(?:COMPANY-)?(?:CONFORMED-NAME|NAME)\s*>\s*([^<\r\n]{2,200})", preamble)]
    former.extend(" ".join(x.split()) for x in re.findall(r"(?im)^\s*FORMER\s+(?:COMPANY\s+)?(?:CONFORMED\s+)?NAME\s*:\s*([^\r\n]{2,200})", preamble))
    former = list(dict.fromkeys(x for x in former if x and x != filer))
    starts = list(DOC_OPEN.finditer(submission))
    for i, m in enumerate(starts):
        start = m.end()
        close = DOC_CLOSE.search(submission, start)
        next_start = starts[i + 1].start() if i + 1 < len(starts) else len(submission)
        end = close.start() if close and close.start() < next_start else next_start
        block = submission[start:end]
        textm = TEXT_OPEN.search(block)
        head = block[:textm.start()] if textm else block[:12000]
        def field(tag):
            q = re.search(r"(?im)^\s*<\s*" + re.escape(tag) + r"\s*>\s*([^\r\n<]*)", head)
            return " ".join(q.group(1).split()) if q else ""
        if textm:
            body = block[textm.end():]
            endm = TEXT_CLOSE.search(body)
            if endm:
                body = body[:endm.start()]
        else:
            body = block
        blocks.append({
            "sequence": norm_seq(field("SEQUENCE")),
            "filename": field("FILENAME"),
            "type": field("TYPE").upper(),
            "description": field("DESCRIPTION"),
            "body": body,
        })
    return blocks, filer, former


def open_submission(path: str) -> str:
    opener = gzip.open if path.lower().endswith(".gz") else open
    with opener(path, "rb") as f:
        raw = f.read()
    if raw[:2] == b"\x1f\x8b":
        raw = gzip.decompress(raw)
    return raw.decode("utf-8", errors="replace")


def norm_file(value: str) -> str:
    return re.sub(r"[^a-z0-9]+", "", Path(str(value or "").replace("\\", "/")).name.lower())


def match_doc(meta: dict, blocks: list[dict], direct: list[dict]) -> tuple[str, str, str]:
    seq = norm_seq(meta.get("sequence", ""))
    fname = str(meta.get("filename", "") or "").strip()
    same_seq = [b for b in blocks if seq and b["sequence"] == seq]
    if len(same_seq) == 1:
        return same_seq[0]["body"], "submission_sequence", "submission"
    if len(same_seq) > 1:
        exact = [b for b in same_seq if norm_file(b["filename"]) == norm_file(fname)]
        if len(exact) == 1:
            return exact[0]["body"], "submission_sequence_filename", "submission"
        return "", "duplicate_sequence", "unknown"
    nf = norm_file(fname)
    same_file = [b for b in blocks if nf and norm_file(b["filename"]) == nf]
    if len(same_file) == 1:
        return same_file[0]["body"], "submission_filename", "submission"
    exact_direct = [x for x in direct if nf and norm_file(Path(x["filename"]).name) == nf]
    if len(exact_direct) == 1:
        try:
            return open(Path(exact_direct[0]["filename"]).expanduser()).decode("utf-8", errors="replace"), "direct_filename", "direct"
        except (OSError, UnicodeDecodeError, AttributeError):
            try:
                raw = Path(exact_direct[0]["filename"]).read_bytes()
                return raw.decode("utf-8", errors="replace"), "direct_filename", "direct"
            except OSError:
                return "", "direct_unreadable", "direct"
    if len(direct) == 1 and not blocks:
        try:
            raw = Path(direct[0]["filename"]).read_bytes()
            return raw.decode("utf-8", errors="replace"), "single_direct", "direct"
        except OSError:
            return "", "direct_unreadable", "direct"
    return "", "no_sequence_or_filename_match", "unknown"


def tokenize(text: str) -> list[str]:
    return re.findall(r"(?u)\b[^\W_]+\b", text.lower())


def has_word(text: str, terms: tuple[str, ...]) -> bool:
    return re.search(r"\b(?:" + "|".join(re.escape(x) for x in terms) + r")\b", text, re.I) is not None


def fallback_title(text: str) -> bool:
    role = has_word(text, ROLE_TERMS)
    if not role:
        return False
    for sentence in re.split(r"(?<=[.!?;])\s+", text):
        if has_word(sentence, TITLE_TERMS) and has_word(sentence, AGREEMENT_TERMS):
            return True
    return False


def normalize_name(name: str) -> str:
    words = re.findall(r"[A-Za-z0-9]+", str(name or "").translate(str.maketrans({"’": "'", "‘": "'", "“": '"', "”": '"'})).lower())
    words = [w for w in words if w not in {"the", "a", "an", "hereinafter", "referred", "to", "as"} and (len(w) > 1 or w.isdigit())]
    return " ".join(words)


def mixed_license_direct_output(label: dict) -> bool:
    transfer_type = str(label.get("transfer_type", "") or "")
    return bool(
        "license" in transfer_type.split("+")
        and str(label.get("transfer_direct_output", "")) == "1"
    )


def crosses_named_party(gap: str) -> bool:
    if re.search(r"(?i)\bwhereas\b|;|\bbetween\b|[\"')}]\s*(?:,\s*)?and\b|\.\s+[A-Z]\d*\.|[:,]\s+and\s+[A-Z][a-z]", gap):
        return True
    if re.search(r"\b(?:and|with|between|from|to|by|of|for)\s+(?:the\s+)?(?:buyer|seller|supplier|vendor|purchaser|customer|licensee|provider|manufacturer|company|registrant)\b", gap, re.I):
        return True
    if re.search(r"\b(?:and|with|between|from|to|by|of|for)\s+(?:the\s+)?[A-Z][A-Za-z0-9&'.-]*(?:\s+[A-Z][A-Za-z0-9&'.-]*){0,3}\s+(?:Inc(?:orporated)?|Corp(?:oration)?|Co\.?|Company|LLC|L\.?P\.?|Ltd\.?|PLC)\b", gap):
        return True
    entity = re.search(r"\b(?i:and|with|between|from|to|by|of|for)\b\s+(?:the\s+)?(?P<name>[A-Z][A-Za-z0-9&'.-]*(?:\s+[A-Z][A-Za-z0-9&'.-]*){0,2})\b", gap)
    if entity and entity.group("name").split()[0].lower() not in {
        "new", "north", "south", "east", "west", "los", "san", "saint", "st", "fort", "mount", "mt", "delaware", "california", "massachusetts", "texas", "washington", "london", "united", "puerto", "district",
        "having", "being", "authorized", "organized", "incorporated", "formed", "maintaining", "whose", "which", "provided", "acting", "duly", "principal", "place", "offices", "business", "located", "address", "at", "in", "the", "a", "an", "also", "including",
    }:
        return True
    return False


def is_negated_clause(value: str) -> bool:
    text = re.sub(r"\bnot\s+only\b", "", str(value or ""), flags=re.I)
    return re.search(r"\b(?:not|never|neither|no\s+longer|no)\b", text, re.I) is not None


def has_affirmative_match(pattern: re.Pattern, text: str) -> bool:
    for match in pattern.finditer(text or ""):
        context = (text or "")[max(0, match.start() - 32):match.end()]
        if not is_negated_clause(context):
            return True
    return False


def name_variants(company: str | list[str] | tuple[str, ...], text: str) -> list[str]:
    names = list(company) if isinstance(company, (list, tuple)) else [str(company or "")]
    variants = []
    issuer_patterns = []
    text_norm = str(text or "").translate(str.maketrans({"’": "'", "‘": "'", "“": '"', "”": '"'}))
    text_norm = re.sub(r"\b(inc|corp|co|ltd|llc|plc)\.", r"\1", text_norm, flags=re.I)
    suffixes = {"inc", "incorporated", "corp", "corporation", "co", "company", "llc", "ltd", "limited", "plc", "lp", "llp", "sa", "ag", "nv"}
    for raw in names:
        cleaned = re.sub(r"\s*/\s*[A-Z]{2}\s*$", "", str(raw or "").strip(), flags=re.I)
        words = re.findall(r"[A-Za-z0-9]+", cleaned.lower())
        if words and words[0] == "the":
            words = words[1:]
        if not words:
            continue
        full = " ".join(words)
        candidates = [full]
        core = list(words)
        while core and core[-1] in suffixes:
            core.pop()
        if len(core) >= 2:
            candidates.append(" ".join(core))
        elif len(core) == 1 and core[0] not in suffixes and len(core[0]) >= 3:
            # Distinctive single-token legal names such as three-letter
            # issuers remain usable after suffix removal.
            candidates.append(core[0])
        if len(words) >= 3:
            candidates.append(" ".join(words[:2]))
        for candidate in candidates:
            compact_len = len(candidate.replace(" ", ""))
            min_len = 3 if len(candidate.split()) == 1 else 4
            if compact_len >= min_len and candidate not in variants:
                variants.append(candidate)
            pattern = r"\b" + r"\W+".join(re.escape(w) for w in candidate.split()) + r"\b"
            if pattern not in issuer_patterns:
                issuer_patterns.append(pattern)

    # Use an alias only when a full or suffix-normalized SEC-header name is
    # followed by an explicit local definition; legal suffix punctuation varies.
    alias_pattern = re.compile(
        r"(?P<gap>[^.!?;\n]{0,220}?)\s*\(\s*(?:"
        r"(?:(?:referred\s+to\s+herein\s+as|hereinafter(?:\s+referred\s+to\s+as)?|the|as)\s+"
        r"[\"']?(?P<marked>[A-Z][A-Z0-9& .'-]{1,59})[\"']?)|"
        r"[\"'](?P<quoted>[A-Z][A-Z0-9& .'-]{1,59})[\"']"
        r")\s*\)",
        re.I,
    )
    for issuer_pattern in issuer_patterns:
        for m in re.finditer(issuer_pattern + alias_pattern.pattern, text_norm, re.I):
            if crosses_named_party(m.group("gap")):
                continue
            alias = normalize_name(m.group("marked") or m.group("quoted") or "")
            if 1 <= len(alias.replace(" ", "")) <= 60 and alias not in variants:
                variants.append(alias)
    return variants


def role_hits(text: str, company: str | list[str] | tuple[str, ...], title: str = "") -> tuple[bool, bool, str, str, str]:
    variants = name_variants(company, text)
    if not variants:
        return False, False, "issuer_name_unavailable", "", ""
    # Bind role words and actions to the filer or a directly defined alias.
    # Sentence and short-clause limits prevent a later supplier's obligation
    # from being assigned to a buyer mentioned earlier in the sentence.
    # Remove periods from common legal suffixes so sentence-local patterns do
    # not stop at "Inc." while still preventing a role from leaking across a
    # sentence to another named party.
    text_original = str(text or "").translate(str.maketrans({"’": "'", "‘": "'", "“": '"', "”": '"'}))
    text_original = re.sub(r"\b(inc|corp|co|ltd|llc|plc)\.", r"\1", text_original, flags=re.I)
    text_low = text_original.lower()
    connectors = re.compile(r"\b(?:and|or|with|from|between|by|to|of|for)\b", re.I)

    def variant_core(variant: str) -> str:
        return r"\W+".join(re.escape(w) for w in variant.split())

    def direct_product_object(sentence: str, action_end: int) -> bool:
        tail = sentence[action_end:action_end + 130]
        context = re.search(
            r"\b(?:for|regarding|concerning|about|as\s+to|with\s+respect\s+to|in\s+connection\s+with)\b"
            r"|\b(?:to|for)\s+(?:manufactur\w*|produc\w*|process\w*|assembl\w*|fabricat\w*|pack\w*|finish\w*|convert\w*)\b",
            tail,
            re.I,
        )
        if context:
            tail = tail[:context.start()]
        if OUTPUT_RE.search(tail[:100]):
            return True
        recent = sentence[max(0, action_end - 24):action_end]
        verb = re.search(r"\b(sell|sells|sold)\b\s*$", recent, re.I)
        return bool(verb and RELATED_OUTPUT_RE.search(tail[:100]))

    def linked_role(terms: tuple[str, ...]) -> bool:
        role = r"(?:" + "|".join(re.escape(x) for x in terms) + r")"
        patterns = (
            # The role follows the issuer in a party-label definition, which
            # can include a short jurisdiction/address description.
            r"\b{v}\b(?P<gap>[^.!?;\n]{{0,220}})\(\s*(?:the\s+)?[\"']?" + role + r"[\"']?\s*\)",
            # Direct copular and capacity definitions after the legal name.
            r"\b{v}\b(?P<gap>[^.!?;\n]{{0,220}})\b(?:is|shall\s+be|will\s+be|acts?\s+as|serves?\s+as|means|defined\s+as|in\s+its\s+capacity\s+as|in\s+the\s+capacity\s+of)\b(?P<after>[^.!?;\n]{{0,40}})\b" + role + r"\b",
            # Role-first definitions, including labels in a signature block.
            r"\b" + role + r"\b(?P<gap>[^.!?;\n]{{0,100}})(?:\b(?:is|shall\s+be|will\s+be|means|defined\s+as)\b|[:=])(?P<after>[^.!?;\n]{{0,100}})\b{v}\b",
        )
        for variant in variants:
            v = variant_core(variant)
            for template in patterns:
                pattern = template.format(v=v)
                for m in re.finditer(pattern, text_original, re.I):
                    gap = m.groupdict().get("gap", "")
                    after = m.groupdict().get("after", "")
                    if (not crosses_named_party(gap) and not crosses_named_party(after)
                            and not is_negated_clause(m.group(0))
                            and not re.search(r"\b(?:sell|sells|sold|supply|supplies|supplied|deliver|delivered|provide|provided|purchase|purchased|buy|bought|by|from|to|for|and|with)\b", after, re.I)):
                        return True
        return False

    def signature_role(terms: tuple[str, ...]) -> bool:
        role = r"(?:" + "|".join(re.escape(x) for x in terms) + r")"
        sig_marks = [m.end() for m in re.finditer(r"\b(?:in\s+witness\s+whereof|signatures?\s*(?:of|:)|accepted\s+by|agreed\s+and\s+accepted)\b", text_low)]
        for start in sig_marks:
            segment = text_original[start:start + 1800]
            for variant in variants:
                v = variant_core(variant)
                for m in re.finditer(r"\b" + v + r"\b(?P<gap>[^.!?;\n]{0,260})\b" + role + r"\b", segment, re.I):
                    if not crosses_named_party(m.group("gap")):
                        return True
                for m in re.finditer(r"\b" + role + r"\b(?P<gap>[^.!?;\n]{0,120})[:=]?[^.!?;\n]{0,80}\b" + v + r"\b", segment, re.I):
                    if not crosses_named_party(m.group("gap")):
                        return True
        return False

    seller_signature = signature_role(SELLER_TERMS)
    buyer_signature = signature_role(BUYER_TERMS)
    seller_defined = linked_role(SELLER_TERMS) or seller_signature
    buyer_defined = linked_role(BUYER_TERMS) or buyer_signature
    sale_to_issuer_title = False
    for variant in variants:
        title_match = re.search(
            r"\b(?:sale|sales|purchase|procurement|order|supply|delivery)\b[^.!?;]{0,90}\bto\s+(?:the\s+)?" + r"\b" + variant_core(variant) + r"\b",
            title, re.I,
        )
        if title_match and not is_negated_clause(title[max(0, title_match.start() - 24):title_match.end()]):
            sale_to_issuer_title = True
            break
    seller_action = False
    seller_action_passive = False
    buyer_action = False
    seller_actions = r"(?:sell|sells|sold|supply|supplies|supplied|deliver|delivers|delivered|manufacture|manufactures|manufactured|produce|produces|produced|provide|provides|provided|perform|performs|performed|render|renders|rendered|furnish|furnishes|furnished|distribute|distributes|distributed)"
    passive_seller_actions = r"(?:sold|supplied|delivered|manufactured|produced|provided|performed|rendered|furnished|distributed)"
    buyer_actions = r"(?:buy|buys|bought|purchase|purchases|purchased|order|orders|ordered|receive|receives|received|license|licenses|licensed)"
    obligation = r"(?:shall|will|agrees?\s+to|undertakes?\s+to|is\s+obligated\s+to)"
    counterparty_purchase = False
    payment_to_issuer = False
    # 'Customer' is deliberately omitted here because the SEC header party can
    # itself be defined as Customer. Explicit 'from Issuer' purchase clauses
    # below cover counterparties labeled Customer without reusing that role as
    # evidence against the filer.
    counterparty_terms = r"(?:buyer|purchaser|client|licensee|distributor)"
    # Exclude the noun phrase "purchase order(s)" from directional purchase
    # evidence. The verb purchase remains eligible, and order-origin wording
    # alone is not a seller-side transaction.
    purchase_verb = r"(?:buy|buys|bought|purchase(?![-\s]+orders?\b)|purchases(?![-\s]+orders?\b)|purchased)"
    counterparty_actions = r"(?:" + purchase_verb + r"|license|licenses|licensed)"
    purchase_from_actions = r"(?:" + purchase_verb + r"|license|licenses|licensed)"
    for sentence in re.split(r"[.!?;\n]+", text_low):
        if not COMMERCIAL_RE.search(sentence):
            continue
        for variant in variants:
            v = variant_core(variant)
            # Only treat the filer as the grammatical subject of a product
            # obligation or an immediate active sales verb. Other party names
            # and connectors between the issuer and verb remain unresolved.
            for action_re in (
                r"\b" + v + r"\b(?P<gap>[^.!?;\n]{0,42})\b" + obligation + r"\b\s+(?:(?:promptly|timely|immediately|hereby|duly)\s+)?" + seller_actions + r"\b",
                r"\b" + v + r"\b(?P<gap>[^.!?;\n]{0,30})\b" + seller_actions + r"\b",
            ):
                for m in re.finditer(action_re, sentence):
                    if (not is_negated_clause(m.group(0)) and not connectors.search(m.group("gap")) and not PRODUCT_RE.search(m.group("gap"))
                            and direct_product_object(sentence, m.end())):
                        seller_action = True
            passive_re = (
                r"\b(?P<object>" + COMMERCIAL_ALT + r")\b(?P<object_gap>[^.!?;\n]{0,70})\b"
                r"(?:(?:is|are|was|were|will\s+be|shall\s+be|may\s+be|to\s+be|being|been)\s+)?"
                + r"(?P<passive_verb>" + passive_seller_actions + r")\b"
                r"(?:\s+(?:directly|promptly|timely|immediately|hereby|duly|thereunder))*\s+by\s+(?:the\s+)?" + v + r"\b"
            )
            for passive_match in re.finditer(passive_re, sentence):
                object_gap = passive_match.group("object_gap")
                intervening_action = re.search(
                    r"\b(?:and|or|by|from|buy|bought|purchas\w*|order\w*|manufactur\w*|produc\w*|deliver\w*|supply\w*|provid\w*)\b",
                    object_gap,
                    re.I,
                )
                output_term = passive_match.group("object")
                core_output = bool(OUTPUT_RE.fullmatch(output_term))
                sold_related_output = passive_match.group("passive_verb").lower() == "sold" and bool(RELATED_OUTPUT_RE.fullmatch(output_term))
                if (not is_negated_clause(passive_match.group(0)) and not intervening_action
                        and (core_output or sold_related_output)):
                    seller_action = True
                    seller_action_passive = True
            for action_re in (
                r"\b" + v + r"\b(?P<gap>[^.!?;\n]{0,42})\b" + obligation + r"\b\s+(?:(?:promptly|timely|immediately|hereby|duly)\s+)?" + buyer_actions + r"\b",
                r"\b" + v + r"\b(?P<gap>[^.!?;\n]{0,30})\b" + buyer_actions + r"\b",
            ):
                for m in re.finditer(action_re, sentence):
                    if not is_negated_clause(m.group(0)) and not connectors.search(m.group("gap")) and not PRODUCT_RE.search(m.group("gap")):
                        buyer_action = True
            # A customer/licensee buying a deliverable from the issuer is a
            # supplier-side transaction even though the issuer is the object
            # of the purchase sentence rather than its grammatical subject.
            counterparty_patterns = (
                # A buyer role purchases the output explicitly from the issuer.
                r"\b" + counterparty_terms + r"\b[^.!?;\n]{0,90}(?:\b" + obligation + r"\b[^.!?;\n]{0,45})?\b" + counterparty_actions + r"\b[^.!?;\n]{0,90}\b" + COMMERCIAL_ALT + r"\b[^.!?;\n]{0,55}\bfrom\s+(?:the\s+)?" + v + r"\b",
                # An unlabelled purchase remains directional only when the
                # clause states that the output is purchased from the issuer.
                r"\b" + purchase_from_actions + r"\b[^.!?;\n]{0,90}\b" + COMMERCIAL_ALT + r"\b[^.!?;\n]{0,55}\bfrom\s+(?:the\s+)?" + v + r"\b",
                r"\b" + purchase_from_actions + r"\b[^.!?;\n]{0,55}\bfrom\s+(?:the\s+)?" + v + r"\b[^.!?;\n]{0,65}\b" + COMMERCIAL_ALT + r"\b",
                r"\b" + COMMERCIAL_ALT + r"\b[^.!?;\n]{0,70}\b" + purchase_verb + r"\b[^.!?;\n]{0,65}\bfrom\s+(?:the\s+)?" + v + r"\b",
            )
            for sale_re in counterparty_patterns:
                sale_match = re.search(sale_re, sentence)
                if sale_match and not is_negated_clause(sentence[max(0, sale_match.start() - 32):sale_match.end()]):
                    issuer_as_buyer = re.search(r"\b(?:by|ordered\s+by|purchased\s+by)\s+(?:the\s+)?" + v + r"\b", sentence[sale_match.start():sale_match.end() + 60], re.I)
                    if issuer_as_buyer:
                        continue
                    counterparty_purchase = True
            payment_re = (
                r"\b" + counterparty_terms + r"\b[^.!?;\n]{0,100}\b(?:shall\s+)?(?:pay|pays|paid|make\s+payment|remit)\b"
                r"[^.!?;\n]{0,80}\b(?:to|payable\s+to)\s+(?:the\s+)?" + v + r"\b"
            )
            payment_match = re.search(payment_re, sentence)
            issuer_is_payer = re.search(
                r"\b" + v + r"\b[^.!?;\n]{0,24}\b(?:(?:shall|will|must)\s+)?(?:pay|pays|paid|make\s+payment|make\s+payments|remit|remits|remitted)\b",
                sentence,
                re.I,
            )
            if payment_match and COMMERCIAL_RE.search(sentence) and not issuer_is_payer and not is_negated_clause(sentence[max(0, payment_match.start() - 32):payment_match.end()]):
                payment_to_issuer = True
            direct_payment_re = (
                r"\b(?:pay|pays|paid|make\s+payment|make\s+payments|remit|remits|remitted)\b"
                r"[^.!?;\n]{0,40}\b(?:to|payable\s+to)\s+(?:the\s+)?" + v + r"\b"
            )
            direct_payment_match = re.search(direct_payment_re, sentence)
            if direct_payment_match and COMMERCIAL_RE.search(sentence) and not issuer_is_payer and not is_negated_clause(sentence[max(0, direct_payment_match.start() - 32):direct_payment_match.end()]):
                payment_to_issuer = True
    agent_defined = linked_role(("agent",))
    commission_only = agent_defined and bool(re.search(r"\bcommissions?\b", text_low)) and not seller_defined
    counterparty_payment_match = re.search(
            r"\b" + counterparty_terms + r"\b[^.!?;\n]{0,120}\b(?:pay|pays|paid|price|invoice|payment)\b"
            r"[^.!?;\n]{0,100}\b(?:seller|supplier|vendor|manufacturer|provider|licensor)\b",
            text_low,
    )
    counterparty_pays_defined_role = bool(
        seller_defined and counterparty_payment_match and not is_negated_clause(counterparty_payment_match.group(0))
    )
    priced_defined_role = bool(
        seller_defined and COMMERCIAL_RE.search(text_low) and re.search(r"\b(?:unit\s+price|purchase\s+price|price\s+per\s+unit|invoice|payment)\b", text_low)
        and re.search(r"\b" + counterparty_terms + r"\b", text_low)
    )
    seller_direction = payment_to_issuer or counterparty_pays_defined_role or priced_defined_role
    seller_role_evidence = seller_defined and bool(COMMERCIAL_RE.search(text_low))
    direct_supplier_evidence = (seller_action or counterparty_purchase) and not commission_only
    seller = (direct_supplier_evidence or seller_direction or seller_role_evidence) and not commission_only
    buyer = buyer_defined or buyer_action or commission_only or sale_to_issuer_title
    seller_evidence = []
    if seller_action:
        seller_evidence.append("issuer_product_action_passive" if seller_action_passive else "issuer_subject_product_action")
    if seller_defined and seller_role_evidence:
        seller_evidence.append("issuer_defined_supplier_role_with_deliverable")
    if seller_signature:
        seller_evidence.append("issuer_seller_role_in_signature")
    if counterparty_purchase:
        seller_evidence.append("counterparty_purchase_from_issuer")
    if payment_to_issuer:
        seller_evidence.append("counterparty_payment_to_issuer")
    if counterparty_pays_defined_role:
        seller_evidence.append("counterparty_payment_to_defined_seller")
    if priced_defined_role:
        seller_evidence.append("issuer_vendor_in_priced_order")
    buyer_evidence = []
    if buyer_defined:
        buyer_evidence.append("issuer_defined_as_buyer")
    if buyer_signature:
        buyer_evidence.append("issuer_buyer_role_in_signature")
    if buyer_action:
        buyer_evidence.append("issuer_subject_purchase_action")
    if commission_only:
        buyer_evidence.append("commission_only_agent")
    if sale_to_issuer_title:
        buyer_evidence.append("sale_title_names_issuer_as_recipient")
    se = "|".join(dict.fromkeys(seller_evidence))
    be = "|".join(dict.fromkeys(buyer_evidence))
    if sale_to_issuer_title and not direct_supplier_evidence:
        return False, True, "issuer_sale_title_object", se, be
    # Actual issuer delivery or an operative purchase from the issuer
    # establishes supplier direction even in a mixed licensing/development
    # agreement. Indirect seller labels and payment cues do not overrule a
    # separate buyer role on their own.
    if direct_supplier_evidence:
        if counterparty_purchase:
            return True, False, "counterparty_purchase_from_issuer", se, be
        return True, False, "issuer_direct_product_obligation", se, be
    if seller and not buyer:
        if payment_to_issuer:
            return True, False, "counterparty_payment_to_issuer", se, be
        if counterparty_pays_defined_role:
            return True, False, "counterparty_payment_to_defined_seller", se, be
        if priced_defined_role:
            return True, False, "issuer_vendor_in_priced_order", se, be
        if seller_action:
            return True, False, "issuer_direct_product_obligation", se, be
        return True, False, "issuer_defined_supplier_role_with_deliverable", se, be
    if buyer and not seller:
        if sale_to_issuer_title:
            return False, True, "issuer_sale_title_object", se, be
        if commission_only:
            return False, True, "commission_only_agent", se, be
        if buyer_action:
            return False, True, "issuer_subject_purchase_action", se, be
        return False, True, "issuer_defined_as_buyer", se, be
    if seller and buyer:
        return False, False, "conflicting_or_dual_party_roles", se, be
    if seller_defined or seller_action or seller_direction:
        return False, False, "issuer_supplier_role_without_direct_product_evidence", se, be
    return False, False, "issuer_role_not_proven", se, be


def redaction_status(text: str) -> tuple[str, str]:
    if has_affirmative_match(RED_TREAT_RE, text):
        return "1", "confidential_treatment_request_or_required"
    if has_affirmative_match(RED_REQ_RE, text):
        return "1", "confidential_request"
    if has_affirmative_match(RED_LINK_RE, text):
        return "1", "confidential_redacted_link"
    if NEGATED_REQUEST_RE.search(text) and not MASK_RE.search(text):
        return "0", "explicit_no_confidential_treatment_request"
    if re.search(r"\bconfidential\s+treatment\b", text, re.I):
        return "", "generic_confidential_treatment_ambiguous"
    if MASK_RE.search(text):
        return "", "mask_marker_without_request_language"
    return "0", "no_request_marker_in_readable_contract"


def filing_exhibit_request(meta: dict, filing_text: str) -> bool:
    """Resolve a filing-local ++ request/omission mark only for this exhibit."""
    if not filing_text:
        return False
    parser = IndexTextParser()
    try:
        parser.feed(filing_text)
        parser.close()
        lines = [" ".join(x.split()) for x in "".join(parser.parts).splitlines() if x.strip()]
    except Exception:
        lines = [" ".join(x.split()) for x in filing_text.splitlines() if x.strip()]
    if not lines:
        return False
    # The filing-local legend must map ++ to a request or explicit confidential
    # omission. A lone plus for a granted request does not qualify.
    exhibit_id_re = re.compile(r"(?<!\d)10(?:\s*[._-]\s*\d+)+(?![\d.])", re.I)
    legend_texts = [line for line in lines if not exhibit_id_re.search(line)] + [
        " ".join(lines[i:i + 2])
        for i in range(len(lines) - 1)
        if not any(exhibit_id_re.search(part) for part in lines[i:i + 2])
    ]
    legend_patterns = (
        r"\+\+\s*(?:=|means|denotes|indicates|signifies|stands\s+for|refers\s+to)?[^;]{0,100}\bconfidential\s+treatment\b[^;]{0,80}\brequest(?:ed|s|ing)?\b",
        r"\+\+\s*(?:=|means|denotes|indicates|signifies|stands\s+for|refers\s+to)?[^;]{0,100}\brequest(?:ed|s|ing)?\b[^;]{0,80}\bconfidential\s+treatment\b",
        r"\bconfidential\s+treatment\b[^;]{0,80}\brequest(?:ed|s|ing)?\b[^;]{0,100}\+\+",
        r"\brequest(?:ed|s|ing)?\b[^;]{0,80}\bconfidential\s+treatment\b[^;]{0,100}\+\+",
    )
    request_mapping = any(re.search(p, x, re.I) for p in legend_patterns for x in legend_texts)
    omission_mapping = any("++" in x and has_affirmative_match(CONFIDENTIAL_OMISSION_RE, x) for x in legend_texts)
    if not (request_mapping or omission_mapping):
        return False

    target = ""
    for value in (meta.get("type", ""), meta.get("filename", ""), meta.get("description", "")):
        match = re.search(r"(?i)(?<!\d)10(?:[._ -]+\d+)+(?![\d.])", str(value or ""))
        if match:
            target = ".".join(re.findall(r"\d+", match.group(0)))
            break
    if not target:
        return False

    id_pattern = re.compile(r"(?<!\d)10(?:\s*[._-]\s*\d+)+(?![\d.])", re.I)
    for line in lines:
        text_ids = [(m, ".".join(re.findall(r"\d+", m.group(0)))) for m in id_pattern.finditer(line)]
        for match, identifier in text_ids:
            if identifier != target:
                continue
            tail = line[match.end():match.end() + 140]
            marker = re.search(r"\+\+", tail)
            if marker:
                between = tail[:marker.start()]
                other_ids = [v for m2, v in text_ids if match.end() <= m2.start() <= match.end() + marker.start()]
                if not any(v != target for v in other_ids):
                    return True
            prefix = line[max(0, match.start() - 80):match.start()]
            marker = re.search(r"\+\+\s*[^+]*$", prefix)
            if marker:
                between = prefix[marker.end():]
                other_ids = [v for m2, v in text_ids if match.start() - 80 <= m2.start() < match.start()]
                if not any(v != target for v in other_ids):
                    return True
    return False


def classify(meta: dict, body: str, readable: bool, company: str, filing_text: str = "") -> dict:
    fname = str(meta.get("filename", "") or "")
    if not readable or not body.strip():
        return {
            "document_status": "unreadable",
            "candidate": "",
            "title_present": "0",
            "title_candidate": "",
            "excluded_first200": "",
            "supplier": "",
            "redact": "",
            "reason": "content_unavailable",
            "role_reason": "not_assessed",
            "supplier_evidence": "",
            "buyer_evidence": "",
            "redact_reason": "not_assessed",
            "role_candidate": "",
            "role_redact": "",
            "role_redact_reason": "not_assessed",
            "content_chars": "0",
            "transfer_type": "",
            "transfer_screen": "",
            "transfer_direct_output": "",
            "transfer_excluded": "",
        }
    text, title, kind = clean_text(body)
    if title and GENERIC_EXHIBIT_TITLE_RE.fullmatch(title.strip()):
        title = ""
    words = re.findall(r"[A-Za-z]{2,}", text)
    alpha_chars = sum(len(w) for w in words)
    graphic_only_html = kind == "html" and bool(re.search(r"(?is)<(?:img|object|embed)\b", body[:20000]))
    # Low-yield text extraction is unresolved. This covers scanned PDFs,
    # graphics-only HTML, and tiny/error bodies before any no-candidate=0 rule.
    extraction_ok = len(words) >= 20 and alpha_chars >= 100
    if kind == "pdf" and not extraction_ok:
        PDF_EXTRACTION_COUNTS["text_below_role_screen"] += 1
    if not extraction_ok or (graphic_only_html and len(words) < 40):
        return {
            "document_status": "low_quality_extraction",
            "candidate": "",
            "title_present": "0",
            "title_candidate": "",
            "excluded_first200": "",
            "supplier": "",
            "redact": "",
            "reason": "low_quality_or_graphics_only_extraction",
            "role_reason": "not_assessed",
            "supplier_evidence": "",
            "buyer_evidence": "",
            "redact_reason": "not_assessed",
            "role_candidate": "",
            "role_redact": "",
            "role_redact_reason": "not_assessed",
            "content_chars": str(len(text)),
            "transfer_type": "",
            "transfer_screen": "",
            "transfer_direct_output": "",
            "transfer_excluded": "",
        }
    first = " ".join(tokenize(text)[:200])
    exclusion = bool(EXCLUSION_RE.search(first))
    title_present = bool(title.strip())
    if title_present:
        title_cue = has_word(title, TITLE_TERMS)
        candidate = title_cue
        candidate_reason = "explicit_title_term" if title_cue else "explicit_title_no_sales_term"
    else:
        title_cue = False
        candidate = fallback_title(text)
        candidate_reason = "no_title_content_fallback" if candidate else "no_title_fallback_failed"
    if exclusion:
        candidate = False
        candidate_reason = "first200_negative_screen"
    elif EMPLOYMENT_RE.search(text) or EMPLOYMENT_RE.search(title):
        candidate = False
        candidate_reason = "non_supply_employment_or_separation"
    role_candidate = bool(candidate)
    transfer_text = " ".join((title, first))
    transfer_types = []
    if TRANSFER_ASSET_RE.search(transfer_text):
        transfer_types.append("asset")
    if TRANSFER_STOCK_RE.search(transfer_text):
        transfer_types.append("stock_or_equity")
    if TRANSFER_LICENSE_RE.search(transfer_text):
        transfer_types.append("license")
    transfer_type = "+".join(transfer_types)
    transfer_screen = bool(candidate and transfer_type and TRANSFER_ONLY_RE.search(transfer_text))
    transfer_direct_output = False
    transfer_excluded = False
    supplier = ""
    redact = ""
    role_reason = "not_candidate"
    supplier_evidence = ""
    buyer_evidence = ""
    redact_reason = "not_candidate"
    role_redact = ""
    role_redact_reason = "not_candidate"
    if role_candidate:
        role_redact, role_redact_reason = redaction_status(text)
        if role_redact != "1" and MASK_RE.search(text) and has_affirmative_match(CONFIDENTIAL_OMISSION_RE, text):
            role_redact, role_redact_reason = "1", "inline_confidential_omission_with_marker"
        if role_redact != "1" and filing_exhibit_request(meta, filing_text):
            role_redact, role_redact_reason = "1", "file_local_exhibit_index_confidential_marker"
    if candidate:
        sell, buyer, role_reason, supplier_evidence, buyer_evidence = role_hits(text, company, title)
        direct_evidence = {"issuer_subject_product_action", "issuer_product_action_passive", "counterparty_purchase_from_issuer"}
        transfer_direct_output = transfer_screen and bool(direct_evidence.intersection(supplier_evidence.split("|")))
        if transfer_screen and not transfer_direct_output:
            candidate = False
            candidate_reason = "non_supply_asset_stock_or_license_transfer"
            transfer_excluded = True
            role_reason = "not_candidate"
            supplier_evidence = ""
            buyer_evidence = ""
        if candidate:
            redact, redact_reason = role_redact, role_redact_reason
            if sell:
                supplier = "1"
            elif buyer:
                supplier = "0"
        else:
            supplier = ""
    return {
        "document_status": "readable" if len(text.strip()) >= 30 else "short_or_unreadable",
        "candidate": "1" if candidate else "0",
        "title_present": "1" if title_present else "0",
        "title_candidate": "1" if title_cue else "0",
        "excluded_first200": "1" if exclusion else "0",
        "supplier": supplier,
        "redact": redact,
        "reason": candidate_reason,
        "role_reason": role_reason,
        "supplier_evidence": supplier_evidence,
        "buyer_evidence": buyer_evidence,
        "redact_reason": redact_reason,
        "role_candidate": "1" if role_candidate else "0",
        "role_redact": role_redact,
        "role_redact_reason": role_redact_reason,
        "content_chars": str(len(text)),
        "transfer_type": transfer_type,
        "transfer_screen": "1" if transfer_screen else "0",
        "transfer_direct_output": "1" if transfer_direct_output else "0",
        "transfer_excluded": "1" if transfer_excluded else "0",
    }


def read_submission_file(file_info: dict) -> tuple[list[dict], str, list[str], str]:
    try:
        text = open_submission(file_info["filename"])
        blocks, filer, former = parse_blocks(text)
        main = next((b for b in blocks if b["type"] in ("10-K", "10-Q", "8-K")), None)
        return blocks, filer, former, (main["body"] if main else "")
    except (OSError, EOFError, gzip.BadGzipFile):
        return [], "", [], ""


def load_exhibits(path: str) -> list[dict]:
    with open(path, newline="", encoding="utf-8-sig") as f:
        rows = [{str(k).lower(): (v or "").strip() for k, v in row.items()} for row in csv.DictReader(f)]
    if not rows:
        raise RuntimeError("SAS exhibit metadata export is empty")
    needed = {"accession", "sequence", "filename", "description", "cik", "fdate", "form", "type"}
    if not needed.issubset(rows[0]):
        raise RuntimeError("SAS exhibit metadata export has an unexpected header")
    for row in rows:
        row["accession"] = normalize_acc(row["accession"])
        row["sequence"] = norm_seq(row["sequence"])
    keys = [(x["accession"], x["sequence"]) for x in rows]
    if len(set(keys)) != len(keys):
        raise RuntimeError("duplicate accession-sequence keys in EXHIBITS metadata")
    if len(rows) != 18720:
        raise RuntimeError(f"EXHIBITS metadata count mismatch: {len(rows)}")
    if len({x["accession"] for x in rows}) != 7530:
        raise RuntimeError("EXHIBITS accession coverage mismatch")
    return rows


def map_inputs_to_accessions(sec: dict[str, dict]) -> dict[str, dict[str, list[dict]]]:
    by_acc: dict[str, dict[str, list[dict]]] = defaultdict(lambda: defaultdict(list))
    for x in sec.values():
        by_acc[x["accession"]][x["kind"]].append(x)
    return by_acc


def matching_body(meta: dict, by_acc: dict, blocks: list[dict]) -> tuple[str, str, str]:
    acc = meta["accession"]
    direct = by_acc.get(acc, {}).get("direct", [])
    if blocks:
        return match_doc(meta, blocks, direct)
    if direct:
        nf = norm_file(meta.get("filename", ""))
        choices = [x for x in direct if nf and norm_file(Path(x["filename"]).name) == nf]
        if len(choices) == 1:
            try:
                return Path(choices[0]["filename"]).read_bytes().decode("utf-8", errors="replace"), "direct_filename", "direct"
            except OSError:
                return "", "direct_unreadable", "direct"
        if len(direct) == 1:
            try:
                return Path(direct[0]["filename"]).read_bytes().decode("utf-8", errors="replace"), "single_direct", "direct"
            except OSError:
                return "", "direct_unreadable", "direct"
    return "", "no_document_body", "unknown"


def generate_role_form(sec: dict[str, dict], exhibits: list[dict], form_path: str) -> str:
    """Create the independent blank recoding form without loading role labels."""
    by_acc = map_inputs_to_accessions(sec)
    ex_by_acc: dict[str, list[dict]] = defaultdict(list)
    for item in exhibits:
        ex_by_acc[item["accession"]].append(item)
    if len(by_acc) != 7530 or set(ex_by_acc) != set(by_acc):
        raise RuntimeError("role-form SEC input and EXHIBITS accession coverage changed")

    hashes: list[str] = []
    for accession in sorted(ex_by_acc):
        files = by_acc[accession]
        blocks: list[dict] = []
        filing_text = ""
        submissions = files.get("submission", [])
        ambiguous_source = len(submissions) > 1
        if len(submissions) == 1:
            blocks, _, _, filing_text = read_submission_file(submissions[0])
        for meta in ex_by_acc[accession]:
            body, _, body_kind = matching_body(meta, files, blocks)
            readable = bool(body) and body_kind != "image"
            label = classify(meta, body, readable, "", filing_text)
            if ambiguous_source:
                label["role_candidate"] = ""
            if label["role_candidate"] != "1":
                continue
            if not body:
                raise RuntimeError("screened role-form candidate has no source body")
            hashes.append(hashlib.sha256(body.encode("utf-8", errors="replace")).hexdigest())

    unique_hashes = set(hashes)
    if (len(hashes) != ROLE_FORM_CANDIDATE_EXHIBIT_ROWS or
            len(unique_hashes) != ROLE_FORM_CODING_ROWS):
        raise RuntimeError(
            "screened role-form candidate coverage changed "
            f"(candidate_exhibits={len(hashes)} unique_bodies={len(unique_hashes)})"
        )
    rows = [{"source_body_sha256": value, "role": ""} for value in sorted(unique_hashes)]
    write_csv(form_path, rows, ["source_body_sha256", "role"])
    with open(form_path, newline="", encoding="utf-8") as stream:
        reader = csv.DictReader(stream)
        verified = list(reader)
        if reader.fieldnames != ["source_body_sha256", "role"]:
            raise RuntimeError("generated role-form schema is invalid")
    keys = [str(row.get("source_body_sha256", "")) for row in verified]
    if (len(verified) != ROLE_FORM_CODING_ROWS or len(set(keys)) != ROLE_FORM_CODING_ROWS or
            any(not re.fullmatch(r"[0-9a-f]{64}", key) for key in keys) or
            any(row.get("role", "") for row in verified)):
        raise RuntimeError("generated blank role form failed key or value validation")
    return (f"ROLE_FORM_OK accessions={len(by_acc)} exhibits={len(exhibits)} "
            f"candidate_exhibits={len(hashes)} unique_bodies={len(unique_hashes)} blank_roles={len(verified)}")


def write_csv(path: str, rows: list[dict], columns: list[str]) -> None:
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    tmp = str(path) + ".tmp"
    with open(tmp, "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=columns, extrasaction="ignore")
        w.writeheader()
        w.writerows(rows)
    os.replace(tmp, path)


def smoke(sec: dict[str, dict], exhibits: list[dict], output: str) -> str:
    by_acc = map_inputs_to_accessions(sec)
    paths = {a: xs.get("submission", []) for a, xs in by_acc.items()}
    chosen = []
    for acc in sorted(paths):
        items = paths[acc]
        if items:
            ex = next((x for x in exhibits if x["accession"] == acc), None)
            if ex:
                chosen.append((acc, items[0], ex))
                if len(chosen) == 2:
                    break
    if len(chosen) < 2:
        raise RuntimeError("smoke test cannot find two assigned submissions")
    matched = 0
    chars = 0
    for acc, item, ex in chosen:
        blocks, filer, _, _ = read_submission_file(item)
        body, method, kind = match_doc(ex, blocks, by_acc.get(acc, {}).get("direct", []))
        text, title, doc_kind = clean_text(body) if body else ("", "", "")
        if not body or len(text) < 30 or not method:
            raise RuntimeError("screened SAS/Python smoke could not read an assigned exhibit")
        matched += 1
        chars += len(text)
    summary = f"SMOKE_OK assigned_submissions={len(chosen)} matched_exhibits={matched} readable_chars={chars}"
    Path(output).write_text(summary + "\n", encoding="utf-8")
    return summary


def load_role_coding(path: str, expected_sha256: str) -> tuple[dict[str, str], str]:
    source = Path(path)
    if not source.is_file():
        raise RuntimeError("sealed role-coding sheet is missing")
    digest = hashlib.sha256(source.read_bytes()).hexdigest()
    if digest != expected_sha256 or digest != ROLE_CODING_SHA256:
        raise RuntimeError("sealed role-coding sheet digest changed")
    with source.open(newline="", encoding="utf-8") as stream:
        reader = csv.DictReader(stream)
        if reader.fieldnames != ["source_body_sha256", "role"]:
            raise RuntimeError("sealed role-coding sheet schema changed")
        rows = list(reader)
    if len(rows) != ROLE_CODING_ROWS:
        raise RuntimeError("sealed role-coding sheet row count changed")
    codes: dict[str, str] = {}
    for row in rows:
        body_hash = str(row.get("source_body_sha256", ""))
        role = str(row.get("role", ""))
        if not re.fullmatch(r"[0-9a-f]{64}", body_hash) or role not in ROLE_CODES:
            raise RuntimeError("sealed role-coding sheet contains an invalid key or code")
        if body_hash in codes:
            raise RuntimeError("sealed role-coding sheet contains duplicate body keys")
        codes[body_hash] = role
    if len(codes) != ROLE_CODING_ROWS:
        raise RuntimeError("sealed role-coding sheet lacks unique body coverage")
    return codes, digest


def full_run(sec: dict[str, dict], exhibits: list[dict], output: str, audit_path: str,
             summary_path: str, role_path: str, role_form_path: str,
             role_verified_path: str, expected_role_sha256: str) -> str:
    role_codes, role_digest = load_role_coding(role_path, expected_role_sha256)
    by_acc = map_inputs_to_accessions(sec)
    ex_by_acc: dict[str, list[dict]] = defaultdict(list)
    for x in exhibits:
        ex_by_acc[x["accession"]].append(x)
    if set(ex_by_acc) != set(by_acc):
        raise RuntimeError(
            f"SEC input and EXHIBITS accession mismatch: inputs_only={len(set(by_acc)-set(ex_by_acc))} "
            f"exhibits_only={len(set(ex_by_acc)-set(by_acc))}"
        )
    missing_submission = [a for a in ex_by_acc if not by_acc.get(a, {}).get("submission") and not by_acc.get(a, {}).get("index")]
    if missing_submission:
        print(f"SEC_INPUT_MISSING_ACCESSION_COUNT={len(missing_submission)}")
    results = []
    audit = []
    aggregate = Counter()
    direction_evidence = Counter()
    screen_reason_counts = Counter()
    transfer_counts = Counter()
    role_counts = Counter()
    transfer_role_counts = Counter()
    role_redaction_counts = Counter()
    role_hashes = set()
    transfer_hashes = set()
    static_name_fallback_candidate_hashes = set()
    per_year = defaultdict(Counter)
    for acc in sorted(ex_by_acc):
        files = by_acc.get(acc, {})
        blocks = []
        filer = ""
        former = []
        filing_text = ""
        source_kind = ""
        submissions = files.get("submission", [])
        if len(submissions) == 1:
            blocks, filer, former, filing_text = read_submission_file(submissions[0])
            source_kind = "submission"
        elif len(submissions) > 1:
            # Duplicate accepted source representations are not resolved by picking one.
            source_kind = "ambiguous_submission_inputs"
        else:
            source_kind = "index_or_direct"
        for meta in ex_by_acc[acc]:
            company = ([filer] + former) if filer else str(meta.get("company_name", "") or "")
            body, match_method, body_kind = matching_body(meta, files, blocks)
            readable = bool(body) and body_kind != "image"
            label = classify(meta, body, readable, company, filing_text)
            if source_kind == "ambiguous_submission_inputs":
                label["document_status"] = "ambiguous_source"
                label["candidate"] = ""
                label["role_candidate"] = ""
                label["supplier"] = ""
                label["redact"] = ""
                label["reason"] = "multiple_submission_inputs"
                label["role_reason"] = "multiple_submission_inputs"
                label["supplier_evidence"] = ""
                label["buyer_evidence"] = ""
                label["role_redact"] = ""
                label["role_redact_reason"] = "ambiguous_source"
            used_static_name_fallback = (
                source_kind != "ambiguous_submission_inputs" and not filer and bool(company)
            )
            if used_static_name_fallback:
                aggregate["static_name_fallback_exhibit_rows"] += 1
                if label["role_candidate"] == "1":
                    aggregate["static_name_fallback_candidate_rows"] += 1
                    if body:
                        static_name_fallback_candidate_hashes.add(
                            hashlib.sha256(body.encode("utf-8", errors="replace")).hexdigest()
                        )
                    no_name_label = classify(meta, body, readable, "", filing_text)
                    if (label["candidate"], label["supplier"]) != (
                            no_name_label["candidate"], no_name_label["supplier"]):
                        aggregate["static_name_fallback_heuristic_changes"] += 1
            body_hash = hashlib.sha256(body.encode("utf-8", errors="replace")).hexdigest() if body else ""
            heuristic_candidate = label["candidate"]
            heuristic_supplier = label["supplier"]
            heuristic_redact = label["redact"]
            heuristic_role_reason = label["role_reason"]
            heuristic_supplier_evidence = label["supplier_evidence"]
            heuristic_buyer_evidence = label["buyer_evidence"]
            role_code = ""
            if label["role_candidate"] == "1":
                if not body_hash or body_hash not in role_codes:
                    raise RuntimeError("screened readable body is absent from sealed role coverage")
                role_code = role_codes[body_hash]
                role_hashes.add(body_hash)
                role_counts[role_code] += 1
                redaction_bucket = label["role_redact"] if label["role_redact"] in ("0", "1") else "unknown"
                role_redaction_counts[f"{role_code}:{redaction_bucket}"] += 1
                if label["transfer_excluded"] == "1":
                    transfer_role_counts[role_code] += 1
                    transfer_hashes.add(body_hash)
                label["candidate"] = "1"
                label["supplier"] = {"S": "1", "B": "0", "N": "0", "U": ""}[role_code]
                label["redact"] = label["role_redact"]
                label["redact_reason"] = label["role_redact_reason"]
                label["role_reason"] = "sealed_manual_role"
                label["supplier_evidence"] = ""
                label["buyer_evidence"] = ""
            elif body_hash in role_codes:
                raise RuntimeError("sealed role body no longer matches the Appendix A3 candidate screen")
            row = {
                "accession": meta["accession"],
                "sequence": meta["sequence"],
                "gvkey": meta.get("gvkey", ""),
                "cik": meta.get("cik", ""),
                "filing_date": meta.get("fdate", ""),
                "form": meta.get("form", ""),
                "type": meta.get("type", ""),
                "filename": meta.get("filename", ""),
                "removed": meta.get("removed", ""),
                "document_status": label["document_status"],
                "candidate": label["candidate"],
                "role_candidate": label["role_candidate"],
                "role_code": role_code,
                "heuristic_candidate": heuristic_candidate,
                "heuristic_supplier": heuristic_supplier,
                "heuristic_redact": heuristic_redact,
                "heuristic_role_reason": heuristic_role_reason,
                "heuristic_supplier_evidence": heuristic_supplier_evidence,
                "heuristic_buyer_evidence": heuristic_buyer_evidence,
                "title_present": label["title_present"],
                "title_candidate": label["title_candidate"],
                "excluded_first200": label["excluded_first200"],
                "supplier": label["supplier"],
                "redact": label["redact"],
                "role_redact": label["role_redact"],
                "role_redact_reason": label["role_redact_reason"],
                "screen_reason": label["reason"],
                "role_reason": label["role_reason"],
                "supplier_evidence": label["supplier_evidence"],
                "buyer_evidence": label["buyer_evidence"],
                "redact_reason": label["redact_reason"],
                "match_method": match_method,
                "source_kind": body_kind or source_kind,
                "content_chars": label["content_chars"],
                "transfer_type": label["transfer_type"],
                "transfer_screen": label["transfer_screen"],
                "transfer_direct_output": label["transfer_direct_output"],
                "transfer_excluded": label["transfer_excluded"],
                "source_body_sha256": body_hash,
            }
            results.append(row)
            aggregate["documents"] += 1
            aggregate["readable"] += int(label["document_status"] == "readable")
            aggregate["candidate_yes"] += int(label["candidate"] == "1")
            aggregate["candidate_no"] += int(label["candidate"] == "0")
            aggregate["candidate_unknown"] += int(label["candidate"] == "")
            aggregate["supplier_yes"] += int(label["supplier"] == "1")
            aggregate["supplier_no"] += int(label["supplier"] == "0")
            aggregate["supplier_unknown"] += int(label["candidate"] == "1" and label["supplier"] == "")
            aggregate["redact_yes"] += int(label["candidate"] == "1" and label["redact"] == "1")
            aggregate["redact_no"] += int(label["candidate"] == "1" and label["redact"] == "0")
            aggregate["redact_unknown"] += int(label["candidate"] == "1" and label["redact"] == "")
            aggregate["supplier_redact_yes"] += int(label["supplier"] == "1" and label["redact"] == "1")
            aggregate["supplier_redact_no"] += int(label["supplier"] == "1" and label["redact"] == "0")
            aggregate["supplier_redact_unknown"] += int(label["supplier"] == "1" and label["redact"] == "")
            aggregate["supplier_yes_with_buyer_cues"] += int(label["supplier"] == "1" and bool(heuristic_buyer_evidence))
            aggregate["heuristic_candidate_yes"] += int(heuristic_candidate == "1")
            aggregate["heuristic_supplier_yes"] += int(heuristic_supplier == "1")
            aggregate["manual_transfer_supplier_restored"] += int(label["transfer_excluded"] == "1" and role_code == "S")
            aggregate["transfer_screened"] += int(label["transfer_screen"] == "1")
            aggregate["transfer_direct_output"] += int(label["transfer_direct_output"] == "1")
            aggregate["transfer_excluded"] += int(label["transfer_excluded"] == "1")
            aggregate["mixed_license_direct_output"] += int(
                mixed_license_direct_output(label)
            )
            aggregate["mixed_transfer_direct_output"] += int(
                label["transfer_direct_output"] == "1"
            )
            screen_reason_counts[label["reason"]] += 1
            if label["transfer_screen"] == "1":
                transfer_counts["screened:" + label["transfer_type"]] += 1
                transfer_counts[("direct_output:" if label["transfer_direct_output"] == "1" else "excluded:") + label["transfer_type"]] += 1
            for item in heuristic_supplier_evidence.split("|"):
                if item:
                    direction_evidence["supplier:" + item] += 1
            for item in heuristic_buyer_evidence.split("|"):
                if item:
                    direction_evidence["buyer:" + item] += 1
            y = ""
            try:
                y = str(int(str(meta.get("fdate", ""))[:4]))
            except Exception:
                y = "unknown"
            per_year[y]["documents"] += 1
            per_year[y]["readable"] += int(label["document_status"] == "readable")
            per_year[y]["candidate_yes"] += int(label["candidate"] == "1")
            per_year[y]["supplier_yes"] += int(label["supplier"] == "1")
            audit_pick = (
                label["candidate"] == "1"
                or label["candidate"] == ""
                or label["supplier"] == "1"
                or (label["candidate"] == "0" and
                    int.from_bytes(hashlib.sha256((meta["accession"] + meta["sequence"]).encode()).digest()[:4], "big") % 500 == 0)
            )
            if audit_pick:
                audit.append({
                    "accession": row["accession"],
                    "sequence": row["sequence"],
                    "gvkey": row["gvkey"],
                    "year": y,
                    "document_status": row["document_status"],
                    "candidate": row["candidate"],
                    "role_candidate": row["role_candidate"],
                    "role_code": row["role_code"],
                    "heuristic_candidate": row["heuristic_candidate"],
                    "heuristic_supplier": row["heuristic_supplier"],
                    "heuristic_redact": row["heuristic_redact"],
                    "heuristic_role_reason": row["heuristic_role_reason"],
                    "heuristic_supplier_evidence": row["heuristic_supplier_evidence"],
                    "heuristic_buyer_evidence": row["heuristic_buyer_evidence"],
                    "supplier": row["supplier"],
                    "redact": row["redact"],
                    "screen_reason": row["screen_reason"],
                    "role_reason": row["role_reason"],
                    "supplier_evidence": row["supplier_evidence"],
                    "buyer_evidence": row["buyer_evidence"],
                    "redact_reason": row["redact_reason"],
                    "match_method": row["match_method"],
                    "content_chars": row["content_chars"],
                    "source_body_sha256": row["source_body_sha256"],
                })
    if role_hashes != set(role_codes):
        raise RuntimeError("sealed role-coding sheet does not exactly match readable candidate bodies")
    form_rows = [{"source_body_sha256": h, "role": ""} for h in sorted(role_hashes)]
    write_csv(role_form_path, form_rows, ["source_body_sha256", "role"])
    with open(role_form_path, newline="", encoding="utf-8") as stream:
        form_reader = csv.DictReader(stream)
        if form_reader.fieldnames != ["source_body_sha256", "role"]:
            raise RuntimeError("generated blank role-coding form schema is invalid")
        form_check = list(form_reader)
    form_keys = [str(row.get("source_body_sha256", "")) for row in form_check]
    if len(form_check) != ROLE_CODING_ROWS or len(set(form_keys)) != ROLE_CODING_ROWS or set(form_keys) != set(role_codes) or any(row.get("role", "") for row in form_check):
        raise RuntimeError("generated blank role-coding form failed exact body validation")
    cols = "accession sequence gvkey cik filing_date form type filename removed document_status candidate role_candidate role_code heuristic_candidate heuristic_supplier heuristic_redact heuristic_role_reason heuristic_supplier_evidence heuristic_buyer_evidence title_present title_candidate excluded_first200 supplier redact screen_reason role_reason supplier_evidence buyer_evidence redact_reason role_redact role_redact_reason match_method source_kind content_chars transfer_type transfer_screen transfer_direct_output transfer_excluded source_body_sha256".split()
    write_csv(output, results, cols)
    audit_cols = "accession sequence gvkey year document_status candidate role_candidate role_code heuristic_candidate heuristic_supplier heuristic_redact heuristic_role_reason heuristic_supplier_evidence heuristic_buyer_evidence supplier redact screen_reason role_reason supplier_evidence buyer_evidence redact_reason match_method content_chars source_body_sha256".split()
    write_csv(audit_path, audit, audit_cols)
    summary = {
        "text_runtime": text_runtime(),
        "pdf_extraction": {key: PDF_EXTRACTION_COUNTS.get(key, 0) for key in PDF_EXTRACTION_KEYS},
        "expected_accessions": 7530,
        "input_accessions": len(by_acc),
        "exhibit_rows": len(exhibits),
        "aggregate": dict(aggregate),
        "direction_evidence": dict(direction_evidence),
        "screen_reason_counts": dict(screen_reason_counts),
        "transfer_counts": dict(transfer_counts),
        "role_coding": {
            "sha256": role_digest,
            "rows": len(role_codes),
            "exact_body_matches": len(role_hashes),
            "role_counts_by_document_row": dict(role_counts),
            "transfer_roles_by_document_row": dict(transfer_role_counts),
            "role_redaction_counts_by_document_row": dict(role_redaction_counts),
            "role_counts_by_unique_body": dict(Counter(role_codes.values())),
            "transfer_roles_by_unique_body": dict(Counter(role_codes[h] for h in transfer_hashes)),
            "blank_form_rows": len(form_rows),
        },
        "static_name_fallback": {
            "exhibit_rows": aggregate["static_name_fallback_exhibit_rows"],
            "candidate_rows": aggregate["static_name_fallback_candidate_rows"],
            "candidate_unique_bodies": len(static_name_fallback_candidate_hashes),
            "frozen_heuristic_role_changes": aggregate["static_name_fallback_heuristic_changes"],
            "primary_manual_sample_dependency": False,
        },
        "by_year": {k: dict(v) for k, v in sorted(per_year.items())},
    }
    Path(summary_path).write_text(json.dumps(summary, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    Path(role_verified_path).write_text(
        f"ROLE_OK sha256={role_digest} rows={len(role_codes)} exact_body_matches={len(role_hashes)} schema=source_body_sha256,role codes=S,B,N,U\n",
        encoding="utf-8",
    )
    return "PARSE_OK " + " ".join(f"{k}={v}" for k, v in sorted(aggregate.items()))


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--input-list", default=None)
    ap.add_argument("--metadata", default="data/exhibits.csv")
    ap.add_argument("--output", default="data/exhibit_results.csv")
    ap.add_argument("--audit", default="data/exhibit_audit.csv")
    ap.add_argument("--summary", default="data/exhibit_summary.json")
    ap.add_argument("--role-coding", default="data/role_coding_extended.csv")
    ap.add_argument("--role-coding-sha256", default=ROLE_CODING_SHA256)
    ap.add_argument("--role-form", default="data/role_coding_form.csv")
    ap.add_argument("--role-verified", default="data/role_coding_verified.ok")
    ap.add_argument("--role-form-only", action="store_true",
                    help="write a blank recoding form from the screened filings without reading role labels")
    ap.add_argument("--smoke-only", action="store_true")
    ap.add_argument("--smoke-status", default="data/parse_smoke.ok")
    args = ap.parse_args()
    try:
        if sys.version_info < (3, 12):
            raise RuntimeError("Python 3.12 or later is required by the prepared runtime")
        sec, _ = read_inputs(args.input_list)
        exhibits = load_exhibits(args.metadata)
        if args.role_form_only:
            if args.smoke_only:
                raise RuntimeError("--role-form-only and --smoke-only cannot be combined")
            print("PARSE_RUNTIME " + text_runtime())
            print(generate_role_form(sec, exhibits, args.role_form) + " " + pdf_extraction_status())
            return 0
        if args.smoke_only:
            summary = smoke(sec, exhibits, args.smoke_status)
        else:
            summary = full_run(
                sec, exhibits, args.output, args.audit, args.summary,
                args.role_coding, args.role_form, args.role_verified, args.role_coding_sha256,
            )
            Path("data/parse_full.ok").write_text(summary + "\n", encoding="utf-8")
        print("PARSE_RUNTIME " + text_runtime())
        print("PDF_EXTRACTION " + pdf_extraction_status())
        print(summary)
        return 0
    except Exception as exc:
        print("PARSE_FAILED " + type(exc).__name__ + ": " + str(exc))
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
