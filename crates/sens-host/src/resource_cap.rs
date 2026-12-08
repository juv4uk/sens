//! Дешева host-модель resource capability (P2 research).
//!
//! Не є частиною Contract 12.0 і не реєструє semantic special forms.
//! Призначення: fail-closed життєвий цикл handle (open / use / close)
//! без weak refs і finalizers — узгоджено з GC-контрактом SENS.
//!
//! Імена помилок збігаються з `research/safety/resource_capability_model.py`.
//!
//! Handle = (slot, generation). Після close generation зростає; stale token
//! не може «підхопити» новий open у той самий slot (анти-ABA).

use std::collections::HashMap;

/// Публічний capability token (не сирий usize без generation).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct CapId {
    pub slot: u64,
    pub generation: u64,
}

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
    generation: u64,
}

/// Таблиця capabilities одного session scope (не ambient global authority).
#[derive(Debug, Default)]
pub struct CapabilityTable {
    next_slot: u64,
    caps: HashMap<u64, Capability>,
}

impl CapabilityTable {
    pub fn new() -> Self {
        Self {
            next_slot: 1,
            caps: HashMap::new(),
        }
    }

    pub fn open(&mut self, label: impl Into<String>) -> CapId {
        let slot = self.next_slot;
        self.next_slot = self.next_slot.saturating_add(1);
        let generation = 1;
        self.caps.insert(
            slot,
            Capability {
                label: label.into(),
                state: CapState::Live,
                generation,
            },
        );
        CapId { slot, generation }
    }

    fn lookup<'a>(&'a self, id: CapId) -> Result<&'a Capability, CapError> {
        match self.caps.get(&id.slot) {
            None => Err(CapError::Unknown),
            Some(cap) if cap.generation != id.generation => Err(CapError::Stale),
            Some(cap) => Ok(cap),
        }
    }

    pub fn use_cap(&self, id: CapId) -> Result<&str, CapError> {
        let cap = self.lookup(id)?;
        if cap.state != CapState::Live {
            return Err(CapError::Stale);
        }
        Ok(cap.label.as_str())
    }

    pub fn close(&mut self, id: CapId) -> Result<(), CapError> {
        match self.caps.get_mut(&id.slot) {
            None => Err(CapError::Unknown),
            Some(cap) if cap.generation != id.generation => Err(CapError::Stale),
            Some(cap) if cap.state == CapState::Closed => Err(CapError::DoubleClose),
            Some(cap) => {
                cap.state = CapState::Closed;
                // Bump generation so a recycled slot cannot revive this token.
                cap.generation = cap.generation.saturating_add(1);
                Ok(())
            }
        }
    }

    /// Дослідницький recycle: відкрити новий resource у старому slot.
    /// Старий CapId лишається stale.
    pub fn reopen_slot(&mut self, slot: u64, label: impl Into<String>) -> Result<CapId, CapError> {
        match self.caps.get_mut(&slot) {
            None => Err(CapError::Unknown),
            Some(cap) => {
                let generation = cap.generation.saturating_add(1);
                *cap = Capability {
                    label: label.into(),
                    state: CapState::Live,
                    generation,
                };
                Ok(CapId { slot, generation })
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
        assert_eq!(
            t.use_cap(CapId {
                slot: 99,
                generation: 1
            }),
            Err(CapError::Unknown)
        );
    }

    #[test]
    fn no_ambient_authority_across_tables() {
        let mut a = CapabilityTable::new();
        let id = a.open("secret");
        let b = CapabilityTable::new();
        assert_eq!(b.use_cap(id), Err(CapError::Unknown));
    }

    #[test]
    fn aba_reopen_does_not_revive_old_token() {
        let mut t = CapabilityTable::new();
        let old = t.open("first");
        t.close(old).unwrap();
        let new = t.reopen_slot(old.slot, "second").unwrap();
        assert_ne!(old.generation, new.generation);
        assert_eq!(t.use_cap(old), Err(CapError::Stale));
        assert_eq!(t.use_cap(new).unwrap(), "second");
    }
}
