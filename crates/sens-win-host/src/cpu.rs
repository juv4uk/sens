//! Процесор: `cpuid` і SIMD-розширення.
//!
//! `cpuid` — **непривілейована інструкція**. Вона доступна звичайному процесу на
//! CPL 3, тобто це саме той прямий доступ до заліза, який не потребує ні
//! драйвера, ні адміністратора.
//!
//! Модуль доповнює [`crate::system`]: той дає `GetSystemInfo` (архітектура,
//! сторінка, маска), а тут — **які інструкції процесор реально вміє**, і саме
//! від цього залежить, чи можна брати векторний шлях в обчисленнях.

/// Розширення, що впливають на вибір швидкого шляху.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct Simd {
    pub sse2: bool,
    pub avx: bool,
    pub avx2: bool,
    pub avx512f: bool,
    pub avx512bw: bool,
    pub avx512vl: bool,
    pub bmi1: bool,
    pub bmi2: bool,
    pub fma: bool,
    pub popcnt: bool,
}

impl Simd {
    /// Найширший векторний регістр, який процесор підтверджує **повністю**.
    ///
    /// AVX-512 вимагає всіх трьох прапорців: `F` дає сам набір, `BW` — байтові
    /// й словникові операції, `VL` — 128/256-бітні варіанти. Без `BW` і `VL`
    /// обіцяти 512 було б неправдою.
    pub fn widest_vector_bits(&self) -> u32 {
        if self.avx512f && self.avx512bw && self.avx512vl {
            512
        } else if self.avx2 || self.avx {
            256
        } else if self.sse2 {
            128
        } else {
            0
        }
    }
}

/// Знімок фактів про процесор.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct CpuFacts {
    pub vendor: String,
    pub brand: String,
    pub family: u32,
    pub model: u32,
    pub stepping: u32,
    pub logical_processors: u32,
    pub simd: Simd,
}

impl CpuFacts {
    /// Пари ключ-значення для передачі в SENS.
    ///
    /// Оголошуються лише **присутні** розширення: відсутність — це відсутність
    /// ключа, а не `0`, щоб програма не сплутала «немає» зі «значення нуль».
    pub fn as_pairs(&self) -> Vec<(String, String)> {
        let mut out = vec![
            ("vendor".to_owned(), self.vendor.clone()),
            ("brand".to_owned(), self.brand.clone()),
            ("family".to_owned(), self.family.to_string()),
            ("model".to_owned(), self.model.to_string()),
            ("stepping".to_owned(), self.stepping.to_string()),
            (
                "logical_processors".to_owned(),
                self.logical_processors.to_string(),
            ),
            (
                "widest_vector_bits".to_owned(),
                self.simd.widest_vector_bits().to_string(),
            ),
        ];
        for (name, present) in [
            ("sse2", self.simd.sse2),
            ("avx", self.simd.avx),
            ("avx2", self.simd.avx2),
            ("avx512f", self.simd.avx512f),
            ("avx512bw", self.simd.avx512bw),
            ("avx512vl", self.simd.avx512vl),
            ("bmi1", self.simd.bmi1),
            ("bmi2", self.simd.bmi2),
            ("fma", self.simd.fma),
            ("popcnt", self.simd.popcnt),
        ] {
            if present {
                out.push((name.to_owned(), "1".to_owned()));
            }
        }
        out
    }
}

/// Читає факти про процесор.
///
/// Поза x86-64 повертає порожній знімок: `cpuid` там не існує, а вигадувати
/// значення заборонено.
pub fn read_facts() -> CpuFacts {
    #[cfg(target_arch = "x86_64")]
    {
        read_facts_x86_64()
    }
    #[cfg(not(target_arch = "x86_64"))]
    {
        CpuFacts::default()
    }
}

#[cfg(target_arch = "x86_64")]
fn read_facts_x86_64() -> CpuFacts {
    use core::arch::x86_64::__cpuid;

    let leaf0 = __cpuid(0);
    let mut vendor_bytes = [0u8; 12];
    vendor_bytes[0..4].copy_from_slice(&leaf0.ebx.to_le_bytes());
    vendor_bytes[4..8].copy_from_slice(&leaf0.edx.to_le_bytes());
    vendor_bytes[8..12].copy_from_slice(&leaf0.ecx.to_le_bytes());
    let vendor = String::from_utf8_lossy(&vendor_bytes)
        .trim_end_matches('\0')
        .to_owned();

    let leaf1 = __cpuid(1);
    let stepping = leaf1.eax & 0xF;
    let base_model = (leaf1.eax >> 4) & 0xF;
    let base_family = (leaf1.eax >> 8) & 0xF;
    let ext_model = (leaf1.eax >> 16) & 0xF;
    let ext_family = (leaf1.eax >> 20) & 0xFF;
    // Intel SDM Vol. 2A: сімейство й модель розширюються однаково для AMD і Intel.
    let family = if base_family == 0xF {
        base_family + ext_family
    } else {
        base_family
    };
    let model = if base_family == 0x6 || base_family == 0xF {
        (ext_model << 4) + base_model
    } else {
        base_model
    };
    let logical_processors = (leaf1.ebx >> 16) & 0xFF;

    let ecx1 = leaf1.ecx;
    let edx1 = leaf1.edx;
    let mut simd = Simd {
        sse2: edx1 & (1 << 26) != 0,
        fma: ecx1 & (1 << 12) != 0,
        popcnt: ecx1 & (1 << 23) != 0,
        avx: ecx1 & (1 << 28) != 0,
        ..Simd::default()
    };

    if leaf0.eax >= 7 {
        let leaf7 = __cpuid(7);
        simd.avx2 = leaf7.ebx & (1 << 5) != 0;
        simd.bmi1 = leaf7.ebx & (1 << 3) != 0;
        simd.bmi2 = leaf7.ebx & (1 << 8) != 0;
        simd.avx512f = leaf7.ebx & (1 << 16) != 0;
        simd.avx512bw = leaf7.ebx & (1 << 30) != 0;
        simd.avx512vl = leaf7.ebx & (1 << 31) != 0;
    }

    let mut brand = String::new();
    let ext0 = __cpuid(0x8000_0000);
    if ext0.eax >= 0x8000_0004 {
        let mut brand_bytes = [0u8; 48];
        for (index, leaf) in (0x8000_0002..=0x8000_0004).enumerate() {
            let data = __cpuid(leaf);
            let base = index * 16;
            brand_bytes[base..base + 4].copy_from_slice(&data.eax.to_le_bytes());
            brand_bytes[base + 4..base + 8].copy_from_slice(&data.ebx.to_le_bytes());
            brand_bytes[base + 8..base + 12].copy_from_slice(&data.ecx.to_le_bytes());
            brand_bytes[base + 12..base + 16].copy_from_slice(&data.edx.to_le_bytes());
        }
        brand = String::from_utf8_lossy(&brand_bytes)
            .trim_end_matches('\0')
            .trim()
            .to_owned();
    }

    CpuFacts {
        vendor,
        brand,
        family,
        model,
        stepping,
        logical_processors,
        simd,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn widest_vector_requires_every_avx512_flag() {
        let partial = Simd {
            avx512f: true,
            ..Simd::default()
        };
        assert_eq!(
            partial.widest_vector_bits(),
            0,
            "F без BW і VL не дає жодної ширини — обіцяти 512 було б неправдою"
        );

        let full = Simd {
            avx512f: true,
            avx512bw: true,
            avx512vl: true,
            ..Simd::default()
        };
        assert_eq!(full.widest_vector_bits(), 512);
    }

    #[test]
    fn widest_vector_falls_back_in_order() {
        assert_eq!(
            Simd {
                avx2: true,
                ..Simd::default()
            }
            .widest_vector_bits(),
            256
        );
        assert_eq!(
            Simd {
                sse2: true,
                ..Simd::default()
            }
            .widest_vector_bits(),
            128
        );
        assert_eq!(Simd::default().widest_vector_bits(), 0);
    }

    #[test]
    fn absent_extensions_are_omitted_not_zeroed() {
        let facts = CpuFacts {
            vendor: "TestVendor".to_owned(),
            simd: Simd {
                sse2: true,
                avx2: true,
                ..Simd::default()
            },
            ..CpuFacts::default()
        };
        let pairs = facts.as_pairs();
        assert!(pairs.iter().any(|(k, v)| k == "sse2" && v == "1"));
        assert!(pairs.iter().any(|(k, v)| k == "avx2" && v == "1"));
        assert!(
            !pairs.iter().any(|(k, _)| k == "avx512f"),
            "відсутнє розширення не оголошується взагалі"
        );
    }

    #[test]
    fn reading_facts_never_panics() {
        let facts = read_facts();
        #[cfg(target_arch = "x86_64")]
        assert!(!facts.vendor.is_empty(), "cpuid мусить дати вендора");
        #[cfg(not(target_arch = "x86_64"))]
        assert!(facts.vendor.is_empty(), "поза x86-64 — чесний порожній знімок");
    }
}
