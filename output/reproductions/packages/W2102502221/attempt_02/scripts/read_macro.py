"""Stream approved WDI/WGI/country inputs into an aggregate SAS-ready macro table."""
from __future__ import annotations
import csv
import hashlib
import io
import os
import re
import subprocess
import sys
import zipfile
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
COUNTRIES = {
    "AUS": ("Australia", 1), "BEL": ("Belgium", 1), "DNK": ("Denmark", 1),
    "FIN": ("Finland", 1), "FRA": ("France", 1), "DEU": ("Germany", 1),
    "GRC": ("Greece", 1), "HKG": ("Hong Kong", 1), "ITA": ("Italy", 1),
    "NLD": ("Netherlands", 1), "NOR": ("Norway", 1), "ZAF": ("South Africa", 1),
    "ESP": ("Spain", 1), "SWE": ("Sweden", 1), "CHE": ("Switzerland", 1),
    "GBR": ("United Kingdom", 1), "BRA": ("Brazil", 0), "CAN": ("Canada", 0),
    "CHN": ("China", 0), "IND": ("India", 0), "IDN": ("Indonesia", 0),
    "JPN": ("Japan", 0), "MYS": ("Malaysia", 0), "MEX": ("Mexico", 0),
    "NZL": ("New Zealand", 0), "TWN": ("Taiwan", 0), "THA": ("Thailand", 0),
}
SERIES = {"CM.MKT.LCAP.GD.ZS", "CM.MKT.LCAP.CD", "NY.GDP.MKTP.CD", "RL.EST"}
NS = {"m": "http://schemas.openxmlformats.org/spreadsheetml/2006/main"}

def colnum(ref: str) -> int:
    n = 0
    for c in re.match(r"[A-Z]+", ref).group(0):
        n = n * 26 + ord(c) - 64
    return n - 1

def shared_strings(book: zipfile.ZipFile) -> list[str]:
    out = []
    with book.open("xl/sharedStrings.xml") as f:
        for _, el in ET.iterparse(f, events=("end",)):
            if el.tag.endswith("}si"):
                out.append("".join(t.text or "" for t in el.iter() if t.tag.endswith("}t")))
                el.clear()
    return out

def wdi(path: str) -> dict[tuple[str, str, int], float]:
    wanted = {}
    with zipfile.ZipFile(path) as outer:
        if outer.namelist() != ["WDIEXCEL.xlsx"]:
            raise ValueError("approved WDI archive wrapper members changed")
        inner = outer.read("WDIEXCEL.xlsx")
    with zipfile.ZipFile(io.BytesIO(inner)) as z:
        strings = shared_strings(z)
        members = [n for n in z.namelist() if n.startswith("xl/worksheets/sheet") and n.endswith(".xml")]
        if not members:
            raise ValueError("approved WDI archive has no worksheet XML")
        rows = 0
        for member in members:
            with z.open(member) as f:
                for _, row in ET.iterparse(f, events=("end",)):
                    if not row.tag.endswith("}row"):
                        continue
                    rows += 1
                    cells = {}
                    next_col = 0
                    for cell in list(row):
                        if not cell.tag.endswith("}c"):
                            continue
                        ref = cell.attrib.get("r")
                        col = colnum(ref) if ref else next_col
                        next_col = col + 1
                        val = cell.find("m:v", NS)
                        if val is None:
                            continue
                        raw = val.text or ""
                        if cell.attrib.get("t") == "s":
                            raw = strings[int(raw)]
                        cells[col] = raw
                    if cells.get(3) not in SERIES or cells.get(1) not in COUNTRIES:
                        row.clear()
                        continue
                    iso, series = cells[1], cells[3]
                    for j in range(4, max(cells, default=3) + 1):
                        year = 1960 + j - 4
                        if year not in (2002, 2003, 2004, 2005, 2006, 2007) or j not in cells:
                            continue
                        try:
                            wanted[(iso, series, year)] = float(cells[j])
                        except (TypeError, ValueError):
                            pass
                    row.clear()
    if not wanted:
        raise ValueError("WDI selected series/country rows were not found")
    print(f"WDI exact-input check: parsed {rows} rows; selected {len(wanted)} country-series-years; years 2002-2007", file=sys.stderr)
    return wanted

def wgi(path: str) -> dict[str, float]:
    # SAS can supply an LD_LIBRARY_PATH that is incompatible with the host
    # Poppler executable. Keep the inherited PATH and input binding, but let
    # pdftotext load its normal host libraries.
    child_env = {k: v for k, v in os.environ.items()
                 if k not in ("LD_LIBRARY_PATH", "LD_PRELOAD")}
    raw = subprocess.run(["pdftotext", "-layout", "-f", "89", "-l", "91", path, "-"],
                         check=True, capture_output=True, text=True, env=child_env).stdout
    out = {}
    for line in raw.splitlines():
        m = re.match(r"^\s*([A-Z][A-Z ,.'-]+?)\s+([A-Z]{3})\s+(.*)$", line)
        if not m:
            continue
        iso, tail = m.group(2), m.group(3).split()
        if iso not in COUNTRIES or len(tail) < 6:
            continue
        # Table C5 starts with 2006 estimate, s.e., N, then 2005 estimate.
        try:
            out[iso] = float(tail[3])
        except (ValueError, IndexError):
            pass
    if len(out) < 27:
        # Some names contain line breaks in pdftotext; collect all the country-code rows
        # against the fixed sample codes and their tabular 2005 estimate position.
        for line in raw.splitlines():
            parts = line.split()
            for i, tok in enumerate(parts):
                if tok in COUNTRIES and i + 4 < len(parts):
                    try:
                        out[tok] = float(parts[i + 4])
                    except ValueError:
                        pass
    if len(out) < 27:
        raise ValueError(f"WGI original Table C5 exact-input parse found {len(out)} of 27 target codes")
    return out

def main() -> None:
    paths = {n: os.environ.get(f"ACCTREPL_INPUT_{n}") for n in (12, 13, 14, 15, 16)}
    if any(not p for p in paths.values()):
        raise ValueError("runner must bind ACCTREPL_INPUT_12 through ACCTREPL_INPUT_16")
    controls = {}
    with open(paths[12], newline="", encoding="utf-8-sig") as f:
        for r in csv.DictReader(f):
            controls[r["country"]] = r
    wdi_rows = wdi(paths[13])
    wgi_rows = wgi(paths[14])
    with open(ROOT / "data" / "twse_chart_extract.csv", newline="", encoding="utf-8") as f:
        twse = {int(r["year"]): 100 * float(r["market_cap_ntd_billion"]) / float(r["gdp_ntd_billion"])
                for r in csv.DictReader(f)}
    for ordinal in (15, 16):
        raw = Path(paths[ordinal]).read_bytes()
        if not raw.startswith((b"GIF87a", b"GIF89a")):
            raise ValueError(f"approved TWSE chart input {ordinal} is not a GIF")
        print(f"TWSE chart input {ordinal}: checked {len(raw)} bytes, SHA-256 {hashlib.sha256(raw).hexdigest()}", file=sys.stderr)
    control_names = {name for _, (name, treat) in COUNTRIES.items() if treat == 0 and name not in ("China", "Indonesia")}
    avg_controls = [float(controls[name]["cifar95"]) for name in control_names]
    mean_cifar = sum(avg_controls) / len(avg_controls)
    mean_insider_survey = sum(float(controls[name]["it_enf"]) for name in control_names) / len(control_names)
    wdi_avail = {iso for iso, ser, yr in wdi_rows if ser == "CM.MKT.LCAP.GD.ZS" and yr == 2003}
    print(f"WGI original Table C5: selected 2005 Rule-of-Law estimates for {len(wgi_rows)} target countries", file=sys.stderr)
    print(f"WDI 2003 cap/GDP direct and ratio check available for {len(wdi_avail)} target countries; Taiwan chart-derived", file=sys.stderr)
    writer = csv.writer(sys.stdout, lineterminator="\n")
    writer.writerow(["iso3", "fyear", "ifrs", "cifar95", "insider", "insider_public", "insider_survey", "first_prosecution", "wgi_rl2005", "capgdp2003", "capgdp2005", "capgdpmean0207", "capgdpmean_old", "capgdp2002", "capgdp2004", "capgdp2006", "capgdp2006_old", "capgdp2007", "cifar_imputed", "insider_imputed"])
    names_to_iso = {name: iso for iso, (name, _) in COUNTRIES.items()}
    treatment = {iso: t for iso, (_, t) in COUNTRIES.items()}
    first_by_country = {}
    for name in control_names:
        v = controls[name]["it_first_prosecution"]
        first_by_country[name] = int(v) if v.isdigit() else None
    insider_means = {}
    insider_public_means = {}
    for year in range(2002, 2008):
        insider_means[year] = sum(int(first_by_country[name] is not None and year > first_by_country[name]) for name in control_names) / len(control_names)
        def public_status(name: str) -> int:
            if name == "Mexico":
                return 1
            if name == "New Zealand":
                return int(year >= 2005)
            first_year = first_by_country[name]
            return int(first_year is not None and year > first_year)
        insider_public_means[year] = sum(public_status(name) for name in control_names) / len(control_names)
    for iso, (name, _) in COUNTRIES.items():
        source = controls.get(name)
        cifar = mean_cifar if source is None else float(source["cifar95"])
        first = source["it_first_prosecution"] if source else ""
        ratios = {}
        for y in range(2002, 2008):
            if iso == "TWN":
                ratios[y] = twse.get(y)
            else:
                ratios[y] = wdi_rows.get((iso, "CM.MKT.LCAP.GD.ZS", y))
                cap = wdi_rows.get((iso, "CM.MKT.LCAP.CD", y))
                gdp = wdi_rows.get((iso, "NY.GDP.MKTP.CD", y))
                pct = 100 * cap / gdp if cap is not None and gdp else None
                if ratios[y] is not None and pct is not None and abs(ratios[y] - pct) > 1e-5:
                    raise ValueError(f"WDI cap/GDP ratio discrepancy for {iso} {y}")
        vals = [ratios.get(2003), ratios.get(2005)]
        observed = [ratios[y] for y in range(2002, 2008) if ratios.get(y) is not None]
        mean = sum(observed) / len(observed) if observed else None
        oldratios = dict(ratios)
        if iso == "TWN":
            oldratios[2006] = 100 * 19377 / 11571
        oldobs = [oldratios[y] for y in range(2002, 2008) if oldratios.get(y) is not None]
        oldmean = sum(oldobs) / len(oldobs) if oldobs else None
        if source and source["it_first_prosecution"].isdigit():
            year_first = int(source["it_first_prosecution"])
            insider_primary = {y: int(y > year_first) for y in range(2002, 2008)}
        elif source:
            insider_primary = {y: 0 for y in range(2002, 2008)}
        else:
            insider_primary = {y: insider_means[y] for y in range(2002, 2008)}
        for year in range(2002, 2008):
            public = insider_primary[year] if source is None else insider_primary[year]
            if iso in ("ZAF", "MEX"):
                public = 1
            elif iso == "NZL":
                public = int(year >= 2005)
            elif source is None:
                public = insider_public_means[year]
            survey = float(source["it_enf"]) if source else mean_insider_survey
            writer.writerow([iso, year, treatment[iso], cifar, insider_primary[year], public,
                             survey, first, wgi_rows[iso], *vals, mean, oldmean,
                             ratios.get(2002), ratios.get(2004), ratios.get(2006), oldratios.get(2006), ratios.get(2007),
                             int(source is None), int(source is None)])

if __name__ == "__main__":
    main()
