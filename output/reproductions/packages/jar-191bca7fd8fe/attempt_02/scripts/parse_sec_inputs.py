"""Extract filing headers and explicit unsponsored language from assigned inputs."""
from __future__ import annotations

import csv
import html
import os
import re
import sys
from collections import Counter, defaultdict
from html.parser import HTMLParser
from pathlib import Path

INPUT_LIST_ENV = "ACCTREPL_INPUT_LIST"
OUTPUT = Path("data/sec_filing_map.tsv")
EXPECTED_LIST_COUNT = 4043
EXPECTED_ACCESSIONS = 4003

STRONG = re.compile(
    r"\bUN[\s-]?SPONSORED\s+(?:AMERICAN\b|DEPOSIT[A-Z]*\b|ADR\b|ADS\b|"
    r"FACILIT(?:Y|IES)\b|PROGRAM(?:ME)?\b)",
    re.IGNORECASE,
)
MENTION = re.compile(r"\bUN[\s-]?SPONSORED\b", re.IGNORECASE)


def accession_key(value: str) -> str:
    digits = re.sub(r"\D", "", value)
    if len(digits) != 18:
        raise ValueError(f"unexpected accession length: {len(digits)}")
    return f"{digits[:10]}-{digits[10:12]}-{digits[12:]}"


def cik_key(value: str | None) -> str:
    digits = re.sub(r"\D", "", value or "")
    return digits.zfill(10) if digits else ""


def plain_text(raw: bytes) -> str:
    text = raw.decode("latin1", errors="ignore")
    text = re.sub(r"<script\b[^>]*>.*?</script>|<style\b[^>]*>.*?</style>", " ", text,
                  flags=re.IGNORECASE | re.DOTALL)
    text = re.sub(r"<[^>]{1,4096}>", " ", text)
    return " ".join(html.unescape(text).upper().split())


def doc_signals(raw: bytes) -> tuple[bool, bool, bool, str]:
    strong_types: list[str] = []
    any_mention = False
    strong_any = False
    parts = re.split(br"(?i)<DOCUMENT>", raw)
    for part in parts[1:]:
        type_match = re.search(br"(?i)<TYPE>\s*([^\r\n<]+)", part)
        doc_type = type_match.group(1).decode("latin1", errors="ignore").strip().upper() \
            if type_match else "UNKNOWN"
        if doc_type == "GRAPHIC":
            continue
        body = re.split(br"(?i)<TEXT>", part, maxsplit=1)[-1]
        text = plain_text(body)
        has_mention = bool(MENTION.search(text))
        has_strong = bool(STRONG.search(text))
        any_mention = any_mention or has_mention
        strong_any = strong_any or has_strong
        if has_strong:
            strong_types.append(doc_type[:40])
    return strong_any, any_mention, bool(re.search(r"\bSPONSORED\b", plain_text(raw))), ",".join(strong_types)


def parse_header(path: Path) -> dict[str, str | int]:
    with path.open("rb") as handle:
        raw = handle.read(65536)
    header = re.split(br"(?i)<DOCUMENT>", raw, maxsplit=1)[0].decode("latin1", errors="ignore")
    accession = re.search(r"(?im)^ACCESSION NUMBER:\s*([0-9-]+)", header)
    filed = re.search(r"(?im)^FILED AS OF DATE:\s*(\d{8})", header)
    form = re.search(r"(?im)^CONFORMED SUBMISSION TYPE:\s*([^\r\n]+)", header)
    if not (accession and filed and form):
        raise ValueError(f"required SEC header field missing for {path.name}")

    split = re.split(r"(?m)^(SUBJECT COMPANY|FILER|FILED BY):", header)
    roles = split[1::2]
    sections = split[2::2]
    entries: list[tuple[str, str, str]] = []
    for role, body in zip(roles, sections):
        name = re.search(r"(?im)^\s*COMPANY CONFORMED NAME:\s*([^\r\n]+)", body)
        cik = re.search(r"(?im)^\s*CENTRAL INDEX KEY:\s*([0-9]+)", body)
        entries.append((role.upper(), name.group(1).strip() if name else "",
                        cik_key(cik.group(1) if cik else "")))

    subjects = [entry for entry in entries if entry[0] == "SUBJECT COMPANY"]
    filers = [entry for entry in entries if entry[0] in ("FILER", "FILED BY")]
    selected = subjects[0] if subjects else (filers[0] if filers else ("", "", ""))
    filer = filers[0] if filers else ("", "", "")
    if not selected[1] or not selected[2]:
        raise ValueError(f"selected SEC party name or CIK is missing for {path.name}")
    multi = int(len(subjects) > 1 or len(filers) > 1)
    date_text = filed.group(1)
    date_text = f"{date_text[:4]}-{date_text[4:6]}-{date_text[6:8]}"
    return {
        "accession": accession_key(accession.group(1)),
        "filed_date": date_text,
        "form": form.group(1).strip().upper(),
        "subject_role": selected[0],
        "subject_name": selected[1],
        "subject_cik": selected[2],
        "filer_name": filer[1],
        "filer_cik": filer[2],
        "subject_count": len(subjects),
        "filer_count": len(filers),
        "multi_flag": multi,
    }


class IndexParser(HTMLParser):
    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.active: list[dict[str, object]] = []
        self.form_texts: list[str] = []
        self.grouping_texts: list[str] = []
        self.company_text: list[str] = []

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        values = dict(attrs)
        classes = set((values.get("class") or "").split())
        for capture in self.active:
            if tag == capture["root_tag"]:
                capture["depth"] = int(capture["depth"]) + 1
        if tag == "div" and values.get("id") == "formName":
            self.active.append({"kind": "form", "root_tag": tag, "depth": 1, "parts": []})
        elif tag == "div" and "formGrouping" in classes:
            self.active.append({"kind": "grouping", "root_tag": tag, "depth": 1, "parts": []})
        elif tag == "span" and "companyName" in classes:
            self.active.append({"kind": "company", "root_tag": tag, "depth": 1, "parts": []})

    def handle_data(self, data: str) -> None:
        for capture in self.active:
            cast_parts = capture["parts"]
            assert isinstance(cast_parts, list)
            cast_parts.append(data)

    def handle_endtag(self, tag: str) -> None:
        for capture in list(self.active):
            if tag != capture["root_tag"]:
                continue
            capture["depth"] = int(capture["depth"]) - 1
            if capture["depth"]:
                continue
            parts = capture["parts"]
            assert isinstance(parts, list)
            value = " ".join(str(part) for part in parts).strip()
            if capture["kind"] == "form":
                self.form_texts.append(value)
            elif capture["kind"] == "grouping":
                self.grouping_texts.append(value)
            else:
                self.company_text.append(value)
            self.active.remove(capture)


def parse_index(path: Path) -> dict[str, str | int]:
    parser = IndexParser()
    parser.feed(path.read_bytes().decode("latin1", errors="ignore"))
    fm = next((match for text in parser.form_texts
               if (match := re.search(r"\bFORM\s+(F-6[^\s]*)", text, re.IGNORECASE))), None)
    dm = next((match for text in parser.grouping_texts
               if (match := re.search(r"FILING DATE\s*:?\s*(\d{4}-\d{2}-\d{2})",
                                      text, re.IGNORECASE))), None)
    if not (fm and dm and parser.company_text):
        raise ValueError(f"required index field missing for {path.name}")
    parsed: list[tuple[str, str, str]] = []
    for text in parser.company_text:
        role_match = re.search(r"\((SUBJECT|FILER|FILED BY)\)", text, re.IGNORECASE)
        cik_match = re.search(r"\bCIK\s*:\s*([0-9]+)", text, re.IGNORECASE)
        if role_match and cik_match:
            name = re.split(r"\((?:SUBJECT|FILER|FILED BY)\)", text, maxsplit=1,
                            flags=re.IGNORECASE)[0].strip()
            role = role_match.group(1).upper()
            parsed.append((role, name, cik_key(cik_match.group(1))))
    subjects = [entry for entry in parsed if entry[0] == "SUBJECT"]
    filers = [entry for entry in parsed if entry[0] in ("FILER", "FILED BY")]
    selected = subjects[0] if subjects else (filers[0] if filers else ("", "", ""))
    filer = filers[0] if filers else ("", "", "")
    if not selected[1] or not selected[2]:
        raise ValueError(f"selected SEC party name or CIK is missing for {path.name}")
    digits = re.sub(r"\D", "", path.parent.name)
    return {
        "accession": accession_key(digits),
        "filed_date": dm.group(1),
        "form": fm.group(1).strip().upper(),
        "subject_role": selected[0],
        "subject_name": selected[1],
        "subject_cik": selected[2],
        "filer_name": filer[1],
        "filer_cik": filer[2],
        "subject_count": len(subjects),
        "filer_count": len(filers),
        "multi_flag": int(len(subjects) > 1 or len(filers) > 1),
    }


def input_rows() -> list[dict[str, str]]:
    source = os.environ.get(INPUT_LIST_ENV)
    if not source:
        raise RuntimeError(f"{INPUT_LIST_ENV} was not supplied by the registered runner")
    with Path(source).open("r", encoding="utf-8", newline="") as handle:
        rows = list(csv.DictReader(handle, delimiter="\t"))
    if len(rows) != EXPECTED_LIST_COUNT:
        raise ValueError(f"prepared file-list count changed: {len(rows)}")
    return rows


def pilot(rows: list[dict[str, str]]) -> None:
    chosen: dict[str, dict[str, str]] = {}
    for row in rows:
        tag = row["input_id"].split("_", 1)[0]
        if tag in ("pre", "post", "index", "large") and tag not in chosen:
            chosen[tag] = row
    for tag in ("pre", "post", "index", "large"):
        if tag not in chosen:
            raise ValueError(f"pilot source tranche is missing: {tag}")
        path = Path(chosen[tag]["filename"])
        if not path.is_file() or path.resolve() != path:
            raise ValueError(f"pilot input missing or resolved through a link: {tag}")
        if tag in ("pre", "post"):
            record = parse_header(path)
            raw = path.read_bytes()
            doc_signals(raw)
            if not record["accession"] or not record["filed_date"] or not record["form"]:
                raise ValueError(f"pilot SEC header is incomplete: {tag}")
        elif tag == "index":
            record = parse_index(path)
            if not record["accession"] or not record["subject_cik"]:
                raise ValueError("pilot SEC index is incomplete")
        else:
            accession_key(re.sub(r"\D", "", path.parent.name))
            plain_text(path.read_bytes())
    Path("data/sec_pilot.ok").write_text("ok\n", encoding="ascii")
    print("pilot checked one accepted input from each SEC tranche")


def main() -> None:
    rows = input_rows()
    if len(sys.argv) > 1 and sys.argv[1] == "--pilot":
        pilot(rows)
        return
    categories = Counter()
    base_records: dict[str, dict[str, str | int]] = {}
    base_ids: dict[str, str] = {}
    large_docs: dict[str, list[tuple[str, bool, bool, bool, str]]] = defaultdict(list)

    for row in rows:
        input_id = row["input_id"]
        filename = Path(row["filename"])
        if not filename.is_file() or filename.resolve() != filename:
            raise ValueError(f"assigned file missing or resolved through a link: {input_id}")
        tag = input_id.split("_", 1)[0]
        categories[tag] += 1
        if tag in ("pre", "post", "sec"):
            record = parse_header(filename)
            raw = filename.read_bytes()
            strong, mention, sponsor_word, doc_types = doc_signals(raw)
            record.update({
                "input_id": input_id,
                "input_kind": tag,
                "strong_flag": int(strong),
                "mention_flag": int(mention),
                "sponsored_word_flag": int(sponsor_word),
                "strong_doc_types": doc_types,
                "strong_input_ids": "",
            })
            if record["accession"] in base_records:
                raise ValueError("duplicate accession in accepted full submissions")
            base_records[str(record["accession"])] = record
            base_ids[str(record["accession"])] = input_id
        elif tag == "index":
            record = parse_index(filename)
            record.update({
                "input_id": input_id,
                "input_kind": tag,
                "strong_flag": 0,
                "mention_flag": 0,
                "sponsored_word_flag": 0,
                "strong_doc_types": "",
                "strong_input_ids": "",
            })
            if record["accession"] in base_records:
                raise ValueError("duplicate accession in accepted SEC indices")
            base_records[str(record["accession"])] = record
            base_ids[str(record["accession"])] = input_id
        elif tag == "large":
            digits = re.sub(r"\D", "", filename.parent.name)
            accession = accession_key(digits)
            raw = filename.read_bytes()
            text = plain_text(raw)
            match = bool(STRONG.search(text))
            mention = bool(MENTION.search(text))
            sponsor_word = bool(re.search(r"\bSPONSORED\b", text))
            doc_label = filename.name[:40].upper()
            large_docs[accession].append((input_id, match, mention, sponsor_word, doc_label))
        else:
            continue

    for accession, docs in large_docs.items():
        if accession not in base_records:
            raise ValueError("selected large document does not have its accepted index")
        record = base_records[accession]
        signal_docs = [doc for doc in docs if doc[1]]
        if signal_docs:
            record["strong_flag"] = 1
            record["strong_doc_types"] = ",".join(doc[4] for doc in signal_docs)[:240]
            record["strong_input_ids"] = ",".join(doc[0] for doc in signal_docs)
        record["mention_flag"] = int(bool(record["mention_flag"]) or any(doc[2] for doc in docs))
        record["sponsored_word_flag"] = int(
            bool(record["sponsored_word_flag"]) or any(doc[3] for doc in docs)
        )

    if len(base_records) != EXPECTED_ACCESSIONS:
        raise ValueError(f"unique filing count changed: {len(base_records)}")
    if (categories["pre"], categories["post"], categories["index"], categories["large"],
            categories["sec"]) != (1524, 2472, 6, 34, 1):
        raise ValueError(f"accepted source tranche counts changed: {dict(categories)}")

    fields = ["input_id", "input_kind", "accession", "filed_date", "form", "subject_role",
              "subject_cik", "subject_name", "filer_cik", "filer_name", "subject_count",
              "filer_count", "multi_flag", "strong_flag", "mention_flag", "sponsored_word_flag",
              "strong_doc_types", "strong_input_ids"]
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    with OUTPUT.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=fields, delimiter="\t",
                                quoting=csv.QUOTE_MINIMAL)
        writer.writeheader()
        for accession in sorted(base_records):
            record = base_records[accession]
            record["input_id"] = base_ids[accession]
            writer.writerow({field: record.get(field, "") for field in fields})

    by_form = Counter(str(row["form"]) for row in base_records.values())
    by_period = Counter()
    signals = Counter()
    for row in base_records.values():
        date = str(row["filed_date"])
        period = "pre_2008_10_10" if date < "2008-10-10" else (
            "2008_10_10_to_2009" if date <= "2009-12-31" else (
                "2010_or_later" if date[:4] >= "2010" else "other"))
        by_period[period] += 1
        signals[(period, int(row["strong_flag"]), int(row["multi_flag"]))] += 1

    print(f"prepared file-list entries={len(rows)}; accepted accession headers={len(base_records)}")
    print(f"input prefixes={dict(sorted(categories.items()))}")
    print(f"filing forms={dict(sorted(by_form.items()))}")
    print(f"filing periods={dict(sorted(by_period.items()))}")
    print(f"signal/co-filer aggregates={dict(sorted(signals.items()))}")
    print(f"large filings linked to index records={len(large_docs)}")
    print(f"header map written to {OUTPUT.as_posix()}")


if __name__ == "__main__":
    main()
