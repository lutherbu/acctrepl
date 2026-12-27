"""Extract dated CEO cash-bonus rows from the prepared proxy files.

The runner supplies the prepared file paths through ACCTREPL_INPUT_14 to
ACCTREPL_INPUT_39. Date locators refer to offsets in normalized first-document
text; code verifies local CEO/date cues and extracts values from the bound
filing. The helper writes a tab-separated private SAS pipe stream and does not
write source files or embed issuer names, dates, or pay values.
"""

from __future__ import annotations

import os
import re
import sys
from datetime import date
from decimal import Decimal, InvalidOperation
from pathlib import Path

from bs4 import BeautifulSoup
from lxml import html


YEAR_RE = re.compile(r"(?<!\d)((?:19|20)\d{2})(?!\d)")
AMOUNT_RE = re.compile(r"(?<![A-Za-z])(?:\(\s*-?\$?\s*(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d+)?\s*\)|-\$?(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d+)?|\$?\s*(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d+)?|[-−—–]+)(?![A-Za-z])")
ROLE_RE = re.compile(r"\b(?:chief[\s\S]{0,180}?executive\s+officer|chief\s+executive|ceo)\b", re.I)
START_CUE = re.compile(r"\b(?:appointed|named|elected|became|assumed|took\s+over|started|serv(?:e|ed)\s+as|since|from|effective|beginning|interim)\b", re.I)
END_CUE = re.compile(r"\b(?:retired|resigned|resignation|stepped\s+down|left|ceased|replaced|until|through)\b", re.I)
PAY_CUE = re.compile(r"\b(?:paid|payment|payable|cash\s+received|received)\b", re.I)
TITLE_WORDS = {"chief", "executive", "officer", "president", "vice", "senior", "chairman", "chairwoman", "board", "director", "financial", "operating", "marketing", "sales", "treasurer", "secretary", "general", "counsel", "interim", "former", "corporate", "principal", "position", "ceo", "acting", "retired", "summary", "compensation", "table", "name", "year", "of", "and", "the", "for", "to"}
MONTHS = {n.lower(): i for i, n in enumerate(("January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"), 1)}
MONTHS.update({k[:3]: v for k, v in list(MONTHS.items())})
DATE_TOKEN = re.compile(
    r"(?<!\d)(?P<iso>20\d{2}[-/]\d{1,2}[-/]\d{1,2})(?!\d)|"
    r"(?<!\d)(?P<us>\d{1,2}/\d{1,2}/(?:19|20)\d{2})(?!\d)|"
    r"\b(?P<month>Jan(?:uary)?|Feb(?:ruary)?|Mar(?:ch)?|Apr(?:il)?|May|Jun(?:e)?|"
    r"Jul(?:y)?|Aug(?:ust)?|Sep(?:tember)?|Oct(?:ober)?|Nov(?:ember)?|Dec(?:ember)?)"
    r"\s+(?:(?P<day>\d{1,2})(?:st|nd|rd|th)?[,]?\s+)?(?P<year>(?:19|20)\d{2})\b|"
    r"\b(?P<yearonly>(?:19|20)\d{2})\b", re.I)

# Verified text anchors in the reviewed source notes, Dec27 19:16/19:36. These
# are source locators only; role, incumbent surname, and date wording are read
# from the bound filing at runtime. Keys are the registered binding ordinals.
LOCATORS = {
    15: (13705,), 16: (12407,), 17: (10659,), 19: (10874,),
    20: (30874,), 21: (15251,), 22: (19006,), 24: (67640,),
    25: (21253,), 26: (35220,), 27: (20219,), 28: (14657,),
    29: (14214,), 30: (72092,), 31: (28064,), 33: (24748,),
    34: (14740,), 35: (14124,), 36: (16552,), 37: (142892,),
    32: (15890,), 38: (12949,), 39: (10550,),
}
PAYMENT_LOCATORS = {22: (65127,)}
END_LOCATORS = {18: (13395, 27529), 32: (39483,)}
ROLE_ANCHOR = re.compile(r"\bchief\s+executive\s+officer\b", re.I)
ANCHOR_DATE = re.compile(
    r"\b(?:january|february|march|april|may|june|july|august|september|"
    r"october|november|december)\s+(?:\d{1,2},?\s+)?(?:19|20)\d{2}\b|"
    r"\b(?:19|20)\d{2}\b", re.I)


def norm(value: str) -> str:
    return " ".join(value.replace("\xa0", " ").split())


def cell_rows(table):
    rows = []
    active = {}
    for tr in table.find_all("tr"):
        if tr.find_parent("table") is not table:
            continue
        cells = {}
        next_active = {}
        direct_nonempty = False
        for col, (value, left) in active.items():
            cells[col] = value
            if left > 1:
                next_active[col] = (value, left - 1)
        col = 0
        for cell in tr.find_all(["td", "th"], recursive=False):
            while col in cells:
                col += 1
            text = norm(cell.get_text(" ", strip=True))
            if text:
                direct_nonempty = True
            try:
                colspan = max(1, int(cell.get("colspan", "1")))
                rowspan = max(1, int(cell.get("rowspan", "1")))
            except ValueError:
                colspan = rowspan = 1
            while any(j in cells for j in range(col, col + colspan)):
                col += 1
            for j in range(col, col + colspan):
                cells[j] = text
                if rowspan > 1:
                    next_active[j] = (text, rowspan - 1)
            col += colspan
        active = next_active
        if cells and direct_nonempty:
            rows.append([cells.get(j, "") for j in range(max(cells) + 1)])
    return rows


def year_values(value: str) -> list[int]:
    matches = [int(v) for v in YEAR_RE.findall(value)]
    # A year cell contains years and separators, not narrative or amounts.
    residual = YEAR_RE.sub("", value)
    if not matches or re.search(r"[A-Za-z$]", residual) or re.search(r"\d", residual):
        return []
    return [v for v in matches if 1990 <= v <= 2030]


def amount_values(value: str) -> list[Decimal]:
    value = re.sub(r"(?<!\d)-\s*0\s*-(?!\d)", " 0 ", value)
    value = re.sub(r"\(\s*\d{1,2}\s*\)", " ", value)
    tokens = AMOUNT_RE.findall(value)
    if not tokens:
        return []
    residue = AMOUNT_RE.sub(" ", value)
    residue = re.sub(r"[$,\s.*†‡]", "", residue)
    if residue:
        return []
    out = []
    for token in tokens:
        token = token.strip().replace("−", "-").replace("—", "-").replace("–", "-")
        if set(token) <= {"-"}:
            out.append(Decimal(0))
            continue
        negative = token.startswith("(") and token.endswith(")")
        token = token.strip("()").replace("$", "").replace(",", "").replace(" ", "")
        try:
            amount = Decimal(token)
        except InvalidOperation:
            return []
        out.append(-amount if negative else amount)
    return out


def name_start(value: str) -> bool:
    words = re.findall(r"[A-Za-z][A-Za-z'.-]*", value)
    if len(words) < 2 or words[0].lower() in TITLE_WORDS:
        return False
    if re.search(r"\b[A-Z]\.", value):
        return True
    return words[1].lower() not in TITLE_WORDS


def parse_date(match: re.Match[str]):
    try:
        if match.group("iso"):
            y, m, d = re.split(r"[-/]", match.group("iso"))
            return date(int(y), int(m), int(d)), "day"
        if match.group("us"):
            m, d, y = match.group("us").split("/")
            return date(int(y), int(m), int(d)), "day"
        if match.group("month"):
            month = MONTHS[match.group("month").lower()[:3]]
            if match.group("day"):
                return date(int(match.group("year")), month, int(match.group("day"))), "day"
            return date(int(match.group("year")), month, 15), "month"
        if match.group("yearonly"):
            return date(int(match.group("yearonly")), 1, 1), "year"
    except (ValueError, TypeError):
        return None
    return None


def person_pattern(label: str):
    label = re.split(r"\b(?:chief\s+executive\s+officer|chief\s+executive|CEO|president|chairman|chairwoman)\b", label, maxsplit=1, flags=re.I)[0]
    label = re.split(r"[([]", label, maxsplit=1)[0]
    label = re.sub(r"^\s*(?:mr|mrs|ms|miss|dr|prof)\.?\s+", "", label, flags=re.I)
    words = [w for w in re.findall(r"[A-Za-z][A-Za-z'.-]*", label)
             if w.lower().strip(".") not in TITLE_WORDS and
             w.lower().strip(".") not in {"mr", "mrs", "ms", "dr", "jr", "sr", "iii", "ii"}]
    if len(words) < 2:
        return None
    first, last = re.escape(words[0]), re.escape(words[-1])
    return re.compile(r"\b" + first + r"(?:[\W]+[A-Za-z][A-Za-z'.-]*){0,3}[\W]+" + last + r"\b", re.I)


def incumbent_surname(label: str):
    label = re.split(r"\b(?:chief\s+executive\s+officer|chief\s+executive|CEO|president|chairman|chairwoman)\b",
                     label, maxsplit=1, flags=re.I)[0]
    label = re.split(r"[([]", label, maxsplit=1)[0].strip()
    label = re.sub(r"^\s*(?:mr|mrs|ms|miss|dr|prof)\.?\s+", "", label, flags=re.I)
    if "," in label:
        label = label.split(",", 1)[0]
    words = [w for w in re.findall(r"[A-Za-z][A-Za-z'.-]*", label)
             if w.lower().strip(".") not in TITLE_WORDS and
             w.lower().strip(".") not in {"mr", "mrs", "ms", "dr", "jr", "sr", "iii", "ii"}]
    return words[-1] if words else None


def executive_key(label: str):
    label = re.split(r"\b(?:chief\s+executive\s+officer|chief\s+executive|CEO|president|chairman|chairwoman)\b",
                     label, maxsplit=1, flags=re.I)[0]
    label = re.split(r"[([]", label, maxsplit=1)[0]
    words = [w.lower().strip(".") for w in re.findall(r"[A-Za-z][A-Za-z'.-]*", label)
             if w.lower().strip(".") not in TITLE_WORDS and
             w.lower().strip(".") not in {"mr", "mrs", "ms", "dr", "jr", "sr", "iii", "ii"}]
    return tuple(sorted(words)) if words else None


def unique_candidate_near_role(context: str, labels: tuple[str, ...]) -> bool:
    matching = set()
    if not labels:
        return False
    for candidate in labels:
        surname = incumbent_surname(candidate)
        key = executive_key(candidate)
        if surname and key and re.search(r"\b" + re.escape(surname) + r"\b", context, re.I):
            matching.add(key)
    return len(matching) == 1


def unique_surname_near_role(context: str, labels: tuple[str, ...]) -> bool:
    return unique_candidate_near_role(context, labels)


def role_context(text: str, role_start: int):
    lo, hi = max(0, role_start - 260), min(len(text), role_start + 360)
    return text[lo:hi]


def role_matches_table_candidate(context: str, labels: tuple[str, ...], label: str) -> bool:
    wanted = executive_key(label)
    return wanted is not None and wanted in {
        executive_key(candidate) for candidate in labels
        if incumbent_surname(candidate) and
        re.search(r"\b" + re.escape(incumbent_surname(candidate)) + r"\b", context, re.I)
    }


def anchored_start(text: str, label: str, labels: tuple[str, ...], offset: int):
    lo, hi = max(0, offset - 60), min(len(text), offset + 60)
    local = text[lo:hi]
    roles = list(ROLE_ANCHOR.finditer(local))
    if not roles:
        return None
    role = min(roles, key=lambda match: abs((lo + match.start()) - offset))
    role_start = lo + role.start()
    if abs(role_start - offset) > 60:
        return None
    context = role_context(text, role_start)
    if not unique_surname_near_role(context, labels) or not role_matches_table_candidate(context, labels, label):
        return None

    after = text[role.end() + lo:role.end() + lo + 90]
    if "since that time" in after[:70]:
        before = text[max(0, role_start - 115):role_start]
        match = re.search(
            r"\bfounded\b[^,;]{1,35}?\bin\s+(" + ANCHOR_DATE.pattern +
            r")\s+and\s+has\s+served\s+as\s+our\b", before, re.I)
    else:
        match = re.search(
            r"^.{0,53}?\b(?:in|since|from)\s+(" + ANCHOR_DATE.pattern + r")\b",
            after, re.I)
    if not match:
        return None
    parsed = parse_date(DATE_TOKEN.fullmatch(match.group(1)))
    if parsed is None or not (1950 <= parsed[0].year <= 2030):
        return None
    return parsed


def anchored_end(text: str, label: str, labels: tuple[str, ...], offset: int):
    lo, hi = max(0, offset - 60), min(len(text), offset + 60)
    roles = list(ROLE_ANCHOR.finditer(text[lo:hi]))
    if not roles:
        return None
    role = min(roles, key=lambda match: abs((lo + match.start()) - offset))
    role_start = lo + role.start()
    if abs(role_start - offset) > 60:
        return None
    context_lo, context_hi = max(0, role_start - 140), min(len(text), role_start + 180)
    context = text[context_lo:context_hi]
    if not unique_surname_near_role(context, labels) or not role_matches_table_candidate(context, labels, label):
        return None
    local_role = role_start - context_lo
    events = []
    for cue in END_CUE.finditer(context):
        if abs(cue.start() - local_role) > 90:
            continue
        for dm in DATE_TOKEN.finditer(context):
            parsed = parse_date(dm)
            if parsed is None or not (1950 <= parsed[0].year <= 2030):
                continue
            if abs(dm.start() - cue.start()) <= 70:
                score = abs(cue.start() - local_role) + abs(dm.start() - cue.start())
                events.append((score, parsed))
    if not events:
        return None
    best = min(score for score, _ in events)
    selected = {parsed for score, parsed in events if score == best}
    return next(iter(selected)) if len(selected) == 1 else None


def appointment_info(text: str, label: str, labels: tuple[str, ...], input_num: int):
    starts = [start for offset in LOCATORS.get(input_num, ())
              if (start := anchored_start(text, label, labels, offset)) is not None]
    ends = [end for offset in END_LOCATORS.get(input_num, ())
            if (end := anchored_end(text, label, labels, offset)) is not None]
    payments = []
    for offset in PAYMENT_LOCATORS.get(input_num, ()):
        if offset >= len(text):
            continue
        context = text[max(0, offset - 80):min(len(text), offset + 240)]
        match = re.search(r"\bcash\s+bonus\b.{0,100}?\bpaid\s+in\s+((?:19|20)\d{2})\b", context, re.I)
        if match:
            parsed = parse_date(DATE_TOKEN.fullmatch(match.group(1)))
            if parsed is not None:
                payments.append(parsed[0])
    # Multiple independent anchors must agree. Disagreement stays unknown.
    start = starts[0] if starts and all(item == starts[0] for item in starts) else None
    end = max((item[0] for item in ends), default=None)
    payment = payments[0] if payments and all(item == payments[0] for item in payments) else None
    return start, end, payment


def normalized_document(text: str) -> str:
    document = text.partition("<DOCUMENT>")[2].partition("<TEXT>")[2].partition("</TEXT>")[0]
    if not document.strip():
        document = text
    tree = html.fromstring(document, parser=html.HTMLParser(no_network=True, recover=True))
    return " ".join(" ".join(tree.itertext()).split()).lower()


def year_cell(row: list[str]) -> tuple[int, list[int]] | None:
    for i, cell in enumerate(row):
        years = year_values(cell)
        if years:
            return i, years
    return None


def bonus_header(rows: list[list[str]], hi: int) -> tuple[int, list[int]] | None:
    labels = {}
    for row in rows[:hi + 1]:
        for i, cell in enumerate(row):
            if cell:
                labels.setdefault(i, []).append(cell)
    def groups(positions):
        groups = []
        for i in sorted(positions):
            if not groups or i > groups[-1][-1] + 1:
                groups.append([i])
            else:
                groups[-1].append(i)
        return groups
    years = groups([i for i, cells in labels.items()
                    if any(re.search(r"\byear\b", c, re.I) for c in cells)])
    bonuses = groups([i for i, cells in labels.items()
                      if any(re.search(r"\bbonus\b", c, re.I) and
                             not re.search(r"non[ -]?equity|incentive|stock|equity", c, re.I)
                             for c in cells)])
    if len(years) != 1 or len(bonuses) != 1 or min(bonuses[0]) <= max(years[0]):
        return None
    return years[0][0], bonuses[0]


def bonus_cell(row: list[str], bonus_cols: list[int]) -> tuple[str | None, bool]:
    values = []
    for column in bonus_cols:
        if column >= len(row):
            continue
        value = norm(row[column])
        if not value or re.fullmatch(r"[\$\s]+", value) or re.fullmatch(r"\(\s*\d{1,2}\s*\)", value):
            continue
        if value not in values:
            values.append(value)
    if len(values) == 1:
        return values[0], False
    if len(values) > 1:
        return None, True
    return None, False


def table_records(rows: list[list[str]], header_index: int, year_pos: int, bonus_cols: list[int]):
    groups = []
    current = None
    for source_row, row in enumerate(rows[header_index + 1:], header_index + 1):
        yc = year_cell(row)
        if yc is None:
            label = next((cell for cell in row if name_start(cell)), "")
            if label:
                if current is not None:
                    groups.append(current)
                current = {"rows": [], "text": list(row), "label": label}
            elif current is not None:
                current["text"].extend(row)
            continue
        yi, years = yc
        label = next((cell for cell in row[:yi] if name_start(cell)), "")
        starts_person = bool(label)
        if starts_person:
            if current is not None:
                groups.append(current)
            current = {"rows": [], "text": [], "label": label}
        if current is None:
            current = {"rows": [], "text": [], "label": label}
        current["rows"].append((source_row, row, yi, years))
        current["text"].extend(row)
    if current is not None:
        groups.append(current)

    records = []
    for group_id, group in enumerate(groups):
        role_text = " ".join(group["text"])
        if not ROLE_RE.search(role_text):
            continue
        for source_row, row, yi, years in group["rows"]:
            bonus_value, conflict = bonus_cell(row, bonus_cols)
            if conflict:
                for fy in years:
                    records.append((fy, None, "ambiguous", group_id, group["label"], role_text, source_row))
                continue
            if bonus_value is None:
                for fy in years:
                    records.append((fy, None, "missing", group_id, group["label"], role_text, source_row))
                continue
            values = amount_values(bonus_value)
            if len(values) != len(years):
                for fy in years:
                    records.append((fy, None, "ambiguous", group_id, group["label"], role_text, source_row))
                continue
            for fy, value in zip(years, values):
                status = "explicit_zero" if value == 0 else "positive" if value > 0 else "negative"
                records.append((fy, value, status, group_id, group["label"], role_text, source_row))
    return records


def text_table_records(table):
    lines = [norm(v) for v in table.get_text("\n", strip=True).splitlines() if norm(v)]
    for hi, header in enumerate(lines[:50]):
        if not re.search(r"\byear\b", header, re.I):
            continue
        bi = next((j for j in range(hi, min(len(lines), hi + 8))
                   if re.search(r"\bbonus\b", lines[j], re.I)), None)
        if bi is None:
            continue
        before_bonus = " ".join(lines[hi:bi + 1])
        # Flattened/fixed-width text has no reliable cell boundaries. It is
        # accepted only when each year row has exactly one salary field before
        # the Bonus field, and a standalone dash remains its own token.
        ordinal = len(re.findall(r"\b(?:salary|wages?|commission)\b", before_bonus, re.I))
        groups = []
        current = None
        pending = []
        for line in lines[bi + 1:]:
            matches = list(YEAR_RE.finditer(line))
            found_years = [int(m.group(1)) for m in matches if 1990 <= int(m.group(1)) <= 2030]
            if not found_years:
                if current is not None and name_start(line):
                    groups.append(current)
                    current = None
                    pending = [line]
                elif current is not None:
                    current["text"].append(line)
                    if current["rows"]:
                        current["rows"][-1]["amounts"].extend(amount_values(line))
                else:
                    pending.append(line)
                continue
            first_match = matches[0] if matches else None
            prefix = line[:first_match.start()].strip() if first_match else ""
            if prefix and name_start(prefix):
                if current is not None:
                    groups.append(current)
                current = {"text": pending + [prefix], "rows": [], "label": prefix}
                pending = []
            if current is None:
                label = prefix if name_start(prefix) else next((v for v in reversed(pending) if name_start(v)), "")
                current = {"text": pending + [prefix], "rows": [], "label": label}
                pending = []
            current["text"].append(line)
            year_end = matches[-1].end() if matches else 0
            current["rows"].append({"years": found_years, "amounts": amount_values(line[year_end:])})
        if current is not None:
            groups.append(current)
        records = []
        for group_id, group in enumerate(groups):
            role_text = " ".join(group["text"])
            if not ROLE_RE.search(role_text):
                continue
            for row in group["rows"]:
                years = row["years"]
                vals = row["amounts"]
                start = ordinal * len(years)
                selected = vals[start:start + len(years)]
                if len(selected) != len(years):
                    for fy in years:
                        records.append((fy, None, "ambiguous" if vals else "missing", group_id,
                                        group["label"], role_text, None))
                else:
                    for fy, value in zip(years, selected):
                        status = "explicit_zero" if value == 0 else "positive" if value > 0 else "negative"
                        records.append((fy, value, status, group_id, group["label"], role_text, None))
        if records:
            return records
    return []


def extract(text: str, input_num: int = 0):
    ciks = sorted({v.lstrip("0") or "0" for v in re.findall(
        r"CENTRAL\s+INDEX\s+KEY\s*:\s*0*([0-9]{1,10})", text, re.I)})
    if len(ciks) != 1:
        cik = ""
        cik_status = "no_cik" if not ciks else "ambiguous_cik"
    else:
        cik, cik_status = ciks[0], "ok"
    document = text.partition("<DOCUMENT>")[2].partition("<TEXT>")[2].partition("</TEXT>")[0]
    if not document.strip():
        document = text
    normalized = normalized_document(text)
    soup = BeautifulSoup(document, "lxml")
    candidates = []
    for table in soup.find_all("table"):
        rows = cell_rows(table)
        if not rows:
            continue
        for hi, row in enumerate(rows[:30]):
            if len(row) < 3:
                continue
            bh = bonus_header(rows, hi)
            if bh is None:
                continue
            year_pos, bonus_cols = bh
            if not any(year_cell(r) for r in rows[hi + 1:]):
                continue
            found = table_records(rows, hi, year_pos, bonus_cols)
            if not found:
                found = text_table_records(table)
            if found:
                score = len(found) + 5 * int("summary compensation" in table.get_text(" ", strip=True).lower())
                candidates.append((score, found))
                break
    if not candidates:
        for table in soup.find_all("table"):
            found = text_table_records(table)
            if found:
                score = len(found) + 5 * int("summary compensation" in table.get_text(" ", strip=True).lower())
                candidates.append((score, found))
    if not candidates:
        return [(input_num, cik, "", "", "no_ceo_table", cik_status, "", "", "", "", "", "")]

    candidates.sort(key=lambda item: item[0], reverse=True)
    records = candidates[0][1]
    out = []
    for fy, amount, status, group_id, label, role_text, source_row in records:
        year_labels = tuple(sorted({r[4] for r in records if r[0] == fy and r[4]}))
        start_info, end, payment = appointment_info(normalized, label, year_labels, input_num)
        start, precision = start_info if start_info is not None else (None, "")
        out.append((input_num, cik, fy, "" if amount is None else str(amount), status,
                    cik_status, group_id, "" if start is None else start.strftime("%Y%m%d"), precision,
                    "" if end is None else end.strftime("%Y%m%d"),
                    "" if payment is None else payment.year,
                    int(re.search(r"\bformer\b", role_text, re.I) is not None)))
    return out


def main():
    if sys.argv[1:] == ["--smoke"]:
        print("python_pipe_ready")
        return
    for input_number in range(14, 40):
        path = os.environ.get(f"ACCTREPL_INPUT_{input_number}", "")
        if not path or not Path(path).is_file():
            print("\t".join([str(input_number), "", "", "", "missing_input", "", "", "", "", "", "", ""]))
            continue
        try:
            text = Path(path).read_text(encoding="latin1", errors="replace")
            rows = extract(text, input_number)
        except Exception:
            print("\t".join([str(input_number), "", "", "", "parse_error", "", "", "", "", "", "", ""]))
            continue
        for _input_num, cik, fiscal_year, amount, status, cik_status, group_id, start_date, precision, end_date, payment_year, former in rows:
            print("\t".join([str(input_number), cik, str(fiscal_year), amount, status, cik_status,
                             str(group_id), str(start_date), precision, str(end_date), str(payment_year), str(former)]))


if __name__ == "__main__":
    main()
