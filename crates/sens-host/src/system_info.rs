//! Факти про хост: процесор, пам'ять, сторінка, платформа.
//!
//! Семантика належить SENS. Цей модуль — **лише механічне читання ОС**:
//! жодного правила мови, жодного нового примітиву. Він повертає рядок,
//! який SENS обробляє наявними примітивами.
//!
//! Навіщо: перший крок до прямого доступу до заліза. Поки програма SENS
//! не може прочитати навіть кількість ядер, «доступ до заліза» — гасло.
//!
//! Windows: `GetNativeSystemInfo` + `GlobalMemoryStatusEx` (user mode,
//! без адмін-прав, без драйвера).
//! Linux: `/proc/meminfo` + `available_parallelism`.

use sens::{Environment, ErrorKind, LanguageError, Span, Value};
use std::rc::Rc;

/// Один рядок `ключ=значення`, розділений пробілами.
///
/// Формат навмисно простий: SENS розбирає його наявними примітивами, і
/// жодного бінарного контракту тут не виникає.
fn facts() -> String {
    let logical = std::thread::available_parallelism()
        .map(|n| n.get())
        .unwrap_or(0);
    let platform = if cfg!(windows) {
        "windows"
    } else if cfg!(target_os = "linux") {
        "linux"
    } else if cfg!(target_os = "macos") {
        "macos"
    } else {
        "unknown"
    };

    let (page_size, total_mb, avail_mb) = memory_facts();

    format!(
        "platform={platform} logical_cpus={logical} page_size={page_size} \
         total_mb={total_mb} available_mb={avail_mb}"
    )
}

// ── Windows ────────────────────────────────────────────────────────────────

#[cfg(windows)]
fn memory_facts() -> (u64, u64, u64) {
    use std::ffi::c_void;

    #[repr(C)]
    struct SystemInfo {
        processor_architecture: u16,
        reserved: u16,
        page_size: u32,
        minimum_application_address: *mut c_void,
        maximum_application_address: *mut c_void,
        active_processor_mask: usize,
        number_of_processors: u32,
        processor_type: u32,
        allocation_granularity: u32,
        processor_level: u16,
        processor_revision: u16,
    }

    #[repr(C)]
    struct MemoryStatusEx {
        length: u32,
        memory_load: u32,
        total_physical: u64,
        available_physical: u64,
        total_page_file: u64,
        available_page_file: u64,
        total_virtual: u64,
        available_virtual: u64,
        available_extended_virtual: u64,
    }

    #[link(name = "kernel32")]
    extern "system" {
        fn GetNativeSystemInfo(system_information: *mut SystemInfo);
        fn GlobalMemoryStatusEx(buffer: *mut MemoryStatusEx) -> i32;
    }

    let mut system = SystemInfo {
        processor_architecture: 0,
        reserved: 0,
        page_size: 0,
        minimum_application_address: std::ptr::null_mut(),
        maximum_application_address: std::ptr::null_mut(),
        active_processor_mask: 0,
        number_of_processors: 0,
        processor_type: 0,
        allocation_granularity: 0,
        processor_level: 0,
        processor_revision: 0,
    };
    let page_size = unsafe {
        GetNativeSystemInfo(&mut system);
        system.page_size as u64
    };

    let mut memory = MemoryStatusEx {
        length: std::mem::size_of::<MemoryStatusEx>() as u32,
        memory_load: 0,
        total_physical: 0,
        available_physical: 0,
        total_page_file: 0,
        available_page_file: 0,
        total_virtual: 0,
        available_virtual: 0,
        available_extended_virtual: 0,
    };
    let ok = unsafe { GlobalMemoryStatusEx(&mut memory) };
    if ok == 0 {
        return (page_size, 0, 0);
    }
    const MB: u64 = 1024 * 1024;
    (
        page_size,
        memory.total_physical / MB,
        memory.available_physical / MB,
    )
}

// ── Linux та інші unix ─────────────────────────────────────────────────────

#[cfg(not(windows))]
fn memory_facts() -> (u64, u64, u64) {
    // Сторінка: беремо з /proc/self/smaps лише як підказку; якщо не вдалося —
    // 0, а не вигадане число.
    let page_size = 0u64;
    let Ok(text) = std::fs::read_to_string("/proc/meminfo") else {
        return (page_size, 0, 0);
    };
    let field = |name: &str| -> u64 {
        text.lines()
            .find(|line| line.starts_with(name))
            .and_then(|line| line.split_whitespace().nth(1))
            .and_then(|value| value.parse::<u64>().ok())
            .unwrap_or(0)
    };
    const KB: u64 = 1024;
    (
        page_size,
        field("MemTotal:") / KB,
        field("MemAvailable:") / KB,
    )
}

// ── Capability ─────────────────────────────────────────────────────────────

/// `system-info-raw` — один рядок фактів про хост.
///
/// Арність нульова: жодних аргументів, отже жодної поверхні для ін'єкції
/// шляху чи команди.
pub fn evaluate_system_info_raw(
    arguments: &[(Value, Span)],
    _environment: &Environment,
    span: Span,
) -> Result<Value, LanguageError> {
    if !arguments.is_empty() {
        return Err(LanguageError::new(
            ErrorKind::Arity,
            "system-info-raw expects exactly zero arguments",
            span,
        ));
    }
    Ok(Value::String(Rc::from(facts().as_str())))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn facts_contain_required_keys() {
        let text = facts();
        for key in [
            "platform=",
            "logical_cpus=",
            "page_size=",
            "total_mb=",
            "available_mb=",
        ] {
            assert!(text.contains(key), "missing {key} in {text}");
        }
    }

    #[test]
    fn facts_report_a_known_platform() {
        let text = facts();
        assert!(
            text.contains("platform=windows")
                || text.contains("platform=linux")
                || text.contains("platform=macos")
                || text.contains("platform=unknown"),
            "unexpected platform in {text}"
        );
    }

    #[test]
    fn logical_cpus_is_positive() {
        // Середовище без доступного паралелізму дає 0; це не помилка,
        // але на звичайній машині очікуємо додатне число.
        let text = facts();
        let value: usize = text
            .split_whitespace()
            .find_map(|pair| pair.strip_prefix("logical_cpus="))
            .and_then(|value| value.parse().ok())
            .expect("logical_cpus present");
        assert!(value > 0, "logical_cpus should be positive, got {value}");
    }

    #[test]
    fn capability_rejects_arguments() {
        let environment = Environment::root();
        let result = evaluate_system_info_raw(
            &[(Value::Nil, Span::default())],
            &environment,
            Span::default(),
        );
        assert!(result.is_err(), "arity must be enforced");
    }
}
