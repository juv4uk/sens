#pragma once
#include <godot_cpp/classes/script_language_extension.hpp>
#include <godot_cpp/variant/variant.hpp>
using namespace godot;

// G0 proves native ScriptLanguageExtension registration only.
// ScriptExtension, parsing, validation, and SENS execution are G1 work.
class SensScriptLanguage final : public ScriptLanguageExtension {
    GDCLASS(SensScriptLanguage, ScriptLanguageExtension)
protected:
    static void _bind_methods();
public:
    SensScriptLanguage() = default;
    ~SensScriptLanguage() override = default;
    String _get_name() const override;
    String _get_type() const override;
    String _get_extension() const override;
    PackedStringArray _get_recognized_extensions() const override;
};
