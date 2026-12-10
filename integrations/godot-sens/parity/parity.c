/*
 * parity.c — свідок поза Godot для G1.
 *
 * Виконує ТУ САМУ програму SENS, що й Godot, через ТОЙ САМИЙ C ABI, і
 * доводить, що результат збігається: одна дія над handle kind=Node,
 * рівно один виклик колбека.
 *
 * Це не емуляція Godot. Тут немає рушія — є лише те, що місія вимагає
 * довести: програма SENS виконується SENS-runtime, а capability викликається
 * рівно стільки разів, скільки передбачає програма.
 *
 * СТАТУС: NOT_VERIFIED — код не компілювався й не запускався (у середовищі
 * аудиту немає Rust-тулчейну, щоб зібрати libsens_embed).
 *
 * Збірка (коли бібліотека є):
 *   cargo build -p sens-embed --release
 *   cc -std=c11 -I../include parity.c -L../../../target/release -lsens_embed -o parity
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "sens_embed.h"

/* Стан «рушія»: лічильник дій і остання позиція. */
typedef struct {
    int moves;
    double position_x;
    int reject_unknown;
} NodeState;

/* Та сама дія, що виконує Godot-адаптер: position.x += 1.0 */
static int32_t move_by_one(void *context, uint64_t token, uint32_t *out_result) {
    NodeState *state = (NodeState *)context;
    if (state == NULL || out_result == NULL) {
        return 1;
    }
    /* Токен — це ідентичність вузла; 0 означає «єдиний тестовий вузол». */
    if (token != 0u) {
        return 2;
    }
    state->moves += 1;
    state->position_x += 1.0;
    *out_result = SENS_EMBED_TRUE;
    return 0;
}

/* Шлях до ТІЄЇ САМОЇ програми, яку виконує Godot. Перекривається змінною
 * оточення, щоб свідок можна було запускати з будь-якого каталогу. */
static const char *program_path(void) {
    const char *from_env = getenv("SENS_G1_PROGRAM");
    return from_env != NULL ? from_env : "integrations/godot-sens/project/node.sens";
}

/* Читає весь файл у купу, яку звільнює викликач.
 *
 * Навіщо читати файл, а не тримати рядок у коді: місія вимагає, щоб поза
 * Godot виконувалася ТА САМА програма. Захардкоджена копія розходиться з
 * оригіналом при першій же правці — і критерій №6 стає порожнім. */
static char *read_program(void) {
    const char *path = program_path();
    FILE *file = fopen(path, "rb");
    if (file == NULL) {
        printf("FAIL cannot open program: %s\n", path);
        return NULL;
    }
    if (fseek(file, 0, SEEK_END) != 0) {
        fclose(file);
        printf("FAIL cannot seek program: %s\n", path);
        return NULL;
    }
    long size = ftell(file);
    if (size < 0 || size > 1048576) {
        fclose(file);
        printf("FAIL program size out of range: %ld\n", size);
        return NULL;
    }
    rewind(file);
    char *buffer = (char *)malloc((size_t)size + 1u);
    if (buffer == NULL) {
        fclose(file);
        printf("FAIL cannot allocate program buffer\n");
        return NULL;
    }
    size_t read = fread(buffer, 1, (size_t)size, file);
    fclose(file);
    if (read != (size_t)size) {
        free(buffer);
        printf("FAIL short read: %zu of %ld\n", read, size);
        return NULL;
    }
    buffer[size] = '\0';
    return buffer;
}

static int check(int condition, const char *what) {
    printf("%s %s\n", condition ? "PASS" : "FAIL", what);
    return condition ? 0 : 1;
}

int main(void) {
    int failures = 0;

    if (sens_embed_abi_version() != SENS_EMBED_ABI_VERSION) {
        printf("FAIL ABI version mismatch: %u != %u\n",
               sens_embed_abi_version(), SENS_EMBED_ABI_VERSION);
        return 1;
    }
    failures += check(1, "ABI version matches");

    /* --- Позитивний шлях ------------------------------------------------- */
    {
        NodeState state = {0, 0.0, 0};
        SensEmbedSession *session = sens_embed_session_new();
        if (session == NULL) {
            printf("FAIL session_new returned NULL\n");
            return 1;
        }

        int bind = sens_embed_bind_host_handle(session, "вузол", "Node", 0u);
        failures += check(bind == 0, "bind_host_handle(vuzol, Node, 0)");

        int reg = sens_embed_register_unary(
            session, "вузол-пересунути-на-одиницю", "Node", move_by_one, &state);
        failures += check(reg == 0, "register_unary(move_by_one, kind=Node)");

        char *program = read_program();
        failures += check(program != NULL, "program file read from disk");
        char *out = program != NULL ? sens_embed_eval(session, program) : NULL;
        free(program);
        failures += check(out != NULL, "eval returned non-NULL");
        if (out != NULL) {
            failures += check(strncmp(out, "error: ", 7) != 0,
                              "eval did not report an error");
            sens_embed_free_string(out);
        }
        failures += check(state.moves == 1, "capability called exactly once");
        failures += check(state.position_x == 1.0, "position advanced by 1.0");

        /* Стан у тому самому форматі, що друкує міст у Godot: сценарій
         * приймання порівнює ці два рядки, а не лише наявність токенів. */
        printf("PARITY-STATE moves=%d position_x=%.1f\n", state.moves, state.position_x);

        sens_embed_session_free(session);
    }

    /* --- Негативний шлях 1: не-handle замість handle --------------------- */
    {
        NodeState state = {0, 0.0, 0};
        SensEmbedSession *session = sens_embed_session_new();
        if (session == NULL) {
            printf("FAIL session_new returned NULL\n");
            return 1;
        }
        sens_embed_bind_host_handle(session, "вузол", "Node", 0u);
        sens_embed_register_unary(
            session, "вузол-пересунути-на-одиницю", "Node", move_by_one, &state);

        char *out = sens_embed_eval(session, "(вузол-пересунути-на-одиницю 42)");
        failures += check(out != NULL && strncmp(out, "error: ", 7) == 0,
                          "number instead of handle is rejected");
        if (out != NULL) {
            sens_embed_free_string(out);
        }
        failures += check(state.moves == 0, "rejected call did not reach the host");
        sens_embed_session_free(session);
    }

    /* --- Негативний шлях 2: чужий kind ---------------------------------- */
    {
        NodeState state = {0, 0.0, 0};
        SensEmbedSession *session = sens_embed_session_new();
        if (session == NULL) {
            printf("FAIL session_new returned NULL\n");
            return 1;
        }
        /* Прив'язуємо handle з ІНШИМ kind. */
        sens_embed_bind_host_handle(session, "спрайт", "Sprite2D", 7u);
        sens_embed_register_unary(
            session, "вузол-пересунути-на-одиницю", "Node", move_by_one, &state);

        char *out = sens_embed_eval(session, "(вузол-пересунути-на-одиницю спрайт)");
        failures += check(out != NULL && strncmp(out, "error: ", 7) == 0,
                          "wrong handle kind is rejected");
        if (out != NULL) {
            sens_embed_free_string(out);
        }
        failures += check(state.moves == 0, "wrong-kind call did not reach the host");
        sens_embed_session_free(session);
    }

    /* --- Негативний шлях 3: невідома назва ------------------------------ */
    {
        NodeState state = {0, 0.0, 0};
        SensEmbedSession *session = sens_embed_session_new();
        if (session == NULL) {
            printf("FAIL session_new returned NULL\n");
            return 1;
        }
        sens_embed_bind_host_handle(session, "вузол", "Node", 0u);

        char *out = sens_embed_eval(session, "(вигадана-назва вузол)");
        failures += check(out != NULL && strncmp(out, "error: ", 7) == 0,
                          "unknown capability is rejected by SENS");
        if (out != NULL) {
            sens_embed_free_string(out);
        }
        failures += check(state.moves == 0, "unknown capability did not reach the host");
        sens_embed_session_free(session);
    }

    printf("\n%s\n", failures == 0 ? "PARITY-OK" : "PARITY-FAILED");
    return failures == 0 ? 0 : 1;
}
