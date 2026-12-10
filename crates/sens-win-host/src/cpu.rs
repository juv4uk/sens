//! Факти про процесор — інструкція `cpuid` і `GetLogicalProcessorInformationEx`.
//!
//! `cpuid` — непривілейована інструкція: вона доступна звичайному процесу на
//! CPL 3. Це саме той «прямий доступ до заліза», який не потребує драйвера.

use std::arch::x86_64::__cpuid;

/// Повертає список рядків `ключ=значення`.
pub fn facts() -> Vec<String> {
    let mut out = Vec::new();

    // 0x00000000 — максимальний базовий лист і вендор (EBX,EDX,ECX).
    let leaf0 = unsafe { __cpuid(0) };
    let mut vendor = Vec::with_capacity(12);
    for register in [leaf0.ebx, leaf0.edx, leaf0.ecx] {
        vendor.extend_from_slice(&register.to_le_bytes());
    }
    out.push(format!(
        "vendor={}",
        String::from_utf8_lossy(&vendor).trim_end_matches('\0')
    ));
    out.push(format!("max_basic_leaf={}", leaf0.eax));

    // 0x00000001 — сімейство, модель, степінг і прапорці.
    let leaf1 = unsafe { __cpuid(1) };
    let stepping = leaf1.eax & 0xF;
    let model = (leaf1.eax >> 4) & 0xF;
    let family = (leaf1.eax >> 8) & 0xF;
    out.push(format!("stepping={stepping}"));
    out.push(format!("model={model}"));
    out.push(format!("family={family}"));
    out.push(format!("logical_processors={}", (leaf1.ebx >> 16) & 0xFF));

    // Прапорці, які справді впливають на вибір швидкого шляху в обчисленнях.
    let features = leaf1.edx;
    for (bit, name) in [
        (25, "sse"),
        (26, "sse2"),
        (0, "fpu"),
        (4, "rdtsc"),
        (23, "mmx"),
    ] {
        if features & (1 << bit) != 0 {
            out.push(format!("has_{name}=1"));
        }
    }

    // 0x00000007:0 — AVX2, AVX-512 та інші розширення.
    let max_leaf = leaf0.eax;
    if max_leaf >= 7 {
        let leaf7 = unsafe { __cpuid(7) };
        let ebx = leaf7.ebx;
        for (bit, name) in [
            (5, "avx2"),
            (3, "bmi1"),
            (8, "bmi2"),
            (16, "avx512f"),
            (17, "avx512dq"),
            (30, "avx512bw"),
            (31, "avx512vl"),
        ] {
            if ebx & (1 << bit) != 0 {
                out.push(format!("has_{name}=1"));
            }
        }
    }

    // 0x80000000 — максимальний розширений лист і брендовий рядок.
    let ext0 = unsafe { __cpuid(0x8000_0000) };
    if ext0.eax >= 0x8000_0004 {
        let mut brand = Vec::with_capacity(48);
        for leaf in 0x8000_0002..=0x8000_0004 {
            let data = unsafe { __cpuid(leaf) };
            for register in [data.eax, data.ebx, data.ecx, data.edx] {
                brand.extend_from_slice(&register.to_le_bytes());
            }
        }
        let text = String::from_utf8_lossy(&brand);
        out.push(format!("brand={}", text.trim_end_matches('\0').trim()));
    }

    // Топологія з Win32: фізичні ядра окремо від логічних.
    if let Some(cores) = physical_cores() {
        out.push(format!("physical_cores={cores}"));
    }

    out
}

/// `GetLogicalProcessorInformationEx(RelationProcessorCore)` — документований
/// виклик, доступний звичайному процесу.
fn physical_cores() -> Option<u32> {
    use std::ffi::c_void;

    #[link(name = "kernel32")]
    extern "system" {
        fn GetLogicalProcessorInformationEx(
            relationship_type: u32,
            buffer: *mut c_void,
            returned_length: *mut u32,
        ) -> i32;
        fn GetLastError() -> u32;
    }

    const ERROR_INSUFFICIENT_BUFFER: u32 = 122;
    const RELATION_PROCESSOR_CORE: u32 = 0;

    let mut length: u32 = 0;
    unsafe {
        GetLogicalProcessorInformationEx(RELATION_PROCESSOR_CORE, std::ptr::null_mut(), &mut length);
    }
    if length == 0 || unsafe { GetLastError() } != ERROR_INSUFFICIENT_BUFFER {
        return None;
    }

    let mut buffer = vec![0u8; length as usize];
    let ok = unsafe {
        GetLogicalProcessorInformationEx(
            RELATION_PROCESSOR_CORE,
            buffer.as_mut_ptr() as *mut c_void,
            &mut length,
        )
    };
    if ok == 0 {
        return None;
    }

    // Записи змінної довжини: перше поле — Relationship (u32), друге — Size (u32).
    let mut offset = 0usize;
    let mut count = 0u32;
    while offset + 8 <= length as usize {
        let size = u32::from_le_bytes([
            buffer[offset + 4],
            buffer[offset + 5],
            buffer[offset + 6],
            buffer[offset + 7],
        ]) as usize;
        if size < 8 {
            break;
        }
        count += 1;
        offset += size;
    }
    Some(count)
}
