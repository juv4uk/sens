#!/usr/bin/env python3
"""Генератор пілотної самодостатньої таблиці D11 формату domain-table-2.

Призначення (підготовка контракту 13): перетворює канонічну таблицю
lib/domains/d11.lisp (біти + 6 проєкцій) у самодостатню форму v2, де закон
selector-suffix-extension є даними таблиці, а кожен рядок несе батьківську
координату D10 і біт суфікса. Тіла селекторних похідних механічно виводяться
з цього закону; нових примітивів не додається.

Семантичною владою генератор не є: координати й назви беруться дослівно з
канонічної таблиці, а вихід перевіряється читачем SENS (модуль
crates/sens/src/domain_table_v2.rs) і режимом --check цього скрипта.

Використання:
  python3 scripts/generate-domain-table-v2.py           # перегенерувати d11-v2.lisp
  python3 scripts/generate-domain-table-v2.py --check   # лише перевірити збіг
"""

import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCE = ROOT / "lib" / "domains" / "d11.lisp"
TARGET = ROOT / "lib" / "domains" / "d11-v2.lisp"
SURFACES = ["ук", "укр", "san", "en", "LISP", "sym"]
WIDTH = 11


class Atom:
    def __init__(self, text, quoted=False):
        self.text = text
        self.quoted = quoted

    def raw(self):
        return '"' + self.text + '"' if self.quoted else self.text


def tokenize(text):
    tokens = []
    i, n = 0, len(text)
    while i < n:
        ch = text[i]
        if ch.isspace():
            i += 1
        elif ch == ";":
            while i < n and text[i] != "\n":
                i += 1
        elif ch in "()":
            tokens.append(ch)
            i += 1
        elif ch == '"':
            j = i + 1
            buf = []
            while j < n and text[j] != '"':
                if text[j] == "\\" and j + 1 < n:
                    buf.append(text[j])
                    buf.append(text[j + 1])
                    j += 2
                else:
                    buf.append(text[j])
                    j += 1
            if j >= n:
                raise ValueError("незакритий рядок у вхідній таблиці")
            tokens.append(Atom("".join(buf), quoted=True))
            i = j + 1
        else:
            j = i
            while j < n and not text[j].isspace() and text[j] not in '();"':
                j += 1
            tokens.append(Atom(text[i:j]))
            i = j
    return tokens


def parse(tokens):
    pos = 0

    def expr():
        nonlocal pos
        tok = tokens[pos]
        pos += 1
        if tok == "(":
            items = []
            while tokens[pos] != ")":
                items.append(expr())
            pos += 1
            return items
        if tok == ")":
            raise ValueError("зайва закривальна дужка")
        return tok

    forms = []
    while pos < len(tokens):
        forms.append(expr())
    return forms


def value_raw(value):
    if isinstance(value, list):
        if not value:
            return "()"
        raise ValueError("неочікуване вкладене значення проєкції: %r" % (value,))
    return value.raw()


def generate():
    text = SOURCE.read_text(encoding="utf-8")
    forms = parse(tokenize(text))
    if len(forms) != 1 or not isinstance(forms[0], list) or not forms[0]:
        raise ValueError("очікувався один корінь таблиці")
    root = forms[0]
    head = root[0]
    if not isinstance(head, Atom) or head.text != "domain-table-1":
        raise ValueError("очікувався корінь domain-table-1, знайдено: %r" % (head,))
    rows_in = root[1:]
    seen = set()
    lines = []
    for row in rows_in:
        if not isinstance(row, list) or len(row) != 7:
            raise ValueError("рядок має містити біти + рівно 6 проєкцій: %r" % (row,))
        bits_tok = row[0]
        if not isinstance(bits_tok, Atom) or bits_tok.quoted:
            raise ValueError("біти рядка мають бути атомом: %r" % (bits_tok,))
        bits = bits_tok.text
        if len(bits) != WIDTH or any(c not in "01" for c in bits):
            raise ValueError("координата %r не має точної ширини %d" % (bits, WIDTH))
        if bits in seen:
            raise ValueError("дубль координати %s" % bits)
        seen.add(bits)
        parts = []
        for idx, surface in enumerate(SURFACES):
            field = row[1 + idx]
            if not isinstance(field, list) or len(field) != 2:
                raise ValueError("%s: проєкція має бути парою" % bits)
            name_tok, value = field
            if not isinstance(name_tok, Atom) or name_tok.text != surface:
                raise ValueError("%s: очікувалася поверхня %s" % (bits, surface))
            parts.append("(%s %s)" % (surface, value_raw(value)))
        parent, suffix = bits[: WIDTH - 1], bits[WIDTH - 1]
        assert parent + suffix == bits
        lines.append(
            '  ("%s" %s (похідна "%s" %s))' % (bits, " ".join(parts), parent, suffix)
        )
    header = """; D11-таблиця формату domain-table-2 — ПІЛОТ ПІДГОТОВКИ КОНТРАКТУ 13.
; Кандидатна самодостатня форма канонічної lib/domains/d11.lisp:
; закон selector-suffix-extension є даними цієї таблиці, а кожен рядок
; несе батьківську координату D10 і біт суфікса, тож тіло похідної функції
; виводиться з рядка без зовнішнього генератора семантики.
; Production-споживачі (build.rs, REPL-каталог) досі читають d11.lisp (v1);
; цю форму читає лише підготовчий завантажувач domain_table_v2.
; Генератор: scripts/generate-domain-table-v2.py (перевірка --check).
(domain-table-2
  (закон (ім'я . selector-suffix-extension) (батько-домен . D10) (правило . "p0(x)=p(перше(x)), p1(x)=p(решта(x)), координата=батько||суфікс"))
"""
    return header + "\n".join(lines) + "\n)\n", len(lines)


def main(argv):
    content, count = generate()
    if "--check" in argv:
        if not TARGET.exists():
            print("ВІДСУТНЯ ТАБЛИЦЯ V2: %s" % TARGET)
            return 1
        current = TARGET.read_text(encoding="utf-8")
        if current != content:
            print("ТАБЛИЦЯ V2 РОЗІЙШЛАСЯ З ДЖЕРЕЛОМ: перегенеруйте скриптом")
            return 1
        print("D11-V2 OK: %d рядків збігається з d11.lisp" % count)
        return 0
    TARGET.write_text(content, encoding="utf-8", newline="\n")
    print("D11-V2 ЗГЕНЕРОВАНО: %d рядків -> %s" % (count, TARGET))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
