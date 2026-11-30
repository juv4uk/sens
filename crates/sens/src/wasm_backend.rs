//! Малий компілятор точного Core-піднабору SENS у WebAssembly Core module.
//!
//! Це окремий backend, а не WASI-обгортка інтерпретатора: згенерований модуль
//! сам виконує підтримані D3-операції й не імпортує evaluator.

use crate::syntax::{Expr, ExprKind};
use crate::{CoreDomainIdentity, LanguageError};
use std::collections::BTreeMap;
use std::fmt;

const NIL: u32 = 0;
const SYMBOL_TAG: u32 = 0x1000_0000;
const PAIR_TAG: u32 = 0x2000_0000;
const D1_NO: u32 = 0x3000_0000;
const D1_YES: u32 = 0x4000_0000;
const TAG_MASK: u32 = 0xf000_0000;
const PAYLOAD_MASK: u32 = 0x0fff_ffff;

/// Кодує quoted symbol у D7-проєкції, заданій його написанням у джерелі.
///
/// Для ASCII чинна identity-проєкція (координата дорівнює ASCII-коду);
/// не-ASCII написання мають належати українській проєкції. Профіль обирається
/// один раз за написанням — повторного спробування іншої розкладки немає.
fn encode_quoted_symbol(name: &str) -> Result<crate::Text7, crate::Text7ProjectionError> {
    let layout = if name.is_ascii() {
        crate::Text7Layout::En
    } else {
        crate::Text7Layout::Uk
    };
    crate::encode_text7(name, layout)
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct WasmCompileError {
    message: String,
}

impl WasmCompileError {
    fn new(message: impl Into<String>) -> Self {
        Self {
            message: message.into(),
        }
    }
}

impl fmt::Display for WasmCompileError {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        formatter.write_str(&self.message)
    }
}

impl std::error::Error for WasmCompileError {}

impl From<LanguageError> for WasmCompileError {
    fn from(error: LanguageError) -> Self {
        Self::new(error.to_string())
    }
}

/// Перетворює точне джерело SENS на текстовий WebAssembly Core module (WAT).
///
/// Підтримуються лише D3 QUOTE, CONS, CAR, CDR, ATOM, EQ і COND, D1-літерали,
/// символи в quoted-даних і структурні пари/списки. Інші форми відхиляються
/// під час компіляції. Результат має експорт `sens_result` (D1:так → 1,
/// D1:ні → 0) та `_start` для запуску через WASI Preview 1.
pub fn compile_core_module(source: &str) -> Result<String, WasmCompileError> {
    let parsed = crate::parse_exact_domain_source(source)?;
    let lowered = crate::eval::lower::lower_exact_domain_program(&parsed);
    crate::eval::validate_exact_executable_heads(&lowered)?;
    Compiler::new().compile(&lowered)
}

/// Компілює AST, відновлений із точних бінарних слів SENS.
///
/// Цей шлях не проходить через Unicode або `.lisp` проєкцію: T5M-транспорт
/// має бути декодований Zig-входом, а тут SENS читає exact-domain слова та D2.
pub fn compile_binary_core_module(
    words: &[crate::ExactDomainWord],
) -> Result<String, WasmCompileError> {
    let program = crate::PhysicalT5Program::from_exact_domain_words(words)?;
    Compiler::new().compile(program.forms())
}

struct Compiler {
    body: Vec<String>,
    locals: usize,
    symbols: BTreeMap<Vec<u8>, u32>,
}

impl Compiler {
    fn new() -> Self {
        Self {
            body: Vec::new(),
            locals: 0,
            symbols: BTreeMap::new(),
        }
    }

    fn compile(mut self, expressions: &[Expr]) -> Result<String, WasmCompileError> {
        if expressions.is_empty() {
            return Err(WasmCompileError::new("програма SENS порожня"));
        }

        for (index, expression) in expressions.iter().enumerate() {
            let result = self.compile_expression(expression)?;
            if index + 1 != expressions.len() {
                self.emit("drop");
            } else {
                self.require_d1(result)?;
            }
        }

        let local_declarations = (0..self.locals)
            .map(|index| format!("    (local $t{index} i32)\n"))
            .collect::<String>();
        let body = self
            .body
            .into_iter()
            .map(|instruction| format!("    {instruction}\n"))
            .collect::<String>();

        Ok(format!(
            "(module\n\
             \x20 (import \"wasi_snapshot_preview1\" \"proc_exit\" (func $proc_exit (param i32)))\n\
             \x20 (memory (export \"memory\") 1)\n\
             \x20 (global $heap (mut i32) (i32.const 8))\n\
             \x20 (func $sens_result (export \"sens_result\") (result i32)\n\
             {local_declarations}\
             {body}\
             \x20 )\n\
             \x20 (func (export \"_start\")\n\
             \x20   call $sens_result\n\
             \x20   i32.eqz\n\
             \x20   call $proc_exit\n\
             \x20   unreachable\n\
             \x20 )\n\
             )\n"
        ))
    }

    fn local(&mut self) -> String {
        let local = self.locals;
        self.locals += 1;
        format!("t{local}")
    }

    fn emit(&mut self, instruction: impl Into<String>) {
        self.body.push(instruction.into());
    }

    fn compile_expression(&mut self, expression: &Expr) -> Result<ValueType, WasmCompileError> {
        match &expression.kind {
            ExprKind::DomainIdentity(identity) if identity.width() == 1 => {
                self.emit_i32(if identity.packed_bits() == 0 {
                    D1_NO
                } else {
                    D1_YES
                });
                Ok(ValueType::D1)
            }
            ExprKind::DomainCall(identity, arguments) => {
                let operation = d3_operation(*identity).ok_or_else(|| {
                    WasmCompileError::new(format!(
                        "Wasm backend не підтримує D{}:{:b}",
                        identity.width(),
                        identity.packed_bits()
                    ))
                })?;
                match operation {
                    D3Operation::Quote => {
                        let [datum] = arguments.as_ref() else {
                            return Err(arity_error("QUOTE", 1, arguments.len()));
                        };
                        self.compile_datum(datum)
                    }
                    D3Operation::Cons => {
                        let [head, tail] = arguments.as_ref() else {
                            return Err(arity_error("CONS", 2, arguments.len()));
                        };
                        let head_local = self.local();
                        self.compile_expression(head)?;
                        self.emit(format!("local.set ${head_local}"));
                        let tail_local = self.local();
                        self.compile_expression(tail)?;
                        self.emit(format!("local.set ${tail_local}"));
                        self.emit("global.get $heap");
                        let pair_local = self.local();
                        self.emit(format!("local.tee ${pair_local}"));
                        self.emit(format!("local.get ${head_local}"));
                        self.emit("i32.store offset=0 align=4");
                        self.emit(format!("local.get ${pair_local}"));
                        self.emit(format!("local.get ${tail_local}"));
                        self.emit("i32.store offset=4 align=4");
                        self.emit("global.get $heap");
                        self.emit("i32.const 8");
                        self.emit("i32.add");
                        self.emit("global.set $heap");
                        self.emit(format!("local.get ${pair_local}"));
                        self.emit(format!("i32.const {}", PAIR_TAG));
                        self.emit("i32.or");
                        Ok(ValueType::Pair)
                    }
                    D3Operation::Car | D3Operation::Cdr => {
                        let [pair] = arguments.as_ref() else {
                            return Err(arity_error(operation.name(), 1, arguments.len()));
                        };
                        let value = self.local();
                        self.compile_expression(pair)?;
                        self.emit(format!("local.tee ${value}"));
                        self.emit(format!("i32.const {}", TAG_MASK as i32));
                        self.emit("i32.and");
                        self.emit(format!("i32.const {}", PAIR_TAG));
                        self.emit("i32.ne");
                        self.emit("if");
                        self.emit("unreachable");
                        self.emit("end");
                        self.emit(format!("local.get ${value}"));
                        self.emit(format!("i32.const {}", PAYLOAD_MASK));
                        self.emit("i32.and");
                        self.emit(format!(
                            "i32.load offset={} align=4",
                            if operation == D3Operation::Car { 0 } else { 4 }
                        ));
                        Ok(ValueType::Unknown)
                    }
                    D3Operation::Atom => {
                        let [value] = arguments.as_ref() else {
                            return Err(arity_error("ATOM", 1, arguments.len()));
                        };
                        let value_local = self.local();
                        self.compile_expression(value)?;
                        self.emit(format!("local.set ${value_local}"));
                        self.emit(format!("local.get ${value_local}"));
                        self.emit(format!("i32.const {}", TAG_MASK as i32));
                        self.emit("i32.and");
                        self.emit(format!("i32.const {}", PAIR_TAG));
                        self.emit("i32.eq");
                        self.emit("if (result i32)");
                        self.emit_i32(D1_NO);
                        self.emit("else");
                        self.emit_i32(D1_YES);
                        self.emit("end");
                        Ok(ValueType::D1)
                    }
                    D3Operation::Eq => {
                        let [left, right] = arguments.as_ref() else {
                            return Err(arity_error("EQ", 2, arguments.len()));
                        };
                        let left_local = self.local();
                        self.compile_expression(left)?;
                        self.emit(format!("local.set ${left_local}"));
                        let right_local = self.local();
                        self.compile_expression(right)?;
                        self.emit(format!("local.set ${right_local}"));
                        self.require_atom_local(&left_local)?;
                        self.require_atom_local(&right_local)?;
                        self.emit(format!("local.get ${left_local}"));
                        self.emit(format!("local.get ${right_local}"));
                        self.emit("i32.eq");
                        self.emit("if (result i32)");
                        self.emit_i32(D1_YES);
                        self.emit("else");
                        self.emit_i32(D1_NO);
                        self.emit("end");
                        Ok(ValueType::D1)
                    }
                    D3Operation::Cond => self.compile_cond(arguments),
                }
            }
            ExprKind::List(items) if items.is_empty() => {
                self.emit_i32(NIL);
                Ok(ValueType::Nil)
            }
            ExprKind::Symbol(_) | ExprKind::List(_) | ExprKind::Pair(_, _) => Err(
                WasmCompileError::new("невикликані вирази дозволені лише в QUOTE"),
            ),
            other => Err(WasmCompileError::new(format!(
                "Wasm backend не підтримує AST-вузол {other:?}"
            ))),
        }
    }

    fn compile_cond(&mut self, clauses: &[Expr]) -> Result<ValueType, WasmCompileError> {
        let Some((first, rest)) = clauses.split_first() else {
            self.emit_i32(NIL);
            return Ok(ValueType::Nil);
        };
        let ExprKind::List(parts) = &first.kind else {
            return Err(WasmCompileError::new("клауза COND має бути списком"));
        };
        let [test, consequence] = parts.as_ref() else {
            return Err(WasmCompileError::new(
                "Wasm backend вимагає двопольову клаузу COND",
            ));
        };

        let test_local = self.local();
        self.compile_expression(test)?;
        self.emit(format!("local.set ${test_local}"));
        self.emit(format!("local.get ${test_local}"));
        self.emit(format!("i32.const {}", D1_NO));
        self.emit("i32.eq");
        self.emit(format!("local.get ${test_local}"));
        self.emit(format!("i32.const {}", D1_YES));
        self.emit("i32.eq");
        self.emit("i32.or");
        self.emit("i32.eqz");
        self.emit("if");
        self.emit("unreachable");
        self.emit("end");

        self.emit(format!("local.get ${test_local}"));
        self.emit(format!("i32.const {}", D1_YES));
        self.emit("i32.eq");
        self.emit("if (result i32)");
        let selected = self.compile_expression(consequence)?;
        self.emit("else");
        let skipped = self.compile_cond(rest)?;
        self.emit("end");
        if selected == skipped {
            Ok(selected)
        } else {
            Ok(ValueType::Unknown)
        }
    }

    fn compile_datum(&mut self, expression: &Expr) -> Result<ValueType, WasmCompileError> {
        match &expression.kind {
            ExprKind::Symbol(name) => {
                let text = encode_quoted_symbol(name).map_err(|error| {
                    WasmCompileError::new(format!(
                        "quoted symbol не має канонічного D7 кодування: {error}"
                    ))
                })?;
                self.compile_symbol(text.cells().to_vec())
            }
            ExprKind::List(items)
                if !items.is_empty()
                    && crate::canonical_reader::text7_atom(expression).is_some() =>
            {
                let text = crate::canonical_reader::text7_atom(expression)
                    .expect("guard admitted an exact D7 Text7 value");
                self.compile_symbol(text.cells().to_vec())
            }
            ExprKind::DomainIdentity(identity) if identity.width() == 7 => {
                let cell = u8::try_from(identity.packed_bits())
                    .map_err(|_| WasmCompileError::new("D7 комірка не вміщується в носій"))?;
                let text = crate::Text7::from_cells(vec![cell]).map_err(|error| {
                    WasmCompileError::new(format!("некоректна D7 комірка: {error}"))
                })?;
                self.compile_symbol(text.cells().to_vec())
            }
            ExprKind::DomainIdentity(identity) if identity.width() == 1 => {
                self.emit_i32(if identity.packed_bits() == 0 {
                    D1_NO
                } else {
                    D1_YES
                });
                Ok(ValueType::D1)
            }
            ExprKind::List(items) if items.is_empty() => {
                self.emit_i32(NIL);
                Ok(ValueType::Nil)
            }
            ExprKind::List(items) => {
                self.emit_i32(NIL);
                for item in items.iter().rev() {
                    let tail_local = self.local();
                    self.emit(format!("local.set ${tail_local}"));
                    let head_local = self.local();
                    self.compile_datum(item)?;
                    self.emit(format!("local.set ${head_local}"));
                    self.emit("global.get $heap");
                    let pair_local = self.local();
                    self.emit(format!("local.tee ${pair_local}"));
                    self.emit(format!("local.get ${head_local}"));
                    self.emit("i32.store offset=0 align=4");
                    self.emit(format!("local.get ${pair_local}"));
                    self.emit(format!("local.get ${tail_local}"));
                    self.emit("i32.store offset=4 align=4");
                    self.emit("global.get $heap");
                    self.emit("i32.const 8");
                    self.emit("i32.add");
                    self.emit("global.set $heap");
                    self.emit(format!("local.get ${pair_local}"));
                    self.emit(format!("i32.const {}", PAIR_TAG));
                    self.emit("i32.or");
                }
                Ok(ValueType::Pair)
            }
            ExprKind::Pair(head, tail) => {
                let head_local = self.local();
                self.compile_datum(head)?;
                self.emit(format!("local.set ${head_local}"));
                let tail_local = self.local();
                self.compile_datum(tail)?;
                self.emit(format!("local.set ${tail_local}"));
                self.emit("global.get $heap");
                let pair_local = self.local();
                self.emit(format!("local.tee ${pair_local}"));
                self.emit(format!("local.get ${head_local}"));
                self.emit("i32.store offset=0 align=4");
                self.emit(format!("local.get ${pair_local}"));
                self.emit(format!("local.get ${tail_local}"));
                self.emit("i32.store offset=4 align=4");
                self.emit("global.get $heap");
                self.emit("i32.const 8");
                self.emit("i32.add");
                self.emit("global.set $heap");
                self.emit(format!("local.get ${pair_local}"));
                self.emit(format!("i32.const {}", PAIR_TAG));
                self.emit("i32.or");
                Ok(ValueType::Pair)
            }
            other => Err(WasmCompileError::new(format!(
                "Wasm backend не підтримує quoted datum {other:?}"
            ))),
        }
    }

    fn compile_symbol(&mut self, key: Vec<u8>) -> Result<ValueType, WasmCompileError> {
        let next_id = self.symbols.len() as u32 + 1;
        let id = *self.symbols.entry(key).or_insert(next_id);
        if id > PAYLOAD_MASK {
            return Err(WasmCompileError::new("вичерпано ідентичності символів D7"));
        }
        self.emit_i32(SYMBOL_TAG | id);
        Ok(ValueType::Symbol)
    }

    fn require_atom_local(&mut self, local: &str) -> Result<(), WasmCompileError> {
        self.emit(format!("local.get ${local}"));
        self.emit(format!("i32.const {}", TAG_MASK as i32));
        self.emit("i32.and");
        self.emit(format!("i32.const {}", PAIR_TAG));
        self.emit("i32.eq");
        self.emit("if");
        self.emit("unreachable");
        self.emit("end");
        Ok(())
    }

    fn require_d1(&mut self, value_type: ValueType) -> Result<(), WasmCompileError> {
        if value_type != ValueType::D1 && value_type != ValueType::Unknown {
            return Err(WasmCompileError::new(
                "експортований результат SENS має бути значенням D1",
            ));
        }
        let value = self.local();
        self.emit(format!("local.set ${value}"));
        self.emit(format!("local.get ${value}"));
        self.emit(format!("i32.const {}", D1_NO));
        self.emit("i32.eq");
        self.emit(format!("local.get ${value}"));
        self.emit(format!("i32.const {}", D1_YES));
        self.emit("i32.eq");
        self.emit("i32.or");
        self.emit("i32.eqz");
        self.emit("if");
        self.emit("unreachable");
        self.emit("end");
        self.emit(format!("local.get ${value}"));
        self.emit(format!("i32.const {}", D1_YES));
        self.emit("i32.eq");
        Ok(())
    }

    fn emit_i32(&mut self, value: u32) {
        self.emit(format!("i32.const {}", value as i32));
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum ValueType {
    D1,
    Symbol,
    Nil,
    Pair,
    Unknown,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum D3Operation {
    Quote,
    Atom,
    Car,
    Cdr,
    Eq,
    Cond,
    Cons,
}

impl D3Operation {
    fn name(self) -> &'static str {
        match self {
            Self::Quote => "QUOTE",
            Self::Atom => "ATOM",
            Self::Car => "CAR",
            Self::Cdr => "CDR",
            Self::Eq => "EQ",
            Self::Cond => "COND",
            Self::Cons => "CONS",
        }
    }
}

fn d3_operation(identity: CoreDomainIdentity) -> Option<D3Operation> {
    let CoreDomainIdentity::D3(word) = identity else {
        return None;
    };
    match word.word().packed_bits() {
        0b001 => Some(D3Operation::Quote),
        0b010 => Some(D3Operation::Atom),
        0b100 => Some(D3Operation::Car),
        0b011 => Some(D3Operation::Cdr),
        0b101 => Some(D3Operation::Eq),
        0b110 => Some(D3Operation::Cond),
        0b111 => Some(D3Operation::Cons),
        _ => None,
    }
}

fn arity_error(operation: &str, expected: usize, actual: usize) -> WasmCompileError {
    WasmCompileError::new(format!(
        "{operation} очікує {expected} аргумент(и), отримано {actual}"
    ))
}

#[cfg(test)]
mod tests {
    use super::{compile_core_module, encode_quoted_symbol};

    const LAW: &str = include_str!("../../../tests/semantic/d3-first-of-singleton-law.lisp");
    const MUTANT: &str = include_str!("../../../tests/semantic/d3-first-of-singleton-mutant.lisp");
    const UKR_NESTED_TAIL: &str =
        include_str!("../../../tests/semantic/d3-ukr-nonatomic-nested-tail-law.lisp");
    const UKR_CDR_CAR: &str =
        include_str!("../../../tests/semantic/d3-ukr-second-via-cdr-car-law.lisp");
    const CORE_D3_LAW: &str = include_str!("../../../tests/semantic/core-d3-car-cdr-cons-law.lisp");
    const CORE_D3_MUTANT: &str =
        include_str!("../../../tests/semantic/core-d3-car-cdr-cons-mutant.lisp");
    const CORE_D3_LAW_BITS: &str = include_str!("../../../tests/semantic/core-d3-car-cdr-cons-law");
    const CORE_D3_MUTANT_BITS: &str =
        include_str!("../../../tests/semantic/core-d3-car-cdr-cons-mutant");

    #[test]
    fn d3_witnesses_with_canonical_uk_d7_compile_without_runtime_fallback() {
        for source in [LAW, MUTANT, UKR_NESTED_TAIL, UKR_CDR_CAR] {
            let module = compile_core_module(source).expect("supported D3 witness compiles");
            assert!(module.contains("(func $sens_result (export \"sens_result\")"));
            assert!(module.contains("(func (export \"_start\")"));
            assert_eq!(
                module
                    .lines()
                    .filter(|line| line.contains("(import "))
                    .count(),
                1
            );
            assert!(module.contains("\"wasi_snapshot_preview1\" \"proc_exit\""));
        }
    }

    #[test]
    fn quoted_symbols_preserve_exact_d7_coordinates() {
        assert_eq!(encode_quoted_symbol("a").unwrap().cells(), &[97]);
        assert_eq!(encode_quoted_symbol("b").unwrap().cells(), &[98]);
        assert_eq!(encode_quoted_symbol("ф").unwrap().cells(), &[97]);
        assert_eq!(encode_quoted_symbol("и").unwrap().cells(), &[98]);
        assert!(encode_quoted_symbol("aф").is_err());

        for source in [CORE_D3_LAW, CORE_D3_MUTANT] {
            compile_core_module(source).expect("quoted D7 symbols compile");
        }
    }

    #[test]
    fn exact_binary_d7_symbol_witnesses_compile_without_text_projection() {
        for source in [CORE_D3_LAW_BITS, CORE_D3_MUTANT_BITS] {
            let words = crate::parse_binary_source_words(source).expect("exact domain-word view");
            let exact = words
                .into_iter()
                .map(|word| {
                    crate::ExactDomainWord::Identity(crate::DomainIdentity::from_source_word(
                        word.word,
                    ))
                })
                .collect::<Vec<_>>();
            let module =
                super::compile_binary_core_module(&exact).expect("binary SENS words compile");
            assert!(module.contains("\"wasi_snapshot_preview1\" \"proc_exit\""));
        }
    }

    #[test]
    fn unsupported_semantic_forms_fail_closed() {
        let error = compile_core_module("(визначити x x)").expect_err("D4 is outside this slice");
        assert!(error.to_string().contains("не підтримує"));
    }
}
