#!/usr/bin/env bash
set -euo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$TEST_DIR/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT

kernel="${KERNEL:-}"
storage_stats_enabled=0
if [[ -z "$kernel" ]]; then
  kernel="$TMP/mccarthy-kernel"
  MCCARTHY_TEST_BITWORD_STATS=1 bash "$ROOT/linux/build.sh" "$kernel"
  storage_stats_enabled=1
elif [[ "${MCCARTHY_REQUIRE_BITWORD_STATS:-0}" == "1" ]]; then
  storage_stats_enabled=1
fi
if [[ ! -f "$kernel" ]]; then
  echo "ПОМИЛКА: виконуваний файл ядра не знайдено: $kernel" >&2
  exit 2
fi

printf '(BITS 010)\n(BITS 00101)\n(PLUS 010 1)\n' > "$TMP/dim-basics.lisp"
printf '010\n00101\n11\n' > "$TMP/dim-basics.expected"
status=0
(cd "$ROOT" && "$kernel" "$TMP/dim-basics.lisp" > "$TMP/dim-basics.actual" 2> "$TMP/dim-basics.stderr") || status=$?
if [[ "$status" -ne 0 ]] || ! cmp -s "$TMP/dim-basics.expected" "$TMP/dim-basics.actual"; then
  echo "ПОМИЛКА: базова форма BITS або десяткові числа" >&2
  echo "stdout:" >&2
  cat "$TMP/dim-basics.actual" >&2
  echo "stderr:" >&2
  cat "$TMP/dim-basics.stderr" >&2
  exit 1
fi

printf -v large_tail '1%.0s' {1..58689}
large_word="00$large_tail"
printf '(BITS %s)\n' "$large_word" > "$TMP/large-dim.lisp"
printf '%s\n' "$large_word" > "$TMP/large-dim.expected"
status=0
(cd "$ROOT" && timeout 15 "$kernel" "$TMP/large-dim.lisp" > "$TMP/large-dim.actual" 2> "$TMP/large-dim.stderr") || status=$?
if [[ "$status" -ne 0 ]] || ! cmp -s "$TMP/large-dim.expected" "$TMP/large-dim.actual"; then
  echo "ПОМИЛКА: DIM не зберіг слово завширшки 58691 біт (код $status)" >&2
  printf 'очікувано байтів: '; wc -c < "$TMP/large-dim.expected" >&2
  printf 'отримано байтів:  '; wc -c < "$TMP/large-dim.actual" >&2
  echo "початок stdout:" >&2
  head -c 100 "$TMP/large-dim.actual" >&2 || true
  echo >&2
  echo "кінець stdout:" >&2
  tail -c 100 "$TMP/large-dim.actual" >&2 || true
  echo >&2
  echo "stderr:" >&2
  cat "$TMP/large-dim.stderr" >&2
  exit 1
fi

printf '(BITS 012)\n' > "$TMP/invalid-bits.lisp"
status=0
(cd "$ROOT" && "$kernel" "$TMP/invalid-bits.lisp" > "$TMP/invalid-bits.stdout" 2> "$TMP/invalid-bits.stderr") || status=$?
if [[ "$status" -eq 0 ]]; then
  echo "ПОМИЛКА: BITS прийняла недвійковий запис" >&2
  exit 1
fi
if ! grep -q '^CONDITION kind=INVALID-BITS-FORM$' "$TMP/invalid-bits.stderr"; then
  echo "ПОМИЛКА: BITS не відхилила недвійковий запис належною умовою" >&2
  cat "$TMP/invalid-bits.stderr" >&2
  exit 1
fi

echo "УСПІХ: DIM зберігає 58691 біт і початкові нулі; десяткові числа не змінені; хибний запис відхилено"


# DIM values remain exact atoms when embedded in ordinary Lisp data.  This
# checks the reader/evaluator boundary, not a separate DIM opcode or table.
cat > "$TMP/dim-list-values.lisp" <<'SOURCE'
(QUOTE ((BITS 010) (BITS 00101)))
(CAR (QUOTE ((BITS 010) (BITS 00101))))
(CDR (QUOTE ((BITS 010) (BITS 00101))))
(CONS (BITS 00) (QUOTE ((BITS 01))))
(EQ (BITS 010) (BITS 010))
(EQ (BITS 010) (BITS 10))
(ATOM (BITS 010))
SOURCE
cat > "$TMP/dim-list-values.expected" <<'EXPECTED'
(010 00101)
010
(00101)
(00 01)
T
NIL
T
EXPECTED
status=0
(cd "$ROOT" && "$kernel" "$TMP/dim-list-values.lisp" > "$TMP/dim-list-values.actual" 2> "$TMP/dim-list-values.stderr") || status=$?
if [[ "$status" -ne 0 ]] || ! cmp -s "$TMP/dim-list-values.expected" "$TMP/dim-list-values.actual"; then
  echo "ПОМИЛКА: DIM у списках, CAR/CDR, CONS, EQ або ATOM" >&2
  echo "stdout:" >&2
  cat "$TMP/dim-list-values.actual" >&2
  echo "stderr:" >&2
  cat "$TMP/dim-list-values.stderr" >&2
  exit 1
fi

# A DIM atom is not a fixnum: arithmetic must reject it rather than decode
# the interned symbol index as a number.
printf '%s\n' '(PLUS (BITS 010) 1)' > "$TMP/dim-is-not-a-number.lisp"
printf '%s\n' 'CONDITION kind=FIXNUM-REQUIRED' > "$TMP/dim-is-not-a-number.expected"
status=0
(cd "$ROOT" && "$kernel" "$TMP/dim-is-not-a-number.lisp" > "$TMP/dim-is-not-a-number.stdout" 2> "$TMP/dim-is-not-a-number.stderr") || status=$?
if [[ "$status" -ne 3 ]] || [[ -s "$TMP/dim-is-not-a-number.stdout" ]] || ! cmp -s "$TMP/dim-is-not-a-number.expected" "$TMP/dim-is-not-a-number.stderr"; then
  echo "ПОМИЛКА: DIM помилково прийнято за число" >&2
  echo "код завершення: $status (очікувався 3)" >&2
  echo "stdout:" >&2
  cat "$TMP/dim-is-not-a-number.stdout" >&2
  echo "stderr:" >&2
  cat "$TMP/dim-is-not-a-number.stderr" >&2
  exit 1
fi

# Prove that BITS 0 consumes exactly one payload bit.
if [[ "$storage_stats_enabled" == "1" ]]; then
  printf '(BITS 0)\n' > "$TMP/one-bit.lisp"
  printf '0\n' > "$TMP/one-bit.expected"
  status=0
  (cd "$ROOT" && MCCARTHY_TEST_BITWORD_STATS=1 "$kernel" "$TMP/one-bit.lisp" > "$TMP/one-bit.actual" 2> "$TMP/one-bit.stderr") || status=$?
  if [[ "$status" -ne 0 ]] || ! cmp -s "$TMP/one-bit.expected" "$TMP/one-bit.actual"; then
    echo "ПОМИЛКА: (BITS 0) не друкується точно" >&2
    cat "$TMP/one-bit.actual" "$TMP/one-bit.stderr" >&2
    exit 1
  fi
  if ! grep -Fxq 'BITS-STATS words=1 payload-bits=1' "$TMP/one-bit.stderr"; then
    echo "ПОМИЛКА: (BITS 0) не займає рівно один payload-біт" >&2
    cat "$TMP/one-bit.stderr" >&2
    exit 1
  fi

  # Words start at unaligned positions. Repeated values must reuse descriptors.
  cat > "$TMP/packed-boundaries.lisp" <<'SOURCE'
(BITS 0)
(BITS 00)
(BITS 101)
(BITS 0100)
(BITS 1111111)
(BITS 00000000)
(BITS 101010101)
(BITS 000000000000000)
(BITS 1111111111111111)
(BITS 10000000000000001)
(BITS 0)
(BITS 0100)
(BITS 101010101)
(EQ (BITS 0) (BITS 0))
(EQ (BITS 0) (BITS 00))
SOURCE
  cat > "$TMP/packed-boundaries.expected" <<'EXPECTED'
0
00
101
0100
1111111
00000000
101010101
000000000000000
1111111111111111
10000000000000001
0
0100
101010101
T
NIL
EXPECTED
  status=0
  (cd "$ROOT" && MCCARTHY_TEST_BITWORD_STATS=1 "$kernel" "$TMP/packed-boundaries.lisp" > "$TMP/packed-boundaries.actual" 2> "$TMP/packed-boundaries.stderr") || status=$?
  if [[ "$status" -ne 0 ]] || ! cmp -s "$TMP/packed-boundaries.expected" "$TMP/packed-boundaries.actual"; then
    echo "ПОМИЛКА: слова на невирівняних межах спотворено" >&2
    cat "$TMP/packed-boundaries.actual" "$TMP/packed-boundaries.stderr" >&2
    exit 1
  fi
  if ! grep -Fxq 'BITS-STATS words=10 payload-bits=82' "$TMP/packed-boundaries.stderr"; then
    echo "ПОМИЛКА: слова вирівнюються або повтори споживають додаткові біти" >&2
    cat "$TMP/packed-boundaries.stderr" >&2
    exit 1
  fi
  echo "УСПІХ: BITS 0 = 1 біт; 10 унікальних слів займають рівно 82 біти"
elif [[ "${MCCARTHY_REQUIRE_BITWORD_STATS:-0}" == "1" ]]; then
  echo "ПОМИЛКА: обов'язкову перевірку фізичного пакування не скомпільовано" >&2
  exit 1
else
  echo "ПРИМІТКА: облік payload пропущено для готового виконуваного файла без тестового лічильника"
fi

# BITS must survive evaluator argument binding and environment lookup.
cat > "$TMP/runtime-pass-through.lisp" <<'SOURCE'
(DEFINE ID (LABEL ID (LAMBDA (X) X)))
(ID (BITS 0))
(ID (BITS 1))
(ID (BITS 0001))
(EQ (ID (BITS 0001)) (BITS 0001))
(EQ (ID (BITS 0001)) (BITS 001))
(EQ (ID (BITS 0)) 0)
(EQ (ID (BITS 1)) 1)
SOURCE
cat > "$TMP/runtime-pass-through.expected" <<'EXPECTED'
0
1
0001
T
NIL
NIL
NIL
EXPECTED
status=0
(cd "$ROOT" && "$kernel" "$TMP/runtime-pass-through.lisp" > "$TMP/runtime-pass-through.actual" 2> "$TMP/runtime-pass-through.stderr") || status=$?
if [[ "$status" -ne 0 ]] || ! cmp -s "$TMP/runtime-pass-through.expected" "$TMP/runtime-pass-through.actual"; then
  echo "ПОМИЛКА: BITS змінив тип або ширину під час передавання через функцію" >&2
  cat "$TMP/runtime-pass-through.actual" "$TMP/runtime-pass-through.stderr" >&2
  exit 1
fi

# Redirected stdout is deliberately text: it must preserve every bit character and zero.
cat > "$TMP/text-output-source.lisp" <<'SOURCE'
(BITS 0)
(BITS 1)
(BITS 010)
(BITS 00101)
(BITS 0)
(BITS 010)
SOURCE
cat > "$TMP/text-output.expected" <<'EXPECTED'
0
1
010
00101
0
010
EXPECTED
status=0
(cd "$ROOT" && "$kernel" "$TMP/text-output-source.lisp" > "$TMP/text-output.actual" 2> "$TMP/text-output.stderr") || status=$?
tr -d '\r' < "$TMP/text-output.actual" > "$TMP/text-output.normalized"
if [[ "$status" -ne 0 ]] || ! cmp -s "$TMP/text-output.expected" "$TMP/text-output.normalized"; then
  echo "ПОМИЛКА: текстовий файл змінив ширину або початкові нулі BITS" >&2
  cat "$TMP/text-output.actual" "$TMP/text-output.stderr" >&2
  exit 1
fi

# Binary export is separate from readable stdout and records exact payload length.
cat > "$TMP/binary-export-source.lisp" <<'SOURCE'
(BITS 0)
(BITS 1)
(BITS 010)
(BITS 00101)
(BITS 0)
(BITS 010)
SOURCE
bits_export_path="$TMP/binary-export.actual.bin"
bits_export_bad_path="$TMP/no-such-directory/bits.bin"
if command -v cygpath >/dev/null 2>&1; then
  bits_export_path="$(cygpath -w "$bits_export_path")"
  bits_export_bad_path="$(cygpath -w "$bits_export_bad_path")"
fi
printf 'MBITSv1\0' > "$TMP/binary-export.expected.bin"
# Header: four unique words and ten exact payload bits, both u64 little-endian.
printf '\004\000\000\000\000\000\000\000' >> "$TMP/binary-export.expected.bin"
printf '\012\000\000\000\000\000\000\000' >> "$TMP/binary-export.expected.bin"
# Width table: 1, 1, 3, 5 bits.
printf '\001\000\000\000\000\000\000\000' >> "$TMP/binary-export.expected.bin"
printf '\001\000\000\000\000\000\000\000' >> "$TMP/binary-export.expected.bin"
printf '\003\000\000\000\000\000\000\000' >> "$TMP/binary-export.expected.bin"
printf '\005\000\000\000\000\000\000\000' >> "$TMP/binary-export.expected.bin"
# Concatenated payload 0101000101 -> 0x51 0x40; only 10 bits are valid.
printf '\121\100' >> "$TMP/binary-export.expected.bin"
status=0
(cd "$ROOT" && MCCARTHY_BITS_FILE="$bits_export_path" "$kernel" "$TMP/binary-export-source.lisp" > "$TMP/binary-export.actual" 2> "$TMP/binary-export.stderr") || status=$?
tr -d '\r' < "$TMP/binary-export.actual" > "$TMP/binary-export.normalized"
if [[ "$status" -ne 0 ]] || ! cmp -s "$TMP/text-output.expected" "$TMP/binary-export.normalized"; then
  echo "ПОМИЛКА: текстова проєкція змінилася під час бінарного експорту" >&2
  cat "$TMP/binary-export.actual" "$TMP/binary-export.stderr" >&2
  exit 1
fi
if ! cmp -s "$TMP/binary-export.expected.bin" "$TMP/binary-export.actual.bin"; then
  echo "ПОМИЛКА: бінарний файл змінив payload, довжину або межі слів" >&2
  echo "очікувані байти:" >&2
  od -An -tx1 "$TMP/binary-export.expected.bin" >&2
  echo "фактичні байти:" >&2
  od -An -tx1 "$TMP/binary-export.actual.bin" >&2
  exit 1
fi


# Відновлення snapshot у новому процесі без повторного введення BITS.
# Порожня програма доводить, що таблиця та payload прочитані саме з файла.
: > "$TMP/roundtrip-empty.lisp"
roundtrip_path="$TMP/roundtrip.actual.mbits"
if command -v cygpath >/dev/null 2>&1; then
  roundtrip_path="$(cygpath -w "$roundtrip_path")"
fi
status=0
(cd "$ROOT" && MCCARTHY_BITS_LOAD_FILE="$bits_export_path" MCCARTHY_BITS_FILE="$roundtrip_path" MCCARTHY_TEST_BITWORD_STATS=1 "$kernel" "$TMP/roundtrip-empty.lisp" > "$TMP/roundtrip-empty.stdout" 2> "$TMP/roundtrip-empty.stderr") || status=$?
if [[ "$status" -ne 0 ]] || [[ -s "$TMP/roundtrip-empty.stdout" ]] || ! cmp -s "$TMP/binary-export.actual.bin" "$TMP/roundtrip.actual.mbits"; then
  echo "ПОМИЛКА: snapshot не відновився ідентично в новому процесі" >&2
  cat "$TMP/roundtrip-empty.stdout" "$TMP/roundtrip-empty.stderr" >&2
  exit 1
fi
if [[ "$storage_stats_enabled" == "1" ]] && ! grep -Fxq 'BITS-STATS words=4 payload-bits=10' "$TMP/roundtrip-empty.stderr"; then
  echo "ПОМИЛКА: після відновлення таблиця BITS має іншу кількість слів або бітів" >&2
  cat "$TMP/roundtrip-empty.stderr" >&2
  exit 1
fi

# Перевірка порожнього, але коректного знімка.
printf 'MBITSv1\0' > "$TMP/empty-snapshot.expected.mbits"
printf '\000\000\000\000\000\000\000\000' >> "$TMP/empty-snapshot.expected.mbits"
printf '\000\000\000\000\000\000\000\000' >> "$TMP/empty-snapshot.expected.mbits"
empty_load_path="$TMP/empty-snapshot.expected.mbits"
empty_export_path="$TMP/empty-snapshot.actual.mbits"
if command -v cygpath >/dev/null 2>&1; then
  empty_load_path="$(cygpath -w "$empty_load_path")"
  empty_export_path="$(cygpath -w "$empty_export_path")"
fi
status=0
(cd "$ROOT" && MCCARTHY_BITS_LOAD_FILE="$empty_load_path" MCCARTHY_BITS_FILE="$empty_export_path" "$kernel" "$TMP/roundtrip-empty.lisp" > "$TMP/empty-snapshot.stdout" 2> "$TMP/empty-snapshot.stderr") || status=$?
if [[ "$status" -ne 0 ]] || ! cmp -s "$TMP/empty-snapshot.expected.mbits" "$TMP/empty-snapshot.actual.mbits"; then
  echo "ПОМИЛКА: порожній snapshot не проходить відновлення" >&2
  cat "$TMP/empty-snapshot.stdout" "$TMP/empty-snapshot.stderr" >&2
  exit 1
fi

# Значення зі знімка доступні читачеві та не дублюються повторним intern.
cat > "$TMP/roundtrip-values.lisp" <<'SOURCE'
(BITS 0)
(BITS 1)
(BITS 010)
(BITS 00101)
SOURCE
printf '0\n1\n010\n00101\n' > "$TMP/roundtrip-values.expected"
status=0
(cd "$ROOT" && MCCARTHY_BITS_LOAD_FILE="$bits_export_path" MCCARTHY_BITS_FILE="$roundtrip_path" MCCARTHY_TEST_BITWORD_STATS=1 "$kernel" "$TMP/roundtrip-values.lisp" > "$TMP/roundtrip-values.actual" 2> "$TMP/roundtrip-values.stderr") || status=$?
tr -d '\r' < "$TMP/roundtrip-values.actual" > "$TMP/roundtrip-values.normalized"
if [[ "$status" -ne 0 ]] || ! cmp -s "$TMP/roundtrip-values.expected" "$TMP/roundtrip-values.normalized" || ! cmp -s "$TMP/binary-export.actual.bin" "$TMP/roundtrip.actual.mbits"; then
  echo "ПОМИЛКА: відновлені BITS не доступні в runtime або змінили файл" >&2
  cat "$TMP/roundtrip-values.actual" "$TMP/roundtrip-values.stderr" >&2
  exit 1
fi
if [[ "$storage_stats_enabled" == "1" ]] && ! grep -Fxq 'BITS-STATS words=4 payload-bits=10' "$TMP/roundtrip-values.stderr"; then
  echo "ПОМИЛКА: читання відновлених BITS створило дублікати" >&2
  cat "$TMP/roundtrip-values.stderr" >&2
  exit 1
fi
echo "УСПІХ: .mbits відновлює таблицю, точний payload і доступність BITS у новому процесі"

# Некоректні знімки відхиляються до обробки програми.
assert_bits_load_error() {
  local fixture="$1"
  local expected_kind="$2"
  local fixture_path="$fixture"
  if command -v cygpath >/dev/null 2>&1; then
    fixture_path="$(cygpath -w "$fixture_path")"
  fi
  local status=0
  (cd "$ROOT" && MCCARTHY_BITS_LOAD_FILE="$fixture_path" "$kernel" "$TMP/roundtrip-empty.lisp" > "$TMP/load-error.stdout" 2> "$TMP/load-error.stderr") || status=$?
  if [[ "$status" -ne 3 ]] || ! grep -Fxq "CONDITION kind=$expected_kind" "$TMP/load-error.stderr"; then
    echo "ПОМИЛКА: знімок $fixture не відхилено як $expected_kind" >&2
    cat "$TMP/load-error.stdout" "$TMP/load-error.stderr" >&2
    exit 1
  fi
}
bad_load_path="$TMP/no-such-directory/missing.mbits"
if command -v cygpath >/dev/null 2>&1; then
  bad_load_path="$(cygpath -w "$bad_load_path")"
fi
status=0
(cd "$ROOT" && MCCARTHY_BITS_LOAD_FILE="$bad_load_path" "$kernel" "$TMP/roundtrip-empty.lisp" > "$TMP/load-open.stdout" 2> "$TMP/load-open.stderr") || status=$?
if [[ "$status" -ne 3 ]] || ! grep -Fxq 'CONDITION kind=BITS-FILE-OPEN' "$TMP/load-open.stderr"; then
  echo "ПОМИЛКА: відсутній файл знімка не відхилено як BITS-FILE-OPEN" >&2
  cat "$TMP/load-open.stdout" "$TMP/load-open.stderr" >&2
  exit 1
fi

printf 'BADBITS1' > "$TMP/load-bad-magic.mbits"
assert_bits_load_error "$TMP/load-bad-magic.mbits" BITS-FILE-FORMAT
printf 'MBITSv1\0' > "$TMP/load-truncated-header.mbits"
assert_bits_load_error "$TMP/load-truncated-header.mbits" BITS-FILE-READ
printf 'MBITSv1\0' > "$TMP/load-truncated-payload.mbits"
printf '\001\000\000\000\000\000\000\000' >> "$TMP/load-truncated-payload.mbits"
printf '\001\000\000\000\000\000\000\000' >> "$TMP/load-truncated-payload.mbits"
printf '\001\000\000\000\000\000\000\000' >> "$TMP/load-truncated-payload.mbits"
assert_bits_load_error "$TMP/load-truncated-payload.mbits" BITS-FILE-READ
printf 'MBITSv1\0' > "$TMP/load-width-mismatch.mbits"
printf '\001\000\000\000\000\000\000\000' >> "$TMP/load-width-mismatch.mbits"
printf '\001\000\000\000\000\000\000\000' >> "$TMP/load-width-mismatch.mbits"
printf '\002\000\000\000\000\000\000\000' >> "$TMP/load-width-mismatch.mbits"
printf '\000' >> "$TMP/load-width-mismatch.mbits"
assert_bits_load_error "$TMP/load-width-mismatch.mbits" BITS-FILE-FORMAT
printf 'MBITSv1\0' > "$TMP/load-nonzero-padding.mbits"
printf '\001\000\000\000\000\000\000\000' >> "$TMP/load-nonzero-padding.mbits"
printf '\001\000\000\000\000\000\000\000' >> "$TMP/load-nonzero-padding.mbits"
printf '\001\000\000\000\000\000\000\000' >> "$TMP/load-nonzero-padding.mbits"
printf '\001' >> "$TMP/load-nonzero-padding.mbits"
assert_bits_load_error "$TMP/load-nonzero-padding.mbits" BITS-FILE-FORMAT
cp "$TMP/binary-export.actual.bin" "$TMP/load-trailing-data.mbits"
printf 'X' >> "$TMP/load-trailing-data.mbits"
assert_bits_load_error "$TMP/load-trailing-data.mbits" BITS-FILE-FORMAT
echo "УСПІХ: пошкоджені, обрізані та неканонічні .mbits відхиляються"

# Вісім унікальних трьохбітних слів мають починатися з кожного зміщення 0..7.
cat > "$TMP/all-offsets.lisp" <<'SOURCE'
(BITS 001)
(BITS 010)
(BITS 011)
(BITS 100)
(BITS 101)
(BITS 110)
(BITS 111)
(BITS 000)
SOURCE
cat > "$TMP/all-offsets.expected" <<'EXPECTED'
001
010
011
100
101
110
111
000
EXPECTED
printf 'MBITSv1\0' > "$TMP/all-offsets.expected.bin"
printf '\010\000\000\000\000\000\000\000' >> "$TMP/all-offsets.expected.bin"
printf '\030\000\000\000\000\000\000\000' >> "$TMP/all-offsets.expected.bin"
for _ in 1 2 3 4 5 6 7 8; do
  printf '\003\000\000\000\000\000\000\000' >> "$TMP/all-offsets.expected.bin"
done
printf '\051\313\270' >> "$TMP/all-offsets.expected.bin"
status=0
all_offsets_path="$TMP/all-offsets.actual.bin"
if command -v cygpath >/dev/null 2>&1; then
  all_offsets_path="$(cygpath -w "$all_offsets_path")"
fi
(cd "$ROOT" && MCCARTHY_TEST_BITWORD_STATS=1 MCCARTHY_BITS_FILE="$all_offsets_path" "$kernel" "$TMP/all-offsets.lisp" > "$TMP/all-offsets.actual" 2> "$TMP/all-offsets.stderr") || status=$?
tr -d '\r' < "$TMP/all-offsets.actual" > "$TMP/all-offsets.normalized"
if [[ "$status" -ne 0 ]] || ! cmp -s "$TMP/all-offsets.expected" "$TMP/all-offsets.normalized"; then
  echo "ПОМИЛКА: BITS змінився на одному з восьми початкових bit-offset" >&2
  cat "$TMP/all-offsets.actual" "$TMP/all-offsets.stderr" >&2
  exit 1
fi
if ! cmp -s "$TMP/all-offsets.expected.bin" "$TMP/all-offsets.actual.bin"; then
  echo "ПОМИЛКА: бінарні байти не відповідають неперервному 24-бітному потоку" >&2
  od -An -tx1 "$TMP/all-offsets.actual.bin" >&2
  exit 1
fi
if [[ "$storage_stats_enabled" == "1" ]] && ! grep -Fxq 'BITS-STATS words=8 payload-bits=24' "$TMP/all-offsets.stderr"; then
  echo "ПОМИЛКА: вісім 3-бітних слів не займають рівно 24 біти" >&2
  cat "$TMP/all-offsets.stderr" >&2
  exit 1
fi

# Повторне завантаження має зберегти всі вісім початкових зміщень.
all_offsets_roundtrip_path="$TMP/all-offsets-roundtrip.actual.mbits"
if command -v cygpath >/dev/null 2>&1; then
  all_offsets_roundtrip_path="$(cygpath -w "$all_offsets_roundtrip_path")"
fi
status=0
(cd "$ROOT" && MCCARTHY_BITS_LOAD_FILE="$all_offsets_path" MCCARTHY_BITS_FILE="$all_offsets_roundtrip_path" MCCARTHY_TEST_BITWORD_STATS=1 "$kernel" "$TMP/roundtrip-empty.lisp" > "$TMP/all-offsets-roundtrip.stdout" 2> "$TMP/all-offsets-roundtrip.stderr") || status=$?
if [[ "$status" -ne 0 ]] || ! cmp -s "$TMP/all-offsets.expected.bin" "$TMP/all-offsets-roundtrip.actual.mbits"; then
  echo "ПОМИЛКА: round-trip усіх восьми bit-offset змінив snapshot" >&2
  cat "$TMP/all-offsets-roundtrip.stdout" "$TMP/all-offsets-roundtrip.stderr" >&2
  exit 1
fi
if [[ "$storage_stats_enabled" == "1" ]] && ! grep -Fxq 'BITS-STATS words=8 payload-bits=24' "$TMP/all-offsets-roundtrip.stderr"; then
  echo "ПОМИЛКА: після відновлення всіх зміщень очікуються 8 слів і рівно 24 біти" >&2
  cat "$TMP/all-offsets-roundtrip.stderr" >&2
  exit 1
fi
echo "УСПІХ: новий процес відновив усі вісім зміщень і рівно 24 payload-біти"

# An inaccessible path must fail closed, not silently skip the binary export.
printf '(BITS 0)\n' > "$TMP/export-open.lisp"
status=0
(cd "$ROOT" && MCCARTHY_BITS_FILE="$bits_export_bad_path" "$kernel" "$TMP/export-open.lisp" > "$TMP/export-open.stdout" 2> "$TMP/export-open.stderr") || status=$?
if [[ "$status" -ne 3 ]] || ! grep -Fxq 'CONDITION kind=BITS-FILE-OPEN' "$TMP/export-open.stderr"; then
  echo "ПОМИЛКА: помилку відкриття бінарного файла не виявлено" >&2
  cat "$TMP/export-open.stdout" "$TMP/export-open.stderr" >&2
  exit 1
fi

# /dev/full успішно відкривається, але відхиляє запис із ENOSPC.
# Перевіряємо, що помилка знімка не маскується під успішний експорт.
if [[ "$(uname -s)" == "Linux" && -e /dev/full ]]; then
  status=0
  (cd "$ROOT" && MCCARTHY_BITS_FILE=/dev/full "$kernel" "$TMP/export-open.lisp" > "$TMP/export-write.stdout" 2> "$TMP/export-write.stderr") || status=$?
  if [[ "$status" -ne 3 ]] || ! grep -Fxq 'CONDITION kind=BITS-FILE-WRITE' "$TMP/export-write.stderr"; then
    echo "ПОМИЛКА: помилку запису бінарного файла не виявлено" >&2
    cat "$TMP/export-write.stdout" "$TMP/export-write.stderr" >&2
    exit 1
  fi
  echo "УСПІХ: помилка запису бінарного знімка завершується BITS-FILE-WRITE"
else
  echo "ПРИМІТКА: перевірку BITS-FILE-WRITE пропущено — потрібен Linux із /dev/full"
fi

echo "УСПІХ: runtime, текстовий і бінарний файловий вивід зберігають точну ширину payload"
