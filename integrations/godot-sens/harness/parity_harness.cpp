// Свідок parity: ТА САМА програма `.sens`, виконана ПОЗА Godot.
//
// НАВІЩО
// ------
// Критерій G1 №6: «Та сама SENS-програма виконується поза Godot з
// порівнюваним результатом». Без цього неможливо відрізнити «SENS виконав
// програму» від «міст щось зробив із вузлом».
//
// ЩО ДОВОДИТЬ ЦЕЙ СВІДОК
// -----------------------
// 1. `player.sens` — справжнє джерело SENS, не згенероване рушієм.
// 2. Його обчислює ТОЙ САМИЙ runtime (`sens-embed`), що й у Godot.
// 3. Рішення про дію ухвалює SENS: свідок лише записує, яку оголошену
//    дію SENS попросив виконати.
// 4. Той самий результат (kActionHighlight) мусить дати міст у Godot.
//
// ЧОГО ЦЕЙ СВІДОК НЕ РОБИТЬ
// --------------------------
// Не перевіряє рендеринг Godot. Він доводить, що рішення й виконання
// належать SENS, а не мосту.
//
// ЗБІРКА (потрібен зібраний `libsens_embed`)
// ------------------------------------------
//   cargo build --locked --release -p sens-embed
//   zig c++ -std=c++17 -O2 \
//     -I../src -I../../../crates/sens-embed/include \
//     parity_harness.cpp ../src/capability_contract.cpp \
//     ../../../target/release/libsens_embed.a -lpthread -ldl -lm \
//     -o parity_harness
//   ./parity_harness ../demo/player.sens ../demo/forbidden.sens

#include "capability_contract.h"
#include "sens_embed.h"

#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

namespace {

// Ціль поза Godot: записує, яку оголошену дію попросив SENS.
class RecorderTarget : public sens_godot::CapabilityTarget {
  public:
    void add(uint64_t handle) { alive_.push_back(handle); }

    bool is_alive(uint64_t handle) const override {
        for (uint64_t value : alive_) {
            if (value == handle) {
                return true;
            }
        }
        return false;
    }

    bool apply(uint64_t handle, int action) override {
        if (!is_alive(handle)) {
            return false;
        }
        applied.push_back(action);
        return true;
    }

    std::vector<int> applied;

  private:
    std::vector<uint64_t> alive_;
};

struct Binding {
    sens_godot::CapabilityTarget *target;
    const char *surface;
};

int32_t unary_dispatch(void *context, uint64_t token, uint32_t *out_result) {
    if (context == nullptr || out_result == nullptr) {
        return 1;
    }
    const Binding *binding = static_cast<const Binding *>(context);
    const sens_godot::CallResult result =
        sens_godot::invoke(binding->surface, token, *binding->target);
    if (result != sens_godot::CallResult::kApplied) {
        return 1;
    }
    *out_result = SENS_EMBED_NIL;
    return 0;
}

std::string read_file(const char *path) {
    std::FILE *file = std::fopen(path, "rb");
    if (file == nullptr) {
        return {};
    }
    std::string text;
    char buffer[4096];
    std::size_t got = 0;
    while ((got = std::fread(buffer, 1, sizeof(buffer), file)) > 0) {
        text.append(buffer, got);
    }
    std::fclose(file);
    return text;
}

const char *action_name(int action) {
    switch (action) {
        case sens_godot::kActionHighlight:
            return "highlight";
        case sens_godot::kActionClear:
            return "clear";
        default:
            return "unknown";
    }
}

int g_failures = 0;

void check(bool condition, const char *what) {
    std::printf("  [%s] %s\n", condition ? "OK" : "FAIL", what);
    if (!condition) {
        ++g_failures;
    }
}

// Один прогін: створити сесію, зареєструвати контракт, прив'язати handle,
// виконати джерело. Повертає текст відповіді SENS.
struct RunResult {
    std::string text;
    std::vector<int> applied;
    bool registered_all = false;
};

RunResult run_program(const std::string &source, const std::string &bind_kind) {
    RunResult out;
    RecorderTarget target;
    target.add(42);

    SensEmbedSession *session = sens_embed_session_new();
    if (session == nullptr) {
        out.text = "bridge: session_new returned null";
        return out;
    }

    static Binding bindings[sens_godot::kDeclaredCapabilityCount];
    out.registered_all = true;
    for (std::size_t index = 0; index < sens_godot::kDeclaredCapabilityCount;
         ++index) {
        bindings[index].target = &target;
        bindings[index].surface = sens_godot::kDeclaredCapabilities[index].surface;
        if (sens_embed_register_unary(
                session, sens_godot::kDeclaredCapabilities[index].surface,
                sens_godot::kDeclaredCapabilities[index].kind, unary_dispatch,
                &bindings[index]) != 0) {
            out.registered_all = false;
        }
    }

    if (sens_embed_bind_host_handle(session, "гравець", bind_kind.c_str(), 42) != 0) {
        out.text = "bridge: bind_host_handle failed";
        sens_embed_session_free(session);
        return out;
    }

    char *response = sens_embed_eval(session, source.c_str());
    if (response == nullptr) {
        out.text = "bridge: eval returned null";
    } else {
        out.text.assign(response);
        sens_embed_free_string(response);
    }
    out.applied = target.applied;

    sens_embed_session_free(session);
    return out;
}

}  // namespace

int main(int argc, char **argv) {
    const char *player_path = argc > 1 ? argv[1] : "../demo/player.sens";
    const char *forbidden_path = argc > 2 ? argv[2] : "../demo/forbidden.sens";

    std::printf("ABI sens-embed: %u\n\n", sens_embed_abi_version());

    // 1. Позитивний свідок: та сама програма, що й у Godot.
    std::printf("1. player.sens — позитивний свідок\n");
    const std::string player = read_file(player_path);
    check(!player.empty(), "джерело player.sens прочитано");

    const RunResult positive = run_program(player, "вузол");
    check(positive.registered_all, "усі оголошені капабіліті зареєстровано");
    std::printf("         відповідь SENS: %s\n", positive.text.c_str());

    check(positive.applied.size() == 1,
          "SENS попросив рівно одну дію");
    if (!positive.applied.empty()) {
        const int action = positive.applied.front();
        std::printf("         дія: %s\n", action_name(action));
        // player.sens має стан «високий», тому очікуємо highlight.
        check(action == sens_godot::kActionHighlight,
              "дія — highlight (стан-гри = високий)");
    }

    // 2. Негативний свідок: неоголошена поверхня.
    std::printf("\n2. forbidden.sens — неоголошена поверхня\n");
    const std::string forbidden = read_file(forbidden_path);
    check(!forbidden.empty(), "джерело forbidden.sens прочитано");

    const RunResult negative = run_program(forbidden, "вузол");
    const bool is_error = negative.text.rfind("error:", 0) == 0;
    check(is_error, "SENS відмовив власною помилкою");
    check(negative.applied.empty(),
          "жодної дії не застосовано (fail-closed)");
    std::printf("         відповідь SENS: %s\n", negative.text.c_str());

    // 3. Негативний свідок: handle неправильного типу.
    std::printf("\n3. player.sens із kind = «число»\n");
    const RunResult wrong_kind = run_program(player, "число");
    const bool kind_rejected = wrong_kind.text.rfind("error:", 0) == 0;
    check(kind_rejected, "SENS відмовив на перевірці типу handle");
    check(wrong_kind.applied.empty(),
          "жодної дії не застосовано до handle неправильного типу");

    std::printf("\nPARITY: %s\n", g_failures == 0 ? "PASS" : "FAIL");
    return g_failures == 0 ? 0 : 1;
}
