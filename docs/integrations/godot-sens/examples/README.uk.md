# Приклад: ігрова логіка мовою SENS

`player.sens` — справжня програма SENS, яка керує вузлом Godot через **дві
оголошені здатності**.

## Що тут важливо

**Жодного примітива.** `godot-node-handle`, `godot-node-set-property`,
`godot-node-get-property` — це host-здатності, зареєстровані ззовні. Мова про
них не знає: без реєстрації `(godot-node-handle "Player")` дає `UnknownSymbol`.

**Семантика належить SENS.** `визначити`, `список` — мовні форми. Порядок
обчислення, зв'язування імен і результат визначає мова, не міст.

## Як це перевіряється без Godot

`crates/sens/tests/godot_bridge_capabilities.rs` реєструє ті самі здатності
заглушками й перевіряє шість тверджень:

| Тест | Що доводить |
| :--- | :--- |
| `a_sens_program_changes_a_node_property_through_one_declared_capability` | критерій 4: одна дозволена здатність |
| `an_undeclared_capability_is_rejected_by_the_language_not_the_bridge` | критерії 7+8: відмова — помилка SENS зі `span` |
| `an_unknown_capability_name_is_an_unknown_symbol` | критерій 7: назви не існує |
| `the_same_program_runs_outside_godot_with_a_comparable_result` | критерій 6: parity-свідок |
| `the_bridge_does_not_add_language_primitives` | міст не додає мові нічого |
| `the_denied_call_succeeds_byte_for_byte_once_declared` | позитивний контроль |

## Чого тут ще немає

**Справжнього Godot.** Ці тести доводять сторону SENS. Сторона рушія —
`../smoke/` (власна мова реєструється) і майбутній G1-прототип.

**Разом вони й закриють G1** — коли здатності заглушок заміняться справжнім
мостом.
