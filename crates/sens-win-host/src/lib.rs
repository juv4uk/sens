//! Windows-native host capabilities for SENS.
//!
//! # Навіщо окремий крейт
//!
//! `sens-host` дає переносний шар (файли, процеси, TCP, годинник). Цей крейт
//! дає **прямий доступ до заліза через Win32** — без сторонніх крейтів, без
//! `windows-sys`, без SDK-заголовків. Той самий патерн уже застосований у
//! `crates/sens-host/src/platform.rs:98` (`#[link(name = "kernel32")]` +
//! `extern "system"`).
//!
//! # Три окремі стани, які не можна змішувати
//!
//! 1. **Реєстрація** — `install()` додає іменовану спецформу в реєстр.
//! 2. **Підтримка платформи** — `#[cfg(windows)]`; на інших платформах
//!    `install()` нічого не реєструє.
//! 3. **Дозвіл сесії** — `Environment::with_host_capability_allowlist`.
//!
//! Реєстрація НЕ означає дозволу. Програма побачить можливість лише тоді,
//! коли сесія її явно дозволила. Це вимога #6709, і вона тут структурна,
//! а не домовленість.
//!
//! # Чому повертаємо D12, а не `f64`
//!
//! SENS несе точну ширину як частину ідентичності. `BinaryNumber` з
//! `from_numeric_domain_bits` приймає лише ратифіковані ширини:
//! `w >= 12`, `w % 12 == 0`, `w / 12` — степінь двійки
//! (`crates/sens/src/binary_number.rs:482-484`). Тому лічильник процесорів
//! повертається як **D12** — найменший ратифікований домен, достатній для
//! 4095 процесорів.
//!
//! # Чого цей крейт НЕ робить
//!
//! Не торкається семантики SENS. Не додає примітивів мови. Не змінює
//! `crates/sens`. Уся робота з Win32 живе тут.

#![deny(unsafe_op_in_unsafe_fn)]

#[cfg(all(windows, target_arch = "x86_64"))]
use sens::{Environment, ErrorKind, LanguageError, Span, Value};

/// Лічильник логічних процесорів.
///
/// Ім'я — поверхня SENS, не назва Win32 API. `GetActiveProcessorCount` —
/// механізм за нею, і його можна замінити, не змінюючи програми.
pub const PROCESSOR_COUNT: &str = "система-процесорів";

/// Найменша ратифікована ширина домену (`binary_number.rs:482-484`).
pub const PROCESSOR_COUNT_WIDTH: usize = 12;

/// Найбільше значення, яке вміщується в D12.
pub const PROCESSOR_COUNT_MAX: u32 = (1 << PROCESSOR_COUNT_WIDTH) - 1;

/// Зареєструвати можливості цього крейта.
///
/// На не-Windows це нічого не робить: підтримка платформи — окремий стан.
pub fn install() {
    #[cfg(all(windows, target_arch = "x86_64"))]
    {
        sens::register_capability(PROCESSOR_COUNT, evaluate_processor_count);
    }
}

/// Імена, які `install()` реєструє на цій платформі.
///
/// Порожній зріз на не-Windows — навмисно, щоб виклик міг перевірити
/// підтримку платформи без `cfg` у своєму коді.
pub fn platform_capabilities() -> &'static [&'static str] {
    #[cfg(all(windows, target_arch = "x86_64"))]
    {
        &[PROCESSOR_COUNT]
    }
    #[cfg(not(all(windows, target_arch = "x86_64")))]
    {
        &[]
    }
}

#[cfg(all(windows, target_arch = "x86_64"))]
fn evaluate_processor_count(
    arguments: &[(Value, Span)],
    _environment: &Environment,
    span: Span,
) -> Result<Value, LanguageError> {
    if !arguments.is_empty() {
        return Err(LanguageError::new(
            ErrorKind::Arity,
            format!("{PROCESSOR_COUNT} expects exactly zero arguments"),
            span,
        ));
    }

    let count = observed_processor_count();
    if count == 0 {
        return Err(LanguageError::new(
            ErrorKind::MechanismUnavailable,
            format!("{PROCESSOR_COUNT}: GetActiveProcessorCount reported zero processors"),
            span,
        ));
    }
    if count > PROCESSOR_COUNT_MAX {
        return Err(LanguageError::new(
            ErrorKind::NumericOverflow,
            format!(
                "{PROCESSOR_COUNT}: {count} processors exceed the exact D{PROCESSOR_COUNT_WIDTH} domain"
            ),
            span,
        ));
    }

    exact_word(count)
}

/// Побудувати точне D12-слово зі значення.
///
/// `bits` — старший біт першим, рівно `PROCESSOR_COUNT_WIDTH` елементів:
/// саме та форма, яку очікує `from_numeric_domain_bits`.
#[cfg(all(windows, target_arch = "x86_64"))]
fn exact_word(value: u32) -> Result<Value, LanguageError> {
    let bits: Vec<u8> = (0..PROCESSOR_COUNT_WIDTH)
        .rev()
        .map(|shift| ((value >> shift) & 1) as u8)
        .collect();
    // Ширина й довжина слова перевірені вище, тому None тут неможливий.
    // Якщо він усе ж станеться, це дефект коду, а не вхідних даних.
    let exact = sens::BinaryNumber::from_numeric_domain_bits(PROCESSOR_COUNT_WIDTH, &bits)
        .expect("checked D12 word is always a ratified exact numeric domain");
    Ok(Value::BinaryNumber(Box::new(exact)))
}

/// Скільком логічним процесорам доступний цей процес.
///
/// `GetActiveProcessorCount(ALL_PROCESSOR_GROUPS)` повертає суму по всіх
/// групах, тому на машинах із понад 64 процесорами дає правильне число —
/// на відміну від `SYSTEM_INFO.dwNumberOfProcessors`, яке обмежене однією
/// групою. Це також єдина функція без структури: менше ризику помилитися
/// в layout.
#[cfg(all(windows, target_arch = "x86_64"))]
fn observed_processor_count() -> u32 {
    /// `ALL_PROCESSOR_GROUPS` з `winnt.h`.
    const ALL_PROCESSOR_GROUPS: u16 = 0xFFFF;

    #[link(name = "kernel32")]
    extern "system" {
        fn GetActiveProcessorCount(group_number: u16) -> u32;
    }

    // SAFETY: `GetActiveProcessorCount` не приймає вказівників, не пише в
    // пам'ять процесу й не має передумов, крім коректного номера групи.
    // Повернене значення 0 означає помилку й обробляється викликом.
    unsafe { GetActiveProcessorCount(ALL_PROCESSOR_GROUPS) }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn install_does_not_panic_on_any_platform() {
        // Реєстрація на не-Windows — навмисна відсутність підтримки
        // платформи, а не помилка.
        install();
    }

    #[test]
    fn platform_capabilities_match_the_target() {
        let declared = platform_capabilities();
        if cfg!(all(windows, target_arch = "x86_64")) {
            assert_eq!(declared, &[PROCESSOR_COUNT]);
        } else {
            assert!(
                declared.is_empty(),
                "non-Windows targets must declare no Win32 capabilities, got {declared:?}"
            );
        }
    }

    #[test]
    fn d12_holds_the_documented_range() {
        // Верхня межа домену — властивість мови, не хоста.
        assert_eq!(PROCESSOR_COUNT_WIDTH, 12);
        assert_eq!(PROCESSOR_COUNT_MAX, 4095);
    }
}
