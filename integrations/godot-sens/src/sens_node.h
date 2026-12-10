// Вузол Godot, який виконує справжню програму SENS.
//
// ЩО РОБИТЬ ЦЕЙ КЛАС
// ------------------
// Godot-вузол `SensNode` при `_ready()` читає файл `.sens` і передає його
// джерело в SENS runtime. Далі програма SENS сама вирішує, що робити: вона
// викликає оголошені капабіліті, а міст лише виконує дозволену дію.
//
// ЧОГО ЦЕЙ КЛАС НЕ РОБИТЬ
// -----------------------
// - Не розбирає SENS і не обчислює його. Це робить `crates/sens` через
//   `sens-embed`. У мості немає жодного рядка семантики мови.
// - Не перекладає `.sens` у GDScript.
// - Не відкриває API Godot автоматично. Дозволені дії перелічені в
//   `capability_contract.h` і ніде більше.
//
// ЖИТТЄВИЙ ЦИКЛ
// -------------
// 1. `_ready()`      — створює Runtime, реєструє капабіліті, прив'язує
//                      handle вузла під поверхнею `гравець`, виконує `.sens`.
// 2. `_exit_tree()`  — звільняє сесію SENS.
//
// ПОТОКИ
// ------
// `Session` усередині SENS — на `Rc<RefCell<..>>`, тобто НЕ `Send`. Уся
// робота з Runtime мусить відбуватися в ОДНОМУ потоці. У Godot це головний
// потік, де виконуються `_ready()` і `_process()`.

#ifndef SENS_GODOT_SENS_NODE_H
#define SENS_GODOT_SENS_NODE_H

#include <godot_cpp/classes/node2d.hpp>
#include <godot_cpp/classes/sprite2d.hpp>
#include <godot_cpp/variant/string.hpp>

#include <memory>

#include "capability_contract.h"
#include "sens_runtime.h"

namespace godot {

class SensNode : public Node2D {
    GDCLASS(SensNode, Node2D)

  public:
    SensNode();
    ~SensNode() override;

    // Шлях до файлу `.sens` відносно проєкту. Порожній — нічого не робимо.
    void set_script_path(const String &path);
    String get_script_path() const;

    // Виконати поточний файл `.sens` заново (для ручної перевірки).
    bool run();

    // Останній результат SENS як текст. Помилки SENS показуються як є.
    String get_last_result() const;

    // Чи існує поверхня серед ОГОЛОШЕНИХ капабілітей. Потрібно для
    // діагностики в редакторі: розробник бачить межу, а не вгадує її.
    static bool is_declared_surface(const String &surface);

  protected:
    static void _bind_methods();
    void _ready() override;
    void _exit_tree() override;

  private:
    // Ціль капабіліті: цей вузол. Реалізує абстрактний інтерфейс контракту,
    // тому контракт не знає про Godot.
    class NodeTarget final : public sens_godot::CapabilityTarget {
      public:
        explicit NodeTarget(SensNode *owner) : owner_(owner) {}
        bool is_alive(uint64_t handle) const override;
        bool apply(uint64_t handle, int action) override;

      private:
        SensNode *owner_ = nullptr;
    };

    String script_path_;
    String last_result_;
    std::unique_ptr<sens_godot::Runtime> runtime_;
    std::unique_ptr<NodeTarget> target_;
    // Handle, під яким цей вузол відомий SENS. 0 — не прив'язаний.
    uint64_t handle_ = 0;
};

}  // namespace godot

#endif  // SENS_GODOT_SENS_NODE_H
