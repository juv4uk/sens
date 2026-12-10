//! Факти про фізичну памʼять — `GlobalMemoryStatusEx`.
//!
//! Документований виклик, доступний звичайному процесу. Повертає **факти**, а не
//! доступ до вмісту памʼяті: прочитати чужі сторінки цим шляхом неможливо.

use std::ffi::c_void;

#[repr(C)]
struct MemoryStatusEx {
    length: u32,
    memory_load: u32,
    total_phys: u64,
    avail_phys: u64,
    total_page_file: u64,
    avail_page_file: u64,
    total_virtual: u64,
    avail_virtual: u64,
    avail_extended_virtual: u64,
}

#[link(name = "kernel32")]
extern "system" {
    fn GlobalMemoryStatusEx(buffer: *mut c_void) -> i32;
}

/// `[усього_фізичної, доступно_фізичної, усього_віртуальної, завантаження_%]`.
pub fn facts() -> Vec<i64> {
    let mut status = MemoryStatusEx {
        length: std::mem::size_of::<MemoryStatusEx>() as u32,
        memory_load: 0,
        total_phys: 0,
        avail_phys: 0,
        total_page_file: 0,
        avail_page_file: 0,
        total_virtual: 0,
        avail_virtual: 0,
        avail_extended_virtual: 0,
    };
    let ok = unsafe { GlobalMemoryStatusEx(&mut status as *mut MemoryStatusEx as *mut c_void) };
    if ok == 0 {
        return Vec::new();
    }
    vec![
        status.total_phys.min(i64::MAX as u64) as i64,
        status.avail_phys.min(i64::MAX as u64) as i64,
        status.total_virtual.min(i64::MAX as u64) as i64,
        status.memory_load as i64,
    ]
}
