//! Факти про залізо: процесор і памʼять.
//!
//! # Чому константні перевірки розмірів
//!
//! Цей код не компілювався в середовищі, де його написали. Помилка в layout
//! Win32-структури не дала б помилки компіляції — вона дала б тихо зіпсовану
//! памʼять під час виклику. Тому кожен layout закріплений
//! `const`-твердженням: хибний розмір падає на збірці, а не в рантаймі.
//!
//! # Права
//!
//! Жодна з цих функцій не потребує адміністратора.

#![allow(non_snake_case)]

/// `MEMORYSTATUSEX` — 64 байти на x86-64.
#[cfg(windows)]
#[repr(C)]
#[derive(Default)]
pub struct MemoryStatusEx {
    pub dwLength: u32,
    pub dwMemoryLoad: u32,
    pub ullTotalPhys: u64,
    pub ullAvailPhys: u64,
    pub ullTotalPageFile: u64,
    pub ullAvailPageFile: u64,
    pub ullTotalVirtual: u64,
    pub ullAvailVirtual: u64,
    pub ullAvailExtendedVirtual: u64,
}

/// `SYSTEM_INFO` — 48 байтів на x86-64.
#[cfg(windows)]
#[repr(C)]
#[derive(Default)]
pub struct SystemInfo {
    pub wProcessorArchitecture: u16,
    pub wReserved: u16,
    pub dwPageSize: u32,
    pub lpMinimumApplicationAddress: *mut core::ffi::c_void,
    pub lpMaximumApplicationAddress: *mut core::ffi::c_void,
    pub dwActiveProcessorMask: usize,
    pub dwNumberOfProcessors: u32,
    pub dwProcessorType: u32,
    pub dwAllocationGranularity: u32,
    pub wProcessorLevel: u16,
    pub wProcessorRevision: u16,
}

#[cfg(windows)]
const _: () = assert!(core::mem::size_of::<MemoryStatusEx>() == 64);
#[cfg(windows)]
const _: () = assert!(core::mem::size_of::<SystemInfo>() == 48);

/// Факти, які програма SENS отримує про залізо.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct HardwareFacts {
    /// Логічних процесорів.
    pub logical_cores: u32,
    /// Архітектура процесора (значення `wProcessorArchitecture`).
    pub processor_architecture: u16,
    /// Розмір сторінки в байтах.
    pub page_size: u32,
    /// Гранулярність виділення в байтах.
    pub allocation_granularity: u32,
    /// Фізична памʼять, байти.
    pub total_physical: u64,
    /// Доступна фізична памʼять, байти.
    pub available_physical: u64,
    /// Завантаження памʼяті у відсотках.
    pub memory_load_percent: u32,
}

#[cfg(windows)]
mod imp {
    use super::{HardwareFacts, MemoryStatusEx, SystemInfo};
    use core::ffi::c_void;

    const ALL_PROCESSOR_GROUPS: u16 = u16::MAX;

    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn GlobalMemoryStatusEx(buffer: *mut MemoryStatusEx) -> i32;
        fn GetSystemInfo(info: *mut SystemInfo);
        fn GetActiveProcessorCount(group_number: u16) -> u32;
    }

    /// Читає факти про залізо.
    ///
    /// # Errors
    ///
    /// Повертає текст, якщо Win32 API відмовив у читанні апаратних фактів.
    pub fn read_facts() -> Result<HardwareFacts, String> {
        // SAFETY: обидві структури — `#[repr(C)]` звіреного розміру
        // (див. `const`-твердження вище), ініціалізовані нулями.
        unsafe {
            let mut memory = MemoryStatusEx {
                dwLength: core::mem::size_of::<MemoryStatusEx>() as u32,
                ..MemoryStatusEx::default()
            };
            if GlobalMemoryStatusEx(&mut memory) == 0 {
                return Err(format!(
                    "GlobalMemoryStatusEx failed: {}",
                    std::io::Error::last_os_error()
                ));
            }

            let mut info = SystemInfo::default();
            GetSystemInfo(&mut info);
            // `GetSystemInfo` повідомляє процесори лише поточної групи.
            let logical_cores = GetActiveProcessorCount(ALL_PROCESSOR_GROUPS);
            if logical_cores == 0 {
                return Err(format!(
                    "GetActiveProcessorCount failed: {}",
                    std::io::Error::last_os_error()
                ));
            }

            let _ = core::mem::size_of::<*mut c_void>();

            Ok(HardwareFacts {
                logical_cores,
                processor_architecture: info.wProcessorArchitecture,
                page_size: info.dwPageSize,
                allocation_granularity: info.dwAllocationGranularity,
                total_physical: memory.ullTotalPhys,
                available_physical: memory.ullAvailPhys,
                memory_load_percent: memory.dwMemoryLoad,
            })
        }
    }
}

#[cfg(windows)]
pub use imp::read_facts;

/// На не-Windows повертає помилку, а не вигадані числа.
#[cfg(not(windows))]
pub fn read_facts() -> Result<HardwareFacts, String> {
    Err("windows-only capability: sens-win-host".to_owned())
}

#[cfg(all(test, windows))]
mod tests {
    use super::*;

    #[test]
    fn reads_hardware_facts_from_this_windows_host() {
        let facts = read_facts().expect("Windows hardware facts must be readable");

        assert!(facts.logical_cores > 0);
        assert!(facts.page_size > 0);
        assert!(facts.allocation_granularity > 0);
        assert!(facts.total_physical > 0);
        assert!(facts.available_physical <= facts.total_physical);
        assert!(facts.memory_load_percent <= 100);
    }
}
