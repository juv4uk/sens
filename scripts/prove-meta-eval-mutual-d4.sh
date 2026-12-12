#!/usr/bin/env bash
# CI_GLUE_NO_SEMANTICS: SENS mutual D4. Без Python, JSON, SHA-256.
# Фізичний запуск: закон і мутант — самодостатні .sens-фікстури.
# Закон мусить дати 1; мутант мусить бути відхилений (не дати 1).
# --t5m-pair тут не підходить: слово D1:1 у лапках не виражається в чинному Lisp.
set -euo pipefail
cd "$(dirname "$0")/.."
cli="${1:-target/debug/sens}"
id=meta-eval-mutual-d4
law=tests/semantic/meta-eval-mutual-d4-law.sens
mutant=tests/semantic/meta-eval-mutual-d4-mutant.sens
if [[ ! -x "$cli" ]]; then
  printf 'REGRESSION test_id=%s actual=executor-missing\n' "$id" >&2
  exit 1
fi
for f in "$law" "$mutant"; do
  if [[ ! -f "$f" ]]; then
    printf 'REGRESSION test_id=%s actual=fixture-missing fixture=%s\n' "$id" "$f" >&2
    exit 1
  fi
done
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
printf '1\n' > "$tmp/expected"
printf 'NATIVE_SENS_EXECUTOR id=%s fixture=%s\n' "$id" "$law"
if ! "$cli" "$law" > "$tmp/actual" 2>"$tmp/err"; then
  printf 'REGRESSION id=%s actual=execution-error fixture=%s\n' "$id" "$law" >&2
  cat "$tmp/err" >&2
  exit 1
fi
if ! cmp -s "$tmp/expected" "$tmp/actual"; then
  printf 'REGRESSION id=%s actual=wrong-verdict fixture=%s\n' "$id" "$law" >&2
  exit 1
fi
printf 'NATIVE_SENS_EXECUTOR id=%s fixture=%s\n' "$id" "$mutant"
if "$cli" "$mutant" > "$tmp/mutant.out" 2>"$tmp/mutant.err"; then
  if cmp -s "$tmp/expected" "$tmp/mutant.out"; then
    printf 'REGRESSION id=%s-mutant actual=false-positive fixture=%s\n' "$id" "$mutant" >&2
    exit 1
  fi
fi
printf 'NATIVE_SENS_PASS id=%s semantic_authority=SENS evidence=cmp fixtures=physical\n' "$id"
