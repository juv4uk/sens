//! WebAssembly bindings exposing the canonical sens engine to the browser.
//! Persistent session with core.lisp preloaded on first call.

use sens::{
    eval_program, present_system_message, render_error_for_presentation,
    render_value_for_presentation, Environment, PresentationLanguage, Session,
};
use sens_literate::SourceMode;
use serde::{Deserialize, Serialize};
use std::cell::RefCell;
use wasm_bindgen::prelude::*;

const SURFACE_PREREQUISITES: &[(&str, Option<u32>)] = &[
    ("unify.lisp", Some(0)),
    ("reason.lisp", Some(1)),
    ("forward.lisp", Some(2)),
    ("knowledge.lisp", Some(3)),
    ("persistent-map.lisp", Some(4)),
    ("persistent-vector.lisp", Some(5)),
    // Єдиний штатний loader: WASM не вбудовує окрему копію time.lisp.
    ("time.lisp", None),
    ("epistemic.lisp", Some(6)),
];

const UK_SURFACE_ASSET: u32 = 7;
const UKR_SURFACE_ASSET: u32 = 8;

unsafe extern "C" {
    fn sens_wasm_source_asset_len(asset: u32) -> usize;
    fn sens_wasm_source_asset_copy(asset: u32, destination: *mut u8, capacity: usize) -> isize;
}

fn source_asset(asset: u32) -> Result<String, String> {
    const MAX_SOURCE_BYTES: usize = 16 * 1024 * 1024;

    // Zig transports opaque bytes only. SENS remains responsible for UTF-8
    // validation, parsing, and every interpretation of the source.
    // SAFETY: `asset` is an opaque identifier produced by this crate's own loader and the call only returns a length; no pointer is exposed or dereferenced.
    let length = unsafe { sens_wasm_source_asset_len(asset) };
    if length == 0 || length > MAX_SOURCE_BYTES {
        return Err(format!(
            "Неприпустимий розмір джерела Zig asset {asset}: {length}"
        ));
    }

    let mut bytes = vec![0; length];
    // SAFETY: the destination is a live `Vec` sized by the required-length query above, so the codec writes only inside it.
    let copied = unsafe { sens_wasm_source_asset_copy(asset, bytes.as_mut_ptr(), bytes.len()) };
    if copied < 0 || copied as usize != length {
        return Err(format!(
            "Zig asset {asset} скопійовано не повністю: очікувалося {length}, отримано {copied}"
        ));
    }
    String::from_utf8(bytes).map_err(|error| format!("Zig asset {asset} не є UTF-8: {error}"))
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum WebSurface {
    Core,
    English,
    Ukrainian,
    UkrainianFull,
    Sanskrit,
}

impl WebSurface {
    fn parse(value: &str) -> Option<Self> {
        match value.trim().to_lowercase().as_str() {
            "core" | "ядро" => Some(Self::Core),
            "en" | "english" | "англійська" => Some(Self::English),
            "ук" | "українська" => Some(Self::Ukrainian),
            "укр" | "ukr" | "українська-повна" => Some(Self::UkrainianFull),
            "sa" | "sanskrit" | "санскрит" => Some(Self::Sanskrit),
            _ => None,
        }
    }

    fn code(self) -> &'static str {
        match self {
            Self::Core => "core",
            Self::English => "en",
            Self::Ukrainian => "ук",
            Self::UkrainianFull => "укр",
            Self::Sanskrit => "sa",
        }
    }

    fn presentation(self) -> PresentationLanguage {
        match self {
            Self::Core => PresentationLanguage::Canonical,
            Self::English => PresentationLanguage::English,
            Self::Ukrainian | Self::UkrainianFull => PresentationLanguage::Ukrainian,
            Self::Sanskrit => PresentationLanguage::Sanskrit,
        }
    }
}

fn load_surface_prerequisite(
    name: &str,
    source: Option<&str>,
    session: &mut Session,
) -> Result<(), String> {
    let result = match (name, source) {
        ("time.lisp", None) => sens::load_time_library(session),
        (_, Some(source))
            if matches!(
                name,
                "unify.lisp"
                    | "reason.lisp"
                    | "forward.lisp"
                    | "knowledge.lisp"
                    | "persistent-map.lisp"
            ) =>
        {
            sens::eval_pinned_reasoning_source(&format!("lib/{name}"), source, session)
        }
        (_, Some(source)) => eval_program(source, session),
        (_, None) => return Err(format!("Бібліотека {name} не має штатного завантажувача")),
    };
    result.map(|_| ()).map_err(|error| {
        let diagnostic = source
            .map(|source| error.render(source))
            .unwrap_or_else(|| error.to_string());
        format!("Помилка завантаження {name}: {diagnostic}")
    })
}

fn build_surface_layer(base: &Environment, surface: WebSurface) -> Result<Environment, String> {
    let layer = base.child();
    if matches!(
        surface,
        WebSurface::Ukrainian | WebSurface::UkrainianFull | WebSurface::Sanskrit
    ) {
        let mut session = Session {
            environment: layer.clone(),
        };
        for (name, asset) in SURFACE_PREREQUISITES {
            let source = asset.map(source_asset).transpose()?;
            load_surface_prerequisite(name, source.as_deref(), &mut session)?;
        }
        let (name, asset) = match surface {
            WebSurface::Ukrainian => ("uk.lisp", UK_SURFACE_ASSET),
            WebSurface::UkrainianFull => ("ukr.lisp", UKR_SURFACE_ASSET),
            // sa.lisp досі має застарілі імена, яких ядро вже не знає. Як і в
            // командній версії, санскритські назви беремо з чинних таблиць.
            WebSurface::Sanskrit | WebSurface::Core | WebSurface::English => return Ok(layer),
        };
        let source = source_asset(asset)?;
        eval_program(&source, &mut session)
            .map_err(|error| format!("failed to load {name}: {}", error.render(&source)))?;
    }
    Ok(layer)
}

struct WebSession {
    session: Session,
    base_environment: Environment,
    user_environment: Environment,
    surface: WebSurface,
}

impl WebSession {
    fn new(mut session: Session) -> Result<Self, String> {
        // `time.lisp` installs its exact D10 mechanism in the root frame.
        // Load it before making the child frame used by UI projections;
        // the shared bootstrap state then makes the surface prerequisite a no-op.
        sens::load_time_library(&mut session)
            .map_err(|error| format!("Помилка штатного завантаження time.lisp: {}", error))?;
        let base_environment = session.environment.clone();
        let surface_environment =
            build_surface_layer(&base_environment, WebSurface::UkrainianFull)?;
        let user_environment = surface_environment.child();
        session.environment = user_environment.clone();
        Ok(Self {
            session,
            base_environment,
            user_environment,
            surface: WebSurface::UkrainianFull,
        })
    }

    fn switch_surface(&mut self, surface: WebSurface) -> Result<(), String> {
        if self.surface == surface {
            return Ok(());
        }
        let surface_environment = build_surface_layer(&self.base_environment, surface)?;
        self.user_environment
            .reparent(surface_environment)
            .map_err(str::to_string)?;
        self.surface = surface;
        Ok(())
    }
}

thread_local! {
    static SESSION: RefCell<Option<WebSession>> = const { RefCell::new(None) };
}

#[derive(Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Evaluation {
    value: String,
    output: Vec<String>,
    ast: String,
    engine: String,
}

#[derive(Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Diagnostic {
    from: usize,
    to: usize,
    severity: &'static str,
    message: String,
}

fn remap_literate_error(
    mut error: sens::LanguageError,
    offset_maps: &[(usize, usize, usize)],
) -> sens::LanguageError {
    error.span.start = sens_literate::remap_offset(error.span.start, offset_maps);
    error.span.end = sens_literate::remap_offset(error.span.end, offset_maps);
    error
}

/// Ensures the shared session exists and has core.lisp preloaded.
/// Idempotent — subsequent calls are no-ops.
fn init_if_needed() -> Result<(), String> {
    SESSION.with(|slot| {
        let mut guard = slot.borrow_mut();
        if guard.is_none() {
            *guard = Some(WebSession::new(session_with_core()?)?);
        }
        Ok(())
    })
}

fn session_with_core() -> Result<Session, String> {
    let mut session = Session::default();
    // Той самий bootstrap, що й у native: макроси, перевірка чинності
    // кешу та вибір профілю належать одному loader, а не окремому WASM шляху.
    sens::load_core_library(&mut session)
        .map_err(|error| format!("Помилка штатного завантаження Core4: {error}"))?;
    Ok(session)
}

#[wasm_bindgen]
pub fn evaluate(source: &str, mode: JsValue) -> Result<JsValue, JsValue> {
    let source_mode = if mode.as_string().as_deref() == Some("markdown") {
        SourceMode::Literate
    } else {
        SourceMode::PureLisp
    };
    let evaluation =
        evaluate_impl(source, source_mode).map_err(|error| JsValue::from_str(&error))?;
    serde_wasm_bindgen::to_value(&evaluation).map_err(|e| JsValue::from_str(&e.to_string()))
}

/// Знаки `+` і `-` у таблицях мають по два мешканці: Д5 «додати»/«відняти»
/// і Д6 «найбільше»/«найменше». Точний покажчик на такій двозначності мовчить,
/// тож виклик ішов застарілим шляхом і не мав механізму. Командна версія
/// обирає дію Д5; тут те саме правило. Решту двозначних знаків не чіпаємо.
/// Дані під `як-є` та імена параметрів лишаються, як написані.
fn project_table_names(expression: &sens::Expr, environment: &Environment) -> sens::Expr {
    use sens::ExprKind;

    let kind = match &expression.kind {
        // «так» і «ні» — значення Д1, як у командній версії.
        ExprKind::Symbol(name)
            if matches!(name.as_ref(), "так" | "ні") && environment.get(name).is_none() =>
        {
            let bit = if name.as_ref() == "так" { "1" } else { "0" };
            match sens::parse_binary_source_words(bit)
                .ok()
                .and_then(|words| words.into_iter().next())
            {
                Some(word) => {
                    ExprKind::DomainIdentity(sens::DomainIdentity::from_source_word(word.word))
                }
                None => return expression.clone(),
            }
        }
        ExprKind::Symbol(name) if environment.get(name).is_none() => {
            let action = match name.as_ref() {
                "+" => "додати",
                "-" => "відняти",
                _ => return expression.clone(),
            };
            match sens::semantic_registry_export::exact_uk_callable_for_source_head(action) {
                Some(identity) => ExprKind::DomainIdentity(identity),
                None => return expression.clone(),
            }
        }
        ExprKind::List(items) => {
            let head = items.first().and_then(|item| match &item.kind {
                ExprKind::Symbol(name) => Some(name.as_ref()),
                _ => None,
            });
            if matches!(head, Some("як-є" | "quote" | "'")) {
                return expression.clone();
            }
            let parameters = matches!(head, Some("функція" | "lambda"));
            ExprKind::List(
                items
                    .iter()
                    .enumerate()
                    .map(|(index, item)| {
                        if parameters && index == 1 {
                            item.clone()
                        } else {
                            project_table_names(item, environment)
                        }
                    })
                    .collect::<Vec<_>>()
                    .into(),
            )
        }
        _ => return expression.clone(),
    };
    sens::Expr {
        kind,
        span: expression.span,
    }
}

/// Той самий шлях, що й у переглядачі, але без JsValue: його перевіряють звичайні тести.
fn evaluate_impl(source: &str, source_mode: SourceMode) -> Result<Evaluation, String> {
    init_if_needed()?;

    SESSION.with(|slot| {
        let mut guard = slot.borrow_mut();
        let state = guard.as_mut().expect("session set by init_if_needed");
        // Ukrainian human source uses decimal integer spellings as a source
        // projection into exact D24+ values. This happens before lowering for
        // both ordinary .lisp and fenced Markdown code, with original spans
        // restored for diagnostics. D1-D10 identities are never promoted.
        let presentation = state.surface.presentation();
        let (code, offset_maps) =
            sens_literate::extract_code(source, source_mode == SourceMode::Literate);
        let render = |error| {
            let error = remap_literate_error(error, &offset_maps);
            render_error_for_presentation(&error, source, presentation)
        };
        let (result, forms) = if source_mode == SourceMode::Literate && offset_maps.is_empty() {
            (
                sens::EvalResult {
                    value: sens::Value::Nil,
                    output: vec!["No sens code blocks found in markdown document.".to_string()],
                },
                vec![],
            )
        } else {
            let parsed = sens::parse(&code).map_err(render)?;
            let forms = if matches!(
                state.surface,
                WebSurface::Ukrainian | WebSurface::UkrainianFull
            ) {
                sens::source_projection::project_ukr_decimal_integer_literals(&parsed, &code)
                    .map_err(render)?
            } else {
                parsed
            };
            let forms: Vec<sens::Expr> = forms
                .iter()
                .map(|form| project_table_names(form, &state.session.environment))
                .collect();
            // Ядро вже завантажене в кореневий кадр (`session_with_core`).
            // Вдруге тут не можна: сесія працює в дочірньому кадрі, а точні
            // визначення ядра приймає лише кореневий.
            let result =
                sens::eval_parsed_expressions(&forms, &mut state.session).map_err(render)?;
            (result, forms)
        };

        Ok(Evaluation {
            value: render_value_for_presentation(&result.value, presentation),
            output: result.output,
            ast: format!("{forms:#?}"),
            engine: "sens · WASM".to_string(),
        })
    })
}

/// Force a fresh session (clears all definitions).
#[wasm_bindgen]
pub fn reset_session() {
    SESSION.with(|slot| {
        *slot.borrow_mut() = None;
    });
}

fn set_surface_impl(name: &str) -> Result<String, String> {
    init_if_needed()?;
    let surface = WebSurface::parse(name)
        .ok_or_else(|| format!("unknown surface: {name}; expected ук|укр|en|sa|core"))?;
    SESSION.with(|slot| {
        let mut guard = slot.borrow_mut();
        let state = guard.as_mut().expect("session set by init_if_needed");
        state.switch_surface(surface)?;
        Ok(state.surface.code().to_string())
    })
}

/// Змінює лише interaction/programming surface поточної browser-сесії.
#[wasm_bindgen]
pub fn set_surface(name: &str) -> Result<String, JsValue> {
    set_surface_impl(name).map_err(|error| JsValue::from_str(&error))
}

#[wasm_bindgen]
pub fn current_surface() -> String {
    if init_if_needed().is_err() {
        return "core".to_string();
    }
    SESSION.with(|slot| {
        slot.borrow()
            .as_ref()
            .map(|state| state.surface.code().to_string())
            .unwrap_or_else(|| "core".to_string())
    })
}

#[wasm_bindgen]
pub fn diagnose(source: &str, mode: JsValue) -> JsValue {
    let mode_str = mode.as_string().unwrap_or_default();
    let is_literate = mode_str == "markdown";
    let presentation = if init_if_needed().is_ok() {
        SESSION.with(|slot| {
            slot.borrow()
                .as_ref()
                .map(|state| state.surface.presentation())
                .unwrap_or(PresentationLanguage::Canonical)
        })
    } else {
        PresentationLanguage::Canonical
    };
    serde_wasm_bindgen::to_value(&diagnose_impl_with_presentation(
        source,
        is_literate,
        presentation,
    ))
    .unwrap_or(JsValue::NULL)
}

fn diagnose_impl_with_presentation(
    source: &str,
    is_literate: bool,
    presentation: PresentationLanguage,
) -> Vec<Diagnostic> {
    // extract_code/remap_offset are the same functions parse_literate()
    // itself uses internally (sens-literate/src/lib.rs) -- called
    // directly here, instead of going through parse_literate(), so the
    // offset_maps are available afterward to remap arity_diagnostics'
    // spans too, not just a parse error's.
    let (concatenated, offset_maps) = sens_literate::extract_code(source, is_literate);

    let mut diagnostics: Vec<Diagnostic> = Vec::new();

    if is_literate && offset_maps.is_empty() {
        return diagnostics;
    }

    match sens::parse(&concatenated) {
        Err(e) => diagnostics.push(Diagnostic {
            from: sens_literate::remap_offset(e.span.start, &offset_maps),
            to: sens_literate::remap_offset(e.span.end, &offset_maps),
            severity: "error",
            message: present_system_message(&e.message, presentation),
        }),
        // Only meaningful to check arity once the source actually
        // parses -- same order the native LSP server uses
        // (sens-lsp/src/server.rs's publish()), which this reuses
        // rather than reimplementing: canonical language-item arities
        // from sens::language_items(), not a WASM-side guess.
        Ok(_) => {
            if let Ok(arity_diags) = sens_lsp::analysis::arity_diagnostics(&concatenated) {
                for d in arity_diags {
                    diagnostics.push(Diagnostic {
                        from: sens_literate::remap_offset(d.span.start, &offset_maps),
                        to: sens_literate::remap_offset(d.span.end, &offset_maps),
                        severity: "error",
                        message: present_system_message(&d.message, presentation),
                    });
                }
            }
        }
    }

    diagnostics
}

// ── native tests ──

#[cfg(test)]
mod tests {
    use super::{evaluate_impl, reset_session, session_with_core, set_surface_impl, WebSession};
    use sens_literate::SourceMode;

    fn shown(source: &str) -> String {
        evaluate_impl(source, SourceMode::PureLisp)
            .map(|evaluation| evaluation.value)
            .unwrap_or_else(|error| format!("ПОМИЛКА: {error}"))
    }

    /// Перше, що пише гість у переглядачі: дії з числами мають той самий
    /// вислід, що й у командній версії.
    #[test]
    fn browser_surface_computes_exact_arithmetic() {
        reset_session();
        let cases = [
            ("(+ 1 2)", "3"),
            ("(+ 1/3 1/6)", "1/2"),
            ("(- 10 4)", "6"),
            ("(* 123456789 987654321)", "121932631112635269"),
            ("(/ 1 3)", "1/3"),
            ("(- 5)", "-5"),
            ("(+ (* 2 3) (- 10 4))", "12"),
            ("((функція (дія) (дія 1 2)) +)", "3"),
            ("(перше (як-є (+ 1 2)))", "+"),
            ("(найбільше 1 2)", "2"),
            ("(більше? 3 2)", "так"),
            ("(менше? 3 2)", "ні"),
            ("(якщо так 1 2)", "1"),
            ("(якщо ні 1 2)", "2"),
            ("(якщо (більше? 3 2) 1 2)", "1"),
            ("(за-умовою (ні 1) (так 2))", "2"),
            ("(перше (як-є (так)))", "так"),
            ("(тотожне? 1 1)", "так"),
            ("(= ((а 2)) (+ а 1))", "3"),
            ("(визначити квадрат (функція (х) (* х х)))", "<функція>"),
            ("(квадрат 12)", "144"),
            ("(нехай ((а 2)) (* а а))", "4"),
            ("(перше (список 1 2 3))", "1"),
        ];
        let failed: Vec<String> = cases
            .iter()
            .map(|(source, expected)| (source, expected, shown(source)))
            .filter(|(_, expected, actual)| actual != *expected)
            .map(|(source, expected, actual)| {
                format!("{source}: чекали {expected}, маємо {actual}")
            })
            .collect();
        assert!(failed.is_empty(), "{}", failed.join("\n"));
    }

    #[test]
    fn arithmetic_survives_switching_the_surface() {
        reset_session();
        for surface in ["ук", "en", "sa", "core"] {
            set_surface_impl(surface).expect("surface switches");
            set_surface_impl("укр").expect("surface switches back");
            assert_eq!(shown("(+ 1 2)"), "3", "після поверхні {surface}");
        }
    }

    #[test]
    fn initial_full_ukrainian_surface_bootstraps_time_before_child_frame() {
        let session = session_with_core().expect("Core4 bootstrap succeeds");
        let web_session = WebSession::new(session);

        assert!(
            web_session.is_ok(),
            "the default browser surface must load the canonical time mechanism at root before creating its child projection: {:?}",
            web_session.err()
        );
    }
}

/// Direct JS-callable string-slice: char-indexed substring with clamping.
/// Convenience for browser text processing without full sens evaluation.
#[wasm_bindgen]
pub fn string_slice(s: &str, start: i64, end: i64) -> String {
    let length = s.chars().count() as i64;
    let start = start.max(0).min(length) as usize;
    let end = end.clamp(start as i64, length) as usize;
    sens::string_slice_text(s, start, end)
}
