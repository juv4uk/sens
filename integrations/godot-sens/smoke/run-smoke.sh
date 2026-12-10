#!/usr/bin/env bash
# Перевірка GDExtension-моста в справжньому Godot 4.7.2.
#
# ЩО ДОВОДИТЬ
# -----------
#   1. Godot 4.7.2 запускається в цьому середовищі (headless).
#   2. Заголовок GDExtension генерується самим Godot.
#   3. C-розширення компілюється й завантажується рушієм.
#   4. Клас `SensSmokeNode` реєструється і ВУЗОЛ СТВОРЮЄТЬСЯ
#      (немає «Cannot get class» і немає підміни заглушкою).
#
# ЧОГО НЕ ДОВОДИТЬ
# ----------------
# Що SENS виконує програму. Тут немає `libsens_embed` і немає обчислювача.
# Це перевірка МЕХАНІЗМУ, а не мови.
#
# ЗБІЙ, ЯКИЙ БУЛО ВИПРАВЛЕНО
# ---------------------------
# Раніше процес падав з кодом 139. Причина: `create_instance_func` створював
# об'єкт СВОГО класу через classdb_construct_object2, а рушій знову заходив
# у create_instance_func — рекурсія до вичерпання стеку.
#
# Виправлено: створюється об'єкт БАТЬКІВСЬКОГО класу, далі
# object_set_instance зв'язує його з нашим екземпляром.
#
# Перевірено: код виходу 0, помилок рушія 0.
#
# ВИКОРИСТАННЯ
# ------------
#   ./smoke/run-smoke.sh [/шлях/до/godot]

set -u

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GODOT="${1:-${GODOT:-godot}}"

fail=0
note() { printf '  [%s] %s\n' "$1" "$2"; }

echo "GDExtension smoke · Godot × SENS"
echo

# 1. Godot є?
if ! command -v "$GODOT" >/dev/null 2>&1; then
    note "FAIL" "немає Godot у PATH (передайте перевірений бінарник аргументом)"
    exit 1
fi
version="$("$GODOT" --version 2>/dev/null | head -1)"
case "$version" in
    4.7.2*) note "OK" "Godot: $version" ;;
    *) note "FAIL" "очікували Godot 4.7.2, отримали: $version"; exit 1 ;;
esac

# 2. Заголовок GDExtension — із самого Godot, не зі стороннього джерела.
if [ ! -f "$HERE/gdextension_interface.h" ]; then
    ( cd "$HERE" && "$GODOT" --headless --dump-gdextension-interface \
        >/dev/null 2>&1 )
fi
if [ -f "$HERE/gdextension_interface.h" ]; then
    note "OK" "заголовок GDExtension згенеровано ($(wc -c <"$HERE/gdextension_interface.h") Б)"
else
    note "FAIL" "не вдалося згенерувати заголовок"
    exit 1
fi

# 3. Компіляція розширення.
CC_BIN=""
for candidate in "zig cc" "cc" "gcc" "clang"; do
    if command -v "${candidate%% *}" >/dev/null 2>&1; then
        CC_BIN="$candidate"
        break
    fi
done
if [ -z "$CC_BIN" ]; then
    note "FAIL" "немає C-компілятора для GDExtension smoke"
    exit 1
fi
if $CC_BIN -std=c11 -shared -fPIC -I"$HERE" \
        "$HERE/gdext_smoke.c" -o "$HERE/libsens_smoke.so" 2>/dev/null; then
    note "OK" "розширення скомпільовано ($(wc -c <"$HERE/libsens_smoke.so") Б)"
else
    note "FAIL" "розширення не компілюється"
    exit 1
fi

# 4. Імпорт: Godot має побачити .gdextension і створити extension_list.cfg.
GODOT_SILENCE_ROOT_WARNING=1 "$GODOT" --headless --path "$HERE/project" \
    --editor --quit >/dev/null 2>&1
if [ -f "$HERE/project/.godot/extension_list.cfg" ]; then
    note "OK" "рушій знайшов розширення (extension_list.cfg)"
else
    note "FAIL" "рушій не побачив .gdextension"
    fail=1
fi

# 4b. Критерій G1 №2: проєкт містить справжній `.sens`, і він валідний.
SENS_FILE="$HERE/project/probe.sens"
if [ -f "$SENS_FILE" ]; then
    note "OK" "проєкт містить .sens ($(wc -c <"$SENS_FILE") Б)"
else
    note "FAIL" "у проєкті немає .sens"
    fail=1
fi
LINT="$HERE/../../../tools/sens-lint.py"
if [ -f "$LINT" ] && command -v python3 >/dev/null 2>&1; then
    if python3 "$LINT" "$SENS_FILE" >/dev/null 2>&1; then
        note "OK" ".sens проходить лінтер (усі поверхні ратифіковані)"
    else
        note "FAIL" ".sens не проходить лінтер"
        fail=1
    fi
else
    note "FAIL" "немає обов'язкового tools/sens-lint.py або python3"
    fail=1
fi

# 5. Головна перевірка: вузол створюється без підміни заглушкою.
GODOT_SILENCE_ROOT_WARNING=1 "$GODOT" --headless --path "$HERE/project" \
    --quit-after 30 >/tmp/sens_smoke_run.log 2>&1
exit_code=$?

if grep -qi "Cannot get class 'SensSmokeNode'" /tmp/sens_smoke_run.log; then
    note "FAIL" "клас не зареєстровано"
    fail=1
elif grep -qi "cannot be created. A placeholder" /tmp/sens_smoke_run.log; then
    note "FAIL" "вузол підмінено заглушкою"
    fail=1
elif grep -qi "Attempt to register an extension class" /tmp/sens_smoke_run.log; then
    note "FAIL" "реєстрація класу відхилена"
    fail=1
elif ! grep -Fq "SENS_G0_NODE_INSTANCE_CREATED" /tmp/sens_smoke_run.log; then
    note "FAIL" "рушій не викликав create_instance_func для живого вузла"
    fail=1
elif grep -Eqi "ERROR:|SCRIPT ERROR:|Parse Error" /tmp/sens_smoke_run.log; then
    note "FAIL" "рушій повідомив про помилку під час завантаження/створення сцени"
    grep -Ei "ERROR:|SCRIPT ERROR:|Parse Error" /tmp/sens_smoke_run.log || true
    fail=1
else
    note "OK" "рушій викликав create_instance_func і створив живий SensSmokeNode"
fi

# 6. Код виходу мусить бути 0 — збій виправлено.
if [ "$exit_code" -eq 0 ]; then
    note "OK" "процес завершився чисто (код 0)"
else
    note "FAIL" "код виходу $exit_code — очікували 0"
    fail=1
fi

echo
if [ "$fail" -eq 0 ]; then
    echo "SMOKE: PASS — механізм GDExtension працює (мова SENS тут не виконується)"
else
    echo "SMOKE: FAIL"
fi
exit "$fail"
