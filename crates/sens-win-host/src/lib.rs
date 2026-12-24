//! Механічний Windows-host для SENS: виклики ОС і пристроїв.
//!
//! Цей крейт навмисно **не містить семантики мови**. Він виконує виклики,
//! які йому дали, і нічого не вирішує за програму. Це той самий патерн, що
//! вже діє в `crates/wsm-kernel-host`:
//!
//! > This crate deliberately owns no shared semantic value model.
//!
//! Семантика належить SENS. Win32 — лише host-механізм.
//!
//! # Статус
//!
//! `NOT_VERIFIED`: крейт не компілювався й не запускався — у середовищі, де
//! його написано, немає ні `cargo`, ні MSVC, ні Windows. Тому він і не
//! входить до `members` кореневого `Cargo.toml`.
//!
//! # Межа відповідальності
//!
//! - реєстрація можливості — у `sens-host`;
//! - дозвіл сесії — у `sens::Environment` (`host_capability_allowlist`);
//! - сам виклик Win32 — тут.
//!
//! Три різні стани, які не можна змішувати.

#[cfg(windows)]
pub mod cpu;
pub mod profile;
#[cfg(windows)]
pub mod storage;
pub mod system;

/// Версія формату профілю, яку розуміє цей крейт.
pub const PROFILE_FORMAT_VERSION: u32 = 1;
