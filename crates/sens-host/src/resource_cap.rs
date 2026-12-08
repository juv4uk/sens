//! Дешева host-модель resource capability (P2 research).
//!
//! Не є частиною Contract 12.0 і не реєструє semantic special forms.
//! Призначення: fail-closed життєвий цикл handle (open / use / close)
//! без weak refs і finalizers — узгоджено з GC-контрактом SENS.
//!
//! Імена помилок збігаються з `research/safety/resource_capability_model.py`.

use std::collections::HashMap;

/// Іменовані відмови — не UB, не silent success.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CapError {
    Stale,
    DoubleClose,
    Unknown,
}

impl CapError {
    pub const fn code(self) -> &'static str {
        match self {
            Self::Stale => "resource-capability-stale",
            Self::DoubleClose => "resource-capability-double-close",
            Self::Unknown => "resource-capability-unknown",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum CapState {
    Live,
    Closed,
}

#[derive(Debug, Clone)]
struct Capability {
    label: String,
    state: CapState,
}

/// Таблиця capabilities одного session scope (не ambient global authority).
#[derive(Debug, Default)]
pub struct CapabilityTable {
    next: u64,
    caps: HashMap<u64, Capability>,
}

impl CapabilityTable {
    pub fn new() -> Self {
        Self {
            next: 1,
            caps: HashMap::new(),
        }
    }

    pub fn open(&mut self, label: impl Into<String>) -> u64 {
        let id = self.next;
        self.next = self.next.saturating_add(1);
        self.caps.insert(
            id,
            Capability {
                label: label.into(),
                state: CapState::Live,
            },
        );
        id
    }

    pub fn use_cap(&self, id: u64) -> Result<&str, CapError> {
        match self.caps.get(&id) {
            None => Err(CapError::Unknown),
            Some(cap) if cap.state != CapState::Live => Err(CapError::Stale),
            Some(cap) => Ok(cap.label.as_str()),
        }
    }

    pub fn close(&mut self, id: u64) -> Result<(), CapError> {
        match self.caps.get_mut(&id) {
            None => Err(CapError::Unknown),
            Some(cap) if cap.state == CapState::Closed => Err(CapError::DoubleClose),
            Some(cap) => {
                cap.state = CapState::Closed;
                Ok(())
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn open_use_close_ok() {
        let mut t = CapabilityTable::new();
        let id = t.open("demo");
        assert_eq!(t.use_cap(id).unwrap(), "demo");
        t.close(id).unwrap();
    }

    #[test]
    fn use_after_close_is_stale() {
        let mut t = CapabilityTable::new();
        let id = t.open("demo");
        t.close(id).unwrap();
        assert_eq!(t.use_cap(id), Err(CapError::Stale));
        assert_eq!(CapError::Stale.code(), "resource-capability-stale");
    }

    #[test]
    fn double_close_named() {
        let mut t = CapabilityTable::new();
        let id = t.open("demo");
        t.close(id).unwrap();
        assert_eq!(t.close(id), Err(CapError::DoubleClose));
    }

    #[test]
    fn unknown_id() {
        let t = CapabilityTable::new();
        assert_eq!(t.use_cap(99), Err(CapError::Unknown));
    }

    #[test]
    fn no_ambient_authority_across_tables() {
        let mut a = CapabilityTable::new();
        let id = a.open("secret");
        let b = CapabilityTable::new();
        assert_eq!(b.use_cap(id), Err(CapError::Unknown));
    }
}
