// Контракт капабіліті SENS ↔ Godot — шар БЕЗ залежності від Godot.
//
// НАВІЩО ОКРЕМИЙ ШАР
// ------------------
// Межа між SENS і Godot мусить бути перевірюваною без рушія. Якщо контракт
// змішаний із кодом вузлів Godot, його не можна ні скомпілювати, ні
// протестувати без повної збірки рушія. Тому тут лише:
//   - перелік ОГОЛОШЕНИХ поверхонь (surfaces) SENS;
//   - тип аргументу кожної (kind);
//   - дія, яку хост виконує на цільовому об'єкті через абстрактний інтерфейс.
//
// ЧОГО ТУТ НЕМАЄ І НЕ БУДЕ
// ------------------------
// - Жодного розбору SENS. Розбір і обчислення належать `crates/sens`.
// - Жодної таблиці семантики. Поверхня — це ІМ'Я, оголошене явно; вона не
//   виводить identity функції з назви чи ширини.
// - Жодного автоматичного експорту Godot API. Кожна поверхня додається
//   вручну, разом із типом аргументу й тестом відмови.
//
// ПРАВИЛО ВІДМОВИ (fail-closed)
// -----------------------------
// Якщо поверхні немає в `kDeclaredCapabilities`, вона НЕ реєструється в
// SENS-сесії. Тоді виклик такої поверхні з `.sens` дає звичайну помилку
// SENS «невідома функція», а не тиху підміну чи падіння рушія.
//
// ЦЕ BOOTSTRAP-МЕЖА, А НЕ МОВНИЙ ПРИМІТИВ
// ----------------------------------------
// Жодна з цих поверхонь не додає нового закону мови. Вони — host-факти,
// які SENS викликає через наявний механізм `sens_embed_register_unary`.

#ifndef SENS_GODOT_CAPABILITY_CONTRACT_H
#define SENS_GODOT_CAPABILITY_CONTRACT_H

#include <cstddef>
#include <cstdint>

namespace sens_godot {

// Одна оголошена капабілість.
//
// `surface` — українська поверхня SENS, яку бачить програма в `.sens`.
// `kind`    — тип непрозорого аргументу (handle). Передається в
//             `sens_embed_register_unary` як `utf8_kind`; SENS сам
//             перевіряє, що handle має саме цей тип.
// `action`  — що хост робить із ціллю. Не містить значень: ABI v6 дозволяє
//             повернути лише NIL або TRUE.
struct DeclaredCapability {
    const char *surface;
    const char *kind;
    int action;
};

// Дії, які хост мусить уміти. Розширення — лише разом із новим тестом.
enum CapabilityAction : int {
    // Позначити ціль як підсвічену. G1: змінює одну властивість Node.
    kActionHighlight = 1,
    // Зняти підсвічення.
    kActionClear = 2,
};

// ЄДИНЕ ДЖЕРЕЛО ОГОЛОШЕНИХ КАПАБІЛІТЕЙ.
//
// Свідомо малий перелік. Кожен новий рядок — окреме рішення з обґрунтуванням
// і негативним тестом, а не «щоб було зручніше».
inline constexpr DeclaredCapability kDeclaredCapabilities[] = {
    {"підсвітити", "вузол", kActionHighlight},
    {"погасити", "вузол", kActionClear},
};

inline constexpr std::size_t kDeclaredCapabilityCount =
    sizeof(kDeclaredCapabilities) / sizeof(kDeclaredCapabilities[0]);

// Ціль, яку хост надає контракту. Godot-вузол реалізує її у `sens_bridge.cpp`;
// тест реалізує її фіктивною ціллю.
class CapabilityTarget {
  public:
    virtual ~CapabilityTarget() = default;

    // Чи існує ціль із таким handle. Хост мусить перевіряти це ПЕРЕД дією:
    // handle у SENS — непрозорий u64, і застарілий handle не має права
    // звертатися до звільненого об'єкта.
    virtual bool is_alive(uint64_t handle) const = 0;

    // Виконати дію. Повертає true, якщо дію застосовано.
    virtual bool apply(uint64_t handle, int action) = 0;
};

// Результат спроби виклику — для тестів і для діагностики.
enum class CallResult : int {
    kApplied = 0,       // дію виконано
    kUnknownSurface,    // поверхні немає в контракті — fail-closed
    kUnknownAction,     // дія не оголошена
    kTargetMissing,     // handle не відповідає живій цілі
};

const char *call_result_name(CallResult result);

// Знайти оголошену капабілість за поверхнею. nullptr — не оголошена.
const DeclaredCapability *find_capability(const char *surface);

// Виконати оголошений виклик. ЄДИНИЙ шлях, яким SENS діє на Godot.
//
// Порядок перевірок навмисний: спершу оголошення, потім дія, потім ціль.
// Невідома поверхня не доходить до цілі взагалі.
CallResult invoke(const char *surface, uint64_t handle, CapabilityTarget &target);

}  // namespace sens_godot

#endif  // SENS_GODOT_CAPABILITY_CONTRACT_H
