"""Stream only assigned WDI country-years to the registered SAS build."""
from __future__ import annotations
import csv
import io
import json
import os
import re
import sys
import zipfile
import xml.etree.ElementTree as ET

SERIES = {
    "NY.GDP.PCAP.CD": "gdp_usd",
    "NY.GDP.PCAP.KD.ZG": "gdp_growth",
    "NY.GDP.PCAP.KD": "gdp_constant",
}
YEARS = range(1997, 2005)

def local_name(tag: str) -> str:
    return tag.rsplit("}", 1)[-1]

def col_number(ref: str) -> int:
    letters = re.match(r"[A-Z]+", ref).group(0)
    n = 0
    for char in letters:
        n = n * 26 + ord(char) - 64
    return n

def cell_value(cell: ET.Element, shared: list[str]):
    typ = cell.attrib.get("t")
    value = None
    for child in cell:
        if local_name(child.tag) == "v":
            value = child.text
            break
    if value is None:
        return None
    if typ == "s":
        return shared[int(value)]
    return value

def json_records(path: str):
    with open(path, "r", encoding="utf-8") as fh:
        obj = json.load(fh)
    if not isinstance(obj, list) or len(obj) < 2:
        raise ValueError("WDI API response has an unexpected top-level shape")
    records = obj[1]
    if not isinstance(records, list):
        raise ValueError("WDI API response has no observation list")
    return records

def load_api(path: str, target: set[str], field: str, values: dict):
    for row in json_records(path):
        iso = row.get("countryiso3code")
        date = row.get("date")
        if iso in target and date is not None and int(date) in YEARS:
            value = row.get("value")
            values.setdefault((iso, int(date)), {})[field] = value

def workbook_rows(path: str, target: set[str]):
    with zipfile.ZipFile(path) as outer:
        names = outer.namelist()
        if names != ["WDIEXCEL.xlsx"]:
            raise ValueError("Unexpected WDI archive member list")
        workbook = io.BytesIO(outer.read("WDIEXCEL.xlsx"))
    with zipfile.ZipFile(workbook) as inner:
        shared_root = ET.fromstring(inner.read("xl/sharedStrings.xml"))
        shared = ["".join(text.text or "" for text in si.iter() if local_name(text.tag) == "t")
                  for si in shared_root if local_name(si.tag) == "si"]
        del shared_root
        values: dict[tuple[str, int], dict[str, object]] = {}
        year_cols: dict[int, int] = {}
        first = True
        with inner.open("xl/worksheets/sheet1.xml") as fh:
            for _, row in ET.iterparse(fh, events=("end",)):
                if local_name(row.tag) != "row":
                    continue
                items = {}
                previous_col = 0
                for cell in row:
                    if local_name(cell.tag) == "c":
                        ref = cell.attrib.get("r", "")
                        col = col_number(ref) if ref else previous_col + 1
                        previous_col = col
                        items[col] = cell_value(cell, shared)
                if first:
                    first = False
                    if items.get(1) != "Country Name" or items.get(2) != "Country Code" or items.get(4) != "Indicator Code":
                        raise ValueError("WDI workbook header does not match the reviewed edition")
                    for col, value in items.items():
                        if col > 4 and value is not None and str(value).isdigit():
                            year = int(value)
                            if year in YEARS:
                                year_cols[year] = col
                else:
                    iso = items.get(2)
                    series = items.get(4)
                    if iso in target and series in SERIES:
                        field = SERIES[series]
                        for year, col in year_cols.items():
                            val = items.get(col)
                            if val not in (None, "", ".."):
                                values.setdefault((iso, year), {})[field] = float(val)
                row.clear()
                parent = row.getparent() if hasattr(row, "getparent") else None
                if parent is not None:
                    while row.getprevious() is not None:
                        del parent[0]
        return values

def main():
    if len(sys.argv) > 1 and sys.argv[1] == "--smoke":
        required = ["ACCTREPL_INPUT_10", "ACCTREPL_INPUT_11", "ACCTREPL_INPUT_12"]
        if any(not os.environ.get(k) for k in required):
            raise ValueError("A reviewed WDI input binding is missing")
        land_path = os.environ["ACCTREPL_INPUT_10"]
        listed_path = os.environ["ACCTREPL_INPUT_11"]
        archive_path = os.environ["ACCTREPL_INPUT_12"]
        land = json_records(land_path)
        target = {row.get("countryiso3code") for row in land if row.get("countryiso3code")}
        if len(target) != 33:
            raise ValueError("Reviewed land file no longer identifies 33 target jurisdictions")
        values: dict[tuple[str, int], dict[str, object]] = {}
        load_api(land_path, target, "land", values)
        load_api(listed_path, target, "listed", values)
        for key, fields in workbook_rows(archive_path, target).items():
            values.setdefault(key, {}).update(fields)
        if len(target) * len(YEARS) != 264:
            raise ValueError("WDI country-year grid has an unexpected size")
        if any(any(values.get((iso, year), {}).get(field) is None
                   for field in ("gdp_usd", "gdp_growth", "gdp_constant"))
               for iso in target for year in range(1998, 2005)):
            raise ValueError("Required in-window WDI macro series contain gaps")
        print("OK")
        return
    land_path = os.environ["ACCTREPL_INPUT_10"]
    listed_path = os.environ["ACCTREPL_INPUT_11"]
    archive_path = os.environ["ACCTREPL_INPUT_12"]
    land = json_records(land_path)
    target = {row.get("countryiso3code") for row in land if row.get("countryiso3code")}
    if len(target) != 33:
        raise ValueError("Reviewed land file no longer identifies 33 target jurisdictions")
    values: dict[tuple[str, int], dict[str, object]] = {}
    load_api(land_path, target, "land", values)
    load_api(listed_path, target, "listed", values)
    archive = workbook_rows(archive_path, target)
    for key, fields in archive.items():
        values.setdefault(key, {}).update(fields)
    out = csv.writer(sys.stdout, lineterminator="\n")
    out.writerow(["iso3", "year", "gdp_usd", "gdp_growth", "gdp_constant", "land", "listed"])
    for iso in sorted(target):
        for year in YEARS:
            record = values.get((iso, year), {})
            row = [iso, year]
            for field in ("gdp_usd", "gdp_growth", "gdp_constant", "land", "listed"):
                val = record.get(field)
                row.append("" if val is None else format(float(val), ".15g"))
            out.writerow(row)

if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print(f"WDI extraction failed: {type(exc).__name__}", file=sys.stderr)
        sys.exit(2)
