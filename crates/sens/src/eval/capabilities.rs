//! capabilities.rs - the registration point for host capabilities.
//!
//! The canonical core ships ZERO host capabilities: no filesystem, no
//! processes, no sockets. What it ships instead is this registry: a host
//! adapter (the `sens-host` crate, a WASM shim, an embedder) may
//! install named special forms at startup. Until something registers a
//! name, evaluating it falls through to ordinary function application
//! and fails `UnknownSymbol` like any other unbound name - the same
//! fail-named discipline as everything else (S2).
//!
//! This makes "capability-free core" physically true rather than a
//! policy statement: the OS-touching code lives outside this crate, and
//! a build that never calls the installer cannot reach it.

use super::EvalStep;
use crate::{CoreDomainIdentity, Environment, ErrorKind, Expr, LanguageError, Span, Value};
use std::collections::{BTreeMap, HashMap};
use std::sync::{OnceLock, RwLock};

/// Signature of one installed capability handler. A plain function
/// pointer keeps the registry `Copy`/`Send` and forbids stateful
/// closures - capabilities get their state (allowlists, etc.) through
/// the `Environment`, exactly like every kernel primitive.
pub type HostFn = fn(&[Expr], &Environment, Span) -> Result<Value, LanguageError>;

type EvaluatedHostFn = fn(&[(Value, Span)], &Environment, Span) -> Result<Value, LanguageError>;

#[derive(Clone, Copy)]
enum HostHandler {
    Raw(HostFn),
    Evaluated {
        arity: usize,
        handler: EvaluatedHostFn,
    },
}

/// Host mechanism for one already-existing exact SENS function.
/// The key is the exact-domain function identity; this registry owns no function meaning.
pub type SensHostFn =
    fn(CoreDomainIdentity, &[Value], &Environment, Span) -> Result<Value, LanguageError>;

#[derive(Clone, Copy)]
enum CapabilityLookup {
    Present(HostHandler),
    Absent,
    Unreadable,
}

fn lookup_capability(
    source: &RwLock<BTreeMap<String, HostHandler>>,
    name: &str,
) -> CapabilityLookup {
    match source.read() {
        Ok(map) => match map.get(name).copied() {
            Some(handler) => CapabilityLookup::Present(handler),
            None => CapabilityLookup::Absent,
        },
        Err(_) => CapabilityLookup::Unreadable,
    }
}

fn registry() -> &'static RwLock<BTreeMap<String, HostHandler>> {
    static REGISTRY: OnceLock<RwLock<BTreeMap<String, HostHandler>>> = OnceLock::new();
    REGISTRY.get_or_init(|| RwLock::new(BTreeMap::new()))
}

fn sens_registry() -> &'static RwLock<HashMap<CoreDomainIdentity, SensHostFn>> {
    static REGISTRY: OnceLock<RwLock<HashMap<CoreDomainIdentity, SensHostFn>>> = OnceLock::new();
    REGISTRY.get_or_init(|| RwLock::new(HashMap::new()))
}

/// Install one capability under its surface-form name (e.g. "read-file").
/// Re-registering the same name replaces the previous handler, so an
/// embedder can override or withdraw capabilities deliberately.
pub fn register_capability(name: &str, handler: HostFn) {
    registry()
        .write()
        .expect("capability registry poisoned")
        .insert(name.to_string(), HostHandler::Raw(handler));
    super::closures::bump_resolution_epoch();
}

/// #1779 migration seam: evaluator-owned argument evaluation, host receives
/// only ready Values plus their original source spans. The string key remains
/// private mechanism metadata and is not a SENS function identity.
pub fn register_evaluated_capability(name: &str, arity: usize, handler: EvaluatedHostFn) {
    registry()
        .write()
        .expect("capability registry poisoned")
        .insert(name.to_string(), HostHandler::Evaluated { arity, handler });
    super::closures::bump_resolution_epoch();
}

/// Remove one previously installed capability.
///
/// Отруєний замок тут НЕ проковтується. Раніше стояло `if let Ok(..)`, і це
/// давало fail-open: якщо замок отруєно, виклик тихо не робив нічого, а
/// caller вважав, що здатність знято. Для моделі здатностей це найгірший
/// різновид відмови — **здатність, яку вважають відкликаною, лишається
/// чинною**.
///
/// Паніка теж не годиться: відкликання здатності потрібне саме тоді, коли
/// щось уже пішло не так. Тому отруєння обробляється явно — `into_inner()`
/// дає доступ до мапи попри позначку. Для `remove` це безпечно: операція
/// зачіпає один ключ і не залежить від узгодженості інших записів.
pub fn unregister_capability(name: &str) {
    registry()
        .write()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
        .remove(name);
}

/// Attach a host mechanism to one exact SENS function.
/// Re-registering replaces only the mechanism; it cannot mint or reinterpret SENS.
pub fn register_sens_capability(sens: CoreDomainIdentity, handler: SensHostFn) {
    sens_registry()
        .write()
        .expect("SENS capability registry poisoned")
        .insert(sens, handler);
    super::closures::bump_resolution_epoch();
}

/// Detach a host mechanism without changing the function itself.
///
/// Те саме, що в `unregister_capability`: отруєння обробляється явно, а не
/// проковтується, бо «тихо не зняли механізм» — це fail-open у безпеці
/// здатностей. Зняття відбувається завжди.
pub fn unregister_sens_capability(sens: CoreDomainIdentity) {
    sens_registry()
        .write()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
        .remove(&sens);
}

/// Compatibility projection: true only when the richer lookup observes the
/// capability as present. An unreadable registry is deliberately not treated
/// as canonical evidence of absence; evaluator dispatch handles that state
/// separately.
pub fn capability_installed(name: &str) -> bool {
    matches!(
        lookup_capability(registry(), name),
        CapabilityLookup::Present(_)
    )
}

/// Compatibility diagnostics projection. This legacy list-only API cannot
/// represent an unreadable registry, so it retains its empty-list fallback.
/// Canonical evaluator dispatch does not use this projection.
pub fn installed_capabilities() -> Vec<String> {
    registry()
        .read()
        .map(|map| map.keys().cloned().collect())
        .unwrap_or_default()
}

fn dispatch_capability_from(
    source: &RwLock<BTreeMap<String, HostHandler>>,
    name: &str,
    arguments: &[Expr],
    environment: &Environment,
    span: Span,
) -> Option<Result<EvalStep, LanguageError>> {
    match lookup_capability(source, name) {
        CapabilityLookup::Present(_) if !environment.is_host_capability_allowed(name) => {
            Some(Err(LanguageError::new(
                ErrorKind::MechanismUnavailable,
                format!("host capability forbidden by session policy: {name}"),
                span,
            )))
        }
        CapabilityLookup::Present(HostHandler::Raw(handler)) => {
            Some(handler(arguments, environment, span).map(EvalStep::Value))
        }
        CapabilityLookup::Present(HostHandler::Evaluated { arity, handler }) => {
            if arguments.len() != arity {
                return Some(Err(LanguageError::new(
                    ErrorKind::Arity,
                    format!(
                        "{name}: expected / ochikuvalosia / erwartet {arity}; received / otrymano / erhalten {}",
                        arguments.len()
                    ),
                    span,
                )));
            }
            let result = (|| {
                let mut evaluated = Vec::with_capacity(arguments.len());
                for argument in arguments {
                    evaluated.push((super::evaluate(argument, environment)?, argument.span));
                }
                handler(&evaluated, environment, span)
            })();
            Some(result.map(EvalStep::Value))
        }
        CapabilityLookup::Absent => None,
        CapabilityLookup::Unreadable => Some(Err(LanguageError::new(
            ErrorKind::MechanismUnavailable,
            format!("capability registry unavailable while resolving: {name}"),
            span,
        ))),
    }
}

/// Dispatch fallback in the evaluator: consulted after the kernel's own
/// special forms and primitives, before ordinary function application.
/// A readable registry may establish absence; an unreadable registry is a
/// named mechanism failure and must never masquerade as `UnknownSymbol`.
pub(crate) fn dispatch_capability(
    name: &str,
    arguments: &[Expr],
    environment: &Environment,
    span: Span,
) -> Option<Result<EvalStep, LanguageError>> {
    dispatch_capability_from(registry(), name, arguments, environment, span)
}

/// Mechanical lookup/execution seam for one already-registered exact SENS function.
///
/// #1422: production may call this seam only downstream of the generated
/// SENS-owned profile-mechanism admission gate. Registration/storage remain
/// availability; this function cannot mint callability by itself.
pub(crate) fn dispatch_sens_capability(
    sens: CoreDomainIdentity,
    arguments: &[Value],
    environment: &Environment,
    span: Span,
) -> Option<Result<Value, LanguageError>> {
    match sens_registry().read() {
        Ok(map) => map.get(&sens).copied().map(|handler| {
            if !environment.are_exact_host_capabilities_allowed() {
                Err(LanguageError::new(
                    ErrorKind::MechanismUnavailable,
                    format!("exact host capability forbidden by session policy: {sens}"),
                    span,
                ))
            } else {
                handler(sens, arguments, environment, span)
            }
        }),
        Err(_) => Some(Err(LanguageError::new(
            ErrorKind::MechanismUnavailable,
            format!("SENS capability registry unavailable while resolving: {sens}"),
            span,
        ))),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicUsize, Ordering};

    static TCP_CONNECT_CALLS: AtomicUsize = AtomicUsize::new(0);
    static TCP_WRITE_CALLS: AtomicUsize = AtomicUsize::new(0);

    fn probe_tcp_connect(
        _arguments: &[Expr],
        _environment: &Environment,
        _span: Span,
    ) -> Result<Value, LanguageError> {
        TCP_CONNECT_CALLS.fetch_add(1, Ordering::SeqCst);
        Ok(Value::Nil)
    }

    fn probe_tcp_write_raw(
        _arguments: &[Expr],
        _environment: &Environment,
        _span: Span,
    ) -> Result<Value, LanguageError> {
        TCP_WRITE_CALLS.fetch_add(1, Ordering::SeqCst);
        Ok(Value::Nil)
    }

    #[test]
    fn session_policy_can_grant_and_revoke_tcp_write_independently() {
        TCP_CONNECT_CALLS.store(0, Ordering::SeqCst);
        TCP_WRITE_CALLS.store(0, Ordering::SeqCst);

        // Exercise the real dispatcher with stand-in handlers. This isolates
        // the generic session gate; sens-host checks endpoint policy separately.
        let mut handlers = BTreeMap::new();
        handlers.insert(
            "tcp-connect".to_owned(),
            HostHandler::Raw(probe_tcp_connect),
        );
        handlers.insert(
            "tcp-write-raw".to_owned(),
            HostHandler::Raw(probe_tcp_write_raw),
        );
        let source = RwLock::new(handlers);
        let span = Span::default();

        // The generic gate admits connect while withholding send; this does not
        // bypass or test the separate TCP destination allowlist.
        let environment = Environment::root()
            .with_host_capability_allowlist(vec!["tcp-connect".to_owned()]);

        assert!(matches!(
            dispatch_capability_from(&source, "tcp-connect", &[], &environment, span),
            Some(Ok(EvalStep::Value(Value::Nil)))
        ));
        assert!(matches!(
            dispatch_capability_from(&source, "tcp-write-raw", &[], &environment, span),
            Some(Err(error)) if error.kind == ErrorKind::MechanismUnavailable
        ));
        assert_eq!(TCP_CONNECT_CALLS.load(Ordering::SeqCst), 1);
        assert_eq!(TCP_WRITE_CALLS.load(Ordering::SeqCst), 0);

        // The embedding host grants send rights once for this session;
        // no per-write confirmation or new SENS primitive is involved.
        let environment = environment.clone().with_host_capability_allowlist(vec![
            "tcp-connect".to_owned(),
            "tcp-write-raw".to_owned(),
        ]);
        assert!(matches!(
            dispatch_capability_from(&source, "tcp-write-raw", &[], &environment, span),
            Some(Ok(EvalStep::Value(Value::Nil)))
        ));
        assert_eq!(TCP_WRITE_CALLS.load(Ordering::SeqCst), 1);

        // Replacing the session policy revokes send rights immediately,
        // while the unrelated connect right remains available.
        let environment = environment
            .clone()
            .with_host_capability_allowlist(vec!["tcp-connect".to_owned()]);
        assert!(matches!(
            dispatch_capability_from(&source, "tcp-connect", &[], &environment, span),
            Some(Ok(EvalStep::Value(Value::Nil)))
        ));
        assert!(matches!(
            dispatch_capability_from(&source, "tcp-write-raw", &[], &environment, span),
            Some(Err(error)) if error.kind == ErrorKind::MechanismUnavailable
        ));
        assert_eq!(TCP_CONNECT_CALLS.load(Ordering::SeqCst), 2);
        assert_eq!(TCP_WRITE_CALLS.load(Ordering::SeqCst), 1);
    }
}
