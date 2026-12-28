#!/usr/bin/env bash
# Запуск seed під QEMU-моделлю Intel Core i5-6400 / Skylake Client.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CC="${CC:-tcc}"
QEMU="${QEMU_X86_64:-qemu-x86_64}"
CPU_MODEL="${MCCARTHY_SKYLAKE_QEMU_CPU:-Skylake-Client-v3,family=6,model=94,stepping=3,hle=off,rtm=off,xsavec=off,clflushopt=on}"

check_tcc() {
  case "$(basename "$CC")" in
    tcc|tcc.exe) ;;
    *) echo "ПОМИЛКА: потрібен TinyCC (TCC); отримано CC=$CC" >&2; return 2 ;;
  esac
  command -v "$CC" >/dev/null 2>&1 || {
    echo "ПОМИЛКА: TinyCC не знайдено: $CC" >&2
    return 2
  }
}

prepare_seed() {
  local out="$1"
  mkdir -p "$out"
  cp "$ROOT/tests/seed-machine/skylake-cpuid-probe.S" "$out/skylake-cpuid-probe.S"
  cp "$ROOT/mccarthy-eval.s" "$out/mccarthy-eval.S"
  cp "$ROOT/mccarthy-list-ops.S" "$out/mccarthy-list-ops.S"
  cp "$ROOT/mccarthy-symbols.inc" "$out/mccarthy-symbols.inc"
  cp "$ROOT/mccarthy-seed-symbols.inc" "$out/mccarthy-seed-symbols.inc"

  "$CC" -o "$out/skylake-cpuid-probe" "$out/skylake-cpuid-probe.S"
  "$CC" -O0 -o "$out/mccarthy-eval" "$out/mccarthy-eval.S" "$out/mccarthy-list-ops.S"
  printf '(A . B)\\n(A . A)\\n' > "$out/expected"
}

check_tcc
if [[ "${1:-}" == "--prepare" ]]; then
  [[ $# -eq 2 && -n "$2" ]] || {
    echo "Використання: qemu-skylake.sh --prepare КАТАЛОГ" >&2
    exit 2
  }
  prepare_seed "$2"
  echo "QEMU_SKYLAKE_FIXTURES=READY"
  exit 0
fi

QEMU="${QEMU_X86_64:-qemu-x86_64}"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT
command -v "$QEMU" >/dev/null 2>&1 || {
  echo "ПОМИЛКА: qemu-x86_64 не знайдено: $QEMU" >&2
  exit 2
}
prepare_seed "$TMP"

echo "=== QEMU CPU profile: $CPU_MODEL ==="
"$CC" -o "$TMP/skylake-cpuid-probe" "$TMP/skylake-cpuid-probe.S"
if "$QEMU" -cpu "$CPU_MODEL" "$TMP/skylake-cpuid-probe" > "$TMP/cpu-profile.txt"; then
  cat "$TMP/cpu-profile.txt"
else
  status=$?
  echo "ПОМИЛКА: CPUID-свідок QEMU завершився зі статусом $status"
  echo "Коди: 10=max CPUID leaf; 11-13=vendor; 20-22=stepping/family/model; 30-32=leaf 1; 40=BMI1; 41=AVX2; 42=BMI2; 43=RDSEED; 44=ADX; 45=CLFLUSHOPT; 46=TSX/AVX-512F; 47=AMX."
  cat "$TMP/cpu-profile.txt"
  exit "$status"
fi
grep -Fx "CPU_PROFILE_OK family=6 model=94 stepping=3 vendor=GenuineIntel" "$TMP/cpu-profile.txt"

echo "=== Збірка seed через TCC ==="
"$CC" -O0 -o "$TMP/mccarthy-eval" "$TMP/mccarthy-eval.S" "$TMP/mccarthy-list-ops.S"
printf '(A . B)\n(A . A)\n' > "$TMP/expected"

echo "=== Seed на QEMU Skylake Client (профіль i5-6400) ==="
"$QEMU" -cpu "$CPU_MODEL" "$TMP/mccarthy-eval" > "$TMP/skylake.actual"
diff -u "$TMP/expected" "$TMP/skylake.actual"
echo "УСПІХ: seed виконав обидві історичні траси під моделлю Skylake Client; внутрішні перевірки ATOM пройшли."

echo "Conroe — окремий мінімальний ISA-базис; його перевіряє tests/isa-baseline/check-isa-baseline.sh у попередньому кроці workflow."
