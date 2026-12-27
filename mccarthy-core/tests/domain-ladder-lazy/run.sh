#!/usr/bin/env bash
# Доводить належність означень своїм доменам і відкладене підключення в ядрі Маккарті.
# Вхідні файли без розширення використовують шлях двійкових слів D3.
# D1–D3 мають працювати без таблиць доменів; виклик D4 мусить завантажити власну таблицю D4.
# Для D4 має вистачати лише його теки, навіть коли D5–D11 відсутні.
set -euo pipefail

cd "$(dirname "$0")"
TEST_DIR="$PWD"
ROOT="$(cd ../.. && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT

kernel="${KERNEL:-}"
if [[ -z "$kernel" ]]; then
  kernel="$TMP/mccarthy-kernel"
  bash "$ROOT/linux/build.sh" "$kernel"
fi
if [[ ! -f "$kernel" ]]; then
  echo "ПОМИЛКА: виконуваний файл ядра не знайдено: $kernel" >&2
  exit 2
fi

EMPTY="$TMP/no-domain-tables"
D4_ONLY="$TMP/d4-only"
D5_ONLY="$TMP/d5-only"
D6_ONLY="$TMP/d6-only"
D8_PREFIX="$TMP/d8-prefix"
D8_SEARCH="$TMP/d8-search"
D9_ONLY="$TMP/d9-only"
D10_ONLY="$TMP/d10-only"
D11_PREFIX="$TMP/d11-prefix"
D11_SEARCH="$TMP/d11-search"
D8_WORD_ONLY="$TMP/d8-word-only"
mkdir -p "$EMPTY" "$D4_ONLY" "$D5_ONLY" "$D6_ONLY" "$D8_PREFIX" "$D8_SEARCH" "$D9_ONLY" "$D10_ONLY" "$D11_PREFIX" "$D11_SEARCH" "$D8_WORD_ONLY"

run_and_compare() {
  local label="$1" tables="$2" source="$3" expected_file="$4"
  local actual expected status
  status=0
  actual="$(cd "$ROOT" && SENS_TABLES="$tables" timeout 15 "$kernel" "$source" 2>&1)" || status=$?
  if [[ "$status" -ne 0 ]]; then
    echo "ПОМИЛКА $label: ядро повернуло код $status" >&2
    printf '%s\n' "$actual" >&2
    return 1
  fi
  expected="$(cat "$expected_file")"
  if [[ "$actual" != "$expected" ]]; then
    echo "ПОМИЛКА $label" >&2
    printf 'очікувалося: [%s]\nотримано:    [%s]\n' "$expected" "$actual" >&2
    return 1
  fi
  echo "УСПІХ: $label"
}

# Початкове ядро не повинне відкривати жодної таблиці доменів для програми D1–D3.
run_and_compare "D1–D3 працюють без таблиць доменів" "$EMPTY" \
  "$TEST_DIR/d1-d3-no-tables" "$TEST_DIR/d1-d3-no-tables.expected"

# D9:110110110 (BINARY) і D4:0110 — точні слова-значення, не виклики.
# Обидва слова передаються як аргументи CONS: ширина й початкові нулі
# мають зберегтися, а таблиці D4/D9 не повинні підключатися.
run_and_compare "D9 BINARY та D4 слово зберігаються як дані без таблиць" "$EMPTY" \
  "$TEST_DIR/binary-word-values" "$TEST_DIR/binary-word-values.expected"

# D4:1001 — селектор із таблиці. Без таблиці D4 ядро мусить
# зупинитися на межі запитаного домену, а не підставляти інше означення.
set +e
missing_output="$(cd "$ROOT" && SENS_TABLES="$EMPTY" timeout 15 "$kernel" \
  "$TEST_DIR/d4-cadr" 2>&1)"
missing_status=$?
set -e
if [[ "$missing_status" -ne 3 ]] || \
   [[ "$missing_output" != *"Д3: таблиця домену не відкривається"* ]]; then
  echo "ПОМИЛКА: немає запитаної таблиці D4; код=$missing_status" >&2
  printf '%s\n' "$missing_output" >&2
  exit 1
fi
echo "УСПІХ: відсутність запитаної таблиці D4 виявлено явно"

# Подаємо лише таблицю означень D4 та її індекс слів. Файлів D5–D11
# немає: цей виклик мусить отримати cadr із власної таблиці D4.
cp "$ROOT/domains/d4" "$D4_ONLY/d4"
cp "$ROOT/domains/d4-слова" "$D4_ONLY/d4-слова"

run_and_compare "означення D4 виконується лише з таблицею D4" "$D4_ONLY" \
  "$TEST_DIR/d4-cadr" "$TEST_DIR/d4-cadr.expected"

# Два виклики в одному процесі перевіряють кеш завантажених доменів:
# D4 підключається під час першого виклику, а другий використовує його з кешу.
# d3_run обчислює обидві форми, але друкує лише останній результат верхнього рівня.
run_and_compare "повторний виклик D4 використовує вже завантажене означення" "$D4_ONLY" \
  "$TEST_DIR/d4-cadr-repeat" "$TEST_DIR/d4-cadr-repeat.expected"

# D5:01100 — селектор CDDAR, означений у таблиці (українська назва: решта-двох-перших).
# Його тіло складене лише з операцій «перше» та «решта» домену D3, тому окрема тека D5
# доводить, що D5 завантажується й виконується без D4, D6 та наступних таблиць.
set +e
missing_d5_output="$(cd "$ROOT" && SENS_TABLES="$EMPTY" timeout 15 "$kernel" \
  "$TEST_DIR/d5-cddar" 2>&1)"
missing_d5_status=$?
set -e
if [[ "$missing_d5_status" -ne 3 ]] || \
   [[ "$missing_d5_output" != *"Д3: таблиця домену не відкривається"* ]]; then
  echo "ПОМИЛКА: немає запитаної таблиці D5; код=$missing_d5_status" >&2
  printf '%s\n' "$missing_d5_output" >&2
  exit 1
fi
echo "УСПІХ: відсутність запитаної таблиці D5 виявлено явно"

cp "$ROOT/domains/d5" "$D5_ONLY/d5"
cp "$ROOT/domains/d5-слова" "$D5_ONLY/d5-слова"

run_and_compare "означення D5 виконується лише з таблицею D5" "$D5_ONLY" \
  "$TEST_DIR/d5-cddar" "$TEST_DIR/d5-cddar.expected"

run_and_compare "повторний виклик D5 використовує вже завантажене означення" "$D5_ONLY" \
  "$TEST_DIR/d5-cddar-repeat" "$TEST_DIR/d5-cddar-repeat.expected"

# D6:011000 — селектор CDAAAR, означений у таблиці
# (українська назва: решта-перше-перше-перше). Його тіло також використовує лише D3.
set +e
missing_d6_output="$(cd "$ROOT" && SENS_TABLES="$EMPTY" timeout 15 "$kernel" \
  "$TEST_DIR/d6-cdaaar" 2>&1)"
missing_d6_status=$?
set -e
if [[ "$missing_d6_status" -ne 3 ]] || \
   [[ "$missing_d6_output" != *"Д3: таблиця домену не відкривається"* ]]; then
  echo "ПОМИЛКА: немає запитаної таблиці D6; код=$missing_d6_status" >&2
  printf '%s\n' "$missing_d6_output" >&2
  exit 1
fi
echo "УСПІХ: відсутність запитаної таблиці D6 виявлено явно"

cp "$ROOT/domains/d6" "$D6_ONLY/d6"
cp "$ROOT/domains/d6-слова" "$D6_ONLY/d6-слова"

run_and_compare "означення D6 виконується лише з таблицею D6" "$D6_ONLY" \
  "$TEST_DIR/d6-cdaaar" "$TEST_DIR/d6-cdaaar.expected"

run_and_compare "повторний виклик D6 використовує вже завантажене означення" "$D6_ONLY" \
  "$TEST_DIR/d6-cdaaar-repeat" "$TEST_DIR/d6-cdaaar-repeat.expected"

# Селектор CDAAAAAR домену D8 знаходиться через пошук за назвою.
# Пошук назви послідовно переглядає D4, D5, D6 і D8; додаємо попередні
# таблиці, щоб пошук дійшов до D8, але для негативної перевірки не додаємо D8.
for tables in "$D8_PREFIX" "$D8_SEARCH"; do
  cp "$ROOT/domains/d4" "$tables/d4"
  cp "$ROOT/domains/d4-слова" "$tables/d4-слова"
  cp "$ROOT/domains/d5" "$tables/d5"
  cp "$ROOT/domains/d5-слова" "$tables/d5-слова"
  cp "$ROOT/domains/d6" "$tables/d6"
  cp "$ROOT/domains/d6-слова" "$tables/d6-слова"
done

set +e
missing_d8_output="$(cd "$ROOT" && SENS_TABLES="$D8_PREFIX" timeout 15 "$kernel" \
  "$TEST_DIR/d8-name-cdaaaaar" 2>&1)"
missing_d8_status=$?
set -e
if [[ "$missing_d8_status" -ne 3 ]] || \
   [[ "$missing_d8_output" != *"Д3: таблиця домену не відкривається"* ]]; then
  echo "ПОМИЛКА: таблиці D8 немає після пошуку в D4–D6; код=$missing_d8_status" >&2
  printf '%s\n' "$missing_d8_output" >&2
  exit 1
fi
echo "УСПІХ: відсутність таблиці D8 виявлено після пошуку в D4–D6"

cp "$ROOT/domains/d8" "$D8_SEARCH/d8"
cp "$ROOT/domains/d8-слова" "$D8_SEARCH/d8-слова"

run_and_compare "назву D8 знайдено після пошуку в D4–D6, означення виконано з таблиці D8" "$D8_SEARCH" \
  "$TEST_DIR/d8-name-cdaaaaar" "$TEST_DIR/d8-name-cdaaaaar.expected"

run_and_compare "повторний виклик D8 за назвою використовує вже завантажене означення" "$D8_SEARCH" \
  "$TEST_DIR/d8-name-cdaaaaar-repeat" "$TEST_DIR/d8-name-cdaaaaar-repeat.expected"

# D8:01100000 — координата похідного селектора, а не пряме числове слово для виклику.
# Викликуване означення знаходиться за назвою D7 в індексі d8-слова.
# Коли обидва файли D8 наявні, числовий виклик мусить завершитися помилкою
# невизначеного імені, а не відсутньої таблиці; це захищає маршрут за назвою.
cp "$ROOT/domains/d8" "$D8_WORD_ONLY/d8"
cp "$ROOT/domains/d8-слова" "$D8_WORD_ONLY/d8-слова"
set +e
direct_d8_output="$(cd "$ROOT" && SENS_TABLES="$D8_WORD_ONLY" timeout 15 "$kernel" \
  "$TEST_DIR/d8-direct-cdaaaaar" 2>&1)"
direct_d8_status=$?
set -e
if [[ "$direct_d8_status" -ne 3 ]] || \
   [[ "$direct_d8_output" != *"Помилка: ім'я або слово без означення"* ]]; then
  echo "ПОМИЛКА: похідний селектор D8 не може бути прямим числовим словом; код=$direct_d8_status" >&2
  printf '%s\n' "$direct_d8_output" >&2
  exit 1
fi
echo "УСПІХ: похідний селектор D8 викликається за назвою, а не числовим словом"

# D9:011000000 — числове слово домену в індексі d9-слова; виклик слова завантажує D9 напряму.
set +e
missing_d9_output="$(cd "$ROOT" && SENS_TABLES="$EMPTY" timeout 15 "$kernel" \
  "$TEST_DIR/d9-cdaaaaaar" 2>&1)"
missing_d9_status=$?
set -e
if [[ "$missing_d9_status" -ne 3 ]] || \
   [[ "$missing_d9_output" != *"Д3: таблиця домену не відкривається"* ]]; then
  echo "ПОМИЛКА: немає запитаної таблиці D9; код=$missing_d9_status" >&2
  printf '%s\n' "$missing_d9_output" >&2
  exit 1
fi
echo "УСПІХ: відсутність запитаної таблиці D9 виявлено явно"

cp "$ROOT/domains/d9" "$D9_ONLY/d9"
cp "$ROOT/domains/d9-слова" "$D9_ONLY/d9-слова"

run_and_compare "означення D9 виконується лише з таблицею D9" "$D9_ONLY" \
  "$TEST_DIR/d9-cdaaaaaar" "$TEST_DIR/d9-cdaaaaaar.expected"

run_and_compare "повторний числовий виклик D9 використовує вже завантажене означення" "$D9_ONLY" \
  "$TEST_DIR/d9-cdaaaaaar-repeat" "$TEST_DIR/d9-cdaaaaaar-repeat.expected"

# D10:0110000000 — числове слово домену в індексі d10-слова; D10 завантажується незалежно.
set +e
missing_d10_output="$(cd "$ROOT" && SENS_TABLES="$EMPTY" timeout 15 "$kernel" \
  "$TEST_DIR/d10-cdaaaaaaar" 2>&1)"
missing_d10_status=$?
set -e
if [[ "$missing_d10_status" -ne 3 ]] || \
   [[ "$missing_d10_output" != *"Д3: таблиця домену не відкривається"* ]]; then
  echo "ПОМИЛКА: немає запитаної таблиці D10; код=$missing_d10_status" >&2
  printf '%s\n' "$missing_d10_output" >&2
  exit 1
fi
echo "УСПІХ: відсутність запитаної таблиці D10 виявлено явно"

cp "$ROOT/domains/d10" "$D10_ONLY/d10"
cp "$ROOT/domains/d10-слова" "$D10_ONLY/d10-слова"

run_and_compare "означення D10 виконується лише з таблицею D10" "$D10_ONLY" \
  "$TEST_DIR/d10-cdaaaaaaar" "$TEST_DIR/d10-cdaaaaaaar.expected"

run_and_compare "повторний числовий виклик D10 використовує вже завантажене означення" "$D10_ONLY" \
  "$TEST_DIR/d10-cdaaaaaaar-repeat" "$TEST_DIR/d10-cdaaaaaaar-repeat.expected"

# D11 не має окремого індексу слів: пошук за назвою доходить до нього після D4/D5/D6/D8.
for tables in "$D11_PREFIX" "$D11_SEARCH"; do
  cp "$ROOT/domains/d4" "$tables/d4"
  cp "$ROOT/domains/d4-слова" "$tables/d4-слова"
  cp "$ROOT/domains/d5" "$tables/d5"
  cp "$ROOT/domains/d5-слова" "$tables/d5-слова"
  cp "$ROOT/domains/d6" "$tables/d6"
  cp "$ROOT/domains/d6-слова" "$tables/d6-слова"
  cp "$ROOT/domains/d8" "$tables/d8"
  cp "$ROOT/domains/d8-слова" "$tables/d8-слова"
done

set +e
missing_d11_output="$(cd "$ROOT" && SENS_TABLES="$D11_PREFIX" timeout 15 "$kernel" \
  "$TEST_DIR/d11-name-cdaaaaaaaar" 2>&1)"
missing_d11_status=$?
set -e
if [[ "$missing_d11_status" -ne 3 ]] || \
   [[ "$missing_d11_output" != *"Д3: таблиця домену не відкривається"* ]]; then
  echo "ПОМИЛКА: таблиці D11 немає після пошуку в D4–D6–D8; код=$missing_d11_status" >&2
  printf '%s\n' "$missing_d11_output" >&2
  exit 1
fi
echo "УСПІХ: відсутність таблиці D11 виявлено після пошуку в D4–D6–D8"

cp "$ROOT/domains/d11" "$D11_SEARCH/d11"

run_and_compare "назву D11 знайдено після пошуку в D4–D6–D8, означення виконано з таблиці D11" "$D11_SEARCH" \
  "$TEST_DIR/d11-name-cdaaaaaaaar" "$TEST_DIR/d11-name-cdaaaaaaaar.expected"

run_and_compare "повторний виклик D11 за назвою використовує вже завантажене означення" "$D11_SEARCH" \
  "$TEST_DIR/d11-name-cdaaaaaaaar-repeat" "$TEST_DIR/d11-name-cdaaaaaaaar-repeat.expected"

echo "Перевірки відкладеного підключення доменів: успішно 23, помилок 0"
