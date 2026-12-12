#!/usr/bin/env python3
"""Профіль доменів, які реально потрібні програмі SENS.

Питання: якщо транслятор вантажить домени нарощуванням (#6383), скільки він
завантажить на конкретну програму?

Це **не** доводить семантику й **не** замінює транслятор. Межа взята з
`translator.zig` і звірена з його справжнім виводом на фікстурах (`--self-check`).

Головне обмеження: транслятор сьогодні відхиляє програми з `(визначити ім'я …)`,
бо не зв'язує визначене ім'я. Профіль рахує домени **за поверхнями**, тому для
таких програм він описує потенційний набір, а не фактичний вивід.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from dataclasses import dataclass, field
from pathlib import Path

DOMAIN_FILES = {d: Path(f'lib/domains/d{d}.lisp') for d in range(1, 12)}
NUMERIC_DOMAIN = 12
TEXT_DOMAIN = 7
STRUCTURE_DOMAIN = 2
EMPTY_LIST_DOMAIN = 3

NUMERIC = re.compile(r'[+-]?\d+')
DEFINE_HEADS = {'визначити', 'визначити-макрос'}
LAMBDA_HEADS = {'функція'}
QUOTE_HEADS = {'як-є'}


def _line_bits(line: str) -> str | None:
    pos = 0
    while pos < len(line) and line[pos].isspace():
        pos += 1
    if pos >= len(line) or line[pos] != '(':
        return None
    pos += 1
    start = pos
    while pos < len(line) and not line[pos].isspace() and line[pos] != ')':
        pos += 1
    bits = line[start:pos]
    if not bits or len(bits) > 11 or any(c not in '01' for c in bits):
        return None
    return bits


def _bare_cell(line: str, marker: str) -> str | None:
    index = line.find(marker)
    if index < 0:
        return None
    pos = index + len(marker)
    while pos < len(line) and line[pos].isspace():
        pos += 1
    if pos >= len(line) or line[pos] in '("':
        return None
    start = pos
    while pos < len(line) and not line[pos].isspace() and line[pos] != ')':
        pos += 1
    return line[start:pos] if pos > start else None


def load_surfaces() -> dict[str, int]:
    """Поверхня → домен. D2 і D7 мають синтаксичну роль, їх тут немає."""
    surfaces: dict[str, int] = {}
    for domain, path in DOMAIN_FILES.items():
        if domain in (STRUCTURE_DOMAIN, TEXT_DOMAIN):
            continue
        for line in path.read_text(encoding='utf-8').split('\n'):
            if _line_bits(line) is None:
                continue
            name = _bare_cell(line, '(укр ')
            if name:
                surfaces[name] = domain
    return surfaces


def tokenize(source: str) -> list[str]:
    """Токени; `'` стає окремим токеном, лапки — одним токеном."""
    tokens: list[str] = []
    index = 0
    length = len(source)
    while index < length:
        char = source[index]
        if char == ';':
            while index < length and source[index] != '\n':
                index += 1
            continue
        if char.isspace():
            index += 1
            continue
        if char in "()'":
            tokens.append(char)
            index += 1
            continue
        if char == '"':
            start = index
            index += 1
            while index < length and source[index] != '"':
                index += 2 if source[index] == '\\' else 1
            index = min(index + 1, length)
            tokens.append(source[start:index])
            continue
        start = index
        while index < length and not source[index].isspace() and source[index] not in "();":
            index += 1
        tokens.append(source[start:index])
    return tokens


@dataclass
class Profile:
    domains: set[int] = field(default_factory=set)
    unresolved: list[str] = field(default_factory=list)


def profile_tokens(tokens: list[str], surfaces: dict[str, int]) -> Profile:
    profile = Profile()
    depth = 0
    quote_pending = False
    quoted_depths: list[int] = []
    binder_depth: int | None = None
    pending_binder = False
    scope_stack: list[set[str]] = [set()]

    index = 0
    while index < len(tokens):
        token = tokens[index]
        index += 1

        if token == '(':
            # `()` — це точний D3:000, а не D2-структура.
            if index < len(tokens) and tokens[index] == ')':
                profile.domains.add(EMPTY_LIST_DOMAIN)
                index += 1
                if quote_pending:
                    quote_pending = False
                continue

            depth += 1
            scope_stack.append(set())
            if pending_binder:
                binder_depth = depth
                pending_binder = False
            if quote_pending:
                # Quote prefixes exactly one datum. For a list, remember its
                # opening depth and leave quote mode at its matching close.
                quoted_depths.append(depth)
                quote_pending = False
            profile.domains.add(STRUCTURE_DOMAIN)
            continue

        if token == ')':
            depth -= 1
            if binder_depth is not None and depth + 1 == binder_depth and scope_stack:
                names = scope_stack.pop()
                if scope_stack:
                    scope_stack[-1] |= names
            elif scope_stack:
                scope_stack.pop()

            while quoted_depths and depth < quoted_depths[-1]:
                quoted_depths.pop()
            if binder_depth is not None and depth < binder_depth:
                binder_depth = None
            continue

        if token == "'":
            profile.domains.update({EMPTY_LIST_DOMAIN, STRUCTURE_DOMAIN})
            quote_pending = True
            continue

        # A quoted list makes every contained atom data, including numeric
        # spellings. Consume a nested quote prefix's next datum without
        # leaking that pending state beyond the current datum.
        if quoted_depths:
            profile.domains.add(TEXT_DOMAIN)
            if quote_pending:
                quote_pending = False
            continue

        if quote_pending:
            # The quoted datum is one atom: it is Text7 even when it looks
            # numeric or collides with a resident surface.
            profile.domains.add(TEXT_DOMAIN)
            quote_pending = False
            continue

        if binder_depth is not None:
            if not token.startswith('"'):
                scope_stack[-1].add(token)
            continue

        if token.startswith('"'):
            profile.domains.add(TEXT_DOMAIN)
            continue

        if token in QUOTE_HEADS:
            profile.domains.add(surfaces.get(token, EMPTY_LIST_DOMAIN))
            quote_pending = True
            continue

        if token in DEFINE_HEADS:
            profile.domains.add(surfaces.get(token, 4))
            if index < len(tokens) and tokens[index] not in ('(', ')', "'"):
                scope_stack[0].add(tokens[index])
                index += 1
            continue

        if token in LAMBDA_HEADS:
            profile.domains.add(surfaces.get(token, EMPTY_LIST_DOMAIN))
            pending_binder = True
            continue

        if any(token in scope for scope in scope_stack):
            continue

        if NUMERIC.fullmatch(token):
            profile.domains.add(NUMERIC_DOMAIN)
            continue

        domain = surfaces.get(token)
        if domain is None:
            profile.unresolved.append(token)
            continue
        profile.domains.add(domain)

    return profile

def domain_bytes(domains: set[int]) -> int:
    return sum(DOMAIN_FILES[d].stat().st_size for d in domains if d in DOMAIN_FILES)


# Еталон із справжнього `translator.zig`: домени, відновлені з довжин слів у
# тріт-потоці. Отримано прогоном Zig 0.16.0, не припущенням.
FIXTURES = [
    ('()', {3}),
    ('так', {1}),
    ('(як-є ())', {2, 3}),
    ("'так", {2, 3, 7}),
]



# Internal profiler regressions: a quote prefix must consume one datum only.
# These are profile invariants, not independent SENS semantic witnesses.
PROFILE_REGRESSIONS = [
    ("'так так", {1, 2, 3, 7}),
    ("'(так ні) так", {1, 2, 3, 7}),
    ("'1 1", {2, 3, 7, 12}),
]

TOKEN_REGRESSIONS = [
    ("п'ять", ["п'ять"]),
    ("'так", ["'", "так"]),
]

def self_check(surfaces: dict[str, int]) -> int:
    failures = 0

    for source, expected in FIXTURES:
        actual = profile_tokens(tokenize(source), surfaces).domains
        status = 'OK ' if actual == expected else 'FAIL'
        if actual != expected:
            failures += 1
        print(f'{status} {source!r:14} очікувано {sorted(expected)}, отримано {sorted(actual)}')
    print(f'\n{len(FIXTURES) - failures} з {len(FIXTURES)} фікстур збігаються')

    quote_failures = 0
    for source, expected in PROFILE_REGRESSIONS:
        actual = profile_tokens(tokenize(source), surfaces).domains
        status = 'OK ' if actual == expected else 'FAIL'
        if actual != expected:
            quote_failures += 1
        print(f'{status} quote {source!r:14} очікувано {sorted(expected)}, отримано {sorted(actual)}')
    failures += quote_failures
    print(f'{len(PROFILE_REGRESSIONS) - quote_failures} з {len(PROFILE_REGRESSIONS)} quote-регресій збігаються')

    token_failures = 0
    for source, expected in TOKEN_REGRESSIONS:
        actual = tokenize(source)
        status = 'OK ' if actual == expected else 'FAIL'
        if actual != expected:
            token_failures += 1
        print(f'{status} tokenize {source!r:14} очікувано {expected!r}, отримано {actual!r}')
    failures += token_failures
    print(f'{len(TOKEN_REGRESSIONS) - token_failures} з {len(TOKEN_REGRESSIONS)} tokenizer-регресій збігаються')

    return 1 if failures else 0

def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('paths', nargs='*', type=Path)
    parser.add_argument('--json', action='store_true')
    parser.add_argument('--self-check', action='store_true')
    args = parser.parse_args()

    surfaces = load_surfaces()
    if args.self_check:
        return self_check(surfaces)
    if not args.paths:
        parser.error('потрібен шлях або --self-check')

    results = []
    for path in args.paths:
        if not path.is_file():
            print(f'missing: {path}', file=sys.stderr)
            continue
        profile = profile_tokens(tokenize(path.read_text(encoding='utf-8')), surfaces)
        results.append({
            'path': str(path),
            'domains': sorted(profile.domains),
            'table_bytes': domain_bytes(profile.domains),
            'unresolved': len(profile.unresolved),
            'unresolved_sample': sorted(set(profile.unresolved))[:5],
        })

    if args.json:
        print(json.dumps(results, ensure_ascii=False, indent=2))
        return 0

    print(f'{"програма":50} {"домени":22} {"таблиць":>9} {"не розв.":>8}')
    for item in sorted(results, key=lambda r: (max(r['domains']), r['path'])):
        domains = '+'.join(f'D{d}' for d in item['domains'] if d != NUMERIC_DOMAIN)
        if NUMERIC_DOMAIN in item['domains']:
            domains += '+D12'
        print(f'{Path(item["path"]).name[:48]:50} {domains:22} {item["table_bytes"]:>9,} {item["unresolved"]:>8}')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
