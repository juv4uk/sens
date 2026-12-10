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

        char *out = sens_embed_eval(session, "(вузол-пересунути-на-одиницю вузол)");
        failures += check(out != NULL, "eval returned non-NULL");
        if (out != NULL) {
            failures += check(strncmp(out, "error: ", 7) != 0,
                              "eval did not report an error");
            sens_embed_free_string(out);
        }
        failures += check(state.moves == 1, "capability called exactly once");
        failures += check(state.position_x == 1.0, "position advanced by 1.0");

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
