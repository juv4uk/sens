#include "sens_script_language.h"
void SensScriptLanguage::_bind_methods() {}
String SensScriptLanguage::_get_name() const { return "SENS"; }
String SensScriptLanguage::_get_type() const { return "SENS"; }
String SensScriptLanguage::_get_extension() const { return "sens"; }
PackedStringArray SensScriptLanguage::_get_recognized_extensions() const {
    PackedStringArray extensions;
    extensions.push_back("sens");
    return extensions;
}
