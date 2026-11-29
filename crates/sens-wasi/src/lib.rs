//! API сесії SENS для WASI без браузерних прив'язок і JavaScript.

use sens::{
    eval_program, load_core_library, render_value_for_presentation, LanguageError, MonotonicClock,
    PresentationLanguage, Session,
};
use std::{rc::Rc, time::Instant};

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Evaluation {
    pub value: String,
    pub output: Vec<String>,
}

/// Одна станова сесія SENS для процесу WASI або вбудованого середовища.
pub struct WasiSession {
    session: Session,
}

#[derive(Debug)]
struct WasiMonotonicClock {
    origin: Instant,
}

impl MonotonicClock for WasiMonotonicClock {
    fn monotonic_nanoseconds(&self) -> u128 {
        self.origin.elapsed().as_nanos()
    }
}

impl WasiSession {
    pub fn new() -> Result<Self, LanguageError> {
        let mut session = Session::default();
        session.environment = session.environment.clone().without_monotonic_clock();
        load_core_library(&mut session)?;
        // Match the browser embedder: the existing time library installs
        // the D10 host-observation mechanism and SENS-defined D9 derivations.
        sens::load_time_library(&mut session)?;
        Ok(Self { session })
    }

    /// Обчислити джерело в тривалій сесії та повернути лише новий вивід
    /// разом із канонічним текстовим поданням значення.
    pub fn evaluate(&mut self, source: &str) -> Result<Evaluation, LanguageError> {
        self.session.environment.output_take_new();
        let result = eval_program(source, &mut self.session)?;
        Ok(Evaluation {
            value: render_value_for_presentation(&result.value, PresentationLanguage::Canonical),
            output: self.session.environment.output_take_new(),
        })
    }

    /// Створити нову сесію та повторно завантажити канонічне ядро SENS.
    pub fn reset_session(&mut self) -> Result<(), LanguageError> {
        *self = Self::new()?;
        Ok(())
    }

    /// Надати цій сесії явну можливість годинника від хоста.
    pub fn install_clock(&mut self, clock: Rc<dyn MonotonicClock>) {
        self.session.environment = self.session.environment.clone().with_monotonic_clock(clock);
    }

    /// Explicitly grant this session the WASI host's monotonic clock.
    ///
    /// This supplies the existing SENS D10 `монотонний-наносекунди`
    /// mechanism; derived time operations remain defined by SENS. The host
    /// clock is nondeterministic, so replayable embeddings should use
    /// `install_clock` with a controlled source instead.
    pub fn install_wasi_monotonic_clock(&mut self) {
        self.install_clock(Rc::new(WasiMonotonicClock {
            origin: Instant::now(),
        }));
    }

    /// Відібрати раніше надану можливість годинника.
    pub fn revoke_clock(&mut self) {
        self.session.environment = self.session.environment.clone().without_monotonic_clock();
    }
}

pub fn evaluate(source: &str, session: &mut WasiSession) -> Result<Evaluation, LanguageError> {
    session.evaluate(source)
}

pub fn reset_session(session: &mut WasiSession) -> Result<(), LanguageError> {
    session.reset_session()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[derive(Debug)]
    struct FixedClock(u128);

    impl MonotonicClock for FixedClock {
        fn monotonic_nanoseconds(&self) -> u128 {
            self.0
        }
    }

    #[test]
    fn existing_sens_clock_surface_requires_an_explicit_capability() {
        let mut session = WasiSession::new().unwrap();
        let error = session.evaluate("(монотонний-наносекунди)").unwrap_err();
        assert_eq!(error.kind, sens::ErrorKind::MechanismUnavailable);

        session.install_clock(Rc::new(FixedClock(123_456)));
        let first = session.evaluate("(монотонний-наносекунди)").unwrap().value;
        let second = session.evaluate("(монотонний-наносекунди)").unwrap().value;
        assert_eq!(first, second);
    }

    #[test]
    fn derived_milliseconds_use_the_sens_time_law_with_a_fixed_clock() {
        for (nanoseconds, expected_milliseconds) in [
            (0, "0"),
            (999_999, "0"),
            (1_000_000, "1"),
            (1_000_000_000_000_000_000, "1000000000000"),
        ] {
            let mut session = WasiSession::new().unwrap();
            session.install_clock(Rc::new(FixedClock(nanoseconds)));

            let actual = session.evaluate("(монотонний-мс)").unwrap().value;
            assert_eq!(
                actual, expected_milliseconds,
                "clock reading {nanoseconds} ns"
            );
        }
    }
}
