//! Читання таблиці експортів PE-файлу → оголошення FFI для SENS.
//!
//! # Навіщо
//!
//! Щоб викликати функцію з нативної `.dll` з SENS, потрібно знати її **точне
//! ім'я** й те, що вона справді експортується. Цей крейт витягує таблицю
//! експортів із PE-файлу за специфікацією Microsoft PE/COFF.
//!
//! # Межа
//!
//! Тут **немає** реверс-інжинірингу поведінки: не відновлюються прототипи
//! функцій, не аналізуються драйвери, не витягуються IOCTL-коди. Крейт читає
//! **оголошену самим бінарником** таблицю експортів — те саме, що показує
//! `dumpbin /exports`.
//!
//! # Безпека розбору
//!
//! Вхід — довільні байти, тож **кожен** доступ перевіряється на межі. Паніки
//! на зіпсованому файлі немає: парсер повертає [`PeError`] із точним місцем.

#![forbid(unsafe_code)]

/// Один експортований символ.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Export {
    /// Ім'я, під яким символ видно ззовні.
    pub name: String,
    /// Порядковий номер (база + індекс).
    pub ordinal: u32,
    /// Адреса відносно бази образу.
    pub rva: u32,
}

/// Чому файл не вдалося прочитати.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum PeError {
    /// Файл коротший, ніж потрібно для структури за цим зміщенням.
    Truncated { what: &'static str, offset: usize },
    /// Немає сигнатури `MZ` на початку.
    NotMz,
    /// Немає сигнатури `PE\0\0` за `e_lfanew`.
    NotPe,
    /// Магія опційного заголовка не PE32 і не PE32+.
    BadOptionalMagic(u16),
    /// Таблиця експортів відсутня.
    NoExports,
    /// Адреса (RVA) не належить жодній секції.
    RvaOutsideSections(u32),
    /// Ім'я експорту не є UTF-8.
    BadName(usize),
}

impl std::fmt::Display for PeError {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            PeError::Truncated { what, offset } => {
                write!(formatter, "файл обірвано: {what} за зміщенням {offset}")
            }
            PeError::NotMz => write!(formatter, "немає сигнатури MZ"),
            PeError::NotPe => write!(formatter, "немає сигнатури PE"),
            PeError::BadOptionalMagic(magic) => {
                write!(formatter, "невідома магія опційного заголовка: 0x{magic:04X}")
            }
            PeError::NoExports => write!(formatter, "таблиця експортів відсутня"),
            PeError::RvaOutsideSections(rva) => {
                write!(formatter, "адреса 0x{rva:08X} не належить жодній секції")
            }
            PeError::BadName(offset) => {
                write!(formatter, "ім'я експорту не є UTF-8 за зміщенням {offset}")
            }
        }
    }
}

impl std::error::Error for PeError {}

fn u16_at(bytes: &[u8], offset: usize, what: &'static str) -> Result<u16, PeError> {
    let slice = bytes
        .get(offset..offset + 2)
        .ok_or(PeError::Truncated { what, offset })?;
    Ok(u16::from_le_bytes([slice[0], slice[1]]))
}

fn u32_at(bytes: &[u8], offset: usize, what: &'static str) -> Result<u32, PeError> {
    let slice = bytes
        .get(offset..offset + 4)
        .ok_or(PeError::Truncated { what, offset })?;
    Ok(u32::from_le_bytes([slice[0], slice[1], slice[2], slice[3]]))
}

/// Секція образу: як адреса перетворюється на зміщення у файлі.
#[derive(Debug, Clone, Copy)]
struct Section {
    virtual_address: u32,
    virtual_size: u32,
    raw_pointer: u32,
    raw_size: u32,
}

impl Section {
    fn contains(&self, rva: u32) -> bool {
        let span = self.virtual_size.max(self.raw_size);
        rva >= self.virtual_address && rva < self.virtual_address.saturating_add(span)
    }

    fn to_offset(&self, rva: u32) -> Option<usize> {
        if !self.contains(rva) {
            return None;
        }
        let delta = rva - self.virtual_address;
        if delta >= self.raw_size {
            // Адреса у віртуальній частині, якої немає у файлі (нулі при
            // завантаженні). Читати нема звідки.
            return None;
        }
        Some((self.raw_pointer + delta) as usize)
    }
}

/// Читає таблицю експортів.
pub fn read_exports(bytes: &[u8]) -> Result<Vec<Export>, PeError> {
    if bytes.get(0..2) != Some(b"MZ") {
        return Err(PeError::NotMz);
    }
    let pe_offset = u32_at(bytes, 0x3C, "e_lfanew")? as usize;
    if bytes.get(pe_offset..pe_offset + 4) != Some(b"PE\0\0") {
        return Err(PeError::NotPe);
    }

    // COFF-заголовок: 20 байтів після сигнатури.
    let coff = pe_offset + 4;
    let number_of_sections = u16_at(bytes, coff + 2, "NumberOfSections")? as usize;
    let size_of_optional = u16_at(bytes, coff + 16, "SizeOfOptionalHeader")? as usize;
    let optional = coff + 20;

    let magic = u16_at(bytes, optional, "optional magic")?;
    // PE32 — 0x10B, PE32+ — 0x20B. Таблиця каталогів зсунута по-різному.
    let data_directories = match magic {
        0x10B => optional + 96,
        0x20B => optional + 112,
        other => return Err(PeError::BadOptionalMagic(other)),
    };

    // Запис 0 — каталог експортів: (VirtualAddress, Size).
    let export_rva = u32_at(bytes, data_directories, "export directory RVA")?;
    if export_rva == 0 {
        return Err(PeError::NoExports);
    }

    // Секції йдуть одразу після опційного заголовка.
    let sections_start = optional + size_of_optional;
    let mut sections = Vec::with_capacity(number_of_sections);
    for index in 0..number_of_sections {
        let base = sections_start + index * 40;
        sections.push(Section {
            virtual_size: u32_at(bytes, base + 8, "section VirtualSize")?,
            virtual_address: u32_at(bytes, base + 12, "section VirtualAddress")?,
            raw_size: u32_at(bytes, base + 16, "section SizeOfRawData")?,
            raw_pointer: u32_at(bytes, base + 20, "section PointerToRawData")?,
        });
    }

    let map = |rva: u32| -> Result<usize, PeError> {
        sections
            .iter()
            .find_map(|section| section.to_offset(rva))
            .ok_or(PeError::RvaOutsideSections(rva))
    };

    let directory = map(export_rva)?;
    let ordinal_base = u32_at(bytes, directory + 16, "export Base")?;
    let number_of_functions = u32_at(bytes, directory + 20, "export NumberOfFunctions")? as usize;
    let number_of_names = u32_at(bytes, directory + 24, "export NumberOfNames")? as usize;
    let address_of_functions = u32_at(bytes, directory + 28, "export AddressOfFunctions")?;
    let address_of_names = u32_at(bytes, directory + 32, "export AddressOfNames")?;
    let address_of_ordinals = u32_at(bytes, directory + 36, "export AddressOfNameOrdinals")?;

    let functions = map(address_of_functions)?;
    let names = map(address_of_names)?;
    let ordinals = map(address_of_ordinals)?;

    // Імена йдуть паралельними масивами; порядковий номер береться з
    // AddressOfNameOrdinals як ІНДЕКС у AddressOfFunctions.
    let mut out = Vec::with_capacity(number_of_names);
    for index in 0..number_of_names {
        let name_rva = u32_at(bytes, names + index * 4, "export name RVA")?;
        let name_offset = map(name_rva)?;
        let tail = bytes
            .get(name_offset..)
            .ok_or(PeError::Truncated {
                what: "export name",
                offset: name_offset,
            })?;
        let end = tail.iter().position(|byte| *byte == 0).ok_or(PeError::Truncated {
            what: "export name terminator",
            offset: name_offset,
        })?;
        let name = std::str::from_utf8(&tail[..end])
            .map_err(|_| PeError::BadName(name_offset))?
            .to_owned();

        let function_index =
            u16_at(bytes, ordinals + index * 2, "export ordinal")? as usize;
        if function_index >= number_of_functions {
            continue;
        }
        let rva = u32_at(
            bytes,
            functions + function_index * 4,
            "export function RVA",
        )?;
        out.push(Export {
            name,
            ordinal: ordinal_base.wrapping_add(function_index as u32),
            rva,
        });
    }

    Ok(out)
}

/// Генерує оголошення для SENS.
///
/// Форма — проста й перевірювана: один рядок на символ, з бібліотекою й
/// порядковим номером. Це **дані для людини й для наступного кроку**, а не
/// готова прив'язка: сигнатури тут не відновлюються, бо таблиця експортів їх
/// не містить.
pub fn emit_declarations(library: &str, exports: &[Export]) -> String {
    let mut out = String::new();
    out.push_str(&format!("; FFI-оголошення для {library}\n"));
    out.push_str("; Джерело: таблиця експортів PE. Сигнатури не відновлено.\n\n");
    for export in exports {
        out.push_str(&format!(
            "({} \"{}\" ordinal={} rva=0x{:08X})\n",
            "зовнішня-функція", export.name, export.ordinal, export.rva
        ));
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_file_without_mz_is_rejected() {
        assert_eq!(read_exports(b"not a pe"), Err(PeError::NotMz));
    }

    #[test]
    fn a_short_file_is_rejected_without_panic() {
        // Сама лише сигнатура MZ — далі читати нічого.
        assert!(matches!(
            read_exports(b"MZ"),
            Err(PeError::Truncated { .. })
        ));
    }

    #[test]
    fn every_prefix_of_a_pe_is_handled_without_panic() {
        // Головна властивість парсера: жоден префікс не панікує.
        let sample = crate::tests::synthetic_pe();
        for length in 0..sample.len() {
            let _ = read_exports(&sample[..length]);
        }
    }

    /// Мінімальний PE32+ з одним експортом — для перевірки самого парсера.
    pub(crate) fn synthetic_pe() -> Vec<u8> {
        let mut bytes = vec![0u8; 0x400];
        bytes[0..2].copy_from_slice(b"MZ");
        bytes[0x3C..0x40].copy_from_slice(&0x80u32.to_le_bytes());
        bytes[0x80..0x84].copy_from_slice(b"PE\0\0");

        let coff = 0x84;
        bytes[coff + 2..coff + 4].copy_from_slice(&1u16.to_le_bytes()); // секцій
        bytes[coff + 16..coff + 18].copy_from_slice(&0xF0u16.to_le_bytes()); // опційний

        let optional = coff + 20;
        bytes[optional..optional + 2].copy_from_slice(&0x20Bu16.to_le_bytes()); // PE32+

        // Каталог експортів — запис 0 у DataDirectory (PE32+ → optional+112).
        let directories = optional + 112;
        bytes[directories..directories + 4].copy_from_slice(&0x1000u32.to_le_bytes());
        bytes[directories + 4..directories + 8].copy_from_slice(&0x100u32.to_le_bytes());

        // Одна секція: RVA 0x1000 → файл 0x200, сирого розміру 0x200.
        let section = optional + 0xF0;
        bytes[section + 8..section + 12].copy_from_slice(&0x200u32.to_le_bytes());
        bytes[section + 12..section + 16].copy_from_slice(&0x1000u32.to_le_bytes());
        bytes[section + 16..section + 20].copy_from_slice(&0x200u32.to_le_bytes());
        bytes[section + 20..section + 24].copy_from_slice(&0x200u32.to_le_bytes());

        let export_dir = 0x200;
        bytes[export_dir + 16..export_dir + 20].copy_from_slice(&1u32.to_le_bytes()); // Base
        bytes[export_dir + 20..export_dir + 24].copy_from_slice(&1u32.to_le_bytes()); // Functions
        bytes[export_dir + 24..export_dir + 28].copy_from_slice(&1u32.to_le_bytes()); // Names
        bytes[export_dir + 28..export_dir + 32].copy_from_slice(&0x1040u32.to_le_bytes());
        bytes[export_dir + 32..export_dir + 36].copy_from_slice(&0x1044u32.to_le_bytes());
        bytes[export_dir + 36..export_dir + 40].copy_from_slice(&0x1048u32.to_le_bytes());

        // AddressOfFunctions[0] = RVA функції.
        bytes[0x240..0x244].copy_from_slice(&0x1100u32.to_le_bytes());
        // AddressOfNames[0] = RVA імені.
        bytes[0x244..0x248].copy_from_slice(&0x1050u32.to_le_bytes());
        // AddressOfNameOrdinals[0] = 0.
        bytes[0x248..0x24A].copy_from_slice(&0u16.to_le_bytes());
        // Ім'я.
        bytes[0x250..0x258].copy_from_slice(b"ProbeFn\0");

        bytes
    }

    #[test]
    fn a_synthetic_pe_yields_its_export() {
        let exports = read_exports(&synthetic_pe()).expect("синтетичний PE мусить розібратись");
        assert_eq!(exports.len(), 1);
        assert_eq!(exports[0].name, "ProbeFn");
        assert_eq!(exports[0].ordinal, 1);
        assert_eq!(exports[0].rva, 0x1100);
    }

    #[test]
    fn declarations_name_the_library_and_the_export() {
        let exports = vec![Export {
            name: "ProbeFn".to_owned(),
            ordinal: 1,
            rva: 0x1100,
        }];
        let text = emit_declarations("probe.dll", &exports);
        assert!(text.contains("probe.dll"));
        assert!(text.contains("ProbeFn"));
        assert!(text.contains("ordinal=1"));
        assert!(text.contains("rva=0x00001100"));
    }
}
