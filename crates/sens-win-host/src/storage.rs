//! Томи й вільне місце — `GetLogicalDrives` і `GetDiskFreeSpaceExW`.
//!
//! Обидва виклики документовані й доступні звичайному процесу. Це читання
//! метаданих тому, не сирий доступ до секторів.

use std::ffi::c_void;

#[link(name = "kernel32")]
extern "system" {
    fn GetLogicalDrives() -> u32;
    fn GetDiskFreeSpaceExW(
        directory_name: *const u16,
        free_bytes_available: *mut u64,
        total_bytes: *mut u64,
        total_free_bytes: *mut u64,
    ) -> i32;
}

/// Рядки вигляду `C:\ total=<байт> free=<байт>`.
pub fn drives() -> Vec<String> {
    let mask = unsafe { GetLogicalDrives() };
    if mask == 0 {
        return Vec::new();
    }
    let mut out = Vec::new();
    for index in 0..26u32 {
        if mask & (1 << index) == 0 {
            continue;
        }
        let letter = (b'A' + index as u8) as char;
        let root: Vec<u16> = format!("{letter}:\\").encode_utf16().chain(std::iter::once(0)).collect();
        let mut free_available: u64 = 0;
        let mut total: u64 = 0;
        let mut total_free: u64 = 0;
        let ok = unsafe {
            GetDiskFreeSpaceExW(
                root.as_ptr(),
                &mut free_available as *mut u64,
                &mut total as *mut u64,
                &mut total_free as *mut u64,
            )
        };
        if ok == 0 {
            continue;
        }
        let _ = std::ptr::null::<c_void>();
        out.push(format!("{letter}:\\ total={total} free={total_free}"));
    }
    out
}
