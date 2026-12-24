//! Факти про процесор з CPUID і Windows processor-topology API.
//!
//! CPUID-біти показують лише апаратне оголошення можливості. Наприклад,
//! наявність AVX2 у CPUID сама по собі не доводить, що ОС дозволила процесу
//! зберігати стан AVX.

use std::ffi::c_void;
use std::io::{self, ErrorKind};

#[cfg(target_arch = "x86")]
use std::arch::x86::__cpuid;
#[cfg(target_arch = "x86_64")]
use std::arch::x86_64::__cpuid;

const RELATION_PROCESSOR_CORE: u32 = 0;
const ERROR_INSUFFICIENT_BUFFER: i32 = 122;
const MAX_TOPOLOGY_BUFFER_BYTES: u32 = 16 * 1024 * 1024;

/// Процесорні факти; CPUID-поля відсутні на архітектурах без x86 CPUID.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct ProcessorFacts {
    /// Точні 12 байтів vendor ID із CPUID leaf 0.
    pub vendor_id: Option<[u8; 12]>,
    /// Точні 48 байтів brand string із розширених CPUID leaves.
    pub brand: Option<[u8; 48]>,
    pub family: Option<u32>,
    pub model: Option<u32>,
    pub stepping: Option<u32>,
    /// Назви бітів, оголошених CPUID; це не перевірка доступності для ОС.
    pub advertised_features: Vec<&'static str>,
    /// Фізичні ядра за `RelationProcessorCore` у Windows topology API.
    pub physical_cores: u32,
}

/// Зчитує CPUID-факти, якщо архітектура їх надає, та число фізичних ядер.
pub fn read_facts() -> io::Result<ProcessorFacts> {
    let mut facts = ProcessorFacts {
        physical_cores: physical_core_count()?,
        ..ProcessorFacts::default()
    };

    #[cfg(any(target_arch = "x86", target_arch = "x86_64"))]
    read_cpuid(&mut facts);

    Ok(facts)
}

#[cfg(any(target_arch = "x86", target_arch = "x86_64"))]
fn read_cpuid(facts: &mut ProcessorFacts) {
    let leaf0 = __cpuid(0);
    let mut vendor = [0u8; 12];
    for (word, register) in vendor
        .as_chunks_mut::<4>()
        .0
        .iter_mut()
        .zip([leaf0.ebx, leaf0.edx, leaf0.ecx])
    {
        *word = register.to_le_bytes();
    }
    facts.vendor_id = Some(vendor);

    if leaf0.eax >= 1 {
        let leaf1 = __cpuid(1);
        let base_family = (leaf1.eax >> 8) & 0x0f;
        let extended_family = (leaf1.eax >> 20) & 0xff;
        let base_model = (leaf1.eax >> 4) & 0x0f;
        let extended_model = (leaf1.eax >> 16) & 0x0f;

        facts.family = Some(if base_family == 0x0f {
            base_family + extended_family
        } else {
            base_family
        });
        facts.model = Some(if matches!(base_family, 0x06 | 0x0f) {
            base_model | (extended_model << 4)
        } else {
            base_model
        });
        facts.stepping = Some(leaf1.eax & 0x0f);

        for (bit, name) in [
            (0, "fpu"),
            (4, "rdtsc"),
            (23, "mmx"),
            (25, "sse"),
            (26, "sse2"),
        ] {
            if leaf1.edx & (1u32 << bit) != 0 {
                facts.advertised_features.push(name);
            }
        }
    }

    if leaf0.eax >= 7 {
        let leaf7 = __cpuid(7);
        for (bit, name) in [
            (3, "bmi1"),
            (5, "avx2"),
            (8, "bmi2"),
            (16, "avx512f"),
            (17, "avx512dq"),
            (30, "avx512bw"),
            (31, "avx512vl"),
        ] {
            if leaf7.ebx & (1u32 << bit) != 0 {
                facts.advertised_features.push(name);
            }
        }
    }

    let extended_leaf0 = __cpuid(0x8000_0000);
    if extended_leaf0.eax >= 0x8000_0004 {
        let mut brand = [0u8; 48];
        let words = brand.as_chunks_mut::<4>().0;
        for (index, leaf) in (0x8000_0002..=0x8000_0004).enumerate() {
            let data = __cpuid(leaf);
            let registers = [data.eax, data.ebx, data.ecx, data.edx];
            for (word, register) in words[index * 4..(index + 1) * 4].iter_mut().zip(registers) {
                *word = register.to_le_bytes();
            }
        }
        facts.brand = Some(brand);
    }
}

fn physical_core_count() -> io::Result<u32> {
    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn GetLogicalProcessorInformationEx(
            relationship_type: u32,
            buffer: *mut c_void,
            returned_length: *mut u32,
        ) -> i32;
    }

    let mut required = 0u32;
    // SAFETY: нульова довжина й null buffer — документований спосіб дізнатись
    // потрібний розмір; output pointer валідний і живе до повернення виклику.
    let first_result = unsafe {
        GetLogicalProcessorInformationEx(
            RELATION_PROCESSOR_CORE,
            std::ptr::null_mut(),
            &mut required,
        )
    };
    if first_result != 0 {
        return Err(io::Error::new(
            ErrorKind::InvalidData,
            "topology API unexpectedly succeeded without an output buffer",
        ));
    }
    let first_error = io::Error::last_os_error();
    if first_error.raw_os_error() != Some(ERROR_INSUFFICIENT_BUFFER) {
        return Err(first_error);
    }
    if !(8..=MAX_TOPOLOGY_BUFFER_BYTES).contains(&required) {
        return Err(io::Error::new(
            ErrorKind::InvalidData,
            format!("topology API returned invalid buffer size {required}"),
        ));
    }

    let mut buffer = Vec::new();
    buffer
        .try_reserve_exact(required as usize)
        .map_err(io::Error::other)?;
    buffer.resize(required as usize, 0);
    let mut returned = required;
    // SAFETY: buffer має `required` байтів, returned вказує на валідний u32.
    let result = unsafe {
        GetLogicalProcessorInformationEx(
            RELATION_PROCESSOR_CORE,
            buffer.as_mut_ptr().cast(),
            &mut returned,
        )
    };
    if result == 0 {
        return Err(io::Error::last_os_error());
    }

    let returned =
        usize::try_from(returned).map_err(|error| io::Error::new(ErrorKind::InvalidData, error))?;
    let records = buffer.get(..returned).ok_or_else(|| {
        io::Error::new(
            ErrorKind::InvalidData,
            "topology API reported more bytes than the supplied buffer",
        )
    })?;
    count_processor_core_records(records)
}

fn count_processor_core_records(bytes: &[u8]) -> io::Result<u32> {
    let mut offset = 0usize;
    let mut count = 0u32;

    while offset < bytes.len() {
        let header_end = offset.checked_add(8).ok_or_else(|| {
            io::Error::new(ErrorKind::InvalidData, "topology record offset overflow")
        })?;
        let header = bytes.get(offset..header_end).ok_or_else(|| {
            io::Error::new(ErrorKind::InvalidData, "truncated topology record header")
        })?;
        let relationship = u32::from_le_bytes([header[0], header[1], header[2], header[3]]);
        let size = u32::from_le_bytes([header[4], header[5], header[6], header[7]]) as usize;

        if relationship != RELATION_PROCESSOR_CORE {
            return Err(io::Error::new(
                ErrorKind::InvalidData,
                format!("unexpected topology relationship {relationship}"),
            ));
        }
        if size < 8 || size > bytes.len() - offset {
            return Err(io::Error::new(
                ErrorKind::InvalidData,
                format!("invalid topology record size {size}"),
            ));
        }

        count = count.checked_add(1).ok_or_else(|| {
            io::Error::new(ErrorKind::InvalidData, "physical core count overflow")
        })?;
        offset += size;
    }

    if count == 0 {
        return Err(io::Error::new(
            ErrorKind::InvalidData,
            "topology API returned no processor-core records",
        ));
    }
    Ok(count)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn counts_complete_processor_core_records() {
        let mut records = Vec::new();
        for _ in 0..2 {
            records.extend_from_slice(&RELATION_PROCESSOR_CORE.to_le_bytes());
            records.extend_from_slice(&8u32.to_le_bytes());
        }

        assert_eq!(count_processor_core_records(&records).unwrap(), 2);
    }

    #[test]
    fn rejects_truncated_and_malformed_topology_records() {
        assert_eq!(
            count_processor_core_records(&[0, 0, 0, 0, 8, 0, 0])
                .unwrap_err()
                .kind(),
            ErrorKind::InvalidData
        );

        let malformed_size = [0, 0, 0, 0, 7, 0, 0, 0];
        assert_eq!(
            count_processor_core_records(&malformed_size)
                .unwrap_err()
                .kind(),
            ErrorKind::InvalidData
        );
    }

    #[cfg(any(target_arch = "x86", target_arch = "x86_64"))]
    #[test]
    fn reads_processor_facts_from_this_windows_host() {
        let facts = read_facts().expect("Windows processor facts must be readable");
        assert!(facts.vendor_id.is_some());
        assert!(facts.family.is_some());
        assert!(facts.model.is_some());
        assert!(facts.stepping.is_some());
        assert!(facts.physical_cores > 0);
    }
}
