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
//! Backend входить до кореневого workspace і має окремі нативні перевірки
//! Windows x64. На інших платформах системна capability відмовляє явно.
//!
//! # Межа відповідальності
//!
//! - реєстрація можливості — host-адаптером;
//! - дозвіл сесії — у `sens::Environment` (`host_capability_allowlist`);
//! - сам виклик Win32 — тут.
//!
//! Три різні стани, які не можна змішувати.

mod capabilities;
#[cfg(windows)]
pub mod cpu;
pub mod profile;
#[cfg(windows)]
pub mod storage;
pub mod system;

pub(crate) use sens::Environment;
#[cfg(test)]
pub(crate) use sens::{
    ErrorKind, LanguageError, Span, Value, eval_expr, parse, register_evaluated_capability,
};

/// Версія формату профілю, яку розуміє цей крейт.
pub const PROFILE_FORMAT_VERSION: u32 = 1;

/// Реєструє read-only факти Windows як host capability, не надаючи дозволу сесії.
pub fn install() {
    capabilities::install();
}
