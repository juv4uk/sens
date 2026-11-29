//! API сесії SENS для WASI без браузерних прив'язок і JavaScript.

use sens::{
    eval_program, load_core_library, render_value_for_presentation, LanguageError, MonotonicClock,
    PresentationLanguage, Session,
};
use std::rc::Rc;

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Evaluation {
    pub value: String,
    pub output: Vec<String>,
}

/// Одна станова сесія SENS для процесу WASI або вбудованого середовища.
pub struct WasiSession {
    session: Session,
}

impl WasiSession {
    pub fn new() -> Result<Self, LanguageError> {
        let mut session = Session::default();
        session.environment = session.environment.clone().without_monotonic_clock();
        load_core_library(&mut session)?;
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
