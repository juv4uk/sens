/* G1 · parity-свідок: та сама програма SENS БЕЗ Godot.
 *
 * НАВІЩО. Критерій приймання G1 вимагає незалежного свідка: результат
 * програми поза Godot мусить збігатися з результатом через Godot-міст.
 * Цей файл дає половину свідка — ту, що не потребує рушія.
 *
 * ЩО ТУТ ДОВОДИТЬСЯ:
 *   1. .sens виконується справжнім SENS runtime (sens_embed), не заглушкою;
 *   2. capability прив'язується хостом і справді викликається;
 *   3. невідома capability відхиляється (fail-closed);
 *   4. handle не того виду відхиляється ДО виклику зворотного виклику.
 *
 * ЧОГО ТУТ НЕ ДОВОДИТЬСЯ: що Godot змінює властивість. Це робить
 * Godot-адаптер (див. godot/), і його стан — NOT_VERIFIED.
 *
 * ЗБИРАННЯ (з кореня репозиторію):
 *     cargo build -p sens-embed --release
 *     cc -I crates/sens-embed/include integrations/godot-sens-g1/parity/parity.c \
 *        target/release/libsens_embed.a -lpthread -ldl -lm -o /tmp/parity
 *     /tmp/parity
 */

#include "sens_embed.h"

#include <stdint.h>
#include <stdio.h>
#include <string.h>

/* Міст у мінімальному вигляді: те, що в Godot-адаптері тримає вузол.
 * Тут — лише прапорці, бо мета свідка — довести виклик, а не запис. */
typedef struct {
    int invoked;        /* скільки разів викликано механізм */
    uint64_t last_token; /* який handle прийшов */
    int wrong_kind_seen; /* чи дійшов виклик із чужим видом */
} ParityBridge;

/* Механізм, прив'язаний до поверхні «godot-встановити-властивість».
 * Контракт sens-embed: context приходить як *mut c_void, handle — як u64,
 * результат — через out_result (0 = nil, 1 = true). */
static int on_set_property(void *context, uint64_t token, uint32_t *out_result) {
    ParityBridge *bridge = (ParityBridge *)context;
    if (bridge == NULL || out_result == NULL) {
        return -1;
    }
    bridge->invoked += 1;
    bridge->last_token = token;
    *out_result = 1; /* SENS_EMBED_TRUE */
    return 0;
}

static int read_file(const char *path, char *buffer, size_t capacity) {
    FILE *file = fopen(path, "rb");
    if (file == NULL) {
        return -1;
    }
    size_t read = fread(buffer, 1, capacity - 1, file);
    fclose(file);
    buffer[read] = '\0';
    return (int)read;
}

static int failures = 0;

static void expect(int condition, const char *what) {
    if (!condition) {
        fprintf(stderr, "ПРОВАЛ: %s\n", what);
        failures += 1;
    } else {
        printf("  ок: %s\n", what);
    }
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "вжиток: parity <тека-з-програмами>\n");
        return 2;
    }
    const char *dir = argv[1];

    if (sens_embed_abi_version() != SENS_EMBED_ABI_VERSION) {
        fprintf(stderr, "ABI не збігається\n");
        return 10;
    }

    char source[65536];
    char path[4096];

    /* ── 1. позитивний: програма виконується, механізм викликано ───────── */
    printf("1. позитивний зріз\n");
    {
        snprintf(path, sizeof(path), "%s/g1-set-property.sens", dir);
        if (read_file(path, source, sizeof(source)) < 0) {
            fprintf(stderr, "не прочитано %s\n", path);
            return 11;
        }

        SensEmbedSession *session = sens_embed_session_new();
        if (session == NULL) {
            return 12;
        }

        ParityBridge bridge = {0, 0, 0};

        /* Вузол прив'язується як opaque handle виду "Node". */
        expect(sens_embed_bind_host_handle(session, "цей-вузол", "Node", 7) == 0,
               "handle «цей-вузол» прив'язано");

        /* Механізм очікує рівно вид "Node". */
        expect(sens_embed_register_unary(session, "godot-встановити-властивість", "Node",
                                         on_set_property, &bridge) == 0,
               "механізм «godot-встановити-властивість» зареєстровано");

        char *result = sens_embed_eval(session, source);
        expect(result != NULL, "програма виконалася без помилки");
        if (result != NULL) {
            printf("  фактичний результат: [%s]\n", result);
            expect(strcmp(result, "42") == 0, "результат SENS дорівнює 42");
            sens_embed_free_string(result);
        }
        printf("  викликів механізму: %d, токен: %llu\n",
               bridge.invoked, (unsigned long long)bridge.last_token);
        expect(bridge.invoked == 1, "механізм викликано рівно один раз");
        expect(bridge.last_token == 7, "механізм отримав саме токен 7");

        sens_embed_session_free(session);
    }

    /* ── 2. негативний: невідома capability ───────────────────────────── */
    printf("2. негативний: невідома capability\n");
    {
        snprintf(path, sizeof(path), "%s/g1-unknown-capability.sens", dir);
        if (read_file(path, source, sizeof(source)) < 0) {
            return 13;
        }
        SensEmbedSession *session = sens_embed_session_new();
        if (session == NULL) {
            return 14;
        }
        ParityBridge bridge = {0, 0, 0};
        sens_embed_bind_host_handle(session, "цей-вузол", "Node", 7);
        sens_embed_register_unary(session, "godot-встановити-властивість", "Node",
                                  on_set_property, &bridge);

        char *result = sens_embed_eval(session, source);
        /* Програма мусить упасти на нерозв'язаному імені, а не повернути 42. */
        expect(result == NULL || strcmp(result, "42") != 0,
               "невідома capability не дала результату 42");
        expect(bridge.invoked == 0, "жодного виклику механізму не сталося");

        if (result != NULL) {
            sens_embed_free_string(result);
        }
        sens_embed_session_free(session);
    }

    /* ── 3. негативний: handle не того виду ───────────────────────────── */
    printf("3. негативний: handle не того виду\n");
    {
        snprintf(path, sizeof(path), "%s/g1-wrong-kind.sens", dir);
        if (read_file(path, source, sizeof(source)) < 0) {
            return 15;
        }
        SensEmbedSession *session = sens_embed_session_new();
        if (session == NULL) {
            return 16;
        }
        ParityBridge bridge = {0, 0, 0};
        sens_embed_bind_host_handle(session, "цей-вузол", "Node", 7);
        /* Той самий механізм, але інший вид handle у програмі. */
        sens_embed_bind_host_handle(session, "не-вузол", "Texture", 9);
        sens_embed_register_unary(session, "godot-встановити-властивість", "Node",
                                  on_set_property, &bridge);

        char *result = sens_embed_eval(session, source);
        expect(result == NULL || strcmp(result, "42") != 0,
               "handle чужого виду не дав результату 42");
        /* Ключове: зворотний виклик НЕ мав відбутися. */
        expect(bridge.invoked == 0, "механізм не викликано для чужого виду");

        if (result != NULL) {
            sens_embed_free_string(result);
        }
        sens_embed_session_free(session);
    }

    if (failures == 0) {
        puts("G1 parity: УСІ ПЕРЕВІРКИ ПРОЙДЕНО");
        return 0;
    }
    fprintf(stderr, "G1 parity: провалів %d\n", failures);
    return 1;
}
