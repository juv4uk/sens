//! Contract 13 · відповідність доменних таблиць вимогам K13.2 / K13.3.
//!
//! **Навіщо цей файл.** Інші C13-свідки доводять, що SENS *читає* таблиці й
//! *виконує* окремі `def`. Тут перевіряється сама **форма образу мови** проти
//! того, що вимагає `contracts/language-contract-13-proposal.lisp`:
//! повнота координат, ширина, провідні нулі, унікальність ключів, відсутність
//! неоднозначних проєкцій і — головне — **чесна межа**: які обов'язкові поля
//! рядка Domain Table 2 у таблицях ще не існують.
//!
//! **Хто що робить.** Файли таблиць читає SENS через публічні `читати-файл`
//! / `читати-всі` (не Rust-парсер). SENS же рахує рядки, ключі й непорожні
//! `def`. Rust лише порівнює повернені дані з очікуванням. Це **перевірка
//! структури даних**, а не доказ законів чи виконання: закони й допуск
//! рядків лишаються `NOT_VERIFIED`, поки в таблицях немає полів law/proof.
//!
//! **Як читати червоний результат.** Тести з пометкою «ХРАПОВИК» (ratchet, «храповик») падають
//! у двох випадках: образ погіршився (втрачено `def`, зламано координату) або
//! образ **покращився**, а очікування застаріло. У другому разі оновіть
//! цифри свідомо — це і є фіксація прогресу до C13.

use sens::Session;

#[path = "support/text_io.rs"]
mod text_io;
use text_io::load_sens_text_io;

/// Кількість рядків, яку мусить мати повна таблиця домену `Dn`.
fn full_rows(n: u32) -> usize {
    1usize << n
}

/// Нижня межа непорожніх `def` за доменом на 12.12.2026 (сума — 988).
/// Може лише зростати: зменшення — регресія, а не міграція (так
/// втрачалися чотири D4-тіла в комітах 9 грудня).
const DEF_FLOOR: [(u32, usize); 11] = [
    (1, 0),
    (2, 0),
    (3, 0),
    (4, 4),
    (5, 8),
    (6, 16),
    (7, 0),
    (8, 64),
    (9, 128),
    (10, 256),
    (11, 512),
];

struct Census {
    /// Ключі рядків у порядку файлу.
    keys: Vec<String>,
    /// Надрукований перший рядок таблиці (для перевірки форми рядка).
    first_row: String,
    /// Скільки рядків мають непорожнє `(def …)`.
    nonempty_defs: usize,
}

fn lib_path(relative: &str) -> String {
    std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../..")
        .join(relative)
        .canonicalize()
        .unwrap_or_else(|error| panic!("{relative}: шлях мусить існувати: {error}"))
        .to_string_lossy()
        .replace('\\', "/")
        .replace('"', "\\\"")
}

fn session_with_core() -> Session {
    let mut session = Session::bare();
    load_sens_text_io(&mut session);
    let core = std::fs::read_to_string(
        std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../lib/domains/core.sx"),
    )
    .expect("lib/domains/core.sx мусить бути читабельним");
    sens::eval_program(&core, &mut session)
        .unwrap_or_else(|error| panic!("SENS-ядро таблиць не завантажилось: {error:?}"));
    session
}

/// Витягти всі `"…"`-літерали верхнього рівня з надрукованого списку рядків.
fn quoted_tokens(printed: &str) -> Vec<String> {
    let mut out = Vec::new();
    let mut current = String::new();
    let mut inside = false;
    for ch in printed.chars() {
        match (inside, ch) {
            (false, '"') => inside = true,
            (true, '"') => {
                out.push(std::mem::take(&mut current));
                inside = false;
            }
            (true, c) => current.push(c),
            _ => {}
        }
    }
    out
}


/// SENS читає `dN.sx` і повертає перепис таблиці.
///
/// **Шлях читання.** Текст дає хост-можливість `читати-сирий-текст-файла`
/// (декодер UTF-8 живе в Rust/REPL: мова двійкова, Unicode — лише проєкція на
/// межі; рішення власника 12.12.2026). Те саме викликає публічний `читати-файл`.
/// Розбір форм (`читати-всі`), обхід рядків і підрахунок виконує SENS.
fn census(session: &mut Session, n: u32) -> Census {
    let path = lib_path(&format!("lib/domains/d{n}.sx"));
    // Усі цикли — хвостові: глибина рекурсії лишається сталою навіть на D10.
    let program = format!(
        r#"(визначити р{n} (читати-сирий-текст-файла "{path}"))
           (визначити т{n} (перше (читати-всі (перше (решта р{n})))))
           (визначити ключі-до{n}
             (функція (с а)
               (за-умовою
                 ((порожнє? с) а)
                 (так (ключі-до{n} (решта с) (сполучити (ключ-рядка (перше с)) а))))))
           (визначити непорожні{n}
             (функція (с к)
               (за-умовою
                 ((порожнє? с) к)
                 ((порожнє? (перше (решта (означення-рядка (перше с)))))
                  (непорожні{n} (решта с) к))
                 (так (непорожні{n} (решта с) (додати-1 к))))))
           (список (однакові? (перше р{n}) (як-є decoded))
                   (непорожні{n} (рядки-таблиці т{n}) 0)
                   (ключі-до{n} (рядки-таблиці т{n}) (як-є ())))"#
    );
    let result = sens::eval_program(&program, session)
        .unwrap_or_else(|error| panic!("D{n}: SENS не зміг прорахувати таблицю: {error:?}"));
    let printed = result.value.to_string();
    assert!(
        printed.starts_with("(так "),
        "D{n}: декодер SENS відхилив файл таблиці: {printed:.80}"
    );
    let count_text: String = printed["(так ".len()..]
        .chars()
        .take_while(|c| c.is_ascii_digit())
        .collect();
    let nonempty_defs = count_text
        .parse()
        .unwrap_or_else(|_| panic!("D{n}: очікував число непорожніх def, а отримав {printed:.80}"));
    // Акумулятор будував список з кінця.
    let mut keys = quoted_tokens(&printed);
    keys.reverse();

    // Перший рядок читаємо окремим малим запитом: у великому списку ключів
    // лапки перших рядків змішалися б із ключами.
    let first = sens::eval_program(&format!("(перше (рядки-таблиці т{n}))"), session)
        .unwrap_or_else(|error| panic!("D{n}: не вдалося взяти перший рядок: {error:?}"));
    Census {
        keys,
        first_row: first.value.to_string(),
        nonempty_defs,
    }
}

/// Читання D10/D11 крізь SENS коштує десятки секунд (кожен байт — комірка),
/// тож перепис робиться один раз на процес і ділиться між свідками.
fn all_censuses() -> &'static [(u32, Census)] {
    static CENSUSES: std::sync::OnceLock<Vec<(u32, Census)>> = std::sync::OnceLock::new();
    CENSUSES.get_or_init(|| {
        let mut session = session_with_core();
        (1..=11).map(|n| (n, census(&mut session, n))).collect()
    })
}

fn binary(i: usize, width: u32) -> String {
    format!("{i:0width$b}", width = width as usize)
}

#[test]
fn c13_every_table_key_is_a_unique_exact_width_coordinate_with_leading_zeroes() {
    // K13.2: duplicate-coordinate → reject; domain-identity = точна ширина;
    // K13.3: перевірка coordinate-width і leading-zeroes.
    for (n, census) in all_censuses().iter() {
        let n = *n;
        let mut seen = std::collections::HashSet::new();
        for key in &census.keys {
            assert_eq!(
                key.len(),
                n as usize,
                "D{n}: ключ {key:?} має ширину {}, а домен — {n} біт(и); провідні нулі не можна втрачати",
                key.len()
            );
            assert!(
                key.bytes().all(|b| b == b'0' || b == b'1'),
                "D{n}: ключ {key:?} не двійковий"
            );
            assert!(seen.insert(key.clone()), "D{n}: дублікат координати {key}");
        }
    }
}

#[test]
fn c13_d1_to_d10_tables_are_complete_and_ordered() {
    // Власник ратифікував D1–D10 повністю (D10 — 1024/1024): кожна координата
    // рівно один раз, у зростальному порядку. Відсутність рядка — дефект таблиці,
    // а не «невикличний резидент».
    for (n, census) in all_censuses().iter().filter(|(n, _)| *n <= 10) {
        let n = *n;
        assert_eq!(
            census.keys.len(),
            full_rows(n),
            "D{n}: таблиця має {} рядків із {} можливих координат",
            census.keys.len(),
            full_rows(n)
        );
        for (i, key) in census.keys.iter().enumerate() {
            assert_eq!(
                key,
                &binary(i, n),
                "D{n}: рядок {i} мусить мати координату {}, а має {key}",
                binary(i, n)
            );
        }
    }
}

#[test]
fn c13_d11_is_an_explicitly_incomplete_working_domain() {
    // ХРАПОВИК. D11 — робочий домен розширення (AGENTS.md), а не повна драбина:
    // 512 із 2048 (вікно 768..=1279). Тест фіксує це як факт, щоб жодне зведення не видавало D11
    // за повний. Коли D11 зросте — оновіть цифру свідомо.
    let census = all_censuses()
        .iter()
        .find(|(n, _)| *n == 11)
        .map(|(_, c)| c)
        .expect("D11 прораховано");
    assert_eq!(
        census.keys.len(),
        512,
        "D11 має {} рядків із {}; змінилась межа заповненості — оновіть ХРАПОВИК і STATUS.uk.md",
        census.keys.len(),
        full_rows(11)
    );
    // Заповнена частина — суцільне вікно координат, а не початок простору:
    // 512 селекторних координат 01100000000..10011111111 (768..=1279 із 2048),
    // тобто D10-батьки 0110000000..1001111111 із суфіксом 0/1.
    let first = usize::from_str_radix(&census.keys[0], 2).expect("двійковий ключ");
    assert_eq!(first, 768, "D11: вікно мусить починатися з координати 768");
    for (i, key) in census.keys.iter().enumerate() {
        assert_eq!(
            key,
            &binary(first + i, 11),
            "D11: рядок {i} мусить продовжувати суцільне вікно від 768"
        );
    }
}

#[test]
fn c13_definition_counts_never_drop_below_the_recorded_floor() {
    // ХРАПОВИК. 988 непорожніх `def`: 4 (D4) + 984 похідні селектори c[ad]+r.
    // Падіння = регресія (генерація вже раз губила D4-тіла).
    let censuses = all_censuses();
    let mut total = 0usize;
    for (n, floor) in DEF_FLOOR {
        let c = &censuses[(n - 1) as usize].1;
        assert!(
            c.nonempty_defs >= floor,
            "D{n}: непорожніх def {} < збереженої межі {floor} — означення втрачено",
            c.nonempty_defs
        );
        total += c.nonempty_defs;
    }
    assert!(total >= 988, "усього def {total} < 988");
}

#[test]
fn c13_rows_without_a_body_are_the_declared_not_verified_majority() {
    // Скільки рядків мають `(def ())`. Це НЕ «невикличні»: порожнє означення
    // означає або kernel-примітив, або ще не перенесене тіло — розрізнити їх
    // таблиця не вміє (немає поля `kind`). Тест публікує цифру, яку C13 мусить
    // звести до нуля `NOT_VERIFIED`.
    let censuses = all_censuses();
    let rows: usize = censuses.iter().map(|(_, c)| c.keys.len()).sum();
    let with_def: usize = censuses.iter().map(|(_, c)| c.nonempty_defs).sum();
    let without = rows - with_def;
    eprintln!(
        "C13 · рядків {rows}; з тілом {with_def}; без тіла (NOT_VERIFIED) {without}"
    );
    assert_eq!(rows, 2558, "загальна кількість рядків таблиць змінилась");
    assert_eq!(
        without,
        rows - with_def,
        "арифметика звіту розійшлась"
    );
    assert!(
        without > 0,
        "усі рядки мають тіло: оновіть STATUS.uk.md — C13 перейшов межу «NOT_VERIFIED»"
    );
}

// ---------------------------------------------------------------------------
// Row schema: що вимагає K13.2 і що таблиці мають насправді.
// ---------------------------------------------------------------------------

/// Назви полів рядка з надрукованого рядка таблиці: `("0000" (ук …) (укр …) … (def …))`.
/// Йдемо за дужками й лапками; назва поля — слово одразу після `(` на глибині 2.
fn row_field_heads(printed_row: &str) -> Vec<String> {
    let mut heads = Vec::new();
    let mut depth = 0usize;
    let mut in_string = false;
    let mut escaped = false;
    let mut chars = printed_row.chars().peekable();
    while let Some(ch) = chars.next() {
        if in_string {
            match (escaped, ch) {
                (true, _) => escaped = false,
                (false, '\\') => escaped = true,
                (false, '"') => in_string = false,
                _ => {}
            }
            continue;
        }
        match ch {
            '"' => in_string = true,
            '(' => {
                depth += 1;
                if depth == 2 {
                    let mut name = String::new();
                    while let Some(&next) = chars.peek() {
                        if next.is_whitespace() || next == '(' || next == ')' {
                            break;
                        }
                        name.push(next);
                        chars.next();
                    }
                    heads.push(name);
                }
            }
            ')' => depth = depth.saturating_sub(1),
            _ => {}
        }
    }
    heads
}

/// Обов'язкові поля рядка за `K13.2 required-row-fields` пропозиції.
fn required_row_fields_from_proposal(session: &mut Session) -> Vec<String> {
    let path = lib_path("contracts/language-contract-13-proposal.lisp");
    let program = format!(r#"(перше (читати-всі (читати-файл "{path}")))"#);
    let printed = sens::eval_program(&program, session)
        .unwrap_or_else(|error| panic!("SENS не прочитав пропозицію C13: {error:?}"))
        .value
        .to_string();
    let marker = "required-row-fields";
    let lower = printed.to_lowercase();
    let start = lower
        .find(marker)
        .unwrap_or_else(|| panic!("у пропозиції C13 немає {marker}"))
        + marker.len();
    // Пара `(ключ . (a b c))` друкується як `(ключ a b c)`: поля йдуть одразу за
    // назвою до першої дужки (закриття пари або початок вкладеної форми).
    let rest = &printed[start..];
    let end = rest
        .find(|c| c == '(' || c == ')')
        .expect("список обов'язкових полів мусить закриватися");
    rest[..end]
        .split_whitespace()
        .map(|s| s.to_lowercase())
        .collect()
}

#[test]
fn c13_proposal_row_fields_are_a_known_gap_against_the_real_tables() {
    // ХРАПОВИК. Це головний свідок готовності до C13: K13.2 вимагає 13 полів
    // рядка, а таблиці сьогодні несуть лише ідентичність (ключ), поверхні й
    // definition (+ пояснювальний `semantics`, який K13.2 законом не вважає).
    // Решта — `NOT_VERIFIED`. Коли з'явиться schema v2, цей тест мусить
    // впасти і вимагати переписати очікування.
    let mut session = session_with_core();
    let required = required_row_fields_from_proposal(&mut session);
    eprintln!("C13 · K13.2 required-row-fields ({}): {required:?}", required.len());
    assert_eq!(
        required.len(),
        13,
        "K13.2 змінила перелік обов'язкових полів: {required:?}"
    );

    // Усі 11 таблиць мають однакову форму рядка — перевіряємо кожну.
    let heads_per_domain: Vec<(u32, Vec<String>)> = all_censuses()
        .iter()
        .map(|(n, census)| (*n, row_field_heads(&census.first_row)))
        .collect();
    let first = &heads_per_domain[0].1;
    for (n, heads) in &heads_per_domain {
        assert_eq!(heads, first, "D{n}: форма рядка відрізняється від D1");
    }
    assert_eq!(
        first.len(),
        8,
        "форма рядка змінилась (було 8 полів: ук укр san en lisp sym semantics def): {first:?}"
    );

    // Які обов'язкові поля C13 таблиці покривають: surfaces ← ук/укр/san/en/lisp/sym,
    // definition ← def, identity ← ключ рядка. Решта відсутня.
    let covered = ["identity", "surfaces", "definition"];
    let missing: Vec<&String> = required
        .iter()
        .filter(|field| !covered.contains(&field.as_str()))
        .collect();
    eprintln!("C13 · відсутні обов'язкові поля рядка ({}): {missing:?}", missing.len());
    assert_eq!(
        missing.len(),
        10,
        "розрив K13.2↔таблиці змінився: {missing:?}. Якщо ви додали поля schema v2 — оновіть ХРАПОВИК і STATUS.uk.md"
    );
    for expected in [
        "role", "kind", "signature", "law", "proof", "exact-dependencies",
        "independent-states", "capabilities", "resource-bounds", "provenance",
    ] {
        assert!(
            missing.iter().any(|field| field.as_str() == expected),
            "очікувалось, що поле {expected} відсутнє в таблицях, а воно {missing:?}"
        );
    }
}

#[test]
fn c13_no_projection_is_ambiguous_across_functional_domains() {
    // K13.2: ambiguous-projection → reject. Українська проєкція має вести до
    // однієї координати у функціональних доменах (D1–D6, D8–D11). D7 — текстові
    // дані: 33 рядки керівних кодів мають порожню поверхню, це не неоднозначність.
    let mut seen: std::collections::HashMap<String, (u32, String)> =
        std::collections::HashMap::new();
    for n in [1u32, 2, 3, 4, 5, 6, 8, 9, 10, 11] {
        let source = std::fs::read_to_string(
            std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
                .join(format!("../../lib/domains/d{n}.sx")),
        )
        .unwrap_or_else(|error| panic!("D{n}: {error}"));
        // Тут Rust лише збирає ПОВЕРХНІ як рядки для перевірки унікальності.
        // Це перевірка даних, а не парсинг мови.
        for line in source.lines().filter(|l| l.trim_start().starts_with("(\"")) {
            let key = line.split('"').nth(1).expect("ключ рядка").to_string();
            let surface = line
                .split("(укр \"")
                .nth(1)
                .and_then(|rest| rest.split('"').next())
                .unwrap_or("")
                .to_string();
            if surface.is_empty() {
                continue;
            }
            if let Some((other_n, other_key)) = seen.insert(surface.clone(), (n, key.clone())) {
                panic!(
                    "поверхня {surface:?} неоднозначна: D{other_n}:{other_key} і D{n}:{key}"
                );
            }
        }
    }
    assert!(
        seen.len() > 2000,
        "у функціональних доменах знайдено лише {} поверхонь — розбір не спрацював",
        seen.len()
    );
}

#[test]
fn c13_d7_has_exactly_the_documented_reserved_cells_without_a_surface() {
    // D7 ратифіковано як 126/128: 128 клітинок, з яких 33 (коди 0–31 і 127)
    // не мають друкованої поверхні. Тест фіксує це як факт, щоб «порожній
    // рядок D7» не плутали з відсутнім або невикличним резидентом.
    let source = std::fs::read_to_string(
        std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../lib/domains/d7.sx"),
    )
    .expect("d7.sx");
    let mut empty = Vec::new();
    for line in source.lines().filter(|l| l.trim_start().starts_with("(\"")) {
        let key = line.split('"').nth(1).expect("ключ").to_string();
        if line.contains("(укр \"\")") {
            empty.push(key);
        }
    }
    assert_eq!(empty.len(), 33, "кількість D7-клітинок без поверхні змінилась: {empty:?}");
    for key in &empty {
        let code = usize::from_str_radix(key, 2).expect("двійковий ключ");
        assert!(
            code < 32 || code == 127,
            "порожня поверхня на друкованому коді {code} ({key})"
        );
    }
}


#[test]
fn c13_domain_coordinate_round_trip_preserves_domain_width_and_leading_zeroes() {
    use sens::domain_ladder::DomainCoordinate;
    use sens::DomainIdentity;

    // Перевіряємо кожне точне слово D1–D10, а не вибрані приклади:
    // 2 + 4 + ... + 1024 = 2046 координат. Результат не залежить від
    // байтового порядку хоста: identity зберігає саме пару (width, bits).
    for width in 1u8..=10 {
        for bits in 0..(1u16 << width) {
            let coordinate = DomainCoordinate::new(width, bits)
                .unwrap_or_else(|| panic!("D{width}:{bits} мусить бути точною координатою"));
            let identity = DomainIdentity::from_coordinate(coordinate);

            assert_eq!(identity.width(), usize::from(width), "ширина D{width}:{bits}");
            assert_eq!(identity.packed_bits(), bits, "payload D{width}:{bits}");
            assert_eq!(identity.coordinate(), coordinate, "зворотна координата D{width}:{bits}");

            // Видимий запис є exact-width: жоден провідний нуль не зникає.
            let visible = coordinate.видимі_біти();
            assert_eq!(visible.len(), usize::from(width), "довжина D{width}:{bits}");
            assert!(
                visible.bytes().all(|byte| matches!(byte, b'0' | b'1')),
                "не двійковий видимий запис {visible:?}"
            );
            assert_eq!(
                DomainCoordinate::з_видимих_бітів(&visible),
                Some(coordinate),
                "видимий round-trip D{width}:{bits} → {visible}"
            );

            if width < 10 {
                let source_word = coordinate
                    .source_word()
                    .unwrap_or_else(|| panic!("D{width}:{bits} має D1–D9 source word"));
                assert_eq!(source_word.width(), usize::from(width));
                assert_eq!(source_word.packed_bits(), bits);
                assert_eq!(source_word.to_string(), visible);
                assert_eq!(DomainIdentity::from_source_word(source_word), identity);
            } else {
                // D10 навмисно не згортається у bounded D1–D9 enum.
                assert!(coordinate.source_word().is_none());
            }
        }
    }
}

#[test]
fn c13_equal_payloads_in_different_domains_remain_distinct_identities() {
    use sens::domain_ladder::DomainCoordinate;
    use sens::DomainIdentity;

    // Один і той самий нульовий payload у D1…D10 — десять різних адрес.
    let zero_identities: std::collections::HashSet<_> = (1u8..=10)
        .map(|width| {
            let coordinate = DomainCoordinate::new(width, 0).expect("нуль у кожній ширині");
            DomainIdentity::from_coordinate(coordinate)
        })
        .collect();

    assert_eq!(
        zero_identities.len(),
        10,
        "однаковий payload не має зливати різні домени"
    );
}

#[test]
fn c13_domain_coordinate_rejects_wrong_width_and_truncated_payloads() {
    use sens::domain_ladder::DomainCoordinate;

    assert!(DomainCoordinate::new(0, 0).is_none());
    assert!(DomainCoordinate::new(11, 0).is_none());
    for width in 1u8..=10 {
        assert!(
            DomainCoordinate::new(width, 1u16 << width).is_none(),
            "D{width} мусить відхилити payload поза точною шириною"
        );
    }

    assert_eq!(DomainCoordinate::з_видимих_бітів(""), None);
    assert_eq!(DomainCoordinate::з_видимих_бітів("2"), None);
    assert_eq!(DomainCoordinate::з_видимих_бітів("001x"), None);
    assert_eq!(DomainCoordinate::з_видимих_бітів("00000000000"), None);
}
