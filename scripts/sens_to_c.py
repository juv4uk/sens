#!/usr/bin/env python3
"""SENS → C → бінарник. Компілятор, що не залежить від Rust.

НАВІЩО
------
Власник: «компілятор нарешті має компілювати сенс програми» і «сенс не має
залежати від жодних мов».

Наявний тракт — Rust (`cargo build`). Це залежність. Тут інший шлях:
SENS → C → машинний код, де кодогенерацію робить системний C-компілятор.

ЦЕ НЕ НОВА ІДЕЯ — ЦЕ ІСТОРІЯ
----------------------------
Саме так робили Ліспи на малих машинах:
  * Chicken Scheme — Scheme → C;
  * Gambit — Scheme → C;
  * ECL — Common Lisp → C;
  * GCL — Common Lisp → C.

Виграш той самий, що й тоді: не треба писати бекенд під кожну архітектуру.
C-компілятор уже знає, як робити код під x86, ARM, RISC-V, Xtensa.

ЧЕСНА МЕЖА
----------
Це НЕ повний компілятор SENS. Він компілює вирази, які вміє ядро
(`sens_core.h`): quote, cond, застосування 5 примітивів. Усе інше —
названа відмова на етапі компіляції, а не тиха помилка в рантаймі.

Що це доводить: тракт «сенс → виконуваний файл» існує й працює БЕЗ Rust.
"""
from __future__ import annotations

import argparse
import shutil
import subprocess
import sys
from pathlib import Path

ZIG = "/scratch/.local/lib/python3.12/site-packages/ziglang/zig"


# ----------------------------------------------------------------------
# Розбір S-виразів (той самий алгоритм, що в C-читачі)
# ----------------------------------------------------------------------
class Sym:
    __slots__ = ("text",)

    def __init__(self, text: str) -> None:
        self.text = text

    def __repr__(self) -> str:
        return f"Sym({self.text!r})"

    def __eq__(self, other: object) -> bool:
        return isinstance(other, Sym) and other.text == self.text

    def __hash__(self) -> int:
        return hash(self.text)


class Num:
    __slots__ = ("value",)

    def __init__(self, value: int) -> None:
        self.value = value

    def __repr__(self) -> str:
        return f"Num({self.value})"


NIL = Sym("()")


class NilLiteral:
    """Порожній список `()` — ЦЕ nil, а не символ.

    Вада, яку спіймав прогін: парсер повертав Sym("()"), і порожній список
    ставав СИМВОЛОМ. Наслідок: (сполучити 3 ()) давало (3 . ()) замість
    (3), а (атом? ()) відповідало «так» замість «ні».
    """

    def __repr__(self) -> str:
        return "NilLiteral()"


NIL_LITERAL = NilLiteral()


class Reader:
    """Читач S-виразів зі станом — щоб `parse` був тонким."""

    def __init__(self, text: str) -> None:
        self.text = text
        self.position = 0
        self.length = len(text)

    def skip(self) -> None:
        """Пропустити пробіли й коментарі `;` до кінця РЯДКА."""
        while self.position < self.length:
            char = self.text[self.position]
            if char.isspace():
                self.position += 1
            elif char == ";":
                while self.position < self.length and self.text[self.position] != "\n":
                    self.position += 1
            else:
                break

    def read_list(self):
        """Список; порожній дає NIL_LITERAL, а не помилку."""
        self.position += 1
        items = []
        while True:
            self.skip()
            if self.position >= self.length:
                raise ValueError("незакритий список")
            if self.text[self.position] == ")":
                self.position += 1
                return items if items else NIL_LITERAL
            items.append(self.read())

    def read_string(self) -> Sym:
        self.position += 1
        start = self.position
        while self.position < self.length and self.text[self.position] != '"':
            self.position += 1
        value = self.text[start:self.position]
        self.position += 1
        return Sym(value)

    def read_atom(self):
        start = self.position
        while self.position < self.length and not self.text[self.position].isspace() \
                and self.text[self.position] not in '();"':
            self.position += 1
        atom = self.text[start:self.position]
        if atom and atom.lstrip("-").isdigit():
            return Num(int(atom))
        return Sym(atom)

    def read(self):
        self.skip()
        if self.position >= self.length:
            return None
        char = self.text[self.position]
        if char == "(":
            return self.read_list()
        if char == ")":
            raise ValueError("зайва ')'")
        if char == '"':
            return self.read_string()
        return self.read_atom()


def parse(text: str):
    """Розібрати один S-вираз."""
    return Reader(text).read()


# ----------------------------------------------------------------------
# Генерація C
# ----------------------------------------------------------------------
class Compiler:
    """SENS-вираз → C-код, що будує це дерево статично."""

    def __init__(self) -> None:
        self.lines: list[str] = []
        self.counter = 0

    def fresh(self, prefix: str = "v") -> str:
        self.counter += 1
        return f"{prefix}{self.counter}"

    def emit_value(self, expr, arena: str) -> str:
        """Повертає ім'я змінної з готовим sens_value*. """
        if isinstance(expr, NilLiteral):
            name = self.fresh("nil")
            self.lines.append(f"    sens_value {name} = {{ .tag = V_NIL }};")
            return f"&{name}"
        if isinstance(expr, Num):
            name = self.fresh("n")
            self.lines.append(
                f"    sens_value {name} = {{ .tag = V_INT, .u.i = {expr.value} }};")
            return f"&{name}"
        if isinstance(expr, Sym):
            name = self.fresh("s")
            text = expr.text.replace("\\", "\\\\").replace('"', '\\"')
            encoded = text.encode("utf-8")
            literal = "".join(f"\\x{b:02x}" for b in encoded)
            self.lines.append(
                f'    sens_value {name} = {{ .tag = V_SYM, '
                f'.u.sym.name = (const uint8_t *)"{literal}", '
                f'.u.sym.len = {len(encoded)} }};')
            return f"&{name}"
        if isinstance(expr, list):
            # будуємо з кінця
            current = "NULL"
            for item in reversed(expr):
                pointer = self.emit_value(item, arena)
                name = self.fresh("c")
                self.lines.append(
                    f"    sens_value {name}; {name}.tag = V_CONS; "
                    f"{name}.u.cons.car = {pointer}; {name}.u.cons.cdr = {current};")
                current = f"&{name}"
            return current
        raise ValueError(f"невідомий вузол: {expr!r}")

    def compile_program(self, exprs: list) -> str:
        body: list[str] = []
        for expr in exprs:
            self.lines = []

            # ВЕРХНІЙ РІВЕНЬ `визначити` ОБРОБЛЯЄТЬСЯ ТУТ, А НЕ В ЯДРІ.
            #
            # Причина: у C середовище передається за значенням, тож
            # зв'язування всередині sens_eval не видно наступним формам.
            # Компілятор веде кореневе середовище сам і присвоює його назад
            # у `env` — так наступні форми його бачать.
            if (isinstance(expr, list) and len(expr) >= 2
                    and isinstance(expr[0], Sym) and expr[0].text == "визначити"):
                name = expr[1]
                if not isinstance(name, Sym):
                    raise ValueError("визначити: ім'я мусить бути символом")
                value_expr = expr[2] if len(expr) > 2 else NIL_LITERAL
                name_ptr = self.emit_value(name, "arena")
                value_ptr = self.emit_value(value_expr, "arena")
                body.extend(self.lines)
                result = self.fresh("val")
                body.append(f"    sens_value *{result} = NULL;")
                body.append(
                    f"    err = sens_eval(&arena, &pool, env, {value_ptr}, &{result});")
                body.append('    if (err != SENS_OK) { '
                            'sens_out_text("відмова: "); sens_out_text(ERROR_NAMES[err]); '
                            'sens_out_text("\\n"); return 1; }')
                body.append(
                    f"    env = sens_env_bind(&pool, {name_ptr}, {result}, env);")
                body.append('    if (!env) { sens_out_text("відмова: ARENA\\n"); return 1; }')
                # САМОПОСИЛАННЯ: замикання мусить бачити СЕБЕ у власному
                # середовищі, інакше рекурсія неможлива.
                #
                # Замикання захопило `env` ДО зв'язування. Тому після
                # зв'язування переписуємо його середовище на нове — те,
                # у якому вже є його ім'я. Це класичний прийом.
                body.append(f"    if ({result} && {result}->tag == V_CLOSURE) "
                            f"{result}->u.closure.env = env;")
                body.append(f'    sens_out_text("=> "); sens_print({name_ptr}); sens_out_text("\\n");')
                continue

            pointer = self.emit_value(expr, "arena")
            body.extend(self.lines)
            result = self.fresh("out")
            body.append(f"    sens_value *{result} = NULL;")
            body.append(
                f"    err = sens_eval(&arena, &pool, env, {pointer}, &{result});")
            body.append('    if (err != SENS_OK) { '
                        'sens_out_text("відмова: "); sens_out_text(ERROR_NAMES[err]); '
                        'sens_out_text("\\n"); return 1; }')
            body.append(f'    sens_out_text("=> "); sens_print({result}); sens_out_text("\\n");')
        return "\n".join(body)


HEADER = r'''/* Згенеровано scripts/sens_to_c.py — не редагувати вручну. */
/*
 * ВИВІД ПІДСТАВНИЙ — ЩОБ ПРОГРАМА ЙШЛА Й НА ПРИСТРОЇ.
 *
 * Перша версія кликала printf напряму — і згенерований C відмовлявся
 * компілюватися під riscv32-freestanding:
 *
 *     fatal error: 'stdio.h' file not found
 *
 * Тепер уся програма пише через два хуки — sens_out_char і sens_out_flush.
 * Хост дає їхню реалізацію через stdio; пристрій — через UART або взагалі
 * нічого. Сама програма про це не знає.
 */
#include "sens_core.h"

static const char *ERROR_NAMES[] = {
    "OK", "ARENA", "TYPE", "ARITY", "UNBOUND", "OVERFLOW", "TABLE"
};

/* Хуки: оголошені тут, визначені нижче (хост) або зовні (пристрій). */
static void sens_out_char(char c);
static void sens_out_text(const char *text);
static void sens_out_int(int32_t value);

static void sens_out_text(const char *text) {
    while (*text) sens_out_char(*text++);
}

static void sens_out_int(int32_t value) {
    char buffer[12];
    int index = 0;
    if (value < 0) { sens_out_char('-'); value = -value; }
    if (value == 0) { sens_out_char('0'); return; }
    while (value > 0 && index < 11) {
        buffer[index++] = (char)('0' + (value % 10));
        value /= 10;
    }
    while (index > 0) sens_out_char(buffer[--index]);
}

static void sens_print(sens_value *v) {
    if (!v) { sens_out_text("nil"); return; }
    switch (v->tag) {
    case V_NIL: sens_out_text("()"); break;
    case V_INT: sens_out_int(v->u.i); break;
    case V_SYM:
        for (uint16_t i = 0; i < v->u.sym.len; i++) sens_out_char((char)v->u.sym.name[i]);
        break;
    case V_PRIM:
        sens_out_text("<механізм D");
        sens_out_int(v->u.prim.domain);
        sens_out_char(':');
        sens_out_int(v->u.prim.coordinate);
        sens_out_text(">");
        break;
    case V_CLOSURE: sens_out_text("<функція>"); break;
    case V_CONS: {
        sens_out_char('(');
        int first = 1;
        sens_value *p = v;
        while (p && p->tag == V_CONS) {
            if (!first) sens_out_char(' ');
            sens_print(p->u.cons.car);
            first = 0;
            p = p->u.cons.cdr;
        }
        /* НЕПРАВИЛЬНА ПАРА: (a . b) — хвіст не список. Показуємо крапку,
           інакше (7 . 7) виглядало б як (7) і ховало б різницю. */
        if (p && p->tag != V_NIL) {
            sens_out_text(" . ");
            sens_print(p);
        }
        sens_out_char(')');
        break;
    }
    default: sens_out_text("<невідоме>"); break;
    }
}

/* Механізми D3: атом? тотожне? сполучити — прив'язка до середовища. */
static sens_env *bind_mechanisms(sens_arena *arena, sens_env_pool *pool,
                                 sens_env *env, uint8_t domain,
                                 const char *name, uint16_t len, uint16_t coordinate) {
    sens_value *symbol = sens_alloc(arena);
    if (!symbol) return NULL;
    symbol->tag = V_SYM;
    symbol->u.sym.name = (const uint8_t *)name;
    symbol->u.sym.len = len;
    sens_value *primitive = sens_alloc(arena);
    if (!primitive) return NULL;
    primitive->tag = V_PRIM;
    primitive->u.prim.domain = domain;
    primitive->u.prim.coordinate = coordinate;
    return sens_env_bind(pool, symbol, primitive, env);
}

/* ПРИСТРІЙ НЕ МАЄ stdio. Тому реалізація хука вибирається макросом:
   SENS_HOST — через stdio; інакше — порожня (вивід не потрібен або свій). */
#ifdef SENS_HOST
#include <stdio.h>
static void sens_out_char(char c) { putchar(c); }
#else
static void sens_out_char(char c) { (void)c; }
#endif
'''


def build_c(exprs: list) -> str:
    compiler = Compiler()
    body = compiler.compile_program(exprs)
    needed = compiler.counter + 16
    return f"""{HEADER}
int main(void) {{
    static sens_value cells[{needed + 4096}];
    static sens_env env_cells[256];
    sens_arena arena = {{ cells, {needed + 4096}, 0 }};
    sens_env_pool pool = {{ env_cells, 256, 0 }};
    sens_error err = SENS_OK;

    sens_env *env = NULL;
    env = bind_mechanisms(&arena, &pool, env, 3, "\\xd0\\xb0\\xd1\\x82\\xd0\\xbe\\xd0\\xbc?", 9, 0b010);
    env = bind_mechanisms(&arena, &pool, env, 3, "\\xd1\\x82\\xd0\\xbe\\xd1\\x82\\xd0\\xbe\\xd0\\xb6\\xd0\\xbd\\xd0\\xb5?", 15, 0b101);
    env = bind_mechanisms(&arena, &pool, env, 3, "\\xd1\\x81\\xd0\\xbf\\xd0\\xbe\\xd0\\xbb\\xd1\\x83\\xd1\\x87\\xd0\\xb8\\xd1\\x82\\xd0\\xb8", 18, 0b111);
    /* `перше` (car, 100) і `решта` (cdr, 011) НЕ мають механізму в таблиці
       (canon.rs:185 — `0b100 | 0b011 => None`), але ядро їх уміє.
       Без цих двох прив'язок мова непридатна: car і cdr — основа Ліспу. */
    env = bind_mechanisms(&arena, &pool, env, 3, "\\xd0\\xbf\\xd0\\xb5\\xd1\\x80\\xd1\\x88\\xd0\\xb5", 10, 0b100);
    env = bind_mechanisms(&arena, &pool, env, 3, "\\xd1\\x80\\xd0\\xb5\\xd1\\x88\\xd1\\x82\\xd0\\xb0", 10, 0b011);

{body}
    return 0;
}}
"""


def _form_end(text: str, start: int) -> int:
    """Де кінчається верхня форма, що починається з `start`.

    Рахуємо дужки, зважаючи на рядки й коментарі. Без цього `;` з дужкою
    в тексті зсунув би межу форми.
    """
    depth = 0
    in_string = False
    index = start
    while index < len(text):
        char = text[index]
        if in_string:
            if char == '"':
                in_string = False
        elif char == '"':
            in_string = True
        elif char == ";":
            while index < len(text) and text[index] != "\n":
                index += 1
            continue
        elif char == "(":
            depth += 1
        elif char == ")":
            depth -= 1
            if depth == 0:
                return index + 1
        index += 1
    return len(text)


def read_forms(text: str) -> list:
    """Розібрати всі верхні форми джерела."""
    exprs = []
    position = 0
    while True:
        rest = text[position:]
        stripped = rest.lstrip()
        if not stripped:
            break
        position += len(rest) - len(stripped)
        expr = parse(text[position:])
        if expr is None:
            break
        exprs.append(expr)
        position = _form_end(text, position)
    return exprs


def main() -> int:
    parser = argparse.ArgumentParser(description="SENS → C → бінарник")
    parser.add_argument("source", type=Path)
    parser.add_argument("--out", type=Path, default=Path("sens_program"))
    parser.add_argument("--emit-c", type=Path, default=None)
    args = parser.parse_args()

    exprs = read_forms(args.source.read_text(encoding="utf-8"))
    if not exprs:
        print("порожнє джерело", file=sys.stderr)
        return 1

    c_source = build_c(exprs)
    c_path = args.emit_c or Path("/tmp/sens_generated.c")
    c_path.write_text(c_source, encoding="utf-8")
    print(f"згенеровано C: {c_path} ({len(c_source):,} Б)")

    zig = ZIG if Path(ZIG).exists() else shutil.which("zig")
    if not zig:
        print("немає zig", file=sys.stderr)
        return 1
    command = [zig, "cc", "-std=c11", "-Wall", "-Wextra", "-DSENS_HOST",
               "-I", "lib/domains/device", "-o", str(args.out), str(c_path)]
    result = subprocess.run(command, capture_output=True, text=True)
    if result.returncode != 0:
        print("КОМПІЛЯЦІЯ ВПАЛА", file=sys.stderr)
        print(result.stderr[:2000], file=sys.stderr)
        return 1
    print(f"зкомпільовано: {args.out} ({args.out.stat().st_size:,} Б)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
