#!/usr/bin/env python3
"""SENS Ornament 0.1 — ternary color transport and exact-width semantic view.

Color alphabet: black=0, red=1, white=2. Not the Kashkarov TAINA algorithm.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

SVG = "http://www.w3.org/2000/svg"
ET.register_namespace("", SVG)
COLORS = {"0": "#000000", "1": "#ff0000", "2": "#ffffff"}
COLOR_TO_TRIT = {value: key for key, value in COLORS.items()}


def tag(name: str) -> str:
    return f"{{{SVG}}}{name}"


def add(parent, name: str, attrs=None, text=None):
    node = ET.SubElement(parent, tag(name), attrs or {})
    if text is not None:
        node.text = text
    return node


def add_tile(parent, x: int, y: int, symbols: str, title: str, cell_cols: int = 6):
    """Draw a Ukrainian-geometric tile; only elements with class=bit carry data."""
    rows = (len(symbols) + cell_cols - 1) // cell_cols
    cell = 16
    pad = 14
    tile_w = cell_cols * cell + 2 * pad
    tile_h = rows * cell + 2 * pad
    group = add(parent, "g", {"transform": f"translate({x},{y})", "class": "tile"})
    add(group, "title", text=title)
    add(group, "rect", {"x": "2", "y": "2", "width": str(tile_w-4),
                        "height": str(tile_h-4), "rx": "5",
                        "fill": "#fff8ed", "stroke": "#252525", "stroke-width": "2"})
    # Corner lozenges are decoration, never decoded as bits.
    for dx, dy in ((7, 7), (tile_w-7, 7), (7, tile_h-7), (tile_w-7, tile_h-7)):
        add(group, "path", {"d": f"M {dx} {dy-3} l 3 3 l -3 3 l -3 -3 Z",
                            "fill": "#a3262a"})
    for i, symbol in enumerate(symbols):
        row, col = divmod(i, cell_cols)
        cx = pad + col * cell + cell / 2
        cy = pad + row * cell + cell / 2
        if symbol not in COLORS:
            raise ValueError(f"недопустимий трійковий символ: {symbol}")
        add(group, "circle", {"class": "symbol", "data-order": str(i),
                              "cx": str(cx), "cy": str(cy), "r": "5.5",
                              "fill": COLORS[symbol], "stroke": "#666666",
                              "stroke-width": "0.8"})
    return tile_w, tile_h


def make_root(title: str):
    root = ET.Element(tag("svg"), {"version": "1.1"})
    root.set("viewBox", "0 0 100 100")
    add(root, "title", text=title)
    add(root, "rect", {"width": "100%", "height": "100%", "fill": "#f4eadb"})
    return root


def write_svg(root, path: Path):
    ET.indent(root, space="  ")
    path.write_bytes(ET.tostring(root, encoding="utf-8", xml_declaration=True))


def byte_to_trits(value: int) -> str:
    digits = ["0"] * 6
    for i in range(5, -1, -1):
        value, rem = divmod(value, 3)
        digits[i] = str(rem)
    if value:
        raise ValueError("байт не вміщується у шість трійкових розрядів")
    return "".join(digits)


def trits_to_byte(trits: str) -> int:
    value = 0
    for trit in trits:
        value = value * 3 + int(trit)
    if value > 255:
        raise ValueError("неканонічний байтовий код: значення понад 255")
    return value


def encode(payload: bytes, output: Path):
    digest = hashlib.sha256(payload).hexdigest()
    root = make_root("SENS Ornament — transport")
    root.set("viewBox", f"0 0 420 {max(100, ((len(payload)+3)//4)*74+70)}")
    meta = add(root, "metadata")
    meta.text = json.dumps({"format": "sens-ornament-transport-0.1",
                            "profile": "ua-tricolor-01",
                            "alphabet": {"0": "black", "1": "red", "2": "white"},
                            "trits_per_byte": 6,
                            "byte_length": len(payload),
                            "sha256": digest}, separators=(",", ":"))
    add(root, "text", {"x": "20", "y": "30", "font-size": "17",
                       "font-family": "sans-serif", "font-weight": "bold",
                       "fill": "#252525"}, "SENS · ОРНАМЕНТ · ТРАНСПОРТ")
    for index, value in enumerate(payload):
        bits = byte_to_trits(value)
        col, row = index % 4, index // 4
        x, y = 20 + col * 100, 48 + row * 74
        g = add(root, "g", {"class": "byte", "data-index": str(index)})
        add_tile(g, x, y, bits, f"Байт {index}: {bits}", 6)
    write_svg(root, output)


def decode(source: Path) -> bytes:
    root = ET.parse(source).getroot()
    metadata = root.find(tag("metadata"))
    if metadata is None or not metadata.text:
        raise ValueError("відсутні transport metadata")
    meta = json.loads(metadata.text)
    if meta.get("format") != "sens-ornament-transport-0.1":
        raise ValueError("невідома версія transport ornament")
    if meta.get("profile") != "ua-tricolor-01":
        raise ValueError("невідомий transport profile")
    if meta.get("alphabet") != {"0": "black", "1": "red", "2": "white"} or meta.get("trits_per_byte") != 6:
        raise ValueError("невідома кольорова таблиця або кількість trit")
    expected_len = meta.get("byte_length")
    if not isinstance(expected_len, int) or isinstance(expected_len, bool) or expected_len < 0:
        raise ValueError("некоректна довжина payload")
    groups = root.findall(".//" + tag("g") + "[@class='byte']")
    by_index = {}
    for group in groups:
        try:
            index = int(group.attrib["data-index"])
        except (KeyError, ValueError):
            raise ValueError("некоректний byte index") from None
        if index < 0 or index in by_index:
            raise ValueError(f"дубльований байт {index}")
        bits = []
        for node in group.iter():
            if node.attrib.get("class") != "symbol":
                continue
            try:
                order = int(node.attrib["data-order"])
                color = node.attrib["fill"].lower()
            except (KeyError, ValueError):
                raise ValueError("некоректний bit order") from None
            if node.tag != tag("circle") or color not in COLOR_TO_TRIT:
                raise ValueError("невідома форма або колір комірки")
            bits.append((order, COLOR_TO_TRIT[color]))
        bits.sort()
        if [n for n, _ in bits] != list(range(6)):
            raise ValueError(f"байт {index}: очікується рівно 6 упорядкованих трійкових комірок")
        by_index[index] = "".join(bit for _, bit in bits)
    if sorted(by_index) != list(range(expected_len)):
        raise ValueError("пропущений або зайвий byte tile")
    payload = bytes(trits_to_byte(by_index[i]) for i in range(expected_len))
    actual = hashlib.sha256(payload).hexdigest()
    if actual != meta.get("sha256"):
        raise ValueError("SHA-256 не збігається: SVG пошкоджено або змінено")
    return payload


def semantic(manifest_path: Path, output: Path):
    data = json.loads(manifest_path.read_text(encoding="utf-8"))
    if data.get("format") != "sens-ornament-semantic-0.1":
        raise ValueError("очікується sens-ornament-semantic-0.1")
    objects = data.get("objects")
    if not isinstance(objects, list):
        raise ValueError("objects має бути списком")
    root = make_root("SENS Ornament — semantic view")
    root.set("viewBox", f"0 0 700 {max(100, len(objects)*100+70)}")
    add(root, "text", {"x": "20", "y": "30", "font-size": "17",
                       "font-family": "sans-serif", "font-weight": "bold",
                       "fill": "#252525"}, "SENS · СЕМАНТИЧНА ПРОЄКЦІЯ")
    for i, obj in enumerate(objects):
        if not isinstance(obj, dict):
            raise ValueError(f"objects[{i}]: очікується object")
        bits = obj.get("symbols", "")
        domain = obj.get("domain", "")
        law = obj.get("law", "")
        if not isinstance(bits, str) or not re.fullmatch(r"[012]+", bits):
            raise ValueError(f"objects[{i}].bits: потрібен непорожній бітовий рядок")
        match = re.fullmatch(r"T([1-9][0-9]*)", domain) if isinstance(domain, str) else None
        if not match or int(match.group(1)) != len(bits):
            raise ValueError(f"objects[{i}]: ширина symbols не відповідає {domain}")
        if not isinstance(law, str) or not law.strip():
            raise ValueError(f"objects[{i}].law: потрібне provenance-посилання")
        label = str(obj.get("label", ""))
        y = 48 + i * 100
        add(root, "text", {"x": "20", "y": str(y+12), "font-size": "13",
                           "font-family": "sans-serif", "fill": "#252525"},
            f"{domain} · {label} · law: {law}")
        add_tile(root, 20, y+18, bits, f"{domain} {bits} — {law}", 8)
    write_svg(root, output)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    p_enc = sub.add_parser("encode", help="байти → оборотний SVG орнамент")
    p_enc.add_argument("input", type=Path)
    p_enc.add_argument("output", type=Path)
    p_dec = sub.add_parser("decode", help="SVG орнамент → точні байти")
    p_dec.add_argument("input", type=Path)
    p_dec.add_argument("output", type=Path)
    p_sem = sub.add_parser("semantic", help="точні трійкові слова → семантичний SVG")
    p_sem.add_argument("manifest", type=Path)
    p_sem.add_argument("output", type=Path)
    args = parser.parse_args()
    try:
        if args.command == "encode":
            encode(args.input.read_bytes(), args.output)
        elif args.command == "decode":
            args.output.write_bytes(decode(args.input))
        else:
            semantic(args.manifest, args.output)
    except (OSError, ValueError, ET.ParseError, json.JSONDecodeError) as exc:
        print(f"sens-ornament: ERROR: {exc}", file=sys.stderr)
        return 2
    print(f"sens-ornament: OK: {args.output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
