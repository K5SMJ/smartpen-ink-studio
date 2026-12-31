#!/usr/bin/env python3
"""Writes the synthetic V1 page fixture and its expected decoding. Contains no real handwriting."""
import json
import struct
from pathlib import Path

folder = Path(__file__).resolve().parent.parent / "Tests" / "Fixtures"
folder.mkdir(parents=True, exist_ok=True)
start = 1_700_000_000_000
identity = {"section": 3, "owner": 27, "note": 601, "page": 1}
strokes = [
    # start, end, ARGB colour, points of (delta, x, y, fractionX, fractionY, pressure)
    (start, start + 30, 0xFF000000, [(10, 12, 20, 0, 50, 40), (10, 14, 22, 25, 0, 200), (10, 18, 23, 0, 0, 90)]),
    (start + 1000, start + 1000, 0xFF0000FF, [(0, 30, 40, 99, 1, 255)]),
]

body = b""
decoded = []
for begin, end, color, points in strokes:
    data = b"".join(struct.pack("<BHHBBB", *point) for point in points)
    body += b"LN" + struct.pack("<QQIBIB", begin, end, len(points), 0, color, sum(data) % 256) + data
    elapsed, items = begin, []
    for index, (delta, x, y, fx, fy, pressure) in enumerate(points):
        elapsed += delta
        items.append({"x": x, "y": y, "fractionX": fx, "fractionY": fy, "pressure": pressure,
                      "deltaMilliseconds": delta,
                      "timestampMilliseconds": end if len(points) > 1 and index == len(points) - 1 else elapsed,
                      "cumulativeTimestampMilliseconds": elapsed})
    decoded.append({"startMilliseconds": begin, "endMilliseconds": end, "color": color, "points": items})

trailer = bytearray(64)
trailer[0:4] = b"1.01"
struct.pack_into("<III", trailer, 6, identity["section"] << 24 | identity["owner"], identity["note"], identity["page"])
struct.pack_into("<II", trailer, 22, len(strokes), len(body))

(folder / "synthetic-page.pen").write_bytes(body + trailer)
(folder / "synthetic-page.json").write_text(
    json.dumps({"identity": identity, "strokes": decoded}, indent=1) + "\n", encoding="utf-8")
