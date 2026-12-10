// Реалізація обгортки SENS-embed. Див. `sens_runtime.h`.

#include "sens_runtime.h"

#include <cstring>

#include "sens_embed.h"

namespace sens_godot {
namespace {

// Контекст одного unary-калбека: ціль і поверхня, яку він обслуговує.
//
// ABI v6 передає в калбек лише `token` (u64) і `context` (void*). Тому
// поверхня мусить бути відома З КОНТЕКСТУ, а не з аргументів: SENS уже
// перевірив тип handle і кількість аргументів до цього виклику.
struct UnaryBinding {
    CapabilityTarget *target;
    const char *surface;
};

// Скільки оголошених капабілітей підтримуємо. Розмір береться з контракту,
// тому новий рядок у `kDeclaredCapabilities` не забуде про контексти.
UnaryBinding g_bindings[kDeclaredCapabilityCount > 0 ? kDeclaredCapabilityCount : 1];

// Один спільний калбек для всіх оголошених поверхонь.
//
// ВАЖЛИВО: тут НЕМАЄ розбору SENS і немає жодної логіки мови. Калбек лише
// передає оголошену дію в контракт, який сам вирішує, чи вона дозволена.
int32_t unary_dispatch(void *context, uint64_t token, uint32_t *out_result) {
    if (context == nullptr || out_result == nullptr) {
        return 1;
    }
    const UnaryBinding *binding = static_cast<const UnaryBinding *>(context);
    if (binding->target == nullptr || binding->surface == nullptr) {
        return 1;
    }

    const CallResult result =
        invoke(binding->surface, token, *binding->target);

    // Fail-closed: будь-яка відмова стає помилкою SENS, а не тихим NIL.
    // Міст не має права приховати відмову капабіліті.
    if (result != CallResult::kApplied) {
        return 1;
    }

    // ABI v6 дозволяє повернути лише NIL або TRUE. Оголошена дія не має
    // значення результату, тому NIL — точна відповідь, а не заглушка.
    *out_result = SENS_EMBED_NIL;
    return 0;
}

}  // namespace

Runtime::~Runtime() {
    if (session_ != nullptr) {
        sens_embed_session_free(static_cast<SensEmbedSession *>(session_));
        session_ = nullptr;
    }
    target_ = nullptr;
}

bool Runtime::start(CapabilityTarget *target, std::string *error_out) {
    if (session_ != nullptr) {
        if (error_out != nullptr) {
            *error_out = "runtime already started";
        }
        return false;
    }
    if (target == nullptr) {
        if (error_out != nullptr) {
            *error_out = "runtime needs a capability target";
        }
        return false;
    }

    // Перевірка ABI ПЕРЕД будь-яким використанням експортів.
    const uint32_t abi = sens_embed_abi_version();
    if (abi != SENS_EMBED_ABI_VERSION) {
        if (error_out != nullptr) {
            *error_out = "sens-embed ABI mismatch: runtime " +
                         std::to_string(abi) + ", header " +
                         std::to_string(SENS_EMBED_ABI_VERSION);
        }
        return false;
    }

    SensEmbedSession *session = sens_embed_session_new();
    if (session == nullptr) {
        if (error_out != nullptr) {
            *error_out = "sens_embed_session_new returned null";
        }
        return false;
    }
    session_ = session;
    target_ = target;

    // Реєструємо РІВНО те, що оголошено. Нічого понад контракт.
    for (std::size_t index = 0; index < kDeclaredCapabilityCount; ++index) {
        g_bindings[index].target = target;
        g_bindings[index].surface = kDeclaredCapabilities[index].surface;

        const int32_t registered = sens_embed_register_unary(
            session, kDeclaredCapabilities[index].surface,
            kDeclaredCapabilities[index].kind, unary_dispatch,
            &g_bindings[index]);
        if (registered != 0) {
            if (error_out != nullptr) {
                *error_out = std::string("register_unary failed for «") +
                             kDeclaredCapabilities[index].surface + "»";
            }
            sens_embed_session_free(session);
            session_ = nullptr;
            target_ = nullptr;
            return false;
        }
    }
    return true;
}

bool Runtime::bind_handle(const std::string &surface, const std::string &kind,
                          uint64_t token, std::string *error_out) {
    if (session_ == nullptr) {
        if (error_out != nullptr) {
            *error_out = "runtime not started";
        }
        return false;
    }
    const int32_t bound = sens_embed_bind_host_handle(
        static_cast<SensEmbedSession *>(session_), surface.c_str(),
        kind.c_str(), token);
    if (bound != 0) {
        if (error_out != nullptr) {
            *error_out = "bind_host_handle failed for «" + surface + "»";
        }
        return false;
    }
    return true;
}

EvalOutcome Runtime::eval(const std::string &source) {
    EvalOutcome outcome;
    if (session_ == nullptr) {
        outcome.text = "error: runtime not started";
        outcome.is_sens_error = false;
        return outcome;
    }

    char *response = sens_embed_eval(static_cast<SensEmbedSession *>(session_),
                                     source.c_str());
    if (response == nullptr) {
        // Нульовий результат означає нульову сесію або panic усередині ABI.
        // Це помилка МОСТА, не SENS — і саме так вона й позначається.
        outcome.text = "error: sens_embed_eval returned null";
        outcome.is_sens_error = false;
        return outcome;
    }

    outcome.text.assign(response);
    sens_embed_free_string(response);

    // `sens-embed` повертає помилки SENS як рядок, що починається з
    // "error: ". Міст НЕ переписує їх: текст SENS доходить до розробника
    // без змін, інакше діагностика губиться.
    outcome.is_sens_error =
        outcome.text.rfind("error:", 0) == 0;
    outcome.ok = !outcome.is_sens_error;
    return outcome;
}

}  // namespace sens_godot
