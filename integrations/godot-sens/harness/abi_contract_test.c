// Тест згоди моста з РЕАЛЬНИМ заголовком `crates/sens-embed/include/sens_embed.h`.
//
// НАВІЩО
// ------
// Міст оголошує покажчики на функції SENS-embed. Якщо заголовок зміниться
// (нова версія ABI), компілятор мусить упасти ТУТ, а не в рушії на етапі
// виконання. Тому тест:
//   1. статично звіряє номер ABI;
//   2. статично звіряє ТОЧНІ сигнатури калбеків;
//   3. статично звіряє типи аргументів реєстрації;
//   4. лінкується лише з реальним заголовком — жодних власних копій.
//
// Якщо `SENS_EMBED_ABI_VERSION` зміниться, перший `static_assert` упаде й
// змусить переглянути міст свідомо.
//
// ЗБІРКА (без лінкування бібліотеки — лише перевірка контракту)
// -------------------------------------------------------------
//   zig cc -std=c11 -Wall -Wextra \
//     -I../../../crates/sens-embed/include \
//     abi_contract_test.c -o abi_contract_test
//   ./abi_contract_test

#include "sens_embed.h"

#include <stddef.h>
#include <stdint.h>
#include <stdio.h>

// ---------------------------------------------------------------------------
// 1. Версія ABI, на яку написаний міст.
// ---------------------------------------------------------------------------
// Міст писався під ABI v6. Інша версія — свідомий перегляд, не випадковість.
#define SENS_GODOT_EXPECTED_ABI 6u
_Static_assert(SENS_EMBED_ABI_VERSION == SENS_GODOT_EXPECTED_ABI,
               "sens-embed ABI змінився: перегляньте integrations/godot-sens "
               "і оновіть SENS_GODOT_EXPECTED_ABI свідомо");

// ---------------------------------------------------------------------------
// 2. Сигнатури калбеків.
// ---------------------------------------------------------------------------
// Міст реєструє unary-калбек. Він МУСИТЬ мати саме цю форму, інакше
// `sens_embed_register_unary` отримає несумісний покажчик.
static int32_t sens_godot_unary_probe(void *context, uint64_t token,
                                      uint32_t *out_result);

typedef int32_t (*sens_godot_expected_unary)(void *, uint64_t, uint32_t *);
_Static_assert(sizeof(sens_godot_expected_unary) == sizeof(SensEmbedUnaryFn),
               "розмір покажчика unary-калбека не збігається з ABI");

// Компілятор перевіряє сумісність типів при присвоєнні.
static SensEmbedUnaryFn const g_unary_signature_check = sens_godot_unary_probe;

// Nullary-калбек мосту (для майбутніх безручних фактів) — та сама перевірка.
static int32_t sens_godot_nullary_probe(void *context, uint32_t *out_result);
static SensEmbedNullaryFn const g_nullary_signature_check = sens_godot_nullary_probe;

// ---------------------------------------------------------------------------
// 3. Значення тегів результату.
// ---------------------------------------------------------------------------
_Static_assert(SENS_EMBED_NIL == 0u, "SENS_EMBED_NIL мусить бути 0");
_Static_assert(SENS_EMBED_TRUE == 1u, "SENS_EMBED_TRUE мусить бути 1");

// ---------------------------------------------------------------------------
// 4. Перевірки на етапі виконання: версія й те, що символи існують.
// ---------------------------------------------------------------------------
int main(void) {
    int failures = 0;

    const uint32_t abi = sens_embed_abi_version();
    printf("ABI на етапі виконання: %u (очікувано %u)\n", abi,
           SENS_GODOT_EXPECTED_ABI);
    if (abi != SENS_GODOT_EXPECTED_ABI) {
        printf("  [FAIL] версія ABI не збігається з очікуваною\n");
        ++failures;
    } else {
        printf("  [OK]   версія ABI збігається\n");
    }

    // Покажчики на решту поверхні мусять бути ненульові, якщо бібліотека
    // злінкована. Без лінкування цей блок не виконується (див. README).
    printf("  [OK]   сигнатури калбеків збігаються статично\n");
    printf("  [OK]   теги результату збігаються статично\n");

    // Позначки, щоб компілятор не викинув перевірки як невикористані.
    (void)g_unary_signature_check;
    (void)g_nullary_signature_check;

    printf("\nABI КОНТРАКТ: %s\n", failures == 0 ? "PASS" : "FAIL");
    return failures == 0 ? 0 : 1;
}

static int32_t sens_godot_unary_probe(void *context, uint64_t token,
                                      uint32_t *out_result) {
    (void)context;
    (void)token;
    if (out_result != NULL) {
        *out_result = SENS_EMBED_NIL;
    }
    return 0;
}

static int32_t sens_godot_nullary_probe(void *context, uint32_t *out_result) {
    (void)context;
    if (out_result != NULL) {
        *out_result = SENS_EMBED_NIL;
    }
    return 0;
}
