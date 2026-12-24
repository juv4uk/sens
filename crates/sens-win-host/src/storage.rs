//! Метадані доступних томів через документовані read-only Win32 API.
//!
//! Цей модуль не читає сирі сектори й не змінює файли чи томи. Літери, які
//! Windows перелічила, але які недоступні для запиту вільного місця, теж
//! повертаються — окремо від успішних результатів.

use std::io;

#[link(name = "kernel32")]
unsafe extern "system" {
    fn GetLogicalDrives() -> u32;
    fn GetDiskFreeSpaceExW(
        directory_name: *const u16,
        free_bytes_available: *mut u64,
        total_bytes: *mut u64,
        total_free_bytes: *mut u64,
    ) -> i32;
}

/// Точні лічильники одного доступного логічного тому.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct VolumeFacts {
    pub drive_letter: char,
    pub total_bytes: u64,
    /// Вільно для поточного користувача (враховує квоти).
    pub available_bytes: u64,
    /// Усього вільно на томі, незалежно від квот користувача.
    pub total_free_bytes: u64,
}

/// Причина, через яку не вдалося прочитати метадані переліченого тому.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct UnavailableDrive {
    pub drive_letter: char,
    pub os_error: Option<i32>,
}

/// Результати для доступних і недоступних літер, повернутих Windows.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct VolumeInventory {
    pub available: Vec<VolumeFacts>,
    pub unavailable: Vec<UnavailableDrive>,
}

/// Перелічує логічні диски та зчитує їхню місткість і вільне місце.
pub fn read_volumes() -> io::Result<VolumeInventory> {
    // SAFETY: виклик не приймає вказівників і лише читає системну bitmask.
    let mask = unsafe { GetLogicalDrives() };
    if mask == 0 {
        return Err(io::Error::last_os_error());
    }

    let mut inventory = VolumeInventory::default();
    for index in 0..26u32 {
        if mask & (1u32 << index) == 0 {
            continue;
        }

        let drive_letter = char::from(b'A' + index as u8);
        let path = [drive_letter as u16, b':' as u16, b'\\' as u16, 0];
        let mut available_bytes = 0u64;
        let mut total_bytes = 0u64;
        let mut total_free_bytes = 0u64;

        // SAFETY: path — завершений UTF-16 рядок; усі output pointers валідні.
        let result = unsafe {
            GetDiskFreeSpaceExW(
                path.as_ptr(),
                &mut available_bytes,
                &mut total_bytes,
                &mut total_free_bytes,
            )
        };
        if result == 0 {
            inventory.unavailable.push(UnavailableDrive {
                drive_letter,
                os_error: io::Error::last_os_error().raw_os_error(),
            });
            continue;
        }

        inventory.available.push(VolumeFacts {
            drive_letter,
            total_bytes,
            available_bytes,
            total_free_bytes,
        });
    }

    Ok(inventory)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_current_windows_volume_metadata_without_losing_failures() {
        let inventory = read_volumes().expect("Windows logical-drive enumeration must work");
        assert!(
            !inventory.available.is_empty() || !inventory.unavailable.is_empty(),
            "each drive bit must appear as available or as a named failure"
        );

        let mut seen = [false; 26];
        for drive in &inventory.available {
            let index = (drive.drive_letter as u8 - b'A') as usize;
            assert!(!seen[index], "duplicate drive {}", drive.drive_letter);
            seen[index] = true;
            assert!(drive.available_bytes <= drive.total_free_bytes);
            assert!(drive.total_free_bytes <= drive.total_bytes);
        }
        for drive in &inventory.unavailable {
            let index = (drive.drive_letter as u8 - b'A') as usize;
            assert!(!seen[index], "duplicate drive {}", drive.drive_letter);
            seen[index] = true;
            assert!(drive.os_error.is_some());
        }
    }
}
