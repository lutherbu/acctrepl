"""Classify each dated annual exchange exposure from candidate links and SEC directory rows."""
from __future__ import annotations

import csv
import collections
import re
import sys
import unicodedata
from difflib import SequenceMatcher


STOP = set("CORPORATION COMPANY CO CORPORATIONS CORP SA PLC LIMITED INC INCORPORATED AB NV AG AS HOLDING HOLDINGS ORD SHS PTY LTD DE DEL US N V O A C B P L S PA THE AND GROUP COM ADR ADRS SPONSORED SPON UNSPON III NEW INDS INTL TRUST REGISTERED OF CL".split())
REPLACE = {
    "MFG": "MANUFACTURING", "PHARM": "PHARMACEUTICAL", "INTL": "INTERNATIONAL",
    "EL": "ELECTRIC", "ELEC": "ELECTRIC", "ELEK": "ELECTRIC", "TEL": "TELEPHONE",
    "NATL": "NATIONAL", "BK": "BANK", "FINL": "FINANCIAL", "PETE": "PETROLEUM",
    "TOB": "TOBACCO", "HLDGS": "HOLDINGS", "CHEM": "CHEMICAL",
}


def clean(value: str) -> list[str]:
    value = unicodedata.normalize("NFKD", value.replace("&", " and ")).encode("ascii", "ignore").decode().upper()
    value = re.sub(r"\b(S\W*A|A\W*S|A\W*G|A\W*B|P\W*L\W*C|N\W*V|L\W*T\W*D)\b", " ", value)
    for source, target in REPLACE.items():
        value = re.sub(r"\b" + re.escape(source) + r"\b", target, value)
    return [token for token in re.findall(r"[A-Z0-9]+", value) if token not in STOP]


def similarity(left: str, right: str) -> float:
    a, b = clean(left), clean(right)
    if not a or not b:
        return 0.0
    aa, bb = "".join(a), "".join(b)
    overlap = set(a) & set(b)
    if aa == bb and len(aa) >= 3:
        return 1.0
    if (aa.startswith(bb) or bb.startswith(aa)) and min(len(aa), len(bb)) >= 5:
        return 0.95
    if a[0] == b[0] and len(a[0]) >= 5 and (len(a) == 1 or len(b) == 1):
        return 0.95
    token_score = len(overlap) / max(len(a), len(b))
    long_token = 0.86 if overlap and max(map(len, overlap)) >= 6 else 0.0
    return max(SequenceMatcher(None, aa, bb).ratio(), token_score, long_token)


def canon_country(value: str) -> str:
    value = re.sub(r"[^A-Z0-9 ]", "", value.upper()).strip()
    aliases = {
        "KOREA SOUTH": "KOREA", "SOUTH KOREA": "KOREA", "U K": "UNITED KINGDOM",
        "UK": "UNITED KINGDOM", "U KINGDOM": "UNITED KINGDOM", "GREAT BRITAIN": "UNITED KINGDOM",
        "KOREA": "KOREA", "COLOMBIA": "COLOMBIA", "COLUMBIA": "COLOMBIA",
    }
    return aliases.get(value, value)


def market_venue(value: str) -> str | None:
    market = re.sub(r"[^A-Z0-9]+", " ", value.upper()).strip()
    if "DEBT" in market:
        return None
    if "NYSE" in market:
        return "NYSE"
    if "AMEX" in market:
        return "AMEX"
    if "NMS" in market or "NASDAQ" in market or "SMCAP" in market:
        return "NASDAQ"
    return None


def sec_venue(exch: int) -> str | None:
    return {1: "NYSE", 2: "AMEX", 3: "NASDAQ"}.get(exch)


def read_csv(path: str) -> list[dict[str, str]]:
    with open(path, newline="", encoding="utf-8-sig") as stream:
        return [{key.lower(): (value or "").strip() for key, value in row.items()} for row in csv.DictReader(stream)]


def number(value: str) -> int:
    try:
        return int(float(value))
    except (TypeError, ValueError):
        return 0


def truth(value: str) -> bool:
    return value.strip().lower() in {"1", "true", "yes"}


def classify(candidates: list[dict[str, str]], directory: list[dict[str, str]]) -> list[dict[str, str]]:
    by_country: dict[str, list[dict[str, str]]] = collections.defaultdict(list)
    for row in directory:
        row = dict(row)
        row["country"] = canon_country(row.get("country", ""))
        row["venue"] = market_venue(row.get("market", ""))
        by_country[row["country"]].append(row)

    groups: dict[str, list[dict[str, str]]] = collections.defaultdict(list)
    for row in candidates:
        groups[row.get("gvkey", "")].append(row)

    out = []
    for gvkey, rows in groups.items():
        first = rows[0]
        country = canon_country(first.get("country", ""))
        fpi_rows = [] if country in {"CHILE", "PORTUGAL"} else by_country.get(country, [])
        exchange_rows = [d for d in fpi_rows if d.get("venue")]
        issues = [r for r in rows if r.get("permno") and sec_venue(number(r.get("exchcd", "")))]
        direct_country = country in {"CANADA", "ISRAEL"}
        dr_issues = [r for r in issues if 30 <= number(r.get("shrcd", "")) <= 39]
        direct_issues = [
            r for r in issues
            if direct_country and number(r.get("shrcd", "")) in {10, 11, 12}
        ]

        pairs = []
        for issue in dr_issues:
            for listing in exchange_rows:
                if listing["venue"] != sec_venue(number(issue.get("exchcd", ""))):
                    continue
                us_score = similarity(issue.get("comnam", ""), listing.get("company", ""))
                home_score = similarity(first.get("ws_name", ""), listing.get("company", ""))
                pairs.append((max(us_score, home_score), us_score, home_score, listing.get("company", "")))
        pairs.sort(key=lambda item: item[0], reverse=True)
        best_total = pairs[0][0] if pairs else 0.0
        best_us = pairs[0][1] if pairs else 0.0
        best_home = pairs[0][2] if pairs else 0.0
        matched_names = {
            clean(pair[3])[0] if clean(pair[3]) else pair[3]
            for pair in pairs if pair[1] >= 0.81 and pair[2] >= 0.81 and pair[0] >= 0.90
        }
        dual_name = len(matched_names) == 1

        if dr_issues:
            broad, strict, direct, status = "1", ("1" if dual_name else ""), "0", "dated_dr_issue"
        elif direct_issues:
            direct_scores = [
                similarity(first.get("ws_name", ""), issue.get("comnam", ""))
                for issue in direct_issues
            ]
            best_home = max(direct_scores, default=0.0)
            direct_names = {
                clean(issue.get("comnam", ""))[0]
                for issue in direct_issues if clean(issue.get("comnam", ""))
                and similarity(first.get("ws_name", ""), issue.get("comnam", "")) >= 0.81
            }
            broad, strict, direct, status = "1", ("1" if len(direct_names) == 1 else ""), "1", "dated_direct_issue"
            best_total, best_us = best_home, best_home
        elif issues:
            broad, strict, direct, status = "0", "0", "0", "ordinary_foreign_common_without_adr"
        else:
            possible = [(similarity(first.get("ws_name", ""), d.get("company", "")), d)
                        for d in fpi_rows]
            possible.sort(key=lambda item: item[0], reverse=True)
            max_score = possible[0][0] if possible else 0.0
            otc = [(score, row) for score, row in possible if row.get("venue") is None]
            otc.sort(key=lambda item: item[0], reverse=True)
            if max_score >= 0.78:
                broad, strict, direct, status = "", "", "", "unlinked_directory_exchange_candidate"
                best_total = max_score
            elif country in {"CHILE", "PORTUGAL"}:
                broad, strict, direct, status = "", "", "", "directory_count_conflict"
            elif otc and otc[0][0] >= 0.90:
                broad, strict, direct, status = "0", "0", "0", "otc_or_debt_only"
                best_total = otc[0][0]
            else:
                broad, strict, direct, status = "0", "0", "0", "no_dated_exchange_issue"

        out.append({
            "gvkey": gvkey, "xlist": broad, "xlist_strict": strict,
            "direct_listing": direct, "list_status": status,
            "name_total": f"{best_total:.3f}", "name_us": f"{best_us:.3f}",
            "name_home": f"{best_home:.3f}",
        })
    return out

def main() -> None:
    if len(sys.argv) != 4:
        raise ValueError("usage: adr_classify.py candidates.csv directory.csv output.csv")
    candidates = read_csv(sys.argv[1])
    directory = read_csv(sys.argv[2])
    result = classify(candidates, directory)
    fields = ["gvkey", "xlist", "xlist_strict", "direct_listing", "list_status",
              "name_total", "name_us", "name_home"]
    with open(sys.argv[3], "w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=fields, lineterminator="\n")
        writer.writeheader()
        writer.writerows(result)
    unresolved = sum(row["xlist"] not in {"0", "1"} for row in result)
    print("CLASSIFIED", len(result), "TREATED", sum(row["xlist"] == "1" for row in result),
          "CONTROLS", sum(row["xlist"] == "0" for row in result), "UNRESOLVED", unresolved)


if __name__ == "__main__":
    main()
