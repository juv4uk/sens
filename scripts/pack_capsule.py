"""Запакувати драбину доменів у капсулу.

ВИЗНАЧЕННЯ БЕРУТЬСЯ З НАЗВ. У Ліспі ім'я `c[ad]+r` ВЖЕ Є визначенням:
`cadr` = car(cdr(x)), бо літери читаються справа наліво. Тому 990 координат
драбини отримують визначення без жодного рукописного рядка — сама назва
каже, що робити.

Це і є та історична дешевизна: формат не треба вигадувати, він уже в мові.

ДВОМІСНІ ПОХІДНІ (kind 3). Одномісної композиції мало для `list`:
`cons(a, cons(b, nil))` мусить згадати обидва аргументи. Крок kind 3 несе
індекс аргумента (0 або 1), а ядро виконує його з акумулятором, що
починається з порожнього списку:

    acc := ();  для кожного кроку: acc := примітив(аргумент[i], acc)

Тому кроки записуються ЗСЕРЕДИНИ НАЗОВНІ — так, як розкривається вкладений
виклик: list(a, b) = кроки [cons b, cons a] = cons(a, cons(b, ())).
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
    (3, 0b101): 8,   # EQ — координата вже є в драбині, машина просто не вміла
    (4, 0b0101): 9,  # NULL («порожнє?») — так само наявна координата
}

OPCODE_OF = {"A": 1, "D": 2}  # A -> car, D -> cdr

CONS = (3, 0b111)

# Двомісні похідні за назвою LISP: назва -> (координата, кроки).
# Крок := (індекс аргумента, координата примітива).
TWO_ARG = {
    # LIST = cons(a, cons(b, nil))
    "LIST": ((4, 0b1110), [(1, CONS), (0, CONS)]),
}

# ЧОГО НЕ ВИРАЖЕНО (kind 0) — і чому саме.
#
# APPEND (D4:1111). Склеювання двох списків довільної довжини вимагає
#   рекурсії: cons(car a, append(cdr a, b)). Сталий ланцюжок примітивів не
#   може пройти список невідомої довжини.
# MEMBER (D5:11101). Пошук вимагає розгалуження й рекурсії: порівняти елемент
#   із шуканим і перейти до cdr. Серед семи примітивів немає ні рівності, ні
#   умовного переходу.
# ASSOC (D5:11100). Те саме, що MEMBER, плюс car(car x) на кожному кроці.
# Тому ці три лишаються kind 0: вигадувати «визначення», яке не обчислює
# функцію, гірше за чесну відсутність.
UNEXPRESSED = {"APPEND", "MEMBER", "ASSOC"}

# ВИЗНАЧЕННЯ, СКОМПІЛЬОВАНІ В ТРИТИ (kind 5).
#
# Текст лежить у lib/domains/definitions.sens і компілюється в трити
# tools-скриптом compile_defs.zig ЩЕ ДО пакування. Тому ядро не тягне
# перекладач: воно читає готові трити, а не текст.
#
# Чому не текст у капсулі: з текстом образ під ESP32 виріс із 544 КБ до
# 1 054 КБ, бо в ядро влінковувався весь перекладач.
def load_compiled_definitions():
    """ІМ'Я -> (координата, байти тритів)."""
    coords = {}
    for line in pathlib.Path("lib/domains/definitions.sens").read_text(encoding="utf-8").split("\n"):
        if not line or line.startswith("#"):
            continue
        parts = line.split("\t")
        if len(parts) < 2:
            continue
        domain, bits = parts[1].split(":")
        coords[parts[0]] = (int(domain), int(bits, 2))

    blob = pathlib.Path("lib/domains/definitions.trits").read_bytes()
    if blob[0:4] != b"SNST":
        raise SystemExit("definitions.trits: погана магія")
    count = blob[5]
    pos = 6
    order = list(coords)
    result = {}
    for index in range(count):
        length = struct.unpack_from("<H", blob, pos)[0]
        pos += 2
        result[order[index]] = (coords[order[index]], blob[pos:pos + length])
        pos += length
    return result


COMPILED_DEFINITIONS = load_compiled_definitions()

UNEXPRESSED = {"APPEND", "MEMBER", "ASSOC"}

# ВИЗНАЧЕННЯ ТЕКСТОМ МОВОЮ SENS (kind 4).
#
# Чому саме так: ці функції потребують розгалуження й обходу списку. Замість
# вигадувати новий формат кроку — дозволяємо таблиці тримати визначення
# ТЕКСТОМ МОВОЮ, яку описує та сама таблиця. Мова описує себе собою.
#
# Формат: (визначити <ім'я> (функція (параметри) тіло))
SENS_DEFINITIONS = {
    # APPEND (D4:1111) — склеїти два списки: () -> b, інакше cons(a, append(решта a, b)).
    "APPEND": (
        (4, 0b1111),
        "(визначити приєднати (функція (а б) "
        "(за-умовою ((порожнє? а) б) "
        "(так (сполучити (перше а) (приєднати (решта а) б))))))",
    ),
    # ASSOC (D5:11100) — пара за ключем у списку пар.
    "ASSOC": (
        (5, 0b11100),
        "(визначити знайти-за-ключем (функція (к л) "
        "(за-умовою ((порожнє? л) ні) "
        "((тотожне? к (перше (перше л))) (перше л)) "
        "(так (знайти-за-ключем к (решта л))))))",
    ),
    # MEMBER (D5:11101) — чи є x у списку l.
    "MEMBER": (
        (5, 0b11101),
        "(визначити значення-у-списку? (функція (х л) "
        "(за-умовою ((порожнє? л) ні) "
        "((тотожне? х (перше л)) так) "
        "(так (значення-у-списку? х (решта л))))))",
    ),
}


def definition_for(width, bits, lisp_name):
    """Що робить ця координата."""
    key = (width, bits)
    if key in PRIMITIVES:
        return struct.pack("<BB", 1, PRIMITIVES[key])
    if lisp_name in COMPILED_DEFINITIONS:
        expected, trits = COMPILED_DEFINITIONS[lisp_name]
        if expected != key:
            raise SystemExit(f"{lisp_name}: у таблиці {key}, а трити для {expected}")
        return struct.pack("<BH", 5, len(trits)) + trits
    if lisp_name in TWO_ARG:
        # Fail-closed: координата мусить збігатися з тим, що каже таблиця.
        expected, steps = TWO_ARG[lisp_name]
        if expected != key:
            raise SystemExit(
                f"{lisp_name}: у таблиці {key}, а кроки описані для {expected}"
            )
        out = struct.pack("<BB", 3, len(steps))
        for arg_index, (op_width, op_bits) in steps:
            out += struct.pack("<BBH", arg_index, op_width, op_bits)
        return out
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
    two_arg = 0
    text_def = 0
    unexpressed = []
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
            if definition[0] == 3:
                two_arg += 1
            if definition[0] == 5:
                text_def += 1
            if lisp_name in UNEXPRESSED and definition[0] == 0:
                unexpressed.append(lisp_name)
            out += struct.pack("<BHB", len(bits_text), value, len(cells))
            for code, word in cells:
                out += struct.pack("<BB", code, len(word))
                out += word
            out += definition
            entries += 1
    pathlib.Path("lib/domains/capsule.bin").write_bytes(bytes(out))
    print(f"координат: {entries} | з визначенням: {with_def} | двомісних (kind 3): {two_arg} | тритами (kind 5): {text_def}")
    print(f"без визначення, хоч назва відома: {', '.join(unexpressed) or '—'}")
    print(f"капсула: {len(out)} байт ({len(out)/1024:.1f} КіБ)")


main()
