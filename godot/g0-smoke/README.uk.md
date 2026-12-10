# GODOT × SENS — G0 native registration smoke

Це мінімальний native GDExtension witness для Godot 4.7.2 stable. Він
перевіряє реєстрацію та зняття з реєстрації власного ScriptLanguageExtension;
це ще не повноцінна мова сценаріїв і не G1.

## Зафіксовані інструменти

- Godot: 4.7.2-stable, Linux x86_64.
- Godot binary SHA-256:
  cadd3204e728a35d3f13adb7fd0d7902636b79f6b95c40c265eb73b6c35329e4.
- Official C++ binding: godotengine/godot-cpp commit
  507ed9d840c01a3c5b2a39af8bb4000bfac30bf5 (tag 10.0.0-stable).
- Godot API generation target: 4.7.
- Build target: Linux x86_64, template_debug, single precision.

## Локальний запуск

З кореня репозиторію:

~~~sh
git clone https://github.com/godotengine/godot-cpp.git godot/g0-smoke/godot-cpp
git -C godot/g0-smoke/godot-cpp checkout 507ed9d840c01a3c5b2a39af8bb4000bfac30bf5
python3 -m pip install --user scons
cd godot/g0-smoke
scons platform=linux arch=x86_64 target=template_debug precision=single
godot --headless --verbose --path project --script res://runner.gd
~~~

runner.gd — тільки тестовий harness: він викликає
GDExtensionManager.load_extension, перевіряє статус і факт завантаження.
Він не інтерпретує та не транслює SENS. Реєстрація мови виконується native
C++ extension; відписка перевіряється під час завершення рушія.

Очікувані маркери:

~~~text
GODOT_G0_LOAD_STATUS=0
GODOT_G0_EXTENSION_LOADED
GODOT_G0_REGISTERED
GODOT_G0_UNREGISTERED
~~~

## Межі доказу

Цей smoke не доводить створення/виконання .sens resource, повну
реалізацію callback-ів ScriptLanguageExtension, ScriptExtension lifecycle,
фізичний T5M decode, SENS runtime embedding, Node capability, CLI parity або
підтримку інших платформ.

Для G1 слід повторно використати наявний crate sens-embed (ABI v6), а не
створювати другий evaluator. Поточний sens_embed_eval приймає UTF-8
projection; він не читає фізичний T5M файл. Фізичний шлях .sens має залишити
Zig транспортним декодером, передавати точні ширини/біти до публічного SENS
API ExactDomainWord / PhysicalT5Program і виконувати програму в SENS runtime.
Godot API залишається host capability, а не новою мовною семантикою SENS.
