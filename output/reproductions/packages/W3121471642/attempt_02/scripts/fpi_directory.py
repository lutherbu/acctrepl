"""Read the accepted 1996 SEC foreign-issuer booklet by printed column position."""
from __future__ import annotations

import csv
import hashlib
import os
import sys

import fitz

EXPECTED_SHA = "62660a837ab23a7345b0110bf247ebfc15b1e3e20f743fa9ac2a1f042cc90e48"
EXPECTED_COUNTS = {
    "ARGENTINA": 12, "AUSTRALIA": 26, "BRAZIL": 4, "CHILE": 21,
    "CHINA": 5, "COLOMBIA": 4, "DENMARK": 4, "FINLAND": 5,
    "FRANCE": 18, "GERMANY": 8, "HONG KONG": 5, "IRELAND": 11,
    "ITALY": 13, "JAPAN": 21, "KOREA": 4, "MEXICO": 30,
    "NETHERLANDS": 29, "NEW ZEALAND": 4, "NORWAY": 7, "PERU": 3,
    "PHILIPPINES": 2, "PORTUGAL": 3, "SOUTH AFRICA": 6,
    "SPAIN": 8, "SWEDEN": 10, "UNITED KINGDOM": 81,
}
PAGES = [5, 6, 7, 18, 19, 20, 21, 23, 24, 25, 26, 27, 28, 29, 30, 31]
OCR_FIX = {
    (19, 475): "Olicom A/S", (19, 492): "Tele Danmark A/S",
    (20, 132): "AXA", (20, 359): "Scor",
    (29, 112): "Repsol S.A.", (29, 128): "Telefonica de Espana S.A.",
}


def clean_country(value: str) -> str:
    import re
    return re.sub(r"[^A-Z0-9 ]", "", value.upper()).strip()


def read_rows(path: str) -> list[tuple[int, str, str, str]]:
    raw = open(path, "rb").read()
    if hashlib.sha256(raw).hexdigest() != EXPECTED_SHA:
        raise ValueError("SEC directory hash does not match the assigned input")
    doc = fitz.open(stream=raw, filetype="pdf")
    rows = []
    for page_no in PAGES:
        words = doc[page_no - 1].get_text("words")
        country_header = next((w for w in words if w[4] == "COUNTRY"), None)
        market_header = next((w for w in words if w[4] == "MARKET"), None)
        if country_header is None or market_header is None:
            continue
        x_country, y_header = country_header[0], country_header[1]
        x_market = market_header[0]
        anchors = sorted(
            (w[1], w[4]) for w in words
            if abs(w[0] - x_country) < 6 and y_header + 5 < w[1] < 742 and len(w[4]) >= 2
        )
        for y, _ in anchors:
            row = sorted((w[0], w[4]) for w in words if abs(w[1] - y) < 5.5 and w[0] > x_country - 287)
            country = " ".join(t for x, t in row if x_country - 6 <= x < x_market - 6)
            company = " ".join(t for x, t in row if x < x_country - 6)
            market = " ".join(t for x, t in row if x >= x_market - 6)
            key = clean_country(country)
            if key in EXPECTED_COUNTS:
                company = OCR_FIX.get((page_no, round(y)), company)
                rows.append((page_no, key, company.strip(), market.strip()))
    return rows


def main() -> None:
    path = os.environ.get("ACCTREPL_INPUT_12")
    if not path:
        raise ValueError("Assigned SEC directory input is unavailable")
    raw = open(path, "rb").read()
    digest = hashlib.sha256(raw).hexdigest()
    if digest != EXPECTED_SHA:
        raise ValueError("SEC directory hash does not match the assigned input")
    if "--smoke" in sys.argv:
        with fitz.open(stream=raw, filetype="pdf") as doc:
            if doc.page_count != 32:
                raise ValueError("Unexpected SEC directory page count")
        print("OK")
        return
    rows = read_rows(path)
    counts = {}
    for _, country, _, _ in rows:
        counts[country] = counts.get(country, 0) + 1
    for country, expected in EXPECTED_COUNTS.items():
        if country not in {"CHILE", "PORTUGAL"} and counts.get(country, 0) != expected:
            raise ValueError("SEC directory detail count failed for a reconciled country")
    writer = csv.writer(sys.stdout, lineterminator="\n")
    writer.writerow(["page", "country", "company", "market"])
    writer.writerows(rows)


if __name__ == "__main__":
    main()
