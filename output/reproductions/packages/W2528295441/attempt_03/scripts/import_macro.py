"""Read the assigned WDI and monthly CPI workbooks into country-year controls."""
from __future__ import annotations

import csv
import hashlib
import math
import os
import re
import sys
from collections import defaultdict
from pathlib import Path
from zipfile import ZipFile
from xml.etree import ElementTree as ET
from io import BytesIO

NS = {"m": "http://schemas.openxmlformats.org/spreadsheetml/2006/main",
      "r": "http://schemas.openxmlformats.org/officeDocument/2006/relationships",
      "p": "http://schemas.openxmlformats.org/package/2006/relationships"}
TARGET = {
    "NY.GDP.MKTP.KD.ZG", "PA.NUS.FCRF"
}
TABLE1 = {
    "ARG", "AUS", "AUT", "BEL", "BRA", "CAN", "CHL", "DNK", "EGY", "FIN",
    "FRA", "DEU", "GRC", "HKG", "IND", "IDN", "IRL", "ISR", "ITA", "JPN",
    "KOR", "MYS", "MEX", "NLD", "NZL", "NOR", "PAK", "PER", "PHL", "PRT",
    "SGP", "ZAF", "ESP", "LKA", "SWE", "CHE", "TWN", "THA", "GBR", "USA",
}
TABLE1_INDEX = [
    ("ARG", "Argentina", .50, .43, .54, 179, 8),
    ("AUS", "Australia", .75, .77, 1.00, 1596, 10),
    ("AUT", "Austria", .25, .18, 1.00, 228, 8),
    ("BEL", "Belgium", .42, .34, 1.00, 478, 9),
    ("BRA", "Brazil", .25, .39, .63, 323, 7),
    ("CAN", "Canada", .92, .91, 1.00, 1560, 10),
    ("CHL", "Chile", .58, .50, .70, 147, 10),
    ("DNK", "Denmark", .58, .50, 1.00, 575, 10),
    ("EGY", "Egypt", .50, .34, .42, 15, 2),
    ("FIN", "Finland", .50, .49, 1.00, 491, 10),
    ("FRA", "France", .75, .58, .90, 2116, 10),
    ("DEU", "Germany", .42, .21, .92, 1598, 10),
    ("GRC", "Greece", .33, .38, .62, 316, 8),
    ("HKG", "Hong Kong", .92, .81, .82, 1193, 10),
    ("IND", "India", .92, .75, .42, 728, 9),
    ("IDN", "Indonesia", .50, .59, .40, 404, 9),
    ("IRL", "Ireland", .67, .49, .78, 182, 8),
    ("ISR", "Israel", .67, .65, .48, 48, 5),
    ("ITA", "Italy", .67, .46, .83, 759, 10),
    ("JPN", "Japan", .75, .47, .90, 3391, 10),
    ("KOR", "Korea_South", .75, .55, .54, 970, 10),
    ("MYS", "Malaysia", .92, .78, .68, 1248, 10),
    ("MEX", "Mexico", .58, .35, .54, 260, 8),
    ("NLD", "Netherlands", .50, .62, 1.00, 1063, 10),
    ("NZL", "New_Zealand", .67, .48, 1.00, 327, 10),
    ("NOR", "Norway", .58, .43, 1.00, 478, 10),
    ("PAK", "Pakistan", .58, .52, .30, 75, 7),
    ("PER", "Peru", .33, .59, .25, 58, 6),
    ("PHL", "Philippines", .83, .89, .27, 324, 10),
    ("PRT", "Portugal", .42, .55, .87, 179, 9),
    ("SGP", "Singapore", 1.00, .84, .86, 855, 10),
    ("ZAF", "South_Africa", .83, .58, .44, 939, 9),
    ("ESP", "Spain", .50, .50, .78, 636, 10),
    ("LKA", "Sri_Lanka", .75, .52, .19, 59, 6),
    ("SWE", "Sweden", .58, .45, 1.00, 818, 10),
    ("CHE", "Switzerland", .67, .48, 1.00, 948, 10),
    ("TWN", "Taiwan", .75, .64, .85, 699, 10),
    ("THA", "Thailand", .92, .62, .63, 433, 10),
    ("GBR", "UK", .83, .73, .86, 4155, 10),
    ("USA", "USA", 1.00, .97, 1.00, 4267, 10),
]
WDI_SHA = "c708d30fa881ddbbe5aebb1268f2d476503dc073457962930af9dd43df605e25"
CPI_SHA = "03627f4c9063c79f252bad3ae3d6b851627977be690e9db0c220b08b2e139260"
EURO_CONV = {
    "AUT": (1999, 13.7603), "BEL": (1999, 40.3399), "DEU": (1999, 1.95583),
    "ESP": (1999, 166.386), "FIN": (1999, 5.94573), "FRA": (1999, 6.55957),
    "IRL": (1999, 0.787564), "ITA": (1999, 1936.27), "NLD": (1999, 2.20371),
    "PRT": (1999, 200.482), "GRC": (2001, 340.750),
}


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def col_index(ref: str) -> int:
    letters = re.match(r"[A-Z]+", ref.upper())
    if not letters:
        raise ValueError(f"bad cell reference: {ref!r}")
    result = 0
    for char in letters.group(0):
        result = result * 26 + ord(char) - 64
    return result


def load_shared_strings(z: ZipFile) -> list[str]:
    if "xl/sharedStrings.xml" not in z.namelist():
        return []
    result: list[str] = []
    with z.open("xl/sharedStrings.xml") as stream:
        for _, elem in ET.iterparse(stream, events=("end",)):
            if elem.tag == f"{{{NS['m']}}}si":
                result.append("".join(t.text or "" for t in elem.iter(f"{{{NS['m']}}}t")))
                elem.clear()
    return result


def cell_value(cell: ET.Element, shared: list[str]) -> str | None:
    typ = cell.attrib.get("t")
    if typ == "inlineStr":
        return "".join(t.text or "" for t in cell.iter(f"{{{NS['m']}}}t"))
    value = cell.find("m:v", NS)
    if value is None or value.text is None:
        return None
    if typ == "s":
        return shared[int(value.text)]
    return value.text


def row_cells(row: ET.Element, shared: list[str]) -> dict[int, str | None]:
    result: dict[int, str | None] = {}
    current = 0
    for cell in row.findall("m:c", NS):
        ref = cell.attrib.get("r")
        current = col_index(ref) if ref else current + 1
        result[current] = cell_value(cell, shared)
    return result


def read_wdi(archive: Path) -> tuple[dict[tuple[str, int], float], dict[tuple[str, int], float]]:
    gdp: dict[tuple[str, int], float] = {}
    fx: dict[tuple[str, int], float] = {}
    with ZipFile(archive) as outer:
        names = [n for n in outer.namelist() if n.lower().endswith(".xlsx")]
        if names != ["WDIEXCEL.xlsx"]:
            raise ValueError(f"unexpected WDI ZIP members: {names[:4]}")
        inner_bytes = outer.read(names[0])
    with ZipFile(BytesIO(inner_bytes)) as book:
        shared = load_shared_strings(book)
        years: dict[int, int] = {}
        seen_rows = 0
        with book.open("xl/worksheets/sheet1.xml") as stream:
            for _, row in ET.iterparse(stream, events=("end",)):
                if row.tag != f"{{{NS['m']}}}row":
                    continue
                seen_rows += 1
                cells = row_cells(row, shared)
                if seen_rows == 1:
                    for position, raw in cells.items():
                        if position >= 5 and raw and raw.isdigit():
                            years[position] = int(raw)
                    row.clear()
                    continue
                country = (cells.get(2) or "").strip().upper()
                indicator = (cells.get(4) or "").strip().upper()
                if country not in TABLE1 or indicator not in TARGET:
                    row.clear()
                    continue
                for position, year in years.items():
                    if year < 1992 or year > 2001:
                        continue
                    raw = cells.get(position)
                    if raw in (None, ""):
                        continue
                    val = float(raw)
                    if not math.isfinite(val):
                        continue
                    target = gdp if indicator == "NY.GDP.MKTP.KD.ZG" else fx
                    target[(country, year)] = val
                row.clear()
        if seen_rows != 395277:
            raise ValueError(f"unexpected WDI data row count: {seen_rows}")
    return gdp, fx


def workbook_sheet_path(z: ZipFile, wanted: str) -> str:
    workbook = ET.fromstring(z.read("xl/workbook.xml"))
    rel_id = None
    for sheet in workbook.findall("m:sheets/m:sheet", NS):
        if sheet.attrib.get("name") == wanted:
            rel_id = sheet.attrib.get(f"{{{NS['r']}}}id")
            break
    if not rel_id:
        raise ValueError(f"workbook sheet missing: {wanted}")
    rels = ET.fromstring(z.read("xl/_rels/workbook.xml.rels"))
    for rel in rels.findall("p:Relationship", NS):
        if rel.attrib.get("Id") == rel_id:
            target = rel.attrib["Target"].lstrip("/")
            return target if target.startswith("xl/") else "xl/" + target
    raise ValueError(f"workbook relationship missing: {rel_id}")


def read_cpi(path: Path) -> dict[str, dict[int, float]]:
    values: dict[str, dict[int, float]] = defaultdict(dict)
    with ZipFile(path) as book:
        shared = load_shared_strings(book)
        sheet = workbook_sheet_path(book, "hcpi_m")
        with book.open(sheet) as stream:
            first = True
            for _, row in ET.iterparse(stream, events=("end",)):
                if row.tag != f"{{{NS['m']}}}row":
                    continue
                cells = row_cells(row, shared)
                if first:
                    months: dict[int, int] = {}
                    for pos, raw in cells.items():
                        if pos >= 6 and raw and raw.isdigit() and len(raw) == 6:
                            months[pos] = int(raw)
                    first = False
                    row.clear()
                    continue
                iso = (cells.get(1) or "").strip().upper()
                dtype = (cells.get(4) or "").strip()
                series = (cells.get(5) or "").strip()
                if iso in TABLE1 and dtype == "Index" and series == "Headline Consumer Price Index":
                    for pos, yyyymm in months.items():
                        raw = cells.get(pos)
                        if raw in (None, ""):
                            continue
                        val = float(raw)
                        if math.isfinite(val) and val > 0:
                            values[iso][yyyymm] = val
                row.clear()
    return values


def read_annual_inflation(path: Path) -> dict[tuple[str, int], float]:
    values: dict[tuple[str, int], float] = {}
    with ZipFile(path) as book:
        shared = load_shared_strings(book)
        sheet = workbook_sheet_path(book, "hcpi_a")
        with book.open(sheet) as stream:
            first = True
            for _, row in ET.iterparse(stream, events=("end",)):
                if row.tag != f"{{{NS['m']}}}row":
                    continue
                cells = row_cells(row, shared)
                if first:
                    years = {pos: int(raw) for pos, raw in cells.items()
                             if pos >= 6 and raw and raw.isdigit() and len(raw) == 4}
                    first = False
                    row.clear()
                    continue
                country = (cells.get(1) or "").strip().upper()
                indicator = (cells.get(4) or "").strip()
                series = (cells.get(5) or "").strip()
                if (country in TABLE1 and indicator == "Inflation" and
                        series == "Headline Consumer Price Inflation"):
                    for position, year in years.items():
                        if year < 1993 or year > 2002:
                            continue
                        raw = cells.get(position)
                        if raw in (None, ""):
                            continue
                        value = float(raw) / 100
                        if math.isfinite(value):
                            values[(country, year)] = value
                row.clear()
    return values


def ols_residual_sd(data: dict[tuple[str, int], float], country: str) -> float | None:
    points = sorted((year, data[(country, year)]) for year in range(1992, 2002)
                    if (country, year) in data)
    if len(points) < 5:
        return None
    xs = [float(x) for x, _ in points]
    ys = [float(y) for _, y in points]
    xm = sum(xs) / len(xs)
    ym = sum(ys) / len(ys)
    ssx = sum((x - xm) ** 2 for x in xs)
    slope = sum((x - xm) * (y - ym) for x, y in zip(xs, ys)) / ssx
    intercept = ym - slope * xm
    sse = sum((y - intercept - slope * x) ** 2 for x, y in zip(xs, ys))
    return math.sqrt(sse / (len(points) - 2))


def sample_cv(values: list[float]) -> float | None:
    if len(values) < 5:
        return None
    mean = sum(values) / len(values)
    if mean == 0:
        return None
    return math.sqrt(sum((x - mean) ** 2 for x in values) / (len(values) - 1)) / abs(mean)


def write_country_index(path: Path) -> None:
    with path.open("w", newline="", encoding="utf-8") as stream:
        writer = csv.writer(stream)
        writer.writerow(["iso3", "country", "disreq", "secreg", "law", "pub_firms", "pub_countryyears"])
        writer.writerows(TABLE1_INDEX)


def main() -> int:
    if len(sys.argv) != 2:
        raise SystemExit("usage: import_macro.py output.csv")
    wdi_path = Path(os.environ["ACCTREPL_INPUT_8"])
    cpi_path = Path(os.environ["ACCTREPL_INPUT_9"])
    if sha256(wdi_path) != WDI_SHA:
        raise ValueError("assigned WDI archive hash differs from the accepted December 2023 input")
    if sha256(cpi_path) != CPI_SHA:
        raise ValueError("assigned CPI workbook hash differs from the accepted input")
    gdp, fx = read_wdi(wdi_path)
    cpi = read_cpi(cpi_path)
    annual_inflation = read_annual_inflation(cpi_path)
    rows: list[dict[str, object]] = []
    diagnostics: list[tuple[str, int, int, int, int, int]] = []
    for country in sorted(TABLE1):
        gdp_sd = ols_residual_sd(gdp, country)
        fx_values: list[float] = []
        for year in range(1992, 2002):
            raw = fx.get((country, year))
            if raw is None:
                continue
            adoption = EURO_CONV.get(country)
            if adoption and year < adoption[0]:
                raw = raw / adoption[1]
            fx_values.append(raw)
        fx_cv = sample_cv(fx_values)
        for fiscal_year in range(1992, 2002):
            monthly_rates = []
            target_year = fiscal_year + 1
            months = 0
            for month in range(1, 13):
                yyyymm = target_year * 100 + month
                prev = target_year * 100 - 89 if month == 1 else target_year * 100 + month - 1
                now_value = cpi.get(country, {}).get(yyyymm)
                prev_value = cpi.get(country, {}).get(prev)
                if now_value is None or prev_value is None:
                    continue
                monthly_rates.append((now_value / prev_value) ** 12 - 1)
                months += 1
            sorted_rates = sorted(monthly_rates)
            inflation = ((sorted_rates[5] + sorted_rates[6]) / 2
                         if len(sorted_rates) == 12 else None)
            annual = annual_inflation.get((country, target_year))
            inflation_alt = inflation if inflation is not None else annual
            inflation_source = ("monthly" if inflation is not None else
                                ("annual_fallback" if annual is not None else ""))
            history_rates = []
            for sample_year in range(1992, 2002):
                for sample_month in range(1, 13):
                    sample_yyyymm = sample_year * 100 + sample_month
                    sample_prev = sample_year * 100 - 89 if sample_month == 1 else sample_yyyymm - 1
                    now_value = cpi.get(country, {}).get(sample_yyyymm)
                    prev_value = cpi.get(country, {}).get(sample_prev)
                    if now_value is not None and prev_value is not None:
                        history_rates.append((now_value / prev_value) ** 12 - 1)
            if len(history_rates) == 120:
                hist_sorted = sorted(history_rates)
                inflation_hist = (hist_sorted[59] + hist_sorted[60]) / 2
            else:
                inflation_hist = None
            rows.append({"iso3": country, "year": fiscal_year, "infl": inflation,
                         "infl_ann": annual, "infl_alt": inflation_alt,
                         "infl_source": inflation_source,
                         "infl_hist": inflation_hist, "cpi_months": months,
                         "gdp_sd": gdp_sd, "gdp_n": sum((country, y) in gdp for y in range(1992, 2002)),
                         "fx_cv": fx_cv, "fx_n": len(fx_values)})
        diagnostics.append((country, sum((country, y) in gdp for y in range(1992, 2002)),
                            len(fx_values), sum(m in cpi.get(country, {}) for m in range(199301, 200301)),
                            sum(r["iso3"] == country and r["infl"] is not None for r in rows),
                            int(gdp_sd is not None and fx_cv is not None)))
    output = Path(sys.argv[1])
    output.parent.mkdir(parents=True, exist_ok=True)
    with output.open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=["iso3", "year", "infl", "infl_ann", "infl_alt", "infl_source", "infl_hist", "cpi_months", "gdp_sd", "gdp_n", "fx_cv", "fx_n"])
        writer.writeheader()
        writer.writerows(rows)
    country_index_path = output.parent / "country_index.csv"
    write_country_index(country_index_path)
    print(f"macro_output={output} rows={len(rows)} wdi_gdp={len(gdp)} wdi_fx={len(fx)} monthly_cpi_countries={len(cpi)} annual_cpi_countries={len({c for c, _ in annual_inflation})}")
    print(f"country_index_output={country_index_path} rows={len(TABLE1_INDEX)} source=assigned_article_table1")
    print("country,gdp_n,fx_n,cpi_months_1993_2002,complete_infl_windows,gdp_fx_supported")
    for item in diagnostics:
        print(",".join(map(str, item)))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
