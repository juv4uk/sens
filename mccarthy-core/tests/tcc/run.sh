#!/usr/bin/env bash
# Відтворюване збирання ядра Маккарті лише через TCC та набір регресійних перевірок.
# Перед збиранням і перевірками GCC, cc, as та ld замінюються заглушками, що завершуються помилкою.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TEST_ROOT="$ROOT/tests"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT

CC="${CC:-tcc}"
case "$(basename "$CC")" in
  tcc|tcc.exe) ;;
  *) echo "ПОМИЛКА: цей набір потребує TinyCC; отримано CC=$CC" >&2; exit 2 ;;
esac
command -v "$CC" >/dev/null 2>&1 || {
  echo "ПОМИЛКА: TinyCC не знайдено: $CC" >&2
  exit 2
}

echo "=== Автономна мінімальна машинна реалізація eval: збирання лише TinyCC ==="
cp "$ROOT/mccarthy-eval.s" "$TMP/mccarthy-eval.S"
cp "$ROOT/mccarthy-list-ops.S" "$TMP/mccarthy-list-ops.S"
cp "$ROOT/mccarthy-symbols.inc" "$TMP/mccarthy-symbols.inc"
cp "$ROOT/mccarthy-seed-symbols.inc" "$TMP/mccarthy-seed-symbols.inc"
"$CC" -O0 -o "$TMP/mccarthy-eval" "$TMP/mccarthy-eval.S" "$TMP/mccarthy-list-ops.S"
printf '(A . B)\n(A . A)\n' > "$TMP/mccarthy-eval.expected"
seed_status=0
"$TMP/mccarthy-eval" > "$TMP/mccarthy-eval.actual" || seed_status=$?
if [[ "$seed_status" -ne 0 ]]; then
  echo "ПОМИЛКА: автономне насіння завершилося з кодом $seed_status" >&2
  cat "$TMP/mccarthy-eval.actual" >&2
  exit "$seed_status"
fi
if ! diff -u "$TMP/mccarthy-eval.expected" "$TMP/mccarthy-eval.actual"; then
  echo "ПОМИЛКА: контрольні траси eval не збігаються" >&2
  exit 1
fi
echo "УСПІХ: дві контрольні траси eval виконано через TinyCC"
echo "=== Ядро Маккарті: набір лише з TinyCC ==="
"$CC" -v 2>&1 | sed -n '1,3p'

DENY="$TMP/deny"
mkdir -p "$DENY"
for tool in gcc cc c99 as ld x86_64-linux-gnu-gcc x86_64-linux-gnu-as x86_64-linux-gnu-ld; do
  printf '#!/bin/sh\necho "заборонений інструмент: %s" >&2\nexit 99\n' "$tool" > "$DENY/$tool"
  chmod +x "$DENY/$tool"
done
export PATH="$DENY:$PATH" CC

if gcc --version >/dev/null 2>&1; then
  echo "ПОМИЛКА: GCC досі доступний" >&2
  exit 1
fi
if as --version >/dev/null 2>&1; then
  echo "ПОМИЛКА: GNU as досі доступний" >&2
  exit 1
fi
if ld --version >/dev/null 2>&1; then
  echo "ПОМИЛКА: GNU ld досі доступний" >&2
  exit 1
fi

MCCARTHY_TEST_STACK_ALIGNMENT=1 MCCARTHY_TEST_BITWORD_STATS=1 bash "$ROOT/linux/build.sh" "$TMP/kernel-1"
MCCARTHY_TEST_STACK_ALIGNMENT=1 MCCARTHY_TEST_BITWORD_STATS=1 bash "$ROOT/linux/build.sh" "$TMP/kernel-2"
cmp "$TMP/kernel-1" "$TMP/kernel-2"
file "$TMP/kernel-1" | grep -q "statically linked"

for tool in readelf nm; do
  command -v "$tool" >/dev/null 2>&1 || {
    echo "ПОМИЛКА: для перевірки самодостатності ELF потрібен інструмент $tool" >&2
    exit 1
  }
done

readelf -lW "$TMP/kernel-1" > "$TMP/kernel-program-headers.txt"
if grep -Eq 'INTERP|Requesting program interpreter' "$TMP/kernel-program-headers.txt"; then
  echo "ПОМИЛКА: ядро має зовнішній динамічний завантажувач" >&2
  cat "$TMP/kernel-program-headers.txt" >&2
  exit 1
fi

readelf -dW "$TMP/kernel-1" > "$TMP/kernel-dynamic-section.txt" 2>&1
if grep -Eq '\\(NEEDED\\)|libc\\.so|ld-linux' "$TMP/kernel-dynamic-section.txt"; then
  echo "ПОМИЛКА: ядро має зовнішню динамічну залежність" >&2
  cat "$TMP/kernel-dynamic-section.txt" >&2
  exit 1
fi

nm -u "$TMP/kernel-1" > "$TMP/kernel-undefined-symbols.txt"
if [[ -s "$TMP/kernel-undefined-symbols.txt" ]]; then
  echo "ПОМИЛКА: ядро має невизначені зовнішні символи" >&2
  cat "$TMP/kernel-undefined-symbols.txt" >&2
  exit 1
fi

echo "УСПІХ: ядро не має PT_INTERP, DT_NEEDED або невизначених символів"
sha256sum "$TMP/kernel-1"

echo "=== Штатна точка входу build-kernel.sh ==="
# Шлях із пробілом перевіряє, що параметр вихідного файла не розбивається на слова.
mkdir -p "$TMP/kernel output"
MCCARTHY_TEST_STACK_ALIGNMENT=1 MCCARTHY_TEST_BITWORD_STATS=1 MCCARTHY_KERNEL_OUT="$TMP/kernel output/kernel-entrypoint" bash "$ROOT/build-kernel.sh" "$ROOT/demo.lisp" > "$TMP/kernel-entrypoint.log"
test -x "$TMP/kernel output/kernel-entrypoint"
cmp "$TMP/kernel-1" "$TMP/kernel output/kernel-entrypoint"
echo "УСПІХ: build-kernel.sh зібрав тотожний бінарник і виконав demo.lisp"

# Повторно використовуємо цей виконуваний файл у наборах, що приймають KERNEL.
# Набори зі своїми тестовими варіантами також успадковують CC=tcc.
export KERNEL="$TMP/kernel-1"
export MCCARTHY_REQUIRE_BITWORD_STATS=1

passed=0
failed=0
for runner in "$TEST_ROOT"/*/run.sh; do
  name="$(basename "$(dirname "$runner")")"
  case "$name" in
    closeout|tcc|windows-tcc|dim-5-functions|dim-6-functions) continue ;;
  esac
  echo
  echo "=== Набір TCC: $name ==="
  if bash "$runner"; then
    passed=$((passed + 1))
  else
    echo "ПОМИЛКА: $name (TinyCC)"
    failed=$((failed + 1))
  fi
done

echo
echo "Наборів TCC: $passed успішно, помилок $failed"
if [[ "$failed" -ne 0 ]]; then
  exit 1
fi

# Опційний Stage 1 witness: зберігаємо рівно той kernel image, для якого
# подвійна збірка дала однакові байти й пройшли всі TCC-регресії.
if [[ -n "${MCCARTHY_WITNESS_DIR:-}" ]]; then
  mkdir -p "$MCCARTHY_WITNESS_DIR"
  cp "$TMP/kernel-1" "$MCCARTHY_WITNESS_DIR/mccarthy-kernel"
  TCC_BIN="$(command -v "$CC")"
  "$TCC_BIN" -v > "$MCCARTHY_WITNESS_DIR/tcc-version.txt" 2>&1
  {
    echo "format=SENS-MCCARTHY-KERNEL-WITNESS-v1"
    echo "role=stage1-kernel-built-by-target-tcc"
    echo "self_hosted_compiler=false"
    echo "source_commit=${GITHUB_SHA:-local-unrecorded}"
    echo "target_tcc_source_commit=ec246b34fea6d0ff5851f954194a9cfa392067ce"
    echo "runner_os=${RUNNER_OS:-local}"
    echo "runner_arch=${RUNNER_ARCH:-local}"
    echo "tcc_path=$TCC_BIN"
    echo "tcc_sha256=$(sha256sum "$TCC_BIN" | awk '{print $1}')"
    echo "kernel_sha256=$(sha256sum "$MCCARTHY_WITNESS_DIR/mccarthy-kernel" | awk '{print $1}')"
    echo "kernel_bytes=$(wc -c < "$MCCARTHY_WITNESS_DIR/mccarthy-kernel" | tr -d ' ')"
    echo "source_kernel_sha256=$(sha256sum "$ROOT/mccarthy-kernel.s" | awk '{print $1}')"
    echo "source_eval_runtime_sha256=$(sha256sum "$ROOT/mccarthy-eval-runtime.s" | awk '{print $1}')"
    echo "source_list_ops_sha256=$(sha256sum "$ROOT/mccarthy-list-ops.S" | awk '{print $1}')"
    echo "source_symbols_sha256=$(sha256sum "$ROOT/mccarthy-symbols.inc" | awk '{print $1}')"
    echo "source_linux_runtime_sha256=$(sha256sum "$ROOT/linux/rt.c" | awk '{print $1}')"
    echo "tests_passed=$passed"
    echo "tests_failed=$failed"
  } > "$MCCARTHY_WITNESS_DIR/manifest.txt"
  echo "УСПІХ: Stage 1 kernel image і manifest збережено для наступного покоління bootstrap."
fi
