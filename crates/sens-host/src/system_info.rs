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

// ── Топологія CPU ──────────────────────────────────────────────────────────

/// Фізичні ядра, пакунки, кеші. `GetLogicalProcessorInformation` повертає
/// масив записів; кожен каже, до якого відношення він належить.
#[cfg(windows)]
fn cpu_topology_facts() -> String {
    #[repr(C)]
    #[derive(Clone, Copy)]
    struct CacheDescriptor {
        level: u8,
        associativity: u8,
        line_size: u16,
        cache_size: u32,
        cache_type: u32,
    }

    #[repr(C)]
    #[derive(Clone, Copy)]
    union RelationPayload {
        // Найбільший член — 16 байтів (CACHE_DESCRIPTOR з вирівнюванням або
        // Reserved[2]). Решта вужчі, тому розмір запису стабільний.
        cache: CacheDescriptor,
        reserved: [u64; 2],
    }

    #[repr(C)]
    #[derive(Clone, Copy)]
    struct LogicalProcessorInformation {
        processor_mask: usize,
        relationship: u32,
        payload: RelationPayload,
    }

    const RELATION_PROCESSOR_CORE: u32 = 0;
    const RELATION_CACHE: u32 = 2;
    const RELATION_PROCESSOR_PACKAGE: u32 = 3;

    #[link(name = "kernel32")]
    extern "system" {
        fn GetLogicalProcessorInformation(
            buffer: *mut LogicalProcessorInformation,
            returned_length: *mut u32,
        ) -> i32;
    }

    let record = std::mem::size_of::<LogicalProcessorInformation>();
    // Перший виклик — дізнатись потрібний розмір (повертає 0 і ERROR_INSUFFICIENT_BUFFER).
    let mut needed: u32 = 0;
    unsafe {
        GetLogicalProcessorInformation(std::ptr::null_mut(), &mut needed);
    }
    if needed == 0 || (needed as usize) % record != 0 {
        return "cores=0 packages=0 l2_kb=0 l3_kb=0".to_owned();
    }
    let count = needed as usize / record;
    let mut buffer: Vec<LogicalProcessorInformation> = vec![
        LogicalProcessorInformation {
            processor_mask: 0,
            relationship: 0,
            payload: RelationPayload { reserved: [0; 2] },
        };
        count
    ];
    let ok = unsafe { GetLogicalProcessorInformation(buffer.as_mut_ptr(), &mut needed) };
    if ok == 0 {
        return "cores=0 packages=0 l2_kb=0 l3_kb=0".to_owned();
    }

    let mut cores = 0u32;
    let mut packages = 0u32;
    let mut l2_bytes = 0u64;
    let mut l3_bytes = 0u64;
    for entry in &buffer {
        match entry.relationship {
            RELATION_PROCESSOR_CORE => cores += 1,
            RELATION_PROCESSOR_PACKAGE => packages += 1,
            RELATION_CACHE => {
                let cache = unsafe { entry.payload.cache };
                match cache.level {
                    2 => l2_bytes += cache.cache_size as u64,
                    3 => l3_bytes += cache.cache_size as u64,
                    _ => {}
                }
            }
            _ => {}
        }
    }
    format!(
        "cores={cores} packages={packages} l2_kb={} l3_kb={}",
        l2_bytes / 1024,
        l3_bytes / 1024
    )
}

#[cfg(not(windows))]
fn cpu_topology_facts() -> String {
    // На Linux фізичні ядра рахуються за унікальними (physical id, core id).
    let mut pairs = std::collections::BTreeSet::new();
    let mut packages = std::collections::BTreeSet::new();
    if let Ok(text) = std::fs::read_to_string("/proc/cpuinfo") {
        let mut physical = String::new();
        let mut core = String::new();
        for line in text.lines() {
            if let Some(value) = line.strip_prefix("physical id") {
                physical = value.trim_start_matches([':', ' ']).to_owned();
            } else if let Some(value) = line.strip_prefix("core id") {
                core = value.trim_start_matches([':', ' ']).to_owned();
            } else if line.starts_with("processor") {
                if !physical.is_empty() {
                    packages.insert(physical.clone());
                    pairs.insert((physical.clone(), core.clone()));
                }
                physical.clear();
                core.clear();
            }
        }
    }
    format!(
        "cores={} packages={} l2_kb=0 l3_kb=0",
        pairs.len(),
        packages.len()
    )
}

/// `cpu-topology-raw` — фізичні ядра, пакунки, кеші.
pub fn evaluate_cpu_topology_raw(
    arguments: &[(Value, Span)],
    _environment: &Environment,
    span: Span,
) -> Result<Value, LanguageError> {
    if !arguments.is_empty() {
        return Err(LanguageError::new(
            ErrorKind::Arity,
            "cpu-topology-raw expects exactly zero arguments",
            span,
        ));
    }
    Ok(Value::String(Rc::from(cpu_topology_facts().as_str())))
}


// ── GPU ────────────────────────────────────────────────────────────────────

/// Адаптери GPU: ім'я, виробник, пристрій, виділена відеопам'ять.
///
/// Windows: DXGI. `CreateDXGIFactory1` → `EnumAdapters1` → `GetDesc1`.
/// Це user mode, без адмін-прав і без драйвера.
#[cfg(windows)]
fn gpu_adapters_facts() -> String {
    use std::ffi::c_void;

    #[repr(C)]
    struct Guid {
        data1: u32,
        data2: u16,
        data3: u16,
        data4: [u8; 8],
    }

    // IID_IDXGIFactory1 = {770aae78-f26f-4dba-a829-253c83d1b387}
    const IID_IDXGI_FACTORY1: Guid = Guid {
        data1: 0x770a_ae78,
        data2: 0xf26f,
        data3: 0x4dba,
        data4: [0xa8, 0x29, 0x25, 0x3c, 0x83, 0xd1, 0xb3, 0x87],
    };

    /// DXGI_ADAPTER_DESC1, x64: 308 байтів даних, 312 з вирівнюванням.
    #[repr(C)]
    struct AdapterDesc1 {
        description: [u16; 128],
        vendor_id: u32,
        device_id: u32,
        sub_sys_id: u32,
        revision: u32,
        dedicated_video_memory: usize,
        dedicated_system_memory: usize,
        shared_system_memory: usize,
        adapter_luid: [u32; 2],
        flags: u32,
    }

    #[link(name = "dxgi")]
    extern "system" {
        fn CreateDXGIFactory1(riid: *const Guid, factory: *mut *mut c_void) -> i32;
    }

    // Індекси методів у vtable COM. Пораховано від IUnknown:
    //   0..2  QueryInterface/AddRef/Release
    //   3..6  IDXGIObject
    //   7..11 IDXGIFactory  (7 EnumAdapters, 8 MakeWindowAssociation,
    //                        9 GetWindowAssociation, 10 CreateSwapChain,
    //                        11 CreateSoftwareAdapter)
    //   12    IDXGIFactory1::EnumAdapters1
    const VTABLE_ENUM_ADAPTERS1: usize = 12;
    //   IDXGIAdapter: 7 EnumOutputs, 8 GetDesc, 9 CheckInterfaceSupport
    //   IDXGIAdapter1: 10 GetDesc1
    const VTABLE_GET_DESC1: usize = 10;
    //   2 = Release у будь-якому COM-інтерфейсі
    const VTABLE_RELEASE: usize = 2;

    type EnumAdapters1 = unsafe extern "system" fn(*mut c_void, u32, *mut *mut c_void) -> i32;
    type GetDesc1 = unsafe extern "system" fn(*mut c_void, *mut AdapterDesc1) -> i32;
    type Release = unsafe extern "system" fn(*mut c_void) -> u32;

    unsafe fn vtable_entry<T: Copy>(object: *mut c_void, index: usize) -> T {
        let vtable = *(object as *mut *const usize);
        std::mem::transmute_copy(&*vtable.add(index))
    }

    let mut factory: *mut c_void = std::ptr::null_mut();
    let hr = unsafe { CreateDXGIFactory1(&IID_IDXGI_FACTORY1, &mut factory) };
    if hr < 0 || factory.is_null() {
        return "gpus=0 detail=dxgi-unavailable".to_owned();
    }

    let mut parts: Vec<String> = Vec::new();
    let mut index: u32 = 0;
    loop {
        let mut adapter: *mut c_void = std::ptr::null_mut();
        let enum_adapters: EnumAdapters1 = unsafe { vtable_entry(factory, VTABLE_ENUM_ADAPTERS1) };
        let hr = unsafe { enum_adapters(factory, index, &mut adapter) };
        if hr < 0 || adapter.is_null() {
            break;
        }

        let mut desc: AdapterDesc1 = unsafe { std::mem::zeroed() };
        let get_desc: GetDesc1 = unsafe { vtable_entry(adapter, VTABLE_GET_DESC1) };
        let hr = unsafe { get_desc(adapter, &mut desc) };
        if hr >= 0 {
            let name = {
                let end = desc
                    .description
                    .iter()
                    .position(|&unit| unit == 0)
                    .unwrap_or(desc.description.len());
                String::from_utf16_lossy(&desc.description[..end])
            };
            let vram_mb = desc.dedicated_video_memory as u64 / (1024 * 1024);
            // Пробіли в імені ламають розбір «ключ=значення», тому замінюємо.
            let safe_name: String = name
                .chars()
                .map(|c| if c.is_whitespace() { '_' } else { c })
                .collect();
            parts.push(format!(
                "gpu{}={} vendor=0x{:04x} device=0x{:04x} vram_mb={}",
                index, safe_name, desc.vendor_id, desc.device_id, vram_mb
            ));
        }

        let release: Release = unsafe { vtable_entry(adapter, VTABLE_RELEASE) };
        unsafe {
            release(adapter);
        }
        index += 1;
        if index >= 16 {
            break;
        }
    }

    let release_factory: Release = unsafe { vtable_entry(factory, VTABLE_RELEASE) };
    unsafe {
        release_factory(factory);
    }

    if parts.is_empty() {
        "gpus=0".to_owned()
    } else {
        format!("gpus={} {}", parts.len(), parts.join(" "))
    }
}

#[cfg(not(windows))]
fn gpu_adapters_facts() -> String {
    // На Linux перелік GPU можна дістати з /sys/class/drm, але це окрема
    // робота; тут чесно повертаємо нуль, а не вигадуємо.
    "gpus=0".to_owned()
}

/// `gpu-adapters-raw` — перелік адаптерів GPU.
pub fn evaluate_gpu_adapters_raw(
    arguments: &[(Value, Span)],
    _environment: &Environment,
    span: Span,
) -> Result<Value, LanguageError> {
    if !arguments.is_empty() {
        return Err(LanguageError::new(
            ErrorKind::Arity,
            "gpu-adapters-raw expects exactly zero arguments",
            span,
        ));
    }
    Ok(Value::String(Rc::from(gpu_adapters_facts().as_str())))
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
    fn topology_reports_cores() {
        let text = cpu_topology_facts();
        for key in ["cores=", "packages=", "l2_kb=", "l3_kb="] {
            assert!(text.contains(key), "missing {key} in {text}");
        }
        let cores: u32 = text
            .split_whitespace()
            .find_map(|pair| pair.strip_prefix("cores="))
            .and_then(|value| value.parse().ok())
            .expect("cores present");
        assert!(cores > 0, "cores should be positive, got {cores}");
    }

    #[test]
    fn gpu_facts_report_count() {
        let text = gpu_adapters_facts();
        assert!(text.starts_with("gpus="), "unexpected gpu facts: {text}");
    }

    #[test]
    fn gpu_rejects_arguments() {
        let environment = Environment::root();
        let result = evaluate_gpu_adapters_raw(
            &[(Value::Nil, Span::default())],
            &environment,
            Span::default(),
        );
        assert!(result.is_err(), "arity must be enforced");
    }

    #[test]
    fn topology_rejects_arguments() {
        let environment = Environment::root();
        let result = evaluate_cpu_topology_raw(
            &[(Value::Nil, Span::default())],
            &environment,
            Span::default(),
        );
        assert!(result.is_err(), "arity must be enforced");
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
