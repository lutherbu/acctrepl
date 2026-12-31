"""Flatten the accepted monthly CPI and interest-rate source files for SAS."""

import csv
import os
import re
import zipfile
import xml.etree.ElementTree as ET
from pathlib import Path

import openpyxl


OUT = Path("data")
OUT.mkdir(exist_ok=True)

ISO2_TO_ISO3 = {
    "AR": "ARG", "BM": "BMU", "BR": "BRA", "CA": "CAN", "CL": "CHL",
    "CN": "CHN", "CO": "COL", "EG": "EGY", "IN": "IND", "ID": "IDN",
    "IL": "ISR", "JP": "JPN", "KR": "KOR", "MY": "MYS", "MX": "MEX",
    "MA": "MAR", "NZ": "NZL", "PK": "PAK", "PE": "PER", "RU": "RUS",
    "LK": "LKA", "TW": "TWN", "TH": "THA", "TR": "TUR", "US": "USA",
    "AU": "AUS", "AT": "AUT", "BE": "BEL", "CZ": "CZE", "DK": "DNK",
    "FI": "FIN", "FR": "FRA", "DE": "DEU", "GR": "GRC", "HK": "HKG",
    "HU": "HUN", "IE": "IRL", "IT": "ITA", "LU": "LUX", "NL": "NLD",
    "NO": "NOR", "PH": "PHL", "PL": "POL", "PT": "PRT", "SG": "SGP",
    "ZA": "ZAF", "ES": "ESP", "SE": "SWE", "CH": "CHE", "GB": "GBR",
    "VE": "VEN",
}


def number(value):
    if value is None:
        return None
    text = str(value).strip()
    if not text or text in {"..", ".", "NA", "N/A"}:
        return None
    try:
        return float(text.replace(",", ""))
    except ValueError:
        return None


def write_cpi():
    rows_written = 0
    with (OUT / "cpi_long.csv").open("w", newline="", encoding="utf-8") as target:
        writer = csv.writer(target)
        writer.writerow(["source", "iso3", "raw_code", "country_name", "ym", "index_value"])

        path = Path(os.environ["ACCTREPL_INPUT_12"])
        book = openpyxl.load_workbook(path, read_only=True, data_only=True)
        sheet = book["hcpi_m"]
        header = next(sheet.iter_rows(values_only=True))
        month_cols = [(i, int(v)) for i, v in enumerate(header)
                      if isinstance(v, int) and 190001 <= v <= 209912 and v % 100 in range(1, 13)]
        for row in sheet.iter_rows(min_row=2, values_only=True):
            code = str(row[0] or "").strip().upper()
            name = str(row[2] or "").strip()
            ind_type = str(row[3] or "").strip().lower()
            series = str(row[4] or "").strip().lower()
            if not code or ind_type != "index" or series != "headline consumer price index":
                continue
            for col, ym in month_cols:
                value = number(row[col])
                if value is not None and value > 0:
                    writer.writerow(["WBG", code, code, name, ym, value])
                    rows_written += 1
        book.close()

        zpath = Path(os.environ["ACCTREPL_INPUT_13"])
        with zipfile.ZipFile(zpath) as archive:
            member = "WS_LONG_CPI_csv_col.csv"
            with archive.open(member) as raw:
                text = raw.read().decode("utf-8-sig")
        reader = csv.DictReader(text.splitlines())
        for row in reader:
            if row.get("FREQ") != "M" or row.get("UNIT_MEASURE") != "628":
                continue
            raw_code = str(row.get("REF_AREA") or "").strip().upper()
            iso3 = ISO2_TO_ISO3.get(raw_code, raw_code if len(raw_code) == 3 else "")
            name = str(row.get("Reference area") or "").strip()
            if not iso3:
                continue
            for field, raw_value in row.items():
                if not re.fullmatch(r"\d{4}-\d{2}", field or ""):
                    continue
                value = number(raw_value)
                if value is not None and value > 0:
                    ym = int(field[:4] + field[5:7])
                    writer.writerow(["BIS", iso3, raw_code, name, ym, value])
                    rows_written += 1
    return rows_written


def write_rates():
    n_imf = 0
    n_eur = 0
    ns = {"m": "http://www.sdmx.org/resources/sdmxml/schemas/v2_1/message"}
    in_path = Path(os.environ["ACCTREPL_INPUT_14"])
    root = ET.parse(in_path).getroot()
    dataset = root.find("m:DataSet", ns)
    with (OUT / "imf_rates_long.csv").open("w", newline="", encoding="utf-8") as target:
        writer = csv.writer(target)
        writer.writerow(["country", "indicator", "frequency", "scale", "ym", "rate_value"])
        for series in dataset:
            if series.tag.rsplit("}", 1)[-1] != "Series":
                continue
            country = series.attrib.get("COUNTRY", "")
            indicator = series.attrib.get("INDICATOR", "")
            frequency = series.attrib.get("FREQUENCY", "")
            scale = series.attrib.get("SCALE", "")
            for obs in series:
                if obs.tag.rsplit("}", 1)[-1] != "Obs":
                    continue
                period = obs.attrib.get("TIME_PERIOD", "")
                match = re.fullmatch(r"(\d{4})-M(\d{2})", period)
                value = number(obs.attrib.get("OBS_VALUE"))
                if not match or value is None:
                    continue
                writer.writerow([country, indicator, frequency, scale,
                                 int(match.group(1) + match.group(2)), value])
                n_imf += 1

    eur_path = Path(os.environ["ACCTREPL_INPUT_15"])
    with eur_path.open("r", newline="", encoding="utf-8-sig") as source, \
            (OUT / "euribor_long.csv").open("w", newline="", encoding="utf-8") as target:
        reader = csv.DictReader(source)
        writer = csv.writer(target)
        writer.writerow(["ref_area", "currency", "instrument", "data_type", "ym", "rate_value", "unit"])
        for row in reader:
            period = str(row.get("TIME_PERIOD") or "")
            match = re.fullmatch(r"(\d{4})-(\d{2})", period)
            value = number(row.get("OBS_VALUE"))
            if not match or value is None:
                continue
            writer.writerow([row.get("REF_AREA", ""), row.get("CURRENCY", ""),
                             row.get("INSTRUMENT_FM", ""), row.get("DATA_TYPE_FM", ""),
                             int(match.group(1) + match.group(2)), value, row.get("UNIT", "")])
            n_eur += 1
    return n_imf, n_eur


if __name__ == "__main__":
    n_cpi = write_cpi()
    n_imf, n_eur = write_rates()
    print(f"parsed accepted CPI and rate inputs: {n_cpi} CPI, {n_imf} IMF, {n_eur} EURIBOR monthly rows")
