"""Regenerate the offline radar table from the FAA Aircraft Characteristics workbook."""

import math
import re
import sys
from pathlib import Path

from openpyxl import load_workbook


def generate(workbook):
    rows = workbook["ACD_Data"].values
    header = next(rows)
    engines = {
        "Turboprop": "prop",
        "Piston": "prop",
        "Turboshaft": "rotor",
        "Jet": "jet",
    }
    result = {}
    for row in rows:
        record = dict(zip(header, row, strict=True))
        code = record["ICAO_Code"]
        if not re.fullmatch(r"[A-Z][A-Z0-9]{1,3}", code) or code in result:
            raise ValueError(f"Invalid or duplicate aircraft type {code}")
        spans = [
            record["Wingspan_ft_without_winglets_sharklets"],
            record["Wingspan_ft_with_winglets_sharklets"],
        ]
        span = max(n for n in spans if n is not None)
        weight = record["MTOW_lb"]
        if span <= 0 or weight <= 0:
            raise ValueError(f"Invalid wingspan or weight for {code}")
        engine = engines[record["Physical_Class_Engine"]]
        result[code] = (math.floor(span + 0.5), round(weight), engine)
    if not result:
        raise ValueError("Empty aircraft table")
    return "".join(
        f"  {code}: [{span}, {weight}, '{engine}'],\n"
        for code, (span, weight, engine) in sorted(result.items())
    )


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("Usage: dashboard_airframes.py path/to/aircraft.xlsx")
    target = (
        Path(__file__).resolve().parents[1]
        / "web/station-dashboard/src/lib/airframes.ts"
    )
    content = target.read_text()
    start = content.index("> = {\n") + len("> = {\n")
    end = content.index("};", start)
    with open(sys.argv[1], "rb") as source:
        table = generate(load_workbook(source, read_only=True, data_only=True))
    target.write_text(content[:start] + table + content[end:])
