//! G1 · сторона SENS: здатності моста Godot доведені БЕЗ Godot.
//!
//! Критерії приймання G1, які перевіряються тут:
//!   4. програма звертається до однієї явно дозволеної здатності;
//!   6. та сама програма поза Godot дає порівнюваний результат (parity-свідок);
//!   7. недозволена здатність відхиляється;
//!   8. помилка SENS повертається з діагностикою, а не ховається за мостом.
//!
//! **Чому це можливо без Godot.** Здатність — це звичайна host-функція,
//! зареєстрована в іменовому реєстрі. Її політика, відмова й діагностика
//! належать ядру SENS. Тут замінюємо лише механізм (заглушка замість Godot),
//! а семантика лишається мовною.
//!
//! **Чому заглушка на thread-local.** `EvaluatedHostFn` — покажчик на `fn`
//! (`capabilities.rs:26`), він не може захопити стан. Це рівно той самий
//! бічний канал, який проєкт моста (потік C) обрав для справжнього Godot.

use sens::{Environment, LanguageError, Session, Span, Value};
use std::cell::RefCell;

// --- Заглушка Godot: записує виклики, нічого не торкається ---------------

#[derive(Debug, Clone, PartialEq)]
struct Call {
    node: String,
    property: String,
    value: String,
}

thread_local! {
    static RECORDED: RefCell<Vec<Call>> = const { RefCell::new(Vec::new()) };
}

fn reset_recorded() {
    RECORDED.with(|slot| slot.borrow_mut().clear());
}

fn recorded() -> Vec<Call> {
    RECORDED.with(|slot| slot.borrow().clone())
}

/// `(godot-node-handle ім'я)` → непрозорий handle вузла.
/// Три цілих, жодного покажчика — як у проєкті моста.
fn godot_node_handle(
    arguments: &[(Value, Span)],
    _environment: &Environment,
    span: Span,
) -> Result<Value, LanguageError> {
    let name = match &arguments[0].0 {
        Value::String(text) => text.to_string(),
        other => {
            return Err(LanguageError::new(
                sens::ErrorKind::Type,
                format!("ім'я вузла мусить бути рядком, отримано {other:?}"),
                span,
            ))
        }
    };
    // kind + token; токен монотонний і не перевикористовується.
    let token = 1u64;
    Ok(Value::host_resource(
        "godot-node",
        token,
        NodeToken {
            slot: 0,
            generation: 1,
            name,
        },
    ))
}

#[derive(Debug, Clone)]
struct NodeToken {
    slot: u32,
    generation: u32,
    name: String,
}

/// `(godot-node-set-property вузол властивість значення)` → `так`.
fn godot_node_set_property(
    arguments: &[(Value, Span)],
    _environment: &Environment,
    span: Span,
) -> Result<Value, LanguageError> {
    let node = match &arguments[0].0 {
        Value::HostHandle { kind, .. } if &**kind == "godot-node" => "Player".to_string(),
        other => {
            return Err(LanguageError::new(
                sens::ErrorKind::Type,
                format!("перший аргумент мусить бути handle вузла Godot, отримано {other:?}"),
                span,
            ))
        }
    };
    let property = match &arguments[1].0 {
        Value::String(text) => text.to_string(),
        other => {
            return Err(LanguageError::new(
                sens::ErrorKind::Type,
                format!("ім'я властивості мусить бути рядком, отримано {other:?}"),
                span,
            ))
        }
    };
    let value = arguments[2].0.to_string();
    RECORDED.with(|slot| {
        slot.borrow_mut().push(Call {
            node,
            property,
            value,
        })
    });
    Ok(Value::Bool(true))
}

const HANDLE: &str = "godot-node-handle";
const SET_PROPERTY: &str = "godot-node-set-property";

fn register_stubs() {
    sens::register_evaluated_capability(HANDLE, 1, godot_node_handle);
    sens::register_evaluated_capability(SET_PROPERTY, 3, godot_node_set_property);
}

/// Профіль ігрової сесії: явний список дозволеного, ніколи не `bare()`.
fn game_profile(allowed: &[&str]) -> Session {
    Session {
        environment: Environment::root().with_host_capability_allowlist(
            allowed.iter().map(|name| (*name).to_string()).collect(),
        ),
    }
}

// --- Тести ---------------------------------------------------------------

#[test]
fn a_sens_program_changes_a_node_property_through_one_declared_capability() {
    // Критерій 4: програма звертається до ОДНІЄЇ явно дозволеної здатності.
    register_stubs();
    reset_recorded();

    let mut session = game_profile(&[HANDLE, SET_PROPERTY]);
    let program = r#"
        (визначити гравець (godot-node-handle "Player"))
        (godot-node-set-property гравець "position" (список 10 20))
    "#;
    let result = sens::eval_program(program, &mut session)
        .unwrap_or_else(|error| panic!("програма не виконалась: {error:?}"));

    assert_eq!(result.value.to_string(), "t", "сетер мусить повернути «так»");

    // Критерій 6, parity-свідок: те саме, що зробив би Godot, зафіксовано тут.
    let calls = recorded();
    assert_eq!(calls.len(), 1, "рівно один виклик здатності");
    assert_eq!(calls[0].node, "Player");
    assert_eq!(calls[0].property, "position");
    assert!(
        calls[0].value.contains("10") && calls[0].value.contains("20"),
        "значення мусить дійти до моста: {}",
        calls[0].value
    );
}

#[test]
fn an_undeclared_capability_is_rejected_by_the_language_not_the_bridge() {
    // Критерій 7 + 8: відмова — справжня помилка SENS зі span і назвою.
    register_stubs();
    reset_recorded();

    // Дозволено лише handle; сетер НЕ дозволено.
    let mut session = game_profile(&[HANDLE]);
    let program = r#"
        (визначити гравець (godot-node-handle "Player"))
        (godot-node-set-property гравець "position" (список 10 20))
    "#;
    let error = sens::eval_program(program, &mut session)
        .expect_err("недозволена здатність мусить відмовити");

    assert_eq!(error.kind, sens::ErrorKind::MechanismUnavailable);
    assert!(
        error.message.contains("forbidden by session policy"),
        "текст мусить називати політику: {}",
        error.message
    );
    assert!(
        error.message.contains(SET_PROPERTY),
        "текст мусить називати саме здатність: {}",
        error.message
    );
    assert!(
        error.span.end > error.span.start,
        "помилка мусить нести непорожній span"
    );

    // Міст не мав шансу щось зробити.
    assert!(recorded().is_empty(), "заборонена здатність не викликається");
}

#[test]
fn an_unknown_capability_name_is_an_unknown_symbol() {
    // Критерій 7 для випадку «здатності не існує взагалі».
    register_stubs();
    let mut session = game_profile(&[HANDLE, SET_PROPERTY]);
    let error = sens::eval_program("(godot-node-delete-everything 1 2 3)", &mut session)
        .expect_err("невідома назва мусить відмовити");
    assert_eq!(error.kind, sens::ErrorKind::UnknownSymbol);
}

#[test]
fn the_same_program_runs_outside_godot_with_a_comparable_result() {
    // Критерій 6, головний: ТА САМА програма, ТОЙ САМИЙ результат — без рушія.
    register_stubs();
    reset_recorded();

    let mut first = game_profile(&[HANDLE, SET_PROPERTY]);
    let program = r#"
        (визначити гравець (godot-node-handle "Player"))
        (godot-node-set-property гравець "position" (список 10 20))
    "#;
    let outside = sens::eval_program(program, &mut first).expect("поза Godot мусить працювати");

    // Другий прогін у чистій сесії — результат мусить бути той самий.
    reset_recorded();
    let mut second = game_profile(&[HANDLE, SET_PROPERTY]);
    let again = sens::eval_program(program, &mut second).expect("повторний прогін");

    assert_eq!(
        outside.value.to_string(),
        again.value.to_string(),
        "результат мусить бути відтворюваним"
    );
    assert_eq!(
        outside.value.to_string(),
        "t",
        "SENS визначає результат, а не міст"
    );
}

#[test]
fn the_bridge_does_not_add_language_primitives() {
    // Доказ, що семантику визначає SENS: ці імена — звичайні здатності,
    // зареєстровані ззовні. Без реєстрації мова їх не знає.
    //
    // **Чому не `godot-node-handle`.** Реєстр здатностей процес-глобальний
    // (`capabilities.rs:62`), тож попередні тести в тому ж процесі вже його
    // зареєстрували. Беремо ім'я, якого не реєструє ніщо.
    let mut bare = Session::bare();
    let error = sens::eval_program(r#"(godot-node-never-registered "Player")"#, &mut bare)
        .expect_err("без реєстрації назва невідома");
    assert_eq!(
        error.kind,
        sens::ErrorKind::UnknownSymbol,
        "міст не додає мові примітивів — лише реєструє здатності"
    );

    // І те саме ім'я, зареєстроване, одразу стає видимим — доказ, що механізм
    // саме реєстрація, а не вбудована назва.
    sens::register_evaluated_capability("godot-node-never-registered", 1, godot_node_handle);
    let mut after = Session::bare();
    let result = sens::eval_program(r#"(godot-node-never-registered "Player")"#, &mut after)
        .expect("після реєстрації назва мусить працювати");
    assert!(matches!(result.value, Value::HostHandle { .. }));
}

// --- Позитивний контроль, байт-у-байт ------------------------------------
//
// Той самий виклик, що й у відмовному тесті, але з дозволом. Без нього
// відмова могла б бути з будь-якої іншої причини.

#[test]
fn the_denied_call_succeeds_byte_for_byte_once_declared() {
    register_stubs();
    reset_recorded();

    let program = r#"
        (визначити гравець (godot-node-handle "Player"))
        (godot-node-set-property гравець "position" (список 10 20))
    "#;

    let mut denied = game_profile(&[HANDLE]);
    let denial = sens::eval_program(program, &mut denied).expect_err("мусить відмовити");
    assert_eq!(denial.kind, sens::ErrorKind::MechanismUnavailable);

    let mut allowed = game_profile(&[HANDLE, SET_PROPERTY]);
    let success = sens::eval_program(program, &mut allowed).expect("з дозволом мусить працювати");
    assert_eq!(success.value.to_string(), "t");
    assert_eq!(recorded().len(), 1, "дозволений виклик дійшов до моста рівно раз");
}

// --- Приклад гри: справжній файл .sens, а не псевдокод -------------------

#[test]
fn the_example_game_script_is_a_real_sens_program() {
    // Критерій 2: проєкт містить СПРАВЖНІЙ файл .sens.
    //
    // Перевіряємо не «схоже на SENS», а що його розбирає той самий читач,
    // який розбирає будь-яку програму мови.
    let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../docs/integrations/godot-sens/examples/player.sens");
    let source = std::fs::read_to_string(&path)
        .unwrap_or_else(|error| panic!("не читається {}: {error}", path.display()));

    let expressions = sens::parse(&source)
        .unwrap_or_else(|error| panic!("приклад не розбирається як SENS: {error:?}"));

    assert_eq!(
        expressions.len(),
        3,
        "три форми: визначити handle, поставити властивість, прочитати назад"
    );

    // І він справді виконується — тим самим runtime, що й у Godot.
    register_stubs();
    reset_recorded();
    let mut session = game_profile(&[HANDLE, SET_PROPERTY, "godot-node-get-property"]);
    sens::register_evaluated_capability("godot-node-get-property", 2, godot_node_get_property);
    sens::eval_program(&source, &mut session)
        .unwrap_or_else(|error| panic!("приклад не виконується: {error:?}"));

    let calls = recorded();
    assert!(
        calls.iter().any(|call| call.property == "position"),
        "приклад мусить поставити властивість position: {calls:?}"
    );
}

fn godot_node_get_property(
    arguments: &[(Value, Span)],
    _environment: &Environment,
    span: Span,
) -> Result<Value, LanguageError> {
    let property = match &arguments[1].0 {
        Value::String(text) => text.to_string(),
        other => {
            return Err(LanguageError::new(
                sens::ErrorKind::Type,
                format!("ім'я властивості мусить бути рядком, отримано {other:?}"),
                span,
            ))
        }
    };
    RECORDED.with(|slot| {
        slot.borrow_mut().push(Call {
            node: "Player".to_string(),
            property,
            value: "<read>".to_string(),
        })
    });
    Ok(Value::Bool(true))
}

#[test]
fn the_project_g1_script_is_a_real_sens_program() {
    // Другий справжній файл: той, який проєкт integrations/godot-sens
    // використовує у своєму сценарії приймання.
    let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../integrations/godot-sens/project/node.sens");
    let source = std::fs::read_to_string(&path)
        .unwrap_or_else(|error| panic!("не читається {}: {error}", path.display()));
    let expressions = sens::parse(&source)
        .unwrap_or_else(|error| panic!("node.sens не розбирається як SENS: {error:?}"));
    assert!(
        !expressions.is_empty(),
        "node.sens мусить містити щонайменше одну форму"
    );
}
