// Реалізація контракту капабіліті. Без Godot, без SENS, без FFI.
//
// Цей файл компілюється й тестується окремо від рушія — саме тому межа
// перевірювана. Див. `harness/capability_contract_test.cpp`.

#include "capability_contract.h"

#include <cstring>

namespace sens_godot {

const char *call_result_name(CallResult result) {
    switch (result) {
        case CallResult::kApplied:
            return "applied";
        case CallResult::kUnknownSurface:
            return "unknown-surface";
        case CallResult::kUnknownAction:
            return "unknown-action";
        case CallResult::kTargetMissing:
            return "target-missing";
    }
    return "unrecognised";
}

const DeclaredCapability *find_capability(const char *surface) {
    if (surface == nullptr) {
        return nullptr;
    }
    for (std::size_t index = 0; index < kDeclaredCapabilityCount; ++index) {
        if (std::strcmp(kDeclaredCapabilities[index].surface, surface) == 0) {
            return &kDeclaredCapabilities[index];
        }
    }
    return nullptr;
}

CallResult invoke(const char *surface, uint64_t handle, CapabilityTarget &target) {
    // 1. Поверхня мусить бути ОГОЛОШЕНА. Це і є fail-closed: невідома
    //    поверхня не доходить до цілі взагалі, навіть якщо handle живий.
    const DeclaredCapability *capability = find_capability(surface);
    if (capability == nullptr) {
        return CallResult::kUnknownSurface;
    }

    // 2. Дія мусить бути серед оголошених. Захист від розширення переліку
    //    без реалізації.
    if (capability->action != kActionHighlight && capability->action != kActionClear) {
        return CallResult::kUnknownAction;
    }

    // 3. Ціль мусить бути живою. Handle у SENS непрозорий; застарілий handle
    //    не має права звертатися до звільненого вузла.
    if (!target.is_alive(handle)) {
        return CallResult::kTargetMissing;
    }

    return target.apply(handle, capability->action) ? CallResult::kApplied
                                                    : CallResult::kTargetMissing;
}

}  // namespace sens_godot
