"""Optionally import paper sizes and backgrounds from your own copy of the Neo Notes Android package.

Usage: python3 scripts/import-paper.py path/to/NeoNotes.xapk [destination]

The app works without this, using plain pages. The imported artwork belongs to its owner:
keep it on your Mac and do not commit or redistribute it.
"""
import io
import json
from pathlib import Path
import sys
from zipfile import ZipFile
from xml.etree import ElementTree

if len(sys.argv) not in [2, 3] or not Path(sys.argv[1]).is_file():
    sys.exit(__doc__)
notes_archive = Path(sys.argv[1])
paper_destination = (Path(sys.argv[2]) if len(sys.argv) == 3
                     else Path.home() / "Library/Application Support/SmartPen Ink Studio/NotebookPaper")
paper_destination.mkdir(parents=True, exist_ok=True)

with ZipFile(notes_archive) as archive:
    expansion = archive.read("Android/obb/kr.neolab.neonote/main.184.kr.neolab.neonote.obb")
with ZipFile(io.BytesIO(expansion)) as archive:
    definitions = {}
    scale = 600 / 72 / 56
    for note in [601, 617]:
        key = f"3-27-{note}"
        name = f"3_27_{note}/note_{note:04d}.nproj"
        source = archive.read(name)
        tree = ElementTree.fromstring(source)
        book = tree.find("book")
        if (book.findtext("section"), book.findtext("owner"), book.findtext("code")) != ("3", "27", str(note)):
            raise ValueError("Paper definition notebook identity mismatch")
        background_count = int(book.findtext("extra_info").split("=")[1])
        if background_count not in [1, 2]:
            raise ValueError("Unsupported notebook background mapping")
        for index in range(1, background_count + 1):
            background = archive.read(f"3_27_{note}/3_27_{note}_{index}.jpg")
            (paper_destination / f"{key}-{index}.jpg").write_bytes(background)
        common = None
        for symbol in tree.findall("symbols/symbol"):
            command = symbol.find("command")
            if command is not None and command.get("param") == "crop_area_common":
                common = symbol
                break
        pages = []
        for item in tree.findall("pages/page_item"):
            number = int(item.get("number")) + 1
            if float(tree.get("version")) >= 2.31:
                left, right, top, bottom = map(float, item.get("crop_margin").split(","))
                width = float(item.get("x2")) - float(item.get("x1")) - left - right
                height = float(item.get("y2")) - float(item.get("y1")) - top - bottom
            else:
                crop = next((symbol for symbol in tree.findall("symbols/symbol")
                             if symbol.get("page") == item.get("number") and symbol.find("command") is not None
                             and symbol.find("command").get("param") == "crop_area"), common)
                if crop is None:
                    raise ValueError(f"Missing verified crop area for {key} page {number}")
                left, top, width, height = [float(crop.get(field)) for field in ["x", "y", "width", "height"]]
            if width <= 0 or height <= 0:
                raise ValueError("Invalid paper dimensions")
            background = 1 if background_count == 1 or number % 2 == 1 else 2
            pages.append({"page": number, "geometry": {
                "widthPoints": width, "heightPoints": height,
                "originDotX": left * scale, "originDotY": top * scale,
            }, "backgroundFileName": f"{key}-{background}.jpg"})
        if len(pages) != int(tree.find("pages").get("count")):
            raise ValueError("Incomplete notebook page metadata")
        definitions[key] = pages
    (paper_destination / "catalog.json").write_text(json.dumps(definitions, sort_keys=True), encoding="utf-8")

print(f"Imported paper into {paper_destination}. Restart SmartPen Ink Studio to use it.")
