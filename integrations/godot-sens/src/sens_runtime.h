// Обгортка SENS-embed для моста. Без Godot — щоб компілювати й тестувати окремо.
//
// МЕЖА ВІДПОВІДАЛЬНОСТІ
// ---------------------
// Цей файл НЕ розбирає й НЕ обчислює SENS. Він лише:
//   1. створює сесію SENS через публічний C ABI `sens-embed`;
//   2. реєструє ОГОЛОШЕНІ капабіліті (з `capability_contract.h`);
//   3. передає джерело `.sens` у `sens_embed_eval`;
//   4. повертає текст помилки SENS БЕЗ підміни на помилку моста.
//
// ЧОМУ C ABI, А НЕ ПРЯМИЙ ВИКЛИК `crates/sens`
// ---------------------------------------------
// `sens-embed` — оголошена межа вбудовування (`crates/sens-embed/README.md`).
// Прямий виклик `sens` дав би доступ до внутрішніх типів і дозволив би
// випадково відтворити частину обчислювача в мості. C ABI цього не дозволяє
// структурно.
//
// ЩО З'ЯСОВАНО В АУДИТІ (див. EMBEDDING-AUDIT.uk.md)
// ---------------------------------------------------
// - `Session` усередині `sens-embed` — на `Rc<RefCell<..>>`, тобто НЕ `Send`.
//   Сесія мусить жити в ОДНОМУ потоці. У Godot це головний потік.
// - `sens_embed_session_new` вантажить лише `load_core_library`: fs, process,
//   tcp НЕ зв'язані. Скрипт гри не має доступу до файлів і мережі.
// - Ресурсних лімітів (бюджет кроків) ABI v6 не дає. Це відома прогалина;
//   див. розділ «Прогалини» в EMBEDDING-AUDIT.uk.md.

#ifndef SENS_GODOT_RUNTIME_H
#define SENS_GODOT_RUNTIME_H

#include <cstdint>
#include <string>

#include "capability_contract.h"

namespace sens_godot {

// Результат виконання `.sens` у мості.
struct EvalOutcome {
    bool ok = false;
    // Текст, який SENS повернув (вивід + значення), або `error: ...`.
    std::string text;
    // Окремо: чи це помилка САМОЇ SENS. Міст не переписує її у власну.
    bool is_sens_error = false;
};

// Володіє однією сесією SENS. Один екземпляр — один потік.
//
// Копіювання заборонене: сесія володіє станом обчислювача.
class Runtime {
  public:
    Runtime() = default;
    ~Runtime();

    Runtime(const Runtime &) = delete;
    Runtime &operator=(const Runtime &) = delete;

    // Створити сесію й зареєструвати оголошені капабіліті.
    // `target` мусить пережити цей Runtime.
    bool start(CapabilityTarget *target, std::string *error_out);

    // Прив'язати поверхню SENS до непрозорого handle цілі.
    // Наприклад: bind_handle("гравець", "вузол", 42).
    bool bind_handle(const std::string &surface, const std::string &kind,
                     uint64_t token, std::string *error_out);

    // Виконати джерело `.sens`. Помилка SENS повертається як є.
    EvalOutcome eval(const std::string &source);

    bool started() const { return session_ != nullptr; }

  private:
    // Сесія SENS. Непрозорий тип із `sens_embed.h`; тут — як void*, щоб
    // заголовок не тягнув C ABI у весь міст.
    void *session_ = nullptr;
    CapabilityTarget *target_ = nullptr;
};

}  // namespace sens_godot

#endif  // SENS_GODOT_RUNTIME_H
