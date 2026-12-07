#!/usr/bin/env python3
"""SENS Ornament Rosette 0.2 — eight-sector mirrored binary research profile.

Original SENS profile inspired by the general sector-mirroring idea described
for TAINA. It is not a TAINA implementation or compatibility layer.
"""
from __future__ import annotations
import argparse, hashlib, json, math, sys
import xml.etree.ElementTree as ET
from pathlib import Path

SVG = "http://www.w3.org/2000/svg"
ET.register_namespace("", SVG)
BLACK, WHITE = "#000000", "#ffffff"
PROFILE, FORMAT = "sens-rosette-mirror-0.2", "sens-ornament-rosette-0.2"
CENTER, INNER_RADIUS, RADIAL_STEP, CELL_RADIUS = 500.0, 54.0, 24.0, 7.2

def q(name):
    return f"{{{SVG}}}{name}"

def add(parent, name, attrs=None, text=None):
    node = ET.SubElement(parent, q(name), attrs or {})
    if text is not None:
        node.text = text
    return node

def bit_positions(count):
    """Sequential MSB-first bits in concentric rows inside a 45° wedge."""
    index = ring = 0
    while index < count:
        slots = ring + 1
        radius = INNER_RADIUS + ring * RADIAL_STEP
        for slot in range(slots):
            if index >= count:
                break
            angle = math.radians(22.5 * (2 * slot + 1) / slots)
            yield index, radius, angle
            index += 1
        ring += 1

def point(radius, angle, sector):
    local = math.pi / 4 - angle if sector % 2 else angle
    theta = sector * math.pi / 4 + local
    return CENTER + radius * math.cos(theta), CENTER + radius * math.sin(theta)

def encode(payload: bytes, output: Path):
    bits = "".join(f"{byte:08b}" for byte in payload)
    count = len(bits)
    max_ring = max(0, math.ceil((math.sqrt(1 + 8 * max(count, 1)) - 1) / 2) - 1)
    extent = INNER_RADIUS + max_ring * RADIAL_STEP + 48
    size = max(1000, int((CENTER + extent) * 2))
    scale = size / 1000.0
    root = ET.Element(q("svg"), {"version":"1.1", "viewBox":f"0 0 {size} {size}", "role":"img"})
    add(root, "title", text="SENS Ornament Rosette 0.2")
    add(root, "desc", text="Восьмисекторний дзеркальний орнамент. Білий=0, чорний=1.")
    add(root, "rect", {"width":str(size), "height":str(size), "fill":"#f4eadb"})
    metadata = {
        "format":FORMAT, "profile":PROFILE, "encoding":"bytes-to-bits-msb-first",
        "mirror_sectors":8, "sector_angle_degrees":45, "bit_length":count,
        "byte_length":len(payload), "bit_order":"msb-first", "canonical_sector":0,
        "sha256":hashlib.sha256(payload).hexdigest(),
        "palette":{"0":WHITE, "1":BLACK}
    }
    add(root, "metadata", text=json.dumps(metadata, sort_keys=True, separators=(",",":")))
    frame = add(root, "g", {"id":"ornament-frame", "transform":f"scale({scale})"})
    add(frame, "circle", {"cx":str(CENTER),"cy":str(CENTER),"r":"38","fill":"#a3262a","stroke":"#201b18","stroke-width":"4"})
    add(frame, "circle", {"cx":str(CENTER),"cy":str(CENTER),"r":"23","fill":"#f4eadb","stroke":"#201b18","stroke-width":"3"})
    for sector in range(8):
        angle = sector * math.pi / 4
        add(frame, "line", {"x1":f"{CENTER+42*math.cos(angle):.3f}","y1":f"{CENTER+42*math.sin(angle):.3f}",
             "x2":f"{CENTER+(extent-14)*math.cos(angle):.3f}","y2":f"{CENTER+(extent-14)*math.sin(angle):.3f}",
             "stroke":"#8d2929","stroke-width":"2.4","stroke-linecap":"round"})
    for sector in range(8):
        x,y = point(47,0,sector)
        add(frame, "path", {"d":f"M {x:.3f} {y:.3f} l 9 -9 l 9 9 l -9 9 Z","fill":"#a3262a","stroke":"#201b18","stroke-width":"1.5"})
    data = add(root, "g", {"id":"payload", "transform":f"scale({scale})"})
    for index, radius, angle in bit_positions(count):
        bit = bits[index]
        for sector in range(8):
            x,y = point(radius,angle,sector)
            add(data, "circle", {"class":"payload-bit","data-sector":str(sector),"data-index":str(index),
                 "cx":f"{x:.3f}","cy":f"{y:.3f}","r":str(CELL_RADIUS),
                 "fill":WHITE if bit=="0" else BLACK,"stroke":"#a3262a","stroke-width":"1.5"})
    add(root, "text", {"x":str(size/2),"y":str(size-24),"text-anchor":"middle",
        "font-family":"sans-serif","font-size":"17","letter-spacing":"4","fill":"#352a25"},
        "S E N S   ·   R O S E T T E")
    ET.indent(root, space="  ")
    output.write_bytes(ET.tostring(root, encoding="utf-8", xml_declaration=True))

def decode(source: Path) -> bytes:
    root = ET.parse(source).getroot()
    node = root.find(q("metadata"))
    if node is None or not node.text:
        raise ValueError("відсутні metadata")
    meta = json.loads(node.text)
    if meta.get("format") != FORMAT or meta.get("profile") != PROFILE:
        raise ValueError("невідомий формат або профіль")
    if meta.get("mirror_sectors") != 8 or meta.get("canonical_sector") != 0:
        raise ValueError("непідтримувана геометрія секторів")
    nbytes, nbits = meta.get("byte_length"), meta.get("bit_length")
    if not isinstance(nbytes,int) or isinstance(nbytes,bool) or nbytes < 0 or nbits != nbytes*8:
        raise ValueError("некоректна довжина payload")
    found, counts = {}, {i:0 for i in range(8)}
    for cell in root.iter(q("circle")):
        if cell.attrib.get("class") != "payload-bit":
            continue
        try:
            sector,index,color = int(cell.attrib["data-sector"]),int(cell.attrib["data-index"]),cell.attrib["fill"].lower()
        except (KeyError,ValueError):
            raise ValueError("некоректний payload marker") from None
        if sector not in range(8) or index not in range(nbits):
            raise ValueError("індекс або сектор поза межами")
        if color not in (BLACK,WHITE):
            raise ValueError("невідомий колір біта")
        key=(sector,index)
        if key in found:
            raise ValueError("дубльований payload marker")
        found[key]="0" if color==WHITE else "1"
        counts[sector]+=1
    expected={(0,i) for i in range(nbits)}
    if {(s,i) for s,i in found if s==0} != expected:
        raise ValueError("канонічний сектор має пропущені або зайві біти")
    if any(counts[s] != nbits for s in range(8)):
        raise ValueError("дзеркальний сектор неповний")
    bits="".join(found[(0,i)] for i in range(nbits))
    payload=bytes(int(bits[i:i+8],2) for i in range(0,nbits,8))
    if hashlib.sha256(payload).hexdigest() != meta.get("sha256"):
        raise ValueError("SHA-256 не збігається")
    for sector in range(1,8):
        if "".join(found[(sector,i)] for i in range(nbits)) != bits:
            raise ValueError("дзеркальні сектори не узгоджені")
    return payload

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    sub=parser.add_subparsers(dest="command",required=True)
    enc=sub.add_parser("encode"); enc.add_argument("input",type=Path); enc.add_argument("output",type=Path)
    dec=sub.add_parser("decode"); dec.add_argument("input",type=Path); dec.add_argument("output",type=Path)
    args=parser.parse_args()
    try:
        if args.command=="encode":
            encode(args.input.read_bytes(),args.output); print(f"OK: {args.output}")
        else:
            args.output.write_bytes(decode(args.input)); print(f"OK: {args.output}")
    except (OSError,ValueError,ET.ParseError,json.JSONDecodeError) as exc:
        print(f"sens-ornament-rosette: ERROR: {exc}",file=sys.stderr); return 2
    return 0

if __name__=="__main__":
    raise SystemExit(main())
