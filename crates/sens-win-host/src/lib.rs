//! Windows-native host capabilities for SENS.
//!
//! Win32 is the implementation substrate; the evaluator and all language
//! semantics remain owned by SENS. Registration, target support and per-session
//! grants are separate states. This crate currently exposes read-only CPU
//! topology observations only.

#![deny(unsafe_op_in_unsafe_fn)]

#[cfg(all(windows, target_arch = "x86_64"))]
use sens::{Environment, ErrorKind, LanguageError, Span, Value};

/// Surface name for the system-wide active logical processor count.
pub const PROCESSOR_COUNT: &str = "система-процесорів";

/// The Win32 API returns a DWORD. D48 is the first admitted signed domain
/// whose positive range contains every possible u32 result.
pub const PROCESSOR_COUNT_WIDTH: usize = 48;
pub const PROCESSOR_COUNT_MAX: u64 = (1u64 << (PROCESSOR_COUNT_WIDTH - 1)) - 1;

/// Surface name for physically installed RAM, in kibibytes.
///
/// `GetPhysicallyInstalledSystemMemory` returns kilobytes from SMBIOS, not the
/// OS-visible total: firmware reservations and integrated graphics carve-outs
/// are already subtracted. The two numbers legitimately differ, so this
/// surface says what it measures.
pub const PHYSICAL_MEMORY_KB: &str = "система-память-кілобайтів";

/// A 64-bit kibibyte count needs a domain whose positive range covers it.
/// D48 positive maximum is 2^47-1 KiB — about 128 PiB, far beyond any machine.
pub const PHYSICAL_MEMORY_KB_WIDTH: usize = 48;

/// Surface name for the number of active Windows processor groups.
pub const PROCESSOR_GROUP_COUNT: &str = "система-груп-процесорів";

/// The Win32 API returns a WORD. D24 contains its entire unsigned range.
pub const PROCESSOR_GROUP_COUNT_WIDTH: usize = 24;
pub const PROCESSOR_GROUP_COUNT_MAX: u64 =
    (1u64 << (PROCESSOR_GROUP_COUNT_WIDTH - 1)) - 1;

/// Register this crate's capabilities. On other targets this is a no-op:
/// registration does not imply platform support or session permission.
pub fn install() {
    #[cfg(all(windows, target_arch = "x86_64"))]
    {
        sens::register_capability(PROCESSOR_COUNT, evaluate_processor_count);
        sens::register_capability(PROCESSOR_GROUP_COUNT, evaluate_processor_group_count);
        sens::register_capability(PHYSICAL_MEMORY_KB, evaluate_physical_memory_kb);
    }
}

/// Names registered by this crate on the current target.
pub fn platform_capabilities() -> &'static [&'static str] {
    #[cfg(all(windows, target_arch = "x86_64"))]
    {
        &[PROCESSOR_COUNT, PROCESSOR_GROUP_COUNT, PHYSICAL_MEMORY_KB]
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
    exact_word(count, PROCESSOR_COUNT_WIDTH, PROCESSOR_COUNT, span)
}

#[cfg(all(windows, target_arch = "x86_64"))]
fn evaluate_processor_group_count(
    arguments: &[(Value, Span)],
    _environment: &Environment,
    span: Span,
) -> Result<Value, LanguageError> {
    if !arguments.is_empty() {
        return Err(LanguageError::new(
            ErrorKind::Arity,
            format!("{PROCESSOR_GROUP_COUNT} expects exactly zero arguments"),
            span,
        ));
    }
    let count = u32::from(observed_processor_group_count());
    if count == 0 {
        return Err(LanguageError::new(
            ErrorKind::MechanismUnavailable,
            format!("{PROCESSOR_GROUP_COUNT}: GetActiveProcessorGroupCount reported zero groups"),
            span,
        ));
    }
    exact_word(count, PROCESSOR_GROUP_COUNT_WIDTH, PROCESSOR_GROUP_COUNT, span)
}

#[cfg(all(windows, target_arch = "x86_64"))]
fn evaluate_physical_memory_kb(
    arguments: &[(Value, Span)],
    _environment: &Environment,
    span: Span,
) -> Result<Value, LanguageError> {
    if !arguments.is_empty() {
        return Err(LanguageError::new(
            ErrorKind::Arity,
            format!("{PHYSICAL_MEMORY_KB} expects exactly zero arguments"),
            span,
        ));
    }

    let kibibytes = observed_physical_memory_kb().ok_or_else(|| {
        LanguageError::new(
            ErrorKind::MechanismUnavailable,
            format!(
                "{PHYSICAL_MEMORY_KB}: GetPhysicallyInstalledSystemMemory failed;                  SMBIOS data may be unavailable on this machine"
            ),
            span,
        )
    })?;

    if kibibytes == 0 {
        return Err(LanguageError::new(
            ErrorKind::MechanismUnavailable,
            format!("{PHYSICAL_MEMORY_KB}: firmware reported zero installed memory"),
            span,
        ));
    }

    exact_word_u64(kibibytes, PHYSICAL_MEMORY_KB_WIDTH, PHYSICAL_MEMORY_KB, span)
}

/// Exact-word constructor for a 64-bit observation.
///
/// `exact_word` takes `u32`; RAM in kibibytes does not fit there (16 GiB is
/// 16 777 216 KiB). The bit loop is written to be correct for widths above 32
/// instead of shifting a `u32` past its own range.
#[cfg(all(windows, target_arch = "x86_64"))]
fn exact_word_u64(
    value: u64,
    width: usize,
    surface: &str,
    span: Span,
) -> Result<Value, LanguageError> {
    let positive_max = (1u64 << (width - 1)) - 1;
    if !sens::BinaryNumber::is_numeric_domain_width(width) || value > positive_max {
        return Err(LanguageError::new(
            ErrorKind::NumericOverflow,
            format!("{surface}: observed value {value} does not fit positive D{width}"),
            span,
        ));
    }

    let bits: Vec<u8> = (0..width)
        .rev()
        .map(|shift| if shift < 64 { ((value >> shift) & 1) as u8 } else { 0 })
        .collect();
    let exact = sens::BinaryNumber::from_numeric_domain_bits(width, &bits).ok_or_else(|| {
        LanguageError::new(
            ErrorKind::NumericOverflow,
            format!("{surface}: could not construct exact D{width} result"),
            span,
        )
    })?;
    Ok(Value::BinaryNumber(Box::new(exact)))
}

/// Physically installed RAM in kibibytes, or `None` when firmware data is
/// unavailable.
#[cfg(all(windows, target_arch = "x86_64"))]
fn observed_physical_memory_kb() -> Option<u64> {
    #[link(name = "kernel32")]
    extern "system" {
        fn GetPhysicallyInstalledSystemMemory(total_memory_in_kilobytes: *mut u64) -> i32;
    }

    let mut kibibytes: u64 = 0;
    // SAFETY: the out-parameter is a valid, properly aligned `u64` on this
    // stack frame. The call writes at most one `ULONGLONG` and returns a BOOL;
    // a zero return means the value must not be read, which is checked below.
    let ok = unsafe { GetPhysicallyInstalledSystemMemory(&mut kibibytes) };
    if ok == 0 {
        None
    } else {
        Some(kibibytes)
    }
}

#[cfg(all(windows, target_arch = "x86_64"))]
fn exact_word(value: u32, width: usize, surface: &str, span: Span) -> Result<Value, LanguageError> {
    let positive_max = (1u64 << (width - 1)) - 1;
    if !sens::BinaryNumber::is_numeric_domain_width(width) || u64::from(value) > positive_max {
        return Err(LanguageError::new(
            ErrorKind::NumericOverflow,
            format!("{surface}: observed value {value} does not fit positive D{width}"),
            span,
        ));
    }

    let bits: Vec<u8> = (0..width)
        .rev()
        .map(|shift| if shift < 32 { ((value >> shift) & 1) as u8 } else { 0 })
        .collect();
    let exact = sens::BinaryNumber::from_numeric_domain_bits(width, &bits).ok_or_else(|| {
        LanguageError::new(
            ErrorKind::NumericOverflow,
            format!("{surface}: could not construct exact D{width} result"),
            span,
        )
    })?;
    Ok(Value::BinaryNumber(Box::new(exact)))
}

/// System-wide active logical processors across all processor groups.
#[cfg(all(windows, target_arch = "x86_64"))]
fn observed_processor_count() -> u32 {
    const ALL_PROCESSOR_GROUPS: u16 = 0xFFFF;
    #[link(name = "kernel32")]
    extern "system" {
        fn GetActiveProcessorCount(group_number: u16) -> u32;
    }
    // SAFETY: this API takes only a WORD selector; ALL_PROCESSOR_GROUPS is its
    // documented sentinel, and the function does not dereference caller pointers.
    unsafe { GetActiveProcessorCount(ALL_PROCESSOR_GROUPS) }
}

/// Number of active processor groups.
#[cfg(all(windows, target_arch = "x86_64"))]
fn observed_processor_group_count() -> u16 {
    #[link(name = "kernel32")]
    extern "system" {
        fn GetActiveProcessorGroupCount() -> u16;
    }
    // SAFETY: this zero-argument Win32 query does not access caller memory.
    unsafe { GetActiveProcessorGroupCount() }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn install_does_not_panic_on_any_platform() {
        install();
    }

    #[test]
    fn platform_capabilities_match_the_target() {
        let declared = platform_capabilities();
        if cfg!(all(windows, target_arch = "x86_64")) {
            assert_eq!(
                declared,
                &[PROCESSOR_COUNT, PROCESSOR_GROUP_COUNT, PHYSICAL_MEMORY_KB]
            );
        } else {
            assert!(declared.is_empty(), "non-Windows targets must declare no Win32 capabilities");
        }
    }

    #[test]
    fn d48_covers_the_full_win32_dword_counter_range() {
        assert_eq!(PROCESSOR_COUNT_WIDTH, 48);
        assert!(PROCESSOR_COUNT_MAX >= u64::from(u32::MAX));
        let bits: Vec<u8> = (0..PROCESSOR_COUNT_WIDTH)
            .rev()
            .map(|shift| if shift < 32 { ((u32::MAX >> shift) & 1) as u8 } else { 0 })
            .collect();
        let value = sens::BinaryNumber::from_numeric_domain_bits(PROCESSOR_COUNT_WIDTH, &bits)
            .expect("D48 must represent every u32 Win32 return value");
        assert_eq!(value.to_decimal_string(), u32::MAX.to_string());
    }

    #[test]
    #[test]
    fn d48_covers_any_plausible_physical_memory_reading() {
        // 16 GiB is 16 777 216 KiB — far beyond u32's positive D24 range, which
        // is why this surface uses D48 and a u64 constructor.
        const SIXTEEN_GIB_KIB: u64 = 16 * 1024 * 1024;
        let positive_max = (1u64 << (PHYSICAL_MEMORY_KB_WIDTH - 1)) - 1;
        assert!(
            SIXTEEN_GIB_KIB < positive_max,
            "D{PHYSICAL_MEMORY_KB_WIDTH} must hold 16 GiB in KiB"
        );
        assert_eq!(PHYSICAL_MEMORY_KB_WIDTH, 48);
        assert!(sens::BinaryNumber::is_numeric_domain_width(PHYSICAL_MEMORY_KB_WIDTH));
    }

    fn d24_covers_the_full_win32_word_group_count_range() {
        assert_eq!(PROCESSOR_GROUP_COUNT_WIDTH, 24);
        assert!(PROCESSOR_GROUP_COUNT_MAX >= u64::from(u16::MAX));
    }

    #[cfg(all(windows, target_arch = "x86_64"))]
    #[test]
    fn windows_capabilities_require_exact_session_grants() {
        install();
        let count_ast = sens::parse(&format!("({PROCESSOR_COUNT})")).expect("count source parses");
        let mut count_session = sens::Session {
            environment: sens::Environment::root()
                .with_host_capability_allowlist(vec![PROCESSOR_COUNT.to_owned()]),
        };
        let count_result = sens::eval_parsed_expressions(&count_ast, &mut count_session)
            .expect("granted processor-count capability executes");
        let sens::Value::BinaryNumber(count) = count_result.value else {
            panic!("processor count must remain an exact D48 value");
        };
        assert_eq!(count.width(), PROCESSOR_COUNT_WIDTH);
        assert!(count.to_decimal_string().parse::<u64>().unwrap() > 0);

        let group_ast = sens::parse(&format!("({PROCESSOR_GROUP_COUNT})")).expect("group source parses");
        let mut denied_groups = sens::Session {
            environment: sens::Environment::root()
                .with_host_capability_allowlist(vec![PROCESSOR_COUNT.to_owned()]),
        };
        assert!(
            sens::eval_parsed_expressions(&group_ast, &mut denied_groups).is_err(),
            "a registered but ungranted capability must be denied"
        );

        let mut allowed_groups = sens::Session {
            environment: sens::Environment::root()
                .with_host_capability_allowlist(vec![PROCESSOR_GROUP_COUNT.to_owned()]),
        };
        let group_result = sens::eval_parsed_expressions(&group_ast, &mut allowed_groups)
            .expect("granted processor-group capability executes");
        let sens::Value::BinaryNumber(groups) = group_result.value else {
            panic!("processor group count must remain an exact D24 value");
        };
        assert_eq!(groups.width(), PROCESSOR_GROUP_COUNT_WIDTH);
        assert!(groups.to_decimal_string().parse::<u64>().unwrap() > 0);
    }
}
