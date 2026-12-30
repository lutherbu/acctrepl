"""Read the SEC foreign-issuer booklet for the selected fiscal-year snapshot."""
from __future__ import annotations

import csv
import hashlib
import os
import sys
from pathlib import Path

import fitz

EXPECTED_SHA = "62660a837ab23a7345b0110bf247ebfc15b1e3e20f743fa9ac2a1f042cc90e48"
EXPECTED_SHA_BY_YEAR = {
    1996: EXPECTED_SHA,
    1997: "f8dda9ef9cc9fc028510d7d04e5016b9598fa6e65b4803d3c196c68fc10f77ef",
    1998: "81f4f7c5ed8d049cd7442198fd849957eec6d229ce6ccd7848c75817db4d7a5c",
}
EXPECTED_PAGES = {1996: 32, 1997: 27, 1998: 29}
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
PAGE22_TRANSCRIPT = "inputs/fpi_1997_page22.tsv"
PAGE22_TRANSCRIPT_SHA = "22baf6ad0a8997068902a114cb0f5987f374e9b95a7b0d71902d232ffba8b387"
OCR_FIX = {
    (19, 475): "Olicom A/S", (19, 492): "Tele Danmark A/S",
    (20, 132): "AXA", (20, 359): "Scor",
    (29, 112): "Repsol S.A.", (29, 128): "Telefonica de Espana S.A.",
}

DETAIL_COUNTS_BY_YEAR = {
    1997: {
        "ARGENTINA": 17, "AUSTRALIA": 29, "BRAZIL": 13, "CHILE": 25,
        "CHINA": 8, "COLOMBIA": 4, "DENMARK": 5, "FINLAND": 5,
        "FRANCE": 23, "GERMANY": 11, "HONG KONG": 6, "IRELAND": 14,
        "ITALY": 13, "JAPAN": 20, "KOREA": 4, "MEXICO": 35,
        "NETHERLANDS": 32, "NEW ZEALAND": 5, "NORWAY": 6, "PERU": 3,
        "PHILIPPINES": 3, "PORTUGAL": 5, "SOUTH AFRICA": 4,
        "SPAIN": 7, "SWEDEN": 13, "UNITED KINGDOM": 96,
    },
    1998: {
        "ARGENTINA": 21, "AUSTRALIA": 33, "BRAZIL": 27, "CHILE": 25,
        "CHINA": 9, "COLOMBIA": 4, "DENMARK": 4, "FINLAND": 5,
        "FRANCE": 26, "GERMANY": 16, "HONG KONG": 6, "IRELAND": 14,
        "ITALY": 13, "JAPAN": 21, "KOREA": 4, "MEXICO": 42,
        "NETHERLANDS": 36, "NEW ZEALAND": 4, "NORWAY": 7, "PERU": 3,
        "PHILIPPINES": 3, "PORTUGAL": 5, "SOUTH AFRICA": 6,
        "SPAIN": 7, "SWEDEN": 16, "UNITED KINGDOM": 109,
    },
}


def clean_country(value: str) -> str:
    import re
    return re.sub(r"[^A-Z0-9 ]", "", value.upper()).strip()


def input_path(year: int) -> str:
    if year == 1996:
        path = os.environ.get("ACCTREPL_INPUT_12")
        if not path:
            raise ValueError("Assigned 1996 SEC directory input is unavailable")
        return path
    if year in (1997, 1998):
        path = f"inputs/foreignissuers{year}.pdf"
        if not Path(path).is_file():
            raise ValueError("Verified later SEC directory input is unavailable")
        return path
    raise ValueError("No verified SEC directory is assigned for this year")


def verify_input(path: str, year: int) -> bytes:
    raw = open(path, "rb").read()
    if hashlib.sha256(raw).hexdigest() != EXPECTED_SHA_BY_YEAR[year]:
        raise ValueError("SEC directory hash does not match the assigned input")
    with fitz.open(stream=raw, filetype="pdf") as doc:
        if doc.page_count != EXPECTED_PAGES[year]:
            raise ValueError("Unexpected SEC directory page count")
    return raw


def read_page22_transcript() -> list[tuple[int, str, str, str]]:
    raw = open(PAGE22_TRANSCRIPT, "rb").read()
    if hashlib.sha256(raw).hexdigest() != PAGE22_TRANSCRIPT_SHA:
        raise ValueError("SEC page 22 transcription hash does not match")
    rows = []
    reader = csv.DictReader(raw.decode("utf-8").splitlines(), delimiter="\t")
    for row in reader:
        page = int(row["page"])
        country = clean_country(row["country"])
        company = row["company"].strip()
        market = row["market"].strip()
        if page != 22 or country != "MEXICO" or not company or not market:
            raise ValueError("Invalid SEC page 22 transcription row")
        rows.append((page, country, company, market))
    if len(rows) != 30 or len({row[2] for row in rows}) != 30:
        raise ValueError("SEC page 22 transcription must contain 30 unique Mexico rows")
    return rows


def read_rows(path: str, year: int = 1996) -> list[tuple[int, str, str, str]]:
    raw = verify_input(path, year)
    doc = fitz.open(stream=raw, filetype="pdf")
    rows = []
    pages = PAGES if year == 1996 else list(range(5, EXPECTED_PAGES[year] + 1))
    for page_no in pages:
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
                if year == 1996:
                    company = OCR_FIX.get((page_no, round(y)), company)
                rows.append((page_no, key, company.strip(), market.strip()))
    if year == 1997:
        rows.extend(read_page22_transcript())
    return rows


def smoke() -> None:
    for year in (1996, 1997, 1998):
        verify_input(input_path(year), year)
    read_page22_transcript()


def main() -> None:
    if "--smoke" in sys.argv:
        smoke()
        print("OK")
        return
    if len(sys.argv) > 2:
        raise ValueError("usage: fpi_directory.py [1996|1997|1998]")
    year = int(sys.argv[1]) if len(sys.argv) == 2 else 1996
    path = input_path(year)
    rows = read_rows(path, year)
    counts = {}
    for _, country, _, _ in rows:
        counts[country] = counts.get(country, 0) + 1
    expected_counts = EXPECTED_COUNTS if year == 1996 else DETAIL_COUNTS_BY_YEAR[year]
    for country, expected in expected_counts.items():
        if country not in {"CHILE", "PORTUGAL"} and counts.get(country, 0) != expected:
            raise ValueError("SEC directory detail count failed for a reconciled country")
    writer = csv.writer(sys.stdout, lineterminator="\n")
    writer.writerow(["page", "country", "company", "market"])
    writer.writerows(rows)


if __name__ == "__main__":
    main()
