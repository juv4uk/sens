// Тест контракту капабіліті. Компілюється й виконується БЕЗ Godot і БЕЗ SENS.
//
// ЩО ЦЕ ДОВОДИТЬ
// --------------
// 1. Невідома поверхня відхиляється ДО того, як дійти до цілі (fail-closed).
// 2. Застарілий handle відхиляється — звільнений вузол недосяжний.
// 3. Оголошені поверхні застосовують саме свою дію.
// 4. У контракті немає дублів і порожніх назв.
//
// ЧОГО ЦЕ НЕ ДОВОДИТЬ
// -------------------
// Що SENS справді виконав програму. Це перевіряє лише межу хоста. Доказ
// виконання SENS — окремо, у `harness/parity_harness.c` (потребує
// `libsens_embed`, див. README).
//
// ЗБІРКА Й ЗАПУСК
// ---------------
//   zig c++ -std=c++17 -I../src capability_contract_test.cpp \
//           ../src/capability_contract.cpp -o capability_contract_test
//   ./capability_contract_test

#include "capability_contract.h"

#include <cstdio>
#include <cstring>
#include <vector>

namespace {

int g_failures = 0;

void check(bool condition, const char *what) {
    if (condition) {
        std::printf("  [OK]   %s\n", what);
        return;
    }
    std::printf("  [FAIL] %s\n", what);
    ++g_failures;
}

// Фіктивна ціль: тримає набір живих handle і записує застосовані дії.
class FakeTarget : public sens_godot::CapabilityTarget {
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

void test_declared_surfaces_are_consistent() {
    std::printf("1. Оголошені поверхні\n");
    check(sens_godot::kDeclaredCapabilityCount > 0,
          "контракт не порожній");

    bool no_duplicates = true;
    bool no_empty = true;
    for (std::size_t i = 0; i < sens_godot::kDeclaredCapabilityCount; ++i) {
        const sens_godot::DeclaredCapability &current =
            sens_godot::kDeclaredCapabilities[i];
        if (current.surface == nullptr || current.surface[0] == '\0' ||
            current.kind == nullptr || current.kind[0] == '\0') {
            no_empty = false;
        }
        for (std::size_t j = i + 1; j < sens_godot::kDeclaredCapabilityCount; ++j) {
            if (std::strcmp(current.surface,
                            sens_godot::kDeclaredCapabilities[j].surface) == 0) {
                no_duplicates = false;
            }
        }
    }
    check(no_empty, "жодної порожньої поверхні чи типу");
    check(no_duplicates, "жодного дубля поверхні");
}

void test_unknown_surface_fails_closed() {
    std::printf("2. Невідома поверхня — fail-closed\n");
    FakeTarget target;
    target.add(7);

    // Ці поверхні НАВМИСНО не оголошені. Якщо якась із них колись
    // з'явиться в контракті, цей тест упаде — і це буде сигналом, що
    // розширення межі відбулося без перегляду.
    const char *forbidden[] = {
        "знищити",
        "читати-файл",
        "запустити-процес",
        "відкрити-мережу",
        "змінити-сцену",
    };
    for (const char *surface : forbidden) {
        const sens_godot::CallResult result =
            sens_godot::invoke(surface, 7, target);
        char label[128];
        std::snprintf(label, sizeof(label), "«%s» відхилено як unknown-surface",
                      surface);
        check(result == sens_godot::CallResult::kUnknownSurface, label);
    }
    check(target.applied.empty(), "жодної дії не застосовано до цілі");
}

void test_dead_handle_is_rejected() {
    std::printf("3. Застарілий handle\n");
    FakeTarget target;
    target.add(7);

    const sens_godot::CallResult result =
        sens_godot::invoke("підсвітити", 999, target);
    check(result == sens_godot::CallResult::kTargetMissing,
          "handle 999 відхилено як target-missing");
    check(target.applied.empty(), "дію не застоловано до неживої цілі");
}

void test_declared_surfaces_apply_their_action() {
    std::printf("4. Оголошені поверхні\n");
    FakeTarget target;
    target.add(7);

    check(sens_godot::invoke("підсвітити", 7, target) ==
              sens_godot::CallResult::kApplied,
          "«підсвітити» застосовано");
    check(target.applied.size() == 1 &&
              target.applied.back() == sens_godot::kActionHighlight,
          "застосовано саме kActionHighlight");

    check(sens_godot::invoke("погасити", 7, target) ==
              sens_godot::CallResult::kApplied,
          "«погасити» застосовано");
    check(target.applied.size() == 2 &&
              target.applied.back() == sens_godot::kActionClear,
          "застосовано саме kActionClear");
}

void test_null_and_empty_inputs() {
    std::printf("5. Порожні входи\n");
    FakeTarget target;
    target.add(7);

    check(sens_godot::find_capability(nullptr) == nullptr,
          "nullptr не знаходить капабілість");
    check(sens_godot::find_capability("") == nullptr,
          "порожня назва не знаходить капабілість");
    check(sens_godot::invoke(nullptr, 7, target) ==
              sens_godot::CallResult::kUnknownSurface,
          "nullptr-поверхня відхилена");
}

}  // namespace

int main() {
    test_declared_surfaces_are_consistent();
    test_unknown_surface_fails_closed();
    test_dead_handle_is_rejected();
    test_declared_surfaces_apply_their_action();
    test_null_and_empty_inputs();

    std::printf("\nКОНТРАКТ КАПАБІЛІТІ: %s\n",
                g_failures == 0 ? "PASS" : "FAIL");
    return g_failures == 0 ? 0 : 1;
}
