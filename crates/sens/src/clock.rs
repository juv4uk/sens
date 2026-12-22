use std::{fmt::Debug, rc::Rc};

/// Явна можливість монотонного годинника, яку надає хост.
///
/// Годинник є станом сесії, а не прихованою залежністю обчислювача. Ціль без
/// наданого годинника (зокрема WASI за замовчуванням) відмовляє при виклику
/// допущеного механізму годинника.
pub trait MonotonicClock: Debug {
    fn monotonic_nanoseconds(&self) -> u128;

    /// Сире спостереження часу від початку епохи Unix. Календар і пояси
    /// визначає мова (lib/time.lisp). Типово можливості немає.
    fn unix_time(&self) -> Option<std::time::Duration> {
        None
    }
}

#[cfg(not(target_os = "wasi"))]
#[derive(Debug)]
struct HostMonotonicClock;

#[cfg(not(target_os = "wasi"))]
impl MonotonicClock for HostMonotonicClock {
    fn monotonic_nanoseconds(&self) -> u128 {
        static START: std::sync::OnceLock<std::time::Instant> = std::sync::OnceLock::new();
        START
            .get_or_init(std::time::Instant::now)
            .elapsed()
            .as_nanos()
    }

    fn unix_time(&self) -> Option<std::time::Duration> {
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .ok()
    }
}

pub(crate) fn default_monotonic_clock() -> Option<Rc<dyn MonotonicClock>> {
    #[cfg(not(target_os = "wasi"))]
    {
        Some(Rc::new(HostMonotonicClock))
    }

    #[cfg(target_os = "wasi")]
    {
        None
    }
}
