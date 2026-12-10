#!/usr/bin/env bash
# Наскрізна перевірка G1: SENS ↔ Godot.
#
# ЩО РОБИТЬ
# ---------
# Проходить увесь шлях критеріїв G1 по кроках і ЗУПИНЯЄТЬСЯ на першому, який
# не вдалося перевірити. Кожен крок друкує PASS / FAIL / NOT_VERIFIED.
#
# ЧОМУ СКРИПТ, А НЕ ІНСТРУКЦІЯ
# -----------------------------
# Інструкція дозволяє пропустити крок і сказати «працює». Скрипт — ні:
# він або доводить крок, або явно каже, що доказу немає.
#
# ВИКОРИСТАННЯ
# ------------
#   ./scripts/verify-g1.sh
#
# Потрібно: cargo (для libsens_embed), zig або cc (для свідків),
#           scons + godot-cpp + godot (для кроків рушія).
# Відсутність інструмента не є помилкою — крок стає NOT_VERIFIED.

set -u

# Корінь РЕПОЗИТОРІЮ: скрипт лежить у integrations/godot-sens/scripts/.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
cd "$ROOT" || exit 1

PASS=0
FAIL=0
UNVERIFIED=0

pass() { printf '  [PASS]          %s\n' "$1"; PASS=$((PASS + 1)); }
fail() { printf '  [FAIL]          %s\n' "$1"; FAIL=$((FAIL + 1)); }
skip() { printf '  [NOT_VERIFIED]  %s\n         причина: %s\n' "$1" "$2"; UNVERIFIED=$((UNVERIFIED + 1)); }

echo "G1 · SENS ↔ Godot — наскрізна перевірка"
echo "HEAD: $(git rev-parse --short HEAD 2>/dev/null || echo '?')"
echo

# ---------------------------------------------------------------------------
echo "1. Межа капабіліті (не потребує ні Rust, ні Godot)"
# ---------------------------------------------------------------------------
# Вибір компілятора: КОМАНДА, а не одне слово.
# `zig c++` — два слова; перебирати `zig` і `c++` окремо не можна, бо
# голий `zig` без підкоманди друкує Usage і «успішно» падає.
CC_CPP=""
if command -v zig >/dev/null 2>&1; then
    CC_CPP="zig c++"
elif command -v g++ >/dev/null 2>&1; then
    CC_CPP="g++"
elif command -v clang++ >/dev/null 2>&1; then
    CC_CPP="clang++"
fi

if [ -z "$CC_CPP" ]; then
    skip "тест контракту капабіліті" "немає C++-компілятора (zig/g++/clang++)"
else
    if $CC_CPP -std=c++17 -I integrations/godot-sens/src \
        integrations/godot-sens/harness/capability_contract_test.cpp \
        integrations/godot-sens/src/capability_contract.cpp \
        -o /tmp/sens_godot_cap_test 2>/tmp/sens_godot_cap_build.log; then
        if /tmp/sens_godot_cap_test >/tmp/sens_godot_cap_run.log 2>&1; then
            pass "контракт капабіліті ($(grep -c '\[OK\]' /tmp/sens_godot_cap_run.log) перевірок)"
        else
            fail "контракт капабіліті — тест не пройшов"
            sed 's/^/         /' /tmp/sens_godot_cap_run.log | tail -5
        fi
    else
        fail "контракт капабіліті — не компілюється"
        sed 's/^/         /' /tmp/sens_godot_cap_build.log | head -5
    fi
fi

# ---------------------------------------------------------------------------
echo "2. Згода моста з ABI sens-embed"
# ---------------------------------------------------------------------------
CC_C=""
if command -v zig >/dev/null 2>&1; then
    CC_C="zig cc"
elif command -v gcc >/dev/null 2>&1; then
    CC_C="gcc"
elif command -v clang >/dev/null 2>&1; then
    CC_C="clang"
fi

if [ -z "$CC_C" ]; then
    skip "ABI-контракт" "немає C-компілятора"
else
    if $CC_C -std=c11 -I crates/sens-embed/include \
        -c integrations/godot-sens/harness/abi_contract_test.c \
        -o /tmp/sens_godot_abi.o 2>/tmp/sens_godot_abi.log; then
        pass "ABI-контракт компілюється проти sens_embed.h"
    else
        fail "ABI-контракт не компілюється — ABI змінився"
        sed 's/^/         /' /tmp/sens_godot_abi.log | head -5
    fi

    # Негативний контроль: підміна версії мусить зламати компіляцію.
    # Негативний контроль мусить довести, що впала САМЕ static assertion,
    # а не «файл не знайдено». Інакше відсутній файл зарахувався б як
    # робочий guard — хибний PASS.
    if sed 's/SENS_GODOT_EXPECTED_ABI 6u/SENS_GODOT_EXPECTED_ABI 5u/' \
        integrations/godot-sens/harness/abi_contract_test.c \
        > /tmp/sens_godot_neg.c 2>/dev/null; then
        if $CC_C -std=c11 -I crates/sens-embed/include -c /tmp/sens_godot_neg.c \
            -o /tmp/sens_godot_neg.o 2>/tmp/sens_godot_neg.log; then
            fail "негативний контроль ABI НЕ спрацював (guard не захищає)"
        elif grep -qi "static assertion\|static_assert\|Static assertion" \
            /tmp/sens_godot_neg.log; then
            pass "негативний контроль ABI спрацьовує (static assertion)"
        else
            fail "негативний контроль ABI впав не на assertion — перевірте вручну"
            sed 's/^/         /' /tmp/sens_godot_neg.log | head -3
        fi
    else
        fail "не вдалося створити /tmp/sens_godot_neg.c"
    fi
fi

# ---------------------------------------------------------------------------
echo "3. SENS runtime (потрібен cargo)"
# ---------------------------------------------------------------------------
if ! command -v cargo >/dev/null 2>&1; then
    skip "виконання .sens поза Godot" "немає cargo — libsens_embed не зібрати"
    skip "свідок parity" "немає cargo"
else
    if cargo build --locked --release -p sens-embed >/tmp/sens_godot_embed.log 2>&1; then
        pass "libsens_embed зібрано"

        if [ -z "$CC_CPP" ]; then
            skip "свідок parity" "немає C++-компілятора"
        elif $CC_CPP -std=c++17 -O2 \
            -I integrations/godot-sens/src -I crates/sens-embed/include \
            integrations/godot-sens/harness/parity_harness.cpp \
            integrations/godot-sens/src/capability_contract.cpp \
            target/release/libsens_embed.a -lpthread -ldl -lm \
            -o /tmp/sens_godot_parity 2>/tmp/sens_godot_parity_build.log; then
            if /tmp/sens_godot_parity \
                integrations/godot-sens/demo/player.sens \
                integrations/godot-sens/demo/forbidden.sens \
                >/tmp/sens_godot_parity_run.log 2>&1; then
                pass "свідок parity: та сама .sens поза Godot"
            else
                fail "свідок parity не пройшов"
                sed 's/^/         /' /tmp/sens_godot_parity_run.log | tail -8
            fi
        else
            fail "свідок parity не компілюється"
            sed 's/^/         /' /tmp/sens_godot_parity_build.log | head -5
        fi
    else
        fail "libsens_embed не зібрано"
        sed 's/^/         /' /tmp/sens_godot_embed.log | tail -5
    fi
fi

# ---------------------------------------------------------------------------
echo "4. Міст у Godot (потрібні scons, godot-cpp, godot)"
# ---------------------------------------------------------------------------
if ! command -v scons >/dev/null 2>&1; then
    skip "збірка моста" "немає scons"
elif [ ! -d godot-cpp ]; then
    skip "збірка моста" "немає godot-cpp (клонуйте godot-4.7.2-stable)"
elif [ ! -f target/release/libsens_embed.a ]; then
    skip "збірка моста" "немає libsens_embed.a"
else
    if (cd integrations/godot-sens && scons platform=linux target=template_debug \
        >/tmp/sens_godot_bridge.log 2>&1); then
        pass "міст зібрано"
    else
        fail "міст не зібрався"
        sed 's/^/         /' /tmp/sens_godot_bridge.log | tail -8
    fi
fi

if ! command -v godot >/dev/null 2>&1; then
    skip "виконання .sens у Godot" "немає godot"
else
    # Godot має завершитися сам: сцена не має нескінченного циклу.
    if godot --headless --path integrations/godot-sens/demo --quit-after 120 \
        >/tmp/sens_godot_godot.log 2>&1; then
        if grep -qi "error:" /tmp/sens_godot_godot.log; then
            fail "Godot показав помилку SENS"
            sed 's/^/         /' /tmp/sens_godot_godot.log | tail -8
        else
            pass "Godot запустив проєкт без помилок"
        fi
    else
        fail "Godot не зміг відкрити проєкт"
        sed 's/^/         /' /tmp/sens_godot_godot.log | tail -8
    fi
fi

# ---------------------------------------------------------------------------
echo
echo "ПІДСУМОК: PASS=$PASS FAIL=$FAIL NOT_VERIFIED=$UNVERIFIED"
if [ "$FAIL" -gt 0 ]; then
    echo "G1: FAIL"
    exit 1
fi
if [ "$UNVERIFIED" -gt 0 ]; then
    echo "G1: частково — $UNVERIFIED кроків без доказу. Не називати це виконаним."
    exit 0
fi
echo "G1: PASS (усі кроки доведено)"
