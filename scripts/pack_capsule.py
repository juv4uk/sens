"""Запакувати драбину доменів у капсулу.

ВИЗНАЧЕННЯ БЕРУТЬСЯ З НАЗВ. У Ліспі ім'я `c[ad]+r` ВЖЕ Є визначенням:
`cadr` = car(cdr(x)), бо літери читаються справа наліво. Тому 990 координат
драбини отримують визначення без жодного рукописного рядка — сама назва
каже, що робити.

Це і є та історична дешевизна: формат не треба вигадувати, він уже в мові.
"""
import re, struct, pathlib, sys

LANGS = {"ук": 1, "укр": 2, "san": 3, "en": 4, "LISP": 5, "sym": 6}

# Примітиви: координата -> опкод машини.
PRIMITIVES = {
    (3, 0b100): 1,   # CAR
    (3, 0b011): 2,   # CDR
    (3, 0b111): 3,   # CONS
    (5, 0b01010): 4, # PLUS
    (5, 0b01011): 5, # DIFFERENCE
    (5, 0b10110): 6, # TIMES
    (5, 0b11010): 7, # LESSP
}

OPCODE_OF = {"A": 1, "D": 2}  # A -> car, D -> cdr


def definition_for(width, bits, lisp_name):
    """Що робить ця координата."""
    key = (width, bits)
    if key in PRIMITIVES:
        return struct.pack("<BB", 1, PRIMITIVES[key])
    if lisp_name and re.fullmatch(r"C[AD]{2,}R", lisp_name):
        # Літери читаються СПРАВА НАЛІВО: cadr = car(cdr(x)).
        letters = lisp_name[1:-1]
        ops = [OPCODE_OF[ch] for ch in reversed(letters)]
        out = struct.pack("<BB", 2, len(ops))
        for opcode in ops:
            # Композиція зберігає КООРДИНАТИ, а не опкоди: car = D3:100.
            if opcode == 1:
                out += struct.pack("<BH", 3, 0b100)
            else:
                out += struct.pack("<BH", 3, 0b011)
        return out
    return struct.pack("<B", 0)


def main():
    out = bytearray(b"SNSC" + struct.pack("<BB", 2, 0))
    entries = 0
    with_def = 0
    for d in range(1, 12):
        text = pathlib.Path(f"lib/domains/d{d}.lisp").read_text(encoding="utf-8")
        for line in text.split("\n"):
            m = re.match(r"^  \(([01]+)\s", line)
            if not m:
                continue
            bits_text = m.group(1)
            value = int(bits_text, 2)
            cells = []
            for lang, code in LANGS.items():
                cell = re.search(r"\(" + lang + r" ([^)]*)\)", line)
                word = (cell.group(1).strip() if cell else "")
                if word:
                    cells.append((code, word.encode("utf-8")))
            if not cells:
                continue
            lisp = re.search(r"\(LISP ([^)]*)\)", line)
            lisp_name = lisp.group(1).strip().upper() if lisp else ""
            definition = definition_for(len(bits_text), value, lisp_name)
            if definition[0] != 0:
                with_def += 1
            out += struct.pack("<BHB", len(bits_text), value, len(cells))
            for code, word in cells:
                out += struct.pack("<BB", code, len(word))
                out += word
            out += definition
            entries += 1
    pathlib.Path("lib/domains/capsule.bin").write_bytes(bytes(out))
    print(f"координат: {entries} | з визначенням: {with_def}")
    print(f"капсула: {len(out)} байт ({len(out)/1024:.1f} КіБ)")


main()
